# Chapter 11 — FFI & the Unsafe Boundary

Every systems language eventually has to leave its own sandbox: talking to a C library like SQLite or libc, exporting a clean C ABI to Python/Swift/JavaScript callers, reading a memory-mapped hardware register, or writing a low-level allocator or fiber switcher. In C and C++, *every* line of code lives in the danger zone. In many memory-safe languages, an `unsafe` keyword marks a local block, yet any third-party dependency can quietly smuggle in new `unsafe` code or arbitrary `extern` calls on a routine version bump without anyone noticing. Spur takes a distinct path: **`unsafe` is a locked, tamper-evident hazmat room—orthogonal to compiler-tracked `effects [ffi]` and `effects [hw]`, cryptographically pinned per namespace in `spur.lock` (`[unsafe_hashes]`), automatically guarded against `Secret<T>` leaks at every foreign border, and paired with macro-free `spur bindgen` and C/TypeScript header emitters.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** C (where every pointer cast is silently trusted), **not** Go (where `cgo` pays heavy bridge overhead and lacks fine-grained hardware/MMIO primitives), and **not** Rust (where `unsafe` is a local lint without built-in effect lattices, cryptographic lockfile pinning, or information-flow secret blocking). Spur separates four concerns that older languages blur together:

- **Explicit trust boundary (`unsafe`) vs. observable capability (`effects`).** Writing `unsafe do ... end` says *"the programmer vouches for an invariant the compiler cannot check"* (such as pointer alignment or address validity). Declaring `effects [ffi]` or `effects [hw]` says *"this function talks to foreign C code or hardware/mutable global state."* One never replaces the other—a pure function cannot call `ptrRead`, and an `effects [hw]` function still cannot dereference a raw address outside `unsafe`.
- **Supply-chain tamper detection built into the toolchain.** By default (`UnsafeForbid` in `pkg/unsafe_policy.spur`), dependencies and opted-in packages cannot use `unsafe` at all. Every namespace explicitly listed in `package.spur` (`allow_unsafe [...]` or `[unsafe].allow`) has its entire normalized source hashed with SHA-256 into `spur.lock` under `[unsafe_hashes]`. If *one byte* of an allowed `unsafe` namespace changes in a dependency update, `spur check` refuses to build until a human reviews the diff and runs `spur check --audit --write-lock`.
- **Automatic `Secret<T>` customs enforcement.** Because Spur's information-flow guarantees stop at foreign ABI boundaries, `Secret<T>` values (and records containing them) are statically rejected on `export "c_sym"`, non-crypto `extern` signatures, `global var`/`thread_local var`, and `spur emit ts-dts`.
- **Zero-macro C interop in both directions.** `spur bindgen` parses C headers via `clang -Xclang -ast-dump=json` (`bindgen/emit_spur.spur`) to emit macro-free `c_layout record`s and `extern ["sym"] unsafe function` signatures, while `export "c_sym"` + `spur emit c-header` / `spur emit ts-dts` exposes Spur code cleanly back to C and TypeScript/WASM hosts.

---

## 2. Simple Mental Model

Picture your Spur program as a clean, well-lit laboratory with **five physical security doors** separating it from the raw outside world:

1. **`unsafe do ... end` = a locked hazmat room (not a free pass).**
   Stepping inside `unsafe do ... end` unlocks the 34 low-level raw-pointer, hardware-register, atomic, inline-assembly, and `unsafeAssume` builtins plus `global var` / `thread_local var` access (`frontend/flat_check/body_names.spur`). Inside the room, every normal Spur safety rule—types, bounds checks, MVS aliasing, linear `must` obligations, `effects [...]`, and `Secret<T>` isolation—**stays fully turned on**. Even a closure created *inside* `unsafe do ... end` starts back outside the hazmat room (`inUnsafeBlock = false` in `frontend/flat_check/expr_special.spur:179`), so an unsafe privilege can never silently leak into a callback.
