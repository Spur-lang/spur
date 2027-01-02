# Chapter 03 — Types & Data Modeling

Spur's type system is built to catch real-world bugs before your program ever ships: silent integer overflow, floating-point money drift, mixing incompatible units, invalid flag bits, and broken struct invariants. Everything is a plain value by default—with exact hardware layout control whenever you talk to C or a GPU.

---

## 1. Why This Exists in Spur's Paradigm

Spur is not C, Rust, Go, or TypeScript. Instead of asking you to pick between "fast and fragile" or "safe and verbose", Spur builds six everyday guarantees straight into its core types:

- **Overflow-trapping math and checked casts by default.** Adding two integers in Spur never silently wraps around into a negative number, and narrowing a `2000` into a `UInt8` never silently truncates it. When you *want* wraparound math (hashes, ring buffers, checksums), you say `wrappingAdd`, `wrappingSub`, or `wrappingMul` explicitly.
- **Exact base-10 `Decimal` for money and measurements.** Binary floats (`0.1 + 0.2`) introduce rounding noise that breaks financial ledgers. Spur ships a first-class exact `Decimal` type where `+`, `-`, `*`, and comparisons are exact, and `/` or `%` are rejected unless you choose an explicit rounding strategy.
- **Zero-cost `unit` wrappers—labels on numbers so you can't mix apples and oranges.** Wrapping an integer in `unit Cents: Int` or `unit Meters: Int` stops you from accidentally adding cents to meters or passing a timeout in seconds where milliseconds were expected, while compiling down to the exact same machine register as the raw number.
- **Built-in safety rules on types (`type ... where` and record `invariant`s).** A refined type like `type Port = Int where self >= 1 and self <= 65535` is a number carrying its own safety rule; a record `invariant` guarantees fields stay in sync at every boundary. Constants are checked at compile time, and the prover can discharge runtime checks automatically.
- **Compact, readable bitmasks (`flags`) and zero-cost `const` values.** `flags` gives you a compact row of named on/off switches packed into a single unsigned integer (`UInt8`..`UInt64`)—with automatic protection against unknown bits. `const` computes named values once at compile time and bakes them straight into the binary at zero runtime cost.
- **Hardware-exact memory layouts when you need them, automatic efficiency when you don't.** Plain records are value types with no inheritance or hidden vtables. When talking to a C library or a GPU shader, `c_layout`, `gpu_layout`, and `align(N)` lock down the exact byte order and alignment.

> [!TIP]
> **Want the full math story?** See [**Spur: The Math-Native Systems Paradigm**](./MATH_POWERHOUSE.md) for verified receipts of Spur's math & prover stack today plus the 21-superpower roadmap (Level 3 Units of Measure, shape-checked tensors, coordinate spaces, conserved financial math, built-in `grad`, and proof-unlocked optimizations).

---

## 2. Simple Mental Model

Keep these six everyday analogies in mind and every type in Spur falls right into place:

1. **Numbers (`Int`, `Float`, exact widths, `Decimal`):** Use `Int` (signed 64-bit) and `Float` (64-bit IEEE-754) for everyday math. Reach for `Int8..128`, `UInt8..128`, or `Float32` when a wire format, hardware register, or tight array needs an exact bit width. Reach for `Decimal` whenever exact base-10 arithmetic matters (prices, balances, tax rates).
2. **`const` = baked into the binary at compile time.** Think of a `const` like a printed label instead of a live calculation—the compiler computes it once while building, so reading it costs nothing at runtime.
3. **`unit` = a sticky label on a number.** `100 Cents` and `100 Meters` are both stored as `100`, but the compiler refuses to mix them or cast one straight into the other unless you unwrap explicitly with `as`.
4. **`type ... where` = a number with a built-in safety rule.** A `Port` is still an `Int` underneath, except the compiler checks `self >= 1 and self <= 65535` whenever a value enters the type.
5. **`record`, `choice`, and `flags` = your three ways to shape data.**
   - **`record`** = a bundle of *all* fields together (AND: a `Point` has an `x` *and* a `y`), with optional `private` fields, `invariant` rules, and `c_layout`/`gpu_layout`/`align(N)` memory layout controls.
   - **`choice`** = *one* of several named shapes (OR: a `Shape` is a `Dot` *or* a `Circle` *or* a `Rectangle`), checked exhaustively by `match`.
   - **`flags`** = a compact row of named on/off switches packed into one unsigned integer (ANY combination: `canRead | canWrite`, none at all `empty`, or every switch on `all`).
