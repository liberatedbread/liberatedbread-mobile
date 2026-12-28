// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! BGH / Solidmation air conditioners: one binary datagram per command, for
//! [`super::plain_lan`] to send.
//!
//! ```text
//! 00 <source MAC> <destination MAC> <sequence> <from> <to> <command> <payload>
//! ```
//!
//! The spec spells each command out as a `template`, so the bytes come from
//! there. What it leaves in prose is here: a command is addressed to the
//! unit's own MAC and carries the whole state (changing the fan resends the
//! mode and the set point), so the unit is asked first; the acknowledgement
//! echoes the sequence number; and the status report is broadcast to a port
//! of its own rather than sent back.
//!
//! Only the climate commands are taken. The same framing can join a network,
//! reset the unit and rewrite its cloud address, none of which has a card.
//!
//! None of this has been run against a unit.

use std::collections::BTreeMap;

use super::plain_lan::{Frame, PlainReply};
use crate::error::ProtocolError;
use crate::spec::types::{scalar_to_string, DeviceSpec, SpecCommand, SpecCommandParameter};

/// Where a unit broadcasts its status, and where its clients send from.
pub const LISTEN_PORT: u16 = 20911;

const HEADER: usize = 17;
const SEQUENCE_AT: usize = 13;
const COMMAND_AT: usize = 16;

const SET_MODE: u8 = 0x61;
const ACK: u8 = 0x80;
const NAK: u8 = 0x81;
const JOIN: u8 = 0xA1;
const POLL: u8 = 0xE4;
const DEBUG_TEXT: u8 = 0xF5;
const STATUS: u8 = 0xFD;
const KEEP_ALIVE: u8 = 0xFF;

pub const STATUS_LENGTH: usize = 29;
/// The only status type anybody has documented.
const HVAC_STATUS: u8 = 6;

/// The unit's own address, out of anything it sends.
const SOURCE_MAC: &str = "source_mac";

/// The words for the mode and fan codes, for the card.
const MODE_WORDS: &str = "mode_text";
const FAN_WORDS: &str = "fan_text";

/// One element of a command's `template`.
enum Part<'a> {
    Byte(u8),
    Value(&'a str, &'a SpecCommandParameter),
}

/// A command's `template`, when it is one of this protocol's climate frames.
fn template(command: &SpecCommand) -> Option<Vec<Part<'_>>> {
    let elements = command.extensions.get("template")?.as_sequence()?;
    let mut parts = Vec::with_capacity(elements.len());
    // The bytes as they fall, a value counting as many as it takes.
    let mut laid_out: Vec<Option<u8>> = Vec::new();
    for element in elements {
        if let Some(byte) = element.as_u64() {
            let byte = u8::try_from(byte).ok()?;
            laid_out.push(Some(byte));
            parts.push(Part::Byte(byte));
            continue;
        }
        let name = element.as_str()?.strip_prefix('{')?.strip_suffix('}')?;
        let parameter = command.parameters.get(name)?;
        laid_out.extend(vec![None; width(parameter)?]);
        parts.push(Part::Value(name, parameter));
    }
    let from_a_client = laid_out.get(..7)?.iter().all(|b| *b == Some(0));
    let climate = matches!(laid_out.get(COMMAND_AT)?, Some(SET_MODE | POLL));
    (from_a_client && climate).then_some(parts)
}

fn width(parameter: &SpecCommandParameter) -> Option<usize> {
    match parameter.value_type.as_deref()? {
        "uint8" => Some(1),
        "int16" if parameter.extension_str("endianness") == Some("little") => Some(2),
        "bytes" => {
            let length = |key: &str| parameter.extensions.get(key)?.as_u64();
            (length("min_length") == Some(6) && length("max_length") == Some(6)).then_some(6)
        }
        _ => None,
    }
}

/// Whether `command` is a climate frame this can complete.
pub fn admits(command: &SpecCommand) -> bool {
    template(command).is_some_and(|parts| {
        parts.iter().all(|part| match part {
            Part::Byte(_) => true,
            Part::Value(_, p) => blank_field(p).is_some() || width(p).is_some_and(|w| w <= 2),
        })
    })
}

/// Whether `command` asks for the status report.
pub fn is_poll(command: &SpecCommand) -> bool {
    template(command).is_some_and(|parts| matches!(parts.last(), Some(Part::Byte(POLL))))
}

