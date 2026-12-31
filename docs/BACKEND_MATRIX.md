# SPUR Backend Capability Matrix (`BACKEND_MATRIX.md`)

> **Audit Policy (`0.x` Stage 1):** Every cell below is verified directly against live `spur` source ([`backends/caps.spur`](../backends/caps.spur), [`shell/target_registry.spur`](../shell/target_registry.spur), [`types/targets.spur`](../types/targets.spur), [`shell/emit_targets.spur`](../shell/emit_targets.spur), [`shell/emit_parity.spur`](../shell/emit_parity.spur), and the live emitters in `backends/` and `prove/`). Zero roadmap speculation: anything partial, simulated, or opt-in is marked explicitly, and anything unimplemented fails closed with a diagnostic.
>
> **Companion docs:** [`AUDIT_GUIDE.md`](AUDIT_GUIDE.md) · [`backends/BACKENDS_MODEL.md`](../backends/BACKENDS_MODEL.md) · [`prove/VERIFICATION_MODEL.md`](../prove/VERIFICATION_MODEL.md) · [`spec/PROVER_GUIDE.md`](spec/PROVER_GUIDE.md) · [`spec/MIR_ABI.md`](spec/MIR_ABI.md)

## Legend

| Status | Meaning |
| --- | --- |
| **Full** | Implemented end-to-end in the live backend with unit/parity test coverage. |
| **Partial** | Works for a documented subset; unsupported subcases emit an explicit diagnostic (never silently miscompiled). |
| **Simulated / Host Bridge** | Runs via deterministic VM simulator (`backends/vm/`) or external JSPI / driver host bridge rather than native runtime primitives. |
| **Unsupported** | Rejected cleanly at check, lower, or emit time (`unsupportedFeatureDiagnostic` or target validator). |

---

## 1. Kept Target Inventory & Retired Targets

Live `spur` defines **11 `TargetId` values** in [`backends/caps.spur`](../backends/caps.spur) and **22 CLI descriptors** (targets, aliases, formal emitters, and build bundles) in [`shell/target_registry.spur`](../shell/target_registry.spur):

| Tier | Kept Targets (`TargetId` / CLI names) | Primary Source |
| --- | --- | --- |
| **Tier 1 — Full-Featured** | Native LLVM (`llvm`, `native`, plus bare-metal presets `cortex-m4`, `riscv32`, `riscv64` & custom triples); MIR Bytecode VM (`vm`) | `backends/llvm/`, `runtime/spur/`, `backends/vm/` |
| **Tier 2 — Portable / Embedded** | WebAssembly (`wasm`, core `wasi`, TypeScript decls `ts-dts`/`dts`); Freestanding C11 (`c`/`c11`, `c-header`, `embedded`, opt-in `--heap`) | `backends/wasm/`, `backends/text/c11*.spur` |
| **Tier 3 — GPU Shaders** | SPIR-V 1.6 (`spirv`), WGSL (`wgsl`), Apple MSL 3.1 (`msl`), WebGL2 ESSL 3.00 (`glsl`) | `backends/devices/` |
| **Tier 4 — Formal Verification** | Tier 0 symbolic, Z3 / Bitwuzla / Cross SMT (`smt`/`smt2`), Lean 4 (`lean`), Quint (`quint`) | `prove/`, `backends/formal/` |
| **Build Bundles (`RouteBundle`)** | `web` (`dist/`), `ios` (`dist-ios/`), `android` (`dist-android/`) — `spur build --target` packaging only, not separate IR backends | `shell/bundle_build.spur` |

> [!IMPORTANT]
> **Retired / Deleted Targets (Not in `spur`):** `rust`, `swift`, `kotlin`, `js` (`javascript`), `st` (IEC 61131-3 PLC), `hlsl`, `cuda`, `wit`, and WASI Preview 2 `component` have been removed from Stage 1 `spur` (there is no `backends/hosts/` directory). `wasi` remains as core WASM binary emission only, without WIT or Component Model lifting.

---

## 2. Tier 1 — Full-Featured Execution Backends

