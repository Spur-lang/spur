# SPUR MIR & Runtime ABI Specification (`MIR_ABI.md`)

Grounded directly in Stage 1 `spur` (`types/{mir,fir,span}.spur`, `ir/`, `backends/`, `runtime/abi.spur`, `runtime/spur/`, `runtime/stdlib_ffi/`).

---

## 1. Canonical `SPURMIR` Operations (`types/mir.spur`)

`SPURMIR` preserves structured control flow so SSA backends (LLVM, SPIR-V) and structured backends (VM, WASM, C11, WGSL, GLSL, Apple MSL) consume the same pre-lowered IR.

### `MirStatement` (13 forms)
| Group | Variants |
|---|---|
| Bindings & State | `MirLet(name, valueType, value)`, `MirAssign(place, value)`, `MirArraySet(place, index, value)` |
| Control Flow | `MirIf(condition, thenBody, elseBody)`, `MirWhile(condition, body)`, `MirForRange(loopVariable, valueType, rangeStart, rangeEnd, body)`, `MirBreak`, `MirContinue`, `MirMatch(scrutinee, arms)`, `MirReturn(Option<MirExpression>)` |
| Effects, Safety & Ownership | `MirExpressionStatement(expression)`, `MirTrapIf(condition, code, origin)`, `MirDrop(place)` |

### `MirExpressionKind` (25 forms)
- **Literals & Places:** `MirExpressionInteger(Int128)`, `MirExpressionFloat(Float64)`, `MirExpressionBool(Bool)`, `MirExpressionString(String)`, `MirExpressionDecimalLiteral(String)`, `MirExpressionZero`, `MirExpressionLocal(String)`, `MirExpressionField(base, field)`, `MirExpressionArrayLiteral(elements)`
- **Checked Arithmetic & Bits:** `MirExpressionUnary(operator, operand)`, `MirExpressionBinary(operator, left, right)`, `MirExpressionCast(operand)`, `MirExpressionRotate(rotateLeft, value, count)`, `MirExpressionBitCount(kind, operand)`, `MirExpressionWrapping(operator, left, right)`, `MirExpressionFloatMath(operator, arguments)`
- **Aggregates & Views:** `MirExpressionRecord(name, fields)`, `MirExpressionVariant(choiceName, tag, fields)`, `MirExpressionArrayGet(array, index)`, `MirExpressionView(operator, arguments)`
- **Calls & Runtime:** `MirExpressionCall(callee, arguments)`, `MirExpressionRuntime(symbol, arguments, checkError)`
- **Heap Ownership:** `MirExpressionOwnNew(value)`, `MirExpressionUnbox(boxed, consumeBox)`, `MirExpressionDeepClone(value)`

### Record Layout & Shipped MIR Intrinsic Families (`ir/`)
`MirRecordDeclaration` carries `size`, `align`, `compact`, `cLayout`, and `explicitAlign` (`0` or power-of-two `1..4096`). Shipped intrinsic namespaces inside `MirExpressionCall` / `MirExpressionRuntime`:

| Module | Types / Conventions | Intrinsic Symbols |
|---|---|---|
| `ir/simd_operations.spur` | Unified SIMD + G0 math (`Vec{2,3,4}f`, `Vec{2,4}h`, `Vec{2,3,4,8}i`, `Vec{2,3,4}u`, `Vec16u8`, `Mat{2,3,4}f`, `Float16`) | `$simd.*` (native LLVM vectors/matrices, VM lanes, GPU emitters; `*get`/`*set` fallible) |
| `ir/gpu_mir.spur` | `GpuShaderDescriptor`, `GpuBindingDescriptor`, `GpuWorkgroupSize` | `$gpu.{workgroup_barrier,storage_barrier,uniform_read,storage_read_at,storage_write_at,workgroup_read_at,workgroup_write_at,sample_*}` (`$unchecked` suffix after proof elision) |
| `ir/mir_operations.spur` | IEEE-754 bit casts & list mutations | `$float.{f64,f32}_{to,from}_bits`, `$list.{pop,truncate}` |
| `ir/memory_operations.spur` | `Memory<item>`, `EmptySlot<item>`, `CopyRange`, ghost erasure | Linear allocation, typed load/store, bulk copy, free |
| `ir/memory_slice_operations.spur` | `SliceRange { start, length }` | `$memory.reallocate`, `$memory.slice_lend`, `$memory.slice_return` |
| `ir/shared_operations.spur` | `Shared<T>` (`model:shared` audit tag) | `$memory.shared_{new,clone,is_unique,detach,read,swap,release}` |
| `ir/hw_operations.spur` | `MemoryOrder` (`Relaxed=0..SeqCst=4`), raw pointers, atomics, inline asm & fn pointers | `$memory.{shift,zero}`, `$hw.atomic_{load,store,cas,fetch_add,fetch_sub,fetch_and,fetch_or,fetch_xor,fetch_xchg}`, `$hw.memory_fence`, `$hw.inline_asm`, `$hw.switch_stack`, `$hw.init_fiber_stack`, `$hw.ptr_{read,write}`, `$hw.function_address`, `$hw.call_fn_ptr0..9`, `$hw.mmio_{read,write}` |
| `ir/device_operations.spur` | `InputRegister<T>`, `OutputRegister<T>`, `BoardManifest` (`board:manifest`) | `$device.{read,write,from_address,output_from_address}` |
| `ir/global_operations.spur` | `global var`, `thread_local var`, `export "c_sym"` | `$global.{load,store}`, `__spur_global_init$`, `__spur_tls_init$`, `__spur_export$` |

