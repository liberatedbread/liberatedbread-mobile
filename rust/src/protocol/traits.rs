// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Device protocol trait — the interface every device protocol must implement.

use crate::codec::types::DecodedValues;
use crate::error::ProtocolError;
use indexmap::IndexMap;
use std::collections::HashMap;

/// How a decoded field should be presented, as declared by the spec.
///
/// Separate from the decoded value itself because numeric decoding stays
/// lossless: the raw integer the device sent is still available, and the caller
/// applies the conversion. A reading is only meaningful with both halves — raw
/// 2350 with `scale: 0.01` and `unit: "°C"` is 23.5 °C. A status value that
/// replaces a measurement has no numeric conversion to apply.
#[derive(Debug, Clone, PartialEq)]
pub struct FieldMeta {
    pub name: String,
    pub scale: Option<f64>,
    /// Additive term completing the linear transform
    /// `value = raw * scale + value_offset`.
    pub value_offset: Option<f64>,
    pub unit: Option<String>,
    /// Code table for an enumerated field: raw value (as a decimal string) →
    /// human name. The caller looks up the value it actually decoded; the
    /// table itself does not cross the FFI, only the resolved name does.
    pub values: Option<IndexMap<String, String>>,
    /// The spec's `unit_source` verbatim (`fixed` | `device_setting`). When
    /// it is `device_setting` the wire unit is not a constant of the
    /// protocol, so [`Self::unit`] must not be presented as fact.
    pub unit_source: Option<String>,
}

/// A device protocol knows how to encode commands and decode responses
/// for a specific BLE device.
pub trait DeviceProtocol: Send + Sync {
    /// Encode a named command with parameters into bytes for a BLE write.
    fn encode_command(
        &self,
        char_uuid: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
    ) -> Result<Vec<u8>, ProtocolError>;

    /// Encode a named command into ordered BLE writes. Most commands need
    /// one; packetized transports such as BLE-MIDI need several.
    fn encode_command_writes(
        &self,
        char_uuid: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
    ) -> Result<Vec<Vec<u8>>, ProtocolError> {
        Ok(vec![self.encode_command(
            char_uuid,
            command_name,
            params,
        )?])
    }

    /// Decode raw bytes from a BLE read/notify into named values.
    fn decode_value(&self, char_uuid: &str, bytes: &[u8]) -> Result<DecodedValues, ProtocolError>;

    /// [`Self::decode_value`] given the records that came just before, oldest
    /// first, for a protocol whose reading takes more than one: a cadence
    /// sensor sends running totals, and a rate is the difference of two.
    ///
    /// Defaults to ignoring them.
    fn decode_after(
        &self,
        char_uuid: &str,
        _recent: &[Vec<u8>],
        bytes: &[u8],
    ) -> Result<DecodedValues, ProtocolError> {
        self.decode_value(char_uuid, bytes)
    }

    /// List available command names for a characteristic, in the order the
    /// spec declares them. Callers must not sort: the order is the author's.
    fn commands_for_characteristic(&self, char_uuid: &str) -> Vec<String>;

    /// List format field names for a characteristic, in `format` order (which
    /// is also the device's byte order). Callers must not sort.
    fn fields_for_characteristic(&self, char_uuid: &str) -> Vec<String>;

    /// Presentation metadata for each format field, in the same order as
    /// [`Self::fields_for_characteristic`].
    ///
    /// Defaults to empty, for a protocol whose values say all there is to say.
    fn field_meta_for_characteristic(&self, _char_uuid: &str) -> Vec<FieldMeta> {
        Vec::new()
    }
}
