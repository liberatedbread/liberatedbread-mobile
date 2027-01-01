// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The vendored Yeelight, LimitlessLED, SenseME and LED space specs through
//! the same FFI
//! the app calls: what each surfaces, what the actions route on, how a device
//! that answered a probe finds its way back to its spec. The byte-level checks
//! against the specs' literal frames are unit tests beside each codec.
//!
//! None of this has been run against hardware.

mod common;

use common::vendored_yaml;
use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;

use liberated_bread_core::api::device_api::{
    binary_discovery_fields, load_device_spec, match_network_device, network_entities_for_device,
    plain_lan_decode_binary_reply, plain_lan_settle, popled_udp_frame, popled_udp_read_replies,
    popled_udp_upload_bodies, read_network_entity, read_network_entity_roles,
    render_network_limitlessled_command, render_network_plain_command,
    render_network_plain_state_request, render_network_popled_command,
    render_network_websocket_query, render_network_yeelight_command,
    render_network_yeelight_state_request, yeelight_decode_reply, yeelight_encode_line,
    NetworkActionDto, NetworkDeviceDto, NetworkEntityDto, PlainLanFrameDto, SpecIdentityDto,
};

/// `file` with its `device` block changed by `edit`. The catalogue words and
/// orders its specs as it likes, so a test that needs one to say something
/// else sets the key and never edits the text.
fn spec_with_device(file: &str, edit: impl FnOnce(&mut serde_yaml::Value)) -> String {
    let mut spec: serde_yaml::Value = serde_yaml::from_str(&vendored_yaml(file)).expect("yaml");
    edit(&mut spec["device"]);
    serde_yaml::to_string(&spec).expect("still yaml")
}

/// The `udp_broadcast` block of each discovery method that has one.
fn probes_of(device: &mut serde_yaml::Value) -> Vec<&mut serde_yaml::Mapping> {
    device["discovery"]["methods"]
        .as_sequence_mut()
        .expect("discovery methods")
        .iter_mut()
        .filter_map(|method| method.get_mut("udp_broadcast")?.as_mapping_mut())
        .collect()
}

fn identity(file: &str) -> SpecIdentityDto {
    SpecIdentityDto::from(&load_device_spec(vendored_yaml(file)).expect("the spec loads"))
}

fn only_light(file: &str) -> NetworkEntityDto {
    let surface = network_entities_for_device(vendored_yaml(file), vec![]).expect("a surface");
    let light = surface
        .entities
        .into_iter()
        .find(|e| e.platform.as_deref() == Some("light"))
        .unwrap_or_else(|| panic!("{file}: no light entity"));
    light
}

fn roles(entity: &NetworkEntityDto) -> Vec<&str> {
    entity.actions.iter().map(|a| a.role.as_str()).collect()
}

fn answered(token: &str) -> NetworkDeviceDto {
    NetworkDeviceDto {
        name: String::new(),
        hostname: None,
        service_types: vec![],
        ssdp_targets: vec![],
        answered_lan_protocols: vec![token.to_string()],
        port: None,
        txt: HashMap::new(),
        mac: None,
        ssdp_udn: None,
    }
}

/// Both Yeelight specs surface their light, and every control on it goes out
/// on the handler's own transport: `tcp-json` on an action means Kasa's
/// cipher downstream. Which controls each lamp has, and what its state
/// command is called, are its spec's to say.
#[test]
fn the_yeelight_specs_surface_their_controls_on_their_own_transport() {
    // yeelight-wifi.yaml names the handler and binds its state since upstream
    // #127 (it named neither before, and every bulb was identify-only).
    for file in ["yeelight-cube-lamp.yaml", "yeelight-wifi.yaml"] {
        let light = only_light(file);
        assert_eq!(light.transport.as_deref(), Some("yeelight_lan"), "{file}");
        assert!(
            !light.actions.is_empty(),
            "{file}: the light has no controls"
        );
        assert!(
            light.actions.iter().all(|a| a.transport == "yeelight_lan"),
            "{file}: {:?}",
            roles(&light)
        );
    }
}

