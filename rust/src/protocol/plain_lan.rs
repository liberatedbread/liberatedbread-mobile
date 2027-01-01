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
//! This module does not relax that reason, it answers it for the seven shapes
//! where there is no framing to get wrong, and refuses everything else:
//!
//! - **A JSON document in one UDP datagram.** A datagram has no framing —
//!   the body is the packet — so the only way to be wrong is for the device
//!   to expect the document encrypted. Admitted only when the spec says
//!   pairing is not required and declares no encryption (Gree, miIO and
//!   Roborock write the same shape and all three require a key).
//! - **A bare word in one UDP datagram** (a Green Mountain grill's `UT225!`),
//!   for the one protocol whose answers are understood. See [`super::gmg`].
//! - **A whole binary datagram** the spec writes as a `template` (BGH air
//!   conditioners), for the one header whose answers are understood. See
//!   [`super::bgh`].
//! - **A text line down a raw TCP socket, terminator included.** Admitted
//!   only when the body literal itself ends in the CR or LF it is sent with,
//!   so this module appends nothing and guesses no line ending.
//! - **A whole frame of bytes down a raw TCP socket.** The body is spaced hex
//!   pairs from end to end, start bytes, end bytes and checksum included
//!   (Magic Home's `71 23 0F A3`, the SP108E's `38 {level} 00 00 2A 83`), so
//!   again nothing is appended. Every `{name}` is one byte wide or states its
//!   byte order. `transport` says `tcp` or `tcp-json` here: the catalogue
//!   writes both, and a hex body is not JSON under either.
//! - **A message in angle brackets down a raw TCP socket**, addressed to a
//!   name the device is asked for on the same socket (Haiku fans). See
//!   [`super::plain_tagged`].
//! - **A numbered property in a SLIP frame down a raw TCP socket** (Big Ass
//!   Fans' i6). See [`super::plain_slip`].
//!
//! What stays refused, on purpose: a body that is prose about a frame
//! (`command 0x32, addressing = …`, `15 <target_temp?> 7e`); JSON down a TCP
//! socket, whose terminator differs per vendor and is stated by none of the
//! handler-less specs; and, bracketed messages aside, any command with a
//! parameter the device has to be asked for first (`source: state:…`).
//!
//! Nothing here opens a socket.

use std::collections::BTreeMap;

use crate::error::ProtocolError;
use crate::spec::bindings::declared_transport;
use crate::spec::types::{scalar_to_string, DeviceSpec, SpecCommand, SpecCommandParameter};

/// The transport a resolved JSON-datagram action carries, so the sender can
/// route it: bare `udp` already means Rabbit Air's envelope to everything
/// downstream of the resolver.
pub const UDP_JSON: &str = "plain_udp_json";

/// The transport a resolved text-line action carries.
pub const TCP_TEXT: &str = "plain_tcp_text";

/// The transport a resolved byte-frame action carries.
pub const TCP_HEX: &str = "plain_tcp_hex";

/// The transport a resolved bracketed-message action carries.
pub const TCP_TAGGED: &str = "plain_tcp_tagged";

/// The transport a resolved numbered-property action carries.
pub const TCP_SLIP: &str = "plain_tcp_slip";

/// The transport a resolved bare-word datagram action carries.
pub const UDP_TEXT: &str = "plain_udp_text";

/// The transport a resolved binary-datagram action carries.
pub const UDP_FRAME: &str = "plain_udp_frame";

/// How many times a datagram goes out before the device is called silent,
/// where nothing says it may only go out once.
pub const ATTEMPTS: u32 = 3;

/// The blank a client fills from its own counter.
pub const SEQUENCE: &str = "sequence";

/// The largest reply this will read as an answer. A WiZ `getPilot` reply is
/// under 300 bytes and a datagram cannot exceed 64 KiB.
const MAX_REPLY_BYTES: usize = 64 * 1024;

/// Which of the unframed shapes a command is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlainKind {
    UdpJson,
    UdpText,
    UdpFrame,
    TcpText,
    TcpHex,
    TcpTagged,
    TcpSlip,
}

impl PlainKind {
    /// The action transport token for this shape.
    pub fn transport(self) -> &'static str {
        match self {
            Self::UdpJson => UDP_JSON,
            Self::UdpText => UDP_TEXT,
            Self::UdpFrame => UDP_FRAME,
            Self::TcpText => TCP_TEXT,
            Self::TcpHex => TCP_HEX,
            Self::TcpTagged => TCP_TAGGED,
            Self::TcpSlip => TCP_SLIP,
        }
    }
}

