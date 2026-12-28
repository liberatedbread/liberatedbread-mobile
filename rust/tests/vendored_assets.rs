// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! End-to-end consumption test: every bundled device spec must parse via the
//! real `parse_device_spec()`.
//!
//! The specs are read from the vendored protocol-specs subtree at test time —
//! the same files `pubspec.yaml` bundles and `rootBundle` ships to the device,
//! since there is no copy under `assets/` — so this test fails loudly if a
//! bundled spec cannot be parsed.

use std::collections::BTreeSet;
use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;

use liberated_bread_core::spec::parser::parse_device_spec;
use liberated_bread_core::spec::types::LocateKind;

/// What the catalogue declares that the app does nothing with. A spec refresh
/// can add to it, so nothing in this file fails on a gap: a check here fails
/// when the app would do something wrong with a spec, and
/// `scripts/spec_coverage.sh` reports what it would leave alone.
#[path = "../examples/spec_coverage/gaps.rs"]
#[allow(dead_code)]
mod gaps;

use liberated_bread_core::api::device_api::NetworkEntityDto;

/// The bundled spec directories, derived from this crate's manifest dir
/// (`<repo>/rust`) so the test is location-independent.
///
/// Two of them, because that is how upstream is laid out and the app bundles it
/// verbatim: `devices/` is the real catalogue and `examples/` holds the bulb
/// that mock mode and the widget tests depend on. `pubspec.yaml` lists both.
/// The repo root: one level above this crate. Every path in this file hangs
/// off it, so derive it once.
fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .expect("rust crate should have a parent repo dir")
        .to_path_buf()
}

fn assets_dirs() -> Vec<PathBuf> {
    let repo = repo_root();
    ["devices", "examples"]
        .iter()
        .map(|d| repo.join("vendor/protocol-specs/device-specs").join(d))
        .collect()
}

/// The bundled path of one spec by filename.
///
/// The catalogue is split across `devices/` and `examples/`, so a caller that
/// knows only the filename cannot join a single directory any more. Panics
/// rather than returning an Option: every caller here names a spec that is
/// supposed to ship, and "the file moved" is exactly what these tests exist to
/// notice.
fn spec_path(file: &str) -> PathBuf {
    assets_dirs()
        .into_iter()
        .map(|dir| dir.join(file))
        .find(|p| p.exists())
        .unwrap_or_else(|| panic!("{file} should be bundled under device-specs/"))
}

/// Every `*.yaml` the app bundles.
fn vendored_yaml_paths() -> Vec<PathBuf> {
    let mut paths: Vec<PathBuf> = assets_dirs()
        .into_iter()
        .flat_map(|dir| {
            fs::read_dir(&dir)
                .unwrap_or_else(|e| panic!("{} should exist: {e}", dir.display()))
                .map(|e| e.expect("readable dir entry").path())
        })
        .filter(|p| {
            p.extension()
                .is_some_and(|ext| ext == "yaml" || ext == "yml")
        })
        .collect();
    paths.sort();
    paths
}

#[test]
fn every_vendored_spec_parses_ok() {
    let paths = vendored_yaml_paths();
    // The catalogue is vendored wholesale from protocol-specs by
    // `scripts/sync_device_specs.sh`, so this asserts a floor rather than an
    // exact list: pinning filenames would mean editing this test every time a
    // device is added upstream, which is exactly the data-only refresh the
    // manifest exists to enable.
    assert!(
        paths.len() > 1,
        "expected the vendored catalogue, found {} spec(s) — did the sync script run?",
        paths.len()
    );

    // Collect every failure rather than panicking on the first: with a 70-spec
    // catalogue, failing one at a time turns a single vendor refresh into a
    // long sequence of one-error test runs.
    // Specs that fail for a genuine authoring error upstream, not parser
    // strictness. Listed rather than silently skipped so the bug stays visible;
    // remove the entry once the spec is fixed upstream. The Dart loader skips
    // unparseable specs at runtime, so a listed spec means one missing device,
    // not a broken app.
    //
    // The list is empty, and the two entries it used to hold are why it is
    // worth keeping empty rather than deleting. Both were real authoring
    // errors, both cost their whole spec, and both were a key saying something
    // the schema did not define — seeblue spelled its transport envelope into
    // nine command templates as placeholders no command declared, and
    // fardriver bounded a `bytes` parameter with `min`/`max`, which mean a
    // numeric range that a run of octets does not have. Upstream fixed both
    // (`framing.scheme: seeblue_envelope` owns the envelope bytes now, and
    // `bytes` parameters use `min_length`/`max_length`) and now enforces both
    // rules in `scripts/test_device_specs.py`, so a spec cannot arrive here
    // broken the same way again.
    const KNOWN_BAD: &[&str] = &[];

    let mut failures = Vec::new();
    for path in &paths {
        let name = path.file_name().unwrap().to_string_lossy().into_owned();
        let yaml = fs::read_to_string(path).expect("spec file should be readable");
        match parse_device_spec(&yaml) {
            Ok(_) => assert!(
                !KNOWN_BAD.contains(&name.as_str()),
                "`{name}` is listed as known-bad but now parses — remove it from KNOWN_BAD"
            ),
            Err(e) => {
                if !KNOWN_BAD.contains(&name.as_str()) {
                    failures.push(format!("  {name}: {e}"));
                }
            }
        }
    }

    assert!(
        failures.is_empty(),
        "{} of {} vendored spec(s) failed to parse:\n{}",
        failures.len(),
        paths.len(),
        failures.join("\n")
    );
}

#[test]
fn manifest_and_spec_files_agree() {
    // The Dart loader is index-driven: it loads exactly the files listed in the
    // subtree's own index.json. An entry with no file behind it means a device
    // silently missing at runtime, and a file with no entry means a spec that is
    // shipped but never loaded. Both are invisible without this check.
    //
    // Since the app dropped its copy under assets/ and bundles the subtree
    // directly, both sides of this comparison come from upstream — so they now
    // drift only when upstream itself is inconsistent, which is exactly the case
    // a consumer cannot see.
    //
    // Upstream builds index.json in CI and commits it on main *after* the spec
    // merge, so any upstream tree that is not a published main commit — the
    // window right after a merge, or any spec branch — carries an index that
    // predates its own specs. A refresh landing there vendors an inconsistent
    // pair and fails here. Both fixes are in the refresh script, neither is an
    // edit to the subtree: refresh again once upstream's index commit exists,
    // or build the index from the vendored specs with
    // `./scripts/update-specs.sh --rebuild-index`.
    let manifest_path = repo_root().join("vendor/protocol-specs/device-specs/index.json");
    let raw = fs::read_to_string(&manifest_path).expect("index.json should exist");

    // Pull `"path": "<repo-relative path>"` out without taking a JSON
    // dependency for a test, then reduce to basenames to compare with the files
    // on disk.
    let listed: Vec<String> = raw
        .split("\"path\"")
        .skip(1)
        .filter_map(|chunk| {
            let start = chunk.find('"')? + 1;
            let rest = &chunk[start..];
            let end = rest.find('"')?;
            Some(rest[..end].rsplit('/').next()?.to_owned())
        })
        .collect();
    assert!(
        !listed.is_empty(),
        "index.json should list spec files via a `path` key"
    );

    let on_disk: Vec<String> = vendored_yaml_paths()
        .iter()
        .map(|p| p.file_name().unwrap().to_string_lossy().into_owned())
        .collect();

    for file in &listed {
        assert!(
            on_disk.contains(file),
            "manifest lists `{file}` but it is not vendored — the loader would skip it"
        );
    }
    for file in &on_disk {
        assert!(
            listed.contains(file),
            "`{file}` is vendored but absent from the manifest — it would never \
             load. Upstream's index is published by CI after a spec merges, so \
             a branch or a just-merged main has one that predates its specs: \
             re-run ./scripts/update-specs.sh, or build the index from these \
             specs with ./scripts/update-specs.sh --rebuild-index"
        );
    }
}

/// The vendored milight spec's `night_mode` is the catalogue's one multi-frame
/// command. Pin that the sequence arrives as structured `frames` (two of them,
/// with the 100 ms delay), so a spec refresh that regresses it to the old
/// opaque prose — the shape nothing can ever execute — fails here instead of
/// shipping documentation where data was.
#[test]
fn the_vendored_milight_night_mode_carries_structured_frames() {
    let raw = fs::read_to_string(
        repo_root()
            .join("vendor/protocol-specs/device-specs/devices/limitlessled-milight-bridge.yaml"),
    )
    .expect("the milight spec should be vendored");
    let spec = parse_device_spec(&raw).expect("the vendored milight spec should parse");
    let frames = &spec.commands["night_mode"].frames;
    assert_eq!(frames.len(), 2, "OFF, then OFF|0x80");
    assert_eq!(
        frames[0].delay_after_ms,
        Some(100),
        "the pause between the two frames is part of the protocol"
    );
    assert!(
        frames[1].delay_after_ms.is_none(),
        "nothing follows the last frame"
    );
}

/// The shipped asset and the vendored test fixture are the same document by
/// construction: `tests/specs/` holds verbatim upstream copies, and the asset
/// is what the app actually loads at runtime. Pin semantic identity — both
/// files must parse to the same YAML value. Comments and header lines are
/// invisible to `serde_yaml::Value`, so the two may keep different headers,
/// but any structural drift (a block present in one and missing in the
/// other, as happened with `entities:`) fails loudly.
#[test]
fn shipped_example_bulb_matches_test_fixture_semantically() {
    let asset_path =
        repo_root().join("vendor/protocol-specs/device-specs/examples/example-bulb.yaml");
    let asset = fs::read_to_string(&asset_path)
        .unwrap_or_else(|e| panic!("reading {}: {e}", asset_path.display()));
    let fixture = include_str!("specs/example-bulb.yaml");

    let asset_value: serde_yaml::Value =
        serde_yaml::from_str(&asset).expect("asset should be valid YAML");
    let fixture_value: serde_yaml::Value =
        serde_yaml::from_str(fixture).expect("fixture should be valid YAML");
    assert_eq!(
        asset_value, fixture_value,
        "the bundled example-bulb.yaml and rust/tests/specs/example-bulb.yaml \
         must stay semantically identical — update both together"
    );
}

/// The loader must stay manifest-driven.
///
/// This replaces an earlier check that `device_spec_provider.dart` list every
/// asset by name. That list was the reason only the example bulb ever shipped:
/// each new device needed a Dart edit, so vendoring the catalogue would have
/// meant hand-maintaining 70+ entries in lockstep with the sync script. The
/// invariant it protected — nothing shipped-but-unloaded, nothing listed-but-
/// missing — is now enforced against the subtree's `index.json` by
/// `manifest_and_spec_files_agree`, which is the list the loader actually
/// reads. What is left to guard here is a regression back to a hardcoded list.
#[test]
fn dart_loader_does_not_hardcode_spec_filenames() {
    let dart_path = repo_root().join("lib/providers/device_spec_provider.dart");
    let dart_src = fs::read_to_string(&dart_path)
        .unwrap_or_else(|e| panic!("reading {}: {e}", dart_path.display()));

    const PREFIX: &str = "device-specs/";
    let mut hardcoded = BTreeSet::new();
    for (idx, _) in dart_src.match_indices(PREFIX) {
        let rest = &dart_src[idx + PREFIX.len()..];
        if let Some(end) = rest.find(['\'', '"']) {
            let name = &rest[..end];
            if name.ends_with(".yaml") || name.ends_with(".yml") {
                hardcoded.insert(name.to_string());
            }
        }
    }

    // The example bulb is the one permitted literal: it is the fallback used
    // when the index is missing or unreadable, so mock mode still works after a
    // broken vendoring. Matched in the repo-relative form the loader now uses,
    // since paths come straight from upstream's index.json.
    hardcoded.remove("examples/example-bulb.yaml");
    assert!(
        hardcoded.is_empty(),
        "device_spec_provider.dart names spec files directly ({hardcoded:?}); \
         adding a device must stay a spec refresh, not a Dart edit"
    );
}

/// The control bindings the flagship devices resolve from the real catalogue,
/// end-to-end through the DTO path the app consumes.
///
/// Each case pins behaviour a card depends on: govee's plug is command-only
/// (no state characteristic at all) and must still cross the FFI; elk-bledom
/// gets brightness and color but must NOT get a power toggle (its on/off
/// command's `cmd` byte is un-defaulted and the spec itself calls it
/// ambiguous); switchbot's prefixed commands resolve through the suffix
/// fallback; ember's LED packs brightness into its color command.
#[test]
fn vendored_specs_resolve_expected_control_actions() {
    use liberated_bread_core::api::device_api::load_device_spec;

    let load = |file: &str| {
        let path = spec_path(file);
        let yaml =
            fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()));
        load_device_spec(yaml).unwrap_or_else(|e| panic!("{file} should load: {e}"))
    };

    let roles = |dto: &liberated_bread_core::api::device_api::EntityDto| -> Vec<String> {
        dto.actions.iter().map(|a| a.role.clone()).collect()
    };

    // govee-h5080: a stateless switch riding on payload.bytes commands.
    let govee = load("govee-h5080-plug.yaml");
    let plug = govee
        .entities
        .iter()
        .find(|e| e.name == "Plug Outlet")
        .expect("the plug's command-only switch entity must cross the FFI");
    assert_eq!(plug.state_characteristic, None);
    assert_eq!(roles(plug), vec!["turn_on", "turn_off"]);

    // elk-bledom: the full role set since the spec grew constant on/off
    // frames (the parameterized set_light_on_off's command byte is
    // app-version-dependent and stays unbindable); brightness keeps its
    // spec-declared 0..100 bound.
    let elk = load("elk-bledom-led-strip.yaml");
    let strip = elk
        .entities
        .iter()
        .find(|e| e.name == "LED Strip")
        .expect("elk-bledom declares an LED Strip light");
    assert_eq!(
        roles(strip),
        vec![
            "turn_on",
            "turn_off",
            "set_brightness",
            "set_color",
            "set_effect"
        ]
    );
    let brightness = strip
        .actions
        .iter()
        .find(|a| a.role == "set_brightness")
        .expect("the brightness slider resolves");
    assert_eq!(brightness.command_name, Some("set_brightness".to_string()));
    assert_eq!((brightness.min, brightness.max), (Some(0.0), Some(100.0)));
    let color = strip
        .actions
        .iter()
        .find(|a| a.role == "set_color")
        .expect("the color picker resolves");
    assert_eq!(color.command_name, Some("set_rgb_color".to_string()));

    // switchbot: the spec now binds the bot_* commands explicitly (the
    // suffix fallback found the same ones before), and press resolves
    // alongside the toggle pair.
    let switchbot = load("switchbot-ble.yaml");
    let bot = switchbot
        .entities
        .iter()
        .find(|e| e.name == "Bot Press")
        .expect("switchbot declares a Bot Press switch");
    assert_eq!(roles(bot), vec!["turn_on", "turn_off", "press"]);
    assert_eq!(bot.actions[0].command_name, Some("bot_turn_on".to_string()));
    assert_eq!(bot.actions[2].command_name, Some("bot_press".to_string()));

    // ember: the LED's color command carries brightness as a user param, and
    // the state mapping names the decoded color fields.
    let ember = load("ember-mug.yaml");
    let led = ember
        .entities
        .iter()
        .find(|e| e.name == "LED")
        .expect("ember declares an LED light");
    assert_eq!(roles(led), vec!["set_color"]);
    assert_eq!(
        led.actions[0].user_params,
        vec!["red", "green", "blue", "brightness"]
    );
    assert_eq!(led.color_red_field.as_deref(), Some("red"));
    assert_eq!(led.brightness_field.as_deref(), Some("brightness"));

    // ember's temperature-control switch: turn_off now binds the confirmed
    // 0x0000 target-temp write (the prose turn_on — "restore previous
    // setpoint" — is client-side statefulness and stays unresolvable), and
    // the state binding with its on_when: nonzero rule is intact.
    let temp_control = ember
        .entities
        .iter()
        .find(|e| e.name == "Temperature Control")
        .expect("ember declares a Temperature Control switch");
    assert_eq!(roles(temp_control), vec!["turn_off"]);
    assert_eq!(
        temp_control.actions[0].command_name.as_deref(),
        Some("set_target_temp_off")
    );
    assert!(temp_control.on_when_nonzero);
    assert!(temp_control.state_characteristic.is_some());

    // ember's charging base: the binary_sensor on-mapping crosses intact.
    let charging = ember
        .entities
        .iter()
        .find(|e| e.name == "Charging Base")
        .expect("ember declares a Charging Base binary_sensor");
    assert_eq!(charging.on_value, Some(1));

    // kingsmith: the treadmill's transport verbs finally live in the entity
    // layer — Start/Stop buttons keyed for the treadmill card, and a Target
    // Speed number in decoded km/h. WiLink's Start binds the vendor frame.
    let pad = load("kingsmith-walkingpad.yaml");
    let start = pad
        .entities
        .iter()
        .find(|e| e.key.as_deref() == Some("start"))
        .expect("kingsmith declares a keyed Start button");
    assert_eq!(start.platform.as_deref(), Some("button"));
    assert!(start
        .actions
        .iter()
        .any(|a| a.role == "press" && a.command_name.as_deref() == Some("start_belt")));
    let speed = pad
        .entities
        .iter()
        .find(|e| e.key.as_deref() == Some("speed") && e.setpoint_max == Some(6.0))
        .expect("the WiLink Target Speed declares its decoded 0-6 km/h clamp");
    assert!(speed.actions.iter().any(|a| a.role == "set_value"));

    // example-bulb: the reference spec resolves the full role set, and its
    // light state mapping (is_on/brightness/color_rgb) crosses intact.
    let bulb = load("example-bulb.yaml");
    let light = bulb
        .entities
        .iter()
        .find(|e| e.name == "Bulb")
        .expect("example-bulb declares a Bulb light");
    assert_eq!(
        roles(light),
        vec!["turn_on", "turn_off", "set_brightness", "set_color"]
    );
    assert_eq!(light.is_on_field.as_deref(), Some("power_state"));
    assert_eq!(light.color_green_field.as_deref(), Some("green"));
}

/// Setpoint resolution against the real catalogue, end to end through the
/// encode path a card actually calls.
///
/// Gerbing is the worked example the whole `set_value` role exists for: each
/// heat channel nominates a writable characteristic with a single `uint8`
/// percentage field, so a value the user picks becomes one byte on the right
/// characteristic. Its spec may also name commands for the channels, and flag
/// them `advanced`, which no entity control sends; that is the catalogue's
/// call, so they are taken out here to leave the direct write this checks.
/// Ember names its two bytes separately and says their order only in prose,
/// but its characteristic is one centi-°C `uint16`, and that is what gets
/// written.
#[test]
fn vendored_specs_resolve_expected_setpoints() {
    use liberated_bread_core::api::device_api::{encode_entity_value, load_device_spec};

    let read = |file: &str| {
        let path = spec_path(file);
        fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()))
    };

    // ── Gerbing: direct write, bounds in decoded units ─────────────────────
    let mut spec: serde_yaml::Value =
        serde_yaml::from_str(&read("gerbing-thermogauge.yaml")).expect("yaml");
    for entity in spec["entities"].as_sequence_mut().expect("entities") {
        entity
            .as_mapping_mut()
            .expect("an entity")
            .remove("commands");
    }
    let yaml = serde_yaml::to_string(&spec).expect("still yaml");
    let gerbing = load_device_spec(yaml.clone()).expect("gerbing should load");
    let heat = gerbing
        .entities
        .iter()
        .find(|e| e.name == "Heat Level 1")
        .expect("gerbing declares Heat Level 1");
    assert_eq!(
        heat.actions.len(),
        1,
        "the heat channel resolves exactly one setpoint action"
    );
    assert_eq!(heat.actions[0].role, "set_value");
    assert_eq!(
        heat.actions[0].command_name, None,
        "no command is bound; this is a direct write"
    );
    assert_eq!(
        (heat.setpoint_min, heat.setpoint_max, heat.setpoint_step),
        (Some(0.0), Some(100.0), Some(1.0))
    );

    let write = encode_entity_value(yaml.clone(), "Heat Level 1".into(), None, 60.0)
        .expect("60% should encode");
    assert_eq!(write.bytes, vec![60], "raw byte IS the percentage here");
    assert_eq!(
        write.characteristic_uuid,
        "90759319-1668-44da-9ef3-492d593bd1e5"
    );
    // The two channels are distinct characteristics; a card must not send
    // channel 2's value to channel 1.
    let write2 = encode_entity_value(yaml.clone(), "Heat Level 2".into(), None, 60.0)
        .expect("channel 2 should encode");
    assert_ne!(write.characteristic_uuid, write2.characteristic_uuid);

    // Out-of-range values fail loudly rather than wrapping to a byte.
    assert!(
        encode_entity_value(yaml, "Heat Level 1".into(), None, 300.0).is_err(),
        "300% must not silently wrap into a u8"
    );

    // ── Ember: the two bytes are the characteristic's one field ────────────
    let yaml = read("ember-mug.yaml");
    let ember = load_device_spec(yaml.clone()).expect("ember should load");
    let target = ember
        .entities
        .iter()
        .find(|e| e.name == "Target Temperature")
        .expect("ember declares Target Temperature");
    assert_eq!(target.actions.len(), 1);
    assert_eq!(
        (target.setpoint_min, target.setpoint_max),
        (Some(49.0), Some(63.0))
    );
    // The spec records 56.5 °C going out to a real mug as 12 16. The mug takes
    // any value, so the bounds are the app's to hold.
    let set = |value| {
        encode_entity_value(yaml.clone(), "Target Temperature".into(), None, value)
            .map(|write| write.bytes)
    };
    assert_eq!(set(56.5).expect("in range"), [0x12, 0x16]);
    for refused in [40.0, 70.0] {
        assert!(set(refused).is_err(), "{refused}");
    }
}

/// A network entity bound to an `advanced` top-level command resolves no
/// control, exactly as a BLE one does: the spec says to confirm each send, and
/// an entity slider sends on release with no such step. OpenEVSE's
/// `set_current` sets the override active and changes a mains current limit.
#[test]
fn an_advanced_network_command_resolves_no_entity_control() {
    use liberated_bread_core::api::device_api::network_entities_for_device;
    let yaml = fs::read_to_string(spec_path("openevse.yaml")).expect("readable");
    let surface = network_entities_for_device(yaml, vec![]).expect("a surface");
    let limit = surface
        .entities
        .iter()
        .find(|e| e.name == "Charge Current Limit");
    let roles: Vec<&str> = limit
        .map(|e| e.actions.iter().map(|a| a.role.as_str()).collect())
        .unwrap_or_default();
    assert!(
        !roles.contains(&"set_value"),
        "set_current is advanced; it must not become a one-touch slider: {roles:?}"
    );
}

/// The number-semantics vocabulary the subtree refresh brought in must reach
/// the decode path, or Gerbing's thermometer reads 85 degrees cold and
/// Ember's liquid state stays an opaque integer.
#[test]
fn vendored_specs_decode_with_offsets_and_value_tables() {
    use liberated_bread_core::api::device_api::decode_value;

    let read = |file: &str| {
        let path = spec_path(file);
        fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()))
    };

    // Gerbing channel 1: value = raw * 0.5 + 85 (°F). Raw 100 is 135 °F.
    let decoded = decode_value(
        Some(read("gerbing-thermogauge.yaml")),
        None,
        "ab06bd91-cc16-11e4-8830-0800200c9a66".into(),
        vec![100],
    )
    .expect("temperature should decode");
    let temp = &decoded[0];
    assert_eq!(temp.uint_value, Some(100), "decoding stays lossless");
    assert_eq!(temp.scale, Some(0.5));
    assert_eq!(
        temp.value_offset,
        Some(85.0),
        "without the offset this reading is 85 degrees wrong"
    );

    // Ember liquid state 5 is "heating", not 5.
    let decoded = decode_value(
        Some(read("ember-mug.yaml")),
        None,
        "fc540008-236c-4c94-8fa9-944a3e5353fa".into(),
        vec![5],
    )
    .expect("liquid state should decode");
    assert_eq!(decoded[0].value_label.as_deref(), Some("heating"));
}

/// A `string`/`bytes` format field's `length` is a ceiling, and the catalogue
/// says so in as many words: ember-mug's `Mug Name` is `length: 16` with the
/// note "reads five bytes, EMBER ... an upper bound and not a length", and
/// xiaomi-miflora's 0x1a02 "returns variable-length data" with the firmware
/// string at offset 2 of a reply the hardware sends seven bytes long. Both
/// used to decode to `BufferTooShort`, and on the MiFlora that took the
/// battery beside the string down too — the spec's only battery source.
#[test]
fn vendored_variable_length_fields_decode_from_short_replies() {
    use liberated_bread_core::api::device_api::decode_value;

    let read = |file: &str| {
        let path = spec_path(file);
        fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()))
    };

    let decoded = decode_value(
        Some(read("ember-mug.yaml")),
        None,
        "fc540001-236c-4c94-8fa9-944a3e5353fa".into(),
        b"EMBER".to_vec(),
    )
    .expect("a five-byte name against a sixteen-byte ceiling decodes");
    assert_eq!(decoded[0].string_value.as_deref(), Some("EMBER"));

    let decoded = decode_value(
        Some(read("xiaomi-miflora.yaml")),
        None,
        "00001a02-0000-1000-8000-00805f9b34fb".into(),
        vec![0x63, 0x27, b'3', b'.', b'2', b'.', b'2'],
    )
    .expect("the seven-byte reply the hardware sends decodes");
    let field = |name: &str| {
        decoded
            .iter()
            .find(|d| d.name == name)
            .unwrap_or_else(|| panic!("{name} must be decoded"))
    };
    assert_eq!(field("battery").uint_value, Some(99));
    assert_eq!(
        field("firmware_version").string_value.as_deref(),
        Some("3.2.2")
    );
}

#[test]
fn ibbq_short_notifications_decode_the_probes_that_are_present() {
    use liberated_bread_core::api::device_api::decode_value;

    let yaml = fs::read_to_string(spec_path("ibbq-meat-thermo.yaml")).unwrap();
    let decoded = decode_value(
        Some(yaml),
        None,
        "0000fff4-0000-1000-8000-00805f9b34fb".into(),
        vec![0xEB, 0x00, 0x14, 0x00],
    )
    .expect("a two-probe notification decodes without the other four fields");

    assert_eq!(decoded.len(), 2);
    assert_eq!(decoded[0].name, "probe_1_temp");
    assert_eq!(decoded[0].int_value, Some(235));
    assert_eq!(decoded[1].name, "probe_2_temp");
    assert_eq!(decoded[1].int_value, Some(20));
}

/// A frame carries fewer probes, never part of one: the spec's frame length
/// is two bytes per probe, so `EB 00 14` (probe 1 and half of probe 2) is
/// malformed rather than "probe 1 = 23.5", and an empty frame names nothing.
#[test]
fn ibbq_notification_carries_fewer_probes_never_half_of_one() {
    use liberated_bread_core::api::device_api::decode_value;

    let yaml = fs::read_to_string(spec_path("ibbq-meat-thermo.yaml")).unwrap();
    let decode = |bytes: Vec<u8>| {
        decode_value(
            Some(yaml.clone()),
            None,
            "0000fff4-0000-1000-8000-00805f9b34fb".into(),
            bytes,
        )
    };

    let one = decode(vec![0xEB, 0x00]).expect("a one-probe frame decodes");
    assert_eq!(one.len(), 1);
    assert_eq!(one[0].name, "probe_1_temp");
    assert_eq!(one[0].int_value, Some(235));

    assert!(decode(vec![0xEB, 0x00, 0x14]).is_err(), "odd length");
    assert!(decode(vec![0xEB]).is_err(), "half a probe");
    assert!(decode(vec![]).is_err(), "no probe");
}

#[test]
fn ibbq_disconnected_probes_are_status_not_a_temperature() {
    use liberated_bread_core::api::device_api::decode_value;

    let yaml = fs::read_to_string(spec_path("ibbq-meat-thermo.yaml")).unwrap();
    let decoded = decode_value(
        Some(yaml),
        None,
        "0000fff4-0000-1000-8000-00805f9b34fb".into(),
        vec![0xF6, 0xFF, 0xEB, 0x00],
    )
    .expect("a disconnected probe beside a live one decodes");

    assert_eq!(decoded[0].string_value.as_deref(), Some("disconnected"));
    assert_eq!(decoded[0].value_label.as_deref(), Some("disconnected"));
    assert_eq!(decoded[0].decoded_text.as_deref(), Some("disconnected"));
    assert_eq!(decoded[0].decoded_number, None);
    assert_eq!(decoded[1].decoded_number, Some(23.5));
}

#[test]
fn ibbq_only_the_specified_disconnect_sentinel_becomes_status() {
    use liberated_bread_core::api::device_api::decode_value;

    let yaml = fs::read_to_string(spec_path("ibbq-meat-thermo.yaml")).unwrap();
    let decoded = decode_value(
        Some(yaml),
        None,
        "0000fff4-0000-1000-8000-00805f9b34fb".into(),
        vec![0xF7, 0xFF, 0xF5, 0xFF, 0xF6, 0xFF],
    )
    .expect("adjacent negative readings and the disconnect sentinel decode");

    // The spec reserves exactly -10. -9 and -11 are real signed measurements.
    assert_eq!(decoded[0].int_value, Some(-9));
    assert_eq!(decoded[0].decoded_number, Some(-0.9));
    assert_eq!(decoded[0].value_label, None);
    assert_eq!(decoded[1].int_value, Some(-11));
    assert_eq!(decoded[1].decoded_number, Some(-1.1));
    assert_eq!(decoded[1].value_label, None);
    assert_eq!(decoded[2].int_value, None);
    assert_eq!(decoded[2].string_value.as_deref(), Some("disconnected"));
}

#[test]
fn ibbq_ignores_settings_replies_that_are_not_battery_data() {
    use liberated_bread_core::api::device_api::decode_value;

    let yaml = fs::read_to_string(spec_path("ibbq-meat-thermo.yaml")).unwrap();
    let decode = |bytes| {
        decode_value(
            Some(yaml.clone()),
            None,
            "0000fff1-0000-1000-8000-00805f9b34fb".into(),
            bytes,
        )
        .unwrap()
    };

    assert!(decode(vec![0x04, 0xFF, 0, 0, 0, 0]).is_empty());
    let battery = decode(vec![0x24, 0x10, 0x27, 0x58, 0x19]);
    assert_eq!(battery.len(), 3);
    assert_eq!(battery[1].uint_value, Some(10_000));
    assert_eq!(battery[2].uint_value, Some(6_488));

    let error = decode_value(
        Some(yaml),
        None,
        "0000fff1-0000-1000-8000-00805f9b34fb".into(),
        vec![],
    )
    .expect_err("a missing settings header is a short frame, not another frame kind");
    assert_eq!(error.to_string(), "buffer too short: needed 1 bytes, got 0");
}

/// xkglow-chrome's `set_rgb_color` declares a fixed `value` AND a
/// parameterised `template`. The template must be the command: the raw
/// browser's zone/red/green/blue controls reach the wire, and the DTO does
/// not call the command fixed while still listing parameters for it.
#[test]
fn the_vendored_xkglow_set_rgb_color_honours_its_parameters() {
    use liberated_bread_core::api::device_api::{encode_command, load_device_spec};
    use std::collections::HashMap;

    let yaml = fs::read_to_string(spec_path("xkglow-chrome.yaml")).expect("spec reads");
    const ZONE_COMMAND: &str = "458a7133-0009-4e37-a4a4-5d8492586977";

    let params = HashMap::from([
        ("zone".to_string(), 3.0),
        ("red".to_string(), 0.0),
        ("green".to_string(), 128.0),
        ("blue".to_string(), 255.0),
    ]);
    let bytes = encode_command(
        Some(yaml.clone()),
        None,
        ZONE_COMMAND.into(),
        "set_rgb_color".into(),
        params,
    )
    .expect("set_rgb_color encodes from its template");
    assert_eq!(
        bytes,
        vec![0x00, 0x03, 0x04, 0x00, 0x80, 0xFF],
        "the caller's zone and colour must reach the wire, not the fixed red"
    );

    let dto = load_device_spec(yaml).expect("xkglow-chrome loads");
    let command = dto
        .services
        .iter()
        .flat_map(|s| &s.characteristics)
        .filter(|c| c.uuid.eq_ignore_ascii_case(ZONE_COMMAND))
        .flat_map(|c| &c.commands)
        .find(|c| c.name == "set_rgb_color")
        .expect("set_rgb_color is on the zone command characteristic");
    assert!(
        !command.is_fixed,
        "a command whose parameters the encoder honours must not be called fixed"
    );
    assert!(command.is_encodable);
}

