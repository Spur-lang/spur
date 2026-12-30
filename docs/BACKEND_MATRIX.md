# SPUR Backend Capability Matrix (`BACKEND_MATRIX.md`)

> **Audit Policy (`0.x` Stage 1 WIP):** Every cell below is audited directly against live `spur` source (`backends/caps.spur`, `backends/llvm/`, `backends/vm/`, `backends/wasm/`, `backends/text/`, `backends/hosts/`, `backends/devices/`, `backends/formal/`, `shell/emit_targets.spur`) and executable parity conformance suites (`tests/parity/conformance/`). Zero extrapolation or roadmap speculation: anything not implemented end-to-end in the live emitter is marked `Partial`, `Simulated / Driver FFI`, or `Explicit Diagnostic / Unsupported`.

---

## Legend

| Status | Meaning |
|---|---|
| **Full** | Implemented end-to-end in the live backend with unit/parity test coverage |
| **Partial** | Implemented for a specific documented subset; unsupported subcases emit an explicit diagnostic (see §2) |
| **Simulated / Driver FFI** | Executed via deterministic VM simulator (`gpu_vm.spur` / `sim_faults.spur`), host driver FFI (`stdlib/gpu/`), or async JSPI host bridge (`backends/wasm/async_fibers.spur`) |
| **Unsupported** | **Explicit Diagnostic / Unsupported** — rejected cleanly at check or emit time (never silently miscompiled) |

---

## 1. Audited Capability Matrix (All 19 Targets)

### 1.1 CPU / Host Targets
| Backend | `CoW` | `Map<String>` | `Set` | `Queue` | `Pool` | `Own` | `Shared` | `Fibers / Channels` | `Checked Arith` | `Contracts` | `GPU Stages` | `DWARF -g` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **LLVM Native** | **Full** | **Full** | **Full** | **Full** | **Full** | **Full** | **Full** | **Full** | **Full** | **Full** | **Simulated / Driver FFI** | **Full** |
| **VM** | **Full** | **Full** | **Full** | **Full** | **Full** | **Full** | **Full** | **Simulated / Driver FFI** | **Full** | **Full** | **Simulated / Driver FFI** | **Partial** |
| **C11 (Hosted)** | **Partial** | **Full** | **Unsupported** | **Unsupported** | **Unsupported** | **Full** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Unsupported** |
| **Rust** | **Partial** | **Full** | **Unsupported** | **Unsupported** | **Unsupported** | **Full** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Unsupported** |
| **Swift** | **Partial** | **Full** | **Unsupported** | **Unsupported** | **Unsupported** | **Full** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Unsupported** |
| **Kotlin** | **Partial** | **Full** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Unsupported** |
| **JavaScript** | **Partial** | **Full** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Unsupported** |

### 1.2 Web / Edge / Type Declaration Targets
| Backend | `CoW` | `Map<String>` | `Set` | `Queue` | `Pool` | `Own` | `Shared` | `Fibers / Channels` | `Checked Arith` | `Contracts` | `GPU Stages` | `DWARF -g` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **WebAssembly (WASM)** | **Partial** | **Full** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Unsupported** | **Simulated / Driver FFI** | **Full** | **Full** | **Simulated / Driver FFI** | **Unsupported** |
| **WASI P2 + WIT** | **Partial** | **Full** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Unsupported** |
| **TypeScript `.d.ts` / `.d.mts`** | **Partial** | **Full** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Unsupported** |

### 1.3 Embedded Bare-Metal & PLC Targets
| Backend | `CoW` | `Map<String>` | `Set` | `Queue` | `Pool` | `Own` | `Shared` | `Fibers / Channels` | `Checked Arith` | `Contracts` | `GPU Stages` | `DWARF -g` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **Embedded Bare-Metal** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Partial** |
| **Structured Text (PLC)** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Unsupported** | **Unsupported** |

### 1.4 GPU Targets (5 Hardware GPU Backends + GLSL; Deterministic GPU-VM in §2.2)
| Backend | `CoW` | `Map<String>` | `Set` | `Queue` | `Pool` | `Own` | `Shared` | `Fibers / Channels` | `Checked Arith` | `Contracts` | `GPU Stages` | `DWARF -g` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| **WGSL** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Full** | **Unsupported** |
| **GLSL** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Full** | **Full** | **Full** | **Unsupported** |
| **SPIR-V 1.6** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Full** | **Full** | **Unsupported** |
| **Apple MSL 3.1** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Full** | **Full** | **Unsupported** |
| **HLSL DX12 (SM 6.6)** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Full** | **Full** | **Unsupported** |
| **CUDA C (`sm_80+`)** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Unsupported** | **Partial** | **Full** | **Partial** *(compute + WMMA)* | **Unsupported** |