2. **`unsafe function` = a tool that only turns on inside the hazmat room.**
   Marking a function `unsafe function` means its body has hazmat clearance *and* every caller must invoke it inside `unsafe do ... end` or another `unsafe function`. You cannot pass an `unsafe function` around as a plain `Fn` callback value (`body_names.spur:228-231`)—callers must always see the `unsafe` boundary at the call site.
3. **`package.spur` + `spur.lock` `[unsafe_hashes]` = tamper-evident security seals.**
   Listing a namespace in `allow_unsafe [board::mmio]` grants it a hazmat badge. Running `spur check --audit --write-lock` reads every `unsafe` block, `unsafe` function, `extern ... unsafe function`, `global var`, and `unsafeAssume` (printing the `-- SAFETY:` comment directly above each one) and stamps a SHA-256 wax seal over the entire namespace in `spur.lock`. Edit a single character in that namespace and the wax seal breaks.
4. **`extern` / `export` + `c_layout` = customs checkpoints with matching shipping manifests.**
   Crossing out to C (`extern ["link_sym"]`) requires `effects [ffi]` and C-ABI-compatible types; exposing Spur to C (`export "c_sym"`) publishes an unmangled C symbol with C-ABI scalar parameters (where `edit x: Int32` becomes `int32_t *x` in C). Marking a record `c_layout` (optionally with `align(N)`) locks its field order and padding to the C struct ABI instead of letting the compiler reorder fields.
5. **`spur bindgen` & `spur emit c-header` / `ts-dts` = automated customs paperwork.**
   Instead of hand-translating C headers (and praying your struct offsets match), `spur bindgen` reads Clang's AST and generates Spur `c_layout record`s and `extern` bindings automatically; going the other way, `spur emit c-header` and `spur emit ts-dts` generate exact C11 `.h` prototypes and TypeScript `.d.ts` declarations directly from Spur MIR.

---

## 3. How to Use It

### `unsafe do ... end`, `defer unsafe do ... end`, `unsafe function` & Raw Pointers

`unsafe do ... end` works as both a **statement** (`stmt_core.spur:68-73`), a **block expression** yielding its tail value (`expr_core.spur:129-136`), and directly after `defer` (`parse_statements.spur:169`, `defer unsafe do ... end`). Putting a `-- SAFETY:` comment on the line right above `unsafe do` automatically surfaces in `spur check --audit` reports (`pkg/unsafe_scan.spur:115-137`):

```spur
  -- `unsafe function`: callers must invoke it inside `unsafe do ... end` or another `unsafe function`.
  private unsafe function writeAndReadWord(address: UInt64, value: Int64) returns Int64 effects [hw]
  do
    ptrWrite<Int64>(address, value)
    return ptrRead<Int64>(address)
  end

  function roundTripWord(value: Int64) returns Option<Int64> effects [alloc, hw]
  do
    let maybeBuffer: Option<Memory<Int64>> = memoryAllocate(1)
    match maybeBuffer
      case None
        return None
      case Some(buffer)
        var owned = take buffer
        -- SAFETY: `owned` has capacity 1, so `base` points to one valid aligned `Int64` slot.
        let base = unsafe do
          memoryAsRawPtr(owned)
        end
        -- LIFO defers: `ptrWrite` zeroes the slot first while `owned` is still live, then `memoryFree` frees it.
        defer memoryFree(take owned)
        -- SAFETY: `memoryAllocate(1)` succeeded, so the base address is non-zero.
        unsafe do
          unsafeAssume(base != 0)
        end
        -- SAFETY: `base` stays valid until the earlier `defer memoryFree(take owned)` runs after this `defer`.
        defer unsafe do
          ptrWrite<Int64>(base, 0)
        end
        -- SAFETY: `base` is aligned and live for one `Int64` slot.
        let observed = unsafe do
          writeAndReadWord(base, value)
        end
        return Some(observed)
    end
  end
```

