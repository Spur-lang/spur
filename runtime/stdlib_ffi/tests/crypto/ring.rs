//! `KeyRing` lifecycle (seal with key 1, rotate, old envelopes still open, new seals use key 2,
//! retire, revoke fails closed, close zeroizes, stale handles) with the `SealedEnvelope` wire
//! form and AAD binding, plus the quarantined `compat` module: everything is `ERR_POLICY` under
//! `PostQuantumStrict` and works under `HybridPreferred` (Ed25519 RFC 8032 vector, P-256 ECDSA and
//! ECDH, RSA-PSS verify-only, SHA-256).

use super::{cr_bytes, cr_hex, cr_lock, cr_out, cr_read, cr_secret};

use spur_stdlib_ffi::crypto::compat::{
    spur_std_crypto_compat_ed25519_keygen, spur_std_crypto_compat_ed25519_public_key, spur_std_crypto_compat_ed25519_sign,
    spur_std_crypto_compat_ed25519_verify, spur_std_crypto_compat_p256_ecdh, spur_std_crypto_compat_p256_keygen, spur_std_crypto_compat_p256_public_key,
    spur_std_crypto_compat_p256_sign, spur_std_crypto_compat_p256_verify, spur_std_crypto_compat_rsa_pss_verify, spur_std_crypto_compat_sha256,
};

use spur_stdlib_ffi::crypto::envelope::{SealedParts, decode_sealed, encode_sealed};

use spur_stdlib_ffi::crypto::keyring::{
    spur_std_crypto_keyring_active_id, spur_std_crypto_keyring_close, spur_std_crypto_keyring_key_status, spur_std_crypto_keyring_new,
    spur_std_crypto_keyring_open, spur_std_crypto_keyring_open_count, spur_std_crypto_keyring_retire, spur_std_crypto_keyring_revoke,
    spur_std_crypto_keyring_rotate, spur_std_crypto_keyring_seal,
};

use spur_stdlib_ffi::crypto::prim::spur_std_crypto_nonce_new;

use spur_stdlib_ffi::crypto::{
    ALG_AES256_GCM, ALG_CHACHA20_POLY1305, ERR_CRYPTO, ERR_INVALID_KEY, ERR_NO_KEY, ERR_POLICY, POLICY_HYBRID, POLICY_PQ_STRICT,
    spur_std_crypto_open_count,
};

use spur_stdlib_ffi::handles::{ERR_INVALID_HANDLE, ERR_OK};

include!("ring_parts/p1.inc.rs");
include!("ring_parts/p2.inc.rs");
