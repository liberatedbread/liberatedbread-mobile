// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! Receive framing for the catalogue's FrameEnvelope/ShortFrame declaration.
//! Buffers belong to a connection, never the shared parsed-spec cache.

use crate::spec::types::DeviceSpec;

/// This adapter implements this declared envelope, not arbitrary prose in a
/// framing block. Other protocols keep their existing notification semantics.
pub(crate) fn declared(spec: &DeviceSpec) -> bool {
    let Some(envelope) = spec.payload_formats.get("FrameEnvelope") else {
        return false;
    };
    spec.payload_formats.contains_key("ShortFrame")
        && envelope.fields.iter().any(|field| field.name == "payload_length"
            && field.extensions.get("offset").and_then(|v| v.as_u64()) == Some(1)
            && field.extensions.get("length").and_then(|v| v.as_u64()) == Some(2))
        && spec.extensions.get("protocol_details")
            .and_then(|v| v.get("framing"))
            .and_then(|v| v.get("checksum"))
            .and_then(|v| v.as_str()) == Some("uint16 LE, sum of all bytes after the start byte through the end of the payload, modulo 65536")
}

/// Only the characteristic whose format describes this envelope participates;
/// unrelated reads and unknown UUIDs must not create stream buffers.
pub(crate) fn applies(spec: &DeviceSpec, char_uuid: &str) -> bool {
    declared(spec)
        && spec
            .find_decodable_characteristic(char_uuid)
            .is_some_and(|(_, characteristic)| {
                characteristic
                    .format_match
                    .as_ref()
                    .is_some_and(|m| m.offset == 3)
                    && characteristic.format.as_ref().is_some_and(|fields| {
                        !fields.is_empty() && fields.iter().all(|field| field.offset >= 5)
                    })
            })
}

/// At most one incomplete frame: a u16 payload length plus seven envelope
/// bytes. Input is consumed incrementally, including arbitrarily long noise.
#[derive(Debug, Default)]
pub(crate) struct FrameStream {
    pending: Vec<u8>,
}

impl FrameStream {
    pub(crate) fn push(&mut self, bytes: &[u8]) -> Vec<Vec<u8>> {
        let mut frames = Vec::new();
        for &byte in bytes {
            if self.pending.is_empty() && !matches!(byte, 0x40 | 0x21) {
                continue;
            }
            self.pending.push(byte);
            let long = self.pending[0] == 0x40;
            let needed = if long {
                if self.pending.len() < 3 {
                    continue;
                }
                usize::from(u16::from_le_bytes([self.pending[1], self.pending[2]])) + 7
            } else {
                if self.pending.len() < 2 {
                    continue;
                }
                if self.pending[1] > 100 {
                    self.pending.clear();
                    continue;
                }
                usize::from(self.pending[1]) + 4
            };
            if self.pending.len() < needed {
                continue;
            }
            let checksum_at = needed - if long { 2 } else { 1 };
            let sum = self.pending[1..checksum_at]
                .iter()
                .fold(0u16, |sum, &byte| sum.wrapping_add(u16::from(byte)));
            let valid = if long {
                sum == u16::from_le_bytes([
                    self.pending[checksum_at],
                    self.pending[checksum_at + 1],
                ])
            } else {
                sum as u8 == self.pending[checksum_at]
            };
            if valid && long {
                frames.push(std::mem::take(&mut self.pending));
            } else {
                // Short ACKs carry no telemetry. Invalid frames are discarded
                // whole, exactly as the declared parse rule requires.
                self.pending.clear();
            }
        }
        frames
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const FRAME: &[u8] = &[0x40, 1, 0, 0x35, 0xa0, 4, 0xda, 0];
    #[test]
    fn every_split_and_concatenation_preserves_frames() {
        for split in 1..FRAME.len() {
            let mut stream = FrameStream::default();
            assert!(stream.push(&FRAME[..split]).is_empty());
            assert_eq!(stream.push(&FRAME[split..]), vec![FRAME]);
        }
        let mut stream = FrameStream::default();
        assert_eq!(stream.push(&[FRAME, FRAME].concat()), vec![FRAME, FRAME]);
    }
    #[test]
    fn noise_corruption_and_short_acks_do_not_become_telemetry() {
        let mut bad = FRAME.to_vec();
        bad[6] ^= 1;
        let mut stream = FrameStream::default();
        let input = [
            vec![0xff; 100_000],
            vec![0x21, 101],
            bad,
            vec![0x21, 2, 1, 0x3c, 0x10, 0x4f],
            FRAME.to_vec(),
        ]
        .concat();
        assert_eq!(stream.push(&input), vec![FRAME]);
        assert!(stream.pending.is_empty());
    }
    #[test]
    fn incomplete_frame_is_bounded_and_sessions_are_independent() {
        let mut a = FrameStream::default();
        let mut b = FrameStream::default();
        assert!(a.push(&FRAME[..4]).is_empty());
        assert!(b.push(&FRAME[4..]).is_empty());
        assert_eq!(a.push(&FRAME[4..]), vec![FRAME]);
        a.push(&[0x40, 0xff, 0xff]);
        a.push(&vec![0; 65_538]);
        assert_eq!(a.pending.len(), 65_541);
        a.push(&[0]);
        assert!(a.pending.is_empty());
    }
}
