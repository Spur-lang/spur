#![forbid(unsafe_code)]
//! Minimal `rustls` TLS 1.3 client/server stream transport with a monotonic deadline.

use super::tls_provider::{TlsPolicy, tls_enforce_policy, tls_error_status, tls_group_name, tls_suite_name};
use crate::handles::{self, ERR_IO, ERR_TIMEOUT};
use rustls::crypto::SupportedKxGroup;
use rustls::pki_types::ServerName;
use rustls::{ClientConfig, ClientConnection, ConnectionCommon, ServerConfig, ServerConnection, SideData, StreamOwned};
use std::io::{self, ErrorKind, Read, Write};
use std::net::{Shutdown, TcpStream, ToSocketAddrs};
use std::ops::DerefMut;
use std::sync::Arc;
use std::time::{Duration, Instant};

/// Negotiated TLS parameters for a completed TLS 1.3 handshake.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct TlsInfo {
    /// Always `true` for a live TLS stream.
    pub is_tls: bool,
    /// Negotiated key-exchange group name (`"X25519MLKEM768"`, `"X25519"`).
    pub group: String,
    /// Negotiated TLS 1.3 cipher suite name.
    pub cipher: String,
}

impl TlsInfo {
    /// Whether the negotiated key exchange was post-quantum (`X25519MLKEM768`).
    #[must_use]
    pub fn is_post_quantum(&self) -> bool {
        self.is_tls && self.group == "X25519MLKEM768"
    }
}

/// Maps a failed TLS / socket I/O error to a stable `handles::ERR_*` status code.
#[must_use]
pub fn tls_io_status(err: &io::Error) -> i32 {
    if let Some(inner) = err.get_ref()
        && inner.is::<rustls::Error>()
    {
        return handles::ERR_HTTP_TLS;
    }
    match err.kind() {
        ErrorKind::WouldBlock | ErrorKind::TimedOut => ERR_TIMEOUT,
        ErrorKind::UnexpectedEof
        | ErrorKind::ConnectionReset
        | ErrorKind::ConnectionAborted
        | ErrorKind::BrokenPipe
        | ErrorKind::InvalidData => handles::ERR_HTTP_PROTOCOL,
        _ => ERR_IO,
    }
}

enum TlsTransport {
    Client(Box<StreamOwned<ClientConnection, TcpStream>>),
    Server(Box<StreamOwned<ServerConnection, TcpStream>>),
}

/// An encrypted TLS 1.3 connection with a monotonic deadline.
pub struct TlsConn {
    transport: TlsTransport,
    deadline: Option<Instant>,
    tls: TlsInfo,
    closed: bool,
}

fn arm_socket(sock: &TcpStream, deadline: Option<Instant>) -> io::Result<()> {
    let Some(end) = deadline else { return Ok(()) };
    let left = end.saturating_duration_since(Instant::now());
    if left.is_zero() {
        return Err(io::Error::from(ErrorKind::TimedOut));
    }
    let left = left.max(Duration::from_millis(1));
    sock.set_read_timeout(Some(left))?;
    sock.set_write_timeout(Some(left))
}

/// Connects a TCP socket to `host:port` before `deadline`.
///
/// # Errors
/// `ERR_HTTP_CONNECT` or `ERR_TIMEOUT`.
pub fn tls_tcp_connect(host: &str, port: u16, deadline: Option<Instant>) -> Result<TcpStream, i32> {
    let addrs = (host, port).to_socket_addrs().map_err(|_| handles::ERR_HTTP_CONNECT)?;
    let mut status = handles::ERR_HTTP_CONNECT;
    for addr in addrs {
        let attempt = match deadline {
            Some(end) => match end.checked_duration_since(Instant::now()).filter(|d| !d.is_zero()) {
                Some(left) => TcpStream::connect_timeout(&addr, left),
                None => return Err(ERR_TIMEOUT),
            },
            None => TcpStream::connect(addr),
        };
        match attempt {
            Ok(sock) => {
                let _ = sock.set_nodelay(true);
                return Ok(sock);
            }
            Err(err) if matches!(err.kind(), ErrorKind::TimedOut | ErrorKind::WouldBlock) => status = ERR_TIMEOUT,
            Err(_) => {}
        }
    }
    Err(status)
}

fn finish_handshake<C, D>(
    conn: C,
    sock: TcpStream,
    policy: TlsPolicy,
    deadline: Option<Instant>,
    wrap: fn(Box<StreamOwned<C, TcpStream>>) -> TlsTransport,
) -> Result<TlsConn, i32>
where
    C: DerefMut<Target = ConnectionCommon<D>>,
    D: SideData,
{
    let mut stream = StreamOwned::new(conn, sock);
    while stream.conn.is_handshaking() {
        arm_socket(&stream.sock, deadline).map_err(|_| ERR_TIMEOUT)?;
        if let Err(err) = stream.conn.complete_io(&mut stream.sock) {
            if let Some(tls_err) = err.get_ref().and_then(|inner| inner.downcast_ref::<rustls::Error>()) {
                return Err(tls_error_status(policy, tls_err));
            }
            return Err(match tls_io_status(&err) {
                ERR_TIMEOUT => ERR_TIMEOUT,
                _ => handles::ERR_HTTP_TLS,
            });
        }
    }
    tls_enforce_policy(policy, stream.conn.negotiated_key_exchange_group().map(SupportedKxGroup::name))?;
    let tls = TlsInfo {
        is_tls: true,
        group: stream.conn.negotiated_key_exchange_group().map(|g| tls_group_name(g.name())).unwrap_or_default(),
        cipher: stream.conn.negotiated_cipher_suite().map(|s| tls_suite_name(s.suite())).unwrap_or_default(),
    };
    Ok(TlsConn { transport: wrap(Box::new(stream)), deadline, tls, closed: false })
}

