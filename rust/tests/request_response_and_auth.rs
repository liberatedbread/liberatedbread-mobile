// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Three things the catalogue declares that this crate used to parse and
//! never act on, held against the vendored specs that declare them:
//!
//! - a reading that has to be ASKED for (`commands: {poll: ...}` on a BLE
//!   sensor, or a BLE entity's `state_command`);
//! - the power pair a BLE `climate` entity binds beside its setpoint;
//! - a command's `auth:` and the spec's `auth_schemes:`.
//!
//! Plus `local_access`, which only has to cross the FFI.
//!
//! None of this has been run against hardware.

use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;

use liberated_bread_core::api::device_api::DeviceSpecDto;
use liberated_bread_core::error::ProtocolError;
use liberated_bread_core::protocol::http;
use liberated_bread_core::spec::bindings::{resolve_entity_actions, resolve_state_poll, POLL_ROLE};
use liberated_bread_core::spec::credentials::required_credentials;
use liberated_bread_core::spec::parser::parse_device_spec;
use liberated_bread_core::spec::types::{DeviceSpec, Entity};

fn spec(file: &str) -> DeviceSpec {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../vendor/protocol-specs/device-specs/devices")
        .join(file);
    parse_device_spec(&fs::read_to_string(path).expect("the spec is vendored"))
        .expect("the spec parses")
}

fn entity<'a>(spec: &'a DeviceSpec, name: &str) -> &'a Entity {
    spec.entities
        .iter()
        .find(|e| e.name == name)
        .unwrap_or_else(|| panic!("no entity named {name}"))
}

fn values(pairs: &[(&str, &str)]) -> BTreeMap<String, String> {
    pairs
        .iter()
        .map(|(k, v)| ((*k).to_string(), (*v).to_string()))
        .collect()
}

fn header<'a>(request: &'a http::HttpRequest, name: &str) -> Option<&'a str> {
    request
        .headers
        .iter()
        .find(|(h, _)| h.eq_ignore_ascii_case(name))
        .map(|(_, v)| v.as_str())
}

// ── Readings that have to be asked for ───────────────────────────────────

#[test]
fn a_ble_state_command_resolves_as_the_reading_s_poll() {
    let spec = spec("gocycle-ebike.yaml");
    let poll = resolve_state_poll(&spec, entity(&spec, "Battery")).expect("Battery is polled");
    assert_eq!(poll.role, POLL_ROLE);
    assert_eq!(poll.command_name, Some("read_dash_data"));
    assert!(poll.user_params.is_empty(), "a poll takes no input");
}

#[test]
fn a_poll_binding_on_a_sensor_resolves_too() {
    let spec = spec("humsienk-bms.yaml");
    let polled = spec
        .entities
        .iter()
        .filter(|e| resolve_state_poll(&spec, e).is_some())
        .count();
    assert!(
        polled >= 10,
        "the BMS readings are all polled, got {polled}"
    );
}

#[test]
fn a_poll_is_never_offered_as_a_control() {
    for file in [
        "gocycle-ebike.yaml",
        "humsienk-bms.yaml",
        "blueriiot-blue-connect.yaml",
        "anova-precision-cooker.yaml",
    ] {
        let spec = spec(file);
        for entity in &spec.entities {
            assert!(
                resolve_entity_actions(&spec, entity)
                    .iter()
                    .all(|a| a.role != POLL_ROLE),
                "{file}: {} offers its poll as an action",
                entity.name
            );
        }
    }
}

#[test]
fn a_read_only_handler_s_spec_resolves_no_poll() {
    // InMotion binds `poll:` on twenty-odd readings, and its own module is
    // the only thing allowed to write to a wheel.
    let spec = spec("inmotion-euc.yaml");
    assert!(spec
        .entities
        .iter()
        .any(|e| e.commands.contains_key("poll")));
    assert!(spec
        .entities
        .iter()
        .all(|e| resolve_state_poll(&spec, e).is_none()));
}

