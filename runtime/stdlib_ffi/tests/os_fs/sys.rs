//! `flock` contention and release, the shutdown flag (real `SIGTERM` / `SIGINT` included), the
//! process facts of `stdlib::os` and `stdin` line splitting.

use super::common::TempDir;

use super::{spur_p, spur_str, with_out};

use spur_stdlib_ffi::runtime_bridge::read_spur_str;

use spur_stdlib_ffi::handles::{ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_LIMIT, ERR_NOT_FOUND, ERR_OK, ERR_TIMEOUT};

use spur_stdlib_ffi::os_fs::flock::{lock_path, spur_std_fs_lock, spur_std_fs_open_lock_count, spur_std_fs_unlock, unlock_handle};

use spur_stdlib_ffi::os_fs::os::{
    MAX_LINE_BYTES, read_line_from, spur_std_os_arg_at, spur_std_os_arg_count, spur_std_os_cwd, spur_std_os_env_get,
    spur_std_os_install_shutdown_handler, spur_std_os_request_shutdown_for_test, spur_std_os_reset_shutdown_for_test,
    spur_std_os_shutdown_requested, spur_std_os_stderr_write, spur_std_os_stdout_write,
};

use std::io::Cursor;

use std::process::Command;

use std::sync::mpsc;

use std::thread;

use std::time::{Duration, Instant};

include!("sys_parts/p1.inc.rs");
include!("sys_parts/p2.inc.rs");
