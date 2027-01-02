# SPUR Surface Grammar (`GRAMMAR.md`)

Grounded 100% in Stage 1 `spur` (`frontend/flat/{lexer,words,parser,parse_*}.spur`). Zero syntax is invented or guessed.

---

## 1. Lexical Structure

- **Encoding:** UTF-8; one leading UTF-8 BOM (`U+FEFF`) is stripped before scanning.
- **Line Comments:** `--` to the next line break. **SPUR has NO `//` or `/* */` comments.**
- **Line Breaks:** `\n`, `\r` (`\r\n` counts as one), VT (`\u{0b}`), FF (`\u{0c}`), FS–RS (`\u{1c}`–`\u{1e}`), NEL (`\u{85}`), LS (`\u{2028}`), PS (`\u{2029}`). Every line break ends a `--` comment and separates statements.
- **Forbidden C/Rust/JS Punctuation (hard lex errors with hints):**
  - `{` `}` (use `do ... end`), `;` outside `[val; count]`, `->` (use `returns Type` / `case Pattern`), `&&` (use `and`), `||` (use `or`), `!` (use `not`), `===` / `!==` (use `==` / `!=`), unary `&` (use `read`/`edit`/`take` modes).

### Reserved Keywords (35)
Ids `1..35` in `frontend/flat/words.spur` (`interface` is not a keyword):

| Category | Keywords |
|---|---|
| Declarations | `unit`, `record`, `must`, `choice`, `function`, `returns`, `extern` |
| Effects & Contracts | `effects`, `none`, `requires`, `ensures`, `old` |
| Control & Bindings | `do`, `end`, `let`, `mut` *(rejected in `let mut`; use `var`)*, `if`, `else`, `match`, `case`, `while`, `for`, `break`, `continue`, `return`, `try` |
| Modes & Operators | `read`, `edit`, `take`, `true`, `false`, `and`, `or`, `not`, `as` |

### Contextual Words & Modifiers (parsed as identifiers outside their grammar position)
- **Declarations, modules & specs:** `namespace`, `use`, `private`, `type`, `where`, `const`, `flags`, `test`, `law`, `proof`, `auto`, `lean`, `tested`, `invariant`, `decreases`, `guarantees`, `default`, `target`, `forall`, `exists` *(Note: `public` is rejected at parse time—public is the default.)*
- **Systems, layout, GPU & verification modifiers (`frontend/flat/parse_modifiers.spur`):** `unsafe`, `ghost`, `export`, `c_layout`, `gpu_layout`, `align`, `global`, `thread_local`, `gpu`, `compute`, `workgroup`, `vertex`, `fragment`
- **Bindings, control & fibers:** `var`, `in`, `defer`, `implies`, `scope`, `spawn`, `select`; in `select` arms also `recv`, `send`, `after`, `cancelled`, `closed`

### Punctuation & Operator Tokens
- **Three-char:** `..=` (inclusive integer range pattern)
- **Two-char:** `=>`, `==`, `!=`, `<=`, `>=`, `..`, `::`, `<<`, `>>`
- **Single-char:** `=`, `<`, `>`, `+`, `-`, `*`, `/`, `%`, `(`, `)`, `[`, `]`, `,`, `:`, `.`, `^`, `~`
- **Context-sensitive single-char:** `;` (only directly inside `[val; count]`), `&` (binary bitwise AND after an operand, never `&&`), `|` (binary bitwise OR or pattern or-separator, never `||`).

### Literals
- **Integer:** decimal (`42`, `1_000_000`), hex (`0xFF_00`), binary (`0b1010_0101`). Parsed up to `UInt128`; unary `-` folds directly into negative integer literals (allowing `Int64`/`Int128` minimum values).
- **Float:** decimal with fractional part and/or scientific exponent (e.g. `3.14`, `0.5`, `1e10`, `2.5E-3`).
- **String:** `"..."` on a single line; escapes: `\n`, `\t`, `\r`, `\"`, `\\`.
- **Interpolated String:** `$"hello {expr}"` on a single line (same 5 escapes as `"..."`, plus `{{` and `}}` for literal `{` and `}`; interpolates `String` and primitive `Int*`/`UInt*`/`Float32`/`Float64`/`Bool` values directly).
- **Boolean:** `true`, `false`.
- **List / Fixed Array:** `[e0, e1, ...]` (lowers to `List<T>` or `Array<T, N>` by type context) or repeat `[value; count]` (fixed array).

