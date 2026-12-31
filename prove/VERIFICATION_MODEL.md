# SPUR Verification & Prover Pipeline Model

SPUR verifies contracts, refinements, arithmetic safety, and check elision through a fail-closed, tiered proof pipeline that never silently drops an unproved obligation or trusts unchecked `$raw.*` operations.

```text
  Typed Program
      │
      ▼  prove/fir_prepare.spur                      (fail-closed FIR preparation + refined field assumptions)
      ▼  ir/refinement_keys.spur                     (dense typed RefinementSiteKey / canonical origin IDs)
      ▼  --solver auto|tier0|z3|bitwuzla|cross|lean  (tiered obligation discharge + HMAC proof cache)
      ▼  prove/elision_index.spur                    (single-pass OriginBucketTable summary)
      ▼  prove/elision_raw_certs.spur                (per-site CertifiedRawTable -> ir/verify_raw_certs.spur)
```

---

## 1. Fail-Closed FIR Preparation & Typed Refinement Keys

- **Fail-closed formal FIR preparation (`prove/fir_prepare.spur`, `prove/source_verify.spur`):**
  - Lowers checked routines into Formal IR (`types/fir.spur`) and injects refined record/choice field predicates (`prove/refined_params.spur`, `prove/refined_fields.spur`) and function-type contracts (`prove/fn_contracts.spur`).
  - Any unsupported construct or undischarged site remains explicitly open and fails verification rather than being silently assumed true.
- **Dense typed refinement site IDs (`ir/refinement_keys.spur`):**
  - Assigns canonical structured keys via `RefinementRole` (`RefinementParameter`, `RefinementResult`, `RefinementCast`, `RefinementField`, `RefinementVariantPayload`) and `RefinementSiteKey`.
  - Renders stable origin strings via `refinementOrigin`, `fieldRefinementOrigin`, and `variantRefinementOrigin`, eliminating fragile ad-hoc string matching between lowering, proving, and elision.

---

## 2. Tiered Solvers & Single-Pass Indexed Elision

- **Supported solver modes (`--solver auto|tier0|z3|bitwuzla|cross|lean`):**
  - **`tier0`:** Fast local interval, constant, and structural discharge (`prove/tier0_intervals.spur`, `prove/entail.spur`).
  - **`z3` / `bitwuzla` / `cross`:** External SMT-LIB discharge via Z3, Bitwuzla, or dual-solver cross-checking (`prove/solver_schedule.spur`) for arithmetic, bitvector, and refinement obligations.
  - **`lean`:** External Lean 4 kernel proofs (`0 sorry`, standard axioms only, zero `native_decide`).
  - **`auto`:** Escalates cleanly across tiers with HMAC proof caching (`prove/cache.spur`, `prove/hmac.spur`).
  - **Strict solver allowlist:** Unrecognized `--solver` names are rejected fail-closed; `spur3 prove` never spawns an external solver unless `--solver` selects one, and open obligations exit non-zero.
- **Single-pass indexed elision (`prove/elision_index.spur`, `prove/elision.spur`):**
  - Aggregates FIR verdicts in one linear pass into `OriginBucketTable` (`MirNameIndex<Int>` -> `List<OriginSummary>` tracking `certifiedCount` and `hasUnproved`).
  - Feeds the Lean-proved fail-closed gate (`kernels/elide.spur`) before `ir/elide_apply.spur` rewrites a checked operation into `$raw.*`.

---

## 3. Per-Site Raw Certificates (`CertifiedRawTable`)

- **Prover-emitted certificates (`prove/elision_raw_certs.spur`):**
  - Every elided site emits an explicit per-site certificate keyed by `(functionName, statementIndex, expressionOrdinal, symbol)` into a `CertifiedRawTable` (`ir/verify_raw_certs.spur`).
- **IR boundary enforcement (`ir/verify_raw.spur`, `ir/native_pipeline.spur`):**
  - `verifyNativeRoutineCertified` rejects any unguarded `$raw.*` operation not authorized in `CertifiedRawTable` whenever verification is enabled (`VerifyStandard` / `VerifyStrict`; skipped only when explicitly disabled via `VerifyDisabled`).

---

## 4. Bounded Lean 4 Microkernels vs. Live Compiler & Runtime

- **Verified microkernels (`kernels/*.spur`):** 20 pure (`effects none`), standalone modules proved in Lean 4 (`0 sorry`, standard axioms only) plus 6 Quint `--mbt`/`--replay` state-machine models.
- **Two distinct roles — do not conflate them during audits:**
  - *Wired decision kernels* (`kernels/arith.spur`, `effects.spur`, `elide.spur`, `types.spur`, `mir_verify.spur`, `thinning.spur`, `signed_count.spur`, `parallel_tree.spur`) are imported and executed directly by the compiler or stdlib.
  - *Bounded finite-state proof models* (2-slot `kernels/pool.spur`, 4-slot `kernels/intern.spur`, non-atomic 2-worker `kernels/fiber_mem.spur` / `kernels/sched.spur`) verify protocol invariants exhaustively and are **not** production capacity limits or replacements for `runtime/spur/`.

---

## 5. Cache & Audit Discipline

| Topic | Rule |
| --- | --- |
| **Proof cache invalidation** | Any change to `prove/` or solver scripts that can alter a verdict must bump `prover` in `shell/native_prove.spur::solverHost`. |
| **Cold blind audits** | Pass `--no-cache` to bypass `SPUR_CACHE_DIR=~/.cache/spur` when auditing prover soundness. |
| **Local IR optimizations** | Before flagging an IR optimization as ad-hoc, check whether it delegates to a Lean-proved kernel (e.g., `ir/opt_ranges.spur` -> `kernels::arith`). |
