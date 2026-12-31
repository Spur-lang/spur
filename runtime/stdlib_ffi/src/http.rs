//! Minimal TLS 1.3 transport primitives for `stdlib::http`: post-quantum-first `rustls`
//! handshakes and encrypted read/write streams. All HTTP/1.1 framing, URL parsing, header
//! validation, and plain-TCP sockets live in pure SPUR under `stdlib/http/`.

pub mod tls_aead;
pub mod tls_conn;
pub mod tls_ffi;
pub mod tls_hash;
pub mod tls_kx;
pub mod tls_provider;
pub mod tls_sign;
pub mod tls_verify;
