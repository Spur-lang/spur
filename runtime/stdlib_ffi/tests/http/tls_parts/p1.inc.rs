/// One encrypted TLS 1.3 echo round-trip between `client_policy` and `server_policy`.
fn tls_echo(cert: &str, key: &str, server_policy: i64, client_policy: i64, ca: &str) -> (Result<StreamOutcome, i32>, Result<StreamOutcome, i32>) {
    let (srv, port) = bind_tls(cert, key, server_policy);
    let pending = dial_start(&DialSpec::loopback(port, client_policy, ca)).expect("dial starts");
    let served = accept_tls(srv, 10_000).and_then(|conn| {
        let mut meta = read_tls_meta(conn);
        let received = read_chunk(conn)?;
        meta.payload.clone_from(&received);
        assert_eq!(write_and_close(conn, &received), ERR_OK);
        Ok(meta)
    });
    let got = dial_finish_and_read(pending);
    close_server(srv);
    (got, served)
}

#[test]
fn strict_client_and_pq_server_negotiate_x25519mlkem768() {
    let _guard = serial();
    let before = open_count();
    let (got, served) = tls_echo(LEAF_ED25519_PEM, LEAF_ED25519_KEY, STRICT, STRICT, CA_ED25519_PEM);
    let got = got.expect("PQ handshake succeeds");
    assert!(got.is_tls && got.is_pq, "{got:?}");
    assert_eq!(got.group, "X25519MLKEM768");
    assert_eq!(got.cipher, "TLS13_AES_256_GCM_SHA384");
    assert_eq!(got.payload, b"post-quantum hello");
    let served = served.expect("server side accepted");
    assert!(served.is_tls && served.is_pq);
    assert_eq!(served.payload, b"post-quantum hello");
    assert_eq!(open_count(), before);
}

#[test]
fn strict_client_fails_closed_against_a_classical_only_server() {
    let _guard = serial();
    let before = open_count();
    let (got, served) = tls_echo(LEAF_ED25519_PEM, LEAF_ED25519_KEY, CLASSICAL, STRICT, CA_ED25519_PEM);
    assert_eq!(got.map(|m| m.payload), Err(ERR_HTTP_NO_POST_QUANTUM), "PostQuantumStrict must refuse X25519-only peers");
    assert_eq!(served.map(|m| m.payload), Err(handles::ERR_HTTP_TLS), "the classical server finds no common group");
    assert_eq!(open_count(), before);
}

#[test]
fn hybrid_client_falls_back_to_x25519_and_reports_it_honestly() {
    let _guard = serial();
    let before = open_count();
    let (got, served) = tls_echo(LEAF_ED25519_PEM, LEAF_ED25519_KEY, CLASSICAL, HYBRID, CA_ED25519_PEM);
    let got = got.expect("hybrid falls back to X25519");
    assert!(got.is_tls, "{got:?}");
    assert!(!got.is_pq, "a classical key exchange is not post-quantum");
    assert_eq!(got.group, "X25519");
    assert_eq!(got.payload, b"post-quantum hello");
    assert!(served.is_ok_and(|m| m.group == "X25519" && !m.is_pq));
    assert_eq!(open_count(), before);
}

#[test]
fn hybrid_client_prefers_pq_and_strict_server_refuses_classical_offers() {
    let _guard = serial();
    let before = open_count();
    let (got, _) = tls_echo(LEAF_ED25519_PEM, LEAF_ED25519_KEY, STRICT, HYBRID, CA_ED25519_PEM);
    assert!(got.is_ok_and(|m| m.is_pq && m.group == "X25519MLKEM768"));
    let (got, _) = tls_echo(LEAF_ED25519_PEM, LEAF_ED25519_KEY, HYBRID, HYBRID, CA_ED25519_PEM);
    assert!(got.is_ok_and(|m| m.is_pq && m.group == "X25519MLKEM768"), "both sides prefer the hybrid group");
    assert_eq!(open_count(), before);
}

#[test]
fn p256_leaf_under_an_rsa_ca_verifies_through_pkcs1_and_ecdsa() {
    let _guard = serial();
    let before = open_count();
    let (got, _) = tls_echo(LEAF_P256_PEM, LEAF_P256_KEY, STRICT, STRICT, CA_RSA_PEM);
    let got = got.expect("RSA-signed P-256 chain verifies");
    assert!(got.is_pq && got.payload == b"post-quantum hello");
    assert_eq!(open_count(), before);
}

#[test]
fn untrusted_chains_and_protocol_mismatches_fail() {
    let _guard = serial();
    let before = open_count();
    let (got, served) = tls_echo(LEAF_P256_PEM, LEAF_P256_KEY, STRICT, STRICT, CA_ED25519_PEM);
    assert_eq!(got.map(|m| m.payload), Err(handles::ERR_HTTP_TLS), "a chain to an untrusted CA is rejected");
    assert!(served.is_err());
    let (got, _) = tls_echo(LEAF_ED25519_PEM, LEAF_ED25519_KEY, STRICT, STRICT, "");
    assert_eq!(got.map(|m| m.payload), Err(handles::ERR_HTTP_TLS), "the system roots do not trust the test CA");

    let (srv, port) = bind_tls(LEAF_ED25519_PEM, LEAF_ED25519_KEY, STRICT);
    let mut raw = TcpStream::connect(("127.0.0.1", port)).expect("connect");
    raw.write_all(b"GET /plain-to-tls HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n").expect("write");
    assert_eq!(accept_tls(srv, 5000), Err(handles::ERR_HTTP_TLS), "plain HTTP is no ClientHello");
    drop(raw);
    close_server(srv);
    assert_eq!(open_count(), before);
}
