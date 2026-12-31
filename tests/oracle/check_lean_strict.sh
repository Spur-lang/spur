#!/usr/bin/env bash
# Check emitted Lean 4 kernel proofs (`*.spur`) and handwritten Lean 4 modules (`proofs/**/*.lean`):
# zero errors, zero `sorry`/`admit`/`axiom`/`native_decide`, required theorem inventory intact,
# and every theorem's axioms (incl. `private theorem` & `SpurRuntime` prelude) within standard axioms.
set -euo pipefail
export PATH="$PATH:$HOME/.local/bin:$HOME/.elan/bin"
SPUR3_BIN="${SPUR3_BIN:-$HOME/.local/bin/spur3}"

UNIFORM_REQUIRED=(
  permission_representation_independent canAccess_matches_mvs_kernel immutable_rejects_write
  immutable_take_allowed borrowed_cannot_transfer let_value_preserved_multi_step
  copy_snapshot_preserved cow_refines_eager_copy disjoint_edits_commute edit_exclusive
  duplicate_edit_rejected builtin_mode_coherence pure_excludes_ambient_state closure_frame
  fresh_results_distinct handled_result_on_normal_exit linear_payload_preserved
  normal_exit_conservation
)
MVS_REQUIRED=(placeAccessRules decidePlaceAccess)

req_theorems=(); files=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --require-theorems)
      [ "$#" -ge 2 ] || { echo "FAIL strict-lean: --require-theorems needs an argument" >&2; exit 1; }
      IFS=',' read -r -a _extra <<<"$2"; req_theorems+=("${_extra[@]}"); shift 2 ;;
    *) files+=("$1"); shift ;;
  esac
done
[ "${#files[@]}" -gt 0 ] || files=(kernels/*.spur)

tmp=$(mktemp -d /tmp/spur_lean_XXXXXX)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "FAIL strict-lean $1: $2" >&2
  [ -s "$3" ] && head -c 4000 "$3" >&2
  exit 1
}

audit_axiom_log() {
  local label="$1" prefix="$2" total="$3" log="$4"
  if grep -qE "declaration uses .?sorry" "$log"; then
    fail "$label" "a declaration without a proof" "$log"
  fi
  local reports audited axioms others
  reports=$(tr '\n' ' ' <"$log" | sed -E "s/'(_private\.[^']+\.|${prefix})/\n&/g")
  audited=$(grep -cE "(does not depend on any axioms|depends on axioms: \[[^]]*\]) *$" <<<"$reports" || true)
  axioms=$(grep -oE '\[[^]]*\]' <<<"$reports" | tr -d '[] ' | tr ',' '\n' | grep -v '^$' | sort -u || true)
  others=$(grep -vxE 'propext|Classical\.choice|Quot\.sound' <<<"$axioms" | grep -v '^$' || true)
  [ "$audited" -eq "$total" ] || fail "$label" "axioms reported for ${audited} of ${total} theorems" "$log"
  [ -z "$others" ] || fail "$label" "axioms besides the standard ones: ${others//$'\n'/ }" "$log"
  echo "PASS strict-lean ${label}: ${total} theorems, 0 errors, 0 sorry, axioms: ${axioms//$'\n'/ }"
}

check_required() {
  local label="$1" mode="$2" names="$3"; shift 3
  local req
  for req in "$@"; do
    if [ "$mode" = "spur" ]; then
      grep -qE "^«[^»]*::${req}\.|^${req}$" <<<"$names" || fail "$label" "required theorem missing: ${req}" /dev/null
    else
      grep -qx "$req" <<<"$names" || fail "$label" "required theorem missing: ${req}" /dev/null
    fi
  done
}

proofs_built=0
audit_handwritten_lean() {
  local f="$1" log="$tmp/log"
  [ -f "$f" ] || fail "$f" "file not found" /dev/null
  if grep -nwE 'sorry|admit|axiom|native_decide' "$f" >"$log"; then
    fail "$f" "forbidden token (sorry/admit/axiom/native_decide)" "$log"
  fi
  local names total ns pfx norm audit
  names=$(sed -nE 's/^(@\[[^]]*\][[:space:]]+)?(private[[:space:]]+)?(theorem|lemma)[[:space:]]+([A-Za-z0-9_.]+).*/\4/p' "$f")
  total=$(grep -c . <<<"$names" || true)
  norm="${f#./}"
  [ "$norm" = "proofs/MemoryModel/UniformSemantics.lean" ] && check_required "$f" lean "$names" "${UNIFORM_REQUIRED[@]}"
  [ "${#req_theorems[@]}" -gt 0 ] && check_required "$f" lean "$names" "${req_theorems[@]}"
  if [ "$total" -eq 0 ]; then
    echo "PASS strict-lean ${f}: 0 theorems (definitions only), 0 forbidden tokens"; return
  fi
  if [ "$proofs_built" -eq 0 ]; then
    (cd proofs && lake build) >"$log" 2>&1 || fail "$f" "lake build failed" "$log"
    proofs_built=1
  fi
  ns=$(sed -nE 's/^namespace[[:space:]]+([A-Za-z0-9_.]+).*/\1/p' "$f" | head -n 1)
  audit="$tmp/audit_$(basename "$f")"
  cp "$f" "$audit"
  sed "s|^|#print axioms ${ns:+${ns}.}|" <<<"$names" >>"$audit"
  (cd proofs && lake env lean "$audit") >"$log" 2>&1 || fail "$f" "Lean rejects axiom audit" "$log"
  pfx="${ns:+${ns}\\.}"; pfx="${pfx:-[A-Za-z0-9_«]}"
  audit_axiom_log "$f" "$pfx" "$total" "$log"
}

