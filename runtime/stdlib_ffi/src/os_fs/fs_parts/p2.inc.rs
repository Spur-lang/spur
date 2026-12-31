// @sace-calls spur_path
// @sace-calls write_atomic
// @sace-calls io_status
/// Atomically replaces file `path` with the SPUR `Bytes` `data` (see [`write_atomic`]).
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_fs_write_atomic(path: i64, data: i64) -> i32 {
    let (Some(path), Some(data)) = (ffi_helpers::spur_path(path), read_spur_bytes(data)) else { return ERR_INVALID_ARG };
    write_atomic(&path, &data).map_or_else(|e| ffi_helpers::io_status(&e), |()| ERR_OK)
}

// @sace-calls spur_path
// @sace-calls write_atomic
// @sace-calls io_status
/// Atomically replaces file `path` with the SPUR `String` `text` (see [`write_atomic`]).
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_fs_write_text_atomic(path: i64, text: i64) -> i32 {
    let (Some(path), Some(text)) = (ffi_helpers::spur_path(path), read_spur_str(text)) else { return ERR_INVALID_ARG };
    write_atomic(&path, text.as_bytes()).map_or_else(|e| ffi_helpers::io_status(&e), |()| ERR_OK)
}