### 1.5 Formal Verification Targets (Target #19 Group: SMT-LIB2, Lean 4, Quint)
| Backend | Scope | CLI |
|---|---|---|
| **Formal (`smt`/`smt2`, `lean`, `quint`)** | Pure `FIR` specifications, refinement/contract proof obligations, and `--mbt` Quint state machines; see [`spec/PROVER_GUIDE.md`](./spec/PROVER_GUIDE.md) | `spur emit smt\|lean\|quint [--mbt]`, `spur prove [--solver tier0\|auto\|z3\|lean]` |

---

## 2. Per-Backend Audit Notes & Exact Source Boundaries

### CPU / Host Targets (`LLVM Native`, `VM`, `C11`, `Rust`, `Swift`, `Kotlin`, `JavaScript`)
1. **LLVM Native (`backends/llvm/` + `runtime/spur/`):**
   - **CLI:** `spur build`, `spur run`, `spur test --native`, `spur emit llvm` (`target(native)`).
   - **Full support:** O(1) CoW + destructive `match` (`#37`), `Map<String, V>`/`Set<String>` (`runtime_collections_map.spur`), `listPop`, `listTruncate`, IEEE-754 float bit casts, `$"..."` string interpolation, `Set`, `Queue`, `Pool`, `Own<T>` (incl. D6 nesting), `Shared<T>`, `Secret<T>` trap-path volatile `memset` (`ownership.spur`), stackful M:N fibers + kqueue/epoll/IOCP reactor (POSIX + Win64 `switchStack`), LLVM inline container headers (`inline_headers.spur`), and DWARF `-g`/`--debug` (`debug_metadata.spur` / `debug_bundle.spur` with parameter types, clean variable names, statement locations, `uwtable`, `spur_runtime_record_trap_site`, and `dsymutil` on macOS).
   - **GPU Stages (`Simulated / Driver FFI`):** Host code dispatches shaders via `stdlib/gpu/{ffi_wgpu,vulkan,metal,cuda}/` FFI drivers and the pure-SPUR graphics/media stack: unified 1-draw-call 2D (`stdlib/gfx/draw2d*.spur`, PNG codec, TrueType SDF font atlas, fixed timestep) and 3D PBR (`stdlib/gfx/draw3d*.spur`, GLB v2 loader, directional shadow maps, Cook-Torrance PBR, adaptive `GfxQualityGovernor`, 2D HUD overlay), unified live presentation (`GfxLiveWindow` in `stdlib/gfx/window*.spur`, Apple Silicon `CAMetalLayer`, Vulkan 1.3 swapchain in `stdlib/platform/vulkan_present*.spur`), real Dawn WebGPU 2D/3D (`stdlib/gfx/draw{2d,3d}_webgpu*.spur`), and Metal 3 / Vulkan 1.3 GPU compute frustum culling + hardware `drawIndexedIndirect` (`stdlib/gfx/cull_gpu*.spur`, `stdlib/platform/{metal,vulkan}_indirect*.spur`) across Apple Metal 3 (macOS/iOS), Vulkan 1.3 (Linux/Windows/Android + Lavapipe), Dawn/Browser WebGPU, and Tier-3 pure-SPUR CPU fallback, alongside pure-SPUR WAV/Audio output (`stdlib/audio/{wav,output*.spur}`) and mobile surface handoff (`stdlib/platform/mobile_surfaces.spur`, `packages/spur-mobile/`).
