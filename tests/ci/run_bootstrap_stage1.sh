#!/usr/bin/env bash
# Stage-1 CI bootstrap: try warm main seed first, fall back to pinned seed with --fast-stage1.
set -euo pipefail

if [[ -x warm-seed/spur3 ]] && bash tests/bootstrap/bootstrap.sh --stage1-only --seed warm-seed/spur3; then
  echo "Warm cached main spur3 seed succeeded (1-stage fast path)"
else
  if [[ -x warm-seed/spur3 ]]; then
    echo "Warm cached seed failed; cleaning build/ and retrying with pinned seed (--fast-stage1 --stage1-only)"
  fi
  rm -rf build
  bash tests/bootstrap/bootstrap.sh --fast-stage1 --stage1-only --seed "$SPUR3_SEED"
fi
