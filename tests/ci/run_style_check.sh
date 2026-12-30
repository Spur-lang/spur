#!/usr/bin/env bash
set -euo pipefail

compiler=${1:-./build/spur3}
style_deps_list=$(find types kernels util diag frontend/flat -name "*.spur" ! -name "*_tests.spur" ! -name "recorded_syntax.spur" ! -name "record_kit.spur" ! -name "test_kit.spur" -print | LC_ALL=C sort)
style_deps=()
while IFS= read -r path; do
  [[ -n $path ]] && style_deps+=("$path")
done <<< "$style_deps_list"
((${#style_deps[@]} > 0)) || { echo "FAIL: no style checker dependency sources found" >&2; exit 1; }
"$compiler" test --native --filter shell::native_style_tests:: "${style_deps[@]}" shell/native_style_tests.spur
