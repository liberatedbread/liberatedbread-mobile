// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The DTLS-PSK client against OpenSSL's server, so the suite's wiring is
//! judged by somebody else's implementation. Skipped, and says so, where
//! there is no `openssl` that offers PSK-AES128-CCM8.

use std::io::Write;
use std::net::UdpSocket;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use liberated_bread_core::protocol::dtls_psk::PskSession;

const SUITE: &str = "PSK-AES128-CCM8:@SECLEVEL=0";

struct Server(Child);

impl Drop for Server {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn openssl_has_the_suite() -> bool {
    Command::new("openssl")
        .args(["ciphers", "-s", "-tls1_2", "-psk", SUITE])
        .output()
        .is_ok_and(|out| {
            out.status.success() && String::from_utf8_lossy(&out.stdout).contains("CCM8")
        })
}

/// `key` in hex, as the command line takes it.
fn serve(key: &str, extra: &[&str]) -> (Server, u16) {
    let port = UdpSocket::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap()
        .port();
    let child = Command::new("openssl")
        .args([
            "s_server", "-dtls1_2", "-nocert", "-quiet", "-cipher", SUITE,
        ])
        .args(["-psk", key, "-psk_identity", "tester"])
        .args(["-accept", &format!("127.0.0.1:{port}")])
        .args(extra)
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    (Server(child), port)
}

/// Run the client for up to five seconds, stopping once `done` says so.
fn drive(
    client: &mut PskSession,
    socket: &UdpSocket,
    send: Option<&[u8]>,
    mut done: impl FnMut(&PskSession, &[Vec<u8>]) -> bool,
) -> Vec<Vec<u8>> {
    let mut received = Vec::new();
    let mut step = match send {
        Some(data) => client.send(data).unwrap(),
        None => client.tick(),
    };
    let deadline = Instant::now() + Duration::from_secs(5);
    let mut buffer = [0u8; 4096];
    while Instant::now() < deadline {
        for datagram in &step.datagrams {
            let _ = socket.send(datagram);
        }
        received.append(&mut step.received);
        if step.closed || done(client, &received) {
            break;
        }
        step = match socket.recv(&mut buffer) {
            Ok(size) => client.receive(&buffer[..size]),
            Err(_) => client.tick(),
        };
    }
    received
}

fn connect(port: u16) -> UdpSocket {
    let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
    socket.connect(("127.0.0.1", port)).unwrap();
    socket
        .set_read_timeout(Some(Duration::from_millis(100)))
        .unwrap();
    socket
}

#[test]
fn openssl_accepts_the_handshake_and_reads_and_writes() {
    if !openssl_has_the_suite() {
        eprintln!("skipped: no openssl with PSK-AES128-CCM8");
        return;
    }
    // Once without and once with the HelloVerifyRequest cookie exchange.
    for extra in [&[][..], &["-listen"][..]] {
        let (mut server, port) = serve("30313233343536373839616263646566", extra);
        std::thread::sleep(Duration::from_millis(300));
        let socket = connect(port);
        let mut client = PskSession::new(b"tester", b"0123456789abcdef").unwrap();
        drive(&mut client, &socket, None, |c, _| c.is_connected());
        assert!(client.is_connected(), "no session with {extra:?}");
        // What the server is given on its own input comes back to us.
        let stdin = server.0.stdin.as_mut().unwrap();
        stdin.write_all(b"from the server\n").unwrap();
        stdin.flush().unwrap();
        let received = drive(&mut client, &socket, Some(b"hello\n"), |_, r| !r.is_empty());
        assert_eq!(received, vec![b"from the server\n".to_vec()], "{extra:?}");
    }
}

#[test]
fn openssl_refuses_a_wrong_key() {
    if !openssl_has_the_suite() {
        eprintln!("skipped: no openssl with PSK-AES128-CCM8");
        return;
    }
    let (_server, port) = serve("30313233343536373839616263646566", &[]);
    std::thread::sleep(Duration::from_millis(300));
    let socket = connect(port);
    let mut client = PskSession::new(b"tester", b"0123456789abcdeX").unwrap();
    drive(&mut client, &socket, None, |c, _| c.is_connected());
    assert!(!client.is_connected());
}
