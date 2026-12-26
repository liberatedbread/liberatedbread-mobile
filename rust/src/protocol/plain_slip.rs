// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The fifth shape [`super::plain_lan`] sends: one numbered property at a time,
//! as a protobuf message between SLIP delimiters (RFC 1055) on a raw TCP
//! socket. Big Ass Fans' i6 and Haiku fans speak it.
//!
//! The spec has no byte template for these, and needs none. Each command's
//! `example_body` is a whole real frame, so a command is its example with the
//! one number in it replaced, and what comes back is numbered as the spec's
//! table of `properties` numbers it.
//!
//! NOT verified on hardware.

use std::collections::BTreeMap;

use serde_yaml::Value;

use super::plain_lan::{kind_of, PlainKind, PlainReply};
use crate::error::ProtocolError;
use crate::spec::types::{parse_hex_bytes, scalar_to_string, DeviceSpec, SpecCommand};

const END: u8 = 0xC0;
const ESC: u8 = 0xDB;
const ESC_END: u8 = 0xDC;
const ESC_ESC: u8 = 0xDD;

/// Messages inside messages, from the frame to the property: field numbers.
const COMMIT: [u64; 3] = [2, 2, 3];
const QUERY: [u64; 2] = [2, 3];
const RESULT: [u64; 3] = [2, 4, 2];

fn wrap(message: &[u8]) -> Vec<u8> {
    let mut out = vec![END];
    for &byte in message {
        match byte {
            END => out.extend([ESC, ESC_END]),
            ESC => out.extend([ESC, ESC_ESC]),
            _ => out.push(byte),
        }
    }
    out.push(END);
    out
}

/// The messages between delimiters. One cut short, or with an escape that is
/// not one, is left out.
fn unwrap(stream: &[u8]) -> Vec<Vec<u8>> {
    let mut frames = stream.split(|b| *b == END);
    // Before the first delimiter is the tail of something, and after the last
    // the head.
    frames.next();
    let mut whole: Vec<&[u8]> = frames.collect();
    whole.pop();
    whole
        .into_iter()
        .filter(|f| !f.is_empty())
        .filter_map(|frame| {
            let mut out = Vec::with_capacity(frame.len());
            let mut bytes = frame.iter();
            while let Some(&byte) = bytes.next() {
                out.push(match byte {
                    ESC => match bytes.next() {
                        Some(&ESC_END) => END,
                        Some(&ESC_ESC) => ESC,
                        _ => return None,
                    },
                    _ => byte,
                });
            }
            Some(out)
        })
        .collect()
}

fn push_varint(out: &mut Vec<u8>, mut value: u64) {
    while value >= 0x80 {
        out.push(value as u8 | 0x80);
        value >>= 7;
    }
    out.push(value as u8);
}

fn take_varint(bytes: &mut &[u8]) -> Option<u64> {
    let mut value = 0u64;
    for shift in (0..70).step_by(7) {
        let (&byte, rest) = bytes.split_first()?;
        *bytes = rest;
        if shift < 64 {
            value |= u64::from(byte & 0x7F) << shift;
        }
        if byte < 0x80 {
            return Some(value);
        }
    }
    None
}

enum Held<'a> {
    Number(u64),
    Bytes(&'a [u8]),
    /// A fixed-width number, which no named property is.
    Other,
}

/// The numbered fields of a message, or `None` when it is not one.
fn fields(mut bytes: &[u8]) -> Option<Vec<(u64, Held<'_>)>> {
    let mut out = Vec::new();
    while !bytes.is_empty() {
        let tag = take_varint(&mut bytes)?;
        let held = match tag & 7 {
            0 => Held::Number(take_varint(&mut bytes)?),
            2 => {
                let length = usize::try_from(take_varint(&mut bytes)?).ok()?;
                let inside = bytes.get(..length)?;
                bytes = &bytes[length..];
                Held::Bytes(inside)
            }
            wide @ (1 | 5) => {
                bytes = bytes.get(if wide == 1 { 8 } else { 4 }..)?;
                Held::Other
            }
            _ => return None,
        };
        out.push((tag >> 3, held));
    }
    Some(out)
}

/// Every message found by following `path` in.
fn inside<'a>(message: &'a [u8], path: &[u64]) -> Vec<&'a [u8]> {
    path.iter().fold(vec![message], |found, step| {
        found
            .into_iter()
            .filter_map(fields)
            .flatten()
            .filter_map(|(field, held)| match held {
                Held::Bytes(bytes) if field == *step => Some(bytes),
                _ => None,
            })
            .collect()
    })
}

