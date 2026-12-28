// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Bluetooth devices whose commands are text or a rewritten frame: the Anova
//! Mini, the Hunter NODE-BT, the Dohm Connect and the Sleepbuds' volume. Each
//! goes in through the bundled spec and out through the calls the app makes,
//! and the bytes are the specs' own vectors or worked out by hand from them.
//! Entities are found by the command they send, since their names are the
//! catalogue's to change.

use std::collections::HashMap;

use liberated_bread_core::api::device_api::{
    credentials_for_device, decode_value, encode_command, encode_entity_value,
    encode_entity_value_into, load_device_spec, spec_ble_handshake, EntityActionDto, EntityDto,
};
use liberated_bread_core::api::{dohm_api, hunter_api, hunter_api::HunterRequestKind};

const ANOVA: &str = "anova-precision-cooker-mini.yaml";
const HUNTER: &str = "hunter-node-bt.yaml";
const DOHM: &str = "yogasleep-dohm-connect.yaml";
const BOSE: &str = "bose-sleepbuds-ii.yaml";

const ANOVA_STATE: &str = "54e53c60-367a-4783-a5c1-b1770c54142b";
const HUNTER_REPLY: &str = "6e400003-b5a3-f393-e0a9-e50e24dcca9e";
const DOHM_CHANNEL: &str = "00005601-d102-11e1-9b23-00025b005aa5";
const BOSE_AUDIO: &str = "1cbd5f8f-6c18-4309-9354-703e7d42a74e";

fn spec(file: &str) -> String {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../vendor/protocol-specs/device-specs/devices")
        .join(file);
    std::fs::read_to_string(path).unwrap()
}

fn entities(yaml: &str) -> Vec<EntityDto> {
    load_device_spec(yaml.to_string()).unwrap().entities
}

/// The entity that sends `command`, and the action that does.
fn control(yaml: &str, command: &str) -> (EntityDto, EntityActionDto) {
    entities(yaml)
        .into_iter()
        .find_map(|entity| {
            let action = entity
                .actions
                .iter()
                .find(|a| a.command_name.as_deref() == Some(command))?
                .clone();
            Some((entity, action))
        })
        .unwrap_or_else(|| panic!("nothing draws {command}"))
}

fn send(yaml: &str, action: &EntityActionDto, values: &[(&str, f64)]) -> anyhow::Result<Vec<u8>> {
    let mut params: HashMap<String, f64> = action.fixed_params.clone();
    params.extend(values.iter().map(|(k, v)| (k.to_string(), *v)));
    encode_command(
        Some(yaml.to_string()),
        Some(action.service_uuid.clone()),
        action.characteristic_uuid.clone(),
        action.command_name.clone().unwrap(),
        params,
    )
}

/// `name=display` for every field a value decodes to.
fn read(yaml: &str, uuid: &str, bytes: &[u8]) -> anyhow::Result<Vec<String>> {
    Ok(
        decode_value(Some(yaml.to_string()), None, uuid.to_string(), bytes.into())?
            .into_iter()
            .map(|v| format!("{}={}", v.name, v.display))
            .collect(),
    )
}

fn base64(text: &str) -> Vec<u8> {
    use base64::Engine as _;
    base64::engine::general_purpose::STANDARD
        .encode(text)
        .into_bytes()
}

#[test]
fn the_cooker_takes_the_vendors_own_example_commands() {
    let yaml = spec(ANOVA);
    let (climate, _) = control(&yaml, "set_target_temperature");
    let write =
        encode_entity_value(yaml.clone(), climate.name, climate.entity_index, 65.0).unwrap();
    assert_eq!(write.bytes, b"eyJzZXRwb2ludCI6IDY1LjB9");

    let (_, stop) = control(&yaml, "stop_cooking");
    assert_eq!(
        send(&yaml, &stop, &[]).unwrap(),
        b"eyJjb21tYW5kIjogInN0b3AifQ=="
    );
    let (_, unit) = control(&yaml, "set_temperature_unit");
    assert_eq!(
        send(&yaml, &unit, &[(&unit.user_params[0], 0.0)]).unwrap(),
        b"eyJjb21tYW5kIjogImNoYW5nZVVuaXQiLCAicGF5bG9hZCI6IHsidGVtcGVyYXR1cmVVbml0IjogIkMifX0="
    );
    let (_, start) = control(&yaml, "start_cooking");
    assert_eq!(
        send(&yaml, &start, &[("setpoint", 65.0), ("timer", 3600.0)]).unwrap(),
        b"eyJjb21tYW5kIjogInN0YXJ0IiwgInBheWxvYWQiOiB7InNldHBvaW50IjogNjUuMCwgInRpbWVyIjogMzYwMCwgImNvb2thYmxlSWQiOiAicmVjaXBlMTIzIiwgImNvb2thYmxlVHlwZSI6ICJyZWNpcGUifX0="
    );
}