| Backend | `CoW` & Containers | `Own` / `Shared` | `Fibers` / `Channels` | `Checked Arith` & `Contracts` | `Secret<T>` Scrub | `GPU Stages` | `DWARF -g` |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **LLVM Native (Hosted)** | **Full** (`List`, `Map`, `Set`, `Queue`, `Pool`, `Bytes`, `Decimal`) | **Full** / **Full** | **Full** (M:N stackful) | **Full** (+ `--elide-proved`) | **Full** (`ScrubFull`) | **Simulated / Host Bridge** (FFI drivers) | **Full** |
| **LLVM Bare-Metal (`--no-runtime`)** | **Unsupported** (zero heap) | **Unsupported** | **Unsupported** | **Full** (`@llvm.trap()`) | **Full** (stack volatile) | **Unsupported** | **Partial** |
| **MIR Bytecode VM (`vm`)** | **Full** (`List`, `Map`, `Set`, `Queue`, `Pool`, `Bytes`, `Decimal`) | **Full** / **Full** | **Simulated / Host Bridge** (deterministic) | **Full** (`TrapCode` 1..6) | **Partial** (`ScrubBestEffort`) | **Simulated / Host Bridge** (`compute` only) | **Partial** (source traces) |

### Tier 1 Audit Notes

1. **Native LLVM — Hosted (`backends/llvm/` + pure-SPUR `runtime/spur/`):**
   - **Platforms & CLI:** macOS, Linux, Windows, and arbitrary validated 3-/4-part LLVM target triples (`spur build`, `spur run`, `spur test --native`, `spur emit llvm`).
   - **Full language semantics:** O(1) CoW across `List`, scalar & `String` `Map`/`Set`, `Queue`, `Pool`, `Bytes`, `Decimal`; `Own<T>` (including nested drop hooks); `Shared<T>`; linear `Memory<item>`; stackful M:N fibers with kqueue/epoll/IOCP reactor; `Secret<T>` compile-time flow isolation plus volatile `memset` on normal, overwrite, and trap paths (`backends/llvm/ownership.spur`); DWARF `-g`/`--debug` (`debug_metadata.spur`, `debug_bundle.spur`).
   - **GPU note:** Host executables dispatch GPU shaders externally through FFI / graphics packages (e.g., `spur-gfx`); LLVM does not compile `@gpu` kernels into CPU code directly.
2. **Native LLVM — Bare-Metal (`backends/llvm/embedded_targets.spur`, `embedded_stack.spur`):**
   - **CLI & presets:** `spur build --target=cortex-m4|riscv32|riscv64 --no-runtime` (auto-enables `--freestanding` and `--no-runtime`), `spur build --no-runtime`, `spur emit llvm --target=cortex-m4|riscv32|riscv64`. Presets configure `thumbv7em-none-eabihf`, `riscv32-unknown-none-elf`, and `riscv64-unknown-none-elf`.
   - **Hard boundaries:** Permits `effects none` and `effects [hw]` only; rejects `alloc`, `io`, `log`, `net`, `ffi`, `concurrent`, all heap types/containers, recursion, and call chains exceeding the **8 KiB** static stack budget. Traps lower directly to `@llvm.trap()` with **zero** undefined `spur_runtime_*` symbols.
3. **MIR Bytecode VM (`backends/vm/`):**
   - **CLI:** `spur run`, `spur test --vm`, `spur repl`, `spur test --simulate [--seed N]`, `--replay TRACE`.
   - **Full MVS/CoW semantics:** Value-isolated CoW across all containers, `Own<T>`, `Shared<T>`, `Memory<item>` permission sanitizer (`memory_heap.spur`), exact `TrapCode` 1..6 (`TrapReturnFault`).
   - **Honest limitations:**
     - **Fibers & I/O are simulated:** `scheduler.spur` / `fibers.spur` / `channels.spur` / `sim_faults.spur` run a deterministic single-threaded cooperative scheduler with virtual clock and chaos fault injection — **not** real OS threads or OS sockets.
     - **GPU is compute-only simulation:** `gpu_vm.spur` deterministically interprets `gpu compute` shaders with workgroups, barriers, and bounds checks; vertex and fragment rasterization are **not** simulated.
     - **Debug & secrets:** Carries source `TrapSite` diagnostics without emitting DWARF binaries; `Secret<T>` physical scrubbing is `ScrubBestEffort` (compile-time flow isolation still holds).