/// The whole round trip the screen's poll runs, against the reply SPECS_TO_FIX
/// S-29 quotes.
#[test]
fn a_cube_state_poll_reads_through_the_entitys_mapping_names() {
    let request = render_network_yeelight_state_request(
        vendored_yaml("yeelight-cube-lamp.yaml"),
        "get_prop".into(),
    )
    .unwrap();
    assert_eq!(
        yeelight_encode_line(request.json.clone()),
        b"{\"id\":1,\"method\":\"get_prop\",\"params\":[\"power\",\"bright\",\"ct\",\"rgb\",\"hue\",\"sat\",\"color_mode\",\"name\"]}\r\n"
    );
    let reply = yeelight_decode_reply(
        request.json,
        r#"{"id":1,"result":["on","100","4000","16711680","359","100","2","Desk"]}"#.into(),
    );
    assert!(reply.answers_request);
    // What the entity's state_mapping names.
    assert_eq!(reply.fields["power"], "on");
    assert_eq!(reply.fields["bright"], "100");
    assert_eq!(reply.fields["ct"], "4000");
    assert_eq!(reply.fields["rgb"], "16711680");

    // And through the entity's mapping, which is the point of the zip.
    let roles = read_network_entity_roles(
        vendored_yaml("yeelight-cube-lamp.yaml"),
        "Cube Lamp".into(),
        reply.fields,
    )
    .unwrap();
    let role = |name: &str| roles.iter().find(|r| r.role == name).map(|r| &r.reading);
    assert_eq!(role("is_on").and_then(|r| r.is_on), Some(true));
    assert_eq!(role("brightness").and_then(|r| r.number), Some(100.0));
    assert_eq!(role("color_temp").and_then(|r| r.number), Some(4000.0));
}

#[test]
fn the_cube_renderer_answers_only_for_its_own_handler() {
    let rendered = render_network_yeelight_command(
        vendored_yaml("yeelight-cube-lamp.yaml"),
        "set_rgb".into(),
        HashMap::from([("rgb".to_string(), "255".to_string())]),
    )
    .unwrap();
    assert_eq!(
        rendered.json,
        r#"{"id":1,"method":"set_rgb","params":[255,"smooth",500]}"#
    );
    assert!(render_network_yeelight_command(
        vendored_yaml("tplink-kasa-smart-plug.yaml"),
        "turn_on".into(),
        HashMap::new(),
    )
    .is_err());
}

#[test]
fn the_bridge_surfaces_a_write_only_light() {
    let light = only_light("limitlessled-milight-bridge.yaml");
    assert_eq!(
        light.state_command, "",
        "the protocol reports nothing, so there is nothing to poll"
    );
    assert_eq!(light.transport.as_deref(), Some("limitlessled_legacy_8899"));
    for role in ["turn_on", "turn_off", "set_brightness", "set_color"] {
        assert!(roles(&light).contains(&role), "{role}");
    }
    assert!(light
        .actions
        .iter()
        .all(|a| a.transport == "limitlessled_legacy_8899"));
    let brightness = light
        .actions
        .iter()
        .find(|a| a.role == "set_brightness")
        .unwrap();
    assert_eq!((brightness.min, brightness.max), (Some(2.0), Some(27.0)));
    let colour = light
        .actions
        .iter()
        .find(|a| a.role == "set_color")
        .unwrap();
    assert_eq!(colour.user_params, vec!["hue"]);
    assert_eq!(colour.max, Some(255.0));
}

#[test]
fn a_bridge_send_crosses_the_ffi_as_its_timed_sequence() {
    let frames = render_network_limitlessled_command(
        vendored_yaml("limitlessled-milight-bridge.yaml"),
        "set_color".into(),
        HashMap::from([
            ("hue".to_string(), "176".to_string()),
            ("zone".to_string(), "1".to_string()),
        ]),
    )
    .unwrap();
    assert_eq!(frames[0].bytes, vec![0x45, 0x00, 0x55]);
    assert_eq!(frames[0].delay_after_ms, 100);
    assert_eq!(frames[1].bytes, vec![0x40, 0xB0, 0x55]);
    // The zone is addressed once; the colour repeats.
    assert_eq!(frames.len(), 4);
    assert_eq!(frames[3].bytes, vec![0x40, 0xB0, 0x55]);
    assert_eq!(frames[3].delay_after_ms, 0);
}

/// SPECS_TO_FIX S-21: the bridge spec declares its `lan_protocols` token
/// (upstream #129), so an answering bridge finds its spec by it.
#[test]
fn a_bridge_that_answered_its_probe_finds_its_spec_by_its_token() {
    let bridge = identity("limitlessled-milight-bridge.yaml");
    assert!(bridge
        .lan_protocols
        .contains(&"limitlessled_legacy_8899".to_string()));
    let matches = match_network_device(vec![bridge], answered("limitlessled_legacy_8899"));
    assert!(matches
        .iter()
        .any(|m| m.device_name.contains("LimitlessLED")));
}

