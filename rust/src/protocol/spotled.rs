// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! SPOTLED LED panels: pictures, animations, and the two settings that are
//! themselves data transfers
//! (`vendor/protocol-specs/device-specs/devices/spotled-led-panel.yaml`).
//!
//! Everything a panel shows goes through one conversation:
//!
//! ```text
//!   FF21  0A 01 | serial u16 | 80 04 | length u32      SendingDataStart
//!   FF21  07 02 | serial | 00 | 80 04                  ← accepted
//!   FF22  header(15) | record...                       the payload, sliced
//!   FF21  0A FF | serial | 80 04 | offset u32          ← go on from here
//!   FF21  0A 03 | serial | 80 04 | length u32          SendingDataFinish
//!   FF21  07 04 | serial | 00 | 80 04                  ← stored
//! ```
//!
//! All integers are big-endian. The panel takes one receive window of the
//! payload (GetBufferSize; 7280 bytes on the tested panel) and then says
//! where to resume, so the payload travels as a [`WindowedStream`] and the
//! plan runner cuts it to what the panel in front of it reports.
//!
//! The spec leaves one number open: what the start and finish frames count.
//! The public clients it names agree that it is the whole payload, header
//! included, and that a resume offset counts from the header too.
//!
//! A brightness or screen-mode change is one small record sent the same way.
//! The spec's entities for them name no command, so [`bind_handler`] gives
//! the data characteristic both, under a framing scheme that says a write is
//! not enough: they go out through [`encode_exchange`]. Neither has been seen
//! on hardware (the spec marks the writes unverified).

use super::image_upload::{image_feature, validate_rgb_canvas, MIN_PAYLOAD_PER_WRITE};
use super::{EncodedFrame, EncodedWrite, PanelQuery, ReplyWait, WindowedStream};
use crate::codec::types::{encode_command_with_bytes, SPOTLED_RECORD_SCHEME};
use crate::error::ProtocolError;
use crate::spec::types::{Characteristic, CharacteristicProperty, Command, DeviceSpec};
use std::collections::HashMap;

/// The handler name [`bind_handler`] gives a spec that declares this
/// transfer. Not a name the catalogue writes.
pub const HANDLER_NAME: &str = "spotled";

const CMD_START: &str = "sending_data_start";
const CMD_FINISH: &str = "sending_data_finish";
const CMD_DISPLAY_INFO: &str = "get_display_info";
const CMD_BUFFER_SIZE: &str = "get_buffer_size";
const TRANSFER_COMMANDS: [&str; 4] = [CMD_START, CMD_FINISH, CMD_DISPLAY_INFO, CMD_BUFFER_SIZE];

/// The one pixel format confirmed on hardware.
const FORMAT: &str = "rgb888";

const HEADER_LEN: usize = 15;
/// `0x8004`, "set data": the command type of the header and of both frames.
const DATA_COMMAND: [u8; 2] = [0x80, 0x04];

const RECORD_TIME: u16 = 7;
const RECORD_EFFECT: u16 = 8;
const RECORD_ANIMATION: u16 = 11;
const RECORD_BRIGHTNESS: u16 = 14;
const RECORD_SCREEN_MODE: u16 = 15;
const RECORD_FRAME: u16 = 96;
const DEPTH_RGB888: u8 = 24;

const REPLY_STARTED: u8 = 2;
const REPLY_FINISHED: u8 = 4;
const REPLY_DISPLAY_INFO: u8 = 19;
const REPLY_BUFFER_SIZE: u8 = 21;
const REPLY_CONTINUE: u8 = 255;

/// The application chunk the captured app used, whatever MTU it had.
const CHUNK: usize = 182;
/// Between writes: they carry no response of their own to pace them.
const INTER_WRITE_DELAY_MS: u32 = 5;
const REPLY_TIMEOUT_MS: u32 = 8_000;

/// What the data characteristic can carry beyond pictures. YAML, so it reads
/// as a spec's own commands would; the ranges are the spec's record table.
const DATA_COMMANDS: &str = r#"
set_brightness:
  description: "Set the panel brightness."
  template: ["{brightness}"]
  parameters:
    brightness: { type: "uint8", min: 0, max: 100 }
set_screen_mode:
  description: "Turn or mirror the picture."
  template: ["{mode}", 0x00, 0x00]
  parameters:
    mode: { type: "uint8", min: 0, max: 3 }
"#;

