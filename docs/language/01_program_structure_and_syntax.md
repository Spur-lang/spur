# Chapter 01 — Program Structure & Basic Syntax

Spur's syntax is intentionally small, flat, and unmistakable. You should be able to read a `.spur` file top-to-bottom without hunting for hidden imports, fighting nested punctuation, or guessing what a symbol means.

---

## 1. Why This Exists in Spur's Paradigm

Spur is not a dialect of Rust, Go, C, or Python. Its program structure and lexical rules are designed around four priorities that serve both humans and automated provers:

- **One flat visual rhythm, zero punctuation noise.** Spur uses `do ... end` blocks and newline-separated statements instead of `{ ... }` braces, `;` terminators, or indentation-sensitive whitespace. Code stays readable across long diffs, and there is no ambiguity about where a block ends.
- **Logical, package-sealed namespaces (not file-tree coupling).** In Spur, namespaces are logical groups—not a rigid 1:1 mirror of folders and files. One file can declare one namespace, several namespaces, or nested namespaces. Better yet, `private` visibility is **package-sealed**: an external package cannot reopen your namespace to touch your private helpers or private fields. When a codebase needs stricter multi-layer rules, non-transitive architectural zones live in `package.spur` (see [`docs/ZONES.md`](../ZONES.md)) without adding a single keyword to the language.
- **A scanner small enough to prove.** Plain strings and interpolated strings stay single-line with five exact escape sequences. Keeping the lexical surface minimal is what allows Spur's core scanner rules in [`kernels/scan.spur`](../../kernels/scan.spur) to carry machine-checked bounds proofs instead of a tangle of edge cases.
- **Consistency over everything.** One comment syntax (`--`), one block closer (`end`), plain words for boolean logic (`and`, `or`, `not`), and immediate compiler hints whenever someone reaches for C/Rust/JS punctuation out of habit.

---

## 2. Simple Mental Model

Keep four rules in mind and you already know how every `.spur` file fits together:

1. **A file is a flat sequence of top-level items.** A `.spur` file contains `use` directives, `namespace ... end` blocks, and declarations (`function`, `record`, `choice`, `unit`, `type`, `const`, `test`, `law`, and friends).
2. **Namespaces group names logically; public is the default.** Declarations inside a `namespace` belong to that logical path. Everything is public unless marked `private`. Inside a namespace, `private` items are visible only to that namespace and its child sub-namespaces within the same package. Top-level `private` items (outside any namespace) are visible only in that file.
3. **`use` is pure lexical shorthand.** Writing `use pricing::core` brings public names from `pricing::core` into the current block so you do not have to repeat the prefix. Writing `use pricing::core as rates` creates a short alias (`rates::Name`). Neither executes code, loads files dynamically, or re-exports anything.
4. **One statement per line, closed by `end`.** Line breaks end statements and `--` comments. Every normal `function` and `test` body opens with `do` on its own line and closes with `end` on its own line.

---

## 3. How to Use It

### Namespaces, `private`, and `use`

Put related code inside a `namespace` block, mark internal helpers `private`, and pull public names into another namespace with `use` or `use ... as`:

```spur
namespace pricing::core
  private function applyDiscount(amount: Int, percent: Int) returns Int
  do
    return amount - amount * percent / 100
  end

  function finalTotal(subtotal: Int, discountPercent: Int) returns Int
  do
    return applyDiscount(subtotal, discountPercent)
  end
end

namespace app::checkout
  use pricing::core
  use pricing::core as rates

  function quote() returns Int
  do
    let direct = finalTotal(1_000, 10)
    let aliased = rates::finalTotal(1_000, 10)
    let qualified = pricing::core::finalTotal(1_000, 10)
    return direct + aliased + qualified
  end
end
```

### Nested Namespaces

Namespaces can nest directly inside one another when you want a tight sub-group in the same file:

```spur
namespace store
  namespace math
    function doubleValue(amount: Int) returns Int
    do
      return amount * 2
    end
  end

  function sample() returns Int
  do
    return store::math::doubleValue(21)
  end
end
```

### Comments, Blocks, and Multi-Line Expressions

Comments always start with `--` and run to the end of the line. Binary expressions can wrap across lines; wrap in `(...)` when breaking before `-` or `implies` so the next line is not mistaken for a unary minus or a new statement:

```spur
-- Pure helpers need no `effects` clause (`effects none` is the default).
function adjustedScore(base: Int, penalty: Int) returns Int
do
  let gross = base
    + 100
  let net = (gross
    - penalty)
  return net
end
```

