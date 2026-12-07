// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Drive a LAN device whose spec needs no handler at all: the command's
//! `body` IS what goes on the wire.
//!
//! Every other network module here exists because a vendor wrapped its
//! payload in something — Kasa's autokey, Yeelight's CRLF, Rabbit Air's
//! envelope — and the spec names that wrapping with a `protocol_handler`.
//! Some devices wrap it in nothing. A WiZ bulb takes one JSON object per UDP
//! datagram; a TiVo takes `IRCODE UP` and a carriage return down a TCP
//! socket. There is nothing for a handler to do, so their specs declare
//! none, and until this module they resolved no controls: the resolver
//! admitted `udp` and `tcp-json` only under a handler, for the good reason
//! that the transport alone does not say how a vendor frames.
//!
//! This module does not relax that reason, it answers it for the two shapes
//! where there is no framing to get wrong, and refuses everything else:
//!
//! - **A JSON document in one UDP datagram.** A datagram has no framing —
//!   the body is the packet — so the only way to be wrong is for the device
//!   to expect the document encrypted. Admitted only when the spec says
//!   pairing is not required and declares no encryption (Gree, miIO and
//!   Roborock write the same shape and all three require a key).
//! - **A text line down a raw TCP socket, terminator included.** Admitted
//!   only when the body literal itself ends in the CR or LF it is sent with,
//!   so this module appends nothing and guesses no line ending.
//!
//! What stays refused, on purpose: a body written as spaced hex pairs
//! (`38 00 00 00 D5 83` — the schema calls `body` a literal document and
//! nowhere says such a string is bytes); a body that is prose about a frame
//! (`command 0x32, addressing = …`); JSON down a TCP socket, whose
//! terminator differs per vendor and is stated by none of the handler-less
//! specs; and any command with a parameter the device has to be asked for
//! first (`source: state:…`).
//!
//! Nothing here opens a socket.

use std::collections::BTreeMap;

use crate::error::ProtocolError;
use crate::spec::types::{DeviceSpec, SpecCommand};

/// The transport a resolved JSON-datagram action carries, so the sender can
/// route it: bare `udp` already means Rabbit Air's envelope to everything
/// downstream of the resolver.
pub const UDP_JSON: &str = "plain_udp_json";

/// The transport a resolved text-line action carries.
pub const TCP_TEXT: &str = "plain_tcp_text";

/// The largest reply this will read as an answer. A WiZ `getPilot` reply is
/// under 300 bytes and a datagram cannot exceed 64 KiB.
const MAX_REPLY_BYTES: usize = 64 * 1024;

/// Which of the two unframed shapes a command is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlainKind {
    UdpJson,
    TcpText,
}

impl PlainKind {
    /// The action transport token for this shape.
    pub fn transport(self) -> &'static str {
        match self {
            Self::UdpJson => UDP_JSON,
            Self::TcpText => TCP_TEXT,
        }
    }
}

/// A rendered request: the bytes to send, complete.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlainRequest {
    pub kind: PlainKind,
    pub payload: Vec<u8>,
    /// The port the spec says this protocol listens on.
    pub port: u16,
}

/// What a JSON datagram that came back means.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PlainReply {
    /// False for bytes that are not a JSON object: the caller keeps waiting.
    pub is_reply: bool,
    /// The device's own refusal, when the object carries an `error`.
    pub error_message: Option<String>,
    /// The object flattened to dotted paths (`result.state`), which is how
    /// an entity's `state_mapping` names a field. Booleans read as `1`/`0`.
    pub fields: BTreeMap<String, String>,
}

/// The transport a command rides: its own, else the device's.
fn declared_transport<'a>(spec: &'a DeviceSpec, command: &'a SpecCommand) -> Option<&'a str> {
    command.transport.as_deref().or_else(|| {
        spec.device
            .extensions
            .get("transport")
            .and_then(|t| t.as_str())
    })
}

