//! Narrow Win32 FFI shim for durable `stdlib::fs` handle identity on Windows.

use std::fs::File;
use std::io;
use std::os::windows::io::AsRawHandle;

#[repr(C)]
struct ByHandleFileInformation {
    _dw_file_attributes: u32,
    _ft_creation_time: [u32; 2],
    _ft_last_access_time: [u32; 2],
    _ft_last_write_time: [u32; 2],
    dw_volume_serial_number: u32,
    _n_file_size_high: u32,
    _n_file_size_low: u32,
    _n_number_of_links: u32,
    n_file_index_high: u32,
    n_file_index_low: u32,
}

#[link(name = "kernel32")]
unsafe extern "system" {
    fn GetFileInformationByHandle(
        h_file: *mut std::ffi::c_void,
        lp_file_information: *mut ByHandleFileInformation,
    ) -> i32;
}

/// Stable `(volume_serial, file_index)` identity of an open Windows file or directory handle.
pub(crate) fn file_identity(file: &File) -> io::Result<(u64, u64)> {
    let mut info = ByHandleFileInformation {
        _dw_file_attributes: 0,
        _ft_creation_time: [0, 0],
        _ft_last_access_time: [0, 0],
        _ft_last_write_time: [0, 0],
        dw_volume_serial_number: 0,
        _n_file_size_high: 0,
        _n_file_size_low: 0,
        _n_number_of_links: 0,
        n_file_index_high: 0,
        n_file_index_low: 0,
    };
    // SAFETY: `file` owns a live Win32 handle and `info` is a valid writable output struct.
    let ok = unsafe { GetFileInformationByHandle(file.as_raw_handle(), &raw mut info) };
    if ok == 0 {
        return Err(io::Error::last_os_error());
    }
    let index = (u64::from(info.n_file_index_high) << 32) | u64::from(info.n_file_index_low);
    Ok((u64::from(info.dw_volume_serial_number), index))
}
