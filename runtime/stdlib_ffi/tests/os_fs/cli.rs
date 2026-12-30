//! End to end through the real `spur3` binary (`$SPUR3_BIN`, else `spur3` on `PATH` or in
//! `~/.local/bin`): the stored `stdlib/os` and `stdlib/fs` sources check, a dropped `FileLock`
//! is a compile-time error, `exit` sets the process status, and `stdinReadLine` reads a pipe
//! line by line.
//!
//! Without an installed `spur3` these tests print why and return early.

use super::common::{TempDir, run_spur, spur_bin};

use std::path::PathBuf;

include!("cli_parts/p1.inc.rs");
include!("cli_parts/p2.inc.rs");
