#!/bin/sh
# Standalone web installer for https://spur-lang.org/install.sh
# Supports macOS (arm64) and Linux (x86_64, arm64).
#   curl -fsSL https://spur-lang.org/install.sh | sh
#   curl -fsSL https://spur-lang.org/install.sh | sh -s -- --version 0.1.0 --auto-install-clang
set -eu

spur_web_usage() {
    cat <<'USAGE'
usage: install.sh [--version VERSION | --tarball PATH] [--force] [--auto-install-clang | --skip-clang]
  --version V           install a specific release version instead of the latest
  --tarball PATH        install a local release archive (PATH.sha256 beside it)
  --force               overwrite existing spur / spur3 / spur-lsp commands in SPUR_BIN_DIR
  --auto-install-clang  install clang automatically if missing
  --skip-clang          do not prompt or install clang if missing
Environment: SPUR_HOME (~/.spur), SPUR_BIN_DIR (~/.local/bin), SPUR_RELEASE_BASE_URL, SPUR_AUTO_INSTALL_CLANG
USAGE
}

spur_web_log() { printf '%s\n' "spur: $*"; }
spur_web_fail() { printf '%s\n' "spur: $*" >&2; exit 1; }

spur_web_target() {
    case $(uname -s) in
        Linux) target_os=linux ;;
        Darwin) target_os=macos ;;
        *) spur_web_fail "unsupported OS: $(uname -s) (use https://spur-lang.org/install.ps1 on Windows)" ;;
    esac
    case $(uname -m) in
        x86_64 | amd64) target_arch=x86_64 ;;
        arm64 | aarch64) target_arch=arm64 ;;
        *) spur_web_fail "unsupported CPU architecture: $(uname -m)" ;;
    esac
    if [ "$target_os" = macos ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then
        target_arch=arm64
    fi
}

spur_web_fetch() {
    if command -v curl >/dev/null 2>&1; then
        case $1 in
            https://*) curl -fsSL --proto '=https' --retry 3 -o "$2" "$1" ;;
            *) curl -fsSL --retry 3 -o "$2" "$1" ;;
        esac
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$2" "$1"
    else
        spur_web_fail "curl or wget is required"
    fi
}

spur_web_verify() {
    [ -f "$archive" ] || spur_web_fail "missing archive: $archive"
    [ -f "$archive.sha256" ] || spur_web_fail "missing checksum: $archive.sha256"
    want=$(head -n 1 "$archive.sha256")
    want=${want%% *}
    if command -v sha256sum >/dev/null 2>&1; then
        got=$(sha256sum < "$archive")
    elif command -v shasum >/dev/null 2>&1; then
        got=$(shasum -a 256 < "$archive")
    else
        spur_web_fail "sha256sum or shasum is required"
    fi
    got=${got%% *}
    [ "$got" = "$want" ] || spur_web_fail "checksum mismatch ($got != $want)"
    spur_web_log "checksum verified"
}

spur_web_smoke() {
    printf 'function answer() returns Int\ndo\n  return 42\nend\n' > "$stage/smoke.spur"
    "$1" check "$stage/smoke.spur" >/dev/null 2>&1 || spur_web_fail "smoke check failed for $1"
}

spur_web_clang_cmd() {
    if [ "$target_os" = macos ]; then
        if command -v xcode-select >/dev/null 2>&1; then
            printf '%s' 'xcode-select --install'
        elif command -v brew >/dev/null 2>&1; then
            printf '%s' 'brew install llvm'
        fi
        return 0
    fi
    elevate=''
    if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
        elevate='sudo '
    fi
    if command -v apt-get >/dev/null 2>&1; then
        printf '%s' "${elevate}apt-get update && ${elevate}apt-get install -y clang lld"
    elif command -v dnf >/dev/null 2>&1; then
        printf '%s' "${elevate}dnf install -y clang lld"
    elif command -v pacman >/dev/null 2>&1; then
        printf '%s' "${elevate}pacman -S --noconfirm clang lld"
    elif command -v brew >/dev/null 2>&1; then
        printf '%s' 'brew install llvm'
    fi
}

spur_web_ensure_clang() {
    if command -v clang >/dev/null 2>&1; then
        return 0
    fi
    clang_cmd=$(spur_web_clang_cmd)
    if [ "$skip_clang" = 1 ]; then
        if [ -n "$clang_cmd" ]; then
            spur_web_log "note: clang not found (needed for native builds). Install with: $clang_cmd"
        else
            spur_web_log "note: clang not found (needed for native builds). Install LLVM/Clang from https://releases.llvm.org/"
        fi
        return 0
    fi
    if [ "$auto_clang" = 1 ]; then
        if [ -n "$clang_cmd" ]; then
            spur_web_log "clang not found; installing with: $clang_cmd"
            sh -c "$clang_cmd" || spur_web_log "warning: clang installation did not complete; run manually: $clang_cmd"
        else
            spur_web_log "warning: clang not found and no supported package manager detected; install LLVM/Clang from https://releases.llvm.org/"
        fi
        return 0
    fi
    if [ -t 0 ] && [ -n "$clang_cmd" ]; then
        printf 'spur: clang is needed for native builds/tests. Install now (%s)? [y/N] ' "$clang_cmd"
        read -r reply || reply=''
        case $reply in
            y | Y | yes | YES)
                sh -c "$clang_cmd" || spur_web_log "warning: clang installation did not complete; run manually: $clang_cmd"
                return 0 ;;
        esac
    fi
    spur_web_log "note: clang was not found (needed for \`spur build\` and \`spur test --native\`)."
    if [ -n "$clang_cmd" ]; then
        spur_web_log "install it with: $clang_cmd"
        spur_web_log "or re-run this installer with --auto-install-clang"
    else
        spur_web_log "install LLVM/Clang via your system package manager or https://releases.llvm.org/"
    fi
}

