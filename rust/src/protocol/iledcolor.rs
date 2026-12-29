// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! iLEDColor panels (DreamPanel v3, the current LEDs 2 RAVE 4 Dream Skins):
//! pictures and looping animations
//! (`vendor/protocol-specs/device-specs/devices/iledcolor-led-panel.yaml`).
//!
//! Every packet, both ways, is one frame:
//!
//! ```text
//!   54 | handle | length u16 (payload + 2) | payload | byte sum u16
//! ```
//!
//! and showing something is one conversation, all integers big-endian:
//!
//! ```text
//!   A951  0D  00                                   Connect
//!   A951  0F  password(6)                          1 right, 2 wrong, 3 none set
//!   A951  06  crc32c(item) | body length u32 | 000000      1 go on, 3 have it
//!   A952  00  sequence u32 | length u16 | up to 492 bytes  1 go on
//!   A952  01  01                                   1 stored
//!
//!   body = crc32c(item) | 01 000000 | 16 zero bytes | item
//!   item = header(22) | RGB888 frames, row-major | u16 rate per frame
//! ```
//!
//! A still is item type 1 with one frame and no rates; an animation is type 2.
//!
//! WHERE THE SPEC DISAGREES WITH ITS SOURCES. It cites the vendor's published
//! plugin (`led_bt_jl_ota` on pub.dev) and `iledcolor-rs`. In both, a still's
//! item header is the animation's 22 bytes, and this module follows them (the
//! layouts were read there; no code was taken). The spec's still example, from
//! a run on a real panel, lists ten u16 fields: 20 bytes, which read this way
//! would put the brightness byte at zero.
//!
//! The rate is in whole frames per second, so a frame lasts a second at most.
//! Playback speed has not been measured on hardware.

use super::image_upload::{check_payload, image_feature, is_writable, validate_rgb_canvas};
use super::{EncodedFrame, EncodedWrite, ManufacturerRecord, ReplyField, ReplyWait};
use crate::error::ProtocolError;
use crate::spec::types::{Characteristic, CharacteristicProperty, DeviceSpec};

/// The handler name [`bind_handler`] gives a spec that declares this service.
pub const HANDLER_NAME: &str = "iledcolor";

const CMD_CONNECT: &str = "connect";
const CMD_TEST_PASSWORD: &str = "test_pass_default";
const CMD_END: &str = "end_stream";

const MARKER: u8 = 0x54;
const HANDLE_CONTINUE: u8 = 0x00;
const HANDLE_END: u8 = 0x01;
const HANDLE_START: u8 = 0x06;
const HANDLE_CONNECT: u8 = 0x0D;
const HANDLE_TEST_PASSWORD: u8 = 0x0F;

const STATUS_OK: u8 = 0x01;
const STATUS_WRONG_PASSWORD: u8 = 0x02;
/// The panel keeps programmes across connections and knows them by CRC.
const STATUS_ALREADY_STORED: u8 = 0x03;

const FORMAT: &str = "rgb888";
const ITEM_STILL: u8 = 1;
const ITEM_ANIMATION: u8 = 2;
/// How long a still stays before the (one-item) programme repeats, as sniffed
/// from the vendor's app.
const STILL_STAY: u8 = 50;
const FULL_LIGHT: u8 = 100;

/// Data bytes per chunk at the largest MTU, as captured.
const CHUNK: usize = 492;
/// `54 00 | length | sequence | chunk length` before the data and the sum after.
const CHUNK_OVERHEAD: usize = 12;
/// The vendor keeps each chunk packet 13 bytes under the MTU, which is 10
/// under what a write can carry.
const WRITE_MARGIN: usize = 10;

const INTER_WRITE_DELAY_MS: u32 = 10;
const REPLY_TIMEOUT_MS: u32 = 8_000;

struct Channels<'a> {
    command: &'a Characteristic,
    data: &'a Characteristic,
    notify: &'a Characteristic,
    /// The packet that ends an upload.
    end: Vec<u8>,
}

