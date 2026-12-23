// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The frame around every command to a basic CoolLEDX sign.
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

use super::image_upload::{is_writable, FragmentRequest};
use crate::spec::types::{Command, DeviceSpec, TemplateElement};

/// The `framing.scheme` [`bind_commands`] states. Not a name any spec writes.
pub const SCHEME: &str = crate::codec::types::COOLLEDX_FRAME_SCHEME;

const FRAME_START: u8 = 0x01;
const FRAME_END: u8 = 0x03;
const ESCAPE: u8 = 0x02;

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
}