/// Without a declared token, the handler's name stands in only when every
/// probe says what the reply must carry. The bridge's 48899 probe is
/// answered by every Hi-Flying Wi-Fi module (Magic Home strip controllers
/// among them), so un-narrowed it must name nothing; the token tags
/// whatever answered any probe, so one narrowed probe is not enough.
#[test]
fn a_narrowed_probe_lets_the_handler_name_stand_in() {
    // The vendored bridge without its token, its first `narrowed` probes
    // asking for a module name and the rest for nothing.
    let bridge = |narrowed: usize| {
        let yaml = spec_with_device("limitlessled-milight-bridge.yaml", |device| {
            let identification = device["identification"].as_mapping_mut().unwrap();
            assert!(identification.remove("lan_protocols").is_some());
            let probes = probes_of(device);
            for (i, probe) in probes.into_iter().enumerate() {
                probe.remove("response_match");
                if i < narrowed {
                    let condition = "[{source: 'csv:2', match: prefix, value: HF-LPB}]";
                    probe.insert(
                        "response_match".into(),
                        serde_yaml::from_str(condition).unwrap(),
                    );
                }
            }
        });
        SpecIdentityDto::from(&load_device_spec(yaml).expect("the narrowed spec loads"))
    };
    let probe_count = liberated_bread_core::spec::parser::parse_device_spec(&vendored_yaml(
        "limitlessled-milight-bridge.yaml",
    ))
    .expect("the bridge spec parses")
    .device
    .udp_broadcast_probes()
    .len();
    assert!(probe_count >= 2, "the bridge declares its probes");

    let unnarrowed = bridge(0);
    assert!(
        unnarrowed.lan_protocols.is_empty(),
        "{:?}",
        unnarrowed.lan_protocols
    );
    let matches = match_network_device(vec![unnarrowed], answered("limitlessled_legacy_8899"));
    assert!(matches.is_empty());

    let one_narrowed = bridge(1);
    assert!(one_narrowed.lan_protocols.is_empty());

    let both_narrowed = bridge(probe_count);
    assert_eq!(
        both_narrowed.lan_protocols,
        vec!["limitlessled_legacy_8899"]
    );
    // The narrowing is executed now, on the reply's fields as the catalogue
    // probe path files them (the display field `csv:2` under "2"): a reply
    // that carries the module name matches, one that does not cannot.
    let mut bridge_reply = answered("limitlessled_legacy_8899");
    bridge_reply.txt = HashMap::from([("2".to_string(), "HF-LPB130".to_string())]);
    let matches = match_network_device(vec![both_narrowed.clone()], bridge_reply);
    assert_eq!(matches.len(), 1);
    assert!(matches[0].device_name.contains("LimitlessLED"));
    let mut other_module = answered("limitlessled_legacy_8899");
    other_module.txt = HashMap::from([("2".to_string(), "HF-A11".to_string())]);
    assert!(match_network_device(vec![both_narrowed], other_module).is_empty());
}

#[test]
fn the_token_fallback_never_replaces_a_declared_one() {
    assert!(identity("yeelight-cube-lamp.yaml")
        .lan_protocols
        .contains(&"yeelight-ssdp".to_string()));
    assert!(identity("big-ass-fans-senseme.yaml")
        .lan_protocols
        .contains(&"senseme".to_string()));
}

#[test]
fn a_fan_that_answered_its_probe_finds_its_spec() {
    let matches = match_network_device(
        vec![identity("big-ass-fans-senseme.yaml")],
        answered("senseme"),
    );
    assert_eq!(matches.len(), 1);
}

/// Both Yeelight specs declare the token and only the cube lamp names a
/// handler. The token cannot tell them apart, so catalogue order decides, and
/// the card draws rows only for a unit whose `support` header lists them.
#[test]
fn a_yeelight_that_answered_its_probe_is_offered_the_cube_spec_first() {
    let matches = match_network_device(
        vec![
            identity("yeelight-cube-lamp.yaml"),
            identity("yeelight-wifi.yaml"),
        ],
        answered("yeelight-ssdp"),
    );
    let names: Vec<&str> = matches.iter().map(|m| m.device_name.as_str()).collect();
    assert!(
        names.first().is_some_and(|n| n.contains("Cube")),
        "{names:?}"
    );
}

