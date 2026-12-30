#!/usr/bin/env bash
set -euo pipefail

export ASAN_OPTIONS=detect_leaks=1
export SPUR_SANITIZER_CACHE_DIR="${SPUR_SANITIZER_CACHE_DIR:-$HOME/.cache/spur-sanitizers}"

echo "=== Pure-SPUR runtime tests (native + ASan+UBSan+LSan and TSan) ==="
./build/spur3 test --native --filter runtime::spur::rt_ \
  stdlib/concurrent/types.spur stdlib/concurrent/ffi.spur stdlib/concurrent/scope.spur \
  stdlib/concurrent/channel.spur stdlib/concurrent/language.spur \
  stdlib/net/types.spur stdlib/net/ffi.spur stdlib/net/tcp.spur stdlib/net/udp.spur \
  tests/runtime/runtime_strings_tests.spur tests/runtime/runtime_collections_tests.spur \
  tests/runtime/runtime_values_extra_tests.spur tests/runtime/runtime_fibers_tests.spur \
  tests/runtime/runtime_os_tests.spur

SPUR_COMPILER=./build/spur3 ./build/spur3 test --native --filter tests::runtime::run_sanitizers:: \
  kernels/utf8.spur util/text.spur util/text_helpers.spur util/intern.spur util/text_index.spur \
  tests/fibers/host_files.spur tests/fibers/host_process.spur \
  tests/fibers/runtime_objects.spur tests/fibers/sanitizer_harness.spur \
  tests/runtime/run_sanitizers.spur
