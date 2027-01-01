// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

use super::*;
use crate::spec::parser::parse_device_spec;
use crate::test_fixtures::{hex as hex_bytes, vendored_yaml, vendored_yaml_edited};

fn read(yaml: &str, name: &str) -> Result<ClassicSpec, String> {
    ClassicSpec::read(&parse_device_spec(yaml).unwrap(), yaml, name)
}

fn device(serial: &str, rest: &str) -> String {
    format!(
        r#"
device:
  name: "Box"
  manufacturer: "Test"
  manufacturer_status: active
  protocol: bluetooth_classic
  transport: rfcomm
  variants:
    - {{ model: "One", identification: {{ local_name_prefix: "BOX1" }} }}
    - {{ model: "Two", identification: {{ local_name_prefix: "BOX2" }} }}
bluetooth_classic:
  profiles:
    - {{ profile: a2dp, role: audio }}
    - {{ profile: vendor, uuid: "0EF0F502-0000-0000-0000-000000000001", role: control, secure: true, variants: ["One"] }}
    - {{ profile: spp, uuid: "{SPP_UUID}", channel: 4, role: control, secure: false, variants: ["Two"] }}
  serial:
{serial}
{rest}
"#
    )
}

const PLAIN: &str = r#"
    correlation: prefix
    inter_write_delay_ms: 50
    framing:
      length_prefix: false
      rx_start_bytes: ["26", "40"]
    unsolicited:
      - name: low_battery
        prefix: "?? 47 02"
        length: 4
        format: [{ offset: 3, length: 1, name: low, type: uint8 }]
"#;

const COMMANDS: &str = r#"
initialization:
  - { command: serial, expect_response: true, delay_ms: 100 }
commands:
  serial:
    description: "Serial"
    value: [0x23, 0x47, 0x04, 0x00]
    response:
      prefix: "26 47 04"
      length: 6
      format: [{ offset: 3, length: 3, name: number, type: string }]
  ring:
    description: "Ring"
    value: [0x23, 0x47, 0x05, 0x00]
    response:
      prefix: "26 47 05"
      length: 5
      format:
        - { offset: 3, length: 1, name: tone, type: uint8, values: { 1: "Bell" } }
        - { offset: 4, length: 1, name: volume, type: uint8 }
  names:
    description: "No stated length"
    value: [0x23, 0x47, 0x09, 0x00]
    response: { prefix: "26 47 09" }
  set_tone:
    description: "Tone"
    template: [0x23, 0x53, 0x05, "{tone}", "{volume}"]
    parameters:
      tone: { type: uint8, min: 1, max: 3 }
      volume: { type: uint8, source: "state:ring.volume" }
    response: { expected: unknown }
  wipe:
    description: "Wipe"
    value: [0x23, 0x53, 0x07, 0x01]
    advanced: true
    response: { expected: false }
  upload:
    description: "Upload"
    template: [0x23, "{image}"]
    parameters: { image: { type: bytes } }
  only_two:
    description: "Two's"
    value: [0x23, 0x53, 0x15, 0x00]
entities:
  - platform: select
    name: Tone
    state_command: ring
    state_field: ring.tone
    state_mapping: { options: { "1": "Bell", "2": "Chime" } }
    commands: { select_option: set_tone }
  - { platform: button, name: Wipe, commands: { press: wipe } }
  - { platform: button, name: Two, variants: ["Two"], commands: { press: only_two } }
"#;

fn frames(got: Vec<Frame>) -> Vec<(Vec<u8>, String)> {
    got.into_iter()
        .map(|f| (f.bytes, f.names.join(",")))
        .collect()
}

