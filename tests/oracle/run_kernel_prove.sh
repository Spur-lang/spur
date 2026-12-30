#!/usr/bin/env bash
set -euo pipefail

compiler=${SPUR_COMPILER:-/home/admin/.local/bin/spur3}
work=$(mktemp -d "${TMPDIR:-/tmp}/spur-kprove.XXXXXX")
trap 'rm -rf "$work"' EXIT
"$compiler" build --entry tests::oracle::check_kernel_prove::main \
  kernels/utf8.spur util/text.spur util/text_helpers.spur util/intern.spur util/text_index.spur util/sha256.spur \
  tests/bootstrap/host_support.spur tests/bootstrap/host_process.spur \
  tests/oracle/check_kernel_prove.spur -o "$work/check_kernel_prove" >/dev/null
SPUR3_BIN="$compiler" "$work/check_kernel_prove" "$@"
