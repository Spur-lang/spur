# Chapter 05 — Functions, Generics & Closures

Most languages make you choose between heavy type-system ceremonies (trait-solver labyrinths, turbofish noise, and three-way closure capture traits with lifetime annotations) or loose dynamic shortcuts (hidden mutable closure state, silent argument mismatches, and runtime callback surprises). Spur takes a distinct path: **explicit, readable functions with trailing defaults and ergonomic named calls; zero-cost lowercase generics with no trait-solver bloat; value-snapshot closures (`Fn`) paired with linear one-shot `FnOnce`; and first-class behavioral-subtyping contracts directly on `Fn` types.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** Rust with shorter syntax, **not** Go with closures bolted on, and **not** a template-metaprogramming language. Every piece of Spur's function, generic, and closure design serves one goal—**code you can read at a glance and prove at compile time**:

- **Zero hidden mutation or hidden effects.** A function signature states everything that matters: parameter modes (`read` by default, `edit` for in-place mutation, `take` for ownership transfer), return type (`returns Type`, defaulting to `Unit`), and effects (`effects none` by default).
- **Zero-cost lowercase generics without a trait-solver labyrinth.** Because every nominal type in Spur starts with an uppercase letter (`Int`, `String`, `Point`), any bare lowercase type name (`item`, `first`, `second`) in a function signature is unambiguously a generic type parameter. You can omit `<item>` altogether or write `<first, second>` explicitly—either way, Spur monomorphizes each concrete use into specialized, zero-overhead code with no boxing and no vtables.
- **No hidden mutable closure captures (Option A).** Closures never silently capture a mutable reference to your outer `var`. An ordinary `Fn` closure takes an immutable **value snapshot** of outer bindings it reads; moving an outer binding with `take` (or capturing a linear `must` value) automatically yields a linear **`FnOnce`** that can be called at most once.
- **Callbacks with verifiable contracts.** A `Fn(...)` parameter or record field can carry `requires` and `ensures` clauses directly in its type. Callers must satisfy the callback's precondition, and implementations are checked by behavioral subtyping—giving you contract-checked higher-order code without interfaces, inheritance, or virtual dispatch.

---

## 2. Simple Mental Model

Keep these five everyday analogies in mind and Spur's functions, generics, and closures click immediately:

1. **Functions = labeled recipe cards.**
   Every `function` lists its ingredients and how it uses them (`read` to look, `edit` to modify in place, `take` to consume), optional fallback ingredients at the end (`= expr` default values), what dish comes out (`returns Type`, omitted when returning `Unit`), and which kitchen tools it touches (`effects [...]`, omitted when pure).

2. **Generics = zero-cost cookie cutters (`lowercase` = slot, `Uppercase` = concrete type).**
   In Spur, capitalization carries meaning:
   ```spur
   -- `item` is lowercase -> automatically a generic type parameter!
   function identity(value: item) returns item
   do
     return value
   end
   ```
   Think of `item` as an empty cookie-cutter slot. Calling `identity(42)` stamps out a fast `Int` version at compile time; calling `identity("ok")` stamps out a `String` version. You can write `<first, second>` explicitly when you want to pin type-parameter order, or omit `<...>` and let Spur infer lowercase type names left to right.

3. **Named, punned, and positional-before-named calls = filling out a form.**
   On function calls, you can pass required arguments positionally first and override optional defaults by name:
   ```spur
   connect("example.com", timeout: 30)   -- positional required arg, then named override
   connect(host:, port: 8443)            -- trailing-colon punning (`host:` == `host: host`)
   save(user: edit alice)                -- canonical mode placement: `name: mode value`
   ```
   Once you switch to named arguments in a call, every remaining argument must also be named—never put a positional argument after a named one.

