# SPUR Unified GPU Architecture & Execution Plan

> **Goal:** Make writing graphics-, compute-, and AI/math-intensive software in SPUR **effortless and ceiling-free**—from a 10-line shader toy to ray-traced 3D engines, fluid simulators, and Tensor Core ML kernels—compiled from one SPUR codebase across **Desktop (macOS/Linux/Windows), Web (WASM + WebGPU/WebGL2), Mobile (iOS/Android), and Headless Compute Servers**.
>
> > [!NOTE]
> > **Repository & Surface Status (Verified against `spur`):**
> > - **Core compiler repo (`spur`):** Ships `gpu compute`, `gpu vertex`, and `gpu fragment` surface stages, `gpu_layout` static `std140`/`std430`/Metal verification, static barrier uniformity & recursion verifiers, GPU bounds proof elision (`--elide-proved`), compile-time shader embedding (`gpuShaderWgsl*`, `gpuShaderMsl*`, `gpuShaderSpirvHex*`), and the 4 GPU emitters (`wgsl`, `msl`, `spirv`, and **WebGL2 ESSL 3.00** `glsl` — vertex/fragment only, not GLSL 450).
> > - **Internal compiler library groundwork (no surface `.spur` syntax or CLI flag yet):** `backends/vm/gpu_vm.spur` (CPU compute-workgroup VM), `backends/devices/{spirv,msl}_{rt,mesh_coopmat}.spur` (ray-query, mesh-shader, and cooperative-matrix emitter primitives), and `ir/mono_gpu_layout.spur` (layout-descriptor / byte-packer groundwork) remain in this repo as internal libraries.
> > - **External `spur-gfx` repo:** Higher-level GPU host drivers, graphics kits, and tensor libraries (`stdlib/gpu/` and `stdlib/tensor/`) moved out of this core compiler repository into the separate **`spur-gfx`** repo.
>
> *Companion documents:* [`language/10_multitarget_and_gpu.md`](./language/10_multitarget_and_gpu.md), [`TENETS.md`](./TENETS.md), [`FEATURE_COMPLETE_PLAN.md`](./FEATURE_COMPLETE_PLAN.md), [`BACKEND_MATRIX.md`](./BACKEND_MATRIX.md), and [`spec/MIR_ABI.md`](./spec/MIR_ABI.md) §7.

---

## 1. Core Architectural Philosophy (Shipped Across Milestones G0–G5)

1. **One language, CPU + GPU:** Shaders and compute kernels are written in regular SPUR (`gpu compute(workgroup = (X, Y, Z))`, `gpu vertex`, `gpu fragment`) using the same unified `Float16`, `Vec2/3/4`, and `Mat2/3/4` math types (`frontend/flat_check/gpu_types.spur`, `ir/simd_operations.spur`).
2. **Zero host↔device drift (compile-time checked):** `gpu_layout record` statically verifies `std140` / `std430` / Metal sizes, alignments, and offsets (`frontend/flat_check/gpu_layout.spur`). (`ir/mono_gpu_layout.spur` provides internal layout-descriptor groundwork; user-facing auto-derived packers have no syntax yet.)
3. **Formal Verification on GPU:**
   - **GPU Buffer Bounds Proof Elision (`prove/gpu_elision.spur`, `ir/elide_apply.spur`):** Proved storage/workgroup accesses rewrite to `$unchecked` intrinsics; unproven accesses retain `spur_fault` traps.
   - **Static Barrier-Uniformity & Recursion Verifiers (`frontend/flat_check/gpu_uniformity.spur`, `gpu_recursion.spur`):** Reject `workgroupBarrier()`/`storageBarrier()` inside invocation-divergent control flow and forbid GPU recursion at compile time.
   - **Deterministic CPU GPU-VM (`backends/vm/gpu_vm.spur`, internal compiler library):** Executes `gpu compute` workgroups deterministically on CPU with barrier synchronization, seeded thread interleaving, and source-level trap diagnostics.
