# SPUR Standard Library (`stdlib/`)

The core `stdlib/` tree contains **26 lean subsystems** plus the shared FFI error-code table
(`stdlib/ffi_codes.spur`). Domain libraries (`csv`, `sqlite`, `toml`, `compress`, `archive`, `http2`,
`ws`, `dns`, `tls_pq`, `audio`, `gfx`, `gpu`, `ui`, `ai`, `tensor`) live in dedicated first-party
repositories ([`Spur-lang/spur-packages`](https://github.com/Spur-lang/spur-packages),
[`Spur-lang/spur-gfx`](https://github.com/Spur-lang/spur-gfx),
[`Spur-lang/spur-ui`](https://github.com/Spur-lang/spur-ui), and
[`Spur-lang/spur-ai`](https://github.com/Spur-lang/spur-ai)) — see [`README.md`](../README.md#6-repo-spur-ecosystem) and [`docs/PACKAGES.md`](./PACKAGES.md).

Core `stdlib/` is split cleanly into three tiers:

- **Pure SPUR (16 subsystems):** Implemented entirely in SPUR with zero `spur_std_*` host externs;
  runs across every backend (VM, native LLVM, WASM, and C11) and carries `test` + `law` suites.
  (Leak regression tests optionally read `spur_runtime_live_allocations`.)
- **Core runtime subsystems (7 subsystems):** `concurrent`, `net`, `os`, `time`, `log`, `proc`, and
  `ipc` run on the pure-Spur core runtime (`runtime/spur/`), so native programs using them need no
  hosted Rust FFI library. Plain HTTP/1.1 in `http` and core `fs` (read/stat/mkdir/remove/flock/walk)
  also run in pure Spur.
- **Audited Rust FFI-backed (3 subsystems):** `crypto`, minimal `rustls` PQ TLS in `http`, and the
  remaining 26 durable `File`/`Dir`/`StagedWrite` power-loss-sync primitives in `fs` wrap audited
  `spur_std_*` C-ABI exports provided by `runtime/stdlib_ffi/`.
- **Shared FFI status codes (1 file):** `stdlib/ffi_codes.spur` defines `errOk()` through
  `errLimit()` and domain-specific status constants in `namespace stdlib`.

## Pure SPUR Subsystems (16 Subsystems)

| Subsystem | Namespace | Summary |
| :--- | :--- | :--- |
| `args` | `stdlib.args` | Declarative CLI flag and subcommand parsing |
| `bytes` | `stdlib.bytes` | `ByteWriter` / `ByteReader`, BE/LE integer codecs, LEB128 varints, length-prefixed framing, bounded wire types (`UInt24`, `Int24`, `UInt48`, `Port`) |
| `dst` | `stdlib.dst` | Deterministic simulation testing (DST) host, virtual scheduler, and simulated network |
| `encoding` | `stdlib.encoding` | Strict hex, Base64, and Base64url (padded and unpadded) encoders and decoders |
| `hash` | `stdlib.hash` | Non-cryptographic hashes: xxHash64, SipHash-2-4, CRC32, FNV-1a |
| `json` | `stdlib.json` | Strict RFC 8259 parser, `JsonDoc` builder, key sorting/deduplication, canonical and pretty stringifier |
| `math` | `stdlib.math` | Integer/fixed-point arithmetic, `UInt256`/`Hash256`, `Complex`, and deterministic trigonometric approximations |
| `path` | `stdlib.path` | Portable POSIX/Windows path joining, normalization, extension and parent queries |
| `platform` | `stdlib.platform` | Target platform / OS / architecture queries |
| `rand` | `stdlib.rand` | Deterministic PRNGs (`SplitMix64`, `Xoshiro256**`) and seeded sampling |
| `regex` | `stdlib.regex` | Linear-time NFA/DFA regular expression engine (no catastrophic backtracking) |
| `sync` | `stdlib.sync` | Channel-backed synchronization primitives (`Mutex`, `RwLock`, `Semaphore`, `WaitGroup`, `Barrier`) |
| `text` | `stdlib.text` | Integer/hex/`Bool`/`Decimal` formatting and parsing, split/trim/pad/replace, ASCII case transforms |
| `url` | `stdlib.url` | RFC 3986 URL parser, percent-encoding, and query parameter utilities |
| `utf8` | `stdlib.utf8` | UTF-8 validation, `decodeAt`, fallible `fromBytes`, code-point encoding and counting |
| `uuid` | `stdlib.uuid` | UUID v4 / v7 parsing, formatting, and comparison |

## Core Runtime Subsystems (7 Subsystems, Pure-Spur Core Runtime)

| Subsystem | Namespace | Summary |
| :--- | :--- | :--- |
| `concurrent` | `stdlib.concurrent` | Bounded channels (`Int`, `String`, `Bytes`), `select`, `scopeCancel`, `ManualScope`, lock-free `EpochWake`, and compiler-certified deterministic parallel map/fold (`parMapOrdered`, `parFold`) |
| `ipc` | `stdlib.ipc` | Unix domain sockets via linear `UnixListener` and `UnixStream` with timeouts |
| `log` | `stdlib.log` | Structured text and JSON-line logging, level filtering, and test capture (`Secret<T>` rejected) |
| `net` | `stdlib.net` | TCP and UDP over linear `TcpListener`, `TcpStream`, and `UdpSocket` with timeouts, and `sleepMs` |
| `os` | `stdlib.os` | CLI arguments, environment variables, working directory, stdio, exit, and shutdown polling |
| `proc` | `stdlib.proc` | Deadlock-free `spawn` / `wait` / `runCapture` over linear `ChildProcess` handles |
| `time` | `stdlib.time` | Monotonic `Instant` / `Duration`, wall-clock Unix timestamps, sleep, and RFC 3339 UTC formatting |

## Audited Rust FFI-Backed Subsystems (3 Subsystems, `runtime/stdlib_ffi/`)

| Subsystem | Namespace | Summary |
| :--- | :--- | :--- |
| `crypto` | `stdlib.crypto`, `stdlib.crypto.compat` | Post-quantum KEM (`ML-KEM-768/1024`, `X25519MLKEM768`), signatures (`ML-DSA-65/87`, `SLH-DSA-128s`), SHA-3/SHAKE256/BLAKE3, ChaCha20-Poly1305/AES-256-GCM, linear `KeyRing` / `EphemeralNonce`, plus policy-gated classical `compat` |
| `fs` | `stdlib.fs` | Core read/stat/mkdir/remove/tempDir/flock/walk run in pure Spur; the remaining 26 durable `File` / `Dir` / `StagedWrite` / `SyncedWrite` power-loss-sync primitives and crash simulator live in `runtime/stdlib_ffi/` |
| `http` | `stdlib.http` | Plain HTTP/1.1 framing, client, server, and SSE run in pure Spur over `stdlib::net`; minimal `rustls` PQ-first TLS 1.3 (`X25519MLKEM768`) and `TlsInfo` live in `runtime/stdlib_ffi/` |

## Fibers and Sockets Example

A call that waits stops only its own fiber. Timeouts are in milliseconds: zero never waits, and a
negative one waits forever. Once a scope is cancelled, calls in it that would wait return `NetCancelled`.
Sockets are used through `edit` and closed with `take`:

```spur
var listener = stdlib::concurrent::moved(take given)
scope connections do
  for _ in 0..clients
    let stream = acceptStream(edit listener)
    spawn(edit connections, take stream) do
      echo(take stream)
    end
  end
end
stdlib::net::tcpCloseListener(take listener)
```

Here `acceptStream` unwraps the result of `tcpAccept`, as [`net/tests.spur`](../stdlib/net/tests.spur)
does.

## HTTPS Without Post-Quantum Key Exchange

`defaultConfig()` uses `TlsPolicy::PostQuantumStrict`: a connection needs post-quantum key exchange
(`X25519MLKEM768`). Some servers offer only classical key exchange. A request to such a server fails
with `HttpError::NoPostQuantumKeyExchange` before any of it is sent. SPUR never falls back by itself.
To allow such servers, opt in at the request site:

```spur
let response = get(configAllowingClassicalKeyExchange(), "https://github.com/")
```

That uses `TlsPolicy::HybridPreferred`, so post-quantum key exchange still comes first where the
server supports it, and certificates are checked as strictly as before. `tls` in the response reports
what was negotiated:

```spur
match get(defaultConfig(), url)
  case Ok(response)
    assert(response.tls.isPostQuantum)
  case Err(problem)
    if problem == HttpError::NoPostQuantumKeyExchange
      printText("only classical key exchange: " + url)
    end
    printText(httpErrorText(problem))
end
```

## Host FFI & Security Boundaries

- **Reserved `spur_std_*` namespace policy:** Only modules under `namespace stdlib.*` may declare
  `spur_std_*` externs, each pinned to its audited subsystem namespace and mandatory semantic
  effects (`io`, `log`, `net`, `alloc`) rather than a blanket `ffi` effect.
- **`Secret<Bytes>` isolation:** Only `stdlib::crypto` externs accept or return `Secret<T>`.
  The checker blocks secret values from flowing into `io`, `log`, `net`, `hw`, or `ffi`, and
  runtime handles zeroize secret buffers on drop.
- **Linear host handles:** Every OS, filesystem, socket, process, and keyring handle is wrapped in
  a `must record` backed by monotonic non-reused host handles so double-close or stale-handle access
  fails cleanly with `errInvalidHandle()`.

## `--stdlib` Discovery and Usage

Every `spur` subcommand except `fmt` and `bindgen` accepts `--stdlib` or `--stdlib=<dir>`:

1. Explicit path: `--stdlib=path/to/stdlib` loads all `.spur` files recursively in sorted order
   (without following symlinks).
2. Bare `--stdlib` resolves the first existing directory in order:
   1. `$SPUR_STDLIB_DIR` (if set, must exist)
   2. `./stdlib`
   3. `<exe_dir>/stdlib`
   4. `<exe_dir>/../share/spur/stdlib`
3. Files passed both on the command line and via `--stdlib` are deduplicated. Qualified
   references such as `stdlib::bytes::bytesEquals` resolve automatically without an explicit
   `use` when `--stdlib` is active; `pkg/resolve` (`pkg/resolve_roots.spur`) also supports transitive reachability pruning
   (`selectReachableStdlib`) for minimal module graphs.

```sh
# Type-check a program against the repository stdlib
spur check --stdlib=stdlib app.spur

# Run the entire standard library test and law suite
spur test --stdlib=stdlib

# Build a native program
spur build --stdlib=stdlib -o app app.spur

# Write LLVM IR instead of a program
spur build --stdlib=stdlib -o app.ll app.spur
```

### The Audited Rust FFI Library (`runtime/stdlib_ffi/`)

`spur build` and `spur test` link `libspur_stdlib_ffi.a` only if the program reaches a `spur_std_*` extern.
A program using pure core modules, `concurrent`, `net`, `os`, `time`, `log`, `proc`, and `ipc` links only the pure-Spur
core runtime (`runtime/spur/`). When needed, the compiler picks the first archive found in:

1. `$CARGO_TARGET_DIR/release/`
2. `stdlib_ffi/target/release/` in the runtime folder: `$SPUR_RUNTIME` if set, else `./runtime` or the
   one beside the compiler
3. `<exe_dir>/../lib/`, where a release ships it

In a source checkout, `bash runtime/stdlib_ffi/build_archive.sh` builds it using the pinned versions in
`Cargo.lock`. The linker dead-strips unreferenced symbols. Releases bundle third-party crate notices in
`licenses/`. On macOS, HTTPS programs also link the system `Security` and `CoreFoundation` frameworks for
trusted root certificates.
