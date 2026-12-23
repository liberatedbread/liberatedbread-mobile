// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! A spec refresh must not need a matching edit in this repo.
//!
//! `vendored_assets.rs` checks the catalogue as it is vendored today. This
//! file checks the one that has not arrived yet: a spec made entirely of
//! things the app does not know has to load, be left alone, and appear in
//! `scripts/spec_coverage.sh`. If one of these fails, the next refresh that
//! brings something new can break the app or turn CI red.

use std::collections::BTreeMap;

use liberated_bread_core::api::device_api::network_entities_for_device;
use liberated_bread_core::api::spec_handle::new_catalogue;
use liberated_bread_core::protocol::http::render_request;
use liberated_bread_core::spec::parser::parse_device_spec;

#[path = "../examples/spec_coverage/gaps.rs"]
#[allow(dead_code)]
mod gaps;

/// Nothing here is a real device. It passes upstream's `validate_specs.py`, so
/// a refresh could bring it, and nearly every block names something the app has
/// no support for.
const UNFAMILIAR: &str = r#"
device:
  name: "Unfamiliar Gadget"
  manufacturer: "Nobody"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "other"
  transport: "http"
  discovery:
    methods:
      - type: "udp_broadcast"
        udp_broadcast: {port: 40001}
      - type: "udp_broadcast"
        udp_broadcast: {port: 40002, passive_ok: true, response_format: "json"}
      - type: "udp_broadcast"
        udp_broadcast:
          port: 40003
          probe_hex: "00ff"
          response_format: "binary"
          identity_mapping:
            stable_keys: [{source: "hologram:serial"}]
      - type: "udp_broadcast"
        udp_broadcast: {port: 40004, probe_hex: "00ff"}
      - type: "udp_broadcast"
        udp_broadcast:
          port: 40005
          probe_hex: "00ff"
          response_format: "json"
          identity_mapping:
            stable_keys: [{source: "json:serial"}]
http_endpoints:
  - {name: "Cloud login", method: "POST", path: "https://cloud.example.com/login"}
entities:
  - name: "Mood"
    platform: "sensor"
    state_topic: "telepathy://mood"
    state_mapping: {value: "mood"}
  - name: "Lamp"
    platform: "light"
    commands: {set_mood: "cheer_up"}
commands:
  cheer_up:
    description: "Made up"
    transport: "http"
    method: "POST"
    path: "https://cloud.example.com/cheer"
  open_page:
    description: "Made up"
    transport: "http"
    method: "GET"
    path: "/v{page}/open"
    parameters: {page: {type: "string", default: "1"}}
  open_other_page:
    description: "Made up"
    transport: "http"
    method: "GET"
    path: "/v{page}/other"
    parameters: {page: {type: "string", default: "2"}}
"#;

#[test]
fn an_unfamiliar_spec_loads_and_every_gap_is_reported() {
    let spec = parse_device_spec(UNFAMILIAR).expect("an unfamiliar spec still loads");
    let raw = serde_yaml::from_str(UNFAMILIAR).expect("valid YAML");

    let mut found: BTreeMap<&str, Vec<String>> = BTreeMap::new();
    for gap in gaps::coverage_gaps(&spec, &raw) {
        found.entry(gap.area).or_default().push(gap.detail);
    }
    let expected = BTreeMap::from([
        (
            gaps::DISCOVERY,
            vec![
                "UDP 40001 (unspecified): the spec does not give the bytes to send".to_string(),
                "UDP 40002 (json): the device announces itself, and nothing here listens for it"
                    .to_string(),
                "UDP 40003 (binary): nothing here reads its reply fields (hologram)".to_string(),
                "UDP 40004 (unspecified): the reply names no stable key, so it would identify \
                 nothing"
                    .to_string(),
                // 40005 is absent: the scan can use that one as it stands.
            ],
        ),
        (
            gaps::STATE,
            vec!["Mood: no transport here reads telepathy://".to_string()],
        ),
        (gaps::ROLES, vec!["Lamp (light): set_mood".to_string()]),
        (gaps::CONTROLS, vec!["Lamp (light): cheer_up".to_string()]),
        (
            gaps::OFF_DEVICE,
            vec!["cheer_up: https://cloud.example.com/cheer".to_string()],
        ),
        (gaps::PLACEHOLDERS, vec!["{page}".to_string()]),
    ]);
    assert_eq!(found, expected);
}

#[test]
fn an_unfamiliar_spec_is_left_alone() {
    let mut catalogue = new_catalogue();
    let failed = catalogue
        .add_specs(
            vec!["unfamiliar.yaml".to_string()],
            vec![UNFAMILIAR.to_string()],
        )
        .expect("the catalogue loads");
    assert!(failed.is_empty(), "an unfamiliar spec still loads");

    // A probe with no bytes that does not say the device speaks first never
    // reaches the scan at all.
    let ports: Vec<u16> = catalogue
        .udp_broadcast_probes()
        .iter()
        .map(|probe| probe.port)
        .collect();
    assert_eq!(ports, [40002, 40003, 40004, 40005]);

    // No control and no reading is drawn for what the app cannot do.
    let surface = network_entities_for_device(UNFAMILIAR.to_string(), vec![]).expect("resolves");
    let drawn: Vec<&str> = surface.entities.iter().map(|e| e.name.as_str()).collect();
    assert!(drawn.is_empty(), "drew {drawn:?}");

    // And nothing goes to a host the spec chose.
    let spec = parse_device_spec(UNFAMILIAR).expect("loads");
    assert!(render_request(&spec, "cheer_up", &BTreeMap::new()).is_err());
    assert!(render_request(&spec, "open_page", &BTreeMap::new()).is_ok());
}