4. **Two-Tier API (lives in external `spur-gfx` repo):**
   - **Easy & High-Level Kits (`spur-gfx`):** `stdlib/gpu/easy.spur`, `stdlib/gpu/compute/` (data-parallel compute, tiled matmul, radix-2 FFT), `stdlib/gpu/canvas/` (2D SDF canvas + glyph atlas), `stdlib/gpu/scene/` (3D math, PBR Cook-Torrance GGX, glTF 2.0).
   - **Zero-Ceiling Native & Frontier Layer (`spur-gfx`):** Vulkan 1.3 driver (`stdlib/gpu/vulkan/`), Metal 3 driver (`stdlib/gpu/metal/`), pure-SPUR BLAS/TLAS SAH BVH & ray-query engine (`stdlib/gpu/raytrace/`), meshlet builder/culler (`stdlib/gpu/mesh/`), CoopMat Tensor Core GEMM/FlashAttention (`stdlib/gpu/coopmat/` + `stdlib/tensor/`), automatic Render Graph compiler & transient memory aliasing (`stdlib/gpu/graph/`), and Chrome `trace_event` GPU timestamp profiler (`stdlib/gpu/profiler/`).
5. **Two-Tier Shader Codegen (`backends/devices/`):**
   - **Universal Tier:** `wgsl*.spur` (WebGPU / `wgpu-native`) and `glsl_webgl*.spur` (WebGL2 **ESSL 3.00** vertex/fragment shaders, `target(glsl)`), wired directly to `spur emit wgsl` / `spur emit glsl`.
   - **Zero-Ceiling Native Tier:** Direct **SPIR-V 1.6** binary emitter (`spirv_{emit,encode,types,bindings,intrinsics,expr,texture}.spur`) and direct **Apple MSL 3.1** emitter (`msl_{emit,types,expr}.spur`) for `gpu compute`/`vertex`/`fragment`, plus internal compiler groundwork modules (`{spirv,msl}_{rt,mesh_coopmat}.spur`) for `SPV_KHR_ray_query` / `metal::raytracing`, Task/Object/Mesh shaders, and `SPV_KHR_cooperative_matrix` / `simdgroup_matrix` Tensor Cores.

```mermaid
flowchart TD
    SPUR["One SPUR Codebase (Host + GPU Kernels + gpu_layout Records)"]
    SPUR --> CHECK["SPUR Checker & Prover<br/>std140/std430/Metal Layout, Barrier Uniformity, GPU Bounds Elision"]
    CHECK --> MIR["Shared SPURMIR + GpuShaderDescriptor + $unchecked Intrinsics"]
    MIR --> VM["Deterministic CPU GPU-VM<br/>(backends/vm/gpu_vm.spur, internal)"]
    MIR --> WGSL["WGSL Emitter<br/>(WebGPU + wgpu-native)"]
    MIR --> GLSL["WebGL2 ESSL 3.00 Emitter<br/>(Vertex/Fragment + target(glsl))"]
    MIR --> SPIRV["Direct SPIR-V 1.6 Binary Emitter<br/>(Vulkan 1.3; RT/Mesh/CoopMat internal)"]
    MIR --> MSL["Direct Apple MSL 3.1 Emitter<br/>(Metal 3; RT/Mesh/simdgroup internal)"]
    WGSL --> WEB["Web / WASM (spur-web + JSPI)"]
    GLSL --> WEB
    WGSL --> DESK["Desktop: macOS / Linux / Windows"]
    SPIRV --> DESK
    MSL --> DESK
    SPIRV --> MOB["Android (NDK Vulkan 1.3 Harness)"]
    MSL --> MOB2["iOS (MetalKit Harness)"]
```

---

## 2. Shipped Language, Shader & Runtime Matrix