#[test]
fn a_target_keeps_its_tenth_and_nothing_that_is_no_number_goes_out() {
    let yaml = spec(ANOVA);
    let (climate, _) = control(&yaml, "set_target_temperature");
    let set = |value| {
        encode_entity_value(
            yaml.clone(),
            climate.name.clone(),
            climate.entity_index,
            value,
        )
        .map(|w| w.bytes)
    };
    assert_eq!(set(56.6).unwrap(), base64(r#"{"setpoint": 56.6}"#));
    assert!(set(f64::NAN).is_err());
    assert!(set(f64::INFINITY).is_err());
    let (_, start) = control(&yaml, "start_cooking");
    // The timer is the caller's to state.
    assert!(send(&yaml, &start, &[("setpoint", 65.0)]).is_err());
    assert!(send(&yaml, &start, &[("setpoint", 65.0), ("timer", -1.0)]).is_err());
}

#[test]
fn heat_is_asked_about_with_the_unit_and_stopping_is_not() {
    let yaml = spec(ANOVA);
    for command in ["set_target_temperature", "start_cooking"] {
        let ask = control(&yaml, command).1.ask_first.expect(command);
        assert_eq!(ask.read_characteristic_uuid.as_deref(), Some(ANOVA_STATE));
        assert!(ask.unit_field.is_some(), "{command}");
        assert!(ask.params.iter().any(|p| p.name == "setpoint"));
        // A setpoint or timer of 0 is still heat: it is asked about.
        assert!(ask.stop_when.is_none(), "{command}");
    }
    let unit = control(&yaml, "set_temperature_unit").1.ask_first.unwrap();
    assert_eq!(unit.require_value.as_deref(), Some("idle"));
    assert!(control(&yaml, "stop_cooking").1.ask_first.is_none());
    // The raw command list asks the same question.
    let commands: Vec<_> = load_device_spec(yaml)
        .unwrap()
        .services
        .into_iter()
        .flat_map(|s| s.characteristics)
        .flat_map(|c| c.commands)
        .collect();
    let asks = |name: &str| {
        let command = commands.iter().find(|c| c.name == name).unwrap();
        command.ask_first.is_some()
    };
    assert!(asks("start_cooking"));
    assert!(!asks("stop_cooking"));
}

#[test]
fn the_cookers_replies_say_only_what_they_hold() {
    let yaml = spec(ANOVA);
    let state = |text: &str| read(&yaml, ANOVA_STATE, &base64(text));
    assert_eq!(
        state(r#"{"state":"idle","temperatureUnit":"F","currentTemperature":77.5}"#).unwrap(),
        [
            "state=idle",
            "temperature_unit=1",
            "current_temperature=77.5"
        ]
    );
    // Neither an absent unit nor an absent temperature is a default.
    assert_eq!(
        state(r#"{"state":"preheating"}"#).unwrap(),
        ["state=preheating"]
    );
    assert_eq!(
        state(r#"{"error":"Invalid temperature value","code":"INVALID_TEMP"}"#).unwrap(),
        ["state=Invalid temperature value (INVALID_TEMP)"]
    );
    assert!(read(&yaml, ANOVA_STATE, b"{\"state\":\"idle\"}").is_err());
    assert!(state("[]").is_err());

    let info = "153c9432-7c83-4b88-9252-7588229d5473";
    let reply = base64(r#"{"firmwareVersion":"0.0.1","serialNumber":"invented"}"#);
    assert_eq!(
        read(&yaml, info, &reply).unwrap(),
        ["firmware_version=0.0.1"]
    );
}

#[test]
fn watering_is_bounded_and_asked_about() {
    let yaml = spec(HUNTER);
    let (_, start) = control(&yaml, "start_station_1");
    let ask = start.ask_first.clone().unwrap();
    let seconds = &ask.params[0];
    assert_eq!(ask.params.len(), 1, "the PIN is not asked for here");
    assert_eq!((seconds.min, seconds.max), (Some(1.0), Some(300.0)));
    assert_eq!(seconds.default, Some(60.0));
    assert_eq!(
        send(&yaml, &start, &[("seconds", 60.0)]).unwrap(),
        br#"{"Manual":{"StationNumber":1,"RunTime":60}}"#
    );
    assert!(send(&yaml, &start, &[("seconds", 301.0)]).is_err());
    assert!(send(&yaml, &start, &[("seconds", 0.0)]).is_err());

    let (_, stop) = control(&yaml, "stop_all");
    assert!(stop.ask_first.is_none());
    assert_eq!(
        send(&yaml, &stop, &[]).unwrap(),
        br#"{"Manual":{"StopAll":true}}"#
    );
    // The PIN is asked for once, by the credentials card.
    let credentials = credentials_for_device(yaml).unwrap();
    let pin = credentials.iter().find(|c| c.name == "pin").unwrap();
    assert!(pin.must_be_asked_for);
}

#[test]
fn a_controllers_readings_are_polled_and_decoded() {
    let yaml = spec(HUNTER);
    let reading = |field: &str| {
        entities(&yaml)
            .into_iter()
            .find(|e| e.value_field.as_deref() == Some(field))
            .unwrap()
    };
    for (field, request) in [
        ("Sensor.Battery", &br#"{"Read":"All"}"#[..]),
        ("State.ControllerState", br#"{"Read":"Section_State"}"#),
    ] {
        let entity = reading(field);
        assert_eq!(entity.state_characteristic.as_deref(), Some(HUNTER_REPLY));
        assert_eq!(send(&yaml, &entity.poll.unwrap(), &[]).unwrap(), request);
    }
    let decode = |text: &str| read(&yaml, HUNTER_REPLY, text.as_bytes());
    assert_eq!(
        decode(r#"{"Sensor":{"Battery":88,"MoistureSensor":3}}"#).unwrap(),
        ["Sensor.Battery=88"]
    );
    assert!(decode(r#"{"Status":0}"#).unwrap().is_empty());
    assert!(decode("").unwrap().is_empty());
    assert!(decode("[1]").is_err());
    // The session layer does the subscribing.
    assert!(spec_ble_handshake(yaml).unwrap().steps.is_empty());
}

#[test]
fn only_the_requests_this_app_sends_are_requests() {
    let kind = |body: &str| hunter_api::hunter_request_kind(body.into());
    assert_eq!(kind(r#"{"Read":"All"}"#), Some(HunterRequestKind::Read));
    assert_eq!(
        kind(r#"{"Manual":{"StopAll":true}}"#),
        Some(HunterRequestKind::Stop)
    );
    assert_eq!(
        kind(r#"{"Manual":{"StationNumber":2,"RunTime":300}}"#),
        Some(HunterRequestKind::Start)
    );
    for refused in [
        r#"{"Manual":{"StationNumber":2,"RunTime":301}}"#,
        r#"{"Manual":{"ProgramLetter":"A"}}"#,
        r#"{"HunterCustom":{"FactoryReset":true}}"#,
        r#"{"Read":"All","Manual":{"StopAll":true}}"#,
        "hello",
    ] {
        assert_eq!(kind(refused), None, "{refused}");
    }
    let accepts = |kind, reply: &str| hunter_api::hunter_reply_accepts(kind, reply.into());
    use HunterRequestKind::{Read, Start};
    assert_eq!(accepts(Start, r#"{"Status":0}"#).unwrap(), Some(true));
    assert_eq!(accepts(Start, r#"{"Status":7}"#).unwrap(), Some(false));
    assert_eq!(accepts(Start, r#"{"State":{}}"#).unwrap(), None);
    assert_eq!(accepts(Read, r#"{"Status":0}"#).unwrap(), None);
    assert_eq!(accepts(Read, r#"{"State":{}}"#).unwrap(), Some(true));
    assert!(accepts(Read, "{").is_err());
}

#[test]
fn the_pin_exchange_is_the_specs() {
    let answer = |pin: &str, challenge: [u8; 6]| {
        hunter_api::hunter_login_response(pin.into(), challenge.into())
    };
    assert_eq!(
        hunter_api::hunter_login_request(),
        [0xad, 0, 0, 0, 0, 0],
        "type 1"
    );
    let challenge = [0xae, 0, 0x98, 0xbe, 0, 0];
    assert_eq!(
        answer("0000", challenge).unwrap().unwrap(),
        [0xaf, 0, 0x98, 0xbe, 0x98, 0xbe]
    );
    assert_eq!(
        answer("1234", challenge).unwrap().unwrap(),
        [0xaf, 0, 0x98, 0xbe, 0x4a, 0xba]
    );
    // Challenge 0x01ad answered by PIN 1 holds an ac, which would arrive as 0.
    assert_eq!(answer("0001", [0xae, 0, 0x01, 0xad, 0, 0]).unwrap(), None);
    // A challenge byte that arrives as 0 may have been either.
    assert_eq!(answer("1234", [0xae, 0, 0, 0xbe, 0, 0]).unwrap(), None);
    // Not a challenge, not six bytes, not a PIN.
    assert!(answer("1234", [0xa8, 0, 0x98, 0xbe, 0, 0]).is_err());
    assert!(hunter_api::hunter_login_response("1234".into(), vec![0xae]).is_err());
    for pin in ["123", "12345", "12a4", "+123"] {
        let error = answer(pin, challenge).unwrap_err().to_string();
        assert!(!error.contains(pin));
    }
    assert!(hunter_api::hunter_login_accepted(vec![0xa8, 0, 0, 0, 0, 0]).unwrap());
    assert!(!hunter_api::hunter_login_accepted(vec![0xa8, 0xad, 0, 0, 0, 0]).unwrap());
    assert!(hunter_api::hunter_login_accepted(vec![0xae, 0, 0, 0, 0, 0]).is_err());
}

#[test]
fn the_noise_machine_takes_the_specs_example_lines() {
    let yaml = spec(DOHM);
    let addressed = |bytes: Vec<u8>| {
        String::from_utf8(dohm_api::dohm_addressed(bytes, "00532A".into())).unwrap()
    };
    let (power, on) = control(&yaml, "power_on");
    let (_, off) = control(&yaml, "power_off");
    let off = send(&yaml, &off, &[]).unwrap();
    assert!(dohm_api::dohm_is_off(off.clone()));
    assert_eq!(addressed(off), "M,00532A,0$");
    let on = send(&yaml, &on, &[]).unwrap();
    assert!(!dohm_api::dohm_is_off(on.clone()));
    assert_eq!(addressed(on), "M,00532A,1$");
    let poll = send(&yaml, &power.poll.unwrap(), &[]).unwrap();
    assert_eq!(addressed(poll), "m,00532A$");

    let (speed, _) = control(&yaml, "set_speed");
    let poll = send(&yaml, speed.poll.as_ref().unwrap(), &[]).unwrap();
    assert_eq!(addressed(poll), "s,00532A$");
    let set = |value| {
        encode_entity_value(yaml.clone(), speed.name.clone(), speed.entity_index, value)
            .map(|w| addressed(w.bytes))
    };
    assert_eq!(set(3.0).unwrap(), "S,00532A,3$");
    assert_eq!(set(10.0).unwrap(), "S,00532A,10$");
    assert!(set(0.0).is_err(), "nobody knows what 0 does");
    assert!(set(11.0).is_err());
}

#[test]
fn the_noise_machines_replies_are_told_apart() {
    let yaml = spec(DOHM);
    let decode = |reply: &str| read(&yaml, DOHM_CHANNEL, reply.as_bytes()).unwrap();
    assert_eq!(decode("M,1$"), ["power=1"]);
    assert_eq!(decode("S,03$"), ["speed=3"]);
    for silent in ["OK$", "I,00532A$", "P,1,2030,0730,7F,02$", "M,2$", "S,$"] {
        assert!(decode(silent).is_empty(), "{silent}");
    }
    let id = |reply: &str| dohm_api::dohm_device_id(reply.into());
    assert_eq!(id("I,00532A$").as_deref(), Some("00532A"));
    assert_eq!(id("I,00,2A$"), None);
    assert_eq!(id("OK$"), None);
    let answers = |sent: &str, reply: &str| dohm_api::dohm_answers(sent.into(), reply.into());
    assert_eq!(answers("M,00532A,1$", "OK$"), Some(true));
    assert_eq!(answers("S,00532A,11$", "Failed 03$"), Some(false));
    assert_eq!(answers("m,00532A$", "M,1$"), Some(true));
    assert_eq!(answers("m,00532A$", "S,03$"), None);
    assert_eq!(answers("M,00532A,1$", "M,1$"), None, "a late report");
    assert_eq!(answers("m,00532A$", "m,00532A$"), Some(false), "an echo");
}

#[test]
fn a_volume_changes_one_byte_of_the_frame_that_is_there() {
    let yaml = spec(BOSE);
    let (volume, action) = control(&yaml, "set_volume");
    assert_eq!(action.current_from.as_deref(), Some(BOSE_AUDIO));
    let set = |value, current: &[u8]| {
        encode_entity_value_into(
            yaml.clone(),
            volume.name.clone(),
            volume.entity_index,
            value,
            current.to_vec(),
        )
        .map(|w| w.bytes)
    };
    // The spec's example frame, with a timer running and a fade.
    let playing = [0x01, 0x32, 0x4f, 0x7b, 0x10, 0x0e, 0x84, 0x03, 5, 0, 6, 0];
    let mut quieter = playing;
    quieter[1] = 20;
    assert_eq!(set(20.0, &playing).unwrap(), quieter);
    // A stopped bud is not started by it.
    let stopped = [0, 0, 0xa0, 0xff, 0, 0, 0, 0, 0, 0, 0, 0];
    assert_eq!(set(20.0, &stopped).unwrap()[0], 0);
    assert!(set(101.0, &playing).is_err());
    assert!(set(20.0, &playing[..8]).is_err(), "an older frame");
    assert!(
        encode_entity_value(yaml.clone(), volume.name.clone(), volume.entity_index, 20.0).is_err(),
        "the frame was not read"
    );
}
