// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The Dohm Connect white-noise machine (`yogasleep-dohm-connect.yaml`, whose
//! `protocol_details.examples` are the tests' vectors).
//!
//! ```text
//! LETTER[,ID[,VALUE]]$   lower case asks, upper case sets
//!   m,00532A$ → M,1$     M,00532A,1$ → OK$     S,00532A,11$ → Failed 03$
//! ```
//!
//! Two things keep that out of the generic encoder. Every command carries the
//! unit's own ID, which only the unit can tell (`i$`), and the fan speed goes
//! out as decimal text. [`bind_commands`] writes [`ID_HERE`] where the ID
//! belongs and lets the speed be a number; Dart's `DohmBleService` learns the
//! ID once per connection and puts it in ([`addressed`]). A command that
//! reached the radio without that layer names a unit that does not exist.
//!
//! None of this has been run against a machine.

use super::text_command::text_command;
use crate::codec::types::{DecodedValue, DecodedValues};
use crate::error::ProtocolError;
use crate::spec::types::{
    Characteristic, DeviceSpec, Entity, FormatField, Parameter, TemplateElement, ValueType,
};

pub const SERVICE: &str = "00005600-d102-11e1-9b23-00025b005aa5";
pub const CHANNEL: &str = "00005601-d102-11e1-9b23-00025b005aa5";
/// Asks for the ID, and the only command that carries none.
pub const ASK_ID: &[u8] = b"i$";

/// Stands for the unit's ID in an encoded command.
const ID_HERE: u8 = b'?';
const SPEEDS: std::ops::RangeInclusive<i64> = 1..=10;

/// Give the machine's power and speed commands a form a control can send, and
/// its two replies a format. Runs at parse time; a spec without this
/// characteristic is untouched.
pub fn bind_commands(spec: &mut DeviceSpec) {
    let Some(channel) = spec
        .services
        .iter_mut()
        .filter(|s| s.uuid.eq_ignore_ascii_case(SERVICE))
        .flat_map(|s| &mut s.characteristics)
        .find(|c| c.uuid.eq_ignore_ascii_case(CHANNEL))
    else {
        return;
    };
    let Some(commands) = channel.commands.as_mut() else {
        return;
    };
    // The rest are schedules, the clock and the name, which need a form of
    // their own, and guesses nobody has seen answered.
    let mut bound = Vec::new();
    for (name, text) in [
        ("get_power", "m,?$"),
        ("power_on", "M,?,1$"),
        ("power_off", "M,?,0$"),
        ("get_speed", "s,?$"),
        ("set_speed", "S,?,{speed}$"),
    ] {
        let Some(command) = commands.get_mut(name) else {
            continue;
        };
        let names_the_unit = command.template.iter().flatten().any(
            |element| matches!(element, TemplateElement::Param(param) if param == "device_id"),
        );
        if !names_the_unit || command.advanced {
            continue;
        }
        let speed = Parameter {
            value_type: ValueType::String,
            decimals: Some(0),
            min: Some(*SPEEDS.start()),
            max: Some(*SPEEDS.end()),
            ..Default::default()
        };
        let parameters = match name {
            "set_speed" => vec![("speed", speed)],
            _ => Vec::new(),
        };
        *command = text_command(&command.description, text, parameters);
        bound.push(name);
    }
    let all = |names: [&str; 2]| names.iter().all(|name| bound.contains(name));
    if channel.format.is_some() || !all(["get_power", "power_on"]) {
        return;
    }
    let field = |name: &str| FormatField {
        // Places mean nothing in a line of text; see `decode_value`.
        length: 1,
        name: name.to_string(),
        field_type: ValueType::Uint8,
        ..Default::default()
    };
    channel.format = Some(vec![field("power"), field("speed")]);

    let mut has_speed = false;
    for entity in &mut spec.entities {
        let binds = |entity: &Entity, name: &str| {
            entity.commands.values().any(|c| c.as_str() == Some(name))
        };
        has_speed |= binds(entity, "set_speed");
        if binds(entity, "power_on") && entity.value_field().is_none() {
            entity.state_mapping.insert("value".into(), "power".into());
            entity.state_command.get_or_insert("get_power".into());
        }
    }
    // The spec binds no speed control because none of its own words could
    // send one.
    if all(["get_speed", "set_speed"]) && !has_speed {
        let speed = serde_yaml::from_str::<Entity>(&format!(
            "{{platform: number, name: Fan Speed, icon: 'mdi:fan', \
             state_characteristic: '{CHANNEL}', state_mapping: {{value: speed}}, \
             state_command: get_speed, \
             min: {}, max: {}, step: 1, \
             commands: {{set_value: set_speed}}}}",
            SPEEDS.start(),
            SPEEDS.end(),
        ));
        spec.entities.extend(speed.ok());
    }
    // Subscribing and asking for the ID are the session's.
    spec.initialization.clear();
}

