# Chapter 06 — Effects & Static Guarantees

Most languages force you to trust comments and code review for the questions that matter most in production: *Can this JSON parser secretly open a network socket? Does this audio callback allocate on the heap or grab a lock three helpers deep? Will this embedded control loop blow the stack or recurse?* Spur takes a distinct path: **functions are pure by default over a 9-bit capability lattice (`effects`), third-party dependencies are sandboxed by `package.spur`, and real-time / zero-allocation / deterministic requirements are proved across the entire post-lowering call graph (`guarantees`) before your code ever runs.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** a monadic functional language burying your code in effect transformers, **not** C/C++ relying on tribal knowledge and code-review vigilance for real-time safety, and **not** a runtime sandbox bolting permissions on after the fact. Effects and static guarantees are built directly into Spur's compiler pipeline so four things stay effortless:

- **Pure by default, zero hidden side effects.** If a function signature has no `effects` clause, the compiler proves it performs zero heap allocations, zero I/O, zero network calls, zero filesystem writes, zero subprocess spawns, zero hardware access, zero FFI, and zero concurrency. Reading the signature tells you the whole truth.
- **Supply-chain sandboxing at compile time (`package.spur`).** A dependency's allowed capabilities live right in `package.spur`. A CSV parser granted no effects cannot quietly add an HTTP call or shell out to a subprocess in a minor version update—the build fails immediately.
- **One language from GPU shaders to hosted servers.** Because effects form a small 9-bit lattice formally verified in `kernels/effects.spur`, the compiler knows immediately which code can run on GPUs (`effects none`), PLCs (`effects none` or `effects [hw]`), or hosted native/WASM targets—with zero `#ifdef` hacks.
- **Turn "real-time / zero-alloc / deterministic" from hope into a build-time proof (`guarantees`).** Knowing what a function *asks* to do (`effects`) is only half the story. For audio callbacks, trading loops, firmware interrupts, and deterministic simulations, you also need proof of what the lowered machine-level IR *actually* does—no hidden reference-count churn, no hidden locks, no recursion cycles, bounded stack scratch, and no nondeterministic floating-point or OS calls anywhere in the reachable call graph.

---

## 2. Simple Mental Model

Picture an international airport with two completely independent checks:

1. **`effects` = Airport Security Badges (Front-Door Capability Check).**
   Every function wears a visible badge listing which restricted areas it is allowed to enter (`alloc`, `io`, `log`, `net`, `hw`, `ffi`, `concurrent`, `fs`, `proc`).
   - **No badge (`effects none` or omitted):** Pure math and stack data only. Allowed everywhere—including GPU shaders and contracts.
   - **Badge inheritance (transitive propagation):** If function A calls function B, A must carry *at least* every badge B carries. A pure function can never call an `[alloc]` or `[io]` helper behind your back.
   - **Strict callback badges:** If a higher-order function accepts a callback typed `Fn(...) returns Int effects [alloc]`, you can pass a *stricter* callback (such as a pure `effects none` function—carrying fewer badges is always safe), never a callback that needs *extra* badges like `[io]`.

2. **`package.spur` = Security Checkpoint for Outside Contractors.**
   When you bring in a third-party library, `package.spur` caps which badges that library's namespace is allowed to hold:
   - Grant nothing (`use acme::csv "^0.1.0"`) → the entire dependency must be 100% pure (`effects none`).
   - Grant only what it needs (`use acme::reader "^0.1.0" effects [alloc, fs]`) → it can allocate and read files, never touch `net` or `proc`.

