// @sace-calls spur_str
/// A fresh SPUR runtime `String` handle holding `text` (the real `spur-native` runtime).
pub(crate) fn spur_str(text: &str) -> i64 {
    common::spur_str(text)
}

// @sace-calls spur_bytes
/// A fresh SPUR runtime `Bytes` handle holding `data`.
pub(crate) fn spur_bytes(data: &[u8]) -> i64 {
    common::spur_bytes(data)
}

/// A runtime `String` handle for `path`.
pub(crate) fn spur_p(path: &Path) -> i64 {
    spur_str(path.to_str().expect("UTF-8 temp path"))
}

// @sace-calls call_ok
/// Runs an export with an `out` slot: `Ok(out)` on `ERR_OK`, else the status.
pub(crate) fn with_out(f: impl FnOnce(Option<&mut i64>) -> i32) -> Result<i64, i32> {
    common::call_ok(f)
}

/// Names in `dir` that look like atomic-write temp files.
fn temp_leftovers(dir: &Path) -> Vec<String> {
    fs::read_dir(dir)
        .map(|rd| rd.filter_map(Result::ok).map(|e| e.file_name().to_string_lossy().into_owned()).filter(|n| n.starts_with(".spur_tmp_")).collect())
        .unwrap_or_default()
}

// @sace-calls write_atomic
// @sace-calls spur_std_fs_write_atomic
// @sace-calls spur_std_fs_write_text_atomic
// @sace-calls spur_std_fs_read_text
// @sace-calls read_spur_str
#[test]
fn atomic_write_creates_overwrites_and_keeps_permissions() {
    let tmp = common::TempDir::new("atomic");
    let dest = tmp.0.join("state.json");
    write_atomic(&dest, b"{\"v\":1}").expect("create");
    assert_eq!(fs::read(&dest).ok().as_deref(), Some(&b"{\"v\":1}"[..]));
    fs::set_permissions(&dest, fs::Permissions::from_mode(0o600)).expect("chmod");
    assert_eq!(spur_std_fs_write_atomic(spur_p(&dest), spur_bytes(b"\x00\xFFraw")), ERR_OK);
    assert_eq!(fs::read(&dest).ok().as_deref(), Some(&b"\x00\xFFraw"[..]));
    let mode = fs::metadata(&dest).map_or(0, |m| m.permissions().mode() & 0o777);
    assert_eq!(mode, 0o600, "an overwrite keeps the destination's permissions");
    assert_eq!(spur_std_fs_write_text_atomic(spur_p(&dest), spur_str("héllo\n")), ERR_OK);
    let text = with_out(|out| spur_std_fs_read_text(spur_p(&dest), out)).ok().and_then(read_spur_str);
    assert_eq!(text.as_deref(), Some("héllo\n"));
    assert_eq!(spur_std_fs_write_text_atomic(spur_p(&dest), spur_str("")), ERR_OK);
    assert_eq!(fs::metadata(&dest).map(|m| m.len()).ok(), Some(0), "an empty write truncates atomically");
    assert!(temp_leftovers(&tmp.0).is_empty(), "{:?}", temp_leftovers(&tmp.0));
    for i in 0..50_u8 {
        write_atomic(&dest, &[i; 64]).expect("rewrite");
    }
    assert_eq!(fs::read(&dest).ok(), Some(vec![49; 64]));
    assert!(temp_leftovers(&tmp.0).is_empty());
}

// @sace-calls write_atomic
// @sace-calls spur_std_fs_write_atomic
#[test]
fn failed_atomic_writes_leave_no_partial_or_temp_file() {
    let tmp = common::TempDir::new("atomic_fail");
    let missing = tmp.0.join("no").join("such").join("dir").join("f.bin");
    assert_eq!(spur_std_fs_write_atomic(spur_p(&missing), spur_bytes(b"data")), ERR_NOT_FOUND);
    assert!(!missing.exists());
    assert!(temp_leftovers(&tmp.0).is_empty());
    // A destination that is a directory: the temp file is written, the rename fails, and the
    // temp file is removed again.
    let dir_dest = tmp.0.join("occupied");
    fs::create_dir_all(dir_dest.join("inner")).expect("mkdir");
    assert!(write_atomic(&dir_dest, b"payload").is_err());
    assert!(dir_dest.join("inner").is_dir(), "the directory is untouched");
    assert!(temp_leftovers(&tmp.0).is_empty(), "{:?}", temp_leftovers(&tmp.0));
    assert!(write_atomic(Path::new("/"), b"x").is_err(), "no file name");
    assert_eq!(spur_std_fs_write_atomic(spur_str(""), spur_bytes(b"x")), ERR_INVALID_ARG);
    assert_eq!(spur_std_fs_write_atomic(spur_str("bad\0name"), spur_bytes(b"x")), ERR_INVALID_ARG);
    assert_eq!(spur_std_fs_write_atomic(-5, spur_bytes(b"x")), ERR_INVALID_ARG, "invalid path handle");
    assert_eq!(spur_std_fs_write_atomic(spur_p(&tmp.0.join("f")), -5), ERR_INVALID_ARG, "invalid data handle");
    assert!(!tmp.0.join("f").exists());
}

// @sace-calls spur_std_fs_read_bytes
// @sace-calls spur_std_fs_read_text
// @sace-calls read_spur_bytes
#[test]
fn reads_map_errors_to_stable_codes() {
    let tmp = common::TempDir::new("read");
    let bin = tmp.0.join("bin");
    fs::write(&bin, [0xC3_u8, 0x28, 0x00]).expect("write");
    let bytes = with_out(|out| spur_std_fs_read_bytes(spur_p(&bin), out)).ok().and_then(read_spur_bytes);
    assert_eq!(bytes, Some(vec![0xC3, 0x28, 0x00]));
    assert_eq!(with_out(|out| spur_std_fs_read_text(spur_p(&bin), out)), Err(ERR_INVALID_ARG), "invalid UTF-8");
    let missing = tmp.0.join("missing");
    assert_eq!(with_out(|out| spur_std_fs_read_bytes(spur_p(&missing), out)), Err(ERR_NOT_FOUND));
    assert_eq!(with_out(|out| spur_std_fs_read_text(spur_p(&bin.join("x")), out)), Err(ERR_NOT_FOUND), "ENOTDIR");
    assert_eq!(with_out(|out| spur_std_fs_read_bytes(spur_p(&tmp.0), out)), Err(ERR_INVALID_ARG), "EISDIR");
    assert_eq!(spur_std_fs_read_bytes(spur_p(&bin), None), ERR_INVALID_ARG, "null out");
    let empty = tmp.0.join("empty");
    fs::write(&empty, b"").expect("write");
    let text = with_out(|out| spur_std_fs_read_text(spur_p(&empty), out)).ok().and_then(read_spur_str);
    assert_eq!(text.as_deref(), Some(""));
}
