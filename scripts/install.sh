#!/bin/sh
# Standalone installer for Spur (https://spur-lang.org/install.sh)
# Prebuilt releases support macOS (arm64) and Linux (x86_64, arm64).
#   curl -fsSL https://spur-lang.org/install.sh | sh
#   curl -fsSL https://spur-lang.org/install.sh | sh -s -- --version 0.1.0 --auto-install-clang
#   sh install.sh --tarball spur-0.1.0-linux-x86_64.tar.gz
set -eu

RELEASES_URL='https://github.com/Spur-lang/spur/releases'
SOURCE_BUILD_URL='https://github.com/Spur-lang/spur#building-from-source'

spur_usage() {
    cat <<'USAGE'
usage: install.sh [--version VERSION | --tarball PATH] [--force] [--auto-install-clang | --skip-clang]
  --version V           install a specific release version instead of the latest
  --tarball PATH        install a local release archive (PATH.sha256 beside it)
  --force               overwrite existing spur / spur3 / spur-lsp commands in SPUR_BIN_DIR
  --auto-install-clang  install clang automatically if missing
  --skip-clang          do not prompt or install clang if missing
Environment:
  SPUR_HOME              where Spur is installed (default: ~/.spur)
  SPUR_BIN_DIR           where commands are linked (default: ~/.local/bin)
  SPUR_RELEASE_BASE_URL  release base URL (default: https://github.com/Spur-lang/spur/releases)
  SPUR_AUTO_INSTALL_CLANG set to 1 to install clang automatically if missing
Homepage: https://spur-lang.org
USAGE
}

spur_log() { printf '%s\n' "spur: $*"; }
spur_err() { printf '%s\n' "spur: $*" >&2; }

spur_fail() {
    spur_err "$*"
    exit 1
}

spur_fail_recovery() {
    spur_err "$1"
    if [ $# -ge 2 ] && [ -n "$2" ]; then
        spur_err "$2"
    fi
    spur_err "check available releases: $RELEASES_URL"
    spur_err "or build from source:     $SOURCE_BUILD_URL"
    exit 1
}

spur_detect_target() {
    raw_os=$(uname -s)
    raw_arch=$(uname -m)
    case $raw_os in
        Linux) target_os=linux ;;
        Darwin) target_os=macos ;;
        *)
            spur_fail_recovery \
                "unsupported OS: $raw_os (use https://spur-lang.org/install.ps1 on Windows)" \
                "prebuilt Unix releases support macOS (arm64) and Linux (x86_64, arm64)." ;;
    esac
    case $raw_arch in
        x86_64 | amd64) target_arch=x86_64 ;;
        arm64 | aarch64) target_arch=arm64 ;;
        *)
            spur_fail_recovery \
                "unsupported CPU architecture: $raw_arch on $target_os" \
                "prebuilt Unix releases support macOS (arm64) and Linux (x86_64, arm64)." ;;
    esac
    # A shell under Rosetta reports x86_64 on an Apple Silicon Mac.
    if [ "$target_os" = macos ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then
        target_arch=arm64
    fi
    if [ -z "$archive" ]; then
        case "$target_os-$target_arch" in
            macos-arm64 | linux-x86_64 | linux-arm64) ;;
            *)
                spur_fail_recovery \
                    "no prebuilt Spur release is published for $target_os-$target_arch" \
                    "prebuilt Unix releases currently support macos-arm64, linux-x86_64, and linux-arm64." ;;
        esac
    fi
}

fetch_http_code=''
fetch_err=''