/// The Philips purifier's controls resolve on the handler's own transport,
/// for the controls its spec binds and nothing else: `sync` and `get_status`
/// are session plumbing, and the compact Mode stays a reading as the spec
/// says it must.
#[test]
fn the_philips_purifier_surfaces_its_controls_on_its_own_transport() {
    let surface = network_entities_for_device(vendored_yaml("philips-air-coap.yaml"), vec![])
        .expect("a surface");
    let actions: Vec<(&str, &str, &str)> = surface
        .entities
        .iter()
        .flat_map(|e| {
            e.actions.iter().map(move |a| {
                (
                    e.name.as_str(),
                    a.command_name.as_str(),
                    a.transport.as_str(),
                )
            })
        })
        .collect();
    assert!(!actions.is_empty(), "the purifier resolves no controls");
    for (entity, command, transport) in &actions {
        assert_eq!(*transport, "philips_air_coap", "{entity}: {command}");
        assert!(
            !matches!(*command, "sync" | "get_status"),
            "{entity} resolved session plumbing {command}"
        );
        assert_ne!(*command, "compact_set_mode_pair");
    }
    for command in ["power_on", "power_off", "set_mode", "set_fan_speed"] {
        assert!(
            actions.iter().any(|(_, c, _)| *c == command),
            "{command}: {actions:?}"
        );
    }
    let pm25 = surface
        .entities
        .iter()
        .find(|e| e.name == "PM2.5")
        .expect("PM2.5 is a reading");
    assert_eq!(pm25.state_command, "get_status");
}

/// `coap` is the IKEA gateway's DTLS surface too, and none of that is this
/// handler's: nothing there resolves a control.
#[test]
fn coap_resolves_only_for_the_philips_handler() {
    let surface = network_entities_for_device(vendored_yaml("ikea-tradfri-gateway.yaml"), vec![])
        .expect("a surface");
    for entity in &surface.entities {
        for action in &entity.actions {
            assert!(
                !matches!(action.transport.as_str(), "coap" | "philips_air_coap"),
                "{}: {}",
                entity.name,
                action.command_name
            );
        }
    }
}

/// The LED space panel declares its light's brightness on the BLE
/// characteristic only, and a `udp` device transport. Over Wi-Fi it surfaces
/// a write-only light on the handler's own transport, with power from the
/// command that states it.
#[test]
fn the_wifi_panel_surfaces_a_write_only_light() {
    let light = only_light("led-space.yaml");
    assert_eq!(light.state_command, "");
    assert_eq!(light.transport.as_deref(), Some("popled_json"));
    let roles = roles(&light);
    for role in ["turn_on", "turn_off", "set_brightness"] {
        assert!(roles.contains(&role), "{role}: {roles:?}");
    }
    assert!(light.actions.iter().all(|a| a.transport == "popled_json"));
    let brightness = light
        .actions
        .iter()
        .find(|a| a.role == "set_brightness")
        .unwrap();
    assert_eq!((brightness.min, brightness.max), (Some(1.0), Some(15.0)));
}

#[test]
fn the_ble_panels_stay_off_the_network() {
    let mut checked = 0;
    for path in common::vendored_yaml_paths() {
        let file = path.file_name().unwrap().to_string_lossy().into_owned();
        let yaml = fs::read_to_string(&path).expect("spec reads");
        let Ok(spec) = load_device_spec(yaml.clone()) else {
            continue;
        };
        if spec.protocol_handler.as_deref() != Some("popled_json") || spec.protocol != "ble" {
            continue;
        }
        checked += 1;
        let surface = network_entities_for_device(yaml, vec![]).expect("a surface");
        assert!(surface.entities.is_empty(), "{file}");
    }
    assert!(checked > 0, "no BLE popled panel spec was found");
}