/// A characteristic whose transform this build cannot execute must resolve no
/// control actions, however sendable the command itself looks.
///
/// The encoding gate asks whether a *command* can be encoded; these specs put
/// the obstacle one level up, on the characteristic. pax derives its key per
/// device, and niu's ECB key is per device too and declared nowhere. (`pax_ofb` now reads a PAX
/// through its own read-only module; the generic encoder still executes none
/// of its writes, and the heater and lock never resolve a control.) A slider built on them would
/// write bytes the device silently drops. Rendering a control that cannot work
/// is worse than rendering none.
///
/// In each spec below the only command-bearing characteristic is the one
/// carrying the transform, so nothing in the spec should resolve an action.
/// An entity left with neither actions nor readable state is dropped from the
/// DTO entirely, so "absent" is as good an answer as "present with none".
#[test]
fn characteristics_needing_unimplemented_transforms_resolve_no_actions() {
    use liberated_bread_core::api::device_api::load_device_spec;

    let cases = [
        (
            "pax-vape.yaml",
            "OFB encryption with a per-device key, and pax_ofb is read-only",
        ),
        ("niu-escooter.yaml", "ECB with a per-device key"),
    ];

    for (file, transform) in cases {
        let path = spec_path(file);
        let yaml =
            fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()));
        let dto = load_device_spec(yaml).unwrap_or_else(|e| panic!("{file} should load: {e}"));
        for entity in &dto.entities {
            assert!(
                entity.actions.is_empty(),
                "{file}: '{}' resolved {:?}, but its writes need {transform}, \
                 which this crate does not implement",
                entity.name,
                entity.actions.iter().map(|a| &a.role).collect::<Vec<_>>()
            );
        }
    }
}

/// Devices whose spec writes out complete frames beside a `framing:` block that
/// names no scheme are driven by the generic encoder, from the entity's press
/// to the bytes on the wire.
#[test]
fn self_framed_specs_drive_their_entities() {
    use liberated_bread_core::api::device_api::{
        encode_command_writes, encode_entity_value, load_device_spec,
    };

    // (file, entity, role, the values the control supplies, the writes)
    type Press = (
        &'static str,
        &'static str,
        &'static str,
        &'static [(&'static str, f64)],
        &'static [&'static [u8]],
    );
    let presses: &[Press] = &[
        (
            "ipixel-color-led-panel.yaml",
            "Display Power",
            "turn_on",
            &[],
            &[&[0x05, 0x00, 0x07, 0x01, 0x01]],
        ),
        // `01 | escape(00 02 09 01) | 03`
        (
            "coolledx-led-sign.yaml",
            "LED Sign",
            "turn_on",
            &[],
            &[&[0x01, 0x00, 0x02, 0x06, 0x09, 0x02, 0x05, 0x03]],
        ),
        (
            "coolledx-led-sign.yaml",
            "LED Sign",
            "set_brightness",
            &[("brightness", 255.0)],
            &[&[0x01, 0x00, 0x02, 0x06, 0x08, 0xFF, 0x03]],
        ),
    ];
    for (file, entity, role, params, writes) in presses {
        let yaml = fs::read_to_string(spec_path(file)).expect("spec reads");
        let dto = load_device_spec(yaml.clone()).expect("spec loads");
        let action = dto
            .entities
            .iter()
            .find(|e| e.name == *entity)
            .and_then(|e| e.actions.iter().find(|a| a.role == *role))
            .unwrap_or_else(|| panic!("{file}: {entity} resolves no {role}"));
        let sent = encode_command_writes(
            Some(yaml),
            Some(action.service_uuid.clone()),
            action.characteristic_uuid.clone(),
            action.command_name.clone().expect("a command"),
            params.iter().map(|(k, v)| (k.to_string(), *v)).collect(),
        )
        .unwrap_or_else(|e| panic!("{file}: {entity}.{role}: {e}"));
        assert_eq!(&sent, writes, "{file}: {entity}.{role}");
    }

    // The same frames, through a setpoint.
    for (file, entity, value, bytes) in [
        (
            "ipixel-color-led-panel.yaml",
            "Brightness",
            50.0,
            vec![0x05, 0x00, 0x04, 0x80, 0x32],
        ),
        (
            "coolledx-led-sign.yaml",
            "Animation Speed",
            16.0,
            vec![0x01, 0x00, 0x02, 0x06, 0x07, 0x10, 0x03],
        ),
    ] {
        let yaml = fs::read_to_string(spec_path(file)).expect("spec reads");
        let write = encode_entity_value(yaml, entity.to_string(), None, value)
            .unwrap_or_else(|e| panic!("{file}: {entity}: {e}"));
        assert_eq!(write.bytes, bytes, "{file}: {entity}");
    }
}

/// Controls whose command gives everything a default, and network controls
/// whose device reports no state.
#[test]
fn bound_values_reach_the_wire_whatever_shape_the_command_has() {
    use liberated_bread_core::api::device_api::{
        encode_entity_value, load_device_spec, network_entities_for_device,
    };

    let read = |name: &str| fs::read_to_string(spec_path(name)).expect("spec reads");

    // The level is the user's; `auto` is the binding's.
    let glasses = read("even-g1-glasses.yaml");
    let written = encode_entity_value(glasses, "Display brightness".into(), None, 7.0);
    assert_eq!(written.expect("encodes").bytes, [1, 7, 0]);

    let scale = load_device_spec(read("acaia-coffee-scale.yaml")).expect("loads");
    let units: Vec<_> = scale
        .entities
        .iter()
        .filter(|e| e.name == "Weight Unit")
        .collect();
    assert!(!units.is_empty());
    for unit in units {
        assert_eq!(unit.actions.len(), 1, "{:?}", unit.variants);
    }

    for (spec, entity, options) in [
        ("tivo-network-remote.yaml", "Channel", false),
        ("lg-webos.yaml", "Volume", false),
        ("nabaztag-tag-serverless.yaml", "Left ear position", false),
        ("nabaztag-tag-serverless.yaml", "Nose status", true),
        ("panasonic-viera.yaml", "App", true),
    ] {
        let surface = network_entities_for_device(read(spec), vec![]).expect("resolves");
        let found = surface.entities.iter().find(|e| e.name == entity);
        let found = found.unwrap_or_else(|| panic!("{spec}: {entity} is not drawn"));
        assert_eq!(found.actions.len(), 1, "{spec}: {entity}");
        assert_eq!(!found.options.is_empty(), options, "{spec}: {entity}");
    }
}

/// A Haiku fan's controls, from its spec to the message on the socket.
#[test]
fn the_vendored_senseme_fan_is_driven() {
    use liberated_bread_core::api::device_api::{
        network_entities_for_device, network_entities_for_state_keys, plain_lan_address,
        plain_lan_decode_tagged_reply, render_network_plain_command,
        render_network_plain_state_request,
    };

    let yaml = fs::read_to_string(spec_path("big-ass-fans-senseme.yaml")).expect("spec reads");
    let surface = network_entities_for_device(yaml.clone(), vec![]).expect("resolves");
    let controls: Vec<_> = surface
        .entities
        .iter()
        .filter(|e| !e.actions.is_empty())
        .collect();
    assert!(controls.len() >= 15, "{}", controls.len());
    for action in controls.iter().flat_map(|e| &e.actions) {
        assert_eq!(action.transport, "plain_tcp_tagged");
        assert!(action.read_back.is_empty(), "{}", action.command_name);
    }

    let hello = b"(Living Room Fan;DEVICE;ID;20:F8:5E:AA:BB:CC;FAN,HAIKU,SENSEME)";
    let sent = |request: liberated_bread_core::api::device_api::PlainLanRequestDto| {
        let ask = request.ask.expect("the MAC has to be asked for");
        assert_eq!(ask.payload, b"<ALL;DEVICE;ID;GET>");
        let bytes = plain_lan_address(request.payload, ask, hello.to_vec());
        String::from_utf8(bytes.expect("addresses").expect("answered")).expect("ASCII")
    };
    // The spec's own examples.
    for (command, value, expected) in [
        ("fan_turn_on", None, "<20:F8:5E:AA:BB:CC;FAN;PWR;ON>"),
        (
            "fan_set_speed",
            Some(("speed", "3")),
            "<20:F8:5E:AA:BB:CC;FAN;SPD;SET;3>",
        ),
        (
            "fan_set_direction",
            Some(("direction", "REV")),
            "<20:F8:5E:AA:BB:CC;FAN;DIR;SET;REV>",
        ),
    ] {
        let values = value
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .into_iter()
            .collect();
        let request = render_network_plain_command(yaml.clone(), command.into(), values);
        assert_eq!(sent(request.expect("renders")), expected);
    }
    let poll = render_network_plain_state_request(yaml.clone(), "get_all".into()).expect("renders");
    assert_ne!(poll.reply_length, 0);
    assert_eq!(sent(poll), "<20:F8:5E:AA:BB:CC;GETALL>");

    let burst = b"(Living Room Fan;FAN;SPD;ACTUAL;3)(Living Room Fan;LEARN;ZEROTEMP;2388)";
    let fields = plain_lan_decode_tagged_reply(burst.to_vec()).fields;
    assert_eq!(fields["FAN;SPD;ACTUAL"], "3");
    assert_eq!(fields["LEARN;ZEROTEMP"], "2388");

    // What answers the address answers the model, and the screen narrows to it.
    let named = |hello: &[u8]| {
        let reply = plain_lan_decode_tagged_reply(hello.to_vec()).fields;
        let keys = [("get_device_id".to_string(), reply)].into();
        let surface = network_entities_for_state_keys(yaml.clone(), vec![], keys);
        let entities = surface.expect("resolves").entities;
        entities.into_iter().map(|e| e.name).collect::<Vec<_>>()
    };
    let fan = named(hello);
    assert!(fan.contains(&"Fan".to_string()) && !fan.contains(&"Haiku Light".to_string()));
    let light = named(b"(Desk;DEVICE;ID;20:F8:5E:AA:BB:CC;LIGHT,HAIKU)");
    assert!(light.contains(&"Haiku Light".to_string()) && !light.contains(&"Fan".to_string()));
}

/// The Casambi networks: a scan tells the generations apart, a connection
/// offers both, and every control of the one light card encodes to the
/// operation the session layer seals.
#[test]
fn the_vendored_casambi_networks_are_driven() {
    use liberated_bread_core::api::device_api::{
        load_device_spec, ManufacturerRecordDto, ScannedDeviceDto,
    };
    use liberated_bread_core::api::spec_handle::new_catalogue;

    let names = ["casambi-classic-ble.yaml", "casambi-evolution-ble.yaml"];
    let yamls: Vec<String> = names
        .iter()
        .map(|name| fs::read_to_string(spec_path(name)).expect("spec reads"))
        .collect();
    for yaml in &yamls {
        let spec = load_device_spec(yaml.clone()).expect("loads");
        assert_eq!(spec.integration.as_deref(), Some("supported"));
        let light = &spec.entities[0];
        let roles: Vec<&str> = light.actions.iter().map(|a| a.role.as_str()).collect();
        for role in [
            "turn_on",
            "turn_off",
            "set_brightness",
            "set_color",
            "set_color_temperature",
        ] {
            assert!(roles.contains(&role), "{role} missing from {roles:?}");
        }
    }

    let mut catalogue = new_catalogue();
    let keys = names.iter().map(|n| n.to_string()).collect();
    assert!(catalogue
        .add_specs(keys, yamls)
        .expect("indexes")
        .is_empty());
    let scanned = |version: u8, uuids: &[&str]| ScannedDeviceDto {
        name: String::new(),
        service_uuids: uuids.iter().map(|u| u.to_string()).collect(),
        company_ids: vec![0x03C3],
        manufacturer_data: vec![ManufacturerRecordDto {
            company_id: 0x03C3,
            data: vec![1, 2, 3, 4, 5, 6, version],
        }],
        mac_address: None,
        service_data: vec![],
    };
    for (version, index) in [(5, 0), (9, 0), (0x2A, 1), (0x2B, 1)] {
        let matches = catalogue.match_scanned(scanned(version, &["fe4d"]));
        assert_eq!(matches[0].spec_index, index, "protocol {version}");
        // The advertisement alone is enough, and names only one of them.
        let matches = catalogue.match_scanned(scanned(version, &[]));
        assert_eq!(matches.len(), 1, "protocol {version}");
        assert_eq!(matches[0].spec_index, index);
    }
    assert!(catalogue.match_scanned(scanned(12, &[])).is_empty());

    // Connected, only the service is left to go by, and the app asks.
    let connected = catalogue.match_device("".into(), vec!["fe4d".into()]);
    assert_eq!(connected.len(), 2);
    assert_eq!(connected[0].confidence, connected[1].confidence);
}

/// The Wyze lights: named by their API, asked for what the spec's gate needs,
/// and sent nothing until all of it is there.
#[test]
fn the_vendored_wyze_light_is_driven() {
    use liberated_bread_core::api::device_api::{
        credentials_for_device, load_device_spec, network_entities_for_device,
        render_network_http_command,
    };
    use std::collections::HashMap;

    let yaml = fs::read_to_string(spec_path("wyze-mesh-light-lan.yaml")).expect("spec reads");
    let spec = load_device_spec(yaml.clone()).expect("loads");
    assert_eq!(spec.integration.as_deref(), Some("supported"));
    let surface = network_entities_for_device(yaml.clone(), vec![]).expect("resolves");
    let roles: Vec<&str> = surface.entities[0]
        .actions
        .iter()
        .map(|a| a.role.as_str())
        .collect();
    for role in [
        "turn_on",
        "turn_off",
        "set_brightness",
        "set_color",
        "set_color_temperature",
    ] {
        assert!(roles.contains(&role), "{role} missing from {roles:?}");
    }

    let asked = credentials_for_device(yaml.clone()).expect("credentials");
    let mut held: HashMap<String, String> = HashMap::new();
    for credential in &asked {
        assert!(credential.description.is_some());
        // Every one of them is needed, not only the key.
        assert!(render_network_http_command(yaml.clone(), "turn_on".into(), held.clone()).is_err());
        let value = match credential.name.as_str() {
            "wyze_mac" => "00005E000001",
            "wyze_enr" => "0123456789abcdef",
            "wyze_model" => "HL_LSL",
            "wyze_firmware_checked" => "yes",
            other => panic!("{other} is not a question this device needs"),
        };
        held.insert(credential.name.clone(), value.into());
    }
    assert_eq!(held.len(), 4);
    let request = render_network_http_command(yaml, "turn_on".into(), held).expect("renders");
    assert_eq!(
        (request.method.as_str(), request.path.as_str()),
        ("POST", "/device_request")
    );
    assert!(request
        .body
        .starts_with(r#"{"request":"set_status","isSendQueue":0,"characteristics":""#));
}

/// Magic Home and the SP108E, from the light card's roles to the frame and
/// back through the status reply.
#[test]
fn hex_framed_tcp_lights_are_driven_and_read_back() {
    use liberated_bread_core::api::device_api::{
        network_entities_for_device, plain_lan_decode_binary_reply, read_network_entity_roles,
        render_network_plain_command, render_network_plain_state_request,
    };
    use std::collections::HashMap;

    let load = |file: &str| {
        let yaml = fs::read_to_string(spec_path(file)).expect("spec reads");
        let surface = network_entities_for_device(yaml.clone(), vec![]).expect("resolves");
        let light = surface.entities.into_iter().next().expect("one light");
        (yaml, light)
    };
    let send = |yaml: &str, light: &NetworkEntityDto, role: &str, values: &[(&str, &str)]| {
        let action = light
            .actions
            .iter()
            .find(|a| a.role == role)
            .unwrap_or_else(|| panic!("no {role}"));
        let mut all: HashMap<String, String> = action
            .fixed_params
            .iter()
            .map(|f| (f.param.clone(), f.value.clone()))
            .collect();
        all.extend(values.iter().map(|(k, v)| (k.to_string(), v.to_string())));
        render_network_plain_command(yaml.to_string(), action.command_name.clone(), all)
            .unwrap_or_else(|e| panic!("{role}: {e}"))
            .payload
    };
    let roles = |light: &NetworkEntityDto| -> Vec<String> {
        light.actions.iter().map(|a| a.role.clone()).collect()
    };
    let read = |yaml: &str, light: &NetworkEntityDto, reply: Vec<u8>| -> HashMap<String, String> {
        let request =
            render_network_plain_state_request(yaml.to_string(), light.state_command.clone())
                .expect("a state request");
        assert_eq!(request.reply_length as usize, reply.len());
        let reply = plain_lan_decode_binary_reply(request.payload, reply);
        assert!(reply.is_reply);
        read_network_entity_roles(yaml.to_string(), light.name.clone(), reply.fields)
            .expect("reads")
            .into_iter()
            .map(|r| (r.role, r.reading.raw))
            .collect()
    };

    let (yaml, light) = load("magic-home-zengge-wifi.yaml");
    assert_eq!(roles(&light), ["turn_on", "turn_off", "set_color"]);
    assert_eq!(
        send(&yaml, &light, "turn_on", &[]),
        [0x71, 0x23, 0x0F, 0xA3]
    );
    // The spec's own check value, with the white emitter left dark.
    assert_eq!(
        send(
            &yaml,
            &light,
            "set_color",
            &[("red", "255"), ("green", "0"), ("blue", "0")]
        ),
        [0x31, 0xFF, 0x00, 0x00, 0x00, 0xF0, 0x0F, 0x2F]
    );
    let mut reply = vec![0x81, 0x33, 0x24, 0x61, 0, 0x10, 1, 2, 3, 0, 4, 0, 0xF0];
    reply.push(reply.iter().fold(0u8, |s: u8, b| s.wrapping_add(*b)));
    let state = read(&yaml, &light, reply);
    assert_eq!(state["is_on"], "0");
    assert_eq!(state["green"], "2");

    let (yaml, light) = load("led-shop-sp108e.yaml");
    assert_eq!(
        roles(&light),
        ["toggle", "set_brightness", "set_color", "set_effect"],
        "one power key is a toggle"
    );
    assert_eq!(
        send(&yaml, &light, "set_brightness", &[("level", "128")]),
        [0x38, 0x80, 0x00, 0x00, 0x2A, 0x83]
    );
    let mut reply = vec![0u8; 17];
    (reply[0], reply[1], reply[4], reply[16]) = (0x38, 1, 0x40, 0x83);
    let state = read(&yaml, &light, reply.clone());
    assert_eq!(state["is_on"], "1");
    assert_eq!(state["brightness"], "64");
    let request = [0x38, 0, 0, 0, 0x10, 0x83];
    assert!(plain_lan_decode_binary_reply(request.to_vec(), reply.clone()).is_reply);
    reply[16] = 0;
    assert!(
        !plain_lan_decode_binary_reply(request.to_vec(), reply.clone()).is_reply,
        "a frame that does not close as the spec says is not one"
    );
}

/// The SPOTLED spec, which names no handler and binds no commands, comes out
/// as a panel that takes pictures and animations and has both its settings.
#[test]
fn the_vendored_spotled_panel_is_driven() {
    use liberated_bread_core::api::device_api::{
        encode_command_exchange, encode_command_writes, encode_image_animation, encode_image_frame,
        load_device_spec, panel_probe, panel_resolution_from_reply,
    };
    use std::collections::HashMap;

    let yaml = fs::read_to_string(spec_path("spotled-led-panel.yaml")).expect("spec reads");
    let dto = load_device_spec(yaml.clone()).expect("loads");
    let upload = dto.image_upload.expect("a pixel surface");
    assert!(upload.encodable && upload.animated_upload && upload.resolution_device_reported);

    let probe = panel_probe(yaml.clone(), 0).unwrap().expect("a size query");
    assert_eq!(probe.bytes, [0x04, 0x12, 0x00, 0x00]);
    let info = vec![0x0D, 0x13, 0, 1, 0, 0, 0x60, 0, 0x10, 0xFF, 0x14, 0x64, 1];
    let size = panel_resolution_from_reply(yaml.clone(), vec![info])
        .unwrap()
        .expect("a size");
    assert_eq!((size.width, size.height), (96, 16));
    // The spec states no maximum, so a size no panel has is still refused.
    let huge = vec![
        0x0D, 0x13, 0, 1, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x14, 0x64, 1,
    ];
    assert!(panel_resolution_from_reply(yaml.clone(), vec![huge])
        .unwrap()
        .is_none());

    let red = [255u8, 0, 0].repeat(96 * 16);
    let still = encode_image_frame(yaml.clone(), 96, 16, red.clone(), 0, 244).unwrap();
    assert_eq!(still.writes.len(), 2, "start and finish");
    // The length both frames state is the whole payload's.
    let stream = still.stream.expect("the payload");
    let total = (stream.bytes.len() as u32).to_be_bytes();
    assert_eq!(
        still.writes[0].bytes,
        [&[0x0A, 1, 0, 1, 0x80, 4][..], &total].concat()
    );
    assert_eq!(
        still.writes[1].bytes,
        [&[0x0A, 3, 0, 1, 0x80, 4][..], &total].concat()
    );
    assert_eq!(stream.before_write, 1);
    assert_eq!(stream.chunk, 182, "never more than the captured app sent");
    assert_eq!(stream.resume_prefix, [0x0A, 0xFF, 0, 1, 0x80, 4]);
    let loop_plan =
        encode_image_animation(yaml.clone(), 96, 16, vec![red.clone(); 3], 200, 100).unwrap();
    let stream = loop_plan.stream.expect("the payload");
    assert_eq!((stream.bytes.len(), stream.chunk), (13_902, 100));

    // Both settings resolve, and go out as a transfer and never as a write.
    for (entity, role, param, value, record) in [
        (
            "LED Panel",
            "set_brightness",
            "brightness",
            50.0,
            vec![0, 0, 0, 8, 0, 14, 50, 0x48],
        ),
        (
            "Screen Mode",
            "select_option",
            "mode",
            2.0,
            vec![0, 0, 0, 10, 0, 15, 2, 0, 0, 0x1B],
        ),
    ] {
        let action = dto
            .entities
            .iter()
            .find(|e| e.name == entity)
            .and_then(|e| e.actions.iter().find(|a| a.role == role))
            .unwrap_or_else(|| panic!("{entity} resolves no {role}"));
        let command = action.command_name.clone().expect("a command");
        let params = HashMap::from([(param.to_string(), value)]);
        let plan = encode_command_exchange(
            Some(yaml.clone()),
            Some(action.service_uuid.clone()),
            action.characteristic_uuid.clone(),
            command.clone(),
            params.clone(),
            244,
        )
        .unwrap()
        .expect("an exchange");
        assert_eq!(plan.stream.expect("the record").bytes[15..], record);
        assert!(encode_command_writes(
            Some(yaml.clone()),
            Some(action.service_uuid.clone()),
            action.characteristic_uuid.clone(),
            command,
            params,
        )
        .is_err());
    }
    // An ordinary command is not one.
    let bulb = fs::read_to_string(spec_path("ipixel-color-led-panel.yaml")).unwrap();
    assert!(encode_command_exchange(
        Some(bulb),
        None,
        "0000fa02-0000-1000-8000-00805f9b34fb".to_string(),
        "power_on".to_string(),
        HashMap::new(),
        244,
    )
    .unwrap()
    .is_none());
}

/// The iPixel spec describes its uploads in prose and declares no surface for
/// them; the app draws one all the same.
#[test]
fn the_vendored_ipixel_panel_takes_pictures() {
    use liberated_bread_core::api::device_api::{
        encode_image_animation, encode_image_frame, load_device_spec, panel_probe,
    };

    let yaml = fs::read_to_string(spec_path("ipixel-color-led-panel.yaml")).expect("spec reads");
    let upload = load_device_spec(yaml.clone())
        .expect("loads")
        .image_upload
        .expect("a pixel surface");
    assert!(upload.encodable && upload.animated_upload && upload.resolution_device_reported);
    let probe = panel_probe(yaml.clone(), 3661).unwrap().expect("a query");
    assert_eq!(probe.bytes, [8, 0, 1, 0x80, 1, 1, 1, 0]);

    let blue = [0u8, 0, 255].repeat(32 * 32);
    let still = encode_image_frame(yaml.clone(), 32, 32, blue.clone(), 0, 509).unwrap();
    assert_eq!(still.writes[0].bytes[2..5], [0x02, 0x00, 0x00]);
    let moving = encode_image_animation(yaml, 32, 32, vec![blue; 2], 100, 509).unwrap();
    assert_eq!(moving.writes[0].bytes[2..5], [0x03, 0x00, 0x00]);
    assert_eq!(moving.writes[0].bytes[15..21], *b"GIF89a");
}

/// Decrypt one block with the spec's own key, as a device would.
fn ecb_decrypt(key: [u8; 16], ciphertext: &[u8]) -> [u8; 16] {
    use aes::cipher::{BlockCipherDecrypt, KeyInit};
    let mut block: [u8; 16] = ciphertext.try_into().expect("one cipher block");
    aes::Aes128::new(&key.into()).decrypt_block((&mut block).into());
    block
}

const HEATON_COMMAND: &str = "d44bc439-abfd-45a2-b575-925416129600";
/// `32672f7974ad43451d9c6c894a0e8764`, as shining-mask and shining-glasses state it.
const MASK_FAMILY_KEY: [u8; 16] = [
    0x32, 0x67, 0x2F, 0x79, 0x74, 0xAD, 0x43, 0x45, 0x1D, 0x9C, 0x6C, 0x89, 0x4A, 0x0E, 0x87, 0x64,
];
/// `34522a5b7a6e492c08090a9d8d2a23f8`, as ideal-led and magic-display state it.
const IDEAL_FAMILY_KEY: [u8; 16] = [
    0x34, 0x52, 0x2A, 0x5B, 0x7A, 0x6E, 0x49, 0x2C, 0x08, 0x09, 0x0A, 0x9D, 0x8D, 0x2A, 0x23, 0xF8,
];

/// The other half of the test above: a static key the spec states in full, and
/// a padding its family states, make the same kind of card work.
#[test]
fn static_ecb_specs_resolve_their_entity_actions() {
    use liberated_bread_core::api::device_api::load_device_spec;

    for (file, entity, roles) in [
        (
            "ideal-led.yaml",
            "Pixel String",
            &["set_brightness", "set_color", "turn_off", "turn_on"][..],
        ),
        ("shining-mask.yaml", "Mask Display", &["set_brightness"][..]),
        (
            "shining-glasses.yaml",
            "Glasses Display",
            &["set_brightness"][..],
        ),
        (
            "magic-display.yaml",
            "LED Display",
            &["set_brightness", "turn_off", "turn_on"][..],
        ),
    ] {
        let yaml = fs::read_to_string(spec_path(file)).expect("readable");
        let dto = load_device_spec(yaml).unwrap_or_else(|e| panic!("{file}: {e}"));
        let found = dto
            .entities
            .iter()
            .find(|e| e.name == entity)
            .unwrap_or_else(|| panic!("{file} keeps '{entity}'"));
        for role in roles {
            assert!(
                found.actions.iter().any(|a| &a.role == role),
                "{file}: '{entity}' should resolve {role}, got {:?}",
                found.actions.iter().map(|a| &a.role).collect::<Vec<_>>()
            );
        }
    }
}

/// What a vendored spec encodes decrypts, under the key the spec states, to the
/// plaintext the spec states, padded the way the spec's family says.
#[test]
fn static_ecb_specs_encode_their_spelled_out_plaintext() {
    use liberated_bread_core::api::device_api::encode_command;
    use std::collections::HashMap;

    let encode = |file: &str, command: &str, params: &[(&str, f64)]| {
        let yaml = fs::read_to_string(spec_path(file)).expect("readable");
        let params: HashMap<String, f64> =
            params.iter().map(|(k, v)| (k.to_string(), *v)).collect();
        encode_command(
            Some(yaml),
            None,
            HEATON_COMMAND.to_string(),
            command.to_string(),
            params,
        )
        .unwrap_or_else(|e| panic!("{file} {command}: {e}"))
    };
    let colour = [
        ("red", 0x10 as f64),
        ("green", 0x20 as f64),
        ("blue", 0x30 as f64),
    ];

    // ideal-led: COLO in G, R, B order, zero-padded. Ciphertext from openssl.
    let wire = encode("ideal-led.yaml", "set_color", &colour);
    assert_eq!(
        wire,
        [
            0xDD, 0x71, 0x3C, 0x0D, 0xF5, 0xB3, 0x7F, 0x55, 0xA9, 0xCC, 0x1D, 0x7F, 0xD6, 0xED,
            0x05, 0xBE
        ]
    );
    assert_eq!(
        ecb_decrypt(IDEAL_FAMILY_KEY, &wire),
        *b"\x07COLO\x20\x10\x30\0\0\0\0\0\0\0\0"
    );
    assert_eq!(
        ecb_decrypt(IDEAL_FAMILY_KEY, &encode("ideal-led.yaml", "power_on", &[])),
        *b"\x05TURN\x01\0\0\0\0\0\0\0\0\0\0"
    );

    // magic-display: `[length, ASCII_CMD..., params..., zero_pad]`. From openssl.
    assert_eq!(
        encode("magic-display.yaml", "led_on", &[]),
        [
            0xEB, 0xD3, 0x72, 0xED, 0x98, 0x85, 0x73, 0x17, 0xF2, 0xF5, 0x4C, 0xD2, 0x13, 0x0F,
            0xDC, 0x9C
        ]
    );

    // shining-glasses: the mask's key, under the handler it shares with Magic
    // Display. From openssl.
    assert_eq!(
        encode(
            "shining-glasses.yaml",
            "set_brightness",
            &[("brightness", 0x80 as f64)]
        ),
        [
            0x80, 0x9F, 0x3D, 0xA6, 0x17, 0x71, 0x41, 0x50, 0x1B, 0x24, 0xE3, 0x73, 0x33, 0x50,
            0x32, 0x55
        ]
    );

    // shining-mask: the tail is filler, nonzero, and the same every time.
    let wire = encode("shining-mask.yaml", "set_foreground_color", &colour);
    assert_eq!(
        wire,
        encode("shining-mask.yaml", "set_foreground_color", &colour),
        "the pad must not make the output nondeterministic"
    );
    let block = ecb_decrypt(MASK_FAMILY_KEY, &wire);
    assert_eq!(block[..7], [0x06, 0x46, 0x43, 0x01, 0x10, 0x20, 0x30]);
    assert!(
        block[7..].iter().all(|b| *b != 0),
        "not zeros: {block:02X?}"
    );
}

/// Every command these four specs declare either encodes to one cipher block or
/// says why it cannot. None of them fails only when pressed.
#[test]
fn every_offered_static_ecb_command_encodes_to_one_block() {
    use liberated_bread_core::codec::types::unsupported_write_kind;
    use liberated_bread_core::protocol::generic::GenericProtocol;
    use liberated_bread_core::protocol::traits::DeviceProtocol;
    use std::collections::HashMap;
    use std::sync::Arc;

    for file in [
        "ideal-led.yaml",
        "shining-mask.yaml",
        "shining-glasses.yaml",
        "magic-display.yaml",
    ] {
        let spec = parse_device_spec(&fs::read_to_string(spec_path(file)).expect("readable"))
            .unwrap_or_else(|e| panic!("{file}: {e:?}"));
        let protocol = GenericProtocol::new(Arc::new(spec.clone()));
        let mut sent = 0;
        for service in &spec.services {
            for characteristic in &service.characteristics {
                for (name, command) in characteristic.commands.iter().flatten() {
                    if characteristic.encryption.is_none() {
                        continue;
                    }
                    // Magic Display keeps this entry to say the command is not
                    // in its app. It has no bytes, and is refused for that.
                    if name == "multi_frame_animation_start" {
                        assert!(unsupported_write_kind(characteristic, command).is_some());
                        continue;
                    }
                    assert_eq!(
                        unsupported_write_kind(characteristic, command),
                        None,
                        "{file} {name}"
                    );
                    let params: HashMap<String, f64> = command
                        .parameters
                        .iter()
                        .flat_map(|set| set.params.keys())
                        .map(|k| (k.clone(), 1.0))
                        .collect();
                    let wire = protocol
                        .encode_command(&characteristic.uuid, name, &params)
                        .unwrap_or_else(|e| panic!("{file} {name}: {e}"));
                    assert_eq!(wire.len(), 16, "{file} {name}");
                    sent += 1;
                }
            }
        }
        assert!(sent >= 5, "{file}: saw only {sent} encrypted commands");
    }
}

/// seeblue binds both of its dialects, and a card's command comes out wrapped
/// in the envelope the framing block describes.
#[test]
fn seeblue_commands_bind_and_go_out_in_their_envelope() {
    use liberated_bread_core::api::device_api::{encode_command, load_device_spec};
    use std::collections::HashMap;

    const TX: &str = "0000ffe9-0000-1000-8000-00805f9b34fb";
    let yaml = fs::read_to_string(spec_path("seeblue-motorcycle-led.yaml")).expect("readable");

    let dto = load_device_spec(yaml.clone()).expect("seeblue loads");
    let lights: Vec<_> = dto
        .entities
        .iter()
        .filter(|e| e.name == "Motorcycle LEDs")
        .collect();
    assert_eq!(lights.len(), 2, "one light per dialect");
    for light in lights {
        for role in ["turn_on", "turn_off", "set_brightness", "set_color"] {
            assert!(
                light.actions.iter().any(|a| a.role == role),
                "seeblue should resolve {role}, got {:?}",
                light.actions.iter().map(|a| &a.role).collect::<Vec<_>>()
            );
        }
    }

    let params = |pairs: &[(&str, f64)]| -> HashMap<String, f64> {
        pairs.iter().map(|(k, v)| (k.to_string(), *v)).collect()
    };
    // `sn` names the index, for a pinned frame. Sum of the frame after 0x95 is
    // 06 07 01 01 10 20 30 = 0x6F, whose two's complement is 0x91.
    assert_eq!(
        encode_command(
            Some(yaml.clone()),
            None,
            TX.to_string(),
            "direct_set_color_1".to_string(),
            params(&[("red", 16.0), ("green", 32.0), ("blue", 48.0), ("sn", 7.0)]),
        )
        .unwrap(),
        [0x95, 0x06, 0x07, 0x01, 0x01, 0x10, 0x20, 0x30, 0x91]
    );
    // Protocol 0x10 comes from the command, not the packet's leading 0x05.
    assert_eq!(
        encode_command(
            Some(yaml.clone()),
            None,
            TX.to_string(),
            "ledglow_v2_power_off".to_string(),
            params(&[("sn", 0.0)]),
        )
        .unwrap(),
        [0x95, 0x05, 0x00, 0x10, 0x05, 0x00, 0x00, 0xE6]
    );
    // A card names no index, and each send still gets a fresh one.
    let send = || {
        encode_command(
            Some(yaml.clone()),
            None,
            TX.to_string(),
            "direct_power_off".to_string(),
            HashMap::new(),
        )
        .unwrap()
    };
    let (first, second) = (send(), send());
    assert_ne!(first[2], second[2], "message_index must advance");
    assert_eq!(first[1..].iter().fold(0u8, |a, b| a.wrapping_add(*b)), 0);
}

/// The MXW01's whole plan through the FFI surface the print flow uses.
#[test]
fn vendored_mxw01_spec_prints_through_its_declared_channels() {
    use liberated_bread_core::api::device_api::{encode_image_frame, load_device_spec};

    let yaml = fs::read_to_string(spec_path("cat-printer-mxw01.yaml")).expect("readable");
    let dto = load_device_spec(yaml.clone()).expect("mxw01 loads");
    let image = dto.image_upload.expect("declares image_upload");
    assert_eq!(image.handler.as_deref(), Some("cat_printer_mxw01"));
    assert!(image.encodable);

    let plan = encode_image_frame(yaml, 384, 1, vec![0u8; 384 * 3], 0, 244).unwrap();
    assert_eq!(plan.service_uuid, "0000ae30-0000-1000-8000-00805f9b34fb");
    let wait = &plan.reply_waits[0];
    assert_eq!(wait.after_write, 1);
    assert_eq!(wait.must_carry_offset, 6);
    assert_eq!(wait.must_carry.as_deref(), Some(&[0u8][..]));
    assert!(plan.reply_waits[1].must_carry.is_none());
    assert_eq!(plan.completion_poll.as_ref().unwrap().before_write, 1);
    // A black row is all ones, and the padding is blank.
    assert_eq!(plan.writes[2].bytes, vec![0xFF; 48]);
    assert_eq!(plan.writes[3].bytes, vec![0x00; 48]);
}

/// Every LOY SPACE panel spec names the handler and is drivable through it:
/// the upload encodes, and the brightness entity sends a real frame. The
/// characteristic's `framing` block used to make all of this unsendable.
#[test]
fn popled_panels_upload_and_take_commands() {
    use liberated_bread_core::api::device_api::{
        encode_command, encode_image_animation, encode_image_frame, load_device_spec, panel_probe,
    };
    use std::collections::HashMap;

    for file in [
        "autobaba-led-backpack.yaml",
        "nyan-bt-image-controller.yaml",
        "led-space.yaml",
    ] {
        let path = spec_path(file);
        let yaml =
            fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()));
        let dto = load_device_spec(yaml.clone()).unwrap_or_else(|e| panic!("{file}: {e}"));

        let upload = dto.image_upload.as_ref().expect("declares an image upload");
        assert!(upload.encodable, "{file}: upload encodable");
        assert!(upload.animated_upload, "{file}: holds animations");
        assert!(
            upload.resolution_device_reported,
            "{file}: size is reported"
        );

        let plan = encode_image_frame(yaml.clone(), 8, 8, vec![0x40; 8 * 8 * 3], 0, 244)
            .unwrap_or_else(|e| panic!("{file}: {e}"));
        assert_eq!(plan.service_uuid, "0000fff0-0000-1000-8000-00805f9b34fb");
        assert!(!plan.reply_waits.is_empty(), "{file}: waits for each ack");
        encode_image_animation(
            yaml.clone(),
            8,
            8,
            vec![vec![0x40; 192], vec![0x80; 192]],
            8000,
            244,
        )
        .unwrap_or_else(|e| panic!("{file}: {e}"));
        assert!(
            panel_probe(yaml.clone(), 0).unwrap().is_some(),
            "{file}: probe"
        );

        let entity = dto
            .entities
            .iter()
            .find(|e| e.platform.as_deref() == Some("light"))
            .unwrap_or_else(|| panic!("{file}: no light entity"));
        let action = entity
            .actions
            .iter()
            .find(|a| a.role == "set_brightness")
            .unwrap_or_else(|| panic!("{file}: brightness did not bind"));
        assert_eq!(action.user_params, ["brightness"], "{file}");
        let bytes = encode_command(
            Some(yaml.clone()),
            Some(action.service_uuid.clone()),
            action.characteristic_uuid.clone(),
            action.command_name.clone().unwrap(),
            HashMap::from([("brightness".to_string(), 15.0)]),
        )
        .unwrap_or_else(|e| panic!("{file}: {e}"));
        // Sequence 0 where the bench's was 1, so one less in the checksum.
        assert_eq!(
            bytes,
            [
                0xAA, 0x55, 0xFF, 0xFF, 0x0A, 0x00, 0x00, 0x00, 0xC1, 0x02, 0x06, 0x02, 0x00, 0x0F,
                0xE1, 0x03
            ],
            "{file}"
        );
    }
}