spur_fetch() {
    _url=$1
    _out=$2
    fetch_http_code=''
    fetch_err=''
    if command -v curl >/dev/null 2>&1; then
        _err_file="$stage/fetch.err"
        set +e
        case $_url in
            https://*)
                fetch_http_code=$(curl -sSL --proto '=https' --retry 2 --connect-timeout 15 -w '%{http_code}' -o "$_out" "$_url" 2>"$_err_file")
                _rc=$? ;;
            *)
                fetch_http_code=$(curl -sSL --retry 2 --connect-timeout 15 -w '%{http_code}' -o "$_out" "$_url" 2>"$_err_file")
                _rc=$? ;;
        esac
        set -e
        if [ -f "$_err_file" ]; then
            fetch_err=$(head -n 3 "$_err_file" | tr '\n' ' ')
            rm -f "$_err_file"
        fi
        case $_url in
            file://*)
                if [ "$_rc" -eq 0 ] && [ -f "$_out" ]; then
                    return 0
                fi
                rm -f "$_out"
                return 1 ;;
        esac
        if [ "$_rc" -eq 0 ] && [ "$fetch_http_code" -ge 200 ] 2>/dev/null && [ "$fetch_http_code" -lt 300 ] 2>/dev/null; then
            return 0
        fi
        rm -f "$_out"
        return 1
    elif command -v wget >/dev/null 2>&1; then
        _err_file="$stage/fetch.err"
        set +e
        wget -S -T 15 -O "$_out" "$_url" 2>"$_err_file"
        _rc=$?
        set -e
        if [ -f "$_err_file" ]; then
            fetch_http_code=$(awk '/HTTP\/[0-9.]+ [0-9][0-9][0-9]/{code=$2} END{print code}' "$_err_file")
            fetch_err=$(tail -n 3 "$_err_file" | tr '\n' ' ')
            rm -f "$_err_file"
        fi
        if [ "$_rc" -eq 0 ]; then
            return 0
        fi
        rm -f "$_out"
        return 1
    else
        spur_fail "curl or wget is required to download Spur"
    fi
}

spur_download() {
    mirror=${SPUR_RELEASE_BASE_URL:-${SPUR_RELEASE_BASE:-$RELEASES_URL}}
    mirror=${mirror%/}
    if [ -z "$ver" ]; then
        _ver_url="$mirror/latest/download/VERSION"
        if ! spur_fetch "$_ver_url" "$stage/VERSION"; then
            if [ "$fetch_http_code" = 404 ]; then
                spur_fail_recovery \
                    "no published Spur release was found at $_ver_url (HTTP 404)" \
                    "prebuilt release binaries may not be published yet."
            elif [ -n "$fetch_http_code" ] && [ "$fetch_http_code" != 000 ]; then
                spur_fail_recovery \
                    "failed to query latest release metadata at $_ver_url (HTTP $fetch_http_code)" \
                    "$fetch_err"
            else
                spur_fail_recovery \
                    "failed to download release metadata from $_ver_url" \
                    "$fetch_err"
            fi
        fi
        ver=$(head -n 1 "$stage/VERSION" | tr -d '\r')
    fi
    ver=${ver#v}
    case $ver in
        '' | *[!0-9A-Za-z.-]*) spur_fail "invalid version string: '$ver'" ;;
    esac
    pkg="spur-$ver-$target_os-$target_arch.tar.gz"
    _pkg_url="$mirror/download/v$ver/$pkg"
    _sha_url="$mirror/download/v$ver/$pkg.sha256"
    spur_log "downloading $pkg"
    if ! spur_fetch "$_pkg_url" "$stage/$pkg"; then
        if [ "$fetch_http_code" = 404 ]; then
            spur_fail_recovery \
                "no prebuilt archive '$pkg' was found for $target_os-$target_arch at $_pkg_url (HTTP 404)" \
                "release v$ver may not exist or may not include binaries for $target_os-$target_arch."
        elif [ -n "$fetch_http_code" ] && [ "$fetch_http_code" != 000 ]; then
            spur_fail_recovery \
                "failed to download $_pkg_url (HTTP $fetch_http_code)" \
                "$fetch_err"
        else
            spur_fail_recovery \
                "failed to download $_pkg_url" \
                "$fetch_err"
        fi
    fi
    if ! spur_fetch "$_sha_url" "$stage/$pkg.sha256"; then
        if [ "$fetch_http_code" = 404 ]; then
            spur_fail_recovery \
                "missing checksum file for '$pkg' at $_sha_url (HTTP 404)" \
                "the release assets for v$ver appear incomplete."
        elif [ -n "$fetch_http_code" ] && [ "$fetch_http_code" != 000 ]; then
            spur_fail_recovery \
                "failed to download $_sha_url (HTTP $fetch_http_code)" \
                "$fetch_err"
        else
            spur_fail_recovery \
                "failed to download $_sha_url" \
                "$fetch_err"
        fi
    fi
    archive="$stage/$pkg"
}

