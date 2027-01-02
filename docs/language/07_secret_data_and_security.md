# Chapter 07 — Secret Data & Information-Flow Security

Most languages treat passwords, API keys, and cryptographic keys as ordinary strings or byte arrays—maybe tucked inside a helper library whose `.expose()` method anyone can call one tired afternoon. Then a debug log prints a request struct, an early-exit `==` check leaks a token byte-by-byte through response timing, or a crash leaves private key material sitting unzeroed on the stack. Spur takes a distinct path: **`Secret<T>` is a compiler-enforced, strictly one-way information-flow wrapper with zero unwrap escape hatch, coupled directly to Spur's effect lattice and volatile zeroize-on-drop lowering across normal exits, overwrites, early returns, and trap paths.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** bolting a `secrecy` wrapper crate onto an ordinary type system, **not** hoping a linter catches `log(password)` in CI, and **not** trusting developers to remember manual `memset_s` cleanup on every early return. Information-flow security is built straight into Spur's compiler pipeline so four things hold together without ceremony:

- **One-way sealing with zero unwrap escape hatch.** Calling `secret(value)` seals data inside `Secret<T>`. There is no `exposeSecret` builtin, no implicit conversion back to `T`, and no `as` cast out of `Secret<T>`. Sensitive data cannot be casually "unwrapped just this once for debugging."
- **Timing and side-channel leaks caught at compile time.** Branching on a secret (`if`, `while`, `match`), comparing secrets with ordinary `==` or `<`, or indexing an array with a secret (`table[secretIndex]`) leaks information through branch prediction and CPU cache timing. Spur rejects all of them before your program ever runs.
- **Automatic exit-door lockdown via the 9-effect lattice.** Because every function already declares its `effects`, Spur knows which functions talk to the outside world. Passing a `Secret<T>`—or a record, list, or closure carrying one—into any function with any of the **7 secret-sink effects** (`io`, `log`, `net`, `hw`, `ffi`, `fs`, `proc`) is a hard compile error.
- **Volatile zeroize-on-drop, even when code traps.** On `ScrubFull` targets (LLVM Native, WASM/WASI linear memory), the compiler lowers `Secret<T>` stack slots and private heap secret buffers with volatile zeroization on **every** scope exit, reassignment overwrite, early return, and runtime trap cleanup edge—preventing optimizing compilers from deleting "dead" wipe stores.

---

## 2. Simple Mental Model

Picture `Secret<T>` as a **tamper-evident shredder envelope**:

1. **One-way seal (no scissors allowed).**
   Once you drop a value into `secret(value)`, the envelope glues shut permanently. You can hand the sealed envelope between pure helpers, tuck it into a folder (`record`), or file it in a cabinet (`List<Secret<T>>`), but no application code can tear it open to peek inside.
2. **Transparent outer packaging.**
   If you put a sealed envelope inside a clear tray (`Option<Secret<Int>>`, `Result<Secret<Int>, E>`) or staple a public sticky note next to it in a folder (`record CredentialEnvelope` with `accountId: Int` alongside `apiToken: Secret<String>`), anyone can read the public tray label (`Some` vs `None`) or the public `accountId` without ever opening the envelope.
3. **Alarms on every exit door and side channel.**
   - Try to carry the envelope—or any folder holding it—through one of the **7 exit doors** (`io`, `log`, `net`, `hw`, `ffi`, `fs`, `proc`), and the compiler blocks the door. (Internal rooms like `alloc` and `concurrent` keep the envelope inside your program, so they are allowed.)
   - Try to weigh or compare two envelopes (`==`, `<`), choose a hallway based on what is inside (`if`, `while`, `match`, `0..secretCount`), or use the envelope as a locker number (`buckets[secretIndex]`), and the compiler stops you to prevent timing leaks.
   - Only audited cryptographic rooms inside `stdlib::crypto` (such as constant-time `stdlib::crypto::secretEq` on `Secret<Bytes>`) are authorized to operate directly on sealed key material.
4. **Built-in paper shredder.**
   The moment a sealed envelope goes out of scope, gets overwritten, returns early, or hits a runtime trap, the shredder runs automatically—wiping stack slots and private secret buffers with volatile zeroization according to your target's scrubbing tier.

---

## 3. How to Use It

### Pure vs `[alloc]` Wrapping (`secret(...)`)

Wrapping a stack scalar (`Int`, `Bool`, `Float`) or plain value record requires **no** heap allocation (`effects none`). Wrapping heap text (`String`), raw byte buffers (`Bytes`), or an open generic type parameter (`t`) allocates a private writable copy so the runtime can safely zeroize it without mutating shared buffers—so the compiler requires `effects [alloc]`:

