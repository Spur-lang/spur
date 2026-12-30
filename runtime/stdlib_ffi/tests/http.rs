//! Wave 3B `stdlib::http` against real sockets: the post-quantum TLS 1.3 matrix
//! (`PostQuantumStrict` / `HybridPreferred` clients against PQ and classical-only servers),
//! the `libcrux` provider's primitives and every cipher suite in memory, and plain HTTP/1.1
//! framing, limits, timeouts, header-injection defenses and zero leaked handles.
//!
//! Strings and bytes live on the real `spur-native` runtime (`common::link_runtime`). Client and
//! server run on one thread exactly as single-threaded SPUR code does: `request_start` sends from
//! a background thread while this thread accepts and responds, then `request_finish` joins.
//! Tests share process-wide handle tables, so they run one at a time under [`serial`].

use spur_stdlib_ffi::handles::ERR_OK;

use spur_stdlib_ffi::http::client::{spur_std_http_request, spur_std_http_request_finish, spur_std_http_request_start};

use spur_stdlib_ffi::http::message::{
    spur_std_http_headers_free, spur_std_http_headers_new, spur_std_http_headers_push, spur_std_http_msg_body,
    spur_std_http_msg_close, spur_std_http_msg_header_count, spur_std_http_msg_header_name, spur_std_http_msg_header_value,
    spur_std_http_msg_method, spur_std_http_msg_path, spur_std_http_msg_status, spur_std_http_msg_tls_cipher,
    spur_std_http_msg_tls_flags, spur_std_http_msg_tls_group,
};

use spur_stdlib_ffi::http::server::{
    spur_std_http_exchange_request, spur_std_http_open_count, spur_std_http_respond, spur_std_http_server_accept,
    spur_std_http_server_bind, spur_std_http_server_bind_tls, spur_std_http_server_close, spur_std_http_server_port,
};

use spur_stdlib_ffi::runtime_bridge::{read_spur_bytes, read_spur_str};

use std::sync::{Mutex, MutexGuard, PoisonError};

mod common;

#[path = "http/crypto.rs"]
mod crypto;

#[path = "http/fixtures.rs"]
mod fixtures;

#[path = "http/fixtures_p384.rs"]
mod fixtures_p384;

#[path = "http/plain.rs"]
mod plain;

#[path = "http/tls.rs"]
mod tls;

include!("http_parts/p1.inc.rs");
include!("http_parts/p2.inc.rs");