/// Bytes of a datagram that only the device, or the client's own counter, can
/// fill. They are zero until [`settle`] has been given the value.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Blank {
    pub offset: usize,
    pub length: usize,
    /// The reply field, or [`SEQUENCE`], that goes here.
    pub field: String,
}

/// A datagram, and what is still missing from it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Frame {
    pub bytes: Vec<u8>,
    pub blanks: Vec<Blank>,
}

impl Frame {
    /// Append `length` bytes to be filled from `field`.
    pub(super) fn leave(&mut self, length: usize, field: &str) {
        self.blanks.push(Blank {
            offset: self.bytes.len(),
            length,
            field: field.to_string(),
        });
        self.bytes.resize(self.bytes.len() + length, 0);
    }
}

/// A question whose answer decides, or completes, what is sent next.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Check {
    pub question: Frame,
    /// An answer the client already has from this device will do.
    pub remembered: bool,
    /// Silence does not stop the request from going out.
    pub optional: bool,
}

/// A rendered request: the bytes to send, complete but for its blanks.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlainRequest {
    pub kind: PlainKind,
    pub payload: Vec<u8>,
    /// The port the spec says this protocol listens on.
    pub port: u16,
    /// How many bytes the device answers with, when this is a state request
    /// [`BINARY_REPLIES`], [`super::gmg`] or [`super::bgh`] knows. Zero for
    /// everything else: a JSON datagram's reply is one datagram, and a
    /// command's length says nothing. For a bracketed
    /// message it only says whether an answer is expected.
    pub reply_length: usize,
    /// What the device has to be asked, on the same socket, before `payload`
    /// can go out.
    pub ask: Option<super::plain_tagged::Ask>,
    /// What the numbered properties of the answer are called.
    pub names: BTreeMap<u32, String>,
    pub blanks: Vec<Blank>,
    /// How many times a datagram may go out before silence is reported. One
    /// where a second arrival would do something a person did not ask for.
    pub attempts: u32,
    /// What to ask, and hand to [`refusal`] and [`settle`], beforehand.
    pub check: Option<Check>,
    /// A datagram that goes out just ahead of this one, if it can be filled.
    pub lead: Option<Frame>,
    /// The port to send from and listen on, or zero for any.
    pub local_port: u16,
}

impl PlainRequest {
    fn new(kind: PlainKind, payload: Vec<u8>, port: u16) -> Self {
        Self {
            kind,
            payload,
            port,
            reply_length: 0,
            ask: None,
            names: BTreeMap::new(),
            blanks: Vec::new(),
            attempts: ATTEMPTS,
            check: None,
            lead: None,
            local_port: 0,
        }
    }
}

/// Fill a datagram's blanks from what the device has said.
pub fn settle(
    payload: &[u8],
    blanks: &[Blank],
    fields: &BTreeMap<String, String>,
) -> Result<Vec<u8>, ProtocolError> {
    let mut out = payload.to_vec();
    for blank in blanks {
        let missing = || ProtocolError::ParameterMissing(blank.field.clone());
        let value = fields.get(&blank.field).ok_or_else(missing)?;
        // Six bytes is an address, written as hex. Anything else is a number.
        let bytes = if blank.length == 6 {
            u64::from_str_radix(value, 16)
                .ok()
                .filter(|_| value.len() == 12)
                .map(|mac| mac.to_be_bytes()[2..].to_vec())
        } else {
            value
                .parse::<i64>()
                .ok()
                .map(|n| n.to_le_bytes()[..blank.length.min(8)].to_vec())
        }
        .ok_or_else(missing)?;
        out.get_mut(blank.offset..blank.offset + blank.length)
            .filter(|hole| hole.len() == bytes.len())
            .ok_or_else(missing)?
            .copy_from_slice(&bytes);
    }
    Ok(out)
}

/// Why a device in the state `fields` describes must not be sent `payload`.
pub fn refusal(payload: &[u8], fields: &BTreeMap<String, String>) -> Option<String> {
    super::gmg::refusal(payload, fields)
}

