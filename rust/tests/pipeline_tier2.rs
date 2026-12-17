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

#[test]
fn gocycle_loaded_specs_reassemble_and_validate_before_decoding() {
    use liberated_bread_core::api::spec_handle::load_spec;
    let yaml = include_str!("../../vendor/protocol-specs/device-specs/devices/gocycle-ebike.yaml");
    let a = load_spec(yaml.into()).unwrap();
    let b = load_spec(yaml.into()).unwrap();
    let uuid = "a73e9a10-628f-4494-a099-12efaf72258f";
    let mut frame = vec![0x40, 58, 0, 0x31, 0xa0];
    frame.extend([0; 58]);
    frame[5..7].copy_from_slice(&36_000u16.to_le_bytes());
    let sum = frame[1..].iter().map(|&v| u16::from(v)).sum::<u16>();
    frame.extend(sum.to_le_bytes());
    assert!(a
        .decode_value(None, uuid.into(), frame[..20].to_vec())
        .unwrap()
        .is_empty());
    assert!(b
        .decode_value(None, uuid.into(), frame[20..].to_vec())
        .unwrap()
        .is_empty());
    let decoded = a
        .decode_value(None, uuid.into(), frame[20..].to_vec())
        .unwrap();
    assert_eq!(
        decoded
            .iter()
            .find(|v| v.name == "battery_voltage")
            .unwrap()
            .decoded_number,
        Some(36.0)
    );
    let mut bad = frame.clone();
    bad[5] ^= 1;
    assert!(a.decode_value(None, uuid.into(), bad).unwrap().is_empty());
    let mut short = vec![0x40, 2, 0, 0x31, 0x20, 0xa0, 0x8c];
    let sum = short[1..].iter().map(|&v| u16::from(v)).sum::<u16>();
    short.extend(sum.to_le_bytes());
    let decoded = a.decode_value(None, uuid.into(), short).unwrap();
    assert_eq!(
        decoded.len(),
        1,
        "checksum bytes must not become battery_current"
    );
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
