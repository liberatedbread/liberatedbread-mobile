// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! What a spec declares that this app does nothing with yet.
//!
//! The catalogue arrives by subtree pull and describes devices the app has not
//! caught up with. That is information, not a failure: the app already leaves
//! each of these alone, so the device is missing a feature rather than being
//! mishandled. These used to be tests with hand-kept exception lists, and
//! nearly every spec refresh turned `main` red until someone edited one.
//!
//! So the rule for a check over the whole catalogue is: fail when the app
//! would do something WRONG with a spec, and report here when it would do
//! nothing.

use std::collections::{BTreeMap, BTreeSet};

use liberated_bread_core::api::device_api::network_entities_for_device;
use liberated_bread_core::protocol::{
    keep_alive::keep_alives, popled_udp, readonly::is_read_only, rfcomm::ClassicSpec,
};
use liberated_bread_core::spec::bindings::{
    known_role_aliases, resolve_entity_actions, resolve_network_actions, state_binding,
};
use liberated_bread_core::spec::types::DeviceSpec;

/// The reply dialects the scan can lift a stable key from:
/// `_readableIdentityDialects` in `real_network_scan_service.dart`, which
/// `tests/vendored_assets.rs` holds this to.
pub const READABLE_PROBE_DIALECTS: [&str; 7] =
    ["binary", "csv", "field", "json", "payload", "popled", "xml"];

/// The `(port, response_format)` exchanges a hand-written transport in
/// `real_network_scan_service.dart` performs. Only this report reads it, so a
/// missing entry is a wrong line in the report and nothing else.
const HAND_WRITTEN_EXCHANGES: &[(u16, &str)] = &[
    (1982, "http"), // Yeelight
    (4001, "json"), // Govee
    (5678, "json"), // iRobot
    (5678, "tlv"),  // MikroTik
    // Tuya: either port's listener reads either form.
    (6666, "json"),
    (6666, "json_aes"),
    (6667, "json_aes"),
    (9999, "json_xor"), // TP-Link Kasa
    (10001, "tlv"),     // Ubiquiti
];

pub const DISCOVERY: &str = "Discovery probes the scan does not perform";
pub const STATE: &str = "Readings the app cannot fetch";
pub const CONTROLS: &str = "Controls the generic cards do not draw";
pub const ROLES: &str = "Controls bound to a role the app does not know";
pub const OFF_DEVICE: &str = "HTTP commands that point off the device";
pub const CLASSIC: &str = "Bluetooth Classic streams the app does not drive";
pub const KEEP_ALIVE: &str = "Keep-alives the app does not send";
pub const PLACEHOLDERS: &str = "Path placeholders with more than one meaning";

/// One thing a spec declares and the app leaves alone.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct Gap {
    /// The kind of gap: one of the headings above.
    pub area: &'static str,
    pub detail: String,
}

/// Every gap in one spec. `raw` is the same document untyped, for what the
/// typed model does not carry.
pub fn coverage_gaps(spec: &DeviceSpec, raw: &serde_yaml::Value) -> Vec<Gap> {
    let mut gaps = Vec::new();
    let mut add = |area, details: Vec<String>| {
        gaps.extend(details.into_iter().map(|detail| Gap { area, detail }));
    };
    add(DISCOVERY, unperformed_probes(spec));
    add(STATE, unreadable_state(spec));
    add(CONTROLS, undrawn_controls(spec, raw));
    add(ROLES, unknown_roles(spec));
    add(OFF_DEVICE, off_device_commands(spec));
    add(CLASSIC, undriven_stream(spec, raw));
    add(KEEP_ALIVE, unsent_keep_alives(spec, raw));
    add(PLACEHOLDERS, ambiguous_placeholders(spec, raw));
    gaps
}

/// Counted against the untyped document, so an entry the parser could not
/// read is missed too.
fn unsent_keep_alives(spec: &DeviceSpec, raw: &serde_yaml::Value) -> Vec<String> {
    let declared = raw
        .get("keep_alive")
        .and_then(|k| k.as_sequence())
        .map_or(0, Vec::len);
    let found = keep_alives(&std::sync::Arc::new(spec.clone()));
    let sent = found.timers.len() + found.replies.len();
    if sent < declared {
        vec![format!("{} of {declared} cannot be sent", declared - sent)]
    } else {
        Vec::new()
    }
}

fn undriven_stream(spec: &DeviceSpec, raw: &serde_yaml::Value) -> Vec<String> {
    // A handler of its own is a driver, not a gap.
    if !spec.extensions.contains_key("bluetooth_classic") || spec.protocol_handler.is_some() {
        return Vec::new();
    }
    let yaml = serde_yaml::to_string(raw).unwrap_or_default();
    ClassicSpec::read(spec, &yaml, "")
        .err()
        .into_iter()
        .collect()
}