Notice the LIFO `defer` order above: registering `defer memoryFree(take owned)` *before* `defer unsafe do ptrWrite<Int64>(base, 0) end` guarantees the raw write completes while `owned` is still allocated. If you reverse those two lines, Spur's VM memory sanitizer (`backends/vm/raw_ptr_ops.spur:244, 251`, backed by `backends/vm/memory_heap.spur`) immediately catches the use-after-free with `trap 4: raw pointer access on freed memory`.

### C Interop: `extern ["link_sym"]`, `export "c_sym"` & `c_layout` / `align(N)`

- **`extern` (calling C from Spur):** Declare a non-generic C-ABI signature with `effects [ffi]`. Add an optional `"link_sym"` string when the C symbol name differs from the Spur identifier (`parse_modifiers.spur`). Place `unsafe` immediately before `function` (`extern ["link_sym"] unsafe function ...`, matching `export "c_sym" unsafe function ...`; the old `unsafe extern` placement is rejected) so every call site must live inside `unsafe do ... end` or an `unsafe function`.
- **`export "c_sym"` (calling Spur from C):** Publishes an unmangled ASCII C identifier (`[A-Za-z_][A-Za-z0-9_]*`, cannot be `main` or start with `spur_fn_`). Parameters and return types must be C-ABI scalars (plus `Unit` return and `flags` bitmasks) today; `edit` scalar parameters lower to C pointers (`int32_t *`).
- **`c_layout` & `align(N)`:** Normal Spur `record`s pack fields by descending alignment by default; `c_layout record` locks exact source field order and alignment to the target C struct ABI (and is required for records crossing `extern`); `align(N)` raises struct alignment to a power-of-two `N` in `1..4096` (must be `>=` natural alignment, and C11 emits `_Alignas(N)`). `c_layout` and `gpu_layout` are mutually exclusive (`gpu_layout.spur`).

```spur
  -- Exact C-ABI record layout with explicit 16-byte alignment.
  c_layout align(16) record PacketHeader
    magic: UInt32
    length: UInt32
    sequence: UInt64
  end

  -- C-ABI export with scalar parameters (`spur emit c-header` / `ts-dts`).
  export "spur_add_i32" function addI32(left: Int32, right: Int32) returns Int32
  do
    return left + right
  end

  -- C-ABI export with `edit` scalar parameter (emits `int32_t *spur_arg_0` in C).
  export "spur_bump_i32" function bumpI32(edit counter: Int32, delta: Int32) returns Int32
  do
    counter = counter + delta
    return counter
  end

  -- Foreign C symbol bound with an explicit link name and `effects [ffi]`.
  extern "abs" unsafe function cAbs(value: Int32) returns Int32 effects [ffi]

  function absViaC(value: Int32) returns Int32 effects [ffi]
  do
    -- SAFETY: libc `abs` reads only its `int32_t` argument; caller avoids INT32_MIN.
    return unsafe do
      cAbs(value)
    end
  end
```

### Generating Bindings & Headers (`spur bindgen`, `spur emit c-header`, `spur emit ts-dts`)

```text
# 1. C header -> macro-free Spur `c_layout record` + `extern ["sym"] unsafe function` bindings (uses clang AST JSON):
spur bindgen api.h --namespace c::demo --out demo.spur --include ./inc

# 2. Spur `export "c_sym"` -> C11 header (`--abi=c` uses exported C symbol names; `--fault=flag` adds `*_checked` variants):
spur emit c-header --abi=c --entry examples::ffi_unsafe::bumpI32 docs/language/examples/11_ffi_unsafe/good_ffi_unsafe.spur
spur emit c-header --freestanding --fault=flag --abi=c --entry examples::ffi_unsafe::bumpI32 docs/language/examples/11_ffi_unsafe/good_ffi_unsafe.spur

# 3. Spur module -> TypeScript `.d.ts` declarations for WASM hosts:
spur emit ts-dts docs/language/examples/11_ffi_unsafe/good_ffi_unsafe.spur
```

