# Spur: Whole-System Certification & Sovereign Verified Codegen Blueprint

Most critical software today lives in an uncomfortable split. One team builds everyday software in a fast, unverified language and hopes tests catch edge cases. Another team hires formal-methods specialists to write a *separate* TLA+ or Lean model that quietly drifts out of sync with production code. A third team compiles safety-critical firmware through C and hopes undefined behavior or a proprietary third-party compiler doesn't silently undermine every proof they wrote.

**Spur is not Rust with a verification crate, not an academic proof assistant pretending to be a systems compiler, and not a wrapper around CompCert or C.** Spur is its own distinct paradigm: pure value semantics by default, zero garbage collection, compiler-tracked effects and static resource guarantees, a built-in tiered prover, and one clean, flat intermediate representation (`Core MIR`) that drives everything from everyday LLVM native speed and 4 GPU shader targets to sovereign Lean-4-proved machine code.

Think of the architecture like a modern high-performance vehicle with **two build modes over the exact same engine blueprint**:

- **Sport Mode (LLVM — Default Everyday Engine):** Maximum speed, runs everywhere—desktop, servers, mobile, WebAssembly, 4 GPU targets, and bare-metal/embedded controllers.
- **Armored Mode (`spur-cert/` — Optional Sovereign Verified Backend):** A Lean-4-proved native compiler straight from frozen `Core MIR` to machine code—zero C, zero CompCert, zero third-party license lock-in—for flight controllers, medical devices, crypto enclaves, and safety-critical embedded systems.

> [!IMPORTANT]
> **Strict Honesty Split (For Humans & Reviewing AI Agents):**
> This blueprint separates verified reality from planned architecture with zero ambiguity:
> - **Part 1** lists only what **ships, compiles, and verifies in this repository today**, with exact file paths you can inspect directly.
> - **Parts 2–6** lay out the **Planned Architecture & Phased Blueprint**. Every planned code snippet is explicitly tagged `-- Planned roadmap syntax` so nobody mistakes roadmap design for today's parser.

---

## Part 1 — Where Spur Stands Today (Verified Receipts)

Spur is not starting from a blank whiteboard. The hardest formal, IR, hardware, and simulation foundations already exist and run inside this repository today:

| Foundation | What Ships Today | Verified Receipts in `spur/` |
|---|---|---|
| **Flat, Canonical `MIR`** | A compact, value-oriented, SSA-free flat intermediate representation with zero surface-syntax bloat—already structured as the single hub between typechecking, proofs, and backends. | [`types/mir.spur`](../../types/mir.spur), [`kernels/mir_verify.spur`](../../kernels/mir_verify.spur) |
| **100 Lean 4 Memory-Model Theorems (`0 sorry`)** | Machine-checked Lean 4 proofs covering Spur's value store, O(1) Copy-on-Write refinement, linearity safety, effect isolation, and zero-cost ghost erasure—with zero `sorry` and standard axioms only. | [`proofs/MemoryModel/`](../../proofs/MemoryModel/) (`UniformCowRefines.lean`, `SafetyLinearity.lean`, `Erasure.lean`, `ErasureRuntime.lean`, etc.) |
| **20 Lean-Proved Microkernels** | Pure, executable compiler microkernels whose laws are proved in Lean 4—including strict target-effect isolation rules (hardware-only bare-metal targets with zero heap/threads/fs/net), `--elide-proved` soundness, and MVS ownership rules. | [`kernels/`](../../kernels/) — notably [`kernels/effects.spur`](../../kernels/effects.spur), [`kernels/elide.spur`](../../kernels/elide.spur), [`kernels/mvs.spur`](../../kernels/mvs.spur), [`kernels/arith.spur`](../../kernels/arith.spur) |
| **7-Rule Cert Kernel + HMAC-Sealed `--elide-proved`** | A tiny, non-searching 7-rule proof-DAG checker (`CertKnown`, `CertCombine`, `CertDivRound`, `CertCaseSplit`, `CertMulNonNeg`, `CertCongruence`, `CertLaw`) paired with `SPURFACT-MAC` HMAC-authenticated CPU & GPU check elision (default on in `--release`). | [`prove/cert_types.spur`](../../prove/cert_types.spur), [`prove/cert_rules.spur`](../../prove/cert_rules.spur), [`prove/elision.spur`](../../prove/elision.spur), [`prove/gpu_elision.spur`](../../prove/gpu_elision.spur), [`ir/verify_raw_certs.spur`](../../ir/verify_raw_certs.spur) |
| **6 Built-In Prover Modes** | One CLI (`spur prove --solver ...`) supporting `tier0`, `auto`, `z3`, `bitwuzla`, `cross` (dual Z3 + Bitwuzla cross-check), and `lean` (full Lean 4 kernel). | [`prove/solver_schedule.spur`](../../prove/solver_schedule.spur), [`backends/formal/lean_emit.spur`](../../backends/formal/lean_emit.spur), [`prove/VERIFICATION_MODEL.md`](../../prove/VERIFICATION_MODEL.md) |
| **Post-Lowering Static `guarantees`** | Whole-call-graph MIR verification of `alloc = 0`, `rc = 0`, `locks = 0`, `no_recursion`, `static_scratch <= N`, and `deterministic`—failing closed across opaque FFI or recursion. | [`ir/guarantees_expressions.spur`](../../ir/guarantees_expressions.spur), [`ir/ownership_resource_table.spur`](../../ir/ownership_resource_table.spur), [`06_effects_and_static_guarantees.md`](./06_effects_and_static_guarantees.md) |
| **Typed Hardware Registers (`InputRegister<T>` & Linear `must OutputRegister<T>`)** | Read-only hardware input registers and linear `must` output registers (compiler-enforced single ownership—cannot be duplicated or silently dropped without explicit release), lowered to volatile loads/stores in LLVM. | [`frontend/flat_check/builtin_signatures.spur`](../../frontend/flat_check/builtin_signatures.spur), [`ir/device_operations.spur`](../../ir/device_operations.spur), [`backends/llvm/device_verify.spur`](../../backends/llvm/device_verify.spur) |
| **Quint Model-Checking Extraction** | Direct extraction of stateful Spur specifications into Quint (`.qnt`) state machines and model-based test traces (`--replay`), keeping state-machine checks tied to real code. | [`backends/formal/quint_emit.spur`](../../backends/formal/quint_emit.spur), [`backends/formal/quint_machine.spur`](../../backends/formal/quint_machine.spur), [`backends/formal/quint_mbt.spur`](../../backends/formal/quint_mbt.spur) |
| **VOPR / Deterministic Fault Simulation (`dst`)** | Deterministic VM fault injection (`sim_faults.spur`) plus a seeded simulation scheduler and fault-injecting virtual network in `stdlib/dst/` for reproducible crash/network stress testing. | [`backends/vm/sim_faults.spur`](../../backends/vm/sim_faults.spur), [`stdlib/dst/simulation.spur`](../../stdlib/dst/simulation.spur), [`stdlib/dst/scheduler.spur`](../../stdlib/dst/scheduler.spur), [`stdlib/dst/network.spur`](../../stdlib/dst/network.spur) |

