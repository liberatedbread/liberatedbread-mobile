// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Drive a device whose control surface is SOAP actions rather than GATT
//! characteristics, from the spec and nothing else.
//!
//! The BLE path turns a spec command into bytes and hands them to the radio.
//! This is the same job one transport over: a spec command becomes an HTTP
//! request, and a returned value becomes an entity reading. Everything
//! device-specific — which action, which arguments, what a returned `8` means
//! — comes out of the YAML, so a second SOAP device is a spec, not a patch.
//!
//! What lives here is what a transport cannot work out for itself: parameter
//! defaulting, argument substitution held to each parameter's declared type
//! and bounds, XML escaping, and the read-back rule that keeps a two-argument
//! action from clearing the argument nobody meant to change. What
//! deliberately does NOT live here is I/O. This crate has no HTTP client and
//! wants none: the caller resolves the address, sends the request and hands
//! the reply back as name→value pairs, exactly as the BLE path hands back the
//! bytes it read.

use std::borrow::Cow;
use std::collections::BTreeMap;

use crate::error::ProtocolError;
use crate::spec::types::{scalar_to_string, DeviceSpec, Entity, SpecCommand};

/// The SOAP transport a command must declare to be sendable from here.
pub const TRANSPORT: &str = "soap";

/// A rendered request, ready for whatever the caller uses to speak HTTP.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SoapRequest {
    /// `serviceType` URN. The caller resolves the control URL by matching this
    /// against the device's own service list — never by trusting a path.
    pub service: String,
    pub action: String,
    /// Value of the `SOAPACTION` header, quotes included. They are part of the
    /// value, and firmware that rejects the request does not say why.
    pub soap_action: String,
    /// Conventional path, when the spec states one. A fallback for a client
    /// that has not fetched the description yet, not an address to prefer.
    pub path: Option<String>,
    pub body: String,
    /// What the command's `auth:` adds, beside the content type and
    /// `SOAPACTION` every request carries.
    pub headers: Vec<(String, String)>,
}

/// The envelope every Wemo-generation SOAP device expects, used when the spec
/// publishes no template of its own.
///
/// Two things about this shape are load-bearing and neither is what a
/// general-purpose XML library emits by default: the `xmlns:u` declaration
/// sits **on the action element** rather than being hoisted to the envelope,
/// and the arguments are **unqualified** — `<ssid>x</ssid>`, never
/// `<u:ssid>x</u:ssid>`. Both are equivalent XML and neither is what these
/// devices are used to receiving.
const DEFAULT_TEMPLATE: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
<s:Body>
<u:{action} xmlns:u="{serviceType}">
{arguments}
</u:{action}>
</s:Body>
</s:Envelope>
"#;