Running `spur emit c-header --abi=c --entry examples::ffi_unsafe::bumpI32` on [`good_ffi_unsafe.spur`](./examples/11_ffi_unsafe/good_ffi_unsafe.spur) emits:

```c
int32_t spur_add_i32(int32_t spur_arg_0, int32_t spur_arg_1);
int32_t spur_bump_i32(int32_t *spur_arg_0, int32_t spur_arg_1);
```

### `package.spur` `[unsafe]` Policy & `spur check --audit --write-lock`

In **`package.spur`** (both block form `package ... allow_unsafe [...] end` and declarative TOML form work end-to-end on the native CLI; legacy `spur.toml` is also read by `pkg/unsafe_policy.spur`), `unsafe` defaults to **`forbid`** across both local and dependency namespaces. Explicitly allow only the namespaces that genuinely need low-level access:

```spur
package firmware_app "0.1.0"
  entry app::main
  sources ["src"]
  unsafe_default "forbid"
  allow_unsafe [board::mmio, spur::sqlite]
end
```

Equivalent declarative TOML form:

```toml
[package]
name = "firmware_app"
version = "0.1.0"
entry = "app::main"
sources = ["src"]

[unsafe]
default = "forbid"
allow = ["board.mmio", "spur.sqlite"]
```

Then audit every `unsafe` site and pin each allowed namespace's SHA-256 digest in `spur.lock`:

```text
spur check --audit docs/language/examples/11_ffi_unsafe/good_ffi_unsafe.spur
spur check --audit --write-lock
```

`spur.lock` records sorted whole-namespace digests (`pkg/unsafe_policy.spur:234-248`, `pkg/unsafe_audit.spur:31-67`):

```toml
version = 1

[unsafe_hashes]
"board.mmio" = "sha256:..."
"spur.sqlite" = "sha256:..."
```

Notice that `pkg/unsafe_audit.spur` refuses to write a partial lockfile if any already-pinned namespace or same-namespace workspace file is omitted from the audited file list—preventing partial-check invocations from silently wiping security pins.

### Mutable Globals, Inline Assembly & `unsafeAssume`

- **Ambient mutable state (`global var` / `thread_local var`):** Must have a POD/scalar type (no `String`, `Bytes`, `Decimal`, `Secret<T>`, handles, `must` types, or `Cow`/`Memory`) and a constant scalar literal initializer (`wellformed_layout.spur`). Reading or assigning a `global var` / `thread_local var` requires **both** `unsafe do ... end` (or `unsafe function`) **and** `effects [hw]`, and is forbidden inside contracts and `ghost` functions (`body_names.spur`).
- **`inlineAsm(template: String, constraints: String)` (`unsafe`, `effects [hw]`):** Emits `call void asm sideeffect "<template>", "<constraints>"()` on the LLVM backend (`backends/llvm/atomic_lowering.spur:338-368`). Both arguments must be string literals, and `constraints` must be `""` or comma-separated clobbers `~{...}` (e.g. `inlineAsm("nop", "")` or `inlineAsm("dmb ish", "~{memory}")`).
- **`unsafeAssume(condition: Bool)` (`unsafe`, pure):** Asserts an unchecked logical assumption for low-level invariants or prover hints. Every `unsafeAssume` call is explicitly inventoried as an assumption in `spur check --audit` (`[unsafeAssume]`).

---

### Won't Compile (By Design)

**1. Calling an `unsafe function` outside `unsafe do ... end`** (see [`bad_unsafe_required.spur`](./examples/11_ffi_unsafe/bad_unsafe_required.spur)):

```spur
-- Won't compile: `unsafe function` requires `unsafe do ... end` or an enclosing `unsafe function`.
function safeCaller(address: UInt64) effects [hw]
do
  rawWrite(address, 1)
end
```