4. **Closures = sealed postcards (`Fn`) vs. one-time tickets (`FnOnce`).**
   - **`Fn` (sealed postcard):** Capturing an outer variable in a normal closure takes an immutable **value snapshot** at the moment the closure is created. Changing the outer `var` afterward does not alter the postcard, and the closure cannot scribble back onto the outer `var`. Need a closure to update caller state? Give it an explicit `edit` parameter so mutation stays visible at the call site.
   - **`FnOnce` (one-time ticket):** If a closure moves *any* outer local with `take` (even a plain copyable `Int`!) or captures a linear `must` value, Spur types it as `FnOnce`. Like a `must record`, a `FnOnce` is linear: you must call it (or hand it off with `take`) exactly once, and calling it a second time is a compile-time error.

5. **`Fn` contracts = job descriptions enforced by behavioral subtyping.**
   Writing `Fn(input: Int) returns Int requires input > 0 ensures result >= input` attaches a real contract to the callback slot itself:
   - **Call site:** must satisfy `input > 0` before calling the callback, and may rely on `result >= input` afterward.
   - **Implementation:** any function or closure passed into that slot must accept at least all inputs promised by the slot (contravariant `requires`) and guarantee at least the postcondition promised by the slot (covariant `ensures`).

---

## 3. How to Use It

### Void Functions, Value-Returning Functions, and Default Parameters

Omit `returns Type` when a function returns `Unit`. Trailing `read`-only parameters may declare default values (`= expr`), which callers can omit or override by name:

```spur
function addScore(edit total: Int, points: Int)
do
  total = total + points
end

function buildEndpoint(host: String, port: Int = 443, secure: Bool = true) returns String effects [alloc]
do
  let scheme = if secure
    "https://"
  else
    "http://"
  end
  return scheme + host + ":" + intToString(port)
end
```

### Positional, Positional-Before-Named, Named, and Punned Calls

Function calls support all-positional, positional-before-named, all-named (in any order), and trailing-colon punning (`name:` binds parameter `name` from local variable `name`). For named `edit` or `take` arguments, use the canonical `name: mode value` order:

```spur
function callFormsDemo() returns Int effects [alloc]
do
  let defaultUrl = buildEndpoint("example.com")
  let customScheme = buildEndpoint("example.com", secure: false)
  let reordered = buildEndpoint(port: 8080, host: "localhost", secure: false)

  let host = "api.spur"
  let port = 8443
  let punned = buildEndpoint(host:, port:)

  var runningTotal = 10
  addScore(total: edit runningTotal, points: 15)
  return runningTotal + stringLength(defaultUrl) + stringLength(customScheme) + stringLength(reordered) + stringLength(punned)
end
```

### Inferred Lowercase Generics, Explicit `<...>`, and Explicit Call Type Arguments

Omit `<...>` to infer lowercase type parameters automatically in order of appearance, or declare `<first, second>` explicitly when you want to fix their order (for example, when callers pass explicit type arguments via `callee<Type>(...)`):

```spur
record Pair<first, second>
  left: first
  right: second
end

-- Inferred lowercase generic: `item` is inferred automatically.
function firstOrFallback(items: List<item>, fallback: item) returns item
do
  if listLength(items) == 0
    return fallback
  end
  return listGet(items, 0)
end

-- Explicit lowercase generic parameter list: `<first, second>`.
function swapPair<first, second>(pair: Pair<first, second>) returns Pair<second, first>
do
  return Pair(left: pair.right, right: pair.left)
end

function identity(value: item) returns item
do
  return value
end

function genericsDemo() returns Int effects [alloc]
do
  let numbers: List<Int> = [10, 20, 30]
  let head = firstOrFallback(numbers, 0)
  let swapped = swapPair(Pair(left: 1, right: "ok"))
  let explicit = identity<Int>(42)
  return head + swapped.right + explicit
end
```

Note that in an explicit generic call `identity<Int>(42)`, `<` must touch the function name and `>` must touch `(` so it is never confused with a `<` comparison.

### Closures (`Fn`), Value Snapshots, and Explicit `edit` Parameters

A closure uses `function(params) [returns Type] [effects ...] do ... end`. Outer variables read inside the closure are captured as immutable **value snapshots**—later changes to an outer `var` do not change the closure's snapshot. To mutate caller state through a closure, pass an explicit `edit` parameter:

```spur
function runTwice(callback: Fn(edit total: Int, delta: Int) returns Unit, edit total: Int, delta: Int)
do
  callback(edit total, delta)
  callback(edit total, delta)
end

function closureSnapshotDemo() returns Int
do
  var baseOffset = 10
  let addBase = function(value: Int) returns Int do
    return value + baseOffset
  end
  baseOffset = 99
  -- Value snapshot: `addBase` still captured `10`, not `99`.
  let snapshotResult = addBase(5)

  var accumulator = 0
  let step = function(edit total: Int, delta: Int) returns Unit do
    total = total + delta
  end
  runTwice(step, edit accumulator, 7)
  return snapshotResult + accumulator
end
```

### One-Shot `FnOnce` Closures via `take` Capture

Moving any outer local with `take` inside a closure (or capturing a linear `must` value) consumes that outer binding at closure creation time and produces a linear `FnOnce(...)` value. Pass a `FnOnce` with `take` and call it once:

```spur
function consumeToken(take value: Int) returns Int
do
  return value
end

function runOnce(take callback: FnOnce() returns Int) returns Int
do
  return callback()
end

function fnOnceDemo() returns Int
do
  let seed = 35
  let onceClosure = function() returns Int do
    return consumeToken(take seed) + 7
  end
  return runOnce(take onceClosure)
end
```

### Named Functions as `Fn` Values & Returning Closures

Any concrete (non-generic, non-`unsafe`) named function can be passed directly wherever a compatible `Fn(...)` value is expected. Functions can also return closures that capture values by snapshot:

```spur
function doubleValue(value: Int) returns Int
do
  return value * 2
end

function applyTransform(transform: Fn(value: Int) returns Int, input: Int) returns Int
do
  return transform(input)
end

function makeAdder(offset: Int) returns Fn(value: Int) returns Int
do
  return function(value: Int) returns Int do
    return value + offset
  end
end

function higherOrderDemo() returns Int
do
  let fromNamed = applyTransform(doubleValue, 21)
  let addFive = makeAdder(5)
  let chained = makeAdder(3)(4)
  return fromNamed + addFive(10) + chained
end
```

### Behavioral-Subtyping Contracts on `Fn` Types

Attach `requires` and `ensures` clauses directly to a `Fn(...)` type by naming the callback parameters you want to reference (and using `result` in `ensures`):

```spur
function applyPositiveGrowth(
  grow: Fn(input: Int) returns Int requires input > 0 ensures result >= input,
  value: Int
) returns Int
do
  return grow(value)
end

function contractedCallbackDemo() returns Int
do
  let tripleStep = function(input: Int) returns Int do
    return input * 3
  end
  return applyPositiveGrowth(tripleStep, 6) + applyPositiveGrowth(doubleValue, 9)
end
```

Passing a callback that violates `ensures` (for example returning `input - 1`) or calling `applyPositiveGrowth` with `0` traps `Contract` (`4`) at runtime and is caught statically by `spur prove`.

---

### Won't Compile (By Design)

**1. Mutating a captured outer `var` inside a closure** — Option A immutability error (see [`bad_closure_mutate_outer.spur`](./examples/05_functions/bad_closure_mutate_outer.spur)):

```spur
-- Won't compile: closures capture outer locals as immutable value snapshots.
function brokenClosureMutation() returns Int
do
  var total = 0
  let bump = function() returns Unit do
    total = total + 1
  end
  bump()
  return total
end
```

Use a `for`/`while` loop or pass `edit total` as an explicit parameter to the closure instead.

**2. Calling a `FnOnce` closure twice** — linear move error (see [`bad_fnonce_twice.spur`](./examples/05_functions/bad_fnonce_twice.spur)):

```spur
function consumeValue(take value: Int) returns Int
do
  return value
end

-- Won't compile: a `FnOnce` closure is consumed by its first call.
function callTwice() returns Int
do
  let seed = 10
  let once = function() returns Int do
    return consumeValue(take seed)
  end
  let first = once()
  let second = once()
  return first + second
end
```

Forgetting to call (or return/`take`-transfer) a `FnOnce` closure before scope exit is also a compile-time linearity error, just like leaking a `must record`.