---

## 2. Operator Precedence & Associativity

Exact binding powers from `frontend/flat/parser.spur` (`powerTable`) and `frontend/flat/parse_expressions.spur` (higher binds tighter):

| Level | Operators | Associativity | Notes |
|---:|---|---|---|
| **11** | `expr[i]`, `expr.field`, `expr(args)`, `expr as Type`, `expr UnitName` | Left (postfix) | Unit suffix (`100 Cents`) must be on the same line |
| **10** | `-x`, `not x`, `~x`, `try x` | Right (prefix) | Unary prefix level |
| **9** | `*`, `/`, `%` | Left | Trapping checked arithmetic |
| **8** | `+`, `-` | Left | Trapping checked arithmetic |
| **7** | `<<`, `>>` | Left | Shift count checked in `0..bit_width` |
| **6** | `&` | Left | Bitwise AND |
| **5** | `^` | Left | Bitwise XOR |
| **4** | `|` | Left | Bitwise OR |
| **3** | `==`, `!=`, `<`, `<=`, `>`, `>=` | Left | Comparisons |
| **2** | `and` | Left | Short-circuiting logical AND |
| **1** | `or` | Left | Short-circuiting logical OR |
| **0** | `implies` | **Right** | Contextual logical implication (`a implies b implies c` == `a implies (b implies c)`) |

*Newline continuation rule:* binary operators may continue on the next line after a newline, except `-` and `implies` require enclosing parentheses (`parenDepth > 0`) to avoid ambiguity with unary `-` or statement starts.

---

## 3. Top-Level Declarations

Declarations are public by default (`public` is rejected at parse time); write `private` only to hide an item (`use`, `namespace`, `test`, and `law` cannot be `private`). Items can be grouped in nested `namespace a::b ... end` blocks (`::` is strictly required; `.` in `namespace` and `use` paths is rejected) (`frontend/flat/parse_declarations.spur`).

```text
use ns::path                      -- open namespace path (strictly `::`; `.` is rejected)
use ns::path as short             -- namespace alias (cannot be private)

const LIMIT: Int = 64             -- typed top-level compile-time constant
private const SCALE = 2 * 3       -- inferred-type top-level constant

unit Cents: Int                   -- nominal unit wrapper over a numeric base type
type Port = Int where self >= 1 and self <= 65535    -- refined integer type (no generic `<t>` params; integer base today; binds `self`)

flags Perms: UInt8                -- type-safe bitmask (`UInt8|UInt16|UInt32|UInt64`; defaults to `UInt32`; no `do`)
  canRead = 1 << 0
  canWrite = 1 << 1
  readWrite = canRead | canWrite  -- auto-provides `empty` (0) and `all` (OR of declared members)
end

[must] [c_layout | gpu_layout] [align(N)] record Name[<t, u>]   -- type params MUST be lowercase
  [private] [ghost] fieldName: Type
  [invariant <BoolExpr>]*         -- record invariants (binds `self` and bare field names; `invariant: Type` remains a valid field name)
end

[must] [ghost] choice Name[<t, e>]
  UnitVariant
  PayloadVariant(field: Type, ...)
end

extern ["link_sym"] [unsafe] function name(params...) [returns Type] [effects ...]   -- non-generic; `unsafe` before `function` (`unsafe extern` rejected); optional `"link_sym"` is a valid C symbol identifier

export "c_sym" [unsafe] function name(params...) [returns Type] [effects ...]
  [requires <BoolExpr>]*
  [ensures <BoolExpr>]*
  [decreases <IntExpr>]*
  [guarantees <GuaranteeClause> { "," <GuaranteeClause> }]*
do
  <stmt>*
end

gpu compute(workgroup = (X, Y, Z)) function name(params...) [returns Type] [effects none]
gpu vertex function name(params...) [returns Type] [effects none]
gpu fragment function name(params...) [returns Type] [effects none]

[unsafe | ghost] function name[<t>](mode p: Type [= <Expr>], ...) [returns Type] [effects none | [e1, e2]]
  [requires <BoolExpr>]*
  [ensures <BoolExpr>]*
  [decreases <IntExpr>]*
  [guarantees <GuaranteeClause> { "," <GuaranteeClause> }]*
do
  <stmt>*
end

global var name: Type = <ConstExpr>
thread_local var name: Type = <ConstExpr>

test "human readable name" [effects none | [e1, ...]]
do
  <stmt>*
end

law name(a: T, b: U)
  -- `requires`, `let`, and `ensures` clauses may appear in any order (at least one `ensures`)
  [requires <BoolExpr>]*
  [let x [: T] = <Expr>]*
  [ensures <BoolExpr>]+
  [proof auto | lean <LeanName> | tested]   -- optional; defaults to `auto`
end
```

