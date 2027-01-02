# SPUR Audit & Architecture Review Guide

> **Mandatory first read for auditing, QA, and architecture-review agents.**
> Read this alongside [`docs/TENETS.md`](TENETS.md), [`docs/ZONES.md`](ZONES.md), [`docs/RUST_BRAIN.md`](RUST_BRAIN.md), [`docs/spec/SEMANTICS.md`](spec/SEMANTICS.md), and [`CLA.md`](../CLA.md) before filing any issue or proposing design changes.

**Subsystem Architecture Models (1-Page Ground Truth):**

| Subsystem | Model Doc | Core Invariants |
| --- | --- | --- |
| **Frontend** | [`frontend/CHECKING_MODEL.md`](../frontend/CHECKING_MODEL.md) | Namespace-graph resolution, package-sealed `private` visibility, flat parser, MVS/linearity, 9 effects (`alloc`, `io`, `fs`, `proc`, `log`, `net`, `hw`, `ffi`, `concurrent`), `Secret<T>` flow, GPU uniformity, `spur_runtime_*` provenance. |
| **IR & Ownership** | [`ir/OWNERSHIP_MODEL.md`](../ir/OWNERSHIP_MODEL.md) | One shared IR semantic truth vs. per-backend idiomatic lowering; optional uniqueness facts (no forced LLVM hooks). |
| **Prover** | [`prove/VERIFICATION_MODEL.md`](../prove/VERIFICATION_MODEL.md) | Fail-closed FIR prep, typed refinement keys, `--solver auto\|tier0\|z3\|bitwuzla\|cross\|lean`, single-pass elision, `CertifiedRawTable`. |
| **Backends** | [`backends/BACKENDS_MODEL.md`](../backends/BACKENDS_MODEL.md) | 6 backend families (LLVM, VM, WASM/WASI, C11, 4 GPU shaders, 3 formal extractors), `compileDeviceModule` + barrier-safe GPU traps, tiered `SecretScrub`, C11 `--fault=flag` (8 KiB). |
| **Core Runtime & FFI** | [`runtime/spur/RUNTIME_MODEL.md`](../runtime/spur/RUNTIME_MODEL.md) | Pure-Spur core runtime (`runtime/spur/`: allocator, CoW, fibers, epoll/kqueue/IOCP reactor, `time`, `log`, `os`, `proc`, `ipc`, plain HTTP/1.1, and core `fs` read/stat/mkdir/remove/flock/walk) + audited Rust crypto, minimal `rustls` PQ TLS, and 26 durable `File`/`Dir`/`StagedWrite` power-loss-sync primitives (`runtime/stdlib_ffi/`), split secret/non-secret fast paths, hybrid `Pool` CoW (`flags & 4`), zero-trap ABI ratchets. |

---

## 1. SPUR Is Not Rust (Read Before Flagging Design Issues)

SPUR is an independent compiled systems language with its own memory, concurrency, and effect model — **not** a Rust dialect:

- **Memory & value model:** Mutable Value Semantics (MVS: `read` / `edit` / `take`) + O(1) Copy-on-Write containers + single-owner heap box `Own<T>` (deep-copied inside non-`must` aggregates, not unconditionally linear) + linear `must` records and linear `Memory<item>`.
- **Two-layer ownership architecture:** See [`ir/OWNERSHIP_MODEL.md`](../ir/OWNERSHIP_MODEL.md) — one shared IR semantic truth (`ir/ownership_plan.spur`, `ir/verify_ownership.spur`, `ir/secret_types.spur`) lowered idiomatically per backend (do **not** flag non-LLVM backends for lacking LLVM `$own.install_hooks` or the slab ABI).
- **Concurrency:** Stackful fibers with structured concurrency.
- **Effects:** Explicit 9-bit `effects [...]` mask (`alloc`, `io`, `fs`, `proc`, `log`, `net`, `hw`, `ffi`, `concurrent`).

**Never import Rust rules, RFCs, or idioms as audit criteria:**

| Rust Rule / Habit (Do NOT Apply) | SPUR Ground Truth |
| --- | --- |
| `unsafe_op_in_unsafe_fn` / Rust `unsafe` lints | SPUR pairs explicit `unsafe do ... end` blocks and `unsafe function` declarations (which cannot be passed as bare `Fn` values and whose `inUnsafeBlock` clearance resets inside closures) with orthogonal `effects [ffi]`/`[hw]`, `Memory<item>`, `UnsafeForbid` in `package.spur`, and SHA-256-pinned `[unsafe_hashes]` in `spur.lock` (`spur check --audit --write-lock`) — not Rust's lint model. |
| Borrow-checker lifetimes (`'a`, `&mut`) | MVS (`read` / `edit` / `take`) + CoW eliminate reference lifetimes by design. |
| `Drop` / RAII implicit destructors | Linear `must` records, linear `Memory<item>`, and explicit lifecycle rules replace implicit RAII. |
| `RefCell` interior mutability | Mutation is explicit on `var` locals, `edit` parameters, and uniquely owned `take` parameters; no native runtime borrow cells. |
| Cargo crate DAGs / `#[panic_handler]` | SPUR uses namespace modules (`package.spur`) and explicit target trap lowering (`--no-runtime`). |

