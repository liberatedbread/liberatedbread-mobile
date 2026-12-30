// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Anova Precision Cooker Mini — `protocol_handler: "anova_mini_base64_json"`
//! (`anova-precision-cooker-mini.yaml`).
//!
//! Every value either way is one JSON object, as UTF-8, as Base64. The spec
//! describes the objects in prose, so [`bind_handler`] writes them down as
//! templates of the JSON text, and the characteristic's framing does the
//! Base64. Replies are decoded here, into the fields [`bind_handler`] names.
//!
//! What the reader promises: a field the cooker left out is left out, never a
//! zero; a state word nobody documented is shown as it came; and the serial
//! number is not a field, so it reaches no screen and no log.
//!
//! None of this has been run against a cooker.

use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine as _;
use serde_json::{Map, Value};

use super::text_command::text_command;
use crate::codec::types::{DecodedValue, DecodedValues, BASE64_TEXT_SCHEME};
use crate::error::ProtocolError;
use crate::spec::types::{
    AskFirst, AskRequirement, Characteristic, Command, DeviceSpec, Entity, FormatField, Parameter,
    ValueType,
};

pub const HANDLER_NAME: &str = "anova_mini_base64_json";
const STATE: &str = "54e53c60-367a-4783-a5c1-b1770c54142b";
const SET_TEMPERATURE: &str = "0f5639f7-3c4e-47d0-9496-0672c89ea48a";
const CURRENT_TEMPERATURE: &str = "6ffdca46-d6a8-4fb2-8fd9-c6330f1939e3";
const TIMER: &str = "a2b179f8-944e-436f-a246-c66caaf7061f";
const SYSTEM_INFO: &str = "153c9432-7c83-4b88-9252-7588229d5473";

/// No reply is documented to come near this.
const MAX_REPLY: usize = 4096;
const UNITS: [&str; 2] = ["C", "F"];

/// What a characteristic's object holds: its JSON key, our name for it and
/// its type. The first is what an entity on it shows.
fn fields_of(uuid: &str) -> &'static [(&'static str, &'static str, ValueType)] {
    match uuid.to_ascii_lowercase().as_str() {
        STATE => &[
            ("state", "state", ValueType::String),
            ("temperatureUnit", "temperature_unit", ValueType::Uint8),
            (
                "currentTemperature",
                "current_temperature",
                ValueType::Float32,
            ),
        ],
        CURRENT_TEMPERATURE => &[("current", "current_temperature", ValueType::Float32)],
        TIMER => &[
            ("remaining", "remaining", ValueType::Uint32),
            ("running", "running", ValueType::Bool),
        ],
        SYSTEM_INFO => &[("firmwareVersion", "firmware_version", ValueType::String)],
        _ => &[],
    }
}

/// Give a Mini's commands the text they send and its characteristics the
/// fields they answer with. Runs at parse time; a spec naming any other
/// handler is untouched.
pub fn bind_handler(spec: &mut DeviceSpec) {
    if spec.protocol_handler.as_deref() != Some(HANDLER_NAME) {
        return;
    }
    let mut can_start = false;
    for characteristic in spec
        .services
        .iter_mut()
        .flat_map(|s| &mut s.characteristics)
    {
        let uuid = characteristic.uuid.to_ascii_lowercase();
        if characteristic.format.is_none() && !fields_of(&uuid).is_empty() {
            characteristic.format = Some(format_of(&uuid));
        }
        if (uuid != STATE && uuid != SET_TEMPERATURE) || characteristic.framing.is_some() {
            continue;
        }
        let mut bound = false;
        for (name, command) in characteristic.commands.iter_mut().flatten() {
            let described = command.encoding.as_deref() == Some("json")
                && command.template.is_none()
                && command.value.is_none();
            if let Some(sendable) = described.then(|| bound_command(name, command)).flatten() {
                *command = sendable;
                bound = true;
                can_start |= name == "start_cooking";
            }
        }
        if bound {
            let mut framing = serde_yaml::Mapping::new();
            framing.insert("scheme".into(), BASE64_TEXT_SCHEME.into());
            characteristic.framing = Some(framing.into());
        }
    }
    for entity in &mut spec.entities {
        bind_entity(entity);
    }
    // The spec leaves starting out of its entities because a control sends on
    // a tap and this needs a temperature, a time and a yes. This one asks.
    let bound = |entity: &Entity| {
        entity
            .commands
            .values()
            .any(|c| c.as_str() == Some("start_cooking"))
    };
    if can_start && !spec.entities.iter().any(bound) {
        spec.entities.extend(
            serde_yaml::from_str::<Entity>(
                "{platform: button, name: Start Cooking, key: start, \
                 icon: 'mdi:pot-steam', commands: {press: start_cooking}}",
            )
            .ok(),
        );
    }
}

