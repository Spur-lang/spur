# SPUR Feature-Complete Language & Ecosystem Plan

> **Goal:** Take SPUR from a verified, self-hosting systems compiler to a **feature-complete, daily-driver language**—combining **Gleam + Zig simplicity**, **C/Rust native speed**, **built-in formal verification**, and **modern developer ergonomics** across macOS, Linux, Windows, Web/WASM, mobile, and embedded targets.
>
> *Companion documents:* [`TENETS.md`](./TENETS.md), [`BACKEND_MATRIX.md`](./BACKEND_MATRIX.md) (audited capability matrix), [`ROADMAP.md`](./ROADMAP.md), [`GPU_ARCHITECTURE_PLAN.md`](./GPU_ARCHITECTURE_PLAN.md), [`PACKAGES.md`](./PACKAGES.md), and the 5 field guides (`RUST_BRAIN.md`, `C_BRAIN.md`, `GO_BRAIN.md`, `PYTHON_BRAIN.md`, `TS_BRAIN.md`).

---

## 1. Where SPUR Stands Today (Phases 0–7 Shipped)

Every core milestone in this plan (`F0`–`F5` and `G0`–`G5`) has landed across `Spur-lang/*`:
- **Language & contracts (`F0` + `F1`):** Parametric generics, closures (`Fn`/`FnOnce`) with **`Fn`-type `requires`/`ensures` behavioral subtyping contracts**, callback effect subtyping (`D15`), `const`, default/named arguments, record-field punning (`Point(x:, y: expr)`), `if let`, nested/or/string/range (`..=`)/guarded patterns, `Map<String, T>`/`Set<String>`, list literals, `listPop`/`listTruncate`, `intToString`/`unreachable()`/`float{64,32}ToBits`, primitive auto-format in `$"..."`, destructive `match` CoW, nested `Own<T>`/`Bytes`, O(1) CoW isolation across executable backends, refined casts & record fields, `Secret<T>` trap-path volatile zeroization, structural JSON/Schema/GPU-layout derivation, and `target(glsl)`.
- **Developer experience (`F2`):** DWARF `-g`/`--debug` LLVM metadata + `uwtable` symbolicated native traps (`backends/llvm/debug_metadata.spur`), `spur lsp` (JSON-RPC 2.0 server), `spur pkg` (`tools/spur-pkg/`, pure-data `package.spur`, `spur.lock`, MVS solver, content-addressed cache), `spur doc` (HTML/Markdown/AI-index), and `spur repl` (interactive VM session).
- **Standard library & 6-repo ecosystem (`F3`):** Core `spur` ships a lean **26-subsystem** `stdlib/` (`args`, `bytes`, `concurrent`, `crypto`, `dst`, `encoding`, `fs`, `hash`, `http`, `ipc`, `json`, `log`, `math`, `net`, `os`, `path`, `platform`, `proc`, `rand`, `regex`, `sync`, `text`, `time`, `url`, `utf8`, `uuid`). Domain packages live in dedicated first-party repositories: [`Spur-lang/spur-packages`](https://github.com/Spur-lang/spur-packages) (`csv`, `sqlite`, `toml`, `compress`, `archive`, `http2`, `ws`, `dns`, `tls_pq`, `audio`), [`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx) (2D/3D GPU engine & zero-JSPI `spur-web`), [`Spur-lang/spur-ui`](https://github.com/Spur-lang/spur-ui) (UI router & `spur-mobile`), and [`Spur-lang/spur-ai`](https://github.com/Spur-lang/spur-ai) (`spur::ai`, `spur::tensor`).
- **Platforms & distribution (`F4`):** Pure-Spur Windows core runtime (`runtime_os_windows.spur`, `runtime_os_windows_iocp.spur`, Win64 `switchStack` in `fiber_ctx.spur`), audited Rust crypto/TLS & hosted FFI shims (`runtime/stdlib_ffi/`, being reduced to crypto/TLS-only), WASM async fibers (`backends/wasm/async_fibers.spur`), cross-compilation presets, GitHub Releases installers ([`docs/INSTALL.md`](./INSTALL.md) & `spur-lang.org`).
- **Throughput & formal verification (`F5`):** LLVM inline `String`/`List` header fast paths + ThinLTO guards, O(log n) `LineOffsetIndex` + linear-time Tarjan SCC, concurrent multi-shard LLVM emission, GPU storage/workgroup bounds `$unchecked` elision, refined field entry assumptions, Tier-0 interval narrowing, runnable Quint `--mbt` emission, standard-axiom signed `Int64` & `SimdVec` Lean 4 proofs, and fault-injectable `net`/`io` simulation (`backends/vm/sim_faults.spur`).
- **Targets & self-hosting:** Byte-identical fixed-point self-hosting (`spur3 == spur4`) on macOS arm64 & Linux x86_64; 11 executable/device/declaration target profiles across 6 backend families (see [`BACKEND_MATRIX.md`](./BACKEND_MATRIX.md)) + 3 formal extractors (`smt`, `lean`, `quint`).

---

## 2. Milestone Status Ledger

| Track | Status | Shipped Highlights | Remaining Polish / v2.0 Follow-Ups |
|---|---|---|---|
| **F0 — Consolidation & Pure-Spur Core Runtime** | **Complete** | `runtime/c_shim/` deleted (pure-Spur core runtime `runtime/spur/` + audited Rust `runtime/stdlib_ffi/` being reduced to crypto/TLS-only), retired `interface` removed, `TENETS.md` & 5 Brain guides shipped | Shrink `runtime/stdlib_ffi/` to crypto/TLS-only |
| **F1 — Language & Verified Contracts** | **Complete** | `Fn`-type contracts, destructive `match` CoW, `Map<String>`/`Set<String>`, `Own<T>` nesting, pattern upgrades, `const`, defaults, punning, `Secret<T>` trap zeroization, `target(glsl)` | C11 `--heap` `Set`/`Queue`/`Pool` parity ([`BACKEND_MATRIX.md`](./BACKEND_MATRIX.md)) |
| **F2 — Developer Experience** | **Complete** | DWARF `-g` + symbolicated traps, `spur lsp`, `spur pkg` (`package.spur` + `spur.lock`), `spur doc`, `spur repl` | Ongoing LSP incremental tuning & registry rollout |
| **F3 — Lean Core Stdlib & Ecosystem Split** | **Complete** | 26-subsystem core `stdlib/` + dedicated first-party repos (`spur-packages`, `spur-gfx`, `spur-ui`, `spur-ai`) | Continuous fuzzing & live interop benchmarks |
| **F4 — Platforms & Distribution** | **Complete** | Pure-Spur Win32/IOCP + Win64 fibers, WASM async fibers, embedded bare-metal targets, GitHub Releases & `install.sh` ([`INSTALL.md`](./INSTALL.md)) | Release signing & notarization automation |
| **F5 — Throughput & Formal Polish** | **Complete** | Inline headers, Tarjan SCC + `LineOffsetIndex`, parallel shard emitter, fault-injection VM, refined field assumptions, Quint `--mbt`, signed `Int64` & SIMD Lean 4 proofs | Const-generic `Simd<T, N>` ([`ROADMAP.md`](./ROADMAP.md)) |
| **G0–G5 — Unified GPU Stack** | **Complete** | Unified math, `gpu_layout`, barrier uniformity, GPU-VM, direct SPIR-V 1.6 / Apple MSL 3.1 / WGSL / WebGL2 GLSL emitters (`spur emit wgsl\|glsl\|spirv\|msl`), RT/Mesh/CoopMat, and external GPU engine in [`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx) | Hardware Vulkan/Metal/mobile device CI coverage |

---

## 3. Ongoing Engineering Focus (Post-Phase 7 Hardening)

With Phases 0–7 shipped, ongoing work focuses on hardening and operational quality:
1. **Backend Parity Transparency:** Keep [`BACKEND_MATRIX.md`](./BACKEND_MATRIX.md) strictly synchronized with live emitter tests so users never encounter undocumented target gaps.
2. **Runtime Minimization:** Continue moving remaining hosted durable FS and IPC/process shims out of `runtime/stdlib_ffi/` into pure Spur (`runtime/spur/`) until `runtime/stdlib_ffi/` is strictly crypto/TLS-only.
3. **Real-Hardware Verification:** Expand hardware CI coverage across Windows native, Linux arm64, Apple Silicon Metal 3, Vulkan 1.3, and mobile simulator/device harnesses.
