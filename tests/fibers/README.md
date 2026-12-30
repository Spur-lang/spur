# Fiber Fixtures (`tests/fibers/`)

Programs with `scope`, `spawn` and `select` that must behave the same on the VM and natively. They are
`.spur.fixture` files because each needs the declarations in `ends.spur.fixture`. The SACE suite `spur_fibers`
runs them with the installed `spur3`. From the root:

```sh
SPUR_COMPILER=./build/spur3 ./build/spur3 test --native --filter tests::fibers::run_fibers:: kernels/utf8.spur util/text.spur util/text_helpers.spur util/intern.spur util/text_index.spur tests/fibers/host_files.spur tests/fibers/host_process.spur tests/fibers/runtime_objects.spur tests/fibers/sanitizer_harness.spur tests/fibers/thread_local_audit.spur tests/fibers/llvm_thread_local_audit.spur tests/fibers/run_fibers.spur
SPUR_SANITIZE=1 SPUR_COMPILER=./build/spur3 ./build/spur3 test --native --filter tests::fibers::run_fibers:: ...  # also ASan/UBSan and TSan
```

A test passes if both engines pass it. If its name starts with `trap N`, both must trap with that number.
All tests without a trap also run once more as one program of `spur build` and of `spur build --release`,
which make their objects by a path of their own. `tests/fibers/thread_local_audit.spur` then looks through the machine
code for functions that may wait and still touch thread-local data.
For the sanitizers all tests without a trap become one program that runs them five times (`--rounds`), at
`-O1`, at `-O2` and with ThinLTO. `spur build --release` also makes it, with the sanitizer in every object of a
function or of the runtime.

To check another machine, write the program with `--emit program.ll --triple x86_64-unknown-linux-gnu`, and
run `--module program.ll` there. That needs `clang` and this folder, but no compiler.

`ends.spur.fixture` declares the channel ends and a few helpers. It is added to each of the others.
