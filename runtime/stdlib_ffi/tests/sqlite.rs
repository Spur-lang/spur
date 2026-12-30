//! Wave 3C `stdlib::sqlite` exports against real databases: WAL file databases with enforced
//! foreign keys, persistence across reopen, read-only connections, typed parameters and cells,
//! SQL-injection resistance, and zero leaked handles (`spur_std_sqlite_open_count`).
//!
//! Strings and bytes live on the real `spur-native` runtime (`common::link_runtime`). Handle
//! tables are process-wide, so the tests run one at a time under [`sq_serial`].
//! Transaction rules live in `sqlite/tx.rs`, value round trips in `sqlite/values.rs` and the
//! `spur` CLI checks (linear `Connection` / `Transaction`) in `sqlite/cli.rs`.

use spur_stdlib_ffi::handles::{ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_NOT_FOUND, ERR_OK, ERR_SQL};

use spur_stdlib_ffi::runtime_bridge::read_spur_str;

use spur_stdlib_ffi::sqlite::conn::{
    SQL_OPEN_MEMORY, SQL_OPEN_READ_ONLY, SQL_OPEN_READ_WRITE, spur_std_sqlite_close, spur_std_sqlite_last_error,
    spur_std_sqlite_last_insert_rowid, spur_std_sqlite_open,
};

use spur_stdlib_ffi::sqlite::exec::{spur_std_sqlite_exec, spur_std_sqlite_query};

use spur_stdlib_ffi::sqlite::params::{spur_std_sqlite_params_free, spur_std_sqlite_params_new, spur_std_sqlite_params_push_int, spur_std_sqlite_params_push_text};

use spur_stdlib_ffi::sqlite::result::{
    spur_std_sqlite_cell_int, spur_std_sqlite_cell_text, spur_std_sqlite_col_count, spur_std_sqlite_result_free, spur_std_sqlite_row_count,
};

use spur_stdlib_ffi::sqlite::{SQL_KIND_CONSTRAINT, SQL_KIND_SQL, spur_std_sqlite_last_error_kind, spur_std_sqlite_open_count};

use common::TempDir;

use std::path::Path;

use std::sync::{Mutex, MutexGuard, PoisonError};

#[path = "sqlite/cli.rs"]
mod cli;

mod common;

#[path = "sqlite/tx.rs"]
mod tx;

#[path = "sqlite/values.rs"]
mod values;

include!("sqlite_parts/p1.inc.rs");
include!("sqlite_parts/p2.inc.rs");
