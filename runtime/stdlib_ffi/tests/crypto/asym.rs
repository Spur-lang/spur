//! ML-KEM-768 / ML-KEM-1024 / X25519MLKEM768 round trips with wrong-ciphertext, wrong-key and
//! malformed-key rejection, and ML-DSA-65 / ML-DSA-87 / SLH-DSA-SHA2-128s `SignedEnvelope`s with
//! tampered payload / context / key id / algorithm / version / signature rejection.

use super::{cr_bytes, cr_out, cr_read};

use spur_stdlib_ffi::crypto::asym::{
    spur_std_crypto_kem_coins, spur_std_crypto_kem_decapsulate, spur_std_crypto_kem_encap_ciphertext, spur_std_crypto_kem_encap_secret,
    spur_std_crypto_kem_keygen, spur_std_crypto_kem_public_key, spur_std_crypto_sig_keygen, spur_std_crypto_sig_public_key,
    spur_std_crypto_sign_envelope, spur_std_crypto_verify_envelope, sign_envelope, verify_envelope,
};

use spur_stdlib_ffi::crypto::envelope::signed_transcript;

use spur_stdlib_ffi::crypto::pq::{pq_kem_decapsulate, pq_kem_encapsulate, pq_kem_public};

use spur_stdlib_ffi::crypto::{
    ALG_ML_DSA_65, ALG_ML_DSA_87, ALG_ML_KEM_768, ALG_ML_KEM_1024, ALG_SLH_DSA_128S, ALG_X25519_ML_KEM_768, ERR_CRYPTO, ERR_INVALID_KEY,
    ERR_POLICY, Kem,
};

use spur_stdlib_ffi::handles::{ERR_INVALID_ARG, ERR_OK};

use spur_stdlib_ffi::runtime_bridge::read_spur_bytes;

include!("asym_parts/p1.inc.rs");
include!("asym_parts/p2.inc.rs");