### Record, Export, Constant & GPU Modifier Rules (`frontend/flat/parse_modifiers.spur`)
- **Record modifiers** (`must`, `c_layout`, `gpu_layout`, `align(N)`) may appear in any order before `record`.
- `align(N)` requires a power-of-two integer literal `N` in `1..4096`; duplicate `align(...)` on the same record is a parse error.
- `c_layout` and `gpu_layout` select mutually exclusive layout regimes (`gpu_layout` may pair with `align(N)`); normal `record`s pack fields by descending alignment by default (the old `compact` modifier is rejected).
- `export "c_sym"` requires a non-empty valid ASCII C identifier (`[A-Za-z_][A-Za-z0-9_]*`), cannot be combined with `extern` or generic `<t>`, and places optional `unsafe` directly before `function` (`export "c_sym" unsafe function ...`). `extern ["link_sym"]` (also non-generic, with optional valid C symbol `"link_sym"` and mandatory `effects [ffi]`) likewise places optional `unsafe` directly before `function` (`extern ["link_sym"] unsafe function ...`; old `unsafe extern` is rejected). `gpu ... unsafe` is rejected.
- **`const` declarations:** `[private] const Name [: Type] = <ConstExpr>` fold at compile time (`frontend/flat_check/const_eval.spur`, `const_eval_extended.spur`, `const_float.spur`) across integers, unsigned widths, `Float32`/`Float64` arithmetic/comparisons/casts, exact `Decimal`, `unit`, `Bool`, `String` concatenation, and `if`/`else`.
- **`flags` declarations (`frontend/flat/parse_flags.spur`, `frontend/flat_check/flags_rules.spur`, `flags_calls.spur`):** `[private] flags Name [: UInt8|UInt16|UInt32|UInt64] ... end` (defaults to `UInt32`; `do` is rejected). Members evaluate non-negative constant bitmask expressions (`|`, `&`, `^`, `<<`, `>>`, and earlier members). Reserved auto-generated members `empty` and `all` are accessed via `Flags::empty` / `Flags::all` (only `Flags::member` is valid; `Flags.member` is rejected). Supports `|`, `&`, `^`, `~` (masked to `all`), `==`/`!=` (no `<`/`>` ordering), and builtins `flagsContains`, `flagsRaw`, `flagsFromRaw<T>`, and `flagsFromRawTruncate<T>` (`flagsNot` is removed).
- **Default parameters, named/punned calls & generic calls:** parameters on regular `function` declarations may specify trailing `read`-only `= <Expr>` defaults (e.g. `function makePoint(left: Int = 1, right: Int = 2 + 3) returns Point`); callers may omit trailing defaulted arguments, pass positional arguments before named arguments (`connect("example.com", timeout: 30)`), pass named arguments in any order (`makePoint(right: 5)`), or use trailing-colon punning (`foo(x:, y:)`). For named `edit`/`take` arguments, `save(user: edit alice)` is the only valid form (`save(edit user: alice)` is rejected). Record and choice-variant constructors must be all-positional or all-named/punned (mixed calls are rejected). Explicit generic calls use `callee<T, U>(args...)` with `<` adjacent to `callee` and `>` adjacent to `(` (including contracted `Fn` type arguments), and indexed callables support direct `callbacks[0](arg)` calls.
- **GPU shader declarations:** `gpu compute(workgroup = (X, Y, Z))` requires three positive integer literal dimensions `X, Y, Z >= 1`; `gpu vertex` and `gpu fragment` take no workgroup clause.
- When `<t>` is omitted on a `function` signature, bare lowercase type names in parameter/return types are inferred as type parameters in order of appearance (`frontend/flat/parse_functions.spur`).