/// The BIO-key lock's Unlock is drawn, and sends only once its password is
/// stored: missing or cut short, the encoder refuses rather than guesses.
#[test]
fn the_biokey_unlock_sends_only_with_its_stored_password() {
    use liberated_bread_core::api::device_api::{
        credentials_for_device, encode_command_exchange, encode_command_writes_with_credentials,
        load_device_spec,
    };

    let yaml =
        fs::read_to_string(spec_path("biokey-touchlock-fingerprint-lock.yaml")).expect("readable");
    let dto = load_device_spec(yaml.clone()).expect("biokey should load");
    let action = dto
        .entities
        .iter()
        .find(|e| e.name == "Unlock")
        .and_then(|e| e.actions.first())
        .expect("Unlock is drawn");
    let command = action.command_name.clone().expect("a named command");
    let key = credentials_for_device(yaml.clone())
        .expect("reads")
        .into_iter()
        .find(|c| c.needed_by.contains(&command))
        .expect("the panel knows what to ask for");
    assert!(key.must_be_asked_for);

    let send = |held: Option<Vec<u8>>| {
        encode_command_writes_with_credentials(
            yaml.clone(),
            Some(action.service_uuid.clone()),
            action.characteristic_uuid.clone(),
            command.clone(),
            HashMap::new(),
            held.map(|v| (key.name.clone(), v)).into_iter().collect(),
        )
    };
    assert!(send(None).is_err());
    assert!(send(Some(vec![0x11; 7])).is_err());
    // (0x5A - 16 * 0x11) & 0xFF = 0x4A closes the frame.
    let mut frame = vec![0x00, 0x00];
    frame.extend([0x11; 16]);
    frame.extend([0x00, 0x4A]);
    assert_eq!(send(Some(vec![0x11; 8])).unwrap(), [frame]);
    // Asked before every send, and must not fail for want of the password.
    assert!(encode_command_exchange(
        Some(yaml.clone()),
        Some(action.service_uuid.clone()),
        action.characteristic_uuid.clone(),
        command.clone(),
        HashMap::new(),
        20,
    )
    .expect("not an exchange")
    .is_none());
}

/// The real vendored SmartDawn spec must encode a doodle image frame end to
/// end. This is the regression guard the hand-written daniao unit tests could
/// not be: a stripped test spec once hid that the shipped `doodle_start`
/// template ended in an unencodable `{payload}` param, which broke every image
/// send on real hardware while the unit tests stayed green.
#[test]
fn smartdawn_spec_encodes_a_doodle_frame() {
    use liberated_bread_core::api::device_api::encode_image_frame;

    let yaml = fs::read_to_string(spec_path("smartdawn-smart-lights.yaml"))
        .expect("smartdawn spec should be readable");
    // 20x20 two-colour canvas at frame 0: opens the session (ui_end_sync +
    // doodle_start, both resolved FROM the spec's command templates) then
    // streams a TUTU_RESTORE chunk.
    let mut rgb = vec![0u8; 20 * 20 * 3];
    for i in (0..rgb.len()).step_by(3) {
        rgb[i] = 0x10; // one non-black colour so there are two palette entries
    }
    let plan = encode_image_frame(yaml, 20, 20, rgb, 0, 509)
        .expect("the real smartdawn spec must encode a doodle frame");
    assert!(
        plan.writes.len() >= 3,
        "frame 0 = ui_end_sync + doodle_start + >=1 chunk"
    );
    // The session-open writes go to the DDP command characteristic.
    assert_eq!(
        plan.writes[0].characteristic_uuid,
        "01020074-1972-1925-3022-077119514e44"
    );
}

/// The shipped SmartDawn spec, not the stripped fixture, states its own
/// upload choreography.
///
/// The handler reads `session_open`, the feature's `channel_tag` and the bulk
/// channel's `max_chunk_size`, and falls back to what it used to hardcode when
/// a spec is silent — which means a vendored spec that stopped declaring them
/// would keep working and nothing would say so. This is the test that notices:
/// it asserts the real catalogue still carries the declarations, so the
/// fallbacks stay a compatibility path for older third-party packs rather than
/// quietly becoming the way SmartDawn works again.
#[test]
fn the_vendored_smartdawn_spec_declares_its_own_upload_flow() {
    let spec = parse_device_spec(
        &fs::read_to_string(spec_path("smartdawn-smart-lights.yaml"))
            .expect("smartdawn spec should be readable"),
    )
    .expect("smartdawn spec should parse");

    let feature = spec
        .features
        .iter()
        .find(|f| f.feature_type == "image_upload")
        .expect("smartdawn declares an image_upload feature");
    let session_open = feature
        .session_open
        .as_ref()
        .expect("smartdawn states its opener sequence rather than leaving it to a fallback");
    assert_eq!(
        session_open.as_slice(),
        ["ui_end_sync", "doodle_start"],
        "the opener pair verified on hardware — M_DEV_START blanks the canvas"
    );
    assert_eq!(
        feature.channel_tag,
        Some(0x04),
        "an image upload is a full-canvas redraw, so it writes under TUTU_RESTORE"
    );
    for name in session_open {
        assert!(
            spec.services
                .iter()
                .any(|s| s.characteristics.iter().any(|c| c
                    .commands
                    .as_ref()
                    .is_some_and(|m| m.contains_key(name.as_str())))),
            "session_open names {name:?}, which the spec's commands do not define"
        );
    }

    let bulk = spec
        .services
        .iter()
        .flat_map(|s| &s.characteristics)
        .find(|c| c.uuid.starts_with("02020074"))
        .expect("smartdawn declares the BIN bulk characteristic");
    let framing = bulk.framing.as_ref().expect("BIN declares framing");
    assert_eq!(
        framing.get("max_chunk_size").and_then(|v| v.as_u64()),
        Some(200),
        "the vendor encoder's chunk ceiling belongs in the spec, not the handler"
    );
}

/// The SmartDawn `light` entity resolves power and brightness, and encodes them
/// as FRAMED writes — the whole point of teaching the encodability gate that an
/// implemented `daniao_fragment` scheme is not a blocker. Before that, every
/// command on the DDP Write characteristic was dropped as an unimplemented
/// transform and the light tile had no controls at all.
#[test]
fn smartdawn_light_exposes_framed_power_and_brightness() {
    use liberated_bread_core::api::device_api::{encode_command, load_device_spec};

    let yaml = fs::read_to_string(spec_path("smartdawn-smart-lights.yaml"))
        .expect("smartdawn spec should be readable");

    let dto = load_device_spec(yaml.clone()).expect("smartdawn spec loads");
    let light = dto
        .entities
        .iter()
        .find(|e| e.platform.as_deref() == Some("light"))
        .expect("smartdawn declares a light entity");
    let roles: Vec<&str> = light.actions.iter().map(|a| a.role.as_str()).collect();
    for role in ["turn_on", "turn_off", "set_brightness"] {
        assert!(
            roles.contains(&role),
            "the light must resolve {role} now that daniao_fragment is honoured; got {roles:?}"
        );
    }

    // And the resolved power command encodes to a fragment-framed packet, not
    // raw template bytes the controller would ignore.
    let turn_on = light
        .actions
        .iter()
        .find(|a| a.role == "turn_on")
        .expect("resolved above");
    let bytes = encode_command(
        Some(yaml),
        Some(turn_on.service_uuid.clone()),
        turn_on.characteristic_uuid.clone(),
        turn_on
            .command_name
            .clone()
            .expect("power_on names a command"),
        std::collections::HashMap::new(),
    )
    .expect("power_on encodes now that the framing scheme is implemented");
    // 4-byte fragment header [serial, total, remaining, tag] then F0 04 …; the
    // power-on mt (09 D2) sits at DNX offset 6 -> whole-packet offset 10.
    assert_eq!(
        &bytes[0..4],
        &[0, 1, 0, 0],
        "fragment header wraps the command"
    );
    assert_eq!(bytes[4], 0xF0, "DNX flag follows the fragment header");
    assert_eq!(&bytes[10..12], &[0x09, 0xD2], "M_SET_POWERON");
}

/// The catalogue's own uses of the keys this app newly honours.
///
/// Each of these was carrying real information that reached nothing: the
/// endianness declarations were written into a key the BLE schema did not
/// define, Gerbing's icons and Hotwired's precision had no consumer, and the
/// two locator commands were found — when they were found — by matching on
/// their names. Pinning them against the vendored catalogue rather than a
/// fixture is the point: a hand-written fixture would keep passing after an
/// upstream refresh dropped the key.
#[test]
fn vendored_specs_exercise_the_newly_honoured_keys() {
    let read = |name: &str| {
        let path = spec_path(name);
        parse_device_spec(
            &fs::read_to_string(&path)
                .unwrap_or_else(|e| panic!("reading {}: {e}", path.display())),
        )
        .unwrap_or_else(|e| panic!("{name} should parse: {e:?}"))
    };

    // xiaomi-miflora states `endianness: little` on five fields. All little,
    // so the reading is the same either way — what matters is that the key
    // now parses into something the decoder consults rather than being
    // dropped on the floor.
    let miflora = read("xiaomi-miflora.yaml");
    let (_, realtime) = miflora
        .find_decodable_characteristic("00001a01-0000-1000-8000-00805f9b34fb")
        .expect("miflora declares the realtime sensor characteristic");
    let fields = realtime.format.as_ref().expect("format block");
    let stated: Vec<_> = fields.iter().filter(|f| f.endianness.is_some()).collect();
    assert!(
        !stated.is_empty(),
        "miflora should still declare endianness on its multi-byte fields"
    );
    for field in stated {
        assert!(
            !field.is_big_endian(),
            "{} is big-endian upstream now; the decoder handles it, but the \
             reading it produces has changed and wants checking",
            field.name
        );
    }

    // gerbing-thermogauge asks for an icon on its heat levels: `number`
    // entities with no device_class that implies a heater.
    let gerbing = read("gerbing-thermogauge.yaml");
    let iconed: Vec<_> = gerbing
        .entities
        .iter()
        .filter(|e| e.icon.is_some())
        .collect();
    assert!(
        !iconed.is_empty(),
        "gerbing should still declare entity icons"
    );
    assert!(
        iconed
            .iter()
            .all(|e| e.icon.as_deref() == Some("mdi:heat-wave")),
        "gerbing's icons changed upstream; check lib/core/entity_icon.dart \
         maps the new name"
    );

    // hotwired-heated-gear declares precision on its climate control.
    let hotwired = read("hotwired-heated-gear.yaml");
    assert!(
        hotwired.entities.iter().any(|e| e.precision.is_some()),
        "hotwired should still declare entity precision"
    );

    // The two commands upstream marks as locators. Both must stay FIXED:
    // a find button is one tap, so a command needing a user-supplied
    // parameter cannot be offered as one however it is labelled.
    for (file, uuid, command, kind) in [
        (
            "xiaomi-miflora.yaml",
            "00001a00-0000-1000-8000-00805f9b34fb",
            "blink_led",
            LocateKind::Flash,
        ),
        (
            "m6-fitness-band.yaml",
            "6e400002-b5a3-f393-e0a9-e50e24dcca9d",
            "find_me",
            LocateKind::Both,
        ),
    ] {
        let spec = read(file);
        let (_, characteristic) = spec
            .find_characteristic(uuid)
            .unwrap_or_else(|| panic!("{file} should declare {uuid}"));
        let cmd = &characteristic
            .commands
            .as_ref()
            .unwrap_or_else(|| panic!("{file}: {uuid} should carry commands"))[command];
        assert_eq!(
            cmd.locate_kind(),
            Some(kind),
            "{file}: {command} should still declare itself a {kind:?} locator"
        );
        assert!(
            cmd.value.is_some(),
            "{file}: {command} must stay a fixed command — a locator is one \
             tap, with no user to supply parameters"
        );
    }
}

/// Two specs this branch made parseable must not reach the UI as ordinary
/// sendable commands.
///
/// Both were unreachable before — the specs did not parse at all — so making
/// them load is exactly when the question arises. Neither can be encoded by
/// this crate today, and the failure mode differs: seeblue's templates are the
/// packet, with the SEEBlue envelope (header, length, sequence, protocol id,
/// checksum) belonging to the characteristic, so raw bytes reach the device as
/// a packet it will not answer. Fardriver's `data` is 1-26 raw octets, and the
/// FFI carries parameters as f64, so there is no value to send at all.
///
/// The rule is the same either way: a command the encoder cannot produce must
/// report itself unencodable rather than enabling a Send that fails — or worse,
/// one that succeeds into malformed bytes.
#[test]
fn specs_this_branch_unlocked_do_not_offer_commands_that_cannot_encode() {
    use liberated_bread_core::codec::types::unsupported_write_kind;

    let read = |name: &str| {
        parse_device_spec(&fs::read_to_string(spec_path(name)).expect("readable"))
            .unwrap_or_else(|e| panic!("{name} should parse: {e:?}"))
    };

    // Every seeblue command goes out in the envelope. Those the gate offers
    // must encode, and those it refuses must say why.
    let seeblue = read("seeblue-motorcycle-led.yaml");
    let protocol = liberated_bread_core::protocol::generic::GenericProtocol::new(
        std::sync::Arc::new(seeblue.clone()),
    );
    let mut checked = 0;
    let mut offered = 0;
    for service in &seeblue.services {
        for characteristic in &service.characteristics {
            let Some(commands) = characteristic.commands.as_ref() else {
                continue;
            };
            for (name, command) in commands {
                checked += 1;
                if unsupported_write_kind(characteristic, command).is_some() {
                    continue;
                }
                offered += 1;
                let params: std::collections::HashMap<String, f64> = command
                    .parameters
                    .iter()
                    .flat_map(|set| set.params.keys())
                    .map(|k| (k.clone(), 1.0))
                    .collect();
                let wire = liberated_bread_core::protocol::traits::DeviceProtocol::encode_command(
                    &protocol,
                    &characteristic.uuid,
                    name,
                    &params,
                )
                .unwrap_or_else(|e| panic!("seeblue {name} is offered but: {e}"));
                assert_eq!(wire[0], 0x95, "seeblue {name} must be in its envelope");
            }
        }
    }
    assert!(
        checked >= 30,
        "expected seeblue's full command set, saw {checked}"
    );
    assert!(
        offered >= 30,
        "expected nearly all of seeblue's commands to be offered, saw {offered}"
    );

    // Fardriver's frame carries a raw byte payload the FFI cannot express.
    let fardriver = read("fardriver-controller.yaml");
    let (_, characteristic) = fardriver
        .find_writable_characteristic("0000ffe1-0000-1000-8000-00805f9b34fb")
        .or_else(|| {
            fardriver.services.iter().find_map(|s| {
                s.characteristics
                    .iter()
                    .find(|c| {
                        c.commands
                            .as_ref()
                            .is_some_and(|m| m.contains_key("write_parameter"))
                    })
                    .map(|c| (s, c))
            })
        })
        .expect("fardriver declares write_parameter somewhere");
    let command = &characteristic.commands.as_ref().unwrap()["write_parameter"];
    let reason = unsupported_write_kind(characteristic, command);
    assert!(
        reason.as_deref().is_some_and(|r| r.contains("data")),
        "write_parameter must name the byte parameter it cannot carry, got {reason:?}"
    );

    // The gate is not a blanket "nothing encodes": a plain templated command on
    // an unframed characteristic is still offered.
    let miflora = read("xiaomi-miflora.yaml");
    let (_, blink_char) = miflora
        .find_writable_characteristic("00001a00-0000-1000-8000-00805f9b34fb")
        .expect("miflora's mode-change characteristic");
    let blink = &blink_char.commands.as_ref().unwrap()["blink_led"];
    assert_eq!(unsupported_write_kind(blink_char, blink), None);
}

/// Six vendored specs declare an `initialization` handshake, and until this
/// branch every one of them was parsed to nowhere: `Service` had no field for
/// the per-service blocks, and the top-level ones sat in `extensions`.
///
/// Driven against the real files because the whole failure was that the
/// catalogue said something nothing read.
#[test]
fn the_vendored_handshakes_reach_the_connect_time_api() {
    use liberated_bread_core::api::device_api::spec_ble_handshake;

    let yaml = |file: &str| {
        fs::read_to_string(spec_path(file)).unwrap_or_else(|e| panic!("reading {file}: {e}"))
    };

    // SpotLED: subscribe to the command characteristic through the GATT
    // client (never CCCD bytes written to FF21 itself), then the official
    // bootstrap's GetVersion, GetDisplayInfo and GetBufferSize as fixed
    // writes, in that order, all addressed to the service that declares them.
    // The queries are answered by notification, so no step is an ATT read.
    let spotled =
        spec_ble_handshake(yaml("spotled-led-panel.yaml")).expect("spotled's handshake resolves");
    assert_eq!(
        spotled.steps.len(),
        4,
        "spotled declares a subscribe and three writes"
    );
    assert!(
        spotled.steps.iter().all(|s| s.service_uuid.as_deref()
            == Some("0000ff20-0000-1000-8000-00805f9b34fb")
            && s.characteristic_uuid == "0000ff21-0000-1000-8000-00805f9b34fb"
            && !s.read),
        "every spotled step is addressed to FF20/FF21 and none reads, got {:?}",
        spotled.steps
    );
    assert!(
        spotled.steps[0].subscribe && spotled.steps[0].write.is_none(),
        "notifications are enabled first, by subscribing: {:?}",
        spotled.steps[0]
    );
    for (step, (bytes, name)) in spotled.steps[1..].iter().zip([
        ([0x04, 0x10, 0x00, 0x00], "GetVersion"),
        ([0x04, 0x12, 0x00, 0x00], "GetDisplayInfo"),
        ([0x04, 0x14, 0x00, 0x00], "GetBufferSize"),
    ]) {
        assert_eq!(step.write.as_deref(), Some(&bytes[..]), "{name}");
    }
    assert!(spotled.steps[1..].iter().all(|s| !s.subscribe));

    // SmartDawn: two subscriptions, opened before anything is sent.
    let smartdawn = spec_ble_handshake(yaml("smartdawn-smart-lights.yaml"))
        .expect("smartdawn's handshake resolves");
    assert_eq!(smartdawn.steps.len(), 2);
    assert!(smartdawn
        .steps
        .iter()
        .all(|s| s.subscribe && s.write.is_none()));

    // Hyperice declares its one step at the TOP level, upper-case, and the
    // service is resolved from the spec's own characteristic list.
    let hyperice = spec_ble_handshake(yaml("hyperice-hypervolt-plus.yaml"))
        .expect("hyperice's handshake resolves");
    assert_eq!(hyperice.steps.len(), 1);
    assert!(hyperice.steps[0].read);
    assert_eq!(
        hyperice.steps[0].service_uuid.as_deref(),
        Some("31cb4500-3c31-4e56-8c2b-e8f479d2b056")
    );

    // Schlage's session resumption is a fresh SPAKE2 exchange per connect,
    // stated in prose: reported, never executed.
    let schlage =
        spec_ble_handshake(yaml("schlage-smart-locks.yaml")).expect("schlage's handshake resolves");
    assert_eq!(schlage.steps.len(), 1, "only the RxData read is executable");
    assert_eq!(
        schlage.described.len(),
        4,
        "the four procedural steps must be reported, not dropped: {:?}",
        schlage.described
    );

    // And the overwhelming majority declares none, so a connect pays nothing.
    let bulb = spec_ble_handshake(yaml("example-bulb.yaml")).expect("the example bulb resolves");
    assert!(bulb.steps.is_empty() && bulb.described.is_empty());
}

/// The ratgdo fleet spans an ESPHome change in how a URL names an entity, so
/// its spec states two paths per action and two topics per reading. Both have
/// to reach the rendered request, or every board on firmware up to 2025.12
/// answers 404 to every tap and every state read.
///
/// Against the real vendored file, because the point is that the CATALOGUE's
/// pairs survive parsing and rendering — a spec edit upstream that drops a
/// `path_fallback`, or a parser that stops reading the key, has to fail here.
#[test]
fn the_vendored_ratgdo_renders_both_spellings_of_its_paths() {
    use liberated_bread_core::api::device_api::{
        render_network_http_command, render_network_http_state_request,
    };

    let yaml =
        || fs::read_to_string(spec_path("ratgdo.yaml")).expect("ratgdo.yaml should be readable");

    let open = render_network_http_command(yaml(), "door_open".into(), Default::default())
        .expect("ratgdo's door_open renders");
    assert_eq!(open.path, "/cover/Door/open");
    assert_eq!(
        open.path_fallback.as_deref(),
        Some("/cover/door/open"),
        "the legacy object_id spelling must ride along, or a pre-2026 board \
         404s on every Open"
    );

    // The state read takes the same pair, off the entity rather than the
    // command: `state_topic` here names a path on the board's own web server.
    let state = render_network_http_state_request(yaml(), "/cover/Door".into(), Default::default())
        .expect("ratgdo's cover state renders");
    assert_eq!(state.path, "/cover/Door");
    assert_eq!(state.path_fallback.as_deref(), Some("/cover/door"));

    // Every ratgdo command states its pair, percent-encoding and all.
    let lock = render_network_http_command(yaml(), "lock_remotes".into(), Default::default())
        .expect("ratgdo's lock_remotes renders");
    assert_eq!(lock.path, "/lock/Lock%20remotes/lock");
    assert_eq!(
        lock.path_fallback.as_deref(),
        Some("/lock/lock_remotes/lock")
    );

    // A spec that states one path gets ONE candidate — nothing may invent a
    // second, because a blind retry is a device that acts twice.
    let roku = fs::read_to_string(spec_path("roku-ecp.yaml")).expect("roku-ecp.yaml readable");
    let keypress = render_network_http_command(roku, "press_power_on".into(), Default::default())
        .expect("roku's power keypress renders");
    assert_eq!(keypress.path, "/keypress/PowerOn");
    assert_eq!(keypress.path_fallback, None);
}

/// The network control surface against the real catalogue: the ratgdo garage
/// door — one of the three `integration: supported` specs — resolves its
/// cover, and an `identify_only` spec resolves an EMPTY surface however many
/// entities it declares.
#[test]
fn vendored_specs_resolve_the_network_surface_honestly() {
    use liberated_bread_core::api::device_api::{
        network_capabilities, network_entities_for_device,
    };

    let yaml = |file: &str| {
        let path = spec_path(file);
        fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()))
    };

    // ratgdo: the stateless cover is admitted on its fixed motions and
    // resolves the full role set over plain HTTP POST.
    let surface = network_entities_for_device(yaml("ratgdo.yaml"), vec![])
        .expect("ratgdo resolves a surface");
    let door = surface
        .entities
        .iter()
        .find(|e| e.name == "Garage Door")
        .expect("ratgdo's Garage Door must be on the surface");
    let roles: Vec<&str> = door.actions.iter().map(|a| a.role.as_str()).collect();
    assert_eq!(
        roles,
        vec![
            "open_cover",
            "close_cover",
            "stop_cover",
            "set_cover_position"
        ]
    );
    assert!(door.actions.iter().all(|a| a.transport == "http"));

    // lutron-caseta declares descriptive entities with prose role bindings,
    // and is identify_only: the surface must be empty with every declared
    // entity counted hidden — a spec edit upstream cannot leak controls
    // past the handoff page.
    let lutron = network_entities_for_device(yaml("lutron-caseta-smart-bridge.yaml"), vec![])
        .expect("lutron resolves");
    assert!(lutron.entities.is_empty());
    assert!(
        !lutron.hidden_names.is_empty(),
        "lutron's declared entities must be counted, not vanished"
    );

    // roku: the ecp2 block's presence is the signed-session capability, and
    // control is definitionally on 8060.
    let roku = network_capabilities(yaml("roku-ecp.yaml")).expect("roku capabilities");
    assert_eq!(roku.signed_session.as_deref(), Some("ecp2"));
    assert_eq!(roku.default_port, Some(8060));
    assert_eq!(roku.default_scheme, None);
}

