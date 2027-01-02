# Chapter 09 — Structured Concurrency (Fibers & Channels)

Most languages force an exhausting tradeoff when you want concurrent code: either split your entire codebase in half with `async`/`await` function coloring and fight `Send`/`Sync`/`Pin` trait puzzles, or launch detached background goroutines/threads backed by a garbage collector and hope nothing races, leaks, or flakes in CI. Spur takes a distinct path: **structured, stackful M:N fibers built directly on Spur's value-first memory model—with zero `async`/`await` coloring, zero `Send`/`Sync` trait boilerplate, zero garbage collector, zero leaked background tasks, zero data races, and deterministic single-seed simulation (`spur test --simulate --seed N`) running the exact same concurrent code.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** Rust's `async`/future-polling state machine, **not** Go's garbage-collected fire-and-forget goroutines, and **not** C/C++'s raw lock-and-pray OS threads. Concurrency falls straight out of Spur's ownership and effect system instead of bolting a second dialect on top of the language:

- **Zero function coloring (`async`/`await` does not exist).** Spur uses stackful M:N fibers, so ordinary functions suspend transparently across `select`, channel waits, and `fiberYield()`. You declare `effects [concurrent]` in the signature just like any other capability—no separate sync vs. async versions of every helper or stdlib function.
- **Zero `Send`/`Sync` trait boilerplate—and zero data races.** Because Spur values use O(1) Copy-on-Write snapshots with no shared mutable references, a fiber reading an outer `List<Int>`, `Map`, `String`, or record gets an immutable snapshot automatically—no mutexes, no trait bounds, no race conditions. When a fiber needs exclusive ownership to mutate a value in place or hold a linear `must` resource, you hand it over explicitly with `take`.
- **Zero leaked background tasks.** Every `spawn` belongs to a lexical `scope s do ... end`. Leaving the scope—normally, via `return`, via failed `try`, or via a runtime trap—cancels and waits for every child fiber before control continues. There is no detached background task that quietly outlives your function.
- **One codebase for real M:N threads *and* deterministic simulation.** Compile with LLVM Native and your fibers run on an M:N work-stealing scheduler across CPU cores. Run the exact same file with `spur test --simulate --seed 42` on the VM and the scheduler, channel wakeup order, `select` tie-breaking, and virtual timers (`after(ms)`) replay deterministically from a single seed—turning once-a-month Heisenbugs into reproducible unit tests.

---

## 2. Simple Mental Model

Picture **a team manager running a sprint, typed conveyor belts, and a kitchen timer**:

1. **`scope s do ... end` = a team manager running a sprint in a conference room.**
   Every teammate (`spawn`) works inside the sprint `s`. Nobody locks up and leaves the room until every teammate finishes their task. If the manager hits a showstopper (a runtime trap or `scopeCancel(edit s)`), the manager calls off the sprint, waits for every teammate to clean up and walk out, and only then exits the room.
2. **`spawn(edit s, take x) do ... end` = assigning a task to a teammate.**
   - Anything the teammate **only reads** from the surrounding room (`shared`, `config`, `limit`) does not need to be listed in `spawn(...)`—the teammate automatically receives an O(1) read-only photocopy (CoW snapshot). Neither side can stomp on the other's data.
   - Anything the teammate **owns or mutates** (`take tx`, `take batch`) is handed across the table explicitly with `take`. The manager can no longer touch it, and the teammate can rebind it as a mutable `var local = take batch` with zero extra copy.
3. **Channels (`ChannelSender<item>` / `ChannelReceiver<item>`) = typed conveyor belts.**
   One or more senders place values onto the belt (`ChannelSender<T>`, cloneable via `senderClone`); a single receiver pulls them off in strict FIFO order (`ChannelReceiver<T>`). A capacity of `0` is a direct hand-to-hand pass; a capacity `N > 0` is a bounded belt that applies backpressure when full. Both ends are linear `must record`s (`stdlib::concurrent`), so the compiler makes sure every belt is cleanly closed (`closeSender` / `closeReceiver` / `closeChannel`).