---

## 3. Tier 2 — Direct Portable & Embedded Backends

| Backend | `CoW` & Containers | `Own` / `Shared` | `Fibers` / `Channels` | `Checked Arith` & `Contracts` | `Secret<T>` Scrub | `GPU Stages` | `DWARF -g` |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **WebAssembly (`wasm`)** | **Partial** (linear-mem CoW; no composite keys) | **Full** / **Unsupported** | **Simulated / Host Bridge** (JSPI) | **Full** (`unreachable`) | **Full** (`ScrubFull`, no unwind) | **Unsupported** | **Unsupported** |
| **Core WASI (`wasi`)** | **Partial** (same as `wasm`) | **Full** / **Unsupported** | **Unsupported** | **Full** (`unreachable`) | **Full** (`ScrubFull`, no unwind) | **Unsupported** | **Unsupported** |
| **TypeScript Decls (`ts-dts`)** | **Partial** (type decls only) | **Partial** / **Unsupported** | **Unsupported** | **Unsupported** (decls only) | **Rejected on exports** | **Unsupported** | **Unsupported** |
| **C11 Default (Freestanding)** | **Unsupported** (zero heap / zero `malloc`) | **Unsupported** | **Unsupported** | **Full** (`--fault=abort\|flag`) | **Partial** (`ScrubStackOnly`) | **Unsupported** | **Unsupported** |
| **C11 Opt-In (`--heap`)** | **Partial** (`List`, `Map`, `Set`, `Queue`, `Pool`, `Bytes`; no `Decimal`) | **Full** / **Unsupported** | **Unsupported** | **Full** (`spur_cow_rt.h`) | **Partial** (`ScrubStackOnly`) | **Unsupported** | **Unsupported** |

### Tier 2 Audit Notes

1. **WebAssembly (`backends/wasm/`):**
   - **CLI:** `spur emit wasm [--dts] [--memory-pages N]` (hex), `spur build --target wasm [--dts]` (`.wasm` + ESM loader `.wasm.mjs` + optional `.wasm.d.mts`), `spur emit ts-dts|dts`, `spur emit wasi`, `spur build --target wasi`, `spur build --target web [--dts]`.
   - **Containers & CoW (`Partial`):** Live linear-memory runtime (`backends/wasm/emit_containers.spur`, `runtime_symbols.spur`, `wasm_parity_tests.spur`) lowers O(1) CoW for `List`, scalar & `String` `Map`/`Set`, `Queue`, bounded/unbounded `Pool`, `Bytes`, `String`, `Decimal`, and `Own<T>` (including nested drop hooks and `Secret<Own<T>>`). Explicitly **rejects** composite record keys in `Map`/`Set`, `Shared<T>`, and host imports with heap-typed parameters or returns. *(Note: `backends/caps.spur::supportsFeature` conservatively returns `false` for `Set`/`Queue`/`Pool` on secondary targets even though `emit_containers.spur` implements them.)*
   - **Fibers (`Simulated / Host Bridge` on `wasm`, `Unsupported` on `wasi`):** `async_fibers.spur` + `emit_async.spur` + `fiber_runtime_js.spur` lower `effects [concurrent]` (`scope`, `spawn`, `select`, channels, `yield`/`sleep`, async WebGPU calls) to `spur_fiber_run` plus a JSPI suspending JS bridge. Requires a JSPI-capable JavaScript host.
   - **WASI (`wasi`) & `.d.ts` (`ts-dts` / `dts`):** `wasi` emits standard core WASM bytes (`shell/emit_targets.spur`) without JSPI fibers, WIT, or Component Model adapters. `wasm_dts.spur` emits strict TypeScript declarations matching `.wasm`/`.wasm.mjs`/`web` exports (`bigint` integers, `$case` unions) and **rejects** public `Secret<T>` exports (WASM emission also strips `Secret`-typed routines from exports).
   - **Secrets & traps:** `TargetWasm` uses `ScrubFull` in linear memory and `TrapHardware` (`unreachable`), which terminates immediately without stack unwinding. Linear memory size is configurable in `1..=1024` pages (`--memory-pages`).
