# `spur` Architecture: Verified Microkernel & Shared MIR Pipeline

`spur` is the self-hosted SPUR compiler (`spur3`), bootstrapped from the converged CI seed on a **pure-Spur core runtime** (`runtime/spur/`: allocator, CoW, fibers, epoll/kqueue/IOCP reactor) paired with **audited Rust crypto/TLS & hosted FFI shims** (`runtime/stdlib_ffi/`, being reduced to crypto/TLS-only). The compiler separates pure, Lean 4–proved decision microkernels (`kernels/`), a flat integer-table frontend (`frontend/`), one shared `SPURMIR` pipeline (`ir/`), a multi-tier verifier with a 7-rule trusted certificate kernel (`prove/` + `proofs/`), cleanly split target emitters (`backends/`), and the core runtime (`runtime/`).

## Compilation, Verification & Execution Pipeline

| Layer | Directory | Role |
|---|---|---|
| **Core Data Shapes** | `types/` | Phase-scoped pure types (`span`, `diag`, `mir`, `fir`, `bc`, `refined`, `facts`). |
| **Verified Microkernels** | `kernels/` | 20 pure (`effects none`) compiler/runtime decision kernels: Lean 4 obligations (0 `sorry`, standard axioms only) and Quint state-machine models (`tests/kernels/`). |
| **Memory-Model & Metatheory Proofs** | `proofs/` | Standalone Lean 4 `MemoryModel` soundness/erasure proofs plus MVS/CoW, SIMD, and Phase-1 metatheory proofs. |
| **Flat Frontend** | `frontend/` | Integer-table lexer/parser (`flat/`), semantic/MVS/effect/refinement checker with package-sealed `private` visibility (`flat_check/`), and formatter (`fmt/`). |
| **Shared MIR Pipeline** | `ir/` | Flat MIR lowering, monomorphization, verification fork (`fir_lower.spur`), check elision, secret/CoW lowering, optimization, capability-driven check expansion, and SIMD/Memory/Shared/HW/Device ops. |
| **Verification Engine** | `prove/` | Tier 0 interval/exact-Ite prover, Z3 / Bitwuzla / cross SMT (`rlimit=`), Lean 4 runner, property testing, 7-rule trusted certificate kernel (`cert_rules.spur`), `refined_fields.spur`, `diff_prove.spur`, `board_assumptions.spur`, `spur.proofs`, and `.spur/proof-log.jsonl`. |
| **Target Backends** | `backends/` | `caps.spur` (`TargetCapabilities`), Tier 0 Bytecode VM (`vm/`), Tier 2 LLVM IR `.ll` (`llvm/`, incl. bare-metal embedded triples), WebAssembly / WASI / `.d.ts` (`wasm/`), freestanding & opt-in `--heap` C11 (`text/`), 4 verified GPU shader targets (`devices/`: Metal 3 MSL, Vulkan SPIR-V, WebGPU WGSL, WebGL2 GLSL), and 3 formal extractors (`formal/`: SMT, Lean, Quint). |
| **Core Runtime & Hosted FFI** | `runtime/` | `runtime/abi.spur` + pure-Spur core runtime `runtime/spur/` (allocator, CoW, fibers, epoll/kqueue/IOCP reactor; zero C runtime library) + audited Rust crypto/TLS & hosted FFI shims `runtime/stdlib_ffi/` (being reduced to crypto/TLS-only). |
| **Core Stdlib & Tooling** | `stdlib/`, `tools/spur-pkg/`, `bindgen/`, `docgen/`, `lsp/`, `repl/` | Lean 26-subsystem core stdlib (142 `.spur` files + `ffi_codes.spur`), standalone `spur-pkg` package manager, Clang AST JSON -> SPUR bindgen, Apollo doc/AI-index generator, `spur lsp` server (with live visibility/zone/policy diagnostics), and REPL. |
| **Packages, Policy Gates & Shell** | `pkg/`, `diag/`, `util/`, `shell/` | `package.spur` manifests, non-transitive architectural zones (`zone_manifest.spur`), dependency effect sandboxing (`effect_sandbox.spur`), `UnsafeForbid` + `[unsafe_hashes]` policy (`unsafe_policy.spur`), MVS/SCC resolution, `spur.proofs`, `shell/check_report.spur` policy/zone gates, structured diagnostics, incremental caches, CLI dispatch, and ITF replay. |

