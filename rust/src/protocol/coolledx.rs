// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Basic CoolLEDX signs: the frame around every command, and pictures and
//! looping animations.
//!
//! ```text
//! 01 | escape( length u16be | payload ) | 03
//!   escape: 01 -> 02 05, 02 -> 02 06, 03 -> 02 07
//! ```
//!
//! The spec states its commands as bare payloads and describes this frame in
//! prose, beside a `framing: {length_prefix: true}` that names no scheme. The
//! same block on an iPixel panel means the opposite (its commands already open
//! with their length, see `codec::types::unsupported_characteristic_transform`),
//! so [`bind_commands`] states [`SCHEME`] when the spec is parsed. After that
//! the sign's commands are ordinary ones: the generic encoder, the generic
//! light and number cards.
//!
//! Only the basic protocol is described upstream. The advanced signs (CoolLEDM,
//! U, UX, S) answer to other names, which the spec does not match, and nothing
//! here widens that.
//!
//! # Pictures
//!
//! A picture or animation is cut into 128-byte chunks, each a framed command
//! of its own (`03` picture, `04` animation) that the sign answers before it
//! takes the next:
//!
//! ```text
//!   kind | 00 | total u16 | index u16 | length u8 | data | xor of all after kind
//!   kind | 00 | index u16 | status                          ← 00 is success
//!
//!   picture:   24 zeros | plane bytes u16 | R plane | G plane | B plane
//!   animation: 24 zeros | frames u8 | ms per frame u16
//!              | R planes of every frame | G planes | B planes
//! ```
//!
//! All big-endian. A plane is one bit a pixel, column by column from the left,
//! the top pixel in the high bit: seven colours and black. Greys and mixes
//! come out as the nearest of those.
//!
//! The spec gives the chunks and leaves the pictures to the public driver it
//! cites (UpDryTwist/coolledx-driver, MIT), where the layouts were read.
//! schulzad/coolled-sign-controller (MIT) reports the same bytes, the unit of
//! the delay and the 30 KiB limit from a 64x16 sign with firmware 6. Neither
//! sends the `0A` the vendor's app opens a transfer with, nor does this.
//!
//! A native text record (`02`) exists too. Nothing in the app sends text as
//! text, and the record carries the same drawn pixels.

use super::image_upload::{
    check_payload, image_feature, is_writable, validate_rgb_canvas, FragmentRequest,
};
use super::{EncodedFrame, EncodedWrite, ManufacturerRecord, ReplyWait};
use crate::error::ProtocolError;
use crate::spec::types::{
    Characteristic, CharacteristicProperty, Command, DeviceSpec, Feature, TemplateElement,
};
use std::collections::HashMap;

/// The handler name [`bind_handler`] gives a spec that declares this sign.
pub const HANDLER_NAME: &str = "coolledx";

/// The `framing.scheme` [`bind_commands`] states. Not a name any spec writes.
pub const SCHEME: &str = crate::codec::types::COOLLEDX_FRAME_SCHEME;

const FRAME_START: u8 = 0x01;
const FRAME_END: u8 = 0x03;
const ESCAPE: u8 = 0x02;

const CMD_IMAGE: &str = "set_image";
const CMD_ANIMATION: &str = "set_animation";
const CMD_MODE: &str = "set_mode";
const KIND_IMAGE: u8 = 0x03;
const KIND_ANIMATION: u8 = 0x04;
const MODE_STATIC: f64 = 1.0;

/// Zeros every picture and animation opens with.
const PREAMBLE: usize = 24;
const CHUNK: usize = 128;
/// The longest animation, header included, the tested sign took; it answered
/// one frame more with a length error.
const MAX_ANIMATION: usize = 30 * 1024;

/// The vendor app's gap between writes.
const INTER_WRITE_DELAY_MS: u32 = 15;
const ACK_TIMEOUT_MS: u32 = 5_000;
const ACK_OK: u8 = 0x00;
/// Transmission, device, data, length, id and checksum errors.
const ACK_ERRORS: std::ops::RangeInclusive<u8> = 0x01..=0x06;

/// The surface the spec describes and does not declare.
const FEATURE: &str = r#"
type: "image_upload"
format: "rgb111"
resolution_source: "device_reported"
animation: true
"#;

