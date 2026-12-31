# SPUR Backends & Target Lowering Model

SPUR compiles one canonical MIR (`types/mir.spur`) across 6 backend families while preserving target-idiomatic ownership, explicit trap behavior, and honest per-target `Secret<T>` guarantees governed by `backends/caps.spur`.

```text
  Canonical MIR (types/mir.spur + ir/OWNERSHIP_MODEL.md)
      │
      ├──► backends/llvm/     (Native LLVM IR + pure-Spur core runtime/spur/ + --no-runtime traps)
      ├──► backends/vm/       (Tier-0 bytecode VM + --replay + VmMemoryHeap sanitizer)
      ├──► backends/wasm/     (Linear-memory WASM / WASI + TypeScript .d.ts/.d.mts + async fibers)
      ├──► backends/text/     (Portable & freestanding C11 --fault=flag + opt-in --heap)
      ├──► backends/devices/  (4 GPU shader targets via compileDeviceModule: WGSL, GLSL, SPIR-V, MSL)
      └──► backends/formal/   (3 formal verification extractors: SMT-LIB2, Lean 4, Quint)
```

---

## 1. Backend Taxonomy

| Family | Source Directory | Targets & Lowering Role |
| --- | --- | --- |
| **Native LLVM** | `backends/llvm/` | Machine code via LLVM IR + pure-Spur core runtime (`runtime/spur/`, paired with audited Rust crypto/TLS & hosted FFI shims in `runtime/stdlib_ffi/`), ThinLTO, inline headers, and `--no-runtime` bare-metal `@llvm.trap()` (`cortex-m4`, `riscv32`, `riscv64`). |
| **Bytecode VM** | `backends/vm/` | Tier-0 bytecode interpreter, deterministic `--replay` & `--simulate`, handle table + nested `VmOwn` refcounts + `VmMemoryHeap` runtime sanitizer. |
| **WebAssembly** | `backends/wasm/` | Linear-memory WASM & WASI modules (`wasm`, `wasi`), companion TypeScript `.d.ts` / `.d.mts` declarations (`ts-dts`), and async fiber lowering (`async_fibers.spur`, paired with zero-JSPI `spur-web` in [`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx)). |
| **C11 Systems Text** | `backends/text/` | Freestanding zero-heap C11 (`--freestanding`, `--fault=flag|abort`, `--header`, `--abi=c`) and opt-in heap C11 (`--heap`, `spur_cow_rt.h`). |
| **GPU Shader Devices** | `backends/devices/` | 4 GPU shader targets (`wgsl.spur`, `glsl_webgl*.spur`, `spirv_emit.spur`, `msl_emit.spur`) lowered through one shared `compileDeviceModule` pipeline. |
| **Formal Extractors** | `backends/formal/` | Pure FIR extractors for SMT-LIB2 (`smt_emit.spur`), Lean 4 (`lean_emit.spur`), and Quint (`quint_emit.spur`, including `--mbt`). |

---

## 2. Single GPU Choke Point & Barrier-Safe Trap Protocol

- **One lowering choke point (`backends/devices/gpu_pipeline.spur::compileDeviceModule`):**
  - Every GPU shader and compute module flows through `compileDeviceModule` to enforce shared layout, stage validation, uniformity, and device legalization before any target emitter (`wgsl`, `glsl`, `spirv`, `msl`) emits code.
- **Barrier-safe first-fault-wins traps (`backends/devices/gpu_trap_emit.spur`):**
  - GPU lanes must never diverge across workgroup barriers by early-returning on a trap.
  - All 4 GPU emitters share a barrier-safe first-fault-wins protocol that atomically latches the first exact `TrapCode` `1..6` (`Overflow=1`, `DivZero=2`, `Cast=3`, `Contract=4`, `Bounds=5`, `Assert=6`) while masked lanes safely reach barriers.

---

## 3. Tiered `Secret<T>` Guarantees (`backends/caps.spur`)

`backends/caps.spur` encodes both target capability rows (`capabilitiesFor` for freestanding/no-heap presets; `emitterCapabilitiesFor` for hosted emitters) and the `SecretScrub` tier (`ScrubFull | ScrubStackOnly | ScrubBestEffort | ScrubNone`):

- **Universal compile-time & foreign-ABI gates:** Every backend enforces Layer-1 compile-time flow isolation (no printing, formatting, or secret export across `export "..."`, `extern`, or `.d.ts` boundaries).
- **Physical volatile zeroing on Native LLVM & C11:** LLVM (`backends/llvm/ownership.spur`, `ir/secret_lower.spur`) and C11 emit volatile stack/heap scrubbing (`@llvm.memset` / volatile zero loops) across normal, overwrite, and trap paths.
- **Non-unwinding & GPU targets:** WASM `unreachable` terminates immediately without stack unwinding; GPU shader targets reject `Secret<T>` outright at compile time.

---

## 4. Freestanding C11, WASM & Clean-Seam Rule

- **Freestanding C11 (`backends/text/c11_fault_flag.spur`, `backends/text/c11_embedded.spur`):**
  - `--fault=flag` lowers traps into structural fault-flag propagation with zero `abort()`/`setjmp`/heap dependencies.
  - `TargetEmbedded` enforces an **8 KiB stack budget** (`capabilitiesFor(TargetEmbedded).maximumStackBytes == 8192` in `backends/caps.spur`).
- **WASM concurrency & web hosting (`backends/wasm/`):**
  - Supports compact 1 KB+ zero-heap WASM builds, full linear-memory container support, and async fiber lowering (`async_fibers.spur`), pairing with `spur-web` in [`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx).
- **Layer & clean-seam rule:** Dependency flow is a strict one-way DAG (`frontend/` never imports `backends/` or `shell/`, and `backends/devices/` never imports `backends/llvm/` or `shell/`); cross-target semantic parity is verified via `tests/parity/conformance/`.

---

## 5. Common Audit Traps

| Misconception | Ground Truth |
| --- | --- |
| "All backends should emit LLVM's `$own.install_hooks`." | Intentional two-layer design (`ir/OWNERSHIP_MODEL.md`): each backend lowers ownership idiomatically. |
| "Bare-metal `--no-runtime` traps need a `spur_runtime_set_trap` symbol." | LLVM lowers freestanding traps directly to `@llvm.trap()` (`udf` / `ebreak` / `ud2`) with zero runtime symbols. |
| "GPU shaders should early-return on arithmetic traps." | Early returns diverge across workgroup barriers; `gpu_trap_emit.spur` latches the first fault atomically and keeps lanes synchronized. |
