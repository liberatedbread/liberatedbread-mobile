// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Bluetooth Classic devices driven from their spec: a byte stream over
//! RFCOMM, with no characteristics and no message boundaries.
//!
//! A spec's `bluetooth_classic` block says which service carries the control
//! stream and how frames are told apart in it; its top-level `commands` with
//! `transport: rfcomm` are complete frames, and say what each is answered
//! with. This module turns those into what a client needs: where to connect,
//! what to send, and a [`Splitter`] that cuts what comes back into frames.
//! The socket itself is the platform's, on the Dart side.
//!
//! A command here is a [`Command`], the very type a characteristic's are, so
//! one encoder serves both links.

use std::collections::HashMap;

use indexmap::IndexMap;
use serde::Deserialize;
use serde_yaml::Value;

use crate::codec::types::{decode_leading_fields, unsupported_encoding_kind, DecodedValues};
use crate::error::ProtocolError;
use crate::protocol::traits::{DeviceProtocol, FieldMeta};
use crate::spec::bindings::matched_ble_variant_names;
use crate::spec::types::{
    parse_hex_bytes, Command, DeviceSpec, FormatField, NameMatch, Protocol, TemplateElement,
};

/// The Serial Port Profile. Every serial module publishes it, so on its own
/// it identifies nothing.
pub const SPP_UUID: &str = "00001101-0000-1000-8000-00805f9b34fb";

/// Longest frame buffered when the spec states no limit of its own.
const MAX_FRAME: usize = 64 * 1024;

/// Where a control stream is opened.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Endpoint {
    pub service_uuid: Option<String>,
    pub channel: Option<u8>,
    /// Whether the socket is authenticated, which on first contact means a
    /// pairing dialog. The wrong choice is refused by the device, or leaves
    /// a dialog it never answers.
    pub secure: bool,
}

/// What a command is answered with.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Reply {
    /// A frame the splitter will name after the command.
    Frame,
    /// Lines of text ended by the stream's prompt.
    Text,
    /// Nothing.
    Silent,
    /// The spec does not know.
    Unknown,
}

/// A parameter read back from the device: `state:<command>.<field>`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReadBack {
    pub parameter: String,
    pub command: String,
    pub field: String,
}

#[derive(Debug, Clone)]
pub struct StreamCommand {
    pub name: String,
    pub command: Command,
    pub reply: Reply,
    pub timeout_ms: Option<u32>,
    pub read_back: Vec<ReadBack>,
    /// Why this build cannot send it, when it cannot.
    pub unsupported: Option<String>,
}

/// One step of the handshake run on connecting.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Step {
    pub command: String,
    pub expect_response: bool,
    pub delay_ms: u32,
}

/// What an entity's control sends.
#[derive(Debug, Clone, PartialEq)]
pub struct EntityAction {
    pub role: String,
    pub command: String,
    pub values: Vec<(String, f64)>,
    /// The one parameter the control itself supplies, if it supplies one.
    pub value_parameter: Option<String>,
}

/// An entity bound to a field of a frame: `<command or push>.<field>`.
#[derive(Debug, Clone, PartialEq)]
pub struct StreamEntity {
    pub name: String,
    pub platform: String,
    pub device_class: Option<String>,
    pub unit: Option<String>,
    /// Asks the device for the reading. None for one only ever pushed.
    pub state_command: Option<String>,
    pub frame: Option<String>,
    pub field: Option<String>,
    pub options: Vec<(i64, String)>,
    /// The raw value that alone means "on"; any nonzero one without it.
    pub on_value: Option<i64>,
    pub min: Option<f64>,
    pub max: Option<f64>,
    pub actions: Vec<EntityAction>,
}

/// A kind of frame the device sends.
#[derive(Debug, Clone)]
struct Known {
    name: String,
    /// `None` matches any byte.
    prefix: Vec<Option<u8>>,
    length: Option<usize>,
    format: Vec<FormatField>,
}

#[derive(Debug, Clone, Copy)]
struct LengthField {
    offset: usize,
    size: usize,
    big_endian: bool,
    adjust: i64,
}

#[derive(Debug, Clone, Default)]
struct Framing {
    starts: Vec<Vec<u8>>,
    length: Option<LengthField>,
    max: usize,
    text: bool,
    prompt: Vec<u8>,
    line: Vec<u8>,
    /// HDLC's way: 7E on either side of a frame, and 7D before any 7E or 7D
    /// inside it, that byte's bit 5 turned over.
    flagged: bool,
    /// A flagged frame ends in a big-endian CRC-32/BZIP2 of the rest of it.
    crc: bool,
}

const FLAG: u8 = 0x7e;
const ESCAPE: u8 = 0x7d;

/// CRC-32/BZIP2: PNG's polynomial, not reflected.
fn crc32_bzip2(bytes: &[u8]) -> u32 {
    !bytes.iter().fold(u32::MAX, |crc, b| {
        (0..8).fold(crc ^ u32::from(*b) << 24, |crc, _| {
            (crc << 1) ^ if crc >> 31 == 1 { 0x04C1_1DB7 } else { 0 }
        })
    })
}

/// Alarms the device keeps and rings by itself, one to a slot.
///
/// Read from the `scheduling` block, the command that writes a slot, known by
/// its parameters, and the repeat codes in `protocol_details.repeat_byte`.
#[derive(Debug, Clone, PartialEq)]
pub struct StreamAlarms {
    pub slots: u8,
    /// Every command that writes a slot. Whoever keeps the list of alarms
    /// would not know it if anyone else sent one.
    pub commands: Vec<String>,
    set: String,
    clear: String,
    once: f64,
    daily: f64,
    /// Whether this model takes one that rings once.
    pub one_off: bool,
    /// The code for each day, Monday first, on a model that takes them.
    pub weekdays: Option<[u8; 7]>,
    /// What goes out, in order, right before the clock is set: the editor's
    /// `send_first`, but for the clock itself and anything that would want a
    /// value from someone or be confirmed first.
    pub clock_first: Vec<String>,
}

/// One alarm. The date is the day a one-off rings, and for a repeating one
/// the day it is written.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Alarm {
    /// The days it rings, Monday first; none for a one-off.
    pub weekdays: [bool; 7],
    pub year: u16,
    pub month: u8,
    pub day: u8,
    pub hour: u8,
    pub minute: u8,
}