/// The question to put to a person before each send of `command`, and the
/// values it is about: none listed means all of them.
pub fn confirmation(command: &SpecCommand) -> Option<(&'static str, Vec<String>)> {
    super::gmg::confirmation(command)
        .map(|question| (question, Vec::new()))
        .or_else(|| super::bgh::confirmation(command))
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
    if declared_transport(spec, command) == Some("tcp")
        && super::plain_tagged::admits(spec, command)
    {
        return Some(PlainKind::TcpTagged);
    }
    if declared_transport(spec, command) == Some("udp") && super::bgh::admits(command) {
        return Some(PlainKind::UdpFrame);
    }
    // A parameter the device must be asked for first or one a store must
    // supply has no value this stateless renderer can give it.
    if command.parameters.values().any(|p| p.source.is_some()) {
        return None;
    }
    if declared_transport(spec, command) == Some("tcp") && super::plain_slip::admits(command) {
        return Some(PlainKind::TcpSlip);
    }
    let body = command.body.as_deref()?;
    match declared_transport(spec, command)? {
        "udp" if super::gmg::admits(spec, body) => Some(PlainKind::UdpText),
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
        "tcp" if is_terminated_text_line(body) => Some(PlainKind::TcpText),
        "tcp" | "tcp-json" => hex_frame(command).is_some().then_some(PlainKind::TcpHex),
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
/// use to mean bytes. Not text, whatever terminator follows it.
fn is_spaced_hex(line: &str) -> bool {
    let mut tokens = line.split_whitespace().peekable();
    tokens.peek().is_some()
        && tokens.all(|t| {
            (t.len() == 2 && t.bytes().all(|b| b.is_ascii_hexdigit()))
                || (t.starts_with('{') && t.ends_with('}'))
        })
}

/// One element of a hex-spelled frame.
enum HexPart<'a> {
    Byte(u8),
    /// A value the user or the spec supplies, `width` bytes wide.
    Value {
        name: &'a str,
        width: usize,
        little_endian: bool,
    },
    /// The additive checksum of everything from byte `start` up to here.
    Checksum {
        start: usize,
    },
}

/// A command's `body` read as a frame of bytes, or `None` when any token of
/// it is not one: a pair of hex digits, or a `{name}` whose parameter is a
/// whole number of known width. A width this cannot establish refuses the
/// whole command, since a value one byte too narrow shifts every byte after
/// it.
fn hex_frame(command: &SpecCommand) -> Option<Vec<HexPart<'_>>> {
    let body = command.body.as_deref()?;
    // Hex with a line ending after it is half of each shape, and nothing says
    // whether the ending belongs on the wire.
    if body.contains(['\r', '\n']) {
        return None;
    }
    let mut parts = Vec::new();
    for token in body.split_whitespace() {
        let part = if let Some(name) = super::placeholder_name(token) {
            if token.len() != name.len() + 2 {
                return None;
            }
            hex_parameter(name, command.parameters.get(name)?)?
        } else if token.len() == 2 {
            HexPart::Byte(u8::from_str_radix(token, 16).ok()?)
        } else {
            return None;
        };
        parts.push(part);
    }
    // One byte is not a frame, and a frame of blanks names no command.
    (parts.len() > 1 && matches!(parts[0], HexPart::Byte(_))).then_some(parts)
}

fn hex_parameter<'a>(name: &'a str, parameter: &SpecCommandParameter) -> Option<HexPart<'a>> {
    match parameter.extension_str("auto") {
        Some("checksum") => {
            // The encoder's own arithmetic on the BLE side: a one-byte sum
            // from `checksum_start`, which the schema defaults to 1.
            let one_byte = declared_width(parameter)? == 1;
            let summed = matches!(parameter.extension_str("algorithm"), None | Some("sum"));
            let start = parameter
                .extensions
                .get("checksum_start")
                .map_or(Some(1), |v| v.as_u64())?;
            return (one_byte && summed).then_some(HexPart::Checksum {
                start: usize::try_from(start).ok()?,
            });
        }
        Some(_) => return None,
        None => {}
    }
    let width = declared_width(parameter)?;
    let little_endian = match parameter.extension_str("endianness") {
        Some("little") => true,
        Some("big") => false,
        None if width == 1 => false,
        _ => return None,
    };
    Some(HexPart::Value {
        name,
        width,
        little_endian,
    })
}

