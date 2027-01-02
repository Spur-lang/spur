# Chapter 04 — Ownership, Value Semantics & Linearity

Most languages make you choose between two painful worlds: a garbage collector that pauses your program while letting hidden shared references mutate data behind your back, or manual lifetimes (`'a`, `&mut`, `Rc<RefCell<T>>`) that turn ordinary code into pointer gymnastics. Spur sidesteps that entire tradeoff with a distinct, value-first memory model: **every variable behaves like your own private copy, large collections copy in O(1) via Copy-on-Write, every mutation is visible at the call site, and resources that must never be dropped are enforced at compile time.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** "Rust without lifetimes" and **not** "Go without a GC." It is its own paradigm built around **Mutable Value Semantics (MVS)** and **structural linearity**, backed by a formally proved MVS decision kernel (`kernels/mvs.spur`) and a Lean-4-proved linear memory model (`proofs/MemoryModel/`: 44 theorems, 0 `sorry`, 0 custom axioms):

- **Zero garbage-collection pauses.** Values are freed deterministically when their scope ends (or eagerly via `*Drop` / `sharedRelease` / `memoryFree`). Nothing stops the world to trace a heap.
- **Zero lifetime annotations.** Borrowed access (`read`, `edit`) and non-escaping views (`Slice<T>`, `StrSlice`) are lexically scoped to a call or block. You never thread `'a` lifetime parameters through records or function signatures.
- **Zero hidden aliasing or spooky action at a distance.** Copying a `List`, `Map`, `Set`, `Queue`, `Pool`, `Bytes`, or `Shared` value always gives you an independent logical value. Changing one variable never silently mutates another variable across your codebase.
- **Visible mutation at every call site.** Reading a Spur function call tells you immediately what can change and what is moved: plain arguments are read-only, `edit x` mutates `x` in place, and `take x` moves ownership of `x` into the callee.
- **Unforgettable cleanup and error handling.** Linear `must` types make it a compile error to lose a file handle, lock, or raw buffer on *any* code path (including early returns and failed `try`). And every `Result<T, E>` carries a mandatory handling obligation so errors can never be silently ignored.

---

## 2. Simple Mental Model

Keep these six everyday analogies in mind and Spur's entire ownership model becomes second nature:

1. **Every variable is your own private notebook — with instant Copy-on-Write photocopying.**
   When you write `let snapshot = items` or `var copy = items`, Spur does **not** let two variables scribble on the same page. For heap collections (`List`, `Map`, `Set`, `Queue`, `Pool`, `Bytes`), copying is **O(1)**—both variables share the same backing pages behind the scenes until one of them actually writes. The instant a shared copy is mutated, Spur photocopies just that buffer (Copy-on-Write); if nobody else holds a copy (`rc == 1`), it edits in place with zero extra allocation.

2. **`var` vs `edit` — local notebook vs letting a helper write in yours.**
   These two keywords have one clean, unmistakable job each:
   ```spur
   var total = 10               -- `var`: MY local variable can change.
   addPoints(edit total, 5)     -- `edit`: let this function change MY variable in place
                                --         (visible right at the call site!).
   -- Contrast:
   let frozen = 10              -- `let`: read-only forever.
   showPoints(frozen)           -- `read` (default): callee can look, never modify.
   ```
   A third mode, **`take`**, hands the whole notebook over permanently—after `close(take lease)`, the caller's `lease` variable is spent and cannot be used again.

3. **No two `edit` pens on the same page at once (disjoint fields allowed).**
   A call like `transfer(edit a, edit a, 10)` is rejected because two `edit` parameters would overlap on `a`. Passing two *separate* fields of the same record—`transfer(edit wallet.checking, edit wallet.savings, 10)`—is completely legal because their paths do not overlap.

4. **`must` = a coat-check ticket you cannot lose.**
   Marking a record `must record Lease` attaches a compile-time obligation: on *every* normal exit path (fallthrough, `if`/`else`, `match`, early `return`, `break`, `continue`, or failed `try`), the value must be explicitly handed off (`take`), returned, destructured with `let Lease(...) = take lease`, or unconditionally closed in a `defer`.

