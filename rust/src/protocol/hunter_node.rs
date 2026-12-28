// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Hunter NODE-BT irrigation controllers —
//! `protocol_handler: "hunter_node_bt_json_nus"` (`hunter-node-bt.yaml`,
//! whose `protocol_details.pin_authentication` vectors are the tests').
//!
//! Requests are JSON text on the Nordic UART service and replies are JSON
//! ended by a NUL, once the owner's PIN has been proved on a service of the
//! controller's own:
//!
//! ```text
//! packet = type | result | challenge u16le | response u16le, each byte masked
//!   app → 1 login;  controller → 2 challenge
//!   app → 3 response = pin ^ challenge;  controller → 4 result, 0 accepts
//! ```
//!
//! [`bind_handler`] moves the spec's top-level request bodies onto the
//! request characteristic, so the cards render them like any command. The
//! login, the 20-byte writes and the replies need the connection, and live in
//! Dart's `HunterNodeBleService`, which gets every byte from here.
//!
//! The mask is XOR with a constant that leaves zero alone. It hides nothing
//! and encrypts nothing: the messages themselves are in the clear.
//!
//! None of this has been run against a controller.

use serde_json::{Map, Value};

use super::text_command::text_command;
use crate::codec::types::{DecodedValue, DecodedValues};
use crate::error::ProtocolError;
use crate::spec::types::{
    value_table, AskFirst, Characteristic, Command, DeviceSpec, FormatField, Parameter,
    PayloadFormatField, SpecCommand, ValueType,
};

pub const HANDLER_NAME: &str = "hunter_node_bt_json_nus";
/// The Nordic UART service, which any number of other devices carry too.
pub const MESSAGE_SERVICE: &str = "6e400001-b5a3-f393-e0a9-e50e24dcca9e";
pub const REQUEST: &str = "6e400002-b5a3-f393-e0a9-e50e24dcca9e";
pub const RESPONSE: &str = "6e400003-b5a3-f393-e0a9-e50e24dcca9e";
/// The service that says a device is one of these controllers.
pub const PIN_SERVICE: &str = "0ed3e3d3-8cd8-4f29-8fec-a7d3a2c5443e";
pub const PIN: &str = "4c9dbe52-3566-4dfc-a299-4ea1353970e2";

/// The longest run the spec lets a client ask for, in seconds.
const MAX_RUN: u64 = 300;
const STATIONS: u64 = 4;

/// Runs at parse time; a spec naming any other handler is untouched.
pub fn bind_handler(spec: &mut DeviceSpec) {
    if spec.protocol_handler.as_deref() != Some(HANDLER_NAME) {
        return;
    }
    // Only what an entity uses. The rest of the list starts whole programs,
    // and would be one tap in the raw command list.
    let bound = |name: &str| {
        spec.entities.iter().any(|e| {
            e.state_command.as_deref() == Some(name)
                || e.commands.values().any(|c| c.as_str() == Some(name))
        })
    };
    let commands: indexmap::IndexMap<String, Command> = spec
        .commands
        .iter()
        .filter(|(name, _)| bound(name))
        .filter_map(|(name, command)| Some((name.clone(), request_of(command)?)))
        .collect();
    let format: Vec<FormatField> = spec
        .entities
        .iter()
        .filter_map(|e| e.value_field())
        .filter_map(|wanted| {
            let field = spec
                .payload_formats
                .values()
                .flat_map(|p| &p.fields)
                .find(|f| f.name == wanted)?;
            Some(reading_of(field))
        })
        .collect();
    if commands.is_empty() {
        return;
    }
    let channels =
        |uuid: &'static str| move |c: &&mut Characteristic| c.uuid.eq_ignore_ascii_case(uuid);
    let mut characteristics = spec
        .services
        .iter_mut()
        .flat_map(|s| &mut s.characteristics);
    if let Some(request) = characteristics.find(channels(REQUEST)) {
        request.commands.get_or_insert(commands);
    }
    let mut characteristics = spec
        .services
        .iter_mut()
        .flat_map(|s| &mut s.characteristics);
    if let Some(response) = characteristics.find(channels(RESPONSE)) {
        response.format.get_or_insert(format);
    }
    for entity in &mut spec.entities {
        if entity.state_command.is_some() && entity.state_characteristic.is_none() {
            entity.state_characteristic = Some(RESPONSE.to_string());
        }
    }
    // Subscribing and logging in are the session's.
    spec.initialization.clear();
}

