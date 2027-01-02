# Chapter 08 — Contracts, Ghost Code & Verification

Most systems languages force an ugly choice: either ship unchecked C/C++ with `#ifdef NDEBUG` deleting every `assert(...)` in release builds (hoping your tests caught every edge case), or abandon systems programming altogether for an academic proof assistant that demands a PhD just to write a loop. Spur takes a distinct path: **gradual, built-in verification where contracts, erased ghost models, universal `law`s, a tiered math prover (`tier0`, SMT with Z3/Bitwuzla cross-checking, and Lean 4), and certified `--elide-proved` check deletion live inside one everyday systems language—turning formal proof directly into C-level speed.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** a proof assistant pretending to be a systems language, **not** a C compiler hoping `-DNDEBUG` doesn't strip the one check that mattered, and **not** a linter bolted on after the fact. Verification is woven directly into Spur's compiler pipeline so you can dial rigor up one function at a time without paying a PhD tax:

- **Start at zero ceremony, dial up where bugs hurt most.** Plain Spur code already traps integer overflow, division by zero, out-of-range casts, and out-of-bounds indexing safely at runtime. Add `requires`, `ensures`, `invariant`, `decreases`, `ghost`, and `law` only on the invariants, data structures, and kernels that deserve mathematical certainty.
- **No `-DNDEBUG` gamble—proofs earn speed.** Deleting checks by hand in release builds gambles your memory safety on test coverage. Spur's `--elide-proved` release gate (proved sound in Lean 4 via `kernels/elide.spur` and signed with a fail-closed HMAC seal) deletes a runtime CPU or GPU check **only** when the prover mathematically certifies that the check can never fail.
- **Ghost code costs literally zero bytes at runtime.** Specification-only `ghost` functions, `ghost` choices, and `ghost` record fields let you attach clean mathematical models to low-level code while the compiler erases every trace of them before runtime codegen—formally proved in Lean 4 (`proofs/MemoryModel/Erasure*.lean`).
- **Grounded in real proofs, not marketing promises.** Spur's own memory model and ownership semantics are backed by **100 Lean 4 theorems (`0 sorry`, zero custom axioms)** in `proofs/MemoryModel/` plus **20 Lean-proved microkernels** in `kernels/` (with 6 stateful lifecycles also cross-checked by Quint model checking and `--replay` traces).

> [!TIP]
> **Want the full whole-system verification & sovereign certified backend roadmap?** See [**Spur: Whole-System Certification & Sovereign Verified Codegen Blueprint**](./CERTIFICATION_VISION.md) for verified receipts today plus the phased open-source architecture for whole-system proofs, the frozen `Core MIR` seam, and the Lean-4-proved `spur-cert/` native backend (zero C, zero CompCert).

---

## 2. Simple Mental Model

Four everyday pictures make Spur's entire verification stack click immediately:

1. **Contracts (`requires`, `ensures`, `invariant`, `decreases`) = built-in safety checklists printed right on the blueprint.**
   - `requires` is the **entry checklist** a caller must satisfy before stepping inside.
   - `ensures` is the **exit checklist** the function promises to satisfy before handing back `result` (and `old(...)` remembers what an `edit` parameter looked like when it walked in).
   - `record` `invariant` is the **permanently-valid-state rule** enforced automatically at every public boundary (construction, function entry, `edit`-parameter exit, and function return)—while letting internal multi-step mutations pass cleanly through temporary intermediate states.
   - `while` `invariant` + `decreases` tell the prover what stays true on every lap and what countdown hits zero so the loop is guaranteed to finish.
2. **Ghost code (`ghost function`, `ghost choice`, `ghost` record field) = pencil construction lines completely erased before building the machine.**
   Drafting engineers draw faint pencil helper lines on a blueprint so they can prove two gears align—and erase every pencil mark before cutting steel. In Spur, `ghost` items exist strictly for contracts and proofs; runtime code can never read or call them, and `ExecutableMir` strips them out completely so they occupy zero bytes and zero CPU cycles.