5. **`Result<T, E>` = a sealed envelope you must open or explicitly dismiss.**
   Every `Result<T, E>` must be handled (`match`, `if let`, `try`, `unwrapOr`, `return`, or stored in a structure) or explicitly dismissed with `ignoreResult(r)`. Unlike `must`, a plain `Result<Int, String>` stays freely copyable and inspectable (`isOk`/`isErr`)—while `ignoreResult` still refuses to throw away a `Result` if *either* `Ok` or `Err` holds a `must` value.

6. **Right tool for the shape of your data:**
   - **`List` / `Map` / `Set` / `Queue` / `Bytes`** — everyday O(1) CoW collections.
   - **`Pool<T>` + `Id<T>`** — safe generational arena for graphs, scenes, and entity tables without pointer cycles or dangling references (also O(1) CoW!).
   - **`Own<T>`** — unique heap box for recursive types like trees and linked lists (deep-copies on copy, so creating or copying `Own<T>` requires `effects [alloc]`).
   - **`Shared<T>`** — explicit O(1) CoW box for large records you snapshot frequently (**note:** despite its current name, `Shared<T>` is isolated Copy-on-Write—*not* shared mutable state—and is queued to be renamed `Cow<T>`).
   - **`Memory<item>` + `EmptySlot<item>`** — linear, zero-GC raw buffers for systems code, allocators, and FFI bridges.

---

## 3. How to Use It

### `var`, `edit`, and Disjoint Sibling Fields

Use `var` for a mutable local variable and `edit` at both the function signature and the call site when a function updates a caller's place in place. Disjoint sibling fields of the same record can be passed as separate `edit` arguments in the same call:

```spur
record Account
  balance: Int
end

record Wallet
  checking: Account
  savings: Account
end

function transfer(edit source: Account, edit target: Account, amount: Int)
do
  source.balance = source.balance - amount
  target.balance = target.balance + amount
end

function rebalance() returns Int
do
  var wallet = Wallet(checking: Account(balance: 100), savings: Account(balance: 50))
  transfer(edit wallet.checking, edit wallet.savings, 25)
  return wallet.savings.balance
end
```

### O(1) Copy-on-Write Isolation on Containers

Assigning a collection to another variable creates an independent logical value in O(1). Mutating `items` never affects `snapshot`, and mutating a `var copy` never affects `items`:

```spur
function cowSnapshotDemo() returns Int effects [alloc]
do
  var items: List<Int> = [10, 20]
  let snapshot = items
  var copy = items
  listPush(edit items, 30)
  listSet(edit copy, 0, 99)
  -- `snapshot` is still `[10, 20]`, `items` is `[10, 20, 30]`, `copy` is `[99, 20]`.
  return listLength(snapshot) + listLength(items) + listGet(copy, 0)
end
```

Because plain assignment is already O(1) CoW (and needs no `[alloc]` effect), you never need defensive `.clone()` calls.

### Moving Ownership with `take`

Use `take` to move a whole variable into a callee without leaving a live copy behind. When you want to mutate a value moved in through a `take` parameter, move it into a local `var` in zero copies (`var local = take items`):

```spur
function appendTagged(take items: List<Int>, extra: Int) returns List<Int> effects [alloc]
do
  var local = take items
  listPush(edit local, extra)
  return local
end

function buildHistory() returns Int effects [alloc]
do
  let seed: List<Int> = [1, 2]
  let updated = appendTagged(take seed, 3)
  -- `seed` is now moved and cannot be read again.
  return listLength(updated)
end
```

### Generational Arenas with `Pool<T>` and `Id<T>`

For graphs, ASTs, or entity tables where nodes reference each other by handle, store values in a `Pool<T>` and keep lightweight `Id<T>` handles. `Pool<T>` uses generational handles (so freeing a slot invalidates old `Id<T>`s) and participates in the exact same O(1) CoW isolation as `List<T>`:

```spur
function arenaDemo() returns Bool effects [alloc]
do
  var arena: Pool<Int> = poolNew()
  let first = poolAlloc(edit arena, 100)
  let second = poolAlloc(edit arena, 200)
  let snapshot = arena
  let _ = poolSet(edit arena, first, 150)
  let freed = poolFree(edit arena, second)
  return freed and poolGet(arena, first) == 150 and not poolIsLive(arena, second) and poolGet(snapshot, second) == 200
end
```