/// One of the spec's top-level requests as a command for [`REQUEST`].
fn request_of(command: &SpecCommand) -> Option<Command> {
    let on_request = command.extensions.get("characteristic")?.as_str()?;
    if !on_request.eq_ignore_ascii_case(REQUEST) || command.advanced {
        return None;
    }
    let body = command.body.as_deref()?;
    let mut parameters: Vec<(&str, Parameter)> = command
        .parameters
        .iter()
        .map(|(name, p)| {
            let parameter = Parameter {
                value_type: ValueType::String,
                decimals: Some(0),
                min: p.min.map(|v| v as i64),
                max: p.max.map(|v| v as i64),
                default: p.default.as_ref().and_then(|v| v.as_f64()),
                unit: p.unit.clone(),
                ..Default::default()
            };
            (name.as_str(), parameter)
        })
        .collect();
    // In no template: it is what the login before every request needs, and
    // naming it here is what makes the app ask for it.
    parameters.push((
        "pin",
        Parameter {
            value_type: ValueType::String,
            source: Some("credential:pin".to_string()),
            description: Some(
                "The controller's four-digit owner PIN. It is 0000 if none was ever set."
                    .to_string(),
            ),
            ..Default::default()
        },
    ));
    let mut request = text_command(
        command.description.as_deref().unwrap_or_default(),
        body,
        parameters,
    );
    if body.contains("\"Manual\"") && !body.contains("\"StopAll\"") {
        request.ask_first = Some(AskFirst {
            message: "This opens a water valve. The controller keeps watering until the time \
                      is up, even if this phone disconnects. Stopping all stations ends it \
                      early."
                .to_string(),
            confirm_label: "Start watering".to_string(),
            ..Default::default()
        });
    }
    Some(request)
}

fn reading_of(field: &PayloadFormatField) -> FormatField {
    let values: indexmap::IndexMap<String, String> = value_table(field.extensions.get("values"))
        .into_iter()
        .collect();
    FormatField {
        // Places mean nothing in a JSON object; see `decode_value`.
        length: 4,
        name: field.name.clone(),
        field_type: ValueType::Uint32,
        unit: field.unit.clone(),
        values: (!values.is_empty()).then_some(values),
        ..Default::default()
    }
}

/// The readings in one reply, or `None` for any other device's value. A reply
/// holding none of them (an acknowledgement, the other of the two reads) says
/// nothing.
pub(super) fn decode_value(
    spec: &DeviceSpec,
    characteristic: &Characteristic,
    bytes: &[u8],
) -> Option<Result<DecodedValues, ProtocolError>> {
    if spec.protocol_handler.as_deref() != Some(HANDLER_NAME)
        || !characteristic.uuid.eq_ignore_ascii_case(RESPONSE)
    {
        return None;
    }
    let mut decoded = DecodedValues::new();
    // What the characteristic holds before anything was asked.
    if bytes.is_empty() {
        return Some(Ok(decoded));
    }
    let object = match read_object(bytes) {
        Ok(object) => Value::Object(object),
        Err(error) => return Some(Err(error)),
    };
    for field in characteristic.format.iter().flatten() {
        let value = field
            .name
            .split('.')
            .try_fold(&object, |at, key| at.get(key));
        if let Some(value) = value.and_then(Value::as_u64) {
            decoded.insert(field.name.clone(), DecodedValue::Uint(value));
        }
    }
    Some(Ok(decoded))
}

fn malformed(what: &str) -> ProtocolError {
    ProtocolError::MalformedReply(what.to_string())
}

fn read_object(bytes: &[u8]) -> Result<Map<String, Value>, ProtocolError> {
    match serde_json::from_slice(bytes) {
        Ok(Value::Object(object)) => Ok(object),
        _ => Err(malformed("the controller's reply is not a JSON object")),
    }
}

