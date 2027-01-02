# The Spur Language Book

Welcome to the verified language guide for **Spur** (`0.x` Stage 1). Every chapter below was audited directly against the self-hosted compiler sources and verified with runnable `.spur` examples and compiler-rejected negative tests.

---

## Spur's Paradigm in 60 Seconds

Spur is **not** Rust, **not** Go, **not** C, and **not** Zig. Rather than copying another language's tradeoffs, Spur combines six ideas into one coherent systems paradigm:

- **Value-first O(1) Copy-on-Write memory (zero GC, zero lifetime annotations):** Every variable acts like your own private value. Copying a `List`, `Map`, `Set`, `Queue`, `Pool`, `Bytes`, or `String` is an O(1) CoW snapshot, and mutation copies only if shared. You get memory safety and predictable performance with no garbage collector pauses and no `'a` lifetime puzzles.
- **Explicit `edit` / `take` modes + linear `must` types:** Read-only borrows are the silent default; in-place mutation (`edit`) and ownership transfer (`take`) must be written at **both** the function signature and the call site. Resources declared as `must record` cannot be silently dropped or forgotten—the compiler enforces that every path consumes them.
- **9-bit static effect lattice + post-lowering `guarantees`:** Functions are pure (`effects none`) by default. Any allocation, I/O, logging, networking, hardware register access, FFI, concurrency, filesystem, or subprocess work must be declared in `effects [...]`, enforced transitively across callers, callbacks, and `package.spur` dependency sandboxes. Functions can also attach post-lowering whole-call-graph `guarantees` (`alloc = 0`, `rc = 0`, `locks = 0`, `no_recursion`, `static_scratch <= N`, `deterministic`).
- **Compile-time `Secret<T>` information-flow security:** Wrapping a value in `secret(v)` seals it one-way with no unwrap escape hatch. Secrets cannot decide control flow (`if`/`while`/`match`), be compared (`==`/`<`), index memory, or flow into any of the 7 secret-sink effects (`io`, `log`, `net`, `hw`, `ffi`, `fs`, `proc`), and are zeroized on drop.
- **Built-in tiered verification (`tier0` / SMT / Lean 4) + certified `--elide-proved`:** Contracts (`requires`, `ensures`, `invariant`, `decreases`), zero-cost erased `ghost` models, and universal `law`s are first-class syntax. Discharging an arithmetic or bounds check statically lets `--release` (`--elide-proved`) delete the runtime trap check safely.
- **Structured, race-free fibers + one language across every target:** Stackful M:N fibers (`scope` / `spawn` / `select`) need zero `async`/`await` coloring and zero `Send`/`Sync` traits, and replay deterministically under `spur test --simulate --seed N`. The same language compiles to native LLVM, bare-metal embedded (Cortex-M4 / RISC-V / freestanding C11), WebAssembly, and 4 GPU shader targets (WGSL, Metal 3 MSL, SPIR-V, WebGL2 GLSL) with zero `#ifdef` preprocessors.

---

## Honest Applicability Map

Evidence over hype—here is where Spur excels today, where it works with explicit caveats, and where the ecosystem is still growing:

### Shines Today
- **Verified systems kernels, parsers & business invariants:** Pure functions with `requires`/`ensures`/`law`, `guarantees alloc = 0`, and certified `--elide-proved` trap elimination (proven across Spur's own 20 pure microkernels in [`kernels/`](../../kernels/) and 100 `0 sorry` memory-model theorems in [`proofs/MemoryModel/`](../../proofs/MemoryModel/)).
- **Security-critical & supply-chain-hardened logic:** One-way `Secret<T>` flow isolation with constant-time `stdlib::crypto::secretEq`, `UnsafeForbid` by default, SHA-256 lockfile pinning under `[unsafe_hashes]` (`spur check --audit --write-lock`), and per-dependency effect sandboxes in `package.spur`.
- **Bare-metal & freestanding firmware:** `spur emit c11 --freestanding --header` and ARM Cortex-M4 / RISC-V targets (`--freestanding --no-runtime`) with zero heap, a static `8 KiB` stack cap, `effects none` / `[hw]`, and typed `InputRegister<T>` / `must OutputRegister<T>` register wrappers.
- **Portable compute & graphics shaders:** Single-source `gpu compute`, `gpu vertex`, and `gpu fragment` stages emitting WGSL, Metal 3 MSL, SPIR-V, and WebGL2 ESSL 3.00 GLSL—complete with compile-time cross-ABI `gpu_layout` validation, static barrier uniformity, and `--elide-proved` bounds elision.
- **Deterministically tested concurrent services:** Structured `scope`/`spawn`/`select` fibers with linear channels and single-seed deterministic simulation (`spur test --simulate --seed N`) running the exact same code as native builds.

### Works Today with Caveats
- **WASM / WASI modules:** Standalone WASM emits tiny binaries (`~1 KB+` when heap runtime is unused), but supports a subset of containers today and restricts fibers to JSPI on WASM (not WASI).
- **C interop (`extern` / `export` / `spur bindgen`):** Calling C libraries via `extern` and macro-free `spur bindgen` works today; `export "c_sym"` is restricted to scalar parameters and return values today (`c_layout record` support is queued).
- **`Decimal` exact base-10 arithmetic:** Built-in `+`, `-`, `*`, and comparisons avoid binary float drift today, but `Decimal` is currently heap-allocated (stack-inline 128-bit representation is queued).
- **`law` property testing:** `spur test` automatically runs `law` blocks (exhaustive on small domains, random + shrinking + `.spur-cache/regressions/` caching on wider domains) for integers, strings, bytes, records, choices, lists, and arrays; float and map parameters are skipped today.
- **Quantifiers, `for` invariants & external `proof lean`:** `forall`/`exists`, `for ... invariant`, and `proof lean <TheoremName>` are parsed and typechecked today; lowering into `ProofMir`/external `.lean` verification is queued.

### Still Growing / External Today
- **Rich GUI, 2D/3D engines & tensor stacks:** Core `stdlib/` stays intentionally lean (26 subsystems); graphics, UI, and AI/tensor stacks live in sibling repositories ([`spur-gfx`](https://github.com/Spur-lang/spur-gfx), [`spur-ui`](https://github.com/Spur-lang/spur-ui), [`spur-ai`](https://github.com/Spur-lang/spur-ai)).
- **Large third-party package ecosystem:** First-party packages live in [`spur-packages`](https://github.com/Spur-lang/spur-packages); for broader C ecosystems today, generate bindings with `spur bindgen`.
- **IDE & debugger polish:** CLI diagnostics (`spur check --json`), formatting (`spur fmt`), and compiler tooling are solid; richer editor/debugger integrations are still maturing.

---

## Language Book — Chapters 01–12

Read straight through or jump directly to any chapter. Every chapter pairs plain-English explanations with verified working and compiler-rejected `.spur` examples.

| # | Chapter | What You'll Learn | Verified Examples |
|---:|---|---|---|
| 01 | [Program Structure & Basic Syntax](./01_program_structure_and_syntax.md) | Files, `namespace`/`use` paths, `do ... end` blocks, comments, literals, `const`, and naming rules. | [`examples/01_program_structure/`](./examples/01_program_structure/) |
| 02 | [Bindings, Control Flow & Pattern Matching](./02_bindings_control_flow_and_matching.md) | `let`/`var`, `if`/`if let`, exhaustive `match`, `while`/`for`, `defer`, and `try` propagation. | [`examples/02_control_flow/`](./examples/02_control_flow/) |
| 03 | [Types & Data Modeling](./03_types_and_data_modeling.md) | Trapping integers, `Decimal`, `unit`, `flags`, refined `type ... where`, `record`, `choice`, and memory layouts. | [`examples/03_types/`](./examples/03_types/) |
| 04 | [Ownership, Value Semantics & Linearity](./04_ownership_value_semantics_and_linearity.md) | O(1) CoW containers, `read`/`edit`/`take` parameter modes, linear `must` records/choices, `Own<T>`, `Cow<T>`, `Pool<T>`, and `Memory<T>`. | [`examples/04_ownership/`](./examples/04_ownership/) |
| 05 | [Functions, Generics & Closures](./05_functions_generics_and_closures.md) | Trailing defaults, named & punned calls, lowercase generics, `Fn` value-snapshot closures, linear `FnOnce`, and contracted `Fn` types. | [`examples/05_functions/`](./examples/05_functions/) |
| 06 | [Effects & Static Guarantees](./06_effects_and_static_guarantees.md) | Pure-by-default functions, the 9-effect lattice, dependency sandboxing, and post-lowering MIR `guarantees`. | [`examples/06_effects/`](./examples/06_effects/) |
| 07 | [Secret Data & Information-Flow Security](./07_secret_data_and_security.md) | One-way `Secret<T>`, control-flow/comparison bans, the 7 secret-sink effects, constant-time `secretEq`, and zeroize-on-drop. | [`examples/07_secrets/`](./examples/07_secrets/) |
| 08 | [Contracts, Ghost Code & Verification](./08_contracts_ghost_and_verification.md) | `requires`/`ensures`/`old`, record & loop invariants, erased `ghost` code, universal `law`s, `spur prove`, and `--elide-proved`. | [`examples/08_verification/`](./examples/08_verification/) |
| 09 | [Structured Concurrency (Fibers & Channels)](./09_structured_concurrency.md) | Stackful M:N fibers with `scope`, `spawn`, `select`, linear channels, cancellation, and deterministic `--simulate --seed N`. | [`examples/09_concurrency/`](./examples/09_concurrency/) |
| 10 | [Multi-Target & GPU Programming](./10_multitarget_and_gpu.md) | Zero-`#ifdef` `default`/`target(...)` dispatch, bare-metal Cortex-M4/RISC-V/C11, WASM, `gpu_layout`, and WGSL/MSL/SPIR-V/GLSL shaders. | [`examples/10_multitarget_gpu/`](./examples/10_multitarget_gpu/) |
| 11 | [FFI & the Unsafe Boundary](./11_ffi_and_unsafe_boundary.md) | `unsafe do ... end`, `extern`/`export`, `InputRegister<T>`/`must OutputRegister<T>`, `[unsafe_hashes]` audits, and `spur bindgen`. | [`examples/11_ffi_unsafe/`](./examples/11_ffi_unsafe/) |
| 12 | [Builtins & First-Class Testing](./12_builtins_and_testing.md) | Zero-import ambient builtins, read-only dot methods, pure `test` blocks, native parallel test runner, and property-tested `law`s. | [`examples/12_builtins_testing/`](./examples/12_builtins_testing/) |

---

## Companion Deep-Dives & Spec Layer

- **Vision & Deep-Dives:**
  - [Math-Native Systems Paradigm (`MATH_POWERHOUSE.md`)](./MATH_POWERHOUSE.md) — Verified math receipts today + 21-superpower roadmap (Units of Measure, autodiff, deterministic transcendentals, conserved financial math, PGA, exact geometry, branchless drop-in kernels).
  - [Whole-System Certification & Sovereign Codegen Blueprint (`CERTIFICATION_VISION.md`)](./CERTIFICATION_VISION.md) — Verified trust receipts today + open-source roadmap for whole-system proofs, frozen `Core MIR`, and Lean-4-proved native codegen (`spur-cert/`).
- **AI & Formal Specifications:**
  - [SPUR AI Reference Spec (`SPUR_AI_SPEC.md`)](../SPUR_AI_SPEC.md) — Single-page EBNF grammar, quick cards, Top 15 pitfalls, and JSON diagnostic loop.
  - [Formal Grammar (`spec/GRAMMAR.md`)](../spec/GRAMMAR.md) · [Semantics (`spec/SEMANTICS.md`)](../spec/SEMANTICS.md) · [Prover Guide (`spec/PROVER_GUIDE.md`)](../spec/PROVER_GUIDE.md) · [MIR ABI (`spec/MIR_ABI.md`)](../spec/MIR_ABI.md)
  - [Backend Matrix (`BACKEND_MATRIX.md`)](../BACKEND_MATRIX.md) · [Audit & Architecture Review Guide (`AUDIT_GUIDE.md`)](../AUDIT_GUIDE.md)

---

## Quick Command Bar

*In a local repo checkout without installed `spur`, substitute `./build/spur3`.*

```bash
spur check file.spur                                    # type, effect, linearity, Secret<T>, and MIR guarantee checks
spur test file.spur                                     # native parallel runner (default; outside a checkout pass `--vm` or set `SPUR_RUNTIME=/path/to/spur/runtime`)
spur test --vm file.spur                                # run tests & laws on the bytecode VM
spur test --simulate --seed 42 file.spur                # deterministic fiber scheduling + virtual clock simulation
spur prove --solver auto file.spur                      # discharge contracts/laws (tier0|auto|z3|bitwuzla|cross|lean)
spur fmt --check file.spur                              # verify canonical Spur formatting
spur check --audit file.spur                            # audit `unsafe` / FFI usage against package.spur & spur.lock
```