### Recursive Data with `Own<T>`

A `record` or `choice` cannot contain itself directly by value (that would have infinite size). Wrap the recursive child in `Own<T>` with `own(...)` and inspect it with `unbox(...)`. Reading through `unbox(...)` is pure (`effects none`), while constructing `own(...)` or copying a value containing `Own<T>` deep-copies the heap box and requires `effects [alloc]`:

```spur
choice IntChain
  EmptyChain
  Link(head: Int, tail: Own<IntChain>)
end

function sumChain(chain: IntChain) returns Int
do
  return match chain
    case EmptyChain
      0
    case Link(head, tail)
      head + sumChain(unbox(tail))
  end
end

function buildChain() returns IntChain effects [alloc]
do
  return Link(head: 10, tail: own(Link(head: 20, tail: own(EmptyChain))))
end
```

### Explicit O(1) CoW Boxing for Large Records (`Shared<T>`)

Ordinary records copy inline field-by-field. When you have a large record that you pass around or snapshot frequently, wrap it in `Shared<T>` *(queued to be renamed `Cow<T>`)* so copies share one refcounted allocation in O(1) and `sharedSwap` detaches automatically on write:

```spur
record Config
  retries: Int
  timeoutMs: Int
end

function configSnapshotDemo() returns Bool effects [alloc]
do
  let initial = Config(retries: 3, timeoutMs: 500)
  var live = sharedNew<Config>(take initial)
  let saved = live
  let next = Config(retries: 5, timeoutMs: 1_000)
  let previous = sharedSwap(edit live, take next)
  let ok = previous.retries == 3 and sharedRead(saved).retries == 3 and sharedRead(live).retries == 5
  sharedRelease(take live)
  sharedRelease(take saved)
  return ok
end
```

### Linear Resources with `must record` and `defer`

A `must record` represents a resource that must be explicitly consumed—such as a file handle, lock, or transaction token. Consume it by passing `take` to a closing function, returning it, destructuring it with `let Name(...) = take value`, or scheduling an unconditional `defer`:

```spur
must record FileLease
  handle: Int
end

function closeLease(take lease: FileLease, edit closedLog: List<Int>) effects [alloc]
do
  let FileLease(handle) = take lease
  listPush(edit closedLog, handle)
end

function readWithLease(handle: Int, edit closedLog: List<Int>) returns Int effects [alloc]
do
  let lease = FileLease(handle:)
  defer closeLease(take lease, edit closedLog)
  return lease.handle * 2
end
```

Inside `readWithLease`, `lease` remains readable (`lease.handle`) during the function body, and `defer` guarantees `closeLease(take lease, edit closedLog)` runs on exit—even if an early `return` or failed `try` fires first.

### Mandatory `Result<T, E>` Handling

Every `Result<T, E>` must be handled before leaving scope—using `try`, `match`, `if let`, `unwrapOr`, `return`, storing it in a container/record, or explicitly dismissing a non-linear `Result` with `ignoreResult(...)`:

```spur
function parsePositive(raw: Int) returns Result<Int, String>
do
  if raw <= 0
    return Err("must be positive")
  end
  return Ok(raw)
end

function doublePositive(raw: Int) returns Result<Int, String>
do
  let value = try parsePositive(raw)
  return Ok(value * 2)
end

function handleResults() returns Int
do
  ignoreResult(parsePositive(-1))
  return unwrapOr(doublePositive(21), 0)
end
```

### Linear Raw Buffers (`Memory<item>` & `EmptySlot<item>`)

For systems code that needs zero-GC linear buffers without container overhead, `Memory<item>` is a built-in linear `must` buffer allocated with `memoryAllocate<T>(cap)` and freed with `memoryFree(take mem)`. You can even lend a single element slot as a linear `EmptySlot<item>` via `slotLend` and return it with `slotReturn`:

```spur
function bufferRoundTrip() returns Int64 effects [alloc]
do
  match memoryAllocate<Int64>(4)
    case None
      return 0
    case Some(rawMem)
      var mem = take rawMem
      let value: Int64 = 42
      memoryWrite(edit mem, 0, take value)
      let slot: EmptySlot<Int64> = slotLend(edit mem, 1)
      slotReturn(take slot, edit mem)
      let loaded = memoryRead(mem, 0)
      memoryFree(take mem)
      return loaded
  end
end
```