/// The reading in one reply, or `None` for any other device's value. Replies
/// that carry none (`OK$`, the ID) say nothing.
pub(super) fn decode_value(
    characteristic: &Characteristic,
    bytes: &[u8],
) -> Option<Result<DecodedValues, ProtocolError>> {
    if !characteristic.uuid.eq_ignore_ascii_case(CHANNEL) {
        return None;
    }
    let mut decoded = DecodedValues::new();
    let reading = report(bytes, b'M')
        .filter(|on| *on <= 1)
        .map(|on| ("power", on))
        .or_else(|| Some(("speed", report(bytes, b'S')?)));
    if let Some((name, value)) = reading {
        decoded.insert(name.to_string(), DecodedValue::Uint(value));
    }
    Some(Ok(decoded))
}

/// The one number of a `LETTER,NN$` report.
fn report(bytes: &[u8], letter: u8) -> Option<u64> {
    let digits = bytes
        .strip_prefix(&[letter, b','])?
        .strip_suffix(b"$")
        .filter(|d| (1..=2).contains(&d.len()) && d.iter().all(u8::is_ascii_digit))?;
    std::str::from_utf8(digits).ok()?.parse().ok()
}

/// The ID in the reply to [`ASK_ID`].
pub fn device_id(reply: &[u8]) -> Option<String> {
    let id = reply.strip_prefix(b"I,")?.strip_suffix(b"$")?;
    let usable = (1..=16).contains(&id.len()) && id.iter().all(u8::is_ascii_alphanumeric);
    usable.then(|| String::from_utf8_lossy(id).into_owned())
}

/// `command` as the generic encoder rendered it, addressed to the unit `id`.
pub fn addressed(command: &[u8], id: &str) -> Vec<u8> {
    match command {
        [letter, b',', ID_HERE, rest @ ..] => [&[*letter, b','], id.as_bytes(), rest].concat(),
        _ => command.to_vec(),
    }
}

/// What a reply says about the command it may be answering.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Answer {
    Yes,
    Refused,
    /// Nothing: a late reply to some other command.
    Unrelated,
}

/// Judge `reply` as the answer to `sent`, the addressed command. Replies name
/// no command, so a question takes only its own letter's report and a setting
/// only a verdict.
pub fn answer(sent: &[u8], reply: &[u8]) -> Answer {
    if reply == sent || reply.starts_with(b"Failed") {
        return Answer::Refused;
    }
    let letter = sent.first().copied().unwrap_or_default();
    let answers = if letter.is_ascii_lowercase() {
        reply.starts_with(&[letter.to_ascii_uppercase(), b','])
    } else {
        reply == b"OK$"
    };
    if answers {
        Answer::Yes
    } else {
        Answer::Unrelated
    }
}

/// Whether `command` turns the machine off, which waits for nothing.
pub fn is_off(command: &[u8]) -> bool {
    command.starts_with(b"M,") && command.ends_with(b",0$")
}
