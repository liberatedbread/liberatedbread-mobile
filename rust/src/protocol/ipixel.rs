// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! iPixel Color LED panels: showing a picture or a looping animation
//! (`vendor/protocol-specs/device-specs/devices/ipixel-color-led-panel.yaml`,
//! `send_png` / `send_gif`). Every other command of the panel is a complete
//! frame in the spec and goes through the generic encoder.
//!
//! The panel decodes a PNG or a GIF itself. The file goes out in windows of
//! 12 KiB, each a complete frame, each acknowledged before the next:
//!
//! ```text
//! len u16 | 02 00 / 03 00 | 00 first, 02 after | size u32 | crc32 u32
//!         | 00 PNG / 02 GIF | slot | up to 12288 bytes of the file
//! ```
//!
//! All little-endian; `len` counts itself; `size` and the CRC are the whole
//! file's.
//!
//! Two things the spec leaves open come from the public client it names
//! (pypixelcolor), and neither has been seen on hardware here: the shape of
//! an acknowledgement (five bytes, the first being that length), and the full
//! map from device type to panel size.
//!
//! The spec states the transfer as prose and declares no `image_upload`
//! feature, so [`bind_handler`] adds both when the spec is parsed.

use super::image_upload::{image_feature, is_writable, validate_rgb_canvas, MIN_PAYLOAD_PER_WRITE};
use super::{idotmatrix::Crc32, popled};
use super::{EncodedFrame, EncodedWrite, PanelQuery, ReplyWait};
use crate::codec::types::encode_command;
use crate::error::ProtocolError;
use crate::spec::types::{
    Characteristic, CharacteristicProperty, Command, DeviceSpec, Feature, TemplateElement,
};
use std::collections::HashMap;

/// The handler name [`bind_handler`] gives a spec that declares this
/// transfer. Not a name the catalogue writes.
pub const HANDLER_NAME: &str = "ipixel_windowed";

const CMD_PNG: &str = "send_png";
const CMD_GIF: &str = "send_gif";
const CMD_SYNC: &str = "sync_time";

/// Bytes of the file per acknowledged window.
const WINDOW: usize = 12 * 1024;
const WINDOW_HEADER_LEN: usize = 15;

/// Show the picture without storing it: slots 1-9 are the owner's.
const SHOW_ONLY: u8 = 0;

/// Largest single write the public client uses.
const WRITE_CHUNK: usize = 244;
const INTER_WRITE_DELAY_MS: u32 = 5;
const ACK_TIMEOUT_MS: u32 = 8_000;

/// An acknowledgement is a five-byte frame, and so opens with that length.
const ACK_PREFIX: [u8; 2] = [0x05, 0x00];

/// The surface the spec describes and does not declare.
const FEATURE: &str = r#"
type: "image_upload"
format: "png"
resolution_source: "device_reported"
animation: true
"#;

/// Device type byte to (width, height).
const PANEL_SIZES: &[(u8, (u32, u32))] = &[
    (128, (64, 64)),
    (129, (32, 32)),
    (130, (32, 16)),
    (131, (64, 16)),
    (132, (96, 16)),
    (133, (64, 20)),
    (134, (128, 32)),
    (135, (144, 16)),
    (136, (192, 16)),
    (137, (48, 24)),
    (138, (64, 32)),
    (139, (96, 32)),
    (140, (128, 32)),
    (141, (96, 32)),
    (142, (160, 32)),
    (143, (192, 32)),
    (144, (256, 32)),
    (145, (320, 32)),
    (146, (384, 32)),
    (147, (448, 32)),
];