*(Complete runnable example exercising `var`/`edit`, disjoint fields, CoW `List` & `Pool`, `Own<T>`, `Shared<T>`, `must record` + `defer`, and `Result<T, E>`: [`examples/04_ownership/good_ownership.spur`](./examples/04_ownership/good_ownership.spur).)*

---

### Won't Compile (By Design)

**1. Overlapping `edit` arguments** — MVS aliasing error (see [`bad_edit_alias.spur`](./examples/04_ownership/bad_edit_alias.spur)):

```spur
record Account
  balance: Int
end

function transfer(edit source: Account, edit target: Account, amount: Int)
do
  source.balance = source.balance - amount
  target.balance = target.balance + amount
end

-- Won't compile: `account` cannot be passed to two `edit` parameters in the same call.
function broken() returns Int
do
  var account = Account(balance: 100)
  transfer(edit account, edit account, 1)
  return account.balance
end
```

Passing `edit account` alongside a `read` of `account` (or `edit wallet.checking` alongside `read wallet`) is rejected by the exact same prefix-overlap rule.

**2. Dropping an unconsumed `must record`** — linearity error (see [`bad_linear_leak.spur`](./examples/04_ownership/bad_linear_leak.spur)):

```spur
must record Lease
  id: Int
end

-- Won't compile: linear `must` value `lease` is not consumed before scope exit.
function leak() returns Int
do
  let lease = Lease(id: 7)
  return lease.id
end
```

Consuming a `must` value on only *one* branch of an `if`/`else` or `match` is also rejected at compile time.

**3. Silently ignoring a `Result<T, E>`** — unhandled-result error (see [`bad_ignored_result.spur`](./examples/04_ownership/bad_ignored_result.spur)):

```spur
function save(value: Int) returns Result<Int, String>
do
  return Ok(value)
end

-- Won't compile: `Result<Int, String>` cannot be discarded without handling or `ignoreResult`.
function broken() returns Int
do
  save(42)
  return 0
end
```

Writing `let _ = save(42)` or discarding `isOk(save(42))` is also rejected—`isOk(r)` and `isErr(r)` inspect a bound `Result` without discharging its obligation. And `ignoreResult(r)` is rejected whenever *either* the `Ok` or `Err` payload contains a linear `must` type.

**4. Mutating a `let` or `read` binding** — immutability error:

```spur
-- Won't compile: `items` is a `read` parameter (and `let` locals follow the same rule).
function brokenPush(items: List<Int>) effects [alloc]
do
  listPush(edit items, 1)
end
```

If a function needs a private scratch copy to mutate, bind `var local = items` (O(1) CoW copy); if it should mutate the caller's list, declare `edit items: List<Int>`.

---

## 4. Good to Know & Edge Cases