4. **`select` = watching the conveyor belts alongside a kitchen timer and a fire alarm.**
   A `select` statement waits on any combination of:
   - `case recv(edit rx) => value` — a value arrives on a conveyor belt (`=> value` is optional),
   - `case send(edit tx, value)` (or `case send(edit tx, take value)`) — room opens up to put a value on a belt,
   - `case after(ms)` — the kitchen timer goes off after `ms` milliseconds,
   - `case cancelled` — the sprint's fire alarm went off (`scopeCancel` or a sibling trap),
   - `case closed` — all belts in this `select` have shut down and drained.
   Exactly one arm runs; if multiple arms are ready at the same instant, `select` picks fairly/randomly among them.

---

## 3. How to Use It

> [!TIP]
> **Using `stdlib::concurrent`:** `scope`, `spawn`, `select`, and `Scope` are built into the language, while `ChannelPair<item>`, `ChannelSender<item>`, `ChannelReceiver<item>`, `ChannelError`, `channelNew<item>`, `sendInt`/`receiveInt`, `closeSender`, `closeReceiver`, and `scopeCancel` live in `stdlib::concurrent`. Pass `--stdlib=stdlib` when checking or running code that imports `use stdlib::concurrent`:
> ```text
> spur check --stdlib=stdlib docs/language/examples/09_concurrency/good_concurrency.spur
> spur test --stdlib=stdlib docs/language/examples/09_concurrency/good_concurrency.spur
> ```

### First `scope`, `spawn`, O(1) Snapshots & `take` Moves

Unmentioned outer locals (`shared`) are captured automatically as O(1) CoW read-only snapshots. Values you want to hand over exclusively—such as a linear `ChannelSender<Int>` or a `List<Int>` the fiber will mutate—are passed with mandatory `take`:

```spur
namespace examples.sprint
  use stdlib::concurrent

  function sumList(values: List<Int>) returns Int
  do
    var total = 0
    for index in 0..listLength(values)
      total = total + listGet(values, index)
    end
    return total
  end

  test "snapshot read and take move inside scope" effects [alloc, concurrent]
  do
    var shared: List<Int> = listNew()
    listPush(edit shared, 2)
    listPush(edit shared, 3)
    listPush(edit shared, 5)

    var batch: List<Int> = listNew()
    listPush(edit batch, 10)
    listPush(edit batch, 20)

    let pair = channelNew<Int>(2)
    let ChannelPair(sender, receiver) = take pair
    var tx = take sender
    var rx = take receiver

    var workerSum = 0
    scope sprint do
      var snapshotTx = senderClone(edit tx)
      spawn(edit sprint, take snapshotTx) do
        var sender = take snapshotTx
        -- Reads `shared` via O(1) CoW snapshot: zero locks, zero data races.
        let total = sumList(shared)
        select
          case send(edit sender, total)
        end
        closeSender(take sender)
      end

      spawn(edit sprint, take tx, take batch) do
        var sender = take tx
        -- Canonical zero-copy rebinding (`var local = take batch`) to mutate inside a fiber.
        var local = take batch
        listPush(edit local, 30)
        select
          case send(edit sender, sumList(local))
        end
        closeSender(take sender)
      end

      var open = true
      while open
        select
          case recv(edit rx) => partial
            workerSum = workerSum + partial
          case closed
            open = false
        end
      end
    end
    closeReceiver(take rx)
    assertEq(workerSum, 70)
    assertEq(listLength(shared), 3)
  end
end
```

Notice two subtle wins here:
- `var local = take batch` mutates `batch`'s buffer in place with **zero copy** (the fiber is its sole owner), and it matches Spur's uniform rule that mutating *any* variable always requires `var` or `edit`.
- Once both worker fibers call `closeSender(take sender)`, all senders are closed and the receiver's `while open` loop terminates cleanly on `case closed`—guaranteed before `scope sprint` returns.

### Convenience Channel Helpers (`channelNew<Int>`, `sendInt`, `receiveInt`)