### Zero-`#ifdef` Target Overrides
Inside a `function` body (**without `do`**; `target(...)` requires a preceding `default` section), platform-specific bodies use contextual `default` and `target(<name>)` sections (no preprocessor):
```text
function fastPop(x: UInt64) returns Int
  default
    ...
  target(native)
    ...
  target(glsl)
    ...
end
```
Valid target names (`types/targets.spur`, `frontend/flat/parse_contracts.spur::isTargetName` — 15 canonical identifiers): `native`, `darwin`, `linux`, `windows`, `ios`, `android`, `wasm`, `wasi`, `c`, `c11` *(normalized to `c`)*, `embedded`, `wgsl`, `glsl`, `spirv`, `msl` (precedence: OS override > backend override > `default`; hyphenated CLI keys like `ts-dts` are not valid `target(...)` identifiers).

---

## 4. Parameter Modes & Types

- **Parameter Modes:** `read` (default when omitted), `edit` (exclusive mutable borrow; call site must also write `edit arg`; in-place `Memory` element borrow uses free function `memoryAt(edit mem, index)`—`edit memory.at(index)` is rejected), `take` (move/consume ownership; call site must always write `take arg` on every `take` parameter, and `take` function parameters are read-only inside the callee until rebound with `var local = take param`; the 5 `traitKeepsTemporary` builtins—`own`, `unbox`, `secret`, `okOr`, `withContext`—declare a `read` first parameter that also accepts an optional `take` and preserves temporary linear/`Result` values).
- **Builtin Types (`frontend/flat/words.spur`, `frontend/flat_check/gpu_types.spur`, `ir/*_operations.spur`):**
  - **Scalars & text:** `Int`, `Int8`, `Int16`, `Int32`, `Int64`, `Int128`, `UInt8`, `UInt16`, `UInt32`, `UInt64`, `UInt128`, `Float`, `Float32`, `Float64`, `Decimal`, `Bool`, `String`, `Bytes`, `Unit`, `StrSlice`, `Char` *(opaque Unicode scalar built via `charFromCodePoint` / `charToCodePoint`)*
  - **CoW containers, ownership & arenas:** `Option<T>`, `Result<T, E>`, CoW containers (`List<T>`, `Map<K, V>`, `Set<T>`, `Queue<T>`, `Pool<T>`, `Bytes`), `Id<T>`, `Own<T>`, `Secret<T>` *(one-way information-flow wrapper with zero unwrap builtin; `Secret<Secret<T>>` auto-flattens to `Secret<T>`; pure for scalars/value records, `effects [alloc]` for `String`/`Bytes`/generic `t`; banned on `export`, non-crypto `extern`, globals, `gpu_layout`, and `Set`/`Map` keys)*, `Slice<T>`
  - **Linear memory & boxed CoW:** `Memory<item>`, `EmptySlot<item>`, `Cow<T>`
  - **Unified SIMD & G0 GPU math:** `Float16` *(opaque 2-byte GPU-only layout record; not a CPU scalar primitive)*, `Vec2f`, `Vec3f`, `Vec4f`, `Vec2h`, `Vec4h`, `Vec2i`, `Vec3i`, `Vec4i`, `Vec8i`, `Vec16u8`, `Vec2u`, `Vec3u`, `Vec4u`, `Mat2f`, `Mat3f`, `Mat4f`
  - **GPU address spaces & textures:** `Uniform<T>`, `StorageRead<T>`, `StorageReadWrite<T>`, `Workgroup<T>`, `Texture2d`, `Sampler`
  - **Concurrency:** `Scope` *(compiler built-in)*; `ChannelSender<item>`, `ChannelReceiver<item>`, `ChannelPair<item>` *(linear `must record`s in `stdlib::concurrent`, imported via `--stdlib=stdlib`)*
  - **Device registers:** `InputRegister<T>`, `must OutputRegister<T>` *(legacy `Mmio<T>` removed)*
  - **Fixed array:** `Array<ElemType, N>` (`N > 0` positive integer literal)
  - **Function types with optional named parameters, default `returns Unit` & contracts (`parseFunctionType`):**
    ```text
    Fn([mode] [name:] T1, ...) [returns R] [effects ...] [requires <BoolExpr>]* [ensures <BoolExpr>]*
    FnOnce([mode] [name:] T1, ...) [returns R] [effects ...] [requires <BoolExpr>]* [ensures <BoolExpr>]*
    ```
    Example: `Fn(input: Int, edit state: Int) returns Int effects [alloc] requires input > 0 ensures result >= input`.
  - **Named / qualified:** `Point`, `money::Cents`