---

## 2. Exact `TrapCode` & `SiteKind` Tables (`types/span.spur`, `types/fir.spur`)

`TrapCode` (`types/span.spur`) is the single authority for SPUR's six runtime faults (`code = 1..=6`; `0` = no trap):

| Code | `TrapCode` | `trapShortName` | Message | Default `SiteKind` | Logic Fault? |
|---:|---|---|---|---|---|
| **1** | `Overflow` | `overflow` | `integer overflow` | `SiteOverflow` | No |
| **2** | `DivZero` | `division by zero` | `division by zero` | `SiteDivideByZero` | No |
| **3** | `Cast` | `cast out of range` | `cast out of range` | `SiteCastOverflow` | No |
| **4** | `Contract` | `contract violated` | `contract violation` | `SiteContract` | **Yes** |
| **5** | `Bounds` | `index out of bounds` | `index out of bounds` | `SiteArrayBounds` | No |
| **6** | `Assert` | `assertion failed` | `assertion failed` | `SiteAssert` | **Yes** |

**19 `SiteKind` Obligation Kinds (`types/fir.spur`):** `SiteAddOverflow`, `SiteSubtractOverflow`, `SiteMultiplyOverflow`, `SiteDivideByZero`, `SiteDivideOverflow`, `SiteRemainderByZero`, `SiteRemainderOverflow`, `SiteNegateOverflow`, `SiteCastOverflow`, `SiteShiftCount`, `SiteRotateCount`, `SiteArrayBounds`, `SiteSliceBounds`, `SiteRequires`, `SiteEnsures`, `SiteAssert`, `SiteRuntime`, `SiteContract`, `SiteOverflow`. `TrapSite` is diagnostic-only and excluded from canonical `FIR` hashes (`ir/fir_digest.spur`).

---

## 3. Shared 7-Stage `ir/` Pipeline Order (Clean-Seam Rule)

Every backend consumes the output of **ONE** shared `ir/` pipeline (`ir/flat_pipeline.spur`) parameterized by `TargetCapabilities`:

1. **`ir/flat_lower.spur`** — Checked flat program → `SPURMIR` (with `ir/flat_contracts.spur` for `requires`/`ensures`/`old(...)` & `Fn`-type contracts, `ir/flat_refinements.spur` for refined params/results/casts, `ir/flat_patterns_nested.spur` for nested/or/string/range/guarded patterns and `if let`, `ir/flat_format.spur` for primitive interpolation, and `ghost` erasure).
2. **`ir/flat_mono.spur`** — Monomorphizes generics, derives structural `==`/`<`/`hash`, JSON codecs/schemas (`ir/mono_schema.spur`), GPU layout packers (`ir/mono_gpu_layout.spur`), resolves `target(...)` overrides (including `target(glsl)`), and tree-shakes from `--entry` and `export "sym"` roots.
3. **`ir/elide_apply.spur`** — Consults `kernels/elide.spur` (Lean-proved fail-closed) to drop certified contracts/checks under `--elide-proved`, synthesize `f$proved` clones, and rewrite proved GPU buffer ops to `$unchecked` (`prove/gpu_elision.spur`).
4. **`ir/secret_lower.spur`** — Inserts explicit `Secret<T>` zeroization on normal exits, overwrites, and trap paths when `scrubsSecrets(capabilities)` is true.
5. **`ir/cow_lower.spur`** — Inserts CoW `retain`/`detach`/`MirDrop`, destructive `match` ownership transfer, and local `spur_runtime_list_push_unique` rewrites (`kernels/cow.spur`).
6. **`ir/opt.spur`** — Constant folding (never folds a trap) and interval narrowing (`kernels/arith.spur`).
7. **`ir/check_lower.spur`** — Expands checked arithmetic/cast/bounds into explicit `MirTrapIf` or target intrinsics according to `TargetCapabilities`.
- *(Verification branch)* **`ir/fir_lower.spur`** — Lowers contract-free spec MIR into span-invariant `FIR` before `secret_lower`/`cow_lower`.

