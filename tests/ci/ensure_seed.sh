#!/usr/bin/env bash
set -euo pipefail

mkdir -p "$(dirname "$SPUR3_SEED")"
if ! echo "$SPUR3_SEED_SHA256  $SPUR3_SEED" | sha256sum --check --strict - >/dev/null 2>&1; then
  curl -fsSL --retry 3 -o "$SPUR3_SEED" "$SPUR3_SEED_URL"
  echo "$SPUR3_SEED_SHA256  $SPUR3_SEED" | sha256sum --check --strict -
fi
chmod +x "$SPUR3_SEED"