/// A command and what goes in it.
pub type Filled = (String, HashMap<String, f64>);

const WEEKDAYS: [&str; 7] = [
    "monday",
    "tuesday",
    "wednesday",
    "thursday",
    "friday",
    "saturday",
    "sunday",
];
const ALARM_DATE_AND_TIME: [&str; 5] = ["year", "month", "day", "hour", "minute"];

fn settable(command: &StreamCommand) -> Vec<&str> {
    let mut names: Vec<&str> = command
        .command
        .parameters
        .iter()
        .flat_map(|p| p.params.iter())
        .filter(|(_, p)| p.is_user_settable())
        .map(|(name, _)| name.as_str())
        .collect();
    names.sort_unstable();
    names
}

/// The device's alarms, when the spec says enough to write every slot.
fn alarms(
    scheduling: &Value,
    details: &Value,
    commands: &[StreamCommand],
    variants: &[String],
) -> Option<StreamAlarms> {
    if scheduling.get("supported").and_then(Value::as_bool) != Some(true) {
        return None;
    }
    let this_model = |model: &Value| {
        variants.is_empty() || variants.iter().any(|v| Some(v.as_str()) == model.as_str())
    };
    let storage = scheduling.get("storage")?;
    let slots = storage.get("slots")?;
    let slots = slots.as_u64().or_else(|| {
        let counts: Vec<u64> = slots
            .as_mapping()?
            .iter()
            .filter(|(model, _)| this_model(model))
            .filter_map(|(_, n)| n.as_u64())
            .collect();
        // With the model unknown and the models' counts apart, there is no
        // list to keep: writing the fewest leaves the rest of a bigger box
        // ringing what they last held, and clearing the most writes a slot a
        // smaller one does not have.
        match counts[..] {
            [first, ref rest @ ..] if rest.iter().all(|n| *n == first) => Some(first),
            _ => None,
        }
    })?;
    let mut wanted = vec!["slot", "enabled", "repeat"];
    wanted.extend(ALARM_DATE_AND_TIME);
    wanted.sort_unstable();
    let usable = || commands.iter().filter(|c| c.unsupported.is_none());
    let set = usable().find(|c| settable(c) == wanted)?;
    let clear = usable().find(|c| settable(c) == ["slot"] && c.name.contains("alarm"))?;
    let code = |key| match hex(details.get("repeat_byte")?, key)[..] {
        [byte] => Some(f64::from(byte)),
        _ => None,
    };
    let weekdays = || {
        let bits = details.get("repeat_byte")?.get("weekday_bits")?;
        let mut codes = [0; 7];
        for (code, day) in codes.iter_mut().zip(WEEKDAYS) {
            let [byte] = hex(bits, day)[..] else {
                return None;
            };
            *code = byte;
        }
        Some(codes)
    };
    // With the model unknown, only what every one takes.
    let choices = storage.get("editor").and_then(|e| e.get("repeat_choices"));
    let takes = |choice: &str| {
        choices.and_then(Value::as_mapping).is_none_or(|models| {
            let mut here = models
                .iter()
                .filter(|(model, _)| this_model(model))
                .peekable();
            // A list that names no model here says nothing for this one.
            here.peek().is_some()
                && here.all(|(_, takes)| {
                    takes
                        .as_sequence()
                        .is_some_and(|t| t.iter().any(|c| c.as_str() == Some(choice)))
                })
        })
    };
    let needs_nothing = |c: &&StreamCommand| {
        !c.command.advanced
            && c.command
                .parameters
                .iter()
                .flat_map(|p| p.params.values())
                .all(|p| !p.is_user_settable())
    };
    let clock_first = storage
        .get("editor")
        .and_then(|e| e.get("send_first"))
        .and_then(Value::as_sequence)
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .filter_map(|name| usable().find(|c| c.name == name))
        .filter(needs_nothing)
        .map(|c| c.name.clone())
        .collect();
    let writes_a_slot = |c: &&StreamCommand| {
        let named = settable(c);
        named.contains(&"slot") && named.iter().all(|name| wanted.contains(name))
    };
    Some(StreamAlarms {
        commands: usable()
            .filter(writes_a_slot)
            .map(|c| c.name.clone())
            .collect(),
        slots: u8::try_from(slots).ok().filter(|n| *n > 0)?,
        set: set.name.clone(),
        clear: clear.name.clone(),
        once: code("one_shot")?,
        daily: code("every_day")?,
        one_off: takes("once"),
        weekdays: weekdays().filter(|_| takes("weekdays")),
        clock_first,
    })
}

/// Everything a client needs to drive one Classic device.
#[derive(Debug, Clone)]
pub struct ClassicSpec {
    pub endpoints: Vec<Endpoint>,
    pub connect_timeout_ms: u32,
    pub response_timeout_ms: u32,
    pub write_delay_ms: u32,
    /// Nothing answers until someone presses a button on it.
    pub wake_required: bool,
    pub commands: Vec<StreamCommand>,
    pub handshake: Vec<Step>,
    pub entities: Vec<StreamEntity>,
    pub alarms: Option<StreamAlarms>,
    known: Vec<Known>,
    framing: Framing,
}

/// The blocks read again from the document, where the typed model's
/// `commands` has no room for wire bytes and `initialization` wants GATT.
#[derive(Deserialize)]
struct Raw {
    bluetooth_classic: Value,
    #[serde(default)]
    commands: IndexMap<String, Value>,
    #[serde(default)]
    initialization: Vec<Value>,
    #[serde(default)]
    entities: Vec<Value>,
    #[serde(default)]
    obd: Value,
    #[serde(default)]
    scheduling: Value,
    #[serde(default)]
    protocol_details: Value,
}

fn text<'a>(value: &'a Value, key: &str) -> Option<&'a str> {
    value.get(key)?.as_str()
}

fn uint(value: &Value, key: &str) -> Option<u64> {
    value.get(key)?.as_u64()
}

fn millis(value: &Value, key: &str) -> Option<u32> {
    // A minute bounds every wait: a spec pack must not park the screen.
    uint(value, key).map(|ms| ms.min(60_000) as u32)
}

