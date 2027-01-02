#!/usr/bin/env bash
# A spur3 compiles this tree to build/spur3, and that to an identical build/spur4.
# The compilers emit LLVM; clang only assembles and links. Zero C runtime files.
set -euo pipefail
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=0
cd "$(dirname "$0")/../.."

die() { echo "bootstrap: $*" >&2; exit 1; }
usage() {
    cat <<'USAGE'
usage: bash tests/bootstrap/bootstrap.sh [--seed SEED] [--obj-cache DIR] [--opt-level -O1|-O2] [--no-lto] [--fast-stage1] [--stage1-only|--fixed-point] [--skip-rungs] [--dry-run]
  --seed SEED       the spur3 seed to start from (default: $SPUR3_SEED, then spur3 on
                    PATH, then ~/.local/bin/spur3; --from-spur2 is kept as a legacy alias)
  --opt-level FLAG  Clang optimization level for spur3/spur4: -O1 or -O2 (default: $SPUR_BOOTSTRAP_OPT or -O2)
  --no-lto          disable LTO for spur3/spur4 (or set SPUR_BOOTSTRAP_LTO=0)
  --stage1-only     build converged build/spur3 (promoting spur4 if codegen changed) and smoke-test
  --fixed-point     build build/spur4 from existing build/spur3 and fail closed unless spur3 == spur4
  --skip-rungs      stop at the fixed point, without the probe and the oracle
  --dry-run         list the sources and stop
USAGE
}
seed=${SPUR3_SEED:-}
obj_cache=${SPUR_OBJ_CACHE_DIR:-}
opt_level=${SPUR_BOOTSTRAP_OPT:--O2}
no_lto=false
[[ ${SPUR_BOOTSTRAP_LTO:-1} == 0 ]] && no_lto=true
skip_rungs=false; fast_stage1=false; stage1_only=false; fixed_point=false; dry=false
while (($#)); do
    case $1 in
        --dry-run) dry=true ;;
        --fast-stage1) fast_stage1=true ;;
        --stage1-only) stage1_only=true ;;
        --fixed-point) fixed_point=true ;;
        --no-lto) no_lto=true ;;
        --opt-level)
            (($# >= 2)) && [[ -n $2 ]] || { usage >&2; exit 2; }
            opt_level=$2
            shift ;;
        --obj-cache|--seed|--from-spur2)
            (($# >= 2)) && [[ -n $2 ]] || { usage >&2; exit 2; }
            [[ $1 == --obj-cache ]] && obj_cache=$2 || seed=$2
            shift ;;
        --skip-rungs) skip_rungs=true ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done
case $opt_level in
    -O1|-O2) ;;
    *) die "unsupported --opt-level: $opt_level (expected -O1 or -O2)" ;;
esac
if $stage1_only && $fixed_point; then die "--stage1-only and --fixed-point are mutually exclusive"; fi
# Keep compiler tests in the source set, just like
# tests/oracle/run_oracle.sh; exclude standalone fixtures,
# runtime/spur/ (self-hosted runtime library, not part of the compiler),
# and stdlib test suites (*_tests.spur).
list_sources() {
    local folder listing
    {
        for folder in kernels types util diag frontend/flat{,_check} frontend/fmt pkg ir prove backends bindgen lsp docgen repl runtime shell; do
            [[ -d $folder ]] || die "missing $folder/"
            listing=$(find "$folder" -path 'runtime/spur' -prune -o -type f -name '*.spur' -print)
            [[ -n $listing ]] || die "no SPUR sources under $folder/"
            printf '%s\n' "$listing"
        done
        for folder in stdlib/args stdlib/path; do
            [[ -d $folder ]] || die "missing $folder/"
            listing=$(find "$folder" -type f -name '*.spur' ! -name '*_tests.spur' -print)
            [[ -n $listing ]] || die "no SPUR sources under $folder/"
            printf '%s\n' "$listing"
        done
    } | sort
}
if $dry; then
    list_sources
    exit 0