2. **VM (`backends/vm/`):**
   - **CLI:** `spur test --vm`, `spur run`, `spur repl`, `spur test --simulate --seed N`.
   - **Full support:** Value-isolated CoW across `List`/`Map`/`Set`/`Queue`/`Bytes`/`Own` (incl. `Map<String>`/`Set<String>`, `listPop`, `listTruncate`, float bit casts, `$"..."` formatting, & D6 nesting), `Pool` (`pool_ops.spur`), `Shared` (`shared_ops.spur`), linear `Memory<item>` permission sanitizer (`memory_heap.spur`), exact `TrapCode` 1..6 (`TrapReturnFault`).
   - **Fibers / Channels (`Simulated / Driver FFI`):** Deterministic cooperative scheduler (`scheduler.spur`, `fibers.spur`, `channels.spur`) with virtual clock, deadlock detection, and VOPR fault-injectable `net`/`io` chaos simulation (`sim_faults.spur`). Real OS sockets are not executed on the VM.
   - **GPU Stages (`Simulated / Driver FFI`):** `backends/vm/gpu_vm.spur` runs `gpu compute` shaders deterministically on CPU with workgroups, barriers, and bounds checks (vertex/fragment rasterization is not simulated).
   - **DWARF -g (`Partial`):** Carries diagnostic `TrapSite` source locations and VM traces directly without generating DWARF binaries.
3. **C11 (`backends/text/c11*.spur`):**
   - **CLI:** `spur emit c` / `spur emit c11` (`target(c)`), `spur emit c-header`.
   - **Full:** `Map<String, V>` (`spur_runtime_map_new_str`), `listPop`, `listTruncate`, IEEE-754 float bit casts, and `$"..."` string formatting (live conformance-verified).
   - **CoW (`Partial`):** O(1) CoW (`spur_cow_list`, `spur_cow_map`, `spur_cow_bytes`, `c11_cow_tests.spur`) for `List`, scalar & string-keyed `Map`, and `Bytes`.
   - **Unsupported:** `c11_runtime.spur::supportedRuntime` explicitly refuses `Set`, `Queue`, `Pool`, `Shared`, fibers/channels, GPU stages, and `-g`. (`Secret<T>` uses `ScrubStackOnly`; `TrapOutFlag` propagates traps.)
4. **Rust (`backends/text/rust*.spur`):**
   - **CLI:** `spur emit rust` (`target(rust)`).
   - **Full:** `Map<String, V>` (`spur_runtime_map_new_str`), `listPop`, `listTruncate`, IEEE-754 float bit casts, and `$"..."` string formatting (live conformance-verified).
   - **CoW (`Partial`):** O(1) CoW via `RefCell<Rc<...>>` + `Rc::make_mut` (`SpurList`, `SpurMap`, `SpurBytes`, `rust_cow_tests.spur`).
   - **Unsupported:** `rust_runtime.spur` dispatches `list_new`/`map_new`/`map_new_str`/`bytes_new` and `SpurOwn<T>`; `Set`, `Queue`, `Pool`, `Shared`, fibers/channels, GPU stages, and `-g` emit explicit diagnostics. (`TrapHardware` panics `spur: <message>`.)
5. **JavaScript, Swift & Kotlin (`backends/hosts/`):**
   - **CLI:** `spur emit js` (`javascript`) `[--dts]` (writes companion `.d.mts` beside `.mjs` ESM outputs and `.d.ts` beside `.js` outputs), `spur emit swift`, `spur emit kotlin` (`target(js|swift|kotlin)`).
   - **Full:** `Map<String, V>` (`spur_runtime_map_new_str`), `listPop`, `listTruncate`, IEEE-754 float bit casts (preserving Float32 sNaN bits on JS), and `$"..."` string formatting (all live conformance-verified).
   - **CoW (`Partial`):** O(1) CoW via `SpurList`/`SpurMap`/`SpurBytes` `clone()`/`spurCopy()` (`hosts_cow_tests.spur`) for `List`, scalar & string-keyed `Map`, `Bytes`, and nested records.
   - **Extended Collections (`Unsupported`):** `hosts/runtime_calls.spur::runtimeText` explicitly rejects `Set`, `Queue`, `Pool`, `Shared`, and fiber/channel runtime calls.
   - **Own:** `Full` in Swift (`SpurOwn<T>` reference box); `Partial` in JS and Kotlin (managed references with `own_clone`/`own_make_unique` forwarded).
   - **Notes:** No `Int128`/`UInt128` on Swift or Kotlin (`hosts/types.spur`, diagnosed via target-named unsupported feature diagnostics); `TrapHardware` raises host exceptions/traps.

