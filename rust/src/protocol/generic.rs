// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Generic protocol implementation driven entirely by a device spec YAML.
//! Works for any device whose protocol is fully described by the spec.

use super::traits::{DeviceProtocol, FieldMeta};
use crate::codec::types::{self, DecodedValues};
use crate::error::ProtocolError;
use crate::spec::types::{Characteristic, Command, DeviceSpec};
use std::collections::HashMap;
use std::sync::Arc;

/// A protocol implementation that derives all behavior from a `DeviceSpec`.
pub struct GenericProtocol {
    /// Shared, not owned: `select_protocol` serves every FFI call from a
    /// process-wide cache of `Arc<DeviceSpec>`, and holding the `Arc` here
    /// means constructing a protocol clones a refcount instead of
    /// deep-cloning the whole spec tree on each encode/decode hop.
    spec: Arc<DeviceSpec>,

    /// When set, encode lookups are confined to this service. Characteristic
    /// UUIDs repeat across services with different command tables, and a
    /// caller that names the service (the group runner carries the resolved
    /// action's own pair) must not have its command resolved against a twin
    /// declared under another service. `None` keeps the historical
    /// whole-spec search the per-characteristic control widgets rely on.
    service_scope: Option<String>,
}

impl GenericProtocol {
    pub fn new(spec: Arc<DeviceSpec>) -> Self {
        Self {
            spec,
            service_scope: None,
        }
    }

    /// A protocol whose encode lookups are confined to `service_uuid` when
    /// one is given; identical to [`Self::new`] otherwise.
    pub fn scoped(spec: Arc<DeviceSpec>, service_uuid: Option<String>) -> Self {
        Self {
            spec,
            service_scope: service_uuid,
        }
    }
}

impl GenericProtocol {
    fn command_bytes(
        &self,
        char_uuid: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
        credentials: &HashMap<String, Vec<u8>>,
    ) -> Result<(&Characteristic, &Command, Vec<u8>), ProtocolError> {
        // First, before a lookup can answer anything else: every send on the
        // spec-driven path comes through here, and a read-only handler's spec
        // has nothing that may leave by it.
        super::readonly::refuse_generic_send(&self.spec, command_name)?;
        let found = match self.service_scope.as_deref() {
            Some(scope) => self.spec.find_writable_characteristic_in(scope, char_uuid),
            None => self.spec.find_writable_characteristic(char_uuid),
        };
        let (_, characteristic) = found.ok_or_else(|| ProtocolError::CharacteristicNotFound {
            uuid: char_uuid.to_string(),
        })?;
        let commands =
            characteristic
                .commands
                .as_ref()
                .ok_or_else(|| ProtocolError::NoCommands {
                    uuid: char_uuid.to_string(),
                })?;
        let command = commands
            .get(command_name)
            .ok_or_else(|| ProtocolError::CommandNotFound {
                uuid: char_uuid.to_string(),
                command: command_name.to_string(),
            })?;
        if let Some(kind) = types::unsupported_write_kind(characteristic, command) {
            return Err(ProtocolError::UnsupportedCommandEncoding(kind));
        }
        Ok((
            characteristic,
            command,
            types::encode_command_with_bytes(command, params, credentials)?,
        ))
    }

    /// [`DeviceProtocol::encode_command_writes`] for a command that carries
    /// stored `credentials`, by credential name.
    pub fn encode_command_writes_with_credentials(
        &self,
        char_uuid: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
        credentials: &HashMap<String, Vec<u8>>,
    ) -> Result<Vec<Vec<u8>>, ProtocolError> {
        let (characteristic, command, bytes) =
            self.command_bytes(char_uuid, command_name, params, credentials)?;
        let serial = named_serial(params);
        let scheme = types::framing_scheme_name(characteristic);
        if scheme
            .as_deref()
            .is_some_and(types::exchange_framing_scheme)
        {
            return Err(ProtocolError::UnsupportedCommandEncoding(
                "a command the device must answer part way through".to_string(),
            ));
        }
        if scheme.as_deref() == Some(super::orba_midi::SCHEME) {
            return super::orba_midi::encode_command(characteristic, &bytes, serial.unwrap_or(0));
        }
        let framed =
            super::image_upload::frame_sent_command(characteristic, command, bytes, serial)?;
        Ok(match types::plain_chunk_limit(characteristic) {
            Some(limit) => framed.chunks(limit).map(<[u8]>::to_vec).collect(),
            None => vec![framed],
        })
    }
}

