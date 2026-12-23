// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! End-to-end control test for the vendored TP-Link Kasa spec.
//!
//! Loads `tplink-kasa-smart-plug.yaml` through the same FFI the app calls,
//! resolves the outlet's switch entity to its on/off actions, renders each to
//! the JSON the device expects, and drives that JSON through the cipher and
//! the TCP framing — diffing against the bytes the spec publishes. The sibling
//! of `roku_control.rs` (HTTP) and `network_control.rs` (SOAP) for the third
//! transport, holding the vendored spec honest against real byte output rather
//! than against a hand-written fixture.

use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;

use liberated_bread_core::api::device_api::{
    kasa_decode_datagram, kasa_decode_frame, kasa_encode_frame, kasa_encrypt_datagram,
    network_entities_for_device, network_entities_for_state_keys, network_entities_for_variants,
    render_network_kasa_command, render_network_kasa_state_request, NetworkEntitySurfaceDto,
};

fn spec_yaml() -> String {
    let path =
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/specs/tplink-kasa-smart-plug.yaml");
    fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()))
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

#[test]
fn the_outlet_resolves_an_on_off_switch_over_tcp_json() {
    let entities = network_entities_for_device(spec_yaml(), vec![])
        .expect("spec resolves")
        .entities;
    let outlet = entities
        .iter()
        .find(|e| e.name == "Outlet")
        .expect("the plug declares an Outlet switch");

    assert_eq!(outlet.platform.as_deref(), Some("switch"));
    assert_eq!(outlet.device_class.as_deref(), Some("outlet"));
    assert_eq!(outlet.state_command, "get_sysinfo");
    assert_eq!(outlet.value_field.as_deref(), Some("relay_state"));

    let roles: Vec<&str> = outlet.actions.iter().map(|a| a.role.as_str()).collect();
    assert_eq!(roles, vec!["turn_on", "turn_off"]);
    // Every action rides the Kasa transport — the screen dispatches on this.
    for action in &outlet.actions {
        assert_eq!(action.transport, "tcp-json");
        assert!(action.user_params.is_empty(), "on/off take no caller input");
    }
}

