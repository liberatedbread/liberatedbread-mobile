// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! Receive framing for the catalogue's FrameEnvelope/ShortFrame declaration.
//! Buffers belong to a connection, never the shared parsed-spec cache.

use crate::spec::types::DeviceSpec;

/// One field of a declared layout, as this adapter depends on it. `None`
/// means "not relied on": the spec may say anything there.
struct Expect {
    name: &'static str,
    offset: Option<u64>,
    length: Option<u64>,
    kind: &'static str,
    endianness: Option<&'static str>,
}

const fn expect(
    name: &'static str,
    offset: Option<u64>,
    length: Option<u64>,
    kind: &'static str,
    endianness: Option<&'static str>,
) -> Expect {
    Expect {
        name,
        offset,
        length,
        kind,
        endianness,
    }
}

/// The long frame's fields [`FrameStream`] reads: start byte, the u16 LE
/// payload length at 1, the payload from 5 and a trailing u16 LE checksum.
const LONG_FRAME: &[Expect] = &[
    expect("start", Some(0), Some(1), "uint8", None),
    expect("payload_length", Some(1), Some(2), "uint16", Some("little")),
    expect("payload", Some(5), None, "bytes", None),
    expect("checksum", None, None, "uint16", Some("little")),
];

/// The short frame's fields [`FrameStream`] reads: start byte and the u8
/// data length at 1.
const SHORT_FRAME: &[Expect] = &[
    expect("start", Some(0), Some(1), "uint8", None),
    expect("length", Some(1), Some(1), "uint8", None),
];

/// Whether the spec declares the envelope this adapter implements.
///
/// Keyed on STRUCTURE — the `FrameEnvelope` and `ShortFrame` payload formats
/// and the offsets, widths, types and byte order of the fields the parser
/// reads — never on prose: rewording a description, a parse rule or the
/// `framing.checksum` sentence changes nothing. The vendored Gocycle spec's
/// own `framing.test_vectors` are run through [`FrameStream`] in the tests
/// below, so a spec refresh that changes the envelope fails CI rather than
/// silently switching reassembly off.
pub(crate) fn declared(spec: &DeviceSpec) -> bool {
    let layout = |format: &str, wanted: &[Expect]| {
        spec.payload_formats.get(format).is_some_and(|format| {
            wanted.iter().all(|want| {
                format.fields.iter().any(|field| {
                    let attr = |key: &str| field.extensions.get(key);
                    let number = |key: &str| attr(key).and_then(|v| v.as_u64());
                    field.name == want.name
                        && want
                            .offset
                            .is_none_or(|offset| number("offset") == Some(offset))
                        && want
                            .length
                            .is_none_or(|length| number("length") == Some(length))
                        && attr("type").and_then(|v| v.as_str()) == Some(want.kind)
                        && want.endianness.is_none_or(|endianness| {
                            attr("endianness").and_then(|v| v.as_str()) == Some(endianness)
                        })
                })
            })
        })
    };
    layout("FrameEnvelope", LONG_FRAME) && layout("ShortFrame", SHORT_FRAME)
}

/// The reassembly buffer `char_uuid` (under `service_uuid`, when known)
/// feeds, or `None` when it is not a framed characteristic.
///
/// Only the characteristic whose format describes this envelope's payload
/// participates; unrelated reads and unknown UUIDs never create a buffer.
/// The key carries the DECLARING service, normalized, so a characteristic
/// UUID repeated under two services gets two buffers, and a caller that
/// omits the service shares the buffer of the one that names it.
pub(crate) fn stream_key(
    spec: &DeviceSpec,
    service_uuid: Option<&str>,
    char_uuid: &str,
) -> Option<(String, String)> {
    if !declared(spec) {
        return None;
    }
    let (service, characteristic) =
        spec.find_decodable_characteristic_in(service_uuid, char_uuid)?;
    let framed = characteristic
        .format_match
        .as_ref()
        .is_some_and(|m| m.offset == 3)
        && characteristic.format.as_ref().is_some_and(|fields| {
            !fields.is_empty() && fields.iter().all(|field| field.offset >= 5)
        });
    framed.then(|| {
        (
            crate::protocol::profiles::normalize_uuid(&service.uuid).into_owned(),
            characteristic.uuid.to_ascii_lowercase(),
        )
    })
}

