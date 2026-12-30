#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR/../.."

# Locate a host `spur3` binary to compile the pure-SPUR oracle harness.
HOST_SPUR=""
NEXT_IS_COMPILER=0
for arg in "$@"; do
  if [ "$NEXT_IS_COMPILER" -eq 1 ]; then
    NEXT_IS_COMPILER=0
    if [ -x "$arg" ] && [ -f "$arg" ]; then
      HOST_SPUR="$arg"
      break
    fi
    continue
  fi
  case "$arg" in
    --compiler)
      NEXT_IS_COMPILER=1
      ;;
    --compiler=*)
      candidate="${arg#--compiler=}"
      if [ -x "$candidate" ] && [ -f "$candidate" ]; then
        HOST_SPUR="$candidate"
        break
      fi
      ;;
    -*)
      ;;
    *)
      if [ -x "$arg" ] && [ -f "$arg" ]; then
        HOST_SPUR="$arg"
        break
      fi
      ;;
  esac
done

if [ -z "$HOST_SPUR" ]; then
  if [ -n "${SPUR3_BIN:-}" ] && command -v "$SPUR3_BIN" >/dev/null 2>&1; then
    HOST_SPUR="$(command -v "$SPUR3_BIN")"
  elif command -v spur3 >/dev/null 2>&1; then
    HOST_SPUR="$(command -v spur3)"
  elif [ -x "$HOME/.local/bin/spur3" ]; then
    HOST_SPUR="$HOME/.local/bin/spur3"
  elif [ -x "./build/spur3" ]; then
    HOST_SPUR="./build/spur3"
  else
    echo "cannot find spur3: put it on PATH or in ~/.local/bin, or set SPUR3_BIN" >&2
    exit 1
  fi
fi

HARNESS_FILES=(
  tests/oracle/harness/oracle_text.spur
  tests/oracle/harness/oracle_host.spur
  tests/oracle/harness/oracle_parser.spur
  tests/oracle/harness/oracle_wasm.spur
  tests/oracle/harness/oracle_prove.spur
  tests/oracle/harness/oracle_evaluator.spur
  tests/oracle/harness/stage1_oracle.spur
  tests/oracle/harness/oracle_runner.spur
)

if command -v sha256sum >/dev/null 2>&1; then
  HASH_CMD=(sha256sum)
elif command -v shasum >/dev/null 2>&1; then
  HASH_CMD=(shasum -a 256)
elif command -v openssl >/dev/null 2>&1; then
  HASH_CMD=(openssl dgst -sha256 -r)
else
  echo "error: no SHA-256 tool found (need sha256sum, shasum, or openssl)" >&2
  exit 1
fi

CACHE_KEY="$(cat "$HOST_SPUR" "${HARNESS_FILES[@]}" | "${HASH_CMD[@]}" | awk '{print $1}')"
if [ -z "$CACHE_KEY" ] || [ "${#CACHE_KEY}" -lt 32 ]; then
  echo "error: failed to compute SHA-256 cache key for oracle harness" >&2
  exit 1
fi

CACHE_DIR="${TMPDIR:-/tmp}/spur_oracle_cache"
mkdir -p "$CACHE_DIR"
ORACLE_BIN="$CACHE_DIR/oracle_runner_${CACHE_KEY}"

if [ ! -x "$ORACLE_BIN" ]; then
  TMP_BIN="${ORACLE_BIN}.$$"
  "$HOST_SPUR" build --entry tests::oracle::harness::main "${HARNESS_FILES[@]}" -o "$TMP_BIN" >/dev/null
  mv -f "$TMP_BIN" "$ORACLE_BIN"
fi

export SPUR_ORACLE_ARGC="$#"
index=0
for arg in "$@"; do
  export "SPUR_ORACLE_ARG_${index}=${arg}"
  index=$((index + 1))
done

exec "$ORACLE_BIN"
