//! SPUR 1.1.5 Wave 2B: the `stdlib::os` / `stdlib::fs` C ABI. Covered here: atomic writes (overwrite,
//! kept permissions, and no temp file left after any failure), error mapping, metadata,
//! directory creation and removal, the deterministic walk that never follows links, `flock`
//! contention and release, the signal-safe shutdown flag, and stdin line splitting. The
//! `os_fs/cli.rs` half drives the real `spur` binary: a leaked `FileLock` is a compile error,
//! `exit` sets the process status, and `stdinReadLine` reads a pipe.

mod common;

#[path = "os_fs/cli.rs"]
mod cli;

#[path = "os_fs/durable.rs"]
mod durable;

#[path = "os_fs/durable_audit.rs"]
mod durable_audit;

#[path = "os_fs/sys.rs"]
mod sys;

use spur_stdlib_ffi::handles::{ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_NOT_FOUND, ERR_OK};

use spur_stdlib_ffi::os_fs::fs::{
    spur_std_fs_exists, spur_std_fs_file_size, spur_std_fs_is_dir, spur_std_fs_is_file, spur_std_fs_mkdir_all, spur_std_fs_open_walk_count,
    spur_std_fs_read_bytes, spur_std_fs_read_text, spur_std_fs_remove_dir_all, spur_std_fs_remove_file, spur_std_fs_temp_dir,
    spur_std_fs_walk_close, spur_std_fs_walk_get, spur_std_fs_walk_len, spur_std_fs_walk_open, spur_std_fs_write_atomic,
    spur_std_fs_write_text_atomic, walk_sorted, write_atomic,
};

use spur_stdlib_ffi::runtime_bridge::{read_spur_bytes, read_spur_str};

use std::fs;

use std::os::unix::fs::{PermissionsExt, symlink};

use std::path::{Path, PathBuf};

include!("os_fs_parts/p1.inc.rs");
include!("os_fs_parts/p2.inc.rs");
