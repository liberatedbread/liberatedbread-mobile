// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Mock API for generating fake BLE device data.
//! Used by the Flutter mock BLE service when running in demo mode.

use crate::api::device_api::ServiceDto;
use crate::mock::simulator::{self, MockDeviceState};
use std::collections::{HashMap, HashSet};
use std::sync::{LazyLock, Mutex};

// Global mock state, keyed by device ID.
// This is intentionally simple — a single Mutex map.
// FRB calls are sequential from the Flutter UI thread anyway.
static MOCK_STATES: LazyLock<Mutex<HashMap<String, MockDeviceState>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

/// Tracks `(char_uuid, error_message)` pairs we've already complained about,
/// so a recurring spec parse failure (every BLE poll on a broken YAML) only
/// logs once instead of spamming stderr. Cleared by [`mock_reset`].
static WARNED_SPEC_FAILURES: LazyLock<Mutex<HashSet<(String, String)>>> =
    LazyLock::new(|| Mutex::new(HashSet::new()));

/// Fallback buffer length when a spec has no `format` for the requested
/// characteristic. Chosen small enough to be cheap, large enough to show
/// "something" in the hex display.
const FALLBACK_RAW_READ_LEN: usize = 4;

/// Reset all mock device state. Call when starting a new mock session.
pub fn mock_reset() {
    MOCK_STATES
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clear();
    WARNED_SPEC_FAILURES
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clear();
}

/// The GATT services of a mock device: those its spec declares, less the ones
/// it gives to other models of the family.
///
/// `model` is one of the spec's `device.variants`, and it is an error if the
/// spec lists no such model: that is a mistake in the demo's own list of
/// devices, and leaving out every model's services would hide it. Without a
/// model, every service.
pub fn mock_services(spec_yaml: String, model: Option<String>) -> anyhow::Result<Vec<ServiceDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    if let Some(model) = &model {
        anyhow::ensure!(
            simulator::has_model(&spec, model),
            "{} has no model called {model}",
            spec.device.name
        );
    }
    Ok(spec
        .services
        .iter()
        .filter(|s| {
            model
                .as_ref()
                .is_none_or(|model| simulator::has_service(s, model))
        })
        .map(ServiceDto::from)
        .collect())
}

/// Simulate reading a characteristic value for a mock device.
///
/// Uses the device spec to determine the format and generate appropriate
/// bytes; the standard Device Information strings, which no spec gives a
/// format, say what the spec says of the device. Spec parse failures are
/// logged once per `(char_uuid, message)` pair to stderr — repeated reads
/// against a broken YAML won't spam — and the read falls back to a
/// fixed-length zero buffer.
pub fn mock_read_characteristic(
    device_id: String,
    char_uuid: String,
    spec_yaml: String,
) -> Vec<u8> {
    // R-131: the spec is parsed BEFORE the lock is taken. It used to be
    // parsed while holding it, and the lock is process-wide: a demo device
    // whose spec is large (the catalogue's biggest is 123 KB) blocked every
    // other mock read for the length of a full YAML parse, once per read,
    // with a screenful of sensor tiles all reading at once. It goes through
    // the shared spec cache, so a polling tile no longer pays a full YAML
    // parse on every read; a broken spec is never cached and still reaches
    // the warn-once path below.
    let format = match crate::protocol::dispatch::parse_or_cached(&spec_yaml) {
        Ok(spec) => {
            let format = spec
                .find_decodable_characteristic(&char_uuid)
                .and_then(|(_, characteristic)| characteristic.format.clone());
            if format.is_none() {
                if let Some(text) = simulator::device_information(&spec, &char_uuid) {
                    return text;
                }
            }
            format
        }
        Err(e) => {
            warn_spec_failure_once(&char_uuid, &e.to_string());
            None
        }
    };

    let mut states = MOCK_STATES.lock().unwrap_or_else(|e| e.into_inner());
    let state = states.entry(device_id).or_default();
    match format {
        Some(format) => state.read(&char_uuid, &format),
        // No usable format — return a fixed-length zero buffer.
        None => state.read_raw(&char_uuid, FALLBACK_RAW_READ_LEN),
    }
}