fn unperformed_probes(spec: &DeviceSpec) -> Vec<String> {
    // Its probe is in prose, and this crate builds the bytes.
    if popled_udp::is_wifi_panel(spec) {
        return Vec::new();
    }
    let mut out = Vec::new();
    for probe in spec.device.udp_broadcast_probes() {
        let Some(port) = probe.port else { continue };
        let format = probe.response_format.as_deref().unwrap_or("unspecified");
        if HAND_WRITTEN_EXCHANGES.contains(&(port, format)) {
            continue;
        }
        let dialects: BTreeSet<String> = probe
            .identity_mapping
            .iter()
            .flat_map(|mapping| mapping.stable_keys.iter())
            .map(|key| key.dialect().0.to_string())
            .collect();
        let has_bytes = probe.probe_hex.as_deref().is_some_and(|h| !h.is_empty());
        let why = if !has_bytes && probe.passive_ok.unwrap_or(false) {
            "the device announces itself, and nothing here listens for it".to_string()
        } else if !has_bytes {
            "the spec does not give the bytes to send".to_string()
        } else if dialects.is_empty() {
            "the reply names no stable key, so it would identify nothing".to_string()
        } else if !dialects
            .iter()
            .any(|d| READABLE_PROBE_DIALECTS.contains(&d.as_str()))
        {
            let named: Vec<&str> = dialects.iter().map(String::as_str).collect();
            format!("nothing here reads its reply fields ({})", named.join(", "))
        } else {
            continue; // The catalogue runner sends it.
        };
        out.push(format!("UDP {port} ({format}): {why}"));
    }
    out
}

fn unreadable_state(spec: &DeviceSpec) -> Vec<String> {
    spec.entities
        .iter()
        .filter_map(|entity| {
            let topic = entity.state_topic.as_deref()?;
            // A location with no `state_mapping` says itself that it cannot
            // be read, so it is not something the app is missing.
            if entity.state_mapping.is_empty() || state_binding(spec, entity).is_some() {
                return None;
            }
            let why = match topic.split_once("://") {
                Some((scheme, _)) => format!("no transport here reads {scheme}://"),
                None => format!("{topic} resolves to nothing the app can request"),
            };
            Some(format!("{}: {why}", entity.name))
        })
        .collect()
}

/// Entities a person could operate that the app's generic cards draw nothing
/// for. A device with a hand-written screen can still have them there.
fn undrawn_controls(spec: &DeviceSpec, raw: &serde_yaml::Value) -> Vec<String> {
    // Everything on a read-only device is left alone on purpose.
    if is_read_only(spec) {
        return Vec::new();
    }
    let mut streamed = classic_controls(spec, raw);
    streamed.extend(handler_controls(raw));
    spec.entities
        .iter()
        .filter_map(|entity| {
            let platform = entity.platform.as_deref()?;
            // Sensors have no roles, so nothing is missing from them.
            if known_role_aliases(platform).is_empty()
                || !resolve_entity_actions(spec, entity).is_empty()
                || !resolve_network_actions(spec, entity).is_empty()
                || streamed.contains(&entity.name)
            {
                return None;
            }
            let bound: BTreeSet<&str> = entity.commands.values().filter_map(command_name).collect();
            if bound.is_empty() {
                return Some(format!(
                    "{} ({platform}): the spec binds no command to it",
                    entity.name
                ));
            }
            // A command marked advanced is offered as a form that asks first,
            // never as a card, so it is drawn as far as it is meant to be.
            if bound.iter().all(|name| is_advanced(spec, name)) {
                return None;
            }
            let bound: Vec<&str> = bound.into_iter().collect();
            Some(format!(
                "{} ({platform}): {}",
                entity.name,
                bound.join(", ")
            ))
        })
        .collect()
}

/// The entities a Classic device's panel draws a control for.
fn classic_controls(spec: &DeviceSpec, raw: &serde_yaml::Value) -> BTreeSet<String> {
    let yaml = serde_yaml::to_string(raw).unwrap_or_default();
    ClassicSpec::read(spec, &yaml, "")
        .map(|classic| classic.entities)
        .unwrap_or_default()
        .into_iter()
        .filter(|entity| !entity.actions.is_empty())
        .map(|entity| entity.name)
        .collect()
}

/// The entities a protocol handler draws controls for from something other
/// than their bindings: a LIFX light's come from its `features`. Asked of the
/// surface the app itself shows.
fn handler_controls(raw: &serde_yaml::Value) -> BTreeSet<String> {
    let yaml = serde_yaml::to_string(raw).unwrap_or_default();
    network_entities_for_device(yaml, Vec::new())
        .map(|surface| surface.entities)
        .unwrap_or_default()
        .into_iter()
        .filter(|entity| !entity.actions.is_empty())
        .map(|entity| entity.name)
        .collect()
}

