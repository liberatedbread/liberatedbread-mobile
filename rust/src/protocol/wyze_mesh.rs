// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Wyze's encrypted local light API (`POST /device_request` on port 88), as
//! the spec's `protocol_details.local_mesh_api` states it.
//!
//! Everything about the exchange is plain HTTP except the body, so this adds
//! no transport: [`bind_handler`] gives the spec ordinary `http` commands
//! whose `arguments` are the property list, and [`super::http`] asks
//! [`encode_body`] for the body in place of its own JSON.
//!
//! ```text
//! inner = {"mac":…,"index":"1","ts":"<unix ms>","plist":[{"pid":…,"pvalue":…},…]}
//! body  = {"request":"set_status","isSendQueue":0,"characteristics":"<base64>"}
//! ```
//!
//! where the base64 is AES-128-CBC over `inner` with the light's `enr` as both
//! key and IV. The cipher is the standard one. The padding is not: every pad
//! byte is 0x05 whatever the length, and there is always at least one.
//!
//! The spec only allows two models, on firmware somebody has checked. Nothing
//! on the network says either, so the person setting the light up is asked for
//! both beside the key, and a request is refused here without them.
//!
//! None of this has been run against a light.

use std::collections::BTreeMap;

use base64::Engine;
use cbc::cipher::block_padding::NoPadding;
use cbc::cipher::{BlockModeEncrypt, KeyIvInit};

use crate::error::ProtocolError;
use crate::spec::types::{DeviceSpec, SpecCommand};

/// The handler name a spec stating this protocol is given.
pub const HANDLER_NAME: &str = "wyze_mesh_lan";

const PAD_BYTE: u8 = 0x05;
const BLOCK: usize = 16;

/// What the model and firmware questions are called where they are stored.
const MODEL: &str = "wyze_model";
const FIRMWARE_CHECKED: &str = "wyze_firmware_checked";

/// The credentials every command names, in the order they are asked for.
const CREDENTIALS: &str = r#"
  wyze_mac:
    type: "string"
    source: "credential:wyze_mac"
    description: "The light's MAC address, from Device info in the Wyze app."
  wyze_enr:
    type: "string"
    source: "credential:wyze_enr"
    description: "The light's 16-character enr key. Only your Wyze account's device list has it; tools that read that list, such as wyzeapy, show it."
  wyze_model:
    type: "string"
    source: "credential:wyze_model"
    description: "The exact model, from Device info in the Wyze app. Only WLPA19C (Bulb Color) and HL_LSL (Light Strip) take these commands."
  wyze_firmware_checked:
    type: "string"
    source: "credential:wyze_firmware_checked"
    description: "Type yes once you have checked that local control is known to work on this light's firmware version. Nobody has published which versions those are, and nothing is sent without it."
"#;