/// The one numbered property `message` carries at the end of `path`.
fn only_number(message: &[u8], path: &[u64]) -> Option<u64> {
    let [set] = inside(message, path)[..] else {
        return None;
    };
    match fields(set)?[..] {
        [(field, Held::Number(_))] => Some(field),
        _ => None,
    }
}

/// What a command's example says it sends.
struct Example {
    message: Vec<u8>,
    /// The property a commit sets; `None` for a query.
    property: Option<u64>,
}

fn example(command: &SpecCommand) -> Option<Example> {
    let bytes = parse_hex_bytes(command.example_body.as_deref()?)?;
    let [message] = &unwrap(&bytes)[..] else {
        return None;
    };
    // Only what this would build itself is what it says it is.
    if wrap(message) != bytes {
        return None;
    }
    let property = only_number(message, &COMMIT);
    let asks = only_number(message, &QUERY).is_some();
    let blanks = command.parameters.len();
    match (property, blanks) {
        (Some(_), 1) => {}
        (None, 0) if asks => {}
        _ => return None,
    }
    Some(Example {
        message: message.clone(),
        property,
    })
}

/// Whether the command is one of these: no `body`, and an example that is a
/// whole frame of this shape.
pub fn admits(command: &SpecCommand) -> bool {
    command.body.is_none() && example(command).is_some()
}

/// Whether the command asks for properties rather than setting one.
pub fn asks(command: &SpecCommand) -> bool {
    command.body.is_none() && example(command).is_some_and(|e| e.property.is_none())
}

fn commit(property: u64, value: u64) -> Vec<u8> {
    let mut message = Vec::new();
    push_varint(&mut message, property << 3);
    push_varint(&mut message, value);
    for field in COMMIT.iter().rev() {
        let mut outer = Vec::new();
        push_varint(&mut outer, field << 3 | 2);
        push_varint(&mut outer, message.len() as u64);
        outer.append(&mut message);
        message = outer;
    }
    wrap(&message)
}