When you do not need multi-way `select` multiplexing, `stdlib::concurrent` provides `Result`-returning send/receive helpers (`sendInt`/`receiveInt`, `sendText`/`receiveText`, `sendBytes`/`receiveBytes`) built directly on `select`:

```spur
    let pair = channelNew<Int>(2)
    let ChannelPair(sender, receiver) = take pair
    var tx = take sender
    var rx = take receiver

    assertEq(sendInt(edit tx, 10), Ok())
    assertEq(sendInt(edit tx, 25), Ok())
    assertEq(receiveInt(edit rx), Ok(10))
    assertEq(receiveInt(edit rx), Ok(25))

    closeSender(take tx)
    assertEq(receiveInt(edit rx), Err(ChannelError::ChannelClosed))
    closeReceiver(take rx)
```

For arbitrary record, choice, or `List<T>` messages, create `channelNew<MyRecord>(capacity)` and send/receive directly with `select` `case send(edit tx, value)` / `case recv(edit rx) => value`. (Generic `channelSend<item>`/`channelRecv<item>` convenience helpers are queued in Batch B—see the note in §4.)

### Timeouts (`after`) & Cooperative Cancellation (`scopeCancel`, `cancelled`)

Pair channel arms with `case after(ms)` for deadlines and `case cancelled` for clean shutdown when a scope is cancelled via `scopeCancel(edit group)`:

```spur
    let pair = channelNew<Int>(0)
    let ChannelPair(sender, receiver) = take pair
    var tx = take sender
    var rx = take receiver

    var timedOut = false
    select
      case recv(edit rx) => _
        timedOut = false
      case after(5)
        timedOut = true
    end
    assert(timedOut)
    closeSender(take tx)
    closeReceiver(take rx)

    var sawCancelled = false
    scope cancelGroup do
      scopeCancel(edit cancelGroup)
      assert(fiberIsCancelled())
      select
        case after(1000)
          sawCancelled = false
        case cancelled
          sawCancelled = true
      end
    end
    assert(sawCancelled)
    assert(not fiberIsCancelled())
```

Cancellation is scoped strictly to `cancelGroup` and its children: the moment `scope cancelGroup` finishes, `fiberIsCancelled()` is `false` again in the caller.

### Passing `edit s: Scope` to Helpers & Nested Scopes

A `Scope` can never be copied, stored in a record, moved with `take`, or returned—but you *can* pass it temporarily as `edit group: Scope` to helper functions, and an inner fiber can spawn into an enclosing outer scope that is guaranteed to outlive it:

```spur
  function launchSend(edit group: Scope, take tx: ChannelSender<Int>, value: Int)
    effects [concurrent]
  do
    spawn(edit group, take tx) do
      var sender = take tx
      select
        case send(edit sender, value)
      end
      closeSender(take sender)
    end
  end
```

Inside nested scopes:

```spur
    scope outer do
      scope inner do
        spawn(edit inner, take tx) do
          -- Allowed: `outer` lexically encloses `inner`, so `outer` outlives this fiber.
          spawn(edit outer, take tx) do
            var sender = take tx
            select
              case send(edit sender, 8)
            end
            closeSender(take sender)
          end
        end
      end
    end
```

The reverse—an `outer` fiber trying to spawn into `inner`—is rejected at compile time because `inner` may exit while the `outer` fiber is still running (`safety_fibers.spur::capturedScope`).

### Deterministic Simulation Testing (`--simulate --seed N`)

Run the exact same concurrent tests on the native M:N runtime, the VM, or the seeded deterministic simulator:

```text
spur test --stdlib=stdlib docs/language/examples/09_concurrency/good_concurrency.spur
spur test --native --stdlib=stdlib docs/language/examples/09_concurrency/good_concurrency.spur
spur test --simulate --seed 42 --stdlib=stdlib docs/language/examples/09_concurrency/good_concurrency.spur
```

Under `--simulate --seed N`, fiber scheduling, `select` tie-breaking, and `after(ms)` virtual timers are driven purely by the seed—if seed `42` triggers a bug, re-running with `--seed 42` reproduces the exact schedule every time.

---

### Won't Compile (By Design)

