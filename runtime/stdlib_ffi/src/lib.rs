#![deny(unsafe_op_in_unsafe_fn)]
//! Hosted half of the SPUR 1.1.5 standard library (`docs/design/SPUR_1_1_5_STDLIB.md`).
//!
//! Pure `stdlib::*` modules are SPUR source; what SPUR cannot do itself (time, files, processes,
//! sockets, crypto primitives, HTTP/PQ-TLS, `SQLite`) is a `spur_std_*` C-ABI export from this
//! crate, declared in SPUR as an `extern function` inside `namespace stdlib`. The crate builds
//! both as an `rlib` (for Rust integration tests) and as `libspur_stdlib_ffi.a` (linked with
//! AOT / LLVM objects before `libspur_runtime.a`).
//!
//! `unsafe` is confined to `runtime_bridge`, narrow POSIX/C-ABI shims, and the `#[unsafe(no_mangle)]`
//! export attributes; [`handles`] and [`ffi_helpers`] are `forbid(unsafe_code)`.

pub mod crypto;
pub mod ffi_helpers;
pub mod handles;
pub mod http;
pub mod ipc_proc;
pub mod os_fs;
pub mod runtime_bridge;
pub mod sqlite;
pub mod time_log;

/// The stdlib FFI ABI version: SPUR `1.1.5` as `major * 10_000 + minor * 100 + patch`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_version() -> i64 {
    10105
}