3. **`guarantees` = Post-Compile X-Ray Scan (Whole-Call-Graph Proof on Lowered MIR).**
   Security badges tell you what a function *declares* at the front door. **`guarantees` runs an X-ray scan on the lowered MIR after secrets and Copy-on-Write ownership have been lowered**, walking the **entire reachable call graph** from your function down to every helper and runtime call:
   - `alloc = 0` — zero heap or arena allocations anywhere in the call graph.
   - `rc = 0` — zero reference-count retains, releases, clones, CoW detaches, or drops.
   - `locks = 0` — zero locks, channel/fiber synchronization, blocking ops, or GPU barriers.
   - `no_recursion` — zero direct or mutual recursion cycles.
   - `static_scratch <= N` — total portable MIR stack scratch bytes along the heaviest branch and call path stay within `N` bytes.
   - `deterministic` — zero clocks, globals, I/O, network, concurrency, FFI, hardware, or cross-platform-varying floating-point ops.

   Best of all, the X-ray scan is **fail-closed**: if the call graph hits an opaque `extern` function, `inlineAsm`, function-pointer call, or unknown runtime symbol, the compiler refuses to guess and rejects the guarantee.

---

## 3. How to Use It

### Pure by Default, Explicit `effects none`, and `effects [...]`

Omit `effects` (or write `effects none`) for pure functions. When a function allocates, prints, or touches another capability, declare its badges in alphabetical order (the canonical order `spur fmt` writes: `alloc, concurrent, ffi, fs, hw, io, log, net, proc`):

```spur
-- Pure by default (`effects none` omitted).
function addBonus(base: Int, bonus: Int) returns Int
do
  return base + bonus
end

-- Explicit `effects none` means the exact same thing.
function clampScore(score: Int, ceiling: Int) returns Int effects none
do
  if score > ceiling
    return ceiling
  end
  return score
end

-- String concatenation and `intToString` allocate, so `effects [alloc]` is required.
function formatLabel(prefix: String, amount: Int) returns String effects [alloc]
do
  return prefix + ": " + intToString(amount)
end

-- Multiple effects are listed in alphabetical order (`alloc`, then `io`).
function announceScore(prefix: String, amount: Int) returns Int effects [alloc, io]
do
  let line = formatLabel(prefix, amount)
  return printText(line)
end
```

### Transitive Effect Propagation

Calling an effectful helper automatically requires the caller to hold every effect that helper declares—while pure helpers can be called freely from anywhere:

```spur
function buildSummary(prefix: String, base: Int, bonus: Int) returns String effects [alloc]
do
  let combined = addBonus(base, bonus)
  return formatLabel(prefix, combined)
end
```

Here `buildSummary` calls pure `addBonus` (no extra badges needed) and allocating `formatLabel` (requires `alloc`), so `buildSummary` declares `effects [alloc]`.

### Strict Callback Effect Subtyping

A callback passed into a `Fn(...)` parameter must have effects that are a **subset** (`⊆`) of the `Fn` parameter's declared effects:

```spur
function doubleScore(score: Int) returns Int
do
  return score * 2
end

function measureFormatted(score: Int) returns Int effects [alloc]
do
  let rendered = intToString(score)
  return stringLength(rendered)
end

function applyScoreRule(rule: Fn(score: Int) returns Int effects [alloc], score: Int) returns Int effects [alloc]
do
  return rule(score)
end

function callbackSubtypingDemo() returns Int effects [alloc]
do
  -- Pure `doubleScore` (`none` ⊆ `[alloc]`) fits cleanly.
  let fromPure = applyScoreRule(doubleScore, 21)
  -- Allocating `measureFormatted` (`[alloc]` ⊆ `[alloc]`) also fits.
  let fromAlloc = applyScoreRule(measureFormatted, 1000)
  return fromPure + fromAlloc
end
```

### Sandboxing Dependencies in `package.spur`

In a project's `package.spur` manifest, declare the exact effect ceiling for each third-party dependency namespace:

```spur
package ledger_service "0.1.0"
  entry app::main
  use acme::csv "^0.1.0"                          -- pure only (`effects none`)
  use acme::reader "^0.1.0" effects [alloc, fs]   -- heap + filesystem only
  use acme::runner "^0.1.0" effects [alloc, proc] -- heap + subprocess only
end
```

If any function or closure inside `acme::reader` declares `effects [net]` or `effects [proc]`, `spur` rejects the build with a dependency capability violation citing the exact file, line, and unauthorized effect.

### Post-Lowering Static `guarantees` (Single-Line, Multi-Line & Repeated)

