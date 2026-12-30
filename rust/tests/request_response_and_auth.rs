// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Things the catalogue declares that this crate used to parse and never
//! act on, held against the vendored specs that declare them:
//!
//! - a reading that has to be ASKED for (`commands: {poll: ...}` on a BLE
//!   sensor, or a BLE entity's `state_command`), as rules every spec in the
//!   catalogue is swept for. Which devices are polled, and with which
//!   command, is their specs' business and moves with a refresh; the
//!   resolver's rules are pinned on inline specs in `spec/bindings.rs`;
//! - a command's `auth:` and the spec's `auth_schemes:`.
//!
//! Plus `local_access`, which only has to cross the FFI.
//!
//! None of this has been run against hardware.

mod common;

use common::{vendored_spec, vendored_yaml_paths};
use std::collections::BTreeMap;

use liberated_bread_core::api::device_api::DeviceSpecDto;
use liberated_bread_core::codec::types::unsupported_write_kind;
use liberated_bread_core::error::ProtocolError;
use liberated_bread_core::protocol::{http, readonly, soap};
use liberated_bread_core::spec::bindings::{resolve_entity_actions, resolve_state_poll, POLL_ROLE};
use liberated_bread_core::spec::credentials::required_credentials;
use liberated_bread_core::spec::parser::parse_device_spec;
use liberated_bread_core::spec::types::DeviceSpec;