spur_verify() {
    [ -f "$archive" ] || spur_fail "missing archive: $archive"
    [ -f "$archive.sha256" ] || spur_fail "missing checksum: $archive.sha256"
    want=$(head -n 1 "$archive.sha256" | tr -d '\r')
    want=${want%% *}
    if command -v sha256sum >/dev/null 2>&1; then
        got=$(sha256sum < "$archive")
    elif command -v shasum >/dev/null 2>&1; then
        got=$(shasum -a 256 < "$archive")
    else
        spur_fail "sha256sum or shasum is required to verify the download"
    fi
    got=${got%% *}
    [ "$got" = "$want" ] || spur_fail "checksum mismatch ($got != $want)"
    spur_log "checksum verified"
}

spur_smoke() {
    printf 'function answer() returns Int\ndo\n  return 42\nend\n' > "$stage/smoke.spur"
    if ! "$1" check "$stage/smoke.spur" >"$stage/smoke.out" 2>&1; then
        cat "$stage/smoke.out" >&2
        return 1
    fi
}

spur_same_dir() {
    if [ "$1" = "$2" ]; then
        return 0
    fi
    [ -d "$1" ] && [ -d "$2" ] && [ "$(cd "$1" && pwd -P)" = "$(cd "$2" && pwd -P)" ]
}

spur_same_target() {
    _s_dir=$(dirname "$1")
    _d_dir=$(dirname "$2")
    _s_base=$(basename "$1")
    _d_base=$(basename "$2")
    [ "$_s_base" = "$_d_base" ] && spur_same_dir "$_s_dir" "$_d_dir"
}

spur_check_one_link() {
    _src=$1
    _dst=$2
    if spur_same_target "$_src" "$_dst"; then
        return 0
    fi
    if [ -d "$_dst" ] && [ ! -h "$_dst" ]; then
        spur_fail "$_dst is a directory (set SPUR_BIN_DIR to another location)"
    fi
    if [ -e "$_dst" ] || [ -h "$_dst" ]; then
        _is_ours=0
        if [ -h "$_dst" ]; then
            _cur=$(readlink "$_dst" 2>/dev/null || true)
            _s_base=$(basename "$_src")
            if [ "$_cur" = "$_src" ] || { spur_same_dir "$(dirname "$_src")" "$(dirname "$_dst")" && [ "$_cur" = "$_s_base" ]; }; then
                _is_ours=1
            fi
        fi
        if [ "$_is_ours" != 1 ] && [ "$force" != 1 ]; then
            spur_fail "$_dst exists and is not from this installation (pass --force or set SPUR_BIN_DIR)"
        fi
    fi
}

spur_link_one() {
    _src=$1
    _dst=$2
    if spur_same_target "$_src" "$_dst"; then
        return 0
    fi
    spur_check_one_link "$_src" "$_dst"
    rm -f "$_dst"
    if spur_same_dir "$(dirname "$_src")" "$(dirname "$_dst")"; then
        ln -s "$(basename "$_src")" "$_dst"
    else
        ln -s "$_src" "$_dst"
    fi
}

spur_parts='bin lib libexec share licenses LICENSE README.md VERSION'