/// Adopt a spec that declares this service: an RGB888 `image_upload` beside
/// the three session commands in this protocol's own frames. One that already
/// names an encoder this build has keeps it; any other name is only a label
/// the spec gives this same service.
pub fn bind_handler(spec: &mut DeviceSpec) {
    if super::image_upload_handler_of(spec).is_none()
        && image_feature(spec).and_then(|f| f.format.as_deref()) == Some(FORMAT)
        && resolve_channels(spec).is_ok()
    {
        spec.protocol_handler = Some(HANDLER_NAME.to_string());
    }
}

/// The fixed bytes of `name`, when they are a frame under `handle`.
fn fixed_frame(c: &Characteristic, name: &str, handle: u8) -> Option<Vec<u8>> {
    let bytes = c.commands.as_ref()?.get(name)?.value.clone()?;
    bytes.starts_with(&[MARKER, handle]).then_some(bytes)
}

fn resolve_channels(spec: &DeviceSpec) -> Result<Channels<'_>, ProtocolError> {
    spec.services
        .iter()
        .find_map(|s| {
            let command = s.characteristics.iter().find(|c| {
                is_writable(c)
                    && fixed_frame(c, CMD_CONNECT, HANDLE_CONNECT).is_some()
                    && fixed_frame(c, CMD_TEST_PASSWORD, HANDLE_TEST_PASSWORD).is_some()
            })?;
            let data = s
                .characteristics
                .iter()
                .find(|c| is_writable(c) && !c.uuid.eq_ignore_ascii_case(&command.uuid))?;
            let notify = s
                .characteristics
                .iter()
                .find(|c| c.properties.contains(&CharacteristicProperty::Notify))?;
            // It goes out on the data one, wherever the spec declares it.
            let end = [data, command]
                .iter()
                .find_map(|c| fixed_frame(c, CMD_END, HANDLE_END))?;
            Some(Channels {
                command,
                data,
                notify,
                end,
            })
        })
        .ok_or_else(|| ProtocolError::ImageUploadUnsupported {
            reason: "the spec declares no iLEDColor command, data and notify characteristics"
                .to_string(),
        })
}

/// One frame. `payload` is never longer than a chunk, so its length fits.
fn packet(handle: u8, payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(payload.len() + 6);
    out.extend_from_slice(&[MARKER, handle]);
    out.extend_from_slice(&((payload.len() + 2) as u16).to_be_bytes());
    out.extend_from_slice(payload);
    let sum = out.iter().fold(0u16, |sum, b| sum.wrapping_add(*b as u16));
    out.extend_from_slice(&sum.to_be_bytes());
    out
}

/// CRC-32C (Castagnoli), reflected.
fn crc32c(bytes: &[u8]) -> u32 {
    !bytes.iter().fold(u32::MAX, |crc, b| {
        (0..8).fold(crc ^ *b as u32, |crc, _| {
            (crc >> 1) ^ if crc & 1 == 1 { 0x82F6_3B78 } else { 0 }
        })
    })
}

fn too_large(reason: String) -> ProtocolError {
    ProtocolError::ImageDimensionsInvalid { reason }
}

fn item_header(
    kind: u8,
    width: u32,
    height: u32,
    frames: usize,
    speed: u8,
    stay: u8,
) -> Result<Vec<u8>, ProtocolError> {
    let (Ok(w), Ok(h)) = (u16::try_from(width), u16::try_from(height)) else {
        return Err(too_large(format!(
            "{width}x{height} is larger than the panel can address"
        )));
    };
    let count = u16::try_from(frames).map_err(|_| {
        too_large(format!(
            "{frames} frames is more than the panel can count (65535)"
        ))
    })?;
    let mut out = vec![0; 4]; // left, top
    out.extend_from_slice(&w.to_be_bytes());
    out.extend_from_slice(&h.to_be_bytes());
    out.extend_from_slice(&[0, 0, 0, kind]);
    out.extend_from_slice(&count.to_be_bytes());
    // Effect and border: none.
    out.extend_from_slice(&[0, speed, stay, 0, FULL_LIGHT, 0, 0, 0]);
    Ok(out)
}