spur_web_install() {
    ver='' archive='' force=0 auto_clang=${SPUR_AUTO_INSTALL_CLANG:-0} skip_clang=0
    while [ $# -gt 0 ]; do
        case $1 in
            --version) [ $# -ge 2 ] || spur_web_fail "--version requires a value"; ver=$2; shift ;;
            --tarball) [ $# -ge 2 ] || spur_web_fail "--tarball requires a path"; archive=$2; shift ;;
            --force) force=1 ;;
            --auto-install-clang) auto_clang=1; skip_clang=0 ;;
            --skip-clang) skip_clang=1; auto_clang=0 ;;
            -h | --help) spur_web_usage; exit 0 ;;
            *) spur_web_usage >&2; exit 2 ;;
        esac
        shift
    done
    [ -z "$ver" ] || [ -z "$archive" ] || spur_web_fail "pass either --version or --tarball"

    dest_home=${SPUR_HOME:-${HOME:?set HOME}/.spur}
    dest_bin=${SPUR_BIN_DIR:-${HOME:?set HOME}/.local/bin}
    dest_home=${dest_home%/} dest_bin=${dest_bin%/}
    spur_web_target

    mkdir -p "$dest_home" "$dest_bin"
    stage=$(mktemp -d "$dest_home/.web-install.XXXXXX")
    trap 'rm -rf "${stage:?}"' EXIT

    if [ -z "$archive" ]; then
        mirror=${SPUR_RELEASE_BASE_URL:-https://github.com/Spur-lang/spur/releases}
        mirror=${mirror%/}
        if [ -z "$ver" ]; then
            spur_web_fetch "$mirror/latest/download/VERSION" "$stage/VERSION"
            ver=$(head -n 1 "$stage/VERSION")
        fi
        ver=${ver#v}
        case $ver in '' | *[!0-9A-Za-z.-]*) spur_web_fail "invalid version: $ver" ;; esac
        pkg="spur-$ver-$target_os-$target_arch.tar.gz"
        spur_web_log "downloading $pkg"
        spur_web_fetch "$mirror/download/v$ver/$pkg" "$stage/$pkg"
        spur_web_fetch "$mirror/download/v$ver/$pkg.sha256" "$stage/$pkg.sha256"
        archive="$stage/$pkg"
    fi

    spur_web_verify
    mkdir -p "$stage/unpacked"
    tar -xzf "$archive" -C "$stage/unpacked"
    set -- "$stage/unpacked"/spur-*
    [ $# -eq 1 ] && [ -x "$1/bin/spur" ] || spur_web_fail "invalid SPUR release archive"
    unpacked=$1
    spur_web_smoke "$unpacked/bin/spur"

    for entry in bin lib libexec share licenses LICENSE README.md VERSION; do
        if [ -e "$unpacked/$entry" ]; then
            rm -rf "${dest_home:?}/${entry:?}"
            mv "$unpacked/$entry" "$dest_home/$entry"
        fi
    done

    for cmd in spur spur3; do
        target_link="$dest_bin/$cmd"
        if [ -e "$target_link" ] && [ ! -h "$target_link" ] && [ "$force" != 1 ]; then
            spur_web_fail "$target_link exists (pass --force to replace)"
        fi
        rm -f "$target_link"
        ln -s "$dest_home/bin/spur" "$target_link"
    done
    if [ -x "$dest_home/bin/spur-lsp" ]; then
        target_link="$dest_bin/spur-lsp"
        if [ -e "$target_link" ] && [ ! -h "$target_link" ] && [ "$force" != 1 ]; then
            spur_web_fail "$target_link exists (pass --force to replace)"
        fi
        rm -f "$target_link"
        ln -s "$dest_home/bin/spur-lsp" "$target_link"
    fi

    spur_web_smoke "$dest_bin/spur"
    spur_web_log "installed SPUR $(cat "$dest_home/VERSION") into $dest_home"
    case :$PATH: in
        *:"$dest_bin":*) ;;
        *) spur_web_log "add to PATH: export PATH=\"$dest_bin:\$PATH\"" ;;
    esac
    spur_web_ensure_clang
}

spur_web_install "$@"
