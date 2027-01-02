#!/usr/bin/env bash
set -euo pipefail

mkdir -p build
obj_cache="${SPUR_OBJ_CACHE_DIR:-}"
used_dir=""
if [[ -n $obj_cache ]]; then
  mkdir -p "$obj_cache"
  used_dir="$RUNNER_TEMP/macos-used-objs"
  rm -rf "$used_dir"
  mkdir -p "$used_dir"
fi
clang_ver=$(clang --version | head -n 1)
meta="${clang_ver}|arm64-apple-macosx${MACOSX_DEPLOYMENT_TARGET}.0|-O1|no-lto"

printf '%s\0' "$RUNNER_TEMP"/macos-spur-ir/*.ll \
  | xargs -0 -n 1 -P "$(sysctl -n hw.ncpu)" \
    bash -c '
      set -euo pipefail
      obj_cache=$1 used_dir=$2 meta=$3 src=$4
      out=${src%.ll}.o
      if [[ -n $obj_cache ]]; then
        file_hash=$(shasum -a 256 < "$src" | awk "{print \$1}")
        key=$(printf "%s\n%s\n" "$meta" "$file_hash" | shasum -a 256 | awk "{print \$1}")
        [[ -n $file_hash && -n $key ]] || exit 1
        cached="$obj_cache/$key.o"
        : > "$used_dir/$key"
        if [[ -f $cached ]]; then
          cp "$cached" "$out"
          exit 0
        fi
        clang -O1 -x ir -c - -o "$out" < "$src"
        tmp="$obj_cache/$key.tmp.$$"
        cp "$out" "$tmp" && mv -f "$tmp" "$cached"
      else
        clang -O1 -x ir -c - -o "$out" < "$src"
      fi
    ' _ "$obj_cache" "$used_dir" "$meta"

if [[ -n $obj_cache && "${SPUR_OBJ_CACHE_PRUNE:-0}" == "1" && -d $used_dir ]]; then
  rm -f "$obj_cache"/*.tmp.*
  for cached_obj in "$obj_cache"/*.o; do
    [[ -e $cached_obj ]] || continue
    stem=${cached_obj##*/}
    [[ -e "$used_dir/${stem%.o}" ]] || rm -f "$cached_obj"
  done
fi

clang -O1 -std=c11 -pthread -DSPUR_SELFHOST \
  "$RUNNER_TEMP"/macos-spur-ir/*.o \
  tests/bootstrap/spur1_main.c -lm -o build/spur3
chmod +x build/spur3

./build/spur3 test --native examples/hello_spur.spur
./build/spur3 build examples/hello_spur.spur -o "$RUNNER_TEMP/hello_dev"
(rc=0; "$RUNNER_TEMP/hello_dev" || rc=$?; test "$rc" -eq 188)
./build/spur3 build --release examples/hello_spur.spur -o "$RUNNER_TEMP/hello_rel"
(rc=0; "$RUNNER_TEMP/hello_rel" || rc=$?; test "$rc" -eq 188)

./build/spur3 build --entry tests::parity::conformance_runner::conformanceMain \
  tests/parity/conformance_*.spur -o "$RUNNER_TEMP/conformance_runner"

run_conformance_parallel() {
  local runner=$1 targets=$2 workers=$3
  shift 3
  local stems=() sorted_stems=() buckets=() pids=() worker_ids=() f base i idx log_dir rc=0
  for f in tests/parity/conformance/*.spur tests/parity/conformance/*.spur.fixture; do
    [[ -f $f ]] || continue
    base=${f##*/}; base=${base%.fixture}; base=${base%.spur}
    stems+=("$base")
  done
  ((${#stems[@]} > 0)) || { echo "FAIL: no conformance fixtures found" >&2; return 1; }
  while IFS= read -r base; do [[ -n $base ]] && sorted_stems+=("$base"); done < <(printf '%s\n' "${stems[@]}" | LC_ALL=C sort)
  for ((i = 0; i < workers; i++)); do buckets[i]=""; done
  for ((i = 0; i < ${#sorted_stems[@]}; i++)); do
    idx=$((i % workers))
    buckets[idx]="${buckets[idx]:+${buckets[idx]},}${sorted_stems[i]}"
  done
  log_dir=$(mktemp -d "${TMPDIR:-/tmp}/spur_conformance_workers.XXXXXX")
  for ((i = 0; i < workers; i++)); do
    [[ -n ${buckets[i]} ]] || continue
    "$runner" "$@" --targets "$targets" --filter "${buckets[i]}" >"$log_dir/worker_${i}.log" 2>&1 &
    pids+=("$!"); worker_ids+=("$i")
  done
  for ((i = 0; i < ${#pids[@]}; i++)); do
    local wrc=0 wid=${worker_ids[i]}
    wait "${pids[i]}" || wrc=$?
    echo "=== Conformance worker $((wid + 1))/${workers} (${buckets[wid]}) [exit ${wrc}] ==="
    cat "$log_dir/worker_${wid}.log"
    ((wrc == 0)) || rc=1
  done
  rm -rf "$log_dir"
  return "$rc"
}

run_conformance_parallel "$RUNNER_TEMP/conformance_runner" \
  "vm,native-dev,native-release" "${SPUR_CONFORMANCE_WORKERS:-3}" \
  --require-tools --compiler ./build/spur3

./build/spur3 emit llvm -g examples/hello_spur.spur -o "$RUNNER_TEMP/hello_dbg.ll"
grep -q "!DICompileUnit" "$RUNNER_TEMP/hello_dbg.ll"
grep -q "!DISubprogram" "$RUNNER_TEMP/hello_dbg.ll"
clang -O0 -g -x ir -c "$RUNNER_TEMP/hello_dbg.ll" -o "$RUNNER_TEMP/hello_dbg.o"
xcrun dwarfdump --debug-info "$RUNNER_TEMP/hello_dbg.o" | grep -q "DW_TAG_compile_unit"