/// Whether `char_uuid` carries this envelope. See [`stream_key`].
pub(crate) fn applies(spec: &DeviceSpec, service_uuid: Option<&str>, char_uuid: &str) -> bool {
    stream_key(spec, service_uuid, char_uuid).is_some()
}

/// Receive-side ceiling on a long frame's declared payload length.
///
/// The spec puts every reply under 150 bytes; its one documented long frame
/// is the 256-byte firmware block, which travels the other way (the write
/// path never goes through here). 1 KiB covers both with room to spare, and
/// keeps a stray 0x40 followed by a garbage length from holding up to 64 KiB
/// of real frames hostage: a length past this is not a frame start, and the
/// scan moves on to the next start byte at once.
const MAX_PAYLOAD: usize = 1024;

/// The most a [`FrameStream`] ever holds: one incomplete long frame.
#[cfg(test)]
const MAX_PENDING: usize = MAX_PAYLOAD + 6;

/// One connection's receive buffer for the envelope [`declared`] describes.
///
/// Holds at most one incomplete frame. Resynchronises the way the spec's
/// parse rules ask: bytes before a start byte are dropped, and a candidate
/// that fails its checksum (or declares an impossible length) gives up only
/// its START byte — the rest is rescanned, since a corrupt or stray header
/// can sit in front of a real frame that has already arrived.
#[derive(Debug, Default)]
pub(crate) struct FrameStream {
    pending: Vec<u8>,
}