/// State [`SCHEME`] on the characteristic that carries a CoolLEDX sign's
/// commands. Recognised by the payloads the spec declares there (its power pair
/// and its brightness opcode) under a length prefix nobody named a scheme for:
/// all three together are this protocol, and a spec that names a scheme of its
/// own has said better than this could.
pub fn bind_commands(spec: &mut DeviceSpec) {
    for service in &mut spec.services {
        for characteristic in &mut service.characteristics {
            let unnamed_prefix = characteristic.framing.as_ref().is_some_and(|f| {
                f.get("scheme").is_none()
                    && f.get("length_prefix").and_then(|v| v.as_bool()) == Some(true)
            });
            if !unnamed_prefix || !is_writable(characteristic) {
                continue;
            }
            let fixed = |name: &str, bytes: &[u8]| {
                command(characteristic.commands.as_ref(), name)
                    .is_some_and(|c| c.value.as_deref() == Some(bytes))
            };
            let brightness = command(characteristic.commands.as_ref(), "set_brightness")
                .and_then(|c| c.template.as_deref())
                .is_some_and(|t| {
                    matches!(t, [TemplateElement::Byte(0x08), TemplateElement::Param(_)])
                });
            if !(brightness && fixed("power_on", &[0x09, 1]) && fixed("power_off", &[0x09, 0])) {
                continue;
            }
            if let Some(framing) = characteristic
                .framing
                .as_mut()
                .and_then(|f| f.as_mapping_mut())
            {
                framing.insert("scheme".into(), SCHEME.into());
            }
        }
    }
}

fn command<'a>(
    commands: Option<&'a indexmap::IndexMap<String, Command>>,
    name: &str,
) -> Option<&'a Command> {
    commands?.get(name)
}

/// One complete frame around `payload`.
pub fn frame(payload: &[u8]) -> Vec<u8> {
    let length = u16::try_from(payload.len())
        .unwrap_or(u16::MAX)
        .to_be_bytes();
    let mut out = vec![FRAME_START];
    for byte in length.iter().chain(payload) {
        match *byte {
            FRAME_START => out.extend([ESCAPE, 0x05]),
            ESCAPE => out.extend([ESCAPE, 0x06]),
            FRAME_END => out.extend([ESCAPE, 0x07]),
            other => out.push(other),
        }
    }
    out.push(FRAME_END);
    out
}

/// [`SCHEME`] as a [`super::image_upload::FragmentScheme`]: one packet is one
/// frame.
pub fn fragment_packet(request: FragmentRequest<'_>) -> Vec<Vec<u8>> {
    vec![frame(request.packet)]
}

/// Adopt a spec whose sign speaks [`SCHEME`] and takes both pictures and
/// animations. One that names an encoder this build has keeps it.
pub fn bind_handler(spec: &mut DeviceSpec) {
    if super::image_upload_handler_of(spec).is_some() || resolve_channel(spec).is_err() {
        return;
    }
    if image_feature(spec).is_none() {
        let Ok(feature) = serde_yaml::from_str::<Feature>(FEATURE) else {
            debug_assert!(false, "unparseable image feature");
            return;
        };
        spec.features.push(feature);
    }
    spec.protocol_handler = Some(HANDLER_NAME.to_string());
}

/// The characteristic that takes the pictures and answers them.
fn resolve_channel(spec: &DeviceSpec) -> Result<&Characteristic, ProtocolError> {
    let takes = |c: &Characteristic, name: &str, kind: u8| {
        command(c.commands.as_ref(), name)
            .and_then(|c| c.template.as_deref())
            .is_some_and(|t| {
                matches!(t, [TemplateElement::Byte(b), TemplateElement::Param(_)] if *b == kind)
            })
    };
    spec.services
        .iter()
        .flat_map(|s| &s.characteristics)
        .find(|c| {
            is_writable(c)
                && c.properties.contains(&CharacteristicProperty::Notify)
                && crate::codec::types::framing_scheme_name(c).as_deref() == Some(SCHEME)
                && takes(c, CMD_IMAGE, KIND_IMAGE)
                && takes(c, CMD_ANIMATION, KIND_ANIMATION)
        })
        .ok_or_else(|| ProtocolError::ImageUploadUnsupported {
            reason: "the spec declares no CoolLEDX picture and animation commands".to_string(),
        })
}

