#!/usr/bin/env bash
# The native checker owns the parser, graph extraction and header boundary.
# Only the given compiler runs, unless SPUR_TEST_BIN names another one for the tests.
set -euo pipefail
cd "$(dirname "$0")/../.."
export LC_ALL=C

verify_check_cache() {
  local compiler=$1 work cache manifest
  compiler=$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")
  work=$(mktemp -d "${TMPDIR:-/tmp}/spur-check-cache.XXXXXX")
  trap 'rm -rf "$work"' RETURN
  (
    cd "$work"
    cache="cache"; manifest="cache/check.manifest"
    local integer=$'namespace leaf\nfunction value() returns Int do\n  return 7\nend\nend'
    local boolean=$'namespace leaf\nfunction value() returns Bool do\n  return true\nend\nend'
    local caller=$'namespace middle\nuse leaf\nfunction amount() returns Int do\n  return value()\nend\nend'
    local consumer=$'namespace client\nuse middle\nfunction total() returns Int do\n  return amount()\nend\nend'
    printf '%s' "$integer" > leaf.spur
    printf '%s' "$caller" > middle.spur
    printf '%s' "$consumer" > client.spur
    printf '%s' $'namespace other\nfunction unrelated() do\nend\nend' > other.spur
    local paths=(leaf.spur middle.spur client.spur other.spur)

    probe() {
      local label=$1 failure=$2 strict=$3
      shift 3
      local files=("$@")
      if ((${#files[@]} == 0)); then files=("${paths[@]}"); fi
      local extra=()
      ((strict == 1)) && extra=(--strict-imports)
      local had_prior=0
      if [[ -f $manifest ]]; then cp "$manifest" "$work/prior.manifest"; had_prior=1; fi
      local rc_cold=0 rc_cached=0
      "$compiler" check --json "${extra[@]+"${extra[@]}"}" "${files[@]}" > "$work/cold.out" 2> "$work/cold.err" || rc_cold=$?
      "$compiler" check --json "${extra[@]+"${extra[@]}"}" --cache-dir "$cache" "${files[@]}" > "$work/cached.out" 2> "$work/cached.err" || rc_cached=$?
      [[ $rc_cold -eq $rc_cached ]] || { echo "FAIL $label: rc cold=$rc_cold cached=$rc_cached" >&2; exit 1; }
      cmp -s "$work/cold.out" "$work/cached.out" && cmp -s "$work/cold.err" "$work/cached.err" || { echo "FAIL $label: output mismatch" >&2; exit 1; }
      if [[ -n $failure ]]; then
        [[ $rc_cached -eq 1 ]] || { echo "FAIL $label: expected rc=1, got $rc_cached" >&2; exit 1; }
        grep -qF "$failure" "$work/cached.err" || { echo "FAIL $label: stderr missing '$failure'" >&2; exit 1; }
        if ((had_prior == 1)); then cmp -s "$manifest" "$work/prior.manifest" || { echo "FAIL $label: manifest mutated on failure" >&2; exit 1; }; fi
      else
        [[ $rc_cached -eq 0 && -f $manifest ]] || { echo "FAIL $label: expected rc=0 and manifest" >&2; exit 1; }
      fi
      echo "PASS $label"
    }

    local ino_before ino_after
    probe "cold" "" 0
    ino_before=$(ls -i "$manifest" | awk '{print $1}')
    probe "warm" "" 0
    ino_after=$(ls -i "$manifest" | awk '{print $1}')
    [[ $ino_before == "$ino_after" ]] || { echo "FAIL warm: manifest inode changed ($ino_before -> $ino_after)" >&2; exit 1; }
    printf '%s' "${integer/7/127 + 2}" > leaf.spur
    probe "wider edit" "" 0
    cp -p leaf.spur "$work/leaf.ref"
    printf '%s' "${integer/7/128 + 2}" > leaf.spur
    touch -r "$work/leaf.ref" leaf.spur
    probe "same-width restored mtime" "" 0
    printf '%s' "${integer/7/false}" > leaf.spur
    probe "bad body" "leaf.spur" 0
    probe "repeated failure" "leaf.spur" 0
    printf '%s' "$integer" > leaf.spur
    probe "repair" "" 0
    printf 'corrupt' > "$cache/sources/1.source"
    probe "copy corruption" "" 0
    cmp -s "$cache/sources/1.source" middle.spur || { echo "FAIL copy corruption: source copy not restored" >&2; exit 1; }
    local msize; msize=$(wc -c < "$manifest" | tr -d ' ')
    head -c $((msize - 1)) "$manifest" > "$work/trunc.manifest" && mv -f "$work/trunc.manifest" "$manifest"
    probe "truncated manifest" "" 0
    rm -f "$cache/sources/0.source"
    probe "missing copy" "" 0
    probe "reordered inputs" "" 0 other.spur client.spur middle.spur leaf.spur
    probe "restored order" "" 0
    printf '%s' "$boolean" > leaf.spur
    probe "signature" "middle.spur" 0
    printf 'namespace leaf\nfunction value(' > leaf.spur
    probe "invalid syntax" "leaf.spur" 0
    printf '%s' "$integer" > leaf.spur
    printf 'namespace middle\nfunction amount() returns Int do\n  return leaf::value()\nend\nend' > middle.spur
    probe "ambient qualified call" "" 0
    probe "strict rejects non-strict snapshot" "3015" 1
    printf '%s' "$caller" > middle.spur
    probe "strict cold" "" 1
    grep -qaE 'SPURSTRICT-[34]' "$manifest" || { echo "FAIL strict cold: missing SPURSTRICT header" >&2; exit 1; }
    probe "strict warm" "" 1
    printf '%s' "$boolean" > leaf.spur
    probe "strict leaf breaks middle" "middle.spur" 1
    printf '%s' "${caller/Int/Bool}" > middle.spur
    probe "strict middle breaks client" "client.spur" 1
    printf '%s' "${consumer/Int/Bool}" > client.spur
    probe "strict repaired chain" "" 1
    printf 'namespace middle\nuse leaf\nfunction amount() returns Bool do\n  return other::unrelated()\nend\nend' > middle.spur
    probe "strict body requires an import" "3015" 1
    printf '%s' "${caller/Int/Bool}" > middle.spur
    printf '%s' "${boolean/true/false}" > leaf.spur
    probe "strict body edit" "" 1
    probe "default after strict" "" 0
    grep -qaE 'SPURINDEX-[34]' "$manifest" || { echo "FAIL default after strict: missing SPURINDEX header" >&2; exit 1; }
  )
}

acquire_test_lock() {
  local base=$1 lockdir="$1/test.lock.d" reclaim="$1/test.lock.reclaim" owner empty_ticks=0
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$base/test.lock"
    flock 9
    return 0
  fi
  while true; do
    if mkdir "$reclaim" 2>/dev/null; then
      if mkdir "$lockdir" 2>/dev/null; then
        printf '%s\n' "$$" > "$lockdir/pid.tmp" && mv -f "$lockdir/pid.tmp" "$lockdir/pid"
        rmdir "$reclaim" 2>/dev/null || true
        return 0
      fi
      owner=$(cat "$lockdir/pid" 2>/dev/null || true)
      if { [[ -n $owner ]] && ! kill -0 "$owner" 2>/dev/null; } || { [[ -z $owner ]] && ((empty_ticks >= 30)); }; then
        rm -rf "$lockdir" && mkdir "$lockdir" && printf '%s\n' "$$" > "$lockdir/pid.tmp" && mv -f "$lockdir/pid.tmp" "$lockdir/pid"
        rmdir "$reclaim" 2>/dev/null || true
        return 0
      fi
      [[ -n $owner ]] && empty_ticks=0 || empty_ticks=$((empty_ticks + 1))
      rmdir "$reclaim" 2>/dev/null || true
    elif [[ -d $reclaim ]] && find "$reclaim" -maxdepth 0 -mmin +1 2>/dev/null | grep -q .; then
      rmdir "$reclaim" 2>/dev/null || true
    fi
    sleep 0.1
  done
}

release_test_lock() {
  if command -v flock >/dev/null 2>&1; then return 0; fi
  local lockdir="$1/test.lock.d" reclaim="$1/test.lock.reclaim" attempt=0
  while ! mkdir "$reclaim" 2>/dev/null; do
    attempt=$((attempt + 1)); ((attempt >= 50)) && return 0
    sleep 0.05
  done
  if [[ $(cat "$lockdir/pid" 2>/dev/null || true) == "$$" ]]; then
    rm -rf "$lockdir"
  fi
  rmdir "$reclaim" 2>/dev/null || true
}

if [[ ${1:-} == --verify-cache && $# == 2 ]]; then
  verify_check_cache "$2"
  exit 0
fi

(($# >= 2)) || { echo "usage: bash tests/bootstrap/incremental_test.sh <spur-bin> <cache-dir> [files...]" >&2; exit 2; }
compiler=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
cache=$2; shift 2
runner=${SPUR_TEST_BIN:-$compiler}
if [[ $runner == */* ]]; then runner=$(cd "$(dirname "$runner")" && pwd)/$(basename "$runner"); else runner=$(command -v "$runner"); fi

mkdir -p "$cache"
acquire_test_lock "$cache"
work=$(mktemp -d "$cache/work.XXXXXX")
trap 'rm -rf "$work"; release_test_lock "$cache"' EXIT

paths=("$@")
if ((${#paths[@]} == 0)); then
  "$compiler" build --entry tests::bootstrap::incremental_units::main \
    kernels/utf8.spur util/text.spur util/text_helpers.spur util/intern.spur util/text_index.spur util/sha256.spur \
    tests/bootstrap/host_support.spur tests/bootstrap/host_process.spur \
    tests/bootstrap/incremental_cache.spur tests/bootstrap/incremental_units.spur \
    -o "$work/incremental_units" >/dev/null
  while IFS= read -r line; do
    [[ -n $line ]] && paths+=("$line")
  done < <("$work/incremental_units" --sources)
fi
((${#paths[@]} > 0)) || { echo "incremental_test: expected nonempty input files" >&2; exit 1; }

"$compiler" build --entry tests::bootstrap::incremental_test_select::main \
  kernels/utf8.spur util/text.spur util/text_helpers.spur util/intern.spur util/text_index.spur util/sha256.spur \
  tests/bootstrap/host_support.spur tests/bootstrap/host_process.spur \
  tests/bootstrap/incremental_manifest.spur tests/bootstrap/incremental_test_select.spur -o "$work/incremental_test_select" >/dev/null
"$work/incremental_test_select" "$compiler" "$runner" "$cache" "${paths[@]}"