/// Render one of the spec's `commands` into a request.
///
/// `values` supplies the parameters the caller owns plus any read-back values
/// it fetched; anything else the command declares must carry a `default`, or
/// this fails rather than sending a half-filled action. A `source` parameter
/// has no default by the spec's own rule, so skipping its read-back is one of
/// the failures — the alternative was a renderer quietly substituting 0 into
/// a cook timer. Values are matched by name, and one whose parameter declares
/// a non-string type must be of that type and inside its bounds.
pub fn render_request(
    spec: &DeviceSpec,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<SoapRequest, ProtocolError> {
    let command = super::top_level_command(spec, command_name)?;
    render_command(spec, command_name, command, values)
}

/// Render a command already in hand — the path a resolved control takes, which
/// has the command borrowed from its own resolution.
pub fn render_command(
    spec: &DeviceSpec,
    command_name: &str,
    command: &SpecCommand,
    values: &BTreeMap<String, String>,
) -> Result<SoapRequest, ProtocolError> {
    // A command for a transport this crate does not speak must not be rendered
    // as though it were SOAP: the result would be a well-formed request for
    // the wrong protocol, which fails at the device rather than here.
    if command.transport.as_deref().unwrap_or(TRANSPORT) != TRANSPORT {
        return Err(ProtocolError::UnsupportedCommandEncoding(
            command.transport.clone().unwrap_or_default(),
        ));
    }
    let (Some(service), Some(action)) = (command.service.as_deref(), command.action.as_deref())
    else {
        return Err(ProtocolError::EmptyCommand);
    };

    let mut rendered = Vec::with_capacity(command.arguments.len());
    for (name, template) in &command.arguments {
        let literal =
            scalar_to_string(template).ok_or_else(|| ProtocolError::ParameterInvalid {
                name: name.clone(),
                value: 0.0,
                reason: "argument value is not a scalar".to_string(),
            })?;
        let value = match super::http::placeholder(&literal) {
            Some(param) => typed_value(
                command,
                param,
                super::resolve_parameter(command, command_name, param, values)?,
            )?,
            None => literal,
        };
        rendered.push(format!("<{name}>{}</{name}>", escape_xml(&value)));
    }

    let body = template_for(spec)
        .replace("{action}", action)
        .replace("{serviceType}", service)
        .replace("{arguments}", &rendered.join("\n"));

    Ok(SoapRequest {
        service: service.to_string(),
        action: action.to_string(),
        soap_action: format!("\"{service}#{action}\""),
        path: command.path.clone(),
        body: body.trim().to_string(),
        // Not refused without a credential, as an HTTP command is: a Bravia
        // set to need no authentication answers the bare request.
        headers: match super::http::with_auth_headers(
            Vec::new(),
            spec,
            command,
            command_name,
            values,
        ) {
            Err(ProtocolError::ParameterMissing(_)) => Vec::new(),
            rendered => rendered?,
        },
    })
}

/// The request template the spec publishes, or the standard envelope.
///
/// Read from the spec first because a spec that documents its own wire format
/// byte for byte is making a claim a consumer should honour — and because the
/// next SOAP device may not spell the envelope the way Wemo does. `soap_common`
/// stays in `extensions`: nothing here needs the rest of the block, and lifting
/// a whole vendor section into typed fields to read one string would be a worse
/// trade than walking two keys.
fn template_for(spec: &DeviceSpec) -> String {
    spec.extensions
        .get("soap_common")
        .and_then(|block| block.get("request_format"))
        .and_then(|format| format.get("template"))
        .and_then(|template| template.as_str())
        .filter(|template| {
            // A template missing a placeholder would render a request with a
            // literal `{action}` in it. Fall back rather than send that.
            template.contains("{action}")
                && template.contains("{serviceType}")
                && template.contains("{arguments}")
        })
        .map_or_else(|| DEFAULT_TEMPLATE.to_string(), str::to_string)
}

/// A resolved argument, held to its parameter's declared type and bounds.
///
/// Escaping keeps a value from breaking the envelope; it does nothing about a
/// value that is well-formed XML and wrong. Wemo's `set_cook_time` declares
/// `time` an `integer` with `min: 0`, and `-5<x/>` went out as
/// `<time>-5&lt;x/&gt;</time>`, to a cooker that is running. Every other
/// transport already refuses that by name, BLE through the codec and the
/// network renderers through `http::typed_json`. This is the same check, as
/// `http::substitute_markup` applies it to XML bodies. A non-string is written
/// in `typed_json`'s rendering (`240`, not ` 240`), and a `string` or
/// undeclared type passes through to be escaped, as before.
fn typed_value(command: &SpecCommand, param: &str, raw: String) -> Result<String, ProtocolError> {
    use super::http::{declared_type, typed_json, DeclaredType};
    let parameter = command.parameters.get(param);
    match declared_type(parameter.and_then(|p| p.value_type.as_deref())) {
        DeclaredType::String => Ok(raw),
        _ => typed_json(parameter, param, &raw).map(|value| value.to_string()),
    }
}

/// Render the request that reads a state command's values — a SOAP call with
/// no arguments, addressed by what the spec's `http_endpoints` catalogue says
/// about the named action.
///
/// State reads are the one request an entity makes that no `commands` entry
/// covers: `GetCrockpotState` is invoked by nothing, it is only *read from*.
/// The endpoint entry carries its `service` (the schema declares the key for
/// exactly this reason — a SOAPACTION header cannot be built from prose) and
/// its conventional `path`.
pub fn render_state_request(
    spec: &DeviceSpec,
    state_command: &str,
) -> Result<SoapRequest, ProtocolError> {
    let endpoint = super::http::live_endpoint(spec, state_command).ok_or_else(|| {
        ProtocolError::CommandNotFound {
            uuid: "http_endpoints".to_string(),
            command: state_command.to_string(),
        }
    })?;
    let service = endpoint_service(endpoint).ok_or_else(|| {
        ProtocolError::UnsupportedCommandEncoding(format!(
            "endpoint '{state_command}' declares no service, so its SOAPACTION cannot be built"
        ))
    })?;

    let body = template_for(spec)
        .replace("{action}", state_command)
        .replace("{serviceType}", &service)
        .replace("{arguments}", "");

    Ok(SoapRequest {
        soap_action: format!("\"{service}#{state_command}\""),
        service,
        action: state_command.to_string(),
        path: endpoint
            .get("path")
            .and_then(|p| p.as_str())
            .map(str::to_string),
        // An empty argument line would leave a blank line inside the action
        // element; harmless, but the published examples do not carry one.
        body: body.replace("\n\n", "\n").trim().to_string(),
        headers: Vec::new(),
    })
}

/// An endpoint's service URN: the declared `service` key, or — for a spec
/// written before the key existed — the first `urn:` token its description
/// quotes, minus any `#Action` suffix.
fn endpoint_service(endpoint: &serde_yaml::Value) -> Option<String> {
    if let Some(service) = endpoint.get("service").and_then(|s| s.as_str()) {
        return Some(service.to_string());
    }
    let description = endpoint.get("description")?.as_str()?;
    let start = description.find("urn:")?;
    let tail = &description[start..];
    let end = tail
        .find(|c: char| c == '#' || c == '"' || c.is_whitespace())
        .unwrap_or(tail.len());
    let urn = tail[..end].trim_end_matches(['.', ',']);
    (!urn.is_empty()).then(|| urn.to_string())
}

/// Escape the three characters that would otherwise close or open an element.
///
/// The spec calls this out because an SSID containing an ampersand is the
/// case that bites, and because pywemo does not escape at all — so this is a
/// deliberate divergence in our favour rather than a device behaviour.
fn escape_xml(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for ch in value.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            _ => out.push(ch),
        }
    }
    out
}