3. **Laws (`law ... proof auto | lean <Name> | tested`) = universal math rules checked for every input.**
   A `test` checks a handful of concrete examples (`countUp(10) == 10`). A `law` states a property over *every* valid input (`for every limit in 0..500, countUp(limit) == limit`)—verified automatically by the prover (`proof auto`), linked to a hand-written Lean theorem (`proof lean <Name>`), or exercised by property testing/fuzzing (`proof tested`).
4. **Tiered prover + `--elide-proved` = a three-gear math inspector + a tamper-proof wax seal that turns safety into C-level speed.**
   - **Gear 1 — Tier 0 (`--solver tier0`):** Millisecond interval arithmetic, bitmask narrowing, and a 7-rule certificate kernel (`prove/cert_check.spur`) that handles most everyday bounds, overflow, cast, and contract checks locally with `Certified` trust.
   - **Gear 2 — SMT (`--solver z3`, `--solver bitwuzla`, `--solver cross`):** Bit-accurate SMT solvers for tricky arithmetic, bitwise operations, and fast counterexamples—with `--solver cross` running **both Z3 and Bitwuzla** to cross-check each other.
   - **Gear 3 — Lean 4 Kernel (`--solver lean` / `--lean`):** Full kernel-checked proofs (`0 sorry`, standard axioms only, zero `native_decide`) for loops, algebraic laws, signed `Int64` bit math, and `SimdVec` theorems—also granting `Certified` trust.
   - **The Wax Seal (`--elide-proved`):** Enabled by default on `spur build --release` (and wired into `spur emit` for GPU shaders too). Only `Certified` facts (`Tier 0` or `Lean 4`) matching the exact target-resolved `FIR` hash and HMAC signature can delete a runtime trap or rewrite a certified GPU buffer access to `$unchecked`. Unproved or merely `SmtChecked` body sites stay fail-closed and keep their runtime checks.

---

## 3. How to Use It

### Function Contracts: `requires`, `ensures`, `result`, and `old(...)`

Attach pure boolean `requires` and `ensures` clauses directly between a function's signature and `do`. Inside `ensures`, `result` names the return value and `old(expr)` captures the entry value of an `edit` parameter before the body mutates it:

```spur
record Account
  balance: Int
  invariant balance >= 0
end

function makeAccount(openingBalance: Int) returns Account
  requires openingBalance >= 0
  ensures result.balance == openingBalance
do
  return Account(balance: openingBalance)
end

function deposit(edit account: Account, amount: Int)
  requires amount >= 0 and amount <= 1000
  requires account.balance <= 100000
  ensures account.balance == old(account).balance + amount
do
  account.balance = account.balance + amount
end
```

Notice how `record Account` checks `balance >= 0` at **four** clean boundaries—construction (`Account(...)`), function entry, `edit`-parameter exit, and function return—not on every intermediate line inside a function body. Because `deposit` receives an `Account`, the prover automatically knows `account.balance >= 0` at entry; combined with `requires account.balance <= 100000` and `amount <= 1000`, Tier 0 proves both overflow safety and `ensures` with zero manual hints.

### Loop Verification: `while` `invariant` and `decreases`

Add `invariant` clauses (all invariants come before `decreases`) and a single non-negative `decreases` measure to a `while` loop so the prover can verify both partial correctness and termination:

```spur
function countUp(limit: Int) returns Int
  requires limit >= 0 and limit <= 500
  ensures result == limit
do
  var index = 0
  while index < limit
    invariant 0 <= index and index <= limit
    decreases limit - index
    index = index + 1
  end
  return index
end
```

Every iteration keeps `0 <= index <= limit` intact while `limit - index` strictly shrinks toward `0`, so when `index < limit` turns false, the prover immediately concludes `index == limit`.

### Ghost Code: Erased Pencil Lines (`ghost choice`, `ghost` Fields, `ghost function`)

Use `ghost` to attach pure specification models to runtime data structures. Runtime code may initialize or update a `ghost` field (those right-hand sides are checked in a ghost context and erased in `ExecutableMir`), while runtime code can never read a `ghost` field, call a `ghost function`, or construct/match a `ghost choice`:

```spur
ghost choice AuditTrail
  TrailEmpty
  TrailActive(count: Int)
end

ghost function makeTrail(count: Int) returns AuditTrail
  requires count >= 0
do
  if count == 0
    return TrailEmpty
  end
  return TrailActive(count: count)
end

record TrackedSlot
  liveCount: Int
  ghost trail: AuditTrail
end

function makeTrackedSlot(count: Int) returns TrackedSlot
  requires count >= 0
  ensures result.liveCount == count
do
  return TrackedSlot(liveCount: count, trail: makeTrail(count))
end

function advanceTrackedSlot(edit slot: TrackedSlot)
  requires slot.liveCount >= 0 and slot.liveCount < 1000
  ensures slot.liveCount == old(slot).liveCount + 1
do
  slot.liveCount = slot.liveCount + 1
  slot.trail = makeTrail(slot.liveCount)
end
```

In compiled native/VM/WASM code, `AuditTrail`, `makeTrail`, the `trail` field on `TrackedSlot`, and the `slot.trail = ...` assignment vanish completely—zero memory footprint and zero instructions emitted.

### Higher-Order Behavioral Contracts (`Fn` Types)

Attach `requires` and `ensures` directly onto `Fn(...)` / `FnOnce(...)` types so higher-order functions enforce behavioral subtyping both statically (in `spur prove`) and at runtime:

```spur
function bumpOne(value: Int) returns Int
  requires value > 0 and value < 1000
  ensures result >= value
do
  return value + 1
end

function applyMonotone(
  step: Fn(input: Int) returns Int requires input > 0 and input < 1000 ensures result >= input,
  amount: Int
) returns Int
  requires amount > 0 and amount < 1000
  ensures result >= amount
do
  return step(amount)
end

function runMonotone(amount: Int) returns Int
  requires amount > 0 and amount < 1000
  ensures result >= amount
do
  return applyMonotone(bumpOne, amount)
end
```

When passing `bumpOne` into `applyMonotone`, Spur verifies behavioral subtyping: the slot's precondition implies `bumpOne`'s precondition (contravariant), and `bumpOne`'s postcondition implies the slot's postcondition (covariant).

### Universal Algebraic Laws (`law ... proof auto | tested | lean <Name>`)

A `law` declares a universally quantified theorem over read-only parameters, allowing interleaved `requires`, `let` bindings, and at least one `ensures`, plus an optional proof mode (`proof auto` by default, `proof tested` for property testing, or `proof lean <TheoremName>`):

```spur
law countUpMatchesLimit(limit: Int)
  requires limit >= 0 and limit <= 500
  let counted = countUp(limit)
  ensures counted == limit
  ensures counted + counted == limit + limit
  proof auto
end
```

Run the prover across any file or package from the CLI:

```text
spur prove file.spur                    -- Tier 0 local intervals + 7-rule cert kernel
spur prove --entry app::kernel file.spur -- Prove one FIR function cleanly (exit 0 even if sibling functions are non-FIR)
spur prove --solver auto file.spur      -- Tier 0 -> SMT -> Lean escalation (with HMAC cache)
spur prove --solver cross file.spur     -- Cross-check SMT obligations with both Z3 and Bitwuzla
spur prove --lean file.spur             -- Full Lean 4 kernel proofs (0 sorry, standard axioms only)
spur build --release file.spur          -- Enables certified --elide-proved check deletion by default
```

---

### Won't Compile (By Design)

**1. Leaking a `ghost function` or `ghost` record field into runtime code** — ghost erasure boundary violation (see [`bad_ghost_leak.spur`](./examples/08_verification/bad_ghost_leak.spur)):

```spur
record Buffer
  size: Int
  ghost modelCount: Int
end

ghost function readModel(buffer: Buffer) returns Int
do
  return buffer.modelCount
end

-- Won't compile: runtime code cannot call a `ghost function` or read a `ghost` field.
function leakGhostValue(buffer: Buffer) returns Int
do
  return readModel(buffer) + buffer.modelCount
end
```

**2. Calling an effectful function inside a contract** — contracts and specifications must be pure (`effects none`), even when the enclosing function declares effects (see [`bad_contract_effect.spur`](./examples/08_verification/bad_contract_effect.spur)):

