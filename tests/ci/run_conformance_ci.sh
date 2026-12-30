#!/usr/bin/env bash
set -euo pipefail

mode=${1:?usage: run_conformance_ci.sh <core|hosts|fuzz-perf>}
chmod +x build/spur3
case "$mode" in
  core)
    ./build/spur3 build --entry tests::parity::conformance_runner::conformanceMain \
      tests/parity/conformance_*.spur -o build/conformance_runner
    SPUR_VERIFY_MIR=strict ./build/conformance_runner \
      --require-tools --compiler ./build/spur3 \
      --targets vm,native-dev,native-release,wasm
    ;;
  hosts)
    ./build/spur3 build --entry tests::parity::conformance_runner::conformanceMain \
      tests/parity/conformance_*.spur -o build/conformance_runner
    SPUR_VERIFY_MIR=strict ./build/conformance_runner \
      --require-tools --compiler ./build/spur3 \
      --targets vm,c11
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