```spur
-- Wrapping a scalar (`Int`) is pure (`effects none`).
function wrapPin(rawPin: Int) returns Secret<Int>
do
  return secret(rawPin)
end

-- Wrapping heap text (`String`) or `Bytes` allocates a private zeroizable copy (`effects [alloc]`).
function wrapApiToken(rawToken: String) returns Secret<String> effects [alloc]
do
  return secret(rawToken)
end
```

### Mixing Public Metadata with `Secret<T>` Fields in a Record

Real systems almost always pair a public identifier with a secret credential. Put both in a `record`: callers can read, branch on, and print the public `accountId`, while the whole `CredentialEnvelope` stays blocked from sinks and `==`:

```spur
record CredentialEnvelope
  accountId: Int
  pinCode: Secret<Int>
  apiToken: Secret<String>
end

function buildEnvelope(accountId: Int, rawPin: Int, rawToken: String) returns CredentialEnvelope
  effects [alloc]
do
  let pinCode = wrapPin(rawPin)
  let apiToken = wrapApiToken(rawToken)
  return CredentialEnvelope(accountId:, pinCode:, apiToken:)
end
```

### Matching Public Outer Tags (`Option<Secret<T>>` & `Result<Secret<T>, E>`)

Matching on `Option<Secret<Int>>` or `Result<Secret<Int>, E>` inspects only the **public** outer tag (`Some`/`None` or `Ok`/`Err`). Helpers like `isSome`, `isNone`, `isOk`, `isErr`, `unwrapOr`, and `try` all work while keeping the inner `Secret<Int>` sealed:

```spur
function lookupPin(accountId: Int) returns Option<Secret<Int>>
do
  if accountId <= 0
    return None
  end
  return Some(secret(accountId * 100 + 42))
end

function relayPin(hiddenPin: Secret<Int>) returns Secret<Int>
do
  return hiddenPin
end
```

Inside a caller:

```spur
let found = lookupPin(5)
let status = match found
  case Some(hiddenPin)
    let _ = relayPin(hiddenPin)
    1
  case None
    0
end
```

### Storing Secrets in Collections (`List<Secret<T>>`)

You can store `Secret<T>` inside `List`, `Queue`, `Map<K, Secret<V>>` (value position), `Array`, and `Own`. Collection lengths like `listLength(tokens)` are public integers, so looping over indices with `0..listLength(tokens)` works cleanly:

```spur
var tokens: List<Secret<Int>> = listNew()
listPush(edit tokens, wrapPin(42))
listPush(edit tokens, wrapPin(99))
var counted = 0
for position in 0..listLength(tokens)
  let current = listGet(tokens, position)
  let _ = relayPin(current)
  counted = counted + 1
end
```

### Combining `Secret<T>` with Linear `must` Resources

Linearity and secrecy compose cleanly in both directions:

- **Recommended for leases and sessions — put `Secret<T>` inside a `must record`:** destructuring `let SecretLease(leaseId: settledId, sessionKey: _) = take lease` discharges the linear obligation cleanly while the `Secret<Int>` field is volatile-scrubbed on drop.
- **`Secret<MustRecord>` propagates `must` linearity:** wrapping a linear record in `Secret<LinearKey>` keeps the linear obligation intact (`take` is required when wrapping and forwarding), so you can never silently drop a sealed linear resource.

```spur
must record SecretLease
  leaseId: Int
  sessionKey: Secret<Int>
end

function closeSecretLease(take lease: SecretLease) returns Int
do
  let SecretLease(leaseId: settledId, sessionKey: _) = take lease
  return settledId
end

must record LinearKey
  slot: Int
end

function sealLinearKey(take key: LinearKey) returns Secret<LinearKey>
do
  return secret(take key)
end
```

### Constant-Time Comparison & Cryptography (`stdlib::crypto::secretEq`)

Because ordinary `==` is banned on `Secret<T>`, **`Secret<Bytes>` is Spur's primary carrier for cryptographic keys and constant-time equality today**. When compiling with the standard library (`--stdlib=stdlib` or a `package.spur` project), use `stdlib::crypto::secretEq` (and audited `stdlib::crypto` primitives such as `aeadKeygen`, `aeadSeal`, `aeadOpen`, `blake3Keyed`, `kemDecapsulate`, and `signEnvelope`):