fn invalid(reason: String) -> ProtocolError {
    ProtocolError::ImageDimensionsInvalid { reason }
}

/// The red, green and blue bit planes of one canvas.
fn planes(rgb: &[u8], width: usize, height: usize) -> [Vec<u8>; 3] {
    [0, 1, 2].map(|channel| {
        let mut plane = Vec::with_capacity(width * height / 8);
        for x in 0..width {
            for top in (0..height).step_by(8) {
                let byte = (top..top + 8).fold(0u8, |byte, y| {
                    let lit = rgb[(y * width + x) * 3 + channel] > 127;
                    (byte << 1) | u8::from(lit)
                });
                plane.push(byte);
            }
        }
        plane
    })
}

fn check_canvas(
    spec: &DeviceSpec,
    rgb: &[u8],
    width: u32,
    height: u32,
) -> Result<(), ProtocolError> {
    validate_rgb_canvas(spec, rgb, width, height)?;
    if !height.is_multiple_of(8) {
        return Err(invalid(format!(
            "this sign's height must be a multiple of 8, not {height}"
        )));
    }
    Ok(())
}

fn picture(rgb: &[u8], width: u32, height: u32) -> Result<Vec<u8>, ProtocolError> {
    let pixels = planes(rgb, width as usize, height as usize).concat();
    let length = u16::try_from(pixels.len())
        .map_err(|_| invalid(format!("{width}x{height} is too large for this sign")))?;
    let mut out = vec![0; PREAMBLE];
    out.extend_from_slice(&length.to_be_bytes());
    out.extend_from_slice(&pixels);
    Ok(out)
}

fn animation(
    frames: &[&[u8]],
    width: u32,
    height: u32,
    delay_ms: u32,
) -> Result<Vec<u8>, ProtocolError> {
    let header = PREAMBLE + 3;
    let per_frame = width as usize * height as usize / 8 * 3;
    let most = (MAX_ANIMATION.saturating_sub(header) / per_frame).min(u8::MAX as usize);
    if frames.len() > most {
        return Err(invalid(format!(
            "this sign holds {most} frames at {width}x{height}, and this animation has {}",
            frames.len()
        )));
    }
    let delay = delay_ms.clamp(1, u16::MAX as u32) as u16;
    let mut out = vec![0; PREAMBLE];
    out.push(frames.len() as u8);
    out.extend_from_slice(&delay.to_be_bytes());
    let frames: Vec<[Vec<u8>; 3]> = frames
        .iter()
        .map(|rgb| planes(rgb, width as usize, height as usize))
        .collect();
    for channel in 0..3 {
        for frame in &frames {
            out.extend_from_slice(&frame[channel]);
        }
    }
    Ok(out)
}

/// `data` as the framed commands that carry it.
fn chunks(kind: u8, data: &[u8]) -> Result<Vec<Vec<u8>>, ProtocolError> {
    let total = u16::try_from(data.len())
        .map_err(|_| invalid("the picture is too large for this sign".to_string()))?;
    Ok(data
        .chunks(CHUNK)
        .enumerate()
        .map(|(index, chunk)| {
            let mut body = vec![0];
            body.extend_from_slice(&total.to_be_bytes());
            body.extend_from_slice(&(index as u16).to_be_bytes());
            body.push(chunk.len() as u8);
            body.extend_from_slice(chunk);
            body.push(body.iter().fold(0, |sum, b| sum ^ b));
            frame(&[&[kind], &body[..]].concat())
        })
        .collect())
}

/// The whole notification that answers chunk `index` with `status`.
fn ack(kind: u8, index: u16, status: u8) -> Vec<u8> {
    let [hi, lo] = index.to_be_bytes();
    frame(&[kind, 0, hi, lo, status])
}

