# SPUR Execution Roadmap & Milestone Ledger

> **Current Status:** Stage 0 (`spur0` in [`Spur-lang/spur-bootstrap`](https://github.com/Spur-lang/spur-bootstrap)) is retired to cold-bootstrap duty. Stage 1 (`spur3`, `0.x`) self-hosts to a byte-identical fixed point (`sha256(spur3) == sha256(spur4)`) on a **pure-Spur core runtime** (`runtime/spur/`: allocator, CoW, fibers, epoll/kqueue/IOCP reactor) paired with **audited Rust crypto/TLS & hosted FFI shims** (`runtime/stdlib_ffi/`, being reduced to crypto/TLS-only). Waves 0–6, post-bootstrap milestones (`D1`–`D16`), **Phase 0 Central Seams**, **Wave 1 (all 7 lanes)**, **Wave 2 (all 4 lanes)**, and **Architecture Policies, Brand & Governance** are shipped and verified.
>
> **Companion Docs:** [`TENETS.md`](./TENETS.md) (4-question feature gate) · [`ZONES.md`](./ZONES.md) (architectural zones & sealed visibility) · [`BACKEND_MATRIX.md`](./BACKEND_MATRIX.md) (per-backend capability matrix) · [`MATH_POWERHOUSE.md`](./language/MATH_POWERHOUSE.md) (21-superpower Math-Native Systems roadmap) · [`CERTIFICATION_VISION.md`](./language/CERTIFICATION_VISION.md) (whole-system verification & `spur-cert/` blueprint) · [`FEATURE_COMPLETE_PLAN.md`](./FEATURE_COMPLETE_PLAN.md) · [`GPU_ARCHITECTURE_PLAN.md`](./GPU_ARCHITECTURE_PLAN.md) · [`AUDIT_GUIDE.md`](./AUDIT_GUIDE.md)

---

## Remaining / Future Roadmap (`[ ]`)

### Narrow SPUR v2.0 Residuals

- [ ] **Shrink `runtime/stdlib_ffi/` to crypto/TLS-only**
  - Migrate remaining hosted durable FS and IPC/process shims from Rust into pure Spur under `runtime/spur/` (`stdlib/os`, `stdlib/time`, and `stdlib/log` are already migrated) so `runtime/stdlib_ffi/` carries only audited cryptography and TLS.
- [ ] **Extended collections (`Set<T>`, `Queue<T>`, `Pool<T>`) on C11 `--heap`** *(residual D1)*
  - Add `Set<T>`, `Queue<T>`, and `Pool<T>` lowering on hosted/heap C11 (Native LLVM, VM, and WASM ship full `Set`/`Queue`/`Pool`/`Own<T>`/`Secret<Own<T>>`; `List`, `Map<String, V>`, and `Bytes` ship across all executable backends — see [`BACKEND_MATRIX.md`](./BACKEND_MATRIX.md)).
- [ ] **Const-generic `Simd<T, N>` vector syntax** *(residual D9; depends on Wave D0 integer generic parameters — see [`MATH_POWERHOUSE.md`](./language/MATH_POWERHOUSE.md) & [`CERTIFICATION_VISION.md`](./language/CERTIFICATION_VISION.md))*
  - Add parameterized const-generic `Simd<T, N>` syntax beyond fixed `SimdVec*` types (40 pure-kernel Lean 4 SIMD-vs-scalar `BitVec` equivalence proofs are already shipped under Wave 2).
- [ ] **Post-regalloc machine-code `Secret<T>` spill verification** *(residual D5)*
  - Verify machine-code stack spill slots for `Secret<T>` after register allocation, extending existing LLVM IR volatile `@llvm.memset` scrubbing on normal, overwrite, and trap cleanup paths.

### Unshipped Future Tracks (Qualify Against `TENETS.md` Before Promoting)

- [ ] **`B2` — Full Stackless Fiber Rewrite (`effects [suspend]`):** State-machine coroutine lowering for stackless async execution on single-threaded, WASM, and embedded targets without stackful fiber stacks.
- [ ] **`D2` — Data-Center GPU Stack, Memory-Layout Optimization & `spur build --inspect`:** Native LLVM GPU IR backends (`nvptx64`, `amdgcn`), hardware matrix lowering (PTX `mma`/`wgmma`, AMD `MFMA`), async HBM→SRAM pipelining (`cp.async`/TMA), typed multi-GPU collectives (`NCCL`/`RCCL`/`RDMA`), static GPU execution graphs, cross-symbol AoS-to-SoA / scratch-arena fusion, and `spur build --inspect`.
- [ ] **`D3` — Optional PHP 7.4–8.5+ Emitter (`spur emit php`):** Zero-extension pure-PHP checked-integer + 128-bit `Decimal` emitter for strangler-fig / shared-core adoption.
- [ ] **`E1` — Platform-Neutral UI (`Spur-lang/spur-ui`), Keyed DOM / Mobile Hosts & `spur dev`:** Expand [`Spur-lang/spur-ui`](https://github.com/Spur-lang/spur-ui) (`spur::ui::router`, `packages::spur_mobile`) with keyed zero-`innerHTML` browser rendering, `PickFile`/`DownloadBlob`, `spur build --target web --prerender`, zero-Node `spur dev` live-reload server, and PQ-signed industrial HMI `DrawBuf` hosts.
- [ ] **`E3` — Symbol-Store Core Rewrite, `SpurAdapter`/`SpurStore v1` & Epoch-Pinned Hot-Swap:** `SpurAdapter`/`SpurStore v1`/`.spurstore`/`TargetCompat` 17-reason report + ML-DSA-65/SLH-DSA-128s signed symbol certificates with fail-closed revocation, and lock-free epoch-pinned dev hot-swap (backed by `proofs/Spur/HotSwap.lean`).
- [ ] **Ecosystem Ideas:** SPUR millisecond microVM runner (separate repo, KVM/`Hypervisor.framework`/WHPX) and atomic symbol-graph refactors (`rename container`/`namespace`/`symbol`).

---

## Completed (`[x]`)

### Architecture Policies, Brand & Ecosystem Governance

- [x] **Package-Sealed `private` Namespaces & File-Local Top-Level `private`:** Sealed `private` declarations and `private` record fields by owning package origin in `frontend/flat_check/` so external packages cannot reopen a namespace to access private internals, while top-level `private` declarations outside any `namespace` are strictly file-local.
- [x] **`package.spur` Non-Transitive Architectural Zones:** Pure-data `zone` / `subzone` / `match` / `entry` / `allow` policy model and block + TOML parser (`pkg/zone_manifest.spur`, `pkg/package_spur_zones.spur`) with `sealed` closure-escape locks, `opaque`, `allow_tests`, `strict_zones`, and `spur check` / `spur lsp` enforcement — documented in [`docs/ZONES.md`](./ZONES.md).
- [x] **`S4-B` Apollo Brand System, `spur doc` Upgrade & `spur-lang.org`:** Installed the `S4-B` Apollo logo kit, brand guidelines ([`docs/BRAND.md`](./BRAND.md)), and design system tokens ([`docs/DESIGN_SYSTEM.md`](./DESIGN_SYSTEM.md)); upgraded `docgen/` (`spur doc`) and [`spur-lang.org`](https://spur-lang.org) to the responsive Apollo design system.
- [x] **6-Repo Federated CLA Rollout:** Unified Contributor License Agreement ([`CLA.md`](../CLA.md) v1.0) and automated PR signature workflow (`.github/workflows/cla.yml`) rolled out across all 6 `Spur-lang/*` repositories (`spur`, `spur-bootstrap`, `spur-packages`, `spur-gfx`, `spur-ui`, `spur-ai`) plus `sace-dev/sace`.

### Phase 0 — Central Seams

- [x] **Seam 1 — Signed Proof Facts & Thinning Kernel:** `types/facts.spur`, HMAC-SHA256 authenticated `prove/facts_codec.spur`, Lean 4 proved `kernels/thinning.spur` (199 theorems, 0 `sorry`, standard axioms only), and Ratchet 9 (`shell/native_seam_ratchets_tests.spur`).
- [x] **Seam 2 — Ownership Runtime/Resource Tables & Guarantees:** `ir/ownership_runtime_table.spur`, `ir/ownership_resource_table.spur`, and fail-closed transitive `ir/guarantees*.spur` (31/31 tests).
- [x] **Seam 3 — Native Host Interface (`spur_runtime_host_*`):** `runtime/spur/host_interface.spur` providing 15 atomic C-ABI `spur_runtime_host_*` hooks across Linux, macOS, and Windows for deterministic simulation and host virtualization.

### Wave 1 — All 7 Lanes

- [x] **Size Optimization, Total-Function Elision & Direct Ownership:** `--size` (`-Oz` + `-ffunction-sections -fdata-sections` + target dead-stripping, with dead-stripping ON by default for `--release` and `--size`, opt-out via `--no-dead-strip`); Lean-proved `kernels/elide.spur::decideTotal` wired into LLVM `#2`/`#3` attributes and unused trap stripping; direct-ownership fast paths (`TargetLlvm`-gated, container subtype-checked, verified by independent flow-sensitive ownership verifier).
- [x] **`A1` — Multi-Target `--proofs` Check Elision & GPU Bounds Elision:** `spur prove --emit-facts <path>` and multi-target `--proofs <facts> [--elide=certified|smt]` across LLVM, WASM, C11, Web, iOS, and Android, plus live GPU storage/workgroup bounds elision across all 4 GPU shader targets (`wgsl`, `glsl`, `spirv`, `msl`).
- [x] **`C2` — Compile-Time Build-Failing `guarantees` Clauses:** Static transitive call-graph enforcement of `alloc = 0`, `rc = 0`, `locks = 0`, `no_recursion`, `static_scratch <= N`, and `deterministic` across `spur check`, `spur test`, `spur emit`, and `spur build`.
- [x] **`B1` + `EpochWake` — Signed Refcounts & Lock-Free Wait Primitive:** 2-state signed reference counts (`+rc` thread-local / `-rc` atomic shared via `O(Δ)` `mark_shared`; Lean-proved `kernels/signed_count.spur`, 220 theorems / 0 `sorry`; Quint 7/7 planted negative bugs) plus lock-free generational slot-table `EpochWake` (`stdlib/concurrent/epoch_wake.spur`, ASan/UBSan/TSan verified).
- [x] **`D1` + Full WASM Parity & C11 `--heap`:** WASM `pub`/private function demotion, static `rodata` folding (excluding `Secret` values), `--wasm-memory-pages <1..=1024>`, full WASM `Set`/`Queue`/`Pool`/`Own<T>`/`Secret<Own<T>>`, and opt-in `spur emit c --heap` (`spur_cow_rt.h`) preserving zero-`malloc` freestanding C11 by default.
- [x] **Prover, Formal Extraction, Property-Test & CLI Parity:** `--solver bitwuzla|cross`, `--jobs`, `--timeout-ms`; `spur emit lean --prove[=kernel|native] --allow-unproved` with `decreases` and mutual recursion SCCs; `spur emit quint --module --int-domain` (including `--mbt`); `spur test --prop-cases`/`--prop-seed`/`--exhaustive-limit`/`--no-prop-cache` + `.spur-cache/regressions/`; `spur bench [--proofs]`; repeatable `--link` and `--entry`; pure-data `package.spur` + `spur.lock` (`docs/PACKAGES.md`).
- [x] **`E2` + `C1` — SSE, PQ Peer Cert Chains, Math & Hardware Types:** Server-side SSE (`stdlib/http/sse.spur`), post-quantum peer certificate chain validation (now in [`Spur-lang/spur-packages`](https://github.com/Spur-lang/spur-packages) as `spur::tls_pq`), `UInt256`/`Hash256`/`Complex`, plus core hardware types `Char`, `InputRegister<T>` / `must OutputRegister<T>` (`load/store volatile`), and typed `flags`.

### Wave 2 — All 4 Lanes

- [x] **`A2` — Wave 4 Proof-Driven MIR Thinning & Size Ratchets:** `4A` certified variant/`Err` erasure via 1-based `matchOrdinal`, `4B` stack promotion + `TargetLlvm`-gated exclusive CoW, `4C` proved integer narrowing, `4D` bounded constant/policy specialization + capture-safe pure loop fusion; `--no-thinning`, `--report-elision`, `--target wasm --release|--size`, `diff_fuzz_runner --opt-equiv`, and CI `< 2 KB` WASM / `< 1.5 KB` MCU `-Oz` binary-size ratchets.
- [x] **`B3` — Compiler-Certified Deterministic Parallelism:** `stdlib/concurrent/{parallel,parallel_map,parallel_fold}.spur` (`parMapOrdered`, `parMapOrderedResult`, `parFold`, `parFoldCanonical`, `parFoldAssociative`) backed by Lean-proved `kernels/parallel_tree.spur` (243 theorems, 0 `sorry`, standard axioms only), guaranteeing bit-identical 1-vs-N core outputs (even for non-associative IEEE-754 `Float64`) and least-indexed error determinism.
- [x] **`B4` — Zero-Code-Change Native DST Host & Power-Loss Crash Simulator:** `stdlib/dst/{simulation,scheduler,network}.spur` plugged directly into Seam 3 (`spur_runtime_host_*`) plus POSIX-model power-loss filesystem crash simulator (`stdlib/fs/crash_*.spur`) with numeric inode identity and 250+ seeded crash-resilience proofs.
- [x] **Formal Verification Corpus (Lean 4 Metatheory, Quint Planted-Bug Suite & SIMD Proofs):** Lean 4 metatheory (`proofs/Spur/Phase1/{CryptoSecret,CancelSafety}.lean`, `proofs/Spur/HotSwap*.lean` — 54 theorems, 0 `sorry`), 4 sound Quint models + 9/9 planted negative bugs (`spur_direct_own_bug`, `spur_cow_own_*_bug`, `spur_crypto_*_bug`, `spur_cancel_must_bug`), and 40 pure-kernel Lean 4 SIMD-vs-scalar `BitVec` equivalence proofs (`proofs/Spur/Simd*.lean`, 0 `sorry`, standard axioms only).

### Foundation, Self-Hosting Bootstrap (Waves 0–6) & Milestones (`D1`–`D16`)

- [x] **Phase 0 & Waves 1–6 — Contracts, Microkernels & Fixed-Point Self-Hosting:** Locked `docs/spec/`, 20 verified pure `effects none` microkernels (`kernels/`), flat frontend (`frontend/flat*`), Tier-0/Z3/Bitwuzla/Lean prover (`prove/`), pure-Spur core runtime (`runtime/spur/`) + audited Rust crypto/TLS & hosted FFI shims (`runtime/stdlib_ffi/`), 6 backend families (LLVM, VM, WASM/WASI, C11, 4 GPU shader targets, 3 formal extractors), lean 26-subsystem core `stdlib/` (with domain packages in `Spur-lang/spur-{packages,gfx,ui,ai}`), `spur lsp`/`pkg`/`doc`/`repl`, and byte-identical 3-stage bootstrap (`sha256(spur3) == sha256(spur4)`).
- [x] **Ownership, CoW & Concurrency (`D1`, `D5`, `D6`, `D7`, `D10`, `D11`, `D15`, `D16`):** O(1) CoW isolation across executable backends, destructive `match` transfer, native trap-path `Secret<T>` stack zeroization, nested `Own<T>`/`Bytes` containers, `target(glsl)` & direct `spur emit spirv`/`msl`, `spur pkg`, `spur lsp` + `spur doc` + `spur repl`, and `select`-backed `stdlib/concurrent/channel.spur`.
- [x] **Formal Provers & Scaling (`D2`, `D3`, `D4`, `D8`, `D9`, `D12`, `D13`, `D14`):** Automatic entry assumptions for refined record/choice fields, expanded Tier-0 interval narrowing, direct `spur emit quint --mbt`, signed `Int64` & `SimdVec` Lean 4 proofs, inline LLVM headers + ThinLTO guards, O(log n) line indexing, linear-time iterative Tarjan SCC + min-heap Kahn condensation (`pkg/resolve_scc.spur`, `shell/symbol_scc.spur`), concurrent multi-shard LLVM emitter, and all 37 `RuntimeConcurrency` extern promotions in `runtime/abi.spur`.

---

## Live Verification Commands

```bash
./build/spur3 check types kernels backends/caps.spur runtime/abi.spur
bash tests/oracle/run_oracle.sh --compiler ./build/spur3
bash tests/bootstrap/bootstrap.sh
```