**1. Mutating an outer `var` from inside `spawn`** — data races are impossible by construction (see [`bad_spawn_mutate_outer.spur`](./examples/09_concurrency/bad_spawn_mutate_outer.spur)):

```spur
-- Won't compile: a fiber cannot mutate an outer `var` belonging to the code around `spawn`.
function badMutateOuter() returns Int effects [concurrent]
do
  var counter = 0
  scope s do
    spawn(edit s) do
      counter = counter + 1
    end
  end
  return counter
end
```

**2. Using `scope`, `spawn`, or `select` without `effects [concurrent]`** — concurrency is an explicit, compiler-tracked effect (see [`bad_scope_missing_effect.spur`](./examples/09_concurrency/bad_scope_missing_effect.spur)):

```spur
-- Won't compile: `scope` requires `effects [concurrent]`.
function badMissingEffect() returns Int
do
  var total = 1
  scope s do
    total = total + 1
  end
  return total
end
```

**3. Passing an extra variable to `spawn` without `take`** — `take` is mandatory on every argument after `edit s`; read-only captures need no mention at all (see [`bad_spawn_missing_take.spur`](./examples/09_concurrency/bad_spawn_missing_take.spur)):

```spur
-- Won't compile: every variable after `edit s` in `spawn(...)` requires `take`.
function badMissingTake() effects [concurrent]
do
  let value = 42
  scope s do
    spawn(edit s, value) do
      assertEq(value, 42)
    end
  end
end
```

**4. Sending linear `must` records over v1 buffered channels, or capturing borrowed `Slice` views in fibers:**
- `ChannelSender<MustRecord>`, `ChannelReceiver<MustRecord>`, and `ChannelPair<MustRecord>` are rejected in v1 (`stmt_fibers.spur:205-209`, `mvs_targets.spur:210`) because closing a receiver drops queued messages without discharging `must` obligations. Transfer linear `must` values between fibers via `spawn(edit s, take lease)` instead.
- Non-escaping stack views (`Slice<T>`, `StrSlice`) cannot escape into a `spawn` body (`closure_escape.spur:124`) or channel.

---

## 4. Good to Know & Edge Cases

### Target Support Matrix (`backends/caps.spur`)

`supportsFeature(id, FeatureFibers)` and `executionKind(id)` in `backends/caps.spur` define exact target support across all backends:

| Target | `FeatureFibers` | Runtime Model |
|---|---|---|
| **LLVM Native (`TargetLlvm`)** | **Supported** | M:N work-stealing stackful fibers over native OS worker threads + atomic CoW promotion |
| **VM (`TargetVm`)** | **Supported** | Cooperative fiber scheduler + seeded deterministic simulator (`spur test --simulate --seed N`) |
| **WASM (`TargetWasm`)** | **Supported** | Lowered to `spur_fiber_run` + WebAssembly JSPI async bridge (`backends/wasm/async_fibers.spur`) |
| **WASI (`TargetWasi`)** | Unsupported | Rejected (`FeatureFibers == false`) |
| **C11 (`TargetC11`)** | Unsupported | Rejected (`FeatureFibers == false`) |
| **Embedded / PLC (`TargetEmbedded`)** | Unsupported | Rejected (`FeatureFibers == false`; only `effects none` and `effects [hw]` allowed) |
| **GPU (`wgsl`, `glsl`, `spirv`, `msl`)** | Unsupported | Rejected (`FeatureFibers == false`; `effects none` only) |

### Cancellation, Traps, Ordering & Channel Rules

- **Scope exit order:** When a `scope s do ... end` exits, its body's `defer` statements run first, then the scope waits for every spawned child fiber to finish, and finally any outer `defer` statements run.
- **Trap propagation precedence (`tests/fibers/traps.spur.fixture`):**
  - If the scope body traps or exits via a failed `try`, the scope cancels all child fibers, waits for them to finish, and propagates the parent's trap (a parent's own trap wins over any child trap).
  - If a child fiber traps, the scope cancels all sibling fibers, waits for them to finish, and propagates the child's trap into the parent scope. If two children trap, the first child trap wins.