/// The catalogue's HTTP writes are mostly declared as a literal `body:` with
/// no `arguments:` — WLED, Valetudo, Bose SoundTouch, Divoom — and for a long
/// time the renderer never read that field: every one of those controls was
/// offered, and every press POSTed an empty body. This drives the real files.
#[test]
fn vendored_literal_http_bodies_render_filled_not_empty() {
    use liberated_bread_core::protocol::http;
    use liberated_bread_core::spec::parser::parse_device_spec;
    use std::collections::BTreeMap;

    let spec = |file: &str| {
        let path = spec_path(file);
        let yaml =
            fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()));
        parse_device_spec(&yaml).unwrap_or_else(|e| panic!("{file} parses: {e}"))
    };
    let values = |pairs: &[(&str, &str)]| -> BTreeMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| ((*k).to_string(), (*v).to_string()))
            .collect()
    };

    // WLED: a fixed JSON body, and a `uint8` placeholder in numeric position
    // that must render as a number.
    let wled = spec("wled-controller.yaml");
    let on = http::render_request(&wled, "turn_on", &values(&[])).expect("turn_on renders");
    assert_eq!(on.method, "POST");
    assert_eq!(on.path, "/json/state");
    assert_eq!(on.body, r#"{"on": true}"#);
    let bri = http::render_request(&wled, "set_brightness", &values(&[("brightness", "100")]))
        .expect("set_brightness renders");
    assert_eq!(bri.body, r#"{"bri": 100}"#);
    let fx = http::render_request(&wled, "set_effect", &values(&[("effect", "12")]))
        .expect("set_effect renders");
    assert_eq!(fx.body, r#"{"seg": [{"id": 0, "fx": 12}]}"#);

    // Valetudo: a fixed JSON body on a PUT.
    let valetudo = spec("valetudo.yaml");
    let start = http::render_request(&valetudo, "start", &values(&[])).expect("start renders");
    assert_eq!(start.body, r#"{"action":"start"}"#);

    // Bose SoundTouch: XML bodies, fixed and with an integer placeholder.
    let bose = spec("bose-soundtouch.yaml");
    let power = http::render_request(&bose, "power", &values(&[])).expect("power renders");
    assert_eq!(
        power.body,
        r#"<key state="press" sender="Gabbo">POWER</key>"#
    );
    let volume = http::render_request(&bose, "set_volume", &values(&[("level", "30")]))
        .expect("set_volume renders");
    assert_eq!(volume.body, "<volume>30</volume>");
}

/// A command whose path is an address of its own is never rendered.
///
/// The sender resolves a path against the device's address, so one that names
/// a scheme or an authority (`https://elsewhere/`, `//elsewhere/`) would take
/// the request there, headers and a stored credential with it. A spec for a
/// cloud service may legitimately write one, so finding one is not a failure;
/// rendering it would be.
#[test]
fn a_catalogue_path_off_the_device_is_never_rendered() {
    use liberated_bread_core::protocol::http::render_request;

    let mut on_device = 0;
    for path in vendored_yaml_paths() {
        let file = path.file_name().unwrap().to_string_lossy().into_owned();
        let yaml = fs::read_to_string(&path).expect("spec file should be readable");
        let spec = parse_device_spec(&yaml).unwrap_or_else(|e| panic!("{file} parses: {e}"));
        for (name, command) in &spec.commands {
            if command.transport.as_deref() != Some("http") {
                continue;
            }
            let paths = [&command.path, &command.path_fallback];
            if !paths
                .iter()
                .any(|p| p.as_deref().is_some_and(gaps::points_off_device))
            {
                on_device += 1;
                continue;
            }
            // Every parameter filled, so only the address can refuse it.
            let filled = command
                .parameters
                .keys()
                .map(|parameter| (parameter.clone(), "1".to_string()))
                .collect();
            assert!(
                render_request(&spec, name, &filled).is_err(),
                "{file}: {name} points off the device and would be sent there"
            );
        }
    }
    assert!(
        on_device > 200,
        "expected the catalogue's HTTP commands, found only {on_device}"
    );
}

/// The vendored iDotMatrix spec now reports its image uploads encodable.
///
/// This is the DTO the editor keys off: `encodable` must flip to true the
/// moment the registry carries `idotmatrix_image` — with the spec's own
/// declared bounds — and the encode path must actually produce a plan from
/// the REAL vendored spec, not just from the handler's test fixture (the
/// lesson of the smartdawn stripped-fixture regression above).
#[test]
fn vendored_idotmatrix_spec_is_encodable_with_its_declared_bounds() {
    use liberated_bread_core::api::device_api::{encode_image_frame, load_device_spec};

    let yaml = fs::read_to_string(spec_path("idotmatrix.yaml"))
        .expect("idotmatrix spec should be readable");
    let dto = load_device_spec(yaml.clone()).expect("idotmatrix spec loads");
    let img = dto
        .image_upload
        .expect("idotmatrix declares an image_upload feature");
    assert_eq!(img.handler.as_deref(), Some("idotmatrix_image"));
    assert!(img.encodable, "idotmatrix_image is implemented now");
    assert_eq!((img.max_width, img.max_height), (Some(64), Some(64)));
    assert_eq!(img.format.as_deref(), Some("png"));

    // And the real spec encodes: frame 0 = enter_diy_mode + the framed
    // upload, every write on the 0xFA02 Write Data characteristic, inside
    // the 0x00FA service the spec now places it under.
    let plan = encode_image_frame(yaml, 16, 16, vec![0x20; 16 * 16 * 3], 0, 509)
        .expect("the vendored idotmatrix spec must encode a framed image");
    assert_eq!(plan.service_uuid, "000000fa-0000-1000-8000-00805f9b34fb");
    assert!(plan.writes.len() >= 2, "opener + at least one framed slice");
    assert!(plan
        .writes
        .iter()
        .all(|w| w.characteristic_uuid == "0000fa02-0000-1000-8000-00805f9b34fb"));
    assert_eq!(
        plan.writes[0].bytes,
        vec![0x05, 0x00, 0x04, 0x01, 0x01],
        "the DIY opener's bytes come from the spec's enter_diy_mode template"
    );
}

/// The vendored LED name badge spec now reports its image uploads encodable.
///
/// Same gate as the iDotMatrix test above: the DTO's `encodable` must flip
/// with the registry, carrying the spec's declared bounds (max_height only —
/// badge width is variable by design), and the REAL vendored spec must
/// encode: raw 16-byte chunks on the FEE1 Badge Data characteristic, opening
/// with the header magic the spec's own `write_badge_data` value declares.
#[test]
fn vendored_led_badge_spec_is_encodable_with_its_declared_bounds() {
    use liberated_bread_core::api::device_api::{encode_image_frame, load_device_spec};

    let yaml = fs::read_to_string(spec_path("bluetooth-led-name-badge.yaml"))
        .expect("badge spec should be readable");
    let dto = load_device_spec(yaml.clone()).expect("badge spec loads");
    let img = dto
        .image_upload
        .expect("the badge declares an image_upload feature");
    assert_eq!(img.handler.as_deref(), Some("ledbadge_bitmap"));
    assert!(img.encodable, "ledbadge_bitmap is implemented now");
    assert_eq!((img.max_width, img.max_height), (None, Some(16)));
    assert_eq!(img.format.as_deref(), Some("1bit-bitmap"));

    let plan = encode_image_frame(yaml, 44, 11, vec![0xFF; 44 * 11 * 3], 0, 509)
        .expect("the vendored badge spec must encode a bitmap transfer");
    assert_eq!(plan.service_uuid, "0000fee0-0000-1000-8000-00805f9b34fb");
    assert!(plan
        .writes
        .iter()
        .all(|w| w.characteristic_uuid == "0000fee1-0000-1000-8000-00805f9b34fb"));
    assert!(
        plan.writes.iter().all(|w| w.bytes.len() == 16),
        "the spec's framing.max_chunk_size drives the raw 16-byte chunks"
    );
    // 64-byte header (4 chunks) + 6 stripes x 11 rows = 66 bytes (5 chunks).
    assert_eq!(plan.writes.len(), 9);
    assert_eq!(&plan.writes[0].bytes[..4], b"wang");
}

/// The vendored cat printer spec now reports its image uploads encodable.
///
/// This one is also the gate on the parser's device-nested tolerance:
/// cat-printer.yaml declares `features` and `protocol_handler` under
/// `device:`, so until they were hoisted the spec loaded with no image
/// capability at all — a declared printer rendered as a device with no
/// pixel surface. The DTO must carry the handler and the 384-dot paper
/// bound, and the REAL spec must encode a job onto the 0xAE01 TX
/// characteristic of the identifying 0xAE30 service.
#[test]
fn vendored_cat_printer_spec_is_encodable_with_its_declared_bounds() {
    use liberated_bread_core::api::device_api::{encode_image_frame, load_device_spec};

    let yaml = fs::read_to_string(spec_path("cat-printer.yaml"))
        .expect("cat printer spec should be readable");
    let dto = load_device_spec(yaml.clone()).expect("cat printer spec loads");
    let img = dto
        .image_upload
        .expect("the cat printer declares an image_upload feature (under device:)");
    assert_eq!(img.handler.as_deref(), Some("cat_printer"));
    assert!(img.encodable, "cat_printer is implemented now");
    assert_eq!((img.max_width, img.max_height), (Some(384), Some(65535)));
    assert_eq!(img.format.as_deref(), Some("1bit-bitmap"));

    let plan = encode_image_frame(yaml, 384, 4, vec![0x00; 384 * 4 * 3], 0, 509)
        .expect("the vendored cat printer spec must encode a print job");
    assert_eq!(plan.service_uuid, "0000ae30-0000-1000-8000-00805f9b34fb");
    assert!(plan
        .writes
        .iter()
        .all(|w| w.characteristic_uuid == "0000ae01-0000-1000-8000-00805f9b34fb"));
    // The stream opens with the get_device_state frame the sequence starts
    // on, and its 12 fixed frames + 4 rows are the logical packet count.
    assert_eq!(
        &plan.writes[0].bytes[..9],
        &[0x51, 0x78, 0xA3, 0x00, 0x01, 0x00, 0x00, 0x00, 0xFF]
    );
    assert_eq!(plan.next_frame_index, 16);
}

/// The vendored Fichero / AiYin D11 spec now reports its image uploads
/// encodable.
///
/// Same gate as the cat printer above, and the same device-nested tolerance:
/// this spec declares `features` and `protocol_handler` under `device:` too.
/// The DTO must carry the handler and the 96-dot printhead bound, and the
/// REAL spec must encode a job onto the 0x2AF1 write characteristic of the
/// 0x18F0 service it identifies the printer by — never onto the vendor-app
/// 0xFF00 service, which carries a write characteristic of its own.
#[test]
fn vendored_fichero_d11_spec_is_encodable_with_its_declared_bounds() {
    use liberated_bread_core::api::device_api::{encode_image_frame, load_device_spec};

    let yaml = fs::read_to_string(spec_path("fichero-d11-printer.yaml"))
        .expect("fichero spec should be readable");
    let dto = load_device_spec(yaml.clone()).expect("fichero spec loads");
    let img = dto
        .image_upload
        .expect("the D11 declares an image_upload feature (under device:)");
    assert_eq!(img.handler.as_deref(), Some("fichero_d11"));
    assert!(img.encodable, "fichero_d11 is implemented now");
    assert_eq!((img.max_width, img.max_height), (Some(96), Some(65535)));
    assert_eq!(img.format.as_deref(), Some("1bit-bitmap"));

    let plan = encode_image_frame(yaml, 96, 4, vec![0x00; 96 * 4 * 3], 0, 509)
        .expect("the vendored D11 spec must encode a print job");
    assert_eq!(plan.service_uuid, "000018f0-0000-1000-8000-00805f9b34fb");
    assert!(plan
        .writes
        .iter()
        .all(|w| w.characteristic_uuid == "00002af1-0000-1000-8000-00805f9b34fb"));
    // The stream opens with the AiYin density opcode the documented sequence
    // starts on, and the seven steps are the logical packet count however
    // many BLE writes carry them.
    assert_eq!(
        &plan.writes[0].bytes[..9],
        &[0x10, 0xFF, 0x10, 0x00, 0x01, 0x10, 0xFF, 0x84, 0x00]
    );
    assert_eq!(plan.next_frame_index, 7);
    // 96 dots = 12 bytes/row, so the GS v 0 header states 0C 00 rows of 4.
    let stream: Vec<u8> = plan
        .writes
        .iter()
        .flat_map(|w| w.bytes.iter().copied())
        .collect();
    let at = stream
        .windows(3)
        .position(|w| w == [0x1D, 0x76, 0x30])
        .expect("the raster header is in the stream");
    assert_eq!(
        &stream[at..at + 8],
        &[0x1D, 0x76, 0x30, 0x00, 0x0C, 0x00, 0x04, 0x00]
    );
}

/// The vendored Magic Display spec now reports its image uploads encodable.
///
/// Same gate as the handlers above, with one extra thing worth pinning from
/// the REAL spec: this transfer is encrypted, so a regression that lost the
/// cipher would still produce a plausible-looking plan. The assertions below
/// decrypt the plan with the key the spec itself records, which fails both
/// ways — plaintext on the wire, or the wrong key.
#[test]
fn vendored_magic_display_spec_is_encodable_with_its_declared_bounds() {
    use aes::cipher::{BlockCipherDecrypt, KeyInit};
    use liberated_bread_core::api::device_api::{encode_image_frame, load_device_spec};

    let yaml = fs::read_to_string(spec_path("magic-display.yaml"))
        .expect("magic display spec should be readable");
    let dto = load_device_spec(yaml.clone()).expect("magic display spec loads");
    let img = dto
        .image_upload
        .expect("Magic Display declares an image_upload feature");
    assert_eq!(img.handler.as_deref(), Some("cdbwsoft_ecb"));
    assert!(img.encodable, "cdbwsoft_ecb is implemented now");
    assert_eq!((img.max_width, img.max_height), (Some(64), Some(16)));
    assert_eq!(img.format.as_deref(), Some("1bit-bitmap"));

    // A full 64x16 panel frame: DATS on WRITE1, nine bitmap blocks on
    // WRITE2, DATCP back on WRITE1 — every packet one 16-byte cipher block.
    let plan = encode_image_frame(yaml, 64, 16, vec![0xFF; 64 * 16 * 3], 0, 509)
        .expect("the vendored Magic Display spec must encode a bitmap transfer");
    assert_eq!(plan.service_uuid, "0000fee9-0000-1000-8000-00805f9b34fb");
    assert_eq!(plan.writes.len(), 11);
    assert!(plan.writes.iter().all(|w| w.bytes.len() == 16));
    let channels: Vec<&str> = plan
        .writes
        .iter()
        .map(|w| w.characteristic_uuid.as_str())
        .collect();
    assert_eq!(channels[0], "d44bc439-abfd-45a2-b575-925416129600");
    assert_eq!(*channels.last().unwrap(), channels[0]);
    assert!(channels[1..10]
        .iter()
        .all(|u| *u == "d44bc439-abfd-45a2-b575-92541612960a"));

    // The spec's own static key, decrypting the spec's own framing commands.
    let key: [u8; 16] = [
        0x34, 0x52, 0x2A, 0x5B, 0x7A, 0x6E, 0x49, 0x2C, 0x08, 0x09, 0x0A, 0x9D, 0x8D, 0x2A, 0x23,
        0xF8,
    ];
    let decrypt = |bytes: &[u8]| {
        let mut block = [0u8; 16];
        block.copy_from_slice(bytes);
        aes::Aes128::new(&key.into()).decrypt_block((&mut block).into());
        block
    };
    // DATS states 128 bytes big-endian: 64 columns x 2 bytes, the byte count
    // the vendored doc's display-type table gives for STYPE16X64.
    assert_eq!(
        decrypt(&plan.writes[0].bytes)[..9],
        [0x08, b'D', b'A', b'T', b'S', 0x00, 0x80, 0x00, 0x00]
    );
    assert_eq!(
        decrypt(&plan.writes[10].bytes)[..6],
        [0x05, b'D', b'A', b'T', b'C', b'P']
    );
    assert_eq!(plan.next_frame_index, 11);
}

/// The sibling on the same handler stays out of the editor.
///
/// `shining-glasses.yaml` declares `protocol_handler: cdbwsoft_ecb` but no
/// `image_upload` feature — and its DATS is a different shape (a 9-byte
/// frame with a second length pair and a type byte, then UNENCRYPTED indexed
/// frames with REOK per frame). Registering the handler must not hand the
/// glasses the Magic Display's bytes: with no feature declared there is no
/// pixel surface at all, and that is the state this pins.
#[test]
fn the_shining_glasses_sibling_declares_no_pixel_surface_to_encode() {
    use liberated_bread_core::api::device_api::load_device_spec;

    let yaml = fs::read_to_string(spec_path("shining-glasses.yaml"))
        .expect("shining glasses spec should be readable");
    let dto = load_device_spec(yaml).expect("shining glasses spec loads");
    assert!(
        dto.image_upload.is_none(),
        "the glasses declare no image_upload feature; their transfer framing \
         differs from the Magic Display's and is not implemented"
    );
}

/// The Even G1 names no `protocol_handler`; it is adopted by the BMP commands
/// it declares, and its upload is the whole BMP transfer for one temple
/// through the FFI the editor calls.
#[test]
fn the_vendored_even_g1_encodes_its_bmp_transfer() {
    use liberated_bread_core::api::device_api::{encode_image_frame, load_device_spec};

    let yaml = fs::read_to_string(spec_path("even-g1-glasses.yaml")).expect("readable");
    let dto = load_device_spec(yaml.clone()).expect("the G1 loads");
    let img = dto.image_upload.expect("declares image_upload");
    assert_eq!(img.handler.as_deref(), Some("even_g1_bmp"));
    assert!(img.encodable);
    assert_eq!((img.max_width, img.max_height), (Some(576), Some(136)));

    let plan = encode_image_frame(yaml.clone(), 576, 136, vec![0u8; 576 * 136 * 3], 0, 248)
        .expect("the vendored G1 spec encodes");
    assert_eq!(plan.service_uuid, "6e400001-b5a3-f393-e0a9-e50e24dcca9e");
    assert_eq!(plan.writes.len(), 53, "51 chunks, end, CRC");
    assert_eq!(
        plan.writes[0].bytes[..8],
        [0x15, 0x00, 0x00, 0x1C, 0x00, 0x00, b'B', b'M']
    );
    assert_eq!(plan.writes[51].bytes, [0x20, 0x0D, 0x0E]);
    assert_eq!(plan.writes[52].bytes[0], 0x16);
    assert_eq!(plan.writes[52].bytes.len(), 5);
    assert_eq!(plan.reply_waits.len(), 2);
    // The first write is 200 bytes; a link that cannot carry it is told so.
    assert!(encode_image_frame(yaml, 8, 8, vec![0u8; 8 * 8 * 3], 0, 182).is_err());
}

/// The two places the schema puts an mDNS service type, held together.
///
/// `device.identification.mdns_service_type` and every
/// `device.discovery.methods[].mdns.service_type` state the same kind of fact,
/// and the matcher used to read only the first. Most of the catalogue writes
/// only the second: the scan's DNS-SD meta-query found those devices on the
/// wire, nothing matched them to a spec, and they listed as unrecognised hosts
/// with no controls — a Xiaomi on `_miio._udp`, a Parrot drone on
/// `_arsdk._udp`, a Caséta bridge on `_lutron._tcp`, sixteen more whose only
/// type is `_http._tcp`. A spec that follows the schema and writes its type
/// where the schema puts it got nothing for it.
///
/// This walks the raw YAML rather than the parsed spec deliberately. It is the
/// only assertion that can catch the two blocks drifting apart again, because
/// it re-derives what the FILES say and holds the DTO to exactly that — no
/// more (a type nobody declared would be a query on the wire for nothing) and
/// no less.
#[test]
fn every_vendored_spec_reports_the_mdns_types_from_both_blocks() {
    use liberated_bread_core::api::device_api::load_device_spec;
    use liberated_bread_core::spec::types::normalize_service_type;

    let stems = |types: Vec<&str>| -> BTreeSet<String> {
        types
            .into_iter()
            .map(normalize_service_type)
            .filter(|stem| !stem.is_empty())
            .collect()
    };

    let mut gained: Vec<String> = Vec::new();
    for path in vendored_yaml_paths() {
        let name = path
            .file_name()
            .map(|f| f.to_string_lossy().into_owned())
            .unwrap_or_default();
        let text = fs::read_to_string(&path).unwrap_or_else(|e| panic!("{name}: {e}"));
        let doc: serde_yaml::Value =
            serde_yaml::from_str(&text).unwrap_or_else(|e| panic!("{name}: {e}"));
        let Some(device) = doc.get("device") else {
            continue;
        };

        let from_identification: Vec<&str> = device
            .get("identification")
            .and_then(|i| i.get("mdns_service_type"))
            .and_then(|t| t.as_str())
            .into_iter()
            .collect();
        let from_discovery: Vec<&str> = device
            .get("discovery")
            .and_then(|d| d.get("methods"))
            .and_then(|m| m.as_sequence())
            .into_iter()
            .flatten()
            .filter(|method| method.get("type").and_then(|t| t.as_str()) == Some("mdns"))
            .filter_map(|method| method.get("mdns")?.get("service_type")?.as_str())
            .collect();

        let declared = stems(
            from_identification
                .iter()
                .chain(from_discovery.iter())
                .copied()
                .collect(),
        );
        let dto = load_device_spec(text).unwrap_or_else(|e| panic!("{name}: {e}"));
        let reported = stems(dto.mdns_service_types.iter().map(String::as_str).collect());
        assert_eq!(
            reported, declared,
            "{name} must report every mDNS type it declares, from either block"
        );

        if declared.len() > stems(from_identification).len() {
            gained.push(name);
        }
    }

    // A floor, not an exact list — the catalogue arrives by subtree pull and
    // grows. It is here so the assertion above cannot pass vacuously: an
    // implementation that read the identification block alone would still
    // satisfy `reported == declared` on every spec that names its type there,
    // and only this count notices that a third of the catalogue went missing.
    assert!(
        gained.len() >= 30,
        "the discovery block should be carrying the type for ~34 specs, got {}: {gained:?}",
        gained.len()
    );
}

/// The one vendored spec that declares a platform company id, and the two
/// payload prefixes that make the id worth anything: `02 15` + the Smart Lock
/// command-service UUID for a paired lock, the Opener's for a paired Opener.
/// Pinned exactly, because a third prefix or a lost one changes which Apple
/// advertisements in a room are a Nuki.
#[test]
fn the_vendored_nuki_identity_carries_exactly_its_two_prefixes() {
    use liberated_bread_core::api::device_api::{
        load_device_spec, ManufacturerPrefixDto, SpecIdentityDto,
    };

    let path = spec_path("nuki-smart-lock.yaml");
    let yaml = fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
    let identity = SpecIdentityDto::from(&load_device_spec(yaml).expect("nuki loads"));

    let beacon = |uuid_byte: u8| ManufacturerPrefixDto {
        company_id: 76,
        prefix: vec![
            0x02, 0x15, 0xa9, uuid_byte, 0xe2, 0x00, 0x55, 0x01, 0x11, 0xe4, 0x91, 0x6c, 0x08,
            0x00, 0x20, 0x0c, 0x9a, 0x66,
        ],
    };
    assert_eq!(
        identity.manufacturer_data_prefixes,
        vec![beacon(0x2e), beacon(0x2a)]
    );
    assert_eq!(
        identity.company_ids,
        vec![76],
        "Apple's id is still declared; the prefixes are what narrow it"
    );
}

/// Every manufacturer-data pattern the catalogue declares turns into bytes,
/// and every block declaring one was read. A pattern that fails either way is
/// a matcher that silently never fires, which is exactly what the Nuki spec
/// looked like before the discovery block was read at all.
#[test]
fn every_vendored_manufacturer_data_pattern_parses() {
    let mut declared = 0usize;
    let mut unparseable: Vec<String> = Vec::new();
    for path in vendored_yaml_paths() {
        let name = path
            .file_name()
            .map(|f| f.to_string_lossy().into_owned())
            .unwrap_or_default();
        let text = fs::read_to_string(&path).unwrap_or_else(|e| panic!("{name}: {e}"));
        let doc: serde_yaml::Value =
            serde_yaml::from_str(&text).unwrap_or_else(|e| panic!("{name}: {e}"));
        let Some(device) = doc.get("device") else {
            continue;
        };
        // The raw count, so a block the typed reader dropped (a company id
        // written as a string, say) is a failure here rather than a pattern
        // that quietly went missing.
        let raw_patterns = device
            .get("discovery")
            .and_then(|d| d.get("methods"))
            .and_then(|m| m.as_sequence())
            .into_iter()
            .flatten()
            .filter(|method| method.get("type").and_then(|t| t.as_str()) == Some("ble_scan"))
            .filter_map(|method| method.get("ble")?.get("manufacturer_data")?.get("pattern"))
            .count();

        let spec = parse_device_spec(&text).unwrap_or_else(|e| panic!("{name}: {e}"));
        let matchers = spec.device.discovery_manufacturer_matchers();
        let typed_patterns = matchers.iter().filter(|m| m.pattern.is_some()).count();
        // A spec that declares none may still have been given some, worked out
        // of its other blocks when it was adopted. None can have been dropped.
        assert!(
            typed_patterns == raw_patterns || raw_patterns == 0,
            "{name}: {raw_patterns} manufacturer_data pattern(s) declared, {typed_patterns} read"
        );
        for matcher in matchers.iter().filter(|m| m.pattern.is_some()) {
            declared += 1;
            if matcher.pattern_bytes().is_none() {
                unparseable.push(format!("  {name}: {:?}", matcher.pattern));
            }
        }
    }
    assert!(
        unparseable.is_empty(),
        "{} declared pattern(s) do not parse as hex bytes:\n{}",
        unparseable.len(),
        unparseable.join("\n")
    );
    // A floor, not a count: the walk above is vacuous if it found nothing.
    assert!(
        declared >= 10,
        "only {declared} pattern(s) found across the catalogue — did the walk read the right key?"
    );
}

/// An advertisement carrying nothing but a platform's company id is every
/// phone, laptop and earbud in the room. Whatever the catalogue declares —
/// today, Nuki declares Apple's — no spec may claim one.
#[test]
fn a_platform_company_id_alone_claims_nothing_in_the_catalogue() {
    use liberated_bread_core::api::device_api::{
        load_device_spec, match_scanned_device, ScannedDeviceDto, SpecIdentityDto,
    };

    let identities: Vec<SpecIdentityDto> = vendored_yaml_paths()
        .into_iter()
        .filter_map(|path| load_device_spec(fs::read_to_string(path).ok()?).ok())
        .map(|spec| SpecIdentityDto::from(&spec))
        .collect();
    assert!(identities.len() > 100, "the catalogue did not load");
    assert!(
        identities.iter().any(|i| i.company_ids.contains(&0x004C)),
        "no vendored spec declares Apple's id any more; this test has nothing to guard"
    );

    for (platform, id) in [
        ("Apple", 0x004C),
        ("Microsoft", 0x0006),
        ("Google", 0x00E0),
        ("Samsung", 0x0075),
    ] {
        let bare = ScannedDeviceDto {
            name: String::new(),
            service_uuids: Vec::new(),
            company_ids: vec![id],
            manufacturer_data: Vec::new(),
            mac_address: None,
            service_data: vec![],
        };
        let matches = match_scanned_device(identities.clone(), bare);
        assert!(
            matches.is_empty(),
            "{platform}'s company id {id:#06x} alone was claimed by {} spec(s): {:?}",
            matches.len(),
            matches.iter().map(|m| &m.device_name).collect::<Vec<_>>()
        );
    }
}

/// The discovery matchers, against the real catalogue: a platform's service
/// type belongs to whichever spec the device's TXT records name, and to the
/// catch-all only when none of them does.
///
/// This is the bug the ESPHome spec was written for. `_esphomelib._tcp` is
/// the FIRMWARE's service type, so with ratgdo the only claimant every
/// ESPHome node on the LAN rendered as a garage-door opener — complete with
/// open/close controls pointing at entities the node does not have.
#[test]
fn vendored_specs_narrow_a_platform_service_type_by_its_txt_records() {
    use liberated_bread_core::api::device_api::{
        load_device_spec, match_network_device, NetworkDeviceDto, SpecIdentityDto,
    };
    use std::collections::HashMap;

    let identity = |file: &str| {
        let path = spec_path(file);
        let yaml =
            fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()));
        SpecIdentityDto::from(&load_device_spec(yaml).unwrap_or_else(|e| panic!("{file}: {e}")))
    };
    // Order matters not at all to the rule, but listing the product spec
    // first proves the catch-all is stepped aside from deliberately rather
    // than merely out-ranked.
    let catalogue = vec![identity("ratgdo.yaml"), identity("esphome-device.yaml")];

    let node = |project: &str| NetworkDeviceDto {
        name: "garage".into(),
        hostname: Some("garage.local".into()),
        service_types: vec!["_esphomelib._tcp.local.".into()],
        ssdp_targets: vec![],
        answered_lan_protocols: vec![],
        port: Some(6053),
        txt: HashMap::from([("project_name".to_string(), project.to_string())]),
        mac: None,
        ssdp_udn: None,
    };
    let named = |device: NetworkDeviceDto| -> Vec<String> {
        match_network_device(catalogue.clone(), device)
            .into_iter()
            .map(|m| m.device_name)
            .collect()
    };

    // A ratgdo board: its project_name carries the prefix ratgdo's spec
    // matches on, so the garage-door spec claims it and the catch-all stands
    // aside.
    let ratgdo = named(node("ratgdo.v25iboard_secplus2"));
    assert!(
        ratgdo.first().is_some_and(|name| name.contains("ratgdo")),
        "a ratgdo board must match its own spec first, got {ratgdo:?}"
    );

    // Any other ESPHome node: ratgdo's TXT condition fails, so it must not
    // claim the node at all — and the catch-all picks it up instead.
    let other = named(node("esphome.bedroom_sensor"));
    assert!(
        !other.iter().any(|name| name.contains("ratgdo")),
        "a non-ratgdo ESPHome node must not match the garage-door spec, got {other:?}"
    );
    assert!(
        !other.is_empty(),
        "the platform catch-all must still recognise the node"
    );

    // A node publishing no TXT records at all is the same case: unnarrowed,
    // so the product spec has no evidence and must not claim it.
    let mut bare = node("");
    bare.txt.clear();
    let bare = named(bare);
    assert!(
        !bare.iter().any(|name| name.contains("ratgdo")),
        "no TXT evidence is not evidence, got {bare:?}"
    );
}

/// The Rabbit Air purifier is the catalogue's one BLE-provisioned family, and
/// the adopt screen used to hard-code its card and its advertised name in Dart.
/// This pins the facts the screen now reads from the spec: that the profile
/// exists, that the name it scans for is the spec's, and that the spec's
/// `exact` rule is what decides the match — so a rename upstream moves the app
/// and a stray look-alike peripheral is never handed Wi-Fi credentials.
#[test]
fn the_vendored_rabbit_air_spec_drives_its_own_ble_adopt_card() {
    use liberated_bread_core::spec::setup::{ble_provisioning_profiles, NameMatch};

    let yamls: Vec<String> = vendored_yaml_paths()
        .iter()
        .map(|p| fs::read_to_string(p).expect("vendored spec reads"))
        .collect();
    let specs: Vec<_> = yamls
        .iter()
        .filter_map(|y| parse_device_spec(y).ok())
        .collect();
    let profiles = ble_provisioning_profiles(specs.iter());

    let rabbit = profiles
        .iter()
        .find(|p| p.spec_name.to_lowercase().contains("rabbit"))
        .unwrap_or_else(|| {
            panic!("the Rabbit Air spec should declare a ble_provisioning method, got {profiles:?}")
        });
    assert_eq!(rabbit.advertised_name, "RabbitAirSetup");
    assert_eq!(rabbit.name_match, NameMatch::Exact);
    assert!(rabbit.matches_name("RabbitAirSetup"));
    // A provisioned unit renames itself; it must fall through to the ordinary
    // control panel rather than back into the setup flow.
    assert!(!rabbit.matches_name("RabbitAir-Living Room"));
    assert!(
        rabbit.service_uuid.is_some() && rabbit.write_characteristic.is_some(),
        "the provisioning conversation needs its GATT addresses from the spec"
    );
}

/// The Hisense set is the catalogue's MQTT control surface, and the whole
/// point of the transport work is that its remote resolves without a line of
/// TV-specific code.
///
/// Pins the three things a consumer depends on: that the entities reach the
/// surface at all (a transport the resolver cannot send would hide every one
/// of them), that a key press renders to the topic and payload the spec
/// declares, and that the topic's client id comes from the caller rather than
/// being guessed. The last is the one that fails silently: a publish to a
/// topic still holding a literal `{client_id}` succeeds at the socket.
#[test]
fn the_vendored_hisense_spec_resolves_a_remote_over_mqtt() {
    use liberated_bread_core::api::device_api::{
        network_entities_for_device, read_network_entity, render_network_mqtt_command,
    };

    let yaml = fs::read_to_string(spec_path("hisense-vidaa.yaml")).expect("spec reads");

    let surface =
        network_entities_for_device(yaml.clone(), vec![]).expect("hisense resolves a surface");
    let names: BTreeSet<&str> = surface.entities.iter().map(|e| e.name.as_str()).collect();
    for expected in ["Power Key", "Up", "Down", "Left", "Right", "OK"] {
        assert!(
            names.contains(expected),
            "{expected:?} should be on the surface, got {names:?}"
        );
    }
    // The Power switch has only a toggle, whose contract is to read the state
    // first, and what to read is in the spec's prose
    // (`mqtt::bind_vidaa_power`).
    let power = surface.entities.iter().find(|e| e.name == "Power");
    let power = power.expect("the Power switch is drawn");
    assert_eq!(power.actions.len(), 1);
    assert_eq!(power.actions[0].role, "toggle");
    let reads = |statetype: &str| {
        let returned =
            std::collections::HashMap::from([("statetype".to_string(), statetype.to_string())]);
        read_network_entity(yaml.clone(), "Power".to_string(), returned)
            .expect("reads")
            .and_then(|reading| reading.is_on)
    };
    assert_eq!(reads("fake_sleep_0"), Some(false));
    // Waking up is not asleep.
    assert_eq!(reads("fake_sleep_1"), Some(true));
    assert_eq!(reads("remote_launcher"), Some(true));

    let values = std::collections::HashMap::from([(
        "client_id".to_string(),
        "56:b8:88:4e:f7:19$normal".to_string(),
    )]);
    let request = render_network_mqtt_command(yaml.clone(), "press_power".to_string(), values)
        .expect("a key press renders");
    assert_eq!(
        request.topic,
        "/remoteapp/tv/remote_service/56:b8:88:4e:f7:19$normal/actions/sendkey"
    );
    // The bare key name, not JSON: this spec's payload is a string.
    assert_eq!(request.payload, "KEY_POWER");

    // With no client id there is nothing to address, and rendering must say so
    // rather than publish a topic containing a brace.
    let unaddressed = render_network_mqtt_command(
        yaml,
        "press_power".to_string(),
        std::collections::HashMap::new(),
    );
    assert!(
        unaddressed.is_err(),
        "an unaddressed command must not render, got {unaddressed:?}"
    );
}

/// Every SOAP command in the catalogue renders, given values its parameters
/// declare acceptable.
///
/// The SOAP renderer holds a substituted argument to its parameter's declared
/// type and bounds, as every other transport does. That is only safe while
/// the values the catalogue's own commands are driven with pass it. Each
/// parameter here gets its `default`, else its first coded value, else its
/// declared `min` (or a plain value of its declared type), which is what a
/// control resolved from the spec would offer.
#[test]
fn every_vendored_soap_command_renders_with_values_its_parameters_accept() {
    use liberated_bread_core::protocol::soap;
    use liberated_bread_core::spec::types::SpecCommandParameter;
    use std::collections::BTreeMap;

    fn scalar_to_string(value: &serde_yaml::Value) -> Option<String> {
        match value {
            serde_yaml::Value::String(s) => Some(s.clone()),
            serde_yaml::Value::Number(n) => Some(n.to_string()),
            serde_yaml::Value::Bool(b) => Some(b.to_string()),
            _ => None,
        }
    }

    fn acceptable(parameter: &SpecCommandParameter) -> String {
        if let Some(default) = parameter.default.as_ref().and_then(scalar_to_string) {
            return default;
        }
        let coded = parameter
            .values
            .as_ref()
            .and_then(|v| v.as_mapping())
            .and_then(|m| m.keys().next())
            .and_then(scalar_to_string);
        if let Some(code) = coded {
            return code;
        }
        match parameter.value_type.as_deref() {
            Some("boolean" | "bool") => "1".to_string(),
            Some("number" | "float" | "double") => parameter.min.unwrap_or(0.0).to_string(),
            Some(t) if t.starts_with("int") || t.starts_with("uint") || t == "varint" => {
                (parameter.min.unwrap_or(0.0) as i64).to_string()
            }
            // A string is escaped, never validated: give it the characters
            // escaping exists for.
            _ => "Cats & <Dogs>".to_string(),
        }
    }

    let mut rendered = 0;
    let mut failures = Vec::new();
    for path in vendored_yaml_paths() {
        let file = path.file_name().unwrap().to_string_lossy().into_owned();
        let yaml = fs::read_to_string(&path).expect("spec file should be readable");
        let spec = parse_device_spec(&yaml).unwrap_or_else(|e| panic!("{file} parses: {e}"));
        for (name, command) in &spec.commands {
            if command.service.is_none()
                || command.action.is_none()
                || command.transport.as_deref().unwrap_or(soap::TRANSPORT) != soap::TRANSPORT
            {
                continue;
            }
            let values: BTreeMap<String, String> = command
                .parameters
                .iter()
                .map(|(param, declared)| (param.clone(), acceptable(declared)))
                .collect();
            match soap::render_command(&spec, name, command, &values) {
                Ok(_) => rendered += 1,
                Err(e) => failures.push(format!("  {file}: {name}: {e}")),
            }
        }
    }
    assert!(
        rendered >= 100,
        "expected the catalogue's SOAP commands, rendered only {rendered}"
    );
    assert!(
        failures.is_empty(),
        "these vendored SOAP commands no longer render:\n{}",
        failures.join("\n")
    );
}

/// Every MQTT `body` in the catalogue, filled through the FFI, and the one
/// shape that needed escaping driven with a value that would inject.
///
/// Sengled writes its payloads as JSON ARRAYS in a literal `body` (an
/// `arguments` block can only build an object), with the bulb's MAC, a stored
/// credential, inside a string. A `string` value was pasted in verbatim, so a
/// stored MAC carrying a quote wrote members of its own into the command. The
/// Hisense and Bambu bodies are the other two shapes, a bare key name and a
/// fixed JSON object, and must come out exactly as before.
#[test]
fn vendored_mqtt_bodies_fill_by_their_own_shape() {
    use liberated_bread_core::api::device_api::render_network_mqtt_command;
    use std::collections::HashMap;

    let yaml = |file: &str| fs::read_to_string(spec_path(file)).expect("spec reads");
    let values = |pairs: &[(&str, &str)]| -> HashMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| ((*k).to_string(), (*v).to_string()))
            .collect()
    };

    let sengled = yaml("sengled-wifi-bulb.yaml");
    let on = render_network_mqtt_command(
        sengled.clone(),
        "mqtt_turn_on".to_string(),
        values(&[("mac", "B0:CE:18:00:00:01"), ("time", "5")]),
    )
    .expect("mqtt_turn_on renders");
    assert_eq!(on.topic, "wifielement/B0:CE:18:00:00:01/update");
    assert_eq!(
        on.payload,
        r#"[{"dn":"B0:CE:18:00:00:01","type":"switch","value":"1","time":5}]"#
    );
    let color = render_network_mqtt_command(
        sengled.clone(),
        "mqtt_set_color".to_string(),
        values(&[
            ("mac", "B0:CE:18:00:00:01"),
            ("red", "255"),
            ("green", "0"),
            ("blue", "16"),
            ("time", "5"),
        ]),
    )
    .expect("mqtt_set_color renders");
    assert!(
        color.payload.contains(r#""value":"255:0:16""#),
        "{}",
        color.payload
    );

    let hostile = r#"AA","type":"reset","value":"1","x":""#;
    let injected = render_network_mqtt_command(
        sengled,
        "mqtt_turn_on".to_string(),
        values(&[("mac", hostile), ("time", "5")]),
    )
    .expect("a quote in a string value is escaped, not refused");
    let parsed: serde_json::Value =
        serde_json::from_str(&injected.payload).expect("the payload is still JSON");
    assert_eq!(parsed[0]["dn"], hostile, "{}", injected.payload);
    assert_eq!(parsed[0]["type"], "switch", "{}", injected.payload);
    assert_eq!(
        parsed[0].as_object().map(|m| m.len()),
        Some(4),
        "no member may be added: {}",
        injected.payload
    );

    let hisense = yaml("hisense-vidaa.yaml");
    let volume = render_network_mqtt_command(
        hisense,
        "set_volume".to_string(),
        values(&[("client_id", "phone1"), ("volume", "30")]),
    )
    .expect("set_volume renders");
    assert_eq!(volume.payload, "30", "a whole-body placeholder stays bare");

    let bambu = yaml("bambu-lab-lan.yaml");
    let pause = render_network_mqtt_command(
        bambu,
        "pause".to_string(),
        values(&[("serial", "01P00A000000000")]),
    )
    .expect("pause renders");
    assert_eq!(
        pause.payload,
        r#"{"print":{"sequence_id":"0","command":"pause"}}"#
    );
}

