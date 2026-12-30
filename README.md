# Spur — *Prove it once. Run it everywhere.*

![Status: 0.x Stage 1](https://img.shields.io/badge/status-0.x%20Stage%201%20WIP-blue)

**[Spur](https://spur-lang.org)** ([`github.com/Spur-lang/spur`](https://github.com/Spur-lang/spur)) is a self-hosted compiled systems language (`spur` / `spur3`) with **Mutable Value Semantics** (`read`/`edit`/`take`), declared `effects [...]`, linear `must` types, mandatory `Result` handling, `Secret<T>` information-flow isolation, and machine-checked contracts (`requires`/`ensures`/`law`) — with **zero garbage collector** and **zero lifetime annotations**.

> **Honest `0.x` status:** `spur3` is Stage 1 (`0.x`, pre-1.0 work in progress). It compiles itself to a byte-identical fixed point on Linux `x86_64` and macOS `arm64`, with a 100% pure-Spur runtime (`runtime/spur/`). The compiler as a whole is **not** end-to-end verified — see [What Is Proved vs. What Is Tested](#what-is-proved-vs-what-is-tested).

## 15-Line Taste of Spur

```spur
unit Cents: Int
must record Withdrawal
  amount: Cents
end

function transfer(edit ledger: Ledger, amount: Cents) returns Result<Cents, TransferError>
  effects [alloc]
  requires amount > 0 Cents and ledger.source.balance >= 0 Cents
do
  let snapshot = ledger.history                             -- O(1) CoW snapshot: never aliases mutations
  var updated = ledger.history                              -- mutable value; detaches lazily only on write
  let withdrawal = try withdraw(edit ledger.source, amount) -- unhandled Result is a compile error
  deposit(edit ledger.target, take withdrawal)              -- linear `must`: cannot drop or double-spend
  listPush(edit updated, amount)
  return Ok(ledger.target.balance + (listLength(updated) - listLength(snapshot)) as Cents)
end
```

- **`read` / `edit` / `take`:** exclusive in-place mutation (`edit`) and ownership move (`take`) appear at both signature and call site; everything else is an immutable `read`.
- **Pure by default:** functions have `effects none` unless they declare `effects [alloc, io, net, ...]`.
- **Built-in `Secret<T>`:** cannot cross `==`, `if`, or `io`/`log`/`net`/`hw`/`ffi` sinks, and is zeroed on drop.
- **Executable & provable contracts:** `spur3 test` checks `requires`/`ensures`/`law` natively; `spur3 prove --solver auto` discharges obligations via Tier 0, Z3, and Lean 4. See [`examples/hello_spur.spur`](./examples/hello_spur.spur) and [`docs/TENETS.md`](./docs/TENETS.md).

## Verified Receipts: Benchmarks & Proofs

Measured on real hardware — Apple M5 Pro (macOS `arm64`) and Intel Core i9-13900KF (Linux `x86_64`) — with full methodology and historical runs in [`docs/BENCHMARKS.md`](./docs/BENCHMARKS.md) and [`benchmarks/RESULTS.md`](./benchmarks/RESULTS.md).

| Metric | Verified Result | Source / Scope |
|---|---|---|
| Single-core self-check (`spur3 check -j 1`) | **166 ms** (**1.40M nonblank LOC/s**) | Apple M5 Pro, full compiler + stdlib |
| Parallel self-check (`spur3 check`) | **34.4 ms** (**6.76M nonblank LOC/s**) | Apple M5 Pro, multi-core flat frontend |
| 64-shard deterministic LLVM emit | **1.12 s** | Apple M5 Pro, byte-identical fixed point |
| Warm no-op incremental build | **53 ms** (up to **56.2x** 1-symbol speedup) | Cached `--cache-dir` / [`docs/INCREMENTAL.md`](./docs/INCREMENTAL.md) |
| Cross-backend differential conformance | **All active backends, 0 mismatches** | Strict parity + fuzz suite ([`tests/parity/parity_program.spur`](./tests/parity/parity_program.spur)) |
| Live GPU hardware parity | **Apple M5 Pro Metal 3** verified | Live hardware compute & concurrency parity ([`tests/gpu_hardware/`](./tests/gpu_hardware/metal_parity_runner.spur)) |
| Formal Lean 4 & Quint proofs | **100+ Lean 4 theorems (0 `sorry`, 0 custom axioms)** | 17/17 kernels (**1,815/1,815** Lean obligations), 44/44 `Memory<item>` theorems, 6/6 Quint models |

## One Spur File → Production Outputs

Every target shares the same checked IR and rejects unsupported features with explicit diagnostics rather than silently miscompiling. See the audited capability boundaries in [`docs/BACKEND_MATRIX.md`](./docs/BACKEND_MATRIX.md).

```bash
# 1. Native LLVM binary (pure-Spur runtime; proved checks elided on --release)
spur3 build --release app.spur -o app

# 2. Web / WASM + TypeScript declarations + WASI
spur3 build --target web app.spur -o dist
spur3 emit wasm --dts -o app.wasm app.spur  # emits app.wasm + app.d.ts (`spur3 emit ts-dts app.spur` for standalone `.d.ts`)
spur3 build --target wasi -o app.wasm app.spur  # standalone WASI CLI module (`_start`, runnable via `wasmtime run`)

# 3. Freestanding C11 + `.h` header / bare-metal Embedded (Cortex-M4, RISC-V, zero runtime)
spur3 build --no-runtime --release --target thumbv7em-none-eabihf control.spur -o control.o
spur3 emit c11 --freestanding --header --fault=flag -o app.c app.spur  # freestanding app.c + C/C++20 app.h (zero libc/runtime dependencies)

# 4. Hardware GPU backends (Metal 3, Vulkan SPIR-V, WebGPU WGSL, WebGL2 ESSL 3.00) + deterministic GPU-VM & PLC ST
spur3 emit msl shader.spur -o shader.metal  # Metal 3 (also: spirv, wgsl, glsl --es300; plus deterministic GPU-VM)
spur3 emit st plc_loop.spur -o plc_loop.st  # IEC 61131-3 PLC Structured Text
```

## Quickstart

Up and running in 30 seconds: install the latest `0.x` release (`spur` and `spur3` are two names for the same binary; see [`docs/INSTALL.md`](./docs/INSTALL.md)):

```bash
curl -fsSL https://spur-lang.org/install.sh | sh

spur3 check examples/hello_spur.spur
spur3 test examples/hello_spur.spur
spur3 build --release examples/hello_spur.spur -o hello && ./hello
```

### Build from source

`spur3` is written in SPUR, so building from source starts from an earlier `spur3` seed plus Bash, Python 3.10+, and Clang (`lld` on Linux). See [`tests/bootstrap/README.md`](./tests/bootstrap/README.md) for details:

```bash
git clone https://github.com/Spur-lang/spur.git
cd spur
bash tests/bootstrap/bootstrap.sh --seed /path/to/spur3
```

## Coming from Another Language? (Rosetta Stone)

Shaking off muscle memory from your previous language (also read [`docs/THINKING_IN_SPUR.md`](./docs/THINKING_IN_SPUR.md) and the **13 standalone CI-checked gold patterns** in [`docs/patterns/`](./docs/patterns/01_tier0_bounds.spur), including [`12_live_2d_canvas.spur`](./docs/patterns/12_live_2d_canvas.spur) and [`13_live_3d_pbr_scene.spur`](./docs/patterns/13_live_3d_pbr_scene.spur)):

| Background | Field Guide | What You Can Put Down |
|---|---|---|
| **Rust** | [`docs/RUST_BRAIN.md`](./docs/RUST_BRAIN.md) | `'a` lifetimes, `Arc<Mutex<T>>`, `trait`/`Box<dyn>`, `async` coloring, `#[derive]` macros |
| **C / C++** | [`docs/C_BRAIN.md`](./docs/C_BRAIN.md) | `(ptr, len)` pairs, `goto cleanup:`, `-1`/`NULL` sentinels, `#ifdef`/`.h`/CMake, UB |
| **Go** | [`docs/GO_BRAIN.md`](./docs/GO_BRAIN.md) | `if err != nil` chains, `nil` panics, leaking `go func()`, slice-aliasing traps, GC pauses |
| **Python** | [`docs/PYTHON_BRAIN.md`](./docs/PYTHON_BRAIN.md) | Untyped `dict`s, runtime `NoneType` crashes, GIL/`asyncio`, slow-loop C rewrites, `venv` |
| **TypeScript / JS** | [`docs/TS_BRAIN.md`](./docs/TS_BRAIN.md) | `null`/`undefined`/`NaN`, `async`/`await` coloring, `as unknown as T`, `node_modules` |

## AI-First Docs & Agent Tooling

SPUR ships first-class, low-token machine interfaces designed for coding agents and editors:

- **[`llms.txt`](./llms.txt)** — Root agent entrypoint routing to the spec, stdlib index, 13 CI-checked patterns, and the 3-command check/fmt/test loop.
- **[`docs/SPUR_AI_SPEC.md`](./docs/SPUR_AI_SPEC.md)** — ~2.5k-token self-contained reference card: compact EBNF grammar, 35 reserved keywords, Top 15 Rust/Python/TS/Go/C pitfalls, and the `spur3 check --json` self-healing loop.
- **[`docs/SPUR_STDLIB_INDEX.md`](./docs/SPUR_STDLIB_INDEX.md)** — Auto-generated 1-line-per-public-symbol index of all **3,259 public symbols across 125 stdlib modules** (`docs/stdlib_index/part_01.md`–`part_11.md`), emitted by `spur3 doc --ai-index --exclude-tests -o docs stdlib`.
- **Structured diagnostics & IDE:** `spur3 check --json --no-hints` emits compact JSONL diagnostics on stderr (`[]` on exit 0), paired with `spur3 lsp` and `spur3 fmt --check`.

## Status & Repository Layout

| Area | Stage 1 (`0.x`) State |
|---|---|
| Self-hosting | Fixed point on Linux `x86_64` and macOS `arm64`; consecutive generations are byte-identical. |
| CLI commands | `check`, `test`, `run`, `build`, `prove`, `emit`, `fmt`, `bindgen`, `doc`, `lsp`, `pkg`, `repl`, `help`, `version`. |
| Runtime | 100% pure-SPUR runtime in `runtime/spur/` (zero C/assembly; M:N stackful fibers, CoW containers, reactor) + hosted Rust FFI crate (`runtime/stdlib_ffi/`). |
| Standard library | **335 `.spur` files (247 production + 88 test/leak) across 40 subsystems** (`ai`, `archive`, `args`, `audio`, `bytes`, `compress`, `concurrent`, `crypto`, `csv`, `dns`, `encoding`, `fs`, `gfx`, `gpu`, `hash`, `http`, `http2`, `ipc`, `json`, `log`, `math`, `net`, `os`, `path`, `platform`, `plc`, `proc`, `rand`, `regex`, `sqlite`, `sync`, `tensor`, `text`, `time`, `tls_pq`, `toml`, `url`, `utf8`, `uuid`, `ws`), including a pure-SPUR 2D/3D graphics stack (PNG, TTF SDF fonts, GLB v2, Cook-Torrance PBR + shadow maps, live `GfxLiveWindow`, GPU compute frustum culling + `drawIndexedIndirect`, `Texture2d`/`Sampler`/`textureSample` in `@gpu`, adaptive quality governor, fixed timestep), pure-SPUR WAV/Audio, and Metal 3 / Vulkan 1.3 / Dawn & Browser WebGPU / iOS / Android / CPU runtime bridges. See [`docs/STDLIB.md`](./docs/STDLIB.md). |
| Backends | LLVM native (64-shard parallel + freestanding Cortex-M4/RISC-V), Bytecode VM, WASM / WASI P2 / WIT, C11 + `.h`, Rust, JS + `.d.mts`/`.d.ts`, Swift, Kotlin, 5 hardware GPU backends (Metal 3, Vulkan SPIR-V, WebGPU WGSL, DX12 HLSL, CUDA C) + deterministic GPU-VM (plus GLSL), PLC ST, plus formal `smt`, `lean`, `quint`. |
| Verification | Tier-0 interval/refinement prover, Z3/Lean 4 `--solver auto`, 7-rule trusted proof kernel, `--elide-proved`, `--simulate --seed N`, `--fuzz`, `--coverage`, `--audit`. |

- `frontend/`, `diag/`, `pkg/`, `util/`, `types/`: flat lexer, parser, checker, formatter, diagnostics, package resolver
- `ir/`, `prove/`, `backends/`, `shell/`, `docgen/`, `bindgen/`: MIR lowering/verify/opt, prover, 15+ codegen/formal targets, CLI, doc generator, C header bindgen
- `kernels/`, `proofs/`: 17 proved microkernels (1,815 Lean obligations, 6 Quint models) and 44-theorem Lean 4 `Memory<item>` soundness/erasure proofs
- `stdlib/`, `runtime/`: 40-subsystem standard library (335 `.spur` files), pure-SPUR runtime (`runtime/spur/`), and hosted FFI (`runtime/stdlib_ffi/`)
- `docs/`, `examples/`, `tests/`, `benchmarks/`: specs, AI docs, 13 CI patterns ([`12_live_2d_canvas.spur`](./docs/patterns/12_live_2d_canvas.spur), [`13_live_3d_pbr_scene.spur`](./docs/patterns/13_live_3d_pbr_scene.spur)), bootstrap/oracle/parity/hardware suites, benchmarks

## What Is Proved vs. What Is Tested

**The compiler as a whole is not verified.** The proofs cover 17 small pure kernels and the 44-theorem Lean 4 heap memory model in `proofs/`. Everything around them is tested.

### Formally proved in Lean 4

All 1,815 proof obligations in `kernels/*.spur` are checked by the Lean 4 kernel, with zero `sorry` and only Lean's standard axioms. They cover integer and decimal arithmetic, UTF-8, scanning, layout, copy-on-write, sequences, pools, interning, value-semantics aliasing, effects, types, check elision, MIR decision rules, fiber memory, concurrency, and scheduling. Separately, `proofs/MemoryModel/` contains 44 Lean 4 theorems (0 `sorry`, 0 axioms) proving soundness and erasure of linear `Memory<item>`.

Read these limits before relying on them:

- **They are about the kernels' own functions.** Many `mir_verify` and `elide` theorems say that a decision function returns the right verdict *for the flags it is given*; they do not prove the compiler computes those flags correctly.
- **No end-to-end semantics proof** connects lowering or code generation to source semantics.
- **`intern` and `pool` are proved but not yet wired into the compiler** (`util/intern.spur` is tested, not proved).
- **Some laws hold within stated bounds:** `layout` (offsets <= 1 GiB, arrays <= 2^24), `intern` (4-symbol table), `pool` (2 slots, 3 generations), `cow` (2 slots, refcount <= 8), `mvs` (2 bindings, <= 4 readers, depth <= 2), `decimal` (scales 0–28; cross-scale commutativity for scales 2 and 5), `scan` (line/col < 2^32 - 1).
- **The proofs trust the SPURto-Lean translator** and the compiler that builds the kernels.

Quint models (`cow`, `pool`, `mvs`, `fiber_mem`, `conc`, `sched`) are explored by simulation and replayed against compiled kernels (model-based testing, not proof), with planted negative bugs verified to fail.

### Tested, not proved

- **Frontend, lowering, MIR, and backends:** unit tests, spec fixtures, seeded differential parity/fuzzing across backends ([`tests/parity/run_parity.spur`](./tests/parity/run_parity.spur)), and live Metal 3 hardware parity.
- **Pure-SPUR runtime:** `runtime/spur/` runs under ASan, UBSan, LSan, and TSan via `tests/ci/run_runtime_sanitizers.sh` (`tests/runtime/run_sanitizers.spur`).
- **Standard library:** SPUR `test` and `law` blocks plus Rust integration tests for hosted FFI.
- **Self-hosting:** byte-identical fixed-point bootstrap proves determinism and stability, not compiler correctness.

### Not implemented in Stage 1

- `spur3 prove` starts no external solver unless `--solver` names one; open obligations exit 1. See [`docs/spec/PROVER_GUIDE.md`](./docs/spec/PROVER_GUIDE.md) and [`docs/ROADMAP.md`](./docs/ROADMAP.md).

## Running the Tests

[`ci.yml`](./.github/workflows/ci.yml) runs style/naming gates, runtime sanitizers, hosted Rust FFI checks, fixed-point bootstrap, oracle, parity, and examples. Lean proofs, Quint models, and fine-grained SPUR unit suites run via `sace.toml`.

```bash
bash tests/ci/run_runtime_sanitizers.sh                       # pure-SPUR runtime under ASan/UBSan/LSan/TSan
./build/spur3 build --entry tests::parity::runner::main tests/parity/run_parity.spur tests/parity/parity_*.spur -o /tmp/spur_parity && /tmp/spur_parity
bash tests/oracle/run_oracle.sh --mode run --compiler ./build/spur3
./build/spur3 test --stdlib=stdlib                             # stdlib tests & laws (after build_archive.sh)
SPUR_BENCH_COMPILER=./build/spur3 SPUR_BENCH_TRIALS=3 SPUR_BENCH_STDLIB=1 ./build/throughput_benchmark
```

See [`benchmarks/README.md`](./benchmarks/README.md), [`benchmarks/RESULTS.md`](./benchmarks/RESULTS.md), and [`docs/ROADMAP.md`](./docs/ROADMAP.md).

## License

[MIT](./LICENSE)