Combined with Lean-proved target-effect isolation in `kernels/effects.spur`, post-lowering `guarantees alloc = 0, rc = 0, locks = 0, no_recursion, static_scratch <= N, deterministic`, and linear `must OutputRegister<T>`, Spur already owns the hardest semantic half of certified systems and embedded engineering.

---

## Part 2 — Open Ecosystem & Repo Architecture (One Frozen `Core MIR` Seam)

As Spur grows into whole-system verification, sovereign certified codegen, graphics, UI, AI, and specialized domain backends, the single biggest engineering danger is **monorepo bloat** (pulling Lean 4 toolchains and domain-specific backend code into the everyday compiler) or the opposite mistake, **over-splitting the core compiler** (putting `frontend/`, `ir/`, and `backends/` in separate git repositories so every syntax tweak turns into a 4-PR coordination nightmare).

Spur solves both problems cleanly with **one golden rule**:

1. **Keep `spur/` atomic and lean.** `frontend/`, `ir/`, `prove/`, `kernels/`, and everyday `backends/` (LLVM, WASM, GPU, C11) stay together in **one repo (`spur/`)** so language changes land atomically in a single commit—while hard internal boundaries are enforced statically by **`package.spur` `zone`s** (see [`docs/ZONES.md`](../../docs/ZONES.md)).
2. **Expose one frozen, versioned `Core MIR` contract at the boundary.** Separate, focused ecosystem repositories—including open-source `spur-cert/` and any third-party or domain-specific compiler backend—consume `Core MIR` (or standard Spur packages) without ever touching Spur's parser or typechecker internals.