/// `state_topic` is a LOCATION, and a location is a binding only when the
/// reading there can be both reached and read.
///
/// Twenty specs declare the field and no two of them mean quite the same
/// thing by it, which is why this is resolved in one place
/// (`bindings::state_binding`) rather than re-derived per transport. The four
/// cases below are the whole rule:
///
/// - A Hisense set's `/remoteapp/mobile/broadcast/ui_service/state` opens with
///   a slash and is an MQTT TOPIC all the same, because the device speaks
///   MQTT. Shape must not be asked before transport.
/// - A WLED controller's `/json/state` is a path on its own HTTP API. It names
///   no command because there is none to name: the reading is a resource, and
///   reading a resource is a GET of it.
/// - The Dyson purifier is reachable and unreadable. Its spec records that the
///   STATE-SET key names were never recovered, so it declares no
///   `state_mapping` — nothing says which field at that topic is the reading,
///   and a card admitted on the topic alone is permanently blank.
/// - The Hue bridge is readable and unreachable: `/api/{username}/sensors/{id}`
///   wants a credential this app does not store and a child id nothing
///   enumerates.
///
/// The last two stay off the surface and are counted as hidden, which is what
/// the honesty rule asks for — an absent control over a dead one.
#[test]
fn a_state_topic_binds_only_where_it_can_be_reached_and_read() {
    use liberated_bread_core::api::device_api::{
        network_entities_for_device, render_network_http_state_request,
    };

    let entities = |file: &str| {
        let yaml = fs::read_to_string(spec_path(file)).expect("spec reads");
        network_entities_for_device(yaml, vec![])
            .unwrap_or_else(|e| panic!("{file} should resolve a surface: {e}"))
            .entities
    };
    let surfaced =
        |file: &str| -> BTreeSet<String> { entities(file).into_iter().map(|e| e.name).collect() };

    // A topic, because the device speaks MQTT — despite opening with a slash.
    //
    // Asserted on the TRANSPORT the DTO reports, not merely on the entity
    // reaching the surface. That is what routes the read, and it is the half
    // that fails silently: resolve this by shape before asking what the device
    // speaks and the select still draws, while the screen polls a television's
    // MQTT topic over HTTP and every read 404s.
    let input = entities("hisense-vidaa.yaml")
        .into_iter()
        .find(|e| e.name == "Input")
        .expect("a Hisense input select reads its state off a subscribed topic");
    assert_eq!(
        input.transport.as_deref(),
        Some("mqtt"),
        "the set's own transport decides what its state_topic means"
    );
    assert_eq!(
        input.state_command, "/remoteapp/mobile/broadcast/ui_service/state",
        "the topic itself rides the state binding's field"
    );

    // A path on the device's own HTTP API, which is the whole of its surface:
    // before this resolved, a WLED controller drew nothing at all.
    let wled = surfaced("wled-controller.yaml");
    assert!(
        wled.contains("WLED"),
        "a WLED light reads its state out of /json/state, got {wled:?}"
    );
    let yaml = fs::read_to_string(spec_path("wled-controller.yaml")).expect("spec reads");
    let request =
        render_network_http_state_request(yaml, "/json/state".to_string(), Default::default())
            .expect("a bare path renders as the GET it is");
    assert_eq!(
        (request.method.as_str(), request.path.as_str()),
        ("GET", "/json/state")
    );

    // Reachable, unreadable: no state_mapping, so nothing says what to take
    // out of what arrives.
    let dyson = surfaced("dyson-air-purifier.yaml");
    assert!(
        dyson.is_empty(),
        "a purifier whose state keys were never recovered has nothing to draw, got {dyson:?}"
    );

    // Readable, unreachable: the path wants a credential nothing stores.
    let hue = surfaced("hue-bridge.yaml");
    assert!(
        !hue.contains("Hue Sensor"),
        "hue's sensor path needs a credential this app has no store for, got {hue:?}"
    );
}

/// The catalogue's `state_topic` readings still resolve to something the app
/// can request.
///
/// A floor rather than every one of them: the field's own description is "MQTT
/// topic or HTTP endpoint", so a new spec may name a place no transport here
/// reaches, and that entity is simply not drawn. The report lists those. What
/// this catches is the resolver losing readings it had.
#[test]
fn the_catalogue_state_topics_still_resolve() {
    use liberated_bread_core::spec::bindings::state_binding;

    let mut resolved = 0;
    for path in vendored_yaml_paths() {
        let yaml = fs::read_to_string(&path).expect("spec reads");
        let Ok(spec) = parse_device_spec(&yaml) else {
            continue;
        };
        resolved += spec
            .entities
            .iter()
            .filter(|e| e.state_topic.is_some() && state_binding(&spec, e).is_some())
            .count();
    }
    assert!(
        resolved >= 28,
        "only {resolved} state_topic readings resolve; there were 32 when this was written"
    );
}

/// A path placeholder that means two things in one spec is refused, not
/// guessed at.
///
/// A `{placeholder}` in a bare `state_topic` has no owning command to read a
/// default from, so `http::spec_wide_default` reads it by name across the spec:
/// Philips's `/{api_version}/powerstate` names a version every command declares
/// as `6`. That is reading the spec only while the name means one thing. Where
/// two commands disagree, on the default or on the credential it is sourced
/// from, picking either would put the wrong value (or the wrong stored secret)
/// in a URL.
#[test]
fn an_ambiguous_path_placeholder_is_refused_rather_than_guessed() {
    use liberated_bread_core::protocol::http::{spec_wide_credential, spec_wide_default};

    let mut answered = 0;
    for path in vendored_yaml_paths() {
        let yaml = fs::read_to_string(&path).expect("spec reads");
        let Ok(spec) = parse_device_spec(&yaml) else {
            continue;
        };
        let raw: serde_yaml::Value = serde_yaml::from_str(&yaml).expect("spec is YAML");
        let file = path.file_name().unwrap().to_string_lossy().to_string();
        let mut in_paths = BTreeSet::new();
        gaps::placeholders_in_paths(&raw, &mut in_paths);
        let ambiguous = gaps::ambiguous_placeholder_names(&spec, &raw);
        for name in &in_paths {
            let default = spec_wide_default(&spec, name);
            let credential = spec_wide_credential(&spec, name);
            if ambiguous.contains(name) {
                assert!(
                    default.is_none() && credential.is_none(),
                    "{file}: {{{name}}} means two things and was answered anyway"
                );
            }
            answered += usize::from(default.is_some());
        }
    }
    assert!(
        answered > 0,
        "no defaulted path placeholder found at all — the walk is broken"
    );
}

/// A name is either a credential or the user's to set — never both within one
/// spec.
///
/// The sender merges the stored credentials under every render's values, so a
/// name that means "the whitelist username" on one command and "a value the
/// user picks" on another would have the store quietly answering for the user
/// on the second. Nothing in the catalogue does this today; the merge is only
/// safe while that holds, and this is what says so if it stops.
#[test]
fn a_credential_name_is_not_also_a_user_settable_parameter() {
    let mut conflicts: Vec<String> = Vec::new();
    for path in vendored_yaml_paths() {
        let yaml = fs::read_to_string(&path).expect("spec reads");
        let Ok(spec) = parse_device_spec(&yaml) else {
            continue;
        };
        let file = path.file_name().unwrap().to_string_lossy().to_string();
        let credentials: BTreeSet<&str> = spec
            .commands
            .values()
            .flat_map(|command| command.parameters.values())
            .filter_map(|parameter| parameter.source.as_deref())
            .filter_map(|source| source.strip_prefix("credential:"))
            .collect();
        for (command_name, command) in &spec.commands {
            // `user_params` is the resolver's own answer to "what does the UI
            // supply", so this asks the same question the send path asks.
            for name in command.user_params() {
                if credentials.contains(name) {
                    conflicts.push(format!("{file}: {command_name}.{name}"));
                }
            }
        }
    }
    assert!(
        conflicts.is_empty(),
        "these parameters are a stored credential on one command and the \
         user's to set on another, so the sender's credential merge would \
         answer for the user:\n  {}",
        conflicts.join("\n  ")
    );
}

/// Every credential the catalogue names is reachable — a client can either run
/// a declared flow to get it, or show a person a sentence saying where to find
/// it.
///
/// The drift this guards is a spec author adding `source: credential:token`
/// with no `description` and no `issues_credentials` entry. Nothing breaks
/// visibly: the commands resolve, the controls draw, and every press fails on
/// a value the app has no way to obtain and no words to ask for. The prompt is
/// built entirely from the spec — that is what makes it generic — so a
/// credential the spec does not describe is a prompt with a blank in it.
#[test]
fn every_credential_the_catalogue_names_can_be_obtained() {
    use liberated_bread_core::spec::credentials::required_credentials;

    /// Credentials this rule already caught, fixed UPSTREAM, and still
    /// present in the vendored copy because the subtree has not been
    /// refreshed since. Each entry disappears with the next
    /// `update-specs.sh`, and the guard fails again if one does not.
    ///
    /// This is not a permanent-exception list. An entry that survives a
    /// refresh means the upstream fix did not land, which is worth a failing
    /// test in its own right — so keep the list to what has genuinely been
    /// written upstream, and delete each line the moment vendoring makes it
    /// unnecessary.
    const FIXED_UPSTREAM_NOT_YET_VENDORED: &[(&str, &str, &str)] = &[];

    let mut unobtainable: Vec<String> = Vec::new();
    for path in vendored_yaml_paths() {
        let yaml = fs::read_to_string(&path).expect("spec reads");
        let Ok(spec) = parse_device_spec(&yaml) else {
            continue;
        };
        let file = path.file_name().unwrap().to_string_lossy().to_string();
        for requirement in required_credentials(&spec) {
            if !requirement.must_be_asked_for() {
                continue;
            }
            let described = requirement
                .description
                .as_deref()
                .is_some_and(|d| !d.trim().is_empty());
            if described {
                assert!(
                    !FIXED_UPSTREAM_NOT_YET_VENDORED
                        .iter()
                        .any(|(spec, name, _)| *spec == file && *name == requirement.name),
                    "{file}: {} is described now — the upstream fix has been \
                     vendored, so delete its FIXED_UPSTREAM_NOT_YET_VENDORED \
                     line",
                    requirement.name
                );
                continue;
            }
            if FIXED_UPSTREAM_NOT_YET_VENDORED
                .iter()
                .any(|(spec, name, _)| *spec == file && *name == requirement.name)
            {
                continue;
            }
            {
                unobtainable.push(format!(
                    "{file}: {} — needed by {:?}, issued by no declared flow, \
                     and described nowhere",
                    requirement.name, requirement.needed_by
                ));
            }
        }
    }
    assert!(
        unobtainable.is_empty(),
        "a client can neither obtain nor ask for these. Give the parameter a \
         `description` saying where a person finds the value, or declare the \
         setup method that issues it in `issues_credentials`:\n  {}",
        unobtainable.join("\n  ")
    );
}

/// A stored credential fills the parameter it is sourced into, even when the
/// two are spelled differently — which in most of the catalogue they are.
///
/// A client stores what `issues_credentials` NAMES, so the store is keyed by
/// the credential's name. A renderer fills by the PARAMETER's name. Three of
/// the five specs that use credentials spell those differently — Frigidaire's
/// `applianceId` from `credential:appliance_id`, Hisense's `client_id` from
/// `credential:mqtt_client_id` — so a renderer that only looked up the
/// parameter name failed on a value the app was holding, and reported a name
/// the person who typed it had never seen.
#[test]
fn a_stored_credential_fills_the_parameter_it_is_sourced_into() {
    use liberated_bread_core::api::device_api::{
        render_network_http_command, render_network_mqtt_command,
    };
    use std::collections::HashMap;

    // Frigidaire: parameter `applianceId`, credential `appliance_id`.
    let yaml = fs::read_to_string(spec_path("frigidaire-window-ac.yaml")).expect("spec reads");
    let stored = HashMap::from([("appliance_id".to_string(), "OCP-12345".to_string())]);
    let request = render_network_http_command(yaml, "turn_on".to_string(), stored)
        .expect("the stored credential fills applianceId");
    assert!(
        request.path.contains("OCP-12345"),
        "the appliance id belongs in the path, got {}",
        request.path
    );

    // Hisense: parameter `client_id`, credential `mqtt_client_id`. The topic
    // IS the address here, so a miss publishes nowhere useful.
    let yaml = fs::read_to_string(spec_path("hisense-vidaa.yaml")).expect("spec reads");
    let stored = HashMap::from([(
        "mqtt_client_id".to_string(),
        "56:b8:88:4e:f7:19$normal".to_string(),
    )]);
    let request = render_network_mqtt_command(yaml, "press_power".to_string(), stored)
        .expect("the stored credential fills client_id");
    assert_eq!(
        request.topic,
        "/remoteapp/tv/remote_service/56:b8:88:4e:f7:19$normal/actions/sendkey"
    );

    // And a bare state path, which has no owning command to read `source:`
    // off and resolves the same correspondence across the spec instead.
    let yaml = fs::read_to_string(spec_path("hue-bridge.yaml")).expect("spec reads");
    let stored = HashMap::from([("username".to_string(), "nUP9k2sQ".to_string())]);
    let request = liberated_bread_core::api::device_api::render_network_http_state_request(
        yaml,
        "/api/{username}/sensors".to_string(),
        stored,
    )
    .expect("a bare path fills from the store too");
    assert_eq!(request.path, "/api/nUP9k2sQ/sensors");
}

/// The two ends of the credential join, on the two vendored specs that make
/// it: a value a pairing flow mints, and a value only a person can supply.
///
/// The coupling is the NAME and nothing else — `issues_credentials` keys its
/// entries by the same spelling a `credential:<name>` parameter refers to —
/// which is what lets a client pair, store, and fill a later request with no
/// per-device table in between. This pins that the join actually happens over
/// the vendored files rather than only over a fixture.
#[test]
fn a_vendored_credential_joins_its_flow_to_its_consumers() {
    use liberated_bread_core::api::device_api::credentials_for_device;

    // Hue: the link-button flow issues `username`, and every later request
    // embeds it. Nothing should ask a person for it.
    let yaml = fs::read_to_string(spec_path("hue-bridge.yaml")).expect("spec reads");
    let hue = credentials_for_device(yaml).expect("hue resolves its credentials");
    let username = hue
        .iter()
        .find(|c| c.name == "username")
        .expect("the bridge names a username credential");
    let issued = username
        .issued_by
        .as_ref()
        .expect("the link-button flow issues it");
    assert_eq!(issued.method, "button_pairing");
    assert!(!username.needed_by.is_empty(), "requests embed it");
    assert!(
        !username.must_be_asked_for,
        "a pairing mints it; prompting teaches people to paste what a button \
         press was about to hand over"
    );

    // Bambu: the serial is read off the printer's own touchscreen, and no
    // setup method in the spec can mint it. This is the ask-for case, and the
    // spec's own sentence is what a client shows.
    let yaml = fs::read_to_string(spec_path("bambu-lab-lan.yaml")).expect("spec reads");
    let bambu = credentials_for_device(yaml).expect("bambu resolves its credentials");
    let serial = bambu
        .iter()
        .find(|c| c.name == "serial")
        .expect("the printer names a serial credential");
    assert!(serial.issued_by.is_none());
    assert!(serial.must_be_asked_for);
    assert!(
        serial
            .description
            .as_deref()
            .is_some_and(|d| d.contains("touchscreen")),
        "the prompt's words are the spec's: {:?}",
        serial.description
    );
    assert_eq!(
        serial.needed_by,
        vec!["pause", "pushall", "resume", "stop"],
        "every command publishes to a topic the serial addresses"
    );
}

/// The two televisions whose whole control surface is a WebSocket. Until this
/// branch their commands resolved to nothing at all — the resolver declined
/// the transport, which is what kept a card of dead buttons off the screen —
/// and the point of the work is that they now resolve from the spec with no
/// TV-specific code anywhere.
///
/// Pins what a consumer actually depends on: the remote reaches the surface,
/// the connect address and its fallback are readable, and a key press renders
/// to the exact frame the published clients send.
#[test]
fn the_vendored_samsung_spec_resolves_a_remote_over_its_websocket() {
    use liberated_bread_core::api::device_api::{
        network_entities_for_device, render_network_websocket_command, websocket_surface,
    };

    let yaml = fs::read_to_string(spec_path("samsung-tizen-tv.yaml")).expect("spec reads");

    let surface = websocket_surface(yaml.clone())
        .expect("parses")
        .expect("samsung declares a websocket surface");
    assert_eq!(surface.port, 8002);
    assert_eq!(surface.scheme, "wss");
    // The token rides the connect path, so its placeholder has to survive to
    // the caller that holds it — this crate never sees a credential. The Dart
    // filler (ws_control_service `_fillPath`) substitutes `{<credential_name>}`
    // and `{client_name}`, so assert the path spells exactly those: a spec that
    // renames the placeholder without the pairing block (or the reverse) leaves
    // the braces unfilled and pairing silently never succeeds, which is the
    // drift this guard exists to catch. (Upstream spells it `{samsung_token}`;
    // asserting the name dynamically keeps the guard correct across a rename.)
    let cred_name = surface
        .credential_name
        .as_deref()
        .expect("the pairing block names the credential the path carries");
    assert!(
        surface.path.contains(&format!("{{{cred_name}}}")),
        "connect path must carry the credential placeholder {{{cred_name}}}: {}",
        surface.path
    );
    assert!(surface.path.contains("{client_name}"), "{}", surface.path);
    // Older sets listen on the plain port and authenticate by name alone.
    assert_eq!(surface.fallback_port, Some(8001));
    assert_eq!(surface.fallback_scheme.as_deref(), Some("ws"));
    assert_eq!(surface.pairing_mode.as_deref(), Some("token_query"));
    assert_eq!(surface.issued_at.as_deref(), Some("data.token"));
    assert_eq!(surface.channels.len(), 1);
    assert!(surface.channels[0].is_default);

    let entities = network_entities_for_device(yaml.clone(), vec![]).expect("resolves a surface");
    let names: BTreeSet<&str> = entities.entities.iter().map(|e| e.name.as_str()).collect();
    assert!(
        !names.is_empty(),
        "a set whose commands all ride the websocket must now resolve controls"
    );

    let frame = render_network_websocket_command(
        yaml,
        "press_power".to_string(),
        std::collections::HashMap::new(),
        7,
    )
    .expect("a key press renders");
    let json: serde_json::Value = serde_json::from_str(&frame.text).expect("valid JSON");
    assert_eq!(json["method"], "ms.remote.control");
    assert_eq!(json["params"]["DataOfCmd"], "KEY_POWER");
    assert_eq!(json["params"]["TypeOfRemote"], "SendRemoteKey");
}

/// LG's is the harder shape and the reason `channels` is a list: SSAP requests
/// are JSON on the socket already open, and remote BUTTONS are plain text on a
/// second socket the TV hands out at runtime.
#[test]
fn the_vendored_lg_spec_renders_both_of_its_channels() {
    use liberated_bread_core::api::device_api::{
        render_network_websocket_command, websocket_surface,
    };

    let yaml = fs::read_to_string(spec_path("lg-webos.yaml")).expect("spec reads");

    let surface = websocket_surface(yaml.clone())
        .expect("parses")
        .expect("lg declares a websocket surface");
    assert_eq!((surface.port, surface.scheme.as_str()), (3000, "ws"));
    assert_eq!(surface.fallback_port, Some(3001));
    assert_eq!(surface.pairing_mode.as_deref(), Some("register_frame"));
    assert!(
        surface.register_frame.is_some(),
        "a register_frame pairing has to say what to send"
    );

    let pointer = surface
        .channels
        .iter()
        .find(|c| c.name == "pointer")
        .expect("declares the button channel");
    assert_eq!(pointer.encoding, "text");
    // Reachable, not merely described: the command that returns its address is
    // itself declared.
    assert_eq!(pointer.obtained_by.as_deref(), Some("get_pointer_socket"));

    // An SSAP request: JSON, on the main socket, with a numeric correlation id.
    let ssap = render_network_websocket_command(
        yaml.clone(),
        "volume_up".to_string(),
        std::collections::HashMap::new(),
        3,
    )
    .expect("an ssap request renders");
    assert_eq!(ssap.channel, "ssap");
    let json: serde_json::Value = serde_json::from_str(&ssap.text).expect("valid JSON");
    assert_eq!(json["id"], serde_json::json!(3));
    assert_eq!(json["type"], "request");
    assert_eq!(json["uri"], "ssap://audio/volumeUp");

    // A button: plain text, on the other socket entirely.
    let button = render_network_websocket_command(
        yaml,
        "press_home".to_string(),
        std::collections::HashMap::new(),
        4,
    )
    .expect("a button renders");
    assert_eq!(button.channel, "pointer");
    assert_eq!(button.text, "type:button\nname:HOME\n\n");
}