/// Bytes a parameter occupies: what its type says, or one for a bare
/// `integer` whose declared range fits in one.
fn declared_width(parameter: &SpecCommandParameter) -> Option<usize> {
    match parameter.value_type.as_deref()? {
        "uint8" => Some(1),
        "uint16" => Some(2),
        "uint24" => Some(3),
        "uint32" => Some(4),
        "integer" => {
            let fits = parameter.min? >= 0.0 && parameter.max? <= 255.0;
            fits.then_some(1)
        }
        _ => None,
    }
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
    if kind == PlainKind::TcpSlip {
        let asks = super::plain_slip::asks(command);
        let payload = super::plain_slip::render(spec, command, command_name, values)?;
        return Ok(PlainRequest {
            reply_length: usize::from(asks),
            names: if asks {
                super::plain_slip::names(spec)
            } else {
                BTreeMap::new()
            },
            ..PlainRequest::new(kind, payload, port)
        });
    }
    if kind == PlainKind::UdpFrame {
        return unit_request(command, command_name, values, port);
    }
    let Some(body) = command.body.as_deref() else {
        return Err(ProtocolError::EmptyCommand);
    };
    let payload = match kind {
        PlainKind::UdpJson => render_json(body, command, command_name, values)?.into_bytes(),
        PlainKind::UdpText | PlainKind::TcpText | PlainKind::TcpTagged => {
            render_words(command, command_name, values)?.into_bytes()
        }
        PlainKind::TcpHex => render_hex(
            &hex_frame(command).ok_or_else(refuse)?,
            command,
            command_name,
            values,
        )?,
        PlainKind::TcpSlip | PlainKind::UdpFrame => return Err(refuse()),
    };
    let reply_length = match kind {
        PlainKind::UdpText => super::gmg::reading_length(&payload),
        // How long a burst of settings is depends on the model.
        PlainKind::TcpTagged => usize::from(command.extensions.contains_key("returns")),
        _ => binary_reply_to(&payload).map_or(0, |reply| reply.length),
    };
    let word = kind == PlainKind::UdpText;
    Ok(PlainRequest {
        reply_length,
        ask: (kind == PlainKind::TcpTagged)
            .then(|| super::plain_tagged::ask_for(spec, command))
            .flatten(),
        attempts: if word {
            super::gmg::attempts(&payload)
        } else {
            ATTEMPTS
        },
        check: (word && super::gmg::needs_status(&payload)).then(|| Check {
            question: Frame {
                bytes: super::gmg::STATUS_REQUEST.to_vec(),
                blanks: Vec::new(),
            },
            remembered: false,
            optional: false,
        }),
        ..PlainRequest::new(kind, payload, port)
    })
}