**2. Creating a closure inside `unsafe do ... end` and calling an `unsafe function` inside it** — closures reset `inUnsafeBlock = false` (`expr_special.spur:179`; see [`bad_unsafe_closure_reset.spur`](./examples/11_ffi_unsafe/bad_unsafe_closure_reset.spur)):

```spur
-- Won't compile: closures never inherit `unsafe` clearance from an enclosing `unsafe do ... end`.
function closureEscapesUnsafe()
do
  let runner = unsafe do
    function()
    do
      markTrusted(true)
    end
  end
  runner()
end
```

**3. Declaring a user `extern function` without `effects [ffi]`** (see [`bad_extern_missing_ffi.spur`](./examples/11_ffi_unsafe/bad_extern_missing_ffi.spur)):

```spur
-- Won't compile: every user `extern` declaration must carry `effects [ffi]`.
extern "abs" unsafe function cAbs(value: Int32) returns Int32
```

**4. Exporting a `Secret<T>` parameter across a C-ABI boundary** (see [`bad_export_secret.spur`](./examples/11_ffi_unsafe/bad_export_secret.spur)):

```spur
-- Won't compile: `export` rejects `Secret<T>` (and all non-scalar types) at foreign ABI boundaries.
export "leak" function leakSecret(token: Secret<Int>) returns Int
do
  return 0
end
```

---

## 4. Good to Know & Edge Cases

### Complete List of All 34 `unsafe` Builtins (`frontend/flat_check/builtin_signatures.spur`)

Every single `extern unsafe function` builtin defined by the compiler:

| Category | Count | Builtins & Effects |
|---|---:|---|
| **Linear `Memory<item>` raw & sub-slice bridges** | 5 | `sliceLend<item>`, `sliceReturn<item>`, `memoryAsRawPtr<item>`, `memoryFromAddress<item>`, `memoryForget<item>` *(all `effects none`; `memoryFromAddress` tags a foreign origin so `memoryFree`/`memoryReallocate` are statically rejected and only `memoryForget` discharges it)* |
| **Unchecked assumption** | 1 | `unsafeAssume(condition: Bool)` *(`effects none`; audited separately under `[unsafeAssume]`)* |
| **Hardware register address acquisition** | 2 | `deviceFromAddress<item>(address: UInt64) returns InputRegister<item>`, `deviceOutputFromAddress<item>(address: UInt64) returns OutputRegister<item>` *(both `unsafe` + `effects [hw]`; `OutputRegister<T>` is a linear `must record`; legacy `Mmio<T>` is completely removed)* |
| **Hardware atomics & fences** | 9 | `atomicLoad<item>`, `atomicStore<item>`, `atomicCompareSwap<item>`, `atomicFetchAdd<item>`, `atomicFetchSub<item>`, `atomicFetchAnd<item>`, `atomicFetchOr<item>`, `atomicFetchXor<item>`, `atomicFetchXchg<item>` *(all `effects [hw]`, parameterized by `MemoryOrder`)* |
| **Memory fence** | 1 | `memoryFence(order: MemoryOrder)` *(`effects [hw]`; requires `Acquire`, `Release`, `AcqRel`, or `SeqCst`)* |
| **Inline assembly & fiber stack switching** | 3 | `inlineAsm(template: String, constraints: String)`, `switchStack(fromContext: UInt64, toContext: UInt64)`, `initFiberStack(stackTop: UInt64, entryAddress: UInt64) returns UInt64` *(all `effects [hw]`)* |
| **Raw pointer load/store** | 2 | `ptrRead<item>(address: UInt64) returns item`, `ptrWrite<item>(address: UInt64, value: item)` *(both `effects [hw]`; require plain copyable non-`must` POD types without managed handles)* |
| **Function pointer address & indirect calls** | 11 | `functionAddress<target>(value: target) returns UInt64` *(`effects none`; requires concrete non-generic, non-builtin, non-ghost function identifier)*; `callFnPtr0` .. `callFnPtr9` *(10 builtins, all `effects [hw]`, taking `UInt64` address + `0..9` `UInt64` args → `UInt64`)* |

