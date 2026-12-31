/// `PostQuantumStrict`.
const STRICT: i64 = 0;

/// `HybridPreferred`.
const HYBRID: i64 = 1;

/// Classical `X25519`-only server (interop testing).
const CLASSICAL: i64 = 2;

/// Serializes the tests: handle counts are process-wide.
fn serial() -> MutexGuard<'static, ()> {
    static LOCK: Mutex<()> = Mutex::new(());
    common::link_runtime();
    LOCK.lock().unwrap_or_else(PoisonError::into_inner)
}

/// A SPUR `String` handle on the real runtime.
fn text(s: &str) -> i64 {
    common::spur_str(s)
}

/// A SPUR `Bytes` handle on the real runtime.
fn spur_bytes(data: &[u8]) -> i64 {
    common::spur_bytes(data)
}

/// Runs an FFI call with an out-param: `(status, value)`.
fn call(f: impl FnOnce(Option<&mut i64>) -> i32) -> (i32, i64) {
    common::call_out(f)
}

/// Negotiated TLS stream metadata and payload read over the stream.
#[derive(Debug, Default)]
struct StreamOutcome {
    payload: Vec<u8>,
    is_tls: bool,
    is_pq: bool,
    group: String,
    cipher: String,
}

fn get_text(f: impl FnOnce(Option<&mut i64>) -> i32) -> String {
    let (status, h) = call(f);
    assert_eq!(status, ERR_OK);
    read_spur_str(h).expect("string result")
}

/// Reads TLS metadata from `conn` without closing it.
fn read_tls_meta(conn: i64) -> StreamOutcome {
    let (status, flags) = call(|o| spur_std_http_msg_tls_flags(conn, o));
    assert_eq!(status, ERR_OK);
    StreamOutcome {
        payload: Vec::new(),
        is_tls: flags & 1 != 0,
        is_pq: flags & 2 != 0,
        group: get_text(|o| spur_std_http_msg_tls_group(conn, o)),
        cipher: get_text(|o| spur_std_http_msg_tls_cipher(conn, o)),
    }
}

/// Reads one decrypted chunk from `conn`.
fn read_chunk(conn: i64) -> Result<Vec<u8>, i32> {
    let (status, handle) = call(|o| spur_std_http_msg_body(conn, o));
    if status != ERR_OK {
        return Err(status);
    }
    Ok(read_spur_bytes(handle).expect("bytes result"))
}

/// Reads decrypted chunks until EOF and closes `conn`.
fn read_all_and_close(conn: i64) -> Result<StreamOutcome, i32> {
    let mut outcome = read_tls_meta(conn);
    loop {
        match read_chunk(conn) {
            Ok(chunk) if chunk.is_empty() => break,
            Ok(chunk) => outcome.payload.extend_from_slice(&chunk),
            Err(code) => {
                assert_eq!(spur_std_http_exchange_close(conn), ERR_OK);
                return Err(code);
            }
        }
    }
    assert_eq!(spur_std_http_exchange_close(conn), ERR_OK);
    Ok(outcome)
}

/// One TLS client dial specification.
struct DialSpec<'a> {
    host: &'a str,
    port: u16,
    initial: &'a [u8],
    policy: i64,
    timeout_ms: i64,
    ca: &'a str,
}
