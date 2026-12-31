//! Minimal TLS-only C-ABI exports for `stdlib::http`: `rustls` TLS 1.3 client/server
//! handshakes, encrypted read/write streams, and negotiated `TlsInfo` inspection.

use super::tls_conn::{TlsConn, TlsInfo, tls_client_handshake, tls_server_handshake, tls_tcp_connect};
use super::tls_provider::{TlsPolicy, tls_client_config, tls_server_config};
use crate::ffi_helpers::{deadline_after, io_status, poll_accept, put_bytes, put_str};
use crate::handles::{ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_IO, ERR_OK, HandleTable};
use crate::runtime_bridge::{read_spur_bytes, read_spur_str};
use rustls::{ClientConfig, ServerConfig};
use std::io::ErrorKind;
use std::net::TcpListener;
use std::sync::{Arc, Mutex, PoisonError};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

const TLS_READ_CHUNK: usize = 16 * 1024;
const SERVER_IO_TIMEOUT: Duration = Duration::from_secs(30);

struct TlsListener {
    sock: TcpListener,
    config: Arc<ServerConfig>,
    policy: TlsPolicy,
}

static TLS_LISTENERS: HandleTable<Arc<TlsListener>> = HandleTable::new();
static TLS_CONNS: HandleTable<Arc<Mutex<TlsConn>>> = HandleTable::new();
static TLS_PENDING: HandleTable<JoinHandle<Result<TlsConn, i32>>> = HandleTable::new();

struct TlsConnectArgs {
    host: String,
    port: u16,
    initial_bytes: Vec<u8>,
    config: Arc<ClientConfig>,
    policy: TlsPolicy,
    timeout_ms: i64,
}

fn gather_client_args(
    host: i64,
    port: i64,
    initial_bytes: i64,
    policy: i64,
    timeout_ms: i64,
    custom_ca_pem: i64,
) -> Result<TlsConnectArgs, i32> {
    let host = read_spur_str(host).filter(|h| !h.is_empty()).ok_or(ERR_INVALID_ARG)?;
    let port = u16::try_from(port).ok().filter(|p| *p != 0).ok_or(ERR_INVALID_ARG)?;
    let initial_bytes = read_spur_bytes(initial_bytes).ok_or(ERR_INVALID_ARG)?;
    let policy = TlsPolicy::from_code(policy, false).ok_or(ERR_INVALID_ARG)?;
    let custom_ca_pem = read_spur_str(custom_ca_pem).ok_or(ERR_INVALID_ARG)?;
    let config = tls_client_config(policy, &custom_ca_pem)?;
    Ok(TlsConnectArgs { host, port, initial_bytes, config, policy, timeout_ms })
}

fn perform_client_connect(args: &TlsConnectArgs) -> Result<TlsConn, i32> {
    let deadline = deadline_after(args.timeout_ms);
    let sock = tls_tcp_connect(&args.host, args.port, deadline)?;
    let mut conn = tls_client_handshake(sock, &args.host, Arc::clone(&args.config), args.policy, deadline)?;
    if !args.initial_bytes.is_empty() {
        conn.write_all_bytes(&args.initial_bytes)?;
    }
    Ok(conn)
}

fn with_tls_info<R>(conn: i64, f: impl FnOnce(&TlsInfo) -> R) -> Option<R> {
    let entry = TLS_CONNS.with(conn, Arc::clone)?;
    let guard = entry.lock().unwrap_or_else(PoisonError::into_inner);
    Some(f(guard.tls_info()))
}

/// Connects a TLS 1.3 client stream, sends `body` (serialized HTTP bytes), and returns the stream handle.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub extern "C" fn spur_std_http_request(
    host: i64,
    _unused_url: i64,
    port: i64,
    initial_bytes: i64,
    policy: i64,
    timeout_ms: i64,
    _unused_cap: i64,
    custom_ca_pem: i64,
    out: Option<&mut i64>,
) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    let args = match gather_client_args(host, port, initial_bytes, policy, timeout_ms, custom_ca_pem) {
        Ok(args) => args,
        Err(code) => return code,
    };
    match perform_client_connect(&args) {
        Ok(conn) => TLS_CONNS.insert_out(Arc::new(Mutex::new(conn)), slot),
        Err(code) => code,
    }
}

/// Validates TLS client settings and starts the TLS handshake + initial write on a background thread.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub extern "C" fn spur_std_http_request_start(
    host: i64,
    _unused_url: i64,
    port: i64,
    initial_bytes: i64,
    policy: i64,
    timeout_ms: i64,
    _unused_cap: i64,
    custom_ca_pem: i64,
    out: Option<&mut i64>,
) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    let args = match gather_client_args(host, port, initial_bytes, policy, timeout_ms, custom_ca_pem) {
        Ok(args) => args,
        Err(code) => return code,
    };
    let Ok(job) = thread::Builder::new().name("spur-tls-client".into()).spawn(move || perform_client_connect(&args)) else {
        return ERR_IO;
    };
    TLS_PENDING.insert_out(job, slot)
}

/// Joins a background TLS client handshake and returns the live TLS stream handle.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_request_finish(pending: i64, out: Option<&mut i64>) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    let Some(job) = TLS_PENDING.remove(pending) else { return ERR_INVALID_HANDLE };
    match job.join() {
        Ok(Ok(conn)) => TLS_CONNS.insert_out(Arc::new(Mutex::new(conn)), slot),
        Ok(Err(code)) => code,
        Err(_) => ERR_IO,
    }
}