---

## 4. `TargetCapabilities` Presets (`backends/caps.spur`)

`TargetCapabilities { id, hasHeap, hasInt128, hasFloat64, hasCheckedOperations, needsStructuredControlFlow, trapStyle, secretScrub, maximumStackBytes, targetOverrideKey, targetOs }`:
- `TargetVm`, `TargetLlvm` (`targetOverrideKey = "native"`): `hasHeap = true`, `hasInt128 = true`, `hasFloat64 = true`, `hasCheckedOperations = true`, `ScrubFull` (`ScrubBestEffort` on VM), `8 MiB` stack (`TrapReturnFault` vs `TrapHardware`).
- `TargetWasm` (`"wasm"`), `TargetWasi` (`"wasi"`), `TargetTypeScriptDts` (`"ts-dts"`): object class (`hasHeap = true`, `hasInt128 = true`, `hasFloat64 = true`, structured CF, `TrapHardware`, `1 MiB` stack).
- `TargetC11` (`"c"`), `TargetEmbedded` (`"embedded"`): emitted class (`hasInt128 = true`, `hasFloat64 = true`, `hasCheckedOperations = true`, `TrapOutFlag`, `ScrubStackOnly`; `TargetEmbedded` enforces an `8 KiB` stack budget and zero heap; `spur emit c --heap` opts into `spur_cow_rt.h`).
- `TargetWgsl` (`"wgsl"`), `TargetGlsl` (`"glsl"`), `TargetSpirv` (`"spirv"`), `TargetMsl` (`"msl"`): device class (`hasFloat64 = false`, `TrapOutFlag`, `16 KiB` stack, `effects none` only).
- For the complete, audited per-feature support table across all active targets, see [`BACKEND_MATRIX.md`](../BACKEND_MATRIX.md).

---

## 5. Pure-Spur Core Runtime (`runtime/spur/`), Hosted FFI (`runtime/stdlib_ffi/`) & Windows Runtime

**The core native runtime is pure Spur (`runtime/spur/`: allocator, CoW, fibers, epoll/kqueue/IOCP reactor) — zero C11 runtime shim — paired with audited Rust crypto/TLS & hosted FFI shims (`runtime/stdlib_ffi/`, being reduced to crypto/TLS-only).**

- **10 Zero-Trap ABI Modules:** `channel_abi`, `containers_abi`, `fiber_abi`, `fiber_ctx_abi`, `glue_abi`, `reactor_abi`, `scope_abi`, `slab_abi`, `slots_abi`, `values_abi` (plus `bump_allocator`, `byte_slice`, `stack_buffer`).
- **Runtime Groups (`runtime/abi.spur` — 12 `RuntimeGroup`s):** `Core`, `Collections` (incl. `spur_runtime_map_new_str`, `spur_runtime_list_pop_slot`), `Ordered` (incl. `spur_runtime_set_new_str`), `Pool`, `Own` (incl. `spur_runtime_own_ref_count`), `Decimal`, `Bytes`, `DirectOwn`, `MultiWord`, `Secret`, `Ffi`, and `Concurrency` (37 fiber/channel/socket externs). String formatting helpers (`spur_runtime_str_from_{i64,u64,u128,f64}`) live in `runtime_core_format.spur`, and trap-site recording (`spur_runtime_record_trap_site` with `uwtable`) lives in `runtime_core_state.spur`.
- **Audited Rust Crypto/TLS & Hosted FFI Crate (`runtime/stdlib_ffi/`):** Provides `spur_std_*` native shims for remaining hosted core stdlib subsystems (`crypto`, `http`, durable `fs`, `ipc`, `proc` — being reduced to crypto/TLS-only; `os`, `time`, and `log` already run in pure Spur) with POSIX + Windows `cfg(unix)`/`cfg(windows)` compatibility.