**3. Positional argument after a named argument (or non-trailing default parameter)** — call/signature error:

```spur
-- Won't compile: a parameter without a default cannot follow one with a default.
function badDefaults(port: Int = 443, host: String) returns Int
do
  return port + stringLength(host)
end

-- Won't compile: positional arguments cannot follow a named argument.
function badCall() returns String effects [alloc]
do
  return buildEndpoint(port: 80, "example.com")
end
```

**4. Uppercase generic type parameter** — nominal/generic case rule:

```spur
-- Won't compile: type parameters MUST start with a lowercase letter (`item`, not `T`).
function badGeneric<T>(value: T) returns T
do
  return value
end
```

---

## 4. Good to Know & Edge Cases

> [!NOTE]
> **Queued consistency cleanups not yet shipped in today's compiler:** All working snippets in this chapter compile as-is today. The following Domain 05 cleanups are queued for upcoming compiler cleanup batches:
> - **Omitting `returns Unit` on `Fn(...)` / `FnOnce(...)` types:** Today, `Fn(...)` and `FnOnce(...)` require writing `returns Unit` explicitly (unlike `function` declarations and closures, which already default to `Unit`). Allowing `Fn(String)` / `FnOnce()` to default to `returns Unit` for 100% consistency is queued in Batch A.
> - **Calling indexed callables directly (`callbacks[0](1)`):** Today, postfix `(` only binds directly after a name, `(expr)`, `f(...)`, or a closure literal—not after `callbacks[0]`. Until Batch A enables `callbacks[0](1)`, bind `let callback = callbacks[0]` and call `callback(1)` (or write `(callbacks[0])(1)`).
> - **Generic-call lookahead for contracted `Fn` type arguments (`f<Fn(...) requires ...>(g)`):** Today, `<...>` lookahead on explicit generic calls stops at `requires`/`ensures` tokens. Fixing lookahead is queued in Batch A; until then, omit explicit `<...>` and let type inference bind the contracted `Fn` type.
> - **Default-parameter checker hardening:** Checking default expressions in an empty local scope (matching safety & MIR lowering) and explicitly rejecting `= expr` defaults on closures, `law`s, and `extern` functions are queued in Batch A. Always write self-contained default expressions that do not reference earlier parameters, and only attach defaults to regular `function` declarations.
> - **Canonical named-argument mode order (`save(user: edit alice)`):** Today the parser accepts both `save(user: edit alice)` and `save(edit user: alice)`. Dropping `save(edit user: alice)` so only `name: mode value` is valid is queued in Batch A—always write `save(user: edit alice)`.
> - **Generic function values (`let intId = id<Int>`):** Rejecting bare generic function references cleanly in `body_names.spur` with a closure-wrap hint is queued in Batch A, and full explicit `id<Int>` function values are queued in Batch C. Today, wrap a generic function in a tiny closure (`function(value: Int) returns Int do return id(value) end`) when passing it as a value.