/// Every resolved action reports the transport the SPEC says it rides —
/// its own `transport:`, else the device's, else SOAP.
///
/// The invariant that was missing, and the reason seventy commands across the
/// two WebSocket TV specs spent a release labelled `soap`. Both sets declare
/// `device.transport: websocket` once and deliberately omit it on every
/// command; the admission gate resolved that correctly while the DTO builder
/// re-spelled `command.transport` on its own and fell through to the SOAP
/// default. Two derivations of one rule, and only one of them was tested.
///
/// So this asserts the rule over the whole catalogue rather than over the spec
/// that happened to break: any future spec written the same way, on any
/// transport, is covered the day it lands.
#[test]
fn every_resolved_action_reports_the_transport_its_spec_declares() {
    use liberated_bread_core::api::device_api::network_entities_for_device;

    let mut checked = 0usize;
    for path in vendored_yaml_paths() {
        let text = fs::read_to_string(&path).expect("spec reads");
        let file = path.file_name().unwrap().to_string_lossy().to_string();
        let Ok(spec) = parse_device_spec(&text) else {
            continue;
        };
        let Ok(surface) = network_entities_for_device(text, vec![]) else {
            continue;
        };
        // Two handlers SYNTHESISE their surface from `features` rather than
        // resolving it from the commands map — LIFX because its binary UDP
        // frames are not spec commands at all, the Roomba because its readings
        // are pushed and there is no poll to name. Their actions carry the
        // handler's own transport on purpose, so the commands map is not the
        // right thing to compare them against. Every other spec goes through
        // the resolver this test exists to pin.
        if matches!(
            spec.protocol_handler.as_deref(),
            Some("lifx_lan_udp") | Some("roomba_mqtt")
        ) {
            continue;
        }
        // These resolve from declared commands and report their handler's
        // name instead of the transport declared, because `tcp-json` and `udp`
        // already route to Kasa's and Rabbit Air's framings, and `coap` is the
        // IKEA gateway's DTLS surface as well as the Philips purifier's
        // envelope. tests/lan_handlers.rs pins what each reports. (The LED space
        // panel's commands are the twins `popled_udp::bind_network_surface`
        // gives its BLE ones.)
        if matches!(
            spec.protocol_handler.as_deref(),
            Some("yeelight_lan")
                | Some("limitlessled_legacy_8899")
                | Some("philips_air_coap")
                | Some("popled_json")
                | Some("androidtv_remote_v2")
                | Some("tradfri_coap")
                | Some("tuya_lan")
        ) {
            continue;
        }
        // The spec's own answer, derived here independently of the resolver.
        let device_transport = spec
            .device
            .extensions
            .get("transport")
            .and_then(|t| t.as_str());

        for entity in &surface.entities {
            for action in &entity.actions {
                // Only actions RESOLVED FROM A DECLARED COMMAND. LIFX's are
                // synthesised from an entity's `features` rather than from the
                // commands map, and carry the `lifx` transport on purpose so
                // the UI dispatches them to the UDP client; there is no spec
                // command to compare them against.
                let Some(command) = spec.commands.get(&action.command_name) else {
                    continue;
                };
                let declared = command
                    .transport
                    .as_deref()
                    .or(device_transport)
                    .unwrap_or("soap");
                // A handler-less command whose body is the wire reports the
                // plain sender's token, for the reason the handler names
                // above do: bare `udp` routes to Rabbit Air. Which specs
                // that is, is pinned by
                // `the_plain_lan_sender_admits_only_unframed_unkeyed_specs`.
                if let Some(kind) =
                    liberated_bread_core::protocol::plain_lan::kind_of(&spec, command)
                {
                    assert_eq!(action.transport, kind.transport(), "{file}");
                    checked += 1;
                    continue;
                }
                assert_eq!(
                    action.transport, declared,
                    "{file}: action {:?} on {:?} reports transport {:?}, but the spec \
                     says {declared:?}. A consumer routes the send on this string.",
                    action.command_name, entity.name, action.transport,
                );
                checked += 1;
            }
        }
    }
    // A silent zero would make the assertions above decorative.
    assert!(
        checked > 100,
        "only {checked} actions resolved across the catalogue — this test is \
         reading the wrong thing"
    );
}

/// The two WebSocket sets resolve their remotes ON the websocket.
///
/// Named separately from the catalogue-wide invariant because these are the
/// specs the invariant was written for, and a regression here should say
/// "the TV remotes are broken" rather than "some spec somewhere disagrees".
#[test]
fn the_websocket_tv_remotes_report_the_websocket_transport() {
    use liberated_bread_core::api::device_api::network_entities_for_device;

    for file in ["samsung-tizen-tv.yaml", "lg-webos.yaml"] {
        let text = fs::read_to_string(spec_path(file)).expect("spec reads");
        let surface = network_entities_for_device(text, vec![]).expect("resolves a surface");
        let actions: Vec<&str> = surface
            .entities
            .iter()
            .flat_map(|e| e.actions.iter())
            .map(|a| a.transport.as_str())
            .collect();
        assert!(
            !actions.is_empty(),
            "{file} resolves no actions at all — the remote is gone"
        );
        // `launch_app` on the Samsung genuinely declares http; everything else
        // inherits the device's websocket. Nothing may say soap: neither set
        // ships a UPnP service, and the SOAP arm is what blocked the screen.
        assert!(
            !actions.contains(&"soap"),
            "{file}: {} of {} actions report soap",
            actions.iter().filter(|t| **t == "soap").count(),
            actions.len()
        );
        assert!(
            actions.contains(&"websocket"),
            "{file} resolves no websocket action"
        );
    }
}

/// `tcp-json` is admitted only for the handler that owns the framing.
///
/// The transport names a shape — JSON down a raw socket — that ten vendored
/// specs share and four of them frame incompatibly. Admitting on the string
/// alone gave Yeelight, Tuya, Roborock and the iKettle live controls whose
/// every press shipped TP-Link's XOR-autokey cipher at a device speaking
/// something else. A control that lies is worse than one that is missing, so
/// they are declined and counted until their handler is registered.
#[test]
fn tcp_json_resolves_only_for_the_handler_that_owns_the_framing() {
    use liberated_bread_core::api::device_api::network_entities_for_device;

    let kasa = fs::read_to_string(spec_path("tplink-kasa-smart-plug.yaml")).expect("spec reads");
    let surface = network_entities_for_device(kasa, vec![]).expect("kasa resolves a surface");
    assert!(
        surface
            .entities
            .iter()
            .any(|e| e.actions.iter().any(|a| a.transport == "tcp-json")),
        "the spec that declares tplink_smarthome must keep its controls"
    );

    // Every other tcp-json spec: no action may claim the transport, and the
    // entity has to be COUNTED rather than quietly dropped.
    for path in vendored_yaml_paths() {
        let text = fs::read_to_string(&path).expect("spec reads");
        let file = path.file_name().unwrap().to_string_lossy().to_string();
        let Ok(spec) = parse_device_spec(&text) else {
            continue;
        };
        if spec.protocol_handler.as_deref() == Some("tplink_smarthome") {
            continue;
        }
        let declares_tcp_json = spec
            .commands
            .values()
            .any(|c| c.transport.as_deref() == Some("tcp-json"))
            || spec
                .device
                .extensions
                .get("transport")
                .and_then(|t| t.as_str())
                == Some("tcp-json");
        if !declares_tcp_json {
            continue;
        }
        let Ok(surface) = network_entities_for_device(text, vec![]) else {
            continue;
        };
        for entity in &surface.entities {
            for action in &entity.actions {
                assert_ne!(
                    action.transport, "tcp-json",
                    "{file}: {:?} resolved a tcp-json action ({:?}) without declaring \
                     a handler that says how to frame it — it would be sent with \
                     TP-Link's cipher",
                    entity.name, action.command_name,
                );
            }
        }
    }

    // One of the four the gate was written for (upstream #127 named
    // yeelight-wifi.yaml's `yeelight_lan` handler, `tuya_control` now frames
    // the gas sensor's, and the iKettle's bodies are whole frames of hex,
    // which `plain_lan` sends as they stand), named so a regression reads as
    // "the Roborock is mis-sending again" rather than as an abstract
    // invariant.
    // Zero sendable actions: every command it declares is tcp-json, and
    // nothing here can frame it. An entity that still names a
    // `state_command` survives as a reading, which is the existing rule for a
    // stateful entity that resolves no action and is not this test's business.
    {
        let file = "roborock-local.yaml";
        let text = fs::read_to_string(spec_path(file)).expect("spec reads");
        let surface = network_entities_for_device(text, vec![]).expect("resolves");
        let actions: Vec<&str> = surface
            .entities
            .iter()
            .flat_map(|e| e.actions.iter())
            .map(|a| a.command_name.as_str())
            .collect();
        assert!(
            actions.is_empty(),
            "{file} still offers {actions:?} — these would be sent with TP-Link's cipher"
        );
    }
}

/// The roles the catalogue binds are still ones the resolver knows.
///
/// `entities[].commands` is declared in the schema as a bare
/// `{"type": "object"}`: any key is legal, and the resolver matches a closed
/// alias table and passes over the rest without a word. A role upstream adds
/// before the app knows it is a missing control, which the report lists. What
/// this catches is the table losing roles it had, so it is a floor.
#[test]
fn the_roles_the_catalogue_binds_are_still_known() {
    use liberated_bread_core::spec::bindings::known_role_aliases;

    let mut known = 0;
    for path in vendored_yaml_paths() {
        let text = fs::read_to_string(&path).expect("spec reads");
        let Ok(spec) = parse_device_spec(&text) else {
            continue;
        };
        for entity in &spec.entities {
            let aliases = known_role_aliases(entity.platform.as_deref().unwrap_or("sensor"));
            known += entity
                .commands
                .keys()
                .filter(|role| aliases.contains(&role.as_str()))
                .count();
        }
    }
    assert!(
        known >= 1200,
        "only {known} role bindings are known; there were 1244 when this was written"
    );
}

/// The TLS policy a spec declares reaches the consumer that opens the socket.
///
/// `identification.tls` was parsed by nothing. Two specs — the Envoy and
/// SmartCast, both `default_scheme: https` on a LAN address — ask for
/// `trust_on_first_use`, and what they got was a client excusing any
/// certificate from any host a caller had named. That is `none`'s behaviour
/// applied to devices that asked to be pinned, and it looks identical to
/// working right up until somebody is between you and the device.
///
/// Asserted over the whole catalogue rather than over the two: any spec that
/// declares the block should have it carried, and the second half of the test
/// is the half that would have caught the original bug — a scheme of `https`
/// with no policy behind it is a device whose trust decision nobody made.
#[test]
fn a_declared_tls_policy_reaches_the_capabilities_dto() {
    use liberated_bread_core::api::device_api::network_capabilities;

    let mut declared = 0usize;
    for path in vendored_yaml_paths() {
        let text = fs::read_to_string(&path).expect("spec reads");
        let file = path.file_name().unwrap().to_string_lossy().to_string();
        let Ok(spec) = parse_device_spec(&text) else {
            continue;
        };
        let Some(policy) = spec
            .device
            .identification
            .as_ref()
            .and_then(|i| i.tls.as_ref())
        else {
            continue;
        };
        declared += 1;

        let caps = network_capabilities(text).expect("capabilities resolve");
        assert_eq!(
            caps.tls_verification, policy.verification,
            "{file}: the spec states a TLS policy the consumer never sees"
        );
        assert_eq!(caps.tls_self_signed, policy.self_signed, "{file}");

        // A LAN certificate that will never validate is exactly the case where
        // a client has to be told what to do, so saying `self_signed` and
        // nothing else leaves the decision where it was: invented downstream.
        if policy.self_signed {
            assert!(
                policy.verification.is_some(),
                "{file}: declares a self-signed certificate and no policy for \
                 it, so every consumer invents one"
            );
        }
    }
    assert!(
        declared >= 2,
        "only {declared} spec(s) declare identification.tls — this test is \
         reading the wrong place"
    );
}

/// A bare web server on the LAN is not twenty-one smart devices.
///
/// `_http._tcp` is answered by every router admin page, NAS and printer web UI
/// there is, and seventeen vendored specs mention it inside a discovery method.
/// When the matcher started reading those methods, all seventeen began claiming
/// every web server on the link at `Possible` — the same failure the absent
/// port axis was removed for, arriving by a different door.
///
/// The rule that fixes it is not "never trust a shared type", because that
/// would also throw away the specs that say WHICH one they mean: ESPHome
/// narrows `_http._tcp` to nodes publishing a `config_hash` TXT record. So a
/// shared type counts as evidence only where the spec narrowed it, and this
/// pins both halves against the real catalogue.
#[test]
fn a_bare_shared_service_type_claims_nothing_in_the_catalogue() {
    use liberated_bread_core::api::device_api::{
        load_device_spec, match_network_device, NetworkDeviceDto, SpecIdentityDto,
    };

    let identities: Vec<SpecIdentityDto> = vendored_yaml_paths()
        .into_iter()
        .filter_map(|path| load_device_spec(fs::read_to_string(path).ok()?).ok())
        .map(|spec| SpecIdentityDto::from(&spec))
        .collect();
    assert!(identities.len() > 100, "the catalogue did not load");

    let bare = NetworkDeviceDto {
        name: String::new(),
        hostname: None,
        service_types: vec!["_http._tcp.local.".into()],
        ssdp_targets: Vec::new(),
        answered_lan_protocols: Vec::new(),
        txt: Default::default(),
        port: Some(80),
        mac: None,
        ssdp_udn: None,
    };
    let matches = match_network_device(identities.clone(), bare);
    assert!(
        matches.is_empty(),
        "a host whose only signal is `_http._tcp` was claimed by {} spec(s): {:?}",
        matches.len(),
        matches.iter().map(|m| &m.device_name).collect::<Vec<_>>()
    );

    // The SSDP counterpart. bose-soundtouch and hisense-vidaa both declare
    // the DLNA renderer class, squeezebox-slimproto the server class, and the
    // scan's `ssdp:all` search collects exactly those STs from every Sonos,
    // smart TV and NAS on the link — each of which came back a Strong Bose
    // tied with a Strong Hisense, or a Strong Squeezebox.
    // DIAL is the same story for TVs: every smart TV and streaming stick
    // answers it, and before it was marked shared a Chromecast came back a
    // Strong "Sony Bravia" on the strength of it alone.
    for class in [
        "urn:schemas-upnp-org:device:MediaRenderer:1",
        "urn:schemas-upnp-org:device:MediaServer:1",
        "urn:dial-multiscreen-org:service:dial:1",
        "urn:dial-multiscreen-org:device:dial:1",
    ] {
        let dlna = NetworkDeviceDto {
            name: String::new(),
            hostname: None,
            service_types: Vec::new(),
            ssdp_targets: vec![class.into()],
            answered_lan_protocols: Vec::new(),
            txt: Default::default(),
            port: None,
            mac: None,
            ssdp_udn: None,
        };
        let matches = match_network_device(identities.clone(), dlna);
        assert!(
            matches.is_empty(),
            "a host whose only signal is `{class}` was claimed by {} spec(s): {:?}",
            matches.len(),
            matches.iter().map(|m| &m.device_name).collect::<Vec<_>>()
        );
    }

    // The half that must keep working: the same host, publishing what ESPHome
    // publishes, is an ESPHome node.
    let node = NetworkDeviceDto {
        name: String::new(),
        hostname: None,
        service_types: vec!["_http._tcp.local.".into()],
        ssdp_targets: Vec::new(),
        answered_lan_protocols: Vec::new(),
        txt: std::collections::HashMap::from([
            ("config_hash".to_string(), "0123abcd".to_string()),
            ("version".to_string(), "2026.1.0".to_string()),
        ]),
        port: Some(80),
        mac: None,
        ssdp_udn: None,
    };
    let named = match_network_device(identities, node);
    assert!(
        !named.is_empty(),
        "a narrowed shared type must still name its device"
    );
}

/// SSDP as the catalogue's Hue bridge and Denon receiver declare it — only
/// under `discovery.methods[].ssdp`, with the generic targets every UPnP
/// responder answers — finds those two and nothing else.
///
/// The targets alone name nobody: a router answering `upnp:rootdevice` and a
/// television answering `MediaRenderer:1` match no spec at all, and the scan
/// list draws them as the generic UPnP devices they are. The same
/// announcements from a host whose UPnP UUID ends in the maker's own address
/// block (the only hardware address iOS ever shows the app) are that maker's
/// device, at Likely.
#[test]
fn generic_upnp_targets_name_a_spec_only_with_the_makers_address_block() {
    use liberated_bread_core::api::device_api::{
        load_device_spec, match_network_device, MatchConfidence, NetworkDeviceDto, SpecIdentityDto,
    };

    let identities: Vec<SpecIdentityDto> = vendored_yaml_paths()
        .into_iter()
        .filter_map(|path| load_device_spec(fs::read_to_string(path).ok()?).ok())
        .map(|spec| SpecIdentityDto::from(&spec))
        .collect();
    let hue = identities
        .iter()
        .find(|i| i.device_name.contains("Hue Bridge"))
        .expect("hue-bridge is vendored");
    assert!(
        hue.ssdp_search_targets
            .iter()
            .any(|t| t == "upnp:rootdevice"),
        "the Hue bridge's SSDP method is read: {:?}",
        hue.ssdp_search_targets
    );

    let host = |ssdp: &[&str], udn: Option<&str>| NetworkDeviceDto {
        name: String::new(),
        hostname: None,
        service_types: Vec::new(),
        ssdp_targets: ssdp.iter().map(|t| t.to_string()).collect(),
        answered_lan_protocols: Vec::new(),
        txt: Default::default(),
        port: Some(80),
        mac: None,
        ssdp_udn: udn.map(str::to_string),
    };
    let names = |device: NetworkDeviceDto| -> Vec<(String, MatchConfidence)> {
        match_network_device(identities.clone(), device)
            .into_iter()
            .map(|m| (m.device_name, m.confidence))
            .collect()
    };
    let root = [
        "upnp:rootdevice",
        "urn:schemas-upnp-org:device:Basic:1",
        "urn:schemas-upnp-org:device:InternetGatewayDevice:1",
    ];
    let renderer = [
        "upnp:rootdevice",
        "urn:schemas-upnp-org:device:MediaRenderer:1",
    ];

    // A random router, with no address, and with somebody else's.
    for udn in [None, Some("uuid:11111111-2222-1333-8444-a040a0112233")] {
        let router = names(host(&root, udn));
        assert!(
            router.is_empty(),
            "a router is not a catalogue device: {router:?}"
        );
        let tv = names(host(&renderer, udn));
        assert!(tv.is_empty(), "a DLNA renderer is not one: {tv:?}");
    }

    // Philips Lighting's block (00:17:88) behind the same announcements.
    let bridge = names(host(
        &root,
        Some("uuid:2f402f80-da50-11e1-9b23-001788102201"),
    ));
    assert_eq!(bridge.len(), 1, "{bridge:?}");
    assert!(bridge[0].0.contains("Hue Bridge"), "{bridge:?}");
    assert_eq!(bridge[0].1, MatchConfidence::Likely);

    // D&M Holdings' block (00:05:CD) behind a MediaRenderer.
    let receiver = names(host(
        &renderer,
        Some("uuid:5f9ec1b3-ed59-1900-4530-0005cdaabbcc"),
    ));
    assert_eq!(receiver.len(), 1, "{receiver:?}");
    assert!(receiver[0].0.contains("Denon"), "{receiver:?}");
    assert_eq!(receiver[0].1, MatchConfidence::Likely);
}

/// The handler-less sender (`protocol::plain_lan`) reaches exactly the specs
/// whose bodies are the wire, and every command it admits renders.
///
/// Pinned by name so a catalogue refresh that widens it is seen here, not on
/// somebody's air conditioner: Gree, miIO and Roborock write the same
/// `udp` + JSON shape and need a key, and the prose-bodied specs (Lightify,
/// Midea) say nothing this crate may put on a socket.
#[test]
fn the_plain_lan_sender_admits_only_unframed_unkeyed_specs() {
    use liberated_bread_core::api::device_api::network_entities_for_device;
    use liberated_bread_core::protocol::{bgh, plain_lan};
    use std::collections::{BTreeMap, BTreeSet};

    let mut admitted: BTreeMap<String, BTreeSet<&'static str>> = BTreeMap::new();
    let mut surfaced: BTreeSet<String> = BTreeSet::new();
    for path in vendored_yaml_paths() {
        let raw = fs::read_to_string(&path).expect("a bundled spec should read");
        let Ok(spec) = parse_device_spec(&raw) else {
            continue;
        };
        let file = path.file_name().unwrap().to_string_lossy().to_string();
        for (name, command) in &spec.commands {
            let Some(kind) = plain_lan::kind_of(&spec, command) else {
                continue;
            };
            admitted
                .entry(file.clone())
                .or_default()
                .insert(kind.transport());
            // Admission and rendering must not disagree. A blank the caller
            // owns may be missing here; an unsupported encoding may not.
            let mut values = BTreeMap::new();
            for (param, declared) in &command.parameters {
                // In the units a person sets, where a frame scales them.
                let shown = |m| match kind {
                    plain_lan::PlainKind::UdpFrame => bgh::shown(declared, m),
                    _ => m,
                };
                let sample = declared.min.map(|m| shown(m) as i64);
                let sample = sample.unwrap_or(1).to_string();
                let sample = match declared.code_table().into_iter().next() {
                    Some((listed, _)) => listed,
                    // Words the spec does not list: only its own default goes.
                    None if declared.default.is_some() => continue,
                    None => sample,
                };
                values.insert(param.clone(), sample);
            }
            if let Err(e) = plain_lan::render_request(&spec, name, &values) {
                panic!("{file}: `{name}` was admitted and did not render: {e}");
            }
        }
        if let Ok(surface) = network_entities_for_device(raw, Vec::new()) {
            if surface
                .entities
                .iter()
                .any(|e| e.actions.iter().any(|a| a.transport.starts_with("plain_")))
            {
                surfaced.insert(file);
            }
        }
    }
    let admitted: Vec<(String, Vec<&str>)> = admitted
        .into_iter()
        .map(|(file, kinds)| (file, kinds.into_iter().collect()))
        .collect();
    assert_eq!(
        admitted,
        vec![
            (
                "bgh-smart-control.yaml".to_string(),
                vec![plain_lan::UDP_FRAME]
            ),
            (
                "big-ass-fans-i6.yaml".to_string(),
                vec![plain_lan::TCP_SLIP]
            ),
            (
                "big-ass-fans-senseme.yaml".to_string(),
                vec![plain_lan::TCP_TAGGED]
            ),
            (
                "green-mountain-grills.yaml".to_string(),
                vec![plain_lan::UDP_TEXT]
            ),
            ("led-shop-sp108e.yaml".to_string(), vec![plain_lan::TCP_HEX]),
            (
                "magic-home-zengge-wifi.yaml".to_string(),
                vec![plain_lan::TCP_HEX]
            ),
            (
                "sengled-wifi-bulb.yaml".to_string(),
                vec![plain_lan::UDP_JSON]
            ),
            ("smarter-ikettle.yaml".to_string(), vec![plain_lan::TCP_HEX]),
            (
                "tivo-network-remote.yaml".to_string(),
                vec![plain_lan::TCP_TEXT]
            ),
            ("wiz-wifi-light.yaml".to_string(), vec![plain_lan::UDP_JSON]),
        ]
    );
    // And they all reach a screen: a spec whose commands resolve and whose
    // entities then stay hidden would be the old silence by another route.
    assert_eq!(
        surfaced.into_iter().collect::<Vec<_>>(),
        vec![
            "bgh-smart-control.yaml",
            "big-ass-fans-i6.yaml",
            "big-ass-fans-senseme.yaml",
            "green-mountain-grills.yaml",
            "led-shop-sp108e.yaml",
            "magic-home-zengge-wifi.yaml",
            "sengled-wifi-bulb.yaml",
            "smarter-ikettle.yaml",
            "tivo-network-remote.yaml",
            "wiz-wifi-light.yaml"
        ]
    );
}

/// `state_mapping.value_fallback` is read: a Kasa HS110 hardware v1 answers
/// `voltage_mv` and `current_ma` where every later metering plug answers
/// `voltage` and `current`, and until this its Voltage and Current tiles
/// stayed blank on a plug that was reporting both.
#[test]
fn a_kasa_hs110_v1_reads_its_millivolts_as_volts() {
    use liberated_bread_core::api::device_api::read_network_entity;
    use std::collections::HashMap;

    let path = vendored_yaml_paths()
        .into_iter()
        .find(|p| p.ends_with("tplink-kasa-smart-plug.yaml"))
        .expect("the Kasa spec is vendored");
    let yaml = fs::read_to_string(path).unwrap();
    let read = |entity: &str, pairs: &[(&str, &str)]| -> Option<f64> {
        let returned: HashMap<String, String> = pairs
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect();
        read_network_entity(yaml.clone(), entity.to_string(), returned)
            .expect("the entity exists")
            .and_then(|reading| reading.number)
    };
    let close = |got: Option<f64>, want: f64| {
        let got = got.expect("a reading");
        assert!((got - want).abs() < 1e-9, "{got} != {want}");
    };

    // Hardware v1: the fallback path, scaled into the primary's unit.
    close(
        read("Voltage", &[("emeter.get_realtime.voltage_mv", "120512")]),
        120.512,
    );
    close(
        read("Current", &[("emeter.get_realtime.current_ma", "415")]),
        0.415,
    );
    // Current firmware: the primary path, untouched.
    close(
        read("Voltage", &[("emeter.get_realtime.voltage", "120.5")]),
        120.5,
    );
    // Both present: the spec's first choice, never the fallback.
    close(
        read(
            "Voltage",
            &[
                ("emeter.get_realtime.voltage", "120.5"),
                ("emeter.get_realtime.voltage_mv", "999999"),
            ],
        ),
        120.5,
    );
    // Neither: unknown, not a fabricated zero.
    assert_eq!(read("Voltage", &[("emeter.get_realtime.power", "3")]), None);
}

/// A Roku TV is a Roku, not a three-way tie between TV makers.
///
/// A TCL Roku answers its own `roku:ecp` and, like every TV, both DIAL search
/// targets. sony-bravia claims the DIAL service form and vizio-smartcast the
/// device form, so all three came back Strong and the scan list could only say
/// "Supported device" — the matcher knew exactly what it was looking at and
/// then threw it away in the tie. The Sony and the Vizio each still match on
/// their own vendor axis, which is pinned here too so the fix cannot cost them
/// their identity.
#[test]
fn a_roku_tv_is_named_by_ecp_not_tied_with_every_dial_tv() {
    use liberated_bread_core::api::device_api::{
        load_device_spec, match_network_device, MatchConfidence, NetworkDeviceDto, SpecIdentityDto,
    };

    let identities: Vec<SpecIdentityDto> = vendored_yaml_paths()
        .into_iter()
        .filter_map(|path| load_device_spec(fs::read_to_string(path).ok()?).ok())
        .map(|spec| SpecIdentityDto::from(&spec))
        .collect();
    let host = |ssdp: &[&str], mdns: &[&str]| NetworkDeviceDto {
        name: "TCL Roku TV".into(),
        hostname: None,
        service_types: mdns.iter().map(|t| t.to_string()).collect(),
        ssdp_targets: ssdp.iter().map(|t| t.to_string()).collect(),
        answered_lan_protocols: Vec::new(),
        txt: Default::default(),
        port: Some(8060),
        mac: None,
        ssdp_udn: None,
    };
    let strong = |device: NetworkDeviceDto| -> Vec<String> {
        match_network_device(identities.clone(), device)
            .into_iter()
            .filter(|m| m.confidence == MatchConfidence::Strong)
            .map(|m| m.device_name)
            .collect()
    };

    let roku = strong(host(
        &[
            "roku:ecp",
            "urn:dial-multiscreen-org:service:dial:1",
            "urn:dial-multiscreen-org:device:dial:1",
            "upnp:rootdevice",
        ],
        &["_airplay._tcp.local.", "_raop._tcp.local."],
    ));
    assert_eq!(
        roku.len(),
        1,
        "a Roku TV must have one Strong match, got {roku:?}"
    );
    assert!(
        roku[0].contains("Roku"),
        "a Roku TV must be named as a Roku, got {roku:?}"
    );

    let sony = strong(host(
        &[
            "urn:schemas-sony-com:service:ScalarWebAPI:1",
            "urn:dial-multiscreen-org:service:dial:1",
        ],
        &[],
    ));
    assert!(
        sony.len() == 1 && sony[0].contains("Sony"),
        "a Bravia still matches on ScalarWebAPI, got {sony:?}"
    );

    let vizio = strong(host(
        &["urn:dial-multiscreen-org:device:dial:1"],
        &["_viziocast._tcp.local."],
    ));
    assert!(
        vizio.len() == 1 && vizio[0].contains("Vizio"),
        "a Vizio still matches on `_viziocast._tcp`, got {vizio:?}"
    );
}

/// A reading the app cannot take is not a card.
///
/// `tcp-json` and `udp` name a SHAPE — JSON down a socket, a datagram — that
/// several vendors frame differently, so the handler is what says whether this
/// app can speak it. Actions already had that gate; readings did not, so a
/// Tuya gas sensor (0x55aa + AES), before the app spoke it, opened on seven
/// cards whose readings could never arrive, three of them controls with no
/// action at all. The handlers
/// the app does speak on those transports keep every reading.
#[test]
fn a_reading_the_app_cannot_take_is_not_a_card() {
    use liberated_bread_core::api::device_api::network_entities_for_device;

    let surface = |file: &str| {
        let yaml = fs::read_to_string(spec_path(file)).expect("spec reads");
        network_entities_for_device(yaml, Vec::new()).expect("surface resolves")
    };

    // yeelight-wifi.yaml was here until upstream #127 named its handler, and
    // tuya-wifi-gas-sensor.yaml until `tuya_control` spoke its.
    {
        let file = "roborock-local.yaml";
        let resolved = surface(file);
        assert!(
            resolved.entities.is_empty(),
            "{file}: no handler this app implements, so nothing can be read or \
             sent — got {:?}",
            resolved
                .entities
                .iter()
                .map(|e| &e.name)
                .collect::<Vec<_>>()
        );
        assert!(
            !resolved.hidden_names.is_empty(),
            "{file}: what is not drawn is still counted"
        );
    }

    for file in ["tplink-kasa-smart-plug.yaml", "rabbit-air-purifier.yaml"] {
        let resolved = surface(file);
        assert!(
            resolved
                .entities
                .iter()
                .any(|e| !e.state_command.is_empty() && e.actions.is_empty()),
            "{file}: its handler is implemented, so its pure readings stay"
        );
    }
}

/// A BLE family spec narrows to the model in front of it.
///
/// `device.variants[]` had two axes, SSDP and a state probe, and a BLE device
/// has neither — so a family spec narrowed to nothing and every model's
/// entities came across at once. seeblue-motorcycle-led and
/// leds2rave4-lunchbox-led each declare TWO lights with the SAME NAME speaking
/// DIFFERENT command dialects, and the consumer's name dedupe kept whichever
/// the spec declared first: a LEDGlowV2 driven with the Direct dialect's
/// frames, silently and always.
#[test]
fn a_ble_family_spec_narrows_to_the_device_in_front_of_it() {
    use liberated_bread_core::api::device_api::ble_variant_names_for_device;

    let spec = |file: &str| fs::read_to_string(spec_path(file)).expect("spec reads");
    let matched = |file: &str, name: &str, uuids: &[&str]| {
        ble_variant_names_for_device(
            spec(file),
            name.to_string(),
            uuids.iter().map(|u| u.to_string()).collect(),
        )
        .expect("narrowing resolves")
    };

    // Two dialects, told apart only by the advertised name. Exactly one
    // variant survives, and it is the right one — which matters because the
    // two ENTITIES share a name, so the variant is the only thing that
    // distinguishes them.
    assert_eq!(
        matched("seeblue-motorcycle-led.yaml", "LEDGlowV2", &[]),
        vec!["LEDGlow-V2"]
    );
    assert_eq!(
        matched("seeblue-motorcycle-led.yaml", "LEDGlowMoto", &[]),
        vec!["Direct"]
    );

    // The trap. SP110E declares ONLY service ffe0, which SP107E also carries
    // alongside its name prefix — so a rule that merely required every
    // DECLARED axis to match would hand an SP107E device both dialects again.
    // The most specific match wins: two axes beat one.
    const FFE0: &str = "0000ffe0-0000-1000-8000-00805f9b34fb";
    assert_eq!(
        matched("leds2rave4-lunchbox-led.yaml", "SP107e_ABC", &[FFE0]),
        vec!["SP107E"],
        "SP107E must not also claim SP110E"
    );
    assert_eq!(
        matched("leds2rave4-lunchbox-led.yaml", "unnamed-strip", &[FFE0]),
        vec!["SP110E"]
    );

    // A treadmill's verbs come from the service it actually carries, when
    // the spec declares that discriminator. Upstream removed it from UREVO's
    // FT variant, so FFF0 deliberately leaves all variants available.
    const FTMS: &str = "00001826-0000-1000-8000-00805f9b34fb";
    const FT: &str = "0000fff0-0000-1000-8000-00805f9b34fb";
    assert_eq!(matched("urevo-walking-pad.yaml", "", &[FTMS]), vec!["FTMS"]);
    assert!(matched("urevo-walking-pad.yaml", "", &[FT]).is_empty());

    // THE SPELLING THE APP ACTUALLY SENDS.
    //
    // Everything above hands over the full 128-bit form a spec is written in.
    // Dart does not: `SpecMatchRequest.forServices` folds every discovered
    // service through `normalizeUuid` first, so what crosses the FFI is
    // `1826`, `ffe0`. Comparing that to the spec's raw string is false, so the
    // service axis matched nothing, every variant was rejected for failing a
    // declared axis, and the empty result read as "do not narrow" — the
    // behaviour that shipped before any of this existed. Both features built
    // on this narrowing were inert in the app for as long as this test only
    // spoke the long form.
    //
    // So both spellings, on every spec that narrows by service. A test that
    // agrees with the code instead of with its caller is worth nothing, and
    // this is what that looks like when it happens.
    for (spec_file, name, short, long, expected) in [
        ("urevo-walking-pad.yaml", "", "1826", FTMS, "FTMS"),
        ("kingsmith-walkingpad.yaml", "", "1826", FTMS, "FTMS"),
        (
            "kingsmith-walkingpad.yaml",
            "",
            "fe00",
            "0000fe00-0000-1000-8000-00805f9b34fb",
            "WiLink",
        ),
        (
            "leds2rave4-lunchbox-led.yaml",
            "unnamed-strip",
            "ffe0",
            FFE0,
            "SP110E",
        ),
    ] {
        assert_eq!(
            matched(spec_file, name, &[short]),
            vec![expected],
            "{spec_file} must narrow on the short form Dart sends ({short})"
        );
        assert_eq!(
            matched(spec_file, name, &[short]),
            matched(spec_file, name, &[long]),
            "{spec_file}: the two spellings of one UUID must agree"
        );
    }

    // The negative that matters most: a device matching NO variant narrows to
    // nothing, which the consumer reads as "show everything". Narrowing a
    // device we cannot identify would blank it.
    assert!(matched("urevo-walking-pad.yaml", "", &[]).is_empty());
    assert!(matched("seeblue-motorcycle-led.yaml", "SomethingElse", &[]).is_empty());

    // And the specs that narrow by service alone must still narrow: a real
    // Airthings carries one family's services.
    let airthings = parse_device_spec(&spec("airthings-wave-family.yaml")).expect("parses");
    let variants = airthings
        .device
        .variants
        .as_ref()
        .and_then(|v| v.as_sequence())
        .expect("airthings declares variants");
    let first: Vec<&str> = variants
        .iter()
        .filter_map(|v| {
            v.get("identification")?
                .get("service_uuids")?
                .as_sequence()?
                .first()?
                .as_str()
        })
        .take(1)
        .collect();
    assert!(
        !first.is_empty(),
        "airthings variants declare service uuids"
    );
    let one_model = matched("airthings-wave-family.yaml", "", &first);
    assert_eq!(
        one_model.len(),
        1,
        "one model's services identify one model: {one_model:?}"
    );
}

