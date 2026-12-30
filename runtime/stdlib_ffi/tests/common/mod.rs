#![allow(dead_code)]
//! Shared test utilities for `spur-stdlib-ffi` integration tests: self-contained 7-symbol
//! `spur_runtime_*` runtime stand-in, RAII temp directories, SPUR string/bytes handles, FFI out-param
//! wrappers, hex decoding, and optional `spur` CLI execution with `--stdlib`.

mod cli;
pub mod test_runtime;

#[allow(unused_imports)]
pub use cli::{run_spur, spur_bin, stdlib_root};

use spur_stdlib_ffi::handles::ERR_OK;
use spur_stdlib_ffi::runtime_bridge::{make_spur_bytes, make_spur_secret_bytes, make_spur_str};
use std::fs;
use std::ops::Deref;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

static TEMP_SEQ: AtomicU64 = AtomicU64::new(0);

/// Force the linker to retain the test runtime stand-in's `spur_runtime_*` symbols.
pub fn link_runtime() {
    assert_eq!(test_runtime::retain_symbols(), 7);
}

/// A fresh temporary directory removed automatically on drop.
pub struct TempDir(pub PathBuf);

impl TempDir {
    /// Creates an empty temporary directory tagged with `tag`.
    pub fn new(tag: &str) -> Self {
        let n = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
        let dir = std::env::temp_dir().join(format!("spur_ffi_{tag}_{}_{n}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).expect("create temp dir");
        Self(dir)
    }

    /// Writes `app.spur` inside a fresh temporary directory and returns `(dir, file_path)`.
    pub fn with_app(tag: &str, src: &str) -> (Self, PathBuf) {
        let dir = Self::new(tag);
        let file = dir.0.join("app.spur");
        fs::write(&file, src).expect("write app.spur");
        (dir, file)
    }
}

impl Deref for TempDir {
    type Target = Path;

    fn deref(&self) -> &Path {
        &self.0
    }
}

impl AsRef<Path> for TempDir {
    fn as_ref(&self) -> &Path {
        &self.0
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// A fresh SPUR runtime `String` handle holding `text`.
pub fn spur_str(text: &str) -> i64 {
    link_runtime();
    make_spur_str(text).expect("runtime string")
}

/// A fresh SPUR runtime `Bytes` handle holding `data`.
pub fn spur_bytes(data: &[u8]) -> i64 {
    link_runtime();
    make_spur_bytes(data).expect("runtime bytes")
}

/// A fresh SPUR runtime `Secret<Bytes>` handle holding `data`.
pub fn spur_secret(data: &[u8]) -> i64 {
    link_runtime();
    make_spur_secret_bytes(data).expect("runtime secret bytes")
}

/// Runs an FFI call with an out-param: `(status, value)`.
pub fn call_out(f: impl FnOnce(Option<&mut i64>) -> i32) -> (i32, i64) {
    let mut out = 0;
    let status = f(Some(&mut out));
    (status, out)
}

/// Runs an FFI call with an out-param: `Ok(value)` on `ERR_OK`, else `Err(status)`.
pub fn call_ok(f: impl FnOnce(Option<&mut i64>) -> i32) -> Result<i64, i32> {
    let (status, out) = call_out(f);
    if status == ERR_OK { Ok(out) } else { Err(status) }
}

/// Decodes a hex string (ignoring ASCII whitespace) into bytes.
pub fn hex_decode(text: &str) -> Vec<u8> {
    let clean: String = text.chars().filter(|c| !c.is_ascii_whitespace()).collect();
    assert_eq!(clean.len() % 2, 0, "hex length must be even");
    (0..clean.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&clean[i..i + 2], 16).expect("hex"))
        .collect()
}