#[test]
fn on_off_render_the_documented_json() {
    let yaml = spec_yaml();
    let entities = network_entities_for_device(yaml.clone(), vec![])
        .unwrap()
        .entities;
    let outlet = entities.iter().find(|e| e.name == "Outlet").unwrap();

    let command_for = |role: &str| {
        outlet
            .actions
            .iter()
            .find(|a| a.role == role)
            .unwrap_or_else(|| panic!("no {role} action"))
            .command_name
            .clone()
    };

    let on = render_network_kasa_command(yaml.clone(), command_for("turn_on"), HashMap::new())
        .expect("turn_on renders");
    assert_eq!(on.json, r#"{"system":{"set_relay_state":{"state":1}}}"#);

    let off = render_network_kasa_command(yaml, command_for("turn_off"), HashMap::new())
        .expect("turn_off renders");
    assert_eq!(off.json, r#"{"system":{"set_relay_state":{"state":0}}}"#);
}

#[test]
fn the_state_poll_renders_get_sysinfo() {
    let yaml = spec_yaml();
    let entities = network_entities_for_device(yaml.clone(), vec![])
        .unwrap()
        .entities;
    let outlet = entities.iter().find(|e| e.name == "Outlet").unwrap();

    let poll = render_network_kasa_state_request(yaml, outlet.state_command.clone())
        .expect("the state poll renders");
    assert_eq!(poll.json, r#"{"system":{"get_sysinfo":null}}"#);
}

#[test]
fn a_rendered_command_frames_onto_the_tcp_wire_and_back() {
    let yaml = spec_yaml();
    let entities = network_entities_for_device(yaml.clone(), vec![])
        .unwrap()
        .entities;
    let outlet = entities.iter().find(|e| e.name == "Outlet").unwrap();
    let on = &outlet
        .actions
        .iter()
        .find(|a| a.role == "turn_on")
        .unwrap()
        .command_name;

    let request = render_network_kasa_command(yaml, on.clone(), HashMap::new()).unwrap();
    let frame = kasa_encode_frame(request.json.clone());

    // 4-byte big-endian length prefix, then the encrypted payload.
    let declared = u32::from_be_bytes(frame[..4].try_into().unwrap()) as usize;
    assert_eq!(declared, frame.len() - 4);
    // Round-trips through the codec's own decode.
    assert_eq!(kasa_decode_frame(frame).unwrap(), request.json);
}

#[test]
fn the_discovery_datagram_is_the_canonical_encrypted_get_sysinfo() {
    let yaml = spec_yaml();
    let poll = render_network_kasa_state_request(yaml, "get_sysinfo".to_string()).unwrap();
    let datagram = kasa_encrypt_datagram(poll.json.clone());

    // The published softScheck / python-kasa discovery datagram — no length
    // prefix, since UDP frames the whole payload itself.
    assert_eq!(
        hex(&datagram),
        "d0f281f88bff9af7d5ef94b6d1b4c09fec95e68fe187e8caf09eeb87eb96eb"
    );
    assert_eq!(kasa_decode_datagram(datagram).unwrap(), poll.json);
}

#[test]
fn the_emeter_sensors_resolve_as_tcp_json_readings() {
    let entities = network_entities_for_device(spec_yaml(), vec![])
        .expect("spec resolves")
        .entities;

    for (name, field, unit) in [
        ("Voltage", "emeter.get_realtime.voltage", "V"),
        ("Current", "emeter.get_realtime.current", "A"),
        ("Power", "emeter.get_realtime.power", "W"),
        ("Total Consumption", "emeter.get_realtime.total", "kWh"),
    ] {
        let sensor = entities
            .iter()
            .find(|e| e.name == name)
            .unwrap_or_else(|| panic!("the spec declares a {name} sensor"));
        assert_eq!(sensor.platform.as_deref(), Some("sensor"), "{name}");
        assert_eq!(sensor.state_command, "get_emeter", "{name}");
        // The dotted path from the reply ROOT — the key the app's flattener
        // (kasaStateFields) produces for the nested emeter reply.
        assert_eq!(sensor.value_field.as_deref(), Some(field), "{name}");
        assert_eq!(sensor.unit.as_deref(), Some(unit), "{name}");
        assert!(sensor.actions.is_empty(), "{name}: a pure reading");
        // No action to answer for the transport, so it comes from the state
        // command's own declaration.
        assert_eq!(sensor.transport.as_deref(), Some("tcp-json"), "{name}");
    }
}

#[test]
fn the_emeter_poll_renders_get_realtime() {
    let poll = render_network_kasa_state_request(spec_yaml(), "get_emeter".to_string())
        .expect("the emeter poll renders");
    assert_eq!(poll.json, r#"{"emeter":{"get_realtime":null}}"#);

    // And it frames onto the wire and back like any other Kasa command.
    let frame = kasa_encode_frame(poll.json.clone());
    assert_eq!(kasa_decode_frame(frame).unwrap(), poll.json);
}

#[test]
fn an_emeter_reply_decodes_to_the_sensor_readings() {
    use liberated_bread_core::api::device_api::read_network_entity;

    let yaml = spec_yaml();
    // A realistic current-firmware reply, framed and encrypted exactly as the
    // device sends it, then decoded back through the codec.
    let reply_json = r#"{"emeter":{"get_realtime":{"voltage":120.4,"current":0.5,"power":60.2,"total":12.34,"err_code":0}}}"#;
    let frame = kasa_encode_frame(reply_json.to_string());
    assert_eq!(kasa_decode_frame(frame).unwrap(), reply_json);

    // The Dart-side flatten (kasaStateFields), transcribed: dotted paths from
    // the reply root.
    let returned: HashMap<String, String> = [
        ("emeter.get_realtime.voltage", "120.4"),
        ("emeter.get_realtime.current", "0.5"),
        ("emeter.get_realtime.power", "60.2"),
        ("emeter.get_realtime.total", "12.34"),
        ("emeter.get_realtime.err_code", "0"),
    ]
    .iter()
    .map(|(k, v)| (k.to_string(), v.to_string()))
    .collect();

    for (entity, number, raw) in [
        ("Voltage", 120.4, "120.4"),
        ("Current", 0.5, "0.5"),
        ("Power", 60.2, "60.2"),
        ("Total Consumption", 12.34, "12.34"),
    ] {
        let reading = read_network_entity(yaml.clone(), entity.to_string(), returned.clone())
            .expect("decode succeeds")
            .unwrap_or_else(|| panic!("the reply carries {entity}'s value"));
        assert_eq!(reading.number, Some(number), "{entity}");
        assert_eq!(reading.raw, raw, "{entity}");
    }
}

#[test]
fn a_milli_unit_reply_reads_through_the_specs_declared_fallback() {
    use liberated_bread_core::api::device_api::read_network_entity;

    // HS110 hardware v1 reports voltage_mv/current_ma/power_mw/total_wh in
    // milli-units. Reading those as the SI value was never this client's to
    // guess, and for a long time such a reply read as unknown. The spec now
    // says it in data — `state_mapping.value_fallback: {path, scale}` — so
    // the reading is the fallback path times the spec's own scale, and
    // nothing here knows what a millivolt is.
    let returned: HashMap<String, String> = [
        ("emeter.get_realtime.voltage_mv", "120352"),
        ("emeter.get_realtime.current_ma", "501"),
        ("emeter.get_realtime.power_mw", "60220"),
        ("emeter.get_realtime.total_wh", "12340"),
    ]
    .iter()
    .map(|(k, v)| (k.to_string(), v.to_string()))
    .collect();

    for (entity, number) in [
        ("Voltage", 120.352),
        ("Current", 0.501),
        ("Power", 60.22),
        ("Total Consumption", 12.34),
    ] {
        let reading = read_network_entity(spec_yaml(), entity.to_string(), returned.clone())
            .expect("decode succeeds")
            .unwrap_or_else(|| panic!("{entity}: the spec declares where v1 reports it"));
        let got = reading.number.expect("a number");
        assert!((got - number).abs() < 1e-9, "{entity}: {got} != {number}");
    }

    // A field the spec does NOT name stays unread: the fallback is the
    // spec's declaration, not a rule about names ending in `_mv`.
    let unnamed: HashMap<String, String> = [(
        "emeter.get_realtime.voltage_uv".to_string(),
        "120352000".to_string(),
    )]
    .into_iter()
    .collect();
    assert!(
        read_network_entity(spec_yaml(), "Voltage".to_string(), unnamed)
            .expect("decode succeeds")
            .is_none()
    );
}

#[test]
fn a_sysinfo_reply_decodes_to_the_switch_state() {
    // The app flattens get_sysinfo's JSON in Dart and hands the pairs to
    // read_network_entity; this pins the Rust half of that — that a reply,
    // once decrypted and flattened, carries the field the switch reads.
    use liberated_bread_core::api::device_api::read_network_entity;

    let yaml = spec_yaml();
    // A realistic reply, framed and encrypted exactly as the device sends it,
    // then decoded back through the codec — proving the full receive path.
    let reply_json =
        r#"{"system":{"get_sysinfo":{"relay_state":1,"alias":"Desk Lamp","model":"HS100(US)"}}}"#;
    let frame = kasa_encode_frame(reply_json.to_string());
    let decoded = kasa_decode_frame(frame).unwrap();
    assert_eq!(decoded, reply_json);

    // The Dart-side flatten, transcribed: pull the sysinfo scalars out.
    let mut returned = HashMap::new();
    returned.insert("relay_state".to_string(), "1".to_string());

    let reading = read_network_entity(yaml, "Outlet".to_string(), returned)
        .expect("decode succeeds")
        .expect("the reply carries the switch's value");
    assert_eq!(reading.is_on, Some(true));
}

/// The family variants are shape-identified from the one poll the screen
/// already makes: before it answers, every probe-scoped entity draws (the
/// spec's own pre-poll contract); after it, the surface settles on what the
/// device actually is.
#[test]
fn the_state_probe_settles_the_surface_on_the_reply_shape() {
    use std::collections::HashMap;

    let names = |surface: &liberated_bread_core::api::device_api::NetworkEntitySurfaceDto| {
        surface
            .entities
            .iter()
            .map(|e| e.name.clone())
            .collect::<Vec<_>>()
    };
    let reply = |pairs: &[(&str, &str)]| {
        HashMap::from([(
            "get_sysinfo".to_string(),
            pairs
                .iter()
                .map(|(k, v)| ((*k).to_string(), (*v).to_string()))
                .collect::<HashMap<_, _>>(),
        )])
    };

    // Pre-poll: undecided, so everything probe-scoped is offered.
    let optimistic = network_entities_for_device(spec_yaml(), vec![]).unwrap();
    for expected in ["Outlet", "Outlets", "Bulb", "Light Strip", "Voltage"] {
        assert!(
            names(&optimistic).contains(&expected.to_string()),
            "{expected} draws before the first poll"
        );
    }

    // A plain relay plug: the switch, nothing bulb-shaped, no meter tiles.
    let plug = network_entities_for_state_keys(
        spec_yaml(),
        vec![],
        reply(&[("relay_state", "1"), ("alias", "Desk"), ("feature", "TIM")]),
    )
    .unwrap();
    assert_eq!(names(&plug), vec!["Outlet"]);
    assert!(
        plug.hidden_names.is_empty(),
        "entities scoped to families this device is not are absent, not hidden"
    );

    // A metering plug: the capability list carries ENE, so the meter draws.
    let metering = network_entities_for_state_keys(
        spec_yaml(),
        vec![],
        reply(&[("relay_state", "0"), ("feature", "TIM:ENE")]),
    )
    .unwrap();
    assert!(names(&metering).contains(&"Outlet".to_string()));
    assert!(names(&metering).contains(&"Voltage".to_string()));

    // A bulb: light_state without length — its light, and no dead switch.
    let bulb = network_entities_for_state_keys(
        spec_yaml(),
        vec![],
        reply(&[
            ("light_state.on_off", "1"),
            ("light_state.brightness", "60"),
        ]),
    )
    .unwrap();
    assert_eq!(names(&bulb), vec!["Bulb"]);

    // A light strip: length marks it, and the bulb's probe (length absent)
    // must not also claim it.
    let strip = network_entities_for_state_keys(
        spec_yaml(),
        vec![],
        reply(&[("light_state.on_off", "0"), ("length", "16")]),
    )
    .unwrap();
    assert_eq!(names(&strip), vec!["Light Strip"]);

    // A power strip: children present, so the instanced Outlets and not the
    // plain switch.
    let power_strip = network_entities_for_state_keys(
        spec_yaml(),
        vec![],
        reply(&[("children", "[…]"), ("alias", "Rack")]),
    )
    .unwrap();
    assert_eq!(names(&power_strip), vec!["Outlets"]);
}

#[test]
fn what_a_reply_settled_can_be_kept_and_handed_back() {
    // A group acts on a device nobody has open, so the model its last reply
    // proved has to outlive the screen that read it. Without this a plug in
    // a group offered brightness and was sent the bulb's commands.
    let names = |surface: &NetworkEntitySurfaceDto| {
        surface
            .entities
            .iter()
            .map(|e| e.name.clone())
            .collect::<Vec<_>>()
    };
    let reply = HashMap::from([(
        "get_sysinfo".to_string(),
        HashMap::from([
            ("relay_state".to_string(), "1".to_string()),
            ("feature".to_string(), "TIM:ENE".to_string()),
        ]),
    )]);
    let settled = network_entities_for_state_keys(spec_yaml(), vec![], reply).unwrap();
    assert_eq!(settled.probe_variants, ["Smart Plug", "Metering Plug"]);

    let kept = settled.probe_variants.clone();
    let again = network_entities_for_variants(spec_yaml(), vec![], kept).unwrap();
    assert_eq!(names(&again), names(&settled));
    assert_eq!(
        again.state_probes.len(),
        settled.state_probes.len(),
        "still asked: what was kept can go out of date"
    );

    // A model this copy of the spec no longer has says nothing, so nothing is
    // settled; and a surface no reply has settled has no model to keep.
    let optimistic = network_entities_for_device(spec_yaml(), vec![]).unwrap();
    assert!(optimistic.probe_variants.is_empty());
    let renamed = vec!["Plug, as it was called".to_string()];
    let unknown = network_entities_for_variants(spec_yaml(), vec![], renamed).unwrap();
    assert_eq!(names(&unknown), names(&optimistic));
}