/// Every entity that scopes itself to a variant carries that scoping across
/// the FFI, or the consumer cannot apply the narrowing above.
#[test]
fn a_scoped_entity_carries_its_variants_across_the_ffi() {
    use liberated_bread_core::api::device_api::load_device_spec;

    let dto = load_device_spec(
        fs::read_to_string(spec_path("seeblue-motorcycle-led.yaml")).expect("reads"),
    )
    .expect("parses");
    let lights: Vec<&Vec<String>> = dto
        .entities
        .iter()
        .filter(|e| e.name == "Motorcycle LEDs")
        .map(|e| &e.variants)
        .collect();
    assert_eq!(
        lights.len(),
        2,
        "both dialects still cross; narrowing picks"
    );
    assert_ne!(
        lights[0], lights[1],
        "the variants are the ONLY thing telling these two apart — they share a name"
    );
    assert!(lights.iter().all(|v| !v.is_empty()));
}

/// The catalogue's setup restructure files a multi-phase route as ONE method
/// carrying `stages` — and a consumer that reads only `steps` silently
/// renders those routes as prose with no procedure. This pins, across every
/// vendored spec, that a method upstream gave stages surfaces them with their
/// steps intact, so the next restructure fails here instead of on a phone.
#[test]
fn staged_setup_routes_keep_their_procedures() {
    use liberated_bread_core::spec::setup::setup_instructions;

    let mut staged_specs = 0;
    for path in vendored_yaml_paths() {
        let yaml =
            fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()));
        let raw: serde_yaml::Value = match serde_yaml::from_str(&yaml) {
            Ok(v) => v,
            // every_vendored_spec_parses_ok owns unparseable specs.
            Err(_) => continue,
        };
        let raw_staged = raw
            .get("device")
            .and_then(|d| d.get("setup"))
            .and_then(|s| s.get("methods"))
            .and_then(|m| m.as_sequence())
            .map(|methods| methods.iter().filter(|m| m.get("stages").is_some()).count())
            .unwrap_or(0);
        if raw_staged == 0 {
            continue;
        }
        staged_specs += 1;

        let spec = parse_device_spec(&yaml)
            .unwrap_or_else(|e| panic!("{} should parse: {e}", path.display()));
        let instructions = setup_instructions(&spec).unwrap_or_else(|| {
            panic!(
                "{} declares staged setup methods but yields no instructions",
                path.display()
            )
        });
        let surfaced = instructions
            .methods
            .iter()
            .filter(|m| !m.stages.is_empty())
            .count();
        assert_eq!(
            surfaced,
            raw_staged,
            "{}: {raw_staged} staged method(s) in the YAML, {surfaced} surfaced",
            path.display()
        );
        for method in instructions.methods.iter().filter(|m| !m.stages.is_empty()) {
            let steps: usize = method.stages.iter().map(|s| s.steps.len()).sum();
            assert!(
                steps > 0,
                "{}: staged route {:?} surfaces no steps at all",
                path.display(),
                method.name
            );
        }
    }
    // The restructure folded eight routes; a catalogue refresh that loses
    // them all at once is a parse regression, not a spec change.
    assert!(
        staged_specs >= 8,
        "expected at least the eight staged routes upstream filed, found {staged_specs}"
    );
}

/// hue-bridge moved `issues_credentials` onto its button_pairing STAGE. If
/// the credential join stops seeing it, `must_be_asked_for` flips true and
/// the app prompts a person to hand-type the whitelist username the link
/// button was about to mint — the exact anti-pattern the credentials card's
/// own docs forbid.
#[test]
fn hue_username_is_issued_by_the_link_button_stage() {
    use liberated_bread_core::spec::credentials::required_credentials;

    let yaml = fs::read_to_string(spec_path("hue-bridge.yaml"))
        .expect("hue-bridge.yaml should be bundled");
    let spec = parse_device_spec(&yaml).expect("hue-bridge.yaml should parse");
    let credentials = required_credentials(&spec);
    let username = credentials
        .iter()
        .find(|c| c.name == "username")
        .expect("hue declares the whitelist username credential");
    let issued = username.issued_by.as_ref().expect(
        "the link-button stage issues the username; None here means the UI would prompt for it",
    );
    assert_eq!(issued.method, "button_pairing");
    assert!(!username.must_be_asked_for());
}

/// Every regex matcher the catalogue writes must COMPILE in this build.
/// Upstream validates patterns with Python `re`, which accepts `\d`, `\w`,
/// `\b` and `(?i)`; the regex crate only compiles those with its
/// `unicode-perl`/`unicode-case` features on. A pattern that fails to
/// compile is cached as a permanent non-match — a matcher that silently
/// claims nothing, which for a warning-category spec is fail-open. This
/// gate turns that silence into a red test the moment a refreshed catalogue
/// (or a feature-list trim in Cargo.toml) produces an uncompilable pattern.
#[test]
fn every_vendored_regex_matcher_compiles_in_this_build() {
    fn regex_values(node: &serde_yaml::Value, out: &mut Vec<String>) {
        match node {
            serde_yaml::Value::Mapping(map) => {
                let is_regex = map
                    .get("match")
                    .and_then(|m| m.as_str())
                    .is_some_and(|m| m == "regex");
                if is_regex {
                    if let Some(value) = map.get("value").and_then(|v| v.as_str()) {
                        out.push(value.to_string());
                    }
                    if let Some(values) = map.get("values").and_then(|v| v.as_sequence()) {
                        out.extend(values.iter().filter_map(|v| v.as_str().map(str::to_string)));
                    }
                }
                for (_, child) in map {
                    regex_values(child, out);
                }
            }
            serde_yaml::Value::Sequence(seq) => {
                for child in seq {
                    regex_values(child, out);
                }
            }
            _ => {}
        }
    }

    let mut patterns = Vec::new();
    for path in vendored_yaml_paths() {
        let text = fs::read_to_string(&path).expect("vendored yaml is readable");
        let Ok(doc) = serde_yaml::from_str::<serde_yaml::Value>(&text) else {
            continue; // every_vendored_spec_parses_ok owns parse failures
        };
        regex_values(&doc, &mut patterns);
    }
    assert!(
        patterns.len() >= 10,
        "expected the catalogue's dozen-odd regex matchers, found {} — \
         did the matcher shape change under this gate?",
        patterns.len()
    );
    for pattern in patterns {
        // The same builder settings `regex_for` compiles with (size limits
        // bounded so a hostile pattern cannot balloon); a pattern that fails
        // HERE would match nothing THERE.
        assert!(
            regex::RegexBuilder::new(&pattern)
                .size_limit(1 << 20)
                .dfa_size_limit(1 << 20)
                .build()
                .is_ok(),
            "vendored matcher pattern {pattern:?} does not compile in this build's \
             regex feature set (see the regex entry in Cargo.toml)"
        );
    }
}

/// Both vendored televisions must DECLARE their pairing token: the stores
/// are wired only for declared credentials, so a set whose token vanishes
/// from this list re-pairs on every group run — the Allow prompt raised
/// mid-run for a TV that was already paired.
#[test]
fn the_vendored_tvs_declare_their_pairing_tokens() {
    use liberated_bread_core::spec::credentials::required_credentials;

    for file in ["samsung-tizen-tv.yaml", "lg-webos.yaml"] {
        let yaml =
            fs::read_to_string(spec_path(file)).unwrap_or_else(|_| panic!("{file} is bundled"));
        let spec = parse_device_spec(&yaml).unwrap_or_else(|_| panic!("{file} parses"));
        let credentials = required_credentials(&spec);
        let token = credentials
            .iter()
            .find(|c| c.issued_by.as_ref().is_some_and(|i| i.method == "websocket_pairing"))
            .unwrap_or_else(|| {
                panic!("{file} must report its websocket pairing credential; an empty list is what re-paired TVs mid-group-run")
            });
        assert!(
            !token.must_be_asked_for(),
            "{file}: a pairing-minted token must never be prompted for"
        );
    }
}

/// Every catalogue parameter that names its codes must reach a consumer as a
/// CHOICE, not as a range.
///
/// They are real switches and mode bytes — elk-bledom's on/off `state`,
/// wl-smartled's four-way `light_mode` — and the struct that carries a BLE
/// parameter had no field for the table, so every one of them drew as a
/// 0..255 slider with no hint that two or four values mean anything. The
/// non-empty guard catches a reader that finds nothing; the per-parameter
/// assertions hold every current and future entry to the same contract without
/// pinning the catalogue's size.
///
/// Two spellings are counted. The catalogue wrote these as a `values` table
/// until upstream moved every one to the schema's `allowed` + index-paired
/// `labels` form; a spec pack older than that move still says `values`, and
/// both must read as the same choice. So must `labels` beside a contiguous
/// `min`..`max` range with no `allowed` (aranet4's history `param`,
/// aurora-led-shoes' `state`): a range is how a set with no gaps is written.
#[test]
fn the_vendored_coded_parameters_offer_their_codes_as_choices() {
    let mut coded: Vec<(String, String, String, usize)> = Vec::new();
    for path in vendored_yaml_paths() {
        let raw = fs::read_to_string(&path).expect("a bundled spec should read");
        let Ok(spec) = parse_device_spec(&raw) else {
            continue;
        };
        for service in &spec.services {
            for characteristic in &service.characteristics {
                let Some(commands) = &characteristic.commands else {
                    continue;
                };
                for (command_name, command) in commands {
                    let Some(parameters) = &command.parameters else {
                        continue;
                    };
                    for (name, parameter) in &parameters.params {
                        if parameter.values.is_none() && parameter.labels.is_none() {
                            continue;
                        }
                        let choices = parameter.allowed_with_labels().unwrap_or_else(|| {
                            panic!(
                                "{}: {command_name}.{name} declares a code table and \
                                     offers no choices",
                                path.display()
                            )
                        });
                        coded.push((
                            path.file_name().unwrap().to_string_lossy().into_owned(),
                            command_name.clone(),
                            name.clone(),
                            choices.len(),
                        ));
                    }
                }
            }
        }
    }
    assert!(
        !coded.is_empty(),
        "no coded BLE parameters were read from the catalogue"
    );
    assert!(
        coded.iter().all(|(_, _, _, count)| *count >= 2),
        "a code table with one entry is not a choice: {coded:#?}"
    );
}

/// No bundled entity may claim a state poll the spec cannot answer.
///
/// `state_command` NAMES something in the spec's own vocabulary — the schema
/// says so in those words — and `render_state_request` answers CommandNotFound
/// for anything else. Divoom's panels and a Sony set write a wire call from
/// the vendor's own protocol there (`Channel/GetOnOff`, `getPowerStatus`), and
/// while those were admitted the screen polled them every four seconds and
/// drew sensors that could never fill. The resolver refuses them now; this is
/// the guard that a refresh reintroducing one is visible here rather than on a
/// device.
#[test]
fn no_vendored_entity_binds_a_state_command_that_cannot_be_rendered() {
    use liberated_bread_core::protocol::http::render_state_request;
    use liberated_bread_core::spec::bindings::{network_entities, state_binding, StateBinding};

    for path in vendored_yaml_paths() {
        let raw = fs::read_to_string(&path).expect("a bundled spec should read");
        let Ok(spec) = parse_device_spec(&raw) else {
            continue;
        };
        for entity in network_entities(&spec) {
            let Some(StateBinding::Command(name)) = state_binding(&spec, entity) else {
                continue;
            };
            // Placeholders are the caller's to fill, so an empty value map
            // may still fail on one; what must not happen is the command
            // being unknown.
            if let Err(e) = render_state_request(&spec, name, &Default::default()) {
                assert!(
                    !e.to_string().contains("not found"),
                    "{}: entity {:?} binds state_command {name:?}, which this \
                     spec describes nowhere: {e}",
                    path.display(),
                    entity.name
                );
            }
        }
    }
}

/// Every `udp_broadcast` block in the catalogue parses into the typed model,
/// and what it does declare is well-formed.
///
/// A block may still be one the scan cannot act on: no bytes to send, or a
/// reply in a dialect nothing here reads. Those are left alone, and
/// `scripts/spec_coverage.sh` lists them.
#[test]
fn every_declared_udp_probe_parses() {
    let mut declaring = 0usize;
    let mut with_payload = 0usize;
    let mut without_payload = 0usize;

    for file in vendored_yaml_paths() {
        let path = file.file_name().unwrap().to_string_lossy().into_owned();
        let yaml = fs::read_to_string(&file).expect("spec file should be readable");
        let Ok(spec) = parse_device_spec(&yaml) else {
            continue; // parseability is `every_vendored_spec_parses_ok`'s job
        };
        let probes = spec.device.udp_broadcast_probes();
        if probes.is_empty() {
            continue;
        }
        declaring += 1;
        for probe in &probes {
            assert!(
                probe.port.is_some(),
                "{path}: a udp_broadcast probe with no port cannot be sent or listened for"
            );
            match probe.probe_hex.as_deref() {
                Some(hex) => {
                    with_payload += 1;
                    assert!(
                        hex.len() % 2 == 0 && hex.chars().all(|c| c.is_ascii_hexdigit()),
                        "{path}: probe_hex is not hex: {hex}"
                    );
                }
                // Nothing to send. Either the device announces itself, or the
                // spec does not know the bytes; the scan sends nothing for it.
                None => without_payload += 1,
            }
            if let Some(mapping) = &probe.identity_mapping {
                for field in mapping.stable_keys.iter().chain(mapping.display.iter()) {
                    assert!(
                        !field.name().is_empty(),
                        "{path}: an identity field resolves to no name"
                    );
                }
            }
        }
    }

    assert!(
        declaring >= 10,
        "the catalogue declared {declaring} udp_broadcast specs; it had 10 when this \
         was written, and a drop means a spec lost its block"
    );
    assert!(
        with_payload > 0 && without_payload > 0,
        "both shapes are exercised"
    );
}

/// `_readableIdentityDialects` in real_network_scan_service.dart, read from
/// the source: the dialects the Dart catalogue-probe transport can lift a
/// stable key in, and so the only ones it sends a probe for. Constants named
/// in the set (`_popledDialect`) are resolved through their declarations.
fn dart_readable_identity_dialects() -> BTreeSet<String> {
    let dart = fs::read_to_string(repo_root().join("lib/services/real_network_scan_service.dart"))
        .expect("readable");
    let body = dart
        .split("const _readableIdentityDialects = {")
        .nth(1)
        .and_then(|rest| rest.split("};").next())
        .expect("Dart declares _readableIdentityDialects");
    body.split(',')
        .map(str::trim)
        .filter(|entry| !entry.is_empty())
        .map(|entry| {
            if let Some(quoted) = entry.strip_prefix('\'').and_then(|e| e.strip_suffix('\'')) {
                return quoted.to_string();
            }
            let declaration = format!("const {entry} = '");
            let value = dart
                .split(&declaration)
                .nth(1)
                .and_then(|rest| rest.split('\'').next())
                .unwrap_or_else(|| panic!("{entry} is not a string constant"));
            value.to_string()
        })
        .collect()
}

/// The probes the catalogue hands the scanner are the ones the app already
/// sends, byte for byte.
///
/// Four vendor probes lived as Dart constants beside a hand-written transport
/// each (`_ubiquitiProbe`, `_mikrotikProbe`, the Kasa `get_sysinfo` plaintext,
/// and Rust's own `roomba::DISCOVERY_PROBE`), with nothing tying them to the
/// spec that documents the same bytes. They agree today — this pins that, so
/// moving the transports onto catalogue data is a swap rather than a rewrite,
/// and so a spec edit that changes a probe cannot silently diverge from the
/// constant the way the LIFX header offset once did.
#[test]
fn the_catalogue_hands_over_the_probes_the_app_already_sends() {
    use liberated_bread_core::api::spec_handle::new_catalogue;

    let mut catalogue = new_catalogue();
    let paths = vendored_yaml_paths();
    let keys: Vec<String> = paths
        .iter()
        .map(|p| p.file_name().unwrap().to_string_lossy().into_owned())
        .collect();
    let yamls: Vec<String> = paths
        .iter()
        .map(|p| fs::read_to_string(p).expect("spec file should be readable"))
        .collect();
    let failed = catalogue
        .add_specs(keys, yamls)
        .expect("the bundled catalogue should load");
    assert!(
        failed.is_empty(),
        "specs failed to parse: {:?}",
        failed.iter().map(|f| &f.key).collect::<Vec<_>>()
    );

    let probes = catalogue.udp_broadcast_probes();
    let by_key =
        |key: &str, port: u16| -> Vec<&liberated_bread_core::api::spec_handle::UdpProbeDto> {
            probes
                .iter()
                .filter(|p| p.spec_key == key && p.port == port)
                .collect()
        };

    // Ubiquiti and UniFi Protect: the same four bytes on 10001.
    for key in ["ubiquiti-unifi-device.yaml", "unifi-protect-camera.yaml"] {
        let found = by_key(key, 10001);
        assert_eq!(found.len(), 1, "{key}: one probe on 10001");
        assert_eq!(
            found[0].probe,
            vec![0x01, 0x00, 0x00, 0x00],
            "{key}: must match `_ubiquitiProbe` in real_network_scan_service.dart"
        );
    }

    // MikroTik MNDP: a four-byte-zero solicitation on 5678.
    let mikrotik = by_key("mikrotik-routeros.yaml", 5678);
    assert_eq!(mikrotik.len(), 1);
    assert_eq!(
        mikrotik[0].probe,
        vec![0, 0, 0, 0],
        "must match `_mikrotikProbe` in real_network_scan_service.dart"
    );
    assert!(
        mikrotik[0].passive_ok,
        "a RouterOS box also beacons unprompted, which is why that transport \
         binds :5678 rather than an ephemeral port"
    );

    // iRobot: the nine ASCII bytes Rust already holds.
    let roomba = by_key("irobot-roomba.yaml", 5678);
    assert_eq!(roomba.len(), 1);
    assert_eq!(
        roomba[0].probe,
        liberated_bread_core::protocol::roomba::DISCOVERY_PROBE.to_vec(),
        "the spec and `roomba::DISCOVERY_PROBE` describe the same nine bytes"
    );

    // Kasa: the spec carries the ENCRYPTED datagram, so it decrypts to the
    // plaintext the Dart constant holds. XOR-autokey, initial key 171.
    let kasa = by_key("tplink-kasa-smart-plug.yaml", 9999);
    assert_eq!(kasa.len(), 1);
    let mut key = 171u8;
    let plain: Vec<u8> = kasa[0]
        .probe
        .iter()
        .map(|&c| {
            let p = c ^ key;
            key = c;
            p
        })
        .collect();
    assert_eq!(
        String::from_utf8(plain).expect("the Kasa probe decrypts to JSON"),
        r#"{"system":{"get_sysinfo":null}}"#,
        "must match `_kasaProbeJson` in real_network_scan_service.dart"
    );

    // Govee and Yeelight: the multicast probes the Dart transports send by
    // hand, which the catalogue now states too. Byte-for-byte the same, which
    // is what lets `_probesWithTheirOwnTransport` skip them without losing a
    // device.
    //
    // Govee answers on `listen_port: 4002`, which the DTO now carries so a
    // generic caller can bind it first. The hand-written transport still owns
    // this probe, and its bytes are pinned from the spec itself.
    let govee_dto = by_key("govee-rgbic-light.yaml", 4001);
    assert_eq!(govee_dto.len(), 1);
    assert_eq!(govee_dto[0].listen_port, Some(4002));
    let bisecur_dto = by_key("hormann-bisecur-gateway.yaml", 4001);
    assert_eq!(bisecur_dto.len(), 1);
    assert_eq!(bisecur_dto[0].listen_port, Some(4002));
    let govee_spec = parse_device_spec(
        &fs::read_to_string(spec_path("govee-rgbic-light.yaml")).expect("readable"),
    )
    .expect("govee parses");
    let govee = govee_spec.device.udp_broadcast_probes();
    assert_eq!(govee.len(), 1);
    assert_eq!(govee[0].listen_port, Some(4002));
    assert_eq!(govee[0].multicast_group.as_deref(), Some("239.255.255.250"));
    let govee_hex = govee[0]
        .probe_hex
        .as_deref()
        .expect("govee carries a probe");
    let govee_bytes: Vec<u8> = (0..govee_hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&govee_hex[i..i + 2], 16).expect("hex"))
        .collect();
    assert_eq!(
        String::from_utf8(govee_bytes).expect("the Govee probe is JSON"),
        r#"{"msg":{"cmd":"scan","data":{"account_topic":"reserve"}}}"#,
        "must match `_goveeProbe` in real_network_scan_service.dart"
    );
    for key in ["yeelight-wifi.yaml", "yeelight-cube-lamp.yaml"] {
        let yeelight = by_key(key, 1982);
        assert_eq!(yeelight.len(), 1, "{key}: one probe on 1982");
        assert_eq!(
            yeelight[0].broadcast_address, "239.255.255.250",
            "{key}: its multicast_group is the destination, not a broadcast"
        );
        assert_eq!(
            String::from_utf8(yeelight[0].probe.clone()).expect("an M-SEARCH is ASCII"),
            "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1982\r\n\
             MAN: \"ssdp:discover\"\r\nST: wifi_bulb\r\n\r\n",
            "{key}: must match `_yeelightProbe` in real_network_scan_service.dart"
        );
    }

    // What the catalogue-driven transport must keep sending. Not the whole
    // list: a new spec whose probe the scan can use is sent with no change
    // here, which is the point of reading them as data. Two rules decide it,
    // both Dart's: the probe has bytes, and its reply carries a stable key in
    // a dialect Dart reads (an allowlist, `_readableIdentityDialects`).
    let readable_dialects = dart_readable_identity_dialects();
    assert_eq!(
        readable_dialects,
        BTreeSet::from(gaps::READABLE_PROBE_DIALECTS.map(String::from)),
        "_readableIdentityDialects changed: gaps.rs reports by its own copy"
    );
    let would_send = |key: &str, port: u16| {
        by_key(key, port)
            .into_iter()
            .filter(|p| !p.probe.is_empty())
            .filter(|p| {
                p.stable_keys
                    .iter()
                    .any(|k| readable_dialects.contains(k.dialect.as_str()))
            })
            .count()
    };
    for (key, port, count) in [
        ("big-ass-fans-senseme.yaml", 31415, 1),
        ("hormann-bisecur-gateway.yaml", 4001, 1),
        ("led-space.yaml", 9090, 1),
        ("limitlessled-milight-bridge.yaml", 48899, 2),
        ("meross-wifi-appliances.yaml", 9988, 1),
        ("sengled-wifi-bulb.yaml", 9080, 1),
    ] {
        assert_eq!(would_send(key, port), count, "{key}: probes sent to {port}");
    }

    // The LED space panel: the spec prints the frame in its softap method
    // (`aa 55 ff ff 08 00 01 00 c1 03 0a 00 d4 03`) and says a UDP datagram
    // carries a u16-LE length ahead of it. Built, not copied; its reply is a
    // frame too, read in the core's own `popled` dialect for the keys the
    // spec's `discovery.identity` names. The Aqara hub's prose probe, whose
    // bytes carry this phone's address, stays unsent.
    let panel = by_key("led-space.yaml", 9090);
    assert_eq!(panel.len(), 1);
    assert_eq!(
        panel[0].probe,
        [
            0x0E, 0x00, 0xAA, 0x55, 0xFF, 0xFF, 0x08, 0x00, 0x01, 0x00, 0xC1, 0x03, 0x0A, 0x00,
            0xD4, 0x03
        ]
    );
    assert_eq!(panel[0].broadcast_address, "255.255.255.255");
    assert_eq!(panel[0].lan_protocols, ["popled_json"]);
    assert_eq!(panel[0].stable_keys[0].dialect, "popled");
    assert_eq!(panel[0].stable_keys[0].path, "id_dev");
    // The reply holds no name of its own: `name` is this app's word for the id.
    let display = panel[0].display_field.as_ref().unwrap();
    assert_eq!(display.dialect, "popled");
    assert!(["id_dev", "name"].contains(&display.path.as_str()));
    assert!(
        probes
            .iter()
            .filter(|p| p.spec_key == "aqara-hub.yaml")
            .all(|p| p.probe.is_empty()),
        "only the popled handler's builder stands in for a prose probe"
    );

    // A SenseME reply may come back broadcast, so the probe listens on its own
    // port; the spec says so in prose rather than as a `listen_port`.
    let senseme = by_key("big-ass-fans-senseme.yaml", 31415);
    assert_eq!(senseme.len(), 1);
    assert_eq!(senseme[0].listen_port, Some(31415));
    assert_eq!(senseme[0].stable_keys[0].dialect, "field");
    assert_eq!(senseme[0].stable_keys[0].path, "3");

    // And the probes for devices the app cannot yet find are present, which is
    // the point of reading them as data (SPECS_TO_FIX.md S-10).
    assert_eq!(
        by_key("limitlessled-milight-bridge.yaml", 48899).len(),
        2,
        "the bridge answers two different probes depending on firmware"
    );
    let synology = by_key("synology-diskstation.yaml", 9999);
    assert_eq!(synology.len(), 1);
    assert!(
        synology[0].passive_ok && synology[0].probe.is_empty(),
        "a DiskStation is heard, not asked — it shares port 9999 with Kasa"
    );
}

/// The Govee thermometer on the user's desk, advertising the way its spec
/// says an H5075 does, through the whole catalogue.
///
/// The thermometer comes first, at Strong: its name, its 0xEC88 ADV service
/// UUID and its company id. It may have a Strong rival, and today it does:
/// govee-rgbic-light.yaml carries the bare "GVH" name prefix (which that
/// spec's own comment calls "deliberately loose") beside the same company id.
/// That is upstream's to narrow, so nothing here depends on it either way.
/// The plug rides on the company id alone and must stay Likely, because a
/// vendor company id by itself never makes a match Strong. The iBeacon in the
/// scan response is Apple's company id with Govee's proximity UUID, and must
/// not turn the thermometer into a Nuki.
#[test]
fn a_gvh5075_advertisement_ranks_the_thermometer_first() {
    use liberated_bread_core::api::device_api::{
        load_device_spec, match_scanned_device, ManufacturerRecordDto, MatchConfidence, ScanMatch,
        ScannedDeviceDto, SpecIdentityDto,
    };

    // Every spec, and loudly: a Govee spec that stopped parsing would
    // otherwise vanish from the ranking and make this pass for nothing.
    let identities: Vec<SpecIdentityDto> = vendored_yaml_paths()
        .into_iter()
        .map(|path| {
            let yaml =
                fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
            let spec = load_device_spec(yaml).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
            SpecIdentityDto::from(&spec)
        })
        .collect();

    const THERMO: &str = "Govee H5075 Thermometer/Hygrometer";
    const PLUG: &str = "Govee H5080 Smart Plug";
    const EC88_UUID: &str = "0000ec88-0000-1000-8000-00805f9b34fb";

    // The spec's worked example: 24.3 C, 49.0 %, battery 100.
    let sensor = ManufacturerRecordDto {
        company_id: 0xEC88,
        data: vec![0x00, 0x03, 0xB7, 0x22, 0x64, 0x00],
    };
    // The scan response: an iBeacon under 0x004C, proximity UUID
    // "INTELLI_ROCKS_HW", major 0x5075, minor 0xF2FF, as the spec records it.
    let ibeacon = ManufacturerRecordDto {
        company_id: 0x004C,
        data: vec![
            0x02, 0x15, 0x49, 0x4E, 0x54, 0x45, 0x4C, 0x4C, 0x49, 0x5F, 0x52, 0x4F, 0x43, 0x4B,
            0x53, 0x5F, 0x48, 0x57, 0x50, 0x75, 0xF2, 0xFF, 0x00,
        ],
    };
    let scan = |name: &str, uuids: &[&str], records: Vec<ManufacturerRecordDto>| {
        let device = ScannedDeviceDto {
            name: name.to_string(),
            service_uuids: uuids.iter().map(|u| u.to_string()).collect(),
            company_ids: records.iter().map(|r| r.company_id).collect(),
            manufacturer_data: records,
            mac_address: None,
            service_data: vec![],
        };
        match_scanned_device(identities.clone(), device)
    };
    let confidence_of = |matches: &[ScanMatch], name: &str| {
        matches
            .iter()
            .find(|m| m.device_name == name)
            .map(|m| m.confidence)
    };

    // The ADV_IND as captured: name, 16-bit 0xEC88 service, sensor payload.
    let adv = scan("GVH5075_2894", &[EC88_UUID], vec![sensor.clone()]);
    assert_eq!(adv[0].device_name, THERMO, "{adv:#?}");
    assert_eq!(adv[0].confidence, MatchConfidence::Strong);
    assert!(adv[0].matched_by_name_prefix);
    assert_eq!(adv[0].matched_service_uuids, vec![EC88_UUID.to_string()]);
    assert_eq!(adv[0].matched_company_ids, vec![0xEC88]);
    assert_eq!(
        confidence_of(&adv, PLUG),
        Some(MatchConfidence::Likely),
        "the plug shares only the company id"
    );

    // ADV merged with the scan response, as Android and BlueZ report it.
    let merged = scan("GVH5075_2894", &[EC88_UUID], vec![sensor.clone(), ibeacon]);
    assert_eq!(merged[0].device_name, THERMO);
    assert_eq!(merged[0].confidence, MatchConfidence::Strong);
    assert!(
        !merged.iter().any(|m| m.device_name.contains("Nuki")),
        "Govee's iBeacon claimed as a Nuki: {merged:#?}"
    );

    // Without the service UUID (a scanner that drops it) the thermometer
    // is still Strong on name + id; any lead over another Strong match is
    // then only catalogue order, so the order is not pinned.
    let bare = scan("GVH5075_2894", &[], vec![sensor]);
    assert_eq!(confidence_of(&bare, THERMO), Some(MatchConfidence::Strong));
    assert_eq!(confidence_of(&bare, PLUG), Some(MatchConfidence::Likely));

    // The plug/thermo overlap the thermo spec names: an H5086 plug's
    // "GVH5086" satisfies the thermo's "^(GVH5|Govee_H5)" discovery regex,
    // so both can be Strong on name + id, and the payload (not modelled by
    // either spec) is what would have to separate them.
    let plug = scan(
        "GVH5086_ABCD",
        &[],
        vec![ManufacturerRecordDto {
            company_id: 0xEC88,
            data: vec![0xEC, 0x00, 0x01, 0x01, 0x00],
        }],
    );
    assert_eq!(confidence_of(&plug, PLUG), Some(MatchConfidence::Strong));
    // The legacy plug name is not a thermometer's.
    let legacy = scan(
        "ihoment_H5080_ABCD",
        &[],
        vec![ManufacturerRecordDto {
            company_id: 0xEC88,
            data: Vec::new(),
        }],
    );
    assert_eq!(confidence_of(&legacy, PLUG), Some(MatchConfidence::Strong));
    assert_eq!(
        confidence_of(&legacy, THERMO),
        Some(MatchConfidence::Likely)
    );
}