2. **Freestanding C11 (`backends/text/c11*.spur`):**
   - **CLI:** `spur emit c|c11 [--freestanding] [--header] [--fault=abort|flag] [--abi=native|c] [--heap]`, `spur emit c-header`, `spur emit embedded`.
   - **Zero-heap freestanding default (`emit c|c11` on pure/`hw` code, `--freestanding`, `--fault=abort|flag`, `emit embedded`):** Verified in `shell/cli_parity_tests.spur` and `backends/text/c11_embedded.spur`. Emits zero-`malloc` C11 using only `<stdbool.h>`, `<stddef.h>`, and `<stdint.h>` with weak trap handler (`--fault=abort`) or ISR-safe non-halting fault propagation (`--fault=flag`, `spur_last_fault`/`spur_clear_fault`), optional C/C++20 `.h` headers (`--header`, `--abi=c`), and inline float-to-int truncation (no `<math.h>`). `--freestanding` / `--fault=*` / `TargetEmbedded` enforce `effects none` or `effects [hw]` only and reject all heap types/containers, OS/concurrent effects, recursion, and call chains exceeding **8 KiB**. (`TargetEmbedded` also disables `Int128`, whereas `TargetC11` permits `Int128`.)
   - **Opt-in `--heap` mode (`emit c --heap`):** Emits a companion self-contained `spur_cow_rt.h` (`c11_heap_core.spur`, `c11_heap_containers.spur`, `c11_heap_support.spur`) implementing `malloc`-backed reference-counted O(1) CoW for `List`, scalar & `String` `Map`/`Set`, `Queue`, `Pool`, `Bytes`, `String`, `Own<T>`, string formatting, and `io_print_*`. *(Plain `emit c` without `--freestanding` or `--heap` emits external `spur_runtime_*` declarations for `List`/`Map`/`Bytes`/`String`/`Own`/`Decimal` and rejects `Set`/`Queue`/`Pool`.)*
   - **Honest limitations:** `--heap` explicitly **rejects `Decimal`** (`spur_runtime_dec_*` is not in `spur_cow_rt.h`). All C11 modes reject `Shared<T>`, fibers/channels, GPU stages, and DWARF `-g`. Secret scrubbing is `ScrubStackOnly` (volatile zeroing of stack/slot storage plus compile-time flow isolation).

---

## 4. Tier 3 — GPU Shader Backends (Kernel Subset Only)

All 4 GPU backends route through the single lowering choke point [`backends/devices/gpu_pipeline.spur`](../backends/devices/gpu_pipeline.spur) (`compileDeviceModule`) and share the strict zero-heap kernel subset in [`backends/devices/limits.spur`](../backends/devices/limits.spur).

| Backend | CLI | Shader Stages | Buffers & Textures | `Checked Arith` | `Contracts` & Bounds | Advanced Emitters |
| --- | --- | --- | --- | --- | --- | --- |
| **SPIR-V 1.6** | `spur emit spirv [--no-fault]` (hex) | `compute`, `vertex`, `fragment` | `Uniform`, `Storage`, `Workgroup`, `Texture2d` + `Sampler` | **Partial** | **Full** (`spur_fault` + `--elide-proved`) | Library APIs: Ray Query, Task/Mesh, CoopMat GEMM |
| **WGSL** | `spur emit wgsl [--no-fault]` | `compute`, `vertex`, `fragment` | `Uniform`, `Storage`, `Workgroup`, `Texture2d` + `Sampler` | **Partial** | **Full** (`spur_fault` + `--elide-proved`) | `Float16`, vectors/matrices |
| **Apple MSL 3.1** | `spur emit msl [--no-fault]` | `compute`, `vertex`, `fragment` | `Uniform`, `Storage`, `Workgroup`, `Texture2d` + `Sampler` | **Partial** | **Full** (`spur_fault` + `--elide-proved`) | Library APIs: Ray Query, Object/Mesh, `simdgroup_matrix` GEMM & FlashAttention |
| **WebGL2 ESSL 3.00** | `spur emit glsl [--es300] [--no-fault]` | `vertex`, `fragment` **only** (1 entry/file via `--entry`) | `Uniform` & combined samplers **only** | **Partial** | **Full** (`spur_fault` + `--elide-proved`) | **Unsupported** (strict WebGL2 subset) |

