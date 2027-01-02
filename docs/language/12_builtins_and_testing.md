# Chapter 12 — Builtins & First-Class Testing

In most languages, writing a tiny program or a single unit test means wading through boilerplate first: importing `fmt`, `math`, `testing`, `quickcheck`, or `pytest`, configuring a third-party test runner, and guessing whether a helper method silently mutates your data or performs hidden I/O. Spur takes a different path: **one cohesive, zero-import ambient toolkit whose dot methods are strictly read-only and whose mutations always wear explicit `edit` / `take` badges—paired with first-class, pure-by-default `test` blocks, a parallel process-isolated native test runner, automatic exhaustive + shrinking + regression-cached `law` property testing, and deterministic seeded `--simulate` fiber testing built straight into `spur test`.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** Rust (no `#[test]` / `#[should_panic]` macro attributes, no `proptest` crate setup, no `&mut self` dot methods hiding mutation), **not** Go (no `testing.T` boilerplate, no unguarded package-level test side effects), and **not** Python (no runtime monkey-patching or external test discovery plugins). Four paradigm commitments shape Spur's builtins and testing story:

- **Zero-import ambient basics with explicit-edit discipline.** Every core operation you reach for every minute—`Option`/`Result` combinators, `String`/`Bytes`/`Slice`/`Array` helpers, CoW collections (`List`, `Map`, `Set`, `Queue`, `Pool`), wrapping/bit/float math, and `assert`/`assertEq`—is always in scope with zero `use` statements (`frontend/flat_check/builtin_table.spur`, `builtin_table_math.spur`, `builtin_signatures.spur`). Convenience dot syntax (`xs.length()`, `opt.unwrapOr(0)`) works **strictly for read-only operations** (`frontend/flat_check/calls_methods.spur:191-199`); anything that mutates or consumes ownership must be written as an explicit `edit` or `take` free-function call (`listPush(edit xs, 1)`, `listDrop(take xs)`), so a reader scanning any line can spot every mutation at a glance.
- **Tests are pure by default (`effects none`).** A `test "name" do ... end` block has the exact same effect checker as a normal function (`frontend/flat/parse_contracts.spur:173-195`). Pure unit tests declare no effects and can never accidentally touch the heap, disk, or network; tests that allocate containers or spawn fibers opt in explicitly (`effects [alloc]`, `effects [concurrent]`).
- **Parallel native testing is the default.** Plain `spur test` compiles your tests via LLVM into a single native runner (`runtime/spur/runtime_test_runner.spur`) that executes tests across parallel forked worker processes with runtime resets between tests—while `spur test --vm` runs the exact same suite on the bytecode interpreter for instant feedback, source-location trap reports, and deterministic simulation.
- **Property testing (`law`) is a first-class language declaration, not a library bolted on later.** Every `law` you write serves double duty: `spur prove` tries to verify it statically with Tier 0 / SMT / Lean 4, and `spur test` runs it automatically—exhaustively enumerating small finite domains (`Unit`, `Bool`, `UInt8`, `Int8` up to `--exhaustive-limit`, default `1024`), running boundary + contract-hinted + randomized cases on wider domains, shrinking failures (up to 400 probes), and persisting failing counterexamples to `.spur-cache/regressions/` so every discovered bug replays first forever (`prove/property.spur`, `prove/prop.spur`, `prove/property_regression.spur`).

---

## 2. Simple Mental Model

Picture Spur's ambient builtins and test runner as **a well-labeled workshop bench right next to an automated quality-control bay**:

1. **The pegboard (ambient builtins — always within arm's reach, zero imports).**
   There are **147** numbered core builtins (`frontend/flat_check/builtin_names.spur:57-59` — 146 named + 1 internal `unwrapOrResult`) plus the Phase-1 ambient signatures (`builtin_signatures.spur`) covering `Memory`, hardware/atomics, `Shared`, SIMD vectors, `Char`, `flags*`, float-bit casts, `listPop`/`listTruncate`, `intToString`, `ignoreResult`, `unreachable`, and `targetOs`. Builtin names can never be shadowed by `use` imports (`builtin_names.spur:89-92`).
2. **Reading glass vs. wrench (read-only `.method()` vs. `edit`/`take` free functions).**
   Calling `xs.length()` or `ages.contains("ada")` is picking up a magnifying glass—guaranteed read-only. If you try `xs.push(1)` or `xs.drop()`, the compiler stops you with a direct hint (`method 'push' mutates its receiver; write 'listPush(edit ...)' explicitly`). Every wrench leaves `edit` or `take` visible right at the call site.
3. **Unit checks (`test`) vs. universal laws (`law`).**
   - A **`test "description" [effects ...] do ... end`** checks specific concrete examples using `assert(cond)` and `assertEq(left, right)`.
   - A **`law name(params...) requires ... ensures ... end`** states a rule that must hold for *every* valid input. When `spur test` runs a `law`, it checks cached regressions in `.spur-cache/regressions/` first, then switches automatically between **100% exhaustive search** (for small finite parameter domains like `UInt8 × Bool = 512 <= 1024`) and **boundary + contract-hinted + seeded random search with automatic shrinking** (for `Int`, `String`, `Bytes`, `List`, `record`, `choice`, etc.).
4. **Native fast lane (`spur test`) vs. VM microscope (`spur test --vm` / `--simulate`).**
   - `spur test` (default `--native`) compiles and runs unit tests in parallel isolated processes, then runs matching `law`s with the `.spur-cache/regressions/` cache.
   - `spur test --vm` runs on the in-process bytecode VM with source `file:line` trap traces, and unlocks `--simulate [--seed N]` (deterministic seeded fiber scheduling + virtual clock), `--replay TRACE` (Quint model-based trace replay), and `--fuzz [--seed N] [--max-tests N]` (proof-ledger unknown-symbol fuzzing).

---

## 3. How to Use It

### Ambient Builtins: Read-Only Dot Methods vs. Explicit `edit` Free Functions

All snippets below are excerpted from the verified runnable fixture [`good_builtins_and_testing.spur`](./examples/12_builtins_testing/good_builtins_and_testing.spur):

```spur
  test "pure math, bits, float bits, and Option/Result combinators"
  do
    -- Checked arithmetic vs fault-free wrapping, rotates, min/max, and bit counts.
    assertEq(wrappingAdd(255 as UInt8, 1), 0)
    assertEq(wrappingSub(0 as UInt8, 1), 255)
    assertEq(wrappingMul(16 as UInt8, 16), 0)
    assertEq(rotateLeft(1 as UInt8, 3), 8)
    assertEq(rotateRight(8 as UInt8, 3), 1)
    assertEq(min(12, 5), 5)
    assertEq(max(12, 5), 12)
    assertEq(popCount(0b10110 as UInt64), 3)
    assertEq(leadingZeros(1 as UInt8), 7)
    assertEq(trailingZeros(8 as UInt8), 3)

    -- Float math and IEEE-754 bit reinterpretation.
    assertEq(f64Sqrt(9.0), 3.0)
    assertEq(f64Abs(-4.5), 4.5)
    let bits = float64ToBits(1.5)
    assertEq(float64FromBits(bits), 1.5)
    assert(hash(42) == hash(42))

    -- Option and Result ambient combinators (free functions and read-only dot methods).
    let hit = safeDivide(20, 4)
    let miss = safeDivide(20, 0)
    assert(hit.isSome())
    assert(miss.isNone())
    assertEq(hit.unwrapOr(0), 5)
    assertEq(unwrapOr(miss, -1), -1)

    let okResult = hit.okOr("divide by zero")
    let errResult = miss.okOr("divide by zero")
    assert(okResult.isOk())
    assert(errResult.isErr())
    let wrapped = errResult.withContext("math stage failed")
    assertEq(unwrapOr(wrapped, 99), 99)
    ignoreResult(okResult)
  end
```

When a test allocates strings, bytes, or CoW collections, declare `effects [alloc]` on the `test` header. Read-only queries work with `.method()` or free functions, while every mutation takes an explicit `edit` place:

```spur
  test "strings, bytes, slices, arrays, and CoW collections" effects [alloc]
  do
    -- Strings and zero-copy StrSlice views (`asStrSlice` borrows a binding, not a temporary).
    let greeting = stringConcat("hello ", intToString(42))
    assertEq(greeting.length(), 8)
    assert(greeting.equals("hello 42"))
    let view = greeting.asStrSlice()
    let word = strSubSlice(view, 0, 5)
    let expectedWord = "hello"
    assertEq(word.length(), 5)
    assert(word.equals(expectedWord.asStrSlice()))

    -- Mutable Bytes with explicit `edit` free functions and UTF-8 helpers.
    var raw = bytesFromString("hi")
    let _ = bytesPush(edit raw, 33)
    assertEq(raw.length(), 3)
    assertEq(bytesGet(raw, 2), 33)
    assertEq(bytesUtf8CodepointCount(raw), 3)
    assertEq(raw.toString(), "hi!")

    -- CoW List, Map, Set, Queue, and generational Pool.
    var scores: List<Int> = listNew()
    let _ = listPush(edit scores, 10)
    let _ = listPush(edit scores, 20)
    assertEq(scores.length(), 2)
    let popped = listPop(edit scores)
    assertEq(popped, Some(20))
    listTruncate(edit scores, 1)

    var ages: Map<String, Int> = mapNew()
    let _ = mapSet(edit ages, "ada", 36)
    assert(ages.contains("ada"))
    assertEq(ages.get("ada"), 36)

    var arena: Pool<Int> = poolNew()
    let slot = poolAlloc(edit arena, 55)
    assert(arena.isLive(slot))
    assertEq(arena.get(slot), 55)
    let freed = poolFree(edit arena, slot)
    assert(freed)
    assert(not arena.isLive(slot))
  end
```

### Automatic Exhaustive & Shrinking Property Testing (`law`)

Write a `law` with typed parameters, optional `requires` / `let` setup clauses, and at least one `ensures` clause (`parse_contracts.spur:92-131`):

```spur
  -- Small finite domain (`UInt8` x `Bool` = 512 <= default `--exhaustive-limit 1024`):
  -- `spur test` exhaustively checks every single input combination automatically.
  law wrappingByteInverse(value: UInt8, addOne: Bool)
    let delta: UInt8 = if addOne
      1
    else
      7
    end
    let shifted = wrapByte(value, delta)
    ensures wrappingSub(shifted, delta) == value
  end

  -- Wide domain (`Int` x `Int`): `spur test` runs boundary, contract-hinted, and
  -- seeded randomized cases, shrinking any failure to a minimal counterexample.
  law maxIsCommutativeAndBound(left: Int, right: Int)
    ensures max(left, right) == max(right, left)
    ensures max(left, right) >= left
    ensures max(left, right) >= right
  end
```

Running `spur test` on [`good_builtins_and_testing.spur`](./examples/12_builtins_testing/good_builtins_and_testing.spur) executes both `test` blocks natively in parallel and both `law`s automatically:

```text
$ spur test docs/language/examples/12_builtins_testing/good_builtins_and_testing.spur
PASS examples::builtins_testing::pure math, bits, float bits, and Option/Result combinators
PASS examples::builtins_testing::strings, bytes, slices, arrays, and CoW collections
PASS law examples::builtins_testing::maxIsCommutativeAndBound (100 cases, 0 discarded)
PASS law examples::builtins_testing::wrappingByteInverse (512 cases exhaustive, 0 discarded)

$ spur test --filter wrappingByteInverse docs/language/examples/12_builtins_testing/good_builtins_and_testing.spur
PASS law examples::builtins_testing::wrappingByteInverse (512 cases exhaustive, 0 discarded)

$ spur test --prop-cases=50 --prop-seed=7 docs/language/examples/12_builtins_testing/good_builtins_and_testing.spur
PASS examples::builtins_testing::pure math, bits, float bits, and Option/Result combinators
PASS examples::builtins_testing::strings, bytes, slices, arrays, and CoW collections
PASS law examples::builtins_testing::maxIsCommutativeAndBound (50 cases, 0 discarded)
PASS law examples::builtins_testing::wrappingByteInverse (512 cases exhaustive, 0 discarded)
```

---

### Won't Compile (By Design)

**1. Calling a mutating dot method (`scores.push(1)`)** — dot syntax is read-only; mutations must use explicit `edit` free functions (`calls_methods.spur:195-199`; see [`bad_mutating_dot_method.spur`](./examples/12_builtins_testing/bad_mutating_dot_method.spur)):

```spur
-- Won't compile: method `push` mutates its receiver; write `listPush(edit ...)` explicitly.
var scores: List<Int> = listNew()
let _ = scores.push(1)
```

**2. Allocating inside a pure `test` block without `effects [alloc]`** (see [`bad_test_missing_effect.spur`](./examples/12_builtins_testing/bad_test_missing_effect.spur)):

```spur
-- Won't compile: `test` blocks default to `effects none`; add `effects [alloc]`.
test "missing alloc effect"
do
  var items: List<Int> = listNew()
  let _ = listPush(edit items, 1)
  assertEq(items.length(), 1)
end
```

**3. Comparing `Secret<T>` values with `assertEq`** — non-constant-time equality leaks secrets (`secret_flow.spur:113-122`; see [`bad_assert_eq_secret.spur`](./examples/12_builtins_testing/bad_assert_eq_secret.spur)):

```spur
-- Won't compile: information-flow violation: `assertEq` cannot compare `Secret<Int>` values.
let left = secret(1)
let right = secret(1)
assertEq(left, right)
```

**4. Querying physical reference counts in user code** — `*RefCount` and `sharedIsUnique` are internal runtime/test diagnostics (`body_names.spur:251-256, 345-373`; see [`bad_diagnostic_refcount.spur`](./examples/12_builtins_testing/bad_diagnostic_refcount.spur)):

```spur
-- Won't compile: physical reference-count diagnostic `listRefCount` is restricted to `runtime`, `backends`, and `tests`.
let items: List<Int> = listNew()
assertEq(listRefCount(items), 1)
```

---

## 4. Good to Know & Edge Cases

- **Diagnostic-only `*RefCount` and `sharedIsUnique` namespace gating (`body_names.spur:251-256, 345-373`):** `listRefCount`, `mapRefCount`, `setRefCount`, `queueRefCount`, and `sharedIsUnique` expose optimization-dependent sharing details. They are rejected in ordinary user namespaces (allowed only inside root namespaces `runtime`, `backends`, and `tests`) and are always forbidden inside contracts and `ghost` code.
- **`printInt` and `printText` on VM today (`backends/vm/containers.spur:251-254`, `builtin_table.spur:55-56`):** Today `printInt(value: Int)` and `printText(text: String)` require `effects [io]`, return an unused `Int` (queued in Batch B to return `Unit`), and trap `Contract` (`4`) on the bytecode VM (`the VM cannot print: use spur build -o PROGRAM and run the program`). Supporting them in the non-simulated VM while keeping `--simulate` rejecting raw I/O is queued in Batch A.
- **`unreachable()` trap code today (`ir/flat_declarations.spur:75-81`):** `unreachable()` unifies polymorphically with any expected return type. Today it emits `TrapCode::Contract` (`4`) instead of `TrapCode::Assert` (`6`)—unlike `assert` and `assertEq`, which emit `Assert` (`6`) (`ir/flat_builtins.spur:123-146`). Aligning `unreachable()` to `Assert` (`6`) is queued in Batch A.
- **What `law` property testing supports vs. skips (`prove/prop.spur:324-368`, `prove/property_regression.spur:48-79`):**
  - **Automatic exhaustive enumeration** (when Cartesian product `<= --exhaustive-limit`, default `1024`): `Unit`, `Bool`, `UInt8`, `Int8`.
  - **Randomized + boundary + contract-literal-hinted generation + shrinking (up to 400 probes, max 60 repair steps per discarded `requires` input):** `Unit`, `Bool`, all integer widths (`Int`, `Int8..Int128`, `UInt8..UInt128`), `String` (ASCII, escapes, 2/3/4-byte UTF-8), `Bytes`, `record`, `choice` (depth-bounded so recursive ADTs terminate), `Slice<T>`, `List<T>`, and `Array<T, N>` (length `<= 64`, nesting depth `<= 12`).
  - **Skipped today (`SKIP law ...: no generator for a parameter type` or `non-FIR law`):** `Float32`/`Float64`, `Decimal`, `Map`/`Set`/`Queue`/`Pool`, `Fn`/`FnOnce`, `Own`/`Shared`/`Memory`, `Secret<T>`, and laws outside the FIR fragment.
- **Regression cache (`.spur-cache/regressions/`):** Whenever a `law` fails under `spur test` or `spur test --vm`, its minimal failing seed/case or exhaustive tuple is written atomically under `.spur-cache/regressions/` and replayed *first* on future runs so fixed bugs never regress silently. Pass `--no-prop-cache` to bypass reading and writing the regression cache.
- **Deterministic `--simulate [--seed N]` vs. internal `sim_faults.spur`:** `spur test --simulate [--seed N]` runs tests on the VM with deterministic seeded fiber scheduling, seeded `select` choice, and virtual clock (`backends/vm/sim_run.spur:74-80` configures `simFaultConfigZero()`). Full VOPR network/disk chaos fault injection (`backends/vm/sim_faults.spur`: packet drops, partitions, torn writes, `fsync` loss, node crash/restart) is currently an internal VM library API (`vmExecuteSimulatedWithFaults` / `simFaultConfigChaos`), not yet exposed as a CLI flag.
- **No `should_panic` syntax and no `bench` keyword today:**
  - Spur does not have a `should_panic` test modifier—design fallible logic around `Option<T>` / `Result<T, E>` and assert on `None` / `Err(...)` directly (or test traps in a dedicated harness).
  - Benchmarking is a CLI subcommand (`spur bench [--iterations N] [--entry NAME] FILE...`, `shell/native_bench.spur`) that discovers zero-argument `bench*` functions and times them on the VM (default `5` iterations; `--iterations 1..=1000000`), not a surface `bench` keyword.
- **Native test runner failure output today (`runtime/spur/runtime_test_runner.spur:139-173`):** Parallel native tests report `FAIL <test>` and the trap code (`trap 6: assertion failed`), without source `file:line` or `left`/`right` values yet. Run `spur test --vm --filter <name>` whenever you want exact source `file:line` trap locations; rich native `assertEq` diagnostics are queued in Batch C.
- **CoW containers drop automatically on scope exit:** You rarely need `listDrop`/`mapDrop`/`setDrop`/`queueDrop`/`poolDrop`/`bytesDrop` in everyday tests or functions—Spur inserts automatic scope-exit drops for every owned CoW container. Explicit `*Drop(take xs)` exists only for eager release before scope exit.
- **Running standalone files outside a repo checkout (`SPUR_RUNTIME`):** Default native `spur test` links against Spur's pure-Spur runtime sources in `./runtime`. When running a standalone `.spur` file from a directory without `./runtime`, either set `SPUR_RUNTIME=/path/to/spur/runtime` or pass `--vm` (`spur test --vm file.spur`).
- **Mutating builtin return values & optional `let _ =`:** Most CoW mutating builtins return an `Int` (such as `listPush`, `bytesPush`, `bytesAppend`, `mapSet`, `setInsert`, `queuePush`) or `Bool` (`listSet`, `bytesSet`, `mapRemove`, `setRemove`, `poolSet`, `poolFree`), whereas `arraySet`, `sliceSet`, and `listTruncate` return `Unit` (`frontend/flat_check/builtin_table.spur`, `builtin_signatures.spur`). Because Spur allows discarding non-`Result`, non-`must` return values as bare statement calls, `listPush(edit xs, 1)` and `let _ = listPush(edit xs, 1)` are both valid—`let _ =` is purely optional stylistic explicitness.
- **`spur fmt` on `test` headers:** Writing `test "name" do ... end` defaults to `effects none`, and `spur fmt` inserts the explicit `effects none` clause automatically when omitted.
- **No `asStrSlice("literal")` on a temporary:** `asStrSlice` and `asSlice` borrow a place (variable or field) so the view never outlives a temporary (`let s = "hello"`, then `s.asStrSlice()`).

> [!NOTE]
> **Queued Domain 12 Cleanups & Fixes:** Every example in this chapter passes with today's compiler. The following fixes and unifications are queued for upcoming compiler cleanup batches:
> - **[BUG FIX] Frontend type constraints on `wrapping*`, bit-counts, and `min`/`max` (Batch A):** Today `wrappingAdd`/`wrappingSub`/`wrappingMul`/`popCount`/`leadingZeros`/`trailingZeros` and `min`/`max` accept unconstrained generic type variables in `frontend/flat_check/calls_builtins.spur` and only fail later in MIR verification or LLVM codegen; Batch A constrains `wrapping*` and bit-count builtins to integer scalars and `min`/`max` to numeric scalars (integers + floats).
> - **[BUG FIX] Align `unreachable()` trap code `Contract` (`4`) → `Assert` (`6`) (Batch A):** Change `ir/flat_declarations.spur:75-81` so `assert`, `assertEq`, and `unreachable()` all emit `Assert` (`6`) uniformly.
> - **[CONSOLIDATE] `List` method-hint parity (Batch A) & container builtin naming (Batch B):** Add `pop`/`truncate` mutating-method hint entries for `List` in `frontend/flat_check/builtins.spur:73` (and prune dead `mode == 1` code in `calls_methods.spur:268-285`) in Batch A; unify `mapHas`→`mapContains`, `mapValAt`→`mapValueAt`, and `poolAlloc`→`poolAllocate` in Batch B to match sibling containers and read-only dot methods.
> - **[PARITY / SIMPLIFY] `printInt` / `printText` VM support (Batch A) & `Unit` return (Batch B):** Support `printInt`/`printText` on the non-simulated VM (`backends/vm/containers.spur:251-254`, keeping `--simulate` rejecting raw I/O) in Batch A, and change their return type from unused `Int` to `Unit` (`builtin_table.spur:55-56`) in Batch B.
> - **[BUG FIX / SIMPLIFY] Unify `spur test` law execution & remove wasted `planNativeLawsInFiles` (Batch A):** Route `--native`, `--vm`, and `--impacted`/`--changed`/`--symbols` (`shell/native_impacted.spur:69`) uniformly through `runSelectedLawsWithDiskCache` with full `PropertyTestOptions`, remove the discarded `planNativeLawsInFiles` pass in `shell/native_test.spur:350-353`, retire unused `shell/native_laws*.spur` codegen, and update `shell/main.spur:246` `--help` usage text.
> - **[ERGONOMICS] Rich native `assertEq` failure diagnostics (Batch C):** Emit source `file:line` and failing `left`/`right` values in the native test runner (`runtime/spur/runtime_test_runner.spur:139-173`, `ir/flat_builtins.spur:123-146`).

---

## 5. Clean Quick-Reference List

### Ambient Builtins by Category

*(Grounded in `frontend/flat_check/builtin_table.spur`, `builtin_table_math.spur`, and `builtin_signatures.spur`. For `Memory<T>`, `Shared<T>`, `InputRegister`/`OutputRegister`, atomics, SIMD, GPU, and `unsafe` builtins, see Chapters [04](./04_ownership_value_semantics_and_linearity.md), [10](./10_multitarget_and_gpu.md), and [11](./11_ffi_and_unsafe_boundary.md).)*

| Category | Builtins | Effects / Notes |
|---|---|---|
| **Constructors & `Option`/`Result` combinators** | `Some(v)`, `None`, `Ok(v)`, `Err(e)`, `isSome`, `isNone`, `isOk`, `isErr`, `unwrapOr(opt_or_res, fallback)`, `okOr(opt, err)`, `withContext(res, err)`, `ignoreResult(res)` | Pure (`effects none`); `unwrapOr` works on both `Option<T>` and `Result<T, E>`; `ignoreResult` forbids linear `must` payloads |
| **`String` & `StrSlice`** | `stringLength`, `stringByteAt`, `stringEquals`, `stringSlice` `[alloc]`, `stringConcat` `[alloc]`, `intToString` `[alloc]`, `asStrSlice`, `strSubSlice`, `strSliceByteAt`, `strSliceLength`, `strSliceEquals` | Views (`asStrSlice`/`strSubSlice`) are zero-allocation borrows of a binding/field |
| **`Bytes`** | `bytesNew` `[alloc]`, `bytesDrop(take b)` `[alloc]`, `bytesLength`, `bytesGet`, `bytesPush(edit b, v)` `[alloc]`, `bytesSet(edit b, i, v)` `[alloc]`, `bytesFromString` `[alloc]`, `bytesToString` `[alloc]`, `bytesSlice` `[alloc]`, `bytesAppend(edit b, more)` `[alloc]`, `bytesUtf8CodepointCount` | O(1) CoW mutable byte buffer; `bytesToString` validates UTF-8 |
| **`List<T>`** | `listNew` `[alloc]`, `listClone` `[alloc]`, `listDrop(take xs)` `[alloc]`, `listPush(edit xs, v)` `[alloc]`, `listSet(edit xs, i, v)` `[alloc]`, `listPop(edit xs)` `[alloc]` (`Option<T>`), `listTruncate(edit xs, len)` `[alloc]`, `listLength`, `listGet` | `listRefCount` is diagnostic-only (`runtime`/`backends`/`tests`) |
| **`Map<K, V>`** | `mapNew` `[alloc]`, `mapClone` `[alloc]`, `mapDrop(take m)` `[alloc]`, `mapSet(edit m, k, v)` `[alloc]`, `mapRemove(edit m, k)` `[alloc]`, `mapGet`, `mapHas`, `mapLength`, `mapKeyAt`, `mapValAt` | `mapRefCount` is diagnostic-only; `mapHas`→`mapContains` & `mapValAt`→`mapValueAt` queued (Batch B) |
| **`Set<T>`** | `setNew` `[alloc]`, `setClone` `[alloc]`, `setDrop(take s)` `[alloc]`, `setInsert(edit s, v)` `[alloc]`, `setRemove(edit s, v)` `[alloc]`, `setContains`, `setLength`, `setGetAt` | `setRefCount` is diagnostic-only |
| **`Queue<T>`** | `queueNew` `[alloc]`, `queueClone` `[alloc]`, `queueDrop(take q)` `[alloc]`, `queuePush(edit q, v)` `[alloc]`, `queuePop(edit q)` `[alloc]`, `queuePeek`, `queueLength` | `queueRefCount` is diagnostic-only |
| **`Pool<T>` & `Id<T>`** | `poolNew` `[alloc]`, `poolNewBounded(cap)` `[alloc]`, `poolAlloc(edit p, v)` `[alloc]`, `poolSet(edit p, id, v)` `[alloc]`, `poolFree(edit p, id)` `[alloc]`, `poolDrop(take p)` `[alloc]`, `poolGet`, `poolIsLive`, `poolLength`, `poolCapacity` | Generational arena; `poolAlloc`→`poolAllocate` queued (Batch B) |
| **`Array<T, N>` & `Slice<T>`** | `arrayGet`, `arraySet(edit a, i, v)`, `arrayLength`, `asSlice`, `asEditSlice(edit a)`, `subSlice`, `subSliceEdit(edit s, start, end)`, `sliceGet`, `sliceSet(edit s, i, v)`, `sliceLength` | `asEditSlice`/`subSliceEdit` are call-only exclusive borrows passed directly to `edit` parameters |
| **Wrapping, bits, `min`/`max`, `hash`** | `wrappingAdd`, `wrappingSub`, `wrappingMul`, `rotateLeft`, `rotateRight`, `min`, `max`, `popCount`, `leadingZeros`, `trailingZeros`, `hash` | Pure (`effects none`); `rotateLeft`/`rotateRight` check shift count in `0..width` |
| **Float math & IEEE-754 bit casts** | `f32{Sqrt,Abs,Floor,Ceil,Trunc,Sin,Cos,Tan,Exp,Ln,Min,Max,Atan2,Pow}`, `f64{Sqrt,Abs,Floor,Ceil,Trunc,Sin,Cos,Tan,Exp,Ln,Min,Max,Atan2,Pow}`, `float32ToBits`, `float32FromBits`, `float64ToBits`, `float64FromBits` | Pure (`effects none`); bit casts are trap-free |
| **`Decimal`, `Char`, `flags`** | `decimalFromScaled`, `decimalFromInt`, `decimalAdd`, `decimalSub`, `decimalMul`, `decimalEquals`, `decimalLessThan`, `decimalMantissa`, `decimalScale`; `charFromCodePoint`, `charToCodePoint`; `flagsContains`, `flagsNot`, `flagsRaw`, `flagsFromRaw<T>`, `flagsFromRawTruncate<T>` | Exact base-10 arithmetic, opaque Unicode scalar conversion, and bitmask helpers |
| **Ownership, secrets, control & I/O** | `own(v)` `[alloc]`, `unbox(b)`, `secret(v)` *(pure for scalars/plain records; `[alloc]` for `String`/`Bytes`/generic)*, `unreachable()`, `targetOs()`, `printInt(n)` `[io]`, `printText(s)` `[io]` | `targetOs()` folds at compile time; `printInt`/`printText` return `Int` and trap on VM today (fixes queued) |
| **Assertions** | `assert(cond: Bool)`, `assertEq(left: item, right: item)` | Pure (`effects none`); trap `Assert` (`6`); `assertEq` rejects `Secret<T>`, linear `must` types, and non-comparable types |

### Read-Only Dot Methods (`frontend/flat_check/builtins.spur:70-85`)

*(Any mutating/consuming method—such as `.push()`, `.set()`, `.remove()`, `.insert()`, `.free()`, `.append()`, `.drop()`—is statically rejected with a hint to call the explicit `edit`/`take` free function instead. The sole temporary mutating exception is `edit mem.at(i)` on `Memory<T>`, queued for removal in Batch B.)*

| Receiver | Read-Only Dot Methods |
|---|---|
| **`List<T>`** | `.length()`, `.get(i)`, `.slice()` / `.asSlice()`, `.clone()` |
| **`Map<K, V>`** | `.length()`, `.get(k)`, `.contains(k)`, `.keyAt(i)`, `.valueAt(i)`, `.clone()` |
| **`Set<T>`** | `.length()`, `.contains(v)`, `.getAt(i)`, `.clone()` |
| **`Queue<T>`** | `.length()`, `.peek()`, `.clone()` |
| **`Pool<T>`** | `.length()`, `.capacity()`, `.get(id)`, `.isLive(id)` |
| **`Slice<T>`** | `.length()`, `.get(i)`, `.slice(start, finish)` / `.subSlice(start, finish)` |
| **`Array<T, N>`** | `.length()`, `.get(i)`, `.slice()` / `.asSlice()` |
| **`Option<T>`** | `.isSome()`, `.isNone()`, `.unwrapOr(fallback)`, `.okOr(error)` |
| **`Result<T, E>`** | `.isOk()`, `.isErr()`, `.unwrapOr(fallback)`, `.withContext(error)` |
| **`Bytes`** | `.length()`, `.get(i)`, `.slice(start, finish)`, `.toString()` |
| **`String`** | `.length()`, `.byteAt(i)`, `.equals(other)`, `.slice(start, finish)`, `.concat(other)`, `.toBytes()`, `.asStrSlice()` |
| **`StrSlice`** | `.length()`, `.byteAt(i)`, `.equals(other)`, `.slice(start, finish)` / `.subSlice(start, finish)` |

### `spur test` & `spur bench` CLI Flags (`shell/cli_args.spur`, `cli_validate.spur`, `cli_parity_options.spur`)

| Flag / Command | Default / Valid Values | What It Does |
|---|---|---|
| `spur test [FILES/DIRS...]` | Native parallel runner (`--native`) | Compiles matching `test`s via LLVM, runs them in isolated forked workers, then runs matching `law`s with `.spur-cache/regressions/` |
| `--native` / `--vm` | `--native` default (mutually exclusive) | Choose compiled native runner or in-process bytecode VM (`--vm` gives source `file:line` on traps) |
| `--filter PATTERN` | Substring match | Runs only `test`s and `law`s whose qualified name contains `PATTERN` (conflicts with `--replay`, `--impacted`, `--changed`, `--symbols`) |
| `--prop-cases N` | `100` (positive `Int`) | Target passing randomized cases per `law` |
| `--prop-seed N` | Deterministic per-law default (`UInt64`) | Override RNG seed for reproducible `law` runs |
| `--exhaustive-limit N` | `1024` (positive `Int`) | Maximum finite Cartesian-product domain size (`Unit`/`Bool`/`UInt8`/`Int8`) enumerated exhaustively before switching to randomized search |
| `--no-prop-cache` | Off | Skip reading and writing `.spur-cache/regressions/` |
| `--impacted` / `--impacted-only` | Native only (`--cache-dir`, default `.spur-cache`) | Runs only tests transitively impacted by changed symbols since the last manifest |
| `--changed NAMES` / `--symbols NAMES` | Comma-separated symbols | Runs tests impacted by `NAMES` (`--changed`) or exact selected symbols (`--symbols`) |
| `--max-tests N` | Positive `Int` | Caps tests executed under `--impacted`, `--changed`, or cases per symbol under `--fuzz` (default `128` for `--fuzz`) |
| `--simulate [--seed N]` | VM only (default seed `1`) | Deterministic seeded fiber scheduling + virtual clock on the VM |
| `--fuzz [--seed N] [--max-tests N]` | VM only (reads `.spur/proof-log.jsonl`) | Fuzzes `UNKNOWN` symbols from the proof discard ledger |
| `--replay TRACE` | VM only (conflicts with `--filter`/`--entry`) | Replays a Quint model-based trace file against Spur code |
| `--entry NAME` | VM only | Runs a specific entry function directly under `test` |
| `--verify-mir[=off\|standard\|strict]` / `--no-verify` | `strict` for `spur test` | Controls MIR verifier strictness |
| `--stdlib[=PATH]` / `--manifest PATH` / `--timings` / `--json` / `--no-cache` | — | Include standard library, override manifest, print phase timings, emit JSON diagnostics, bypass test object cache |
| `spur bench [--iterations N] [--entry NAME] [--proofs PATH] [--elide-proved]` | VM (`bench*` 0-arg functions, default `5` iterations) | Measures monotonic microsecond wall-clock time across iterations (`1..=1000000`) |

### Runnable Fixtures

- Working builtins, `test`, and exhaustive + randomized `law` fixture (verified with `spur check`, `spur fmt --check`, `spur test`, `spur test --vm`, `spur test --filter wrappingByteInverse`, and `spur test --prop-cases=50 --prop-seed=7`): [`examples/12_builtins_testing/good_builtins_and_testing.spur`](./examples/12_builtins_testing/good_builtins_and_testing.spur)
- Rejected mutating dot method (`scores.push(1)` -> explicit `listPush(edit ...)` hint): [`examples/12_builtins_testing/bad_mutating_dot_method.spur`](./examples/12_builtins_testing/bad_mutating_dot_method.spur)
- Rejected allocating `test` block missing `effects [alloc]`: [`examples/12_builtins_testing/bad_test_missing_effect.spur`](./examples/12_builtins_testing/bad_test_missing_effect.spur)
- Rejected `assertEq` on `Secret<Int>` values: [`examples/12_builtins_testing/bad_assert_eq_secret.spur`](./examples/12_builtins_testing/bad_assert_eq_secret.spur)
- Rejected diagnostic-only `listRefCount` in ordinary user namespace: [`examples/12_builtins_testing/bad_diagnostic_refcount.spur`](./examples/12_builtins_testing/bad_diagnostic_refcount.spur)