#[test]
fn a_poll_whose_frame_needs_a_handler_stays_unsent() {
    // Tuya BLE is an encrypted session and bhyve an envelope: both bind
    // polls, and neither may be written as bare bytes.
    for file in ["tuya-bt-soil-tester.yaml", "orbit-bhyve-ble.yaml"] {
        let spec = spec(file);
        assert!(
            spec.entities
                .iter()
                .all(|e| resolve_state_poll(&spec, e).is_none()),
            "{file} resolved a poll"
        );
    }
}

#[test]
fn the_poll_crosses_the_ffi_only_where_its_reply_can_be_decoded() {
    let dto = DeviceSpecDto::from(&spec("gocycle-ebike.yaml"));
    let battery = dto.entities.iter().find(|e| e.name == "Battery").unwrap();
    let poll = battery.poll.as_ref().expect("Battery carries its poll");
    assert_eq!(poll.role, "poll");
    assert_eq!(poll.command_name.as_deref(), Some("read_dash_data"));
    assert!(battery.actions.iter().all(|a| a.role != "poll"));

    // Anova's replies are ASCII with no `format:` to read them by, so asking
    // would be traffic for its own sake.
    let dto = DeviceSpecDto::from(&spec("anova-precision-cooker.yaml"));
    assert!(dto.entities.iter().all(|e| e.poll.is_none()));
}

// ── A BLE climate entity's power pair ────────────────────────────────────

#[test]
fn anova_stops_in_one_tap_but_does_not_start_in_one() {
    // The spec flags start_cooking advanced (it runs an immersion heater), so
    // it stays on the typed-command path, which shows the reason first.
    let spec = spec("anova-precision-cooker.yaml");
    let actions = resolve_entity_actions(&spec, entity(&spec, "Sous Vide"));
    let command = |role: &str| {
        actions
            .iter()
            .find(|a| a.role == role)
            .and_then(|a| a.command_name)
    };
    assert_eq!(command("turn_on"), None);
    assert_eq!(command("turn_off"), Some("stop_cooking"));
}

#[test]
fn a_climate_entity_that_binds_no_power_gets_none_inferred() {
    // Hotwired's heated gear binds a heat level and an off. The level is
    // flagged advanced, so only the off is one tap, and nothing becomes "on".
    let spec = spec("hotwired-heated-gear.yaml");
    let roles: Vec<&str> = resolve_entity_actions(&spec, entity(&spec, "Heat Level"))
        .iter()
        .map(|a| a.role)
        .collect();
    assert_eq!(roles, ["turn_off"]);
}

// ── auth / auth_schemes ──────────────────────────────────────────────────

#[test]
fn sony_sends_whichever_credential_it_holds() {
    let spec = spec("sony-bravia.yaml");

    let psk = http::render_request(&spec, "get_power_status", &values(&[("psk", "0000")]))
        .expect("renders with the pre-shared key");
    assert_eq!(header(&psk, "X-Auth-PSK"), Some("0000"));
    assert_eq!(header(&psk, "Cookie"), None, "one scheme, not both");
    assert_eq!(header(&psk, "Content-Type"), Some("application/json"));

    let cookie = http::render_request(
        &spec,
        "get_power_status",
        &values(&[("auth_cookie", "abc123")]),
    )
    .expect("renders with the pairing cookie");
    assert_eq!(header(&cookie, "Cookie"), Some("auth=abc123"));
    assert_eq!(header(&cookie, "X-Auth-PSK"), None);

    // The spec lists psk first, so it is the one used when both are held.
    let both = http::render_request(
        &spec,
        "get_power_status",
        &values(&[("psk", "0000"), ("auth_cookie", "abc123")]),
    )
    .unwrap();
    assert_eq!(header(&both, "X-Auth-PSK"), Some("0000"));
    assert_eq!(header(&both, "Cookie"), None);
}