- **Unified Types:** `Float16`, `Float32`, `Int32`, `UInt32`, `Bool`, payload-free `choice` enums (`u32` constants), `Vec2f`/`Vec3f`/`Vec4f`, `Vec2h`/`Vec4h`, `Vec2i`/`Vec3i`/`Vec4i`, `Vec2u`/`Vec3u`/`Vec4u`, `Mat2f`/`Mat3f`/`Mat4f`.
- **Address Spaces, Textures & Intrinsics:** `Uniform<T>`, `StorageRead<T>`, `StorageReadWrite<T>`, `Workgroup<T>`, `Texture2d`, `Sampler`, `workgroupBarrier()`, `storageBarrier()`, `globalInvocationId()`, `localInvocationId()`, `workgroupId()`, `numWorkgroups()`, `localInvocationIndex()`, `gpuVertexIndex()`, `gpuInstanceIndex()`, `textureSample()` / `textureSampleLevel()` (WGSL/MSL/SPIR-V), compile-time `gpuShader{Wgsl,Msl,SpirvHex}[Pair]`, and legacy `gpuSampleR/G/B/A` (temporary WebGL2 ESSL 3.00 fallback).
- **Stages:** `gpu compute(workgroup = (X, Y, Z))`, `gpu vertex`, `gpu fragment` in surface syntax (plus internal `{spirv,msl}_{rt,mesh_coopmat}.spur` emitter groundwork for Task/Object/Mesh shaders, `rayQuery`, and Cooperative Matrix / `simdgroup_matrix`).
- **Platform Targets:** Desktop (`wgpu-native` + SDL3 FFI, Vulkan 1.3, Metal 3 via `spur-gfx`), Web/WASM (`spur-web` WebGPU/WebGL2 runtime + bundler), iOS (MetalKit harness & bundler), and Android (NDK Vulkan 1.3 harness & bundler).

---

## 3. Milestone Completion Status (G0–G5)

| Milestone | Status | Delivered Modules & Capabilities |
|---|---|---|
| **G0 — Unified Math, Stages & Static Verifiers** | **SHIPPED (core `spur`)** | `frontend/flat_check/gpu_{types,layout,stages,recursion,uniformity}.spur`, `ir/gpu_mir.spur`, `ir/mono_gpu_layout.spur` *(internal)*, `prove/gpu_elision*.spur`, `backends/vm/gpu_vm.spur` *(internal)*, WGSL + WebGL2 ESSL 3.00 lowering |
| **G1 — Universal Desktop + Web/WASM GPU** | **SHIPPED (`spur-gfx` + `spur`)** | `stdlib/gpu/{types,ffi_wgpu,host,layout,easy}.spur` *(in external `spur-gfx`)*, `spur-web` WebGPU/WebGL2 host runtime & bundler, WASM JSPI async bridge (`backends/wasm/async_fibers.spur`) |
| **G2 — High-Level Compute, 2D & 3D Kits** | **SHIPPED (external `spur-gfx`)** | `stdlib/gpu/compute/`, `stdlib/gpu/canvas/`, `stdlib/gpu/scene/` *(in external `spur-gfx`)* |
| **G3 — Zero-Ceiling Native Backends (`SPIR-V` + `MSL`)** | **SHIPPED (`spur` + `spur-gfx`)** | Direct SPIR-V 1.6 binary emitter (`backends/devices/spirv_*.spur`) and direct Apple MSL 3.1 emitter (`backends/devices/msl_*.spur`) in `spur`; Vulkan 1.3 & Metal 3 host drivers (`stdlib/gpu/{vulkan,metal}/`) in external `spur-gfx` |
| **G4 — Frontier GPU (RT, Mesh, Tensor Cores, Render Graph)** | **INTERNAL GROUNDWORK (`spur`) + `spur-gfx`** | Internal `{spirv,msl}_{rt,mesh_coopmat}.spur` emitter modules in `spur` (no surface `.spur` syntax yet); `stdlib/gpu/{raytrace,mesh,coopmat,graph,profiler}/` and `stdlib/tensor/` in external `spur-gfx` |
| **G5 — Mobile Packaging (iOS & Android)** | **SHIPPED** | iOS MetalKit harness, manifest validation & bundler; Android NDK Vulkan 1.3 harness, bundler, tests & docs |

### Remaining Hardening Follow-Ups
1. **CLI Emitter Wiring (Shipped):** `spur emit spirv` and `spur emit msl` are wired directly in `shell/emit_targets.spur` alongside `wgsl` and `glsl` (validated by `shell/bundle_build_tests.spur`).
2. **Real-Device GPU CI:** Pair existing software/emitter validation tests with hardware Vulkan/Metal/mobile simulator runner coverage.
