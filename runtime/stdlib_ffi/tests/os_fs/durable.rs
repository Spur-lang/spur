//! Pre-bootstrap Wave 2A: durable `stdlib::fs`. Sync strengths never overstate durability,
//! positioned I/O is exact and fails closed past EOF, concurrent appends never interleave,
//! directory sync errors propagate (fault-injected and real), and staged writes refuse
//! unsynced or misplaced commits while always cleaning up their temp file.

use super::common::TempDir;

use super::{spur_bytes, spur_p, spur_str, with_out};

use spur_stdlib_ffi::handles::{ERR_EOF, ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_IO, ERR_LIMIT, ERR_NOT_FOUND};

use spur_stdlib_ffi::os_fs::durable::{self, Achieved, SyncStrength, achieved_for};

use spur_stdlib_ffi::os_fs::durable_ffi::{
    spur_std_fs_dir_open, spur_std_fs_dir_sync_path, spur_std_fs_file_open, spur_std_fs_file_read_exact_at, spur_std_fs_stage,
    spur_std_fs_write_atomic_durable,
};

use spur_stdlib_ffi::os_fs::fs::write_atomic;

use spur_stdlib_ffi::os_fs::staged;

use spur_stdlib_ffi::runtime_bridge::read_spur_bytes;

use std::fs;

use std::os::unix::fs::PermissionsExt;

use std::path::Path;

use std::sync::Arc;

use std::thread;

include!("durable_parts/p1.inc.rs");
include!("durable_parts/p2.inc.rs");
include!("durable_parts/p3.inc.rs");
