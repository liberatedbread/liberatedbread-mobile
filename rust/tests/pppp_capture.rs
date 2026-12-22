// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! `examples/pppp_capture.rs`, on a conversation made up for it. The header
//! here is invented, as the E1's is not known.

use liberated_bread_core::protocol::pppp::{DeviceId, Packet, PORT};

#[path = "../examples/pppp_capture/describe.rs"]
mod describe;
#[path = "../examples/pppp_capture/pcap.rs"]
mod pcap;

const ID: &str = "SECRET-987654-IDENT";
const APP: ([u8; 4], u16) = ([192, 168, 77, 10], 50123);
const DEVICE: ([u8; 4], u16) = ([192, 168, 77, 20], 20456);

type Sent = (([u8; 4], u16), ([u8; 4], u16), Vec<u8>);

/// 14 bytes in front of `body`, its length the last four.
fn message(kind: u16, body: &[u8]) -> Vec<u8> {
    let mut out = b"XZYH".to_vec();
    out.extend(kind.to_le_bytes());
    out.extend([0, 0, 0, 7]);
    out.extend((body.len() as u32).to_le_bytes());
    out.extend(body);
    out
}

/// A stream as datagrams of 20 bytes.
fn pieces(channel: u8, stream: &[u8]) -> Vec<Vec<u8>> {
    stream
        .chunks(20)
        .zip(0..)
        .map(|(bytes, index)| {
            let bytes = bytes.to_vec();
            Packet::Data {
                channel,
                index,
                bytes,
            }
            .encode()
        })
        .collect()
}

