#!/usr/bin/env bash
set -euo pipefail

export ASAN_OPTIONS=detect_leaks=1

echo "=== Pure-SPUR anti-entropy ratchets ==="
deps_list=$(find types kernels util diag frontend pkg ir prove runtime/abi.spur backends/caps.spur backends/vm backends/formal backends/wasm backends/text backends/devices backends/llvm shell/proc.spur shell/cli_args.spur shell/cli_parity_options.spur shell/cli_validate.spur shell/emit_targets.spur shell/target_registry.spur stdlib/args stdlib/toml stdlib/compress stdlib/archive stdlib/path -name "*.spur" ! -name "*_tests.spur" ! -path "backends/llvm/*_verify.spur" -print | LC_ALL=C sort)
deps=()
while IFS= read -r path; do
  [[ -n $path ]] && deps+=("$path")
done <<< "$deps_list"
((${#deps[@]} > 0)) || { echo "FAIL: no ratchet dependency sources found" >&2; exit 1; }
./build/spur3 test --native --filter shell::native_ratchets_tests:: "${deps[@]}" shell/native_ratchets_tests.spur shell/native_ratchets_abi_tests.spur shell/native_hygiene_ratchets_tests.spur shell/native_seam_ratchets_tests.spur

echo "=== Pure-SPUR AST style & naming checker ==="
bash tests/ci/run_style_check.sh ./build/spur3

echo "=== Differential parity and fuzz suite ==="
./build/spur3 build --entry tests::parity::runner::main \
  tests/parity/run_parity.spur tests/parity/parity_*.spur \
  -o "${RUNNER_TEMP:-/tmp}/spur_parity_runner"
PARITY_COMPILER=./build/spur3 "${RUNNER_TEMP:-/tmp}/spur_parity_runner"

echo "=== List reads against the runtime calls they replace ==="
SPUR_COMPILER=./build/spur3 SPUR_SANITIZE=1 ./build/spur3 test --native --filter tests::native::list_reads:: \
  kernels/utf8.spur util/text.spur util/text_helpers.spur util/intern.spur util/text_index.spur \
  tests/fibers/host_files.spur tests/fibers/host_process.spur \
  tests/fibers/runtime_objects.spur tests/fibers/sanitizer_harness.spur \
  tests/native/list_reads.spur

echo "=== Example program ==="
./build/spur3 fmt --check examples/*.spur
./build/spur3 check examples/*.spur
./build/spur3 check --stdlib=stdlib docs/patterns/*.spur
./build/spur3 test examples/*.spur
./build/spur3 build examples/hello_spur.spur -o "$RUNNER_TEMP/test_hello"
(rc=0; "$RUNNER_TEMP/test_hello" || rc=$?; test "$rc" -eq 188)
./build/spur3 build --release examples/hello_spur.spur -o "$RUNNER_TEMP/test_hello_rel"
(rc=0; "$RUNNER_TEMP/test_hello_rel" || rc=$?; test "$rc" -eq 188)
./build/spur3 test --native examples/hello_spur.spur

echo "=== Freestanding bare-metal Thumb gate ==="
./build/spur3 build --no-runtime --release --target thumbv7em-none-eabihf \
  runtime/spur/bump_allocator.spur runtime/spur/stack_buffer.spur runtime/spur/byte_slice.spur \
  -o /tmp/spur_freestanding_thumb.o
if nm -u /tmp/spur_freestanding_thumb.o | grep -q spur_runtime_; then
  echo "FAIL: unexpected spur_runtime_* undefined symbols in freestanding thumb object" >&2
  nm -u /tmp/spur_freestanding_thumb.o | grep spur_runtime_ >&2
  exit 1
fi