#[test]
fn a_spec_reads_into_a_plan_for_the_model_in_front_of_us() {
    let one = read(&device(PLAIN, COMMANDS), "BOX1").unwrap();
    assert_eq!(
        one.endpoints,
        [Endpoint {
            service_uuid: Some("0ef0f502-0000-0000-0000-000000000001".into()),
            channel: None,
            secure: true
        }]
    );
    assert_eq!(one.write_delay_ms, 50);
    assert!(!one.wake_required);
    assert_eq!(
        one.handshake,
        [Step {
            command: "serial".into(),
            expect_response: true,
            delay_ms: 100
        }]
    );
    // What only the other model's entity sends is gone, and so is its card.
    assert!(one.commands.iter().all(|c| c.name != "only_two"));
    // The wipe is asked about first, so no card sends it.
    let cards: Vec<_> = one.entities.iter().map(|e| e.name.as_str()).collect();
    assert_eq!(cards, ["Tone"]);
    let action = &one.entities[0].actions[0];
    assert_eq!(action.value_parameter.as_deref(), Some("tone"));
    let command = |name: &str| one.commands.iter().find(|c| c.name == name).unwrap();
    assert_eq!(command("set_tone").read_back[0].field, "volume");
    assert_eq!(command("set_tone").reply, Reply::Unknown);
    assert_eq!(command("wipe").reply, Reply::Silent);
    assert!(command("upload").unsupported.is_some());

    // A name that is neither model's keeps everything.
    let unknown = read(&device(PLAIN, COMMANDS), "Something").unwrap();
    assert_eq!(unknown.endpoints.len(), 2);
    assert!(unknown.commands.iter().any(|c| c.name == "only_two"));
}

#[test]
fn a_value_read_back_must_be_supplied_not_guessed() {
    let spec = read(&device(PLAIN, COMMANDS), "BOX1").unwrap();
    let mut params = HashMap::from([("tone".to_string(), 2.0)]);
    assert!(spec.encode("set_tone", &params).is_err());
    params.insert("volume".into(), 1.0);
    assert_eq!(
        spec.encode("set_tone", &params).unwrap(),
        [0x23, 0x53, 5, 2, 1]
    );
}

#[test]
fn frames_split_across_reads_and_glued_together_come_out_whole() {
    let mut s = read(&device(PLAIN, COMMANDS), "BOX1").unwrap().splitter();
    assert!(s.receive(&[0x26]).is_empty());
    assert!(s.receive(&[0x47, 0x04, b'a', b'b']).is_empty());
    let got = s.receive(&[b'c', 0x40, 0x47, 0x02, 0xA2, 0x26, 0x47, 0x05, 1]);
    assert_eq!(
        frames(got),
        [
            (vec![0x26, 0x47, 4, b'a', b'b', b'c'], "serial".into()),
            (vec![0x40, 0x47, 2, 0xA2], "low_battery".into()),
        ]
    );
    assert_eq!(frames(s.receive(&[0]))[0].1, "ring");
}

#[test]
fn an_undocumented_answer_does_not_cost_the_reply_behind_it() {
    let mut s = read(&device(PLAIN, COMMANDS), "BOX1").unwrap().splitter();
    let got = s.receive(&[0x26, 0x53, 0x05, 1, 0x26, 0x47, 0x05, 1, 0]);
    assert_eq!(
        frames(got),
        [
            (vec![0x26, 0x53, 5, 1], String::new()),
            (vec![0x26, 0x47, 5, 1, 0], "ring".into()),
        ]
    );
}

#[test]
fn a_reply_of_no_stated_length_ends_when_the_line_goes_quiet() {
    let mut s = read(&device(PLAIN, COMMANDS), "BOX1").unwrap().splitter();
    assert!(s.receive(&[0x26, 0x47, 0x09, 7]).is_empty());
    assert!(s.receive(&[8]).is_empty());
    assert_eq!(
        frames(s.idle()),
        [(vec![0x26, 0x47, 9, 7, 8], "names".into())]
    );
    // Half a frame that will never be finished is not passed off as one.
    assert!(s.receive(&[0x26, 0x47, 0x05]).is_empty());
    assert_eq!(frames(s.idle())[0].1, "");
}

#[test]
fn a_length_field_ends_frames_and_a_nonsense_one_is_skipped() {
    let serial = r#"
    framing:
      length_prefix: true
      length_offset: 1
      length_size: 2
      length_endianness: big
      length_adjust: 3
      max_frame_bytes: 64
      rx_start_bytes: ["aa"]
"#;
    let rest = r#"
commands:
  ask: { description: "Ask", value: [1], response: { prefix: "aa ?? ?? 09" } }
"#;
    let mut s = read(&device(serial, rest), "x").unwrap().splitter();
    let got = s.receive(&[
        0x00, 0xaa, 0xff, 0xff, 0xaa, 0, 2, 9, 1, 0xaa, 0, 1, 7, 0xaa, 0,
    ]);
    assert_eq!(
        frames(got),
        [
            (vec![0, 0xaa, 0xff, 0xff], String::new()),
            (vec![0xaa, 0, 2, 9, 1], "ask".into()),
            (vec![0xaa, 0, 1, 7], String::new()),
        ]
    );
    // The two bytes held back were the start of the shortest frame there is.
    assert_eq!(
        frames(s.receive(&[0, 0xaa])),
        [(vec![0xaa, 0, 0], String::new())]
    );
}