fn conversation() -> Vec<Sent> {
    let id: DeviceId = ID.parse().unwrap();
    let key = "04".to_string() + &"ab".repeat(64);
    let hello = format!(r#"{{"type":"handshake","publicKey":"{key}","SN12345678":"SECRET"}}"#);
    let command: Vec<u8> = [
        message(3, hello.as_bytes()),
        // The same first block and then others, as under one IV.
        message(4, &[[1; 16], [2; 16]].concat()),
        message(4, &[1; 16]),
        message(4, &[[1; 16], [3; 16], [4; 16]].concat()),
    ]
    .concat();
    let status = message(
        5,
        br#"{"commandType":1000,"state":0,"userId":4242424242,"name":"SECRET"}"#,
    );
    let mut file = vec![0xAA, 0xBB, 1, 0, 14, 0, 0, 0];
    file.extend(br#"{"name":"SEC"}"#);
    file.extend([0xAA, 0xBB, 2, 0, 0, 0, 0, 0]);

    let mut from_app = pieces(0, &command);
    // As networks do.
    from_app.swap(1, 2);
    from_app.insert(4, from_app[3].clone());
    let mut sent: Vec<Sent> = vec![
        (APP, ([255; 4], PORT), Packet::LanSearch.encode()),
        (DEVICE, APP, Packet::Punch(id.clone()).encode()),
        (APP, DEVICE, Packet::Ready(id.clone()).encode()),
        (DEVICE, APP, Packet::Ready(id).encode()),
        // Someone else's business, that begins alike.
        (
            ([10, 0, 0, 1], 9),
            ([10, 0, 0, 2], 9),
            vec![0xF1, 0x99, 0, 0],
        ),
    ];
    sent.extend(from_app.into_iter().map(|d| (APP, DEVICE, d)));
    sent.extend(pieces(2, &status).into_iter().map(|d| (DEVICE, APP, d)));
    sent.extend(pieces(4, &file).into_iter().map(|d| (APP, DEVICE, d)));
    sent
}

/// `sent` in an Ethernet frame, padded as a short one is.
fn frame((from, to, bytes): &Sent) -> Vec<u8> {
    let mut out = vec![0; 12];
    out.extend([0x08, 0x00, 0x45, 0]);
    out.extend((bytes.len() as u16 + 28).to_be_bytes());
    out.extend([0, 0, 0, 0, 64, 17, 0, 0]);
    out.extend(from.0);
    out.extend(to.0);
    out.extend(from.1.to_be_bytes());
    out.extend(to.1.to_be_bytes());
    out.extend((bytes.len() as u16 + 8).to_be_bytes());
    out.extend([0, 0]);
    out.extend(bytes);
    out.resize(out.len().max(60), 0);
    out
}

fn pcap_of(sent: &[Sent]) -> Vec<u8> {
    let mut out = vec![0xD4, 0xC3, 0xB2, 0xA1];
    out.extend([0; 16]);
    out.extend(1u32.to_le_bytes());
    for frame in sent.iter().map(frame) {
        out.extend([0; 8]);
        out.extend((frame.len() as u32).to_le_bytes());
        out.extend((frame.len() as u32).to_le_bytes());
        out.extend(frame);
    }
    out
}

fn pcapng_of(sent: &[Sent]) -> Vec<u8> {
    fn block(kind: u32, body: &[u8]) -> Vec<u8> {
        let mut body = body.to_vec();
        body.resize(body.len().next_multiple_of(4), 0);
        let length = (body.len() as u32 + 12).to_le_bytes();
        [&kind.to_le_bytes()[..], &length, &body, &length].concat()
    }
    let section = [
        &0x1A2B_3C4D_u32.to_le_bytes()[..],
        &[1, 0, 0, 0],
        &[0xFF; 8],
    ]
    .concat();
    let mut out = block(0x0A0D_0D0A, &section);
    out.extend(block(1, &[1, 0, 0, 0, 0, 0, 0, 0]));
    for frame in sent.iter().map(frame) {
        let length = (frame.len() as u32).to_le_bytes();
        out.extend(block(6, &[&[0; 12][..], &length, &length, &frame].concat()));
    }
    out
}

fn described(file: &[u8]) -> String {
    describe::describe(&pcap::datagrams(file).expect("a capture"))
}

#[test]
fn both_kinds_of_file_hold_the_same_datagrams() {
    let sent = conversation();
    let (old, new) = (pcap_of(&sent), pcapng_of(&sent));
    let datagrams = pcap::datagrams(&old).unwrap();
    assert_eq!(datagrams.len(), sent.len());
    for (read, (from, to, bytes)) in datagrams.iter().zip(&sent) {
        assert_eq!((read.from.ip().octets(), read.from.port()), *from);
        assert_eq!((read.to.ip().octets(), read.to.port()), *to);
        assert_eq!(read.bytes, bytes);
    }
    assert_eq!(datagrams, pcap::datagrams(&new).unwrap());
    assert!(pcap::datagrams(b"GIF89a").is_none());
}

#[test]
fn the_bytes_a_client_needs_come_out() {
    let text = described(&pcapng_of(&conversation()));
    for expected in [
        "1 x app: search, to port 32108",
        "1 x device: found, as an id of 6 + 6 + 5 characters",
        "14 bytes long. The length of what follows it is at byte 10, 4 bytes little-endian.",
        "app, channel 0\n  58 5a 59 48 03 00 00 00 00 07 ",
        r#"{type: "handshake", publicKey: 130 hex digits, (a name): 6 letters and digits}"#,
        "Of 3 that cannot be read, 3 are a multiple of 16 bytes long.",
        "first blocks among them: 1.",
        "{commandType: 1000, state: 0, userId: number, name: 6 letters and digits}",
        "app, channel 4\n  aa bb 01 00 0e 00 00 00 + 14 bytes: {name: 3 letters and digits}\n  \
         aa bb 02 00 00 00 00 00 + 0 bytes",
    ] {
        assert!(text.contains(expected), "{expected}\nis not in\n{text}");
    }
    assert!(!text.contains("0x99"), "{text}");
}

#[test]
fn and_nothing_private_does() {
    let text = described(&pcap_of(&conversation()));
    for private in [
        "SECRET", "987654", "IDENT", "12345678", "4242", "abab", "192.168",
    ] {
        assert!(!text.contains(private), "{private} is in\n{text}");
    }
}

#[test]
fn a_piece_that_was_not_captured_is_a_gap_and_not_the_end() {
    let mut sent = conversation();
    let lost = sent.len() - 9;
    sent.remove(lost);
    let text = described(&pcap_of(&sent));
    assert!(text.contains("(1 pieces missing"), "{text}");
}

#[test]
fn scrambled_datagrams_are_said_to_be() {
    let sent = vec![(APP, ([255; 4], 32100), vec![0x2C, 0xBA, 0x5F, 0x5D])];
    let text = described(&pcap_of(&sent));
    assert!(text.contains("went to these ports: {32100}"), "{text}");
}

#[test]
fn a_file_cut_short_anywhere_is_read_as_far_as_it_goes() {
    let sent = conversation();
    for whole in [pcap_of(&sent), pcapng_of(&sent)] {
        for length in (24..whole.len()).step_by(7) {
            described(&whole[..length]);
        }
    }
}