/// Adopt a spec that declares this transfer: an RGB888 `image_upload` beside a
/// characteristic with the start, finish and query commands and a second one
/// that is only written to. One that names a handler of its own is left alone.
pub fn bind_handler(spec: &mut DeviceSpec) {
    if spec.protocol_handler.is_some()
        || image_feature(spec).and_then(|f| f.format.as_deref()) != Some(FORMAT)
        || resolve_channels(spec).is_err()
    {
        return;
    }
    spec.protocol_handler = Some(HANDLER_NAME.to_string());

    let Ok(records) = serde_yaml::from_str::<indexmap::IndexMap<String, Command>>(DATA_COMMANDS)
    else {
        debug_assert!(false, "unparseable data commands");
        return;
    };
    let data = spec
        .services
        .iter_mut()
        .flat_map(|s| s.characteristics.iter_mut())
        .find(|c| is_data_channel(c));
    if let Some(data) = data {
        let mut framing = serde_yaml::Mapping::new();
        framing.insert("scheme".into(), SPOTLED_RECORD_SCHEME.into());
        data.framing = Some(serde_yaml::Value::Mapping(framing));
        data.commands = Some(records);
    }

    // The entities that say what they are and not how they are set.
    for entity in &mut spec.entities {
        if !entity.commands.is_empty() {
            continue;
        }
        let brightness = entity
            .features
            .iter()
            .any(|f| f.as_str() == Some("brightness"));
        match entity.platform.as_deref() {
            Some("light") if brightness => entity
                .commands
                .insert("set_brightness".into(), "set_brightness".into()),
            Some("select") if entity.name.eq_ignore_ascii_case("screen mode") => entity
                .commands
                .insert("select_option".into(), "set_screen_mode".into()),
            _ => continue,
        };
    }
}

fn is_control_channel(c: &Characteristic) -> bool {
    c.properties.contains(&CharacteristicProperty::Notify)
        && c.commands
            .as_ref()
            .is_some_and(|commands| TRANSFER_COMMANDS.iter().all(|n| commands.contains_key(*n)))
}

/// The bulk channel beside it: written without response and nothing else.
fn is_data_channel(c: &Characteristic) -> bool {
    c.properties == [CharacteristicProperty::WriteWithoutResponse]
}

/// The control and data characteristics of the service that has both.
fn resolve_channels(
    spec: &DeviceSpec,
) -> Result<(&Characteristic, &Characteristic), ProtocolError> {
    spec.services
        .iter()
        .find_map(|s| {
            let control = s.characteristics.iter().find(|c| is_control_channel(c))?;
            let data = s.characteristics.iter().find(|c| is_data_channel(c))?;
            Some((control, data))
        })
        .ok_or_else(|| ProtocolError::ImageUploadUnsupported {
            reason: "the spec declares no SPOTLED command and data characteristic pair".to_string(),
        })
}

/// The vendor's checksum: the byte sum, negated when it no longer fits a byte.
/// A sum already below 0x100 goes out as it is.
fn checksum(bytes: &[u8]) -> u8 {
    let sum: u32 = bytes.iter().map(|b| *b as u32).sum();
    if sum > 0xFF {
        (sum as u8).wrapping_neg()
    } else {
        sum as u8
    }
}

/// `length u32 | type u16 | fields | checksum`, the length counting it all.
fn record(kind: u16, fields: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(7 + fields.len());
    out.extend_from_slice(&((7 + fields.len()) as u32).to_be_bytes());
    out.extend_from_slice(&kind.to_be_bytes());
    out.extend_from_slice(fields);
    out.push(checksum(&out));
    out
}

/// The 15-byte header and the records it announces.
fn payload(serial: u8, records: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(HEADER_LEN + records.len());
    out.extend_from_slice(&(HEADER_LEN as u32).to_be_bytes());
    out.extend_from_slice(&DATA_COMMAND);
    out.extend_from_slice(&(serial as u32).to_be_bytes());
    out.extend_from_slice(&(records.len() as u32).to_be_bytes());
    out.push(checksum(&out));
    out.extend_from_slice(records);
    out
}

/// The records of a looping animation, or of a still when there is one frame.
fn animation_records(
    frames: &[&[u8]],
    width: u16,
    height: u16,
    delay_ms: u16,
) -> Result<Vec<u8>, ProtocolError> {
    let count = u16::try_from(frames.len()).map_err(|_| ProtocolError::ImageDimensionsInvalid {
        reason: format!("{} frames is more than the panel can count", frames.len()),
    })?;
    let mut out = record(RECORD_ANIMATION, &count.to_be_bytes());
    for rgb in frames {
        let mut fields = Vec::with_capacity(5 + rgb.len());
        fields.extend_from_slice(&width.to_be_bytes());
        fields.extend_from_slice(&height.to_be_bytes());
        fields.push(DEPTH_RGB888);
        fields.extend_from_slice(rgb);
        out.extend(record(RECORD_FRAME, &fields));
    }
    let [hi, lo] = delay_ms.to_be_bytes();
    out.extend(record(RECORD_TIME, &[0, hi, lo]));
    out.extend(record(RECORD_EFFECT, &[0]));
    Ok(out)
}

