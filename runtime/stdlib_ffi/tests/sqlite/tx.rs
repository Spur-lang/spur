//! Transaction rules: commit persists, rollback reverts completely, no nesting, no statement
//! bypasses an open transaction, no transaction-control SQL, and closing a connection under an
//! open transaction rolls it back without leaving a dangling handle.

use super::common::TempDir;

use super::{sq_call, sq_exec, sq_exec_ok, sq_last_error, sq_memory, sq_open, sq_query, sq_row, sq_rows, sq_serial, sq_text};

use spur_stdlib_ffi::handles::{ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_OK, ERR_SQL};

use spur_stdlib_ffi::sqlite::conn::{SQL_OPEN_READ_WRITE, spur_std_sqlite_close};

use spur_stdlib_ffi::sqlite::exec::{spur_std_sqlite_query, spur_std_sqlite_tx_exec, spur_std_sqlite_tx_query};

use spur_stdlib_ffi::sqlite::result::spur_std_sqlite_result_free;

use spur_stdlib_ffi::sqlite::tx::{spur_std_sqlite_tx_begin, spur_std_sqlite_tx_commit, spur_std_sqlite_tx_rollback};

use spur_stdlib_ffi::sqlite::{SQL_KIND_TX_ACTIVE, spur_std_sqlite_last_error_kind, spur_std_sqlite_open_count};

include!("tx_parts/p1.inc.rs");
include!("tx_parts/p2.inc.rs");
