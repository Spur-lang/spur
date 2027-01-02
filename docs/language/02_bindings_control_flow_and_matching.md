# Chapter 02 — Bindings, Control Flow & Pattern Matching

Spur replaces hidden mutation, exceptions, and fallthrough switches with value-first bindings, expression-oriented branching, and compiler-proved pattern matching. Every path through a function is explicit, readable top to bottom, and checked before your code ever runs.

---

## 1. Why This Exists in Spur's Paradigm

Control flow in Spur is not a copy of C, Go, or Rust. Five deliberate choices work together so everyday code stays short while still giving the compiler and prover airtight guarantees:

- **`let` is truly frozen, not a shallow const reference.** Because Spur is value-first with copy-on-write containers, a `let` binding cannot be reassigned, cannot have its record fields modified, and cannot be mutated through a container helper like `listPush`. Even better, copying a value (`let snapshot = items`) gives you an independent value—mutating `items` later never changes `snapshot`.
- **Expression-oriented `if`, `if let`, and `match`.** Branching produces values directly, so you initialize `let` bindings cleanly instead of declaring a placeholder `var` and mutating it in every branch.
- **Matrix-proved exhaustiveness across variants and finite integer ranges.** Spur's pattern checker builds a full pattern matrix over nested variants, booleans, and finite integer widths (`Int8`..`Int128`, `UInt8`..`UInt128`). Covering `0..128` and `128..=255` on a `UInt8` is proved exhaustive with no dummy `else` arm required.
- **Structured exits with `try` and `defer`—no exceptions.** `try` propagates failures (`Result`) or absence (`Option`) up to the caller with one word, and scope-exit `defer` guarantees cleanups run in reverse order on every normal exit, `break`, `continue`, early `return`, or failed `try`.
- **Readable word logic and bug-proof precedence.** Boolean operators are plain words (`and`, `or`, `not`, `implies`), and bitwise operators (`&`, `^`, `|`, `<<`, `>>`) bind tighter than comparisons (`==`, `!=`, `<`, `>`), eliminating the classic C bug where `flags & mask == 0` silently parses as `flags & (mask == 0)`.

---

## 2. Simple Mental Model

Keep five rules in mind and every control-flow construct in Spur fits together cleanly:

1. **`let` freezes; `var` mutates.** Use `let` by default for values that never change. Use `var` when a local will be reassigned, have a field updated, or be passed to an `edit` parameter.
2. **No `do` or `then` on control flow; always close with `end`.** `if`, `if let`, `match`, `while`, and `for` start their condition or header on one line, put body statements on following lines, and close with `end`.
3. **Branches yield their last expression.** When `if`, `if let`, or `match` is used where a value is expected, the last expression in each branch becomes that branch's result, and all branches must agree on a compatible type.
4. **One catch-all word: `else`.** Use `else` for the fallback branch in `if`, `if let`, and `match`. Use `_` inside subpatterns (like `Some(_)`) when you want to ignore one piece of a pattern.
5. **`try` exits early; `defer` runs on scope exit.** `try` unwraps `Ok`/`Some` or returns `Err`/`None` immediately. `defer` schedules a cleanup statement that runs in LIFO order (last registered, first executed) whenever its enclosing block finishes.

---

## 3. How to Use It

### `let`, `var`, and Independent Value Copies

`let` binds an immutable value; `var` binds a mutable one. Type annotations (`: Type`) are optional whenever the type can be inferred:

```spur
function adjustScore(base: Int) returns Int
do
  let bonus = 10
  var total: Int = base + bonus
  total = total + 5
  return total
end
```

Because collections are values, taking a `let` snapshot of a `var` list freezes that snapshot completely—later mutations to `items` never leak into `snapshot`:

```spur
function snapshotExample() returns Int effects [alloc]
do
  var items: List<Int> = [10, 20]
  let snapshot = items
  listPush(edit items, 30)
  return listLength(snapshot) * 10 + listLength(items)
end
```