/// The serial a caller named through the `sn` parameter, as a framing byte.
fn named_serial(params: &HashMap<String, f64>) -> Option<u8> {
    params.get("sn").map(|sn| (*sn as u64 % 256) as u8)
}

impl DeviceProtocol for GenericProtocol {
    fn encode_command(
        &self,
        char_uuid: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
    ) -> Result<Vec<u8>, ProtocolError> {
        let (characteristic, command, bytes) =
            self.command_bytes(char_uuid, command_name, params, &HashMap::new())?;
        // The same predicate the entity/locator gates ask, so nothing they
        // offer can reach this refusal.
        if types::requires_ordered_writes(characteristic, command) {
            return Err(ProtocolError::UnsupportedCommandEncoding(
                "a command that takes several ordered writes".to_string(),
            ));
        }
        super::image_upload::frame_sent_command(
            characteristic,
            command,
            bytes,
            named_serial(params),
        )
    }

    fn encode_command_writes(
        &self,
        char_uuid: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
    ) -> Result<Vec<Vec<u8>>, ProtocolError> {
        self.encode_command_writes_with_credentials(
            char_uuid,
            command_name,
            params,
            &HashMap::new(),
        )
    }

    fn decode_value(&self, char_uuid: &str, bytes: &[u8]) -> Result<DecodedValues, ProtocolError> {
        let (_, characteristic) = self
            .spec
            .find_decodable_characteristic_in(self.service_scope.as_deref(), char_uuid)
            .ok_or_else(|| ProtocolError::CharacteristicNotFound {
                uuid: char_uuid.to_string(),
            })?;

        let format = characteristic
            .format
            .as_ref()
            .ok_or_else(|| ProtocolError::NoFormat {
                uuid: char_uuid.to_string(),
            })?;

        if let Some(decoded) = super::anova_mini::decode_value(&self.spec, characteristic, bytes)
            .or_else(|| super::hunter_node::decode_value(&self.spec, characteristic, bytes))
            .or_else(|| super::dohm::decode_value(characteristic, bytes))
        {
            return decoded;
        }

        // Before `format_match`, which would turn away a long reading.
        if let Some(decoded) = super::precaster_ldm::decode_value(characteristic, bytes) {
            return Ok(decoded);
        }

        if let Some(decoded) = super::ble_session::decode_state(&self.spec, format, bytes) {
            return Ok(decoded);
        }

        // Another kind of frame on the same characteristic: nothing to say,
        // which callers read as "keep the last state".
        if !super::ble_stream::applies(&self.spec, self.service_scope.as_deref(), char_uuid)
            && characteristic
                .format_match
                .as_ref()
                .is_some_and(|m| !m.matches(bytes))
        {
            return Ok(DecodedValues::new());
        }

        if let Some(decoded) = super::ibbq::decode_value(characteristic, bytes) {
            return decoded;
        }

        if super::ble_stream::applies(&self.spec, self.service_scope.as_deref(), char_uuid) {
            let mut decoded = DecodedValues::new();
            for frame in super::ble_stream::FrameStream::default().push(bytes) {
                if characteristic
                    .format_match
                    .as_ref()
                    .is_some_and(|m| !m.matches(&frame))
                {
                    continue;
                }
                // Firmware extends the dash payload. Do not decode checksum
                // bytes as fields or reject older, shorter payloads.
                let payload_end = frame.len() - 2;
                for field in format
                    .iter()
                    .filter(|field| field.offset + field.length <= payload_end)
                {
                    let values = types::decode_all_fields(
                        &frame[..payload_end],
                        std::slice::from_ref(field),
                    )?;
                    for (name, value) in values.iter() {
                        decoded.insert(name.clone(), value.clone());
                    }
                }
            }
            return Ok(decoded);
        }
        types::decode_all_fields(bytes, format)
    }