fn list<'a>(value: &'a Value, key: &str) -> &'a [Value] {
    value
        .get(key)
        .and_then(Value::as_sequence)
        .map(Vec::as_slice)
        .unwrap_or_default()
}

fn hex(value: &Value, key: &str) -> Vec<u8> {
    text(value, key)
        .and_then(parse_hex_bytes)
        .unwrap_or_default()
}

fn strings(value: &Value, key: &str) -> Vec<String> {
    list(value, key)
        .iter()
        .filter_map(|v| v.as_str().map(str::to_string))
        .collect()
}

fn prefix_pattern(raw: &str) -> Option<Vec<Option<u8>>> {
    let pattern = raw
        .split_whitespace()
        .map(|byte| match byte {
            "??" => Some(None),
            _ => u8::from_str_radix(byte, 16).ok().map(Some),
        })
        .collect::<Option<Vec<_>>>()?;
    (!pattern.is_empty()).then_some(pattern)
}

fn known_frame(name: &str, frame: &Value) -> Option<Known> {
    Some(Known {
        name: name.to_string(),
        prefix: prefix_pattern(text(frame, "prefix")?)?,
        length: uint(frame, "length")
            .and_then(|n| usize::try_from(n).ok())
            .filter(|n| (1..=MAX_FRAME).contains(n)),
        // One field at a time: a field this build cannot read costs that
        // reading, not the device.
        format: list(frame, "format")
            .iter()
            .filter_map(|f| serde_yaml::from_value::<FormatField>(f.clone()).ok())
            .filter(|f| f.offset.saturating_add(f.length) <= MAX_FRAME)
            .collect(),
    })
}

fn framing(serial: &Value) -> Framing {
    let declared = serial.get("framing").unwrap_or(&Value::Null);
    let length = (declared.get("length_prefix").and_then(Value::as_bool) == Some(true))
        .then(|| {
            Some(LengthField {
                offset: usize::try_from(uint(declared, "length_offset")?).ok()?,
                size: uint(declared, "length_size").filter(|n| matches!(n, 1 | 2 | 4))? as usize,
                big_endian: text(declared, "length_endianness") == Some("big"),
                adjust: declared
                    .get("length_adjust")
                    .and_then(Value::as_i64)
                    .unwrap_or(0),
            })
        })
        .flatten()
        .filter(|l| l.offset < 1024);
    Framing {
        starts: strings(declared, "rx_start_bytes")
            .iter()
            .filter_map(|s| parse_hex_bytes(s))
            .filter(|s| !s.is_empty())
            .collect(),
        length,
        max: uint(declared, "max_frame_bytes")
            .and_then(|n| usize::try_from(n).ok())
            .map_or(MAX_FRAME, |n| n.clamp(1, MAX_FRAME)),
        text: matches!(
            text(serial, "encoding"),
            Some("ascii_lines" | "at_commands")
        ),
        prompt: hex(serial, "prompt"),
        line: hex(serial, "line_terminator"),
        flagged: false,
        crc: false,
    }
}

/// The control services to try, those of the matched variants alone when the
/// spec tells its variants apart.
fn endpoints(classic: &Value, variants: &[String]) -> Vec<Endpoint> {
    let control: Vec<&Value> = list(classic, "profiles")
        .iter()
        .filter(|p| text(p, "role") == Some("control"))
        .collect();
    let scoped: Vec<&Value> = control
        .iter()
        .copied()
        .filter(|p| strings(p, "variants").iter().any(|v| variants.contains(v)))
        .collect();
    let mut out: Vec<Endpoint> = Vec::new();
    for profile in if scoped.is_empty() { control } else { scoped } {
        let endpoint = Endpoint {
            service_uuid: text(profile, "uuid").map(str::to_ascii_lowercase),
            channel: uint(profile, "channel")
                .and_then(|n| u8::try_from(n).ok())
                .filter(|n| (1..=30).contains(n)),
            // `unknown` means insecure first, by the format's own rule.
            secure: profile.get("secure").and_then(Value::as_bool) == Some(true),
        };
        // An L2CAP PSM is not RFCOMM.
        let reachable = endpoint.service_uuid.is_some() || endpoint.channel.is_some();
        if reachable && profile.get("psm").is_none() && !out.contains(&endpoint) {
            out.push(endpoint);
        }
    }
    out
}

/// Count the texts a `string` parameter may be from 0; see
/// [`crate::spec::types::Parameter::texts`].
fn number_texts(command: &mut Value) {
    let parameters = command
        .get_mut("parameters")
        .and_then(Value::as_mapping_mut)
        .into_iter()
        .flat_map(|m| m.values_mut())
        .filter_map(Value::as_mapping_mut);
    for parameter in parameters {
        let texts = parameter
            .get("allowed")
            .and_then(Value::as_sequence)
            .and_then(|all| all.iter().map(|t| t.as_str().map(str::to_string)).collect());
        let texts: Vec<String> = match texts {
            Some(texts) if parameter.get("type").and_then(Value::as_str) == Some("string") => texts,
            _ => continue,
        };
        parameter.insert(
            "allowed".into(),
            (0..texts.len()).collect::<Vec<_>>().into(),
        );
        if parameter.get("labels").is_none() {
            parameter.insert("labels".into(), texts.clone().into());
        }
        parameter.insert("texts".into(), texts.into());
    }
}

/// The wire form of a declared command, or None for one with no bytes.
fn wire_command(raw: &Value) -> Option<Command> {
    let mut raw = raw.clone();
    number_texts(&mut raw);
    let mut command: Command = serde_yaml::from_value(raw.clone()).ok()?;
    if command.template.is_some() {
        command.value = None;
    } else if command.value.is_none() {
        // A text command may be its own ASCII.
        let body = text(&raw, "body").filter(|b| !b.contains('{'))?;
        command.value = Some(body.as_bytes().to_vec());
    }
    Some(command)
}

