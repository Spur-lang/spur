const PROBE: &str = "function argCount() returns Int effects [io]
do
  return stdlib::os::spur_std_os_arg_count()
end
";

// @sace-calls spur_bin
fn os_fs_spur() -> Option<PathBuf> {
    spur_bin("os_fs cli", Some(("argCount", PROBE)))
}

const LEAK: &str = "function leakLock(p: String) returns Int effects [fs]
do
  match stdlib::fs::lockFile(p, stdlib::fs::LockMode::Exclusive)
    case Ok(lock)
      return 1
    case Err(_)
      return 0
  end
end
";

const RELEASE: &str = "function releaseLock(p: String) returns Int effects [fs]
do
  match stdlib::fs::lockFile(p, stdlib::fs::LockMode::Exclusive)
    case Ok(lock)
      ignoreResult(stdlib::fs::unlock(take lock))
      return 1
    case Err(_)
      return 0
  end
end
";

const DISCARD: &str = "function discardLock(p: String) returns Int effects [fs]
do
  let r = stdlib::fs::tryLockFile(p, stdlib::fs::LockMode::Shared)
  return 0
end
";

// @sace-calls os_fs_spur
// @sace-calls with_app
// @sace-calls run_spur
#[test]
fn a_dropped_file_lock_is_a_compile_time_error() {
    let Some(bin) = os_fs_spur() else { return };
    let (_d, ok) = TempDir::with_app("lock_ok", RELEASE);
    let (out, text) = run_spur(&bin, &["check", &ok.to_string_lossy()], None);
    assert!(out.status.success(), "stdlib/os + stdlib/fs + a released lock must check:\n{text}");
    for (tag, src, fn_name) in [("lock_leak", LEAK, "leakLock"), ("lock_discard", DISCARD, "discardLock")] {
        let (_d, bad) = TempDir::with_app(tag, src);
        let (out, text) = run_spur(&bin, &["check", &bad.to_string_lossy()], None);
        assert!(!out.status.success(), "{fn_name}: a leaked `must record FileLock` must not check:\n{text}");
        assert!(text.contains("must") || text.contains("linear") || text.contains("consume"), "{fn_name}: {text}");
    }
}

const DURABLE_OK: &str = "function finish(take s: stdlib::fs::SyncedWrite, edit d: stdlib::fs::Dir) returns Int effects [fs]
do
  return match stdlib::fs::commitRename(take s, edit d)
    case Ok(_)
      1
    case Err(_)
      0
  end
end

function unwrapStaged(take r: Result<stdlib::fs::StagedWrite, stdlib::fs::FsError>) returns stdlib::fs::StagedWrite
do
  match r
    case Ok(s)
      return s
    case Err(_)
      return stdlib::fs::StagedWrite(handle: 0)
  end
end

function replace(p: String, edit d: stdlib::fs::Dir) returns Int effects [alloc, fs]
do
  let r = stdlib::fs::stageWrite(p)
  var s = unwrapStaged(take r)
  ignoreResult(stdlib::fs::stagedWriteAll(edit s, bytesFromString(\"x\")))
  match stdlib::fs::syncStaged(take s, stdlib::fs::SyncStrength::PowerLoss)
    case Ok(synced)
      return finish(take synced, edit d)
    case Err(_)
      return 0
  end
end

function closeIt(take f: stdlib::fs::File) returns Int effects [fs]
do
  ignoreResult(stdlib::fs::close(take f))
  return 1
end
";

const LEAK_FILE: &str = "function leakFile(p: String) returns Int effects [fs]
do
  match stdlib::fs::createFile(p)
    case Ok(f)
      return 1
    case Err(_)
      return 0
  end
end
";

const DROP_STAGED: &str = "function dropStaged(take s: stdlib::fs::StagedWrite) returns Int effects [fs]
do
  return 0
end
";