/// What one entity reads out of a state call's return values.
#[derive(Debug, Clone, PartialEq)]
pub enum EntityReading {
    /// A switch or binary sensor: on, or off.
    OnOff(bool),
    /// A `select` whose raw value matched its option table.
    Option {
        raw: String,
        label: String,
    },
    /// A `select` whose raw value did NOT match. Kept distinct from
    /// [`Self::Option`] rather than collapsed to the first entry, because on a
    /// Crock-Pot that collapse reads "off" while the thing is heating.
    UnknownOption {
        raw: String,
    },
    Number(f64),
    Text(String),
}

/// Read one entity's state out of the name→value pairs a state call returned.
///
/// The rule, stated in the spec and transcribed here: `state_mapping.value`
/// names a value the call RETURNS; a `payload_formats` entry for that name
/// says how to get a field out of it; `on_when: nonzero` decides on/off; and
/// an `options` table turns a raw number into a label.
pub fn read_entity(
    spec: &DeviceSpec,
    entity: &Entity,
    returned: &BTreeMap<String, String>,
) -> Option<EntityReading> {
    let field = entity.value_field().or(entity.state_path.as_deref())?;
    // The primary path, else the one an older or newer firmware answers
    // under, with the scale that makes it the same reading. The fallback is
    // consulted only when the primary is absent: a reply carrying both is
    // read as the spec's first choice.
    let (field, raw, fallback_scale) = match state_field(returned, field) {
        Some(raw) => (field, raw, 1.0),
        None => {
            let (path, scale) = entity.value_fallback()?;
            (path, state_field(returned, path)?, scale)
        }
    };

    // A returned value may pack several fields into one string. Only the spec
    // knows: `GetBinaryState` answers `1` on one firmware and
    // `8|1492338954|…` on another, and both are the state of the same plug.
    let raw = match spec.payload_formats.get(field) {
        Some(format) => format.primary_value(&raw)?,
        None => raw.as_ref(),
    }
    .trim();

    if entity.on_when_nonzero()
        || ["on_value", "off_value"]
            .iter()
            .any(|rule| entity.state_mapping.contains_key(*rule))
    {
        return is_on_by_rule(entity, raw).map(EntityReading::OnOff);
    }
    if !entity.options().is_empty() {
        return Some(match entity.option_label(raw) {
            Some(label) => EntityReading::Option {
                raw: raw.to_string(),
                label,
            },
            None => EntityReading::UnknownOption {
                raw: raw.to_string(),
            },
        });
    }
    // A JSON boolean flattens to "true"/"false" — and for a switch that IS
    // the on/off, needing no `on_when` (Rabbit Air's `power`/`ionizer`/`lock`;
    // the rule http.rs already applies to a hub's `state.on`). Checked after
    // the options table so an entity that enumerates its raw values keeps
    // them.
    if raw == "true" || raw == "false" {
        return Some(EntityReading::OnOff(raw == "true"));
    }
    match parse_number(raw) {
        // The entity layer's own scale, when it declares one: the same rule
        // the BLE path applies, so a reading means the same thing whichever
        // transport carried it.
        Some(number) => Some(EntityReading::Number(
            number * fallback_scale * entity.value_scale().unwrap_or(1.0),
        )),
        None => Some(EntityReading::Text(raw.to_string())),
    }
}