/// The one-item programme around `item`.
fn body(item: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(24 + item.len());
    out.extend_from_slice(&crc32c(item).to_be_bytes());
    out.extend_from_slice(&[1, 0, 0, 0]);
    // Where each of up to four partitions starts; the only one starts at 0.
    out.extend_from_slice(&[0; 16]);
    out.extend_from_slice(item);
    out
}

fn start_packet(crc: [u8; 4], length: u32) -> Vec<u8> {
    let mut payload = crc.to_vec();
    payload.extend_from_slice(&length.to_be_bytes());
    payload.extend_from_slice(&[0, 0, 0]);
    packet(HANDLE_START, &payload)
}

/// The conversation that stores `item` and shows it.
fn transfer(
    spec: &DeviceSpec,
    item: &[u8],
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    check_payload(max_payload_per_write)?;
    let channels = resolve_channels(spec)?;
    // The panel takes a chunk as one write, so a link that cannot carry a
    // useful one has to be renegotiated rather than sliced for.
    let chunk = max_payload_per_write
        .saturating_sub(WRITE_MARGIN + CHUNK_OVERHEAD)
        .min(CHUNK);
    if chunk == 0 {
        return Err(too_large(format!(
            "a {max_payload_per_write}-byte Bluetooth write is too small for this panel; \
             raise the ATT MTU"
        )));
    }
    let body = body(item);
    let length = u32::try_from(body.len())
        .map_err(|_| too_large("the picture is too large for the panel".to_string()))?;

    let mut plan = EncodedFrame {
        packets: 1,
        inter_write_delay_ms: INTER_WRITE_DELAY_MS,
        finished_reply: Some(vec![MARKER, HANDLE_START, 0, 3, STATUS_ALREADY_STORED]),
        ..Default::default()
    };
    let mut send = |to: &Characteristic, bytes, handle, status: Option<usize>, errors| {
        plan.writes.push(EncodedWrite {
            characteristic_uuid: to.uuid.clone(),
            bytes,
        });
        plan.reply_waits.push(ReplyWait {
            after_write: plan.writes.len() - 1,
            characteristic_uuid: channels.notify.uuid.clone(),
            expect_prefix: vec![MARKER, handle],
            must_carry: status.map(|offset| ReplyField {
                offset,
                bytes: vec![STATUS_OK],
            }),
            error_prefixes: errors,
            timeout_ms: REPLY_TIMEOUT_MS,
        });
    };
    let fixed = |name: &str, handle: u8| {
        fixed_frame(channels.command, name, handle).ok_or_else(|| ProtocolError::CommandNotFound {
            uuid: channels.command.uuid.clone(),
            command: name.to_string(),
        })
    };

    let connect = fixed(CMD_CONNECT, HANDLE_CONNECT)?;
    send(channels.command, connect, HANDLE_CONNECT, None, vec![]);
    // 1 and 3 both let us in; only 2 is a panel its owner has locked.
    send(
        channels.command,
        fixed(CMD_TEST_PASSWORD, HANDLE_TEST_PASSWORD)?,
        HANDLE_TEST_PASSWORD,
        None,
        vec![vec![
            MARKER,
            HANDLE_TEST_PASSWORD,
            0,
            3,
            STATUS_WRONG_PASSWORD,
        ]],
    );
    let crc = crc32c(item).to_be_bytes();
    let start = start_packet(crc, length);
    send(channels.command, start, HANDLE_START, Some(4), vec![]);
    for (sequence, data) in body.chunks(chunk).enumerate() {
        let mut payload = Vec::with_capacity(6 + data.len());
        payload.extend_from_slice(&(sequence as u32).to_be_bytes());
        payload.extend_from_slice(&(data.len() as u16).to_be_bytes());
        payload.extend_from_slice(data);
        let bytes = packet(HANDLE_CONTINUE, &payload);
        send(channels.data, bytes, HANDLE_CONTINUE, Some(8), vec![]);
    }
    send(
        channels.data,
        channels.end.clone(),
        HANDLE_END,
        Some(4),
        vec![],
    );
    Ok(plan)
}