/// What an OBD adapter's `obd:` block has to ask of a car: the request's own
/// hex, typed at the adapter as text. The same on every ELM327-style adapter,
/// so none needs code of its own.
///
/// Only the reads, and only those sent as they are: one that wants a header
/// set first would go to the wrong module without it.
fn obd_requests(obd: &Value) -> Vec<(String, Command)> {
    list(obd, "requests")
        .iter()
        .filter(|r| r.get("writes").and_then(Value::as_bool) == Some(false))
        .filter(|r| !strings(r, "requires").iter().any(|n| n == "custom_headers"))
        .filter_map(|r| {
            let request = parse_hex_bytes(text(r, "request")?)?;
            let typed: String = request.iter().map(|b| format!("{b:02X}")).collect();
            let mut command: Command = serde_yaml::from_value(Value::Mapping(
                [(
                    "description",
                    text(r, "description").unwrap_or_default().trim(),
                )]
                .into_iter()
                .map(|(k, v)| (Value::from(k), Value::from(v)))
                .collect(),
            ))
            .ok()?;
            command.value = Some(typed.into_bytes());
            Some((text(r, "name")?.to_string(), command))
        })
        .collect()
}

fn stream_command(name: &str, command: Command, response: Option<&Value>) -> StreamCommand {
    let mut read_back = Vec::new();
    let mut unsupported = unsupported_encoding_kind(&command);
    let defs = command.parameters.as_ref();
    for element in command.template.iter().flatten() {
        let TemplateElement::Param(parameter) = element else {
            continue;
        };
        let Some(def) = defs.and_then(|d| d.params.get(parameter.as_str())) else {
            unsupported = Some(format!("undeclared parameter '{parameter}'"));
            continue;
        };
        if !def.carried_type().is_encodable_param() {
            unsupported = Some(format!("{} parameter '{parameter}'", def.value_type));
        }
        let Some(source) = def.source.as_deref() else {
            continue;
        };
        match source
            .strip_prefix("state:")
            .and_then(|s| s.split_once('.'))
        {
            Some((command, field)) => read_back.push(ReadBack {
                parameter: parameter.clone(),
                command: command.to_string(),
                field: field.to_string(),
            }),
            None => unsupported = Some(format!("a value from {source}")),
        }
    }
    let expected = response.and_then(|r| r.get("expected"));
    let reply = if expected.and_then(Value::as_bool) == Some(false) {
        Reply::Silent
    } else if expected.and_then(Value::as_str) == Some("unknown") {
        // It may say what an answer would look like, but not that one comes:
        // 94Fifty's ball drops the link when it is turned off.
        Reply::Unknown
    } else if response.is_some_and(|r| r.get("prefix").is_some()) {
        Reply::Frame
    } else {
        Reply::Unknown
    };
    StreamCommand {
        name: name.to_string(),
        command,
        reply,
        timeout_ms: response.and_then(|r| millis(r, "timeout_ms")),
        read_back,
        unsupported,
    }
}

/// A code table: `options:` when it has one, else its integer keys.
fn option_table(mapping: &Value) -> Vec<(i64, String)> {
    let table = mapping.get("options").unwrap_or(mapping);
    table
        .as_mapping()
        .into_iter()
        .flatten()
        .filter_map(|(key, label)| {
            let raw = key.as_i64().or_else(|| key.as_str()?.parse().ok())?;
            Some((raw, label.as_str()?.to_string()))
        })
        .collect()
}

fn entity_action(role: &str, binding: &Value, commands: &[StreamCommand]) -> Option<EntityAction> {
    let name = binding.as_str().or_else(|| text(binding, "command"))?;
    let target = commands.iter().find(|c| c.name == name)?;
    // A card sends on a tap and asks nothing, so a command the spec wants
    // confirmed stays with the commands, where it is asked about.
    if target.unsupported.is_some() || target.command.advanced {
        return None;
    }
    let values: Vec<(String, f64)> = binding
        .get("values")
        .and_then(Value::as_mapping)
        .into_iter()
        .flatten()
        .filter_map(|(k, v)| Some((k.as_str()?.to_string(), v.as_f64()?)))
        .collect();
    let mut open = target
        .command
        .parameters
        .iter()
        .flat_map(|p| p.params.iter())
        .filter(|(name, p)| p.is_user_settable() && !values.iter().any(|(given, _)| given == *name))
        .map(|(name, _)| name.clone());
    let value_parameter = open.next();
    // Two blanks are more than one control can fill.
    if open.next().is_some() {
        return None;
    }
    Some(EntityAction {
        role: role.to_string(),
        command: name.to_string(),
        values,
        value_parameter,
    })
}

fn entity(raw: &Value, commands: &[StreamCommand], known: &[Known]) -> Option<StreamEntity> {
    let mapping = raw.get("state_mapping").unwrap_or(&Value::Null);
    let (frame, field) = text(raw, "state_field")
        .and_then(|f| f.split_once('.'))
        .filter(|(frame, field)| {
            known
                .iter()
                .any(|k| k.name == *frame && k.format.iter().any(|f| f.name == *field))
        })
        .unzip();
    let actions: Vec<EntityAction> = raw
        .get("commands")
        .and_then(Value::as_mapping)
        .into_iter()
        .flatten()
        .filter_map(|(role, binding)| entity_action(role.as_str()?, binding, commands))
        .collect();
    if frame.is_none() && actions.is_empty() {
        return None;
    }
    let mut options = option_table(mapping);
    if options.is_empty() {
        // A select with nothing to read back lists its choices once, on the
        // parameter it fills.
        options = actions
            .iter()
            .filter(|a| a.role == "select_option")
            .filter_map(|a| {
                let command = commands.iter().find(|c| c.name == a.command)?;
                let set = command.command.parameters.as_ref()?;
                set.params
                    .get(a.value_parameter.as_ref()?)?
                    .allowed_with_labels()
            })
            .flatten()
            .map(|(value, label)| (value, label.unwrap_or_else(|| value.to_string())))
            .collect();
    }
    Some(StreamEntity {
        name: text(raw, "name")?.to_string(),
        platform: text(raw, "platform").unwrap_or("sensor").to_string(),
        device_class: text(raw, "device_class").map(str::to_string),
        unit: text(raw, "unit").map(str::to_string),
        // Asked on every refresh, unasked: one the spec wants confirmed
        // first is not asked at all.
        state_command: text(raw, "state_command")
            .filter(|name| {
                commands
                    .iter()
                    .any(|c| c.name == *name && !c.command.advanced)
            })
            .map(str::to_string),
        frame: frame.map(str::to_string),
        field: field.map(str::to_string),
        options,
        on_value: mapping.get("on_value").and_then(Value::as_i64),
        min: raw.get("min").and_then(Value::as_f64),
        max: raw.get("max").and_then(Value::as_f64),
        actions,
    })
}