```mermaid
flowchart LR
  subgraph Core["spur/ (Atomic Core Repo — Enforced by package.spur Zones)"]
    direction TB
    FE["Frontend (Parser, Types, MVS, Effects, Contracts)"]
    IR["Canonical IR + Prover (Tier 0, SMT, Lean, --elide-proved)"]
    SPORT["Sport Mode Backends (Default LLVM Native, WASM, 4x GPU, C11)"]
    SEAM["Frozen, Versioned Core MIR Seam (spur emit --core-mir)"]
    FE --> IR
    IR --> SPORT
    IR --> SEAM
  end

  subgraph Cert["spur-cert/ (Open-Source Lean 4 Repo)"]
    ARMORED["Armored Mode: Proved Native Backend (RV64IM -> ARM64 -> x86-64)"]
    TV["LLVM Translation Validator"]
  end

  subgraph Domain["Third-Party & Domain Compiler Backends"]
    EXT["External Backends, Audit Tools & Hardware Exporters"]
  end

  subgraph Eco["Focused Ecosystem Repos"]
    GFX["spur-gfx/ & spur-ui/"]
    AI["spur-ai/"]
    PKG["spur-packages/"]
  end

  SEAM -->|"Signed Core MIR v1 JSON/Bin"| ARMORED
  SEAM -->|"Signed Core MIR v1 + LLVM IR"| TV
  SEAM -->|"Signed Core MIR v1 + Typed @annotations"| EXT
  Core -->|"Standard package.spur Dependencies"| GFX
  Core -->|"Standard package.spur Dependencies"| AI
  Core -->|"Standard package.spur Dependencies"| PKG
```

### Sport Mode vs. Armored Mode (Why Both Exist)

- **LLVM stays the default everyday engine ("Sport Mode").** You get world-class vectorization, link-time optimization, instant support for macOS/Linux/Windows/iOS/Android/WASM/GPU/embedded targets, and fast iteration. Nobody is asked to give up LLVM performance.
- **`spur-cert/` is an optional sovereign build mode ("Armored Mode").** When a safety auditor, aerospace contractor, medical regulator, or security/crypto team asks *"Can you prove the compiler itself didn't miscompile my verified code—without C undefined behavior and without paying CompCert's commercial license?"*, you pass `--backend=cert` and compile the exact same Spur code through an open-source, Lean-4-proved native backend owned 100% under Spur's own license.

### Why We Do *Not* Split `frontend/`, `ir/`, and `backends/` Across Git Repos

Splitting tightly coupled compiler passes across multiple git repos creates version-lockstep pain: adding one builtin or fixing one lowering bug requires 3 pull requests, pin bumps, and broken intermediate commits. Spur's `package.spur` **`zone`** system ([`pkg/zone_manifest.spur`](../../pkg/zone_manifest.spur), [`docs/ZONES.md`](../../docs/ZONES.md)) already gives us strict architectural isolation *inside* one repo—forbidding illegal cross-layer imports at compile time with zero multi-repo friction. Only genuinely independent toolchains (`spur-cert/` in Lean 4, `spur-gfx/`, `spur-ui/`, `spur-ai/`, `spur-packages/`, and external `Core MIR` backends) live in their own repositories behind the frozen `Core MIR` and package seams.

---

## Part 3 — The 6 High-Leverage Core-Language Primitives

Instead of stuffing domain-specific dialects, Lean backend quirks, or ad-hoc syntax extensions into Spur's core grammar, we add **six small, orthogonal core-language primitives**. Together they unlock `spur-cert/`, whole-system verification, third-party domain backends, and the Math Powerhouse cleanly while keeping Spur's grammar tiny.

### Primitive 1: Versioned, Frozen `Core MIR` Export Seam (`spur emit --core-mir`)

Think of `Core MIR` as a **shipping container** with a fixed, versioned lock (`core-mir-v1`). The core compiler can add syntactic sugar, pattern matching improvements, or ergonomic conveniences every week—as long as it lowers them down into the exact same tiny, documented `Core MIR` container before handing off to `spur-cert/`, external audit tools, or domain-specific backends.

- Emits deterministic, content-hashed `Core MIR` (binary + inspectable JSON) containing only monomorphized functions, flat typed values, structured control flow, explicit overflow/bounds/trap ops, effect masks, static guarantees, and verified metadata attachments.
- Sealed with a version number and schema hash so downstream consumers reject incompatible IR versions fail-closed.

### Primitive 2: Bounded-Loop Guarantee (`guarantees bounded_loops` / `max_iters <= N`)

Today Spur proves `no_recursion` and `static_scratch <= N`—meaning a function cannot blow the stack via recursion. Hard real-time embedded firmware, aerospace flight controllers, medical devices, GPU kernels, and safety interlocks need one more guarantee: **every loop finishes within a known hard upper bound** so a watchdog timer or shader timeout never trips.

```spur
-- Planned roadmap syntax
function debounceInputs(samples: Array<Bool, 8>) returns Bool
  guarantees alloc = 0, rc = 0, locks = 0, no_recursion, bounded_loops, deterministic
do
  var highCount = 0
  for i in 0..8
    max_iters <= 8
    if samples[i]
      highCount = highCount + 1
    end
  end
  return highCount >= 6
end
```

- Every `for` over a statically bounded range gets its bound automatically; `while` loops declare `max_iters <= N` (checked alongside `decreases`).
- Unlocks worst-case execution time (WCET) upper bounds for embedded firmware, GPU shaders, and `spur-cert/` certified builds.