/// What a value nobody chooses is filled from, once the unit has answered.
fn blank_field(parameter: &SpecCommandParameter) -> Option<String> {
    if parameter.extension_str("auto") == Some("sequence") {
        return Some(super::plain_lan::SEQUENCE.to_string());
    }
    let (_, field) = parameter
        .source
        .as_deref()?
        .strip_prefix("state:")?
        .split_once('.')?;
    Some(match field {
        "device_mac" => SOURCE_MAC.to_string(),
        _ if scale(parameter) != 1.0 => format!("{field}_raw"),
        _ => field.to_string(),
    })
}

fn scale(parameter: &SpecCommandParameter) -> f64 {
    parameter
        .extensions
        .get("scale")
        .and_then(|s| s.as_f64())
        .filter(|s| *s > 0.0)
        .unwrap_or(1.0)
}

/// A bound in the units a person sets, from the raw one the spec states.
pub fn shown(parameter: &SpecCommandParameter, raw: f64) -> f64 {
    raw * scale(parameter)
}

/// Render a command, leaving what the unit has to say first as blanks.
pub fn render(
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<Frame, ProtocolError> {
    let parts = template(command).ok_or(ProtocolError::EmptyCommand)?;
    let mut frame = Frame::default();
    for part in parts {
        let (name, parameter) = match part {
            Part::Byte(byte) => {
                frame.bytes.push(byte);
                continue;
            }
            Part::Value(name, parameter) => (name, parameter),
        };
        let length = width(parameter).ok_or(ProtocolError::EmptyCommand)?;
        if let Some(field) = blank_field(parameter) {
            frame.leave(length, &field);
            continue;
        }
        let value = super::resolve_parameter(command, command_name, name, values)?;
        let raw = raw_value(name, parameter, &value)?;
        frame.bytes.extend(&raw.to_le_bytes()[..length]);
    }
    Ok(frame)
}

fn raw_value(
    name: &str,
    parameter: &SpecCommandParameter,
    value: &str,
) -> Result<i64, ProtocolError> {
    let refuse = |reason: &str| ProtocolError::ParameterValueInvalid {
        name: name.to_string(),
        value: value.to_string(),
        reason: reason.to_string(),
    };
    let number: f64 = value
        .parse()
        .ok()
        .filter(|n: &f64| n.is_finite())
        .ok_or_else(|| refuse("not a number"))?;
    let raw = (number / scale(parameter)).round();
    let limits = match width(parameter) {
        Some(1) => (0.0, 255.0),
        _ => (f64::from(i16::MIN), f64::from(i16::MAX)),
    };
    let low = parameter.min.unwrap_or(limits.0).max(limits.0);
    let high = parameter.max.unwrap_or(limits.1).min(limits.1);
    if !(low..=high).contains(&raw) {
        return Err(refuse("outside what the device takes"));
    }
    let listed = parameter.code_table();
    let whole = raw as i64;
    if !listed.is_empty() && !listed.iter().any(|(code, _)| *code == whole.to_string()) {
        return Err(refuse("not one of the listed values"));
    }
    Ok(whole)
}

/// A frame to whichever unit is listening, for its address.
pub fn who_are_you() -> Frame {
    let mut frame = Frame::default();
    frame.bytes.extend([0; 7]);
    frame.bytes.extend([0xFF; 6]);
    frame.leave(1, super::plain_lan::SEQUENCE);
    frame.bytes.extend([0, 0, KEEP_ALIVE]);
    frame
}

/// The subscription every client takes out ahead of a poll. Two minutes long.
pub fn subscribe() -> Frame {
    let mut frame = Frame::default();
    frame.bytes.extend([0; 7]);
    frame.leave(6, SOURCE_MAC);
    frame.leave(1, super::plain_lan::SEQUENCE);
    frame.bytes.extend([0, 0, JOIN, 12]);
    frame
}

/// A request for the status report.
pub fn poll() -> Frame {
    let mut frame = who_are_you();
    frame.bytes.truncate(SEQUENCE_AT + 1);
    frame.bytes.extend([0, 1, POLL]);
    frame
}

/// The question to ask before choosing a mode that can heat, and the values
/// it is about. Cooling, the fan and off are not asked about.
pub fn confirmation(command: &SpecCommand) -> Option<(&'static str, Vec<String>)> {
    let parts = template(command)?;
    // The mode is the first byte after the header.
    let mut offset = 0;
    let mode = parts.iter().find_map(|part| {
        let at = offset;
        offset += match part {
            Part::Byte(_) => 1,
            Part::Value(_, p) => width(p).unwrap_or(1),
        };
        match part {
            Part::Value(_, p) if at == HEADER && blank_field(p).is_none() => Some(*p),
            _ => None,
        }
    })?;
    let heats = |code: &String| {
        let word = code.parse().ok().and_then(mode_word);
        matches!(word, Some("Heat" | "Auto"))
    };
    let values: Vec<String> = mode
        .code_table()
        .into_iter()
        .map(|(code, _)| code)
        .filter(heats)
        .collect();
    (!values.is_empty()).then_some((
        "This can start the air conditioner heating. Check that nothing is \
         blocking it before you go on.",
        values,
    ))
}

fn mode_word(code: u8) -> Option<&'static str> {
    Some(match code {
        0 => "Off",
        1 => "Cool",
        2 => "Heat",
        3 => "Dry",
        4 => "Fan only",
        254 => "Auto",
        _ => return None,
    })
}

