# Chapter 10 — Multi-Target & GPU Programming

Shipping software across CPUs, browsers, microcontrollers, and GPUs usually means splitting your project into three or four incompatible languages glued together with fragile preprocessors and hand-written byte layouts: C `#ifdef` mazes for OS/platform code, raw C or assembly for bare-metal boards, and separate WGSL/MSL/GLSL/SPIR-V shader files whose struct padding quietly drifts out of sync with host code. Spur takes a distinct path: **one value-first language from bare-metal Cortex-M4/RISC-V chips to desktop/mobile/WASM hosts to WGSL/MSL/SPIR-V/WebGL2 GPU kernels—with zero `#ifdef` preprocessors, compile-time cross-ABI `gpu_layout` checking, statically proved GPU barrier uniformity, prover-elided GPU bounds checks (`--elide-proved`), and a static 8 KiB bare-metal stack budget with zero runtime.**

---

## 1. Why This Exists in Spur's Paradigm

Spur is **not** C/C++ with textual `#ifdef` macros, **not** CUDA's vendor-locked C++ dialect, and **not** a thin shader-string wrapper bolted onto a host language. Multi-target compilation and GPU safety fall directly out of Spur's typed AST, effect lattice, and prover:

- **Zero `#ifdef` rot.** Platform differences use typed `default` / `target(...)` function sections or compile-time-folded `targetOs()` branches. Every `target(...)` branch is parsed, typechecked, and safety-checked on every build—never hidden behind an inactive preprocessor macro that breaks only on Windows or WASM CI.
- **Zero host↔GPU struct drift.** Declaring a `gpu_layout record` makes the compiler compute exact `std140`, `std430`, and Apple Metal byte offsets for every field up front. Any non-portable type (`Bool`, `String`, heap containers) or cross-ABI padding hazard (like a `Float32` after a `Vec3f`) is rejected at compile time with an exact alignment hint before a single shader runs.
- **Zero GPU barrier deadlocks, proved statically.** Calling `workgroupBarrier()` or `storageBarrier()` inside a branch or loop whose condition depends on a thread-varying value (`localInvocationIndex()`, `globalInvocationId()`, or storage reads) is a compile-time error (`frontend/flat_check/gpu_uniformity.spur`).
- **Safe GPU traps by default, zero-overhead when proved.** Out-of-bounds storage/workgroup reads and arithmetic faults record exact `TrapCode` `1..6` via a barrier-safe first-fault-wins atomic protocol (`spur_fault`) without divergent early returns. Pass `--elide-proved` and Spur's prover deletes every bounds check it can prove statically—leaving unchecked speed on proved accesses and traps on everything unproven.
- **Real bare-metal without a separate dialect.** Pure (`effects none`) and hardware-only (`effects [hw]`) Spur code compiles straight to freestanding C11 (`--freestanding --fault=flag`) or zero-runtime ARM Cortex-M4 / RISC-V objects (`--target cortex-m4`, `--no-runtime`), with zero heap types, zero runtime symbols, and a static 8 KiB call-chain stack cap (`backends/llvm/embedded_targets.spur`).

---

## 2. Simple Mental Model

Picture **one master blueprint printed for four different workshops**—a desktop machine shop (Native/LLVM), a sandboxed browser booth (WASM/WASI), a tiny battery-powered controller board (Bare-Metal/Freestanding C11), and a stadium of thousands of synchronized workers (GPU):

1. **`default` / `target(...)` = one doorway, specialized workbenches behind it.**
   The function signature (name, parameters, return type, effects, contracts) is identical everywhere. Inside, `default` is the portable workbench every workshop can use, and optional `target(wasm)` or `target(darwin)` blocks swap in a faster or OS-specific workbench when building for that workshop. If both an OS override (`darwin`) and a backend override (`native`) exist, the more specific **OS override wins** (`OS > backend > default`).
2. **`targetOs()` = compile-time signpost removal.**
   Writing `if targetOs() == "darwin" ...` lets the compiler know which OS you are targeting *before* code generation, so untaken OS branches (and any OS-only `extern` calls inside them) are pruned completely before MIR emission.
