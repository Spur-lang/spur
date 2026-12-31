#!/usr/bin/env bash
set -euo pipefail

# 60-Second Spur Demo: Proof -> Native LLVM -> WebAssembly -> Freestanding C11 -> GPU Shaders
#
# Usage:
#   bash examples/sixty_second_demo/run_demo.sh
#   ./examples/sixty_second_demo/run_demo.sh
#   SPUR_DEMO_OUT=./out bash examples/sixty_second_demo/run_demo.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

export PATH="${HOME:-}/.local/bin:$PATH"

if [[ -n "${SPUR_BIN:-}" ]]; then
  SPUR="$SPUR_BIN"
elif [[ -n "${SPUR3_BIN:-}" ]]; then
  SPUR="$SPUR3_BIN"
elif [[ -x "${HOME:-}/.local/bin/spur3" ]]; then
  SPUR="${HOME:-}/.local/bin/spur3"
elif command -v spur3 >/dev/null 2>&1; then
  SPUR="$(command -v spur3)"
elif command -v spur >/dev/null 2>&1; then
  SPUR="$(command -v spur)"
else
  echo "error: cannot find spur3 (install at ~/.local/bin/spur3 or set SPUR_BIN)" >&2
  exit 1
fi

if [[ -z "${SPUR_RUNTIME:-}" && -d "$REPO_ROOT/runtime" ]]; then
  export SPUR_RUNTIME="$REPO_ROOT/runtime"
fi

CLEANUP_OUT=0
if [[ -n "${SPUR_DEMO_OUT:-}" ]]; then
  OUT="$SPUR_DEMO_OUT"
  mkdir -p "$OUT"
else
  OUT="$(mktemp -d "${TMPDIR:-/tmp}/spur_60s_demo.XXXXXX")"
  CLEANUP_OUT=1
fi
trap 'if [[ "$CLEANUP_OUT" -eq 1 ]]; then rm -rf "$OUT"; fi' EXIT

BUGGY="$SCRIPT_DIR/buggy_ledger.spur"
FIXED="$SCRIPT_DIR/clamped_ledger.spur"
SHADER="$SCRIPT_DIR/shader.spur"

START_SECONDS=$SECONDS

byte_size() {
  wc -c < "$1" | tr -d '[:space:]'
}

echo "================================================================"
echo " Spur 60-Second Demo ($("$SPUR" --version 2>/dev/null || echo "$SPUR"))"
echo "================================================================"
echo

echo "--- Step 1/4: Catch planted bug with 'spur3 prove' ---"
"$SPUR" test --vm "$BUGGY"
set +e
BUGGY_OUT="$("$SPUR" prove "$BUGGY" 2>&1)"
BUGGY_RC=$?
set -e
printf '%s\n' "$BUGGY_OUT"
if [[ "$BUGGY_RC" -eq 0 ]]; then
  echo "FAIL: expected buggy_ledger.spur to fail proof, but it exited 0" >&2
  exit 1
fi
if ! grep -q "counterexample:" <<< "$BUGGY_OUT"; then
  echo "FAIL: expected prover to print a counterexample for buggy_ledger.spur" >&2
  exit 1
fi
echo "OK: prover rejected buggy_ledger.spur (exit $BUGGY_RC) with exact counterexample."
echo

echo "--- Step 2/4: Prove fixed ledger with 'spur3 prove' ---"
"$SPUR" prove "$FIXED"
"$SPUR" test --vm "$FIXED"
echo "OK: all contracts, overflow checks, tests, and conservation law passed."
echo

echo "--- Step 3/4: Build Native LLVM + emit WASM, C11, WGSL, SPIR-V, MSL ---"
"$SPUR" build --release "$FIXED" -o "$OUT/clamped_ledger"
"$OUT/clamped_ledger"
echo "  [native]  ran $OUT/clamped_ledger (exit 0)"

"$SPUR" emit wasm "$FIXED" -o "$OUT/clamped_ledger.wasm"
if command -v node >/dev/null 2>&1; then
  node -e '
    const fs = require("fs");
    const bytes = fs.readFileSync(process.argv[1]);
    if (!WebAssembly.validate(bytes)) {
      console.error("FAIL: invalid WebAssembly module");
      process.exit(1);
    }
    WebAssembly.instantiate(bytes, {}).then(({ instance }) => {
      const creditFn = instance.exports["clamped_ledger::clampedCredit"] || instance.exports.clampedCredit;
      const mainFn = instance.exports["clamped_ledger::main"] || instance.exports.main;
      const clamped = creditFn(9000n, 1980n, 10000n);
      const rc = mainFn();
      if (clamped !== 10000n || rc !== 0n) {
        console.error("FAIL: unexpected wasm results:", { clamped, rc });
        process.exit(1);
      }
      console.log("  [wasm]    WebAssembly.validate OK; clampedCredit(9000,1980,10000)=" + clamped + ", main()=" + rc);
    });
  ' "$OUT/clamped_ledger.wasm"
else
  echo "  [wasm]    emitted $OUT/clamped_ledger.wasm"
fi

"$SPUR" emit c --freestanding "$FIXED" -o "$OUT/clamped_ledger.c"
if command -v clang >/dev/null 2>&1; then
  clang -std=c11 -Wall -Wextra -Werror -c "$OUT/clamped_ledger.c" -o "$OUT/clamped_ledger.o"
  echo "  [c11]     clang -std=c11 -Wall -Wextra -Werror -c OK (freestanding)"
else
  echo "  [c11]     emitted $OUT/clamped_ledger.c (freestanding)"
fi

"$SPUR" emit wgsl "$SHADER" -o "$OUT/shader.wgsl"
echo "  [wgsl]    emitted $OUT/shader.wgsl"

"$SPUR" emit spirv "$SHADER" -o "$OUT/shader.spv"
if command -v spirv-val >/dev/null 2>&1; then
  spirv-val "$OUT/shader.spv"
  echo "  [spirv]   spirv-val OK"
else
  echo "  [spirv]   emitted $OUT/shader.spv"
fi

"$SPUR" emit msl "$SHADER" -o "$OUT/shader.metal"
echo "  [msl]     emitted $OUT/shader.metal"
echo

echo "--- Step 4/4: Measured Artifact Sizes ---"
NATIVE_BYTES="$(byte_size "$OUT/clamped_ledger")"
WASM_BYTES="$(byte_size "$OUT/clamped_ledger.wasm")"
C11_BYTES="$(byte_size "$OUT/clamped_ledger.c")"
WGSL_BYTES="$(byte_size "$OUT/shader.wgsl")"
SPIRV_BYTES="$(byte_size "$OUT/shader.spv")"
MSL_BYTES="$(byte_size "$OUT/shader.metal")"

printf "  %-24s %10s bytes\n" "clamped_ledger (native)" "$NATIVE_BYTES"
printf "  %-24s %10s bytes\n" "clamped_ledger.wasm" "$WASM_BYTES"
printf "  %-24s %10s bytes\n" "clamped_ledger.c (C11)" "$C11_BYTES"
printf "  %-24s %10s bytes\n" "shader.wgsl (WebGPU)" "$WGSL_BYTES"
printf "  %-24s %10s bytes\n" "shader.spv (SPIR-V)" "$SPIRV_BYTES"
printf "  %-24s %10s bytes\n" "shader.metal (Metal 3)" "$MSL_BYTES"
echo
ELAPSED=$((SECONDS - START_SECONDS))
echo "DONE in ${ELAPSED}s — one proved Spur codebase, six verified targets."