```spur
-- Requires `--stdlib=stdlib` (uses `stdlib::crypto::secretEq`).
namespace examples.secret_crypto_check
  use stdlib::crypto

  function verifySharedKey(providedRaw: String, expectedRaw: String) returns Bool effects [alloc]
  do
    let providedKey: Secret<Bytes> = secret(bytesFromString(providedRaw))
    let expectedKey: Secret<Bytes> = secret(bytesFromString(expectedRaw))
    return stdlib::crypto::secretEq(providedKey, expectedKey)
  end
end
```

`stdlib::crypto::secretEq(a: Secret<Bytes>, b: Secret<Bytes>) returns Bool effects [alloc]` runs a constant-time comparison over the sealed byte buffers inside the audited `stdlib.crypto` subsystem without ever unwrapping either secret into ordinary application code.

---

### Won't Compile (By Design)

**1. Comparing or branching on a secret** — timing / control-flow leak (see [`bad_secret_branch.spur`](./examples/07_secrets/bad_secret_branch.spur)):

```spur
-- Won't compile: `==` and `if` on `Secret<Int>` are rejected to prevent timing leaks.
function checkPin(rawPin: Int, expectedPin: Int) returns Bool
do
  let hiddenPin = secret(rawPin)
  let hiddenExpected = secret(expectedPin)
  if hiddenPin == hiddenExpected
    return true
  end
  return false
end
```

**2. Passing a secret into any of the 7 secret-sink effects** — exit-door leak (see [`bad_secret_sink.spur`](./examples/07_secrets/bad_secret_sink.spur)):

```spur
function auditToken(token: Secret<Int>) effects [io]
do
  let _ = token
end

-- Won't compile: `auditToken` has sink effect `[io]`, so passing `Secret<Int>` is rejected.
function leakPin(rawPin: Int) effects [io]
do
  let hiddenPin = secret(rawPin)
  auditToken(hiddenPin)
end
```

**3. Indexing with a secret** — cache-timing leak (see [`bad_secret_index.spur`](./examples/07_secrets/bad_secret_index.spur)):

```spur
-- Won't compile: indexing with `Secret<Int>` leaks the secret through memory-access timing.
function lookupBucket(rawIndex: Int) returns Int
do
  let buckets = [10, 20, 30]
  let secretIndex = secret(rawIndex)
  return buckets[secretIndex]
end
```

**4. Downgrading a secret back to a plain type** — one-way seal violation:

```spur
-- Won't compile: `Secret<T>` has zero unwrap escape hatch; neither assignment nor `as` can strip it.
function leakPlain(hiddenPin: Secret<Int>) returns Int
do
  return hiddenPin as Int
end
```

**5. Smuggling a secret through a closure into a sink** — closure taint violation:

```spur
function auditToken(token: Secret<Int>) effects [io]
do
  let _ = token
end

-- Won't compile: closures capturing a secret track taint and reject passing it into a sink.
function leakViaClosure(rawPin: Int) effects [io]
do
  let hiddenPin = secret(rawPin)
  let delayed = function() effects [io] do
    auditToken(hiddenPin)
  end
  delayed()
end
```

---

## 4. Good to Know & Edge Cases

> [!NOTE]
> **Honest current caveats & queued Domain 07 cleanups:** All standalone working snippets in this chapter compile cleanly today. The following follow-ups are queued for upcoming compiler cleanup batches:
> - **`for item in listOfSecrets` (Batch A):** Today `for item in tokens` on `List<Secret<Int>>` is conservatively blocked (`safety_statements.spur:328`), even though collection length is public and `for position in 0..listLength(tokens)` already compiles. Allowing `for item in listOfSecrets` (while keeping `0..secretCount` range bounds strictly blocked and tainting `item` inside closures) is queued in **Batch A**.
> - **Uniform secret-index diagnostics (Batch A):** Today `buckets[secretIndex]` emits a duplicate diagnostic (`secret_flow.spur:138–142`) while `listGet`/`listSet` with a secret index fall back to a generic type error. Unifying all of them onto one clear secret-index diagnostic is queued in **Batch A**.
> - **Auto-flattening `Secret<Secret<T>>` → `Secret<T>` (Batch A):** Making `Secret<T>` an idempotent security label (`resolve_types.spur:171`) so generic wrappers compose cleanly without double-wrapped `Secret<Secret<T>>` types is queued in **Batch A**.
> - **Constant-time equality for `Secret<String>` and scalar secrets (Batch C):** Today `stdlib::crypto::secretEq` accepts `Secret<Bytes>`. Adding constant-time `secretEq` support for `Secret<String>` and scalar secrets (or a `secretAsBytes` bridge into `Secret<Bytes>`) without adding any unwrap hatch is queued in **Batch C**.
> - **Scalar `Secret<Int>` and `guarantees alloc = 0, rc = 0` (Batch A):** Even though wrapping a scalar (`secret(42)`) is pure (`effects none`), scalar `Secret<Int>` (and other scalar `Secret<T>`) currently lowers through `MirExpressionDeepClone`/managed return in MIR and falsely trips `guarantees alloc = 0, rc = 0` (while `locks = 0, no_recursion, deterministic` pass cleanly); fixing scalar `Secret<T>` lowering is queued in **Batch A**.
> - **Compiler hygiene cleanups (Batch A):** Updating the stale 5-sink hints in `extern_standard.spur:182` and `diag/hints.spur:234` to list `fs`/`proc`, fixing the outdated arithmetic comment in `secret_flow.spur:102`, and pruning dead `withoutSecret` in `type_operations.spur:200` are queued in **Batch A**.