3. **`gpu_layout record` = a universal shipping crate.**
   WGSL (`std140`/`std430`), SPIR-V, and Apple Metal all have slightly different shelf-spacing rules. Marking a record `gpu_layout` makes the compiler measure the crate against all three rulebooks simultaneously; if even one field lands on a different byte offset across APIs, the compiler stops and tells you the exact padding or vector width to use.
4. **GPU stages & barrier uniformity = synchronized stadium drills.**
   Every `gpu compute`, `gpu vertex`, and `gpu fragment` function is strictly pure (`effects none`) and non-recursive. Inside `gpu compute`, `workgroupBarrier()` is a whistle where every worker in the workgroup must meet before anyone moves on. Spur's uniformity checker tracks which values are the same for every worker (**uniform**) vs. per-worker (**divergent**) and refuses to let you blow the whistle inside a per-worker `if` or loop.
5. **Freestanding & bare-metal = packing strictly for a backpack.**
   Targeting `cortex-m4`, `riscv32`, `riscv64`, `--no-runtime`, or `--freestanding` checks your luggage at the gate: only `effects none` and `effects [hw]`, zero heap types (`String`, `Bytes`, `List`, `Map`, `Own`), zero hosted runtime calls, and an 8 KiB static stack cap.

---

## 3. How to Use It

### Zero-`#ifdef` Dispatch (`default` / `target(...)`) & `targetOs()`

Every multi-target function omits `do`, begins with a mandatory `default` block, and adds zero or more `target(<name>)` sections (`types/targets.spur`, `frontend/flat/parse_contracts.spur`). When compiling, `ir/flat_mono.spur::targetBody` picks **OS override first**, then **backend override**, then **`default`**.

For inline OS checks, `targetOs()` folds at compile time (`ir/flat_branches.spur::staticTargetOsCondition`), pruning unreachable branches before MIR lowering:

```spur
namespace examples.multitarget
  -- Backend overrides: `default` is mandatory; `c11` normalizes to `c`.
  function platformPointerBytes() returns Int
  default
    return 8
  target(wasm)
    return 4
  target(embedded)
    return 4
  target(c)
    return 8
  target(native)
    return 8
  end

  -- OS overrides take precedence over `target(native)` when compiling for that OS.
  function pathSeparatorCode() returns Int
  default
    return 47
  target(windows)
    return 92
  target(darwin)
    return 47
  target(linux)
    return 47
  end

  -- Compile-time `targetOs()` folding: untaken branches vanish before MIR.
  function isApplePlatform() returns Bool
  do
    if targetOs() == "darwin" or targetOs() == "ios"
      return true
    end
    return false
  end
end
```

### GPU Programming: `gpu_layout`, Stages, Barriers & Compile-Time Embedding

Write host-shared layouts (`gpu_layout record`), shaders (`gpu compute(workgroup = (X, Y, Z))`, `gpu vertex`, `gpu fragment`), and compile-time embedded shader strings (`gpuShaderWgsl`, `gpuShaderMsl`, `gpuShaderSpirvHex`, and `*Pair`) in one file:

```spur
namespace examples.gpu_demo
  -- Portable host<->device layout: verified identically across std140, std430, and Metal.
  gpu_layout record FrameParams
    tint: Vec4f
    gain: Float32
    count: UInt32
    pad0: UInt32
    pad1: UInt32
  end

  -- Compute shader using Workgroup shared memory and a statically proved uniform barrier.
  gpu compute(workgroup = (64, 1, 1)) function shareWorkgroup(
    input: StorageRead<Float32>,
    edit output: StorageReadWrite<Float32>,
    edit scratch: Workgroup<Float32>
  )
  do
    let lane = localInvocationIndex()
    let globalId = vec3uGet(globalInvocationId(), 0)
    let sample = storageReadAt(input, globalId)
    workgroupWriteAt(edit scratch, lane, sample)
    workgroupBarrier()
    let shared = workgroupReadAt(scratch, lane)
    storageWriteAt(edit output, globalId, shared * 2.0)
  end

  -- Vertex shader using `gpuVertexIndex()` and uniform data.
  gpu vertex function quadVertex(params: Uniform<FrameParams>, position: Vec3f, uv: Vec2f) returns Vec4f
  do
    let vertexId = gpuVertexIndex()
    let config = uniformRead(params)
    let bias = vertexId as Float32 * 0.0 + vec2fGet(uv, 0) * 0.0
    let lifted = vec4fNew(vec3fGet(position, 0), vec3fGet(position, 1), vec3fGet(position, 2), 1.0)
    return vec4fAdd(vec4fMul(lifted, config.tint), vec4fSplat(bias))
  end

  -- Fragment shader sampling a typed `Texture2d` with a `Sampler`.
  gpu fragment function texturedFragment(albedo: Texture2d, linearSampler: Sampler, uv: Vec2f) returns Vec4f
  do
    return textureSample(albedo, linearSampler, uv)
  end
end
```