#[test]
fn a_panel_send_crosses_the_ffi_as_its_frame_in_datagrams() {
    let body = render_network_popled_command(
        vendored_yaml("led-space.yaml"),
        "set_brightness".into(),
        HashMap::from([("brightness".to_string(), "15".to_string())]),
    )
    .unwrap();
    assert_eq!(body, vec![0xC1, 0x02, 0x06, 0x02, 0x00, 0x0F]);
    let send = popled_udp_frame(1, body);
    // The bench's BLE frame for this command, alone in its datagram.
    assert_eq!(
        send.datagrams,
        vec![vec![
            0xAA, 0x55, 0xFF, 0xFF, 0x0A, 0x00, 0x01, 0x00, 0xC1, 0x02, 0x06, 0x02, 0x00, 0x0F,
            0xE2, 0x03
        ]]
    );
    assert_eq!(send.gap_ms, 5);
    let off = render_network_popled_command(
        vendored_yaml("led-space.yaml"),
        "turn_off".into(),
        HashMap::new(),
    )
    .unwrap();
    assert_eq!(off, vec![0xC1, 0x02, 0x04, 0x02, 0x00, 0x00]);
    assert!(render_network_popled_command(
        vendored_yaml("autobaba-led-backpack.yaml"),
        "turn_off".into(),
        HashMap::new(),
    )
    .is_err());
}

#[test]
fn an_acknowledgement_reads_back_through_the_ffi() {
    let ack = popled_udp_frame(9, vec![0x81, 0x82, 0x00]);
    let replies = popled_udp_read_replies(ack.datagrams);
    assert_eq!(replies.len(), 1);
    assert_eq!((replies[0].seq, replies[0].ack_status), (9, Some(0)));
    assert!(popled_udp_read_replies(vec![b"not a panel".to_vec()]).is_empty());
}

#[test]
fn a_panel_upload_is_split_into_acknowledged_bodies() {
    let flags = vec![vec![0xE4; 8 * 8 * 3], vec![0x00; 8 * 8 * 3]];
    let bodies =
        popled_udp_upload_bodies(vendored_yaml("led-space.yaml"), 8, 8, flags, 4000).unwrap();
    assert_eq!(bodies[0], vec![0xC1, 0x02, 0x04, 0x02, 0x00, 0x01]);
    assert_eq!(bodies[1], vec![0xC1, 0x02, 0x08, 0x02, 0x00, 0x3B]);
    assert_eq!(
        bodies.last().unwrap()[..6],
        [0xC1, 0x02, 0x36, 0x3E, 0x01, 0x3B]
    );
    // The spec's own bound: a 64x64 panel at most.
    assert!(popled_udp_upload_bodies(
        vendored_yaml("led-space.yaml"),
        65,
        1,
        vec![vec![0; 65 * 3]],
        0
    )
    .is_err());
}

/// The spec declares a probe and no `lan_protocols`, so its handler's name
/// stands in: the probe is the handler's own framed dev_info query (no fixed
/// `probe_hex`), which only a popled panel answers. Only this spec of the
/// three popled ones declares a probe.
#[test]
fn a_panel_that_answered_its_probe_finds_its_spec() {
    let panel = identity("led-space.yaml");
    assert_eq!(panel.lan_protocols, vec!["popled_json"]);
    let matches = match_network_device(
        vec![
            identity("autobaba-led-backpack.yaml"),
            identity("nyan-bt-image-controller.yaml"),
            panel,
        ],
        answered("popled_json"),
    );
    assert_eq!(matches.len(), 1);
    assert!(matches[0].device_name.contains("LED space"));
}

/// `response_match` is read, not dropped: the cube lamp's probe narrows on
/// the reply's `support` header, and one that states no condition has none.
#[test]
fn a_probes_response_match_is_parsed() {
    let cube = liberated_bread_core::spec::parser::parse_device_spec(&vendored_yaml(
        "yeelight-cube-lamp.yaml",
    ))
    .unwrap();
    let probes = cube.device.udp_broadcast_probes();
    let conditions = probes
        .iter()
        .find_map(|p| p.response_match.clone())
        .expect("the cube's probe narrows its reply");
    assert_eq!(conditions[0].source, "header:support");
    assert_eq!(conditions[0].kind, "contains");
    assert_eq!(conditions[0].value, "set_segment_rgb");

    let unnarrowed = spec_with_device("yeelight-cube-lamp.yaml", |device| {
        for probe in probes_of(device) {
            probe.remove("response_match");
        }
    });
    let unnarrowed = liberated_bread_core::spec::parser::parse_device_spec(&unnarrowed).unwrap();
    let probes = unnarrowed.device.udp_broadcast_probes();
    assert!(!probes.is_empty());
    assert!(probes.iter().all(|p| !p.declares_response_match()));
}

