// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! iBBQ-family reply rules that the spec's declarative format cannot express.

use crate::codec::types::{self, DecodedValue, DecodedValues};
use crate::error::ProtocolError;
use crate::spec::types::{Characteristic, FormatField, ValueType};

const BATTERY_REPLY: u8 = 0x24;
// The vendored spec reserves exactly -10; other negative readings stay numeric.
const PROBE_DISCONNECTED: i64 = -10;
const PROBE_NAMES: [&str; 6] = [
    "probe_1_temp",
    "probe_2_temp",
    "probe_3_temp",
    "probe_4_temp",
    "probe_5_temp",
    "probe_6_temp",
];

/// Decode the two iBBQ layouts whose field signatures identify the protocol.
/// Other characteristics continue through the generic spec decoder.
pub(super) fn decode_value(
    characteristic: &Characteristic,
    bytes: &[u8],
) -> Option<Result<DecodedValues, ProtocolError>> {
    let fields = characteristic.format.as_deref()?;
    if is_realtime_data(fields) {
        return Some(decode_realtime(bytes, fields));
    }
    if is_settings_result(fields) {
        return Some(match bytes.first() {
            Some(&BATTERY_REPLY) => types::decode_all_fields(bytes, fields),
            Some(_) => Ok(DecodedValues::new()),
            None => Err(ProtocolError::BufferTooShort { needed: 1, got: 0 }),
        });
    }
    None
}

fn is_realtime_data(fields: &[FormatField]) -> bool {
    fields.len() == PROBE_NAMES.len()
        && fields.iter().enumerate().all(|(index, field)| {
            field.name == PROBE_NAMES[index]
                && field.offset == index * 2
                && field.length == 2
                && field.field_type == ValueType::Int16
        })
}

fn is_settings_result(fields: &[FormatField]) -> bool {
    let layout = [
        ("reply_type", 0, 1, ValueType::Uint8),
        ("battery_voltage_raw", 1, 2, ValueType::Uint16),
        ("battery_max_raw", 3, 2, ValueType::Uint16),
    ];
    fields.len() == layout.len()
        && fields
            .iter()
            .zip(layout)
            .all(|(field, (name, offset, length, kind))| {
                field.name == name
                    && field.offset == offset
                    && field.length == length
                    && field.field_type == kind
            })
}

/// A realtime frame is one 2-byte reading per probe the unit has (the spec:
/// `num_probes = data_length / 2`), so it carries FEWER probes than the
/// layout's six on a smaller unit — those are omitted — but never half of
/// one: an odd-length or empty frame is malformed and fails.
fn decode_realtime(bytes: &[u8], fields: &[FormatField]) -> Result<DecodedValues, ProtocolError> {
    types::decode_leading_fields(bytes, fields).map(|decoded| {
        let mut values = DecodedValues::new();
        for (name, value) in decoded.iter() {
            let value = match value {
                DecodedValue::Int(PROBE_DISCONNECTED) => {
                    DecodedValue::Status("disconnected".to_string())
                }
                other => other.clone(),
            };
            values.insert(name.clone(), value);
        }
        values
    })
}