> Domain libraries live in dedicated first-party repositories: [`Spur-lang/spur-packages`](https://github.com/Spur-lang/spur-packages) (`spur::csv`, `spur::sqlite`, `spur::toml`, `spur::compress`, `spur::archive`, `spur::http2`, `spur::ws`, `spur::dns`, `spur::tls_pq`, `spur::audio`), [`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx) (`spur::gfx`, GPU engine & zero-JSPI `spur-web`), [`Spur-lang/spur-ui`](https://github.com/Spur-lang/spur-ui) (`spur::ui::router`, `spur-mobile`), and [`Spur-lang/spur-ai`](https://github.com/Spur-lang/spur-ai) (`spur::ai`, `spur::tensor`).

---

## Live Repository Layout

```text
spur/
  README.md
  CLA.md                      # Unified v1.0 CLA across all 6 Spur-lang repos + SACE
  docs/
    ARCHITECTURE.md           # This document
    AUDIT_GUIDE.md            # Audit & architecture review guide
    BACKEND_MATRIX.md         # Per-target capability matrix
    BRAND.md                  # S4-B Apollo brand & logo guidelines
    DESIGN_SYSTEM.md          # Apollo design tokens & component spec
    INSTALL.md                # Release installation & first program
    PACKAGES.md               # package.spur, spur.lock & spur pkg reference
    ROADMAP.md                # Open SPUR v2.0 roadmap & completed milestones
    STDLIB.md                 # Lean 26-subsystem core standard library
    TENETS.md                 # Core tenets, hard nos, proposal gate
    ZONES.md                  # Package-sealed visibility & non-transitive architectural zones
    spec/
      GRAMMAR.md              # Tokens, operator precedence, syntax
      SEMANTICS.md            # Types, MVS/linearity, Secret, effects, refinements, overflow
      MIR_ABI.md              # SPURMIR ops, TrapCode, TargetCapabilities, runtime FFI ABI
      PROVER_GUIDE.md         # Tier 0 / SMT / Lean / Quint / Prop decision table

  types/                      # Phase-scoped pure data shapes (span, diag, mir, fir, bc, refined, facts)
  kernels/                    # 20 pure (effects none) Lean 4–verified compiler/runtime decision kernels
    arith.spur                # Checked integer ops & interval arithmetic
    conc.spur                 # Structured concurrency Scope, Channel, select protocol
    cow.spur                  # CoW refcount, detach, drop, secret zeroize, own-direct gate
    decimal.spur              # Decimal128 10^28 fixed-point math
    effects.spur              # Effect lattice, Secret sink taint, execution target rules
    elide.spur                # Fail-closed check-elision gate
    fiber_mem.spur            # Shared-worker fiber memory write/drop/recycle decisions
    intern.spur               # Deterministic string/symbol interning ID bijection
    layout.spur               # ABI size, alignment, struct/enum field offsets
    mir_verify.spur           # SPURMIR CFG/type/trap/secret well-formedness queries
    mvs.spur                  # Linearity (must), take, branch-join, edit-path aliasing
    parallel_tree.spur        # Deterministic parallel map/fold tree reduction invariants
    pool.spur                 # Generational handle table (TagFree/TagLive/TagTombstone)
    scan.spur                 # Bounds-proved byte/number/escape scanner transitions
    sched.spur                # Chase-Lev work-stealing deque & worker parking decisions
    seq.spur                  # Slice/list bounds, sub-slice, growth math
    signed_count.spur         # Signed thread-local/atomic refcount transitions
    thinning.spur             # Proof-driven MIR thinning safety kernel
    types.spur                # Type equality, cast legality, refinement bounds
    utf8.spur                 # UTF-8 validation & char boundaries

  proofs/                     # Lean 4 MemoryModel + MVS/CoW, SIMD, and Phase-1 metatheory proofs
  frontend/                   # Table-driven frontend: flat/, flat_check/ (package-sealed private visibility), fmt/
  ir/                         # ONE shared SPURMIR pipeline before any backend
  prove/                      # Tier 0, Z3/Bitwuzla/cross SMT, Lean 4, property testing, 7-rule cert kernel
  backends/                   # 6 thin backend families consuming pre-lowered SPURMIR + TargetCapabilities
    caps.spur                 # TargetCapabilities struct + per-target presets
    llvm/                     # Tier 2 native & embedded LLVM IR (.ll), shards, SIMD/memory/fibers
    vm/                       # Tier 0 bytecode VM (compile_bc, interp, value, fibers, sim)
    wasm/                     # WebAssembly 1.0 binary encoder, WASI, TypeScript .d.ts/.d.mts, async fibers
    text/                     # Freestanding & opt-in --heap C11 emitters (c11 + .h)
    devices/                  # 4 verified zero-heap GPU shader emitters (wgsl, glsl, spirv, msl)
    formal/                   # 3 formal extractors (smt_emit, lean_emit, quint_emit)

  runtime/
    abi.spur                  # Single authority for spur_runtime_* signatures & RuntimeGroup rows
    spur/                     # Pure-Spur core runtime (allocator, CoW, fibers, epoll/kqueue/IOCP reactor)
                              #   10 zero-trap ABI seams + runtime_{core,collections,values,os,host}_*
    stdlib_ffi/               # Audited Rust crypto/TLS & hosted FFI shims (being reduced to crypto/TLS-only)

  stdlib/                     # Lean 26-subsystem core stdlib (142 .spur files) + ffi_codes.spur
                              #   args, bytes, concurrent, crypto, dst, encoding, fs, hash, http, ipc,
                              #   json, log, math, net, os, path, platform, proc, rand, regex, sync,
                              #   text, time, url, utf8, uuid

  tools/spur-pkg/             # Standalone package manager (`spur pkg` offline exec dispatch)
  bindgen/                    # Clang AST JSON -> SPUR extern binding generator
  docgen/                     # Apollo HTML / Markdown / AI stdlib index generator
  lsp/                        # Language Server Protocol implementation (incl. live zone/policy diagnostics)
  repl/                       # Interactive REPL
  pkg/                        # package.spur manifests, zone_manifest.spur, effect_sandbox.spur, unsafe policy, MVS/SCC, spur.proofs
  shell/                      # Effectful CLI (effects [alloc, io, ffi]), check_report.spur policy/zone gates, caches, ITF replay
  diag/                       # Hints, source caret & NDJSON diagnostic rendering
  util/                       # String interning, SHA-256, TOML, text helpers & line index
  examples/                   # Example SPUR programs
  tests/                      # bootstrap/, ci/, fibers/, gpu/, kernels/, native/, oracle/, package/, parity/, runtime/
```

---

## Core Contract Definitions

1. **`types/span.spur`**
   - `Span { file: UInt32, line: UInt32, column: UInt32, startOffset: UInt32, endOffset: UInt32 }`
   - `TrapCode = Overflow | DivZero | Cast | Contract | Bounds | Assert`
   - `TrapSite { functionName: String, span: Span, code: TrapCode, detail: String }` *(diagnostic only—never hashed)*
2. **`types/diag.spur`**
   - `Diagnostic { severity: Severity, code: UInt16, span: Span, message: String, hint: Option<String>, secondary: Option<String>, symbol: Option<String> }`
3. **`backends/caps.spur`**
   - `TargetClass = ClassExecutionTier | ClassObject | ClassEmitted | ClassDevice`
   - `TrapStyle = TrapHardware | TrapReturnFault | TrapOutFlag | TrapHostCallback`
   - `SecretScrub = ScrubFull | ScrubStackOnly | ScrubBestEffort | ScrubNone`
   - `TargetCapabilities { id: TargetId, hasHeap: Bool, hasInt128: Bool, hasFloat64: Bool, hasCheckedOperations: Bool, needsStructuredControlFlow: Bool, trapStyle: TrapStyle, secretScrub: SecretScrub, maximumStackBytes: UInt32, targetOverrideKey: String, targetOs: String }`
4. **`types/fir.spur` & `types/refined.spur`**
   - `ObligationSite { id: UInt32, kind: SiteKind, part: SitePart, callee: Option<CalleeReference>, span: Option<Span>, origin: String }` *(canonical equality & `fir_fn_hash` ignore `span`)*
   - `FieldRefinement { recordName: String, fieldName: String, refinedType: String, selfVariable: UInt32, predicate: FirExpression, span: Option<Span> }`
5. **`kernels/elide.spur`**
   - `ElideQuery { trust: FactTrust, target: ElideTarget, allowSmt: Bool, signatureValid: Bool, firHashMatch: Bool, isGeneric: Bool, ownClauseProved: Bool, isExported: Bool, allModuleCurrent: Bool, allCallersProved: Bool, entriesResolved: Bool, hasKeptRequires: Bool, callSiteProved: Bool, keptEnsuresOld: Bool, bodyAligned: Bool, siteElidable: Bool, variantClause: Bool }`
   - `ElideDecision { allow: Bool, reason: ElideReason }` *(Lean-proved fail-closed)*
6. **`kernels/cow.spur` & `kernels/pool.spur`**
   - `CowAction = MutateInPlace | DetachAndClone | FreePlain | ZeroizeAndFree | DecrementOnly | CowInvalid`
   - `GenerationHandle { slot: Int, generation: Int }` + `SlotTag = TagFree | TagLive | TagTombstone`
7. **`prove/cert_types.spur` & `prove/cert_rules.spur`**
   - 7-rule trusted certificate kernel checking an acyclic step DAG without search: `CertKnown`, `CertCombine`, `CertDivRound`, `CertCaseSplit`, `CertMulNonNeg`, `CertCongruence`, `CertLaw`.