/// The whole bundled catalogue behind one handle, as the app loads it.
fn vendored_catalogue() -> (
    liberated_bread_core::api::spec_handle::CatalogueHandle,
    Vec<String>,
) {
    use liberated_bread_core::api::spec_handle::new_catalogue;

    let mut catalogue = new_catalogue();
    let paths = vendored_yaml_paths();
    let keys: Vec<String> = paths
        .iter()
        .map(|p| p.file_name().unwrap().to_string_lossy().into_owned())
        .collect();
    let yamls: Vec<String> = paths
        .iter()
        .map(|p| fs::read_to_string(p).expect("spec file should be readable"))
        .collect();
    let failed = catalogue
        .add_specs(keys.clone(), yamls)
        .expect("the bundled catalogue should load");
    assert!(failed.is_empty(), "specs failed to parse");
    (catalogue, keys)
}

/// After connecting, a SIG-assigned service UUID admits a match but is not
/// identity evidence. Dart ranks any match with a non-empty
/// `matched_service_uuids` above a name match, so listing 0x1802 there made
/// the iTag spec win over any device's own name-matched spec, and 0x1826
/// (FTMS) raised a Kingsmith-vs-Urevo chooser for every treadmill.
#[test]
fn a_standard_service_uuid_is_not_reported_as_identity_after_connect() {
    use liberated_bread_core::api::device_api::MatchConfidence;

    let (catalogue, keys) = vendored_catalogue();
    let hits = |uuids: &[&str]| -> Vec<(String, bool, MatchConfidence, Vec<String>)> {
        catalogue
            .match_device("Foo".into(), uuids.iter().map(|u| u.to_string()).collect())
            .into_iter()
            .map(|m| {
                (
                    keys[m.index as usize].clone(),
                    m.matched_by_name_prefix,
                    m.confidence,
                    m.matched_service_uuids,
                )
            })
            .collect()
    };

    let itag = hits(&["1802", "180f"]);
    let (_, _, confidence, uuids) = itag
        .iter()
        .find(|(key, ..)| key == "itag-ble-tracker.yaml")
        .expect("0x1802 still admits the iTag spec");
    assert!(uuids.is_empty(), "0x1802 is SIG-assigned: {uuids:?}");
    assert_eq!(*confidence, MatchConfidence::Possible);

    let ftms = hits(&["1826"]);
    for key in ["kingsmith-walkingpad.yaml", "urevo-walking-pad.yaml"] {
        if let Some((_, _, confidence, uuids)) = ftms.iter().find(|(k, ..)| k == key) {
            assert!(
                uuids.is_empty(),
                "{key}: 0x1826 is FTMS, not a vendor: {uuids:?}"
            );
            assert_eq!(*confidence, MatchConfidence::Possible, "{key}");
        }
    }
    // No hit here carries a SIG UUID as evidence, whatever spec it is.
    for (key, _, _, uuids) in itag.iter().chain(ftms.iter()) {
        assert!(uuids.is_empty(), "{key} listed {uuids:?}");
    }
}

/// GAP, GATT, Device Information and Battery (0x1800, 0x1801, 0x180A,
/// 0x180F) are on nearly every peripheral's table once connected, so a spec
/// listing one in `identification.service_uuids` must not be admitted by it: a
/// device named "Foo" with a battery service is not a shower head. The spec's
/// own name still admits it, and the UUID is still reported beside it.
///
/// HYDRAO listed 0x180F until upstream dropped it, and no vendored spec lists
/// one now. A downloaded spec pack still can, so the scan-path half puts the
/// UUID back on HYDRAO's identity rather than losing the case.
#[test]
fn infrastructure_service_uuids_admit_no_match() {
    let (catalogue, keys) = vendored_catalogue();
    let hits = |name: &str, uuids: &[&str]| -> Vec<(String, Vec<String>)> {
        catalogue
            .match_device(name.into(), uuids.iter().map(|u| u.to_string()).collect())
            .into_iter()
            .map(|m| (keys[m.index as usize].clone(), m.matched_service_uuids))
            .collect()
    };

    let foo = hits("Foo", &["180f"]);
    assert!(foo.is_empty(), "0x180F alone names nothing: {foo:?}");
    let foo = hits("Foo", &["1800", "1801", "180a", "180f"]);
    assert!(
        foo.is_empty(),
        "infrastructure alone names nothing: {foo:?}"
    );

    let shower = hits("HYDRAO_SHOWER", &["180f"]);
    assert!(
        shower
            .iter()
            .any(|(key, _)| key == "hydrao-smart-shower.yaml"),
        "{shower:?}"
    );

    // Reported on the scan path, where a matched SIG UUID is listed.
    use liberated_bread_core::api::device_api::{
        load_device_spec, match_scanned_device, ScannedDeviceDto, SpecIdentityDto,
    };
    let mut hydrao = SpecIdentityDto::from(
        &load_device_spec(
            fs::read_to_string(spec_path("hydrao-smart-shower.yaml")).expect("readable"),
        )
        .expect("loads"),
    );
    hydrao.service_uuids = vec!["0000180f-0000-1000-8000-00805f9b34fb".into()];
    let device = |name: &str| ScannedDeviceDto {
        name: name.into(),
        service_uuids: vec!["0000180f-0000-1000-8000-00805f9b34fb".into()],
        company_ids: vec![],
        manufacturer_data: vec![],
        mac_address: None,
        service_data: vec![],
    };
    assert!(match_scanned_device(vec![hydrao.clone()], device("Foo")).is_empty());
    let matched = match_scanned_device(vec![hydrao], device("HYDRAO_SHOWER"));
    assert_eq!(matched.len(), 1);
    assert!(
        matched[0]
            .matched_service_uuids
            .iter()
            .any(|u| u.contains("180f")),
        "{:?}",
        matched[0].matched_service_uuids
    );
}

/// One list of infrastructure services, held in Rust and mirrored by Dart's
/// GATT fingerprint: the two halves of the matcher must agree on which
/// services prove nothing.
#[test]
fn dart_infrastructure_services_mirror_the_rust_list() {
    use liberated_bread_core::protocol::profiles::INFRASTRUCTURE_SERVICE_UUIDS;
    let dart =
        fs::read_to_string(repo_root().join("lib/providers/device_spec_match_provider.dart"))
            .expect("readable");
    let line = dart
        .lines()
        .find(|l| l.contains("_infrastructureServices = {"))
        .expect("Dart declares _infrastructureServices");
    let body = &line[line.find('{').unwrap() + 1..line.rfind('}').unwrap()];
    let dart_set: BTreeSet<String> = body
        .split(',')
        .map(|s| s.trim().trim_matches('\'').to_string())
        .filter(|s| !s.is_empty())
        .collect();
    let rust_set: BTreeSet<String> = INFRASTRUCTURE_SERVICE_UUIDS
        .iter()
        .map(|s| s.to_string())
        .collect();
    assert_eq!(dart_set, rust_set);
}

/// kingsmith-walkingpad declares "Target Speed" twice: WiLink (max 6.0,
/// `set_speed`) and FTMS (max 12.0, `set_target_speed`). Looked up by name,
/// every FTMS setpoint went to the WiLink entity — 8.0 was refused against
/// its max of 6, and anything lower was encoded as WiLink bytes. Addressed by
/// the entity's own index it encodes the FTMS frame the spec documents:
/// opcode 0x02 then the uint16 speed in 0.01 km/h, little-endian
/// (kingsmith-walkingpad.yaml `set_target_speed`: 4.0 km/h is `02 90 01`).
#[test]
fn a_variant_scoped_setpoint_encodes_against_its_own_entity() {
    use liberated_bread_core::api::device_api::{encode_entity_value, load_device_spec};

    let yaml = fs::read_to_string(spec_path("kingsmith-walkingpad.yaml")).expect("readable");
    let dto = load_device_spec(yaml.clone()).expect("walkingpad loads");
    let speeds: Vec<_> = dto
        .entities
        .iter()
        .filter(|e| e.name == "Target Speed")
        .collect();
    assert_eq!(speeds.len(), 2, "WiLink and FTMS both declare Target Speed");
    let ftms = speeds
        .iter()
        .find(|e| e.variants == ["FTMS"])
        .expect("an FTMS Target Speed");
    let index = ftms
        .entity_index
        .expect("Rust-built DTOs carry their index");

    let write = encode_entity_value(yaml.clone(), "Target Speed".into(), Some(index), 8.0)
        .expect("8.0 is within the FTMS entity's max of 12");
    assert_eq!(write.bytes, vec![0x02, 0x20, 0x03], "800 = 0x0320, LE");
    let four = encode_entity_value(yaml.clone(), "Target Speed".into(), Some(index), 4.0)
        .expect("4.0 encodes");
    assert_eq!(four.bytes, vec![0x02, 0x90, 0x01], "the spec's own example");

    // By name alone the entity is ambiguous, and is refused, not guessed.
    let refused = encode_entity_value(yaml.clone(), "Target Speed".into(), None, 4.0)
        .expect_err("two entities share the name");
    assert!(refused.to_string().contains("more than one"), "{refused}");
    // An index that names a different entity is refused too.
    assert!(encode_entity_value(yaml, "Target Speed".into(), Some(0), 4.0).is_err());
}

/// The catalogue handle's scan matchers and setup sweeps give exactly the
/// answers the by-value doors give over the same catalogue. The handle doors
/// exist so a scan stops shipping ~200 identities (and the adopt surface
/// megabytes of YAML) across the FFI per call; they must not also change
/// what matches.
#[test]
fn the_catalogue_handle_matches_and_sweeps_like_the_by_value_doors() {
    use liberated_bread_core::api::device_api::{
        ble_provisioning_profiles, match_network_device, match_scanned_device, setup_instructions,
        soft_ap_profiles, NetworkDeviceDto, ScannedDeviceDto,
    };
    use std::collections::HashMap;

    let (catalogue, _) = vendored_catalogue();
    let entries = catalogue.entries();
    let identities: Vec<_> = entries.iter().map(|e| e.identity.clone()).collect();

    let scanned = [
        ScannedDeviceDto {
            name: "WalkingPad".into(),
            service_uuids: vec!["1826".into(), "fe00".into()],
            company_ids: vec![],
            manufacturer_data: vec![],
            mac_address: None,
            service_data: vec![],
        },
        ScannedDeviceDto {
            name: "LYWSD03MMC".into(),
            service_uuids: vec!["181a".into()],
            company_ids: vec![0x004c],
            manufacturer_data: vec![],
            mac_address: Some("A4:C1:38:00:11:22".into()),
            service_data: vec![],
        },
        ScannedDeviceDto {
            name: "Unknown".into(),
            service_uuids: vec![],
            company_ids: vec![],
            manufacturer_data: vec![],
            mac_address: None,
            service_data: vec![],
        },
    ];
    for device in scanned {
        let by_value = match_scanned_device(identities.clone(), device.clone());
        let by_handle = catalogue.match_scanned(device.clone());
        assert_eq!(
            format!("{by_handle:?}"),
            format!("{by_value:?}"),
            "{}",
            device.name
        );
    }

    let network = [
        NetworkDeviceDto {
            name: "Hue".into(),
            hostname: None,
            service_types: vec!["_hue._tcp".into()],
            ssdp_targets: vec!["upnp:rootdevice".into()],
            answered_lan_protocols: vec![],
            port: Some(80),
            txt: HashMap::new(),
            mac: None,
            ssdp_udn: None,
        },
        NetworkDeviceDto {
            name: "web".into(),
            hostname: Some("nas.local".into()),
            service_types: vec!["_http._tcp".into()],
            ssdp_targets: vec![],
            answered_lan_protocols: vec![],
            port: None,
            txt: HashMap::new(),
            mac: None,
            ssdp_udn: None,
        },
    ];
    for device in network {
        let by_value = match_network_device(identities.clone(), device.clone());
        let by_handle = catalogue.match_network(device.clone());
        assert!(
            !by_value.is_empty() || device.name == "web",
            "{}",
            device.name
        );
        assert_eq!(
            format!("{by_handle:?}"),
            format!("{by_value:?}"),
            "{}",
            device.name
        );
    }

    let indices: Vec<u32> = entries.iter().map(|e| e.index).collect();
    let yamls: Vec<String> = vendored_yaml_paths()
        .iter()
        .map(|p| fs::read_to_string(p).expect("readable"))
        .collect();
    let soft_ap = catalogue.soft_ap_profiles(indices.clone()).unwrap();
    assert!(!soft_ap.is_empty(), "Wemo at least declares a soft-AP flow");
    assert_eq!(
        format!("{soft_ap:?}"),
        format!("{:?}", soft_ap_profiles(yamls.clone()))
    );
    let ble = catalogue
        .ble_provisioning_profiles(indices.clone())
        .unwrap();
    assert_eq!(
        format!("{ble:?}"),
        format!("{:?}", ble_provisioning_profiles(yamls.clone()))
    );
    let setup = catalogue.setup_instructions(indices).unwrap();
    assert_eq!(setup.len(), yamls.len());
    assert!(
        setup.iter().filter(|s| s.is_some()).count() > 50,
        "most of the catalogue carries setup prose"
    );
    for (held, yaml) in setup.iter().zip(yamls) {
        assert_eq!(
            format!("{held:?}"),
            format!("{:?}", setup_instructions(yaml))
        );
    }
    assert!(
        catalogue.setup_instructions(vec![u32::MAX]).is_err(),
        "an index past the catalogue is an error, not a silent drop"
    );
    assert!(
        catalogue.soft_ap_profiles(vec![u32::MAX]).is_err(),
        "an index past the catalogue is an error, not a silent drop"
    );
}

/// The printing catalogue drives the paths the app calls, not just fixtures:
/// the vendored NIIMBOT spec encodes through the public image-frame entry
/// point into a reply-gated plan, and the vendored IPP spec is a status
/// surface rather than a raster printer.
#[test]
fn the_vendored_printers_drive_their_print_paths() {
    let niimbot = std::fs::read_to_string(spec_path("niimbot-d110.yaml")).unwrap();
    let raster = liberated_bread_core::api::print_api::raster_print_for_spec(niimbot.clone(), None)
        .unwrap()
        .expect("the D110 is a raster printer");
    assert_eq!(raster.transport.as_deref(), Some("ble_write_plan"));
    assert!(raster.encodable);
    assert_eq!(raster.printable_dots, Some(96));

    let (w, h) = (96u32, 120u32);
    let mut rgb = vec![255u8; (w * h * 3) as usize];
    rgb[..3 * 40].fill(0);
    let plan =
        liberated_bread_core::api::device_api::encode_image_frame(niimbot, w, h, rgb, 0, 180)
            .expect("the D110 plan encodes from the vendored spec");
    assert_eq!(plan.writes[0].bytes[..4], [0x03, 0x55, 0x55, 0xC1]);
    assert_eq!(plan.reply_waits.len(), 10, "one per control packet");
    assert!(
        plan.completion_poll.is_some(),
        "print_end waits for the page"
    );

    let ipp = std::fs::read_to_string(spec_path("ipp-network-printer.yaml")).unwrap();
    assert!(liberated_bread_core::api::print_api::ipp_status_supported(ipp.clone()).unwrap());
    assert!(
        liberated_bread_core::api::print_api::raster_print_for_spec(ipp, None)
            .unwrap()
            .is_none()
    );
}

/// The P-touch Cube names no `protocol_handler`; it is adopted by the PT
/// raster commands it declares on `rfcomm`, prints over the RFCOMM stream,
/// and each variant gets its own head rather than the spec's first entry.
#[test]
fn the_vendored_ptouch_cube_prints_per_variant_over_rfcomm() {
    use liberated_bread_core::api::print_api::{
        brother_pt_label_canvas, brother_pt_status_request, decode_brother_pt_status,
        raster_print_for_spec, render_brother_pt_job,
    };

    let yaml = fs::read_to_string(spec_path("brother-ptouch-cube.yaml")).unwrap();
    let first = raster_print_for_spec(yaml.clone(), None).unwrap().unwrap();
    assert_eq!(first.handler.as_deref(), Some("brother_pt_raster"));
    assert_eq!(first.transport.as_deref(), Some("rfcomm_stream"));
    assert!(first.encodable);
    assert!(!first.hardware_tested);
    assert_eq!(first.variants, ["PT-P300BT", "PT-P300BTz"]);

    let p910 = raster_print_for_spec(yaml.clone(), Some("PT-P910BT".into()))
        .unwrap()
        .unwrap();
    assert_eq!((p910.dpi, p910.head_dots), (360, Some(560)));
    assert_eq!(p910.variants, ["PT-P910BT"]);

    let canvas = brother_pt_label_canvas(yaml.clone(), Some("PT-P710BT".into()), 12).unwrap();
    assert_eq!((canvas.width_dots, canvas.dpi), (70, 180));
    let job = render_brother_pt_job(
        yaml.clone(),
        Some("PT-P710BT".into()),
        12,
        vec![0u8; 70 * 40 * 3],
        70,
        40,
    )
    .unwrap();
    assert!(job[..100].iter().all(|b| *b == 0));
    assert_eq!(*job.last().unwrap(), 0x1A);
    assert_eq!(
        brother_pt_status_request(yaml, Some("PT-P710BT".into())).unwrap()[100..],
        [0x1B, 0x40, 0x1B, 0x69, 0x53]
    );
    let status = decode_brother_pt_status(vec![
        0x80, 0x20, 0x42, 0x30, 0x72, 0x30, 0, 0, 0, 0, 0x0C, 0x01, 0, 0, 0, 0, 0, 0, 0x01, 0, 0,
        0, 0, 0, 0x01, 0x08, 0, 0, 0, 0, 0, 0,
    ])
    .unwrap();
    assert!(status.ends_job);
}

/// The Lumalou's commands are the decrypted bodies of MPID frames, and once
/// `mattel_mpid` binds the command characteristic they encode through the
/// generic path to the spec's own `test_vectors.command_bodies`. GLOBAL_STATE
/// decodes by the spec's `format` from the plaintext in its frame vector, and
/// the other frames on the same characteristic decode to nothing, per its
/// `format_match`.
#[test]
fn the_lumalou_encodes_its_command_bodies_and_decodes_its_state() {
    use liberated_bread_core::api::device_api::{decode_value, encode_command, load_device_spec};
    use liberated_bread_core::protocol::mattel_mpid::{self, RX_UUID, SERVICE_UUID, TX_UUID};
    use std::collections::HashMap;

    let yaml = fs::read_to_string(spec_path("fisher-price-lumalou.yaml")).expect("readable");
    let hex = |text: &str| -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&text[i..i + 2], 16).unwrap())
            .collect()
    };
    let encode = |command: &str, params: &[(&str, f64)]| {
        encode_command(
            Some(yaml.clone()),
            Some(SERVICE_UUID.to_string()),
            TX_UUID.to_string(),
            command.to_string(),
            params
                .iter()
                .map(|(k, v)| (k.to_string(), *v))
                .collect::<HashMap<_, _>>(),
        )
        .unwrap_or_else(|e| panic!("{command}: {e}"))
    };
    assert_eq!(
        encode("set_light_color", &[("color", 4.0)]),
        hex("0110fe023c043a")
    );
    assert_eq!(
        encode("set_volume", &[("level", 4.0)]),
        hex("0110fe02370431")
    );
    assert_eq!(encode("request_global_state", &[]), hex("0110fe015352"));
    assert_eq!(
        encode(
            "set_current_date",
            &[
                ("hour_bcd", 7.0),
                ("minute_bcd", 48.0),
                ("second_bcd", 0.0),
                ("weekday", 1.0),
            ],
        ),
        hex("0110fe05300730000103")
    );
    // The rainbow pride mode picks is preset 9.
    assert_eq!(
        encode("set_light_color", &[("color", 9.0)]),
        hex("0110fe023c0937")
    );

    let decoded = decode_value(
        Some(yaml.clone()),
        Some(SERVICE_UUID.to_string()),
        RX_UUID.to_string(),
        hex("0150fe0e020110345164001002131010451048"),
    )
    .expect("GLOBAL_STATE decodes");
    let field = |name: &str| {
        let d = decoded
            .iter()
            .find(|d| d.name == name)
            .unwrap_or_else(|| panic!("{name} missing from {decoded:?}"));
        (d.uint_value.or(d.int_value), d.value_label.clone())
    };
    // `rx_seq9_decoded`, field by field.
    for (name, value) in [
        ("operation_mode", 0),
        ("activity_state", 1),
        ("music_status", 1),
        ("current_song", 3),
        ("volume", 4),
        ("playlist_duration", 5),
        ("light_status", 1),
        ("light_brightness", 6),
        ("light_color", 4),
        ("nap_status", 0),
        ("nap_duration", 0),
        ("r2r_status", 1),
        ("r2r_alarm_status", 0),
        ("time_prescaler", 0),
        ("current_stage", 2),
        ("clock_display", 1),
        ("clock_brightness", 3),
        ("clock_format", 1),
        ("routine_music_status", 0),
        ("task_reward_sfx", 1),
        ("routine_reward_sfx", 0),
        ("light_duration", 4),
        ("routine_volume", 5),
        ("routine_mode_status", 1),
        ("alarm_executing", 0),
    ] {
        assert_eq!(field(name).0, Some(value), "{name}");
    }
    assert_eq!(field("light_color").1.as_deref(), Some("green"));
    assert_eq!(field("current_stage").1.as_deref(), Some("settle"));

    // A CURRENT_DATE tick and an acknowledgement event share the
    // characteristic; neither is GLOBAL_STATE.
    for other in ["0150fe05132359000317", "007f0103000000000000"] {
        let decoded = decode_value(
            Some(yaml.clone()),
            Some(SERVICE_UUID.to_string()),
            RX_UUID.to_string(),
            hex(other),
        )
        .expect("a frame of another kind is not an error");
        assert!(decoded.is_empty(), "{other} decoded as {decoded:?}");
    }

    // Every command the surface offers encodes to a body the session layer
    // will seal; the ones with byte-string arguments are not offered, and the
    // time prescaler stays behind the spec's advanced flag.
    let dto = load_device_spec(yaml.clone()).expect("loads");
    let tx = dto
        .services
        .iter()
        .flat_map(|s| &s.characteristics)
        .find(|c| c.uuid == TX_UUID)
        .expect("the command characteristic");
    let byte_args = [
        "set_music_playlist",
        "set_sleepy_times",
        "set_r2r_times",
        "set_r2r_alarms",
        "set_day_routine",
    ];
    let mut offered = 0;
    for command in &tx.commands {
        if byte_args.contains(&command.name.as_str()) {
            assert!(!command.is_encodable, "{} takes bytes", command.name);
            continue;
        }
        assert!(
            command.is_encodable,
            "{}: {:?}",
            command.name, command.unsupported_encoding
        );
        assert_eq!(
            command.advanced,
            command.name == "set_time_prescaler",
            "{}",
            command.name
        );
        let params: Vec<(&str, f64)> = command
            .parameters
            .iter()
            .filter(|p| p.name != "checksum")
            .map(|p| {
                let value = p
                    .allowed
                    .as_ref()
                    .and_then(|a| a.first().copied())
                    .map(|v| v as f64)
                    .or(p.min)
                    .unwrap_or(0.0);
                (p.name.as_str(), value)
            })
            .collect();
        let body = encode(&command.name, &params);
        if command.name != "enable_rx" {
            assert_eq!(body[..3], [0x01, 0x10, 0xFE], "{}", command.name);
        }
        mattel_mpid::check_body(&body).unwrap_or_else(|e| panic!("{}: {e}", command.name));
        offered += 1;
    }
    assert_eq!(offered, tx.commands.len() - byte_args.len());

    // The light the group's pride mode drives, and nothing bound to the
    // prescaler.
    let light = dto
        .entities
        .iter()
        .find(|e| e.name == "Night Light")
        .expect("the night light");
    let roles: BTreeSet<&str> = light.actions.iter().map(|a| a.role.as_str()).collect();
    for role in ["turn_on", "turn_off", "set_brightness", "set_effect"] {
        assert!(
            roles.contains(role),
            "the night light lacks {role}: {roles:?}"
        );
    }
    // Roles bound in the mapping form carry their values: on is warm (0),
    // and the soothing buttons send state 1 and 0.
    let fixed = |entity: &str, role: &str| {
        let action = dto
            .entities
            .iter()
            .find(|e| e.name == entity)
            .and_then(|e| e.actions.iter().find(|a| a.role == role))
            .unwrap_or_else(|| panic!("{entity} {role}"));
        (
            action.command_name.clone().unwrap(),
            action.fixed_params.clone(),
        )
    };
    assert_eq!(
        fixed("Night Light", "turn_on"),
        (
            "set_light_color".to_string(),
            HashMap::from([("color".to_string(), 0.0)])
        )
    );
    assert_eq!(
        fixed("Start Soothing", "press").1,
        HashMap::from([("state".to_string(), 1.0)])
    );
    assert_eq!(
        fixed("Stop Soothing", "press").1,
        HashMap::from([("state".to_string(), 0.0)])
    );
    assert_eq!(
        fixed("Sleep Trainer", "turn_off").1,
        HashMap::from([("state".to_string(), 0.0)])
    );
    assert!(dto
        .entities
        .iter()
        .flat_map(|e| &e.actions)
        .all(|a| a.command_name.as_deref() != Some("set_time_prescaler")));
}

/// Every catalogue device spec answers the pairing question since the
/// 2026-11 refresh (upstream's `test_device_specs.py` fails one without it),
/// and the setup page shows that answer — so every one of them must reach
/// the app as renderable pairing facts, BLE and Wi-Fi alike. A shape change
/// upstream that the parser silently drops would otherwise empty the page's
/// Pairing section across the whole catalogue with no test noticing.
#[test]
fn every_vendored_device_spec_yields_pairing_facts() {
    let mut missing = Vec::new();
    for path in vendored_yaml_paths() {
        // `examples/` holds reference specs, which upstream exempts.
        if path.parent().and_then(|d| d.file_name()) != Some("devices".as_ref()) {
            continue;
        }
        let yaml = fs::read_to_string(&path).expect("readable spec");
        let spec = parse_device_spec(&yaml).expect("vendored spec parses");
        let has_block = spec.device.extensions.contains_key("pairing");
        let instructions = liberated_bread_core::spec::setup::setup_instructions(&spec);
        let pairing = instructions.and_then(|i| i.pairing);
        if has_block && pairing.is_none() {
            missing.push(path.display().to_string());
        }
    }
    assert!(
        missing.is_empty(),
        "pairing blocks the parser dropped:\n{}",
        missing.join("\n")
    );
}

#[test]
fn vendored_pairing_facts_carry_pins_and_procedures() {
    let tv = parse_device_spec(&fs::read_to_string(spec_path("android-tv-remote.yaml")).unwrap())
        .unwrap();
    let p = liberated_bread_core::spec::setup::parse_pairing(&tv).expect("TV pairing");
    assert_eq!(p.required, Some(true));
    assert_eq!(p.security_mode.as_deref(), Some("app_layer"));
    let pin = p.pin.expect("TV pin");
    assert_eq!(pin.source.as_deref(), Some("device_screen"));
    assert_eq!(pin.length, Some(6));
    assert!(pin.value.is_none(), "a per-unit code is never in the spec");
    let unpair = p.unpair.expect("TV unpair");
    assert_eq!(unpair.supported, Some(true));
    assert!(!unpair.procedures.is_empty());

    let mug = parse_device_spec(&fs::read_to_string(spec_path("ember-mug.yaml")).unwrap()).unwrap();
    let p = liberated_bread_core::spec::setup::parse_pairing(&mug).expect("Ember pairing");
    // What the spec answers is the spec's business and changes as the mugs are
    // better understood. That the answers arrive is what is checked.
    assert!(p.required.is_some());
    assert_eq!(p.exclusivity.and_then(|e| e.single_connection), Some(true));
    let mode = p.enter_pairing_mode.expect("Ember pairing mode");
    assert!(!mode.procedures.is_empty());
    assert!(mode.procedures.iter().all(|p| p.verified.is_some()));
}

/// The devices that only answer inside a session their owner's credentials
/// open: every control their specs declare reaches a card, what starts
/// something asks, what stops it does not, and each body is one the session
/// takes.
#[test]
fn the_vendored_session_devices_are_driven() {
    use liberated_bread_core::api::ble_session_api::{ble_session_is_body, ble_session_setup};
    use liberated_bread_core::api::device_api::{encode_command, load_device_spec};
    use std::collections::HashMap;

    for file in [
        "easee-charge-max.yaml",
        "orbit-bhyve-ble.yaml",
        "ge-cync-ble-mesh.yaml",
    ] {
        let yaml = fs::read_to_string(spec_path(file)).expect("spec reads");
        let spec = load_device_spec(yaml.clone()).expect("loads");
        assert_eq!(spec.integration.as_deref(), Some("supported"), "{file}");
        assert!(spec.hidden_entity_names.is_empty(), "{file}: {spec:?}");

        let mut asks = 0;
        for entity in &spec.entities {
            assert!(
                entity.has_format || entity.platform.as_deref() == Some("button"),
                "{file}: {} shows no state",
                entity.name
            );
            for action in &entity.actions {
                match action.role.as_str() {
                    "turn_off" => assert!(action.ask_first.is_none(), "{file} {}", entity.name),
                    "turn_on" if entity.platform.as_deref() != Some("light") => {
                        // Cync's is a plug or a light switch, and asks no more
                        // than any other does.
                        assert_eq!(
                            action.ask_first.is_some(),
                            file != "ge-cync-ble-mesh.yaml",
                            "{file} {}",
                            entity.name
                        );
                        asks += usize::from(action.ask_first.is_some());
                    }
                    _ => {}
                }
                let values: HashMap<String, f64> = action
                    .user_params
                    .iter()
                    .map(|p| (p.clone(), action.max.unwrap_or(1.0)))
                    .chain(action.fixed_params.clone())
                    .collect();
                let body = encode_command(
                    Some(yaml.clone()),
                    Some(action.service_uuid.clone()),
                    action.characteristic_uuid.clone(),
                    action.command_name.clone().expect("a command"),
                    values,
                )
                .unwrap_or_else(|e| panic!("{file} {} {}: {e}", entity.name, action.role));
                assert!(ble_session_is_body(body));
            }
        }
        assert_eq!(asks > 0, file != "ge-cync-ble-mesh.yaml");

        let setup = ble_session_setup(yaml, HashMap::new(), String::new())
            .expect("parses")
            .expect("needs a session");
        assert!(!setup.missing.is_empty() && setup.problem.is_none());
        assert!(setup.missing.iter().all(|c| !c.description.is_empty()));
    }
    let mug = fs::read_to_string(spec_path("ember-mug.yaml")).expect("spec reads");
    assert!(ble_session_setup(mug, HashMap::new(), String::new())
        .expect("parses")
        .is_none());
}