/// The commands an entity asks with or sends.
fn commands_of(raw: &Value) -> Vec<&str> {
    raw.get("commands")
        .and_then(Value::as_mapping)
        .into_iter()
        .flatten()
        .filter_map(|(_, b)| b.as_str().or_else(|| text(b, "command")))
        .chain(text(raw, "state_command"))
        .collect()
}

/// Whether what comes back can start with `start`, as far as both say.
fn agrees(prefix: &[Option<u8>], start: &[u8]) -> bool {
    prefix
        .iter()
        .zip(start)
        .all(|(p, s)| p.is_none_or(|p| p == *s))
}

impl ClassicSpec {
    /// Read how to drive the device called `device_name`, or say why this
    /// build cannot.
    ///
    /// The refusals are for streams the generic engine would get wrong: a
    /// handler of the device's own, a handshake with a step only prose
    /// describes, replies that are not on the wire as the spec spells them.
    pub fn read(spec: &DeviceSpec, yaml: &str, device_name: &str) -> Result<Self, String> {
        if !spec.extensions.contains_key("bluetooth_classic") {
            return Err("the spec has no Bluetooth Classic side".into());
        }
        if let Some(handler) = &spec.protocol_handler {
            return Err(format!("it is driven by its own handler, {handler}"));
        }
        let raw: Raw = serde_yaml::from_str(yaml).map_err(|e| e.to_string())?;
        let classic = &raw.bluetooth_classic;
        let Some(serial) = classic.get("serial") else {
            return Err("the spec describes no serial stream".into());
        };
        let variants = matched_ble_variant_names(spec, device_name, &[]);
        let endpoints = endpoints(classic, &variants);
        if endpoints.is_empty() {
            return Err("no control service it can open over RFCOMM".into());
        }

        let mut framing = framing(serial);
        let primary = spec.device.protocol == Protocol::Other("bluetooth_classic".into());
        let mut commands = Vec::new();
        let mut known = Vec::new();
        if primary {
            let inherited = text_of_device(spec, "transport");
            for (name, declared) in &raw.commands {
                if text(declared, "transport").or(inherited) != Some("rfcomm") {
                    continue;
                }
                let Some(command) = wire_command(declared) else {
                    continue;
                };
                let response = declared.get("response");
                known.extend(response.and_then(|r| known_frame(name, r)));
                commands.push(stream_command(name, command, response));
            }
        }
        // A Classic device borrows them too, where its stream takes the
        // commands of a Low Energy relative: OBDLink's MX+ does.
        if let Some(from) = serial.get("commands_from") {
            let shared = text(from, "characteristic")
                .and_then(|uuid| spec.find_characteristic(uuid))
                .and_then(|(_, c)| c.commands.as_ref());
            for (name, command) in shared.into_iter().flatten() {
                if commands.iter().all(|c| c.name != *name) {
                    commands.push(stream_command(name, command.clone(), None));
                }
            }
            if framing.text {
                for (name, command) in obd_requests(&raw.obd) {
                    if commands.iter().all(|c| c.name != name) {
                        commands.push(stream_command(&name, command, None));
                    }
                }
            }
        }
        if framing.text && !framing.prompt.is_empty() {
            for command in &mut commands {
                if command.reply == Reply::Unknown {
                    command.reply = Reply::Text;
                }
            }
        }
        let terminator = hex(serial, "command_terminator");
        for command in &mut commands {
            if let Some(value) = &mut command.command.value {
                if !terminator.is_empty() && !value.ends_with(&terminator) {
                    value.extend_from_slice(&terminator);
                }
            } else if let Some(template) = &mut command.command.template {
                template.extend(terminator.iter().map(|b| TemplateElement::Byte(*b)));
            }
        }
        known.extend(
            list(serial, "unsolicited")
                .iter()
                .filter_map(|f| known_frame(text(f, "name")?, f)),
        );

        // 94Fifty's replies are spelled as they read once unstuffed, so on
        // the wire not one starts as its prefix says.
        framing.flagged = framing.starts == [[FLAG]]
            && framing.length.is_none()
            && known.iter().all(|k| k.prefix[0] != Some(FLAG));
        framing.crc = raw
            .protocol_details
            .get("framing")
            .and_then(|f| f.get("crc"))
            .and_then(|c| text(c, "name"))
            == Some("CRC-32/BZIP2");
        let start_agrees = |frame: &Known| {
            framing.flagged
                || framing.starts.is_empty()
                || framing.starts.iter().any(|s| agrees(&frame.prefix, s))
        };
        if let Some(frame) = known.iter().find(|k| !start_agrees(k)) {
            return Err(format!(
                "its frames are wrapped in a way this build does not undo ({})",
                frame.name
            ));
        }
        for command in &mut commands {
            let missing = command.read_back.iter().find(|r| {
                !known
                    .iter()
                    .any(|k| k.name == r.command && k.format.iter().any(|f| f.name == r.field))
            });
            if let Some(r) = missing {
                command.unsupported = Some(format!("a value from {}.{}", r.command, r.field));
            }
        }

        let sendable = |name: &str| {
            commands
                .iter()
                .find(|c| c.name == name && c.unsupported.is_none())
        };
        let mut handshake = Vec::new();
        // The other protocol's handshake is not this link's.
        for step in raw.initialization.iter().filter(|_| primary) {
            // Sent on connecting, unasked: a step the spec wants confirmed
            // first cannot be.
            let ready = text(step, "command").and_then(sendable).filter(|c| {
                !c.command.advanced
                    && c.command
                        .parameters
                        .iter()
                        .flat_map(|p| p.params.values())
                        .all(|p| !p.is_user_settable())
            });
            let Some(command) = ready else {
                return Err("its handshake has a step this build cannot carry out".into());
            };
            handshake.push(Step {
                command: command.name.clone(),
                expect_response: step.get("expect_response").and_then(Value::as_bool) == Some(true),
                delay_ms: millis(step, "delay_ms").unwrap_or(0),
            });
        }

        // With the model known, the others' entities go, and with them the
        // commands nothing but those entities uses.
        let applies = |raw: &Value| {
            let scope = strings(raw, "variants");
            variants.is_empty() || scope.is_empty() || scope.iter().any(|v| variants.contains(v))
        };
        let (here, elsewhere): (Vec<&Value>, Vec<&Value>) =
            raw.entities.iter().partition(|e| applies(e));
        let mut entities: Vec<StreamEntity> = here
            .iter()
            .filter(|_| primary)
            .filter_map(|e| entity(e, &commands, &known))
            .collect();
        let alarms = alarms(&raw.scheduling, &raw.protocol_details, &commands, &variants);
        if let Some(alarms) = &alarms {
            // The list of alarms does this, and would not know it was done.
            entities.retain(|e| {
                let does = |a: &EntityAction| alarms.commands.contains(&a.command);
                !e.actions.iter().any(does)
            });
        }
        let used: Vec<&str> = here.iter().flat_map(|e| commands_of(e)).collect();
        for name in elsewhere.iter().flat_map(|e| commands_of(e)) {
            let needed = used.contains(&name) || handshake.iter().any(|s| s.command == name);
            if !needed {
                commands.retain(|c| c.name != name);
            }
        }

        let sends = commands.iter().any(|c| c.unsupported.is_none());
        if !sends && !known.iter().any(|k| !k.format.is_empty()) {
            return Err("it states no command to send and no reading to receive".into());
        }
        Ok(Self {
            endpoints,
            connect_timeout_ms: millis(serial, "connect_timeout_ms").unwrap_or(15_000),
            response_timeout_ms: millis(serial, "response_timeout_ms").unwrap_or(5_000),
            write_delay_ms: millis(serial, "inter_write_delay_ms").unwrap_or(0),
            wake_required: classic.get("wake_required").and_then(Value::as_bool) == Some(true),
            commands,
            handshake,
            entities,
            alarms,
            known,
            framing,
        })
    }