- **Unwinnable `select` traps `Assert` (`TrapCode 6`):**
  - If every channel arm in a `select` is closed and there is no `case closed` arm, `select` traps `Assert` (`6`).
  - If the enclosing scope is cancelled while executing a `select` that has no `case cancelled` arm, `select` traps `Assert` (`6`).
  - `after`, `cancelled`, and `closed` may each appear at most once in a `select`, and `case closed` requires at least one `recv` or `send` arm in the same `select`.
  - When multiple arms are ready at the same instant, `select` chooses fairly/randomly across ready arms (deterministic under `--simulate --seed N`).
- **No fibers inside `defer`:** `scope`, `spawn`, and `select` are rejected inside `defer` (`stmt_fibers.spur:39-44`), while `closeSender(take tx)` and `closeReceiver(take rx)` work cleanly inside `defer`.
- **Nested-scope ordering (`safety_fibers.spur:128-140`):** A fiber spawned in `inner` may capture and spawn into an enclosing lexical `outer` scope (which outlives `inner`), never vice versa. Two `edit Scope` parameters passed in from outside the same function have no statically known relative order and cannot cross-capture.
- **`Secret<T>` over channels:** Because `concurrent` is a **non-sink** effect, sending `Secret<T>` over channels and capturing `Secret<T>` in fibers is allowed, preserving constant-time/information-flow taint tracking and volatile zeroize-on-drop.
- **LLVM native TLS safety:** Functions with suspending effects (`io`, `net`, `concurrent`, `fs`, `proc`) guard calls so thread-local addresses are never hoisted across fiber suspension points across worker threads.

> [!NOTE]
> **Queued Domain 09 Cleanups:** Every working example in this chapter compiles and passes cleanly with today's compiler. The following cleanups are queued for upcoming compiler cleanup batches:
> - **[SAFETY FIX] Channel recognition hardening (Batch A):** `frontend/flat_check/stmt_fibers.spur:251-302` (`channelElement` / `channelLinearElement`) currently matches any record named `ChannelSender<t>` or `ChannelReceiver<t>` with a single `Int` field. Batch A hardens this to verify the declaration originates in `stdlib::concurrent` (plus an internal test-origin allowance), closing a safe-code raw-pointer bypass without `unsafe`.
> - **Generic `channelSend<item>` & `channelRecv<item>` consolidation (Batch B):** Today `stdlib::concurrent` ships generic `channelNew<item>` alongside 9 type-specific wrappers (`channelNewInt`/`Text`/`Bytes`, `sendInt`/`Text`/`Bytes`, `receiveInt`/`Text`/`Bytes`), while direct `select` works on any `ChannelSender<T>`/`ChannelReceiver<T>`. Batch B consolidates onto generic `channelNew<item>`, `channelSend<item>`, and `channelRecv<item>` and drops the 9 redundant wrappers (`stdlib/concurrent/channel.spur`).
> - **`spawn` `take`-capture read-only alignment (Batch B, Option 5A):** Today `safety_fibers.spur:160` marks `take`-captured variables inside `spawn` as mutable (`bitMutable()`). Batch B aligns `spawn` with Pass 4 Option 5A so `take`-captured bindings are read-only and mutating inside a fiber uses zero-copy `var local = take x` (already used throughout this chapter so your code is future-proof today).
> - **Remove `moved(take value)` workaround (Batch B):** `stdlib/concurrent/types.spur:32-35` still exports `moved(take value)` from before `var tx = take sender` was added; Batch B removes it once Batch A wires `var tx = take sender` cleanly in `checkBinding` (with optional `var` in record destructuring tracked in Batch C).
> - **`ManualScope` & `sharePromote*` API cleanup (Batch B):** `ManualScope` (`scopeEnter`/`scopeExit`/`manualScopeCancel`, `stdlib/concurrent/scope.spur:16-27, 37-40`) will become internal/testing-only, and raw `ffi` `sharePromoteText`/`sharePromoteBytes`/`sharePromoteList` (`stdlib/concurrent/channel.spur:153-166`) will be removed from the public `stdlib::concurrent` API.
> - **Linear-temporary duplicate diagnostic suppression (Batch A):** `safety_fibers.spur:260-263` keeps its linear-temporary check as forward groundwork for future unbuffered linear channels, skipping duplicate error emission when `stmt_fibers.spur` already errored on the channel type.