fn warn_spec_failure_once(char_uuid: &str, message: &str) {
    let key = (char_uuid.to_string(), message.to_string());
    let mut warned = WARNED_SPEC_FAILURES
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    if warned.insert(key) {
        log::warn!(
            "[liberated-bread] mock_read_characteristic: failed to parse spec YAML for {char_uuid}: {message}; falling back to zero buffer"
        );
    }
}

/// Simulate writing a characteristic value for a mock device.
pub fn mock_write_characteristic(device_id: String, char_uuid: String, value: Vec<u8>) {
    let mut states = MOCK_STATES.lock().unwrap_or_else(|e| e.into_inner());
    let state = states.entry(device_id).or_default();
    state.write(&char_uuid, value);
}

#[cfg(test)]
mod tests {
    use super::*;

    const TEST_YAML: &str = r#"
device:
  name: "Test"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff2-0000-1000-8000-00805f9b34fb"
        name: "Status"
        properties: ["read"]
        format:
          - offset: 0
            length: 1
            name: "power_state"
            type: "bool"
          - offset: 1
            length: 1
            name: "brightness"
            type: "uint8"
"#;

    /// [`MOCK_STATES`] is process-wide and every test below starts by clearing
    /// it, so running them on cargo's default parallel harness lets one test's
    /// `mock_reset()` wipe another's write mid-flight. Serialize them.
    static STATE_LOCK: Mutex<()> = Mutex::new(());