/// Every bundled spec that parses, with its file name. One that does not is
/// `vendored_assets.rs`'s to report.
fn catalogue() -> Vec<(String, DeviceSpec)> {
    vendored_yaml_paths()
        .into_iter()
        .filter_map(|path| {
            let file = path.file_name()?.to_string_lossy().into_owned();
            let spec = parse_device_spec(&std::fs::read_to_string(&path).ok()?).ok()?;
            Some((file, spec))
        })
        .collect()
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
fn a_poll_is_never_offered_as_a_control() {
    let mut polled = 0;
    for (file, spec) in catalogue() {
        for entity in &spec.entities {
            assert!(
                resolve_entity_actions(&spec, entity)
                    .iter()
                    .all(|a| a.role != POLL_ROLE),
                "{file}: {} offers its poll as an action",
                entity.name
            );
            polled += usize::from(resolve_state_poll(&spec, entity).is_some());
        }
        // And across the FFI: beside the entity, never among its actions,
        // and only where the reply it asks for can be decoded.
        for entity in DeviceSpecDto::from(&spec).entities {
            assert!(
                entity.actions.iter().all(|a| a.role != POLL_ROLE),
                "{file}: {} lists its poll as an action",
                entity.name
            );
            assert!(
                entity.poll.is_none() || entity.has_format,
                "{file}: {} asks for a reply nothing can read",
                entity.name
            );
        }
    }
    assert!(polled > 0, "no reading in the catalogue is polled any more");
}

#[test]
fn a_read_only_handler_s_spec_resolves_no_poll() {
    // Such a handler's own module is the only thing allowed to write to its
    // device (InMotion binds `poll:` on twenty-odd readings of a wheel).
    // Which specs those are is the registry's to say, not a list here.
    let mut read_only = 0;
    for (file, spec) in catalogue() {
        if !readonly::is_read_only(&spec) {
            continue;
        }
        read_only += 1;
        for entity in &spec.entities {
            assert!(
                resolve_state_poll(&spec, entity).is_none(),
                "{file}: {} resolved a poll under a read-only handler",
                entity.name
            );
        }
    }
    assert!(
        read_only > 0,
        "no vendored spec is under a read-only handler"
    );
}

#[test]
fn a_poll_whose_frame_needs_a_handler_stays_unsent() {
    // A poll goes out unattended, as bare bytes. So whatever resolves is a
    // fixed command the encoder's own gate lets onto its characteristic:
    // Tuya BLE is an encrypted session and bhyve an envelope, both bind
    // polls, and neither may be written that way.
    for (file, spec) in catalogue() {
        for entity in &spec.entities {
            let Some(poll) = resolve_state_poll(&spec, entity) else {
                continue;
            };
            let name = poll.command_name.expect("a poll names its command");
            let command = &poll.characteristic.commands.as_ref().expect("commands")[name];
            assert!(
                command.value.is_some() || command.payload_bytes().is_some(),
                "{file}: {name} is polled and is not a fixed frame"
            );
            assert!(
                !command.advanced,
                "{file}: {name} is polled and wants confirming"
            );
            assert_eq!(
                unsupported_write_kind(poll.characteristic, command),
                None,
                "{file}: {name} is polled and cannot be written bare"
            );
        }
    }
}

// ── auth / auth_schemes ──────────────────────────────────────────────────

#[test]
fn sony_sends_whichever_credential_it_holds() {
    let spec = vendored_spec("sony-bravia.yaml");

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
    let spec = vendored_spec("sony-bravia.yaml");
    let err = http::render_request(&spec, "get_power_status", &values(&[])).unwrap_err();
    assert!(
        matches!(&err, ProtocolError::ParameterMissing(name) if name == "get_power_status.psk"),
        "got {err:?}"
    );
}

#[test]
fn a_credential_cannot_start_a_header_of_its_own() {
    let spec = vendored_spec("sony-bravia.yaml");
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
    let spec = vendored_spec("insteon-hub.yaml");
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
    let spec = vendored_spec("livisi-smarthome.yaml");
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
        required_credentials(&vendored_spec(file))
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

/// A device whose SOAP actions want a key, and one whose do not.
const KEYED_SOAP: &str = r#"
device:
  name: "Keyed SOAP TV"
  manufacturer: "Test"
  manufacturer_status: "active"
  category: "tv"
  protocol: "wifi"
  transport: "soap"
auth_schemes:
  key: {type: header, headers: {X-Key: "{typed_key}"}, description: "Set on the TV."}
  cookie: {type: header, headers: {Cookie: "auth={auth_cookie}"}}
commands:
  press:
    transport: "soap"
    service: "urn:test:service:Keys:1"
    action: "SendKey"
    arguments: {Code: "AAA="}
    auth: [key, cookie]
  open:
    transport: "soap"
    service: "urn:test:service:Keys:1"
    action: "Open"
entities: []
"#;

#[test]
fn a_soap_action_carries_the_credential_it_declares() {
    let spec = parse_device_spec(KEYED_SOAP).expect("parses");
    let headers = |command: &str, held: &[(&str, &str)]| {
        soap::render_request(&spec, command, &values(held))
            .expect("renders")
            .headers
    };
    let pair = |name: &str, value: &str| vec![(name.to_string(), value.to_string())];
    let both = [("typed_key", "0000"), ("auth_cookie", "abc")];
    assert_eq!(headers("press", &both), pair("X-Key", "0000"));
    assert_eq!(headers("press", &both[1..]), pair("Cookie", "auth=abc"));
    // A set that asks for no key takes the bare request.
    assert_eq!(headers("press", &[]), vec![]);
    assert_eq!(headers("open", &both), vec![]);
    assert!(soap::render_request(&spec, "press", &values(&[("typed_key", "a\r\nX: 1")])).is_err());

    let asked = required_credentials(&spec);
    assert_eq!(asked.len(), 1);
    assert_eq!(asked[0].name, "typed_key");
    assert!(asked[0].must_be_asked_for());
}

// ── local_access ─────────────────────────────────────────────────────────

#[test]
fn local_access_crosses_the_ffi() {
    let aqara = DeviceSpecDto::from(&vendored_spec("aqara-hub.yaml"));
    assert_eq!(aqara.local_access_status.as_deref(), Some("none_known"));
    assert!(aqara
        .local_access_summary
        .as_deref()
        .is_some_and(|s| !s.is_empty() && !s.ends_with('\n')));

    let gocycle = DeviceSpecDto::from(&vendored_spec("gocycle-ebike.yaml"));
    assert!(
        gocycle.local_access_status.is_none()
            || gocycle.local_access_status.as_deref() == Some("native")
    );
}
