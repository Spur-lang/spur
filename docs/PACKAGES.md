# Spur Packages (`package.spur`, `spur.lock`, and `spur pkg`)

Spur packages are **pure-data manifests** paired with a **cryptographically verified lockfile**, a **global read-only content-addressed cache**, **default-deny `unsafe` auditing**, **non-transitive architectural zones** (see [`docs/ZONES.md`](./ZONES.md)), and **reachability-gated native archive linking**.

All network, registry, and tarball logic lives in the standalone `spur-pkg` helper (`~/.spur/libexec/spur-pkg` or `$SPUR_PKG_BIN`), invoked via offline exec dispatch from `spur pkg <subcommand>`. The `spur` compiler itself never touches the network.

---

## 1. `package.spur` Manifest Syntax

`package.spur` is strictly pure data — executable keywords (`function`, `let`, `var`, `if`, `while`, `extern`, `unsafe`, etc.) are rejected at parse time. Both **Spur block syntax** and **declarative TOML syntax** are supported.

### Block Syntax (Recommended)

```spur
-- Line comments use `--` (or `#`)
package csv_app "0.2.0"
  namespace "app"
  entry app::main
  sources ["src", "lib"]

  -- Registry semver, local path, or Git source (with optional declared effects)
  use spur::csv "^0.1.0"
  use spur::sqlite "^0.1.0" effects [alloc, fs, ffi]
  use acme::codec path "../codec"
  use acme::net git "https://github.com/acme/net.git" "v1.2.0"

  -- Local development override (written automatically by `spur pkg fork` / `override`)
  override spur::csv path "./forks/spur.csv"

  -- Optional reachability-gated native archive (supports `{triple}` substitution)
  native_lib spur::sqlite "native/{triple}/libspur_sqlite_ffi.a" flags ["-ldl", "-lm"]

  -- Unsafe policy (default is `unsafe_default "forbid"`)
  allow_unsafe [spur::sqlite, "board.mmio"]
end
```

### Declarative TOML Syntax

```toml
[package]
name = "csv_app"
version = "0.2.0"
namespace = "app"
entry = "app::main"
sources = ["src", "lib"]
native_libs = [
  { namespace = "spur.sqlite", archive = "native/{triple}/libspur_sqlite_ffi.a", link_flags = ["-ldl", "-lm"] }
]

[dependencies]
"spur.csv" = "^0.1.0"
"spur.sqlite" = { version = "^0.1.0", effects = ["alloc", "fs", "ffi"] }

[overrides]
"spur.csv" = { path = "./forks/spur.csv" }

[unsafe]
default = "forbid"
allow = ["spur.sqlite"]
```

### Directive Summary

| Directive (Block) | TOML Equivalent | Purpose |
| --- | --- | --- |
| `package <name> "<ver>"` | `[package] name / version` | Package identifier and SemVer version |
| `namespace "<ns>"` | `namespace = "<ns>"` | Canonical package namespace (`::` normalized to `.`) |
| `entry <ns::fn>` | `entry = "<ns::fn>"` | Default executable entrypoint for `spur build` |
| `sources ["src"]` | `sources = ["src"]` | Source folders/files owned by this package |
| `use <ns> "<range>"` | `[dependencies]` | Registry SemVer dependency (`^`, `~`, exact) |
| `use <ns> path "<dir>"` | `{ path = "<dir>" }` | Local filesystem dependency |
| `use <ns> git "<url>" ["<rev>"]` | `{ git = "...", rev = "..." }` | Git dependency (supports `github:owner/repo@ref`, `gitlab:...`, `git+https://...`) |
| `override <ns> path "<dir>"` | `[overrides]` | Redirect a locked namespace to a local folder without editing dependency graphs |
| `native_lib <ns> "<archive>" [flags [...]]` | `native_libs = [...]` | Static native archive linked only when `<ns>` externs are reachable |
| `allow_unsafe [<ns>, ...]` | `[unsafe] allow = [...]` | Explicit opt-in allowlist for namespaces permitted to contain `unsafe` |
| `unsafe_default "forbid" \| "none"` | `[unsafe] default = "..."` | Package-wide default unsafe policy (`"forbid"` if omitted) |
| `zone` / `subzone` / `allow` / `strict_zones` | `[zones.*]` / `[[allow]]` / `strict_zones` | Non-transitive architectural boundaries — see [`docs/ZONES.md`](./ZONES.md) |

---

## 2. `spur pkg` Commands

```bash
spur pkg [--registry <URL>] <command>
```

