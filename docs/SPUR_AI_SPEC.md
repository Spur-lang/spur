# SPUR AI Reference Specification (`SPUR_AI_SPEC.md`)

Single-shot syntax, type, pitfall, and verification reference grounded 100% in Stage 1 `spur` (`frontend/flat/`, `frontend/flat_check/`, `diag/json.spur`). For narrative chapters, runnable `examples/`, and companion blueprints (`MATH_POWERHOUSE.md`, `CERTIFICATION_VISION.md`), see [`language/README.md`](./language/README.md). For full formal specs, see [`spec/GRAMMAR.md`](./spec/GRAMMAR.md), [`spec/SEMANTICS.md`](./spec/SEMANTICS.md), [`spec/PROVER_GUIDE.md`](./spec/PROVER_GUIDE.md), and [`spec/MIR_ABI.md`](./spec/MIR_ABI.md). For stdlib signatures, grep [`SPUR_STDLIB_INDEX.md`](./SPUR_STDLIB_INDEX.md).

---

## 1. Lexical Rules & Keywords

- **Comments:** `--` to end of line only. **No `//`, no `/* */`, no `#`.**
- **Blocks & Terminators:** `do ... end` blocks and newline statement terminators. **Hard lex errors:** `{`, `}`, `;` (except fixed-array repeat `[val; N]`), `->`, `&&`, `||`, `!`, `===`, `!==`, unary `&`.
- **Literals:** `42`, `1_000`, `0xFF`, `0b1010`, `3.14`, `1e-5`, `"text"` (single-line; `\n \t \r \" \\`), `$"val={x}"` (single-line; `{{`/`}}` for literal braces), `true`, `false`, `[a, b]`, `[0; 4]`.
- **35 Reserved Keywords:**
  - Declarations: `unit`, `record`, `must`, `choice`, `function`, `returns`, `extern`
  - Effects & Contracts: `effects`, `none`, `requires`, `ensures`, `old`
  - Control & Bindings: `do`, `end`, `let`, `mut` *(reserved only to reject `let mut`)*, `if`, `else`, `match`, `case`, `while`, `for`, `break`, `continue`, `return`, `try`
  - Modes & Ops: `read`, `edit`, `take`, `true`, `false`, `and`, `or`, `not`, `as`
- **Contextual Keywords:** `namespace`, `use`, `private`, `type`, `where`, `const`, `flags`, `var`, `in`, `defer`, `implies`, `invariant`, `decreases`, `guarantees`, `test`, `law`, `proof`, `auto`, `lean`, `tested`, `default`, `target`, `forall`, `exists`, `unsafe`, `ghost`, `export`, `compact`, `c_layout`, `gpu_layout`, `align`, `global`, `thread_local`, `gpu`, `compute`, `workgroup`, `vertex`, `fragment`, `scope`, `spawn`, `select`, `recv`, `send`, `after`, `cancelled`, `closed`. *(Note: `public` is rejected—public is the default.)*
- **Precedence (high → low):** postfix (`a[i]`, `a.f`, `f(x)`, `x as T`, `10 Cents`) > prefix (`-`, `not`, `~`, `try`) > `* / %` > `+ -` > `<< >>` > `&` > `^` > `|` > `== != < <= > >=` > `and` > `or` > `implies` (right-assoc).

---

## 2. Compact EBNF Grammar