fi

if $fixed_point; then
    [[ -x build/spur3 ]] || die "--fixed-point requires build/spur3"
    if [[ -n $seed && ! $seed -ef build/spur3 ]]; then
        die "--fixed-point always compiles spur4 with build/spur3 (got seed: $seed)"
    fi
    seed=build/spur3
fi
seed=${seed:-$(command -v spur3 || true)}
if [[ -z $seed && -x ${HOME:-}/.local/bin/spur3 ]]; then
    seed="$HOME/.local/bin/spur3"
fi
[[ -n $seed ]] || die "needs a spur3 to start from: install one (docs/INSTALL.md), or pass --seed or set SPUR3_SEED"
[[ -f $seed && -x $seed ]] || die "expected an executable spur3: $seed"
seed=$(cd "$(dirname "$seed")" && pwd)/$(basename "$seed")
command -v clang >/dev/null || die "clang is required"
# Ask for the triple Clang writes into IR. On macOS -dumpmachine says darwin
# but modules target macosx, and -Werror rejects the mismatch.
host_triple=$(clang -x c -S -emit-llvm -o - - </dev/null | awk -F'"' '/^target triple =/ { print $2 }')
host_triple=${host_triple:-$(clang -dumpmachine)}
abi_modules=(slab glue fiber containers fiber_ctx channel scope reactor values slots)
rt_groups=(core collections values os)
bridge=tests/bootstrap/spur1_main.c
auditor=

# Do not purge unrelated build products or reuse stale stages on a failed run.
[[ ! -L build ]] || die "refusing symlinked build directory"
mkdir -p build
work=$(mktemp -d build/bootstrap.XXXXXX)
trap 'rm -rf "$work"' EXIT
printf 'function spurBootstrapMarker() returns Int\ndo\n  return 0\nend\n' > "$work/marker.spur"
# A released spur3 is a launcher that finds the compiler beside itself, so run
# the seed where it is, unless this build replaces it.
if [[ $seed -ef build/spur3 || $seed -ef build/spur4 ]]; then
    cp "$seed" "$work/seed"
    seed="$work/seed"
fi

list_rt_os_sources() {
    local f
    {
        printf '%s\n' "runtime/spur/epoch_wake.spur"
  printf '%s\n' "runtime/spur/host_interface.spur"
        for f in runtime/spur/runtime_os_*.spur; do
        [[ $f == *_tests.spur ]] && continue
        if [[ $host_triple == *windows* || $host_triple == *mingw* || $host_triple == *msvc* ]]; then
            [[ $f == *poller_epoll.spur || $f == *poller_kqueue.spur ]] && continue
        elif [[ $host_triple == *apple* || $host_triple == *darwin* ]]; then
            [[ $f == *poller_epoll.spur || $f == *runtime_os_windows*.spur ]] && continue
        else
            [[ $f == *poller_kqueue.spur || $f == *runtime_os_windows*.spur ]] && continue
        fi
            printf '%s\n' "$f"
        done
    } | sort
}