/// Whether the SPEC is one whose commands may go out unwrapped at all.
///
/// The three conditions are the ones that tell a WiZ bulb from a Gree air
/// conditioner, both of which write `transport: udp` and a JSON body: no
/// handler (a handler means somebody's framing, and its own module), pairing
/// explicitly not required (a paired LAN protocol is a keyed one), and no
/// encryption block. `required: false` has to be SAID — a spec silent about
/// pairing has not told us the device takes plaintext.
fn spec_is_unwrapped(spec: &DeviceSpec) -> bool {
    let pairing_not_required = spec
        .device
        .extensions
        .get("pairing")
        .and_then(|p| p.get("required"))
        .and_then(|r| r.as_bool())
        == Some(false);
    spec.protocol_handler.is_none()
        && pairing_not_required
        && !spec.extensions.contains_key("encryption")
        && !spec.device.extensions.contains_key("encryption")
        && port(spec).is_some()
}

fn port(spec: &DeviceSpec) -> Option<u16> {
    spec.device
        .identification
        .as_ref()
        .and_then(|i| i.default_port)
}

/// Which unframed shape `command` is, or `None` when it is neither — the
/// one admission test, shared by the resolver and the renderer so a control
/// is offered exactly when it can be rendered.
pub fn kind_of(spec: &DeviceSpec, command: &SpecCommand) -> Option<PlainKind> {
    if !spec_is_unwrapped(spec) {
        return None;
    }
    // A parameter the device must be asked for first (SenseME's `target`,
    // sourced from an earlier reply) or one a store must supply has no value
    // this stateless renderer can give it.
    if command.parameters.values().any(|p| p.source.is_some()) {
        return None;
    }
    let body = command.body.as_deref()?;
    match declared_transport(spec, command)? {
        "udp" => {
            // Judge the document with every blank filled by a JSON `0`: a
            // template is not JSON until it is rendered, and what matters is
            // that the rendered thing will be one object.
            let probe = super::walk_placeholders(body, |name| {
                Ok(command
                    .parameters
                    .contains_key(name)
                    .then(|| "0".to_string()))
            })
            .ok()?;
            serde_json::from_str::<serde_json::Value>(&probe)
                .ok()?
                .is_object()
                .then_some(PlainKind::UdpJson)
        }
        "tcp" => is_terminated_text_line(body).then_some(PlainKind::TcpText),
        _ => None,
    }
}

/// A printable-ASCII line that carries its own terminator, and is not bytes
/// spelled as hex.
fn is_terminated_text_line(body: &str) -> bool {
    let line = body.trim_end_matches(['\r', '\n']);
    let terminated = line.len() < body.len();
    terminated
        && !line.trim().is_empty()
        && line.bytes().all(|b| (0x20..0x7F).contains(&b))
        && !is_spaced_hex(line)
}

/// `38 00 00 00 D5 83`, with or without `{name}` blanks: a body some specs
/// use to mean bytes. Not text, and not this module's to send.
fn is_spaced_hex(line: &str) -> bool {
    let mut tokens = line.split_whitespace().peekable();
    tokens.peek().is_some()
        && tokens.all(|t| {
            (t.len() == 2 && t.bytes().all(|b| b.is_ascii_hexdigit()))
                || (t.starts_with('{') && t.ends_with('}'))
        })
}