Compile the exact same file to WebGPU WGSL, Apple MSL 3.1, or Vulkan SPIR-V 1.6—or embed compiled shaders as zero-runtime string constants right inside host code via `gpuShaderWgsl(shareWorkgroup)` / `gpuShaderMslPair(quadVertex, texturedFragment)`:

```text
spur check docs/language/examples/10_multitarget_gpu/good_gpu.spur
spur test docs/language/examples/10_multitarget_gpu/good_gpu.spur
spur emit wgsl docs/language/examples/10_multitarget_gpu/good_gpu.spur
spur emit msl docs/language/examples/10_multitarget_gpu/good_gpu.spur
spur emit spirv docs/language/examples/10_multitarget_gpu/good_gpu.spur
```

**Prover-elided GPU bounds (`--elide-proved`):** Run `spur emit wgsl --elide-proved --entry examples::gpu_demo::shareWorkgroup docs/language/examples/10_multitarget_gpu/good_gpu.spur`. Because `workgroup = (64, 1, 1)` statically implies `localInvocationIndex() < 64`, Spur's GPU bounds prover (`prove/gpu_elision.spur`) deletes **both** the write and read bounds checks on `scratch`, emitting direct `scratch[lane]` indexing while keeping the bounds checks on unproven `input`/`output` storage accesses intact.

### Bare-Metal & Freestanding (`--freestanding`, `--no-runtime`, Embedded Presets)

Any pure (`effects none`) or hardware-only (`effects [hw]`) module using fixed-size values (`Int`, `Float`, `Bool`, `Array<T, N>`, plain records/choices, `flags`, `unit`) compiles cleanly with zero heap and zero runtime:

```spur
  function sensorAverage(samples: Array<Int, 4>) returns Int
    guarantees alloc = 0, rc = 0, locks = 0, no_recursion, deterministic
  do
    let total = arrayGet(samples, 0) + arrayGet(samples, 1) + arrayGet(samples, 2) + arrayGet(samples, 3)
    return total / 4
  end

  export "spur_clamp_reading" function clampReading(value: Int, limit: Int) returns Int
    requires limit > 0 and limit <= 10000
    ensures result >= -limit and result <= limit
    guarantees alloc = 0, rc = 0, locks = 0, no_recursion, deterministic
  do
    if value > limit
      return limit
    end
    if value < -limit
      return -limit
    end
    return value
  end
```

Emit freestanding C11 (with either trap-abort or out-parameter fault flags) or bare-metal LLVM IR for ARM Cortex-M4 / RISC-V:

```text
spur emit c --freestanding docs/language/examples/10_multitarget_gpu/good_multitarget.spur
spur emit c --freestanding --fault=flag --header docs/language/examples/10_multitarget_gpu/good_multitarget.spur
spur emit llvm --target cortex-m4 docs/language/examples/10_multitarget_gpu/good_multitarget.spur
spur build --target cortex-m4 -o firmware.ll docs/language/examples/10_multitarget_gpu/good_multitarget.spur
```

Notice that passing `--target cortex-m4`, `--target riscv32`, or `--target riscv64` automatically enables `--freestanding` and `--no-runtime`, swaps hosted trap hooks for `@llvm.trap()`, rejects heap types/effects, and enforces the 8 KiB static stack budget (`backends/llvm/embedded_targets.spur`). (`spur build --target cortex-m4 -o firmware.o` compiles directly to a bare-metal `.o` object on files without `guarantees`/`flags`; see the queued `symbol_syntax.spur` Batch A fix below for `.o` builds on files that include `guarantees` or `flags`.)