/// Read every role an entity's `state_mapping` names — besides its one
/// `value`, which is [`read_entity`]'s — out of the name→value pairs a state
/// call returned.
///
/// The reading of an entity with no single `value`: a light's `is_on`,
/// `brightness` and `color_temperature`. [`read_entity`] answers None for
/// every such light, so its card never learned the bulb was on. The power
/// rule ([`is_on_by_rule`]) decides `is_on` alone, and the entity's `scale`
/// applies to the numeric roles as [`read_entity`] applies it to `value`. A
/// role the reply does not carry is omitted rather than invented. Keyed by
/// role in a BTreeMap, the shape a hub's child reads in
/// (`http::read_instance_entity`).
pub fn read_entity_roles(
    spec: &DeviceSpec,
    entity: &Entity,
    returned: &BTreeMap<String, String>,
) -> BTreeMap<String, EntityReading> {
    let mut readings = BTreeMap::new();
    for (role, path) in &entity.state_mapping {
        // The rule keys qualify a role rather than name one.
        if matches!(
            role.as_str(),
            "value" | "on_when" | "on_value" | "off_value"
        ) {
            continue;
        }
        let Some(field) = path.as_str() else {
            continue;
        };
        let Some(raw) = state_field(returned, field) else {
            continue;
        };
        // The same packed-value rule read_entity applies to `value`.
        let raw = match spec.payload_formats.get(field) {
            Some(format) => match format.primary_value(&raw) {
                Some(primary) => primary,
                None => continue,
            },
            None => raw.as_ref(),
        }
        .trim();
        let power = (role == "is_on")
            .then(|| is_on_by_rule(entity, raw))
            .flatten();
        let reading = match (power, parse_number(raw)) {
            (Some(on), _) => EntityReading::OnOff(on),
            // A JSON boolean flattens to "true"/"false"; see read_entity.
            _ if raw == "true" || raw == "false" => EntityReading::OnOff(raw == "true"),
            // Nor does a flag on a wire whose booleans are 0 and 1 need a
            // rule, when the spec writes none.
            _ if role == "is_on"
                && matches!(raw, "0" | "1")
                && !entity.state_mapping.contains_key("on_when")
                && !entity.state_mapping.contains_key("on_value") =>
            {
                EntityReading::OnOff(raw == "1")
            }
            (None, Some(number)) => {
                EntityReading::Number(number * entity.value_scale().unwrap_or(1.0))
            }
            (None, None) => EntityReading::Text(raw.to_string()),
        };
        readings.insert(role.clone(), reading);
    }
    readings
}