### Web / Edge / Type Declaration Targets (`WASM`, `WASI P2 + WIT`, `TypeScript .d.ts / .d.mts`)
6. **WebAssembly (`backends/wasm/`):**
   - **CLI:** `spur build --target wasm [--dts]` (writes `.wasm` + ESM loader `.wasm.mjs` exporting `instantiateSpur`, plus matching `.wasm.d.mts` with `--dts`), `spur emit wasm [--dts]` (writes `.wasm` + standalone `.wasm.d.ts` with `--dts`), `spur build --target web` (writes browser bundle with `spur_web_runtime.mjs` exporting `bootSpurWebApp` + matching `spur_web_runtime.d.mts`) (`target(wasm)`).
   - **Full:** `Map<String, V>` (`spur_runtime_map_new_str`), `listPop`, `listTruncate`, IEEE-754 float bit casts, and `$"..."` string interpolation (all live conformance-verified).
   - **CoW (`Partial`):** O(1) CoW isolation (`list_cow`/`map_cow`) for `List`, `Map<scalar>`, `Map<String>`, `Bytes`, and nested records (`wasm_cow_tests.spur`).
   - **Extended Collections (`Unsupported` for `Set`/`Queue`/`Pool`/`Shared`):** `runtime_symbols.spur` & `emit_calls.spur` reject `Set`/`Queue`/`Pool`/`Shared` with `KindUnsupported`.
   - **Own (`Partial`):** `emit_expr.spur` forwards `Own` handles as linear-memory values; nested `Own<T>` drop-hook tables are Native/VM-only.
   - **Fibers / GPU (`Simulated / Driver FFI`):** `async_fibers.spur` + `emit_async.spur` lower `scope`/`spawn`/`select`/channels to `spur_fiber_run` + an async JSPI host bridge script (`asyncRuntimeHelperScript`), pairing with `spur-web` (`spur_web_runtime.mjs` exporting `bootSpurWebApp` + auto-emitted `spur_web_runtime.d.mts`, plus `audio_host.mjs` / `stdlib/platform/web_audio.spur` and `stdlib/gfx/draw{2d,3d}_webgpu*.spur` / `stdlib/platform/web_gpu*.spur`) for real Browser & Dawn WebGPU 2D/3D graphics and WebAudio.
7. **WASI Preview 2 + WIT (`backends/wasm/wasi_p2.spur`, `backends/wasm/wit_emit.spur`):**
   - **CLI:** `spur emit wit`, `spur emit wasi`, `spur build --target wasi` (writes standalone WASI CLI core `.wasm`), `spur build --target component` (writes core `.wasm` + companion `.wit`) (`target(wasi)`).
   - **Scope:** WASI CLI (`--target wasi`) supports full SPUR programs (excluding `concurrent`/`hw`/unsupported collections), emitting a zero-JS-glue core `.wasm` importing `wasi_snapshot_preview1::fd_write` / `proc_exit` and exporting `memory`, `cabi_realloc`, module functions, and `_start` runnable directly under `wasmtime run`. WASI Preview 2 component exports (`--target component`) omit `_start`, emit Canonical ABI scalar adapters alongside a companion `.wit` interface (`package spur:<name>@0.1.0;` with reserved WIT package/world identifiers escaped), and support scalar Canonical ABI signatures (cleanly rejecting non-scalar composite `record`/`choice`/`String`/`List`/`Map` component exports until linear-memory lifting/lowering lands); compose into a WASI Preview 2 binary component via `wasm-tools component embed app.wit app.wasm -o embedded.wasm && wasm-tools component new embedded.wasm -o app.component.wasm`. Standalone `spur emit wit` emits full WIT type declarations (`record`, `enum`, `variant`, `option`, `result`, `list`). Validated by `wasm-tools` and `wasmtime`.
   - **Unsupported:** Explicitly rejects `effects [concurrent]` (JSPI fibers), `effects [hw]`, non-scalar composite/string exports in `--target component` mode, `Int128`/`UInt128` in WIT, and public `Secret<T>` exports.
8. **TypeScript `.d.ts` / `.d.mts` (`backends/hosts/ts_dts.spur`, `backends/wasm/wasm_dts.spur`):**
   - **CLI:** `spur emit ts-dts` / `spur emit dts` (standalone `.d.ts`), `spur emit js --dts` (companion `.d.mts` for `.mjs` ESM outputs, `.d.ts` for `.js`), `spur emit wasm --dts` (standalone `.wasm.d.ts`), `spur build --target wasm --dts` (companion `.wasm.d.mts` matching `.wasm.mjs`), and auto-emitted `spur_web_runtime.d.mts` in `spur build --target web` (`target(ts-dts)`).
   - **Scope:** Exact runtime-matched strict TypeScript declarations (`bigint` for SPUR integers, `number` for `Float32`/`Float64`, `$case` discriminated unions for `choice`, `SpurRef<T>` for `edit` parameters, `SpurList`/`SpurMap`/`SpurBytes`/`SpurDecimal` runtime types). Loader exports match each emitted runtime surface: `instantiateSpur(wasmBytes: Uint8Array | ArrayBuffer, ...)` for `build --target wasm` (`.wasm.mjs` / `.wasm.d.mts`), and `bootSpurWebApp(wasmSource: Uint8Array | ArrayBuffer | string | URL, ...)`, `createSpurWebHost`, plus all re-exported `spur-web` helpers for `build --target web` (`spur_web_runtime.mjs` / `spur_web_runtime.d.mts`). Explicitly rejects public `Secret<T>` exports. Validated with `tsc --noEmit --strict`.