impl FrameStream {
    /// Feed one notification's bytes; returns every complete, checksum-valid
    /// long frame they finish, in order. Short frames (ACKs) are validated
    /// and consumed but carry no telemetry, so they are not returned.
    pub(crate) fn push(&mut self, bytes: &[u8]) -> Vec<Vec<u8>> {
        let mut frames = Vec::new();
        for &byte in bytes {
            self.pending.push(byte);
            loop {
                let Some(start) = self.pending.iter().position(|b| matches!(b, 0x40 | 0x21)) else {
                    self.pending.clear();
                    break;
                };
                self.pending.drain(..start);
                let long = self.pending[0] == 0x40;
                let needed = if long {
                    if self.pending.len() < 3 {
                        break;
                    }
                    let payload =
                        usize::from(u16::from_le_bytes([self.pending[1], self.pending[2]]));
                    if payload > MAX_PAYLOAD {
                        self.pending.remove(0);
                        continue;
                    }
                    payload + 7
                } else {
                    if self.pending.len() < 2 {
                        break;
                    }
                    if self.pending[1] > 100 {
                        self.pending.remove(0);
                        continue;
                    }
                    usize::from(self.pending[1]) + 4
                };
                if self.pending.len() < needed {
                    break;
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
                if !valid {
                    // The candidate can contain the next real frame. Retain
                    // its bytes and rescan instead of losing that start byte.
                    self.pending.remove(0);
                    continue;
                }
                if long {
                    frames.push(self.pending[..needed].to_vec());
                }
                self.pending.drain(..needed);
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
        // The largest acceptable candidate is held whole...
        a.push(&[0x40, 0, 4]);
        a.push(&vec![0; MAX_PAYLOAD + 3]);
        assert_eq!(a.pending.len(), MAX_PENDING);
        // ...and once complete and invalid it is rescanned, not kept.
        a.push(&[0]);
        assert!(a.pending.is_empty());
    }

    #[test]
    fn a_stray_start_with_an_oversized_length_does_not_hold_real_frames() {
        let mut stream = FrameStream::default();
        // 0x40 then 0xffff used to park the stream for 65,542 bytes, and the
        // frame right behind it was lost along with the stray header.
        assert_eq!(
            stream.push(&[&[0x40, 0xff, 0xff][..], FRAME].concat()),
            vec![FRAME]
        );
        let over = u16::try_from(MAX_PAYLOAD + 1).unwrap().to_le_bytes();
        assert_eq!(
            stream.push(&[&[0x40, over[0], over[1]][..], FRAME].concat()),
            vec![FRAME]
        );
        assert!(stream.pending.is_empty());
    }

    #[test]
    fn the_buffer_never_exceeds_one_incomplete_frame() {
        let mut stream = FrameStream::default();
        // Every byte a start byte, every length the cap: the worst case.
        for chunk in 0..200 {
            let noise: Vec<u8> = (0..64)
                .map(|i| [0x40, 0x00, 0x04, 0x21][(chunk + i) % 4])
                .collect();
            stream.push(&noise);
            assert!(
                stream.pending.len() <= MAX_PENDING,
                "{}",
                stream.pending.len()
            );
        }
    }

    #[test]
    fn checksum_failure_rescans_a_real_frame_inside_the_candidate() {
        let mut stream = FrameStream::default();
        // A broken outer frame wraps a complete, valid inner one.
        let corrupt = [&[0x40, 8, 0, 0, 0][..], FRAME, &[0xff, 0xff]].concat();
        assert_eq!(stream.push(&corrupt), vec![FRAME]);
        assert!(stream.pending.is_empty());
        // And a corrupt frame followed by a good one split across packets.
        let mut bad = FRAME.to_vec();
        bad[5] ^= 1;
        let both = [bad.as_slice(), FRAME].concat();
        assert!(stream.push(&both[..10]).is_empty());
        assert_eq!(stream.push(&both[10..]), vec![FRAME]);
    }

    /// The structural key, held against the vendored spec: its declared
    /// layout must still be the one [`declared`] recognises, and its own
    /// `framing.test_vectors` must come out of [`FrameStream`] as frames.
    #[test]
    fn the_vendored_gocycle_envelope_is_declared_and_its_test_vectors_frame() {
        let spec = crate::spec::parser::parse_device_spec(include_str!(
            "../../../vendor/protocol-specs/device-specs/devices/gocycle-ebike.yaml"
        ))
        .unwrap();
        assert!(declared(&spec));
        let vectors = spec.extensions["protocol_details"]["framing"]["test_vectors"]
            .as_sequence()
            .expect("framing.test_vectors");
        assert!(!vectors.is_empty());
        for vector in vectors {
            let hex = vector["frame"].as_str().unwrap();
            let bytes: Vec<u8> = hex
                .split_whitespace()
                .map(|b| u8::from_str_radix(b, 16).unwrap())
                .collect();
            let mut stream = FrameStream::default();
            let frames = stream.push(&bytes);
            assert!(stream.pending.is_empty(), "{hex} left bytes pending");
            match bytes[0] {
                0x40 => assert_eq!(frames, vec![bytes.clone()], "{hex}"),
                // A short ACK validates and is consumed, but is no reading.
                _ => assert!(frames.is_empty(), "{hex}"),
            }
        }
    }

    #[test]
    fn rewording_the_prose_does_not_switch_reassembly_off() {
        let yaml = include_str!(
            "../../../vendor/protocol-specs/device-specs/devices/gocycle-ebike.yaml"
        )
        .replace(
            "uint16 LE, sum of all bytes after the start byte through the end of the payload, modulo 65536",
            "16-bit little-endian additive checksum",
        );
        assert!(!yaml.contains("modulo 65536\""), "the checksum prose moved");
        let spec = crate::spec::parser::parse_device_spec(&yaml).unwrap();
        assert!(declared(&spec));
        // Structure does: a big-endian length is not this envelope.
        let yaml = yaml.replace(
            "{name: \"payload_length\", offset: 1, length: 2, type: \"uint16\", endianness: \"little\"",
            "{name: \"payload_length\", offset: 1, length: 2, type: \"uint16\", endianness: \"big\"",
        );
        assert!(!declared(
            &crate::spec::parser::parse_device_spec(&yaml).unwrap()
        ));
    }
}