/// Every bundled spec's identity, in catalogue order — what the scan matches
/// a device against.
fn catalogue() -> Vec<SpecIdentityDto> {
    let mut paths: Vec<PathBuf> = fs::read_dir(common::devices_dir())
        .expect("the catalogue is vendored")
        .map(|e| e.expect("readable").path())
        .filter(|p| p.extension().is_some_and(|e| e == "yaml"))
        .collect();
    paths.sort();
    paths
        .into_iter()
        .filter_map(|p| load_device_spec(fs::read_to_string(p).ok()?).ok())
        .map(|spec| SpecIdentityDto::from(&spec))
        .collect()
}

/// A Tuya beacon as the listener reports it: the `tuya-udp` token and the
/// beacon's own JSON fields.
fn tuya_beacon(product_key: &str) -> NetworkDeviceDto {
    let mut device = answered("tuya-udp");
    device.txt = HashMap::from([
        ("gwId".to_string(), "bf0000000000000000xxxx".to_string()),
        ("version".to_string(), "3.3".to_string()),
        ("productKey".to_string(), product_key.to_string()),
    ]);
    device
}

/// Two specs declare `tuya-udp`: the generic Tuya catch-all
/// (`udp_broadcast.platform_fallback`) and BlissLights, which narrows the
/// token to one `productKey` with a `response_match`. A beacon from any other
/// Tuya product is the generic device and nothing else; BlissLights' own
/// beacon is BlissLights, and the catch-all stands aside for it.
#[test]
fn a_tuya_beacon_matches_a_product_spec_only_on_its_response_match() {
    let names = |device: NetworkDeviceDto| -> Vec<String> {
        match_network_device(catalogue(), device)
            .into_iter()
            .map(|m| m.device_name)
            .collect()
    };

    let other = names(tuya_beacon("keyxxxxxxxxxxxxx"));
    assert!(other.iter().any(|n| n.contains("Tuya")), "{other:?}");
    assert!(
        !other.iter().any(|n| n.contains("BlissLights")),
        "{other:?}"
    );

    let bliss = names(tuya_beacon("jteg9ktrhbxtiicz"));
    assert!(
        bliss.first().is_some_and(|n| n.contains("BlissLights")),
        "{bliss:?}"
    );
    assert!(!bliss.iter().any(|n| n.contains("Tuya")), "{bliss:?}");

    // A beacon that carries no productKey (an older firmware) proves nothing
    // about which product sent it: the generic device, not BlissLights.
    let mut bare = answered("tuya-udp");
    bare.txt = HashMap::from([("gwId".to_string(), "bf00".to_string())]);
    let bare = names(bare);
    assert!(bare.iter().any(|n| n.contains("Tuya")), "{bare:?}");
    assert!(!bare.iter().any(|n| n.contains("BlissLights")), "{bare:?}");
}

const GRILL: &str = "green-mountain-grills.yaml";
const AIR_CONDITIONER: &str = "bgh-smart-control.yaml";

fn unhex(text: &str) -> Vec<u8> {
    (0..text.len())
        .step_by(2)
        .map(|at| u8::from_str_radix(&text[at..at + 2], 16).unwrap())
        .collect()
}

fn text_map(pairs: &[(&str, &str)]) -> HashMap<String, String> {
    pairs
        .iter()
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect()
}

/// What `command`'s spec says it renders to.
fn example_body(file: &str, command: &str) -> String {
    let spec: serde_yaml::Value = serde_yaml::from_str(&vendored_yaml(file)).expect("yaml");
    let body = spec["commands"][command]["example_body"].as_str();
    body.expect("an example body").to_string()
}

fn entity(file: &str, name: &str) -> NetworkEntityDto {
    let surface = network_entities_for_device(vendored_yaml(file), vec![]).expect("a surface");
    let found = surface.entities.into_iter().find(|e| e.name == name);
    found.unwrap_or_else(|| panic!("{file} draws {name}"))
}

fn action<'a>(entity: &'a NetworkEntityDto, role: &str) -> &'a NetworkActionDto {
    let found = entity.actions.iter().find(|a| a.role == role);
    found.unwrap_or_else(|| panic!("{} does {role}", entity.name))
}

