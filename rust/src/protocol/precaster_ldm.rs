// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! What a Precaster laser distance meter (Johnson LDM330 and siblings) needs
//! that its spec can state only in prose.
//!
//! The meter asks its client two questions on the characteristic its readings
//! arrive on: `Ztest01` (send the init frame again) and, about every five
//! seconds, `Ztest02` (still there?). Left unanswered it announces `Zbleoff`
//! and goes. And a reading is a decimal number spelled in ASCII, which the
//! format vocabulary can only call a string.
//!
//! Recognised by characteristic and field layout, not by a handler name: the
//! spec declares none. The bytes sent are the spec's own commands.

use crate::codec::types::{DecodedValue, DecodedValues};
use crate::spec::types::{Characteristic, DeviceSpec, FormatField, ValueType};

const COMMAND: &str = "0000f151-0000-1000-8000-00805f9b34fb";
const DATA: &str = "0000f154-0000-1000-8000-00805f9b34fb";

const DISTANCE: &str = "distance_m";
const DISPLAY_UNIT: &str = "display_unit";

/// What the meter says, and the spec command that answers it.
const ANSWERS: [(&[u8], &str); 2] = [(b"Ztest01", "init"), (b"Ztest02", "link_keepalive")];

/// A notification that must be answered, and the write that answers it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AutoReply {
    pub service_uuid: String,
    /// The characteristic the question arrives on.
    pub notify_uuid: String,
    /// The bytes a notification opens with when it is this question.
    pub prefix: Vec<u8>,
    pub write_uuid: String,
    pub write: Vec<u8>,
}

/// The questions this spec's device asks for as long as it is connected.
/// Empty for every device but these meters.
pub fn auto_replies(spec: &DeviceSpec) -> Vec<AutoReply> {
    let find = |uuid: &'static str| move |c: &&Characteristic| c.uuid.eq_ignore_ascii_case(uuid);
    let mut replies = Vec::new();
    for service in &spec.services {
        let characteristics = &service.characteristics;
        let (Some(data), Some(command)) = (
            characteristics.iter().find(find(DATA)),
            characteristics.iter().find(find(COMMAND)),
        ) else {
            continue;
        };
        for (prefix, name) in ANSWERS {
            let Some(write) = command
                .commands
                .as_ref()
                .and_then(|commands| commands.get(name)?.value.clone())
            else {
                continue;
            };
            replies.push(AutoReply {
                service_uuid: service.uuid.clone(),
                notify_uuid: data.uuid.clone(),
                prefix: prefix.to_vec(),
                write_uuid: command.uuid.clone(),
                write,
            });
        }
    }
    replies
}

/// Read a measurement frame, or `None` when `characteristic` is not the
/// meter's. Anything on it that is not a measurement decodes to nothing, which
/// callers read as "keep the last state".
///
/// The number is parsed wherever its point falls. The spec's `format_match`
/// wants it at byte 3, which a reading of 100 m or more need not honour.
pub(super) fn decode_value(characteristic: &Characteristic, bytes: &[u8]) -> Option<DecodedValues> {
    let fields = characteristic.format.as_deref()?;
    if !characteristic.uuid.eq_ignore_ascii_case(DATA)
        || !has_field(fields, DISTANCE, 1, 6, ValueType::String)
        || !has_field(fields, DISPLAY_UNIT, 7, 1, ValueType::Uint8)
    {
        return None;
    }
    let mut decoded = DecodedValues::new();
    if let Some(meters) = bytes.get(1..7).and_then(parse_meters) {
        decoded.insert(DISTANCE.into(), meters);
        if let Some(unit) = bytes.get(7) {
            decoded.insert(DISPLAY_UNIT.into(), DecodedValue::Uint(u64::from(*unit)));
        }
    }
    Some(decoded)
}

fn has_field(
    fields: &[FormatField],
    name: &str,
    offset: usize,
    length: usize,
    kind: ValueType,
) -> bool {
    fields
        .iter()
        .any(|f| f.name == name && f.offset == offset && f.length == length && f.field_type == kind)
}

