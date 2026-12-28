// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! What a spec's `keep_alive` asks a client to go on sending while it is
//! connected, worked out into bytes and addresses.
//!
//! An entry this cannot send exactly as the spec means it is left out: one
//! whose characteristic or command the spec does not declare, whose command
//! needs a value from the user or is `advanced`, or which takes more than one
//! write. The device then behaves as it did before anything read the block.

use std::collections::HashMap;

use super::generic::GenericProtocol;
use super::traits::DeviceProtocol;
use crate::spec::initialization::HandshakeStep;
use crate::spec::types::{AutoRole, Command, DeviceSpec, KeepAlive};

/// A notification that must be answered, and the write that answers it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AutoReply {
    pub service_uuid: String,
    /// The characteristic the question arrives on.
    pub notify_uuid: String,
    /// The bytes a notification opens with when it is this question.
    pub prefix: Vec<u8>,
    pub write_uuid: String,
    pub write: Vec<u8>,
}

/// The shortest gap kept between keep-alive writes, whatever a spec says: a
/// spec's 1 ms would flood the link and starve every other write. The
/// catalogue's quickest is 500 ms.
pub const FASTEST_MS: u32 = 250;

/// A write to repeat for as long as the link is up.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Timer {
    pub service_uuid: String,
    pub write_uuid: String,
    pub every_ms: u32,
    /// Sent one at a time, round and round: a frame with a counter in it is a
    /// different frame each time.
    pub writes: Vec<Vec<u8>>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct KeepAlives {
    pub replies: Vec<AutoReply>,
    pub timers: Vec<Timer>,
}

impl KeepAlives {
    /// The subscriptions `steps` leaves out that a question needs.
    pub fn unheard(&self, steps: &[HandshakeStep]) -> Vec<HandshakeStep> {
        let mut missing: Vec<HandshakeStep> = Vec::new();
        for reply in &self.replies {
            let hears = |s: &HandshakeStep| {
                s.subscribe
                    && s.characteristic_uuid
                        .eq_ignore_ascii_case(&reply.notify_uuid)
            };
            if !steps.iter().chain(&missing).any(hears) {
                missing.push(HandshakeStep {
                    service_uuid: Some(reply.service_uuid.clone()),
                    characteristic_uuid: reply.notify_uuid.clone(),
                    write: None,
                    read: false,
                    subscribe: true,
                    delay_ms: 0,
                });
            }
        }
        missing
    }
}

/// Everything `spec` wants sent for as long as the link lasts.
pub fn keep_alives(spec: &std::sync::Arc<DeviceSpec>) -> KeepAlives {
    let mut out = KeepAlives::default();
    for entry in &spec.keep_alive {
        let Some((service_uuid, writes)) = writes_of(spec, entry) else {
            continue;
        };
        let write_uuid = entry.characteristic.clone();
        match (&entry.on_notify, entry.every_ms) {
            (Some(question), None) if !question.starts_with.is_empty() => {
                let Some((service, notify)) = spec.find_characteristic(&question.characteristic)
                else {
                    continue;
                };
                // An answer carries no counter in any spec. One that did would
                // need the count of questions, which nothing here keeps.
                let [write] = writes.as_slice() else {
                    continue;
                };
                // The app answers in the service the question came from.
                if !service.uuid.eq_ignore_ascii_case(&service_uuid) {
                    continue;
                }
                out.replies.push(AutoReply {
                    service_uuid,
                    notify_uuid: notify.uuid.clone(),
                    prefix: question.starts_with.clone(),
                    write_uuid,
                    write: write.clone(),
                });
            }
            (None, Some(every_ms)) if every_ms > 0 => out.timers.push(Timer {
                service_uuid,
                write_uuid,
                every_ms: every_ms.max(FASTEST_MS),
                writes,
            }),
            _ => {}
        }
    }
    out
}

/// The service an entry's characteristic is in and the frames it sends.
fn writes_of(
    spec: &std::sync::Arc<DeviceSpec>,
    entry: &KeepAlive,
) -> Option<(String, Vec<Vec<u8>>)> {
    let (service, characteristic) = spec.find_writable_characteristic(&entry.characteristic)?;
    let service_uuid = service.uuid.clone();
    if let Some(value) = &entry.value {
        return (!value.is_empty()).then(|| (service_uuid, vec![value.clone()]));
    }
    let name = entry.command.as_deref()?;
    let command = characteristic.commands.as_ref()?.get(name)?;
    if command.advanced {
        return None;
    }
    let protocol = GenericProtocol::scoped(spec.clone(), Some(service_uuid.clone()));
    let encode = |params: &HashMap<String, f64>| {
        let writes = protocol
            .encode_command_writes(&characteristic.uuid, name, params)
            .ok()?;
        <[Vec<u8>; 1]>::try_from(writes).ok().map(|[write]| write)
    };
    let writes = match counter(command) {
        None => vec![encode(&HashMap::new())?],
        // From 1, as an app counts what it has sent, round to 0. One byte's
        // worth: a wider counter comes round early, still never repeating the
        // last frame.
        Some(counter) => (1..=256)
            .map(|n| encode(&HashMap::from([(counter.clone(), f64::from(n % 256))])))
            .collect::<Option<_>>()?,
    };
    Some((service_uuid, writes))
}

