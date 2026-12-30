//! Typed values: all five `SqlValue` kinds round-trip exactly (`Int64::MIN` / `MAX`, float edge
//! values, UTF-8 text with `NUL`, blobs with `0x00` / `0xFF`), typed accessors refuse the wrong
//! kind, and bad parameter lists, statements and result handles fail cleanly.

use super::{sq_call, sq_exec, sq_exec_ok, sq_last_error, sq_memory, sq_serial, sq_text};

use spur_stdlib_ffi::handles::{ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_NOT_FOUND, ERR_OK, ERR_SQL};

use spur_stdlib_ffi::runtime_bridge::{make_spur_bytes, read_spur_bytes, read_spur_str};

use spur_stdlib_ffi::sqlite::conn::spur_std_sqlite_close;

use spur_stdlib_ffi::sqlite::exec::{spur_std_sqlite_exec, spur_std_sqlite_query};

use spur_stdlib_ffi::sqlite::params::{
    spur_std_sqlite_params_free, spur_std_sqlite_params_new, spur_std_sqlite_params_push_blob, spur_std_sqlite_params_push_float,
    spur_std_sqlite_params_push_int, spur_std_sqlite_params_push_null, spur_std_sqlite_params_push_text,
};

use spur_stdlib_ffi::sqlite::result::{
    spur_std_sqlite_cell_blob, spur_std_sqlite_cell_float, spur_std_sqlite_cell_int, spur_std_sqlite_cell_kind, spur_std_sqlite_cell_text,
    spur_std_sqlite_col_count, spur_std_sqlite_col_name, spur_std_sqlite_result_free, spur_std_sqlite_row_count,
};

use spur_stdlib_ffi::sqlite::{SQL_KIND_SQL, SQL_KIND_TYPE_MISMATCH, spur_std_sqlite_last_error_kind, spur_std_sqlite_open_count};

include!("values_parts/p1.inc.rs");
include!("values_parts/p2.inc.rs");