### GPU Kernel Subset & Honest Caveats

- **Unsupported across all 4 GPU targets:** Any effect other than `effects none` (`ExecutionGpu`); all heap types (`String`, `Bytes`, `Decimal`, `List`, `Map`, `Set`, `Queue`, `Pool`, `Own<T>`, `Shared<T>`); `Secret<T>` (`ScrubNone`); `Int128`/`UInt128`; `Float64`; `Unit` values; payload-carrying `choice` (payload-free enum `choice` lowers to `u32`); recursion; fibers/channels; DWARF `-g`. Stack budget is **16 KiB** (`16384` B) with structured control flow required.
- **Checked arithmetic (`Partial`) vs. barrier-safe traps (`Full`):** `backends/caps.spur` sets `hasCheckedOperations=false` for `ClassDevice`. Lowered `MirTrapIf` checks (contracts, bounds, and pre-lowered checks from `ir/check_lower.spur`) emit barrier-safe first-fault-wins atomic compare-and-exchange traps (`gpu_trap_emit.spur`, latching exact `TrapCode` 1..6 into `spur_fault` with per-lane predication and zero early-return barrier divergence); raw binary arithmetic ops emit target GPU instructions directly unless pre-lowered. `--elide-proved` removes proved bounds checks (`prove/gpu_elision.spur`); `--no-fault` strips fault instrumentation.
- **WebGL2 ESSL 3.00 stricter rejections (`glsl_webgl_validate.spur`):** Explicitly rejects `compute` shaders, compute builtins, storage buffers (SSBOs), `Workgroup` shared memory, separate Vulkan `Sampler` bindings (`$gpu.texture_sample*`), `Float16`, and multiple shader entries in one file without `--entry NAME`.
- **SPIR-V / MSL advanced pipelines:** Ray query (`spirv_rt.spur`, `msl_rt.spur`), Task/Object/Mesh shaders, and Cooperative Matrix / `simdgroup_matrix` kernels (`spirv_mesh_coopmat.spur`, `msl_mesh_coopmat.spur`) are typed compiler library APIs (`emitSpirv*`, `emitMsl*`), not general `@gpu` CLI stages.

---

## 5. Tier 4 — Formal Verification Backends

| Backend / Solver | CLI | Role & Discharge Scope | Honest Boundaries |
| --- | --- | --- | --- |
| **Tier 0 Symbolic** | `spur prove --solver tier0` | Local interval, constant, and structural entailment (`prove/tier0_intervals.spur`, `prove/entail.spur`); zero external processes | Fast local fragment only; open obligations fail verification non-zero |
| **SMT-LIB2 (Z3 / Bitwuzla / Cross)** | `spur prove --solver z3\|bitwuzla\|cross`, `spur emit smt\|smt2` | Bitvector/integer arithmetic, contracts, refinements (`backends/formal/smt_*.spur`, `prove/external.spur`); `cross` checks both Z3 & Bitwuzla | External solver must be installed; models are replayed against concrete semantics before refuting; timeouts/errors stay `unknown` (never proved) |
| **Lean 4** | `spur prove --solver lean`, `spur emit lean [--prove=...]` | Kernel-checked proofs (`backends/formal/lean_*.spur`, `0 sorry`, standard axioms only, zero `native_decide`) | `--solver lean` takes **zero** proofs from Tier 0; requires Lean 4 toolchain |
| **Quint** | `spur emit quint [--mbt] [--module NAME] [--int-domain ...]` | Pure Quint specs (`quint_emit.spur`) and `--mbt` state machines (`quint_mbt.spur`) for ITF trace generation & VM `--replay` | Finite-domain model checking / MBT, not unbounded deductive proof |
| **Tiered Auto** | `spur prove --solver auto` | Escalates Tier 0 -> Z3 -> Lean 4 with HMAC-keyed proof cache (`--no-cache` to bypass) | Fail-closed: any unproved obligation exits non-zero |