#[test]
fn arbitrary_bytes_never_stall_or_grow_the_buffer() {
    let mut s = read(&device(PLAIN, COMMANDS), "BOX1").unwrap().splitter();
    let mut seed = 7u32;
    let mut out = 0;
    let mut fed = 0;
    for _ in 0..2_000 {
        seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
        let chunk = seed.to_be_bytes();
        fed += chunk.len();
        out += s
            .receive(&chunk)
            .iter()
            .map(|f| f.bytes.len())
            .sum::<usize>();
    }
    out += s.idle().iter().map(|f| f.bytes.len()).sum::<usize>();
    out += s.idle().iter().map(|f| f.bytes.len()).sum::<usize>();
    assert_eq!(out, fed);
}

#[test]
fn what_the_engine_would_get_wrong_is_refused() {
    let prose = "initialization: [{ description: 'Prove yourself' }]";
    let commands = "commands: { go: { description: Go, value: [1] } }";
    let refused = |serial: &str, rest: &str| read(&device(serial, rest), "x").unwrap_err();
    assert!(refused(PLAIN, &format!("{prose}\n{commands}")).contains("handshake"));
    let stuffed = r#"
    framing: { rx_start_bytes: ["7f"] }
    unsolicited: [{ name: shot, prefix: "83 21" }]
"#;
    assert!(refused(stuffed, commands).contains("wrapped"));
    assert!(refused("    encoding: binary", "").contains("no command"));
    assert!(refused(PLAIN, &format!("protocol_handler: own\n{commands}")).contains("handler"));
}

#[test]
fn what_the_spec_wants_confirmed_is_never_sent_unasked() {
    // A handshake goes out on connecting, with nobody asked.
    let wiping = COMMANDS.replace("{ command: serial,", "{ command: wipe,");
    assert!(read(&device(PLAIN, &wiping), "BOX1")
        .unwrap_err()
        .contains("handshake"));
    // A refresh asks every entity's state command, with nobody asked.
    let asking = COMMANDS.replace("    state_command: ring\n", "    state_command: wipe\n");
    let spec = read(&device(PLAIN, &asking), "BOX1").unwrap();
    let tone = spec.entities.iter().find(|e| e.name == "Tone").unwrap();
    assert_eq!(tone.state_command, None);
    assert_eq!(tone.field.as_deref(), Some("tone"));
    let plain = read(&device(PLAIN, COMMANDS), "BOX1").unwrap();
    assert_eq!(plain.entities[0].state_command.as_deref(), Some("ring"));
}

#[test]
fn an_a170_is_driven_over_its_insecure_serial_port() {
    let yaml = vendored_yaml("quin-pillcalendar.yaml");
    let parsed = parse_device_spec(&yaml).unwrap();
    assert!(found_over_ble(&parsed));
    let spec = ClassicSpec::read(&parsed, &yaml, "A170").unwrap();
    assert_eq!(spec.endpoints.len(), 1);
    assert_eq!(spec.endpoints[0].service_uuid.as_deref(), Some(SPP_UUID));
    assert!(!spec.endpoints[0].secure);
    assert!(spec.wake_required);
    assert!(spec.commands.iter().all(|c| c.name != "set_horn_volume"));

    // The spec's own worked example of a clock.
    let clock = [
        ("year", 26.0),
        ("month", 9.0),
        ("day", 27.0),
        ("hour", 14.0),
        ("minute", 5.0),
        ("second", 9.0),
    ]
    .map(|(k, v)| (k.to_string(), v));
    assert_eq!(
        spec.encode("set_clock", &HashMap::from(clock)).unwrap(),
        [0x23, 0x53, 0x01, 0x1A, 0x09, 0x1B, 0x0E, 0x05, 0x09]
    );
    let mut s = spec.splitter();
    let got = s.receive(&[0x26, 0x47, 0x08, 0, 0, 0x5A]);
    assert_eq!(got[0].names, ["query_battery"]);
    let values = spec.decode_value("query_battery", &got[0].bytes).unwrap();
    assert_eq!(values.get("battery").unwrap().as_int(), Some(90));
}