/// Render one of the spec's `commands` to the bytes that go out.
pub fn render_request(
    spec: &DeviceSpec,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<PlainRequest, ProtocolError> {
    let command = super::top_level_command(spec, command_name)?;
    let refuse = || {
        ProtocolError::UnsupportedCommandEncoding(
            declared_transport(spec, command)
                .unwrap_or_default()
                .to_string(),
        )
    };
    let kind = kind_of(spec, command).ok_or_else(refuse)?;
    let port = port(spec).ok_or_else(refuse)?;
    let Some(body) = command.body.as_deref() else {
        return Err(ProtocolError::EmptyCommand);
    };
    let payload = match kind {
        PlainKind::UdpJson => render_json(body, command, command_name, values)?,
        PlainKind::TcpText => render_text(body, command, command_name, values)?,
    };
    Ok(PlainRequest {
        kind,
        payload: payload.into_bytes(),
        port,
    })
}

/// Render the request that polls a state command.
pub fn render_state_request(
    spec: &DeviceSpec,
    state_command: &str,
) -> Result<PlainRequest, ProtocolError> {
    render_request(spec, state_command, &BTreeMap::new())
}

/// The Kasa renderer's substitution rule: a string lands JSON-escaped inside
/// the quotes the template already wrote, anything else as its typed JSON.
/// The result is checked to be one object, so no value can close the
/// document early and start another.
fn render_json(
    template: &str,
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    let rendered = super::walk_placeholders(template, |name| {
        let Some(parameter) = command.parameters.get(name) else {
            return Ok(None);
        };
        let value = super::resolve_parameter(command, command_name, name, values)?;
        Ok(Some(
            match super::http::declared_type(parameter.value_type.as_deref()) {
                super::http::DeclaredType::String => super::kasa::json_escape(&value),
                _ => super::http::typed_json(Some(parameter), name, &value)?.to_string(),
            },
        ))
    })?;
    match serde_json::from_str::<serde_json::Value>(&rendered) {
        Ok(serde_json::Value::Object(_)) => Ok(rendered),
        _ => Err(ProtocolError::UnsupportedCommandEncoding(
            "udp body that is not a JSON object".to_string(),
        )),
    }
}

/// A text line takes numbers only. A string parameter is where a second
/// command would be smuggled in (`1\rIRCODE STANDBY`), and none of the
/// text-line specs this admits needs one.
fn render_text(
    template: &str,
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    super::walk_placeholders(template, |name| {
        let Some(parameter) = command.parameters.get(name) else {
            return Ok(None);
        };
        let value = super::resolve_parameter(command, command_name, name, values)?;
        match super::http::declared_type(parameter.value_type.as_deref()) {
            super::http::DeclaredType::Integer(_) => Ok(Some(
                super::http::typed_json(Some(parameter), name, &value)?.to_string(),
            )),
            _ => Err(ProtocolError::ParameterValueInvalid {
                name: name.to_string(),
                value,
                reason: "only whole numbers can be written into a text command".to_string(),
            }),
        }
    })
}

/// Read one datagram that came back from a JSON-datagram device.
///
/// Never an error: bytes this cannot read are not the answer, and the
/// caller's timeout is what reports a device that never gives one.
pub fn decode_reply(payload: &[u8]) -> PlainReply {
    if payload.len() > MAX_REPLY_BYTES {
        return PlainReply::default();
    }
    let Ok(serde_json::Value::Object(reply)) = serde_json::from_slice::<serde_json::Value>(payload)
    else {
        return PlainReply::default();
    };
    let error_message = reply.get("error").map(|error| {
        error
            .get("message")
            .and_then(|m| m.as_str())
            .map(str::to_string)
            .or_else(|| error.as_str().map(str::to_string))
            .unwrap_or_else(|| error.to_string())
    });
    let mut fields = BTreeMap::new();
    flatten(
        &serde_json::Value::Object(reply),
        String::new(),
        &mut fields,
    );
    PlainReply {
        is_reply: true,
        error_message,
        fields,
    }
}

fn flatten(value: &serde_json::Value, prefix: String, out: &mut BTreeMap<String, String>) {
    match value {
        serde_json::Value::Object(map) => {
            for (key, child) in map {
                let path = if prefix.is_empty() {
                    key.clone()
                } else {
                    format!("{prefix}.{key}")
                };
                flatten(child, path, out);
            }
        }
        serde_json::Value::String(s) => {
            out.insert(prefix, s.clone());
        }
        serde_json::Value::Number(n) => {
            out.insert(prefix, n.to_string());
        }
        // 1/0, so an entity's `on_when: nonzero` reads a JSON boolean the way
        // it reads an integer relay state (WiZ's `"state":true`).
        serde_json::Value::Bool(b) => {
            out.insert(prefix, if *b { "1" } else { "0" }.to_string());
        }
        serde_json::Value::Array(_) => {
            out.insert(prefix, value.to_string());
        }
        serde_json::Value::Null => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    fn spec(transport: &str, pairing: &str, extra: &str, commands: &str) -> DeviceSpec {
        parse_device_spec(&format!(
            r#"
schema_version: "1.0"
device:
  name: "Plain Thing"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "wifi"
  transport: "{transport}"
  identification:
    default_port: 38899
{pairing}
{extra}
commands:
{commands}
"#
        ))
        .expect("parses")
    }

    const NOT_PAIRED: &str = "  pairing:\n    required: false";
    const PAIRED: &str = "  pairing:\n    required: true";

    const WIZ: &str = r#"
  turn_on:
    transport: "udp"
    body: '{"method":"setPilot","params":{"state":true}}'
  set_brightness:
    transport: "udp"
    body: '{"method":"setPilot","params":{"dimming":{level}}}'
    parameters:
      level: { type: "integer", min: 10, max: 100 }
  set_name:
    transport: "udp"
    body: '{"method":"setName","params":{"name":"{name}"}}'
    parameters:
      name: { type: "string" }
"#;

    const TIVO: &str = r#"
  press_up:
    body: "IRCODE UP\r"
  set_channel:
    body: "SETCH {channel}\r"
    parameters:
      channel: { type: "integer", min: 1, max: 9999 }
  keyboard:
    body: "KEYBOARD {key}\r"
    parameters:
      key: { type: "string" }
  no_terminator:
    body: "IRCODE DOWN"
  bytes:
    body: "38 00 00 00 D5 83\r"
  bytes_with_blank:
    body: "38 {level} 00 00 2A 83\n"
    parameters:
      level: { type: "integer", min: 0, max: 255 }
"#;

    fn values(pairs: &[(&str, &str)]) -> BTreeMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    #[test]
    fn a_json_datagram_renders_as_written() {
        let spec = spec("udp", NOT_PAIRED, "", WIZ);
        let on = render_request(&spec, "turn_on", &BTreeMap::new()).expect("renders");
        assert_eq!(on.kind, PlainKind::UdpJson);
        assert_eq!(on.port, 38899);
        assert_eq!(
            String::from_utf8(on.payload).unwrap(),
            r#"{"method":"setPilot","params":{"state":true}}"#
        );
        let dim =
            render_request(&spec, "set_brightness", &values(&[("level", "40")])).expect("renders");
        assert_eq!(
            String::from_utf8(dim.payload).unwrap(),
            r#"{"method":"setPilot","params":{"dimming":40}}"#
        );
    }

    #[test]
    fn a_value_cannot_leave_its_place_in_the_document() {
        let spec = spec("udp", NOT_PAIRED, "", WIZ);
        // Out of the declared range, and not a number at all.
        assert!(render_request(&spec, "set_brightness", &values(&[("level", "5")])).is_err());
        assert!(render_request(
            &spec,
            "set_brightness",
            &values(&[("level", r#"1},"x":{"y":2"#)])
        )
        .is_err());
        // A string is escaped inside the quotes the template wrote.
        let named = render_request(
            &spec,
            "set_name",
            &values(&[("name", r#"a","params":{"state":false},"n":"b"#)]),
        )
        .expect("renders");
        let parsed: serde_json::Value = serde_json::from_slice(&named.payload).unwrap();
        assert_eq!(
            parsed["params"]["name"],
            r#"a","params":{"state":false},"n":"b"#
        );
    }

    #[test]
    fn a_paired_or_keyed_protocol_is_never_sent_in_the_clear() {
        // Gree and miIO write exactly this shape and require a key.
        let paired = spec("udp", PAIRED, "", WIZ);
        assert!(kind_of(&paired, &paired.commands["turn_on"]).is_none());
        assert!(render_request(&paired, "turn_on", &BTreeMap::new()).is_err());
        // Silence about pairing is not a statement that there is none.
        let silent = spec("udp", "", "", WIZ);
        assert!(kind_of(&silent, &silent.commands["turn_on"]).is_none());
        let keyed = spec(
            "udp",
            NOT_PAIRED,
            "encryption:\n  algorithm: \"aes-128-ecb\"",
            WIZ,
        );
        assert!(kind_of(&keyed, &keyed.commands["turn_on"]).is_none());
        // And a handler means somebody's framing, with its own module.
        let handled = spec(
            "udp",
            NOT_PAIRED,
            "protocol_handler: \"rabbit_air_lan\"",
            WIZ,
        );
        assert!(kind_of(&handled, &handled.commands["turn_on"]).is_none());
    }

    #[test]
    fn a_text_line_is_sent_only_with_the_terminator_it_was_written_with() {
        let spec = spec("tcp", NOT_PAIRED, "", TIVO);
        let up = render_request(&spec, "press_up", &BTreeMap::new()).expect("renders");
        assert_eq!(up.kind, PlainKind::TcpText);
        assert_eq!(up.payload, b"IRCODE UP\r");
        let channel =
            render_request(&spec, "set_channel", &values(&[("channel", "702")])).expect("renders");
        assert_eq!(channel.payload, b"SETCH 702\r");
        // No line ending is guessed.
        assert!(kind_of(&spec, &spec.commands["no_terminator"]).is_none());
        assert!(render_request(&spec, "no_terminator", &BTreeMap::new()).is_err());
    }

    #[test]
    fn a_text_line_takes_numbers_and_nothing_that_could_be_a_second_command() {
        let spec = spec("tcp", NOT_PAIRED, "", TIVO);
        for hostile in ["1\rIRCODE STANDBY", "1 2", "", "abc", "10000"] {
            assert!(
                render_request(&spec, "set_channel", &values(&[("channel", hostile)])).is_err(),
                "{hostile:?} must not render"
            );
        }
        assert!(render_request(&spec, "keyboard", &values(&[("key", "A")])).is_err());
    }

    #[test]
    fn bytes_spelled_as_hex_are_not_text() {
        let spec = spec("tcp", NOT_PAIRED, "", TIVO);
        assert!(kind_of(&spec, &spec.commands["bytes"]).is_none());
        assert!(kind_of(&spec, &spec.commands["bytes_with_blank"]).is_none());
    }

    #[test]
    fn json_down_a_tcp_socket_is_not_admitted() {
        // Its terminator is the vendor's, and no handler-less spec states it.
        let spec = spec(
            "tcp",
            NOT_PAIRED,
            "",
            "  get:\n    transport: \"tcp-json\"\n    body: '{\"id\":1,\"method\":\"get_status\"}'\n",
        );
        assert!(kind_of(&spec, &spec.commands["get"]).is_none());
    }

    #[test]
    fn a_parameter_the_device_must_be_asked_for_keeps_the_command_off() {
        let spec = spec(
            "tcp",
            NOT_PAIRED,
            "",
            "  fan_on:\n    body: \"<{target};FAN;PWR;ON>\\r\"\n    parameters:\n      target: { type: \"string\", source: \"state:get_device_id.mac\" }\n",
        );
        assert!(kind_of(&spec, &spec.commands["fan_on"]).is_none());
    }

    #[test]
    fn a_reply_is_flattened_and_its_refusal_kept() {
        let ok = decode_reply(
            br#"{"method":"getPilot","env":"pro","result":{"state":true,"dimming":40,"mac":"a8bb50aabbcc"}}"#,
        );
        assert!(ok.is_reply);
        assert_eq!(ok.error_message, None);
        assert_eq!(ok.fields["result.state"], "1");
        assert_eq!(ok.fields["result.dimming"], "40");

        let refused = decode_reply(
            br#"{"method":"setPilot","error":{"code":-32602,"message":"Invalid params"}}"#,
        );
        assert!(refused.is_reply);
        assert_eq!(refused.error_message.as_deref(), Some("Invalid params"));

        for noise in [&b"not json"[..], b"[1,2]", b""] {
            assert!(!decode_reply(noise).is_reply);
        }
    }
}