### Record Destructuring in `let`

Unpack a record's fields directly in a `let` binding using shorthand (`x`), renamed bindings (`x: left`), nested record patterns, or `_` to ignore a field:

```spur
record Point
  x: Int
  y: Int
end

function manhattan(point: Point) returns Int
do
  let Point(x, y) = point
  let Point(x: left, y: _) = point
  return x + y + left
end
```

*(For linear `must` records, write `let Lease(id) = take lease` to consume ownership explicitly—covered in Chapter 04.)*

### `if`, `else if`, `else`, and `if let`

`if` works both as a statement and as a value-producing expression. There is no `then` keyword:

```spur
function grade(score: Int) returns String
do
  return if score >= 90
    "A"
  else if score >= 75
    "B"
  else
    "C"
  end
end
```

Use `if let` when you only care about one pattern (including nested patterns) and want to bind its payload cleanly:

```spur
function effectivePort(configured: Option<Int>) returns Int
do
  let port = if let Some(value) = configured
    value
  else
    8080
  end
  return port
end
```

`if let` also chains naturally with `else if let` and `else`:

```spur
function unwrapNested(value: Option<Option<Int>>) returns Int
do
  if let Some(Some(inner)) = value
    return inner
  else if let Some(None) = value
    return 1
  else
    return 0
  end
end
```

### `match` — Variants, Ranges, `|`, Guards, and Exhaustiveness

`match` inspects a value against `case` arms from top to bottom. Every value must be covered, and any arm that can never be reached is a compile error.

**Choices, nested patterns, and guards:**

```spur
choice TaskState
  Queued
  Running(progress: Int)
  Finished(code: Int)
end

function summarize(state: TaskState) returns String
do
  return match state
    case Running(progress) if progress >= 100
      "finishing"
    case Running(_)
      "active"
    case Finished(0)
      "ok"
    case Finished(_)
      "failed"
    case Queued
      "waiting"
  end
end
```

Notice that `case Running(progress) if progress >= 100` has a guard (`if ...`). Because a guard can evaluate to `false` at runtime, guarded arms never count toward exhaustiveness—`case Running(_)` is still required to cover the remaining `Running` values.

**Or-patterns (`|`), string literals, and `else`:**

```spur
function methodKind(verb: String) returns Int
do
  return match verb
    case "get" | "head"
      1
    case "post" | "put"
      2
    else
      0
  end
end
```

**Matrix-proved exhaustiveness on finite integer ranges (`..` exclusive, `..=` inclusive):**

```spur
function byteBand(byte: UInt8) returns String
do
  return match byte
    case 0..128
      "ascii"
    case 128..=255
      "high"
  end
end
```

Because `0..128` covers `0..=127` and `128..=255` covers the rest of `UInt8`, the compiler proves the `match` is exhaustive with no `else` arm.

### Loops: `while`, `for`, `break`, and `continue`

**`while` loops** accept optional `invariant` clauses followed by at most one `decreases` termination measure (always in that order: all `invariant` clauses before `decreases`):

```spur
function sumUpTo(limit: Int) returns Int
do
  var remaining = limit
  var total = 0
  while remaining > 0
    invariant remaining >= 0
    decreases remaining
    total = total + remaining
    remaining = remaining - 1
  end
  return total
end
```

**`for` loops** iterate either over an exclusive integer range (`start..stop`) or directly over a `List`, `Array`, or `Slice`:

```spur
function sumOddRange(limit: Int) returns Int
do
  var total = 0
  for step in 0..limit
    if step % 2 == 0
      continue
    end
    total = total + step
  end
  return total
end

function sumItems(items: List<Int>) returns Int
do
  var total = 0
  for item in items
    if item < 0
      break
    end
    total = total + item
  end
  return total
end
```

Inside `for item in items`, the loop variable `item` is immutable, and the compiler prevents mutating `items` while you iterate over it.

