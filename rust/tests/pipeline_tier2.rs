// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
use liberated_bread_core::protocol::{
    resolve_parameter,
    soap::{read_entity, EntityReading},
};
use liberated_bread_core::spec::parser::parse_device_spec;
use std::collections::BTreeMap;

const DEVICE: &str =
    "device:\n  name: Test\n  manufacturer: Test\n  manufacturer_status: active\n  protocol: ble\n";

#[test]
fn duplicate_command_keys_are_rejected_before_typed_deserialization() {
    for commands in [
        "commands:\n  power: {action: first}\n  power: {action: second}\n",
        "services:\n  - uuid: abcd\n    name: Test\n    characteristics:\n      - uuid: abce\n        name: Test\n        properties: [write]\n        commands:\n          power: {description: first, value: [1]}\n          power: {description: second, value: [2]}\n",
    ] {
        let error = parse_device_spec(&format!("{DEVICE}{commands}")).unwrap_err().to_string();
        assert!(error.contains("duplicate") && error.contains("power"), "{error}");
    }
}

#[test]
fn network_defaults_cannot_hide_a_source_or_auto_value() {
    for conflict in [
        "source: credential:token",
        "source: state:read.token",
        "auto: length",
    ] {
        let yaml = format!("{DEVICE}commands:\n  send:\n    parameters:\n      token: {{type: string, default: fallback, {conflict}}}\n");
        assert!(parse_device_spec(&yaml)
            .unwrap_err()
            .to_string()
            .contains("default"));
    }
    let mut spec = parse_device_spec(&format!("{DEVICE}commands:\n  send:\n    parameters:\n      token: {{type: string, source: credential:stored_token}}\n")).unwrap();
    // Defense in depth for callers holding a manually constructed spec.
    spec.commands["send"]
        .parameters
        .get_mut("token")
        .unwrap()
        .default = Some("wrong".into());
    assert!(resolve_parameter(&spec.commands["send"], "send", "token", &BTreeMap::new()).is_err());
    let values = BTreeMap::from([("stored_token".into(), "real".into())]);
    assert_eq!(
        resolve_parameter(&spec.commands["send"], "send", "token", &values).unwrap(),
        "real"
    );
}