```spur
function logCheck(value: Int) returns Bool effects [io]
do
  return value > 0
end

-- Won't compile: `requires` cannot call an `effects [io]` function.
function processRequest(value: Int) returns Int
  effects [io]
  requires logCheck(value)
do
  return value
end
```

**3. Mutating a non-ghost local inside a ghost field expression** — ghost code can never influence runtime execution:

```spur
record Counter
  value: Int
  ghost shadow: Int
end

-- Won't compile: cannot mutate non-ghost variable `tick` in a ghost field initializer.
function badCounter() returns Int
do
  var tick = 0
  let counter = Counter(value: 1, shadow: if true
    tick = 1
    1
  else
    0
  end)
  return counter.value + tick
end
```

**4. Recursive `ghost function` without a `decreases` measure** — ghost functions must be pure and terminating:

```spur
-- Won't compile: recursive `ghost function` must declare a `decreases` clause.
ghost function badCountdown(value: Int) returns Int
do
  if value <= 0
    return 0
  end
  return value + badCountdown(value - 1)
end
```

---

## 4. Good to Know & Edge Cases

> [!NOTE]
> **Honest Today vs. Queued Status:** Every working snippet in this chapter compiles and proves cleanly with today's compiler. The following verification features and edge cases are queued for upcoming compiler cleanup batches so you know exactly what is wired end-to-end today vs. queued:
> - **`forall` / `exists` quantifiers (Batch C):** `forall i in lo..hi => pred` and `exists i in lo..hi => pred` are **parsed and typechecked today**, while IR lowering (`ir/flat_expressions.spur`) and formal backend emission are queued in **Batch C**. Do not use them in code you expect to run or prove until Batch C lands.
> - **`for` loop invariants & function-level `decreases` (Batch C):** `while` `invariant` + `decreases` lower to `ProofMir` and verify end-to-end today. `for` loop `invariant` clauses (`ir/flat_loops.spur`) and function-level `decreases` clauses (`ir/flat_contracts.spur`) are **parsed and typechecked today**, while `ProofMir`/`FIR` lowering is queued in **Batch C**. Also, `decreases` currently accepts `Int`/`Int64`/`UInt64` on functions and will be unified to accept any integer scalar on both `function` and `while` in **Batch A**.
> - **External `proof lean <TheoremName>` file loading (Batch A warning + Batch C wiring):** `proof auto` and `proof tested` work end-to-end today, and `spur prove --lean` generates and kernel-checks Lean 4 proofs automatically. Today, `proof lean <TheoremName>` parses and records the external theorem reference, while real external `.lean` lookup + `#print axioms` verification is queued in **Batch C** (with an explicit warning queued in **Batch A** so hand proofs are never silently skipped without notice).
> - **Two `ghost function` checker bugs (Batch A):** Today `frontend/flat_check/body_names.spur:234–236, 265–274` (1) sets `calledSelf` whenever a `ghost function` calls *any* other `ghost function` (falsely demanding `decreases` on non-recursive ghost helpers), and (2) rejects calling normal pure `effects none` user functions from inside a `ghost function` (allowing only other ghost functions and pure builtins). Both fixes are queued in **Batch A**.
> - **`self` in `record` `invariant`s (Batch A):** Today `record` `invariant` clauses bind bare field names (`invariant balance >= 0`), unlike `type ... where` which binds `self`. Binding `self` alongside bare field names (`contracts_clauses.spur:92–97`) so both `self.balance >= 0` and `balance >= 0` work uniformly is queued in **Batch A**.
> - **`old(...)` inside `Fn`-type `ensures` (Batch A):** Today `old(...)` works soundly on normal function `ensures` clauses (`ir/flat_contracts.spur`), while `emitFunctionTypeEnsures` (`ir/flat_contracts.spur:230–290`) does not yet capture `old(...)` *before* calling a `Fn`-typed value. Fixing pre-call `old(...)` capture for `Fn` calls is queued in **Batch A**—avoid `old(...)` in `Fn`-type `ensures` until then.
> - **Record `invariant`s inside `requires` overflow checks (Batch A):** Today, record parameter `invariant`s are assumed inside function bodies and `ensures`, but are not yet assumed when proving arithmetic overflow *inside* a function's `requires` clauses. Until that Batch A fix lands, guard arithmetic inside `requires` directly (e.g. `requires a.balance >= 0 and a.balance - amount >= 0` or `requires amount <= a.balance`).
> - **Whole-file `spur prove` with mixed FIR + non-FIR functions & `default`/`target(...)` dispatch (Batch A):** Today, functions outside the FIR fragment (such as shell helpers using `Secret<T>`, `List<T>`, `String`, or `edit` calls) and `default`/`target(...)` multi-target functions are reported as `SKIPPED` by `spur prove`, and whole-file `spur prove` exits `1` whenever any function is `SKIPPED` even if 100% of checked obligations are `PROVED`. Use `--entry <fn>` to prove individual FIR functions cleanly with exit `0` (`--entry` targets `function` declarations, not `law`s); separating skipped-only exit behavior (or adding `--allow-skipped`) is queued in **Batch A**.