/// One of [`super::bgh`]'s frames, with what has to be known before it: the
/// unit's address, and for a setting the ones it must repeat.
fn unit_request(
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
    port: u16,
) -> Result<PlainRequest, ProtocolError> {
    use super::bgh;
    let frame = bgh::render(command, command_name, values)?;
    let polls = bgh::is_poll(command);
    let needs_state = frame
        .blanks
        .iter()
        .any(|b| b.length < 6 && b.field != SEQUENCE);
    Ok(PlainRequest {
        reply_length: if polls { bgh::STATUS_LENGTH } else { 0 },
        blanks: frame.blanks,
        check: Some(Check {
            question: if needs_state {
                bgh::poll()
            } else {
                bgh::who_are_you()
            },
            // An address does not change; a set point may have.
            remembered: !needs_state,
            optional: polls,
        }),
        lead: polls.then(bgh::subscribe),
        local_port: bgh::LISTEN_PORT,
        ..PlainRequest::new(PlainKind::UdpFrame, frame.bytes, port)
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
    let rendered = super::kasa::substitute(template, command, command_name, values)?;
    match serde_json::from_str::<serde_json::Value>(&rendered) {
        Ok(serde_json::Value::Object(_)) => Ok(rendered),
        _ => Err(ProtocolError::UnsupportedCommandEncoding(
            "udp body that is not a JSON object".to_string(),
        )),
    }
}

/// A text command takes a number, or a word its spec lists. A free string is
/// where a second command would be smuggled in (`1\rIRCODE STANDBY`), and
/// none of the specs this admits needs one.
///
/// A `source` blank is left as it is written: [`super::plain_tagged`] fills it.
pub(super) fn render_words(
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    super::walk_placeholders(command.body.as_deref().unwrap_or_default(), |name| {
        let Some(parameter) = command.parameters.get(name) else {
            return Ok(None);
        };
        if parameter.source.is_some() {
            return Ok(None);
        }
        let value = super::resolve_parameter(command, command_name, name, values)?;
        let listed = parameter.code_table().iter().any(|(raw, _)| *raw == value);
        let own = parameter.default.as_ref().and_then(scalar_to_string);
        if listed || own.as_deref() == Some(&value) {
            return Ok(Some(value));
        }
        match super::http::declared_type(parameter.value_type.as_deref()) {
            super::http::DeclaredType::Integer(_) => {
                let digits = parameter.extensions.get("digits").and_then(|d| d.as_u64());
                let number = super::http::typed_json(Some(parameter), name, &value)?.to_string();
                Ok(Some(format!("{number:0>0$}", digits.unwrap_or(0) as usize)))
            }
            _ => Err(ProtocolError::ParameterValueInvalid {
                name: name.to_string(),
                value,
                reason: "only a whole number or a listed word can be written into a text command"
                    .to_string(),
            }),
        }
    })
}

fn render_hex(
    parts: &[HexPart<'_>],
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<Vec<u8>, ProtocolError> {
    let mut out = Vec::with_capacity(parts.len());
    for part in parts {
        match part {
            HexPart::Byte(byte) => out.push(*byte),
            HexPart::Checksum { start } => {
                let covered = out.get(*start..).unwrap_or_default();
                out.push(covered.iter().fold(0u8, |sum, b| sum.wrapping_add(*b)));
            }
            HexPart::Value {
                name,
                width,
                little_endian,
            } => {
                let raw = super::resolve_parameter(command, command_name, name, values)?;
                let parameter = command.parameters.get(*name);
                let number = super::http::typed_json(parameter, name, &raw)?
                    .as_u64()
                    .filter(|n| *n < 1u64 << (8 * width))
                    .ok_or_else(|| ProtocolError::ParameterValueInvalid {
                        name: name.to_string(),
                        value: raw.clone(),
                        reason: format!("does not fit in {width} byte(s)"),
                    })?;
                let big_endian = &number.to_be_bytes()[8 - width..];
                if *little_endian {
                    out.extend(big_endian.iter().rev());
                } else {
                    out.extend(big_endian);
                }
            }
        }
    }
    Ok(out)
}

/// A status frame this module can read, keyed by the bytes that ask for it.
///
/// No spec has a vocabulary for a binary reply over TCP, so an entity bound
/// to one of these protocols declares no state and its card could only guess.
/// The request identifies the protocol on its own: its bytes are the frame.
struct BinaryReply {
    request: &'static [u8],
    length: usize,
    /// The first byte of a real reply.
    opening: u8,
    closing: Closing,
    /// Where power sits, and the one value there that means on.
    power: (usize, u8),
    /// Single-byte readings: the `state_mapping` role and the offset.
    fields: &'static [(&'static str, usize)],
}

/// What the last byte of a real reply is.
enum Closing {
    /// The sum of the others.
    Sum,
    Byte(u8),
}

const BINARY_REPLIES: &[BinaryReply] = &[
    // Zengge / Magic Home: `81 <model> <23 on, 24 off> <pattern> <..>
    // <speed> <r> <g> <b> <warm white> <..> <cool white> <..> <sum>`, as
    // flux_led reads it. The original checksum-less boards answer 0x66 with
    // another layout, which this leaves unread.
    BinaryReply {
        request: &[0x81, 0x8A, 0x8B, 0x96],
        length: 14,
        opening: 0x81,
        closing: Closing::Sum,
        power: (2, 0x23),
        fields: &[("red", 6), ("green", 7), ("blue", 8)],
    },
    // SP108E: the 17-byte block its spec's `sync_state` spells out.
    BinaryReply {
        request: &[0x38, 0x00, 0x00, 0x00, 0x10, 0x83],
        length: 17,
        opening: 0x38,
        closing: Closing::Byte(0x83),
        power: (1, 0x01),
        fields: &[
            ("mode", 2),
            ("brightness", 4),
            ("red", 10),
            ("green", 11),
            ("blue", 12),
        ],
    },
];

fn binary_reply_to(request: &[u8]) -> Option<&'static BinaryReply> {
    BINARY_REPLIES.iter().find(|r| r.request == request)
}

/// Read the frame that answered `request`. `is_reply` is false for bytes that
/// are not that protocol's status frame.
pub fn decode_binary_reply(request: &[u8], payload: &[u8]) -> PlainReply {
    if let Some(reply) =
        super::gmg::decode(request, payload).or_else(|| super::bgh::decode(request, payload))
    {
        return reply;
    }
    let Some(shape) = binary_reply_to(request) else {
        return PlainReply::default();
    };
    let Some(frame) = payload.get(..shape.length) else {
        return PlainReply::default();
    };
    let (body, last) = frame.split_at(frame.len() - 1);
    let closing = match shape.closing {
        Closing::Sum => body.iter().fold(0u8, |sum, b| sum.wrapping_add(*b)),
        Closing::Byte(byte) => byte,
    };
    if frame[0] != shape.opening || last[0] != closing {
        return PlainReply::default();
    }
    let (offset, on) = shape.power;
    let mut fields: BTreeMap<String, String> = shape
        .fields
        .iter()
        .map(|(name, offset)| (name.to_string(), frame[*offset].to_string()))
        .collect();
    fields.insert("is_on".into(), u8::from(frame[offset] == on).to_string());
    PlainReply {
        is_reply: true,
        error_message: None,
        fields,
    }
}

/// Whether `command` asks for a status frame this module can read.
pub fn reads_binary_state(spec: &DeviceSpec, command: &SpecCommand) -> bool {
    match kind_of(spec, command) {
        Some(PlainKind::TcpHex) => fixed_request(command).is_some(),
        Some(PlainKind::UdpText) => {
            command.body.as_deref().map(str::as_bytes) == Some(super::gmg::STATUS_REQUEST)
        }
        Some(PlainKind::UdpFrame) => super::bgh::is_poll(command),
        _ => false,
    }
}

/// Whether `command` is the status poll of a spec [`super::bgh`] can drive.
pub(super) fn is_unit_poll(spec: &DeviceSpec, command: &SpecCommand) -> bool {
    kind_of(spec, command) == Some(PlainKind::UdpFrame) && super::bgh::is_poll(command)
}

/// The bytes of a command with no blanks, when they ask for a status frame
/// in [`BINARY_REPLIES`].
fn fixed_request(command: &SpecCommand) -> Option<&'static BinaryReply> {
    let bytes: Option<Vec<u8>> = hex_frame(command)?
        .iter()
        .map(|part| match part {
            HexPart::Byte(byte) => Some(*byte),
            _ => None,
        })
        .collect();
    binary_reply_to(&bytes?)
}