fn send_close_notify<D>(conn: &mut ConnectionCommon<D>, sock: &mut TcpStream) {
    conn.send_close_notify();
    let _ = conn.complete_io(sock);
}

/// Runs a TLS 1.3 client handshake for `host` over `sock` and enforces `policy`.
///
/// # Errors
/// `ERR_HTTP_INVALID_URL`, `ERR_HTTP_NO_POST_QUANTUM`, `ERR_HTTP_TLS`, or `ERR_TIMEOUT`.
pub fn tls_client_handshake(
    sock: TcpStream,
    host: &str,
    config: Arc<ClientConfig>,
    policy: TlsPolicy,
    deadline: Option<Instant>,
) -> Result<TlsConn, i32> {
    let name = ServerName::try_from(host.to_owned()).map_err(|_| handles::ERR_HTTP_INVALID_URL)?;
    let tls = ClientConnection::new(config, name).map_err(|_| handles::ERR_HTTP_TLS)?;
    finish_handshake(tls, sock, policy, deadline, TlsTransport::Client)
        .map_err(|code| if code == handles::ERR_POLICY { handles::ERR_HTTP_NO_POST_QUANTUM } else { code })
}

/// Runs a TLS 1.3 server handshake over an accepted `sock` and enforces `policy`.
///
/// # Errors
/// `ERR_POLICY`, `ERR_HTTP_TLS`, or `ERR_TIMEOUT`.
pub fn tls_server_handshake(
    sock: TcpStream,
    config: Arc<ServerConfig>,
    policy: TlsPolicy,
    deadline: Option<Instant>,
) -> Result<TlsConn, i32> {
    let tls = ServerConnection::new(config).map_err(|_| handles::ERR_HTTP_TLS)?;
    finish_handshake(tls, sock, policy, deadline, TlsTransport::Server)
}

impl TlsConn {
    /// Negotiated TLS metadata.
    #[must_use]
    pub fn tls_info(&self) -> &TlsInfo {
        &self.tls
    }

    /// Replaces the deadline for subsequent reads and writes.
    pub fn set_deadline(&mut self, deadline: Option<Instant>) {
        self.deadline = deadline;
    }

    fn socket(&self) -> &TcpStream {
        match &self.transport {
            TlsTransport::Client(s) => &s.sock,
            TlsTransport::Server(s) => &s.sock,
        }
    }

    /// Reads up to `max_bytes` decrypted bytes (empty vector on clean TLS EOF).
    ///
    /// # Errors
    /// A `handles::ERR_*` status code.
    pub fn read_chunk(&mut self, max_bytes: usize) -> Result<Vec<u8>, i32> {
        let mut buf = vec![0_u8; max_bytes];
        loop {
            arm_socket(self.socket(), self.deadline).map_err(|e| tls_io_status(&e))?;
            let res = match &mut self.transport {
                TlsTransport::Client(s) => s.read(&mut buf),
                TlsTransport::Server(s) => s.read(&mut buf),
            };
            match res {
                Ok(n) => {
                    buf.truncate(n);
                    return Ok(buf);
                }
                Err(err) if err.kind() == ErrorKind::Interrupted => {}
                Err(err) => return Err(tls_io_status(&err)),
            }
        }
    }

    /// Encrypts, writes, and flushes all of `data`.
    ///
    /// # Errors
    /// A `handles::ERR_*` status code.
    pub fn write_all_bytes(&mut self, data: &[u8]) -> Result<(), i32> {
        arm_socket(self.socket(), self.deadline).map_err(|e| tls_io_status(&e))?;
        let res = match &mut self.transport {
            TlsTransport::Client(s) => s.write_all(data).and_then(|()| s.flush()),
            TlsTransport::Server(s) => s.write_all(data).and_then(|()| s.flush()),
        };
        res.map_err(|e| tls_io_status(&e))
    }

    /// Sends TLS `close_notify` (best effort) and shuts down TCP writes.
    pub fn finish(&mut self) {
        if self.closed {
            return;
        }
        self.closed = true;
        let _ = arm_socket(self.socket(), self.deadline);
        match &mut self.transport {
            TlsTransport::Client(s) => send_close_notify(&mut s.conn, &mut s.sock),
            TlsTransport::Server(s) => send_close_notify(&mut s.conn, &mut s.sock),
        }
        let _ = self.socket().shutdown(Shutdown::Write);
    }
}
