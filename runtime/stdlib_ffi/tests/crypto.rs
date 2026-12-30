//! SPUR 1.1.5 Wave 3A: the `stdlib::crypto` C ABI against the real `spur-native` runtime. Covered
//! here: official SHA3 / SHAKE256 / BLAKE3 vectors, RFC 8439 and NIST GCM AEAD vectors with
//! tampered tag / AAD / nonce rejection, single-use nonces (raw FFI reuse fails), constant-time
//! compare, fail-closed unknown algorithm ids and the JIT registry. `crypto/asym.rs` covers
//! ML-KEM / X25519MLKEM768 and ML-DSA / SLH-DSA envelopes, `crypto/ring.rs` the `KeyRing`
//! lifecycle and the quarantined `compat` module, and `crypto/cli.rs` the SPUR surface through the
//! real `spur` binary (`spur check` negatives, `spur test stdlib/crypto`).

mod common;

#[path = "crypto/asym.rs"]
mod asym;

#[path = "crypto/cli.rs"]
mod cli;

#[path = "crypto/ring.rs"]
mod ring;

use spur_stdlib_ffi::crypto::prim::{
    spur_std_crypto_aead_keygen, spur_std_crypto_aead_open, spur_std_crypto_aead_seal, spur_std_crypto_blake3, spur_std_crypto_blake3_keyed,
    spur_std_crypto_ct_eq, spur_std_crypto_nonce_discard, spur_std_crypto_nonce_new, spur_std_crypto_random_bytes, spur_std_crypto_secret_eq,
    spur_std_crypto_sha3_256, spur_std_crypto_sha3_512, spur_std_crypto_shake256,
};

use spur_stdlib_ffi::crypto::provider::{CryptoProvider, provider};

use spur_stdlib_ffi::crypto::{ALG_AES256_GCM, ALG_CHACHA20_POLY1305, Aead, ERR_CRYPTO, ERR_POLICY, spur_std_crypto_open_count};

use spur_stdlib_ffi::handles::{ERR_INVALID_ARG, ERR_INVALID_HANDLE, ERR_LIMIT, ERR_OK};

use spur_stdlib_ffi::runtime_bridge::read_spur_bytes;

use std::sync::{Mutex, MutexGuard, PoisonError};

include!("crypto_parts/p1.inc.rs");
include!("crypto_parts/p2.inc.rs");
