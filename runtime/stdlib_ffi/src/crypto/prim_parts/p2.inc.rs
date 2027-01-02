// @sace-calls secret_arg
// @sace-calls ct_eq
/// `1` if secrets `a` and `b` are equal (constant time in the contents), else `0`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_secret_eq(a: i64, b: i64) -> i64 {
    match (secret_arg(a), secret_arg(b)) {
        (Ok(a), Ok(b)) => i64::from(ct_eq(&a, &b)),
        _ => 0,
    }
}

/// The UTF-8 bytes of SPUR `Secret<String>` handle `handle` in a buffer zeroized on drop.
fn secret_str_arg(handle: i64) -> Res<Zeroizing<Vec<u8>>> {
    read_spur_str(handle)
        .map(|text| Zeroizing::new(text.into_bytes()))
        .ok_or(ERR_INVALID_ARG)
}

/// Constant-time equality of two 64-bit values using an opaque XOR barrier.
#[must_use]
fn ct_eq_u64(left: u64, right: u64) -> bool {
    let diff = std::hint::black_box(left) ^ std::hint::black_box(right);
    std::hint::black_box(diff) == 0
}

/// Constant-time equality of two 32-bit values using an opaque XOR barrier.
#[must_use]
fn ct_eq_u32(left: u32, right: u32) -> bool {
    let diff = std::hint::black_box(left) ^ std::hint::black_box(right);
    std::hint::black_box(diff) == 0
}

// @sace-calls secret_str_arg
// @sace-calls ct_eq
/// `1` if `Secret<String>` handles `left` and `right` hold equal UTF-8 bytes
/// (constant time in the contents), else `0`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_secret_eq_string(left: i64, right: i64) -> i64 {
    match (secret_str_arg(left), secret_str_arg(right)) {
        (Ok(first), Ok(second)) => i64::from(ct_eq(&first, &second)),
        _ => 0,
    }
}

// @sace-calls secret_str_arg
// @sace-calls deliver_secret
/// Copies the UTF-8 bytes of `Secret<String>` handle `value` into a fresh scrub-on-release
/// `Secret<Bytes>` through `out` without ever unwrapping the secret into public data.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_secret_string_as_bytes(value: i64, out: Option<&mut i64>) -> i32 {
    ffi_helpers::deliver_secret(out, secret_str_arg(value))
}

// @sace-calls ct_eq_u64
/// `1` if secret 64-bit signed integers `left` and `right` are equal (constant time), else `0`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_secret_eq_int(left: i64, right: i64) -> i64 {
    i64::from(ct_eq_u64(left.cast_unsigned(), right.cast_unsigned()))
}

// @sace-calls ct_eq_u64
/// `1` if secret 64-bit unsigned integers `left` and `right` are equal (constant time), else `0`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_secret_eq_u64(left: u64, right: u64) -> i64 {
    i64::from(ct_eq_u64(left, right))
}

// @sace-calls ct_eq_u32
/// `1` if secret 32-bit signed integers `left` and `right` are equal (constant time), else `0`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_secret_eq_i32(left: i32, right: i32) -> i64 {
    i64::from(ct_eq_u32(left.cast_unsigned(), right.cast_unsigned()))
}

// @sace-calls ct_eq_u32
/// `1` if secret 32-bit unsigned integers `left` and `right` are equal (constant time), else `0`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_secret_eq_u32(left: u32, right: u32) -> i64 {
    i64::from(ct_eq_u32(left, right))
}

// @sace-calls fill_random
// @sace-calls insert
// @sace-calls deliver_int
/// A fresh CSPRNG 96-bit nonce; its handle through `out`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_nonce_new(out: Option<&mut i64>) -> i32 {
    let mut nonce = [0_u8; NONCE_LEN];
    let res = provider().fill_random(&mut nonce).and_then(|()| match NONCES.insert(nonce) {
        0 => Err(ERR_LIMIT),
        h => Ok(h),
    });
    ffi_helpers::deliver_int(out, res)
}

// @sace-calls take_nonce
// @sace-calls crypto_status
/// Burns unused nonce `h` (`ERR_INVALID_HANDLE` if it was already used or discarded).
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_nonce_discard(h: i64) -> i32 {
    ffi_helpers::status(take_nonce(h).map(|_| ()))
}

// @sace-calls nonce_count
/// The number of live nonces.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_nonce_open_count() -> i64 {
    nonce_count()
}

// @sace-calls random_vec
// @sace-calls deliver_secret
/// A fresh 32-byte AEAD key for algorithm id `alg`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_aead_keygen(alg: i64, out: Option<&mut i64>) -> i32 {
    ffi_helpers::deliver_secret(out, Aead::from_id(alg).and_then(|_| random_vec(KEY_LEN)))
}

// @sace-calls take_nonce
// @sace-calls secret_arg
// @sace-calls bytes_arg
// @sace-calls aead_seal
// @sace-calls deliver_bytes
/// Seals `plaintext` with `aad` under secret `key`, consuming nonce `nonce` first; returns
/// `nonce || ciphertext || tag`.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_aead_seal(alg: i64, key: i64, nonce: i64, plaintext: i64, aad: i64, out: Option<&mut i64>) -> i32 {
    let nonce = take_nonce(nonce);
    let res = nonce.and_then(|nonce| {
        let alg = Aead::from_id(alg)?;
        let key = secret_arg(key)?;
        let sealed = provider().aead_seal(alg, &key, &nonce, &bytes_arg(aad)?, &bytes_arg(plaintext)?)?;
        let mut wire = nonce.to_vec();
        wire.extend_from_slice(&sealed);
        Ok(wire)
    });
    ffi_helpers::deliver_bytes(out, res)
}

// @sace-calls secret_arg
// @sace-calls bytes_arg
// @sace-calls aead_open
// @sace-calls deliver_bytes
/// Opens `ciphertext || tag` sealed under `nonce` and `aad`; `ERR_CRYPTO` on any tampering.
#[unsafe(no_mangle)]
pub extern "C" fn spur_std_crypto_aead_open(alg: i64, key: i64, nonce: i64, sealed: i64, aad: i64, out: Option<&mut i64>) -> i32 {
    let res = Aead::from_id(alg).and_then(|alg| {
        let key = secret_arg(key)?;
        let plain = provider().aead_open(alg, &key, &bytes_arg(nonce)?, &bytes_arg(aad)?, &bytes_arg(sealed)?)?;
        Ok(plain.to_vec())
    });
    ffi_helpers::deliver_bytes(out, res)
}