# Compatibility patch only when bootstrapping from an older seed that predates
# native `@spur_runtime_cell_mask` and weak `spur_literals` section bounds.
patch_seed_rt_core() {
    local ll=$1 darwin=0
    [[ $host_triple == *apple* || $host_triple == *darwin* ]] && darwin=1
    grep -q '@spur_glob_runtime_3a_3aspur_3a_3aruntime_5fcore_5fstate_3a_3aspur_5fruntime_5fcell_5fmask' "$ll" || return 0
    awk -v darwin="$darwin" '
        function rep(s, old, val,   out, idx, n) { out = ""; n = length(old); while ((idx = index(s, old)) > 0) { out = out substr(s, 1, idx - 1) val; s = substr(s, idx + n) }; return out s }
        {
            $0 = rep($0, "@spur_glob_runtime_3a_3aspur_3a_3aruntime_5fcore_5fstate_3a_3aspur_5fruntime_5fcell_5fmask", "@spur_runtime_cell_mask")
            if (darwin == 1) {
                $0 = rep($0, "declare i64 @__start_spur_literals()", "declare extern_weak i64 @\"\\01section$start$__DATA_CONST$__spur_literals\"()")
                $0 = rep($0, "declare i64 @__stop_spur_literals()", "declare extern_weak i64 @\"\\01section$end$__DATA_CONST$__spur_literals\"()")
                $0 = rep($0, "@__start_spur_literals", "@\"\\01section$start$__DATA_CONST$__spur_literals\"")
                $0 = rep($0, "@__stop_spur_literals", "@\"\\01section$end$__DATA_CONST$__spur_literals\"")
            } else {
                $0 = rep($0, "declare i64 @__start_spur_literals()", "declare extern_weak i64 @__start_spur_literals()")
                $0 = rep($0, "declare i64 @__stop_spur_literals()", "declare extern_weak i64 @__stop_spur_literals()")
            }
            print
        }' "$ll" > "$ll.tmp" && mv -f "$ll.tmp" "$ll"
}
build_auditor() {
    "$1" build --entry tests::bootstrap::verify_determinism::main kernels/utf8.spur util/text.spur util/text_helpers.spur util/intern.spur util/text_index.spur util/sha256.spur tests/bootstrap/host_support.spur tests/bootstrap/host_process.spur tests/bootstrap/determinism_hygiene.spur tests/bootstrap/verify_determinism.spur -o "$2" >/dev/null
}
emit_pure_spur_runtime() {
    local compiler=$1 outdir=$2 abi os_listing slab_switches=() os_files=() pids=() pid f
    read -ra slab_switches <<< "$(read_slab_switches "$compiler")"
    for abi in "${abi_modules[@]}"; do
        "$compiler" emit llvm "${slab_switches[@]+"${slab_switches[@]}"}" --triple "$host_triple" \
            "runtime/spur/${abi}_abi.spur" -o "$outdir/spur_runtime_${abi}_spur.ll" &
        pids+=("$!")
    done
    "$compiler" emit llvm "${slab_switches[@]+"${slab_switches[@]}"}" --triple "$host_triple" \
        runtime/spur/runtime_core_*.spur -o "$outdir/spur_runtime_group_core.ll" & pids+=("$!")
    "$compiler" emit llvm "${slab_switches[@]+"${slab_switches[@]}"}" --triple "$host_triple" \
        runtime/spur/runtime_collections_*.spur -o "$outdir/spur_runtime_group_collections.ll" & pids+=("$!")
    "$compiler" emit llvm "${slab_switches[@]+"${slab_switches[@]}"}" --triple "$host_triple" \
        runtime/spur/runtime_values_dec.spur runtime/spur/runtime_values_queue.spur -o "$outdir/spur_runtime_group_values.ll" & pids+=("$!")
    os_listing=$(list_rt_os_sources)
    while IFS= read -r f; do [[ -n $f ]] && os_files+=("$f"); done <<< "$os_listing"
    "$compiler" emit llvm "${slab_switches[@]+"${slab_switches[@]}"}" --triple "$host_triple" \
        "${os_files[@]}" -o "$outdir/spur_runtime_group_os.ll" & pids+=("$!")
    for pid in "${pids[@]}"; do wait "$pid"; done
    for abi in "${abi_modules[@]}"; do check_slab_ll "$outdir/spur_runtime_${abi}_spur.ll"; done
    patch_seed_rt_core "$outdir/spur_runtime_group_core.ll"
}
clear_stage() {
    local folder="build/${1}_shards" abi grp
    rm -f "build/$1"{,.o,.ll}
    [[ ! -L $folder ]] || die "refusing symlinked $folder"
    if [[ -d $folder ]]; then
        rm -f "$folder"/shard_*.ll "$folder/spur_runtime_host_spur.ll"
        for abi in "${abi_modules[@]}"; do rm -f "$folder/spur_runtime_${abi}_spur.ll"; done
        for grp in "${rt_groups[@]}"; do rm -f "$folder/spur_runtime_group_${grp}.ll"; done
        rmdir "$folder" || die "unexpected files in $folder"
    fi
}
link_stage() {
    local folder=$1 opt_flag=${2:-$opt_level} stage_lto=${3-$lto} used_dir=""
    if [[ -n $obj_cache ]]; then
        used_dir="$work/used_${folder##*/}"; rm -rf "$used_dir"; mkdir -p "$obj_cache" "$used_dir"
    fi
    # Stable basenames keep stage and scratch paths out of ThinLTO module IDs.
    printf '%s\n' "$folder"/*.ll "$bridge" | xargs -P "$jobs" -n 1 bash -c '
        set -euo pipefail
        stage_lto=$1 opt_flag=$2 folder=$3 obj_cache=$4 used_dir=$5 meta=$6 hash_cmd=$7 target=$8
        case $target in
            *.ll)
                out=${target%.ll}.o
                if [[ -n $obj_cache ]]; then
                    file_hash=$($hash_cmd < "$target" | awk "{print \$1}")
                    key=$(printf "%s\n%s\n" "$meta" "$file_hash" | $hash_cmd | awk "{print \$1}")
                    [[ -n $file_hash && -n $key ]] || exit 1
                    cached="$obj_cache/$key.o"
                    : > "$used_dir/$key"
                    if [[ -f $cached ]]; then
                        cp "$cached" "$out"
                        exit 0
                    fi
                    clang ${stage_lto:+"$stage_lto"} -Wall -Wextra -Werror "$opt_flag" -x ir -c - -o "$out" < "$target"
                    tmp="$obj_cache/$key.tmp.$$"
                    cp "$out" "$tmp" && mv -f "$tmp" "$cached"
                else
                    clang ${stage_lto:+"$stage_lto"} -Wall -Wextra -Werror "$opt_flag" -x ir -c - -o "$out" < "$target"
                fi
                ;;
            *.c)
                name=${target##*/}
                clang ${stage_lto:+"$stage_lto"} -Wall -Wextra -Werror "$opt_flag" -std=c11 -pthread -DSPUR_SELFHOST -c "$target" -o "$folder/${name%.c}.o"
                ;;
        esac
    ' _ "$stage_lto" "$opt_flag" "$folder" "$obj_cache" "$used_dir" \
        "${clang_ver}|${host_triple}|${opt_flag}|${stage_lto}" "$hash_tool"
    local lto_cache=()
    [[ $stage_lto == -flto=thin && ${#thinlto_cache[@]} -gt 0 ]] && lto_cache=("${thinlto_cache[@]}")
    (cd "$folder" && clang ${stage_lto:+"$stage_lto"} ${linker:+"$linker"} "${lto_cache[@]+"${lto_cache[@]}"}" "$opt_flag" -pthread ./*.o -lm -o compiler)
}
split_shards() {
    awk -v count="$shards" -v folder="$1" '
        /^; === SPUR_LLVM_SHARD / {
            if ($0 != "; === SPUR_LLVM_SHARD " seen+0 "/" count " ===") exit 1
            if (seen && (!lines || close(file))) exit 1
            lines = 0
            file = sprintf("%s/shard_%04d.ll", folder, seen++)
            next
        }
        !seen { exit 1 }
        { print > file; lines++ }
        END { if (!lines || seen != count || close(file)) exit 1 }
    '
}

# The LTO link inlines the runtime, so the compiler's own list reads stay calls into it.
# Probe the compiler binary on a real marker file so spur3, spur4, and any copied seed
# always use identical codegen flags regardless of binary path.
read_switches() {
    local compiler=$1 stage_lto=${2-$lto}
    if [[ -n $stage_lto ]] && "$compiler" emit llvm --runtime-calls --triple "$host_triple" "$work/marker.spur" >/dev/null 2>&1; then
        echo --runtime-calls
    fi
}
can_emit_slab() {
    local sw=() abi pids=() pid ok=0
    read -ra sw <<< "$(read_slab_switches "$1")"
    for abi in "${abi_modules[@]}"; do
        (
            probe="$work/probe_${abi}_cap.ll"
            "$1" emit llvm "${sw[@]+"${sw[@]}"}" --triple "$host_triple" "runtime/spur/${abi}_abi.spur" -o "$probe" >/dev/null 2>&1 || exit 1
            [[ -s "$probe" ]] || exit 1
            status=0
            grep -qE 'call .*@(spur_runtime_has_arith_error|spur_runtime_set_trap)' "$probe" || status=$?
            [[ $status -eq 1 ]] || exit 1
        ) &
        pids+=("$!")
    done
    for pid in "${pids[@]}"; do
        wait "$pid" || ok=1
    done
    return "$ok"
}

check_slab_ll() {
    if grep -qE 'call .*@(spur_runtime_has_arith_error|spur_runtime_set_trap)' "$1"; then
        die "$1 must contain 0 @spur_runtime_has_arith_error and 0 @spur_runtime_set_trap references"
    fi
}

read_slab_switches() {
    local out=""
    "$1" emit llvm --elide-proved --triple "$host_triple" runtime/spur/slab_abi.spur >/dev/null 2>&1 && out="--elide-proved"
    "$1" emit llvm --builtin-runtime --triple "$host_triple" runtime/spur/slab_abi.spur >/dev/null 2>&1 && out="${out:+$out }--builtin-runtime"
    printf '%s\n' "$out"
}

emit_stage_ir() {
    local compiler=$1 stage=$2 folder=$3 stage_lto=${4-$lto} switches slab_switches
    switches=$(read_switches "$compiler" "$stage_lto")
    rm -rf "$folder" && mkdir "$folder"
    echo "$compiler -> $stage IR ($shards LLVM modules, ${stage_lto:-no-lto}${switches:+ $switches})"
    if ((shards == 1)); then
        "$compiler" emit llvm ${switches:+"$switches"} --triple "$host_triple" "${sources[@]}" > "$folder/shard_0000.ll"
    else
        "$compiler" emit llvm ${switches:+"$switches"} --shards "$shards" --triple "$host_triple" "${sources[@]}" | split_shards "$folder"
    fi
    emit_pure_spur_runtime "$compiler" "$folder"
    local slab_flags=(); read -ra slab_flags <<< "$(read_slab_switches "$compiler")"
    "$compiler" emit llvm "${slab_flags[@]+"${slab_flags[@]}"}" --triple "$host_triple" \
        runtime/spur/runtime_host_*.spur -o "$folder/spur_runtime_host_spur.ll"
    printf '%s\n' "$folder"/*.ll | xargs -P "$jobs" -n 1 "$auditor" --check-ll
}

finish_stage() {
    local stage=$1 folder=$2 opt_flag=${3:-$opt_level} stage_lto=${4-$lto}
    local TIMEFORMAT="$stage clang + link: %3R seconds"
    echo "link -> build/$stage ($shards LLVM modules, $opt_flag ${stage_lto:-no-lto})"
    time link_stage "$folder" "$opt_flag" "$stage_lto"
    mv "$folder/compiler" "build/$stage"
    if ((shards == 1)); then
        mv "$folder/shard_0000.ll" "build/$stage.ll"
        mv "$folder/shard_0000.o" "build/$stage.o"
    else
        rm "$folder"/*.o
        mv "$folder" "build/${stage}_shards"
    fi
}

build_stage() {
    local compiler=$1 stage=$2 opt_flag=${3:-$opt_level} stage_lto=${4-$lto}
    emit_stage_ir "$compiler" "$stage" "$work/$stage" "$stage_lto"
    finish_stage "$stage" "$work/$stage" "$opt_flag" "$stage_lto"
}
same_modules() {
    if ((shards == 1)); then cmp -s "build/$1.ll" "build/$2.ll"; else diff -rq "build/${1}_shards" "build/${2}_shards" >/dev/null; fi
}

same_ir_dir() {
    if ((shards == 1)); then cmp -s "build/$1.ll" "$2/shard_0000.ll"; else diff -rq "build/${1}_shards" "$2" >/dev/null; fi
}

promote_spur4() {
    local suffix
    clear_stage spur3
    for suffix in "" .o .ll _shards; do
        if [[ -e build/spur4$suffix ]]; then mv "build/spur4$suffix" "build/spur3$suffix"; fi
    done
}
compare_stages() {
    local left
    if ((shards == 1)); then
        cmp "build/$1.ll" "build/$2.ll"
    else
        if ! diff -rq "build/${1}_shards" "build/${2}_shards" >/dev/null; then
            for left in "build/${1}_shards"/*.ll; do cmp "$left" "build/${2}_shards/${left##*/}"; done
            die "shard file set differs between build/${1}_shards and build/${2}_shards"
        fi
    fi
    "$auditor" --compare "build/$1" "build/$2"
}
# A match result starts as an empty slot, not a live list to drop.
probe_list_match() {
    cat > "$work/list_match.spur" <<'SPUR'
choice Payload
  Numbers(items: List<Int>)
  Empty
end

function selectNumbers(payload: Payload) returns List<Int> effects [alloc]
do
  return match payload
    case Numbers(items)
      items
    case Empty
      listNew()
  end
end

function listMatchProbe() returns Int effects [alloc]
do
  var items: List<Int> = listNew()
  listPush(edit items, 42)
  let selected = selectNumbers(Numbers(items))
  return listGet(selected, 0) - 42
end
SPUR
    local probe_dir="$work/probe_rt"
    mkdir -p "$probe_dir"
    "$1" emit llvm --triple "$host_triple" --entry listMatchProbe "$work/list_match.spur" -o "$probe_dir/list_match.ll"
    emit_pure_spur_runtime "$1" "$probe_dir"
    local ll
    for ll in "$probe_dir"/*.ll; do
        clang -O2 -x ir -c "$ll" -o "${ll%.ll}.o"
    done
    clang -O2 -pthread "$probe_dir"/*.o -lm -o "$probe_dir/list_match"
    "$probe_dir/list_match" || die "LLVM match result lost its list or trapped"
    echo "LLVM -O2 list match probe passed (100% pure-SPUR runtime)"
}

$fixed_point || clear_stage spur3
clear_stage spur4
list_sources > "$work/sources"
sources=(); while IFS= read -r path; do sources+=("$path"); done < "$work/sources"

# Probe a real link. A compiler accepting -flto may lack a linker plugin.
lto=; linker=; thinlto_cache=()
jobs=$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN || echo 1)
shards=${SPUR_LLVM_SHARDS:-64}
[[ $shards =~ ^[1-9][0-9]*$ ]] || die "SPUR_LLVM_SHARDS must be a positive integer"
if ! $no_lto; then
    for candidate in -fuse-ld=lld ""; do
        for mode in -flto=thin -flto; do
            if clang -Werror "$mode" ${candidate:+"$candidate"} -x c - -o "$work/probe" <<< 'int main(void) { return 0; }' >/dev/null 2>&1; then
                lto=$mode; linker=$candidate; break 2
            fi
        done
    done
fi
if [[ -z $linker ]] && clang -Werror -fuse-ld=lld -x c - -o "$work/probe" <<< "int main(void) { return 0; }" >/dev/null 2>&1; then
    linker=-fuse-ld=lld
fi
clang_ver=$(clang --version | head -n 1)
hash_tool="shasum -a 256"; command -v sha256sum >/dev/null 2>&1 && hash_tool=sha256sum
if [[ -n $obj_cache ]]; then
    obj_cache=$(mkdir -p "$obj_cache" && cd "$obj_cache" && pwd)
    thinlto_policy="prune_interval=0s:cache_size_bytes=300m:prune_after=168h"
    if [[ $lto == -flto=thin && $linker == -fuse-ld=lld ]] && \
        clang -Werror -flto=thin -fuse-ld=lld -Wl,--thinlto-cache-dir="$work/thinlto_probe" -Wl,--thinlto-cache-policy="$thinlto_policy" \
            -x c - -o "$work/probe" <<< "int main(void) { return 0; }" >/dev/null 2>&1; then
        mkdir -p "$obj_cache/thinlto"
        thinlto_cache=(-Wl,--thinlto-cache-dir="$obj_cache/thinlto" -Wl,--thinlto-cache-policy="$thinlto_policy")
    fi
fi
echo "Bootstrap optimization: $opt_level ${lto:-without LTO} $linker${obj_cache:+ (obj-cache: $obj_cache)}${thinlto_cache:+ (thinlto-cache)}"

compiler=$seed
auditor="$work/verify_determinism"; build_auditor "$compiler" "$auditor"
if ! $fixed_point; then
    can_emit_slab "$compiler" || die "Seed cannot emit all pure-SPUR runtime ABIs (${abi_modules[*]}); C fallback was removed. Use a current spur3 binary."
fi
if $fixed_point; then
    if ((shards == 1)); then [[ -f build/spur3.ll ]] || die "--fixed-point requires build/spur3.ll"
    else [[ -d build/spur3_shards ]] || die "--fixed-point requires build/spur3_shards"; fi
    build_stage ./build/spur3 spur4 "$opt_level" "$lto"
    compare_stages spur3 spur4
else
    if $fast_stage1; then
        clear_stage spur2; build_stage "$compiler" spur2 -O1 ""; compiler=./build/spur2
    fi
    build_stage "$compiler" spur3 "$opt_level" "$lto"
    if $fast_stage1; then clear_stage spur2; fi
    if $stage1_only; then
        emit_stage_ir ./build/spur3 spur4 "$work/spur4" "$lto"
        if same_ir_dir spur3 "$work/spur4"; then
            echo "Stage-1 IR matches seed codegen (fast path: spur3 already converged)"
        else
            echo "Codegen changed relative to seed: compiling and promoting NEW-codegen spur4 -> build/spur3"
            finish_stage spur4 "$work/spur4" "$opt_level" "$lto"
            promote_spur4
        fi
    else
        build_stage ./build/spur3 spur4 "$opt_level" "$lto"
        if ! same_modules spur3 spur4; then
            echo "The seed generates other code than this tree: building one more generation"
            promote_spur4
            build_stage ./build/spur3 spur4 "$opt_level" "$lto"
        fi
        compare_stages spur3 spur4
    fi
fi
prune_dir="$work/used_spur4"; [[ -d $prune_dir ]] || prune_dir="$work/used_spur3"
if [[ -n $obj_cache && "${SPUR_OBJ_CACHE_PRUNE:-0}" == "1" && -d "$prune_dir" ]]; then
    rm -f "$obj_cache"/*.tmp.*
    for cached_obj in "$obj_cache"/*.o; do
        [[ -e $cached_obj ]] || continue
        stem=${cached_obj##*/}
        [[ -e "$prune_dir/${stem%.o}" ]] || rm -f "$cached_obj"
    done
fi
if $skip_rungs; then exit 0; fi
probe_list_match ./build/spur3
bash tests/oracle/run_oracle.sh --mode run --compiler ./build/spur3
