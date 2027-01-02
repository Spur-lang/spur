#!/usr/bin/env bash
# Fast idempotent installer for LLVM host tools (clang and optionally lld) on Debian/Ubuntu CI runners.
set -euo pipefail

need_lld=true
case "${1:-}" in
  "") ;;
  --clang-only) need_lld=false ;;
  *)
    echo "usage: ensure_llvm_tools.sh [--clang-only]" >&2
    exit 2
    ;;
esac

missing=()
command -v clang >/dev/null 2>&1 || missing+=(clang)
if $need_lld; then
  command -v ld.lld >/dev/null 2>&1 || missing+=(lld)
fi

if ((${#missing[@]} == 0)); then
  exit 0
fi

sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends "${missing[@]}"