/// A `state_mapping` path's raw text in a flattened state reply.
///
/// Verbatim first: the flatteners key every nested member by its dotted path
/// (`light_state.on_off`). A path that steps into an array — an Elgato's
/// `lights[0].on` — is never a key, so it is walked by [`array_path_node`].
/// A leaf that is itself an array comes back as its JSON text, the
/// flatteners' own convention; an object or null is not a reading.
fn state_field<'a>(returned: &'a BTreeMap<String, String>, path: &str) -> Option<Cow<'a, str>> {
    if let Some(raw) = returned.get(path) {
        return Some(Cow::Borrowed(raw));
    }
    match array_path_node(|key| returned.get(key).map(String::as_str), path)? {
        serde_json::Value::String(s) => Some(Cow::Owned(s)),
        serde_json::Value::Number(n) => Some(Cow::Owned(n.to_string())),
        serde_json::Value::Bool(b) => Some(Cow::Owned(b.to_string())),
        node @ serde_json::Value::Array(_) => Some(Cow::Owned(node.to_string())),
        serde_json::Value::Object(_) | serde_json::Value::Null => None,
    }
}

/// The JSON node a path names inside an array a flattened reply kept whole.
///
/// The flatteners keep an array as its JSON text under its own path
/// (R-043), so a path that steps into one (`lights[0].on`) is never a key of
/// the reply. The longest key the path starts with — cut at a `[` or `.` —
/// is parsed, and the rest of the path (`[n]` indices, `.name` members)
/// walked inside it. `field` looks a key up in the flattened reply: the one
/// walk serves the entity reader here and the variant probes in
/// `spec::bindings`, so a path means the same thing to both. None when no
/// key prefixes the path, its text is not JSON, or the walk steps past an
/// end, through a scalar, or over a malformed index.
pub(crate) fn array_path_node<'a>(
    field: impl Fn(&str) -> Option<&'a str>,
    path: &str,
) -> Option<serde_json::Value> {
    let (text, rest) = path
        .char_indices()
        .rev()
        .filter(|&(_, c)| c == '[' || c == '.')
        .find_map(|(at, _)| field(&path[..at]).map(|text| (text, &path[at..])))?;
    let mut node: serde_json::Value = serde_json::from_str(text).ok()?;
    let mut rest = rest;
    while !rest.is_empty() {
        if let Some(tail) = rest.strip_prefix('[') {
            let close = tail.find(']')?;
            node = node.get_mut(tail[..close].parse::<usize>().ok()?)?.take();
            rest = &tail[close + 1..];
        } else {
            let tail = rest.strip_prefix('.')?;
            let end = tail.find(['.', '[']).unwrap_or(tail.len());
            node = node.get_mut(&tail[..end])?.take();
            rest = &tail[end..];
        }
    }
    Some(node)
}

/// What an `is_on` role reads as under the entity's power rule:
/// `on_when: nonzero` (any nonzero number is on) or `on_value` (exactly that
/// value is on — a number compared as a number, a string such as ratgdo's
/// `"ON"` compared as text). `None` when the entity declares neither, or
/// `raw` is not something the rule can compare; the role then reads as its
/// plain value.
///
/// The rule is the power role's alone. A light's mapping puts `on_when`
/// beside `brightness`, and applied to every numeric role it read a dimmer
/// at 77 as "on" with no level.
pub(crate) fn is_on_by_rule(entity: &Entity, raw: &str) -> Option<bool> {
    if entity.on_when_nonzero() {
        return parse_number(raw).map(|n| n != 0.0);
    }
    // The one word a set sends for off, where everything else is on.
    if let Some(off) = entity.state_mapping.get("off_value") {
        return Some(raw != off.as_str()?);
    }
    match entity.state_mapping.get("on_value")? {
        serde_yaml::Value::String(on) => Some(raw == on),
        // A JSON boolean reaches here as 1 or 0 from one transport and as
        // its own word from another.
        serde_yaml::Value::Bool(on) => match raw {
            "1" | "true" => Some(*on),
            "0" | "false" => Some(!*on),
            _ => None,
        },
        // The comparison read_entity makes for a switch's `value`.
        on => Some(parse_number(raw)? == on.as_f64()?),
    }
}

