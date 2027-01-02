<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/logo/spur-apollo-banner-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/logo/spur-apollo-banner-light.svg" />
    <img alt="Spur — Prove it once. Run it everywhere." src="./assets/logo/spur-apollo-banner-dark.svg" width="704" />
  </picture>
</p>

# Spur — *Prove it once. Run it everywhere.*

![Status: 0.x Stage 1](https://img.shields.io/badge/status-0.x%20Stage%201-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](./LICENSE)

**Spur** ([`Spur-lang/spur`](https://github.com/Spur-lang/spur) · [Language Book](./docs/language/README.md) · [spur-lang.org](https://spur-lang.org)) is a self-hosted systems language compiling one verified codebase to **native LLVM**, **tiny WebAssembly (~1 KB+)**, **freestanding C11**, **bare-metal ARM/RISC-V**, and **GPU shaders (SPIR-V, WGSL, Metal 3 MSL, WebGL2 GLSL)** — with built-in **Tier 0 + Z3/Bitwuzla + Lean 4** proofs, **value / O(1) Copy-on-Write semantics** (`read` / `edit` / `take`), a **9-effect static lattice + MIR `guarantees`**, linear `must` types, `Secret<T>` isolation, **no garbage collector**, and **no lifetime annotations**.

> **Honest `0.x` status:** `spur` compiles itself to a byte-identical fixed point on Linux `x86_64` and macOS `arm64` on a **pure-Spur core runtime** (`runtime/spur/`: allocator, CoW, fibers, epoll/kqueue/IOCP reactor, `time`, `log`, `os`, `proc`, `ipc`, plain HTTP/1.1, and core `fs` read/stat/mkdir/remove/flock/walk) paired with **audited Rust crypto, minimal `rustls` PQ TLS, and 26 durable `fs` power-loss-sync primitives** (`runtime/stdlib_ffi/`). Formal Lean 4 proofs cover **20 pure microkernels** (`kernels/`) and **100 `MemoryModel` theorems (`0 sorry`; 194 total across `proofs/`)**; the compiler end-to-end is tested, not verified.

## Why Spur (Its Own Paradigm) & Applicability Map

Spur is **not** Rust, **not** Go, **not** C, and **not** Zig. Instead of forcing a tradeoff between a garbage collector and manual lifetime annotations—or splitting CPU, embedded, GPU, and formal proof code across four languages—Spur unites value-first O(1) CoW memory, explicit `edit`/`take` + `must` linearity, compiler-tracked effects & `guarantees`, `Secret<T>` flow isolation, structured race-free fibers, and built-in Tier-0/SMT/Lean 4 proofs in one language.

- **Shines today:** Verified systems kernels & parsers (`--elide-proved`, `guarantees alloc = 0`), security-critical logic (`Secret<T>`, SHA-256 `[unsafe_hashes]`, dependency effect sandboxes), bare-metal/freestanding C11 & Cortex-M4/RISC-V firmware (`8 KiB` stack cap, zero runtime), portable compute/graphics shaders (WGSL, MSL, SPIR-V, WebGL2 GLSL with static barrier uniformity & `gpu_layout`), and deterministically tested concurrent services (`scope`/`spawn`/`select` + `spur test --simulate --seed N`).
- **Works today with caveats:** WASM/WASI (subset of containers; JSPI fibers on WASM only), C interop (`export` scalar-only today), `Decimal` (heap-allocated today; stack-inline queued), `law` property testing (floats & maps skipped today), and `forall`/`exists` / `for` invariants / external `proof lean` (parsed/checked today; lowering queued).
- **Still growing / external today:** Rich GUI/3D & tensor stacks live in sibling repos (`spur-gfx`, `spur-ui`, `spur-ai`), not core `stdlib/`; use `spur bindgen` for third-party C libraries; IDE/debugger polish is ongoing.

Read the full 12-chapter verified guide in **[`docs/language/README.md`](./docs/language/README.md)**, plus the **[Math-Native Systems Paradigm](./docs/language/MATH_POWERHOUSE.md)** and **[Whole-System Certification Blueprint](./docs/language/CERTIFICATION_VISION.md)**.

## Quickstart

### Install a Release Binary

Installs `spur` and `spur3` (two names for the same compiler) into `~/.local/bin` (see [`docs/INSTALL.md`](./docs/INSTALL.md) or [GitHub Releases](https://github.com/Spur-lang/spur/releases)):

```bash
curl -fsSL https://spur-lang.org/install.sh | sh
# Or install directly from GitHub Releases:
curl -fsSL https://github.com/Spur-lang/spur/releases/latest/download/install.sh | sh
spur --version
```

### Build from Source (`spur` + `spur-pkg`)

Requires Bash, Clang (`lld` on Linux), and an existing `spur3` seed (or cold-bootstrap via [`Spur-lang/spur-bootstrap`](https://github.com/Spur-lang/spur-bootstrap)):

```bash
git clone https://github.com/Spur-lang/spur.git && cd spur

# 1. Self-host and verify byte-identical fixed point (build/spur3 == build/spur4)
bash tests/bootstrap/bootstrap.sh --seed /path/to/spur3
install -Dm755 build/spur3 ~/.local/bin/spur3
ln -sf spur3 ~/.local/bin/spur

# 2. Build and install the standalone `spur-pkg` helper dispatched by `spur pkg`
mkdir -p ~/.spur/libexec
spur build --stdlib=stdlib --entry tools::spur_pkg::main::main \
  -o ~/.spur/libexec/spur-pkg \
  kernels/utf8.spur util/text.spur util/text_helpers.spur util/sha256.spur \
  util/toml_*.spur tools/spur-pkg/*.spur
```

## Packages in 30 Seconds (`package.spur` + `spur pkg`)

Declare dependencies in pure-data `package.spur` (executable code is rejected at parse time):

```spur
package billing_cli "0.1.0"
  entry app::main
  sources ["src"]
  use spur::csv "^0.1.0"
  use spur::sqlite "^0.1.0" effects [alloc, fs, ffi]
  override spur::csv path "./forks/spur.csv"         -- optional local patch
  allow_unsafe [spur::sqlite]                        -- explicit opt-in; default is UnsafeForbid
end
```

Manage lockfiles, caches, local forks, and air-gapped vendor trees with `spur pkg`:

```bash
spur pkg update                       # deterministic MVS resolve (1 version per namespace) -> spur.lock
spur pkg install                      # frozen install from spur.lock -> read-only ~/.cache/spur/pkg/<sha256>/
spur pkg fork spur::csv               # copy locked package to ./forks/spur.csv + record override
spur pkg override spur::csv ../csv    # point a namespace at a local directory (--remove to clear)
spur pkg outdated                     # report locked vs latest compatible & breaking releases
spur pkg vendor                       # materialize locked packages into ./vendor/ for air-gapped builds
```

- **Zero `node_modules/` in your repo:** packages live in a global, read-only, SHA-256 content-addressed store (`~/.cache/spur/pkg/<sha256>/`).
- **`UnsafeForbid` + `[unsafe_hashes]` by default:** every dependency defaults to zero `unsafe`. Namespaces listed in `allow_unsafe [...]` must be cryptographically pinned in `spur.lock` (`spur check --audit --write-lock`), failing closed on any drift.
- **Architectural zones + package-sealed `private`:** enforce non-transitive `zone` / `subzone` / `entry` / `allow` boundaries (plus `sealed` closure-escape locks) in `package.spur`, paired with package-sealed `private` namespaces so external packages cannot reopen a namespace to access private internals — see **[`docs/ZONES.md`](./docs/ZONES.md)**.
- **Reachability-gated native linking:** FFI archives declared via `native_lib` / `native_archive` (such as `libspur_sqlite_ffi.a`) and their link flags are linked **only** when an `extern` in that namespace is reachable in emitted MIR — zero bloat for unused archives.

See **[`docs/PACKAGES.md`](./docs/PACKAGES.md)** for the full `package.spur`, `spur.lock`, cache, unsafe-audit, and native-linking reference.

## 60-Second Proof-to-Native Example

Save as `ledger.spur` (or run the full multi-file demo via [`examples/sixty_second_demo/run_demo.sh`](./examples/sixty_second_demo/run_demo.sh)):

```spur
unit Cents: Int

function addDeposit(balance: Cents, amount: Cents) returns Cents
  requires balance >= 0 Cents and balance <= 100000000 Cents
  requires amount > 0 Cents and amount <= 100000000 Cents
  ensures result == balance + amount and result > balance
do
  return balance + amount
end

law addDepositStrictlyIncreases(balance: Cents, amount: Cents)
  requires balance >= 0 Cents and balance <= 100000000 Cents
  requires amount > 0 Cents and amount <= 100000000 Cents
  ensures addDeposit(balance, amount) > balance
end

test "addDeposit preserves invariant" effects none
do
  assertEq(addDeposit(1000 Cents, 250 Cents), 1250 Cents)
end

function main() returns Int
do
  let total = addDeposit(1000 Cents, 250 Cents)
  if total == 1250 Cents
    return 0
  end
  return 1
end
```

Check, prove, test, and compile to native LLVM, WebAssembly, freestanding C11, or GPU shaders:

```bash
spur check ledger.spur                                          # type, effect, linearity, and contract check
spur prove ledger.spur                                          # discharges contracts, law & overflow freedom
spur test ledger.spur                                           # runs executable tests & laws natively (`--vm` or `SPUR_RUNTIME=/path/to/spur/runtime` outside a checkout)
spur build --release ledger.spur -o ledger && ./ledger
spur build --target wasm ledger.spur -o ledger.wasm             # ~1 KB standalone WASM (zero heap runtime)
spur emit c11 --freestanding --header -o ledger.c ledger.spur   # freestanding C11 + ledger.h
spur emit wgsl examples/sixty_second_demo/shader.spur -o shader.wgsl  # also: spirv, msl, glsl
```

## 6-Repo Spur Ecosystem

Core `spur` ships a lean 26-subsystem standard library (`stdlib/`). Domain packages live in dedicated first-party repositories:

| Repository | Scope | Key Namespaces |
| --- | --- | --- |
| [**`Spur-lang/spur`**](https://github.com/Spur-lang/spur) | Self-hosted compiler (`spur` / `spur3`), `spur-pkg`, lean core stdlib, pure-Spur core runtime + audited Rust crypto, PQ TLS, and 26 durable `fs` sync primitives, proofs | `stdlib::*`, `tools::spur_pkg` |
| [**`Spur-lang/spur-packages`**](https://github.com/Spur-lang/spur-packages) | 10 official first-party packages (CSV, SQLite, TOML, compression, archives, HTTP/2, WS, DNS, PQ-TLS, audio) | `spur::csv`, `spur::sqlite`, `spur::toml`, `spur::compress`, `spur::archive`, `spur::http2`, `spur::ws`, `spur::dns`, `spur::tls_pq`, `spur::audio` |
| [**`Spur-lang/spur-gfx`**](https://github.com/Spur-lang/spur-gfx) | 2D/3D GPU engine, live Metal 3 / Vulkan 1.3 / WebGPU bindings, zero-JSPI `spur-web` browser runtime | `spur::gfx`, `spur::platform::*`, `packages::spur_web` |
| [**`Spur-lang/spur-ui`**](https://github.com/Spur-lang/spur-ui) | Cross-platform Web / Desktop / Mobile UI router and deterministic iOS/Android `spur-mobile` bundlers | `spur::ui::router`, `packages::spur_mobile` |
| [**`Spur-lang/spur-ai`**](https://github.com/Spur-lang/spur-ai) | Pure-Spur LLM SDK (OpenAI, Anthropic, MCP, SSE, BPE, GGUF, quant) & tensor autograd/compute | `spur::ai`, `spur::tensor` |
| [**`Spur-lang/spur-bootstrap`**](https://github.com/Spur-lang/spur-bootstrap) | Frozen Stage-0 Rust seed compiler for reproducible source-only cold bootstrap | Stage-0 bootstrap only |

**API Docs (`docgen/`):** Generate human or compact AI-index API documentation from any Spur module tree using the built-in `docgen/` tool:

```bash
spur doc --ai-index --exclude-tests -o docs stdlib
```

## What Is Proved vs. What Is Tested

- **Formally proved in Lean 4:** **20 pure compiler/runtime decision microkernels** in `kernels/` (plus `mvs_tests.spur`) and **100 `MemoryModel` theorems (`0 sorry`; 194 total theorems across `proofs/`, `0 sorry`)** covering CoW refinement, linearity safety, effect isolation, and ghost erasure. Six Quint models (`cow`, `pool`, `mvs`, `fiber_mem`, `conc`, `sched`) validate state transitions via trace replay.
- **Tested, not end-to-end proved:** Frontend, MIR lowering, native/WASM/C11/GPU backends, pure-Spur core runtime (`runtime/spur/`, ASan/UBSan/LSan/TSan), audited Rust crypto, PQ TLS, and 26 durable `fs` sync primitives (`runtime/stdlib_ffi/`), and byte-identical fixed-point self-hosting are covered by differential parity, oracle, and sanitizer suites.

## Running the Tests

```bash
bash tests/ci/run_runtime_sanitizers.sh                       # pure-Spur core runtime under ASan/UBSan/LSan/TSan
bash tests/oracle/run_oracle.sh --mode run --compiler ./build/spur3
spur test --stdlib=stdlib                                     # core stdlib tests & laws (native default)
```

## Further Reading & Field Guides

- **Language Book & Vision:** **[`docs/language/README.md`](./docs/language/README.md)** (12 compiler-verified chapters + runnable examples) · [`docs/language/MATH_POWERHOUSE.md`](./docs/language/MATH_POWERHOUSE.md) · [`docs/language/CERTIFICATION_VISION.md`](./docs/language/CERTIFICATION_VISION.md)
- **Packages, Zones & Lockfiles:** [`docs/PACKAGES.md`](./docs/PACKAGES.md) · [`docs/ZONES.md`](./docs/ZONES.md) · [`docs/INSTALL.md`](./docs/INSTALL.md) · [`docs/STDLIB.md`](./docs/STDLIB.md)
- **Architecture, Brand & Design System:** [`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md) · [`docs/BRAND.md`](./docs/BRAND.md) · [`docs/DESIGN_SYSTEM.md`](./docs/DESIGN_SYSTEM.md)
- **Coming from Another Language:** [`RUST_BRAIN.md`](./docs/RUST_BRAIN.md) · [`C_BRAIN.md`](./docs/C_BRAIN.md) · [`GO_BRAIN.md`](./docs/GO_BRAIN.md) · [`PYTHON_BRAIN.md`](./docs/PYTHON_BRAIN.md) · [`TS_BRAIN.md`](./docs/TS_BRAIN.md) · [`THINKING_IN_SPUR.md`](./docs/THINKING_IN_SPUR.md)
- **AI Agents & Spec:** [`llms.txt`](./llms.txt) · [`docs/SPUR_AI_SPEC.md`](./docs/SPUR_AI_SPEC.md) · [`docs/SPUR_STDLIB_INDEX.md`](./docs/SPUR_STDLIB_INDEX.md)
- **Benchmarks, Backends & Verification:** [`docs/BENCHMARKS.md`](./docs/BENCHMARKS.md) · [`docs/BACKEND_MATRIX.md`](./docs/BACKEND_MATRIX.md) · [`docs/AUDIT_GUIDE.md`](./docs/AUDIT_GUIDE.md) · [`docs/ROADMAP.md`](./docs/ROADMAP.md)

## License

[MIT](./LICENSE) · Contributions across all 6 Spur-lang repositories are covered by the single [`CLA.md`](./CLA.md) (v1.0).