#[test]
fn an_elm327_answers_in_text_up_to_its_prompt() {
    let yaml = vendored_yaml("obd2-bluetooth-adapter.yaml");
    let parsed = parse_device_spec(&yaml).unwrap();
    // Its Low Energy relatives are driven over GATT.
    assert!(!found_over_ble(&parsed));
    let spec = ClassicSpec::read(&parsed, &yaml, "OBDII").unwrap();
    assert_eq!(spec.encode("reset", &HashMap::new()).unwrap(), b"ATZ\r");
    // What it asks the car is the spec's, and only what needs no header set.
    assert_eq!(spec.encode("read_vin", &HashMap::new()).unwrap(), b"0902\r");
    assert!(spec.encode("read_vin_uds", &HashMap::new()).is_err());
    let mut s = spec.splitter();
    assert!(s.receive(b"ATZ\r\r\rELM327 ").is_empty());
    assert!(s.idle().is_empty());
    let got = s.receive(b"v1.5\r\r>");
    assert!(got[0].text);
    assert_eq!(got[0].bytes, b"ATZ\r\r\rELM327 v1.5\r\r");
}

#[test]
fn every_obd_adapter_asks_the_car_the_same_way() {
    let yaml = vendored_yaml("obdlink-mx-plus.yaml");
    let spec = read(&yaml, "OBDLink MX+ 1").unwrap();
    assert_eq!(spec.encode("read_vin", &HashMap::new()).unwrap(), b"0902\r");
    let vin = spec.commands.iter().find(|c| c.name == "read_vin").unwrap();
    assert_eq!(vin.reply, Reply::Text);
    // Its own protocol is Classic, and its commands still come from the
    // characteristic its serial stream points at.
    let parsed = parse_device_spec(&yaml).unwrap();
    assert_eq!(
        parsed.device.protocol,
        Protocol::Other("bluetooth_classic".into())
    );
    assert_eq!(spec.encode("reset", &HashMap::new()).unwrap(), b"ATZ\r");
}

fn pill_box(name: &str) -> ClassicSpec {
    read(&vendored_yaml("quin-pillcalendar.yaml"), name).unwrap()
}

#[test]
fn alarms_fill_every_slot_as_the_vendors_app_does() {
    let spec = pill_box("A170");
    let bytes = |wanted: &[Alarm]| -> Vec<Vec<u8>> {
        spec.alarm_writes(wanted)
            .unwrap()
            .iter()
            .map(|(command, values)| spec.encode(command, values).unwrap())
            .collect()
    };
    let evening = Alarm {
        weekdays: [true; 7],
        year: 2026,
        month: 9,
        day: 27,
        hour: 20,
        minute: 0,
    };
    let once = Alarm {
        weekdays: [false; 7],
        month: 10,
        day: 3,
        hour: 12,
        minute: 15,
        ..evening
    };
    let sent = bytes(&[once, evening]);
    assert_eq!(sent.len(), 7);
    // The spec's own vectors, but for the slot number.
    assert_eq!(sent[0], hex_bytes("23 53 03 01 01 00 1A 0A 03 0C 0F 00"));
    assert_eq!(sent[1], hex_bytes("23 53 03 02 01 01 1A 09 1B 14 00 00"));
    assert_eq!(sent[6], hex_bytes("23 53 03 07 00 00 01 01 01 01 01 00"));
    assert_eq!(bytes(&[])[0][3..5], [1, 0]);

    assert!(spec.alarm_writes(&[evening; 8]).is_err());
    let nonsense = Alarm {
        hour: 24,
        ..evening
    };
    assert!(spec.alarm_writes(&[nonsense]).is_err());
}