> [!NOTE]
> **Queued consistency cleanups not yet shipped in today's compiler:** All working snippets in this chapter compile as-is today. The following cleanups are queued for upcoming compiler cleanup batches:
> - **`Shared<T>` → `Cow<T>` (and cleaner boxing builtins):** Renaming `Shared<T>` to `Cow<T>` (so nobody mistakes it for shared mutable state), dropping the redundant `sharedDetach` builtin (`sharedSwap` already detaches automatically), relaxing `sharedNew` generic/`take` quirks, and aligning `own`/`unbox` with normal strict call-site mode rules are queued.
> - **Explicit `must choice`:** Today, a plain `choice` becomes implicitly linear if any variant holds a `must` type. Requiring an explicit `must choice` keyword on any choice with a linear payload (matching `must record`) is queued.
> - **Read-only `take` parameters (Option 5A):** Today's checker treats a `take` parameter as directly mutable inside the callee; aligning it with the already-proved `kernels/mvs.spur` (`OwnershipTake`) so `take` parameters are read-only like `let` is queued. Write `var local = take param` today whenever you mutate a moved-in parameter—it is zero-copy, compiles cleanly today, and stays 100% future-proof.
> - **`memoryAt(edit mem, i)` replacing `edit mem.at(i)`:** Today, `edit mem.at(i)` is the single temporary exception where `.` syntax participates in a mutable `edit` call argument. Replacing it with free function `memoryAt(edit mem, i)` (matching `asEditSlice`/`subSliceEdit`) so `.` stays 100% read-only everywhere is queued.
> - **Compile-time `EmptySlot<item>` origin tracking:** Today `slotReturn(take slot, edit mem)` checks element types but not that `mem` is the exact `Memory` variable that lent `slot`. Static origin tracking (matching `Slice` origin tracking) is queued.
> - **Lifting the `List<Pool<T>>` ban & `poolGet` trap code:** Today containers reject storing `Pool<T>` handles (`container_slots.spur`), and looking up a stale `Id<T>` with `poolGet` traps `Overflow` (`1`). Verifying `Pool<T>` container CoW hooks to lift that ban and aligning stale-`Id<T>` `poolGet` to trap `Bounds` (`5`) are queued.
> - **Dropping `*Clone` builtins & legacy untyped handles:** Prefer plain `var copy = xs` (already O(1) CoW without `[alloc]`) over `listClone`/`mapClone`/`setClone`/`queueClone`/`sharedClone`, which are queued for removal (while `*Drop` and `sharedRelease` stay for eager memory release). Always annotate empty container constructors (`var xs: List<Int> = listNew()`); cutting the legacy untyped-`Int` handle fallback (`planLegacy`) is queued.

- **`Own<T>` deep-copies on copy and requires `effects [alloc]`.** Unlike `List`/`Map`/`Shared` (which copy in O(1) via refcounted CoW), `Own<T>` is a uniquely owned heap box. Reading through `unbox(box)` is pure, but copying a variable holding `Own<T>` allocates a deep clone and requires `effects [alloc]`.
- **Call-site `take` rule and the 5 temporary-keeping builtins.** Every `take` parameter unconditionally requires `take` at the call site—including `listDrop(take xs)`, `sharedNew(take val)`, `memoryFree(take mem)`, and `let Lease(id) = take lease`. Separately, five builtins (`own`, `unbox`, `secret`, `okOr`, `withContext`) declare a `read` first parameter with `traitKeepsTemporary` so they accept either a plain/temporary expression or an optional `take` (`own`/`unbox` are queued to align with normal strict mode rules).
- **Heap vs. Foreign `Memory<item>` origins.** `memoryAllocate` creates heap-owned memory that must be released with `memoryFree(take mem)` (for copyable non-`must` elements) and supports `memoryReallocate`. Foreign views created via `unsafe do memoryFromAddress<T>(addr, cap) end` carry a statically tracked foreign origin (preserved across `memorySwap`): calling `memoryFree` or `memoryReallocate` on foreign memory is a compile-time error—discharge foreign memory with `unsafe do memoryForget(take mem) end` instead.
- **Borrowed views (`Slice<T>`, `StrSlice`) never escape.** Views created with `asSlice`, `asEditSlice`, `subSlice`, `subSliceEdit`, or `asStrSlice` cannot be returned from a function or stored in records, choices, or containers; `asEditSlice` and `subSliceEdit` must be passed directly to an `edit` parameter.
- **Closures use Option A value captures.** Closures capture outer variables as immutable value snapshots (or move ownership with `take`, yielding a linear `FnOnce` when linear). Hidden mutable environment captures are forbidden—mutate outer state via loops or explicit `edit` closure parameters.
- **Linearity and containers / channels / loops.** Heap containers (`List`, `Map`, `Set`, `Queue`, `Pool`) and v1 buffered channels (`ChannelSender<T>`, `ChannelReceiver<T>`) reject `must` payloads so dropping a container or closing a channel can never silently lose a linear resource (transfer `must` values between fibers via `spawn(edit s, take x)`). Outer linear bindings also cannot be consumed inside a loop body.
- **Trap boundary for `must` types.** Spur guarantees linear `must` consumption across every *normal* completion path. Terminal runtime traps (`Overflow`, `DivZero`, `Cast`, `Contract`, `Bounds`, `Assert`) abort user-level protocol obligations while the runtime still performs defined memory cleanup, secret zeroization, and structured fiber-scope cancellation.
- **Refcounts are an implementation detail.** Diagnostic refcount helpers (`listRefCount`, `mapRefCount`, `sharedIsUnique`, etc.) are gated out of ordinary user namespaces so code depends only on logical value semantics, never physical refcount values.