### What `--elide-proved` Deletes Today (Honestly)

Spur's check elision pipeline (`kernels/elide.spur`, `prove/elision.spur`, `prove/release_elision.spur`, `shell/emit_dispatch.spur`, `ir/elide_apply.spur`) is strictly **fail-closed** and authenticated by a `SPURFACT-MAC` HMAC signature plus exact per-site `CertifiedRawTable` verification (`ir/verify_raw_certs.spur`):

- **Elided today when `Certified` (Tier 0 or Lean 4):**
  - **Body traps:** proved `Bounds`, `Overflow`, `DivZero`, and `Cast` traps (`prove/elision.spur`),
  - **Postconditions:** proved `ensures` contract checks (`prove/elision.spur`),
  - **Record invariants:** proved record invariant checks (`prove/invariant_elision.spur`), and
  - **GPU buffer bounds:** proved `StorageRead<T>`, `StorageReadWrite<T>`, and `Workgroup<T>` bounds checks rewritten to `$unchecked` intrinsics in both `spur build --release` (`prove/release_elision.spur`) and `spur emit --elide-proved` (`shell/emit_dispatch.spur`).
- **Not yet elided today:**
  - **`requires` checks:** `kernels/elide.spur` already models the soundness rules for internal caller-proved `requires` elision (and always forbids eliding `requires` on exported `--entry` functions), **but `prove/elision.spur` does not yet emit `requires` elision sites**, so `requires` clauses remain checked at runtime today.
  - **`SmtChecked` / `Unproved` body sites:** Never elided—only `FactCertified` (`Tier 0` or `Lean 4`) unlocks body check deletion.

### Other Practical Details

- **Contract evaluation order (`ir/flat_refinements.spur`):** Refined parameter checks → record parameter `invariant` entry checks → `requires` → function body → refined result checks → returned record `invariant` checks → `edit`-parameter record `invariant` exit checks → `ensures`. Any failure traps `Contract` (`TrapCode 4`).
- **Record invariants with `ghost` fields:** If a `record` mixes a `ghost` field with an `invariant` clause, the runtime check skips ghost-dependent invariants (since ghost fields are erased) and `spur check --coverage` explicitly reports the skipped ghost invariant in its ledger instead of pretending it was proved.
- **Span-invariant proof cache (`prove/keys.spur`, `prove/cache.spur`):** Proof keys hash canonical alpha-normal `FIR` and callee closures—never source line numbers, comments, or formatting—so running `spur fmt` keeps a 100% cache hit rate. Pass `--no-cache` for a cold blind audit, or `--write-proofs` to commit deterministic witnesses to `spur.proofs`.
- **Ghost functions cannot declare `guarantees`:** Because `ghost function`s are erased before runtime MIR lowering, declaring `guarantees` on a `ghost function` is rejected at check time (`contracts_clauses.spur:33`).
- **`spur fmt` omits redundant `proof auto` on `law`:** Because `proof auto` is the default proof mode on every `law`, `spur fmt` omits an explicit `proof auto` line when formatting.

---

## 5. Quick-Reference Capability Table

### Verification Constructs & Current Status