### Hardware Registers & Atomics Overview (`effects [hw]`)

Bare-metal and firmware modules talk to memory-mapped hardware through `effects [hw]` (`frontend/flat_check/builtin_signatures.spur:31-65`):
- **Typed registers (canonical direction):** Acquire handles inside `unsafe` via `deviceFromAddress<T>(addr) returns InputRegister<T>` or `deviceOutputFromAddress<T>(addr) returns OutputRegister<T>` (`OutputRegister<T>` is a linear `must record`). Read with `readRegister(reg)` (`effects [hw]`), write with `writeRegister(edit reg, val)` (`effects [hw]`), and linearly release outputs with `releaseOutputRegister(take reg)`.
- **Hardware atomics & fences (`unsafe`, `effects [hw]`):** `atomicLoad`, `atomicStore`, `atomicCompareSwap`, `atomicFetchAdd`/`Sub`/`And`/`Or`/`Xor`/`Xchg`, and `memoryFence` parameterized by `choice MemoryOrder` (`Relaxed`, `Acquire`, `Release`, `AcqRel`, `SeqCst`).

> [!NOTE]
> Full rules for `unsafe`, `extern function`, `export "c_sym"`, raw pointer/register acquisition, and `[unsafe]` namespace policies live in **Chapter 11 (FFI & Unsafe Boundary)**.

---

### Won't Compile (By Design)

**1. `target(...)` without a preceding `default` body** — every multi-target function must remain portable across all targets (see [`bad_target_no_default.spur`](./examples/10_multitarget_gpu/bad_target_no_default.spur)):

```spur
-- Won't compile: `target(...)` override requires a preceding `default` body.
function missingDefault() returns Int
target(darwin)
  return 1
end
```

**2. Declaring host effects on a GPU shader** — GPU kernels must be strictly pure (`effects none`; see [`bad_gpu_effect.spur`](./examples/10_multitarget_gpu/bad_gpu_effect.spur)):

```spur
-- Won't compile: GPU shader cannot declare forbidden effect `[io]`.
gpu compute(workgroup = (64, 1, 1)) function badEffectKernel(
  edit output: StorageReadWrite<Float32>
)
  effects [io]
do
  let index = vec3uGet(globalInvocationId(), 0)
  storageWriteAt(edit output, index, 1.0)
end
```

**3. Calling `workgroupBarrier()` inside thread-dependent control flow** — prevents GPU barrier deadlocks statically (see [`bad_gpu_divergent_barrier.spur`](./examples/10_multitarget_gpu/bad_gpu_divergent_barrier.spur)):

```spur
-- Won't compile: divergent `if` condition tainted by `localInvocationIndex()`.
gpu compute(workgroup = (64, 1, 1)) function divergentBarrier(
  edit scratch: Workgroup<Float32>
)
do
  let lane = localInvocationIndex()
  workgroupWriteAt(edit scratch, lane, 1.0)
  if lane < 32
    workgroupBarrier()
  end
end
```

**4. Non-portable `Bool` or cross-ABI `Vec3f` tail hazard in `gpu_layout record`** — catches silent host↔GPU byte drift before codegen (see [`bad_gpu_layout_abi.spur`](./examples/10_multitarget_gpu/bad_gpu_layout_abi.spur)):

```spur
-- Won't compile: `Bool` is not host-shareable in GPU buffers (use `UInt32`/`Int32`).
gpu_layout record BadBoolBuffer
  enabled: Bool
  gain: Float32
end

-- Won't compile: `weight` lands at std140/std430 offset 12 vs Metal offset 16 after `Vec3f`.
gpu_layout record BadVec3Tail
  position: Vec3f
  weight: Float32
end
```

---

## 4. Good to Know & Edge Cases

### Authoritative Target Capability Matrix (`backends/caps.spur`)

Every backend target is governed by one typed capability preset in `backends/caps.spur::capabilitiesFor` and `executionKind`:

| `TargetId` | `target(...)` Key | Heap | `Int128` | `Float64` | Stack Budget | Trap Style | Secret Scrub | Allowed Effects |
|---|---|---|---|---|---|---|---|---|
| `TargetLlvm` | `native` | Yes | Yes | Yes | 8 MiB | `TrapHardware` | `ScrubFull` | All 9 |
| `TargetVm` | `native` | Yes | Yes | Yes | 8 MiB | `TrapReturnFault` | `ScrubBestEffort` | All 9 |
| `TargetWasm` | `wasm` | Yes | Yes | Yes | 1 MiB | `TrapHardware` | `ScrubFull` | All 9 *(fibers via JSPI; no Set/Queue/Pool/Shared)* |
| `TargetWasi` | `wasi` | Yes | Yes | Yes | 1 MiB | `TrapHardware` | `ScrubFull` | All except fibers *(no Set/Queue/Pool/Shared)* |
| `TargetC11` | `c` *(alias `c11`)* | Hosted: Yes / Freestanding: No | Yes | Yes | 1 MiB | `TrapOutFlag` | `ScrubStackOnly` | Hosted: All except fibers *(no Set/Queue/Pool/Shared)*; Freestanding: `none`, `hw` |
| `TargetEmbedded` | `embedded` | No | No | Yes | **8 KiB** | `TrapOutFlag` | `ScrubStackOnly` | `none`, `hw` |
| `TargetTypeScriptDts` | `ts-dts` *(CLI only)* | Yes | Yes | Yes | 1 MiB | `TrapHostCallback` | `ScrubFull` | Declarations only |
| `TargetWgsl` | `wgsl` | No | No | No | 16 KiB | `TrapOutFlag` | `ScrubNone` | `none` only |
| `TargetGlsl` | `glsl` | No | No | No | 16 KiB | `TrapOutFlag` | `ScrubNone` | `none` only |
| `TargetSpirv` | `spirv` | No | No | No | 16 KiB | `TrapOutFlag` | `ScrubNone` | `none` only |
| `TargetMsl` | `msl` | No | No | No | 16 KiB | `TrapOutFlag` | `ScrubNone` | `none` only |

### GPU Fault Protocol, WebGL2 ESSL 3.00 Limits & Internal Groundwork

- **`default`/`target(...)` functions under `spur prove`:** Today, `default`/`target(...)` multi-target dispatch functions are skipped/unanalysed by `spur prove` (see Chapter [08](./08_contracts_ghost_and_verification.md)). Keep proof-heavy kernels in plain portable functions and call them from thin `default`/`target(...)` wrappers (or prove individual kernels with `spur prove --entry <fn>`).
- **Barrier-safe GPU fault protocol (`backends/devices/gpu_trap_emit.spur`):** On WGSL, MSL, and SPIR-V, checked arithmetic and buffer bounds faults record the first `TrapCode` (`1..6`) via atomic compare-and-exchange (`0u -> code`) into `spur_fault` and predicate subsequent writes/loads with a per-lane `spur_lane_faulted` boolean—so faulted threads still reach `workgroupBarrier()` without deadlocking the GPU. Pass `--elide-proved` (or `--proofs <bundle>`) to erase statically proved checks, or `--no-fault` to emit unchecked shaders without `spur_fault`.
- **WebGL2 ESSL 3.00 limits (`backends/devices/glsl_webgl.spur`, `glsl_webgl_validate.spur`):** `spur emit glsl` targets WebGL2 ESSL 3.00 exclusively:
  - Supports `gpu vertex` and `gpu fragment` only (no `gpu compute`, no `StorageRead`/`StorageReadWrite` SSBOs, no `Workgroup` shared memory, no `Float16`/`Vec2h`/`Vec4h`, no bit-count builtins).
  - Emits one shader entry per output file—keep each WebGL2 vertex or fragment shader in its own file today (passing `--entry NAME` on a multi-shader file currently hits a queued Batch A filter bug in `shell/emit_dispatch.spur:206` where unselected descriptors remain in `shaders` passed to `validateGlslEssl300`).
  - Because WebGL2 ESSL 3.00 uses combined `sampler2D` rather than separate `Texture2d` + `Sampler` bindings, typed `textureSample`/`textureSampleLevel` is rejected on `emit glsl` today while WGSL, MSL, and SPIR-V support it natively. Legacy channel-by-channel `gpuSampleR`/`gpuSampleG`/`gpuSampleB`/`gpuSampleA` remain as the temporary ESSL 3.00 fallback until Batch C lowers `textureSample` to combined `sampler2D`.
