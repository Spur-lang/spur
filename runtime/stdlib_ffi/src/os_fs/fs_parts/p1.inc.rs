/// Per-process sequence number of atomic-write temp files.
static TMP_SEQ: AtomicU64 = AtomicU64::new(0);

/// Temp-name attempts before an atomic write gives up (stale names from a crashed process).
const TMP_ATTEMPTS: u32 = 64;

/// Sets `file`'s permission bits to `mode`, removing temp file `tmp` on failure.
#[cfg(unix)]
fn widen_temp(tmp: &Path, file: &File, mode: u32) -> io::Result<()> {
    file.set_permissions(Permissions::from_mode(mode)).inspect_err(|_| {
        let _ = fs::remove_file(tmp);
    })
}

// @sace-calls widen_temp
/// Creates a fresh temp file in `dir` with `O_CREAT | O_EXCL` (never reuses an existing file).
///
/// With `keep = Some(mode)` (replacing a regular file) on Unix the temp file is created `0o600`
/// and only then set to `mode`.
pub(crate) fn create_temp(dir: &Path, keep: Option<u32>) -> io::Result<(PathBuf, File)> {
    let pid = std::process::id();
    let mut last = io::Error::from(io::ErrorKind::AlreadyExists);
    #[cfg(not(unix))]
    let _ = keep;
    for _ in 0..TMP_ATTEMPTS {
        let seq = TMP_SEQ.fetch_add(1, Ordering::Relaxed);
        let tmp = dir.join(format!(".spur_tmp_{pid}_{seq}"));
        let mut opts = OpenOptions::new();
        opts.write(true).create_new(true);
        #[cfg(unix)]
        opts.mode(if keep.is_some() { 0o600 } else { 0o666 });
        match opts.open(&tmp) {
            Ok(file) => {
                #[cfg(unix)]
                if let Some(mode) = keep {
                    widen_temp(&tmp, &file, mode)?;
                }
                return Ok((tmp, file));
            }
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => last = e,
            Err(e) => return Err(e),
        }
    }
    Err(last)
}

// @sace-calls write_atomic_durable
/// Atomically replaces (or creates) `dest` with `data`, synced as `SyncStrength::PowerLoss`.
///
/// # Errors
///
/// `InvalidInput` when `dest` has no file name or is a directory; otherwise the failing step's
/// OS error (including the directory open or sync).
pub fn write_atomic(dest: &Path, data: &[u8]) -> io::Result<()> {
    write_atomic_durable(dest, data, SyncStrength::PowerLoss).map(drop)
}
