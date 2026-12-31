#[test]
fn a_bad_certificate_fails_under_both_policies() {
    let _guard = serial();
    let before = open_count();
    let status = |server_policy: i64, client_policy: i64| {
        let (got, served) = tls_echo(LEAF_P256_PEM, LEAF_P256_KEY, server_policy, client_policy, CA_ED25519_PEM);
        assert!(served.is_err());
        got.map(|m| m.payload)
    };
    assert_eq!(status(STRICT, STRICT), Err(ERR_HTTP_TLS));
    assert_eq!(status(STRICT, HYBRID), Err(ERR_HTTP_TLS));
    assert_eq!(status(CLASSICAL, HYBRID), Err(ERR_HTTP_TLS), "classical key exchange loosens nothing else");
    assert_eq!(status(CLASSICAL, STRICT), Err(ERR_HTTP_NO_POST_QUANTUM), "refused before any certificate arrives");
    assert_eq!(open_count(), before);
}

/// Starts a TLS dial with `policy` to a raw socket, which reads the `ClientHello` and sends
/// `answer`: `(client status, ClientHello)`.
fn answer_hello(policy: i64, answer: &[u8]) -> (Result<Vec<u8>, i32>, Vec<u8>) {
    let listener = TcpListener::bind("127.0.0.1:0").expect("binds");
    let port = listener.local_addr().expect("has an address").port();
    let pending = dial_start(&DialSpec::loopback(port, policy, CA_ED25519_PEM)).expect("starts");
    let (mut sock, _) = listener.accept().expect("accepts");
    let mut head = [0_u8; 5];
    sock.read_exact(&mut head).expect("record header");
    let mut hello = vec![0_u8; usize::from(u16::from_be_bytes([head[3], head[4]]))];
    sock.read_exact(&mut hello).expect("ClientHello");
    sock.write_all(answer).expect("answers");
    drop(sock);
    (dial_finish_and_read(pending).map(|m| m.payload), hello)
}

#[test]
fn other_refusals_do_not_blame_the_key_exchange() {
    let _guard = serial();
    let before = open_count();
    for alert in [40, 70] {
        for policy in [STRICT, HYBRID] {
            let (got, _) = answer_hello(policy, &[21, 3, 3, 0, 2, 2, alert]);
            assert_eq!(got, Err(ERR_HTTP_TLS), "alert {alert} under policy {policy}");
        }
    }
    assert_eq!(open_count(), before);
}

#[test]
fn a_strict_client_sends_no_classical_key_share() {
    let _guard = serial();
    let has_classical_share = |hello: &[u8]| hello.windows(4).any(|bytes| bytes == [0, 0x1d, 0, 0x20]);
    assert!(!has_classical_share(&answer_hello(STRICT, &[]).1));
    assert!(has_classical_share(&answer_hello(HYBRID, &[]).1));
}