- **WGSL single-file vs. host-helper note:** `spur emit wgsl` without `--entry` inspects all non-test functions in the file, so host helper functions returning `String` (like wrappers calling `gpuShaderWgsl(...)`) should either live in a separate host file, inside `test` blocks, or be excluded via `--entry <shaderName>`.
- **Stage-specific GPU intrinsic rules:**
  - `gpuVertexIndex()` and `gpuInstanceIndex()` are restricted to `gpu vertex` (`frontend/flat_check/gpu_recursion.spur:107-117`).
  - `textureSample(tex, samp, uv)` (implicit derivatives) is restricted to `gpu fragment`; use `textureSampleLevel(tex, samp, uv, lod)` in `gpu vertex` and `gpu compute` (`gpu_recursion.spur:119-134`).
  - Compute workgroup dimensions must be positive literals with `X * Y * Z <= 1024` (`frontend/flat_check/gpu_stages.spur:45-114`).
  - `gpu compute` must return `Unit` (`gpu_stages.spur:238-241`); direct, mutual, and helper recursion are forbidden in all GPU stages (`gpu_recursion.spur:153-160`).
- **Internal GPU groundwork & external `spur-gfx` (honest status):**
  - User-facing GPU shader stages in `.spur` source today are strictly **`gpu compute`**, **`gpu vertex`**, and **`gpu fragment`**.
  - `backends/vm/gpu_vm.spur` (deterministic CPU compute-workgroup VM), `backends/devices/{spirv,msl}_{rt,mesh_coopmat}.spur` (ray-query, mesh-shader, and cooperative-matrix emitter primitives), and `ir/mono_gpu_layout.spur` (layout-descriptor / byte-packer groundwork) remain intact as **internal compiler library groundwork** with no surface `.spur` syntax or CLI flag yet.
  - Higher-level GPU drivers, graphics kits, and tensor libraries (`stdlib/gpu/` and `stdlib/tensor/`) live in the separate **`spur-gfx`** repository rather than inside this core `spur` repo.