    pub fn encode(
        &self,
        name: &str,
        params: &HashMap<String, f64>,
    ) -> Result<Vec<u8>, ProtocolError> {
        let command = self
            .commands
            .iter()
            .find(|c| c.name == name)
            .ok_or_else(|| ProtocolError::CommandNotFound {
                uuid: "rfcomm".into(),
                command: name.into(),
            })?;
        if let Some(why) = &command.unsupported {
            return Err(ProtocolError::UnsupportedCommandEncoding(why.clone()));
        }
        crate::codec::types::encode_command(&command.command, params)
    }

    /// What to send so the device holds exactly `wanted`. Every slot is
    /// written: it keeps ringing whatever an unwritten one last held.
    pub fn alarm_writes(&self, wanted: &[Alarm]) -> Result<Vec<Filled>, ProtocolError> {
        let refuse = |why: String| ProtocolError::UnsupportedCommandEncoding(why);
        let Some(alarms) = &self.alarms else {
            return Err(refuse("this device keeps no alarms".into()));
        };
        if wanted.len() > usize::from(alarms.slots) {
            return Err(refuse(format!("it holds {} alarms", alarms.slots)));
        }
        let repeat = |days: &[bool; 7]| match (days, alarms.weekdays) {
            ([false, false, false, false, false, false, false], _) => Ok(alarms.once),
            ([true, true, true, true, true, true, true], _) => Ok(alarms.daily),
            (_, Some(codes)) => Ok(f64::from(
                days.iter()
                    .zip(codes)
                    .filter(|(on, _)| **on)
                    .fold(0, |mask, (_, code)| mask | code),
            )),
            _ => Err(refuse("its alarms cannot be set for some days only".into())),
        };
        let repeats: Vec<f64> = wanted
            .iter()
            .map(|a| repeat(&a.weekdays))
            .collect::<Result<_, _>>()?;
        let set = self.commands.iter().find(|c| c.name == alarms.set);
        let raw = |name: &str, value: f64| {
            let p = set.and_then(|c| c.command.parameters.as_ref()?.params.get(name));
            let offset = p.and_then(|p| p.value_offset).unwrap_or(0.0);
            (value - offset) / p.and_then(|p| p.scale).unwrap_or(1.0)
        };
        let writes: Vec<Filled> = (0..alarms.slots)
            .map(|i| {
                let slot = ("slot".to_string(), f64::from(i) + 1.0);
                let Some(alarm) = wanted.get(usize::from(i)) else {
                    return (alarms.clear.clone(), HashMap::from([slot]));
                };
                let when = [
                    f64::from(alarm.year),
                    f64::from(alarm.month),
                    f64::from(alarm.day),
                    f64::from(alarm.hour),
                    f64::from(alarm.minute),
                ];
                let mut values = HashMap::from([
                    slot,
                    ("enabled".to_string(), 1.0),
                    ("repeat".to_string(), repeats[usize::from(i)]),
                ]);
                for (name, value) in ALARM_DATE_AND_TIME.into_iter().zip(when) {
                    values.insert(name.to_string(), raw(name, value));
                }
                (alarms.set.clone(), values)
            })
            .collect();
        // All of it checked before any of it is sent.
        for (command, values) in &writes {
            self.encode(command, values)?;
        }
        Ok(writes)
    }

    pub fn splitter(&self) -> Splitter {
        Splitter {
            known: self.known.clone(),
            framing: self.framing.clone(),
            buffer: Vec::new(),
        }
    }

    fn known(&self, name: &str) -> Option<&Known> {
        self.known.iter().find(|k| k.name == name)
    }
}

fn text_of_device<'a>(spec: &'a DeviceSpec, key: &str) -> Option<&'a str> {
    spec.device.extensions.get(key)?.as_str()
}

/// Frames decode as characteristics do, a frame's name standing where a
/// characteristic's UUID would, so both read numbers the same way.
impl DeviceProtocol for ClassicSpec {
    fn encode_command(
        &self,
        _frame: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
    ) -> Result<Vec<u8>, ProtocolError> {
        self.encode(command_name, params)
    }