*(Total: 5 + 1 + 2 + 9 + 1 + 3 + 2 + 11 = **34** `unsafe` builtins.)*

### Complete FFI Type Matrix (`extern` vs. `export` Today)

Verified directly against `frontend/flat_check/extern_functions.spur:200-273` and `frontend/flat_check/wellformed_layout.spur:137-172`:

| Spur Type | `extern` Param | `extern` Return | `export "c_sym"` Param | `export "c_sym"` Return | Notes |
|---|---|---|---|---|---|
| Fixed integers `Int` (`Int64`), `Int8..Int64`, `UInt8..UInt64` | Yes | Yes | Yes *(including `edit` → `T *`)* | Yes | `Int128`/`UInt128` rejected on `extern` (`scalarWidth <= 64`); `isCAbiScalarType` allows `Int..Float64` & `Bool` on `export` |
| `Float` (`Float64`), `Float32`, `Float64`, `Bool` | Yes | Yes | Yes *(including `edit` → `T *`)* | Yes | — |
| `Unit` | No | Yes (`void`) | No | Yes (`void`) | — |
| `StrSlice` / `Slice<PlainT>` | Yes *(`read` only; `edit` rejected)* | No | No | No | Passes pointer + length pair across C boundary |
| `Array<PlainT, N>` | Yes | Yes | No | No | Recursive plain-type check up to depth 32 |
| Payload-free `choice` (C enum) | Yes | Yes | No | No | Payload-carrying `choice` rejected |
| `flags` bitmask (`UInt8..UInt64`) | Yes | Yes | Yes | Yes | Passes as underlying unsigned C integer |
| `c_layout record` of C-ABI types | Yes *(`c_layout` required; `must` rejected)* | Yes *(same)* | No *(scalar-only today; Batch C adds `c_layout record`)* | No *(Batch C)* | Non-generic only; zero `String`/`List`/`Secret<T>` fields |
| `Option<PlainT>` | No | Yes | No | No | C ABI out-flag / sentinel lowering |
| `Result<PlainT, Int32 \| Int64 \| Int>` | No | Yes | No | No | C status is `int32_t`, so unsigned or `< 32`-bit error types are rejected (`checkStatusWidth`) |
| `String`, `Bytes`, `List`, `Map`, `Set`, `Queue`, `Pool`, `Own`, `Decimal`, `Fn` | No *(except trusted `spur_runtime_*`/`spur_std_*`)* | No *(except trusted)* | No | No | Spur-managed handles never cross user C FFI |
| `Secret<T>` (direct or nested) | **Rejected** *(except audited `stdlib.crypto`)* | **Rejected** *(except audited `stdlib.crypto`)* | **Rejected** | **Rejected** | Also rejected by `spur emit ts-dts` and `global var` |

### `guarantees` Fail-Closed Behavior, Backend Limits & Current Modifier Order