### Literals and String Interpolation

Spur supports decimal, hex (`0x`), and binary (`0b`) integers (with `_` digit separators), floating-point numbers, booleans (`true`/`false`), single-line strings, and `$"..."` interpolated strings.

In `$"..."`, double a brace (`{{` or `}}`) to produce a literal `{` or `}`. Because interpolating values builds a new `String` on the heap, the enclosing function declares `effects [alloc]`:

```spur
function formatReceipt(amount: Int, paid: Bool) returns String effects [alloc]
do
  let mask = 0xFF_00
  let bits = 0b1010_0101
  let rate = 2.5e-3
  let tag = "line1\nline2\t\"ok\"\\"
  return $"amount={amount + 1_000} paid={paid} mask={mask} bits={bits} rate={rate} tag={tag} {{USD}}"
end
```

*(Complete runnable example: [`examples/01_program_structure/good_structure.spur`](./examples/01_program_structure/good_structure.spur).)*

---

### Won't Compile (By Design)

Spur rejects common foreign-language habits at lex or parse time with direct hints, rather than silently accepting two ways to write the same construct.

**1. Curly braces `{}` and statement semicolons `;`** — hard lex errors (see [`bad_braces.spur`](./examples/01_program_structure/bad_braces.spur) and [`bad_semicolon.spur`](./examples/01_program_structure/bad_semicolon.spur)):

```spur
-- Won't compile: `{` and `}` are forbidden; use `do ... end`.
function broken() returns Int {
  return 1
}
```

```spur
-- Won't compile: `;` is forbidden outside fixed-array repeats `[0; 4]`.
function broken() returns Int
do
  let total = 1;
  return total
end
```

**2. Foreign comments and operators** — lex and parse errors:

```spur
-- Won't compile: no `//`, `/* */`, `#`, `->`, `&&`, `||`, `!`, `===`, or `!==`.
// wrong comment
function check(ready: Bool, blocked: Bool) -> Bool
do
  return ready && !blocked
end
```

Use `--` for comments (`//` and `/* */` fail at parse time; `#` fails at lex time), `returns` instead of `->`, and `and` / `or` / `not` instead of `&&` / `||` / `!`.

**3. Visibility modifiers on `use` or `namespace`** — parse error:

```spur
-- Won't compile: `use` is lexical shorthand and `namespace` is grouping.
private use pricing::core
```

**4. Calling a `private` helper outside its namespace subtree** — resolution error:

```spur
namespace vault::internal
  private function secretStep() returns Int
  do
    return 42
  end
end

namespace outside::caller
  use vault::internal as secretVault

  -- Won't compile: `secretStep` is private to `vault::internal` (and its children).
  function leak() returns Int
  do
    return secretVault::secretStep()
  end
end
```

---

## 4. Good to Know & Edge Cases

> [!NOTE]
> **Canonical `::` path separator (`namespace a::b`, `use a::b`):** `namespace a::b` is canonical and emitted by `spur fmt`, and `use` paths strictly require `::` (`.` inside `use` is rejected). Legacy dotted `namespace a.b` declarations remain temporarily dual-accepted during the `seed-v2` / ecosystem transition; always write `namespace a::b` in new code.

- **Public is the default (`public` is rejected).** Never write a `public` modifier on declarations—it is rejected at parse time. Omit any modifier for public items and write `private` only when hiding an implementation detail. (`test` and `law` declarations never take `private`.)
- **Canonical block layout (`do` required).** Put `do` on its own line, one statement per line inside the block, and `end` on its own line. Normal `function` and `test` bodies strictly require `do ... end`. The only functions that omit `do` are multi-target dispatch functions with `default` / `target(...)` sections (covered in Chapter 10).
- **Identifier casing rules.** Type declarations (`record`, `choice`, `unit`, `type`) start with an uppercase ASCII letter (`A`–`Z`). Values, functions, record fields, and generic type parameters start lowercase (`a`–`z`). A leading `_` is reserved for unused value/parameter names—never type names.
- **No grouped `use` lists.** Spur does not have `use a::b::(Foo, Bar)`. Use `use a::b` to open a namespace's public names, or `use a::b as short` to qualify them cleanly with `short::Foo`.
- **Single-line strings & five escapes.** Both `"..."` and `$"..."` must close on the same line and recognize exactly `\n`, `\t`, `\r`, `\"`, and `\\` (plus `{{` / `}}` in `$"..."`). Any other escape or an unclosed line break is a lex error.
- **Interpolated string types & allocation.** `$"..."` directly formats `String`, `Bool`, all `Int*`/`UInt*` integers, `Float32`, and `Float64`. Any `$"..."` containing an interpolation expression requires `effects [alloc]`.
- **Number literal details.** Integer literals parse up to `UInt128` (and unary `-` folds into the literal so `Int64`/`Int128` minimums work without overflow). Use a single `_` between digits for readability (e.g., `1_000_000`, `0xFF_00`, `0b1010_0101`).
- **UTF-8 & line breaks.** Source files are UTF-8; a single leading UTF-8 BOM (`U+FEFF`) is stripped automatically. Standard line breaks (`\n`, `\r\n`, `\r`, and Unicode line separators) all terminate `--` comments and statements uniformly.
- **Small reserved set, contextual domain words.** Spur reserves only core structural keywords so everyday words like `type`, `target`, `default`, `scope`, `proof`, and `law` remain usable as ordinary identifiers outside their grammar slots. (`mut` is currently reserved solely to catch `let mut` and suggest `var`.)

