//! Wave 2C `stdlib::ipc` / `stdlib::proc` exports against real sockets and processes: a Unix
//! socket echo across two threads, accept / read timeouts, a `runCapture` that would deadlock any
//! single-threaded pipe pump (> 256 KiB on stdout and stderr while reading > 128 KiB of stdin),
//! timeout kills, output caps, and zero leaked handles or zombie children.
//!
//! Strings and bytes live on the real `spur-native` runtime (`common::link_runtime`). Tests
//! share process-wide handle tables and count child processes, so they run one at a time under
//! [`serial`].

use spur_stdlib_ffi::handles::{ERR_EOF, ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_IO, ERR_LIMIT, ERR_NOT_FOUND, ERR_OK, ERR_TIMEOUT};

use spur_stdlib_ffi::ipc_proc::capture::{
    spur_std_proc_cap_close, spur_std_proc_cap_exit, spur_std_proc_cap_stderr, spur_std_proc_cap_stdout, spur_std_proc_run_capture,
};

use spur_stdlib_ffi::ipc_proc::ipc::{
    spur_std_ipc_open_count, spur_std_ipc_unix_accept, spur_std_ipc_unix_bind, spur_std_ipc_unix_connect, spur_std_ipc_unix_listener_close,
    spur_std_ipc_unix_read, spur_std_ipc_unix_set_timeout, spur_std_ipc_unix_shutdown_write, spur_std_ipc_unix_stream_close,
    spur_std_ipc_unix_write,
};

use spur_stdlib_ffi::ipc_proc::proc::{
    spur_std_proc_args_free, spur_std_proc_args_new, spur_std_proc_args_push, spur_std_proc_close, spur_std_proc_kill,
    spur_std_proc_open_count, spur_std_proc_spawn, spur_std_proc_try_wait, spur_std_proc_wait,
};

use spur_stdlib_ffi::runtime_bridge::read_spur_bytes;

use std::path::Path;

use std::process::{Command, Stdio};

use std::sync::{Mutex, MutexGuard, PoisonError};

use std::thread;

use std::time::{Duration, Instant};

mod common;

include!("ipc_proc_parts/p1.inc.rs");
include!("ipc_proc_parts/p2.inc.rs");
include!("ipc_proc_parts/p3.inc.rs");