    fn commands_for_characteristic(&self, char_uuid: &str) -> Vec<String> {
        self.spec
            .find_writable_characteristic(char_uuid)
            .and_then(|(_, c)| c.commands.as_ref())
            .map(|cmds| cmds.keys().cloned().collect())
            .unwrap_or_default()
    }

    fn fields_for_characteristic(&self, char_uuid: &str) -> Vec<String> {
        self.spec
            .find_decodable_characteristic_in(self.service_scope.as_deref(), char_uuid)
            .and_then(|(_, c)| c.format.as_ref())
            .map(|fields| fields.iter().map(|f| f.name.clone()).collect())
            .unwrap_or_default()
    }

    fn field_meta_for_characteristic(&self, char_uuid: &str) -> Vec<FieldMeta> {
        self.spec
            .find_decodable_characteristic_in(self.service_scope.as_deref(), char_uuid)
            .and_then(|(_, c)| c.format.as_ref())
            .map(|fields| {
                fields
                    .iter()
                    .map(|f| FieldMeta {
                        name: f.name.clone(),
                        scale: f.scale,
                        value_offset: f.value_offset,
                        unit: f.unit.clone(),
                        values: f.values.clone(),
                        unit_source: f.unit_source.clone(),
                    })
                    .collect()
            })
            .unwrap_or_default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::codec::types::DecodedValue;
    use crate::spec::parser::parse_device_spec;

    fn example_spec() -> DeviceSpec {
        parse_device_spec(
            r#"
device:
  name: "Test Bulb"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
  identification:
    local_name_prefix: "TEST_"
    service_uuids:
      - "0000fff0-0000-1000-8000-00805f9b34fb"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write"]
        commands:
          set_brightness:
            description: "Set brightness"
            template: [0x02, "{brightness}"]
            parameters:
              brightness:
                type: "uint8"
                min: 0
                max: 100
          power_on:
            description: "Turn on"
            value: [0x01, 0x01]
          zone_reset:
            description: "Reset zones"
            value: [0x04, 0x00]
          power_off:
            description: "Turn off"
            value: [0x01, 0x00]
          alarm_test:
            description: "Test the alarm"
            value: [0x05, 0x01]
          fade_stop:
            description: "Stop fading"
            value: [0x06, 0x00]
      - uuid: "0000fff2-0000-1000-8000-00805f9b34fb"
        name: "Status"
        properties: ["read", "notify"]
        format:
          - offset: 0
            length: 1
            name: "power_state"
            type: "bool"
          - offset: 1
            length: 1
            name: "brightness"
            type: "uint8"
"#,
        )
        .unwrap()
    }

    #[test]
    fn short_generic_fixed_width_reply_is_an_error() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));

        assert!(matches!(
            proto.decode_value("0000fff2-0000-1000-8000-00805f9b34fb", &[1]),
            Err(ProtocolError::BufferTooShort { needed: 2, got: 1 })
        ));
    }

    #[test]
    fn encode_fixed_command() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        let bytes = proto
            .encode_command(
                "0000fff1-0000-1000-8000-00805f9b34fb",
                "power_on",
                &HashMap::new(),
            )
            .unwrap();
        assert_eq!(bytes, vec![0x01, 0x01]);
    }

    /// One characteristic UUID under two services, with different command
    /// tables — the vendor-channel reuse case. A scoped protocol must answer
    /// from the named service; the unscoped one keeps the historical
    /// document-order answer the per-characteristic widgets rely on.
    #[test]
    fn a_service_scope_resolves_the_named_services_twin() {
        let spec = Arc::new(
            parse_device_spec(
                r#"
device:
  name: "Twin"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "0000aaa0-0000-1000-8000-00805f9b34fb"
    name: "Channel A"
    characteristics:
      - uuid: "0000ffe1-0000-1000-8000-00805f9b34fb"
        name: "A"
        properties: ["write"]
        commands:
          go:
            description: "A's go"
            value: [0xA0]
  - uuid: "0000bbb0-0000-1000-8000-00805f9b34fb"
    name: "Channel B"
    characteristics:
      - uuid: "0000ffe1-0000-1000-8000-00805f9b34fb"
        name: "B"
        properties: ["write"]
        commands:
          go:
            description: "B's go"
            value: [0xB0]
"#,
            )
            .unwrap(),
        );
        let char_uuid = "0000ffe1-0000-1000-8000-00805f9b34fb";

        let scoped_b = GenericProtocol::scoped(
            Arc::clone(&spec),
            Some("0000bbb0-0000-1000-8000-00805f9b34fb".to_string()),
        );
        assert_eq!(
            scoped_b
                .encode_command(char_uuid, "go", &HashMap::new())
                .unwrap(),
            vec![0xB0]
        );

        // A short-form spelling of the same service names the same twin —
        // callers hand back what discovery reported.
        let scoped_short = GenericProtocol::scoped(Arc::clone(&spec), Some("aaa0".to_string()));
        assert_eq!(
            scoped_short
                .encode_command(char_uuid, "go", &HashMap::new())
                .unwrap(),
            vec![0xA0]
        );

        // A scope naming a service the spec does not declare resolves nothing
        // rather than falling back to a twin the caller did not mean.
        let scoped_wrong = GenericProtocol::scoped(Arc::clone(&spec), Some("cccc".to_string()));
        assert!(scoped_wrong
            .encode_command(char_uuid, "go", &HashMap::new())
            .is_err());

        let unscoped = GenericProtocol::new(spec);
        assert_eq!(
            unscoped
                .encode_command(char_uuid, "go", &HashMap::new())
                .unwrap(),
            vec![0xA0]
        );
    }

    #[test]
    fn encode_template_command() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        let params = HashMap::from([("brightness".into(), 50.0)]);
        let bytes = proto
            .encode_command(
                "0000fff1-0000-1000-8000-00805f9b34fb",
                "set_brightness",
                &params,
            )
            .unwrap();
        assert_eq!(bytes, vec![0x02, 50]);
    }

    #[test]
    fn decode_status() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        let values = proto
            .decode_value("0000fff2-0000-1000-8000-00805f9b34fb", &[1, 80])
            .unwrap();
        assert_eq!(values["power_state"], DecodedValue::Bool(true));
        assert_eq!(values["brightness"], DecodedValue::Uint(80));
    }

    /// Asserts declaration order, unsorted.
    ///
    /// Six commands, declared in an order that is neither alphabetical nor
    /// reverse-alphabetical. Size is the point: with two entries a regression
    /// to `HashMap` would still produce the expected order about half the time,
    /// so CI would flake instead of failing. With six there are 720 orders and
    /// only one passes, so losing document order fails essentially every run.
    #[test]
    fn list_commands_keeps_declaration_order() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        let cmds = proto.commands_for_characteristic("0000fff1-0000-1000-8000-00805f9b34fb");
        assert_eq!(
            cmds,
            vec![
                "set_brightness",
                "power_on",
                "zone_reset",
                "power_off",
                "alarm_test",
                "fade_stop",
            ]
        );
    }

    #[test]
    fn uuid_matching_is_case_insensitive() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        let bytes = proto
            .encode_command(
                "0000FFF1-0000-1000-8000-00805F9B34FB",
                "power_on",
                &HashMap::new(),
            )
            .unwrap();
        assert_eq!(bytes, vec![0x01, 0x01]);
    }

    // ── error paths (M4): each lookup failure must be its own typed error ──

    const UNKNOWN_UUID: &str = "0000dead-0000-1000-8000-00805f9b34fb";
    const COMMAND_UUID: &str = "0000fff1-0000-1000-8000-00805f9b34fb";
    const STATUS_UUID: &str = "0000fff2-0000-1000-8000-00805f9b34fb";

    #[test]
    fn encode_unknown_characteristic_returns_characteristic_not_found() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        match proto.encode_command(UNKNOWN_UUID, "power_on", &HashMap::new()) {
            Err(ProtocolError::CharacteristicNotFound { uuid }) => {
                assert_eq!(uuid, UNKNOWN_UUID);
            }
            other => panic!("expected CharacteristicNotFound, got {other:?}"),
        }
    }

    #[test]
    fn decode_unknown_characteristic_returns_characteristic_not_found() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        match proto.decode_value(UNKNOWN_UUID, &[1]) {
            Err(ProtocolError::CharacteristicNotFound { uuid }) => {
                assert_eq!(uuid, UNKNOWN_UUID);
            }
            other => panic!("expected CharacteristicNotFound, got {other:?}"),
        }
    }

    #[test]
    fn encode_on_characteristic_without_commands_returns_no_commands() {
        // The Status characteristic declares a format block but no commands.
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        match proto.encode_command(STATUS_UUID, "power_on", &HashMap::new()) {
            Err(ProtocolError::NoCommands { uuid }) => assert_eq!(uuid, STATUS_UUID),
            other => panic!("expected NoCommands, got {other:?}"),
        }
    }

    #[test]
    fn encode_unknown_command_name_returns_command_not_found() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        match proto.encode_command(COMMAND_UUID, "self_destruct", &HashMap::new()) {
            Err(ProtocolError::CommandNotFound { uuid, command }) => {
                assert_eq!(uuid, COMMAND_UUID);
                assert_eq!(command, "self_destruct");
            }
            other => panic!("expected CommandNotFound, got {other:?}"),
        }
    }

    #[test]
    fn decode_on_characteristic_without_format_returns_no_format() {
        // The Command characteristic declares commands but no format block.
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        match proto.decode_value(COMMAND_UUID, &[0]) {
            Err(ProtocolError::NoFormat { uuid }) => assert_eq!(uuid, COMMAND_UUID),
            other => panic!("expected NoFormat, got {other:?}"),
        }
    }

    /// A spec whose command characteristic declares the implemented
    /// `daniao_fragment` scheme: encoding must WRAP the template bytes in the
    /// 4-byte fragment header, not reject them.
    fn framed_spec() -> DeviceSpec {
        parse_device_spec(
            r#"
device:
  name: "DN Light"
  manufacturer: "Daniao"
  manufacturer_status: "active"
  protocol: "ble"
  identification:
    local_name_prefix: "DN"
    service_uuids:
      - "00000074-1972-1925-3022-077119514e44"
services:
  - uuid: "00000074-1972-1925-3022-077119514e44"
    name: "DDP"
    characteristics:
      - uuid: "01020074-1972-1925-3022-077119514e44"
        name: "DDP Write"
        properties: ["write", "write_without_response"]
        framing:
          scheme: "daniao_fragment"
          channel_tag: 0
        commands:
          power_on:
            description: "Turn on"
            template: [0xF0, 0x04, "{sn}", "{len}", 0x09, 0xD2, "{cid}", "{osn}", 0x00, "{ts}", 0x00, 0x00, 0x00, 0x00]
            parameters:
              sn: { type: "uint16", endianness: "big", auto: "sequence" }
              len: { type: "uint16", endianness: "big", auto: "packet_length" }
              cid: { type: "uint32", endianness: "big", default: 0 }
              osn: { type: "uint16", endianness: "big", default: 1 }
              ts: { type: "uint8", default: 0 }
"#,
        )
        .unwrap()
    }

    #[test]
    fn framed_command_is_wrapped_in_the_fragment_header() {
        let proto = GenericProtocol::new(Arc::new(framed_spec()));
        let bytes = proto
            .encode_command(
                "01020074-1972-1925-3022-077119514e44",
                "power_on",
                &HashMap::new(),
            )
            .expect("an implemented framing scheme is sendable, not refused");
        // [serial=0, total=1, remaining=0, tag=0] then the 20-byte DNX packet.
        // DNX layout: F0 04 | sn(2) | len(2) | mt(2) | ... so mt is at DNX
        // offset 6 -> whole-packet offset 10.
        assert_eq!(&bytes[0..4], &[0, 1, 0, 0]);
        assert_eq!(bytes[4], 0xF0, "DNX flag follows the fragment header");
        assert_eq!(&bytes[10..12], &[0x09, 0xD2], "mt = M_SET_POWERON");
        assert_eq!(bytes.len(), 4 + 20);
    }

    #[test]
    fn framed_command_serial_follows_the_sn_param() {
        let proto = GenericProtocol::new(Arc::new(framed_spec()));
        let bytes = proto
            .encode_command(
                "01020074-1972-1925-3022-077119514e44",
                "power_on",
                &HashMap::from([("sn".to_string(), 7.0)]),
            )
            .unwrap();
        assert_eq!(bytes[0], 7, "fragment serial carries sn");
        // sn also lands in the DNX header (bytes 6..8, big-endian).
        assert_eq!(&bytes[6..8], &[0x00, 0x07]);
    }

    #[test]
    fn framed_command_serial_wraps_past_255() {
        // The spec types `sn` uint16; the fragment header byte is u8. The
        // firmware de-dupes framed commands by serial, so a SATURATING cast
        // (256 -> 255, 300 -> 255) made every command after the 255th share
        // one serial and get silently dropped. The serial must wrap, exactly
        // as the stored-upload path's does.
        let proto = GenericProtocol::new(Arc::new(framed_spec()));
        let serial_for = |sn: f64| {
            proto
                .encode_command(
                    "01020074-1972-1925-3022-077119514e44",
                    "power_on",
                    &HashMap::from([("sn".to_string(), sn)]),
                )
                .unwrap()[0]
        };
        assert_eq!(serial_for(255.0), 255);
        assert_eq!(serial_for(256.0), 0, "256 wraps to 0, not saturates");
        assert_eq!(serial_for(257.0), 1);
    }

    #[test]
    fn malformed_framing_block_errs_rather_than_sending_unframed() {
        // A framing block naming an implemented scheme but failing the typed
        // parse (channel_tag out of u8 range) used to pass bytes through
        // UNFRAMED while the encodability gate still said sendable — a dead
        // control with no error, triggerable by one bad spec field. It must
        // fail loudly instead.
        let spec_yaml = framed_spec_yaml_with_scheme("daniao_fragment").replace(
            "scheme: \"daniao_fragment\"",
            "scheme: \"daniao_fragment\"\n          channel_tag: 300",
        );
        assert!(spec_yaml.contains("channel_tag: 300"));
        let proto = GenericProtocol::new(Arc::new(parse_device_spec(&spec_yaml).unwrap()));
        match proto.encode_command(
            "01020074-1972-1925-3022-077119514e44",
            "power_on",
            &HashMap::new(),
        ) {
            Err(ProtocolError::InvalidFraming { .. }) => {}
            Ok(bytes) => panic!(
                "a malformed framing block must not send: got {} unframed byte(s)",
                bytes.len()
            ),
            other => panic!("expected InvalidFraming, got {other:?}"),
        }
    }

    #[test]
    fn unimplemented_framing_scheme_is_still_refused() {
        // Same shape, but a scheme this build does not execute: encoding must
        // refuse rather than send unframed bytes the device ignores.
        let spec_yaml = framed_spec_yaml_with_scheme("coolledx_lenprefix");
        let proto = GenericProtocol::new(Arc::new(parse_device_spec(&spec_yaml).unwrap()));
        match proto.encode_command(
            "01020074-1972-1925-3022-077119514e44",
            "power_on",
            &HashMap::new(),
        ) {
            Err(ProtocolError::UnsupportedCommandEncoding(kind)) => {
                assert!(
                    kind.contains("coolledx_lenprefix"),
                    "names the scheme: {kind}"
                );
            }
            other => panic!("expected UnsupportedCommandEncoding, got {other:?}"),
        }
    }

    fn framed_spec_yaml_with_scheme(scheme: &str) -> String {
        format!(
            r#"
device:
  name: "DN Light"
  manufacturer: "Daniao"
  manufacturer_status: "active"
  protocol: "ble"
  identification:
    local_name_prefix: "DN"
    service_uuids:
      - "00000074-1972-1925-3022-077119514e44"
services:
  - uuid: "00000074-1972-1925-3022-077119514e44"
    name: "DDP"
    characteristics:
      - uuid: "01020074-1972-1925-3022-077119514e44"
        name: "DDP Write"
        properties: ["write"]
        framing:
          scheme: "{scheme}"
        commands:
          power_on:
            description: "Turn on"
            value: [0x09, 0xD2]
"#
        )
    }

    #[test]
    fn orba_commands_use_the_ordered_write_plan() {
        let spec = Arc::new(
            parse_device_spec(
                r#"
device:
  name: "Orba 2"
  manufacturer: "Artiphon"
  manufacturer_status: "shutdown"
  protocol: "ble"
services:
  - uuid: "03b80e5a-ede8-4b33-a751-6ce34ec4c700"
    name: "MIDI"
    characteristics:
      - uuid: "7772e5db-3868-4112-a1a9-f2669d106bf3"
        name: "MIDI I/O"
        properties: ["write", "notify"]
        framing:
          scheme: "orba_sysex_ble_midi"
          max_chunk_size: 20
        commands:
          transport_play:
            description: "Play"
            value: [0x03, 0x07, 0x00, 0x02, 0x05]
"#,
            )
            .unwrap(),
        );
        let proto = GenericProtocol::new(spec);
        let writes = proto
            .encode_command_writes(
                "7772e5db-3868-4112-a1a9-f2669d106bf3",
                "transport_play",
                &HashMap::new(),
            )
            .unwrap();
        assert_eq!(writes.len(), 2);
        assert_eq!(
            writes[0],
            vec![
                0x80, 0x80, 0xF0, 0x00, 0x02, 0x03, 0x00, 0x00, 0x50, 0x60, 0x40, 0x03, 0x00, 0x04,
                0x14, 0x00, 0x7F, 0x05,
            ]
        );
        assert_eq!(writes[1], vec![0x80, 0x80, 0xF7]);
        assert!(proto
            .encode_command(
                "7772e5db-3868-4112-a1a9-f2669d106bf3",
                "transport_play",
                &HashMap::new(),
            )
            .is_err());
    }

    #[test]
    fn fields_for_characteristic_lists_format_names_in_order() {
        let proto = GenericProtocol::new(Arc::new(example_spec()));
        assert_eq!(
            proto.fields_for_characteristic(STATUS_UUID),
            vec!["power_state", "brightness"]
        );
        // No format block and unknown UUID both yield an empty list — the
        // listing API reports "nothing to show", never an error.
        assert!(proto.fields_for_characteristic(COMMAND_UUID).is_empty());
        assert!(proto.fields_for_characteristic(UNKNOWN_UUID).is_empty());
    }
}