#[test]
fn alarms_ring_on_chosen_days_where_the_model_takes_them() {
    // Monday first.
    let alarm = |days: [u8; 7], hour, minute| Alarm {
        weekdays: days.map(|d| d == 1),
        year: 2026,
        month: 9,
        day: 27,
        hour,
        minute,
    };
    let first = |wanted| {
        let spec = pill_box("A170");
        let (command, values) = &spec.alarm_writes(&[wanted]).unwrap()[0];
        spec.encode(command, values).unwrap()
    };
    // The spec's own vectors, but for the slot number.
    assert_eq!(
        first(alarm([1, 0, 1, 0, 1, 0, 0], 8, 30)),
        hex_bytes("23 53 03 01 01 2A 1A 09 1B 08 1E 00")
    );
    assert_eq!(
        first(alarm([0, 0, 0, 0, 0, 1, 1], 7, 45)),
        hex_bytes("23 53 03 01 01 C0 1A 09 1B 07 2D 00")
    );
    let one_day = |i: usize| first(alarm(std::array::from_fn(|d| u8::from(d == i)), 8, 0))[5];
    assert_eq!(
        std::array::from_fn(one_day),
        [0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80]
    );

    // An A1310 rings every day or not at all.
    for (name, takes) in [("A170", true), ("A1310", false)] {
        let spec = pill_box(name);
        let alarms = spec.alarms.as_ref().unwrap();
        assert_eq!((alarms.one_off, alarms.weekdays.is_some()), (takes, takes));
        let monday = alarm([1, 0, 0, 0, 0, 0, 0], 8, 0);
        assert_eq!(spec.alarm_writes(&[monday]).is_ok(), takes);
        assert!(spec.alarm_writes(&[alarm([1; 7], 8, 0)]).is_ok());
    }
}

#[test]
fn the_model_says_how_many_alarms_there_are() {
    let slots = |name| pill_box(name).alarms.unwrap().slots;
    assert_eq!((slots("A170"), slots("A1310")), (7, 6));
    // Not knowing which, there is no list to keep: six would leave an A170's
    // seventh ringing, and seven would write a slot an A1310 lacks.
    assert_eq!(pill_box("").alarms, None);
    // Its list of alarms stands in for a button to clear each.
    let spec = pill_box("A170");
    assert!(spec
        .entities
        .iter()
        .all(|e| !e.name.starts_with("Clear Alarm")));
    // The editor's send_first, but for the clock, which wants the time.
    assert_eq!(spec.alarms.unwrap().clock_first, ["set_time_format"]);
    let plain = read(&device(PLAIN, COMMANDS), "BOX1").unwrap();
    assert_eq!(plain.alarms, None);
    assert!(plain.alarm_writes(&[]).is_err());
}

#[test]
fn a_repeat_no_listed_model_takes_is_not_offered() {
    // A third model with slots of its own, which the editor's repeat choices
    // do not list.
    let yaml = vendored_yaml_edited("quin-pillcalendar.yaml", |yaml| {
        let model: serde_yaml::Value =
            serde_yaml::from_str("{model: B200, identification: {local_name_prefix: B200}}")
                .unwrap();
        yaml["device"]["variants"]
            .as_sequence_mut()
            .expect("device.variants")
            .push(model);
        let slots = &mut yaml["scheduling"]["storage"]["slots"];
        assert!(slots.is_mapping(), "scheduling.storage.slots");
        slots["B200"] = 7.into();
    });
    let alarms = read(&yaml, "B200").unwrap().alarms.unwrap();
    assert_eq!(alarms.slots, 7);
    assert!(!alarms.one_off);
    assert_eq!(alarms.weekdays, None);
    assert!(read(&yaml, "A170").unwrap().alarms.unwrap().one_off);
}

#[test]
fn a_text_choice_is_sent_as_the_text() {
    let spec = read(&vendored_yaml("parrot-zik.yaml"), "").unwrap();
    let room = spec
        .entities
        .iter()
        .find(|e| e.name == "Concert Hall Room")
        .unwrap();
    assert_eq!(room.options[2], (2, "Jazz club".to_string()));
    let action = &room.actions[0];
    let blank = action.value_parameter.clone().unwrap();
    let sent = spec
        .encode(&action.command, &HashMap::from([(blank.clone(), 2.0)]))
        .unwrap();
    assert!(sent.windows(4).any(|w| w == b"jazz"), "{sent:02x?}");
    assert_eq!(usize::from(sent[0]) << 8 | usize::from(sent[1]), sent.len());
    assert!(spec
        .encode(&action.command, &HashMap::from([(blank, 9.0)]))
        .is_err());
}

