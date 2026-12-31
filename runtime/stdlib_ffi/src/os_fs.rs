//! Hosted `stdlib::fs` FFI exports (SPUR 1.1.5 Wave 2B; durable `File` / `Dir` /
//! `StagedWrite` primitives: pre-bootstrap Wave 2A). `stdlib::os`, basic `stdlib::fs`
//! metadata/read/mkdir/removal, and advisory `flock` exports live in pure SPUR under
//! `runtime/spur/`.

pub mod durable;
pub mod durable_ffi;
pub mod fs;
pub mod fs_handles;
pub mod staged;

#[cfg(windows)]
pub(crate) mod win_os;