/// Digits with exactly one point, and nothing else `f64` would take (`inf`,
/// `1e5`, a sign).
fn parse_meters(text: &[u8]) -> Option<DecodedValue> {
    let point = text.iter().position(|b| *b == b'.')?;
    let (whole, rest) = text.split_at(point);
    let places = &rest[1..];
    if !whole.iter().chain(places).all(u8::is_ascii_digit) {
        return None;
    }
    Some(DecodedValue::Decimal {
        value: std::str::from_utf8(text).ok()?.parse().ok()?,
        places: places.len() as u32,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::device_api::{decode_value as decode_over_ffi, spec_ble_handshake};
    use crate::spec::parser::parse_device_spec;

    const F150: &str = "0000f150-0000-1000-8000-00805f9b34fb";

    /// The vendored spec's shape, cut down to what this module reads.
    const YAML: &str = r#"
device:
  name: "Laser Distance Meter"
  manufacturer: "Precaster"
  manufacturer_status: "active"
  protocol: "ble"
  identification:
    local_name_prefix: "Laser Distance Meter"
services:
  - uuid: "0000f150-0000-1000-8000-00805f9b34fb"
    name: "LDM"
    initialization:
      - characteristic: "0000f154-0000-1000-8000-00805f9b34fb"
        subscribe: true
    characteristics:
      - uuid: "0000f151-0000-1000-8000-00805f9b34fb"
        name: "command_rx"
        properties: ["write"]
        commands:
          init:
            description: "Init"
            value: [0x03, 0x0D, 0x0A, 0x03, 0x0D, 0x0A]
          link_keepalive:
            description: "Link"
            value: [0x23, 0x0A, 0x4C, 0x69, 0x6E, 0x6B, 0, 0, 0, 0, 0, 0, 0xBB]
      - uuid: "0000f154-0000-1000-8000-00805f9b34fb"
        name: "data_tx"
        properties: ["notify"]
        format_match: {offset: 3, value: 0x2E}
        format:
          - {offset: 0, length: 1, name: "frame_prefix", type: "uint8"}
          - {offset: 1, length: 6, name: "distance_m", type: "string", unit: "m"}
          - offset: 7
            length: 1
            name: "display_unit"
            type: "uint8"
            values: {0x61: "m", 0x62: "ft"}
"#;

    fn decode(bytes: &[u8]) -> Vec<crate::api::device_api::DecodedValueDto> {
        decode_over_ffi(
            Some(YAML.into()),
            Some(F150.into()),
            DATA.into(),
            bytes.to_vec(),
        )
        .unwrap()
    }

    #[test]
    fn a_captured_reading_is_a_number_of_meters() {
        let values = decode(b"A02.509b\0\0");
        let distance = values.iter().find(|v| v.name == DISTANCE).unwrap();
        assert_eq!(distance.decoded_number, Some(2.509));
        assert_eq!(distance.decoded_text.as_deref(), Some("2.509"));
        assert_eq!(distance.unit.as_deref(), Some("m"));
        let unit = values.iter().find(|v| v.name == DISPLAY_UNIT).unwrap();
        assert_eq!(unit.value_label.as_deref(), Some("ft"));
        // The places the meter gave, a trailing zero among them.
        let round = decode(b"A02.500b\0\0");
        assert_eq!(round[0].decoded_text.as_deref(), Some("2.500"));
        assert_eq!(round[0].decimals, Some(3));
        // The unidentified prefix byte is not a reading.
        assert_eq!(values.len(), 2);
    }

    #[test]
    fn the_point_may_fall_anywhere() {
        for (frame, meters) in [
            (b"B12.345a\0\0", 12.345),
            (b"C100.25a\0\0", 100.25),
            (b"A0.0500a\0\0", 0.05),
        ] {
            assert_eq!(decode(frame)[0].decoded_number, Some(meters));
        }
    }

    #[test]
    fn a_frame_that_is_not_a_reading_leaves_the_last_one_alone() {
        for frame in [
            &b"Ztest01\0\0\0"[..],
            b"Ztest02\0\0\0",
            b"Zbleoff\0\0\0",
            b"error1\0\0\0\0",
            b"A-2.509b\0\0",
            b"A1.5e10b\0\0",
            b"A02.5",
            b"",
        ] {
            assert!(decode(frame).is_empty(), "{frame:?}");
        }
    }

    #[test]
    fn both_questions_are_answered_with_the_specs_own_frames() {
        let replies = spec_ble_handshake(YAML.into()).unwrap().replies;
        let said: Vec<_> = replies
            .iter()
            .map(|r| (r.prefix.as_slice(), r.write.as_slice()))
            .collect();
        assert_eq!(
            said,
            [
                (&b"Ztest01"[..], &[0x03, 0x0D, 0x0A, 0x03, 0x0D, 0x0A][..]),
                (b"Ztest02", b"#\nLink\0\0\0\0\0\0\xBB"),
            ]
        );
        assert!(replies.iter().all(|r| r.service_uuid == F150
            && r.notify_characteristic_uuid == DATA
            && r.write_characteristic_uuid == COMMAND));
    }

    #[test]
    fn another_device_is_asked_nothing() {
        let other = YAML.replace("0000f154", "0000f155");
        assert!(auto_replies(&parse_device_spec(&other).unwrap()).is_empty());
    }
}