- **Exact `FnOnce` trigger rule:** A closure becomes `FnOnce` whenever its body either moves *any* outer local with `take` (even a plain copyable `Int` or `String`) **or** captures a linear `must` value (`must record`, `Memory<T>`, `EmptySlot<T>`, or another `FnOnce`). Because `FnOnce` is itself linear, it cannot be stored in `List`/`Map`/`Set`/`Queue`/`Pool` or sent over v1 buffered channels.
- **Non-escaping closure borrows:** A closure that captures a borrowed view (`Slice<T>`, `StrSlice`), a borrowed (`read`/`edit`) callback parameter, a `FnOnce` parameter, or a closure of its own exact signature cannot escape its scope (cannot be returned or stored in a record or container). When a function wants to keep or return a reusable callback parameter, declare that parameter `take callback: Fn(...) returns ...`.
- **Callback effect subtyping:** Passing a callback with *fewer* effects than its `Fn(...)` parameter declares (for example a pure `effects none` function where `Fn(...) returns Int effects [alloc]` is expected) always works. Passing a callback with *more* effects than a `Fn(...)` parameter allows is rejected (`higher-order effect violation`, even if the caller permits those effects), and passing an effectful callback into any call (including a generic `item` parameter) requires the caller or callee to permit its effects.
- **Where `Fn` contracts are checked:** `Fn(...) requires ... ensures ...` clauses are validated across function parameters and return types, record fields, `law` parameters, and local `let` type annotations (`contracts_function_types.spur`, `contracts_clauses.spur`, `units_rules.spur`; the validator is also wired for `type` alias bases once Batch C expands aliases beyond integer scalars). Contract expressions must be pure (no effects, no `edit`, no `try`, and no allocating `String` concatenation).
- **`unsafe` functions & `functionAddress`:** An `unsafe function` cannot be taken as a `Fn` value—call it directly inside an `unsafe do ... end` block or another `unsafe function`. For FFI callbacks, `functionAddress(fnName)` (called inside `unsafe`) returns a `UInt64` address and requires a concrete, non-generic, non-ghost, non-builtin function identifier.
- **Function calls vs. record/variant constructors:** Function calls allow positional arguments before named arguments (`buildEndpoint("example.com", secure: false)`), whereas idiomatic record and choice-variant constructors should stay all-positional (`Point(1, 2)`) or all-named/punned (`Point(x: 1, y:)`) (banning mixed constructor arguments is queued in Batch A).

---

## 5. Quick-Reference Capability Table

### Functions, Defaults & Calls

| Syntax | Meaning | Key Rules |
|---|---|---|
| `function name(p: T) do ... end` | Pure `Unit`-returning function | `returns Unit` and `effects none` are defaults when omitted |
| `function name(p: T) returns R effects [e] do ... end` | Value-returning function with effects | Every control-flow path must `return` a value of type `R` |
| `param: T = expr` | Trailing default parameter | Must be trailing, `read`-only, and self-contained (regular `function` declarations only) |
| `f(a, b: 2)` | Positional-before-named call | Required positional arguments first, named overrides after; no positional after named |
| `f(host:, port:)` | Trailing-colon argument punning | Shorthand for `f(host: host, port: port)` |
| `f(user: edit alice)` | Named `edit`/`take` argument | Canonical mode order (`name: mode value`); modes must match signature |

### Generics

| Syntax | Meaning | Key Rules |
|---|---|---|
| `function id(v: item) returns item` | Inferred lowercase generic | Bare lowercase type names become type parameters in left-to-right order |
| `function swap<a, b>(p: Pair<a, b>) returns Pair<b, a>` | Explicit generic parameter list | Type parameters MUST start with ASCII lowercase (`a`–`z`); monomorphized at zero runtime cost |
| `identity<Int>(42)` | Explicit generic call | `<` must touch callee name and `>` must touch `(` |

### Function Types & Closures

| Syntax | Meaning | Key Rules |
|---|---|---|
| `Fn([mode] [name:] T, ...) returns R [effects ...]` | Reusable function / closure value | Captures outer variables by immutable value snapshot (Option A); `returns Unit` required today (omitting it is queued) |
| `FnOnce([mode] [name:] T, ...) returns R [effects ...]` | Linear one-shot closure | Triggered by any `take` capture of an outer local or capturing any linear `must` value; must be consumed/called once |
| `Fn(x: Int) returns Int requires ... ensures ...` | Contracted function type | Pure `requires`/`ensures` checked via behavioral subtyping across params, returns, record fields, `law`s, and local `let` annotations |
| `function(p: T) [returns R] [effects ...] do ... end` | Closure literal | Multi-line `do ... end`; `returns Unit` optional; cannot mutate captured outer `var`s |

### Runnable Fixtures

- Working example: [`examples/05_functions/good_functions.spur`](./examples/05_functions/good_functions.spur)
- Rejected closure mutating an outer `var`: [`examples/05_functions/bad_closure_mutate_outer.spur`](./examples/05_functions/bad_closure_mutate_outer.spur)
- Rejected calling a `FnOnce` closure twice: [`examples/05_functions/bad_fnonce_twice.spur`](./examples/05_functions/bad_fnonce_twice.spur)