---

## 5. Statements & Control Flow

- **Immutable binding:** `let x [: Type] = [take] expr` (`let mut` is a parse error—use `var`).
- **Record destructuring & `var` destructuring:**
  - Immutable and mixed per-binding `var` destructuring: `let Record(field, var other, field: var renamed, var punned:, field: Nested(var inner)) = [take] source` (`_` ignores a field; `var _` is rejected; no `: Type` annotation; `take` moves a whole variable and is required for linear `must` records).
  - Whole-pattern mutable shorthand: `var Record(a, b) = [take] source` makes every non-wildcard leaf binding mutable (`spur fmt` canonicalizes to `let Record(var a, var b) = [take] source`).
  - Record patterns are also supported in `match` and `if let` (without `var` binding modifiers, which are restricted to `let`/`var` destructuring).
- **Mutable binding:** `var x [: Type] = [take] expr`.
- **Assignment:** `place = expr` (variables or dotted record fields; array/list/slice mutation uses `arraySet`/`listSet`/`sliceSet`).
- **Unsafe block:** `unsafe do <stmt>* end` (statement or block expression yielding its tail value; also valid directly after `defer` as `defer unsafe do <stmt>* end`; requires `[unsafe]` policy compliance; closures inside `unsafe do ... end` reset `inUnsafeBlock` to `false`).
- **Conditionals:** `if cond ... [else if cond ...]* [else ...] end` (no `then`, no `do`; include `else` in expression position).
- **Pattern conditional (`if let`):** `if let <Pattern> = <Expr> ... [else if let ...]* [else ...] end` (usable as both a statement and an expression; requires `else` in expression position).
- **Pattern matching (`frontend/flat/parse_patterns.spur`, `parse_flow.spur`):**
  ```text
  match scrutinee
    case Some(Ok(value)) if value > 0
      ...
    case "get" | "head"
      ...
    case 0..=9
      ...
    case 10..20
      ...
    else
      ...
  end
  ```
  Supported `match`/`if let` patterns: `_` (valid inside subpatterns like `Some(_)`; bare top-level `case _` is rejected—use `else` as the catch-all `match` arm), nested bindings, nested choice variants (`Some(Ok(v))`, `ns::Variant(p1, p2)`), or-patterns (`P1 | P2`, all alternatives binding the same names/types), string literals (`"text"`), booleans (`true`, `false`), signed integer literals (`-N`), exclusive/inclusive integer ranges (`lo..hi`, `lo..=hi`), and optional match guards (`case <Pattern> if <BoolExpr>`; guarded arms do not count toward exhaustiveness). Exhaustiveness covers choices, `Bool`, `Option`, `Result`, and full finite integer domains (`Int8`..`Int128`, `UInt8`..`UInt128`).