6. **Layout modifiers = exact byte envelopes for foreign worlds.** Ordinary records are pure Spur values; add `c_layout` when handing bytes to C, `gpu_layout` when handing buffers to a GPU shader, and `align(N)` when hardware or cache lines demand a specific byte boundary.

---

## 3. How to Use It

### Scalars, Checked Math, Wrapping Math, and `as` Casts

Everyday integer math uses `Int` (`Int64`), and everyday floating-point math uses `Float` (`Float64`). Arithmetic checks for overflow and traps instead of silently wrapping; conversions between numeric types are always explicit with `as` (and trap on out-of-range values):

```spur
function numericBasics(raw: Int) returns Int
do
  let count: UInt8 = 250
  let wrapped: UInt8 = wrappingAdd(count, 10)
  let ratio: Float = 3.75
  let whole = ratio as Int
  let narrowed = (raw as UInt8) as Int
  return (wrapped as Int) + whole + narrowed
end
```

### Exact Base-10 `Decimal`

`Decimal` is a **stack-inline 128-bit value** (zero heap allocation, zero reference counting, genuinely `effects none`, and satisfies `guarantees alloc = 0, rc = 0, deterministic`). Create exact decimal values with `decimalFromScaled(mantissa, scale)`, `decimalFromInt(n)`, or a decimal literal in a `Decimal` context. Use `+`, `-`, `*`, unary `-`, and comparisons (`==`, `!=`, `<`, `<=`, `>`, `>=`):

```spur
function orderTotal() returns Decimal
  guarantees alloc = 0, rc = 0, deterministic
do
  let unitPrice = decimalFromScaled(1999, 2)
  let quantity = decimalFromInt(3)
  let shipping: Decimal = 4.50
  return unitPrice * quantity + shipping
end
```

Division (`/`) and remainder (`%`) are intentionally disallowed on `Decimal` so rounding behavior is never hidden.

### Compile-Time Constants (`const`)

Declare top-level compile-time constants with `const`. Types may be written explicitly or inferred. Constants can reference earlier constants and fold integer/unsigned arithmetic, bitwise ops, `min`/`max`/`wrapping*`/`rotate*`, `Float32`/`Float64` arithmetic/comparisons/casts (rejecting division by zero and non-finite overflow at compile time), exact `Decimal`, `unit` arithmetic/scaling, boolean logic, string concatenation (`+`), and `if`/`else` expressions at compile time:

```spur
const MAX_RETRIES: Int = 2 + 3
const BACKOFF_CAP = MAX_RETRIES * 10
const STRICT_MODE = true and not false
const SERVICE_TAG = "billing" + "-v1"
const PI: Float = 3.14159
const TAU: Float = PI * 2.0
const TAX_RATE: Decimal = 0.0825
const DEFAULT_LIMIT: Int = if STRICT_MODE
  64
else
  128
end
```

### Nominal Units (`unit`)

Declare a zero-cost unit over any numeric base type (`Int`, `Int8..128`, `UInt8..128`, `Float`, `Float32`, `Float64`, `Decimal`). Attach a unit with a same-line postfix (`100 Cents`) and unwrap or re-wrap explicitly via `as`:

```spur
unit Cents: Int
unit Meters: Int

function addPrices(subtotal: Cents, tax: Cents) returns Int
do
  let total = subtotal + tax
  let discount = 50 Cents
  return (total - discount) as Int
end
```

### Refined Integer Types (`type ... where`)

Attach a `where` rule referencing `self` to an integer base type. Constant values are validated at compile time; dynamic values entering the type via `as` (or at function/field boundaries) are checked automatically:

```spur
type Port = Int where self >= 1 and self <= 65535

function bindPort(port: Port) returns Int
do
  return port as Int
end

function connect(rawPort: Int) returns Int
do
  let defaultPort: Port = 80
  let customPort = rawPort as Port
  return bindPort(defaultPort) + bindPort(customPort)
end
```

### Records: Fields, Construction Styles, `private` Fields, `invariant`, and Layouts

A `record` groups named fields. You can construct records **positionally**, by **named fields**, or with **field punning** (`field:` reuses a local with the same name; note that `spur fmt` expands shorthand punning to explicit `field: field` form). Use `private` on fields to keep internal state encapsulated inside the record's namespace, and `invariant` clauses (after the fields) to state rules that must always hold:

```spur
namespace banking
  record Account
    private balance: Int
    limit: Int
    invariant balance >= 0
    invariant balance <= limit
  end

  function openAccount(limit: Int) returns Account
  do
    let balance = 0
    return Account(balance:, limit:)
  end
end
```

