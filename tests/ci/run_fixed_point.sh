#!/usr/bin/env bash
# Stage-2 CI fixed-point verification: build spur4 from spur3 and assert byte identity.
set -euo pipefail

extra_flags=()
if [[ "${SPUR_BOOTSTRAP_FAST:-0}" == "1" ]]; then
  extra_flags=(--opt-level -O1 --no-lto)
fi

chmod +x build/spur3
bash tests/bootstrap/bootstrap.sh --fixed-point --skip-rungs "${extra_flags[@]+"${extra_flags[@]}"}" --seed build/spur3
mkdir -p warm-seed
cp build/spur3 warm-seed/spur3
