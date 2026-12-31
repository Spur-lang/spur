#!/usr/bin/env bash
# Fast zero-Python WASM binary size, section profiler, and zero-leak gate.
# Usage: bash tests/ci/check_wasm_sizes.sh [/path/to/spur3]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROFILER="$SCRIPT_DIR/wasm_size_report.mjs"

resolve_spur3() {
  if [[ -n "${1:-}" ]]; then
    if [[ ! -x "$1" ]]; then
      echo "FAIL: SPUR compiler not executable: $1" >&2
      return 1
    fi
    printf '%s\n' "$1"
    return 0
  fi
  if [[ -n "${SPUR3:-}" ]]; then
    if [[ ! -x "$SPUR3" ]]; then
      echo "FAIL: SPUR3 compiler not executable: $SPUR3" >&2
      return 1
    fi
    printf '%s\n' "$SPUR3"
    return 0
  fi
  for candidate in "$REPO_ROOT/build/spur3" "$REPO_ROOT/seed/spur3"; do
    if [[ -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  for cmd in spur3 spur; do
    if command -v "$cmd" >/dev/null 2>&1; then
      command -v "$cmd"
      return 0
    fi
  done
  echo "FAIL: spur3 compiler not found (pass path as \$1, set SPUR3, or put spur3 on PATH)" >&2
  return 1
}

if ! command -v node >/dev/null 2>&1; then
  echo "FAIL: node is required for WASM section profiling and leak verification" >&2
  exit 1
fi
if [[ ! -f "$PROFILER" ]]; then
  echo "FAIL: missing profiler script: $PROFILER" >&2
  exit 1
fi

SPUR3_BIN="$(resolve_spur3 "${1:-}")"
WASM_LEDGER_MAX_BYTES="${WASM_LEDGER_MAX_BYTES:-4096}"
WASM_SITE_MAX_BYTES="${WASM_SITE_MAX_BYTES:-131072}"

work="$(mktemp -d "${TMPDIR:-/tmp}/spur_wasm_sizes.XXXXXX")"
trap 'rm -rf "$work"' EXIT

report_args=()

# 1. Tiny pure-verified micro-kernel: clamped_ledger.spur
ledger_src="$REPO_ROOT/examples/sixty_second_demo/clamped_ledger.spur"
if [[ ! -f "$ledger_src" ]]; then
  echo "FAIL: missing benchmark source: $ledger_src" >&2
  exit 1
fi
"$SPUR3_BIN" build --target wasm --release --size \
  -o "$work/clamped_ledger.wasm" "$ledger_src"
report_args+=(--target "clamped_ledger|$work/clamped_ledger.wasm|$WASM_LEDGER_MAX_BYTES|validate")

# 2. Medium interactive UI app: website/app/ -> spur_site.wasm
site_srcs=()
for f in "$REPO_ROOT"/website/app/*.spur; do
  [[ -f "$f" ]] || continue
  case "$(basename "$f")" in
    *_tests.spur|*_test.spur|tests.spur) continue ;;
  esac
  site_srcs+=("$f")
done
if [[ "${#site_srcs[@]}" -eq 0 ]]; then
  echo "FAIL: no Spur sources found under $REPO_ROOT/website/app/" >&2
  exit 1
fi
"$SPUR3_BIN" build --target wasm --release --size \
  -o "$work/spur_site.wasm" "${site_srcs[@]}"
report_args+=(--target "spur_site|$work/spur_site.wasm|$WASM_SITE_MAX_BYTES|site-boot")

# 3. Optional spur-ui counter_app.spur benchmark (skipped gracefully if absent in CI)
ui_dir="${SPUR_UI_DIR-$REPO_ROOT/../spur-ui}"
counter_src="${ui_dir}/examples/counter_app.spur"
if [[ -n "$ui_dir" && -f "$counter_src" && -d "$ui_dir/src/ui" ]]; then
  ui_lib=()
  for f in "$ui_dir"/src/ui/*.spur; do
    [[ -f "$f" ]] || continue
    case "$(basename "$f")" in
      *_tests.spur|*_test.spur|tests.spur) continue ;;
    esac
    ui_lib+=("$f")
  done
  if [[ "${#ui_lib[@]}" -gt 0 ]]; then
    "$SPUR3_BIN" build --target wasm --release --size \
      --stdlib="$REPO_ROOT/stdlib" \
      --entry examples::counter::spurAppInit \
      --entry examples::counter::spurAppEvent \
      -o "$work/counter_app.wasm" "${ui_lib[@]}" "$counter_src"
    report_args+=(--target "counter_app|$work/counter_app.wasm|0|validate")
  fi
else
  echo "[info] Optional benchmark skipped (not found: ${counter_src})"
fi

node "$PROFILER" "${report_args[@]}"
