impl<'a> DialSpec<'a> {
    fn loopback(port: u16, policy: i64, ca: &'a str) -> Self {
        Self { host: "127.0.0.1", port, initial: b"post-quantum hello", policy, timeout_ms: 10_000, ca }
    }
}

/// Synchronous TLS dial + write.
fn dial_sync(spec: &DialSpec<'_>) -> Result<i64, i32> {
    call(|o| {
        spur_std_http_request(
            text(spec.host),
            text(""),
            i64::from(spec.port),
            spur_bytes(spec.initial),
            spec.policy,
            spec.timeout_ms,
            0,
            text(spec.ca),
            o,
        )
    })
    .pipe_result()
}

/// Starts a background TLS dial + initial write.
fn dial_start(spec: &DialSpec<'_>) -> Result<i64, i32> {
    call(|o| {
        spur_std_http_request_start(
            text(spec.host),
            text(""),
            i64::from(spec.port),
            spur_bytes(spec.initial),
            spec.policy,
            spec.timeout_ms,
            0,
            text(spec.ca),
            o,
        )
    })
    .pipe_result()
}

/// Joins a background TLS dial, reads all decrypted response bytes, and closes the stream.
fn dial_finish_and_read(pending: i64) -> Result<StreamOutcome, i32> {
    let conn = call(|o| spur_std_http_request_finish(pending, o)).pipe_result()?;
    read_all_and_close(conn)
}

trait PairResult {
    fn pipe_result(self) -> Result<i64, i32>;
}

impl PairResult for (i32, i64) {
    fn pipe_result(self) -> Result<i64, i32> {
        if self.0 == ERR_OK { Ok(self.1) } else { Err(self.0) }
    }
}

/// A TLS listener on `127.0.0.1:0`: `(handle, port)`.
fn bind_tls(cert: &str, key: &str, policy: i64) -> (i64, u16) {
    let (status, srv) = call(|o| spur_std_http_server_bind_tls(text("127.0.0.1:0"), text(cert), text(key), policy, o));
    assert_eq!(status, ERR_OK);
    let (status, port) = call(|o| spur_std_http_server_port(srv, o));
    assert_eq!(status, ERR_OK);
    (srv, u16::try_from(port).expect("port"))
}

/// Accepts one TLS stream.
fn accept_tls(srv: i64, timeout_ms: i64) -> Result<i64, i32> {
    call(|o| spur_std_http_server_accept(srv, timeout_ms, o)).pipe_result()
}

/// Writes decrypted bytes over a TLS stream and closes it with `close_notify`.
fn write_and_close(conn: i64, payload: &[u8]) -> i32 {
    spur_std_http_respond(conn, 1, 10_000, spur_bytes(payload))
}

/// Closes a TLS listener.
fn close_server(srv: i64) {
    assert_eq!(spur_std_http_server_close(srv), ERR_OK);
}

/// Live `stdlib::http` TLS handles.
fn open_count() -> i64 {
    spur_std_http_open_count()
}
