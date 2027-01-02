# Bootstrap gates

Run from the repository root with Bash, clang and a `spur3` to
start from, the seed. Linux also needs lld for ThinLTO.

## Reproduce `spur3 == spur4` (~65s)

On Linux `x86_64` (Ubuntu 24.04 / GLIBC 2.39+), download the pinned `seed-v3`
compiler binary (converged from `43006de`), verify its SHA-256, and run the
self-hosting fixed-point gate:

```sh
curl -fsSL -o spur3-linux-x86_64 \
  https://github.com/Spur-lang/spur/releases/download/seed-v3/spur3-linux-x86_64
echo "7b926ad28df8283688951e103a2dc93c66dc2a5a79eddc5b99c761da5683ee24  spur3-linux-x86_64" \
  | sha256sum --check --strict -
chmod +x spur3-linux-x86_64

# Reproduce the byte-identical fixed point (build/spur3 == build/spur4) in ~65s
bash tests/bootstrap/bootstrap.sh --seed ./spur3-linux-x86_64 --skip-rungs
```

Omit `--skip-rungs` to also run the post-fixed-point probe and full oracle suite.

## Self-compilation

```sh
bash tests/bootstrap/bootstrap.sh --seed /path/to/spur3
bash tests/bootstrap/bootstrap.sh --seed /path/to/spur3 --skip-rungs
bash tests/bootstrap/bootstrap.sh --dry-run
```

Without `--seed` (legacy alias: `--from-spur2`), the seed is `$SPUR3_SEED`, then
`spur3` on PATH, then `~/.local/bin/spur3`. An installed release and `build/spur3` both work.

A live run

1. builds `build/spur3` with the seed and `build/spur4` with `build/spur3`,
2. compares the LLVM modules and the binaries of the two byte for byte,
3. compiles and runs a probe for `match` results that hold a list,
4. runs the oracle with `build/spur3` in `--mode run`: every check, error,
   return value and trap expectation.

`--skip-rungs` stops after the comparison. `--dry-run` prints the sorted,
repo-relative sources without writing files or needing a compiler.

The seed emits `build/spur3`, so a seed from before a change to the code
generator makes other modules than this tree does. The driver then moves
`build/spur4` to `build/spur3`, builds `build/spur4` again and compares those.
A seed with the literal format from before sharding first builds a temporary
compiler as one -O0 module with its own literal ABI.

The seed must accept the source of this tree and emit all pure-SPUR runtime
ABIs (use the `seed-v3` release or a current `spur3` binary; the legacy C fallback
stage has been removed). To use a new language feature in the compiler itself,
first land the feature, then replace the seed.

Use a single writer: each live run replaces `build/spur3` and `build/spur4`.
Compare on the same host with an unchanged toolchain and shard count.

Compiler stages use 64 LLVM modules by default. Set `SPUR_LLVM_SHARDS=1`
to keep one .ll and .o per stage. The number of workers follows `nproc`
independently of module count. A link probe tries lld first, then the
system linker, preferring ThinLTO to full LTO on each. If neither works
the build uses plain -O2. Timings include Clang for all modules, bridge
and runtime sources, plus the link. They exclude emission and auditing.

## Cold-bootstrap lineage (`Spur-lang/spur-bootstrap`)