| Command | Behavior |
| --- | --- |
| `spur pkg update [pkg]` | Runs deterministic **Minimal Version Selection (MVS)** (exactly 1 version per namespace — no diamond duplicates), fetches tarballs, verifies SHA-256, and writes `spur.lock`. |
| `spur pkg install` | **Strictly frozen install** from `spur.lock`. Never mutates `spur.lock`, rejects lock/manifest drift, verifies every SHA-256, and populates the read-only global cache. |
| `spur pkg fork <ns> [dir] [--force]` | Copies a locked cached package into a writable local directory (default `./forks/<ns>`) and automatically records `override <ns> path "<dir>"` in `package.spur`. |
| `spur pkg override <ns> <dir>` | Adds or updates `override <ns> path "<dir>"` in `package.spur` (pass `--remove` to delete an existing override). |
| `spur pkg outdated` | Compares each locked package in `spur.lock` against the registry index and reports latest compatible and breaking releases. |
| `spur pkg vendor` | Copies all locked packages into `./vendor/<name>` and records `vendor_path` in `spur.lock` for offline / air-gapped builds. |

Environment variables:

- `SPUR_PKG_BIN` — override path to the `spur-pkg` executable (default: sibling `../libexec/spur-pkg`, then `~/.spur/libexec/spur-pkg`).
- `SPUR_REGISTRY_URL` — default registry base URL (default: `https://pkg.spur-lang.org`; overridden by `--registry`).
- `SPUR_REGISTRY_TOKEN` — optional bearer token for private registries.

---

## 3. `spur.lock` Schema

`spur.lock` is deterministic TOML (`version = 1`) with packages sorted by `name@version` and `[unsafe_hashes]` sorted by normalized namespace:

```toml
version = 1

[[package]]
name = "csv"
namespace = "spur.csv"
version = "0.1.0"
source = "registry+https://pkg.spur-lang.org"
sha256 = "sha256:abcdef0123456789..."

[[package]]
name = "sqlite"
namespace = "spur.sqlite"
version = "0.1.0"
source = "registry+https://pkg.spur-lang.org"
sha256 = "sha256:0123456789abcdef..."
native_archive = "native/{triple}/libspur_sqlite_ffi.a"
dependencies = ["csv"]

[unsafe_hashes]
"spur.sqlite" = "sha256:9999..."
```

Source schemes: `registry+<url>`, `git+<url>`, `path+<dir>`. Air-gapped builds set `vendor_path = "vendor/<name>"`.

---

## 4. Global Read-Only Cache (`~/.cache/spur/pkg/<sha256>/`)

Spur **never** creates a per-repo `node_modules/` tree. Extracted packages live in a shared, read-only, content-addressed cache:

- **Default path:** `~/.cache/spur/pkg/<sha256>/`
- **Overrides (in precedence order):** `SPUR_PKG_CACHE`, `SPUR_CACHE_DIR` (`<dir>/pkg`), `XDG_CACHE_HOME` (`<dir>/spur/pkg`), `$HOME/.cache/spur/pkg`.
- **Integrity:** Tarball SHA-256 is verified *before* extraction; any path traversal (`..`, absolute paths, invalid digests) fails closed.

Need to patch a dependency locally? Run `spur pkg fork <namespace>` to copy it out of the read-only cache into `./forks/<namespace>` and wire the `override` automatically.

---

## 5. `UnsafeForbid` & `[unsafe_hashes]` Auditing

By default every workspace and dependency compiles under **`UnsafeForbid`**:

1. **Opt-in per namespace:** Any package using `unsafe` (such as FFI bindings) must be explicitly listed in `allow_unsafe [...]` (or `[unsafe].allow`).
2. **Cryptographic pinning:** Every allowed namespace containing `unsafe` must have its normalized source SHA-256 pinned in `spur.lock` under `[unsafe_hashes]`.
3. **Fail closed:** Missing `spur.lock`, missing `[unsafe_hashes]` pins, or any byte change inside an allowed unsafe namespace causes `spur check` and `spur build` to fail until re-audited:

```bash
spur check --audit                # inspect all unsafe items and verify [unsafe_hashes]
spur check --audit --write-lock   # compute and write [unsafe_hashes] into spur.lock
```

---

## 6. Reachability-Gated Native Library Linking

Packages backed by a compiled static archive (like `spur::sqlite` and `libspur_sqlite_ffi.a`) declare `native_lib` in `package.spur` and/or `native_archive` (plus optional `extra_link_flags`) in `spur.lock`:

```spur
native_lib spur::sqlite "native/{triple}/libspur_sqlite_ffi.a" flags ["-ldl", "-lm"]
```

- `{triple}` expands automatically to the active target triple (e.g., `arm64-apple-macosx14.0.0`, `x86_64-unknown-linux-gnu`).
- **Zero-bloat linking:** During `spur build` and `spur test --native`, Spur inspects the emitted MIR `extern` table and links a package's archive and extra link flags **only if** at least one reachable `extern` matches that package's namespace prefix.
- If a program imports `spur::csv` and never reaches `spur::sqlite::*` externs, `libspur_sqlite_ffi.a` and its link flags are omitted completely.