fn fan_word(code: u8) -> Option<&'static str> {
    Some(match code {
        1 => "Low",
        2 => "Medium",
        3 => "High",
        4 => "Turbo",
        // The clients disagree on which of the two is the unit's own.
        0 | 254 => "Auto",
        _ => return None,
    })
}

/// Read the datagram that may answer `request`. `None` when `request` is not
/// one of this protocol's.
pub fn decode(request: &[u8], payload: &[u8]) -> Option<PlainReply> {
    if request.len() < HEADER || request[..7] != [0; 7] {
        return None;
    }
    let ours = |fields: BTreeMap<String, String>| PlainReply {
        is_reply: true,
        error_message: None,
        fields,
    };
    let nothing = Some(PlainReply::default());
    let Some(mac) = source_mac(payload) else {
        return nothing;
    };
    let from = BTreeMap::from([(SOURCE_MAC.to_string(), mac)]);
    let echoed = payload[SEQUENCE_AT] == request[SEQUENCE_AT];
    match (request[COMMAND_AT], payload[COMMAND_AT]) {
        (KEEP_ALIVE, _) => Some(ours(from)),
        (SET_MODE, ACK) if echoed => Some(ours(from)),
        (SET_MODE, NAK) if echoed => Some(PlainReply {
            error_message: Some("the unit turned the setting down".to_string()),
            ..ours(from)
        }),
        (POLL, STATUS) => Some(
            status_fields(payload).map_or_else(PlainReply::default, |mut f| {
                f.extend(from);
                ours(f)
            }),
        ),
        _ => nothing,
    }
}

/// Bytes 1-6 of anything a unit sends, as twelve hex digits. A client leaves
/// them zero, which is how this app's own broadcast is told from an answer.
fn source_mac(datagram: &[u8]) -> Option<String> {
    if datagram.len() < HEADER || datagram[0] != 0 {
        return None;
    }
    let mac = &datagram[1..7];
    let real = mac.iter().any(|b| *b != 0) && mac.iter().any(|b| *b != 0xFF);
    real.then(|| mac.iter().map(|b| format!("{b:02x}")).collect())
}

fn status_fields(frame: &[u8]) -> Option<BTreeMap<String, String>> {
    if frame.len() != STATUS_LENGTH || frame[HEADER] != HVAC_STATUS {
        return None;
    }
    let [mode, fan, flags] = [frame[18], frame[19], frame[20]];
    let room = i16::from_le_bytes([frame[21], frame[22]]);
    let target = i16::from_le_bytes([frame[23], frame[24]]);
    // Colder or hotter than any room is a frame of some other kind.
    if ![room, target].iter().all(|t| (-4000..=6000).contains(t)) {
        return None;
    }
    let degrees = |raw: i16| (f64::from(raw) / 100.0).to_string();
    let word = |known: Option<&str>, code: u8| {
        known.map_or_else(|| format!("Unknown ({code})"), str::to_string)
    };
    Some(
        [
            ("mode", mode.to_string()),
            (MODE_WORDS, word(mode_word(mode), mode)),
            ("fan", fan.to_string()),
            (FAN_WORDS, word(fan_word(fan), fan)),
            ("flags", flags.to_string()),
            ("room_temperature", degrees(room)),
            ("target_temperature", degrees(target)),
            ("target_temperature_raw", target.to_string()),
        ]
        .into_iter()
        .map(|(name, value)| (name.to_string(), value))
        .collect(),
    )
}

/// What a unit's answer to the discovery probe names it by: its address, and
/// the text it describes itself with.
pub fn discovery_fields(datagram: &[u8]) -> Option<BTreeMap<String, String>> {
    let mac = source_mac(datagram)?;
    let described = datagram[COMMAND_AT] == JOIN && datagram.get(HEADER) == Some(&2);
    // What the spec counts as a unit: the answer, or its own broadcasts.
    if !described && !matches!(datagram[COMMAND_AT], STATUS | DEBUG_TEXT) {
        return None;
    }
    let mut fields = BTreeMap::from([(SOURCE_MAC.to_string(), mac)]);
    if described {
        let text = datagram[HEADER + 1..].split(|b| *b == 0).next();
        if let Some(info) = text
            .and_then(|t| std::str::from_utf8(t).ok())
            .filter(|t| !t.is_empty() && t.bytes().all(|b| (0x20..0x7F).contains(&b)))
        {
            fields.insert("enumerate_info".to_string(), info.to_string());
        }
    }
    Some(fields)
}

