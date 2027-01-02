#!/usr/bin/env bash
# End-to-end cross-compilation bundle builder for SPUR targets.
# Emits target-specific LLVM IR and pure-SPUR runtime objects into a reproducible release bundle.
set -euo pipefail
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=0

die() { echo "cross-bundle: $*" >&2; exit 1; }
usage() {
    cat <<'USAGE'
usage: bash packaging/cross/bundle.sh --target TRIPLE [--bin PATH] [--version VER] [--out DIR] [--skip-objects] [--dry-run]
Supported: x86_64-unknown-linux-gnu, aarch64-unknown-linux-gnu, arm64-apple-darwin, x86_64-pc-windows-msvc, wasm32-unknown-unknown
USAGE
}

# Target-specific pure-SPUR runtime module lists matching shell/native_runtime.spur::runtimeGroupModules.
runtime_group_modules() {
    local mode=$1 group=$2
    case "$group" in
        abi) echo "slab_abi glue_abi fiber_abi containers_abi fiber_ctx_abi channel_abi scope_abi reactor_abi values_abi slots_abi" ;;
        runtime_core) echo "runtime_core_arena runtime_core_assert runtime_core_bridges runtime_core_counts runtime_core_format runtime_core_handles runtime_core_io runtime_core_lifecycle runtime_core_own runtime_core_reclaim runtime_core_release runtime_core_share runtime_core_slab runtime_core_state runtime_core_storage runtime_core_strings" ;;
        runtime_collections) echo "runtime_collections_helpers runtime_collections_list runtime_collections_list_slots runtime_collections_map runtime_collections_map_index runtime_collections_ordered runtime_collections_str" ;;
        runtime_values) echo "runtime_values_dec runtime_values_queue" ;;
        runtime_os)
            local base="epoch_wake host_interface runtime_os_blocking runtime_os_chan runtime_os_cli_fs runtime_os_handles runtime_os_net runtime_os_net_names runtime_os_net_wait runtime_os_platform runtime_os_process runtime_os_process_io runtime_os_process_wait runtime_os_reactor runtime_os_sanitizer runtime_os_sched runtime_os_scope runtime_os_select runtime_os_sockets runtime_os_stack runtime_os_start runtime_os_timer runtime_os_trim runtime_os_worker"
            if [[ $mode == "darwin" ]]; then echo "$base runtime_os_poller_kqueue"; else echo "$base runtime_os_poller_epoll"; fi
            ;;
        windows) echo "fiber_ctx runtime_os_windows runtime_os_windows_iocp epoch_wake host_interface" ;;
        freestanding) echo "bump_allocator stack_buffer byte_slice" ;;
        *) die "unknown runtime group: $group" ;;
    esac
}

group_paths() {
    local mode=$1 group=$2 module
    for module in $(runtime_group_modules "$mode" "$group"); do
        printf 'runtime/spur/%s.spur\n' "$module"
    done
}

target="" bin="" version="0.1.0-dev" out_dir="dist/cross" skip_objects=0 dry_run=0
while (($#)); do
    case $1 in
        --target) (($# >= 2)) && [[ -n $2 ]] || die "--target requires a value"; shift; target=$1 ;;
        --bin) (($# >= 2)) && [[ -n $2 ]] || die "--bin requires a value"; shift; bin=$1 ;;
        --version) (($# >= 2)) && [[ -n $2 ]] || die "--version requires a value"; shift; version=$1 ;;
        --out) (($# >= 2)) && [[ -n $2 ]] || die "--out requires a value"; shift; out_dir=$1 ;;
        --skip-objects) skip_objects=1 ;;
        --dry-run) dry_run=1 ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
    shift
done
[[ -n $target ]] || { usage >&2; exit 2; }

platform_label="" obj_ext="o" archive_ext="tar.gz" clang_triple="$target" runtime_mode="posix"
case "$target" in
    x86_64-unknown-linux-gnu) platform_label="linux-x86_64"; runtime_mode="linux" ;;
    aarch64-unknown-linux-gnu) platform_label="linux-arm64"; runtime_mode="linux" ;;
    arm64-apple-darwin) platform_label="macos-arm64"; clang_triple="arm64-apple-macosx14.0.0"; runtime_mode="darwin" ;;
    x86_64-pc-windows-msvc) platform_label="windows-x86_64"; obj_ext="obj"; archive_ext="zip"; runtime_mode="windows" ;;
    wasm32-unknown-unknown) platform_label="wasm32"; runtime_mode="freestanding" ;;
    *) die "unsupported target triple: $target" ;;
esac
bundle_name="spur-${version}-${platform_label}-cross"