### Embedded Bare-Metal & PLC Targets (`Embedded`, `Structured Text`)
9. **Embedded Bare-Metal (`backends/text/c11_embedded.spur`, `backends/llvm/embedded_targets.spur`):**
   - **CLI:** `spur emit c11 --freestanding [--header] [--fault=abort|flag] [--abi=native|c]`, `spur emit c-header`, `spur emit llvm --target=cortex-m4|riscv32|riscv64`, `spur build --target=cortex-m4|riscv32|riscv64 --no-runtime` (`target(embedded)`).
   - **Scope:** Zero-heap, zero-libc bare-metal codegen permitting `effects none` and `effects [hw]` only (`8 KiB` stack budget, `ScrubStackOnly`, `TrapOutFlag`). Freestanding C11 emits only `<stdbool.h>`, `<stddef.h>`, `<stdint.h>`, weak `spur_embedded_trap` (`--fault=abort`) or ISR-safe non-halting `spur_last_fault`/`spur_clear_fault`/`*_checked` (`--fault=flag`), plus C/C++20-compatible `.h` headers (`--header`, `--abi=c`). Explicit `export "..."` symbol names are preserved verbatim in emitted freestanding C11 sources and `.h` headers (while `--abi=c` additionally emits unmangled C-ABI wrappers for unique public functions). LLVM bare-metal presets configure exact triples, data layouts, and CPU features for Cortex-M4 (`thumbv7em-none-eabihf`), RISC-V 32 (`riscv32-unknown-none-elf`), and RISC-V 64 (`riscv64-unknown-none-elf`) with zero OS/libc/runtime undefined symbols.
   - **Unsupported:** Explicitly rejects `alloc`, `io`, `net`, `concurrent`, `ffi`, heap containers, and runtime calls.
10. **Structured Text (`backends/devices/structured_text.spur`, `st_*.spur`):**
    - **CLI:** `spur emit st` (`target(st)`).
    - **Scope:** Zero-heap IEC 61131-3 PLC emitter allowing `effects [hw]` (plus `BoardManifest` located I/O declarations via `emitStructuredTextWithBoard`), `Float64`, `64 KiB` stack, and `VAR_IN_OUT` `SPUR_FAULT` / `SPUR_FAULT_CODE` propagation for checked arithmetic and contracts. Explicitly rejects heap containers, `Int128`, payload-carrying `choice`, fibers, GPU stages, and `Secret<T>`.

### Verified Zero-Heap GPU Targets (5 Hardware GPU Backends: `Apple MSL 3.1`, `SPIR-V 1.6`, `WGSL`, `HLSL DX12`, `CUDA C` — plus `GLSL`; Deterministic `GPU-VM` in §2.2)
11. **WGSL (`backends/devices/wgsl*.spur`) & GLSL (`backends/devices/glsl*.spur`):**
    - **CLI:** `spur emit wgsl` (`target(wgsl)`), `spur emit glsl` (`target(glsl)`).
    - **Effects & Types:** `effects none` only (`limits.spur`); rejects heap containers, `Secret<T>`, `Int128`, `Float64`, payload-carrying `choice`, and fibers. Supports G0 `compute`/`vertex`/`fragment` stages, `Uniform`/`Storage`/`Workgroup`, first-class `Texture2d`/`Sampler` bindings and `textureSample`/`textureSampleLevel` in `@gpu` shaders, barriers, `Float16`/vectors/matrices, payload-free `choice` (`u32`), `$gpu.sample_*`, and `$unchecked` bounds elision.
    - **Checked Arith & Contracts (`Full`):** Pre-lowered by `ir/check_lower.spur` to `MirTrapIf` setting `spur_fault = 1u`.