### Pure-Spur Windows Core Runtime: Win32/Winsock2/IOCP & Win64 `switchStack`
- **Win32 & IOCP (`runtime/spur/runtime_os_windows.spur`, `runtime/spur/runtime_os_windows_iocp.spur`):** Pure-Spur bindings to `kernel32` (`VirtualAlloc` guard pages, `QueryPerformanceCounter`, `CreateProcess`, threads/events) and Winsock2 + I/O Completion Ports (`winIocpOpen`, `winIocpAssociate`, `winIocpPost`, `winIocpPoll`, `winIocpCancelIo`, `winIocpClose`) powering native `x86_64-pc-windows-msvc` builds alongside POSIX kqueue/epoll.
- **Win64 x86_64 Fiber Frame (`runtime/spur/fiber_ctx.spur`, `backends/llvm/runtime_fibers.spur`):** Compiler-owned `switchStack` uses a 296-byte frame below a 16-byte aligned stack top:
  - `0..159` (160 B): non-volatile `XMM6..XMM15` (10 × 16 B)
  - `160..163` (4 B): `MXCSR` (default `0x1F80` = `8064`)
  - `164..167` (4 B): x87 FPU control word (2 B, default `0x027F` = `639`) + 2 B padding
  - `168..183` (16 B): `NT_TIB.StackBase` (`gs:[0x08]`) & `NT_TIB.StackLimit` (`gs:[0x10]`)
  - `184..247` (64 B): non-volatile GPRs (`r15`, `r14`, `r13`, `r12`, `rsi`, `rdi`, `rbx`, `rbp`)
  - `248..255` (8 B): saved return address / fiber entry (`rip`)
  - `256..295` (40 B): 8 B zero sentinel + 32 B Win64 shadow space

---

## 6. LLVM Fast Paths (Inline Headers) & DWARF `-g` Debug Metadata

- **LLVM Inline Container Headers (`backends/llvm/inline_headers.spur`):**
  - On 64-bit targets (unless `--runtime-calls` is passed for ThinLTO benchmarking), the LLVM emitter emits `alwaysinline` fast-path helpers (`@__spur_str_length`, `@__spur_str_byte_at`, `@__spur_str_is_empty`, `@__spur_list_is_empty`) reading the exact pure-Spur block header layout (`retain=0`, `drop=8`, `data=16`, `length=24`, `width=32`, `references=40`, `kind=44`, `flags=46`).
  - Inline 0..7-byte `String` handles (`(handle & 0xF800_0000_0000_0000) == 0xC000_0000_0000_0000`) resolve length/bytes in 3 bit-shift instructions without dereferencing memory; checked slab slots fall back to `noinline` `spur_runtime_*` calls.
- **DWARF `-g` / `--debug` Metadata (`backends/llvm/debug_metadata.spur`, `shell/native_emit.spur`):**
  - Passing `-g` / `--debug` to `spur build` or `spur emit llvm` emits LLVM `DICompileUnit`, `DIFile`, `DISubprogram`, `DILocation`, per-instruction `!dbg` attachments, `uwtable`, and frame pointers (running `dsymutil` on macOS).
  - Traps invoke `spur_runtime_record_trap_site` before aborting so native binaries produce source-level `lldb`/`gdb` debugging and symbolicated SPUR stack traces.

---

## 7. Direct Device Lowering: SPIR-V 1.6, Apple MSL 3.1, WGSL & GLSL

All four GPU backends consume shared `SPURMIR`, `GpuShaderDescriptor` (`ir/gpu_mir.spur`), and proof-elided `$unchecked` buffer intrinsics (`prove/gpu_elision.spur`):

- **WGSL (`backends/devices/wgsl*.spur`) & GLSL WebGL2 ESSL 300 (`backends/devices/glsl_*.spur`):** Emit `compute`/`vertex`/`fragment` shaders, `Uniform`/`Storage`/`Workgroup` bindings, barriers, unified math (`enable f16;` when needed), payload-free `choice` constants, `$gpu.sample_*`, and `spur_fault` trap checks (elided on `$unchecked`). Exposed via `spur emit wgsl` / `spur emit glsl [--es300]` and paired with [`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx).
- **Direct SPIR-V 1.6 Binary Emitter (`backends/devices/spirv_*.spur`):** Encodes raw SPIR-V 1.6 words (`emitSpirvBinary`, `emitSpirvShaders`, `emitSpirvConfigured`) with structured `OpSelectionMerge`/`OpLoopMerge`, `GLCompute`/`Vertex`/`Fragment` execution models, `$unchecked` pointer indexing, plus `SPV_KHR_ray_query` (`spirv_rt.spur`), Task/Mesh shaders & `SPV_KHR_cooperative_matrix` Tensor Core GEMM (`spirv_mesh_coopmat.spur`). Paired with Vulkan 1.3 bindings in [`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx).
- **Direct Apple MSL 3.1 Emitter (`backends/devices/msl_*.spur`):** Emits Metal 3.1 source (`emitMslSource`, `emitMslShaders`) with `kernel`/`vertex`/`fragment` stages, `device`/`constant`/`threadgroup` address spaces, `half`/vector/matrix math, `$unchecked` elision, plus `metal::raytracing` BLAS/TLAS intersectors (`msl_rt.spur`), Object/Mesh shaders & `simdgroup_matrix` GEMM/FlashAttention (`msl_mesh_coopmat.spur`). Paired with Metal 3 bindings in [`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx).