if [[ $dry_run -eq 1 ]]; then
    echo "target=${target}"
    echo "clang_triple=${clang_triple}"
    echo "platform=${platform_label}"
    echo "runtime_mode=${runtime_mode}"
    echo "object_ext=.${obj_ext}"
    echo "artifact=${out_dir}/${bundle_name}.${archive_ext}"
    if [[ $runtime_mode == "linux" || $runtime_mode == "darwin" ]]; then
        echo "runtime_core_modules=$(runtime_group_modules "$runtime_mode" runtime_core)"
        echo "runtime_collections_modules=$(runtime_group_modules "$runtime_mode" runtime_collections)"
        echo "runtime_values_modules=$(runtime_group_modules "$runtime_mode" runtime_values)"
        echo "runtime_os_modules=$(runtime_group_modules "$runtime_mode" runtime_os)"
    else
        echo "runtime_modules=$(runtime_group_modules "$runtime_mode" "$runtime_mode")"
    fi
    exit 0
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$repo_root"
if [[ -z $bin ]]; then
    if [[ -x build/spur3 ]]; then bin="$repo_root/build/spur3"; else bin=$(command -v spur3 || true); fi
fi
[[ -n $bin && -x $bin ]] || die "spur3 compiler binary not found (pass --bin PATH)"

mkdir -p "$out_dir"
work=$(mktemp -d "${TMPDIR:-/tmp}/spur-cross.XXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/$bundle_name"
mkdir -p "$stage/ir" "$stage/obj" "$stage/runtime/spur"

emit_unit() {
    local unit_name=$1; shift
    local ll_path="$stage/ir/${unit_name}.ll"
    "$bin" emit llvm --elide-proved --triple "$clang_triple" "$@" -o "$ll_path"
    if [[ $skip_objects -eq 0 ]] && command -v clang >/dev/null 2>&1; then
        clang --target="$clang_triple" -O2 -x ir -c "$ll_path" -o "$stage/obj/${unit_name}.${obj_ext}"
    fi
}

case "$runtime_mode" in
    windows)
        emit_unit "spur_runtime_fiber_ctx_win64" runtime/spur/fiber_ctx.spur
        emit_unit "spur_runtime_windows" runtime/spur/runtime_os_windows.spur runtime/spur/runtime_os_windows_iocp.spur runtime/spur/epoch_wake.spur runtime/spur/host_interface.spur
        cp runtime/spur/fiber_ctx.spur runtime/spur/runtime_os_windows.spur runtime/spur/runtime_os_windows_iocp.spur runtime/spur/epoch_wake.spur runtime/spur/host_interface.spur "$stage/runtime/spur/"
        ;;
    freestanding)
        emit_unit "spur_runtime_freestanding" runtime/spur/bump_allocator.spur runtime/spur/stack_buffer.spur runtime/spur/byte_slice.spur
        cp runtime/spur/bump_allocator.spur runtime/spur/stack_buffer.spur runtime/spur/byte_slice.spur "$stage/runtime/spur/"
        ;;
    linux|darwin)
        for abi in $(runtime_group_modules "$runtime_mode" abi); do
            emit_unit "spur_runtime_${abi%_abi}_spur" "runtime/spur/${abi}.spur"
            cp "runtime/spur/${abi}.spur" "$stage/runtime/spur/"
        done
        for group in runtime_core runtime_collections runtime_values runtime_os; do
            group_files=()
            while IFS= read -r path; do group_files+=("$path"); done < <(group_paths "$runtime_mode" "$group")
            emit_unit "spur_runtime_group_${group#rt_}" "${group_files[@]}"
            cp "${group_files[@]}" "$stage/runtime/spur/"
        done
        ;;
esac

printf '%s\n' "$version" > "$stage/VERSION"
printf '%s\n' "$target" > "$stage/TARGET"
cat > "$stage/README.txt" <<README
SPUR Cross-Compilation Runtime Bundle
Version: ${version} | Target: ${target} | Triple: ${clang_triple} | Mode: ${runtime_mode}
README

artifact="$out_dir/${bundle_name}.${archive_ext}"
if [[ $archive_ext == "zip" ]] && command -v zip >/dev/null 2>&1; then
    (cd "$work" && zip -q -r "$repo_root/$artifact" "$bundle_name")
else
    artifact="$out_dir/${bundle_name}.tar.gz"
    tar -C "$work" -czf "$artifact" "$bundle_name"
fi
if command -v sha256sum >/dev/null 2>&1; then
    (cd "$(dirname "$artifact")" && sha256sum "$(basename "$artifact")" > "$(basename "$artifact").sha256")
else
    (cd "$(dirname "$artifact")" && shasum -a 256 "$(basename "$artifact")" > "$(basename "$artifact").sha256")
fi
echo "wrote $artifact"