---

## 5. Quick-Reference Capability Table

### Bindings & Parameter Modes

| Syntax | Role | Key Rules |
|---|---|---|
| `let x = expr` | Immutable local binding | Read-only forever; mutating or passing `edit x` is a compile error |
| `var x = expr` | Mutable local binding | Can be reassigned (`x = ...`) or passed as `edit x` |
| `read p: T` *(default)* | Immutable parameter view | Callee can read or make an independent O(1) CoW copy (`var c = p`), never mutate caller state |
| `edit p: T` | Exclusive mutable borrow | Must appear at both signature and call site (`edit place`); disjoint sibling fields allowed; overlapping paths rejected |
| `take p: T` | Move ownership | Must appear at both signature and call site (`take <var>` for a whole local variable or `take <temp_expr>` for a temporary call expression; partial field moves like `take rec.field` are forbidden); invalidates caller binding; use `var local = take p` to mutate inside callee |

### Value, Container, Arena & Linear Types

| Type | Semantics | Copy Cost | Key Operations & Notes |
|---|---|---|---|
| `List<T>`, `Map<K, V>`, `Set<T>`, `Queue<T>`, `Bytes` | O(1) CoW value containers | O(1) snapshot; O(n) detach only on shared write | `*New`, `*Push`/`*Set`/`*Insert`, `*Get`, `*Drop` (eager release); `effects [alloc]` on creation/mutation |
| `Pool<T>` & `Id<T>` | Generational arena + typed handle (O(1) CoW) | O(1) snapshot | `poolNew`, `poolNewBounded`, `poolAlloc`, `poolGet`, `poolSet`, `poolFree`, `poolIsLive`, `poolLength`, `poolCapacity`, `poolDrop` |
| `Own<T>` | Unique heap box for recursive types | Deep clone (`effects [alloc]`) | `own(v)` (`effects [alloc]`), `unbox(b)` (pure peek); automatic drop on scope exit |
| `Shared<T>` *(→ `Cow<T>`)* | Explicit O(1) CoW box for large records | O(1) refcount retain | `sharedNew<T>(take v)`, `sharedRead(s)`, `sharedSwap(edit s, take next)`, `sharedRelease(take s)`; rejects `must` payloads |
| `Slice<T>`, `StrSlice` | Non-escaping borrowed view | Borrowed (lexical scope) | `asSlice`, `asEditSlice`, `subSlice`, `subSliceEdit`, `sliceGet`, `sliceSet`, `asStrSlice`; cannot be returned or stored |
| `must record Name` | User-defined linear resource | Non-copyable (move-only) | Must be consumed on every normal path (`take`, `return`, `let Name(...) = take x`, or unconditional `defer`) |
| `Memory<item>` & `EmptySlot<item>` | Linear zero-GC raw buffer & lent slot | Non-copyable (move-only) | `memoryAllocate`, `memoryRead`, `memoryWrite`, `memoryTake`, `memorySwap`, `memoryFree`, `slotLend`, `slotReturn`; foreign memory from `memoryFromAddress` uses `memoryForget` |
| `Result<T, E>` | Must-handle outcome (copyable unless payload is `must`) | Copyable (unless `must` inside) | Discharge via `match`, `if let`, `try`, `unwrapOr`, `return`, storing, or `ignoreResult(r)` (banned if `Ok` or `Err` is `must`) |

### Runnable Fixtures

- Working example: [`examples/04_ownership/good_ownership.spur`](./examples/04_ownership/good_ownership.spur)
- Rejected overlapping `edit` arguments: [`examples/04_ownership/bad_edit_alias.spur`](./examples/04_ownership/bad_edit_alias.spur)
- Rejected unconsumed `must record`: [`examples/04_ownership/bad_linear_leak.spur`](./examples/04_ownership/bad_linear_leak.spur)
- Rejected unhandled `Result<Int, String>`: [`examples/04_ownership/bad_ignored_result.spur`](./examples/04_ownership/bad_ignored_result.spur)
