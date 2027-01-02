#!/usr/bin/env bash
set -euo pipefail

mode=${1:?usage: run_conformance_ci.sh <core|hosts|fuzz-perf>}
chmod +x build/spur3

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

case "$mode" in
  core)
    ./build/spur3 build --entry tests::parity::conformance_runner::conformanceMain \
      tests/parity/conformance_*.spur -o build/conformance_runner
    export SPUR_VERIFY_MIR=strict
    run_conformance_parallel ./build/conformance_runner \
      "vm,native-dev,native-release,wasm" "${SPUR_CONFORMANCE_WORKERS:-4}" \
      --require-tools --compiler ./build/spur3
    ;;
  hosts)
    ./build/spur3 build --entry tests::parity::conformance_runner::conformanceMain \
      tests/parity/conformance_*.spur -o build/conformance_runner
    export SPUR_VERIFY_MIR=strict
    run_conformance_parallel ./build/conformance_runner \
      "vm,c11" "${SPUR_CONFORMANCE_WORKERS:-4}" \
      --require-tools --compiler ./build/spur3
    ;;
  fuzz-perf)
    ./build/spur3 build --entry tests::parity::diff_fuzz_runner::diffFuzzMain \
      tests/parity/conformance_text.spur tests/parity/conformance_system.spur \
      tests/parity/conformance_process.spur tests/parity/conformance_paths.spur \
      tests/parity/conformance_types.spur tests/parity/conformance_fixtures.spur \
      tests/parity/conformance_c11_header.spur tests/parity/conformance_c11_runtime.spur \
      tests/parity/conformance_native.spur tests/parity/conformance_hosts.spur \
      tests/parity/diff_fuzz_*.spur -o build/diff_fuzz_runner
    ./build/diff_fuzz_runner \
      --require-tools --compiler ./build/spur3 \
      --seed 42 --cases 30 --verify-mir --opt-equiv \
      --targets vm,native-dev,native-release,wasm,c11
    ./build/spur3 build --entry tests::ci::check_perf_gate::main \
      kernels/utf8.spur util/text.spur util/text_helpers.spur util/intern.spur util/text_index.spur util/sha256.spur \
      tests/bootstrap/host_support.spur tests/bootstrap/host_process.spur \
      tests/ci/shard_determinism.spur tests/ci/check_perf_gate.spur -o build/check_perf_gate
    ./build/check_perf_gate --compiler ./build/spur3
    ;;
  *)
    echo "unknown conformance CI mode: $mode" >&2
    exit 2
    ;;
esac
