# `spur` Benchmarks

Reproducible performance benchmarks for the self-hosted SPUR compiler (`spur`) and its Lean 4 kernel-proved microkernels (`kernels/*.spur` now has 17 proved microkernels, while `bench_kernels.spur` benchmarks the original 14 Wave 1 kernels). All benchmark runners are written in 100% pure SPUR.

## Files

Compiler throughput (1M lines):

- [`benchmark_host.spur`](./benchmark_host.spur), [`benchmark_text.spur`](./benchmark_text.spur), [`benchmark_timing.spur`](./benchmark_timing.spur) — Shared pure-SPUR host process, sanitized environment detection, and `/usr/bin/time` peak-RSS timing utilities.
- [`corpus_generator.spur`](./corpus_generator.spur) — Writes the deterministic 2,500-file, 1,000,000-nonblank-line corpus and verifies its SHA-256.
- [`throughput_benchmark.spur`](./throughput_benchmark.spur) — Times `check` and `emit llvm` with any compiler binary you supply and prints a Markdown table.

Proved microkernels:

- [`bench_kernels.spur`](./bench_kernels.spur) — 14 pure data-dependent SPUR hot loops (one per Wave 1 microkernel). `kernel_benchmark.spur` runs `spur3 emit llvm` on `kernels/*.spur` + `bench_kernels.spur` and `spur3 emit llvm --elide-proved` on the pure-SPUR runtime groups, then compiles and links with `clang -O3 -flto` so LLVM inlines the proved kernels and runtime calls.
- [`harness.c`](./harness.c) — Minimal `CLOCK_MONOTONIC` best-of-7 timing driver verifying deterministic checksums across architectures.
- [`kernel_benchmark.spur`](./kernel_benchmark.spur) — Cross-platform pure-SPUR runner (macOS ARM64 & Linux x86_64) that collects strictly sanitized environment metadata, appends one structured record to [`results.jsonl`](./results.jsonl), and regenerates [`RESULTS.md`](./RESULTS.md).
- [`results_renderer.spur`](./results_renderer.spur) — Pure-SPUR renderer regenerating [`RESULTS.md`](./RESULTS.md) from [`results.jsonl`](./results.jsonl).
- [`results.jsonl`](./results.jsonl) — Append-only machine-readable benchmark log (one JSON object per run).
- [`RESULTS.md`](./RESULTS.md) — Human-readable performance history and cross-architecture tables rendered from `results.jsonl`.

## Reproducing the 1M-line compiler figures

You need `spur3`, `/usr/bin/time` (on Debian or Ubuntu: `apt install time`), and a compiler binary. [`tests/bootstrap/README.md`](../tests/bootstrap/README.md) explains how to build `build/spur3`. Build and run the pure-SPUR throughput runner:

```bash
spur3 build benchmarks/benchmark_host.spur benchmarks/benchmark_text.spur benchmarks/benchmark_timing.spur benchmarks/corpus_generator.spur benchmarks/throughput_benchmark.spur --entry benchmarks::throughput_benchmark::main -o build/throughput_benchmark
SPUR_BENCH_COMPILER=./build/spur3 SPUR_BENCH_TRIALS=3 SPUR_BENCH_STDLIB=1 ./build/throughput_benchmark
```

To keep and inspect the corpus, generate it first:

```bash
spur3 build benchmarks/benchmark_host.spur benchmarks/benchmark_text.spur benchmarks/corpus_generator.spur --entry benchmarks::corpus_generator::main -o build/corpus_generator
SPUR_CORPUS_OUT=build/corpus-1m ./build/corpus_generator
cat build/corpus-1m/f*.spur | sha256sum    # macOS: shasum -a 256
SPUR_BENCH_COMPILER=./build/spur3 SPUR_BENCH_CORPUS=build/corpus-1m ./build/throughput_benchmark
```

Both digests must be `f52dec436c9ecff535a402527c2e2cb253ff52a72c748596f75703e785f5a6be`. The runner rejects any other corpus.

### Method

- Each workload gets one untimed warm-up, then `SPUR_BENCH_TRIALS` timed runs. The table shows the median wall time, every trial, and the highest peak RSS. Files are therefore already in the page cache.
- Wall time is a monotonic clock around the whole process, including about 1 ms of wrapper start-up. Peak RSS comes from `/usr/bin/time`.
- One-core runs set `SPUR_JOBS=1` and are pinned with `taskset` when it is available. macOS has no equivalent, so those runs are single-threaded but not pinned. All-core runs set `SPUR_JOBS` to the number of usable logical CPUs.
- `check` runs without `--cache-dir`, so no trial reuses earlier results.
- `emit llvm` streams 64 shards into a fresh temporary directory (about 360 MiB, on the disk that holds `TMPDIR`). The run fails unless all 64 are written. Clang and linking are not included.
- Lines are nonblank source lines.

### What the corpus does and does not show

The corpus is synthetic: 5,000 records of 150 `Int` fields, each with a function that sums 44 of them. It measures scaling to a large, simple program. It has no generics, effects, pattern matching or cross-file references, so **its lines/s is a best case and does not predict speed on ordinary code**. The self-check rows run the same compiler over its own source and are the better guide: in the reference run they are about 18 times slower per line.

### Reference run

Ubuntu 24.04 (x86_64), Intel Core i9-13900KF, 32 logical CPUs, 25 GiB RAM, on a shared machine with light background load. Compiler SHA-256 `22dec1e70b64ae667405331c855c5a286daf9f3c5c9686fb34f8c9ff292df24d`.

| Workload | Jobs | Median s | Trials s | Lines/s | Peak RSS MiB |
|---|---:|---:|---|---:|---:|
| 1M-line check, 1 core | 1 | 0.884 | 0.884, 0.897, 0.875 | 1,130,966 | 91.9 |
| 1M-line check, all cores | 32 | 0.146 | 0.145, 0.146, 0.147 | 6,834,703 | 116.7 |
| Compiler self-check, 1 core (343 files, 79,257 lines) | 1 | 1.243 | 1.246, 1.243, 1.196 | 63,781 | 93.5 |
| Compiler self-check, all cores | 32 | 0.199 | 0.212, 0.199, 0.194 | 398,404 | 215.7 |
| 1M-line emit llvm, 64 shards, all cores | 32 | 1.144 | 1.139, 1.144, 1.231 | 873,943 | 535.4 |
| Stdlib check, all cores (95 modules) | 32 | 0.049 | 0.049, 0.048, 0.056 | 296,155 | 90.7 |

Expect different absolute numbers on other hardware, and several percent of variation between runs on the same machine. The self-check line count changes as the compiler does.

## Reproducing the kernel figures

```bash
spur3 build benchmarks/benchmark_host.spur benchmarks/benchmark_text.spur benchmarks/benchmark_timing.spur benchmarks/results_renderer.spur benchmarks/kernel_benchmark.spur --entry benchmarks::kernel_benchmark::main -o build/kernel_benchmark
SPUR_BENCH_COMPILER=spur3 SPUR_BENCH_COMMIT="$(git rev-parse HEAD)" SPUR_BENCH_APPEND=1 ./build/kernel_benchmark
```

Every run records UTC timestamp, commit SHA, sanitized hardware/OS/compiler info (zero usernames, hostnames, or local paths), compiler turnaround timings (`spur check`, `spur test`, warm `spur prove --lean`, `spur build --release`), and per-kernel `ns/op`, `M ops/s`, and deterministic checksums.