---

## 5. Quick-Reference Capability Table

### Language Constructs (`effects [concurrent]`, forbidden inside `defer`)

| Construct | Syntax | Key Rule |
|---|---|---|
| Structured scope | `scope s do ... end` | Waits for all children on every exit; cancels children on trap or failed `try`; `s: Scope` is `edit`-only |
| Spawn fiber | `spawn(edit s, take x, ...) do ... end` | `take` mandatory on every extra arg; unmentioned outer locals are O(1) CoW read snapshots |
| Multiplexing `select` | `select case ... end` | Fair/random choice across ready arms; traps `Assert` (`6`) if unwinnable (missing `closed` / `cancelled`) |
| `select` receive | `case recv(edit rx) => val` | `=> val` optional; receives FIFO message |
| `select` send | `case send(edit tx, [take] val)` | Sends copy/CoW snapshot or moves via `take` (consumed only if this arm wins) |
| `select` timer | `case after(ms)` | `ms: Int` milliseconds; at most once per `select`; virtual time under `--simulate` |
| `select` cancellation | `case cancelled` | At most once per `select`; fires when enclosing scope is cancelled |
| `select` closed | `case closed` | At most once per `select`; requires at least one `recv` or `send` arm |

### `stdlib::concurrent` Core Types & Helpers (import with `--stdlib=stdlib`)

| Symbol | Effects | Purpose |
|---|---|---|
| `ChannelPair<item>`, `ChannelSender<item>`, `ChannelReceiver<item>` | — | Linear `must record` channel pair and endpoints (`stdlib/concurrent/types.spur`) |
| `ChannelError` | — | `ChannelClosed` \| `ChannelCancelled` \| `ChannelInvalid` |
| `channelNew<item>(capacity)` | `[alloc, concurrent]` | Creates a typed channel (`capacity == 0` unbuffered handoff; `> 0` bounded; `requires capacity >= 0`) |
| `senderClone<item>(edit sender)` | `[concurrent]` | Clones a sender handle for fan-out producers (all senders must be closed) |
| `closeSender(take tx)` / `closeReceiver(take rx)` / `closeChannel(take pair)` | `[concurrent]` | Consumes linear `must` channel endpoints cleanly |
| `sendInt` / `receiveInt` (and `*Text` / `*Bytes` today) | `[concurrent]` | `Result`-returning convenience wrappers over `select` (generic `channelSend<T>`/`channelRecv<T>` queued in Batch B) |
| `scopeCancel(edit scope)` | `[concurrent]` | Requests cooperative cancellation of `scope` and all fibers inside it |
| `fiberYield()` / `fiberIsCancelled()` | `[concurrent]` | Yields to the scheduler / queries whether the current fiber's scope is cancelled |

### Runnable Fixtures

- Working example (`scope`, `spawn` snapshot + `take` move, nested scopes, helper `edit group: Scope`, `select` with `recv`/`send`/`after`/`cancelled`/`closed`, and `stdlib::concurrent` channels; run with `--stdlib=stdlib`): [`examples/09_concurrency/good_concurrency.spur`](./examples/09_concurrency/good_concurrency.spur)
- Rejected mutating an outer `var` inside `spawn`: [`examples/09_concurrency/bad_spawn_mutate_outer.spur`](./examples/09_concurrency/bad_spawn_mutate_outer.spur)
- Rejected `scope` without `effects [concurrent]`: [`examples/09_concurrency/bad_scope_missing_effect.spur`](./examples/09_concurrency/bad_scope_missing_effect.spur)
- Rejected `spawn(edit s, value)` without `take`: [`examples/09_concurrency/bad_spawn_missing_take.spur`](./examples/09_concurrency/bad_spawn_missing_take.spur)