/// [`super::FrameEncoder`] for iLEDColor panels: one picture.
pub fn encode_image(
    spec: &DeviceSpec,
    rgb: &[u8],
    width: u32,
    height: u32,
    _frame_index: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    validate_rgb_canvas(spec, rgb, width, height)?;
    let mut item = item_header(ITEM_STILL, width, height, 1, 1, STILL_STAY)?;
    item.extend_from_slice(rgb);
    transfer(spec, &item, max_payload_per_write)
}

/// Whole frames per second nearest to `delay_ms` apiece, within a byte.
fn frames_per_second(delay_ms: u32) -> u8 {
    let delay = delay_ms.max(1);
    ((1000 + delay / 2) / delay).clamp(1, u8::MAX as u32) as u8
}

fn animation_item(
    frames: &[&[u8]],
    width: u32,
    height: u32,
    delay_ms: u32,
) -> Result<Vec<u8>, ProtocolError> {
    let rate = frames_per_second(delay_ms);
    // The vendor's app writes its rate into the header's speed and stay bytes
    // as well as after the frames.
    let mut item = item_header(ITEM_ANIMATION, width, height, frames.len(), rate, rate)?;
    for rgb in frames {
        item.extend_from_slice(rgb);
    }
    for _ in frames {
        item.extend_from_slice(&[0, rate]);
    }
    Ok(item)
}

/// [`super::AnimationEncoder`]: frames the panel then loops by itself.
pub fn encode_animation(
    spec: &DeviceSpec,
    frames: &[&[u8]],
    width: u32,
    height: u32,
    delay_ms: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    if frames.is_empty() {
        return Err(too_large("an animation needs at least one frame".into()));
    }
    for rgb in frames {
        validate_rgb_canvas(spec, rgb, width, height)?;
    }
    let item = animation_item(frames, width, height, delay_ms)?;
    transfer(spec, &item, max_payload_per_write)
}

/// The company id the advertisement's first two bytes read as.
const COMPANY_ID: u16 = 0x5401;

/// A panel's size, out of its advertisement: height then width, two bytes
/// each. The spec's `resolution_advertisement` can only point at one byte of
/// either, which reads a panel wider than 255 as a narrower one.
pub fn advertised_size(records: &[ManufacturerRecord]) -> Option<(u32, u32)> {
    records
        .iter()
        .filter(|(company, _)| *company == COMPANY_ID)
        .find_map(|(_, value)| {
            let [height, width] = [3, 5].map(|at| {
                let field = value.get(at..at + 2)?;
                Some(u16::from_be_bytes([field[0], field[1]]) as u32)
            });
            let (width, height) = (width?, height?);
            (width > 0 && height > 0).then_some((width, height))
        })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    fn hex(text: &str) -> Vec<u8> {
        let digits: String = text.split_whitespace().collect();
        (0..digits.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&digits[i..i + 2], 16).unwrap())
            .collect()
    }

    const SPEC: &str = r#"
device:
  name: "Panel"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "ble"
features:
  - { type: "image_upload", format: "rgb888" }
services:
  - uuid: "0000a950-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000a951-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write_without_response"]
        commands:
          connect: { description: "", value: [0x54, 0x0D, 0, 3, 0, 0, 0x64] }
          test_pass_default: { description: "", value: [0x54, 0x0F, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0x6B] }
          end_stream: { description: "", value: [0x54, 0x01, 0, 3, 1, 0, 0x59] }
      - uuid: "0000a952-0000-1000-8000-00805f9b34fb"
        name: "Data"
        properties: ["write_without_response"]
      - uuid: "0000a953-0000-1000-8000-00805f9b34fb"
        name: "Notify"
        properties: ["notify"]