> [!NOTE]
> **Queued Domain 10 Cleanups:** All working examples in this chapter pass with today's compiler. The following fixes and consolidations are queued for upcoming compiler cleanup batches:
> - **[SAFETY FIX] `mmioAt` `unsafe` gate (Batch A) & `Mmio<T>` consolidation (Batch B):** `frontend/flat_check/builtin_signatures.spur:37` currently declares `mmioAt` without `unsafe`, allowing arbitrary physical-address volatile writes in safe code. Batch A immediately marks `mmioAt` `unsafe`; Batch B removes duplicate `Mmio<T>` (`mmioAt`/`mmioRead`/`mmioWrite`) and consolidates onto the stricter `unsafe` `InputRegister<T>` / linear `must record OutputRegister<T>` API.
> - **[BUG FIX] `spur emit spirv --no-fault` (Batch A):** `shell/emit_dispatch.spur:172` currently routes `TargetSpirv --no-fault` through `wgsl_unchecked::stripWgslModuleFaults` + `emitMirNamedTarget`, which re-injects arithmetic traps during SPIR-V lowering. Batch A wires `TargetSpirv --no-fault` directly to `backends::devices::spirv_emit::emitSpirvUnchecked` and deletes duplicate `backends/devices/wgsl_unchecked.spur` in favor of `ir/gpu_fault_strip.spur`.
> - **[BUG FIX] Reject compute-only GPU intrinsics in `gpu vertex` / `gpu fragment` (Batch A):** `frontend/flat_check/gpu_recursion.spur:101-135` does not yet reject `isComputeOnly` intrinsics (`workgroupBarrier`, `storageBarrier`, `localInvocationId`, `globalInvocationId`, `workgroupId`, `numWorkgroups`, `localInvocationIndex`, `workgroupReadAt`, `workgroupWriteAt`) inside `gpu vertex` / `gpu fragment`. Batch A adds that stage check (while keeping pure helpers called from `gpu compute` working).
> - **[BUG FIX] `shell/symbol_syntax.spur::linkForms()` missing AST tags `76..79` (Batch A):** `linkForms()` only covers AST tags `0..75`, omitting `tagGuarantees` (`76`), `tagGuaranteeItem` (`77`), `tagFlags` (`78`), and `tagFlagMember` (`79`), causing incremental `.o`/binary `spur build` invocations (including `spur build --target cortex-m4 -o firmware.o`) to hit bounds trap 5 on files using `guarantees` or `flags` (`spur emit llvm` and `spur build -o *.ll` are unaffected).
> - **[BUG FIX] Filter unselected shaders before `validateGlslEssl300` on `spur emit glsl --entry` (Batch A):** `shell/emit_dispatch.spur:206` passes all descriptors from `extractGpuShaders` (including `mirFunctionFound == false`) to `emitGlslEssl300Shaders`, causing `--entry NAME` on multi-shader files to fail on unselected shaders.
> - **Drop dead `--es300` flag & stale comments (Batch A):** Removes the no-op `--es300` CLI flag (`shell/cli_validate.spur:111-116, 315`), deleted `|component` in `shell/main.spur:246`, and stale "6 GPU targets / HLSL, CUDA" and "18 execution/emitter targets" comments.
> - **WebGL2 ESSL 3.00 combined `sampler2D` lowering (Batch C):** Lowers canonical `Texture2d`/`Sampler`/`textureSample`/`textureSampleLevel` to combined `sampler2D` on WebGL2 ESSL 3.00 (plus optional `gpuShaderGlsl*` embedding parity) so legacy `gpuSampleR/G/B/A` can be retired cleanly.

---

## 5. Quick-Reference Capability Table

### All 15 Canonical `target(...)` Source Override Names (`types/targets.spur:47`)

| Category | Canonical Names | Notes |
|---|---|---|
| **OS overrides** *(highest priority)* | `darwin`, `linux`, `windows`, `ios`, `android` | Selected over backend overrides when the active target triple matches the OS; also returned by compile-time `targetOs()` |
| **Host / C / Bare-metal backends** | `native`, `wasm`, `wasi`, `c`, `c11`, `embedded` | `c11` normalizes to `c`; `native` covers both LLVM Native and VM |
| **GPU backends** | `wgsl`, `glsl`, `spirv`, `msl` | `ts-dts` is a CLI/profile key only (hyphenated names are not valid `target(...)` source identifiers) |

### GPU Stages, Math Types, Address Spaces & Intrinsics (`frontend/flat_check/gpu_types.spur`)

| Category | Symbols |
|---|---|
| **Shader stages** | `gpu compute(workgroup = (X, Y, Z))` (`X*Y*Z <= 1024`, returns `Unit`), `gpu vertex`, `gpu fragment` (`effects none`, non-recursive, non-generic) |
| **Portable layout** | `gpu_layout record` (optional `align(N)`; checked identically across `std140`, `std430`, Metal; allows `Float32`, `Int32`, `UInt32`, `Float16`, GPU vectors/matrices, payload-free `choice`, `Array<T, N>`, nested `gpu_layout record`) |
| **Unified math types** | `Float16` *(GPU layout only)*, `Vec2f`, `Vec3f`, `Vec4f`, `Vec2h`, `Vec4h`, `Vec2i`, `Vec3i`, `Vec4i`, `Vec8i`, `Vec16u8`, `Vec2u`, `Vec3u`, `Vec4u`, `Mat2f`, `Mat3f`, `Mat4f` |
| **Address spaces & resources** | `Uniform<T>` (`read`), `StorageRead<T>` (`read`), `StorageReadWrite<T>` (`edit`), `Workgroup<T>` (`edit`, compute only), `Texture2d` (`read`), `Sampler` (`read`) |
| **Compute & stage intrinsics** | `workgroupBarrier()`, `storageBarrier()`, `localInvocationId()`, `globalInvocationId()`, `workgroupId()`, `numWorkgroups()`, `localInvocationIndex()`, `gpuVertexIndex()` *(vertex)*, `gpuInstanceIndex()` *(vertex)* |
| **Buffer & texture ops** | `uniformRead`, `storageReadAt`, `storageReadWriteAt`, `storageWriteAt`, `workgroupReadAt`, `workgroupWriteAt`, `textureSample` *(fragment)*, `textureSampleLevel` *(any GPU stage)* |
| **Compile-time shader embedding** | `gpuShaderWgsl(fn)`, `gpuShaderMsl(fn)`, `gpuShaderSpirvHex(fn)`, `gpuShaderWgslPair(vs, fs)`, `gpuShaderMslPair(vs, fs)`, `gpuShaderSpirvHexPair(vs, fs)` |

