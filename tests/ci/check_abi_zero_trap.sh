#!/usr/bin/env bash
set -euo pipefail

host_triple=$(clang -x c -S -emit-llvm -o - - </dev/null | awk -F'"' '/^target triple =/ { print $2 }')
for abi in slab glue fiber containers fiber_ctx channel scope reactor values slots; do
  "$SPUR3_SEED" emit llvm --elide-proved --triple "$host_triple" \
    "runtime/spur/${abi}_abi.spur" -o "$RUNNER_TEMP/spur_runtime_${abi}_spur.ll"
  if grep -qE 'call .*@(spur_runtime_has_arith_error|spur_runtime_set_trap)' "$RUNNER_TEMP/spur_runtime_${abi}_spur.ll"; then
    echo "FAIL: spur_runtime_${abi}_spur.ll contains trap references" >&2
    exit 1
  fi
done