/// Adopt a spec that names both uploads without a body for either, beside the
/// 0x8001 query that makes the panel state its type. Such a spec has said this
/// protocol in every way but a handler name; one that has a name keeps it.
pub fn bind_handler(spec: &mut DeviceSpec) {
    if spec.protocol_handler.is_some() || resolve_channels(spec).is_err() {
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

fn is_command_channel(c: &Characteristic) -> bool {
    let Some(commands) = c.commands.as_ref() else {
        return false;
    };
    let described = |name: &str| {
        commands
            .get(name)
            .is_some_and(|c| c.value.is_none() && c.template.is_none())
    };
    is_writable(c)
        && described(CMD_PNG)
        && described(CMD_GIF)
        && commands
            .get(CMD_SYNC)
            .and_then(|c: &Command| c.template.as_deref())
            .is_some_and(|t| {
                matches!(
                    t,
                    [
                        _,
                        _,
                        TemplateElement::Byte(0x01),
                        TemplateElement::Byte(0x80),
                        ..
                    ]
                )
            })
}

/// Where frames go, and where the panel answers.
fn resolve_channels(
    spec: &DeviceSpec,
) -> Result<(&Characteristic, &Characteristic), ProtocolError> {
    spec.services
        .iter()
        .find_map(|s| {
            let command = s.characteristics.iter().find(|c| is_command_channel(c))?;
            let notify = s
                .characteristics
                .iter()
                .find(|c| c.properties.contains(&CharacteristicProperty::Notify))?;
            Some((command, notify))
        })
        .ok_or_else(|| ProtocolError::ImageUploadUnsupported {
            reason: "the spec declares no iPixel command and notify characteristic pair"
                .to_string(),
        })
}

/// The file formats a window can carry: opcode, and the byte before the slot.
#[derive(Clone, Copy)]
enum File {
    Png,
    Gif,
}

/// `file` as acknowledged windows.
fn windows(kind: File, file: &[u8]) -> Result<Vec<Vec<u8>>, ProtocolError> {
    let size = u32::try_from(file.len()).map_err(|_| ProtocolError::ImageDimensionsInvalid {
        reason: "the picture is too large for the panel's size field".to_string(),
    })?;
    let (opcode, tail) = match kind {
        File::Png => (0x02, 0x00),
        File::Gif => (0x03, 0x02),
    };
    let mut crc = Crc32::new();
    crc.update(file);
    let crc = crc.finish();
    Ok(file
        .chunks(WINDOW)
        .enumerate()
        .map(|(i, chunk)| {
            let len = (WINDOW_HEADER_LEN + chunk.len()) as u16;
            let mut out = Vec::with_capacity(len as usize);
            out.extend_from_slice(&len.to_le_bytes());
            out.extend_from_slice(&[opcode, 0x00, if i == 0 { 0x00 } else { 0x02 }]);
            out.extend_from_slice(&size.to_le_bytes());
            out.extend_from_slice(&crc.to_le_bytes());
            out.extend_from_slice(&[tail, SHOW_ONLY]);
            out.extend_from_slice(chunk);
            out
        })
        .collect())
}

fn upload_plan(
    spec: &DeviceSpec,
    kind: File,
    file: &[u8],
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    if max_payload_per_write < MIN_PAYLOAD_PER_WRITE {
        return Err(ProtocolError::ImageDimensionsInvalid {
            reason: format!(
                "max_payload_per_write {max_payload_per_write} is below the BLE minimum of \
                 {MIN_PAYLOAD_PER_WRITE}"
            ),
        });
    }
    let (command, notify) = resolve_channels(spec)?;
    let mut plan = EncodedFrame {
        inter_write_delay_ms: INTER_WRITE_DELAY_MS,
        ..Default::default()
    };
    for window in windows(kind, file)? {
        plan.packets += 1;
        for part in window.chunks(WRITE_CHUNK.min(max_payload_per_write)) {
            plan.writes.push(EncodedWrite {
                characteristic_uuid: command.uuid.clone(),
                bytes: part.to_vec(),
            });
        }
        plan.reply_waits.push(ReplyWait {
            after_write: plan.writes.len() - 1,
            characteristic_uuid: notify.uuid.clone(),
            expect_prefix: ACK_PREFIX.to_vec(),
            must_carry: None,
            error_prefixes: Vec::new(),
            timeout_ms: ACK_TIMEOUT_MS,
        });
    }
    Ok(plan)
}

/// A PNG of one RGB888 canvas: truecolour, no palette, as the spec asks.
fn encode_png(rgb: &[u8], width: u32, height: u32) -> Result<Vec<u8>, ProtocolError> {
    let failed = |e: png::EncodingError| ProtocolError::ImageDimensionsInvalid {
        reason: format!("could not encode the PNG: {e}"),
    };
    let mut out = Vec::new();
    let mut encoder = png::Encoder::new(&mut out, width, height);
    encoder.set_color(png::ColorType::Rgb);
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder.write_header().map_err(failed)?;
    writer.write_image_data(rgb).map_err(failed)?;
    writer.finish().map_err(failed)?;
    Ok(out)
}

/// [`super::FrameEncoder`] for iPixel panels: one picture, shown and not
/// stored.
pub fn encode_image(
    spec: &DeviceSpec,
    rgb: &[u8],
    width: u32,
    height: u32,
    _frame_index: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    validate_rgb_canvas(spec, rgb, width, height)?;
    let png = encode_png(rgb, width, height)?;
    upload_plan(spec, File::Png, &png, max_payload_per_write)
}

/// [`super::AnimationEncoder`]: a GIF the panel loops by itself.
pub fn encode_animation(
    spec: &DeviceSpec,
    frames: &[&[u8]],
    width: u32,
    height: u32,
    delay_ms: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    for rgb in frames {
        validate_rgb_canvas(spec, rgb, width, height)?;
    }
    let gif = popled::encode_animated_gif(frames, width, height, delay_ms)?;
    upload_plan(spec, File::Gif, &gif, max_payload_per_write)
}

/// The query that makes a panel state its type. It is also the command that
/// sets the panel's clock, so it carries the phone's own time of day rather
/// than resetting the clock to midnight on every ask.
pub fn panel_query(spec: &DeviceSpec, seconds_of_day: u32) -> Result<PanelQuery, ProtocolError> {
    let (command, notify) = resolve_channels(spec)?;
    let sync = command
        .commands
        .as_ref()
        .and_then(|c| c.get(CMD_SYNC))
        .ok_or_else(|| ProtocolError::CommandNotFound {
            uuid: command.uuid.clone(),
            command: CMD_SYNC.to_string(),
        })?;
    let now = seconds_of_day % 86_400;
    let values = HashMap::from([
        ("hour".to_string(), (now / 3600) as f64),
        ("minute".to_string(), (now / 60 % 60) as f64),
        ("second".to_string(), (now % 60) as f64),
        ("language".to_string(), 0.0),
    ]);
    Ok(PanelQuery {
        write: EncodedWrite {
            characteristic_uuid: command.uuid.clone(),
            bytes: encode_command(sync, &values)?,
        },
        notify_characteristic_uuid: notify.uuid.clone(),
    })
}

/// The panel's size, from the device type at byte 4 of its answer. A five-byte
/// notification is an acknowledgement, whose byte 4 is a status.
pub fn decode_panel_size(notifications: &[Vec<u8>]) -> Option<(u32, u32)> {
    notifications
        .iter()
        .filter(|n| n.len() > 5)
        .find_map(|n| PANEL_SIZES.iter().find(|(kind, _)| *kind == n[4]))
        .map(|(_, size)| *size)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    fn spec() -> DeviceSpec {
        parse_device_spec(
            r#"
schema_version: "1.0"
device:
  name: "Panel"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "ble"
services:
  - uuid: "000000fa-0000-1000-8000-00805f9b34fb"
    name: "Command"
    characteristics:
      - uuid: "0000fa02-0000-1000-8000-00805f9b34fb"
        name: "Display Command"
        properties: ["write", "write_without_response"]
        framing: { length_prefix: true }
        commands:
          sync_time:
            description: ""
            template: [0x08, 0x00, 0x01, 0x80, "{hour}", "{minute}", "{second}", "{language}"]
            parameters:
              hour: { type: "uint8" }
              minute: { type: "uint8" }
              second: { type: "uint8" }
              language: { type: "uint8" }
          send_png: { description: "prose" }
          send_gif: { description: "prose" }
      - uuid: "0000fa03-0000-1000-8000-00805f9b34fb"
        name: "Notify"
        properties: ["notify"]
"#,
        )
        .expect("parses")
    }

    #[test]
    fn windows_carry_the_file_whole_and_say_which_is_first() {
        let file: Vec<u8> = (0..WINDOW + 10).map(|i| i as u8).collect();
        let sent = windows(File::Gif, &file).unwrap();
        assert_eq!(sent.len(), 2);
        // 12288 + 15 = 0x300F; the size is 12298 = 0x300A.
        assert_eq!(
            sent[0][..9],
            [0x0F, 0x30, 0x03, 0x00, 0x00, 0x0A, 0x30, 0x00, 0x00]
        );
        assert_eq!(sent[1][..5], [25, 0x00, 0x03, 0x00, 0x02]);
        for window in &sent {
            assert_eq!(window[9..13], sent[0][9..13], "one CRC, the file's");
            assert_eq!(window[13..15], [0x02, 0x00]);
        }
        let rejoined: Vec<u8> = sent.iter().flat_map(|w| w[15..].to_vec()).collect();
        assert_eq!(rejoined, file);
    }

    #[test]
    fn the_crc_is_the_standard_one() {
        let sent = windows(File::Png, b"123456789").unwrap();
        assert_eq!(sent[0][9..13], 0xCBF4_3926u32.to_le_bytes());
    }

    #[test]
    fn a_picture_is_a_png_with_one_wait_per_window() {
        let spec = spec();
        let rgb: Vec<u8> = (0..32 * 32 * 3).map(|i| (i * 7) as u8).collect();
        let plan = encode_image(&spec, &rgb, 32, 32, 0, 100).unwrap();
        let bytes: Vec<u8> = plan.writes.iter().flat_map(|w| w.bytes.clone()).collect();
        assert_eq!(bytes[15..23], *b"\x89PNG\r\n\x1a\n");
        assert!(plan.writes.iter().all(|w| w.bytes.len() <= 100));
        assert_eq!(plan.reply_waits.len(), 1);
        assert_eq!(plan.reply_waits[0].after_write, plan.writes.len() - 1);

        let decoder = png::Decoder::new(std::io::Cursor::new(bytes[15..].to_vec()));
        let mut reader = decoder.read_info().unwrap();
        let mut back = vec![0; reader.output_buffer_size().unwrap()];
        reader.next_frame(&mut back).unwrap();
        assert_eq!(back, rgb);
    }

    #[test]
    fn asking_the_size_sets_the_clock_to_the_phones_time() {
        let query = panel_query(&spec(), 13 * 3600 + 7 * 60 + 5).unwrap();
        assert_eq!(query.write.bytes, [8, 0, 1, 0x80, 13, 7, 5, 0]);
        let ack = vec![5, 0, 1, 0x80, 1];
        let info = vec![0x0B, 0, 1, 0x80, 132, 0, 0, 0, 0, 0, 255];
        assert_eq!(
            decode_panel_size(&[ack.clone(), info]),
            Some((96, 16)),
            "an acknowledgement's status byte is not a type"
        );
        assert_eq!(decode_panel_size(&[ack]), None);
    }

    #[test]
    fn a_spec_with_a_handler_or_bodies_of_its_own_is_left_alone() {
        let mut named = spec();
        named.protocol_handler = Some("theirs".to_string());
        named.features.clear();
        bind_handler(&mut named);
        assert_eq!(named.protocol_handler.as_deref(), Some("theirs"));
        assert!(named.features.is_empty());
    }
}