### CLI Targets, Bare-Metal Presets & Key Flags (`shell/target_registry.spur`, `cli_validate.spur`)

| Command / Flag | Supported Values & Behavior |
|---|---|
| `spur emit <target>` | `llvm`, `native`, `wasm`, `wasi`, `c`, `c11`, `c-header`, `embedded`, `ts-dts`/`dts`, `wgsl`, `glsl`, `spirv`, `msl`, `smt`/`smt2`, `lean`, `quint` |
| `spur build --target <t>` | `native`, `llvm`, `wasm`, `wasi`, `web`, `ios`, `android`, embedded presets (`cortex-m4`, `riscv32`, `riscv64`), or custom 3/4-part LLVM triples |
| **Embedded presets** | `cortex-m4` (`thumbv7em-none-eabihf`), `riscv32` (`riscv32-unknown-none-elf`), `riscv64` (`riscv64-unknown-none-elf`) — auto-enable `--freestanding` and `--no-runtime` with 8 KiB stack cap |
| **Freestanding / C11 flags** | `--no-runtime` (`emit llvm` / `build native`), `--freestanding` (`emit c11|llvm` / `build native`), `--fault=abort\|flag`, `--abi=native\|c`, `--header` (`emit c11`/`c-header`) |
| **GPU optimization / safety flags** | `--elide-proved` (prover-driven GPU bounds elision), `--proofs <bundle>`, `--no-fault` (unchecked GPU emission without `spur_fault`), `--entry <name>` (select shader entry) |

### Runnable Fixtures

- Working multi-target & freestanding example (`default`/`target(...)`, `targetOs()` folding, `Array<Int, 4>` pure kernel, C-ABI `export`; verified with `check`, `test`, `emit c --freestanding`, `emit llvm --target cortex-m4`): [`examples/10_multitarget_gpu/good_multitarget.spur`](./examples/10_multitarget_gpu/good_multitarget.spur)
- Working GPU example (`gpu_layout record`, `gpu compute`/`vertex`/`fragment`, `Uniform`/`StorageRead`/`StorageReadWrite`/`Workgroup`/`Texture2d`/`Sampler`, `workgroupBarrier`, `gpuShaderWgsl`/`gpuShaderMslPair`; verified with `check`, `test`, `emit wgsl`, `emit wgsl --elide-proved`, `emit msl`, `emit spirv`): [`examples/10_multitarget_gpu/good_gpu.spur`](./examples/10_multitarget_gpu/good_gpu.spur)
- Rejected `target(...)` without `default`: [`examples/10_multitarget_gpu/bad_target_no_default.spur`](./examples/10_multitarget_gpu/bad_target_no_default.spur)
- Rejected `gpu compute` declaring `effects [io]`: [`examples/10_multitarget_gpu/bad_gpu_effect.spur`](./examples/10_multitarget_gpu/bad_gpu_effect.spur)
- Rejected `workgroupBarrier()` inside thread-dependent `if`: [`examples/10_multitarget_gpu/bad_gpu_divergent_barrier.spur`](./examples/10_multitarget_gpu/bad_gpu_divergent_barrier.spur)
- Rejected `gpu_layout record` with `Bool` and `Vec3f` cross-ABI tail hazard: [`examples/10_multitarget_gpu/bad_gpu_layout_abi.spur`](./examples/10_multitarget_gpu/bad_gpu_layout_abi.spur)