### `defer` — Guaranteed Scope-Exit Cleanup

`defer <stmt>` registers a cleanup statement to run when the enclosing block exits—whether normally, via `break`/`continue`, via early `return`, or via a failed `try`. Multiple `defer` statements in the same scope run in reverse (LIFO) order, and a `return` expression is evaluated *before* the deferred statements run:

```spur
function recordOrder(edit log: List<Int>) returns Int effects [alloc]
do
  defer listPush(edit log, 1)
  for step in 0..2
    defer listPush(edit log, 10 + step)
  end
  defer listPush(edit log, 2)
  return listLength(log)
end
```

Here the loop body defers run at the end of each iteration (`10`, then `11`), `return listLength(log)` evaluates to `2`, and then the function-level defers run in LIFO order (`2`, then `1`), leaving `log` as `[10, 11, 2, 1]`.

### `try` — Clean Propagation for `Result` and `Option`

`try` unwraps an `Ok` or `Some` value and returns `Err` or `None` immediately to the caller—no exception tables and no nested boilerplate:

```spur
function safeDivide(numerator: Int, denominator: Int) returns Result<Int, String>
do
  if denominator == 0
    return Err("division by zero")
  end
  return Ok(numerator / denominator)
end

function doubledRatio(numerator: Int, denominator: Int) returns Result<Int, String>
do
  let quotient = try safeDivide(numerator, denominator)
  return Ok(quotient * 2)
end

function positiveDouble(candidate: Option<Int>) returns Option<Int>
do
  let value = try candidate
  if value <= 0
    return None
  end
  return Some(value * 2)
end
```

### Logical Operators (`and`, `or`, `not`, `implies`) & Bitwise Precedence

`and` and `or` short-circuit left to right. `implies` is a right-associative runtime `Bool` operator (`a implies b` means `(not a) or b`), useful in both pure helper functions and contracts:

```spur
function canShip(paid: Bool, hasStock: Bool, flagMask: Int) returns Bool
do
  let ready = paid implies hasStock
  let flagSet = flagMask & 0b0010 == 0b0010
  return ready and flagSet and not false
end
```

*(Complete runnable example exercising every construct above: [`examples/02_control_flow/good_control_flow.spur`](./examples/02_control_flow/good_control_flow.spur).)*

---

### Won't Compile (By Design)

**1. Mutating a `let` binding** — safety error (see [`bad_mutate_let.spur`](./examples/02_control_flow/bad_mutate_let.spur)):

```spur
-- Won't compile: `let` bindings are immutable; use `var` to reassign.
function broken() returns Int
do
  let count = 1
  count = 2
  return count
end
```

Writing `let mut count = 1` is also rejected immediately at parse time with a hint pointing to `var`.

**2. Non-exhaustive `match`** — exhaustiveness error (see [`bad_non_exhaustive_match.spur`](./examples/02_control_flow/bad_non_exhaustive_match.spur)):

```spur
choice Signal
  Go
  Slow
  Stop
end

-- Won't compile: `Stop` is not covered and there is no `else` arm.
function waitSeconds(signal: Signal) returns Int
do
  return match signal
    case Go
      0
    case Slow
      5
  end
end
```

**3. Control flow or `try` inside `defer`** — checker error:

```spur
-- Won't compile: `return`, `break`, `continue`, `try`, and nested `defer` are forbidden in `defer`.
function broken() returns Int
do
  defer return 1
  return 0
end
```

**4. `if let` expression without `else`, or using `then`** — checker / parse error:

```spur
-- Won't compile: `if let` used as a value must have an `else` branch.
function broken(item: Option<Int>) returns Int
do
  let found = if let Some(value) = item
    value
  end
  return found
end
```

---

## 4. Good to Know & Edge Cases