### Primitive 3: Clean, Typed, Compiler-Checked Metadata Annotations (`@binding(...)`, `@section(...)`, `@retain`)

Rather than inventing new keywords for every ecosystem (GPU bindings, linker sections, FFI attributes, serialization formats, non-volatile retention, or external domain backends), Spur adds **typed, compiler-checked annotations** that parse into structured AST nodes, pass through `Core MIR` intact, and never alter pure value semantics without explicit rules:

```spur
-- Planned roadmap syntax
@binding(group: 0, slot: 1)
@section(".rodata.calibration")
@retain
```

- **Not arbitrary text macros:** annotations have declared schemas (checked for misspelled keys and wrong argument types at compile time) and are ignored by unrelated backends unless a target or domain validator explicitly requires them.

### Primitive 4: Integer Generic Parameters (`<rows: Int, cols: Int>`) + Expanded `const` Folding *(Promoted to Batch D — Wave D0)*

Hard-coding fixed sizes (`Array<T, N>`) already exists for arrays; generalizing compile-time integer parameters to user records and functions (promoted to **Batch D Wave D0** as a shared prerequisite for both the Math Powerhouse and certification)—paired with expanded `const` folding (`Float`, `Decimal`, `unit`, `if`)—lets libraries build zero-allocation ring buffers, fixed-size sensor filters, fixed-scale `Decimal<scale>`, `Fixed<bits, scale>`, and shape-checked matrices without macros:

```spur
-- Planned roadmap syntax
record MovingAverage<window: Int>
  samples: Array<Int32, window>
  head: Int
  invariant window > 0 and 0 <= head and head < window
end
```

### Primitive 5: Minimal Grammar & Compiler-Builtin Math Primitives

Spur keeps its grammar intentionally tiny—adding only **4 minimal syntax extensions** (`unit A = B * C / D^2` / `affine unit`, chained comparisons `0 <= x < n`, linear `must unit`, and contextual `guarantees branchless`, with **no `space` keyword** and **no user operator overloading**)—and draws a strict compiler-builtin vs. stdlib boundary:

- **Compiler built-ins** (native operators, typechecking, or MIR lowering): integer generic parameters (`<rows: Int, cols: Int>`), Level 3 Units of Measure, `FiniteFloat32`/`FiniteFloat64`, `Decimal<scale>`, `Fixed<bits, scale>`, `Rational`, `BigInt`/`BigFloat`, `Matrix<rows, cols, t>` / `Vector<n, t>`, `SoA<t>`, compiler-level automatic differentiation (`grad` / `diff`), and proved-`law` optimizer hooks.
- **Stdlib / builtin free functions** (zero grammar bloat): `Complex<t>`, `Quaternion`, PGA (`pgaTransform`/`pgaMeet`/`pgaJoin`), probability distributions (`Normal`/`Uniform`/`Bernoulli`/`monteCarlo`), numerical solvers (`solve`/`minimize`/`integrate`), `convertUnit`, `sumExact` / `exact*` transcendentals, `near` / explicit conversions, financial helpers (`roundTo`/`split`/`allocate`), bit-math builtins (`mortonEncode3D`/`floatSortKey`), and exact CAD predicates (`orient2dExact`/`orient3dExact`).

See [**Spur: The Math-Native Systems Paradigm**](./MATH_POWERHOUSE.md) for the complete Architecture & Grammar Spec, deterministic IEEE-754 float policy, and 21-superpower roadmap.

### Primitive 6: Whole-System Proof Hooks

Four compact compiler hooks elevate `spur prove` from single-function contracts to entire multi-module systems:

- **Compositional HMAC-sealed module contracts** (verify Module B against Module A's proved interface hash without re-proving Module A from scratch).
- **Standard collection axioms** (`List`, `Map`, `Set`, `Pool` length/lookup/update laws wired into Tier 0, SMT, and Lean).
- **Channel protocol types** (lightweight send/receive state ordering checked across `scope`/`spawn`).
- **`spur prove --system`** entry point generating a signed whole-binary trust report.

---

## Part 4 — Whole-System Formal Verification (5 Pillars, From 1 Function → Entire Systems)

Verifying one pure math function is useful. Verifying an **entire running system**—storage engines, network protocols, concurrent workers, and embedded controllers—is what changes the economics of critical engineering. Spur scales from single functions to whole systems through **five tightly integrated pillars**.

### Pillar 1: Compositional Module Proofs, Collection Axioms & Finished Spec Lowering

Real systems have hundreds of modules and real data structures (`List`, `Map`, `Set`, `Pool`), not just standalone integers.

1. **Finish remaining spec lowering first:** wire `forall`/`exists` quantifiers, `for` loop invariants, function-level `decreases`, and real external `.lean` lookup + `#print axioms` verification for `proof lean <TheoremName>` (closing the current gaps documented in [Chapter 08](./08_contracts_ghost_and_verification.md)).
2. **Built-in collection axioms:** give Tier 0, SMT, and Lean algebraic specifications of `List`, `Map`, `Set`, and `Pool` (for example: `listLength(listPush(xs, v)) == listLength(xs) + 1`, `mapGet(mapSet(m, k, v), k) == Some(v)`, and fresh `Pool` `Id<T>` uniqueness).
3. **Compositional HMAC-sealed module contracts:** once Module A's public `requires`/`ensures`/`invariant`s and `law`s are proved, `spur prove` writes an HMAC-signed `.spurproof` summary keyed to the alpha-normal `FIR` hash. Downstream callers import those proved summaries in milliseconds—giving O(1) incremental verification across million-line codebases instead of re-solving the world on every edit.

### Pillar 2: First-Class In-Language System State Machines (Zero Spec-vs-Code Drift)

Teams using TLA+ or standalone Quint suffer from the **"two-truths problem"**: the formal model lives in one file and the production code lives in another, so six months later nobody knows if the code still matches the spec.

Spur already extracts state machines to Quint ([`backends/formal/quint_machine.spur`](../../backends/formal/quint_machine.spur)) and replays traces (`--replay`). Pillar 2 promotes that capability into a clean, in-language **`machine`** specification that compiles to *both* your real production transition code *and* your Quint/Lean verification model from a **single source of truth**:

```spur
-- Planned roadmap syntax
machine ValveController
  state
    mode: ValveMode
    pressureBar: Int
    eStopTripped: Bool
  end

  invariant not (eStopTripped and mode == ValveMode::Open)
  invariant pressureBar >= 0 and pressureBar <= 250

  transition openValve()
    requires not eStopTripped and pressureBar <= 180
    do
      mode = ValveMode::Open
    end

  transition tripEmergencyStop()
    ensures eStopTripped and mode == ValveMode::Closed
    do
      eStopTripped = true
      mode = ValveMode::Closed
    end
end
```

- `spur prove` proves the `invariant` holds inductively across every reachable `transition` (via Lean/SMT), while Quint explores multi-actor interleavings and generates concrete counterexample traces straight back into `spur test --replay`. Zero drift—ever.

### Pillar 3: Protocol-Checked Channels (Deadlock Freedom Across `scope`/`spawn`)

Spur's structured concurrency (`scope s do ... spawn(...) end`) already guarantees no orphan threads and no shared-memory data races (value semantics + O(1) CoW). Pillar 3 adds **lightweight compile-time channel protocols** (inspired by practical session types, without academic type gymnastics) so the compiler verifies that concurrent fibers send and receive messages in the exact right order and never deadlock waiting on each other:

```spur
-- Planned roadmap syntax
protocol WorkerJob
  send Request(payload: Bytes)
  recv Reply(status: Int)
  done
end

function runWorker(take ch: ChannelEnd<dual WorkerJob>) returns Int
do
  let req = channelRecv(edit ch)       -- Compiler knows `Request` arrives first
  channelSend(edit ch, Reply(status: handle(req.payload)))
  channelClose(take ch)                -- Linear `must`: forgetting to reply or close won't compile!
  return 0
end
```

- Because channel ends are linear (`must`), dropping a half-finished protocol or waiting in the wrong order is a **compile error**, not a 3 AM production deadlock.

### Pillar 4: Unified Math Proofs + Deterministic Fault Simulation (VOPR / `dst`)

Formal proofs verify *logic* (safety invariants, protocol ordering, bounds, arithmetic). Deterministic Simulation Testing (VOPR / `dst`) verifies *physics*—disk sector corruption, power cuts mid-write, network partitions, clock skew, and dropped hardware sensor frames.

Spur fuses both worlds using the **exact same `invariant`s**:

1. `spur prove` mathematically proves your invariants hold across all valid pure state transitions.
2. `spur sim --seeds 1_000_000 --faults power-cut,packet-drop,bit-flip` runs your compiled system inside Spur's deterministic fault simulator (`backends/vm/sim_faults.spur` + `stdlib/dst/`) and checks those exact same `invariant`s after every injected crash and restart.
3. If seed `#482,911` ever triggers an unproved external-world failure (e.g., an unhandled hardware fault path), you reproduce the entire failure bit-for-bit on any laptop with **one command**: `spur sim --replay 482911`.

### Pillar 5: `spur prove --system` Signed Whole-Binary Trust Report

When a build completes, engineers and auditors shouldn't have to guess what was proved vs. trusted. `spur prove --system` emits a deterministic, HMAC-signed **Whole-Binary Trust Report** auditing every function, every obligation, and the exact boundary of `unsafe` / `extern` code:

```text
-- Planned roadmap output: `spur prove --system --release ./package.spur`
Spur System Trust Report (schema v1 | build sha256: 9f41...c82b)
=================================================================
Functions analyzed:        412
  Proved (Tier 0 + Lean):  398  (96.6%)  [0 sorry, standard axioms only]
  Checked (SMT cross):      11  ( 2.7%)  [runtime checks retained fail-closed]
  Trusted boundary:          3  ( 0.7%)  [audited unsafe/extern hash-pinned]

Check elision (--elide-proved):
  Certified traps elided:  1,284  (HMAC sealed: SPURFACT-MAC valid)
  Uncertified traps kept:     19  (fail-closed)

Static guarantees verified:
  control_loop_tick: alloc=0, rc=0, locks=0, no_recursion, bounded_loops, static_scratch<=256B, deterministic

Audited Trust Boundary (package.spur [unsafe_hashes] matched 3/3):
  1. hal::gpio::writePinRaw      (extern C, hash 4a91...02d1)
  2. hal::can::sendFrameRaw      (extern C, hash 7c18...f910)
  3. crypto::ctMemCmp            (audited unsafe, hash 1b04...aa77)

Verdict: PASS (0 unpinned unsafe sites, 0 unverified axioms)
```

---

## Part 5 — Sovereign Lean-4-Proved Native Backend (`spur-cert/` — Zero C, Zero CompCert)

Even if your Spur program is 100% mathematically proved, there is one classic loophole left: **what if the compiler backend itself has a bug and emits wrong machine instructions?**

### Why Skip C and CompCert Completely?

The conventional shortcut is to emit C code and compile it with CompCert. That looks easy on paper, and fails in practice for three critical reasons:

1. **C Undefined Behavior (UB) baggage:** Lowering Spur's clean, overflow-trapping, alias-free value semantics through C forces you to encode every trap, exact shift, `Secret<T>` zero-wipe, and strict layout around C's UB minefield. One mismatch between your C emitter and C's abstract machine breaks the entire chain of trust.
2. **CompCert commercial license lock-in:** CompCert is *not* open-source for commercial use; it requires paid proprietary licensing from AbsInt. Building Spur's certified mode on CompCert would hand Spur's sovereignty over to a third-party vendor forever.
3. **Spur's `Core MIR` is already cleaner than C:** Spur's flat MIR has no pointer aliasing, no UB, explicit traps, explicit `Secret<T>` types, and an existing 100-theorem Lean 4 memory model (`proofs/MemoryModel/`). Compiling directly from `Core MIR` to clean machine code in Lean 4 produces a **smaller, simpler, stronger, 100% sovereign compiler** under Spur's own open-source license.

### The 5-Layer Lean 4 Architecture (`spur-cert/`)

Instead of trying to prove a million-line optimizing compiler like LLVM, `spur-cert/` uses a razor-sharp, auditable **5-layer architecture** written and proved in Lean 4:

| Layer | Responsibility | Key Invariant / Output |
|---|---|---|
| **Layer 1 — Frozen `Core MIR` Semantics** | Formal operational semantics of `core-mir-v1` in Lean 4, extending [`proofs/MemoryModel/`](../../proofs/MemoryModel/) directly. | Defines exact behavior of every arithmetic trap, bounds trap, value copy, function call, and `Secret<T>` scope. |
| **Layer 2 — Clean `RV64IM` Machine Model** | Small, exact formal specification of 64-bit RISC-V (`RV64IM`: base integer + multiply/divide) registers, stack memory, traps, and instruction semantics. (`ARM64` second, `x86-64` third.) | Simple, regular RISC ISA—~45 instructions instead of thousands of x86 legacy encodings. |
| **Layer 3 — 3 Minimal Provable Lowering Passes** | **(a) Stack-frame & volatile `Secret<T>` zero-wipe pass** (scrubs secret stack slots on every normal return *and* trap exit); **(b) Straightforward instruction selection + linear/graph register allocation** (correctness first, predictable codegen); **(c) Verified ELF/assembly encoder**. | Each pass is small enough to read and prove cleanly—no fragile speculative optimizer passes. |
| **Layer 4 — End-to-End `compile_correct` Proof** | Backward/forward simulation theorem proving that every observable trace (return values, hardware I/O writes, traps, and zeroed secret slots) of the emitted `RV64IM` binary refines the `Core MIR` source semantics. | **`0 sorry`**, axioms strictly `⊆ {propext, Classical.choice, Quot.sound}`, zero `native_decide`. |
| **Layer 5 — Native `spur-cert` Binary + QEMU Conformance** | Lean 4 compiles `spur-cert` itself into a fast standalone native executable, cross-tested on every commit against real `qemu-riscv64` execution and differential comparison against Spur's VM and LLVM outputs. | Independent ground-truth check that the Layer 2 ISA spec matches real silicon/QEMU hardware. |

### Smart v1 Scope (Ship Something Rock-Solid Fast)

Attempting to verify garbage-collected heaps, dynamic closures, and async runtimes in v1 would stall for years. Instead, `spur-cert/` v1 targets Spur's **hard real-time / safety-critical subset**—the exact subset regulators and embedded teams actually certify:

```spur
-- Planned roadmap target for `spur-cert/` v1
guarantees alloc = 0, rc = 0, locks = 0, no_recursion, deterministic
```

- Pure stack/register values, fixed arrays, records, choices, checked & elided arithmetic, loops (`bounded_loops`), `Secret<T>` zero-wipe, and volatile hardware registers (`InputRegister<T>` / `OutputRegister<T>`).
- Zero heap allocator, zero reference counting, zero lock runtime—making the v1 Lean 4 proof crisp, fast to check, and immediately useful for aerospace, automotive, medical, crypto, and embedded real-time firmware.

### Anti-Rot CI Architecture (How It Stays 100% Certified Forever)

Verified compilers historically rot because every language tweak breaks 500 proofs. `spur-cert/` eliminates proof rot structurally:

1. **Never prove surface syntax.** `spur-cert/` only ever sees the frozen `core-mir-v1` schema. Adding syntax sugar, `match` conveniences, or new stdlib helpers in `spur/` never touches a single Lean line in `spur-cert/`.
2. **4 hard CI gates on every PR to `spur-cert/`:**
   - `lake build` compiles cleanly from scratch.
   - Automated `#print axioms compile_correct` audit rejects any `sorryAx` or custom axiom.
   - `core-mir-v1` golden schema hash matches `spur/`'s exported test corpus.
   - QEMU (`qemu-riscv64`) differential conformance suite verifies `spur-cert` binaries produce bit-identical outputs and trap codes to `spur` VM & LLVM across hundreds of programs.
3. **Bonus bridge — LLVM Translation Validation (Stage 5):** Want **Sport Mode speed** *with* **Armored Mode confidence**? For hot kernels compiled with LLVM, an optional post-compile translation validator compares the `Core MIR` against LLVM's emitted machine IR using SMT/equivalence checking—giving per-build assurance even when LLVM's aggressive optimizer is turned on.

### Realistic Effort Breakdown & Top 3 Risks (`spur-cert/` v1 RISC-V)

Using agent operational units (tool-call rounds, not inflated human-year myths):

| Workstream | Estimated Effort (Effective Rounds) | What Gets Delivered |
|---|---|---|
| Layer 1: `core-mir-v1` Lean 4 semantics + loader | ~25 rounds | Verified parser/validator + operational semantics extending `proofs/MemoryModel/` |
| Layer 2: `RV64IM` ISA model + trap/MMIO model | ~25 rounds | Formal register/memory step relation + QEMU cross-check harness |
| Layer 3: 3 lowering passes (frames + `Secret<T>` wipe, isel/regalloc, ELF/asm) | ~35 rounds | Executable Lean compiler producing runnable `RV64IM` binaries |
| Layer 4: End-to-end `compile_correct` simulation proofs | ~50 rounds | Full `0 sorry` simulation theorems across all 3 passes + axiom audit |
| Layer 5: Standalone CLI, CI gates & differential QEMU test suite | ~15 rounds | Production `spur-cert` binary wired to `spur build --backend=cert` |
| **Total (`spur-cert/` v1 RISC-V)** | **~150 effective rounds** | Sovereign, Lean-4-proved native RISC-V backend |

**Top 3 Risks (and Mitigations):**
1. **ISA model vs. real silicon drift:** A proof against a buggy RISC-V spec proves the wrong thing. *Mitigation:* Cross-validate Layer 2 instruction semantics directly against the official Sail RISC-V spec and run differential QEMU tests on every commit.
2. **`Core MIR` churn breaking downstream proofs:** Frequent IR changes would slow `spur-cert/`. *Mitigation:* Freeze `core-mir-v1` strictly behind semantic versioning; new language features lower into existing `core-mir-v1` ops whenever possible.
3. **Proof-check build times growing sluggish:** Slow `lake build` hurts iteration. *Mitigation:* Modularize proofs per pass with narrow simulation interfaces and keep the v1 subset focused (`alloc = 0, rc = 0, locks = 0, no_recursion, deterministic`).

---

## Part 6 — Master 5-Stage Execution Sequence (Dependencies, Milestones & Verification Gates)

We execute this open-source blueprint in **five disciplined stages**. Every stage delivers immediate, standalone value and has a hard, binary **"Done Looks Like" verification gate** before the next stage depends on it.

| Stage | Focus | Depends On | Primary Repos | Hard "Done Looks Like" Verification Gate |
|---|---|---|---|---|
| **Stage 1** | **Trust Core & Spec Lowering** | Today's `spur/` | `spur/` | All queued language-audit soundness fixes landed (including `mirEffectResourceMask`, `ghost` fixes, `old(...)` on `Fn`, channel hardening, `c_layout` FFI validation); `forall`/`exists`, `for` invariants, `decreases`, and real `.lean` `#print axioms` verification wired with 100% green CI. |
| **Stage 2** | **Frozen `Core MIR` Seam + 6 Core Primitives** | Stage 1 | `spur/` | `spur emit --core-mir` exports versioned, content-hashed `core-mir-v1` (JSON + binary) with round-trip schema tests; `guarantees bounded_loops` / `max_iters <= N`, typed `@annotations`, integer generics, and `package.spur` internal compiler zones enforced cleanly in CI. |
| **Stage 3** | **Whole-System Formal Verification (5 Pillars)** | Stage 2 | `spur/` | Compositional HMAC `.spurproof` module summaries, `List`/`Map`/`Set`/`Pool` axioms, in-language `machine` (generating both runtime code and Quint/Lean models), unified `spur sim` VOPR/DST invariant runner, and `spur prove --system` signed trust report all passing end-to-end tests. |
| **Stage 4** | **Sovereign Verified Backend v1 (`spur-cert/` RISC-V)** | Stage 2 | `spur-cert/` | Standalone Lean-4-compiled `spur-cert` compiles the `alloc=0, rc=0, locks=0, no_recursion, deterministic` `core-mir-v1` subset to runnable `RV64IM` ELF binaries (with volatile `Secret<T>` zero-wipe); `lake build` + `#print axioms compile_correct` (`0 sorry`, standard axioms only) + QEMU differential conformance suite 100% green. |
| **Stage 5** | **`spur-cert/` ARM64 + LLVM Translation Validation + Protocol Channels** | Stages 3 & 4 | `spur/`, `spur-cert/` | `spur-cert/` adds verified `ARM64` target (matching `0 sorry` + QEMU ARM64 conformance); post-compile LLVM Translation Validation checks hot Sport-Mode kernels against `core-mir-v1`; compile-time protocol-checked channels verify deadlock freedom across `scope`/`spawn`. |

### Stage-by-Stage Summary

- **Stage 1 — Lock Down the Trust Core:** Land the audited soundness fixes and close `forall`/`exists`, `for` invariants, `decreases`, and real external `.lean` `#print axioms` verification so every later stage rests on an airtight verification base.
- **Stage 2 — Freeze the `Core MIR` Seam & Ship the 6 Core Primitives:** Define and freeze `core-mir-v1` behind `spur emit --core-mir`, and land `bounded_loops`, typed `@annotations`, integer generics, and internal `package.spur` compiler zones so `spur-cert/` and third-party backends can evolve cleanly without coupling to Spur's parser or typechecker.
- **Stage 3 — Scale Verification From 1 Function to Whole Systems:** Roll out compositional `.spurproof` caching, standard collection axioms, single-source-of-truth `machine` declarations (feeding both runtime code and Quint/Lean), VOPR/DST invariant stress testing with 1-seed replay, and `spur prove --system` signed trust reports.
- **Stage 4 — Ship Armored Mode (`spur-cert/` v1 RISC-V):** Build the 5-layer sovereign Lean 4 compiler from `core-mir-v1` straight to `RV64IM` machine code with volatile `Secret<T>` zero-wipe, `0 sorry` simulation proof, and QEMU conformance CI—completely free of C undefined behavior and CompCert licensing.
- **Stage 5 — Broaden Sovereign Verification & High-Assurance Concurrency:** Extend `spur-cert/` to `ARM64` (covering embedded ARM controllers, Apple Silicon, and aerospace/automotive SoCs), add optional LLVM Translation Validation to bridge Sport Mode speed with Armored Mode assurance, and ship compile-time protocol-checked channels across `scope`/`spawn`.

---

## Related Reading

- **[Chapter 06 — Effects & Static Guarantees](./06_effects_and_static_guarantees.md):** Today's 9-effect lattice and post-lowering `guarantees` (`alloc = 0, rc = 0, locks = 0, no_recursion, static_scratch <= N, deterministic`).
- **[Chapter 08 — Contracts, Ghost Code & Verification](./08_contracts_ghost_and_verification.md):** Today's runnable contracts, ghost erasure, universal `law`s, 6 prover modes, and `--elide-proved`.
- **[Spur: The Math-Native Systems Paradigm](./MATH_POWERHOUSE.md):** Companion blueprint covering Spur's math receipts today and the 4 core math primitives + 21-superpower roadmap.
- **[Verification Model](../../prove/VERIFICATION_MODEL.md) & [Architectural Zones](../../docs/ZONES.md):** Deep dives into Spur's fail-closed prover pipeline and `package.spur` zone enforcement.