For C FFI or hardware-aligned buffers, place layout modifiers before `record`. Plain `record`s pack fields by descending alignment by default (preserving source order for ties, without unaligned byte-packing; the redundant `compact` modifier has been removed), while `c_layout` and `gpu_layout` preserve exact source field order:

```spur
c_layout align(8) record PacketHeader
  version: UInt8
  kind: UInt8
  payloadLength: UInt32
  sequence: UInt64
end

function buildHeaders() returns UInt64
do
  let positional = PacketHeader(1, 2, 64, 9_000)
  let named = PacketHeader(version: 1, kind: 2, payloadLength: 64, sequence: 9_000)
  return positional.sequence + named.sequence
end
```

### Record Destructuring (Including `var` Destructuring)

Unpack record fields directly with positional, named, punned, or nested record patterns. Prefix individual bindings with `var`—or write whole-pattern `var Record(...) = ...` (which `spur fmt` canonicalizes to per-binding `let Record(var ...) = ...`)—when you need mutable locals (for example, unpacking mutable channel endpoints from `ChannelPair` with `take`):

```spur
record Point
  x: Int
  y: Int
end

function shiftPoint(point: Point) returns Int
do
  let Point(var left, right) = point
  let Point(var x:, y) = point
  var Point(dx, dy) = point
  left = left + 1
  x = x + y
  dx = dx + dy
  return left + right + x + dx
end
```

Wildcards cannot be marked `var` (`var _` is rejected), and `var` pattern bindings are restricted to `let`/`var` record destructuring (not `match` or `if let`). All MVS, linearity (`must` requires `take`), `Secret<T>`, and borrow rules apply uniformly.

### Tagged Choices (`choice`)

A `choice` defines a closed set of variants—either plain tags (`Dot`) or variants carrying named fields (`Circle(radius: Int)`). Construct variants positionally or with named fields, and qualify with `Choice::Variant` whenever clarity helps:

```spur
choice Shape
  Dot
  Circle(radius: Int)
  Rectangle(width: Int, height: Int)
end

function areaApprox(shape: Shape) returns Int
do
  return match shape
    case Dot
      0
    case Circle(radius)
      3 * radius * radius
    case Rectangle(width, height)
      width * height
  end
end
```

Built-in choices `Option<item>` (`Some(value)` / `None`) and `Result<value, error>` (`Ok(value)` / `Err(error)`) follow the exact same rules.

### Type-Safe Bitmasks (`flags`)

Declare a `flags` type with an optional unsigned backing type (`UInt8`, `UInt16`, `UInt32`, or `UInt64`; defaults to `UInt32` when omitted). Members can combine earlier members with `|`, `&`, `^`, `<<`, and `>>`. Every `flags` type automatically provides `empty` (`0`) and `all` (the OR of all declared bits).

Reference members with `Flags::member`, combine them with `|`, `&`, `^`, flip known bits with `~` (automatically masked to `all`), test membership with `flagsContains`, and convert to/from raw integers with `flagsRaw`, `flagsFromRaw<T>` (returns `Option<T>`, rejecting unknown bits), or `flagsFromRawTruncate<T>`:

```spur
flags Perms: UInt8
  canRead = 1 << 0
  canWrite = 1 << 1
  canExec = 1 << 2
  readWrite = canRead | canWrite
end

function inspectPerms() returns Bool
do
  let active = Perms::canRead | Perms::canWrite
  let missing = ~active
  let raw: UInt8 = flagsRaw(active)
  let checked = flagsFromRaw<Perms>(raw)
  return flagsContains(active, Perms::canRead) and missing == Perms::canExec and isSome(checked)
end
```

### Unicode `Char` Helpers

Spur strings are UTF-8 (`String`). When you need an individual validated Unicode scalar value, use the opaque `Char` type through its two conversion builtins (`charFromCodePoint` rejects surrogate and out-of-range values by returning `None`):

```spur
function asciiLetterCode() returns UInt32
do
  return match charFromCodePoint(65)
    case Some(letter)
      charToCodePoint(letter)
    case None
      0
  end
end
```

*(Complete runnable example exercising every construct above: [`examples/03_types/good_types.spur`](./examples/03_types/good_types.spur).)*

---

### Won't Compile (By Design)

**1. Mixing different `unit` types** — type error (see [`bad_unit_mix.spur`](./examples/03_types/bad_unit_mix.spur)):

```spur
unit Cents: Int
unit Meters: Int

-- Won't compile: `Cents` and `Meters` are distinct units and cannot be added.
function broken() returns Cents
do
  return 100 Cents + 5 Meters
end
```