> [!NOTE]
> **Queued consistency cleanups not fully implemented in today's compiler yet:** The following simplifications are queued for upcoming compiler cleanup batches:
> - **Inclusive `..=` in `for` loops:** `a..=b` works in `match` patterns today, but `for` loops currently accept only exclusive `a..b`.
> - **Record patterns in `match` and `if let`:** Record destructuring (`let Point(x, y) = p`) currently works in `let` statements only; matching records inside `match` and `if let` is queued.
> - **Multi-statement `defer do ... end` blocks:** Today `defer` takes a single statement (`defer cleanup(edit state)`); `defer do ... end` and fixing lookahead on `defer var` are queued.
> - **Complete `checkBinding` / `defer` wiring for `let x = take y` / `var x = take y`:** Single-variable `= take` moves already parse, check, and run today (including linear `must` moves), while wiring `checkTaken` in `checkBinding` (for closure `FnOnce` capture inference on non-`must` locals) and `defer` consumption tracking is queued.
> - **Canonical `else` in `match` & uniform `if` expression diagnostic:** Always write `else` for catch-all arms in `match` (bare top-level `case _` is queued for removal, while `_` inside subpatterns like `Some(_)` stays), and always include an `else` branch on `if` expressions (aligning `if`'s missing-`else` diagnostic with `if let` is queued).

- **`Result` values must never be silently dropped.** Calling a function that returns `Result<T, E>` as a bare statement or discarding it with `let _ = fallible()` is a compile error. Handle it with `try`, `match`, `if let`, `unwrapOr`, or an explicit `ignoreResult(...)`.
- **`try` error types must match.** Inside a function returning `Result<U, E>`, `try` requires a `Result<T, E>` with the same error type `E`. Inside a function returning `Option<U>`, `try` requires an `Option<T>`. (Note: today's type-mismatch diagnostic on a non-`Result`/non-`Option` operand mentions `Result<T, E>` only; updating the wording to mention both is queued.)
- **Or-pattern bindings must agree.** In `case A(value) | B(value)`, every alternative in `|` must bind the exact same variable names with matching types.
- **Duplicate and unreachable `match` arms are errors.** Putting an arm after `else`, repeating a variant or literal, or writing a range already contained inside an earlier unguarded range (such as `case 0..10` followed by `case 5`) is rejected at compile time.
- **Loop `invariant` and `decreases` rules.** On `while`, all `invariant` clauses must appear before the optional single `decreases` clause. On `for`, `invariant` clauses are allowed, while `decreases` is rejected because `for` loops already have bounded iteration.
- **Multi-line `implies` and `-`.** Binary operators may begin on the next line, *except* `-` and `implies` must be inside parentheses `(...)` so the parser does not mistake them for a unary minus or a new statement.
- **No `let` record destructuring with `: Type`.** Write `let Point(x, y) = origin`, not `let Point(x, y): Point = origin`.
- **No array/slice index assignment syntax (`a[i] = v`).** Direct assignment `place = value` targets variables and dotted record fields (`point.x = 10`); mutate arrays, lists, and slices with `arraySet`, `listSet`, and `sliceSet`.

---

## 5. Quick-Reference Capability Table

### Bindings & Control Flow

| Construct | Canonical Syntax | Rules / Notes |
|---|---|---|
| Immutable binding | `let name [: Type] = [take] expr` | Deeply frozen; cannot reassign, edit fields, or pass `edit` |
| Mutable binding | `var name [: Type] = [take] expr` | Reassignable; fields mutable; valid target for `edit` |
| Record destructuring | `let Point(x, y: renamed) = expr` | `let`-only today; supports nesting and `_`; add `= take expr` for linear `must` records |
| Assignment | `target = expr` / `rec.field = expr` | Variables and record fields (`arraySet`/`listSet`/`sliceSet` for indexed containers) |
| Conditional | `if cond ... [else if cond ...] [else ...] end` | Statement or expression; no `then` or `do`; include `else` in expression position |
| Pattern conditional | `if let Pat = expr ... [else if let ...] [else ...] end` | Statement or expression; requires `else` in expression position |
| Pattern match | `match expr` / `case Pat [if guard]` / `else` / `end` | Statement or expression; matrix-proved exhaustiveness; use `else` as catch-all |
| While loop | `while cond [invariant e]* [decreases e] ... end` | All `invariant` clauses must precede `decreases` |
| Range `for` loop | `for i in start..stop [invariant e]* ... end` | Exclusive `start..stop` today (`..=` queued); matching integer bounds; no `decreases` |
| Collection `for` loop | `for item in coll [invariant e]* ... end` | Iterates `List`, `Array`, or `Slice`; `item` is immutable; `coll` cannot be mutated inside loop |
| Loop exits | `break` / `continue` | Valid inside `while` and `for`; forbidden inside `defer` |
| Early return | `return [expr]` | Evaluates `expr` before running active `defer` statements; forbidden inside `defer` |
| Scope-exit cleanup | `defer <stmt>` | Runs in LIFO order on every scope exit (`defer do ... end` queued); no `return`/`break`/`continue`/`try`/nested `defer` |
| Early propagation | `try expr` | Works on `Result<T, E>` (matching `E`) and `Option<T>`; forbidden inside `defer` |

### Supported `match` / `if let` Patterns (Today)

| Pattern | Example | Notes |
|---|---|---|
| Variant (unit or payload) | `None`, `Some(v)`, `Ok(Some(v))`, `ns::Variant(a, _)` | Arbitrary nesting; `_` ignores a subpattern |
| Lowercase binding | `value` | Binds payload or scrutinee as an immutable local |
| Or-pattern | `"get" \| "head"`, `1 \| 3 \| 5` | Every branch must bind identical names and types |
| Literals | `true`, `false`, `"ok"`, `42`, `-1` | Type must match scrutinee; integer literals checked for target width |
| Integer ranges | `0..128` (exclusive), `128..=255` (inclusive) | Proves full-domain exhaustiveness on finite integer types |
| Match guard | `case Some(n) if n > 0` | `Bool` expression; guarded arms do not count toward exhaustiveness |
| Catch-all arm | `else` | Always last; arms after `else` are compile errors |

### Operator Precedence (High → Low)

| Precedence | Operators | Associativity | Notes |
|---:|---|---|---|
| **11** | `a[i]`, `a.f`, `f(x)`, `x as T`, `100 Cents` | Left | Postfix (`100 Cents` must stay on one line) |
| **10** | `-x`, `not x`, `~x`, `try x` | Right | Prefix unary |
| **9** | `*`, `/`, `%` | Left | Checked arithmetic |
| **8** | `+`, `-` | Left | Checked arithmetic (`+` also concatenates `String`) |
| **7** | `<<`, `>>` | Left | Shift count checked in `0..bit_width` |
| **6** | `&` | Left | Bitwise AND (tighter than `==`) |
| **5** | `^` | Left | Bitwise XOR (tighter than `==`) |
| **4** | `\|` | Left | Bitwise OR (tighter than `==`) |
| **3** | `==`, `!=`, `<`, `<=`, `>`, `>=` | Left | Comparisons |
| **2** | `and` | Left | Short-circuiting logical AND |
| **1** | `or` | Left | Short-circuiting logical OR |
| **0** | `implies` | **Right** | Runtime & contract `Bool` implication (`a implies b implies c` == `a implies (b implies c)`) |

### Runnable Fixtures

- Working example: [`examples/02_control_flow/good_control_flow.spur`](./examples/02_control_flow/good_control_flow.spur)
- Rejected `let` mutation: [`examples/02_control_flow/bad_mutate_let.spur`](./examples/02_control_flow/bad_mutate_let.spur)
- Rejected non-exhaustive `match`: [`examples/02_control_flow/bad_non_exhaustive_match.spur`](./examples/02_control_flow/bad_non_exhaustive_match.spur)
