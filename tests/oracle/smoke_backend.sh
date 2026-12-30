#!/usr/bin/env bash
set -euo pipefail
export PATH="${HOME:-}/.cargo/bin:${HOME:-}/.local/bin:${HOME:-}/.local/jdk-21/bin:$PATH"
if [[ -z ${SPUR3_BIN:-} ]]; then
  SPUR3_BIN="${HOME:-}/.local/bin/spur3"
  [[ -x $SPUR3_BIN ]] || SPUR3_BIN=$(command -v spur3 || true)
fi
if ! command -v "$SPUR3_BIN" >/dev/null; then
  echo "cannot find spur3: install it at ~/.local/bin/spur3 or set SPUR3_BIN" >&2
  exit 1
fi
KIND="${1:-}"
TMP=$(mktemp -d /tmp/spur_smoke_XXXXXX)
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/prog.spur" <<'SPUR'
function add(left: Int, right: Int) returns Int
do
  return left + right
end

function main() returns Int
do
  return add(19, 23)
end
SPUR

cat > "$TMP/shader.spur" <<'SPUR'
function shade(value: Int32) returns Int32
do
  return value + 1
end
SPUR

case "$KIND" in
  text)
    "$SPUR3_BIN" emit c "$TMP/prog.spur" -o "$TMP/prog.c"
    clang -std=c11 -Wall -Wextra -Werror -c "$TMP/prog.c" -o "$TMP/prog.o"
    echo "PASS smoke_text: C11 (-Wall -Wextra -Werror)"
    ;;
  wasm)
    # This program prints nothing, so printing from Wasm is not covered here.
    "$SPUR3_BIN" emit wasm "$TMP/prog.spur" -o "$TMP/prog.wasm"
    node -e 'const fs=require("fs"); if (!WebAssembly.validate(fs.readFileSync(process.argv[1]))) process.exit(1);' "$TMP/prog.wasm"
    echo "PASS smoke_wasm: WebAssembly.validate ok"
    ;;
  devices)
    "$SPUR3_BIN" emit wgsl "$TMP/shader.spur" -o "$TMP/shader.wgsl"
    naga "$TMP/shader.wgsl" >/dev/null
    "$SPUR3_BIN" emit glsl "$TMP/shader.spur" -o "$TMP/shader.glsl"
    grep -q "^#version 300 es$" "$TMP/shader.glsl"
    echo "PASS smoke_devices: WGSL (naga) + GLSL ES 3.00"
    ;;
  *)
    echo "usage: smoke_backend.sh text|wasm|devices" >&2
    exit 2
    ;;
esac