- **`guarantees` opaque FFI mask = `15` (`ir/ownership_resource_table.spur:13, 338-378`):** Foreign `extern` calls, `inlineAsm`, `callFnPtr0..9`, and any unknown `$*` or `spur_runtime_*` symbol fail closed with resource mask **`15`** (`alloc | rc | locks | nondeterministic`). A function declaring `guarantees alloc = 0`, `rc = 0`, `locks = 0`, or `deterministic` cannot call opaque FFI or inline assembly—keeping static guarantees sound without trusting opaque C code.
- **`inlineAsm` is LLVM-only and clobber-only today:** `backends/llvm/atomic_lowering.spur:319-368` lowers `inlineAsm` strictly to side-effecting LLVM inline assembly with zero input/output register operands (`""` or `~{...}` clobbers only). Non-LLVM backends (VM, C11, WASM, GPU) do not execute `inlineAsm`.
- **`export "c_sym"` is scalar-only today:** `wellformed_layout.spur:137-172` restricts exported parameters to C-ABI scalars (`edit` scalar → C pointer `T *`) and returns to C-ABI scalars or `Unit`. Expanding `export` to support `c_layout record` using `backends/llvm/c_abi.spur` is queued in Batch C.
- **`spur emit c-header` and `Memory`/raw-pointer helpers:** Because the C11 backend does not lower `$memory.allocate` or `$hw.ptr_read`/`$hw.ptr_write`, pass `--entry <exported_fn>` when emitting a C header from a file that also contains native/VM `Memory<T>` helpers (or keep C-exported entrypoints in a dedicated C-ABI facade module).
- **Uniform `unsafe` placement:** `unsafe` always sits immediately before `function` everywhere (`unsafe function`, `extern ["sym"] unsafe function`, `export "sym" unsafe function`); the old `unsafe extern` order is rejected.
- **Reserved linkage prefixes (`extern_functions.spur`):** User `extern` names and link names cannot start with `spur_runtime_` or `spur_std_` (enforced by verified `SourceOrigin` provenance, never spoofable by folder names), and cannot be C keywords (`switch`, `register`, `volatile`, etc.).

> [!NOTE]
> **Recently landed & queued Domain 11 cleanups:** All working examples in this chapter pass with today's compiler.
> - **Now live:**
>   - `unsafe` sits immediately before `function` everywhere (`extern ["sym"] unsafe function`, `export "sym" unsafe function`, `unsafe function`; old `unsafe extern` rejected), and `spur bindgen` emits `extern ["sym"] unsafe function`.
>   - `Mmio<T>` is removed; `deviceFromAddress` / `deviceOutputFromAddress` require both `unsafe` and `effects [hw]`.
>   - `c_layout` is required on `extern` records (`must` rejected; `c_layout` fields validated), and `flags` bitmasks cross `extern`/`export` cleanly.
>   - `unsafe do ... end` is banned inside contracts and `ghost`, `gpu ... unsafe` is rejected, `inlineAsm` string/clobber validation runs in the frontend, C11 emits `_Alignas(N)`, `pkg/unsafe_scan.spur` audits root and dependency packages uniformly, and block-form `package.spur` works on the native CLI.
> - **Still queued:** Requiring `unsafe` on *all* user `extern` calls (waiting on external ecosystem package PRs) and expanding `export "c_sym"` to accept/return `c_layout record` via `backends/llvm/c_abi.spur` (Batch C).

---

## 5. Quick-Reference Capability Table

### Surface Constructs & Rules

| Construct | Current Syntax | Effect / Policy Requirement | Notes |
|---|---|---|---|
| **Unsafe block** | `unsafe do ... end` | Policy-checked (`package.spur` + `spur.lock`) | Statement or expression; `defer unsafe do ... end` supported; closures inside reset `inUnsafeBlock = false` |
| **Unsafe function** | `[private] unsafe function f(...)` | Callers must be inside `unsafe`; policy-checked | Cannot be passed as a bare `Fn` value; public `unsafe function` flagged as `PUBLIC UNSAFE FUNCTION` in `--audit` |
| **Foreign C import** | `extern ["c_sym"] [unsafe] function f(...) effects [ffi]` | Requires `effects [ffi]` (and `unsafe` at call sites when `unsafe` is present; old `unsafe extern` is rejected) | Non-generic; C-ABI types (`c_layout` required for records); cannot use C keywords or `spur_runtime_`/`spur_std_` prefixes |
| **C ABI export** | `export "c_sym" [unsafe] function f(...)` | Scalar C-ABI params/returns today (`edit` scalar → `T *`) | Non-generic; rejects `Secret<T>`, `main`, `spur_fn_*`, duplicate symbols |
| **Layout modifiers** | `c_layout record`, `align(N) record`, `gpu_layout record` | `N` power-of-two in `1..4096` (`>=` natural align; C11 emits `_Alignas(N)`) | Default records pack by descending alignment; `c_layout` and `gpu_layout` are mutually exclusive |
| **Mutable globals** | `global var x: T = lit`, `thread_local var x: T = lit` | Requires `unsafe` **and** `effects [hw]` at every read/write | POD/scalar types only; constant literal initializer; forbidden in contracts & `ghost` |
| **Unchecked assumption** | `unsafeAssume(cond)` | Requires `unsafe` (`effects none`) | Inventoried separately as `[unsafeAssume]` in `spur check --audit` |