#[test]
fn an_authenticated_command_with_no_credential_is_not_sent_bare() {
    let spec = spec("sony-bravia.yaml");
    let err = http::render_request(&spec, "get_power_status", &values(&[])).unwrap_err();
    assert!(
        matches!(&err, ProtocolError::ParameterMissing(name) if name == "get_power_status.psk"),
        "got {err:?}"
    );
}

#[test]
fn a_credential_cannot_start_a_header_of_its_own() {
    let spec = spec("sony-bravia.yaml");
    let err = http::render_request(
        &spec,
        "get_power_status",
        &values(&[("psk", "0000\r\nX-Evil: 1")]),
    )
    .unwrap_err();
    assert!(
        matches!(err, ProtocolError::ParameterInvalid { .. }),
        "got {err:?}"
    );
}

#[test]
fn http_basic_carries_the_label_credentials() {
    let spec = spec("insteon-hub.yaml");
    let request = http::render_request(
        &spec,
        "light_on",
        &values(&[
            ("address", "1A2B3C"),
            ("level", "FF"),
            ("hub_username", "Clifford"),
            ("hub_password", "s3cret"),
        ]),
    )
    .expect("renders");
    // base64("Clifford:s3cret")
    assert_eq!(
        header(&request, "Authorization"),
        Some("Basic Q2xpZmZvcmQ6czNjcmV0")
    );

    let err = http::render_request(
        &spec,
        "light_on",
        &values(&[
            ("address", "1A2B3C"),
            ("level", "FF"),
            ("hub_username", "Clifford"),
        ]),
    )
    .unwrap_err();
    assert!(
        matches!(&err, ProtocolError::ParameterMissing(name) if name == "light_on.hub_password"),
        "got {err:?}"
    );
}

#[test]
fn a_scheme_of_published_constants_needs_nothing_stored() {
    // Livisi's token endpoint authenticates the CLIENT with two fixed,
    // published strings; the spec quotes the resulting header.
    let spec = spec("livisi-smarthome.yaml");
    let request =
        http::render_request(&spec, "get_token", &values(&[("password", "pw")])).expect("renders");
    assert_eq!(
        header(&request, "Authorization"),
        Some("Basic Y2xpZW50SWQ6Y2xpZW50UGFzcw==")
    );

    let status = http::render_request(&spec, "get_status", &values(&[("access_token", "tok")]))
        .expect("renders");
    assert_eq!(header(&status, "Authorization"), Some("Bearer tok"));
}

#[test]
fn what_a_scheme_needs_is_reported_as_a_credential() {
    let names = |file: &str| -> Vec<String> {
        required_credentials(&spec(file))
            .into_iter()
            .filter(|c| !c.needed_by.is_empty())
            .map(|c| c.name)
            .collect()
    };
    let sony = names("sony-bravia.yaml");
    assert!(sony.contains(&"psk".to_string()), "{sony:?}");
    // One of the two, not both: the spec's first choice is the one a person
    // can type. The cookie still authenticates a request when it is held.
    assert!(!sony.contains(&"auth_cookie".to_string()), "{sony:?}");
    let insteon = names("insteon-hub.yaml");
    assert!(insteon.contains(&"hub_password".to_string()), "{insteon:?}");
    let livisi = names("livisi-smarthome.yaml");
    assert!(livisi.contains(&"access_token".to_string()), "{livisi:?}");
}

// ── local_access ─────────────────────────────────────────────────────────

#[test]
fn local_access_crosses_the_ffi() {
    let aqara = DeviceSpecDto::from(&spec("aqara-hub.yaml"));
    assert_eq!(aqara.local_access_status.as_deref(), Some("none_known"));
    assert!(aqara
        .local_access_summary
        .as_deref()
        .is_some_and(|s| !s.is_empty() && !s.ends_with('\n')));

    let gocycle = DeviceSpecDto::from(&spec("gocycle-ebike.yaml"));
    assert!(
        gocycle.local_access_status.is_none()
            || gocycle.local_access_status.as_deref() == Some("native")
    );
}
