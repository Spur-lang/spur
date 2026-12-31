//! `stdlib::fs` remaining hosted Rust exports: atomic writes (coupled to durable dir-sync fault
//! injection) and temp-file creation. Whole-file reads, metadata queries, directory creation,
//! tree removal, temp dir, advisory `flock`, and deterministic `walk` live in pure SPUR under
//! `runtime/spur/`.

use super::durable::SyncStrength;

use super::staged::write_atomic_durable;

use crate::ffi_helpers;

use crate::handles::{ERR_INVALID_ARG, ERR_OK};

use crate::runtime_bridge::{read_spur_bytes, read_spur_str};

use std::fs::{self, File, OpenOptions};
#[cfg(unix)]
use std::fs::Permissions;

use std::io;

#[cfg(unix)]
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};

use std::path::{Path, PathBuf};

use std::sync::atomic::{AtomicU64, Ordering};

include!("fs_parts/p1.inc.rs");
include!("fs_parts/p2.inc.rs");