- **Loops:**
  - `while cond` followed by optional `invariant <BoolExpr>*` (all invariants must precede `decreases`), optional single `decreases <IntExpr>`, then body and `end`.
  - `for i in start..end` (exclusive) or `for i in start..=end` (inclusive) followed by optional `invariant <BoolExpr>*` (lowered to `ProofMir`/`FIR`), body, `end` (`decreases` is rejected on `for` loops).
  - `for x in iter` (`Array`, `List`, or `Slice`) followed by optional `invariant <BoolExpr>*` (lowered to `ProofMir`/`FIR`), body, `end` (`decreases` is rejected; `x` is immutable).
  - `break`, `continue`, `return [expr]`, `defer <stmt>` or `defer do <stmt>* end` (`return`, `break`, `continue`, `try`, and nested `defer` are forbidden inside `defer`).
- **Fibers** (statements only, see [`SEMANTICS.md`](./SEMANTICS.md) §10):
  ```text
  scope s do
    spawn(edit s, take job) do
      ...
    end
    select
      case recv(edit receiver) => message   -- the name is optional
        ...
      case send(edit sender, take reply)    -- or a plain value
        ...
      case after(5000)
        ...
      case cancelled
        ...
      case closed
        ...
    end
  end
  ```
  `after`, `cancelled`, and `closed` stand at most once in a `select`.

---

## 6. Expressions & Contract Clauses

- **Block expressions:** `if ... else ... end`, `if let ... else ... end`, `match ... end`, and `unsafe do ... end` in expression position yield their tail expression.
- **Early propagation (`try`):** prefix `try <Expr>` unwraps `Result<T, E>` (returning `Err(e)` early when the enclosing function returns `Result<_, E>`) or `Option<T>` (returning `None` early when the enclosing function returns `Option<_>`); forbidden inside `defer`.
- **Closures (`parseClosure`):** `function(mode p: T, ...) [returns R] [effects ...] do <stmt>* end` (`returns R` defaults to `Unit`; `effects` defaults to `effects none`).
- **Named Arguments & Trailing-Colon Punning (`parseArgument`):** both record/variant constructors (`Point(1, 2)`, `Point(x: 1, y:)`, `Rectangle(width: 4, height: 6)` — all-positional or all-named/punned, no mixing) and function calls (`foo(x:, y:)`, `connect("example.com", timeout: 30)`) support named arguments and trailing-colon punning (`x:` binds `x: x`). For named `edit`/`take` arguments on function calls, `save(user: edit alice)` is the only valid form (`save(edit user: alice)` is rejected).
- **Effects & `guarantees` clauses (`frontend/flat/parse_types.spur`, `frontend/flat/parse_guarantees.spur`):**
  - `effects none` (default when omitted) or `effects [e1, e2, ...]` over the 9 canonical effects: `alloc`, `io`, `log`, `net`, `hw`, `ffi`, `concurrent`, `fs`, `proc` (formatted alphabetically by `spur fmt`: `alloc, concurrent, ffi, fs, hw, io, log, net, proc`; empty `effects []` and duplicate effects are rejected).
  - `guarantees <Clause> { "," <Clause> }` may be written on one line, split across lines after commas, or repeated across multiple `guarantees` lines, freely interleaved with `requires`, `ensures`, and `decreases`. The 6 valid clauses are `alloc = 0`, `rc = 0`, `locks = 0`, `no_recursion`, `static_scratch <= <non-negative Int>` (up to `4611686018427387903`), and `deterministic`.
- **Contract & specification clauses:**
  - `requires <BoolExpr>` — precondition checked at entry (or proved at call sites); also valid on `Fn`/`FnOnce` types.
  - `ensures <BoolExpr>` — postcondition over `result` (return value) and `old(expr)` (entry value of `edit` parameters); also valid on `Fn`/`FnOnce` types.
  - `invariant <BoolExpr>` — loop invariant (on `while` and `for`, lowered to `ProofMir`/`FIR`) or record invariant (inside `record ... end`, checked at construction, function entry, `edit`-parameter exit, and function return).
  - `decreases <IntExpr>` — non-negative strictly decreasing termination measure (supported on both `while` loops and `function` declarations, lowered to `ProofMir`/`FIR`).
  - `ghost` — specification-only functions, choices, and record fields erased before code generation.
  - Quantifiers (spec/contract/proof context): `forall i in lo..hi => pred`, `exists i in lo..hi => pred` (lowered through `ProofMir`/`FIR` into Tier 0, SMT-LIB, Lean 4, and Quint).
