# Installing SPUR

```bash
curl -fsSL https://spur-lang.org/install.sh | sh
# Or install directly from GitHub Releases:
curl -fsSL https://github.com/Spur-lang/spur/releases/latest/download/install.sh | sh
```

This installs the latest release in `~/.spur` and links `spur` and `spur3`, two names for the same compiler, in `~/.local/bin`. The installer checks the SHA-256 of what it downloads and tells you if `~/.local/bin` is not on your `PATH`. Run it again to upgrade.

See also: [`README.md`](../README.md), [`docs/PACKAGES.md`](./PACKAGES.md), and [`docs/STDLIB.md`](./STDLIB.md).

## Requirements

| Platform | To run SPUR | For `spur build`, `spur test`, and `spur bindgen` |
|---|---|---|
| Linux x86_64 | glibc 2.34 or later | `clang` and `lld` (`apt install clang lld`) |
| macOS 14+ (Apple Silicon) | nothing | Xcode command line tools (`xcode-select --install`) |

`check`, `fmt`, `run`, `prove` and `test --vm` work without Clang; `build`, native `test`, and `bindgen` (which reads Clang's JSON AST) require Clang. There are no releases for other platforms yet, so [build from source](../README.md#quickstart) there.

## Options

```bash
curl -fsSL https://spur-lang.org/install.sh | sh -s -- --version 0.1.0
# Or from GitHub Releases:
curl -fsSL https://github.com/Spur-lang/spur/releases/download/v0.1.0/install.sh | sh -s -- --version 0.1.0
```

| Setting | Default | Meaning |
|---|---|---|
| `--version V` | latest | Release to install |
| `--tarball PATH` | | Install a local tarball. `PATH.sha256` must lie beside it |
| `--force` | | Replace a `spur` or `spur3` command that came from elsewhere |
| `SPUR_HOME` | `~/.spur` | Where SPUR goes. It must be a new or empty folder, or an earlier installation |
| `SPUR_BIN_DIR` | `~/.local/bin` | Where the commands are linked |
| `SPUR_RELEASE_BASE_URL` | `https://github.com/Spur-lang/spur/releases` | A mirror with the same layout |

Set variables for `sh`, not for `curl`: `curl ... | SPUR_HOME=~/tools/spur sh`.

## From a tarball

Download the tarball for your platform and its `.sha256` from [GitHub Releases](https://github.com/Spur-lang/spur/releases), along with `install.sh`:

```bash
version=0.1.0 platform=linux-x86_64     # or macos-arm64
base=https://github.com/Spur-lang/spur/releases/download/v$version
curl -fLO "$base/spur-$version-$platform.tar.gz" -fLO "$base/spur-$version-$platform.tar.gz.sha256" -fLO "$base/install.sh"
sh install.sh --tarball "spur-$version-$platform.tar.gz"
```

You can also unpack the tarball anywhere and use `bin/spur` in it. Keep the folder together, because the compiler finds its library and runtime relative to `bin/`.

## Check the installation

```bash
command -v spur
cat ~/.spur/VERSION
spur --version                   # spur 0.1.0
spur --help
```

## First program

Save this as `hello.spur`:

```spur
function double(value: Int) returns Int
  requires value >= 0 and value <= 1000
  ensures result == value * 2
do
  return value + value
end

test "double" effects none
do
  assertEq(double(21), 42)
end

function main() returns Int effects [io]
do
  printText("hello from SPUR")
  return 0
end
```

```bash
spur check hello.spur             # OK
spur run hello.spur double 21     # double([21]) = 42
spur test hello.spur              # PASS double
spur prove hello.spur             # proves the contract and the absence of overflow
```

`spur run` uses a VM that cannot print, so it traps on `main`. To run `main`, build a native program. One command compiles and links it:

```bash
spur build -o hello hello.spur
./hello                         # hello from SPUR
```

Pass every source file of the program: `spur build -o app FILE...`. `spur build` starts at `main` unless `--entry` names another function, and it needs Clang and, on Linux, `lld`. Add `--release` for a faster program that takes longer to build, because the linker also optimizes across functions and the runtime. Pass `--no-runtime` to build a freestanding target without linking the SPUR runtime. An output that ends in `.ll` gets the LLVM IR instead of a program:

```bash
spur build -o hello.ll hello.spur
```

`spur prove` exits with 0 only when it proves everything. [`examples/hello_spur.spur`](../examples/hello_spur.spur) is a longer program in which it finds a real overflow.

Add `--stdlib` to use the [standard library](./STDLIB.md). The release has all of its sources and, in `lib/libspur_stdlib_ffi.a`, the audited Rust library holding only crypto, minimal `rustls` PQ TLS (`http`), and the remaining 26 durable `File`/`Dir`/`StagedWrite` power-loss-sync primitives (`fs`); `concurrent`, `net`, `os`, `time`, `log`, `proc`, `ipc`, plain HTTP/1.1, and core `fs` (read/stat/mkdir/remove/flock/walk) run on the pure-Spur core runtime (`runtime/spur/`), and SQLite/domain libraries live in [`Spur-lang/spur-packages`](https://github.com/Spur-lang/spur-packages)). You need neither Rust nor a source checkout:

```bash
spur build --stdlib -o app app.spur
```

Only programs that call a hosted module link that library, and only the parts of it that they reach: about 0.4 MB for files, and 2 to 3 MB for HTTP with TLS. If you pass on such a program, pass on the notices in `licenses/` of the release too. `spur run` cannot call hosted modules, as its VM has no access to the system.

## Uninstall

```bash
rm -rf ~/.spur ~/.local/bin/spur ~/.local/bin/spur3
```

`spur` keeps caches in `~/.cache/spur`, which you can delete too.