/// The conversation that delivers `records`.
fn transfer(
    spec: &DeviceSpec,
    serial: u8,
    records: &[u8],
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
    let (control, data) = resolve_channels(spec)?;
    let bytes = payload(serial, records);
    let total = u32::try_from(bytes.len()).map_err(|_| ProtocolError::ImageDimensionsInvalid {
        reason: "the picture is too large for the panel's length field".to_string(),
    })?;

    let command = |name: &str| -> Result<EncodedWrite, ProtocolError> {
        let command = control
            .commands
            .as_ref()
            .and_then(|c| c.get(name))
            .ok_or_else(|| ProtocolError::CommandNotFound {
                uuid: control.uuid.clone(),
                command: name.to_string(),
            })?;
        let len = total.to_be_bytes();
        let values = HashMap::from([
            ("serial_hi".to_string(), 0.0),
            ("serial_lo".to_string(), serial as f64),
            ("type_hi".to_string(), DATA_COMMAND[0] as f64),
            ("type_lo".to_string(), DATA_COMMAND[1] as f64),
            ("len_b3".to_string(), len[0] as f64),
            ("len_b2".to_string(), len[1] as f64),
            ("len_b1".to_string(), len[2] as f64),
            ("len_b0".to_string(), len[3] as f64),
        ]);
        Ok(EncodedWrite {
            characteristic_uuid: control.uuid.clone(),
            bytes: encode_command_with_bytes(command, &values, &HashMap::new())?,
        })
    };
    // Status 0 is success and the catalogue names no others, so a refusal is
    // whatever else sits where the status goes.
    let acknowledged = |after_write: usize, kind: u8| ReplyWait {
        after_write,
        characteristic_uuid: control.uuid.clone(),
        expect_prefix: vec![0x07, kind, 0x00, serial],
        must_carry: Some(super::ReplyField {
            offset: 4,
            bytes: vec![0x00, DATA_COMMAND[0], DATA_COMMAND[1]],
        }),
        error_prefixes: Vec::new(),
        timeout_ms: REPLY_TIMEOUT_MS,
    };
    Ok(EncodedFrame {
        writes: vec![command(CMD_START)?, command(CMD_FINISH)?],
        packets: 1,
        inter_write_delay_ms: INTER_WRITE_DELAY_MS,
        reply_waits: vec![
            acknowledged(0, REPLY_STARTED),
            acknowledged(1, REPLY_FINISHED),
        ],
        stream: Some(WindowedStream {
            before_write: 1,
            characteristic_uuid: data.uuid.clone(),
            bytes,
            chunk: CHUNK.min(max_payload_per_write),
            window_query: query_write(control, CMD_BUFFER_SIZE)?,
            window_reply_prefix: vec![0x09, REPLY_BUFFER_SIZE],
            window_offset: 5,
            resume_prefix: vec![
                0x0A,
                REPLY_CONTINUE,
                0x00,
                serial,
                DATA_COMMAND[0],
                DATA_COMMAND[1],
            ],
            resume_offset: 6,
            notify_characteristic_uuid: control.uuid.clone(),
            timeout_ms: REPLY_TIMEOUT_MS,
        }),
        ..Default::default()
    })
}

fn query_write(control: &Characteristic, name: &str) -> Result<EncodedWrite, ProtocolError> {
    let bytes = control
        .commands
        .as_ref()
        .and_then(|c| c.get(name))
        .and_then(|c| c.value.clone())
        .ok_or_else(|| ProtocolError::CommandNotFound {
            uuid: control.uuid.clone(),
            command: name.to_string(),
        })?;
    Ok(EncodedWrite {
        characteristic_uuid: control.uuid.clone(),
        bytes,
    })
}

/// The panel matches replies by serial, and its own counter is one byte wide.
fn serial_for(frame_index: u32) -> u8 {
    (frame_index % 255) as u8 + 1
}

/// The canvas as the record's two u16 fields.
fn dimensions(width: u32, height: u32) -> Result<(u16, u16), ProtocolError> {
    match (u16::try_from(width), u16::try_from(height)) {
        (Ok(w), Ok(h)) => Ok((w, h)),
        _ => Err(ProtocolError::ImageDimensionsInvalid {
            reason: format!("{width}x{height} is larger than the panel can address"),
        }),
    }
}

/// [`super::FrameEncoder`] for SPOTLED panels: one picture.
pub fn encode_image(
    spec: &DeviceSpec,
    rgb: &[u8],
    width: u32,
    height: u32,
    frame_index: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    validate_rgb_canvas(spec, rgb, width, height)?;
    let (w, h) = dimensions(width, height)?;
    let records = animation_records(&[rgb], w, h, 0)?;
    transfer(
        spec,
        serial_for(frame_index),
        &records,
        max_payload_per_write,
    )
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
    for rgb in frames {
        validate_rgb_canvas(spec, rgb, width, height)?;
    }
    let (w, h) = dimensions(width, height)?;
    let delay = u16::try_from(delay_ms).unwrap_or(u16::MAX);
    let records = animation_records(frames, w, h, delay)?;
    transfer(spec, serial_for(0), &records, max_payload_per_write)
}

