#!/usr/bin/env bash
# Emit sharded macOS arm64 compiler IR and parallel pure-SPUR runtime IR for macos-verify.
set -euo pipefail

out="$RUNNER_TEMP/macos-spur-ir"
mkdir -p "$out"
sources_list=$(bash tests/bootstrap/bootstrap.sh --dry-run)
sources=()
while IFS= read -r path; do
  [[ -n $path ]] && sources+=("$path")
done <<< "$sources_list"
((${#sources[@]} > 0)) || { echo "FAIL: bootstrap.sh --dry-run returned no sources" >&2; exit 1; }
triple="arm64-apple-macosx${MACOSX_DEPLOYMENT_TARGET}.0"
shards="${SPUR_MACOS_SHARDS:-16}"

./build/spur3 emit llvm --shards "$shards" --triple "$triple" "${sources[@]}" | awk -v count="$shards" -v folder="$out" '
  /^; === SPUR_LLVM_SHARD / {
    if ($0 != "; === SPUR_LLVM_SHARD " seen+0 "/" count " ===") exit 1
    if (seen && (!lines || close(file))) exit 1
    lines = 0
    file = sprintf("%s/spur3_shard_%04d.ll", folder, seen++)
    next
  }
  !seen { exit 1 }
  { print > file; lines++ }
  END { if (!lines || seen != count || close(file)) exit 1 }
'

rt_flags=(--elide-proved)
if ./build/spur3 emit llvm --builtin-runtime --triple "$triple" runtime/spur/slab_abi.spur >/dev/null 2>&1; then
  rt_flags+=(--builtin-runtime)
fi
pids=()
for abi in slab glue fiber containers fiber_ctx channel scope reactor values slots; do
  ./build/spur3 emit llvm "${rt_flags[@]}" --triple "$triple" \
    "runtime/spur/${abi}_abi.spur" -o "$out/spur_runtime_${abi}_spur.ll" &
  pids+=("$!")
done
./build/spur3 emit llvm "${rt_flags[@]}" --triple "$triple" \
  runtime/spur/runtime_core_*.spur -o "$out/spur_runtime_group_core.ll" &
pids+=("$!")
./build/spur3 emit llvm "${rt_flags[@]}" --triple "$triple" \
  runtime/spur/runtime_collections_*.spur -o "$out/spur_runtime_group_collections.ll" &
pids+=("$!")
./build/spur3 emit llvm "${rt_flags[@]}" --triple "$triple" \
  runtime/spur/runtime_values_dec.spur runtime/spur/runtime_values_queue.spur -o "$out/spur_runtime_group_values.ll" &
pids+=("$!")
os_files=("runtime/spur/epoch_wake.spur" "runtime/spur/host_interface.spur")
for f in runtime/spur/runtime_os_*.spur; do
  [[ $f == *_tests.spur || $f == *poller_epoll.spur || $f == *runtime_os_windows*.spur ]] && continue
  os_files+=("$f")
done
./build/spur3 emit llvm "${rt_flags[@]}" --triple "$triple" \
  "${os_files[@]}" -o "$out/spur_runtime_group_os.ll" &
pids+=("$!")
./build/spur3 emit llvm "${rt_flags[@]}" --triple "$triple" \
  runtime/spur/runtime_host_*.spur -o "$out/spur_runtime_host_spur.ll" &
pids+=("$!")

for pid in "${pids[@]}"; do
  wait "$pid"
done