Attach `guarantees` clauses after the signature (freely interleaved with `requires`, `ensures`, and `decreases`). Write all clauses on one comma-separated line, wrap across lines after commas, or split across repeated `guarantees` lines:

```spur
function stepAccumulator(total: Int, delta: Int) returns Int
do
  return total + delta
end

-- All six guarantees proved across `computeFrameScore` -> `stepAccumulator` and `clampScore`.
function computeFrameScore(initial: Int, step: Int) returns Int
  guarantees alloc = 0, rc = 0, locks = 0, no_recursion, static_scratch <= 128, deterministic
do
  let first = stepAccumulator(initial, step)
  let second = stepAccumulator(first, step)
  return clampScore(second, 100)
end

-- Equivalent multi-line comma and repeated `guarantees` form.
function boundedIncrement(value: Int, ceiling: Int) returns Int
  guarantees alloc = 0,
    rc = 0
  guarantees no_recursion, deterministic
do
  return clampScore(value + 1, ceiling)
end
```

`guarantees` is a contextual keyword—existing identifiers or functions named `guarantees` continue to work normally outside a function contract header.

---

### Won't Compile (By Design)

**1. Missing effect badge in a pure function** — effect violation (see [`bad_missing_effect.spur`](./examples/06_effects/bad_missing_effect.spur)):

```spur
-- Won't compile: `+` on `String` requires `effects [alloc]`,
-- which a pure function (default `effects none`) does not hold.
function greetPure(name: String) returns String
do
  return "hello, " + name
end
```

**2. Transitive allocation under `guarantees alloc = 0`** — post-lowering MIR guarantee violation (see [`bad_guarantee_alloc.spur`](./examples/06_effects/bad_guarantee_alloc.spur)):

```spur
function makeGreeting(name: String) returns String effects [alloc]
do
  return "hi " + name
end

-- Won't compile: calling `makeGreeting` requires `effects [alloc]`, and `guarantees alloc = 0`
-- rejects any function whose effect mask or lowered call graph may allocate.
function audioCallback(name: String) returns Int effects [alloc]
  guarantees alloc = 0
do
  let greeting = makeGreeting(name)
  return stringLength(greeting)
end
```

**3. Recursion under `guarantees no_recursion`** — call-graph cycle violation (see [`bad_guarantee_recursion.spur`](./examples/06_effects/bad_guarantee_recursion.spur)):

```spur
-- Won't compile: `guarantees no_recursion` rejects direct or mutual call cycles.
function sumDown(remaining: Int) returns Int
  guarantees no_recursion
do
  if remaining <= 0
    return 0
  end
  return remaining + sumDown(remaining - 1)
end
```

**4. Passing a callback with extra effects beyond the `Fn` parameter's signature** — higher-order effect violation:

```spur
function emitLine(score: Int) returns Int effects [alloc, io]
do
  return printText(intToString(score))
end

-- Won't compile: even though `runStrict` holds `[alloc, io]`, `applyScoreRule`
-- only permits callbacks with `effects [alloc]`, not `[io]`.
function runStrict() returns Int effects [alloc, io]
do
  return applyScoreRule(emitLine, 10)
end
```

**5. Floating-point arithmetic under `guarantees deterministic`** — nondeterminism violation:

```spur
-- Won't compile: IEEE floating-point ops can vary across hardware FMA/rounding/NaN rules,
-- so `guarantees deterministic` rejects float arithmetic, float math, and float casts.
function approxScale(value: Float) returns Float
  guarantees deterministic
do
  return value * 1.5
end
```

---

## 4. Good to Know & Edge Cases