```ebnf
File       ::= { Namespace | Use | Decl }
Namespace  ::= "namespace" Ident { "::" Ident } { Namespace | Use | Decl } "end"   -- `::` canonical (`spur fmt`); dotted `a.b` temporarily dual-accepted
Use        ::= "use" Path [ "as" Ident ]   -- Path uses `::` strictly (`.` in `use` is rejected)
Decl       ::= [ "private" ]
               ( Const | UnitDecl | TypeAlias | Flags | Record | Choice | Function | ExternFn | GlobalVar | Test | Law )   -- public is default (`public` rejected; `test`/`law` never take `private`)

Const      ::= "const" Ident [ ":" Type ] "=" Expr
UnitDecl   ::= "unit" Ident ":" Type                                   -- UpperIdent convention
TypeAlias  ::= "type" UpperIdent "=" IntType [ "where" Expr ]          -- integer base today (no `<t>`); `self` in `where`
Flags      ::= "flags" UpperIdent [ ":" ( "UInt8" | "UInt16" | "UInt32" | "UInt64" ) ]
               { Ident "=" BitmaskExpr } "end"                         -- defaults to `UInt32`; auto `empty` & `all`
TypeParams ::= "<" LowerIdent { "," LowerIdent } ">"                   -- MUST be lowercase!

Record     ::= [ "must" ] [ "compact" | "c_layout" | "gpu_layout" ] [ "align" "(" Int ")" ]
               "record" UpperIdent [ TypeParams ] { [ "private" ] [ "ghost" ] Ident ":" Type | "invariant" Expr } "end"
Choice     ::= [ "must" ] [ "ghost" ] "choice" UpperIdent [ TypeParams ] { UpperIdent [ "(" ParamField { "," ParamField } ")" ] } "end"
ParamField ::= Ident ":" Type

Function   ::= ( [ "export" String ] [ "unsafe" ] | "gpu" Stage | "ghost" ) "function" Ident [ TypeParams ]
               "(" [ Param { "," Param } ] ")" [ "returns" Type ] [ Effects ] { Contract }
               ( "do" { Stmt } "end" | TargetDispatch )                -- omit `<t>` to infer lowercase type params left-to-right
ExternFn   ::= "extern" [ String ] [ "unsafe" ] "function" Ident "(" [ Param { "," Param } ] ")" [ "returns" Type ] [ Effects ]   -- `unsafe` always before `function`; old `unsafe extern` rejected
GlobalVar  ::= ( "global" | "thread_local" ) "var" Ident ":" Type "=" ConstExpr
Stage      ::= "compute" "(" "workgroup" "=" "(" Int "," Int "," Int ")" ")" | "vertex" | "fragment"
Param      ::= [ "read" | "edit" | "take" ] Ident ":" Type [ "=" Expr ]
FnType     ::= ( "Fn" | "FnOnce" ) "(" [ FnParam { "," FnParam } ] ")" [ "returns" Type ] [ Effects ] { "requires" Expr | "ensures" Expr }
FnParam    ::= [ "read" | "edit" | "take" ] [ Ident ":" ] Type
Closure    ::= "function" "(" [ Param { "," Param } ] ")" [ "returns" Type ] [ Effects ] "do" { Stmt } "end"
Call       ::= Callee [ "<" Type { "," Type } ">" ] "(" [ Arg { "," Arg } ] ")"   -- `<` touches callee; `>` touches `(`
Arg        ::= [ "read" | "edit" | "take" ] Expr                       -- positional (may precede named args on function calls)
             | Ident ":" [ "read" | "edit" | "take" ] Expr             -- named (`save(user: edit alice)` only)
             | Ident ":"                                               -- trailing-colon punning (`connect(host:, port:)`)
Effects    ::= "effects" ( "none" | "[" Effect { "," Effect } "]" )
Effect     ::= "alloc" | "io" | "log" | "net" | "hw" | "ffi" | "concurrent" | "fs" | "proc"
Contract   ::= ( "requires" | "ensures" | "decreases" ) Expr | Guarantees
Guarantees ::= "guarantees" Guarantee { "," Guarantee }
Guarantee  ::= "alloc" "=" "0" | "rc" "=" "0" | "locks" "=" "0"
             | "no_recursion" | "static_scratch" "<=" Int | "deterministic"
TargetDispatch ::= "default" { Stmt } { "target" "(" Ident ")" { Stmt } } "end"   -- 15 names: native, darwin, linux, windows, ios, android, wasm, wasi, c, c11, embedded, wgsl, glsl, spirv, msl

Stmt       ::= "let" Ident [ ":" Type ] "=" [ "take" ] Expr
             | "let" RecordPat "=" [ "take" ] Expr
             | "var" Ident [ ":" Type ] "=" [ "take" ] Expr
             | Place "=" Expr | "return" [ Expr ] | "break" | "continue" | "defer" Stmt
             | "unsafe" "do" { Stmt } "end"                            -- statement, expression, or `defer unsafe do ... end`
             | "if" ( "let" Pattern "=" Expr | Expr ) { Stmt } { "else" "if" ... } [ "else" { Stmt } ] "end"
             | "match" Expr { "case" Pattern [ "if" Expr ] { Stmt } } [ "else" { Stmt } ] "end"   -- bare `case _` rejected (use `else`; `_` stays valid in subpatterns)
             | "while" Expr { "invariant" Expr } [ "decreases" Expr ] { Stmt } "end"
             | "for" Ident "in" ( Expr ".." Expr | Expr ) { "invariant" Expr } { Stmt } "end"
             | "scope" Ident "do" { Stmt } "end"
             | "spawn" "(" "edit" Ident { "," "take" Ident } ")" "do" { Stmt } "end"
             | "select" { "case" ( "recv" "(" "edit" Expr ")" [ "=>" Ident ]
                                 | "send" "(" "edit" Expr "," [ "take" ] Expr ")"
                                 | "after" "(" Expr ")" | "cancelled" | "closed" ) { Stmt } } "end"
             | Expr
Pattern    ::= "_" | Ident | Lit | Int ".." Int | Int "..=" Int
             | UpperIdent [ "(" [ Pattern { "," Pattern } ] ")" ] | Pattern "|" Pattern
RecordPat  ::= UpperIdent "(" [ Ident [ ":" ( Ident | RecordPat ) ] { "," ... } ] ")"

Test       ::= "test" String [ Effects ] "do" { Stmt } "end"
Law        ::= "law" Ident "(" [ Param { "," Param } ] ")"
               { "requires" Expr | "let" Ident [ ":" Type ] "=" Expr | "ensures" Expr }
               [ "proof" ( "auto" | "lean" LeanPath | "tested" ) ] "end"  -- at least one `ensures`; `proof` defaults to `auto`
```

---

## 3. Built-in Types & Modes Quick Card

- **Scalars & Bitmasks:** `Int` (`= Int64`, trapping arithmetic), `Int8..128`, `UInt8..128`, `Float` (`= Float64`), `Float32`, `Float64`, `Decimal` (`+`, `-`, `*`, unary `-`, comparisons; `/` and `%` disallowed; `decimalFromScaled`, `decimalFromInt`, `decimalAdd`, `decimalSub`, `decimalMul`, `decimalEquals`, `decimalLessThan`, `decimalMantissa`, `decimalScale`), `Bool`, `String`, `Bytes`, `StrSlice`, `Char` (`charFromCodePoint`, `charToCodePoint`; opaque), `Unit`, `unit` (`+`/`-` on matching units; `unit * / % unit` rejected), and `flags` (`Flags::member` only, no `do`, `empty`/`all`, `| & ^ ~ == !=`, `flagsContains`, `flagsRaw`, `flagsFromRaw<T>`, `flagsFromRawTruncate<T>`). Records and choice variants support all-positional (`Point(1, 2)`) or all-named/punned (`Point(x: 1, y:)`) construction (mixed calls rejected).
- **Containers & Value Semantics (O(1) CoW snapshots, no GC):** `Option<item>` (`Some`/`None`), `Result<value, error>` (`Ok`/`Err`), CoW containers (`List<item>`, `Map<key, value>`, `Set<item>`, `Queue<item>`, `Pool<item>`, `Bytes`), `Id<item>`, `Array<item, N>`, `Slice<item>`, `Own<item>` (`own`/`unbox`; deep-clones on copy with `effects [alloc]`), `Cow<item>` (`cowNew`/`cowRead`/`cowSwap`/`cowRelease`; `cowIsUnique` diagnostic-only), `Secret<item>`, `Memory<item>` (in-place element borrow via `memoryAt(edit mem, i)` only; `edit mem.at(i)` rejected), `EmptySlot<item>`. `mapClone`/`setClone`/`queueClone`/`sharedClone` are removed (`listClone` remains temporarily as an ecosystem compatibility alias; CoW assignment `let copy = xs` / `var copy = xs` is canonical).
- **Functions, Generics & Closures:** Omit `<t>` on a `function` to infer bare lowercase type parameters in order of appearance, or declare `<a, b>` explicitly; instantiate explicitly at call sites with `f<T>(x)`. Function calls support trailing defaults, positional-before-named (`connect("example.com", timeout: 30)`), named (`save(user: edit alice)` only), punned (`connect(host:, port:)`), and direct indexed calls (`callbacks[0](1)`). Closures (`function(...) [returns T] [effects ...] do ... end`) capture outer locals as immutable value snapshots (`Fn`), or become linear one-shot `FnOnce` upon any `take` capture of an outer local (even copyable) or capturing a linear `must` value. `Fn`/`FnOnce` types default to `returns Unit` when omitted and support `requires`/`ensures` behavioral-subtyping contracts (including inside explicit generic call arguments `f<Fn(...) requires ...>(g)`).
- **Effects & Static Guarantees:** Pure by default (`effects none`; empty `effects []` and duplicates rejected); 9 canonical effects (`alloc`, `io`, `log`, `net`, `hw`, `ffi`, `concurrent`, `fs`, `proc`), sorted alphabetically in `spur fmt` (`alloc, concurrent, ffi, fs, hw, io, log, net, proc`). `stdlib::fs` enforces `effects [fs]` and `stdlib::proc` enforces `effects [proc]`. Callers must declare a superset of callee effects; callback effects must be a subset of the `Fn` parameter's declared effects; `package.spur` (both block form and TOML form work in CLI) sandboxes third-party dependency effects (`use pkg::name "^0.1.0" effects [...]`). Functions may also attach post-lowering whole-call-graph `guarantees` clauses (`alloc = 0`, `rc = 0`, `locks = 0`, `no_recursion`, `static_scratch <= N`, `deterministic`), checked fail-closed by `spur check` on lowered MIR (with JSONL output under `--json`; scalar `Secret<T>` passes `alloc = 0, rc = 0`).
- **`Secret<T>` Information-Flow Security:** `secret(v)` wraps values one-way with **zero unwrap escape hatch** (`Secret<Secret<T>>` auto-flattens to `Secret<T>`; pure for scalars/plain value records; requires `effects [alloc]` for `secret(String)`, `secret(Bytes)`, and generic `secret(t)`). Secrets cannot decide control flow (`if`/`while`/`match`/`0..secret`), be compared (`==`/`<`/`assertEq`), index arrays/lists, or flow into any of the **7 secret-sink effects** (`io`, `log`, `net`, `hw`, `ffi`, `fs`, `proc`; `alloc` and `concurrent` are non-sinks). Matching public outer tags (`Option<Secret<T>>`, `Result<Secret<T>, E>`), iterating `for item in listOfSecrets`, and reading public sibling record fields stay allowed. Use `Secret<Bytes>` + `stdlib::crypto::secretEq` for constant-time comparison. Direct/nested `Secret<T>` is rejected on `export`, non-crypto `extern`, `global var`, `thread_local var`, `gpu_layout`/GPU, WASM host exports, and `Set`/`Map` keys.
- **Contracts, Ghost Code & Verification:** Functions accept `requires` / `ensures` (with `result` and `old(...)` pre-state snapshots) and `decreases`; records accept `invariant` predicates (both `self.field` and bare `field` work); `while` loops accept `invariant` and `decreases` (`for` invariants parse/check today, lowering queued). Specification-only `ghost` functions (may call other `ghost` functions and pure `effects none` functions), `ghost` choices, and `ghost` record fields are typechecked and completely erased before runtime codegen. Universal properties use `law name(...) ... [proof auto|lean <Name>|tested] end` (`proof lean` warns and skips until external `.lean` lookup lands); `forall`/`exists` quantifiers parse/check today with lowering queued. Discharge obligations via `spur prove [--allow-skipped] --solver tier0|auto|z3|bitwuzla|cross|lean`; certified proved checks are elided by `--elide-proved` (default-on in `--release`).
- **Structured Concurrency (`effects [concurrent]`):** Stackful M:N fibers with zero `async`/`await` coloring and zero `Send`/`Sync` traits via `scope s do ... end`, `spawn(edit s, take x) do ... end` (mandatory `take` on every argument after `edit s`; unmentioned outer locals are O(1) CoW read snapshots; use `var local = take x` to mutate moved captures—in-repo callers migrated, compiler enforcement on `spawn`-`take` queued behind a 1-line `spur-gfx` PR), and `select` (`recv`, `send`, `after`, `cancelled`, `closed`). `Scope` is a compiler built-in (passed only as `edit s: Scope`); `ChannelSender<item>`, `ChannelReceiver<item>`, and `ChannelPair<item>` are linear `must record`s in `stdlib::concurrent` (import with `--stdlib=stdlib`) with generic `channelNew<T>`, `channelSend<T>`, `channelRecv<T>` (`*Int`/`*Text` wrappers, `moved(...)`, and public `sharePromote*`/`ManualScope` removed; thin `*Bytes` shims remain temporarily for `spur-gfx`). Supported on LLVM Native, VM (plus deterministic `spur test --simulate --seed N`), and WASM (JSPI); unsupported on WASI/C11/Embedded/GPU.
- **Multi-Target & Bare-Metal:** Zero-`#ifdef` `default` / `target(<name>)` dispatch over the 15 canonical identifiers (`native`, `darwin`, `linux`, `windows`, `ios`, `android`, `wasm`, `wasi`, `c`, `c11`→`c`, `embedded`, `wgsl`, `glsl`, `spirv`, `msl`; precedence OS > backend > `default`) plus compile-time-folded `targetOs()`. Bare-metal presets (`cortex-m4`, `riscv32`, `riscv64`) auto-enable `--freestanding` + `--no-runtime` (`effects none`/`[hw]`, zero heap, static 8 KiB stack cap); freestanding C11 supports `spur emit c --freestanding [--fault=abort|flag] [--abi=native|c] [--header]` and emits `_Alignas(N)`.
- **GPU & SIMD:** `Float16` *(opaque 2-byte GPU-only layout record; not a CPU scalar primitive)*, `Vec2f/3f/4f/2h/4h/2i/3i/4i/8i/16u8/2u/3u/4u`, `Mat2f/3f/4f`, `Uniform<item>`, `StorageRead<item>`, `StorageReadWrite<item>`, `Workgroup<item>`, `Texture2d`, `Sampler`. Stages: `gpu compute(workgroup = (X, Y, Z))` (`X*Y*Z <= 1024`, returns `Unit`), `gpu vertex` (`gpuVertexIndex`/`gpuInstanceIndex`), `gpu fragment` (`textureSample`; use `textureSampleLevel` in vertex/compute). All GPU stages require `effects none`, disallow recursion and `unsafe`, enforce cross-ABI `gpu_layout` (`std140`/`std430`/Metal) and static barrier uniformity (`workgroupBarrier`/`storageBarrier`), support compile-time embedding (`gpuShaderWgsl`/`gpuShaderMsl`/`gpuShaderSpirvHex` + `*Pair`), and emit `wgsl`, `msl`, `spirv` (including `--no-fault`), and WebGL2 ESSL 3.00 `glsl` (vertex/fragment only, `--entry` filtered) with `--elide-proved` bounds elision.
- **FFI & `unsafe` Boundary:** Low-level operations (34 `unsafe` builtins: raw `Memory` bridges, `ptrRead`/`ptrWrite`, atomics/`memoryFence`, `InputRegister<T>` & `must OutputRegister<T>` via `deviceFromAddress`/`deviceOutputFromAddress` with `effects [hw]`—`Mmio<T>` is removed, LLVM-only clobber-only `inlineAsm` validated in frontend, `switchStack`/`initFiberStack`, `functionAddress`/`callFnPtr0..9`, `unsafeAssume`; plus `unsafe function`, `extern ["sym"] unsafe function`, and `global var`/`thread_local var`) require `unsafe do ... end` (statement, expression, or `defer unsafe do ... end`; banned in contracts/`ghost`) or `unsafe function`, orthogonal to `effects [ffi]`/`[hw]`. `unsafe` sits immediately before `function` everywhere (old `unsafe extern` is rejected). Closures inside `unsafe do ... end` reset `inUnsafeBlock = false`; `unsafe function` cannot be passed as a bare `Fn` value. User `extern ["c_sym"]` requires `effects [ffi]` and C-ABI types (non-generic; `c_layout` required on records, `flags` allowed); `export "c_sym"` is scalar-only today (`edit` scalar → `T *` in `spur emit c-header`); both reject `Secret<T>`. Block-form or TOML `package.spur` (`allow_unsafe [...]` / `[unsafe]` `default = "forbid"`) + `spur check --audit --write-lock` pin whole-namespace SHA-256 digests under `spur.lock` `[unsafe_hashes]`; `spur bindgen` emits macro-free `c_layout record` + `extern ["sym"] unsafe function` bindings from C headers.
- **Ambient Builtins & First-Class Testing:** 147 numbered core builtins + Phase-1 ambient utilities are always in scope with zero imports: `Option`/`Result` combinators (`isSome`/`isNone`/`isOk`/`isErr`/`unwrapOr`/`okOr`/`withContext`/`ignoreResult`), `String`/`Bytes`/`Slice`/`Array` (`intToString`, `bytesUtf8CodepointCount`, `asStrSlice`, `asSlice`/`asEditSlice`), CoW collections (`List` including `listPop`/`listTruncate`, `Map` with canonical `mapContains`/`mapValueAt`, `Set`, `Queue`, `Pool` with canonical `poolAllocate`; temporary aliases `mapHas`/`mapValAt`/`poolAlloc`), math/bits (`wrappingAdd`/`Sub`/`Mul`, `rotateLeft`/`Right`, `min`/`max`, `popCount`/`leadingZeros`/`trailingZeros`, `f32*`/`f64*`, `float32/64ToBits`/`FromBits`, `hash`), `assert`/`assertEq`, `unreachable()` (traps `Assert` `6`), `targetOs()`, and `printInt`/`printText` (`effects [io]`, return `Unit`, supported on native and non-simulated VM; `--simulate` rejects raw I/O). Dot methods (`.length()`, `.get(i)`, `.contains(k)`, `.unwrapOr(...)`) are **100% read-only** everywhere; mutations/drops require explicit `edit`/`take` free functions (`memoryAt(edit mem, i)`, `listPush(edit xs, v)`). Physical `*RefCount`/`cowIsUnique` queries are restricted to `runtime`/`backends`/`tests`. `test` blocks require `do` and are pure (`effects none`) by default; `spur test` defaults to `--native` (parallel isolated processes) and runs matching `law`s automatically (exhaustive up to `--exhaustive-limit 1024` on `Unit`/`Bool`/`UInt8`/`Int8`, boundary/hinted/random + shrinking + `.spur-cache/regressions/` cache on wider domains; `--prop-cases`, `--prop-seed`, `--no-prop-cache`); pass `--vm` for VM execution, `--simulate [--seed N]` (deterministic fiber scheduling + virtual clock), `--replay`, or `--fuzz`.
- **Parameter Modes:** `read` (default, immutable), `edit` (exclusive in-place mutation; disjoint field paths allowed), `take` (moves ownership; required for linear `must` records and `must choice`s). **`edit` and `take` must appear at BOTH signature and call site**, and **`take` function parameters are strictly read-only inside the callee** until rebound with zero-copy `var local = take param` (every `take` parameter unconditionally requires call-site `take`; the 5 `traitKeepsTemporary` builtins—`own`, `unbox`, `secret`, `okOr`, `withContext`—declare a `read` first parameter that also accepts an optional `take` and preserves temporary linear/`Result` values).
- **Result Discharge & `try` Propagation:** Every `Result` must be consumed via `try expr`, `match`, `if let`, `unwrapOr`, or `ignoreResult(r)` (**`ignoreResult` is forbidden when *either* the `Ok` or `Err` payload contains a linear `must` type**). The prefix `try expr` operator works on both `Result<T, E>` (propagating `Err(e)` when the enclosing function returns `Result<_, E>` with the same `E`) and `Option<T>` (propagating `None` when the enclosing function returns `Option<_>`), and is forbidden inside `defer`.

---

## 4. Top 15 "Wrong (Rust/Python/TS/Go/C) → Right (SPUR)" Pitfalls

| # | Habit (Source) | Wrong | Right (SPUR) | Compiler / Gate Rule |
|---:|---|---|---|---|
| 1 | Braces & semicolons (Rust/TS/C/Go) | `fn f() { let x = 1; }` | `function f()` / `do` / `let x = 1` / `end` | `{`, `}`, `;` (outside `[v; N]`) are hard lex errors |
| 2 | Comments (All) | `// note` or `# note` | `-- note` | Only `--` line comments exist |
| 3 | Boolean ops (Rust/TS/C/Go) | `a && !b \|\| c` | `a and not b or c` | `&&`, `\|\|`, `!` are lex errors |
| 4 | Mutable var (Rust) | `let mut total = 0` | `var total = 0` | `mut` is reserved to reject `let mut` |
| 5 | Uppercase generics (Rust/TS/Java) | `function id<T>(x: T) returns T` | `function id<item>(value: item) returns item` | Type params MUST be lowercase; uppercase = nominal type |
| 6 | Fn keyword & arrow (Rust/TS) | `fn add(value: Int) -> Int` | `function add(value: Int) returns Int` | Use `function` + `returns` (`->` is lex error) |
| 7 | Borrowing & moving (Rust/C++) | `inc(&mut total)` / `drop(lease)` | `inc(edit total)` / `close(take lease)` | `edit`/`take` required at BOTH declaration and call site |
| 8 | Destructuring `must` records (Rust) | `let Lease(slot) = lease` | `let Lease(slot) = take lease` | Linear `must` destructuring requires explicit `take` (`take` moves ownership; `read`/`edit` borrows cannot be moved) |
| 9 | Ignoring `Result` (Go/Py/Rust) | `let _ = save()` or `save()` | `let v = try save()` or `ignoreResult(save())` | Unhandled `Result` fails check; `ignoreResult` bans `must` payloads |
| 10 | Null / exceptions / unwrap (TS/Py/Rust) | `return null` / `x.unwrap()` / `throw` | `Option<T>`, `Result<T, E>`, `match`, `unwrapOr` | No `null`, no exceptions, no `.unwrap()` |
| 11 | Hidden IO & `async` coloring (TS/Py/Rust) | `async fn fetch() { print(x) }` | `function fetch() effects [io, net]` + `scope`/`spawn`/`select` | Pure by default; undeclared effect fails check; stackful fibers |
| 12 | Leaking/comparing `Secret<T>` (All) | `if a == b` / `printText(secret)` | Never branch/compare/index on `Secret<T>` or pass to the 7 sinks (`io`/`log`/`net`/`hw`/`ffi`/`fs`/`proc`); no unwrap hatch; use `Secret<Bytes>` + `stdlib::crypto::secretEq` | Compile-time info-flow error; volatile zeroize-on-drop |
| 13 | Float money & raw unit ints (All) | `0.1 + 0.2` / `cents + basis` | `Decimal` (`decimalFromScaled`) & `unit Cents: Int` (`100 Cents`) | Nominal units forbid mixing; `Decimal` avoids binary float drift |
| 14 | `impl` / traits / `#ifdef` (Rust/C/TS) | `impl Foo { fn m(&self) }` / `#[cfg(...)]` | Free functions in `namespace a::b`; `default ... target(native) ... end` | No classes, methods, traits, or preprocessor macros |
| 15 | Long param lists & abbreviations (C/Go) | `function f(a: Int, b: Int, c: Int)` | Group into typed `record`; full descriptive identifiers | Repo CI style gate (`shell/native_style_tests.spur` via `bash tests/ci/run_style_check.sh`, not a `spur check` compiler error): <= 3 params, no 3 same-primitive, full names |

---

## 5. `spur check --json` Self-Healing Loop

*In a local repo checkout without installed `spur`, substitute `./build/spur3`.*

- **Command:** `spur check --json --no-hints [--stdlib=stdlib] <files...>`
- **Exit 0 (clean):** stdout prints `[]`.
- **Exit 1 (errors):** stderr prints one compact JSON object per line (exact schema in `diag/json.spur::renderDiagnosticJson`, including post-lowering `guarantees` failures):
  ```json
  {"code":2001,"col":10,"endOffset":142,"file":"app.spur","hint":"add `effects [io]` to function signature","line":8,"message":"...","secondary":null,"severity":"error","startOffset":131,"suggestion":"add `effects [io]` to function signature","symbol":"app::main"}
  ```
- **4-Step Agent Verification Loop:**
  1. **Check:** `spur check --json --no-hints [--stdlib=stdlib] <files>` — parse stderr JSONL (`file`, `line`, `col`, `message`, `hint`/`suggestion`).
  2. **Lookup:** grep [`docs/SPUR_STDLIB_INDEX.md`](./SPUR_STDLIB_INDEX.md) / `docs/stdlib_index/` (`rg 'stdlib\.json::' docs/stdlib_index/`) for exact parameter modes (`read`/`edit`/`take`), return types, and `effects [...]`; verify syntax against §2/§4 above.
  3. **Patch & Re-check:** apply minimal edit and loop step 1 until stdout is `[]` (exit `0`).
  4. **Format, Test & Style-Gate:** run `spur fmt --check <files>`, `spur test [--stdlib=stdlib] <files>` (`--native` is default—when running standalone files outside a repo checkout containing `./runtime`, pass `--vm` or set `SPUR_RUNTIME=/path/to/spur/runtime`; `--vm` also enables `--simulate`/`--replay`/`--fuzz`), `bash tests/ci/run_style_check.sh ./build/spur3` (and `spur prove --solver <mode> <files>` for contracted kernels; all 6 `--solver` modes are `tier0|auto|z3|bitwuzla|cross|lean`).