spur_cleanup() {
    _status=$?
    trap - EXIT
    if [ "${replacing:-0}" = 1 ]; then
        for _entry in $spur_parts; do
            if [ -e "$stage/old/$_entry" ]; then
                rm -rf "${dest_home:?}/${_entry:?}"
                mv "$stage/old/$_entry" "$dest_home/$_entry"
            elif [ -n "${unpacked:-}" ] && [ ! -e "$unpacked/$_entry" ]; then
                rm -rf "${dest_home:?}/${_entry:?}"
            fi
        done
    fi
    if [ -n "${stage:-}" ] && [ -d "$stage" ]; then
        rm -rf "${stage:?}"
    fi
    exit "$_status"
}

spur_replace_home() {
    mkdir -p "$stage/old"
    replacing=1
    for _entry in $spur_parts; do
        if [ -e "$unpacked/$_entry" ]; then
            if [ -e "$dest_home/$_entry" ]; then
                mv "$dest_home/$_entry" "$stage/old/$_entry"
            fi
            mv "$unpacked/$_entry" "$dest_home/$_entry"
        fi
    done
    replacing=0
}

spur_clang_cmd() {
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

spur_ensure_clang() {
    if command -v clang >/dev/null 2>&1; then
        return 0
    fi
    clang_cmd=$(spur_clang_cmd)
    if [ "$skip_clang" = 1 ]; then
        if [ -n "$clang_cmd" ]; then
            spur_log "note: clang not found (skipped via --skip-clang; needed for native builds). Install with: $clang_cmd"
        else
            spur_log "note: clang not found (skipped via --skip-clang; needed for native builds). Install LLVM/Clang from https://releases.llvm.org/"
        fi
        return 0
    fi
    if [ "$auto_clang" = 1 ]; then
        if [ -n "$clang_cmd" ]; then
            spur_log "clang not found; installing with: $clang_cmd"
            sh -c "$clang_cmd" || spur_log "warning: clang installation did not complete; run manually: $clang_cmd"
        else
            spur_log "warning: clang not found and no supported package manager detected; install LLVM/Clang from https://releases.llvm.org/"
        fi
        return 0
    fi
    if [ -t 0 ]; then
        if [ -n "$clang_cmd" ]; then
            printf 'spur: clang is needed for native builds/tests. Install now (%s)? [y/N] ' "$clang_cmd"
            read -r reply || reply=''
            case $reply in
                y | Y | yes | YES)
                    sh -c "$clang_cmd" || spur_log "warning: clang installation did not complete; run manually: $clang_cmd"
                    return 0 ;;
            esac
        fi
        spur_log "note: clang was not found (needed for \`spur build\` and \`spur test --native\`)."
        if [ -n "$clang_cmd" ]; then
            spur_log "install it with: $clang_cmd"
            spur_log "or re-run this installer with --auto-install-clang"
        else
            spur_log "install LLVM/Clang via your system package manager or https://releases.llvm.org/"
        fi
        return 0
    fi
    # Non-interactive stdin (for example: curl -fsSL ... | sh).
    spur_log "note: clang was not found (needed for \`spur build\` and \`spur test --native\`); skipping interactive install because stdin is not a terminal."
    if [ -n "$clang_cmd" ]; then
        spur_log "install clang manually with: $clang_cmd"
        spur_log "or re-run with: curl -fsSL https://spur-lang.org/install.sh | sh -s -- --auto-install-clang"
    else
        spur_log "install LLVM/Clang via your system package manager or https://releases.llvm.org/"
    fi
}