Casting one unit straight into another (`100 Cents as Meters`) is also rejected; you must unwrap to the base type explicitly (`(100 Cents as Int) as Meters`).

**2. A constant violating a refined `type ... where` rule** — compile-time refinement error (see [`bad_refined_const.spur`](./examples/03_types/bad_refined_const.spur)):

```spur
type Port = Int where self >= 1 and self <= 65535

-- Won't compile: `0` violates `self >= 1 and self <= 65535`.
const BAD_PORT: Port = 0
```

**3. Exact `Decimal` division without explicit rounding** — type error:

```spur
-- Won't compile: `/` and `%` are rejected on `Decimal` so rounding is never hidden.
function splitEvenly(total: Decimal) returns Decimal
do
  return total / decimalFromInt(3)
end
```

**4. Direct construction of `Char` or ordering `flags` with `<`** — type error:

```spur
-- Won't compile: `Char` cannot be constructed directly; use `charFromCodePoint`.
function brokenChar() returns Char
do
  return Char()
end
```

`flags` values support equality (`==`, `!=`) and bitwise logic (`|`, `&`, `^`, `~`), never `<` or `>`, because bitsets have no total numeric order.

---

## 4. Good to Know & Edge Cases

- **Default record field layout & `unit` scaling:** Normal `record`s pack fields by descending alignment by default (minimizing padding without unaligned byte-packing; the redundant `compact` modifier has been removed). Use `c_layout` or `gpu_layout` whenever exact source field order is required; `align(N)` stays supported on all records. For `unit` values, `+`/`-` apply to matching units and scalar scaling (`5 Meters * 3`, `3 * 5 Meters`, `15 Meters / 3`) uses the unit's plain base numeric type, while unsound `unit * / % unit` remains rejected at compile time.
- **Plain `type` aliases & refined integer types:** `type Name = AnyType` declares a transparent type alias for any well-formed type, while `type Name = IntBase where <BoolExpr>` declares a checked refined integer type.

- **Tight `flags` syntax & no mixed constructor calls:** `flags Name` never takes `do`, members must use `Flags::member` (`Flags.member` is rejected), bitwise complement uses `~` (`flagsNot` is removed), and record/choice constructors must be either all-positional (`Point(1, 2)`) or all-named/punned (`Point(x: 1, y: 2)`)—mixed calls like `Point(1, y: 2)` are rejected. In `record` `invariant`s, both `self.field` and bare `field` work.

- **`Float16` is a GPU-only opaque layout type, not a CPU scalar primitive.** You can place `Float16` fields inside `gpu_layout` records and GPU buffers (2-byte aligned), but there is no CPU `Float16` arithmetic or literal syntax. Use `Float32` or `Float` (`Float64`) for CPU floating-point math.
- **Zero-cost, non-implicit numeric conversions.** Spur never silently widens or narrows numbers (`Int32` does not auto-convert to `Int`). Use explicit `as` casts; out-of-range integer conversions and `NaN`/`+-Inf` float-to-integer casts trap with `Cast` (`3`). Note that 128-bit integers (`Int128`, `UInt128`) only cast to/from other integer types (not floats or `Decimal`).
- **`flags` member names cannot be reserved keywords or `empty`/`all`.** Because `read` is a reserved parameter-mode keyword in Spur, name permission flags things like `canRead` / `readable` rather than `read`.
- **Recursive records/choices need indirection.** A `record` or `choice` cannot directly contain itself by value (infinite size); wrap the recursive child in `Own<T>` or a container such as `List<T>`.
- **Private fields seal construction outside the namespace.** A record containing any `private` field can only be constructed or have that private field accessed inside its declaring namespace (and child namespaces within the same package), or its declaring file if top-level.
- **Borrowed views cannot live in records.** Non-escaping views (`Slice<T>`, `StrSlice`) cannot be stored in `record` or `choice` fields; store owned values (`List<T>`, `Array<T, N>`, `String`) instead.
- **`ghost` fields and choices.** Prefixing a record field or `choice` declaration with `ghost` makes it available only to contracts, proofs, and `ghost` functions, and erases it completely before code generation (covered in Chapter 08).
- **Generic type parameters are always lowercase.** Write `record Pair<left, right>` or `choice Maybe<item>`, never `<T>` or `<A, B>`. Uppercase names always refer to nominal types.

---

## 5. Quick-Reference Capability Table

### Primitive & Built-in Value Types

