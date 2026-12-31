//! Hosted `stdlib::fs` C ABI tests (atomic writes, durable `File` / `Dir` / `StagedWrite`, and
//! `spur3` end-to-end CLI checks). `stdlib::os`, `stdlib::fs` metadata/read/mkdir/removal,
//! advisory `flock`, and deterministic `walk` live in pure SPUR under `runtime/spur/` and are
//! verified natively in `stdlib/os/tests.spur` and `stdlib/fs/tests.spur`.

mod common;

#[path = "os_fs/cli.rs"]
mod cli;

#[path = "os_fs/durable.rs"]
mod durable;

#[path = "os_fs/durable_audit.rs"]
mod durable_audit;

use spur_stdlib_ffi::os_fs::fs::write_atomic;

use std::fs;

use std::os::unix::fs::PermissionsExt;

use std::path::Path;

include!("os_fs_parts/p1.inc.rs");