- **Fail-closed FIR subset (`prove/fir_prepare.spur`):** Formal backends model pure FIR routines, `requires`/`ensures`/`invariant` contracts, refinements, and state machines. Unmodeled declarations emit `not modeled: <name>: <reason>` warnings and never silently discharge obligations. Bounded microkernels in `kernels/*.spur` verify protocol invariants exhaustively and are **not** production runtime capacity limits (see [`AUDIT_GUIDE.md`](AUDIT_GUIDE.md) §5).

---

## 6. Authoritative `backends/caps.spur` Presets & `target(...)` Overrides

### 6.1 `capabilitiesFor(TargetId)` Ground Truth (`backends/caps.spur`)

| `TargetId` | Class | Heap | `Int128` | `Float64` | Checked Ops | Struct CF | `TrapStyle` | `SecretScrub` | Max Stack | Allowed Effects | `target(...)` Key |
| --- | --- | :---: | :---: | :---: | :---: | :---: | --- | --- | ---: | --- | --- |
| `TargetLlvm` | Execution | Y | Y | Y | Y | N | `Hardware` | `Full` | 8 MiB | All *(hosted)*; `hw` *(freestanding)* | `native` |
| `TargetVm` | Execution | Y | Y | Y | Y | N | `ReturnFault` | `BestEffort` | 8 MiB | All *(net/io simulated)* | `native` |
| `TargetWasm` | Object | Y | Y | Y | N *(Y in emitter)* | Y | `Hardware` | `Full` | 1 MiB | All *(concurrent via JSPI)* | `wasm` |
| `TargetWasi` | Object | Y | Y | Y | N *(Y in emitter)* | Y | `Hardware` | `Full` | 1 MiB | Hosted *(no JSPI fibers)* | `wasi` |
| `TargetTypeScriptDts` | Object | Y | Y | Y | N *(Y in emitter)* | Y | `HostCallback` | `Full` | 1 MiB | Decls only | `ts-dts` *(CLI only)* |
| `TargetC11` | Emitted | N *(Y w/ `--heap`)* | Y | Y | Y | Y | `OutFlag` | `StackOnly` | 1 MiB | `hw` *(default)*; hosted *(w/ `--heap`)* | `c` *(alias `c11`)* |
| `TargetEmbedded` | Emitted | N | N | Y | Y | Y | `OutFlag` | `StackOnly` | 8 KiB | `none`, `hw` only | `embedded` |
| `TargetSpirv` | Device | N | N | N | N | Y | `OutFlag` | `None` | 16 KiB | `none` only | `spirv` |
| `TargetWgsl` | Device | N | N | N | N | Y | `OutFlag` | `None` | 16 KiB | `none` only | `wgsl` |
| `TargetMsl` | Device | N | N | N | N | Y | `OutFlag` | `None` | 16 KiB | `none` only | `msl` |
| `TargetGlsl` | Device | N | N | N | N | Y | `OutFlag` | `None` | 16 KiB | `none` only | `glsl` |

### 6.2 `target(...)` Source Overrides & Manifest Names ([`types/targets.spur`](../types/targets.spur))

- **Accepted in `target(...)` source overrides (single lexer identifier):** OS names `darwin`, `ios`, `linux`, `android`, `windows`; backend names `native`, `wasm`, `wasi`, `c` (canonicalizes `c11` -> `c`), `embedded`, `wgsl`, `glsl`, `spirv`, `msl`.
- **Profile-only (rejected in source overrides):** `ts-dts` (hyphenated).
- **Rejected in `target(...)`:** CLI-only/formal/bundle names (`vm`, `llvm`, `c-header`, `dts`, `smt`, `smt2`, `lean`, `quint`, `web`) and all retired target names.
- **Manifest targets (`spur.manifest.json`):** `native`, `wasm`, `c` (alias `c11`), `wgsl`.