/// Take on a spec this module can drive.
///
/// The catalogue marks these units as only recognised, which was true of
/// every client that could not send its frames. The climate card's state is
/// already in degrees when it leaves [`decode`], so the mapping's own scale
/// goes.
pub fn bind(spec: &mut DeviceSpec) {
    let status = spec
        .commands
        .iter()
        .find(|(_, command)| super::plain_lan::is_unit_poll(spec, command))
        .map(|(name, _)| name.clone());
    let Some(status) = status else {
        return;
    };
    spec.device.integration = None;
    for entity in &mut spec.entities {
        if entity.state_command.as_deref() != Some(status.as_str()) {
            continue;
        }
        entity.state_mapping.remove("scale");
        for (role, words) in [("hvac_mode", MODE_WORDS), ("fan_mode", FAN_WORDS)] {
            let mapped = entity.state_mapping.get_mut(role);
            if let Some(path) = mapped.filter(|p| scalar_to_string(p).is_some()) {
                *path = words.into();
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::plain_lan::settle;
    use super::*;

    fn hex(text: &str) -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|at| u8::from_str_radix(&text[at..at + 2], 16).unwrap())
            .collect()
    }

    const STATUS_REPORT: &str = "0000005e005301ffffffffffff2a0100fd060102104709600900000000";

    fn numbered(frame: &Frame, sequence: &str) -> Vec<u8> {
        let fields = BTreeMap::from([
            ("sequence".to_string(), sequence.to_string()),
            (SOURCE_MAC.to_string(), "00005e005301".to_string()),
        ]);
        settle(&frame.bytes, &frame.blanks, &fields).unwrap()
    }

    /// The spec's `example_body` for each of the three.
    #[test]
    fn the_frames_built_here_are_the_specs() {
        assert_eq!(
            numbered(&who_are_you(), "10"),
            hex("00000000000000ffffffffffff0a0000ff")
        );
        assert_eq!(
            numbered(&subscribe(), "2"),
            hex("0000000000000000005e005301020000a10c")
        );
        assert_eq!(
            numbered(&poll(), "3"),
            hex("00000000000000ffffffffffff030001e4")
        );
    }

    #[test]
    fn the_status_vector_decodes_to_its_stated_values() {
        let request = numbered(&poll(), "3");
        let reply = decode(&request, &hex(STATUS_REPORT)).unwrap();
        assert!(reply.is_reply);
        for (field, value) in [
            ("source_mac", "00005e005301"),
            ("mode", "1"),
            ("mode_text", "Cool"),
            ("fan", "2"),
            ("fan_text", "Medium"),
            ("flags", "16"),
            ("room_temperature", "23.75"),
            ("target_temperature", "24"),
            ("target_temperature_raw", "2400"),
        ] {
            assert_eq!(reply.fields[field], value, "{field}");
        }
    }

    #[test]
    fn only_its_own_acknowledgement_answers_a_command() {
        let mut request = hex("0000000000000000005e005301040001610102006009");
        let ack = hex("0000005e00530100000000000004010080");
        assert!(decode(&request, &ack).unwrap().is_reply);
        // An acknowledgement is not a status: read as one it was 255 degrees.
        assert!(!decode(&numbered(&poll(), "4"), &ack).unwrap().is_reply);
        assert!(!decode(&request, &hex(STATUS_REPORT)).unwrap().is_reply);
        request[SEQUENCE_AT] = 5;
        assert!(!decode(&request, &ack).unwrap().is_reply);
        let mut refused = ack.clone();
        refused[SEQUENCE_AT] = 5;
        refused[COMMAND_AT] = NAK;
        assert!(decode(&request, &refused).unwrap().error_message.is_some());
    }

    #[test]
    fn the_probe_reply_gives_the_address_and_its_own_echo_does_not() {
        let fields = discovery_fields(&hex(
            "0000005e005301ffffffffffff010000a1024850412d343931312c392e392e3900",
        ))
        .unwrap();
        assert_eq!(fields["source_mac"], "00005e005301");
        assert_eq!(fields["enumerate_info"], "HPA-4911,9.9.9");
        assert!(discovery_fields(&hex("00000000000000ffffffffffff010000a104")).is_none());
        assert!(discovery_fields(b"GMG12345678").is_none());
    }
}