/// The properties each control writes, in the order the spec lists them.
const COMMANDS: &[(&str, &str, &str)] = &[
    ("turn_on", r#"{P3: "1"}"#, ""),
    ("turn_off", r#"{P3: "0"}"#, ""),
    (
        "set_brightness",
        r#"{P1501: "{brightness}"}"#,
        r#"  brightness: {type: "integer", min: 0, max: 100, unit: "%"}"#,
    ),
    (
        "set_color_temperature",
        r#"{P1502: "{kelvin}", P1508: "2"}"#,
        r#"  kelvin: {type: "integer", min: 1800, max: 6500, unit: "K"}"#,
    ),
    (
        "set_color",
        r#"{P1507: "{red}{green}{blue}", P1508: "1"}"#,
        r#"  red: {type: "integer", min: 0, max: 255}
  green: {type: "integer", min: 0, max: 255}
  blue: {type: "integer", min: 0, max: 255}"#,
    ),
];

fn local_api(spec: &DeviceSpec) -> Option<&serde_yaml::Value> {
    spec.extensions
        .get("protocol_details")?
        .get("local_mesh_api")
}

/// Adopt a spec that describes this API and binds nothing to it. A spec that
/// names a handler or its own commands has said more than this can infer.
pub fn bind_handler(spec: &mut DeviceSpec) {
    if spec.protocol_handler.is_some() || !spec.commands.is_empty() || !spec.entities.is_empty() {
        return;
    }
    let Some(api) = local_api(spec) else { return };
    let text = |path: &[&str]| {
        path.iter()
            .try_fold(api, |at, key| at.get(key))
            .and_then(|v| v.as_str())
    };
    let known = text(&["encryption", "algorithm"]) == Some("AES-128-CBC")
        && text(&["encryption", "padding", "name"]) == Some("constant-0x05")
        && text(&["method"]) == Some("POST")
        && !allowed_models(spec).is_empty();
    let Some(path) = text(&["path"]).filter(|_| known).map(str::to_string) else {
        return;
    };
    let mut commands = Vec::new();
    for (name, properties, parameters) in COMMANDS {
        let yaml = format!(
            "transport: \"http\"\nmethod: \"POST\"\npath: {path:?}\n\
             arguments: {properties}\nparameters:{CREDENTIALS}{parameters}\n"
        );
        let Ok(command) = serde_yaml::from_str::<SpecCommand>(&yaml) else {
            return;
        };
        commands.push((name.to_string(), command));
    }
    let bound: String = commands
        .iter()
        .map(|(name, _)| format!("  {name}: \"{name}\"\n"))
        .collect();
    let Ok(light) = serde_yaml::from_str(&format!(
        "platform: \"light\"\nname: \"Light\"\n\
         features: [\"brightness\", \"color\", \"color_temperature\"]\ncommands:\n{bound}"
    )) else {
        return;
    };
    spec.commands.extend(commands);
    spec.entities.push(light);
    spec.protocol_handler = Some(HANDLER_NAME.to_string());
    // The spec says "identify only" because no consumer had this encoder.
    spec.device.integration = Some("supported".to_string());
}

/// The models the spec's gate lets a write reach.
fn allowed_models(spec: &DeviceSpec) -> Vec<&str> {
    local_api(spec)
        .and_then(|api| api.get("gate")?.get("allowed_tuples")?.as_sequence())
        .into_iter()
        .flatten()
        .filter_map(|tuple| tuple.get("product_model")?.as_str())
        .collect()
}

/// The body of one property write. `now_ms` is the Unix time in milliseconds.
pub fn encode_body(
    spec: &DeviceSpec,
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
    now_ms: u128,
) -> Result<String, ProtocolError> {
    let stored = |name: &str| {
        super::resolve_parameter(command, command_name, name, values)
            .map(|value| value.trim().to_string())
    };
    // Never the value: one of these is the light's key.
    let refuse = |name: &str, reason: String| ProtocolError::ParameterValueInvalid {
        name: name.to_string(),
        value: "…".to_string(),
        reason,
    };

    let models = allowed_models(spec);
    let model = stored(MODEL)?;
    if !models.iter().any(|m| m.eq_ignore_ascii_case(&model)) {
        return Err(refuse(
            MODEL,
            format!(
                "only {} take these commands, and other Wyze lights must not be sent them",
                models.join(" and ")
            ),
        ));
    }
    if !stored(FIRMWARE_CHECKED)?.eq_ignore_ascii_case("yes") {
        return Err(refuse(
            FIRMWARE_CHECKED,
            "nothing is sent until you confirm the firmware with \"yes\"".to_string(),
        ));
    }
    let mac: String = stored("wyze_mac")?
        .chars()
        .filter(|c| !matches!(c, ':' | '-' | ' '))
        .collect::<String>()
        .to_ascii_uppercase();
    if mac.len() != 12 || !mac.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(refuse("wyze_mac", "a MAC address has 12 hex digits".into()));
    }
    let enr = stored("wyze_enr")?;
    let key: [u8; BLOCK] = enr
        .as_bytes()
        .try_into()
        .ok()
        .filter(|_| enr.is_ascii())
        .ok_or_else(|| refuse("wyze_enr", "the enr key is exactly 16 characters".into()))?;

    let mut plist = Vec::with_capacity(command.arguments.len());
    for (pid, template) in &command.arguments {
        let value = property_value(template.as_str().unwrap_or_default(), command, |name| {
            super::resolve_parameter(command, command_name, name, values)
        })?;
        plist.push(format!(r#"{{"pid":"{pid}","pvalue":"{value}"}}"#));
    }
    let inner = format!(
        r#"{{"mac":"{mac}","index":"1","ts":"{now_ms}","plist":[{}]}}"#,
        plist.join(",")
    );
    Ok(format!(
        r#"{{"request":"set_status","isSendQueue":0,"characteristics":"{}"}}"#,
        encrypt(&inner, &key).replace('/', r"\/")
    ))
}

/// Fill one property: a literal, one whole number, or a colour's three
/// channels, which the light wants as `RRGGBB`.
fn property_value(
    template: &str,
    command: &SpecCommand,
    resolve: impl Fn(&str) -> Result<String, ProtocolError>,
) -> Result<String, ProtocolError> {
    let names: Vec<&str> = template
        .split('{')
        .filter_map(|part| part.strip_suffix('}'))
        .collect();
    let mut out = String::new();
    for name in &names {
        let raw = resolve(name)?;
        let invalid = |reason: &str| ProtocolError::ParameterValueInvalid {
            name: name.to_string(),
            value: raw.clone(),
            reason: reason.to_string(),
        };
        let number = raw
            .trim()
            .parse::<f64>()
            .ok()
            .filter(|n| n.is_finite())
            .ok_or_else(|| invalid("not a number"))?
            .round();
        let range = command.parameters.get(*name);
        let (min, max) = (
            range.and_then(|p| p.min).unwrap_or(0.0),
            range.and_then(|p| p.max).unwrap_or(255.0),
        );
        if !(min..=max).contains(&number) {
            return Err(ProtocolError::ParameterOutOfRange {
                name: name.to_string(),
                value: number,
                min,
                max,
            });
        }
        if names.len() == 1 {
            out.push_str(&format!("{number:.0}"));
        } else {
            out.push_str(&format!("{:02X}", number as u8));
        }
    }
    Ok(if names.is_empty() {
        template.to_string()
    } else {
        out
    })
}

fn encrypt(inner: &str, key: &[u8; BLOCK]) -> String {
    let ciphertext = cbc::Encryptor::<aes::Aes128>::new(key.into(), key.into())
        .encrypt_padded_vec::<NoPadding>(&pad(inner.as_bytes()));
    base64::engine::general_purpose::STANDARD.encode(ciphertext)
}

/// Fill the last block with 0x05, adding a whole one when it is already full.
fn pad(plaintext: &[u8]) -> Vec<u8> {
    let mut padded = plaintext.to_vec();
    padded.resize((plaintext.len() / BLOCK + 1) * BLOCK, PAD_BYTE);
    padded
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    const SPEC: &str = r#"
schema_version: "1.0"
device:
  name: "Light"
  manufacturer: "Example"
  manufacturer_status: "active"
  protocol: "wifi"
  transport: "http"
  integration: "identify_only"
protocol_details:
  local_mesh_api:
    method: "POST"
    path: "/device_request"
    gate:
      allowed_tuples:
        - {product_model: "WLPA19C", product_type: "MeshLight"}
    encryption:
      algorithm: "AES-128-CBC"
      padding: {name: "constant-0x05"}
"#;

    fn values(extra: &[(&str, &str)]) -> BTreeMap<String, String> {
        [
            ("wyze_mac", "00:00:5e:00:00:01"),
            ("wyze_enr", "0123456789abcdef"),
            ("wyze_model", "WLPA19C"),
            ("wyze_firmware_checked", "Yes"),
        ]
        .iter()
        .chain(extra)
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect()
    }

    fn encode(name: &str, extra: &[(&str, &str)]) -> Result<String, ProtocolError> {
        let spec = parse_device_spec(SPEC).unwrap();
        encode_body(
            &spec,
            &spec.commands[name],
            name,
            &values(extra),
            1_700_000_000_123,
        )
    }

    #[test]
    fn power_on_is_the_published_vector() {
        assert_eq!(
            encode("turn_on", &[]).unwrap(),
            r#"{"request":"set_status","isSendQueue":0,"characteristics":"2vHkj5+E+yO5p3zvMwUZ0K+Aivqd68Hp2gUUwzPOBZ1+bLi7j2KUqAnSpR8y5LpM38S9\/i7rZr3DcXKZdD4DPobwiLIfe+6v8Sq42P0Sj4zhNRz4pZ3f81ye7j4xw9sC"}"#
        );
    }

    #[test]
    fn padding_is_always_added_and_always_five() {
        assert_eq!(pad(b""), [5; 16]);
        assert_eq!(pad(b"A")[1..], [5; 15]);
        assert_eq!(pad(&[0; 16])[16..], [5; 16]);
    }

    #[test]
    fn a_property_is_written_the_way_the_light_reads_it() {
        let spec = parse_device_spec(SPEC).unwrap();
        let fill = |name: &str, pid: &str, given: &[(&str, &str)]| {
            let command = &spec.commands[name];
            property_value(command.arguments[pid].as_str().unwrap(), command, |p| {
                Ok(given.iter().find(|(n, _)| *n == p).unwrap().1.to_string())
            })
        };
        let rgb = [("red", "0"), ("green", "255"), ("blue", "128")];
        assert_eq!(fill("set_color", "P1507", &rgb).unwrap(), "00FF80");
        assert_eq!(fill("set_color", "P1508", &[]).unwrap(), "1");
        let white = [("kelvin", "4000.0")];
        assert_eq!(
            fill("set_color_temperature", "P1502", &white).unwrap(),
            "4000"
        );
        assert!(fill("set_color_temperature", "P1502", &[("kelvin", "9000")]).is_err());
        assert!(fill("set_brightness", "P1501", &[("brightness", "\"}")]).is_err());
    }

    #[test]
    fn nothing_is_sent_past_the_gate() {
        for (name, value) in [
            ("wyze_model", "WLPA19"),
            ("wyze_firmware_checked", "no"),
            ("wyze_mac", "5e0001"),
            ("wyze_enr", "short"),
        ] {
            let error = encode("turn_on", &[(name, value)]).unwrap_err().to_string();
            assert!(error.contains(name), "{error}");
            assert!(!error.contains("short"), "{error}");
        }
    }

    #[test]
    fn only_a_spec_stating_this_api_is_adopted() {
        let spec = parse_device_spec(SPEC).unwrap();
        assert_eq!(spec.protocol_handler.as_deref(), Some(HANDLER_NAME));
        for other in [
            SPEC.replace("constant-0x05", "pkcs7"),
            SPEC.replace("AES-128-CBC", "AES-256-CBC"),
            SPEC.replace("allowed_tuples", "other"),
        ] {
            let spec = parse_device_spec(&other).unwrap();
            assert!(spec.protocol_handler.is_none());
            assert!(spec.commands.is_empty());
        }
    }
}
