#!/usr/bin/env bash
set -euo pipefail

group=${1:?usage: run_lean_ci.sh <mvs_cow|pool_conc|effects_types|mir_elide>}
case "$group" in
  mvs_cow)
    bash tests/oracle/check_lean_strict.sh --require-theorems placeAccessRules,decidePlaceAccess kernels/mvs.spur
    bash tests/oracle/check_lean_strict.sh kernels/cow.spur
    ;;
  pool_conc)
    bash tests/oracle/check_lean_strict.sh kernels/pool.spur kernels/conc.spur
    ;;
  effects_types)
    bash tests/oracle/check_lean_strict.sh kernels/effects.spur kernels/types.spur \
      proofs/Spur/Phase1/CryptoSecret.lean \
      proofs/Spur/Phase1/ClosuresModel.lean \
      proofs/Spur/Phase1/ClosuresCancel.lean \
      proofs/Spur/Phase1/CancelSafety.lean \
      proofs/Spur/HotSwap/State.lean \
      proofs/Spur/HotSwap/Calls.lean \
      proofs/Spur/HotSwap/Swap.lean \
      proofs/Spur/HotSwap/Steps.lean \
      proofs/Spur/HotSwap/CallProof.lean \
      proofs/Spur/HotSwap/SwapProof.lean \
      proofs/Spur/HotSwap/RollbackProof.lean \
      proofs/Spur/HotSwap/RetireProof.lean \
      proofs/Spur/HotSwap/Safety.lean \
      proofs/Spur/HotSwap/Examples.lean \
      proofs/Spur/HotSwap.lean \
      proofs/Spur.lean
    ;;
  mir_elide)
    bash tests/oracle/check_lean_strict.sh kernels/mir_verify.spur kernels/elide.spur kernels/thinning.spur \
      kernels/signed_count.spur kernels/parallel_tree.spur \
      proofs/Spur/Simd/Lanes.lean \
      proofs/Spur/Simd/SwarScalar.lean \
      proofs/Spur/Simd/SwarAdd.lean \
      proofs/Spur/Simd/Arithmetic.lean \
      proofs/Spur/Simd/Reductions.lean \
      proofs/Spur/SimdEquivalence.lean
    ;;
  *)
    echo "unknown Lean CI shard: $group" >&2
    exit 2
    ;;
esac