- **Authoritative sources:** [`docs/TENETS.md`](TENETS.md), [`docs/RUST_BRAIN.md`](RUST_BRAIN.md), [`docs/spec/SEMANTICS.md`](spec/SEMANTICS.md), and live `spur3` probes.

---

## 2. Version & Bootstrap Glossary (No `spur2` Confusion)

| Term | What It Actually Is | False Positive to Avoid |
| --- | --- | --- |
| **Stage 0 (`spur0`)** | Retired Rust bootstrap compiler in [`Spur-lang/spur-bootstrap`](https://github.com/Spur-lang/spur-bootstrap). | Never run `spur0` or cite it as proof of current Stage 1 behavior. |
| **Stage 1 (`0.x`, `spur` / `spur3`)** | This self-hosted compiler repo (`spur`). | The `spur3` binary name is Stage 1, not a "v3" language. |
| **`spur3` / `spur4` (`tests/bootstrap/bootstrap.sh`)** | Consecutive self-compile generations (`seed -> spur3 -> spur4`). When the seed predates HEAD codegen, `spur4` is promoted to `spur3` and recompiled into a fresh `spur4`, then `sha256(spur3) == sha256(spur4)` is asserted. | Standard 3-stage fixed-point verification. Expecting `spur2 == spur3` across a codegen change is mathematically impossible. |
| **SPUR 2** | Future v2.0 language roadmap (`docs/ROADMAP.md`). | **Not** a bootstrap stage or intermediate compiler binary. |

---

## 3. Visibility vs Foreign ABI Boundaries

SPUR strictly separates **internal SPUR-to-SPUR module linkage** from **untrusted foreign ABI boundaries**:

| Declaration Kind | Linkage / Boundary | `Secret<T>` Policy |
| --- | --- | --- |
| Plain `function` | Internal SPUR-to-SPUR linkage (`spur_fn_*`). Required for cross-module SPUR APIs (e.g., `stdlib/crypto` passing and returning `Secret<T>`). | **Allowed** — flow tracking stays inside SPUR. |
| `export "c_sym"`, `extern`, `.d.ts` | Untrusted foreign ABI / bindgen boundary where SPUR type and flow guarantees end. | **Rejected** at compile time. |

- **Audit rule:** Never flag a plain SPUR `function` taking or returning `Secret<T>` as an FFI leak; verify whether the declaration actually crosses `export "..."`, `extern`, or generated bindings.

---

## 4. Runtime Split, `Secret<T>` Tiers & Bare-Metal Traps

### Pure-Spur core runtime vs audited Rust crypto, PQ TLS, and durable `fs`
- **`runtime/spur/`:** Pure-Spur core runtime (allocator, CoW, fibers, epoll/kqueue/IOCP reactor, `time`, `log`, `os`, `proc`, `ipc`, plain HTTP/1.1, and core `fs` read/stat/mkdir/remove/flock/walk) — **zero C runtime library** (`tests/bootstrap/spur1_main.c` is only a thin `main()` entrypoint stub).
  - Secret scrubbing uses `atomicStore` + LLVM volatile `memset`.
  - Zero-trap runtime ABI modules (`containers_abi`, `slab_abi`, `fiber_abi`, etc.) intentionally communicate via isolated slices and must contain zero `@spur_runtime_has_arith_error` or `@spur_runtime_set_trap` references.
- **`runtime/stdlib_ffi/`:** Holds **only** audited Rust crypto, minimal `rustls` PQ TLS, and the remaining 26 durable `File`/`Dir`/`StagedWrite` power-loss-sync primitives (`time`, `log`, `os`, `proc`, `ipc`, plain HTTP/1.1, and core `fs` read/stat/mkdir/remove/flock/walk run in pure Spur under `runtime/spur/`), where **17 modules intentionally declare `#![forbid(unsafe_code)]`** (`lib.rs`, `handles.rs`, `ffi_helpers.rs`, `crypto/{provider,pq,envelope}.rs`, `http/*`, `os_fs/{durable,durable_ffi,fs_handles,staged}.rs`). Raw `ptr::write_volatile` cannot compile in those modules; scrubbing intentionally uses `zeroize`.

### `Secret<T>` guarantees & target tiers (`backends/caps.spur`)
- **Compile-time information-flow isolation everywhere:** Applies across all targets (no printing, formatting, unguarded secret leaks, or foreign ABI export).
- **Tiered physical scrubbing:** Governed by `backends/caps.spur` — `capabilitiesFor` returns the freestanding/no-heap preset; `emitterCapabilitiesFor` returns the hosted emitter capability row.
- **Non-unwinding & GPU targets:** WASM `unreachable` terminates immediately without stack unwinding; GPU shader targets reject `Secret<T>` outright at compile time.

### Bare-metal traps & linear native memory
- **`--no-runtime` LLVM traps:** Lower directly to `@llvm.trap()` (`udf` / `ebreak` / `ud2`) so freestanding builds have **zero** undefined `spur_runtime_*` runtime symbols.
- **`Memory<item>` vs `VmMemoryHeap`:** `Memory<item>` is Lean-4-proved, zero-overhead linear native memory. `VmMemoryHeap` (`backends/vm/memory_heap.spur`) is the bytecode VM runtime sanitizer — **not** a native `RefCell`.

---

## 5. `kernels/*.spur` — Wired Decision APIs vs Bounded Proof Models

`kernels/*.spur` contains two distinct categories of verified modules — do not conflate them:

- **Wired decision kernels:** Pure functions imported and executed directly by the compiler (e.g., `kernels/arith.spur`, `kernels/effects.spur`, `kernels/types.spur`, `kernels/elide.spur`).
- **Bounded finite-state proof models:** Small fixed-slot structs crafted for exhaustive Lean 4 / Quint model checking:
  - 2-slot `kernels/pool.spur`, 4-slot `kernels/intern.spur`, and non-atomic 2-worker `kernels/fiber_mem.spur` / `kernels/sched.spur`.
  - These are **NOT** production container capacity limits.
  - They are **NOT** meant to replace atomic or slab-backed production code in `runtime/spur/`.
- **Exact proof boundary:** See [`README.md`](../README.md#what-is-proved-vs-what-is-tested) (*What Is Proved vs. What Is Tested*).

---

## 6. Architectural Boundary Enforcement (`package.spur` Zones, `UnsafeForbid` & 9-Bit Effects)

SPUR enforces supply-chain and call-graph boundaries across three complementary static gates (full guide: [`docs/ZONES.md`](ZONES.md)):

- **Package-sealed `private` visibility (`frontend/flat_check/`):** `private` declarations and `private` record fields are visible only within their namespace subtree **inside the owning package**; external packages cannot reopen a namespace to bypass `private`, and top-level `private` items outside any `namespace` are strictly file-local.
- **Non-transitive `package.spur` zones (`pkg/zone_manifest.spur`, `shell/check_report.spur`, `spur lsp`):** `zone` / `subzone` / `entry` / `allow A -> B` edges are strictly non-transitive (same-zone calls pass; subzones inherit parent outgoing edges only to external zones, never across sibling subzones). Mark privileged choke points `sealed` to forbid capturing their functions into escaping `Fn` closures (inherited by descendant subzones), `opaque` to block unauthorized `TypeRef` mentions, `allow_tests false` for black-box tests, and `strict_zones` to fail on unmatched project namespaces.
- **`UnsafeForbid` + `[unsafe_hashes]` + 9-bit `effects [...]`:** Dependencies default to zero `unsafe` (opt-in `allow_unsafe [...]` must be SHA-256 pinned in `spur.lock`), and `pkg/effect_sandbox.spur` enforces declared dependency capability ceilings against the exact 9-bit effect mask.
- **Contributor governance:** All 6 `Spur-lang/*` repositories and `sace-dev/sace` share one unified [`CLA.md`](../CLA.md) (v1.0).

---

## 7. Mandatory Audit Hygiene Checklist

Complete every check before filing a finding:

1. **Prove dead or unused code repo-wide:** Run `sgp search <symbol>` and `sgp grep <name>` across the entire repo (checking both module imports and qualified callers) before claiming a symbol or module is unused.
2. **Read the full calling function, guards, and comments before filing a bypass:** Read the entire enclosing function with `sgp read --no-tx <path> --scope file` before claiming a guard is skipped (e.g., `nativeEnforceSpurTomlPolicy` running after cache hits in `shell/native_coverage.spur`; 3-stage promotion comments in `tests/bootstrap/bootstrap.sh`).
3. **Check crate and file lints before prescribing fixes:** Inspect `#![forbid(unsafe_code)]`, `Cargo.toml`, and `shell/native_style_tests.spur` before proposing Rust `unsafe` edits or SPUR identifier changes.
4. **Verify local optimizations against `kernels/`:** Before flagging an IR pass as ad-hoc or unsound, check whether it delegates to a Lean-proved kernel (e.g., `ir/opt_ranges.spur` uses `kernels::arith`).
5. **Tag every finding explicitly:**
   - `[BUG: provable miscompile/unsoundness/UB]` — concrete reproducer, wrong IR/output, memory safety violation, or spec breach.
   - `[DESIGN: differs from Rust/C]` — intentional SPUR trade-off or foreign-language expectation difference (never report these as bugs).
