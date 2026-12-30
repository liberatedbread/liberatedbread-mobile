// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Discovery replies that are a struct of bytes rather than text.
//!
//! A spec names their fields as `binary:<name>` and gives the offsets in its
//! own words, so each kind of reply is written out in Rust. A reply is known
//! by its shape, not by who it was asked of: a datagram none of these is
//! identifies nothing, and nothing is made up for it.

use std::collections::BTreeMap;

/// The fields of whichever known reply `datagram` is.
pub fn fields(datagram: &[u8]) -> Option<BTreeMap<String, String>> {
    super::gmg::discovery_fields(datagram)
        .or_else(|| slingbox(datagram))
        .or_else(|| super::bgh::discovery_fields(datagram))
        .or_else(|| super::pppp::discovery_fields(datagram))
}

const SLINGBOX_LENGTH: usize = 124;

/// A Slingbox: a message header (type 0x0101, id 2, 92 bytes to follow), then
/// among other things the box's id and its name in UTF-16.
fn slingbox(datagram: &[u8]) -> Option<BTreeMap<String, String>> {
    let word = |at: usize| u16::from_le_bytes([datagram[at], datagram[at + 1]]);
    if datagram.len() != SLINGBOX_LENGTH || (word(0), word(4), word(16)) != (0x0101, 2, 92) {
        return None;
    }
    let id: String = datagram[40..56]
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    if id.bytes().all(|b| b == b'0') {
        return None;
    }
    let name: Vec<u16> = datagram[56..120]
        .as_chunks::<2>()
        .0
        .iter()
        .map(|pair| u16::from_le_bytes(*pair))
        .take_while(|unit| *unit != 0)
        .collect();
    let mut fields = BTreeMap::from([
        ("finder_id".to_string(), id),
        ("message_id".to_string(), "2".to_string()),
    ]);
    if let Some(name) = String::from_utf16(&name).ok().filter(|n| !n.is_empty()) {
        fields.insert("box_name".to_string(), name);
    }
    Some(fields)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Laid out as the spec's invented example: id a0a1..af, named "Den".
    fn reply() -> Vec<u8> {
        let mut reply = vec![0; SLINGBOX_LENGTH];
        reply[..2].copy_from_slice(&[1, 1]);
        reply[4] = 2;
        reply[16] = 92;
        reply[38..40].copy_from_slice(&[0, 0x11]);
        for (at, byte) in reply[40..56].iter_mut().enumerate() {
            *byte = 0xA0 + at as u8;
        }
        reply[56..62].copy_from_slice(&[0x44, 0, 0x65, 0, 0x6E, 0]);
        reply[120..122].copy_from_slice(&[0x51, 0x14]);
        reply
    }

    #[test]
    fn a_slingbox_gives_its_id_and_name() {
        let found = fields(&reply()).unwrap();
        assert_eq!(found["finder_id"], "a0a1a2a3a4a5a6a7a8a9aaabacadaeaf");
        assert_eq!(found["box_name"], "Den");
    }

    #[test]
    fn nothing_is_made_of_a_stray_datagram() {
        let mut probe = [0; 32];
        probe[..6].copy_from_slice(&[1, 1, 0, 0, 2, 0]);
        let mut other = reply();
        other[4] = 3;
        for stray in [&probe[..], &other, &reply()[..123], b"UL!", b""] {
            assert!(fields(stray).is_none());
        }
    }
}