/// The one rule that matters most here: nothing lights a grill without saying
/// that it needs a person's yes, wherever the action came from.
#[test]
fn lighting_the_grill_always_asks_and_goes_out_once() {
    let surface = network_entities_for_device(vendored_yaml(GRILL), vec![]).expect("a surface");
    let mut lights = 0;
    for action in surface.entities.iter().flat_map(|e| &e.actions) {
        let values = match action.min {
            Some(min) => HashMap::from([(action.user_params[0].clone(), min.to_string())]),
            None => HashMap::new(),
        };
        let request =
            render_network_plain_command(vendored_yaml(GRILL), action.command_name.clone(), values)
                .expect("renders");
        let lights_fire = matches!(&request.payload[..], b"UK001!" | b"UK002!");
        assert_eq!(action.confirm.is_some(), lights_fire, "{action:?}");
        if lights_fire {
            lights += 1;
            assert!(action.confirm_values.is_empty(), "asked about every send");
            assert_eq!(request.attempts, 1);
            let check = request.check.expect("asks what state the grill is in");
            assert_eq!(check.question.payload, b"UR001!");
            assert!(!check.remembered && !check.optional);
        }
    }
    assert!(lights >= 1, "no command lights the grill");

    let off =
        render_network_plain_command(vendored_yaml(GRILL), "power_off".into(), HashMap::new());
    let off = off.expect("renders");
    assert_eq!(off.payload, b"UK004!");
    assert_eq!(off.check, None, "off waits for nothing");
}

#[test]
fn the_grill_is_sent_three_digits() {
    for (command, value) in [
        ("set_grill_temperature", "225"),
        ("set_probe1_target", "203"),
        ("set_probe2_target", "165"),
    ] {
        let request = render_network_plain_command(
            vendored_yaml(GRILL),
            command.into(),
            text_map(&[("target", value)]),
        )
        .expect("renders");
        assert_eq!(
            String::from_utf8(request.payload).unwrap(),
            example_body(GRILL, command)
        );
        assert_eq!(request.attempts, 1);
    }
    let probe = |value: &str| {
        render_network_plain_command(
            vendored_yaml(GRILL),
            "set_probe1_target".into(),
            text_map(&[("target", value)]),
        )
    };
    assert_eq!(probe("95").unwrap().payload, b"UF095!");
    assert!(probe("258").is_err());
}

#[test]
fn a_grills_status_reaches_its_cards() {
    let climate = entity(GRILL, "Grill");
    let poll =
        render_network_plain_state_request(vendored_yaml(GRILL), climate.state_command.clone())
            .expect("renders");
    let frame = "5552e100a000e100060000000000000059020000ffffffff00000000cb00010003640003";
    let reply = plain_lan_decode_binary_reply(poll.payload, unhex(frame));
    assert!(reply.is_reply);
    let read = |name: &str| {
        read_network_entity(vendored_yaml(GRILL), name.into(), reply.fields.clone())
            .expect("reads")
            .unwrap_or_else(|| panic!("{name} reads"))
    };
    assert_eq!(read("Probe 1 Temperature").number, Some(160.0));
    assert_eq!(read("Probe 1 Target").number, Some(203.0));
    assert_eq!(read("Probe 2 Temperature").raw, "Not plugged in");
    assert_eq!(read("Fire State").label.as_deref(), Some("running"));
    assert_eq!(read("Low Pellets").is_on, Some(false));
    let roles =
        read_network_entity_roles(vendored_yaml(GRILL), "Grill".into(), reply.fields.clone())
            .expect("reads");
    let role = |name: &str| {
        let found = roles.iter().find(|r| r.role == name);
        found.expect("the role reads").reading.raw.clone()
    };
    assert_eq!(role("current_temperature"), "225");
    assert_eq!(role("target_temperature"), "225");
    assert_eq!(role("hvac_mode"), "Lit");
}

/// Render `command`, fill it as a unit answering [`STATUS`] would have it
/// filled, and give the bytes.
fn to_the_unit(command: &str, values: &[(&str, &str)], sequence: &str) -> anyhow::Result<Vec<u8>> {
    let request = render_network_plain_command(
        vendored_yaml(AIR_CONDITIONER),
        command.into(),
        text_map(values),
    )?;
    let poll = render_network_plain_state_request(
        vendored_yaml(AIR_CONDITIONER),
        "poll_hvac_status".into(),
    )?;
    let status = "0000005e005301ffffffffffff2a0100fd060102104709600900000000";
    let mut fields = plain_lan_decode_binary_reply(poll.payload, unhex(status)).fields;
    fields.insert("sequence".into(), sequence.into());
    plain_lan_settle(
        PlainLanFrameDto {
            payload: request.payload,
            blanks: request.blanks,
        },
        fields,
    )
}

