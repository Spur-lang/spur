//! Plain HTTP/1.1: request / response round trips through the SPUR-facing server, raw wire
//! servers for chunked, close-delimited and interim responses, body caps, timeouts, injection
//! defenses and zero leaked handles.

use super::{Req, accept, bind_plain, call, close_server, finish, open_count, request, respond, serial, start, text};

use spur_stdlib_ffi::handles::{ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_LIMIT, ERR_OK, ERR_TIMEOUT};

use spur_stdlib_ffi::http::message::{spur_std_http_headers_free, spur_std_http_headers_new, spur_std_http_headers_push};

use spur_stdlib_ffi::http::server::{spur_std_http_exchange_close, spur_std_http_respond};

use spur_stdlib_ffi::http::url::parse_url;

use spur_stdlib_ffi::handles;

use std::io::{Read, Write};

use std::net::{TcpListener, TcpStream};

use std::thread::{self, JoinHandle};

use std::time::{Duration, Instant};

include!("plain_parts/p1.inc.rs");
include!("plain_parts/p2.inc.rs");