/// What a request does, which decides how it is sent.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RequestKind {
    Read,
    /// Opens a valve. Never sent twice.
    Start,
    Stop,
}

/// What `body` asks for, or `None` when it is not a request this app sends.
/// Schedule edits, a PIN change and a factory reset are all JSON too.
pub fn request_kind(body: &[u8]) -> Option<RequestKind> {
    let object = read_object(body).ok()?;
    let mut entries = object.iter();
    let (Some((verb, value)), None) = (entries.next(), entries.next()) else {
        return None;
    };
    match verb.as_str() {
        "Read" => value.is_string().then_some(RequestKind::Read),
        "Manual" => {
            let manual = value.as_object()?;
            if manual.len() == 1 && manual.get("StopAll") == Some(&Value::Bool(true)) {
                return Some(RequestKind::Stop);
            }
            let within = |key: &str, max| {
                manual
                    .get(key)
                    .and_then(Value::as_u64)
                    .is_some_and(|v| (1..=max).contains(&v))
            };
            (manual.len() == 2 && within("StationNumber", STATIONS) && within("RunTime", MAX_RUN))
                .then_some(RequestKind::Start)
        }
        _ => None,
    }
}

/// Whether `reply` (without its NUL) answers a request of `kind`: `None` when
/// it answers something else, and otherwise whether it was accepted.
pub fn reply_accepts(kind: RequestKind, reply: &[u8]) -> Result<Option<bool>, ProtocolError> {
    let object = read_object(reply)?;
    let status = object.get("Status");
    Ok(match (kind, status) {
        (RequestKind::Read, None) => Some(true),
        // An acknowledgement come late is not a reading; a refusal is.
        (RequestKind::Read, Some(status)) => (status.as_u64() != Some(0)).then_some(false),
        (_, Some(status)) => Some(status.as_u64() == Some(0)),
        (_, None) => None,
    })
}

const MASK: u8 = 0xac;

fn mask(byte: u8) -> u8 {
    match byte {
        0 => 0,
        _ => byte ^ MASK,
    }
}

/// The packet that asks for a challenge.
pub fn login_request() -> [u8; 6] {
    [1, 0, 0, 0, 0, 0].map(mask)
}

/// `pin` as it is entered: four decimal digits.
pub fn parse_pin(pin: &str) -> Option<u16> {
    (pin.len() == 4 && pin.bytes().all(|b| b.is_ascii_digit()))
        .then(|| pin.parse().ok())
        .flatten()
}

fn unmask(packet: &[u8], expected: u8) -> Result<[u8; 6], ProtocolError> {
    let packet: [u8; 6] = packet
        .try_into()
        .map_err(|_| malformed("a login packet is six bytes"))?;
    let packet = packet.map(mask);
    if packet[0] != expected {
        return Err(malformed("not the login packet expected here"));
    }
    Ok(packet)
}

/// The answer to `challenge`, or `None` to ask for another one: the mask
/// turns two different bytes into zero, so a challenge or an answer holding
/// either cannot be told apart from the other.
pub fn login_response(pin: u16, challenge: &[u8]) -> Result<Option<[u8; 6]>, ProtocolError> {
    let challenge = unmask(challenge, 2)?;
    if challenge[1] != 0 {
        return Err(malformed("the controller refused to start a login"));
    }
    let random = [challenge[2], challenge[3]];
    let pin = pin.to_le_bytes();
    let response = [random[0] ^ pin[0], random[1] ^ pin[1]];
    let ambiguous = |byte: &u8| *byte == 0 || *byte == MASK;
    if random.iter().chain(&response).any(ambiguous) {
        return Ok(None);
    }
    Ok(Some(
        [3, 0, random[0], random[1], response[0], response[1]].map(mask),
    ))
}

/// Whether the controller took the PIN.
pub fn login_accepted(result: &[u8]) -> Result<bool, ProtocolError> {
    Ok(unmask(result, 4)?[1] == 0)
}