fn transfer(
    spec: &DeviceSpec,
    kind: u8,
    data: &[u8],
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    check_payload(max_payload_per_write)?;
    let channel = resolve_channel(spec)?;
    let mut plan = EncodedFrame {
        inter_write_delay_ms: INTER_WRITE_DELAY_MS,
        ..Default::default()
    };
    for (index, chunk) in chunks(kind, data)?.iter().enumerate() {
        push(&mut plan, channel, chunk, max_payload_per_write);
        let index = index as u16;
        plan.reply_waits.push(ReplyWait {
            after_write: plan.writes.len() - 1,
            characteristic_uuid: channel.uuid.clone(),
            expect_prefix: ack(kind, index, ACK_OK),
            must_carry: None,
            error_prefixes: ACK_ERRORS.map(|e| ack(kind, index, e)).collect(),
            timeout_ms: ACK_TIMEOUT_MS,
        });
    }
    Ok(plan)
}

/// One framed command. Its delimiters mark where it ends, so a frame longer
/// than a write goes out in slices.
fn push(plan: &mut EncodedFrame, to: &Characteristic, framed: &[u8], max: usize) {
    plan.packets += 1;
    for part in framed.chunks(max) {
        plan.writes.push(EncodedWrite {
            characteristic_uuid: to.uuid.clone(),
            bytes: part.to_vec(),
        });
    }
}

/// [`super::FrameEncoder`] for CoolLEDX signs: one picture, held still.
pub fn encode_image(
    spec: &DeviceSpec,
    rgb: &[u8],
    width: u32,
    height: u32,
    frame_index: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    check_canvas(spec, rgb, width, height)?;
    let data = picture(rgb, width, height)?;
    let mut plan = transfer(spec, KIND_IMAGE, &data, max_payload_per_write)?;
    // The sign keeps its last movement, and would scroll the picture with it.
    let channel = resolve_channel(spec)?;
    if let Some(mode) = command(channel.commands.as_ref(), CMD_MODE).filter(|_| frame_index == 0) {
        let values = HashMap::from([("mode".to_string(), MODE_STATIC)]);
        let payload = crate::codec::types::encode_command(mode, &values)?;
        push(&mut plan, channel, &frame(&payload), max_payload_per_write);
    }
    Ok(plan)
}

/// [`super::AnimationEncoder`]: frames the sign then loops by itself.
pub fn encode_animation(
    spec: &DeviceSpec,
    frames: &[&[u8]],
    width: u32,
    height: u32,
    delay_ms: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    if frames.is_empty() {
        return Err(invalid("an animation needs at least one frame".into()));
    }
    for rgb in frames {
        check_canvas(spec, rgb, width, height)?;
    }
    let data = animation(frames, width, height, delay_ms)?;
    transfer(spec, KIND_ANIMATION, &data, max_payload_per_write)
}