| Construct | Syntax Example | Checked at Runtime? | Proved by `spur prove`? | Elided by `--elide-proved`? |
|---|---|---|---|---|
| Function precondition | `requires amount >= 0` | Yes (entry, traps `Contract`) | Yes (`tier0` / SMT / `lean`) | Kept at runtime today (`requires` elision not yet emitted) |
| Function postcondition | `ensures result >= old(total)` | Yes (every exit, traps `Contract`) | Yes (`tier0` / SMT / `lean`) | **Yes** (when `Certified`) |
| Record invariant | `invariant balance >= 0` | Yes (construct, entry, `edit` exit, return) | Yes (non-ghost invariants) | **Yes** (`prove/invariant_elision.spur`) |
| Refined integer type | `type Port = Int where self >= 1 and self <= 65535` | Yes (params, returns, casts, fields) | Yes (auto-assumed on params/fields) | **Yes** (when `Certified`) |
| `while` loop spec | `invariant 0 <= i and i <= n` + `decreases n - i` | No (proof-only) | **Yes** (`tier0` / `lean`) | Unlocks body bounds/overflow elision |
| `Fn` / `FnOnce` contract | `Fn(x: Int) returns Int requires x > 0 ensures result >= x` | Yes (call-site `requires`/`ensures`) | **Yes** (call sites + behavioral subtyping) | N/A (`old(...)` pre-call capture queued in Batch A) |
| `ghost` function / choice / field | `ghost function`, `ghost choice`, `ghost field: T` | **Erased** (0 bytes, 0 cycles) | Available in `ProofMir` | N/A (always erased) |
| Universal `law` | `law id(n: Int) ... ensures ... proof auto end` | Tested via `proof tested` / fuzzing | **Yes** (`proof auto`; external `proof lean` queued) | Proved `law`s feed `CertLaw` (Rule 7) |
| `for` `invariant` / fn `decreases` / `forall` / `exists` | `forall i in 0..n => ...` | No | Parsed & typechecked today; lowering queued (Batch C) | Queued (Batch C) |

### Prover CLI Modes (`shell/cli_args.spur`, `prove/VERIFICATION_MODEL.md`)

| Command / Flag | Engine / Behavior | Trust Level |
|---|---|---|
| `spur prove` / `--solver tier0` | Local closed intervals, bitmask narrowing, 7-rule cert kernel | **`Certified`** |
| `spur prove --solver z3` | Z3 SMT-LIB bitvector/arithmetic solver | `SmtChecked` |
| `spur prove --solver bitwuzla` | Bitwuzla SMT-LIB solver | `SmtChecked` |
| `spur prove --solver cross` | Dual-solver Z3 + Bitwuzla cross-checking | `SmtChecked` |
| `spur prove --solver lean` (`--lean`) | Lean 4 kernel (`0 sorry`, standard axioms only, zero `native_decide`) | **`Certified`** |
| `spur prove --solver auto` | Escalates Tier 0 → SMT → Lean with HMAC-cached `ProofKey`s | Highest tier reached |
| `spur prove --entry <fn>` | Proves a single FIR `function` cleanly with exit `0` in files mixing provable kernels and non-FIR shell code (`Secret<T>`/`List<T>`/`String`/`edit` calls, or `default`/`target(...)` dispatch); targets `function`s, not `law`s | Depends on `--solver` |
| `spur build --release` / `spur emit --elide-proved` | Fail-closed certified CPU & GPU bounds/overflow/divzero/cast/ensures/invariant elision | Requires **`Certified`** |

### Runnable Fixtures

- Working example (record `invariant`, `requires`/`ensures` with `result` & `old(...)`, `while` `invariant` + `decreases`, `ghost choice` + `ghost` field + `ghost function`, `Fn` parameter contract, `law ... proof auto`, and `test`): [`examples/08_verification/good_verification.spur`](./examples/08_verification/good_verification.spur)
- Rejected calling a `ghost function` and reading a `ghost` field in runtime code: [`examples/08_verification/bad_ghost_leak.spur`](./examples/08_verification/bad_ghost_leak.spur)
- Rejected effectful call inside a `requires` contract: [`examples/08_verification/bad_contract_effect.spur`](./examples/08_verification/bad_contract_effect.spur)
