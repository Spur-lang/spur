//! `stdlib::time` / `stdlib::log` FFI (Wave 2A): monotonic and wall clocks, sleep clamping, the
//! deterministic log capture sink, the JIT registry, and the compile-time `Secret<T>` barrier on
//! `stdlib::log` (checked with the workspace `spur` binary when it has been built).
//!
//! The time / log exports never call the SPUR runtime (the log line crosses as a `StrSlice`
//! view); `common::link_runtime` still links `spur-native` like every other test binary here.

mod common;

use spur_stdlib_ffi::time_log::{
    log_write_text, spur_std_log_captured_byte, spur_std_log_captured_len, spur_std_log_clear_captured, spur_std_log_set_capture,
    spur_std_log_write, spur_std_time_monotonic_ns, spur_std_time_sleep_ms, spur_std_time_unix_ms, take_captured_text,
};

use std::thread;

include!("time_log_parts/p1.inc.rs");
include!("time_log_parts/p2.inc.rs");