    fn decode_value(&self, frame: &str, bytes: &[u8]) -> Result<DecodedValues, ProtocolError> {
        let known = self.known(frame).ok_or_else(|| ProtocolError::NoFormat {
            uuid: frame.to_string(),
        })?;
        decode_leading_fields(bytes, &known.format)
    }

    fn commands_for_characteristic(&self, _frame: &str) -> Vec<String> {
        self.commands.iter().map(|c| c.name.clone()).collect()
    }

    fn fields_for_characteristic(&self, frame: &str) -> Vec<String> {
        self.known(frame)
            .map(|k| k.format.iter().map(|f| f.name.clone()).collect())
            .unwrap_or_default()
    }

    fn field_meta_for_characteristic(&self, frame: &str) -> Vec<FieldMeta> {
        self.known(frame)
            .into_iter()
            .flat_map(|k| &k.format)
            .map(|f| FieldMeta {
                name: f.name.clone(),
                scale: f.scale,
                value_offset: f.value_offset,
                unit: f.unit.clone(),
                values: f.values.clone(),
                unit_source: f.unit_source.clone(),
            })
            .collect()
    }
}

/// One piece of the stream.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub bytes: Vec<u8>,
    /// What it may be: every command or push declared with this very prefix.
    /// Empty for bytes nothing in the spec accounts for.
    pub names: Vec<String>,
    /// A whole reply on a text stream.
    pub text: bool,
}

/// Cuts a stream into frames, keeping what has not all arrived.
///
/// RFCOMM delivers bytes, not messages: a reply can come in two reads, or two
/// in one. Bytes that are no known frame are passed over up to the next one
/// that is, and handed out as they are, so one surprise does not cost the
/// replies behind it.
#[derive(Debug, Clone)]
pub struct Splitter {
    known: Vec<Known>,
    framing: Framing,
    buffer: Vec<u8>,
}

enum Cut {
    Frame(usize, Vec<String>),
    Junk(usize),
    Wait,
}

enum Fit {
    No,
    /// So far, but the buffer ends inside it.
    Partly,
    Yes,
}

fn fit(pattern: impl ExactSizeIterator<Item = Option<u8>>, bytes: &[u8]) -> Fit {
    let len = pattern.len();
    if !pattern.zip(bytes).all(|(p, b)| p.is_none_or(|p| p == *b)) {
        Fit::No
    } else if bytes.len() < len {
        Fit::Partly
    } else {
        Fit::Yes
    }
}

impl Splitter {
    /// Take in what a read returned, and give back the frames it completed.
    pub fn receive(&mut self, bytes: &[u8]) -> Vec<Frame> {
        self.buffer.extend_from_slice(bytes);
        self.drain(false)
    }

    /// The device has gone quiet: what is held will not be added to. This is
    /// the only end a reply of no stated length has.
    pub fn idle(&mut self) -> Vec<Frame> {
        self.drain(true)
    }

    fn drain(&mut self, quiet: bool) -> Vec<Frame> {
        let mut out: Vec<Frame> = Vec::new();
        while !self.buffer.is_empty() {
            if self.framing.text {
                let Some((end, whole)) = self.text_end(quiet) else {
                    break;
                };
                let mut bytes: Vec<u8> = self.buffer.drain(..end).collect();
                if whole {
                    bytes.truncate(end - self.framing.prompt.len());
                }
                out.push(Frame {
                    bytes,
                    names: Vec::new(),
                    text: whole,
                });
                continue;
            }
            if self.framing.flagged {
                let Some(frame) = self.flagged_frame(quiet) else {
                    break;
                };
                out.extend(frame);
                continue;
            }
            match self.cut(quiet) {
                Cut::Wait => break,
                Cut::Frame(len, names) => out.push(Frame {
                    bytes: self.buffer.drain(..len).collect(),
                    names,
                    text: false,
                }),
                Cut::Junk(len) => {
                    let junk = self.buffer.drain(..len);
                    match out.last_mut() {
                        Some(last) if last.names.is_empty() => last.bytes.extend(junk),
                        _ => out.push(Frame {
                            bytes: junk.collect(),
                            names: Vec::new(),
                            text: false,
                        }),
                    }
                }
            }
        }
        out
    }

    /// The next frame between two flags, unwrapped. `None` to wait for more,
    /// `Some(None)` for a flag with nothing before it.
    fn flagged_frame(&mut self, quiet: bool) -> Option<Option<Frame>> {
        let whole = self.buffer[0] == FLAG;
        let end = (1..self.buffer.len()).find(|&i| self.buffer[i] == FLAG);
        let end = end.or_else(|| {
            (quiet || self.buffer.len() > self.framing.max).then_some(self.buffer.len())
        })?;
        // The flag that ends one frame may start the next, so it stays.
        let closed = whole && end < self.buffer.len();
        let raw: Vec<u8> = self.buffer.drain(..end).collect();
        if raw == [FLAG] {
            return Some(None);
        }
        if !closed {
            return Some(Some(Frame {
                bytes: raw,
                names: Vec::new(),
                text: false,
            }));
        }
        let mut bytes = Vec::with_capacity(raw.len());
        let mut inside = raw[1..].iter();
        while let Some(&byte) = inside.next() {
            match (byte, inside.as_slice().first()) {
                (ESCAPE, Some(escaped)) => {
                    bytes.push(escaped ^ 0x20);
                    inside.next();
                }
                _ => bytes.push(byte),
            }
        }
        if self.framing.crc {
            let whole = bytes
                .split_last_chunk::<4>()
                .filter(|(packet, crc)| crc32_bzip2(packet) == u32::from_be_bytes(**crc))
                .map(|(packet, _)| packet.len());
            let Some(len) = whole else {
                return Some(Some(Frame {
                    bytes: raw,
                    names: Vec::new(),
                    text: false,
                }));
            };
            // Left on, it reads as the fields a short error reply lacks.
            bytes.truncate(len);
        }
        let names = self
            .known
            .iter()
            .filter(|k| matches!(fit(k.prefix.iter().copied(), &bytes), Fit::Yes))
            .map(|k| k.name.clone())
            .collect();
        Some(Some(Frame {
            bytes,
            names,
            text: false,
        }))
    }