| Category | Types | Representation & Key Rules |
|---|---|---|
| Signed integers | `Int` (`= Int64`), `Int8`, `Int16`, `Int32`, `Int64`, `Int128` | Two's complement; `+ - *` and unary `-MIN` trap `Overflow`; `/ 0`, `% 0` trap `DivZero`; use `wrappingAdd`/`wrappingSub`/`wrappingMul` for wraparound |
| Unsigned integers | `UInt8`, `UInt16`, `UInt32`, `UInt64`, `UInt128` | Unsigned binary; overflow traps `Overflow`; unary `-` rejected at compile time |
| Floating point | `Float` (`= Float64`), `Float32`, `Float64` | IEEE-754 binary32/64; `%` rejected on floats; bit-casts via `float32ToBits`/`float32FromBits`/`float64ToBits`/`float64FromBits` |
| Exact decimal | `Decimal` | Stack-inline 128-bit exact base-10 `Decimal128` (`alloc = 0, rc = 0, deterministic`); supports `+`, `-`, `*`, unary `-`, comparisons, `const` folding, and `decimal*` builtins; `/` and `%` disallowed |
| Booleans & Unit | `Bool`, `Unit` | `true` / `false`; `Unit` is the zero-size empty value |
| Text & bytes | `String`, `Bytes`, `StrSlice`, `Char` | Immutable UTF-8 `String`, CoW `Bytes`, borrowed `StrSlice`, opaque Unicode scalar `Char` (`charFromCodePoint` / `charToCodePoint`) |
| Fixed & dynamic collections | `Array<T, N>`, `List<T>`, `Map<K, V>`, `Set<T>`, `Queue<T>`, `Slice<T>` | Value semantics (O(1) CoW snapshots on heap collections); `Array<T, N>` requires `N > 0` |
| Built-in choices | `Option<T>`, `Result<T, E>` | `Some(v)` / `None` and `Ok(v)` / `Err(e)`; `Result` values must always be handled |
| GPU-only half float | `Float16` | Opaque 2-byte aligned GPU layout record (not a CPU scalar primitive) |

### User-Defined Data Modeling Constructs

| Construct | Canonical Syntax | Key Rules |
|---|---|---|
| Compile-time constant | `[private] const NAME [: Type] = expr` | Zero runtime cost; folds int/uint/float/`Decimal`/`unit`/bool/string/`if` expressions at compile time |
| Nominal unit | `[private] unit Name: NumericBase` | Zero-cost wrapper; suffix `100 Name` on same line; `+`/`-` on matching units, scalar `*`/`/` by base type; explicit `as` to unwrap/wrap |
| Type alias / refined integer | `[private] type Name = AnyType` or `IntBase where <BoolExpr>` | Plain aliases work for any type; `where` binds `self` on integer bases with compile-time constant checks and runtime boundary/cast checks (`Contract` trap) |
| Record | `[private] [must] [c_layout \| gpu_layout] [align(N)] record Name[<t>] ... end` | Fields (`[private] [ghost] f: T`), trailing `invariant <BoolExpr>` clauses; positional, named, or punned construction |
| Choice | `[private] [must] [ghost] choice Name[<t>] ... end` | Unit and payload variants; `must choice` required for linear payloads; exhaustive `match`; positional or named construction |
| Bitmask flags | `[private] flags Name [: UInt8..64] ... end` | Defaults to `UInt32`; auto `empty` & `all`; `Flags::member`; `\| & ^ ~ == !=`; `flagsContains`, `flagsRaw`, `flagsFromRaw<T>`, `flagsFromRawTruncate<T>` |

### Record Layout Modifiers

| Modifier | Purpose | Notes |
|---|---|---|
| *(default)* | Pure Spur value record | Packs fields by descending alignment (preserving ties in source order) |
| `c_layout` | C ABI field order & alignment | Preserves exact source field order; mutually exclusive with `gpu_layout`; pairable with `align(N)` |
| `gpu_layout` | Portable `std140`/`std430`/Metal GPU buffer ABI | Rejects non-GPU-safe fields and cross-ABI offset mismatches; pairable with `align(N)` |
| `align(N)` | Minimum alignment in bytes | Power of two in `1..4096`; must be `>=` natural alignment of all fields |

### Runnable Fixtures

- Working example: [`examples/03_types/good_types.spur`](./examples/03_types/good_types.spur)
- Rejected unit mixing: [`examples/03_types/bad_unit_mix.spur`](./examples/03_types/bad_unit_mix.spur)
- Rejected refined constant: [`examples/03_types/bad_refined_const.spur`](./examples/03_types/bad_refined_const.spur)