/// Every frame against the spec's own example for it. The unit is on cool at
/// 24 °C with the fan on medium, which each one has to carry along.
#[test]
fn the_air_conditioners_frames_are_the_specs() {
    for (command, values, sequence) in [
        ("set_hvac_mode", &[("mode", "1")][..], "4"),
        ("set_temperature", &[("target_raw", "22.5")], "5"),
        ("set_fan_mode", &[("fan", "3")], "6"),
        ("turn_off", &[], "7"),
    ] {
        assert_eq!(
            to_the_unit(command, values, sequence).expect("renders"),
            unhex(&example_body(AIR_CONDITIONER, command)),
            "{command}"
        );
    }
    assert!(to_the_unit("set_temperature", &[("target_raw", "31")], "1").is_err());
    assert!(to_the_unit("set_hvac_mode", &[("mode", "9")], "1").is_err());
}

#[test]
fn the_air_conditioner_offers_each_pickers_own_choices() {
    let unit = entity(AIR_CONDITIONER, "Air Conditioner");
    assert_eq!(unit.setpoint_min, Some(16.0));
    let labels = |role| {
        let choices = &action(&unit, role).choices;
        choices.iter().map(|c| c.label.clone()).collect::<Vec<_>>()
    };
    assert!(labels("set_hvac_mode").contains(&"cool".to_string()));
    assert!(labels("set_fan_mode").contains(&"medium".to_string()));
    // Heat asks, and auto may heat; cooling and off do not ask.
    let mode = action(&unit, "set_hvac_mode");
    assert!(mode.confirm.is_some());
    assert_eq!(mode.confirm_values, ["2", "254"]);
    assert_eq!(action(&unit, "turn_off").confirm, None);

    let set = action(&unit, "set_value");
    assert_eq!((set.min, set.max), (Some(16.0), Some(30.0)));
}

/// The frames that reset the unit or move it to another network share the
/// header, and none of them is within reach.
#[test]
fn only_the_climate_frames_can_be_rendered() {
    for command in ["leave", "reboot", "wifi_join", "set_cloud_ip"] {
        let values = HashMap::new();
        assert!(
            render_network_plain_command(vendored_yaml(AIR_CONDITIONER), command.into(), values)
                .is_err(),
            "{command}"
        );
    }
}

/// A reply read as bytes, reported as the scan reports it, finds its spec.
#[test]
fn binary_probe_replies_find_their_specs() {
    let mut slingbox = vec![0; 124];
    slingbox[..6].copy_from_slice(&[1, 1, 0, 0, 2, 0]);
    slingbox[16] = 92;
    slingbox[40..56].fill(0xA5);
    let info = "0000005e005301ffffffffffff010000a1024850412d343931312c392e392e3900";
    for (token, reply, key, name) in [
        (
            "gmg-udp",
            b"GMG12345678".to_vec(),
            "serial",
            "Green Mountain",
        ),
        ("bgh-solidmation-udp", unhex(info), "source_mac", "BGH"),
        ("slingbox", slingbox, "finder_id", "Slingbox"),
    ] {
        let fields = binary_discovery_fields(reply).expect("a reply that is known");
        let mut device = answered(token);
        device.txt = HashMap::from([(key.to_string(), fields[key].clone())]);
        let found = match_network_device(catalogue(), device);
        assert!(
            found.iter().any(|m| m.device_name.contains(name)),
            "{token}: {found:?}"
        );
    }
}

/// The set's own lists, which its spec can only describe in words.
#[test]
fn the_lg_pickers_ask_the_set_for_their_choices() {
    const LG: &str = "lg-webos.yaml";
    for (name, uri, list) in [
        (
            "App",
            "ssap://com.webos.applicationManager/listLaunchPoints",
            "launchPoints",
        ),
        ("Input", "ssap://tv/getExternalInputList", "devices"),
    ] {
        let picker = entity(LG, name);
        let source = picker.options_source.as_ref().expect("a list to fetch");
        assert_eq!(source.socket_uri.as_deref(), Some(uri));
        assert_eq!(source.item, list);
        assert_eq!(action(&picker, "select_option").transport, "websocket");
        let frame =
            render_network_websocket_query(vendored_yaml(LG), uri.into(), 7).expect("renders");
        let frame: serde_json::Value = serde_json::from_str(&frame).expect("json");
        assert_eq!(frame["id"], 7);
        assert_eq!(frame["type"], "request");
        assert_eq!(frame["uri"], uri);
    }
}