/// [`super::ExchangeEncoder`] for [`SPOTLED_RECORD_SCHEME`]: one setting, as
/// the record that carries it. `fields` is the command's encoded template.
pub fn encode_exchange(
    spec: &DeviceSpec,
    command_name: &str,
    fields: &[u8],
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    let kind = match command_name {
        "set_brightness" => RECORD_BRIGHTNESS,
        "set_screen_mode" => RECORD_SCREEN_MODE,
        other => {
            return Err(ProtocolError::UnsupportedCommandEncoding(format!(
                "no data record is known for '{other}'"
            )))
        }
    };
    transfer(
        spec,
        serial_for(0),
        &record(kind, fields),
        max_payload_per_write,
    )
}

/// The query that makes a panel state its size, for [`decode_panel_size`].
pub fn panel_query(spec: &DeviceSpec, _seconds_of_day: u32) -> Result<PanelQuery, ProtocolError> {
    let (control, _) = resolve_channels(spec)?;
    Ok(PanelQuery {
        write: query_write(control, CMD_DISPLAY_INFO)?,
        notify_characteristic_uuid: control.uuid.clone(),
    })
}

/// DisplayInfo: width and height, big-endian, at bytes 5 and 7.
pub fn decode_panel_size(notifications: &[Vec<u8>]) -> Option<(u32, u32)> {
    notifications.iter().find_map(|reply| {
        if reply.len() < 9 || reply[1] != REPLY_DISPLAY_INFO || reply[4] != 0 {
            return None;
        }
        let width = u16::from_be_bytes([reply[5], reply[6]]) as u32;
        let height = u16::from_be_bytes([reply[7], reply[8]]) as u32;
        (width > 0 && height > 0).then_some((width, height))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use sha2::{Digest, Sha256};

    fn hex(text: &str) -> Vec<u8> {
        text.split_whitespace()
            .map(|b| u8::from_str_radix(b, 16).unwrap())
            .collect()
    }

    /// The spec's `synthetic_three_frame_vector`, whole.
    #[test]
    fn three_primary_frames_serialize_to_the_specs_vector() {
        let frames: Vec<Vec<u8>> = [[255, 0, 0], [0, 255, 0], [0, 0, 255]]
            .iter()
            .map(|c: &[u8; 3]| c.repeat(96 * 16))
            .collect();
        let slices: Vec<&[u8]> = frames.iter().map(Vec::as_slice).collect();
        let records = animation_records(&slices, 96, 16, 200).unwrap();
        let bytes = payload(1, &records);
        assert_eq!(
            bytes[..HEADER_LEN],
            hex("00 00 00 0f 80 04 00 00 00 01 00 00 36 3f f7")
        );
        assert_eq!(bytes[15..24], hex("00 00 00 09 00 0b 00 03 17"));
        assert!(bytes.ends_with(&hex(
            "00 00 00 0a 00 07 00 00 c8 d9 00 00 00 08 00 08 00 10"
        )));
        assert_eq!(bytes.len(), 13_902);
        let digest: String = Sha256::digest(&bytes)
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect();
        assert_eq!(
            digest,
            "b5ea06e26a8327c98d799fd9c5df1d7587ec828b006010e9010fd61e0f53d5d6"
        );
    }

    #[test]
    fn a_header_with_nothing_after_it_matches_the_spec() {
        assert_eq!(
            payload(1, &[]),
            hex("00 00 00 0f 80 04 00 00 00 01 00 00 00 00 94")
        );
    }

    #[test]
    fn a_small_sum_is_not_negated() {
        assert_eq!(checksum(&[0xFF]), 0xFF);
        assert_eq!(checksum(&[0xFF, 0x01]), 0x00);
        assert_eq!(checksum(&[0xFF, 0x02]), 0xFF);
        assert_eq!(
            record(RECORD_BRIGHTNESS, &[50]),
            hex("00 00 00 08 00 0e 32 48")
        );
    }

    #[test]
    fn a_panel_states_its_size_in_display_info() {
        let version = hex("0f 11 00 00 00 00 18 00 01 00 a0 02 21 01 8a");
        let info = hex("0d 13 00 01 00 00 60 00 10 ff 14 64 01");
        assert_eq!(decode_panel_size(&[version.clone(), info]), Some((96, 16)));
        assert_eq!(decode_panel_size(&[version]), None);
        assert_eq!(decode_panel_size(&[vec![], vec![0x0D, 0x13]]), None);
    }
}