### Honest 4-Tier Backend Scrubbing Matrix (`backends/caps.spur`)

Compile-time information-flow isolation (blocking branches, comparisons, indexing, downgrades, and all 7 sinks) is enforced identically across **every** target during `spur check`. Physical memory zeroization after lowering depends on the target runtime architecture and is tracked explicitly as a 4-tier capability in `backends/caps.spur`:

| Scrub Tier (`backends/caps.spur`) | Targets | What Gets Zeroized Physically |
|---|---|---|
| `ScrubFull` | **LLVM Native** (`native`), **WASM** (`wasm`), **WASI** (`wasi`) *(plus `ts-dts` capability preset)* | Volatile zeroize-on-drop of **both** stack slots (`@llvm.memset.p0.*` / linear-memory zeroing) and private heap secret buffers (`spur_runtime_secret_scrub_str`, `spur_runtime_secret_scrub_bytes`, `spur_runtime_own_scrub`) on every normal exit, overwrite, early return, and trap cleanup edge |
| `ScrubStackOnly` | **C11** (`c`), **Embedded** (`embedded`) | Volatile stack-slot zeroization on exit, overwrite, and return; Embedded targets have no heap (`hasHeap = false`) |
| `ScrubBestEffort` | **Bytecode VM** (`native` VM interpreter) | Best-effort zeroing of interpreter value slots and runtime secret buffers |
| `ScrubNone` | **GPU** (`wgsl`, `glsl`, `spirv`, `msl`) | No device scrubbing emitted (`Secret<T>` is rejected in `gpu_layout` and GPU buffers/stages anyway) |

### Key Rules & Boundaries to Keep in Mind

- **`secret(...)` effect rules (`safety_call_args.spur::checkSecretWrapEffect`):**
  - `secret(42)`, `secret(true)`, `secret(point)` (scalars and plain value records) → pure (`effects none`).
  - `secret("api-key")`, `secret(rawBytes)`, and generic `secret(value)` (where `value` has an open generic type parameter `item`) → require `effects [alloc]` because the runtime may allocate a private zeroizable copy.
- **Containers — allowed values, banned keys (`container_slots.spur`, `traits.spur:101`):**
  - **Allowed:** `List<Secret<T>>`, `Queue<Secret<T>>`, `Map<K, Secret<V>>` (value position), `Array<Secret<T>, N>`, `Own<Secret<T>>`, `Option<Secret<T>>`, `Result<Secret<T>, E>`.
  - **Banned:** `Set<Secret<T>>` elements and `Map<Secret<K>, V>` keys—secrets have no structural equality or hash, because hash-table bucketing and equality probing leak secret bits.
- **`must` linearity propagation (`type_facts.spur:94`):** Wrapping a linear `must` record in `Secret<MustRecord>` preserves `must` linearity—it must still be moved via `take` and can never be dropped silently. Because `Secret<T>` cannot be unwrapped to destructure the inner `must` fields, prefer putting `Secret<T>` *inside* a `must record` whenever you need a linear lease that application code can close and destructure.
- **Zero arithmetic, logic, field access, or string interpolation on `Secret<T>`:** `Secret<Int> + Secret<Int>`, `not Secret<Bool>`, `$"value {hidden}"`, indexing into `Secret<Array<Int, 3>>`, and reading `.field` directly on `Secret<Record>` are all rejected at compile time. `Secret<T>` is an opaque envelope, not a homomorphic wrapper.
- **Foreign, global, WASM-export, and GPU bans:** Direct or nested `Secret<T>` is rejected across:
  - `export "c_sym"` C-ABI function signatures (`wellformed_layout.spur`),
  - non-crypto `extern function` signatures (`extern_standard.spur`; only audited `stdlib.crypto` `spur_std_crypto_*` externs without sink effects may accept or return `Secret<Bytes>`),
  - `global var` and `thread_local var` declarations (`wellformed_layout.spur`; long-lived ambient globals defeat scoped zeroize-on-drop),
  - `gpu_layout` records and GPU shader stages (`gpu_layout.spur`), and
  - WASM host exports (`backends/wasm/wasm_secret_exports.spur` strips functions with `Secret<T>` parameters or returns from the WASM export table).