/// `packet` as 94Fifty's ball sends it, without the flags.
fn sealed(packet: &[u8]) -> Vec<u8> {
    let crc = crc32_bzip2(packet).to_be_bytes();
    let mut out = Vec::new();
    for byte in packet.iter().copied().chain(crc) {
        match byte {
            0x7d | 0x7e => out.extend([0x7d, byte ^ 0x20]),
            _ => out.push(byte),
        }
    }
    out
}

#[test]
fn frames_between_flags_are_unwrapped() {
    let spec = read(&vendored_yaml("94fifty-basketball.yaml"), "").unwrap();
    assert!(spec.entities.iter().any(|e| e.name == "Power Off"));
    let mut splitter = spec.splitter();
    // An escaped 7E inside the first, and one flag between the two.
    let (first, second) = (sealed(&[0x83, 0x21, 0, 0x7e]), sealed(&[0x83, 0x21, 2, 0]));
    let stream = [&[0x7e], &first[..], &[0x7e], &second, &[0x7e]].concat();
    assert!(splitter.receive(&stream[..4]).is_empty());
    assert_eq!(
        frames(splitter.receive(&stream[4..])),
        [
            (vec![0x83, 0x21, 0, 0x7e], "shooting_record".to_string()),
            (vec![0x83, 0x21, 2, 0], "shooting_record".to_string()),
        ]
    );
    // Two flags between them, and noise before a flag.
    let third = [&[0x7e], &second[..], &[0x7e]].concat();
    assert_eq!(frames(splitter.receive(&third)).len(), 1);
    assert!(splitter.idle().is_empty());
    let got = frames(splitter.receive(&[&[0xaa], &third[..]].concat()));
    assert_eq!(got[0], (vec![0xaa], String::new()));
    assert_eq!(got[1].1, "shooting_record");
}

#[test]
fn a_ball_s_checksum_is_checked_and_is_not_a_reading() {
    let spec = read(&vendored_yaml("94fifty-basketball.yaml"), "").unwrap();
    assert_eq!(crc32_bzip2(b"123456789"), 0xfc89_1918);
    // The spec's own example of a status, idle at 3900 mV.
    let status = hex_bytes("7e800500010000000000000f3c00000000000000001c5e472d7e");
    let got = spec.splitter().receive(&status);
    assert_eq!(got[0].names, ["get_status"]);
    let values = spec.decode_value("get_status", &got[0].bytes).unwrap();
    assert_eq!(values.get("battery_voltage").unwrap().as_int(), Some(3900));

    let busy = [&[0x7e], &sealed(&[0x80, 5, 0, 1, 0, 2, 0, 0])[..], &[0x7e]].concat();
    let got = spec.splitter().receive(&busy);
    let values = spec.decode_value("get_status", &got[0].bytes).unwrap();
    assert!(values.get("error").is_some() && values.get("battery_voltage").is_none());

    let mut damaged = status;
    damaged[12] ^= 1;
    assert!(spec.splitter().receive(&damaged)[0].names.is_empty());
}

#[test]
fn an_answer_that_may_not_come_is_not_waited_for() {
    let spec = read(&vendored_yaml("94fifty-basketball.yaml"), "").unwrap();
    let reply = |name: &str| {
        let command = spec.commands.iter().find(|c| c.name == name).unwrap();
        command.reply.clone()
    };
    assert_eq!(reply("power_off"), Reply::Unknown);
    assert_eq!(reply("get_status"), Reply::Frame);
}

#[test]
fn a_frame_its_length_says_is_cut_short_is_not_passed_off_as_one() {
    let serial = r#"
    framing:
      length_prefix: true
      length_offset: 1
      length_size: 1
      rx_start_bytes: ["aa"]
"#;
    let rest = r#"
commands:
  ask: { description: "Ask", value: [1], response: { prefix: "aa" } }
"#;
    let spec = read(&device(serial, rest), "x").unwrap();
    for cut in [&[0xaa][..], &[0xaa, 5, 1, 2]] {
        let mut s = spec.splitter();
        assert!(s.receive(cut).is_empty());
        assert_eq!(frames(s.idle()), [(cut.to_vec(), String::new())]);
    }
    assert_eq!(frames(spec.splitter().receive(&[0xaa, 3, 1]))[0].1, "ask");
}