spur_install() {
    ver='' archive='' force=0 auto_clang=${SPUR_AUTO_INSTALL_CLANG:-0} skip_clang=0
    while [ $# -gt 0 ]; do
        case $1 in
            --version) [ $# -ge 2 ] && [ -n "$2" ] || spur_fail "--version requires a value"; ver=$2; shift ;;
            --tarball) [ $# -ge 2 ] && [ -n "$2" ] || spur_fail "--tarball requires a path"; archive=$2; shift ;;
            --force) force=1 ;;
            --auto-install-clang) auto_clang=1; skip_clang=0 ;;
            --skip-clang) skip_clang=1; auto_clang=0 ;;
            -h | --help) spur_usage; exit 0 ;;
            *) spur_usage >&2; exit 2 ;;
        esac
        shift
    done
    [ -z "$ver" ] || [ -z "$archive" ] || spur_fail "pass either --version or --tarball, not both"

    dest_home=${SPUR_HOME:-${HOME:?set HOME or SPUR_HOME}/.spur}
    dest_bin=${SPUR_BIN_DIR:-${HOME:?set HOME or SPUR_BIN_DIR}/.local/bin}
    case $dest_home in /*) ;; *) dest_home=$PWD/$dest_home ;; esac
    case $dest_bin in /*) ;; *) dest_bin=$PWD/$dest_bin ;; esac
    dest_home=${dest_home%/} dest_bin=${dest_bin%/}
    if [ -z "$dest_home" ]; then
        spur_fail "SPUR_HOME cannot be '/'"
    fi
    if [ -d "$dest_home" ] && [ -n "$(ls -A "$dest_home")" ] && [ ! -f "$dest_home/bin/spur" ] && [ ! -f "$dest_home/libexec/spur" ] && [ "$force" != 1 ]; then
        spur_fail "SPUR_HOME=$dest_home holds other files (choose an empty folder or pass --force)"
    fi

    spur_detect_target
    spur_check_one_link "$dest_home/bin/spur" "$dest_bin/spur"
    spur_check_one_link "$dest_home/bin/spur" "$dest_bin/spur3"

    mkdir -p "$dest_home" "$dest_bin"
    stage=$(mktemp -d "$dest_home/.install.XXXXXX")
    replacing=0
    unpacked=''
    trap spur_cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' HUP TERM

    if [ -z "$archive" ]; then
        spur_download
    fi

    spur_verify
    mkdir -p "$stage/unpacked"
    tar -xzf "$archive" -C "$stage/unpacked"
    set -- "$stage/unpacked"/spur-*
    [ $# -eq 1 ] && [ -x "$1/bin/spur" ] || spur_fail "invalid Spur release archive: $archive"
    unpacked=$1
    spur_smoke "$unpacked/bin/spur" ||
        spur_fail "this release does not run here ($target_os-$target_arch; on Linux, glibc 2.34 or later is required)"

    spur_replace_home

    spur_link_one "$dest_home/bin/spur" "$dest_bin/spur"
    spur_link_one "$dest_home/bin/spur" "$dest_bin/spur3"
    if [ -x "$dest_home/bin/spur-lsp" ]; then
        spur_link_one "$dest_home/bin/spur-lsp" "$dest_bin/spur-lsp"
    fi

    spur_smoke "$dest_bin/spur" || spur_fail "smoke check failed for $dest_bin/spur"

    installed_ver=$ver
    if [ -f "$dest_home/VERSION" ]; then
        installed_ver=$(head -n 1 "$dest_home/VERSION" | tr -d '\r')
    fi
    spur_log "installed Spur ${installed_ver:-unknown} into $dest_home"

    case :$PATH: in
        *:"$dest_bin":*)
            found=$(command -v spur 2>/dev/null || true)
            if [ -n "$found" ] && ! spur_same_target "$found" "$dest_bin/spur"; then
                spur_log "note: \`spur\` currently resolves to $found, which appears earlier in PATH than $dest_bin"
            fi ;;
        *)
            spur_log "$dest_bin is not in your PATH. Add this line to ~/.profile, ~/.bashrc, or ~/.zshrc:"
            # shellcheck disable=SC2016
            printf '\n    export PATH="%s:$PATH"\n\n' "$dest_bin" ;;
    esac

    spur_ensure_clang
    spur_log "try: spur --help"
}

# Last, so that a truncated download executes nothing.
spur_install "$@"