/// The command a role is bound to, in either of the forms a spec writes it.
fn command_name(binding: &serde_yaml::Value) -> Option<&str> {
    binding
        .as_str()
        .or_else(|| binding.get("command").and_then(|c| c.as_str()))
}

fn is_advanced(spec: &DeviceSpec, name: &str) -> bool {
    let gatt = spec.services.iter().flat_map(|s| &s.characteristics);
    spec.commands.get(name).is_some_and(|c| c.advanced)
        || gatt
            .filter_map(|c| c.commands.as_ref()?.get(name))
            .any(|c| c.advanced)
}

fn unknown_roles(spec: &DeviceSpec) -> Vec<String> {
    let mut out = Vec::new();
    for entity in &spec.entities {
        // No platform means a sensor, which has no roles by design.
        let Some(platform) = entity.platform.as_deref() else {
            continue;
        };
        let known = known_role_aliases(platform);
        for role in entity.commands.keys() {
            // A reading platform has no controls and may still name its poll.
            let expected = known.contains(&role.as_str()) || (known.is_empty() && role == "poll");
            if !expected {
                out.push(format!("{} ({platform}): {role}", entity.name));
            }
        }
    }
    out
}

/// Whether a declared path is an address of its own rather than a path on the
/// device. The renderer refuses these (`http::on_the_device`).
pub fn points_off_device(path: &str) -> bool {
    let bytes = path.as_bytes();
    let authority = bytes.len() >= 2 && matches!(bytes[..2], [b'/' | b'\\', b'/' | b'\\']);
    let scheme = path
        .split_once("://")
        .is_some_and(|(scheme, _)| !scheme.contains(['/', '?', '#', '{']));
    authority || scheme
}

fn off_device_commands(spec: &DeviceSpec) -> Vec<String> {
    spec.commands
        .iter()
        .filter(|(_, command)| command.transport.as_deref() == Some("http"))
        .flat_map(|(name, command)| {
            [&command.path, &command.path_fallback]
                .into_iter()
                .flatten()
                .filter(|path| points_off_device(path))
                .map(move |path| format!("{name}: {path}"))
        })
        .collect()
}

/// Placeholders a path uses whose declared defaults or sources disagree.
/// `http::spec_wide_default` and `spec_wide_credential` refuse to choose, so a
/// bare path naming one cannot be requested.
pub fn ambiguous_placeholder_names(spec: &DeviceSpec, raw: &serde_yaml::Value) -> BTreeSet<String> {
    let mut in_paths = BTreeSet::new();
    placeholders_in_paths(raw, &mut in_paths);
    let mut defaults: BTreeMap<&str, BTreeSet<String>> = BTreeMap::new();
    let mut sources: BTreeMap<&str, BTreeSet<&str>> = BTreeMap::new();
    for (name, parameter) in spec.commands.values().flat_map(|c| c.parameters.iter()) {
        if !in_paths.contains(name.as_str()) {
            continue;
        }
        if let Some(default) = parameter.default.as_ref() {
            let seen = defaults.entry(name).or_default();
            seen.insert(format!("{default:?}"));
        }
        if let Some(source) = parameter.source.as_deref() {
            sources.entry(name).or_default().insert(source);
        }
    }
    let disagreeing = defaults.iter().filter(|(_, seen)| seen.len() > 1);
    disagreeing
        .map(|(name, _)| name.to_string())
        .chain(
            sources
                .iter()
                .filter(|(_, seen)| seen.len() > 1)
                .map(|(name, _)| name.to_string()),
        )
        .collect()
}

fn ambiguous_placeholders(spec: &DeviceSpec, raw: &serde_yaml::Value) -> Vec<String> {
    ambiguous_placeholder_names(spec, raw)
        .into_iter()
        .map(|name| format!("{{{name}}}"))
        .collect()
}

/// The `{placeholder}` names in every string that is a path.
pub fn placeholders_in_paths(value: &serde_yaml::Value, out: &mut BTreeSet<String>) {
    match value {
        serde_yaml::Value::String(text) if text.starts_with('/') => {
            let mut rest = text.as_str();
            while let Some(start) = rest.find('{') {
                let Some(len) = rest[start..].find('}') else {
                    break;
                };
                out.insert(rest[start + 1..start + len].to_string());
                rest = &rest[start + len + 1..];
            }
        }
        serde_yaml::Value::Sequence(items) => {
            items.iter().for_each(|v| placeholders_in_paths(v, out));
        }
        serde_yaml::Value::Mapping(map) => {
            map.values().for_each(|v| placeholders_in_paths(v, out));
        }
        _ => {}
    }
}