/// Binds a non-blocking TLS 1.3 listener at `addr`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_server_bind_tls(addr: i64, cert_pem: i64, key_pem: i64, policy: i64, out: Option<&mut i64>) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    let (Some(addr), Some(cert_pem), Some(key_pem)) =
        (read_spur_str(addr).filter(|a| !a.is_empty()), read_spur_str(cert_pem), read_spur_str(key_pem))
    else {
        return ERR_INVALID_ARG;
    };
    let Some(policy) = TlsPolicy::from_code(policy, true) else { return ERR_INVALID_ARG };
    let config = match tls_server_config(policy, &cert_pem, &key_pem) {
        Ok(config) => config,
        Err(code) => return code,
    };
    let sock = match TcpListener::bind(addr.as_str()).and_then(|s| s.set_nonblocking(true).map(|()| s)) {
        Ok(sock) => sock,
        Err(err) if err.kind() == ErrorKind::InvalidInput => return ERR_INVALID_ARG,
        Err(err) => return io_status(&err),
    };
    TLS_LISTENERS.insert_out(Arc::new(TlsListener { sock, config, policy }), slot)
}

/// Returns the bound TCP port of a TLS listener.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_server_port(srv: i64, out: Option<&mut i64>) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    let Some(listener) = TLS_LISTENERS.with(srv, Arc::clone) else { return ERR_INVALID_HANDLE };
    match listener.sock.local_addr() {
        Ok(addr) => {
            *slot = i64::from(addr.port());
            ERR_OK
        }
        Err(err) => io_status(&err),
    }
}

/// Accepts one TCP connection, completes the TLS 1.3 server handshake, and returns the TLS stream handle.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_server_accept(srv: i64, timeout_ms: i64, out: Option<&mut i64>) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    let Some(listener) = TLS_LISTENERS.with(srv, Arc::clone) else { return ERR_INVALID_HANDLE };
    let accepted = poll_accept(&TLS_LISTENERS, srv, deadline_after(timeout_ms), || {
        let (sock, _) = listener.sock.accept()?;
        sock.set_nonblocking(false)?;
        let _ = sock.set_nodelay(true);
        Ok(sock)
    });
    let deadline = Instant::now().checked_add(SERVER_IO_TIMEOUT);
    match accepted.and_then(|sock| tls_server_handshake(sock, Arc::clone(&listener.config), listener.policy, deadline)) {
        Ok(conn) => TLS_CONNS.insert_out(Arc::new(Mutex::new(conn)), slot),
        Err(code) => code,
    }
}

/// Closes a TLS listener.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_server_close(srv: i64) -> i32 {
    TLS_LISTENERS.remove_status(srv)
}

/// Reads up to 16 KiB of decrypted bytes from a TLS stream (empty `Bytes` on clean EOF).
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_msg_body(conn: i64, out: Option<&mut i64>) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    let Some(entry) = TLS_CONNS.with(conn, Arc::clone) else { return ERR_INVALID_HANDLE };
    let mut guard = entry.lock().unwrap_or_else(PoisonError::into_inner);
    match guard.read_chunk(TLS_READ_CHUNK) {
        Ok(chunk) => put_bytes(slot, &chunk),
        Err(code) => code,
    }
}

/// Writes encrypted bytes to a TLS stream; when `finish_flag != 0`, consumes and closes the stream.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_respond(conn: i64, finish_flag: i64, timeout_ms: i64, data: i64) -> i32 {
    let Some(payload) = read_spur_bytes(data) else { return ERR_INVALID_ARG };
    let entry = if finish_flag != 0 {
        TLS_CONNS.remove(conn)
    } else {
        TLS_CONNS.with(conn, Arc::clone)
    };
    let Some(entry) = entry else { return ERR_INVALID_HANDLE };
    let mut guard = entry.lock().unwrap_or_else(PoisonError::into_inner);
    if timeout_ms > 0 {
        guard.set_deadline(deadline_after(timeout_ms));
    }
    let result = guard.write_all_bytes(&payload);
    if finish_flag != 0 {
        guard.finish();
    }
    result.err().unwrap_or(ERR_OK)
}

/// Sends TLS `close_notify` and closes a TLS stream handle.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_exchange_close(conn: i64) -> i32 {
    let Some(entry) = TLS_CONNS.remove(conn) else { return ERR_INVALID_HANDLE };
    let mut guard = entry.lock().unwrap_or_else(PoisonError::into_inner);
    guard.finish();
    ERR_OK
}

/// TLS flags for a live TLS stream: bit 0 = TLS, bit 1 = post-quantum (`X25519MLKEM768`).
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_msg_tls_flags(conn: i64, out: Option<&mut i64>) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    match with_tls_info(conn, |info| i64::from(info.is_tls) | (i64::from(info.is_post_quantum()) << 1)) {
        Some(flags) => {
            *slot = flags;
            ERR_OK
        }
        None => ERR_INVALID_HANDLE,
    }
}

/// Negotiated TLS key-exchange group name for a live TLS stream.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_msg_tls_group(conn: i64, out: Option<&mut i64>) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    match with_tls_info(conn, |info| info.group.clone()) {
        Some(group) => put_str(slot, &group),
        None => ERR_INVALID_HANDLE,
    }
}

/// Negotiated TLS cipher suite name for a live TLS stream.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_msg_tls_cipher(conn: i64, out: Option<&mut i64>) -> i32 {
    let Some(slot) = out else { return ERR_INVALID_ARG };
    match with_tls_info(conn, |info| info.cipher.clone()) {
        Some(cipher) => put_str(slot, &cipher),
        None => ERR_INVALID_HANDLE,
    }
}

/// Live TLS listeners, streams, and pending handshakes.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_http_open_count() -> i64 {
    [TLS_LISTENERS.live_count(), TLS_CONNS.live_count(), TLS_PENDING.live_count()]
        .into_iter()
        .fold(0_i64, i64::saturating_add)
}