/// The bytes that send `command`.
pub fn render(
    spec: &DeviceSpec,
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<Vec<u8>, ProtocolError> {
    let Some(Example { message, property }) = example(command) else {
        return Err(ProtocolError::EmptyCommand);
    };
    let (Some(property), Some((name, parameter))) = (property, command.parameters.iter().next())
    else {
        return Ok(wrap(&message));
    };
    let value = super::resolve_parameter(command, command_name, name, values)?;
    let invalid = |reason: &str| ProtocolError::ParameterValueInvalid {
        name: name.clone(),
        value: value.clone(),
        reason: reason.to_string(),
    };
    // What a control shows is in the unit's own terms, 22.5 degrees; the
    // property counts hundredths of one.
    let scale = parameter
        .extensions
        .get("scale")
        .and_then(Value::as_f64)
        .filter(|s| *s > 0.0)
        .unwrap_or(1.0);
    let raw = value.trim().parse::<f64>().ok().map(|v| v / scale);
    let raw = raw
        .filter(|v| (v - v.round()).abs() < 1e-6 && v.abs() <= f64::from(i32::MAX))
        .ok_or_else(|| invalid("not a number this can carry"))?
        .round() as i64;
    let shown = raw as f64 * scale;
    if parameter.min.is_some_and(|min| shown < min) || parameter.max.is_some_and(|max| shown > max)
    {
        return Err(invalid("outside the range the spec gives"));
    }
    let table = parameter.code_table();
    if !table.is_empty() && !table.iter().any(|(listed, _)| *listed == raw.to_string()) {
        return Err(invalid("not one of the listed values"));
    }
    // An int32 below zero goes out sign-extended.
    let mut out = if raw == 0 {
        Vec::new()
    } else {
        switched_on_first(spec, command_name)
    };
    out.extend(commit(property, raw as u64));
    Ok(out)
}

/// A fan left off or in Auto may not act on a speed, so what turns it on goes
/// ahead of one.
fn switched_on_first(spec: &DeviceSpec, command_name: &str) -> Vec<u8> {
    let named = |binding: &Value| {
        let name = binding
            .as_str()
            .or_else(|| binding.get("command")?.as_str());
        name.map(str::to_string)
    };
    spec.entities
        .iter()
        .filter(|e| e.platform.as_deref() == Some("fan"))
        .filter(|e| {
            let speed = e.commands.get("set_speed").and_then(named);
            speed.as_deref() == Some(command_name)
        })
        .find_map(|e| {
            let on = e.commands.get("turn_on")?;
            let example = example(spec.commands.get(&named(on)?)?)?;
            let values = on.get("values")?.as_mapping()?;
            let (_, value) = values.iter().next()?;
            let value = scalar_to_string(value)?.parse().ok()?;
            Some(commit(example.property?, value))
        })
        .unwrap_or_default()
}

/// The spec's names for its numbered properties.
pub fn names(spec: &DeviceSpec) -> BTreeMap<u32, String> {
    let named = |property: &Value| {
        let field = u32::try_from(property.get("field")?.as_u64()?).ok()?;
        Some((field, property.get("name")?.as_str()?.to_string()))
    };
    spec.extensions
        .get("protocol_details")
        .and_then(Value::as_mapping)
        .into_iter()
        .flat_map(|details| details.values())
        .filter_map(|section| section.get("properties")?.as_sequence())
        .flatten()
        .filter_map(named)
        .collect()
}

/// The property that says which model a device is.
const MODEL: &str = "model";

/// Let the answer to the query say which model this is, as the spec scopes
/// most of its entities to one: every model's controls until the device
/// answers, its own after.
pub fn bind_models(spec: &mut DeviceSpec) {
    let query = spec
        .commands
        .iter()
        .find(|(_, command)| kind_of(spec, command) == Some(PlainKind::TcpSlip) && asks(command))
        .map(|(name, _)| name.clone());
    if let Some(query) = query.filter(|_| names(spec).values().any(|n| n == MODEL)) {
        super::plain_tagged::probe_models(spec, &query, MODEL, "");
    }
}

/// The properties in what a device sent, later ones winning, by `names`.
pub fn decode_reply(payload: &[u8], names: &BTreeMap<u32, String>) -> PlainReply {
    let mut found = BTreeMap::new();
    let mut is_reply = false;
    for message in unwrap(payload) {
        for set in inside(&message, &RESULT) {
            is_reply = true;
            for (field, held) in fields(set).into_iter().flatten() {
                let name = u32::try_from(field).ok().and_then(|f| names.get(&f));
                let text = match held {
                    Held::Number(n) => (n as i64).to_string(),
                    Held::Bytes(bytes) => match std::str::from_utf8(bytes) {
                        Ok(text) => text.to_string(),
                        Err(_) => continue,
                    },
                    Held::Other => continue,
                };
                if let Some(name) = name {
                    found.insert(name.clone(), text);
                }
            }
        }
    }
    PlainReply {
        is_reply,
        error_message: None,
        fields: found,
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;

    use super::*;
    use crate::api::device_api::{network_entities_for_device, network_entities_for_state_keys};
    use crate::protocol::plain_lan::{render_request, render_state_request};
    use crate::spec::parser::parse_device_spec;

    fn fan() -> DeviceSpec {
        parse_device_spec(include_str!(
            "../../../vendor/protocol-specs/device-specs/devices/big-ass-fans-i6.yaml"
        ))
        .unwrap()
    }

    fn send(spec: &DeviceSpec, command: &str, value: &str) -> Result<Vec<u8>, ProtocolError> {
        let name = spec.commands[command].parameters.keys().next().unwrap();
        let values = BTreeMap::from([(name.clone(), value.to_string())]);
        Ok(render_request(spec, command, &values)?.payload)
    }

    fn hex(text: &str) -> Vec<u8> {
        parse_hex_bytes(text).unwrap()
    }

    #[test]
    fn every_example_in_the_spec_is_rebuilt_from_its_number() {
        let spec = fan();
        let mut rebuilt = 0;
        for (name, command) in &spec.commands {
            let bytes = hex(command.example_body.as_deref().unwrap());
            let Some(property) = example(command).and_then(|e| e.property) else {
                continue;
            };
            let message = &unwrap(&bytes)[0];
            let set = inside(message, &COMMIT)[0];
            let Held::Number(value) = fields(set).unwrap()[0].1 else {
                panic!("{name}");
            };
            assert_eq!(commit(property, value), bytes, "{name}");
            rebuilt += 1;
        }
        assert!(rebuilt > 20, "{rebuilt}");
    }

    #[test]
    fn a_value_is_sent_in_the_propertys_own_terms() {
        let spec = fan();
        assert_eq!(
            send(&spec, "light_set_brightness", "50").unwrap(),
            hex("c0 12 07 12 05 1a 03 a8 04 32 c0")
        );
        assert_eq!(
            send(&spec, "comfort_set_ideal_temperature", "23.5").unwrap(),
            commit(48, 2350)
        );
        for (command, refused) in [
            ("light_set_brightness", "101"),
            ("light_set_brightness", "1.5"),
            ("light_set_brightness", "inf"),
            ("fan_set_mode", "3"),
            ("light_set_color_preset", "2300"),
        ] {
            assert!(send(&spec, command, refused).is_err(), "{refused}");
        }
    }

    #[test]
    fn a_speed_switches_the_fan_on_first_and_none_stops_it() {
        let spec = fan();
        let mut both = commit(43, 1);
        both.extend(commit(46, 3));
        assert_eq!(send(&spec, "fan_set_speed", "3").unwrap(), both);
        assert_eq!(send(&spec, "fan_set_speed", "0").unwrap(), commit(46, 0));
    }

    #[test]
    fn delimiters_inside_a_message_are_escaped() {
        // 192 is C0 01 as a varint.
        let sent = commit(48, 192);
        assert_eq!(sent.iter().filter(|b| **b == END).count(), 2);
        assert_eq!(wrap(&unwrap(&sent)[0]), sent);
        assert_eq!(wrap(&[ESC]), [END, ESC, ESC_ESC, END]);
        assert!(unwrap(&[END, ESC, 1, END]).is_empty());
        assert!(unwrap(&[END, 1, 2]).is_empty());
    }

    #[test]
    fn what_comes_back_is_read_by_the_specs_names() {
        let spec = fan();
        let request = render_state_request(&spec, "query_all").unwrap();
        assert_eq!(request.kind, PlainKind::TcpSlip);
        assert_eq!(request.payload, hex("c0 12 04 1a 02 08 00 c0"));
        assert_ne!(request.reply_length, 0);

        let result = |set: &[u8]| {
            let mut message = set.to_vec();
            for field in RESULT.iter().rev() {
                let mut outer = vec![(field << 3 | 2) as u8, message.len() as u8];
                outer.append(&mut message);
                message = outer;
            }
            wrap(&message)
        };
        let mut set = vec![0x0A, 3];
        set.extend(b"Den");
        push_varint(&mut set, 46 << 3);
        push_varint(&mut set, 5);
        push_varint(&mut set, 86 << 3);
        push_varint(&mut set, -250i64 as u64);
        push_varint(&mut set, 999 << 3);
        push_varint(&mut set, 1);
        let mut later = Vec::new();
        push_varint(&mut later, 46 << 3);
        push_varint(&mut later, 6);

        let mut stream = result(&set);
        stream.extend(result(&later));
        stream.extend([END, 0x12, 0x40]);
        let reply = decode_reply(&stream, &request.names);
        assert!(reply.is_reply);
        assert_eq!(reply.fields["name"], "Den");
        assert_eq!(reply.fields["speed"], "6");
        assert_eq!(reply.fields["temperature"], "-250");
        assert_eq!(reply.fields.len(), 3);

        assert!(!decode_reply(b"HTTP/1.1 400\r\n\r\n", &request.names).is_reply);
        assert!(!decode_reply(&[], &request.names).is_reply);
    }

    #[test]
    fn a_model_shows_its_own_controls_once_it_has_answered() {
        let yaml = include_str!(
            "../../../vendor/protocol-specs/device-specs/devices/big-ass-fans-i6.yaml"
        );
        let spec = fan();
        // As the screen asks for them, before and after the first answer.
        let first = network_entities_for_device(yaml.into(), Vec::new()).unwrap();
        for entity in spec.entities.iter().filter(|e| !e.commands.is_empty()) {
            let drawn = first.entities.iter().find(|e| e.name == entity.name);
            assert!(
                drawn.is_some_and(|e| !e.actions.is_empty()),
                "{}",
                entity.name
            );
        }
        let settled = |model: &str| -> Vec<String> {
            let fields = HashMap::from([("model".to_string(), model.to_string())]);
            let replies = HashMap::from([("query_all".to_string(), fields)]);
            network_entities_for_state_keys(yaml.into(), Vec::new(), replies)
                .unwrap()
                .entities
                .into_iter()
                .map(|e| e.name)
                .collect()
        };
        let has = |model: &str, name: &str| settled(model).iter().any(|n| n == name);
        for model in ["i6", "es6", "Haiku H/I Series", "Haiku L Series"] {
            assert!(has(model, "Fan"), "{model}");
        }
        assert!(has("Haiku L Series", "Eco Mode") && !has("i6", "Eco Mode"));
        assert!(has("Haiku Light", "Light") && !has("Haiku Light", "Fan"));
        assert!(!has("Mammoth", "Fan"));
        let query = &spec.commands["query_all"];
        assert_eq!(kind_of(&spec, query), Some(PlainKind::TcpSlip));
        // It names a group and has no control to say which.
        assert_eq!(kind_of(&spec, &spec.commands["query_group"]), None);
    }
}