---

## 5. Quick-Reference Capability Table

### Program Structure & Lexical Rules

| Construct | Canonical Syntax | Rule / Constraint |
|---|---|---|
| Namespace block | `namespace a::b` ... `end` | Logical grouping (`::` canonical & emitted by `spur fmt`; dotted `a.b` temporarily dual-accepted); may nest; cannot be marked `private` |
| Open namespace | `use a::b` | Lexical shorthand for public names in `a::b`; strictly `::` only (`.` rejected); cannot be `private` |
| Namespace alias | `use a::b as short` | Qualify items as `short::Name`; cannot alias a single segment to itself |
| Visibility | *(omitted)* or `private` | Public by default; `private` is package-sealed to the namespace subtree (file-local at top level) |
| Line comment | `-- text` | Runs to next line break; no `//`, `/* */`, or `#` |
| Block structure | `do` / `<stmts>` / `end` | Required on normal `function` and `test` bodies; one statement per line |
| Integer literals | `42`, `1_000`, `0xFF_00`, `0b1010_0101` | Up to `UInt128`; unary `-` folds into negative literals |
| Float literals | `3.14`, `0.5`, `1e10`, `2.5e-3` | Finite IEEE-754 `Float` range checked at lex time |
| Plain string | `"hello\n"` | Single-line only; escapes: `\n`, `\t`, `\r`, `\"`, `\\` |
| Interpolated string | `$"val={x} {{ok}}"` | Single-line; `{{`/`}}` escape braces; requires `effects [alloc]` when interpolating |
| Booleans | `true`, `false` | Logical operators are `and`, `or`, `not` (never `&&`, `\|\|`, `!`) |
| Fixed-array repeat | `[0; 4]` | The **only** place `;` is valid in Spur |

### Reserved Keywords (35)

| Group | Keywords |
|---|---|
| Declarations | `unit`, `record`, `must`, `choice`, `function`, `returns`, `extern` |
| Effects & Contracts | `effects`, `none`, `requires`, `ensures`, `old` |
| Control & Bindings | `do`, `end`, `let`, `mut` *(hint-only for `let mut` → `var`)*, `if`, `else`, `match`, `case`, `while`, `for`, `break`, `continue`, `return`, `try` |
| Modes & Operators | `read`, `edit`, `take`, `true`, `false`, `and`, `or`, `not`, `as` |

### Rejected Foreign Punctuation & Comments

| Foreign Token | Stage | Spur Equivalent |
|---|---|---|
| `{` `}` | Hard lex error | `do ... end` (or `{{` / `}}` inside `$"..."`) |
| `;` | Hard lex error | Line break (except `[value; count]`) |
| `#` | Hard lex error | `--` line comment |
| `//` / `/* */` | Parse error | `--` line comment |
| `->` | Hard lex error | `returns Type` (functions) / `case Pattern` (`match`) |
| `&&` / `\|\|` / `!` | Hard lex error | `and` / `or` / `not` |
| `===` / `!==` | Hard lex error | `==` / `!=` |
| unary `&` | Hard lex error | `read` / `edit` / `take` parameter modes |

### Runnable Fixtures

- Working example: [`examples/01_program_structure/good_structure.spur`](./examples/01_program_structure/good_structure.spur)
- Rejected braces: [`examples/01_program_structure/bad_braces.spur`](./examples/01_program_structure/bad_braces.spur)
- Rejected semicolon: [`examples/01_program_structure/bad_semicolon.spur`](./examples/01_program_structure/bad_semicolon.spur)
