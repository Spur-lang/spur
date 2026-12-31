# SPUR Core Runtime Model (`runtime/spur/`)

`runtime/spur/` is the **pure-Spur core runtime** (allocator, CoW, fibers, epoll/kqueue/IOCP reactor) compiled directly by `spur3` to LLVM IR and linked alongside user programs — zero C runtime library (`tests/bootstrap/spur1_main.c` is only a thin `main()` entrypoint stub) — paired with **audited Rust crypto/TLS & hosted FFI shims** in `runtime/stdlib_ffi/` (being reduced to crypto/TLS-only).

```text
  User / Compiler LLVM IR
      │
      ├──► *_abi.spur                  (zero-trap isolated-slice ABI seams: slab, containers, fiber, ...)
      ├──► runtime_core_*.spur         (slab allocator, arenas, atomic refcounts, drop hooks, release)
      ├──► runtime_collections_*.spur  (CoW List, Map, Set, Queue, Bytes, Pool, String) + runtime_values_*.spur
      ├──► runtime_os_*.spur + fiber*  (epoll / kqueue / IOCP reactor, select, channels, work-stealing fibers)
      └──► runtime_host_*.spur         (compiler host bridges: batch check, parallel shard workers, cache)
```

---

## 1. Subsystem Layout

| Module Group | Files (`runtime/spur/`) | Responsibility |
| --- | --- | --- |
| **Core memory & lifecycle** | `runtime_core_{slab,arena,counts,handles,own,release,reclaim,share,lifecycle,strings,storage,state,format,io,bridges}.spur` | Slab blocks, arenas, atomic refcounts, drop-hook dispatch, secret scrubbing (`atomicStore` + LLVM volatile `memset`), and handle release/reclaim. |
| **Collections & values** | `runtime_collections_{list,list_slots,map,map_index,ordered,str,helpers}.spur`, `runtime_values_{dec,queue}.spur` | O(1) CoW `List`, `Map`, `Set`, `Queue`, `Bytes`, `Pool`, `String`, and `Decimal128` runtime primitives. |
| **OS I/O & channels** | `runtime_os_{poller_epoll,poller_kqueue,windows_iocp,reactor,select,chan,sockets,net*,process*,cli_fs,timer,blocking,sanitizer}.spur` | Platform pollers (Linux `epoll`, macOS `kqueue`, Windows `IOCP`), `select`, channels, sockets, `time`, `log`, `os`, `proc`, `ipc`, plain HTTP/1.1, core `fs` (read/stat/mkdir/remove/flock/walk), and timers. |
| **Work-stealing stackful fibers** | `runtime_os_{sched,scope,stack,worker,start}.spur`, `fiber_ctx.spur`, `fiber_abi.spur`, `fiber_ctx_abi.spur`, `scope_abi.spur`, `channel_abi.spur` | Chase-Lev work-stealing scheduler, structured concurrency scopes, fiber stack/context switching, and channel wakeups. |
| **Compiler host bridges** | `runtime_host_*.spur`, `runtime_winhost*.spur` | Compiler-only host utilities for parallel checking, sharded LLVM emission workers, cache, commands, and filesystem/env queries. |
| **Zero-trap ABI seams** | `{slab,containers,fiber,fiber_ctx,channel,scope,reactor,glue,slots,values}_abi.spur` | Isolated-slice runtime ABI modules compiled with `--elide-proved` and zero arithmetic/trap runtime calls. |

- **Separate audited Rust crypto, PQ TLS, and durable `fs` shims:** `time`, `log`, `os`, `proc`, `ipc`, plain HTTP/1.1, and core `fs` (read/stat/mkdir/remove/flock/walk) all run in pure Spur under `runtime/spur/`. `runtime/stdlib_ffi/` holds **only** audited Rust crypto, minimal `rustls` PQ TLS, and the remaining 26 durable `File`/`Dir`/`StagedWrite` power-loss-sync primitives, where **17 modules intentionally declare `#![forbid(unsafe_code)]`** and scrub via `zeroize`.

---

## 2. Zero-Overhead Non-Secret Fast Paths & Hybrid `Pool` CoW

- **Split secret vs. non-secret slot pops (`runtime/spur/runtime_collections_list.spur`):**
  - `spur_runtime_list_pop_slot` (`collectionsListPopSlot`) serves normal lists with zero scrubbing overhead.
  - `spur_runtime_list_pop_slot_private` (`collectionsListPopSlotPrivate`) is emitted only for secret-bearing payloads so secret slots are zeroized on pop without penalizing non-secret hot loops.
- **Hybrid `Pool` CoW fast path (`runtime/spur/runtime_collections_list_slots.spur::collectionsPoolCow` / `spur_runtime_pool_cow`):**
  - Checks `atomicLoad<UInt8>(block + 46, Acquire) & 4 == 0` (the cross-thread shared flag bit) **and** local refcount `== 1` to mutate in place with zero allocation and zero atomic RMW on unshared pools.
  - When shared (`flags & 4 != 0` or `rc > 1`), allocates a fresh slab block, copies live slots, runs `retainHook` via `runtime_core_visit_payload` for nested managed/secret payloads, and releases the old handle.

---

## 3. Strict ABI & Zero-Trap Invariants

- **Zero-trap ABI enforcement (`tests/bootstrap/bootstrap.sh`):**
  - Every pure-Spur ABI module (`slab_abi`, `containers_abi`, `fiber_abi`, `fiber_ctx_abi`, `channel_abi`, `scope_abi`, `reactor_abi`, `glue_abi`, `slots_abi`, `values_abi`) must emit **zero** `@spur_runtime_has_arith_error` and **zero** `@spur_runtime_set_trap` references in LLVM IR.
- **Pure-Spur CI ABI ratchets:**
  - `shell/native_ratchets_tests.spur` and `shell/native_ratchets_abi_tests.spur` pin the runtime ABI contract, symbol surface, and codegen invariants so accidental drift fails fast in CI without external C harnesses.
- **Freestanding `--no-runtime` boundary:**
  - Freestanding LLVM builds omit `runtime/spur/` entirely and lower traps directly to `@llvm.trap()` (`udf`/`ebreak`/`ud2`) with zero undefined `spur_runtime_*` symbols.

---

## 4. Common Audit Traps

| Misconception | Ground Truth |
| --- | --- |
| "`tests/bootstrap/spur1_main.c` means there is still a C runtime." | `spur1_main.c` is only a thin `main()` entrypoint stub; core runtime logic lives in pure Spur under `runtime/spur/` (with separate audited Rust crypto, minimal `rustls` PQ TLS, and 26 durable `fs` sync primitives in `runtime/stdlib_ffi/`). |
| "`spur_runtime_list_pop_slot` forgot to scrub secrets." | Non-secret fast path by design; secret-bearing lists emit `spur_runtime_list_pop_slot_private`. |
| "Replace `runtime/spur/` allocators/schedulers with `kernels/*.spur`." | Bounded `kernels/{pool,fiber_mem,sched}.spur` are finite-state Lean 4 / Quint proof models, not production slab/atomic runtimes. |
| "Use raw `ptr::write_volatile` inside `runtime/stdlib_ffi/`." | 17 modules in `runtime/stdlib_ffi/` intentionally declare `#![forbid(unsafe_code)]` and scrub via `zeroize`. |