    fn exclusive_state() -> std::sync::MutexGuard<'static, ()> {
        STATE_LOCK.lock().unwrap_or_else(|e| e.into_inner())
    }

    #[test]
    fn mock_read_returns_defaults() {
        let _guard = exclusive_state();
        mock_reset();
        let bytes = mock_read_characteristic(
            "device1".into(),
            "0000fff2-0000-1000-8000-00805f9b34fb".into(),
            TEST_YAML.into(),
        );
        assert_eq!(bytes.len(), 2);
        assert_eq!(bytes[0], 1); // bool default: on
        assert_eq!(bytes[1], 80); // brightness default
    }

    #[test]
    fn mock_read_falls_back_to_zero_buffer_when_format_missing() {
        let _guard = exclusive_state();
        mock_reset();
        // Characteristic UUID that isn't in the spec → no format → fallback.
        let bytes = mock_read_characteristic(
            "device1".into(),
            "0000ffff-0000-1000-8000-00805f9b34fb".into(),
            TEST_YAML.into(),
        );
        assert_eq!(bytes, vec![0; FALLBACK_RAW_READ_LEN]);
    }

    /// The Airthings family is one spec with a service per model, and the
    /// demo's Wave Plus showed all of them at once: a reading it does not
    /// have, and two of each it does.
    #[test]
    fn a_member_of_a_family_has_its_own_services_only() {
        const AIRTHINGS: &str = include_str!(
            "../../../vendor/protocol-specs/device-specs/devices/airthings-wave-family.yaml"
        );
        let uuids = |model: Option<&str>| -> Vec<String> {
            mock_services(AIRTHINGS.into(), model.map(str::to_string))
                .unwrap()
                .into_iter()
                .map(|s| s.uuid)
                .collect()
        };
        let plus = uuids(Some("Wave Plus"));
        let has = |start: &str| plus.iter().any(|u| u.starts_with(start));
        assert!(has("b42e1c08"), "its own: {plus:?}");
        assert!(has("0000180f"), "what every model has: {plus:?}");
        assert!(!has("b42e1f6e"), "the first Wave's: {plus:?}");
        assert!(!has("b42e90a2"), "the View Plus's: {plus:?}");
        let all = uuids(None);
        assert!(
            all.len() > plus.len(),
            "without a model, every one: {all:?}"
        );
    }

    /// A name the spec does not use is a mistake in the demo's own list, not
    /// a device that happens to have no services of its own.
    #[test]
    fn a_model_the_spec_does_not_have_is_an_error() {
        let error = mock_services(TEST_YAML.into(), Some("Wave Plus".into())).unwrap_err();
        assert!(error.to_string().contains("Wave Plus"), "{error}");
    }

    /// The standard Device Information strings have no layout in any spec, so
    /// they read as four zero bytes and the demo's card for them was blank.
    #[test]
    fn device_information_is_text() {
        let _guard = exclusive_state();
        mock_reset();
        let text = |short: &str| {
            let bytes = mock_read_characteristic(
                "device-info".into(),
                format!("0000{short}-0000-1000-8000-00805f9b34fb"),
                TEST_YAML.replace("manufacturer: \"Test\"", "manufacturer: \"Acme Corp\""),
            );
            String::from_utf8(bytes).unwrap()
        };
        assert_eq!(text("2a29"), "Acme Corp");
        assert_eq!(text("2a24"), "Test");
        for short in ["2a25", "2a26", "2a27", "2a28"] {
            assert!(!text(short).trim_matches('\0').is_empty(), "{short}");
        }
    }

    #[test]
    fn mock_write_then_read() {
        let _guard = exclusive_state();
        mock_reset();
        let device_id = "device2".to_string();
        let char_uuid = "0000fff2-0000-1000-8000-00805f9b34fb".to_string();

        mock_write_characteristic(device_id.clone(), char_uuid.clone(), vec![0, 50]);

        let bytes = mock_read_characteristic(device_id, char_uuid, TEST_YAML.into());
        assert_eq!(bytes, vec![0, 50]);
    }

    /// H1 end-to-end: a spec-pack YAML declaring a fixed type over a longer
    /// field (`type: uint16, length: 3`) parses — the parser deliberately
    /// tolerates it — and a mock read through the real FFI entry point must
    /// return low-byte data with zero padding, not panic in
    /// `generate_defaults`'s slice copy.
    #[test]
    fn mock_read_tolerates_overlong_fixed_field_spec() {
        let _guard = exclusive_state();
        mock_reset();
        let yaml = r#"
device:
  name: "Overlong"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff3-0000-1000-8000-00805f9b34fb"
        name: "Status"
        properties: ["read"]
        format:
          - offset: 0
            length: 3
            name: "lux"
            type: "uint16"
"#;
        let bytes = mock_read_characteristic(
            "device-overlong".into(),
            "0000fff3-0000-1000-8000-00805f9b34fb".into(),
            yaml.into(),
        );
        // Low two bytes carry the heuristic (lux → 500 = 0x01F4, LE); the
        // declared-but-unused third byte stays zero.
        assert_eq!(bytes, vec![0xF4, 0x01, 0x00]);
    }

    /// R-131: the YAML is parsed before the process-wide state lock is taken.
    ///
    /// It used to be parsed while holding it, so one demo device's read
    /// blocked every other device's read for a full parse — with a screenful
    /// of sensor tiles reading at once, on the catalogue's largest spec, that
    /// is the whole screen waiting on one tile. Asserted by reading from
    /// several devices on several threads at once: with the parse inside the
    /// lock this still passes but serialises, so the value here is the
    /// correctness half — the states stay per-device under contention — and
    /// the comment carries the rest.
    #[test]
    fn concurrent_reads_stay_per_device() {
        // The same lock every test above takes: MOCK_STATES is one
        // process-wide map, cargo runs tests on parallel threads, and one of
        // them calling mock_reset() between the writes below and the reads
        // that follow is a `[0, 0, 0, 0]` default read back as "device-1 read
        // another device's state". Five of five suite runs, without this.
        let _guard = exclusive_state();
        // Each device is given its OWN value first. Reading defaults, as this
        // test once did, cannot tell eight states from one: generate_defaults
        // is deterministic, so "all eight equal results[0]" held with a single
        // shared state and with no lock at all.
        // Ids no other test touches: MOCK_STATES is one process-wide map and
        // cargo runs tests on parallel threads.
        const CHAR: &str = "0000fff3-0000-1000-8000-00805f9b34fb";
        for i in 0..8u8 {
            mock_write_characteristic(
                format!("concurrent-reads-{i}"),
                CHAR.into(),
                vec![0xA0 + i, i],
            );
        }
        let handles: Vec<_> = (0..8u8)
            .map(|i| {
                std::thread::spawn(move || {
                    (
                        i,
                        mock_read_characteristic(
                            format!("concurrent-reads-{i}"),
                            CHAR.into(),
                            TEST_YAML.into(),
                        ),
                    )
                })
            })
            .collect();
        let results: Vec<_> = handles.into_iter().map(|h| h.join().unwrap()).collect();
        assert_eq!(results.len(), 8);
        for (i, bytes) in &results {
            assert_eq!(
                bytes,
                &vec![0xA0 + i, *i],
                "device-{i} read another device's state (or a default) under contention"
            );
        }
    }
}
