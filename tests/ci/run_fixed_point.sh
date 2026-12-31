#!/usr/bin/env bash
# Stage-2 CI fixed-point verification: build spur4 from spur3 and assert byte identity.
set -euo pipefail

chmod +x build/spur3
bash tests/bootstrap/bootstrap.sh --fixed-point --skip-rungs --seed build/spur3
mkdir -p warm-seed
cp build/spur3 warm-seed/spur3