The self-hosted compiler's bootstrap chain originates from a source-only
**Stage-0 Rust seed compiler** archived in
[`Spur-lang/spur-bootstrap`](https://github.com/Spur-lang/spur-bootstrap):

1. **Stage-0 (historical Rust seed):** `Spur-lang/spur-bootstrap` (`sal-cli`,
   built from stable Rust via `cargo build --release -p sal-cli`; accepts both
   `.spur` and historical `.sal` source files) compiled the earliest self-hosted
   compiler snapshots (`spur1`/`spur2`) while the compiler still shared the
   Stage-0 syntax and runtime boundary.
2. **Self-hosted convergence (`seed-v1` -> `seed-v3`):** Once the self-hosted
   compiler moved to the 100% pure-SPUR, zero-C runtime (`runtime/spur/`) and
   reached a byte-identical fixed point (`build/spur3 == build/spur4`),
   converged Linux `x86_64` binaries were published as bootstrap seed releases.
   The current pinned seed is `seed-v3` (Ubuntu 24.04 / GLIBC 2.39, converged
   from `43006de`, asset `spur3-linux-x86_64`, SHA-256
   `7b926ad28df8283688951e103a2dc93c66dc2a5a79eddc5b99c761da5683ee24`).
3. **Current tree:** This repository depends on pure-SPUR runtime ABIs and
   self-hosted language features added after Stage-0 was frozen, so rebuilding
   HEAD directly starts from `seed-v3` (or any recent `spur3` release) rather
   than invoking `sal-cli` directly on HEAD. `Spur-lang/spur-bootstrap` remains
   public, CI-tested, and buildable from source so the entire bootstrap lineage
   is transparent and auditable.

## The seed in CI

`ci.yml` downloads `spur3-linux-x86_64` from the `seed-v3` release
(`https://github.com/Spur-lang/spur/releases/download/seed-v3/spur3-linux-x86_64`,
100% pure-SPUR, zero-C runtime, Ubuntu 24.04 / GLIBC 2.39, converged from
`43006de`) and accepts it only if its SHA-256 matches
`7b926ad28df8283688951e103a2dc93c66dc2a5a79eddc5b99c761da5683ee24`. The repository
variables `SPUR3_SEED_URL` and `SPUR3_SEED_SHA256` override both. `release.yml`
and `pages.yml` start from the same seed. For macOS, Linux `arm64`, and Windows
`x86_64`, the seed emits target LLVM IR on Linux, and each target runner links
that into a native seed of its own. To replace the seed, upload a `spur3` that
passed a full bootstrap, then update the URL/SHA-256 in all workflows:

```sh
cp build/spur3 spur3-linux-x86_64
gh release upload seed-v3 spur3-linux-x86_64 --clobber
sha256sum spur3-linux-x86_64
```

The first time, create the release instead. Mark it as a prerelease if you want
the release installer to keep selecting the latest versioned `v*` release:

```sh
gh release create seed-v3 spur3-linux-x86_64 --prerelease --title "Bootstrap seed" \
  --notes "The spur3 that CI starts from. To use SPUR, install a release."
```

## Determinism

Use `emit llvm --shards N` with a positive decimal count. Omitting the
option or choosing 1 preserves the single-module format. For larger counts
each module starts with `; === SPUR_LLVM_SHARD k/N ===` (zero-based).
FNV-1a of the qualified function name modulo N selects the owning module.
Module zero owns the entry wrapper. Each module declares the SPUR functions
it calls and emits its own hooks and content-addressed literals. The linker
coalesces equal literals and supplies bounds for immutable descriptors.
Compile each module separately and link all objects in shard order.

The driver audits every module before compilation and compares matching
shards byte for byte. For example, after a default run use

```sh
./build/verify_determinism --check-ll build/spur3_shards/shard_0000.ll
cmp build/spur{3,4}_shards/shard_0000.ll
./build/verify_determinism --compare build/spur3 build/spur4
```

For `SPUR_LLVM_SHARDS=1` use

```sh
./build/verify_determinism --check-ll build/spur3.ll
./build/verify_determinism --compare build/spur3.ll build/spur4.ll
./build/verify_determinism --compare build/spur3 build/spur4
```

Comparison also audits each .ll for host paths, timestamps, PIDs, global
ordering/duplicates and stray non-ASCII bytes. No normalization before hashing.
Failures report line numbers or the first differing byte and both sizes.

## Native differential checks

```sh
bash tests/ci/run_conformance_ci.sh core
bash tests/ci/run_conformance_ci.sh hosts
bash tests/ci/run_conformance_ci.sh fuzz-perf
```

Conformance and differential fuzz suites are implemented in pure SPUR (`tests/parity/conformance_runner.spur` and `tests/parity/diff_fuzz_runner.spur`).
Without `--compiler` or `--emitter` the harness compares the VM and the LLVM
backend of this tree with the installed `spur3`, or `SPUR3_BIN`. An emitter is
split into arguments without a shell and writes IR to stdout; without a
source placeholder it receives `--entry NAME FILE`. For each integer run/trap
directive the harness links an Int64 C caller with the exported function and
the pure-SPUR runtime (`runtime/spur/`), then compares status, stdout bytes and MIR trap number. A native
trap must exit 1 and report `trap N` on stderr. The C caller checks the sticky
error via `spur_runtime_take_arith_error` when linked. A bare crash is never
accepted as a trap. Sanitizer reports fail the run.