"#;

    fn spec() -> DeviceSpec {
        parse_device_spec(SPEC).unwrap()
    }

    /// The payloads of the data packets, joined.
    fn sent_body(plan: &EncodedFrame) -> Vec<u8> {
        plan.writes
            .iter()
            .filter(|w| w.bytes[1] == HANDLE_CONTINUE)
            .flat_map(|w| w.bytes[10..w.bytes.len() - 2].to_vec())
            .collect()
    }

    #[test]
    fn frames_match_the_captured_ones() {
        assert_eq!(packet(HANDLE_CONNECT, &[0]), hex("54 0d 00 03 00 00 64"));
        assert_eq!(packet(HANDLE_END, &[1]), hex("54 01 00 03 01 00 59"));
        assert_eq!(
            packet(HANDLE_TEST_PASSWORD, &[0; 6]),
            hex("54 0f 00 08 00 00 00 00 00 00 00 6b")
        );
        // The spec's StartStream example, its CRC and length taken as given.
        assert_eq!(
            start_packet([0xB8, 0xA8, 0xBD, 0x77], 0x484C),
            hex("54 06 00 0d b8 a8 bd 77 00 00 48 4c 00 00 00 03 8f")
        );
        assert_eq!(crc32c(b"123456789"), 0xE306_9283);
    }

    #[test]
    fn an_animation_matches_the_layout_that_played() {
        let frame = vec![7u8; 32 * 64 * 3];
        let item = animation_item(&[&frame, &frame, &frame], 32, 64, 1000).unwrap();
        assert_eq!(
            item[..22],
            hex("00000000002000400000000200030001010064000000")
        );
        assert!(item.ends_with(&hex("000100010001")));
        assert_eq!(item.len(), 18_460);
        let body = body(&item);
        assert_eq!(body.len(), 18_484);
        assert_eq!(body[..4], crc32c(&item).to_be_bytes());
        assert_eq!(body[4..8], hex("01000000"));
        assert_eq!(body[8..24], [0; 16]);
        assert_eq!(body.chunks(CHUNK).count(), 38);
    }

    #[test]
    fn a_picture_goes_out_as_one_acknowledged_conversation() {
        let rgb: Vec<u8> = (0..32 * 64 * 3).map(|i| i as u8).collect();
        // MTU 517, uncapped: the chunk size the panel was seen to take.
        let plan = encode_image(&spec(), &rgb, 32, 64, 0, 514).unwrap();
        let handles: Vec<u8> = plan.writes.iter().map(|w| w.bytes[1]).collect();
        assert_eq!(handles[..3], [0x0D, 0x0F, 0x06]);
        assert_eq!(handles.last(), Some(&0x01));
        assert_eq!(plan.writes.len(), 3 + 13 + 1);
        assert_eq!(plan.writes[3].bytes.len(), 504);
        assert_eq!(plan.writes[3].bytes[..10], hex("54 00 01 f4 00000000 01ec"));
        assert_eq!(plan.writes[4].bytes[4..8], hex("00000001"));
        for write in &plan.writes {
            let (framed, sum) = write.bytes.split_at(write.bytes.len() - 2);
            let expected: u32 = framed.iter().map(|b| *b as u32).sum();
            assert_eq!(sum, (expected as u16).to_be_bytes());
            let on_command = matches!(write.bytes[1], 0x0D | 0x0F | 0x06);
            assert_eq!(write.characteristic_uuid.contains("a951"), on_command);
        }

        let body = sent_body(&plan);
        let start = &plan.writes[2].bytes;
        assert_eq!(start[4..8], body[..4], "the item's CRC names the programme");
        assert_eq!(start[8..12], (body.len() as u32).to_be_bytes());
        // As sniffed from the app (iledcolor-rs, docs/ouppy.md).
        assert_eq!(
            body[24..46],
            hex("0000 0000 0020 0040 0000 0001 0001 0001 32 00 64 000000")
        );
        assert_eq!(body[46..], rgb);

        // Every write is answered before the next, on the notify channel.
        assert_eq!(plan.reply_waits.len(), plan.writes.len());
        for (i, wait) in plan.reply_waits.iter().enumerate() {
            assert_eq!(wait.after_write, i);
            assert!(wait.characteristic_uuid.contains("a953"));
            assert_eq!(wait.expect_prefix, [0x54, handles[i]]);
        }
        // The captured replies, against what the plan looks for.
        let status = |i: usize| plan.reply_waits[i].must_carry.as_ref().unwrap();
        for (i, reply) in [
            (2, "54 06 00 03 01 00 5e"),
            (3, "54 00 00 05 00 00 00 00 01 00 5a"),
            (plan.writes.len() - 1, "54 01 00 03 01 00 59"),
        ] {
            assert_eq!(hex(reply)[status(i).offset], status(i).bytes[0]);
        }
        let locked = &plan.reply_waits[1].error_prefixes[0];
        assert!(!hex("54 0f 00 03 03 00 69").starts_with(locked));
        assert!(packet(0x0F, &[2]).starts_with(locked));
        assert!(packet(0x06, &[3]).starts_with(plan.finished_reply.as_ref().unwrap()));
    }

    #[test]
    fn a_small_link_gets_smaller_chunks_and_a_tiny_one_is_refused() {
        let rgb = vec![0u8; 32 * 64 * 3];
        let plan = encode_image(&spec(), &rgb, 32, 64, 0, 182).unwrap();
        assert!(plan.writes.iter().all(|w| w.bytes.len() <= 172));
        assert_eq!(sent_body(&plan).len(), 24 + 22 + rgb.len());
        let err = encode_image(&spec(), &rgb, 32, 64, 0, 20).unwrap_err();
        assert!(err.to_string().contains("MTU"), "{err}");
    }

    #[test]
    fn delays_become_whole_frames_per_second() {
        for (delay, rate) in [
            (0, 255),
            (40, 25),
            (100, 10),
            (300, 3),
            (1000, 1),
            (9000, 1),
        ] {
            assert_eq!(frames_per_second(delay), rate, "{delay} ms");
        }
    }

    #[test]
    fn malformed_pictures_are_errors() {
        assert!(encode_image(&spec(), &[0; 5], 2, 2, 0, 512).is_err());
        assert!(encode_animation(&spec(), &[], 2, 2, 100, 512).is_err());
        let good = [0u8; 12];
        assert!(encode_animation(&spec(), &[&good, &good[..9]], 2, 2, 100, 512).is_err());
        let wide = vec![0u8; 65_536 * 3];
        assert!(encode_image(&spec(), &wide, 65_536, 1, 0, 512).is_err());
    }

    #[test]
    fn the_advertisement_states_the_size_in_two_byte_fields() {
        // Captured from a 32x64 panel.
        let value = hex("42 44 02 00 40 00 20 03 00 00 0d 00 3d 00 44 00 00 00");
        assert_eq!(advertised_size(&[(0x5401, value.clone())]), Some((32, 64)));
        assert_eq!(advertised_size(&[(0x004C, value.clone())]), None);
        assert_eq!(advertised_size(&[(0x5401, value[..6].to_vec())]), None);
        let mut wide = value;
        wide[5..7].copy_from_slice(&300u16.to_be_bytes());
        assert_eq!(advertised_size(&[(0x5401, wide)]), Some((300, 64)));
        assert_eq!(advertised_size(&[(0x5401, vec![0; 18])]), None);
    }

    /// The spec's three-frame example, whole: made with the vendor's plugin.
    #[test]
    fn an_animation_is_the_vendors_byte_for_byte() {
        use sha2::{Digest, Sha256};
        let frames: Vec<Vec<u8>> = [[255, 0, 0], [0, 255, 0], [0, 0, 255]]
            .iter()
            .map(|rgb: &[u8; 3]| rgb.repeat(32 * 64))
            .collect();
        let frames: Vec<&[u8]> = frames.iter().map(Vec::as_slice).collect();
        let plan = encode_animation(&spec(), &frames, 32, 64, 1000, 514).unwrap();
        assert_eq!(
            plan.writes[2].bytes,
            hex("54 06 00 0d 35 e2 5a f4 00 00 48 34 00 00 00 03 48")
        );
        assert!(plan.writes[3]
            .bytes
            .starts_with(&hex("54 00 01 f4 00 00 00 00 01 ec")));
        let sent = sent_body(&plan);
        assert_eq!(sent.len(), 18484);
        assert_eq!(
            Sha256::digest(&sent).to_vec(),
            hex("7f34a7c2bc563a955c4e2b394f802ce851f0eb02ab9f2bf77110d982fd0fe9e4")
        );
        assert_eq!(plan.writes.len(), 3 + 38 + 1);
    }

    #[test]
    fn the_end_packet_is_found_on_either_characteristic() {
        let end =
            "          end_stream: { description: \"\", value: [0x54, 0x01, 0, 3, 1, 0, 0x59] }\n";
        assert!(SPEC.contains(end));
        let moved = SPEC.replace(end, "").replace(
            "        name: \"Data\"\n        properties: [\"write_without_response\"]\n",
            &format!("        name: \"Data\"\n        properties: [\"write_without_response\"]\n        commands:\n{end}"),
        );
        let writes = |yaml: &str| -> Vec<(String, Vec<u8>)> {
            let spec = parse_device_spec(yaml).unwrap();
            let plan = encode_image(&spec, &[9; 12], 2, 2, 0, 512).unwrap();
            let writes = plan.writes.into_iter();
            writes.map(|w| (w.characteristic_uuid, w.bytes)).collect()
        };
        assert_eq!(writes(&moved), writes(SPEC));
        let none = parse_device_spec(&SPEC.replace(end, "")).unwrap();
        assert_eq!(none.protocol_handler, None);
    }

    #[test]
    fn a_name_this_build_cannot_encode_does_not_turn_uploads_off() {
        let bound = |name: &str| {
            parse_device_spec(&format!("{SPEC}protocol_handler: \"{name}\"\n"))
                .unwrap()
                .protocol_handler
        };
        assert_eq!(spec().protocol_handler.as_deref(), Some(HANDLER_NAME));
        assert_eq!(bound("some_label").as_deref(), Some(HANDLER_NAME));
        let theirs = super::super::spotled::HANDLER_NAME;
        assert_eq!(bound(theirs).as_deref(), Some(theirs));
        // Another device's commands under the same names.
        let other = SPEC.replace("value: [0x54,", "value: [0x55,");
        assert_eq!(parse_device_spec(&other).unwrap().protocol_handler, None);
    }

    #[test]
    fn the_vendored_panel_takes_pictures_and_animations() {
        let path = format!(
            "{}/../vendor/protocol-specs/device-specs/devices/iledcolor-led-panel.yaml",
            env!("CARGO_MANIFEST_DIR")
        );
        let spec = parse_device_spec(&std::fs::read_to_string(path).unwrap()).unwrap();
        let rgb = vec![0u8; 32 * 16 * 3];
        encode_image(&spec, &rgb, 32, 16, 0, 512).unwrap();
        let handler = super::super::image_upload_handler_of(&spec).unwrap();
        let animate = handler.animate.unwrap();
        animate(&spec, &[&rgb, &rgb], 32, 16, 100, 512).unwrap();
    }
}