#[test]
fn state_path_reads_arrays_and_string_or_numeric_on_values() {
    for (path, on, root, value, expected) in [
        (
            "result[0].status",
            "active",
            "result",
            r#"[{"status":"active"}]"#,
            true,
        ),
        (
            "result[0].status",
            "active",
            "result",
            r#"[{"status":"standby"}]"#,
            false,
        ),
        ("ITEMS[0].VALUE", "1", "ITEMS", r#"[{"VALUE":1}]"#, true),
        ("ITEMS[0].VALUE", "1", "ITEMS", r#"[{"VALUE":1.5}]"#, false),
    ] {
        let spec = parse_device_spec(&format!("{DEVICE}entities:\n  - name: Power\n    platform: switch\n    state_path: '{path}'\n    state_mapping: {{on_value: {on}}}\n")).unwrap();
        let returned = BTreeMap::from([(root.into(), value.into())]);
        assert_eq!(
            read_entity(&spec, &spec.entities[0], &returned),
            Some(EntityReading::OnOff(expected))
        );
        assert_eq!(
            read_entity(&spec, &spec.entities[0], &BTreeMap::new()),
            None
        );
    }
}

#[test]
fn array_fallback_keeps_scaling_and_primary_precedence() {
    let spec = parse_device_spec(&format!("{DEVICE}entities:\n  - name: Value\n    platform: sensor\n    state_path: result[0].value\n    state_mapping:\n      value_fallback: {{path: 'old[0].value', scale: 0.1}}\n")).unwrap();
    let mut returned = BTreeMap::from([("old".into(), r#"[{"value":50}]"#.into())]);
    assert_eq!(
        read_entity(&spec, &spec.entities[0], &returned),
        Some(EntityReading::Number(5.0))
    );
    returned.insert("result".into(), r#"[{"value":7}]"#.into());
    assert_eq!(
        read_entity(&spec, &spec.entities[0], &returned),
        Some(EntityReading::Number(7.0))
    );
}

#[test]
fn masked_manufacturer_rules_reach_catalogue_ranking() {
    use liberated_bread_core::api::{
        device_api::{ManufacturerRecordDto, ScannedDeviceDto},
        spec_handle::new_catalogue,
    };
    let yaml = format!("{DEVICE}  discovery:\n    methods:\n      - type: ble_scan\n        ble:\n          manufacturer_data:\n            company_id: 220\n            additional_company_ids: [221]\n            match: masked\n            pattern: '0061'\n            mask: '00FF'\n");
    let mut catalogue = new_catalogue();
    assert!(catalogue
        .add_specs(vec!["mask".into()], vec![yaml])
        .unwrap()
        .is_empty());
    for (id, bytes, expected) in [
        (220, vec![0x65, 0x61], true),
        (221, vec![0, 0x61, 7], true),
        (220, vec![0x65, 0x60], false),
        (220, vec![0x61], false),
        (222, vec![0, 0x61], false),
    ] {
        let found = catalogue.match_scanned(ScannedDeviceDto {
            name: String::new(),
            service_uuids: vec![],
            company_ids: vec![],
            manufacturer_data: vec![ManufacturerRecordDto {
                company_id: id,
                data: bytes,
            }],
            mac_address: None,
            service_data: vec![],
        });
        assert_eq!(!found.is_empty(), expected);
        if expected {
            assert_eq!(found[0].matched_manufacturer_prefixes.len(), 1);
        }
    }
}

#[test]
fn malformed_masks_fail_closed_and_compare_bits() {
    use liberated_bread_core::spec::types::ManufacturerDataMatch;
    for (mask, expected) in [
        ("F00F", true),
        ("FFFF", false),
        ("00", false),
        ("oops", false),
        ("0000", false),
    ] {
        let rule: ManufacturerDataMatch = serde_yaml::from_str(&format!(
            "company_id: 1\nmatch: masked\npattern: 'A005'\nmask: '{mask}'\n"
        ))
        .unwrap();
        assert_eq!(rule.matches(1, &[0xab, 0x75]), expected);
    }
}

const GOCYCLE: &str =
    include_str!("../../vendor/protocol-specs/device-specs/devices/gocycle-ebike.yaml");
const GOCYCLE_SERVICE: &str = "331a36f5-2459-45ea-9d95-6142f0c4b307";
const GOCYCLE_TX: &str = "a73e9a10-628f-4494-a099-12efaf72258f";

/// A dash-data reply (opcode 0x2031 | 0x8000) reading 36 V, 65 bytes long,
/// so a 20-byte ATT notification splits it.
fn gocycle_dash_frame() -> Vec<u8> {
    let mut frame = vec![0x40, 58, 0, 0x31, 0xa0];
    frame.extend([0; 58]);
    frame[5..7].copy_from_slice(&36_000u16.to_le_bytes());
    let sum = frame[1..].iter().map(|&v| u16::from(v)).sum::<u16>();
    frame.extend(sum.to_le_bytes());
    frame
}

fn battery_voltage(values: &[liberated_bread_core::api::device_api::DecodedValueDto]) -> f64 {
    values
        .iter()
        .find(|v| v.name == "battery_voltage")
        .and_then(|v| v.decoded_number)
        .expect("battery_voltage")
}

#[test]
fn gocycle_stream_handles_reassemble_and_validate_before_decoding() {
    use liberated_bread_core::api::spec_handle::load_stream_spec;
    // Two connections: each owns its buffers.
    let a = load_stream_spec(GOCYCLE.into()).unwrap();
    let b = load_stream_spec(GOCYCLE.into()).unwrap();
    let frame = gocycle_dash_frame();
    assert!(a
        .decode_value(None, GOCYCLE_TX.into(), frame[..20].to_vec())
        .unwrap()
        .is_empty());
    assert!(b
        .decode_value(None, GOCYCLE_TX.into(), frame[20..].to_vec())
        .unwrap()
        .is_empty());
    let decoded = a
        .decode_value(None, GOCYCLE_TX.into(), frame[20..].to_vec())
        .unwrap();
    assert_eq!(battery_voltage(&decoded), 36.0);
    let mut bad = frame.clone();
    bad[5] ^= 1;
    assert!(a
        .decode_value(None, GOCYCLE_TX.into(), bad)
        .unwrap()
        .is_empty());
    let mut short = vec![0x40, 2, 0, 0x31, 0x20, 0xa0, 0x8c];
    let sum = short[1..].iter().map(|&v| u16::from(v)).sum::<u16>();
    short.extend(sum.to_le_bytes());
    let decoded = a.decode_value(None, GOCYCLE_TX.into(), short).unwrap();
    assert_eq!(
        decoded.len(),
        1,
        "checksum bytes must not become battery_current"
    );
}

/// The shared spec cache's handles (`load_spec`) are stateless: a half
/// frame from one device can never complete with another device's bytes,
/// and the warm handle answers exactly what the cold by-YAML door does.
#[test]
fn shared_spec_handles_hold_no_partial_frames() {
    use liberated_bread_core::api::{device_api::decode_value, spec_handle::load_spec};
    let shared = load_spec(GOCYCLE.into()).unwrap();
    let frame = gocycle_dash_frame();
    for (head, tail) in [(&frame[..20], &frame[20..]), (&frame[..40], &frame[40..])] {
        assert!(shared
            .decode_value(None, GOCYCLE_TX.into(), head.to_vec())
            .unwrap()
            .is_empty());
        assert!(shared
            .decode_value(None, GOCYCLE_TX.into(), tail.to_vec())
            .unwrap()
            .is_empty());
        assert!(
            decode_value(Some(GOCYCLE.into()), None, GOCYCLE_TX.into(), tail.to_vec())
                .unwrap()
                .is_empty()
        );
    }
    // A whole frame in one packet decodes through every door alike.
    let warm = shared
        .decode_value(None, GOCYCLE_TX.into(), frame.clone())
        .unwrap();
    let cold = decode_value(Some(GOCYCLE.into()), None, GOCYCLE_TX.into(), frame).unwrap();
    assert_eq!(battery_voltage(&warm), 36.0);
    assert_eq!(battery_voltage(&cold), 36.0);
}

/// A caller that names the service and one that does not feed the SAME
/// buffer — the two widget paths that disagreed about passing it — while a
/// characteristic UUID declared under two services gets one buffer each.
#[test]
fn stream_buffers_are_keyed_by_the_declaring_service() {
    use liberated_bread_core::api::spec_handle::load_stream_spec;
    let frame = gocycle_dash_frame();

    let one = load_stream_spec(GOCYCLE.into()).unwrap();
    assert!(one
        .decode_value(
            Some(GOCYCLE_SERVICE.to_uppercase()),
            GOCYCLE_TX.into(),
            frame[..20].to_vec()
        )
        .unwrap()
        .is_empty());
    let decoded = one
        .decode_value(None, GOCYCLE_TX.to_uppercase(), frame[20..].to_vec())
        .unwrap();
    assert_eq!(battery_voltage(&decoded), 36.0);

    // The same service and characteristic again, under a second service UUID.
    let twin = "331a36f5-2459-45ea-9d95-6142f0c4b308";
    let mut doc: serde_yaml::Value = serde_yaml::from_str(GOCYCLE).unwrap();
    let services = doc["services"].as_sequence_mut().unwrap();
    let mut copy = services
        .iter()
        .find(|s| s["uuid"].as_str() == Some(GOCYCLE_SERVICE))
        .unwrap()
        .clone();
    copy["uuid"] = twin.into();
    services.push(copy);
    let two = load_stream_spec(serde_yaml::to_string(&doc).unwrap()).unwrap();
    assert!(two
        .decode_value(
            Some(GOCYCLE_SERVICE.into()),
            GOCYCLE_TX.into(),
            frame[..20].to_vec()
        )
        .unwrap()
        .is_empty());
    // The twin's tail lands in the twin's buffer, which holds no head.
    assert!(two
        .decode_value(Some(twin.into()), GOCYCLE_TX.into(), frame[20..].to_vec())
        .unwrap()
        .is_empty());
    let decoded = two
        .decode_value(
            Some(GOCYCLE_SERVICE.into()),
            GOCYCLE_TX.into(),
            frame[20..].to_vec(),
        )
        .unwrap();
    assert_eq!(battery_voltage(&decoded), 36.0);
}

#[test]
fn missing_path_credentials_cannot_use_another_commands_default() {
    use liberated_bread_core::protocol::http::fill_path;
    let spec = parse_device_spec(&format!("{DEVICE}commands:\n  send:\n    parameters:\n      token: {{type: string, source: credential:secret}}\n  unrelated:\n    parameters:\n      token: {{type: string, default: wrong}}\n")).unwrap();
    assert!(fill_path(&spec, "/status/{token}", &BTreeMap::new(), "status").is_err());
    assert_eq!(
        fill_path(
            &spec,
            "/status/{token}",
            &BTreeMap::from([("secret".into(), "real".into())]),
            "status"
        )
        .unwrap(),
        "/status/real"
    );
}

/// A failed declared mask vetoes the weaker company-id evidence for the same
/// spec. P&G's 0x00DC is shared by Braun IPLs and Oral-B toothbrushes; the
/// device-type byte the mask checks is what tells them apart, so a P&G
/// payload that fails the Braun mask must not come back "Likely Braun" on
/// the company id alone — the same spec declares that id under
/// `identification.manufacturer_data` too, which is what made it slip by.
#[test]
fn a_failed_mask_vetoes_the_company_id_match() {
    use liberated_bread_core::api::{
        device_api::{ManufacturerRecordDto, MatchConfidence, ScannedDeviceDto},
        spec_handle::new_catalogue,
    };
    let braun = include_str!(
        "../../vendor/protocol-specs/device-specs/devices/braun-silk-expert-pro5.yaml"
    );
    let braun_spec = parse_device_spec(braun).expect("the Braun spec parses");
    assert!(braun_spec
        .device
        .identification
        .as_ref()
        .is_some_and(|id| id.company_ids().contains(&220)));
    assert!(braun_spec
        .device
        .discovery_manufacturer_matchers()
        .iter()
        .any(|m| m.kind.as_deref() == Some("masked")));
    let synthetic = format!(
        "{DEVICE}  identification:\n    manufacturer_data:\n      company_id: 220\n  discovery:\n    methods:\n      - type: ble_scan\n        ble:\n          manufacturer_data:\n            company_id: 220\n            match: masked\n            pattern: '0061'\n            mask: '00FF'\n"
    );
    for yaml in [braun.to_string(), synthetic] {
        let mut catalogue = new_catalogue();
        assert!(catalogue
            .add_specs(vec!["masked".into()], vec![yaml])
            .unwrap()
            .is_empty());
        let scan = |records: Vec<ManufacturerRecordDto>| {
            catalogue.match_scanned(ScannedDeviceDto {
                name: String::new(),
                service_uuids: vec![],
                company_ids: vec![220],
                manufacturer_data: records,
                mac_address: None,
                service_data: vec![],
            })
        };
        // An Oral-B toothbrush's device-type byte, an empty payload, a
        // truncated one, and no record at all (only the id was reported).
        for records in [
            vec![ManufacturerRecordDto {
                company_id: 220,
                data: vec![0x65, 0x22],
            }],
            vec![ManufacturerRecordDto {
                company_id: 220,
                data: vec![],
            }],
            vec![ManufacturerRecordDto {
                company_id: 220,
                data: vec![0x65],
            }],
            vec![],
        ] {
            let found = scan(records.clone());
            assert!(
                found
                    .iter()
                    .all(|m| m.confidence != MatchConfidence::Likely
                        && m.matched_company_ids.is_empty()),
                "{records:?} claimed the masked spec by company id: {found:?}"
            );
        }
        // The real thing still matches, with the declared pattern (not the
        // device's whole payload) as its evidence, counted once.
        let found = scan(vec![ManufacturerRecordDto {
            company_id: 220,
            data: vec![0x65, 0x61, 9, 9],
        }]);
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].matched_manufacturer_prefixes.len(), 1);
        assert_eq!(
            found[0].matched_manufacturer_prefixes[0].prefix,
            vec![0x00, 0x61]
        );
        assert_eq!(found[0].matched_company_ids, vec![220]);
    }
}

/// Duplicate keys are rejected wherever a later entry would silently replace
/// an earlier one a reviewer saw: network command parameters and a BLE
/// command's parameter set, not only command names.
#[test]
fn duplicate_parameter_keys_are_rejected() {
    for body in [
        "commands:\n  send:\n    parameters:\n      token: {type: string, default: shown}\n      token: {type: string, default: used}\n",
        "services:\n  - uuid: abcd\n    name: Test\n    characteristics:\n      - uuid: abce\n        name: Test\n        properties: [write]\n        commands:\n          set:\n            description: Set level\n            template: ['{level}']\n            parameters:\n              level: {type: uint8, min: 0, max: 10}\n              level: {type: uint8, min: 0, max: 255}\n",
    ] {
        let error = parse_device_spec(&format!("{DEVICE}{body}"))
            .unwrap_err()
            .to_string();
        assert!(
            error.contains("duplicate") && (error.contains("token") || error.contains("level")),
            "{error}"
        );
        // The same document with the keys made distinct loads, so it is the
        // duplicate and nothing else that was refused.
        let distinct = body.replacen("token: {type: string, default: used}", "other: {type: string, default: used}", 1)
            .replacen("level: {type: uint8, min: 0, max: 255}", "other: {type: uint8, min: 0, max: 255}", 1);
        parse_device_spec(&format!("{DEVICE}{distinct}")).unwrap();
    }
}

/// The two catalogue entities a string `on_value` reaches through
/// `read_entity`: Sony's JSON-path power state and SenseME's occupancy.
#[test]
fn string_on_values_read_the_catalogue_entities_that_declare_them() {
    let sony = parse_device_spec(include_str!(
        "../../vendor/protocol-specs/device-specs/devices/sony-bravia.yaml"
    ))
    .unwrap();
    let power = sony
        .entities
        .iter()
        .find(|e| e.name == "Power" && e.state_path.as_deref() == Some("result[0].status"))
        .expect("Sony Power");
    for (status, on) in [("active", true), ("standby", false)] {
        let returned = BTreeMap::from([("result".into(), format!(r#"[{{"status":"{status}"}}]"#))]);
        assert_eq!(
            read_entity(&sony, power, &returned),
            Some(EntityReading::OnOff(on)),
            "{status}"
        );
    }
    assert_eq!(read_entity(&sony, power, &BTreeMap::new()), None);

    let senseme = parse_device_spec(include_str!(
        "../../vendor/protocol-specs/device-specs/devices/big-ass-fans-senseme.yaml"
    ))
    .unwrap();
    let occupancy = senseme
        .entities
        .iter()
        .find(|e| e.name == "Occupancy")
        .expect("SenseME Occupancy");
    for (status, on) in [("OCCUPIED", true), ("UNOCCUPIED", false)] {
        let returned = BTreeMap::from([("SNSROCC;STATUS".into(), status.into())]);
        assert_eq!(
            read_entity(&senseme, occupancy, &returned),
            Some(EntityReading::OnOff(on)),
            "{status}"
        );
    }
}