> [!NOTE]
> **Honest current caveats & queued Domain 06 cleanups:** All working snippets in this chapter compile cleanly today. The following gaps are queued for upcoming compiler cleanup batches:
> - **`fs` and `proc` stdlib migration & `deterministic` mask bug:** The 9-effect lattice (`kernels/effects.spur`), parser, checker, and `package.spur` sandbox already distinguish `fs` and `proc`. However, two follow-ups remain queued: (1) `ir/ownership_resource_table.spur::mirEffectResourceMask` does not yet set the nondeterminism bit for `fs`/`proc` (queued in **Batch A**), and (2) `stdlib.fs` and `stdlib.proc` currently still declare `effects [io]` rather than `[fs]`/`[proc]` (queued in **Batch B**).
> - **`Decimal` currently heap-allocates in MIR:** Today `Decimal` is represented as a runtime handle, so `Decimal` literals and arithmetic (`+`, `-`, `*`, unary `-`) compile in `effects none` functions yet trip `guarantees alloc = 0, rc = 0` during post-lowering MIR verification. Upgrading `Decimal` to a stack-inline 128-bit value (like `Int128`) so exact base-10 math genuinely allocates 0 bytes is queued in **Batch C**.
> - **Scalar `Secret<Int>` and `guarantees alloc = 0, rc = 0` (Batch A):** Even though `secret(42)` is pure (`effects none`), scalar `Secret<Int>` currently lowers through `MirExpressionDeepClone`/managed return in MIR and falsely trips `guarantees alloc = 0, rc = 0` (while `locks = 0, no_recursion, deterministic` pass cleanly); fixing scalar `Secret<T>` MIR lowering is queued in **Batch A**.
> - **Redundant `effects []` and duplicates (`effects [alloc, alloc]`):** Today's parser accepts empty `effects []` and duplicate effect names. Rejecting both (write `effects none` or omit `effects` instead) is queued in **Batch A**.
> - **Stale 7-effect diagnostics:** Three compiler messages/comments still mention the older 7-effect list (`gpu_stages.spur:213`, `extern_standard.spur:182`, `parse_messages.spur:91`) and are queued for cleanup in **Batch A** alongside the stale comment on `calls_matching.spur::clampEffects`.

- **What `static_scratch <= N` measures (and what it does not):** `static_scratch <= N` computes a portable, overflow-checked upper bound on MIR stack frame bytes across the heaviest branch and acyclic call path (parameters, `edit` pointer slots = 8 bytes, local slots, `match` scrutinee/bindings, and aggregate materialization temporaries). As a practical rule of thumb, estimated MIR scratch also includes contract and record-invariant check temporaries, so it can be noticeably larger than raw struct field bytes. It is a portable IR budget—it does **not** include backend-specific CPU register spills, callee-saved register pushes, or return-address linkage overhead, so leave reasonable headroom on tight embedded stacks.
- **Uninstantiated generic `guarantees` fail closed:** `guarantees` is verified on monomorphized lowered MIR. If a generic function declares `guarantees ...` and is never called with concrete types anywhere in the checked program, `spur check` rejects it (`"declares guarantees but has no concrete instantiation to verify"`) rather than silently skipping the proof.
- **Fail-closed MIR boundary:** Any reachable `extern` function, `inlineAsm`, function-pointer call (`callFnPtr*`), unknown `spur_runtime_*` / `$*` intrinsic, or duplicate MIR function definition fails closed on `guarantees`. If a function's call graph crosses into opaque C or assembly, the compiler refuses to certify `alloc = 0`, `rc = 0`, `locks = 0`, `no_recursion`, `static_scratch`, or `deterministic`.
- **Zero cost when unused, always enforced when present:** `spur check` runs post-lowering `guarantees` verification automatically—even when `--verify-mir=off` is passed. Programs with zero `guarantees` clauses skip MIR lowering in `spur check` completely (`indexHasGuarantees` fast path).
- **Hidden `alloc` and `rc` operations to watch for:** Copying an `Own<T>` (or any record containing `Own<T>`) deep-clones and requires `effects [alloc]`. Wrapping heap text/bytes in `secret(String)` or `secret(Bytes)` also allocates a scrubbed secret buffer and requires `effects [alloc]`. Passing or copying CoW containers (`List`, `Map`, `Set`, `Queue`, `Pool`, `Bytes`) touches reference counts and therefore violates `guarantees rc = 0` even when no heap allocation occurs.
- **Secret sinks & target caps:** Seven of the nine effects (`io`, `log`, `net`, `hw`, `ffi`, `fs`, `proc`) are **secret sinks**—the compiler forbids passing `Secret<T>` into any callee holding them (`alloc` and `concurrent` keep data inside the program and are not sinks). Across execution targets, GPU shaders (`wgsl`, `glsl`, `spirv`, `msl`) allow only `effects none`, PLC Structured Text (`st`) allows only `effects none` or `effects [hw]`, and hosted targets allow all 9 effects.