fn parse_number(raw: &str) -> Option<f64> {
    raw.parse::<f64>().ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;
    use crate::test_fixtures::values;

    #[test]
    fn a_boolean_on_value_reads_however_the_boolean_arrives() {
        let rule = |on: bool, raw: &str| {
            let yaml = format!("{{name: x, platform: light, state_mapping: {{on_value: {on}}}}}");
            is_on_by_rule(&serde_yaml::from_str(&yaml).unwrap(), raw)
        };
        for raw in ["1", "true"] {
            assert_eq!(
                (rule(true, raw), rule(false, raw)),
                (Some(true), Some(false))
            );
        }
        for raw in ["0", "false"] {
            assert_eq!(
                (rule(true, raw), rule(false, raw)),
                (Some(false), Some(true))
            );
        }
        assert_eq!(rule(true, "auto"), None);
    }

    /// A miniature two-argument device, so the tests here exercise the rules
    /// rather than one catalogue spec. The real Wemo file is driven end to end
    /// in `tests/network_control.rs`.
    const SPEC: &str = r#"
device:
  name: "Test Cooker"
  manufacturer: "Test"
  manufacturer_status: "shutdown"
  protocol: "wifi"
  category: "appliance"
commands:
  turn_off:
    description: "Off."
    transport: "soap"
    service: "urn:Test:service:basicevent:1"
    action: "SetCookerState"
    arguments:
      mode: "0"
      time: "0"
  set_mode:
    description: "Mode, keeping the time."
    transport: "soap"
    service: "urn:Test:service:basicevent:1"
    action: "SetCookerState"
    arguments:
      mode: "{mode}"
      time: "{time}"
      persist: "{persist}"
    parameters:
      mode:
        type: "integer"
        required: true
      time:
        type: "integer"
        source: "state:GetCookerState.time"
      persist:
        type: "integer"
        default: 1
  rename:
    description: "A name is the argument that needs escaping."
    transport: "soap"
    service: "urn:Test:service:basicevent:1"
    action: "ChangeFriendlyName"
    arguments:
      FriendlyName: "{name}"
    parameters:
      name:
        type: "string"
        required: true
  over_zigbee:
    description: "A transport this crate does not speak."
    transport: "zigbee"
    service: "urn:Test:service:basicevent:1"
    action: "SetCookerState"
    arguments:
      mode: "1"
payload_formats:
  BinaryState:
    description: "State, sometimes with counters after it."
    delimiter: "|"
    fields:
      - index: 0
        name: "state"
entities:
  - platform: "switch"
    name: "Cooker"
    state_endpoint: "/upnp/control/basicevent1"
    state_command: "GetCookerState"
    state_mapping:
      value: "mode"
      on_when: "nonzero"
    commands:
      turn_off: "turn_off"
  - platform: "select"
    name: "Mode"
    state_command: "GetCookerState"
    state_mapping:
      value: "mode"
      options:
        0: "off"
        50: "warm"
        51: "low"
    commands:
      select_option: "set_mode"
  - platform: "sensor"
    name: "Plug"
    state_command: "GetBinaryState"
    state_mapping:
      value: "BinaryState"
"#;

    fn spec() -> DeviceSpec {
        parse_device_spec(SPEC).expect("fixture spec parses")
    }

    /// SOAP kept its own `http_endpoints` lookup without the sunset rule the
    /// HTTP one applies, so a removed endpoint still rendered as a state read
    /// here while the same entry was invisible to HTTP.
    #[test]
    fn a_sunset_endpoint_is_not_rendered_as_a_state_read() {
        let endpoints = |status: &str| {
            format!(
                "{SPEC}http_endpoints:\n  - name: \"GetCookerState\"\n    \
                 service: \"urn:Test:service:basicevent:1\"\n    \
                 path: \"/upnp/control/basicevent1\"\n    status: \"{status}\"\n"
            )
        };
        let live = parse_device_spec(&endpoints("active")).expect("fixture parses");
        assert!(render_state_request(&live, "GetCookerState").is_ok());
        let sunset = parse_device_spec(&endpoints("sunset")).expect("fixture parses");
        let err = render_state_request(&sunset, "GetCookerState").unwrap_err();
        assert!(
            matches!(&err, ProtocolError::CommandNotFound { command, .. } if command == "GetCookerState"),
            "unexpected error: {err}"
        );
    }

    #[test]
    fn renders_a_fixed_command_without_any_input() {
        let request = render_request(&spec(), "turn_off", &values(&[])).unwrap();
        assert_eq!(
            request.soap_action,
            "\"urn:Test:service:basicevent:1#SetCookerState\""
        );
        assert!(request.body.contains("<mode>0</mode>"));
        assert!(request.body.contains("<time>0</time>"));
        // The declaration belongs on the action element, and arguments are
        // unqualified. Both are what these devices expect and neither is what
        // an XML library does by default.
        assert!(request
            .body
            .contains("<u:SetCookerState xmlns:u=\"urn:Test:service:basicevent:1\">"));
        assert!(!request.body.contains("<u:mode>"));
    }

    #[test]
    fn substitutes_supplied_and_read_back_values_and_defaults_the_filler() {
        let request = render_request(
            &spec(),
            "set_mode",
            &values(&[("mode", "51"), ("time", "240")]),
        )
        .unwrap();
        assert!(request.body.contains("<mode>51</mode>"));
        assert!(request.body.contains("<time>240</time>"));
        // `persist` is genuine protocol filler, so its constant fills in.
        assert!(request.body.contains("<persist>1</persist>"));
    }

    #[test]
    fn a_missing_read_back_value_is_an_error_not_a_substitution() {
        // `time` carries `source` and no default — the spec's way of saying
        // the read-back is part of the send. Rendering without it must fail,
        // not invent a timer.
        let err = render_request(&spec(), "set_mode", &values(&[("mode", "51")])).unwrap_err();
        assert!(
            matches!(&err, ProtocolError::ParameterMissing(name) if name == "set_mode.time"),
            "unexpected error: {err}"
        );
    }

    #[test]
    fn a_parameter_with_no_value_and_no_default_is_an_error() {
        let err = render_request(&spec(), "set_mode", &values(&[])).unwrap_err();
        assert!(
            matches!(&err, ProtocolError::ParameterMissing(name) if name == "set_mode.mode"),
            "unexpected error: {err}"
        );
    }

    #[test]
    fn argument_values_are_xml_escaped() {
        let request =
            render_request(&spec(), "rename", &values(&[("name", "Ben & Jerry's")])).unwrap();
        assert!(request
            .body
            .contains("<FriendlyName>Ben &amp; Jerry's</FriendlyName>"));
    }

    #[test]
    fn a_command_for_another_transport_is_declined_rather_than_rendered() {
        let err = render_request(&spec(), "over_zigbee", &values(&[])).unwrap_err();
        assert!(
            matches!(&err, ProtocolError::UnsupportedCommandEncoding(t) if t == "zigbee"),
            "unexpected error: {err}"
        );
    }

    #[test]
    fn an_unknown_command_names_itself_in_the_error() {
        let err = render_request(&spec(), "no_such_command", &values(&[])).unwrap_err();
        assert!(err.to_string().contains("no_such_command"));
    }

    #[test]
    fn a_spec_template_is_preferred_over_the_built_in_envelope() {
        let mut yaml = SPEC.to_string();
        yaml.push_str(
            r#"
soap_common:
  request_format:
    template: |
      <envelope><body><u:{action} xmlns:u="{serviceType}">
      {arguments}
      </u:{action}></body></envelope>
"#,
        );
        let spec = parse_device_spec(&yaml).unwrap();
        let request = render_command(
            &spec,
            "turn_off",
            spec.commands.get("turn_off").unwrap(),
            &values(&[]),
        )
        .unwrap();
        assert!(request.body.starts_with("<envelope>"));
        assert!(request.body.contains("<mode>0</mode>"));
    }

    #[test]
    fn a_template_missing_its_placeholders_falls_back() {
        let mut yaml = SPEC.to_string();
        yaml.push_str(
            r#"
soap_common:
  request_format:
    template: "<envelope>nothing to substitute</envelope>"
"#,
        );
        let spec = parse_device_spec(&yaml).unwrap();
        let request = render_request(&spec, "turn_off", &values(&[])).unwrap();
        assert!(
            request.body.contains("<mode>0</mode>"),
            "a template with no placeholders must not swallow the arguments"
        );
    }

    fn returned(pairs: &[(&str, &str)]) -> BTreeMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| ((*k).to_string(), (*v).to_string()))
            .collect()
    }

    #[test]
    fn a_switch_reads_on_from_any_nonzero_mode() {
        let spec = spec();
        let switch = &spec.entities[0];
        let state = read_entity(&spec, switch, &returned(&[("mode", "51")]));
        assert_eq!(state, Some(EntityReading::OnOff(true)));
        let state = read_entity(&spec, switch, &returned(&[("mode", "0")]));
        assert_eq!(state, Some(EntityReading::OnOff(false)));
    }

    #[test]
    fn a_select_reads_its_label_and_says_so_when_it_cannot() {
        let spec = spec();
        let select = &spec.entities[1];
        assert_eq!(
            read_entity(&spec, select, &returned(&[("mode", "51")])),
            Some(EntityReading::Option {
                raw: "51".to_string(),
                label: "low".to_string()
            })
        );
        // A mode the table does not know must not fold into the first entry:
        // that entry is `off`, and the device is not.
        assert_eq!(
            read_entity(&spec, select, &returned(&[("mode", "99")])),
            Some(EntityReading::UnknownOption {
                raw: "99".to_string()
            })
        );
    }

    #[test]
    fn a_delimited_payload_is_split_where_the_spec_says_it_is() {
        let spec = spec();
        let sensor = &spec.entities[2];
        assert_eq!(
            read_entity(&spec, sensor, &returned(&[("BinaryState", "1")])),
            Some(EntityReading::Number(1.0)),
            "the short form is the whole value"
        );
        assert_eq!(
            read_entity(
                &spec,
                sensor,
                &returned(&[("BinaryState", "8|1492338954|0|922")])
            ),
            Some(EntityReading::Number(8.0)),
            "the long form's state is field 0, not the whole string"
        );
    }

    #[test]
    fn a_value_the_call_did_not_return_reads_as_nothing() {
        let spec = spec();
        // Not an error and not a zero: a control with no reading shows as
        // unknown, where a fabricated 0 would show a plug as off.
        assert_eq!(read_entity(&spec, &spec.entities[0], &returned(&[])), None);
    }

    #[test]
    fn a_path_into_an_array_walks_the_text_the_flattener_kept() {
        // The flatteners keep an array as its JSON text under its own path,
        // so a WLED-shaped `state.seg[0].col[0]` is never a key.
        let reply = returned(&[
            ("state.on", "true"),
            ("state.seg", r#"[{"col":[[255,160,0],[0,0,0]],"fx":3}]"#),
        ]);
        assert_eq!(state_field(&reply, "state.on").as_deref(), Some("true"));
        assert_eq!(state_field(&reply, "state.seg[0].fx").as_deref(), Some("3"));
        assert_eq!(
            state_field(&reply, "state.seg[0].col[0]").as_deref(),
            Some("[255,160,0]")
        );
        assert_eq!(
            state_field(&reply, "state.seg[0].col[0][1]").as_deref(),
            Some("160")
        );
        // Past the end, through a scalar, or malformed: nothing, not a guess.
        assert_eq!(state_field(&reply, "state.seg[1].fx"), None);
        assert_eq!(state_field(&reply, "state.on.x"), None);
        assert_eq!(state_field(&reply, "state.seg[x].fx"), None);
        assert_eq!(state_field(&reply, "state.seg[0"), None);
        // An object is not a reading.
        assert_eq!(state_field(&reply, "state.seg[0]"), None);
    }
}