### Policy, Audit & Bindgen CLI Commands

| Command | What It Does |
|---|---|
| `spur check --audit [FILE...]` | Inventories every `unsafe` block/function/`extern`/`global var`, `unsafeAssume`, and `board:manifest`, shows `-- SAFETY:` comments, verifies `package.spur` `[unsafe]` policy and `spur.lock` `[unsafe_hashes]` |
| `spur check --audit --write-lock [FILE...]` | Audits and updates `[unsafe_hashes]` SHA-256 pins in `spur.lock` (refuses to wipe existing pins if files/namespaces are omitted) |
| `spur bindgen HEADER.h --namespace NS --out FILE.spur [--include DIR] [--all-headers]` | Parses C headers via `clang -Xclang -ast-dump=json` and emits macro-free `c_layout record` + `extern ["sym"] unsafe function` bindings |
| `spur emit c-header [--freestanding] [--fault=abort\|flag] [--abi=native\|c] [--entry FN] FILE...` | Emits C11 `.h` prototypes for exported functions (`--abi=c` emits `"c_sym"` names; `--fault=flag` adds `*_checked` out-flag wrappers) |
| `spur emit ts-dts FILE...` (alias `spur emit dts`) | Emits TypeScript `.d.ts` bindings for WASM exports/imports (rejects `Secret<T>` exports) |

### Runnable Fixtures

- Working FFI & `unsafe` fixture (`c_layout align(16)`, `export "spur_add_i32"` & `export "spur_bump_i32"` with `edit` scalar, `extern "abs" unsafe function`, `unsafe function`, `unsafe do ... end` statement + expression, LIFO `defer` + `defer unsafe do ... end`, `memoryAllocate`/`memoryAsRawPtr`/`ptrWrite`/`ptrRead`/`memoryFree`, `unsafeAssume`; verified with `spur check`, `spur test --vm`, `spur test`, `spur fmt --check`, `spur emit c-header --abi=c --entry examples::ffi_unsafe::bumpI32`, `spur emit ts-dts`, and `spur check --audit`): [`examples/11_ffi_unsafe/good_ffi_unsafe.spur`](./examples/11_ffi_unsafe/good_ffi_unsafe.spur)
- Rejected `unsafe function` call outside `unsafe do ... end`: [`examples/11_ffi_unsafe/bad_unsafe_required.spur`](./examples/11_ffi_unsafe/bad_unsafe_required.spur)
- Rejected closure inside `unsafe do ... end` calling an `unsafe function` (closure `inUnsafeBlock` reset): [`examples/11_ffi_unsafe/bad_unsafe_closure_reset.spur`](./examples/11_ffi_unsafe/bad_unsafe_closure_reset.spur)
- Rejected `extern function` missing `effects [ffi]`: [`examples/11_ffi_unsafe/bad_extern_missing_ffi.spur`](./examples/11_ffi_unsafe/bad_extern_missing_ffi.spur)
- Rejected `export "leak"` accepting `Secret<Int>`: [`examples/11_ffi_unsafe/bad_export_secret.spur`](./examples/11_ffi_unsafe/bad_export_secret.spur)