- **Non-sink effects (`alloc` & `concurrent`) and `defer` / default arguments:** Passing `Secret<T>` to functions with `effects none`, `effects [alloc]`, or `effects [concurrent]` is allowed because data remains inside your Spur program. Conversely, passing `Secret<T>` to any of the 7 sink effects (`io`, `log`, `net`, `hw`, `ffi`, `fs`, `proc`) is rejected everywhere—including inside `defer` cleanups, closures, callbacks returning `Secret<T>`, and omitted default parameter values.

---

## 5. Quick-Reference Capability Table

### What Is Allowed vs Rejected on `Secret<T>`

| Operation / Context | Status Today | Notes |
|---|---|---|
| `secret(42)` / `secret(plainRecord)` | **Allowed (`effects none`)** | Pure stack wrapping; no heap allocation |
| `secret("text")` / `secret(bytes)` / generic `secret(t)` | **Allowed (`effects [alloc]`)** | Allocates private zeroizable buffer |
| Unwrap / cast back to `T` (`hidden as T`) | **Rejected** | Strictly one-way; zero unwrap escape hatch |
| Pass to `effects none`, `[alloc]`, `[concurrent]` | **Allowed** | Data stays inside the program |
| Pass to `io`, `log`, `net`, `hw`, `ffi`, `fs`, `proc` | **Rejected** | All 7 secret-sink effects block `Secret<T>` (direct, nested, `defer`, defaults, or callbacks returning `Secret<T>`) |
| `if`/`while`/`match` on `Secret<T>`, `0..secretCount` | **Rejected** | Prevents control-flow and loop-count leaks |
| `match` / `isSome` / `isOk` / `unwrapOr` / `try` on `Option<Secret<T>>` or `Result<Secret<T>, E>` | **Allowed** | Outer variant tag is public; inner payload stays sealed |
| Read public sibling fields on a record holding `Secret<T>` | **Allowed** | Only the secret field is sealed; whole record still blocked from sinks & `==` |
| `==`, `!=`, `<`, `<=`, `>`, `>=`, `assertEq` | **Rejected** | Rejects `Secret<T>` and any record/choice holding `Secret<T>` |
| `stdlib::crypto::secretEq(a, b)` on `Secret<Bytes>` | **Allowed (`effects [alloc]`)** | Constant-time comparison inside audited `stdlib.crypto` (`--stdlib=stdlib`) |
| Arithmetic (`+`, `-`, `*`), boolean (`and`, `not`), `$"..."` | **Rejected** | `Secret<T>` is opaque |
| Index *with* `Secret<Int>` or *into* `Secret<Array<...>>` | **Rejected** | Prevents cache-timing leaks |
| `List<Secret<T>>`, `Queue<Secret<T>>`, `Map<K, Secret<V>>`, `Array<Secret<T>, N>`, `Own<Secret<T>>` | **Allowed** | `listLength` is public; `for position in 0..listLength(xs)` works today |
| `Set<Secret<T>>`, `Map<Secret<K>, V>` | **Rejected** | Secrets have no structural equality or hash |
| `must record` holding `Secret<T>` / `Secret<MustRecord>` | **Allowed** | `Secret<MustRecord>` inherits `must` linearity (`take` required) |
| `export`, non-crypto `extern`, `global var`, `thread_local var`, `gpu_layout`, WASM host export | **Rejected** | Enforced for both direct and nested `Secret<T>` |

### Runnable Fixtures

- Working example (pure vs `[alloc]` wrapping, records with public + secret fields, public-tag `Option<Secret<Int>>` matching, `List<Secret<Int>>` public-length loop, pure/`[alloc]` helpers, and linear `must` composition): [`examples/07_secrets/good_secrets.spur`](./examples/07_secrets/good_secrets.spur)
- Rejected comparing and branching on `Secret<Int>`: [`examples/07_secrets/bad_secret_branch.spur`](./examples/07_secrets/bad_secret_branch.spur)
- Rejected passing `Secret<Int>` to an `effects [io]` sink: [`examples/07_secrets/bad_secret_sink.spur`](./examples/07_secrets/bad_secret_sink.spur)
- Rejected indexing an array with `Secret<Int>`: [`examples/07_secrets/bad_secret_index.spur`](./examples/07_secrets/bad_secret_index.spur)