/// A sign's size, out of its advertisement: six bytes of address, the height,
/// the width in two bytes, the colour mode (0 to 2) and the firmware. The spec
/// names no company id for the record, so it is known by its shape.
pub fn advertised_size(records: &[ManufacturerRecord]) -> Option<(u32, u32)> {
    records.iter().find_map(|(_, value)| match value[..] {
        [_, _, _, _, _, _, height, hi, lo, 0..=2, _, ..] => {
            let width = u16::from_be_bytes([hi, lo]) as u32;
            let height = height as u32;
            (width > 0 && height > 0 && height.is_multiple_of(8)).then_some((width, height))
        }
        _ => None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_frame_escapes_its_length_and_payload_but_not_its_delimiters() {
        // Power on: length 0002, payload 0901. Both the 02 and the 01 are
        // delimiters to the sign, so both are escaped.
        assert_eq!(
            frame(&[0x09, 0x01]),
            [0x01, 0x00, 0x02, 0x06, 0x09, 0x02, 0x05, 0x03]
        );
        // The length counts the payload before escaping.
        assert_eq!(
            frame(&[0x08, 0x03]),
            [0x01, 0x00, 0x02, 0x06, 0x08, 0x02, 0x07, 0x03]
        );
        assert_eq!(frame(&[0x1F]), [0x01, 0x00, 0x02, 0x05, 0x1F, 0x03]);
    }

    fn spec(framing: &str, power_on: &str) -> DeviceSpec {
        crate::spec::parser::parse_device_spec(&format!(
            r#"
device:
  name: "Sign"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "Control"
        properties: ["write", "notify"]
        framing: {framing}
        commands:
          power_on: {{ description: "", value: {power_on} }}
          power_off: {{ description: "", value: [0x09, 0x00] }}
          set_brightness:
            description: ""
            template: [0x08, "{{brightness}}"]
            parameters: {{ brightness: {{ type: "uint8" }} }}
"#
        ))
        .expect("parses")
    }

    fn scheme_of(spec: &DeviceSpec) -> Option<String> {
        crate::codec::types::framing_scheme_name(&spec.services[0].characteristics[0])
    }

    #[test]
    fn the_scheme_is_stated_for_this_protocol_only() {
        assert_eq!(
            scheme_of(&spec("{ length_prefix: true }", "[0x09, 0x01]")).as_deref(),
            Some(SCHEME)
        );
        // Another device that happens to declare the same block.
        assert_eq!(
            scheme_of(&spec("{ length_prefix: true }", "[0x07, 0x01]")),
            None
        );
        // And one that names its framing itself is left alone.
        assert_eq!(
            scheme_of(&spec(
                "{ length_prefix: true, scheme: \"other\" }",
                "[0x09, 0x01]"
            ))
            .as_deref(),
            Some("other")
        );
    }

    fn hex(text: &str) -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&text[i..i + 2], 16).unwrap())
            .collect()
    }

    fn vendored() -> DeviceSpec {
        let path = format!(
            "{}/../vendor/protocol-specs/device-specs/devices/coolledx-led-sign.yaml",
            env!("CARGO_MANIFEST_DIR")
        );
        crate::spec::parser::parse_device_spec(&std::fs::read_to_string(path).unwrap()).unwrap()
    }

    /// The payload inside one frame.
    fn unframe(framed: &[u8]) -> Vec<u8> {
        let mut inner = framed[1..framed.len() - 1].iter();
        let mut out = Vec::new();
        while let Some(b) = inner.next() {
            out.push(match *b {
                ESCAPE => inner.next().unwrap() - 4,
                b => b,
            });
        }
        assert_eq!(out[..2], ((out.len() - 2) as u16).to_be_bytes());
        out.split_off(2)
    }

    /// The four commands coolledx-driver's own test expects for its 64x16
    /// test picture.
    const DRIVER_IMAGE: [&str; 4] = [
        "01008802070002059a0000800000000000000000000000000000000000000000000000000205\
         8000000207e01ff83018400c400c40064006400206000000000000000010061006118633c422\
         6426243624322410640ee607c000001000300030006000200020006000600060002000300818\
         080c180ff008e01800180010001000100009c00dc00cc00000000000004c03",
        "01008802070002059a000205800000000000000207e00e301c1830103198339831f800e00000\
         0000000000000000000002050007c00e4008301830181008100c100f300ff600060006000400\
         0400040004000400040006000000001000300030006000200020006000600060002000300818\
         080c180ff008e01800198011f81018100809c84dc86cc8600860083ffcdc03",
        "01008802070002059a000206801e00000000000207e00e301c1830103198339831f800e00000\
         0000000000000000000000000000000000000000000000000000000010061006118633c42264\
         26243624322410640ee607d00018000c07cc04440ccc0ccc0c180207180207f0000000000000\
         000000000000000000000205800205f8001800080205c841c860c8600860083ffc9e03",
        "01002202070002059a0002071a1e00000000000207e00e301c1830103198339831f800e00000\
         00004e03",
    ];

    #[test]
    fn a_picture_matches_the_public_drivers_bytes() {
        let expected: Vec<Vec<u8>> = DRIVER_IMAGE.iter().map(|c| hex(c)).collect();
        let data: Vec<u8> = expected
            .iter()
            .flat_map(|c| {
                let payload = unframe(c);
                payload[7..payload.len() - 1].to_vec()
            })
            .collect();
        // Draw the picture the planes describe, then encode it again.
        let (width, height) = (64, 16);
        let pixels = &data[PREAMBLE + 2..];
        let mut rgb = vec![0u8; width * height * 3];
        for (i, value) in rgb.iter_mut().enumerate() {
            let (x, y, channel) = (i / 3 % width, i / 3 / width, i % 3);
            let byte = pixels[channel * width * 2 + x * 2 + y / 8];
            *value = if byte & (0x80 >> (y % 8)) != 0 {
                128
            } else {
                127
            };
        }
        let plan = encode_image(&vendored(), &rgb, 64, 16, 1, 512).unwrap();
        let sent: Vec<Vec<u8>> = plan.writes.into_iter().map(|w| w.bytes).collect();
        assert_eq!(sent, expected);
    }

    #[test]
    fn an_animation_groups_every_frame_by_colour() {
        let red = [255, 0, 0].repeat(64);
        let blue = [0, 0, 255].repeat(64);
        let data = animation(&[&red, &blue], 8, 8, 300).unwrap();
        assert_eq!(data[..PREAMBLE], [0; PREAMBLE]);
        assert_eq!(data[PREAMBLE..PREAMBLE + 3], [2, 0x01, 0x2C]);
        let on = [0xFF; 8];
        let off = [0; 8];
        assert_eq!(
            data[PREAMBLE + 3..],
            [on, off, off, off, off, on].concat()[..]
        );
    }

    /// 79 frames of 64x16 were accepted on hardware, and 80 refused.
    #[test]
    fn an_animation_stops_where_the_sign_does() {
        let frame = vec![0u8; 64 * 16 * 3];
        let spec = vendored();
        let send = |n: usize| encode_animation(&spec, &vec![&frame[..]; n], 64, 16, 80, 512);
        assert_eq!(send(79).unwrap().reply_waits.len(), 238);
        let err = send(80).unwrap_err().to_string();
        assert!(err.contains("79 frames"), "{err}");
        assert!(send(0).is_err());
    }

    #[test]
    fn every_chunk_is_answered_before_the_next() {
        let rgb = vec![255u8; 64 * 16 * 3];
        let plan = encode_image(&vendored(), &rgb, 64, 16, 0, 20).unwrap();
        assert!(plan.writes.iter().all(|w| w.bytes.len() <= 20));
        assert_eq!(plan.reply_waits.len(), 4);
        for (i, wait) in plan.reply_waits.iter().enumerate() {
            assert_eq!(plan.writes[wait.after_write].bytes.last(), Some(&FRAME_END));
            assert_eq!(unframe(&wait.expect_prefix), [3, 0, 0, i as u8, 0]);
            assert_eq!(wait.error_prefixes.len(), 6);
            assert_eq!(unframe(&wait.error_prefixes[5]), [3, 0, 0, i as u8, 6]);
        }
        // Then held still, whatever movement the sign was left in.
        let last = plan.writes.last().unwrap();
        assert_eq!(unframe(&last.bytes), [0x06, 0x01]);
        let next = encode_image(&vendored(), &rgb, 64, 16, plan.packets, 20).unwrap();
        assert_eq!(next.packets, 4, "only the first picture sets the mode");
    }

    #[test]
    fn pictures_the_sign_cannot_hold_are_errors() {
        let spec = vendored();
        assert!(encode_image(&spec, &[0; 8 * 7 * 3], 8, 7, 0, 512).is_err());
        assert!(encode_image(&spec, &[0; 5], 8, 8, 0, 512).is_err());
        let huge = vec![0u8; 30_000 * 8 * 3];
        assert!(encode_image(&spec, &huge, 30_000, 8, 0, 512).is_err());
        assert!(encode_animation(&spec, &[&huge], 30_000, 8, 80, 512).is_err());
    }

    #[test]
    fn a_sign_advertises_its_size() {
        let mut value = vec![0xFF, 0, 0, 1, 2, 3, 16, 0x01, 0x20, 1, 6];
        assert_eq!(advertised_size(&[(1, value.clone())]), Some((288, 16)));
        assert_eq!(advertised_size(&[(1, value[..10].to_vec())]), None);
        value[6] = 0;
        assert_eq!(advertised_size(&[(1, value), (2, vec![])]), None);
    }

    #[test]
    fn only_a_sign_that_takes_both_is_adopted() {
        assert_eq!(vendored().protocol_handler.as_deref(), Some(HANDLER_NAME));
        let plain = spec("{ length_prefix: true }", "[0x09, 0x01]");
        assert_eq!(plain.protocol_handler, None);
        assert!(image_feature(&plain).is_none());
    }
}
