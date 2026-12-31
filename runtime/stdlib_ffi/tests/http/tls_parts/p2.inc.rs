#[test]
fn https_to_a_plain_server_is_a_tls_failure() {
    let _guard = serial();
    let before = open_count();
    let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
    let port = listener.local_addr().expect("addr").port();
    let pending = dial_start(&DialSpec::loopback(port, STRICT, CA_ED25519_PEM)).expect("starts");
    let (mut sock, _) = listener.accept().expect("accept");
    let mut peek = [0_u8; 1];
    sock.read_exact(&mut peek).expect("reads first byte of ClientHello");
    assert_eq!(peek[0], 0x16, "TLS ClientHello record");
    let _ = sock.write_all(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
    drop(sock);
    assert_eq!(dial_finish_and_read(pending).map(|m| m.payload), Err(handles::ERR_HTTP_TLS));
    assert_eq!(open_count(), before);
}

#[test]
fn bad_tls_arguments_are_rejected_before_any_io() {
    let _guard = serial();
    let before = open_count();
    let bind = |cert: &str, key: &str, policy: i64| {
        call(|o| spur_std_http_server_bind_tls(text("127.0.0.1:0"), text(cert), text(key), policy, o)).0
    };
    assert_eq!(bind(LEAF_P256_PEM, LEAF_ED25519_KEY, STRICT), ERR_INVALID_ARG, "key does not match the certificate");
    assert_eq!(bind("not pem", LEAF_ED25519_KEY, STRICT), ERR_INVALID_ARG);
    assert_eq!(bind(LEAF_ED25519_PEM, "", STRICT), ERR_INVALID_ARG);
    assert_eq!(bind(LEAF_ED25519_PEM, LEAF_ED25519_KEY, 7), ERR_INVALID_ARG);
    assert_eq!(dial_start(&DialSpec::loopback(1, CLASSICAL, "")).err(), Some(ERR_INVALID_ARG), "clients may not choose classical-only");
    assert_eq!(
        dial_sync(&DialSpec::loopback(1, STRICT, "-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n")),
        Err(ERR_INVALID_ARG),
        "a malformed CA bundle"
    );
    assert_eq!(open_count(), before);
}