---

## 5. Quick-Reference Capability Tables

### The 9 Canonical Effects (`kernels/effects.spur`)

Canonical `spur fmt` alphabetical order: `alloc`, `concurrent`, `ffi`, `fs`, `hw`, `io`, `log`, `net`, `proc`.

| Effect | Secret Sink? | May Suspend? | Hosted Only? | Raises Tier to `Alloc`? | What It Permits |
|---|---|---|---|---|---|
| `none` *(default)* | No | No | No | No | Pure computation (`FIR`-eligible; allowed on GPU, PLC, and hosted targets) |
| `alloc` | No | No | Yes | Yes | Heap allocation (`List`, `Map`, `Set`, `Queue`, `Pool`, `Bytes`, `Own`, `String` `+`/`intToString`, `secret(String)`/`secret(Bytes)`; `FIR`-eligible) |
| `io` | **Yes** | **Yes** | Yes | Yes | Console / host / general I/O |
| `log` | **Yes** | No | Yes | Yes | Structured logging and diagnostics sinks |
| `net` | **Yes** | **Yes** | Yes | Yes | Network sockets and RPC |
| `hw` | **Yes** | No | No | No | Hardware / PLC / MMIO device registers, atomics, and ambient globals |
| `ffi` | **Yes** | No | Yes | No | Foreign C-ABI `extern function` calls |
| `concurrent` | No | **Yes** | Yes | Yes | Structured fibers (`scope`, `spawn`, `select`) and channels |
| `fs` | **Yes** | **Yes** | Yes | Yes | Filesystem access *(today `stdlib.fs` still uses `[io]`; migration to `[fs]` queued in Batch B)* |
| `proc` | **Yes** | **Yes** | Yes | Yes | Subprocess / process control *(today `stdlib.proc` still uses `[io]`; migration to `[proc]` queued in Batch B)* |

### The 6 Static `guarantees` Clauses (`ir/guarantees*.spur`)

| Clause | Exact Syntax | What the Post-Lowering Call-Graph Scan Proves |
|---|---|---|
| Zero heap allocation | `alloc = 0` | No heap/arena allocations anywhere in the reachable lowered MIR call graph |
| Zero reference counting | `rc = 0` | No refcount retain/release/clone/CoW/drop ops anywhere in the call graph |
| Zero locks / blocking | `locks = 0` | No locks, blocking waits, fiber/channel synchronization, or GPU barriers |
| Acyclic call graph | `no_recursion` | No direct or mutual recursion cycles anywhere in the reachable call graph |
| Bounded MIR stack scratch | `static_scratch <= N` | Portable MIR stack scratch along heaviest branch + acyclic call path is `<= N` bytes (`0 <= N <= 4611686018427387903`; rejects recursion) |
| Bit-repeatable determinism | `deterministic` | No clocks, globals, I/O, network, concurrency, FFI, hardware, or floating-point arithmetic/math/casts |

### Runnable Fixtures

- Working example (all 6 `guarantees`, pure default, `effects none`, `effects [alloc]`, transitive propagation, callback subtyping): [`examples/06_effects/good_effects_and_guarantees.spur`](./examples/06_effects/good_effects_and_guarantees.spur)
- Rejected pure function performing `[alloc]` string concatenation: [`examples/06_effects/bad_missing_effect.spur`](./examples/06_effects/bad_missing_effect.spur)
- Rejected `guarantees alloc = 0` function that transitively allocates: [`examples/06_effects/bad_guarantee_alloc.spur`](./examples/06_effects/bad_guarantee_alloc.spur)
- Rejected recursive function declaring `guarantees no_recursion`: [`examples/06_effects/bad_guarantee_recursion.spur`](./examples/06_effects/bad_guarantee_recursion.spur)