/// `described` with the text the cooker takes for it, where that is known.
fn bound_command(name: &str, described: &Command) -> Option<Command> {
    let number = |decimals, unit: Option<&str>, description: &str| Parameter {
        value_type: ValueType::String,
        decimals: Some(decimals),
        unit: unit.map(str::to_string),
        description: Some(description.to_string()),
        ..Default::default()
    };
    let setpoint = || {
        (
            "setpoint",
            number(1, None, "The water temperature to hold."),
        )
    };
    let ask = |message: &str, confirm: &str| AskFirst {
        message: message.to_string(),
        confirm_label: confirm.to_string(),
        read: Some(STATE.to_string()),
        unit_field: Some("temperature_unit".to_string()),
        require: None,
        stop_when: Vec::new(),
    };
    let (text, parameters, ask_first) = match name {
        "set_target_temperature" => (
            r#"{"setpoint": {setpoint}}"#,
            vec![setpoint()],
            Some(ask(
                "This heats the water if the cooker is running. The app does not know \
                 this cooker's limits: check the temperature and its unit.",
                "Set",
            )),
        ),
        "set_temperature_unit" => (
            r#"{"command": "changeUnit", "payload": {"temperatureUnit": "{unit}"}}"#,
            vec![(
                "unit",
                Parameter {
                    value_type: ValueType::String,
                    texts: Some(UNITS.map(str::to_string).to_vec()),
                    description: Some("0 for Celsius, 1 for Fahrenheit.".to_string()),
                    ..Default::default()
                },
            )],
            Some(AskFirst {
                // Whether a running target is converted is not known.
                require: Some(AskRequirement {
                    field: "state".to_string(),
                    value: "idle".to_string(),
                    refusal: "The unit can only be changed while the cooker is idle.".to_string(),
                }),
                ..ask(
                    "Every temperature is then read and set in the new unit.",
                    "Change",
                )
            }),
        ),
        // The last two fields are opaque to a local client. The vendor's own
        // client always sends them, and these are its example's values.
        "start_cooking" => (
            r#"{"command": "start", "payload": {"setpoint": {setpoint}, "timer": {timer}, "cookableId": "recipe123", "cookableType": "recipe"}}"#,
            vec![
                setpoint(),
                (
                    "timer",
                    Parameter {
                        min: Some(0),
                        ..number(0, Some("s"), "What a timer of 0 does is not known.")
                    },
                ),
            ],
            Some(ask(
                "This turns the heater on. Check that the cooker is clamped in place \
                 and in enough water, and stay with it.",
                "Start heating",
            )),
        ),
        "stop_cooking" => (r#"{"command": "stop"}"#, Vec::new(), None),
        _ => return None,
    };
    Some(Command {
        ask_first,
        advanced: described.advanced,
        advanced_reason: described.advanced_reason.clone(),
        ..text_command(&described.description, text, parameters)
    })
}

fn format_of(uuid: &str) -> Vec<FormatField> {
    fields_of(uuid)
        .iter()
        .map(|(_, name, field_type)| FormatField {
            // Places mean nothing in a JSON object; see `decode_value`.
            length: field_type.fixed_byte_size().unwrap_or(1),
            name: name.to_string(),
            field_type: field_type.clone(),
            unit: (*name == "remaining").then(|| "s".to_string()),
            values: (*name == "temperature_unit").then(|| {
                [("0", "Celsius"), ("1", "Fahrenheit")]
                    .map(|(raw, label)| (raw.to_string(), label.to_string()))
                    .into_iter()
                    .collect()
            }),
            ..Default::default()
        })
        .collect()
}

fn bind_entity(entity: &mut Entity) {
    if entity.platform.as_deref() == Some("climate") {
        // The state object has no target temperature in it, and the water's
        // must not be shown as one.
        entity.state_characteristic = None;
        return;
    }
    let Some(uuid) = entity.state_characteristic.as_deref() else {
        return;
    };
    let field = if entity.platform.as_deref() == Some("select") {
        Some("temperature_unit")
    } else {
        fields_of(uuid).first().map(|(_, name, _)| *name)
    };
    if let (Some(field), None) = (field, entity.value_field()) {
        entity.state_mapping.insert("value".into(), field.into());
    }
}

/// [`BASE64_TEXT_SCHEME`] as a [`super::image_upload::FragmentScheme`].
pub fn fragment_packet(request: super::image_upload::FragmentRequest<'_>) -> Vec<Vec<u8>> {
    vec![BASE64.encode(request.packet).into_bytes()]
}

/// The object a Mini sent, or `None` for any other device's value.
pub(super) fn decode_value(
    spec: &DeviceSpec,
    characteristic: &Characteristic,
    bytes: &[u8],
) -> Option<Result<DecodedValues, ProtocolError>> {
    let fields = fields_of(&characteristic.uuid);
    if spec.protocol_handler.as_deref() != Some(HANDLER_NAME) || fields.is_empty() {
        return None;
    }
    Some(read_object(bytes).map(|object| decode_object(&object, fields)))
}

fn read_object(bytes: &[u8]) -> Result<Map<String, Value>, ProtocolError> {
    // Never the bytes themselves: they can hold the serial number.
    let malformed = |what: &str| ProtocolError::MalformedReply(what.to_string());
    if bytes.len() > MAX_REPLY {
        return Err(malformed("longer than any reply this cooker sends"));
    }
    let text = BASE64
        .decode(bytes)
        .map_err(|_| malformed("not Base64 text"))?;
    match serde_json::from_slice(&text) {
        Ok(Value::Object(object)) => Ok(object),
        _ => Err(malformed("not a JSON object")),
    }
}

fn decode_object(object: &Map<String, Value>, fields: &[(&str, &str, ValueType)]) -> DecodedValues {
    let mut decoded = DecodedValues::new();
    for (key, name, field_type) in fields {
        let value = object.get(*key);
        let value = match (*name, field_type) {
            ("temperature_unit", _) => value
                .and_then(Value::as_str)
                .and_then(|unit| UNITS.iter().position(|u| *u == unit))
                .map(|raw| DecodedValue::Uint(raw as u64)),
            (_, ValueType::String) => value
                .and_then(Value::as_str)
                .map(|text| DecodedValue::String(text.to_string())),
            (_, ValueType::Bool) => value.and_then(Value::as_bool).map(DecodedValue::Bool),
            (_, ValueType::Float32) => value.and_then(Value::as_f64).map(DecodedValue::Float),
            _ => value.and_then(Value::as_u64).map(DecodedValue::Uint),
        };
        if let Some(value) = value {
            decoded.insert(name.to_string(), value);
        }
    }
    // The one documented error object, where the state would have been.
    let text = |key: &str| object.get(key).and_then(Value::as_str);
    if let (true, Some(error)) = (fields[0].0 == "state", text("error")) {
        let status = match text("code") {
            Some(code) => format!("{error} ({code})"),
            None => error.to_string(),
        };
        decoded.insert("state".to_string(), DecodedValue::Status(status));
    }
    decoded
}