/// The scenes of a WiZ light, 1 to 35, as its app names them.
const WIZ_SCENES: [&str; 35] = [
    "Ocean",
    "Romance",
    "Sunset",
    "Party",
    "Fireplace",
    "Cosy",
    "Forest",
    "Pastel colours",
    "Wake-up",
    "Bedtime",
    "Warm white",
    "Daylight",
    "Cool white",
    "Night light",
    "Focus",
    "Relax",
    "True colours",
    "TV time",
    "Plant growth",
    "Spring",
    "Summer",
    "Autumn",
    "Deep dive",
    "Jungle",
    "Mojito",
    "Club",
    "Christmas",
    "Halloween",
    "Candlelight",
    "Golden white",
    "Pulse",
    "Steampunk",
    "Diwali",
    "White",
    "Alarm",
];

/// Give a WiZ light's scene numbers their names, where its spec states only
/// the range.
pub fn name_wiz_scenes(spec: &mut DeviceSpec) {
    for command in spec.commands.values_mut() {
        let Some(body) = command.body.as_deref() else {
            continue;
        };
        if !body.contains(r#""method":"setPilot""#) {
            continue;
        }
        for (name, parameter) in &mut command.parameters {
            if !body.contains(&format!(r#""sceneId":{{{name}}}"#))
                || !parameter.code_table().is_empty()
            {
                continue;
            }
            let (Some(min), Some(max)) = (parameter.min, parameter.max) else {
                continue;
            };
            let table: serde_yaml::Mapping = (1u64..)
                .zip(WIZ_SCENES)
                .filter(|(id, _)| (min..=max).contains(&(*id as f64)))
                .map(|(id, label)| (id.into(), label.into()))
                .collect();
            parameter.values = Some(table.into());
        }
    }
}

/// Bind a light to the status frame its own spec can ask for, when the entity
/// declares no state of its own.
pub fn bind_binary_state(spec: &mut DeviceSpec) {
    let Some((name, shape)) = spec
        .commands
        .iter()
        .filter(|(_, command)| kind_of(spec, command) == Some(PlainKind::TcpHex))
        .find_map(|(name, command)| Some((name.clone(), fixed_request(command)?)))
    else {
        return;
    };
    for entity in &mut spec.entities {
        if entity.platform.as_deref() != Some("light")
            || entity.state_command.is_some()
            || entity.state_topic.is_some()
            || !entity.state_mapping.is_empty()
        {
            continue;
        }
        entity.state_command = Some(name.clone());
        entity.state_mapping.insert("is_on".into(), "is_on".into());
        entity.state_mapping.insert("on_value".into(), 1.into());
        for (role, _) in shape.fields {
            entity
                .state_mapping
                .insert((*role).to_string(), (*role).into());
        }
    }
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
    PlainReply {
        is_reply: true,
        error_message,
        fields: super::flatten_json(&serde_json::Value::Object(reply), true),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;
    use crate::test_fixtures::values;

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

    #[test]
    fn a_hex_frame_is_bytes_only_when_every_token_is() {
        let frame = |body: &str, parameters: &str| {
            let spec = spec(
                "tcp",
                NOT_PAIRED,
                "",
                &format!("  send:\n    body: \"{body}\"\n    parameters: {parameters}"),
            );
            render_request(&spec, "send", &BTreeMap::new()).map(|r| r.payload)
        };
        assert_eq!(
            frame("71 23 0F A3", "{}").unwrap(),
            [0x71, 0x23, 0x0F, 0xA3]
        );
        assert_eq!(
            frame(
                "AA {v} 01",
                "{v: {type: uint16, endianness: little, default: 258}}"
            )
            .unwrap(),
            [0xAA, 0x02, 0x01, 0x01]
        );
        // The sum starts where the spec says, or at the schema's byte 1.
        let sum = |start: &str| {
            let sum = format!("{{c: {{type: uint8, auto: checksum{start}}}}}");
            frame("10 01 02 {c}", &sum).unwrap()[3]
        };
        assert_eq!(sum(""), 0x03);
        assert_eq!(sum(", checksum_start: 0"), 0x13);

        for (body, parameters) in [
            ("15 <target_temp?> 7e", "{}"),
            ("command 0x32", "{}"),
            ("7e", "{}"),
            ("AA {undeclared} 01", "{}"),
            // No byte order, no width, and arithmetic this does not do.
            ("AA {v} 01", "{v: {type: uint16, default: 1}}"),
            ("AA {v} 01", "{v: {type: integer, default: 1}}"),
            (
                "AA {v} 01",
                "{v: {type: uint8, auto: checksum, algorithm: xor}}",
            ),
            ("AA {v} 01", "{v: {type: uint8, auto: sequence}}"),
        ] {
            assert!(frame(body, parameters).is_err(), "{body} {parameters}");
        }
        assert!(frame("AA {v}", "{v: {type: uint8, default: 256}}").is_err());
    }

    #[test]
    fn a_damaged_status_frame_is_not_a_reply() {
        let request = [0x81, 0x8A, 0x8B, 0x96];
        let mut frame = vec![0x81, 0x33, 0x23, 0x61, 0, 0x10, 1, 2, 3, 0, 4, 0, 0xF0];
        frame.push(frame.iter().fold(0u8, |s: u8, b| s.wrapping_add(*b)));
        let good = decode_binary_reply(&request, &frame);
        assert_eq!(good.fields["is_on"], "1");
        for (at, value) in [(0, 0x66), (13, 0x00)] {
            let mut bad = frame.clone();
            bad[at] = value;
            assert!(!decode_binary_reply(&request, &bad).is_reply);
        }
        assert!(!decode_binary_reply(&request, &frame[..13]).is_reply);
        assert!(!decode_binary_reply(&[0x81], &frame).is_reply);
    }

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

    #[test]
    fn an_sp108e_says_which_effect_it_is_running() {
        let mut frame = [0u8; 17];
        (frame[0], frame[2], frame[3], frame[16]) = (0x38, 0xCD, 9, 0x83);
        let reply = decode_binary_reply(&[0x38, 0, 0, 0, 0x10, 0x83], &frame);
        assert_eq!(reply.fields["mode"], "205");
    }
}