12. **SPIR-V 1.6 (`backends/devices/spirv_*.spur`) & Apple MSL 3.1 (`backends/devices/msl_*.spur`):**
    - **CLI & Entrypoints:** Wired directly on CLI via `spur emit spirv` and `spur emit msl` (`shell/emit_targets.spur`), alongside library APIs (`emitSpirvBinary`/`emitSpirvShaders`/`emitSpirvConfigured`, `emitMslSource`/`emitMslShaders`, plus Milestone G4 `emitSpirv{RayQueryShader,TaskShader,MeshShader,CoopMatGemm}` and `emitMsl{RayQueryShader,ObjectMeshShader,SimdgroupGemm,FlashAttention}`). Validated by `spirv-val` and live Apple Metal 3.1 GPU execution.
    - **GPU Stages (`Full`):** G0 `compute`/`vertex`/`fragment`, first-class `Texture2d`/`Sampler` bindings and `textureSample`/`textureSampleLevel` in `@gpu` shaders (SPIR-V 1.6 `OpTypeImage`/`OpTypeSampler`/`OpSampledImage` + MSL 3.1 `texture2d`/`sampler` slots), `$unchecked` elision, plus G4 ray-query (`SPV_KHR_ray_query` / `metal::raytracing`), Task/Object/Mesh shaders, and Tensor Core Cooperative Matrices (`SPV_KHR_cooperative_matrix` / `simdgroup_matrix`).
    - **Checked Arith (`Partial`) & Contracts (`Full`):** Both emitters lower `MirTrapIf` statements to `spur_fault` traps, while raw `MirExpressionBinary` nodes emit target arithmetic instructions directly unless pre-lowered.
13. **HLSL DX12 Shader Model 6.6 (`backends/devices/hlsl_*.spur`):**
    - **CLI:** `spur emit hlsl [--sm=6_6]` (`target(hlsl)`).
    - **Scope:** Built on shared `gpu_lower.spur` IR; emits SM 6.6 `compute`/`vertex`/`fragment` stages, `ConstantBuffer`/`StructuredBuffer`/`RWStructuredBuffer` (`bN`/`tN`/`uN`), `Texture2D`/`SamplerState` (`tN`/`sN`) with `textureSample`/`textureSampleLevel`, `groupshared` workgroup arrays, non-divergent `GetDimensions` bounds guards (flagging out-of-bounds accesses via `InterlockedOr(spur_fault[0], 3u)` and predicating/skipping the access without early `return` divergence across workgroup barriers; `$unchecked` elision supported), `column_major` matrices + `mul`, Wave intrinsics (`WaveActiveSum`, `WaveReadLaneAt`, `WaveActiveBallot`), payload `MirMatch` lowering, plus DXR 1.1 `RayQuery` and SM 6.5 Amplification/Mesh emitters (`hlsl_rt_mesh.spur`). Validated via `glslangValidator -D -V --target-env vulkan1.2` + `spirv-val`.
    - **Unsupported:** Rejects `Float64`, `Int128`, heap containers, `Secret<T>`, and GPU resource parameters on helper functions via `TargetHlsl` diagnostics.
14. **CUDA C `sm_80+` (`backends/devices/cuda_*.spur`, `stdlib/gpu/cuda/ffi.spur`):**
    - **CLI:** `spur emit cuda [--arch=sm_80|sm_86|sm_89|sm_90]` (`target(cuda)`).
    - **Scope:** Built on shared `gpu_lower.spur` IR; emits `extern "C" __global__ __launch_bounds__(...)` compute kernels, `__device__` helpers, `__shared__` workgroup arrays, non-divergent length-paired bounds guards (flagging out-of-bounds accesses via atomic `spur_fault` and predicating/skipping the access without early `return` divergence across `__syncthreads()` barriers; `$unchecked` elision supported), `Float64` support on `sm_80+`, warp shuffle/ballot intrinsics, Tensor Core `wmma` GEMM/FlashAttention + C-ABI host launcher (`cuda_wmma.spur`), and a guarded freestanding preamble compatible with both NVIDIA `nvcc` and `clang -x cuda --cuda-device-only -nocudalib -nocudainc -S` PTX compilation.
    - **Unsupported:** Explicitly rejects graphics stages (`vertex`, `fragment`), pre-Ampere architectures (`< sm_80`), heap containers, `Int128`, and `Secret<T>` via `TargetCuda` diagnostics.