/// The parameter that counts the messages, if the command has one.
fn counter(command: &Command) -> Option<String> {
    command
        .parameters
        .as_ref()?
        .params
        .iter()
        .find(|(_, p)| p.auto == Some(AutoRole::Sequence))
        .map(|(name, _)| name.clone())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;
    use std::sync::Arc;

    const SERVICE: &str = "0000f150-0000-1000-8000-00805f9b34fb";
    const COMMAND: &str = "0000f151-0000-1000-8000-00805f9b34fb";
    const DATA: &str = "0000f154-0000-1000-8000-00805f9b34fb";

    fn spec(keep_alive: &str) -> Arc<DeviceSpec> {
        Arc::new(
            parse_device_spec(&format!(
                r#"
device:
  name: "Meter"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
keep_alive:
{keep_alive}
services:
  - uuid: "{SERVICE}"
    name: "Meter"
    characteristics:
      - uuid: "{COMMAND}"
        name: "Commands"
        properties: ["write"]
        commands:
          alive:
            description: "Alive"
            value: [1, 2]
          count:
            description: "Counts"
            template: [7, "{{seq}}"]
            parameters:
              seq: {{type: "uint8", auto: "sequence"}}
          ask:
            description: "Needs an answer"
            template: ["{{level}}"]
            parameters:
              level: {{type: "uint8", min: 0, max: 9}}
          danger:
            description: "Not to be sent by itself"
            value: [9]
            advanced: true
      - uuid: "{DATA}"
        name: "Data"
        properties: ["notify"]
"#
            ))
            .unwrap(),
        )
    }

    fn entry(rest: &str) -> String {
        format!("  - {{characteristic: \"{COMMAND}\", {rest}}}\n")
    }

    #[test]
    fn a_timer_sends_a_command_or_bare_bytes() {
        let found = keep_alives(&spec(&format!(
            "{}{}",
            entry("command: alive, every_ms: 3000"),
            entry("value: [0, 0], every_ms: 5000")
        )));
        let timers: Vec<_> = found
            .timers
            .iter()
            .map(|t| (t.every_ms, t.writes.clone()))
            .collect();
        assert_eq!(timers, [(3000, vec![vec![1, 2]]), (5000, vec![vec![0, 0]])]);
        assert_eq!(found.timers[0].service_uuid, SERVICE);
    }

    #[test]
    fn a_timer_is_never_quicker_than_the_floor() {
        let found = keep_alives(&spec(&entry("command: alive, every_ms: 1")));
        assert_eq!(found.timers[0].every_ms, FASTEST_MS);
    }

    #[test]
    fn a_counter_goes_up_and_wraps() {
        let found = keep_alives(&spec(&entry("command: count, every_ms: 100")));
        let writes = &found.timers[0].writes;
        assert_eq!(writes.len(), 256);
        assert_eq!(writes[0], [7, 1]);
        assert_eq!(writes[254], [7, 255]);
        assert_eq!(writes[255], [7, 0]);
    }

    #[test]
    fn a_question_is_listened_for_and_answered() {
        let found = keep_alives(&spec(&entry(&format!(
            "command: alive, on_notify: {{characteristic: \"{DATA}\", starts_with: [90, 50]}}"
        ))));
        assert_eq!(
            found.replies,
            [AutoReply {
                service_uuid: SERVICE.into(),
                notify_uuid: DATA.into(),
                prefix: vec![90, 50],
                write_uuid: COMMAND.into(),
                write: vec![1, 2],
            }]
        );
        let added = found.unheard(&[]);
        assert_eq!(added.len(), 1);
        assert!(added[0].subscribe && added[0].characteristic_uuid == DATA);
        assert!(found.unheard(&added).is_empty());
    }

    #[test]
    fn what_cannot_be_sent_as_meant_is_left_out() {
        for rest in [
            "command: ask, every_ms: 10",
            "command: danger, every_ms: 10",
            "command: missing, every_ms: 10",
            "command: alive",
            "command: alive, every_ms: 0",
            "value: [1, 300], every_ms: 10",
        ] {
            let found = keep_alives(&spec(&entry(rest)));
            assert_eq!(found, KeepAlives::default(), "{rest}");
        }
        // One bad entry costs only itself.
        let both = format!(
            "{}{}",
            entry("every_ms: soon"),
            entry("command: alive, every_ms: 10")
        );
        assert_eq!(keep_alives(&spec(&both)).timers.len(), 1);
    }

    /// Against the vendored specs rather than a sample. One this cannot send
    /// is for the coverage report to say, not for a spec refresh to fail on.
    #[test]
    fn the_catalogue_is_kept_alive() {
        let dir = concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../vendor/protocol-specs/device-specs/devices"
        );
        let mut sent = 0;
        for file in std::fs::read_dir(dir).unwrap() {
            let path = file.unwrap().path();
            if path.extension().is_none_or(|e| e != "yaml") {
                continue;
            }
            let yaml = std::fs::read_to_string(&path).unwrap();
            if !yaml.contains("\nkeep_alive:") {
                continue;
            }
            let found = keep_alives(&Arc::new(parse_device_spec(&yaml).unwrap()));
            assert!(found.timers.iter().all(|t| !t.writes.is_empty()));
            sent += found.timers.len() + found.replies.len();
        }
        assert!(sent > 0);
    }
}