    /// Where the text held ends, and whether its prompt ended it.
    fn text_end(&self, quiet: bool) -> Option<(usize, bool)> {
        let find = |needle: &[u8]| {
            (!needle.is_empty())
                .then(|| {
                    self.buffer
                        .windows(needle.len())
                        .position(|w| w == needle)
                        .map(|at| at + needle.len())
                })
                .flatten()
        };
        if self.framing.prompt.is_empty() {
            if let Some(end) = find(&self.framing.line) {
                return Some((end, false));
            }
        } else if let Some(end) = find(&self.framing.prompt) {
            return Some((end, true));
        }
        // A prompt is the only end there is to wait for: an ELM327 searching
        // for its car says nothing for seconds in the middle of a reply.
        let ended = quiet && self.framing.prompt.is_empty();
        (ended || self.buffer.len() > self.framing.max).then_some((self.buffer.len(), false))
    }

    fn starts_here(&self, bytes: &[u8]) -> Fit {
        if self.framing.starts.is_empty() {
            return Fit::Yes;
        }
        let mut best = Fit::No;
        for start in &self.framing.starts {
            match fit(start.iter().map(|b| Some(*b)), bytes) {
                Fit::Yes => return Fit::Yes,
                Fit::Partly => best = Fit::Partly,
                Fit::No => {}
            }
        }
        best
    }

    /// The next place past the first byte where a frame could start.
    fn resume(&self) -> usize {
        (1..self.buffer.len())
            .find(|&at| {
                let rest = &self.buffer[at..];
                if matches!(self.starts_here(rest), Fit::No) {
                    return false;
                }
                // With a length in every frame, its start bytes are enough.
                (self.framing.length.is_some() && !self.framing.starts.is_empty())
                    || self
                        .known
                        .iter()
                        .any(|k| !matches!(fit(k.prefix.iter().copied(), rest), Fit::No))
            })
            .unwrap_or(self.buffer.len())
    }

    fn cut(&self, quiet: bool) -> Cut {
        let bytes = &self.buffer;
        match self.starts_here(bytes) {
            Fit::No => return Cut::Junk(self.resume()),
            Fit::Partly if quiet => return Cut::Junk(bytes.len()),
            Fit::Partly => return Cut::Wait,
            Fit::Yes => {}
        }
        // The most telling prefix: `26 47 02` before `?? 47 02`.
        let telling = |k: &Known| (k.prefix.iter().flatten().count(), k.prefix.len());
        let best = self
            .known
            .iter()
            .filter(|k| matches!(fit(k.prefix.iter().copied(), bytes), Fit::Yes))
            .max_by_key(|k| telling(k));
        let could_be = self
            .known
            .iter()
            .any(|k| matches!(fit(k.prefix.iter().copied(), bytes), Fit::Partly));
        let names = || {
            self.known
                .iter()
                .filter(|k| best.is_some_and(|b| b.prefix == k.prefix))
                .map(|k| k.name.clone())
                .collect::<Vec<_>>()
        };
        let wait = |partial: bool| {
            if !quiet && bytes.len() <= self.framing.max {
                Cut::Wait
            } else if best.is_some() && !partial {
                Cut::Frame(bytes.len(), names())
            } else {
                Cut::Junk(self.resume())
            }
        };
        if let Some(length) = best.and_then(|k| k.length) {
            return if bytes.len() >= length {
                Cut::Frame(length, names())
            } else {
                wait(true)
            };
        }
        if let Some(field) = self.framing.length {
            let end = field.offset + field.size;
            let Some(raw) = bytes.get(field.offset..end) else {
                return wait(true);
            };
            let fold = |n: i64, b: &u8| (n << 8) | i64::from(*b);
            let counted = if field.big_endian {
                raw.iter().fold(0, fold)
            } else {
                raw.iter().rev().fold(0, fold)
            };
            return match usize::try_from(counted.saturating_add(field.adjust)) {
                Ok(total) if total >= end && total <= self.framing.max => {
                    if bytes.len() >= total {
                        Cut::Frame(total, names())
                    } else {
                        wait(true)
                    }
                }
                _ => Cut::Junk(self.resume()),
            };
        }
        if best.is_some() || could_be {
            return wait(best.is_none());
        }
        Cut::Junk(self.resume())
    }
}

/// One way a Classic device answers an inquiry or names itself once paired.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Inquiry {
    pub name: Option<NameMatch>,
    pub service_uuids: Vec<String>,
}

/// How to know a device by what the host's Bluetooth stack says of it.
///
/// `None` for a method that states nothing distinctive. The serial profile
/// alone would claim every serial module there is.
pub fn inquiries(spec: &DeviceSpec) -> Vec<Inquiry> {
    let methods = spec
        .device
        .extensions
        .get("discovery")
        .map(|d| list(d, "methods"))
        .unwrap_or_default();
    methods
        .iter()
        .filter(|m| text(m, "type") == Some("bt_classic_inquiry"))
        .filter_map(|m| m.get("bt_classic"))
        .map(|m| Inquiry {
            name: m
                .get("name")
                .and_then(|n| serde_yaml::from_value(n.clone()).ok()),
            service_uuids: strings(m, "service_uuids")
                .iter()
                .map(|u| u.to_ascii_lowercase())
                .collect(),
        })
        .filter(|i| {
            i.name.is_some()
                || i.service_uuids
                    .iter()
                    .any(|u| !u.eq_ignore_ascii_case(SPP_UUID))
        })
        .collect()
}

/// Whether a BLE advertisement of this device leads to its serial stream:
/// found over one radio, driven over the other, at the same address.
pub fn found_over_ble(spec: &DeviceSpec) -> bool {
    let Some(classic) = spec.extensions.get("bluetooth_classic") else {
        return false;
    };
    spec.device.protocol == Protocol::Other("bluetooth_classic".into())
        && matches!(text(classic, "ble_role"), Some("none" | "discovery_only"))
        && classic
            .get("address_shared_with_ble")
            .and_then(Value::as_bool)
            != Some(false)
}

#[cfg(test)]
#[path = "rfcomm_tests.rs"]
mod tests;