audit_spur_kernel() {
  local f="$1" lean="$tmp/$(basename "$f" .spur).lean" log="$tmp/log"
  command -v "$SPUR3_BIN" >/dev/null || fail "$f" "cannot find spur3 (set SPUR3_BIN)" /dev/null
  "$SPUR3_BIN" emit lean "$f" >"$lean" 2>"$log" || fail "$f" "cannot emit Lean" "$log"
  [ ! -s "$log" ] || fail "$f" "not everything is modeled" "$log"
  grep -nwE 'sorry|admit|axiom|native_decide' "$lean" >"$log" && fail "$f" "unproved claim in emitted file" "$log"
  local rt_names spur_names rt_n spur_n total norm
  rt_names=$(sed -n '/^namespace SpurRuntime/,/^end SpurRuntime/p' "$lean" | sed -nE 's/^(@\[[^]]*\][[:space:]]+)?(private[[:space:]]+)?(theorem|lemma)[[:space:]]+([A-Za-z0-9_.]+).*/\4/p')
  spur_names=$(sed -n '/^namespace Sal$/,$p' "$lean" | sed -nE 's/^(@\[[^]]*\][[:space:]]+)?(private[[:space:]]+)?(theorem|lemma)[[:space:]]+(«[^»]*»|[A-Za-z0-9_.]+).*/\4/p')
  spur_n=$(grep -c . <<<"$spur_names" || true); rt_n=$(grep -c . <<<"$rt_names" || true)
  [ "$spur_n" -gt 0 ] || fail "$f" "no theorems" "$lean"
  norm="${f#./}"
  case "$norm" in kernels/mvs.spur|*/kernels/mvs.spur) check_required "$f" spur "$spur_names" "${MVS_REQUIRED[@]}" ;; esac
  [ "${#req_theorems[@]}" -gt 0 ] && check_required "$f" spur "$spur_names" "${req_theorems[@]}"
  [ "$rt_n" -gt 0 ] && sed 's/^/#print axioms SpurRuntime./' <<<"$rt_names" >>"$lean"
  sed 's/^/#print axioms Sal./' <<<"$spur_names" >>"$lean"
  total=$((rt_n + spur_n))
  lean -DElab.async=true "$lean" >"$log" 2>&1 || fail "$f" "Lean rejects a theorem" "$log"
  audit_axiom_log "$f" '(SpurRuntime\.|Sal\.)' "$total" "$log"
}

for f in "${files[@]}"; do
  case "$f" in *.lean) audit_handwritten_lean "$f" ;; *) audit_spur_kernel "$f" ;; esac
done
