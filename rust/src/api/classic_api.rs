// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//! Bluetooth Classic devices for Dart, which has the socket
//! (`lib/services/classic_link_service.dart`). See
//! [`crate::protocol::rfcomm`].

use std::collections::HashMap;

use flutter_rust_bridge::frb;

use super::device_api::{
    decode_with_protocol, value_matches, CommandDto, DecodedValueDto, NameMatchDto,
};
use crate::protocol::rfcomm::{self, Alarm, ClassicSpec, Frame, Reply, Splitter, StreamCommand};
use crate::spec::parser::parse_device_spec;
use crate::spec::types::{Characteristic, DeviceSpec};

/// A service to open the control stream on; the first that answers is it.
#[derive(Debug, Clone)]
pub struct ClassicEndpointDto {
    pub service_uuid: Option<String>,
    pub channel: Option<u8>,
    pub secure: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ClassicReplyKind {
    /// A frame named after the command.
    Frame,
    /// Text, up to the stream's prompt.
    Text,
    /// None.
    Silent,
    /// The spec does not know whether one comes.
    Unknown,
}

/// A parameter to read back from the device before sending: the value of
/// `field` in the answer to `command`.
#[derive(Debug, Clone)]
pub struct ClassicReadBackDto {
    pub parameter: String,
    pub command: String,
    pub field: String,
}

#[derive(Debug, Clone)]
pub struct ClassicCommandDto {
    pub command: CommandDto,
    pub reply: ClassicReplyKind,
    pub timeout_ms: u32,
    pub read_back: Vec<ClassicReadBackDto>,
}

#[derive(Debug, Clone)]
pub struct ClassicStepDto {
    pub command: String,
    pub expect_response: bool,
    pub delay_ms: u32,
}

#[derive(Debug, Clone)]
pub struct ClassicValueDto {
    pub name: String,
    pub value: f64,
}

#[derive(Debug, Clone)]
pub struct ClassicOptionDto {
    pub value: i64,
    pub label: String,
}

#[derive(Debug, Clone)]
pub struct ClassicActionDto {
    pub role: String,
    pub command: String,
    pub values: Vec<ClassicValueDto>,
    /// The parameter the control's own value goes in, if it has one.
    pub value_parameter: Option<String>,
}

#[derive(Debug, Clone)]
pub struct ClassicEntityDto {
    pub name: String,
    pub platform: String,
    pub device_class: Option<String>,
    pub unit: Option<String>,
    /// What asks for the reading; none for one only ever pushed.
    pub state_command: Option<String>,
    pub frame: Option<String>,
    pub field: Option<String>,
    pub options: Vec<ClassicOptionDto>,
    pub on_value: Option<i64>,
    pub min: Option<f64>,
    pub max: Option<f64>,
    pub actions: Vec<ClassicActionDto>,
}

/// An alarm for the device to keep. The date is the day a one-off rings, and
/// for a repeating one the day it is sent.
#[derive(Debug, Clone)]
pub struct ClassicAlarmDto {
    /// The days it rings, 1 for Monday to 7 for Sunday; none for a one-off.
    pub weekdays: Vec<u8>,
    pub year: u16,
    pub month: u8,
    pub day: u8,
    pub hour: u8,
    pub minute: u8,
}

/// A command and the values to send it with.
#[derive(Debug, Clone)]
pub struct ClassicWriteDto {
    pub command: String,
    pub values: HashMap<String, f64>,
}

/// How to drive one device: what a client needs before it connects.
#[derive(Debug, Clone)]
pub struct ClassicPlanDto {
    pub endpoints: Vec<ClassicEndpointDto>,
    pub connect_timeout_ms: u32,
    /// Pause to leave between writes.
    pub write_delay_ms: u32,
    /// It has to be woken by hand before it will answer.
    pub wake_required: bool,
    pub handshake: Vec<ClassicStepDto>,
    pub commands: Vec<ClassicCommandDto>,
    pub entities: Vec<ClassicEntityDto>,
    /// How many alarms it keeps and rings by itself; 0 for none.
    pub alarm_slots: u8,
    /// Whether an alarm can ring once, and on chosen days of the week. Every
    /// day always can.
    pub alarm_once: bool,
    pub alarm_weekdays: bool,
    /// The commands that write one alarm slot. Whoever keeps the list of alarms
    /// sends these, and would not know it if anyone else did.
    pub alarm_commands: Vec<String>,
    /// What to send, in order, right before the clock: the spec's own
    /// preamble to setting it.
    pub clock_first: Vec<String>,
}

/// One piece of what the device sent.
#[derive(Debug, Clone)]
pub struct ClassicFrameDto {
    pub bytes: Vec<u8>,
    /// The commands or pushes it may be; empty for bytes the spec does not
    /// account for.
    pub names: Vec<String>,
    /// A whole reply on a text stream.
    pub text: bool,
}

impl From<Frame> for ClassicFrameDto {
    fn from(frame: Frame) -> Self {
        Self {
            bytes: frame.bytes,
            names: frame.names,
            text: frame.text,
        }
    }
}

/// One connection to a Classic device: its spec, and what of its stream has
/// not made a frame yet. Never shared between two.
#[frb(opaque)]
pub struct ClassicSession {
    spec: ClassicSpec,
    splitter: Splitter,
}

impl ClassicSession {
    /// Fails, saying why, for a device this build cannot drive this way.
    #[frb(sync)]
    pub fn new(spec_yaml: String, device_name: String) -> anyhow::Result<Self> {
        let parsed = parse_device_spec(&spec_yaml)?;
        let spec = ClassicSpec::read(&parsed, &spec_yaml, &device_name)
            .map_err(|why| anyhow::anyhow!(why))?;
        let splitter = spec.splitter();
        Ok(Self { spec, splitter })
    }

    #[frb(sync)]
    pub fn plan(&self) -> ClassicPlanDto {
        let spec = &self.spec;
        ClassicPlanDto {
            endpoints: spec
                .endpoints
                .iter()
                .map(|e| ClassicEndpointDto {
                    service_uuid: e.service_uuid.clone(),
                    channel: e.channel,
                    secure: e.secure,
                })
                .collect(),
            connect_timeout_ms: spec.connect_timeout_ms,
            write_delay_ms: spec.write_delay_ms,
            wake_required: spec.wake_required,
            handshake: spec
                .handshake
                .iter()
                .map(|s| ClassicStepDto {
                    command: s.command.clone(),
                    expect_response: s.expect_response,
                    delay_ms: s.delay_ms,
                })
                .collect(),
            commands: spec
                .commands
                .iter()
                .map(|c| command_dto(c, spec.response_timeout_ms))
                .collect(),
            entities: spec.entities.iter().map(entity_dto).collect(),
            alarm_slots: spec.alarms.as_ref().map_or(0, |a| a.slots),
            alarm_once: spec.alarms.as_ref().is_some_and(|a| a.one_off),
            alarm_weekdays: spec.alarms.as_ref().is_some_and(|a| a.weekdays.is_some()),
            alarm_commands: spec
                .alarms
                .as_ref()
                .map_or_else(Vec::new, |a| a.commands.clone()),
            clock_first: spec
                .alarms
                .as_ref()
                .map_or_else(Vec::new, |a| a.clock_first.clone()),
        }
    }

    #[frb(sync)]
    pub fn encode(&self, command: String, params: HashMap<String, f64>) -> anyhow::Result<Vec<u8>> {
        Ok(self.spec.encode(&command, &params)?)
    }

    /// What to send, in order, so the device holds exactly `alarms`.
    #[frb(sync)]
    pub fn alarm_writes(
        &self,
        alarms: Vec<ClassicAlarmDto>,
    ) -> anyhow::Result<Vec<ClassicWriteDto>> {
        let wanted: Vec<Alarm> = alarms
            .iter()
            .map(|a| Alarm {
                weekdays: std::array::from_fn(|i| a.weekdays.contains(&(i as u8 + 1))),
                year: a.year,
                month: a.month,
                day: a.day,
                hour: a.hour,
                minute: a.minute,
            })
            .collect();
        let writes = self.spec.alarm_writes(&wanted)?;
        Ok(writes
            .into_iter()
            .map(|(command, values)| ClassicWriteDto { command, values })
            .collect())
    }

    /// Take in what a read returned; answers the frames it completed.
    #[frb(sync)]
    pub fn receive(&mut self, bytes: Vec<u8>) -> Vec<ClassicFrameDto> {
        let frames = self.splitter.receive(&bytes);
        frames.into_iter().map(ClassicFrameDto::from).collect()
    }

    /// The device has gone quiet, which ends a reply of no stated length.
    #[frb(sync)]
    pub fn idle(&mut self) -> Vec<ClassicFrameDto> {
        let frames = self.splitter.idle();
        frames.into_iter().map(ClassicFrameDto::from).collect()
    }

    /// The readings in a frame, taken as the one called `name`. Empty when
    /// it has none, or is too short for them.
    #[frb(sync)]
    pub fn decode(&self, name: String, bytes: Vec<u8>) -> Vec<DecodedValueDto> {
        decode_with_protocol(&self.spec, &name, &bytes).unwrap_or_default()
    }
}

fn command_dto(c: &StreamCommand, response_timeout_ms: u32) -> ClassicCommandDto {
    // The DTO asks its characteristic for a transform to apply. A stream has
    // none: these bytes go out as they are.
    let stream = Characteristic {
        uuid: String::new(),
        name: String::new(),
        properties: Vec::new(),
        commands: None,
        format: None,
        notes: None,
        encryption: None,
        framing: None,
        format_match: None,
    };
    let mut command = CommandDto::from((&stream, c.name.as_str(), &c.command));
    if let Some(why) = &c.unsupported {
        command.is_encodable = false;
        command.unsupported_encoding = Some(why.clone());
    }
    ClassicCommandDto {
        command,
        reply: match c.reply {
            Reply::Frame => ClassicReplyKind::Frame,
            Reply::Text => ClassicReplyKind::Text,
            Reply::Silent => ClassicReplyKind::Silent,
            Reply::Unknown => ClassicReplyKind::Unknown,
        },
        timeout_ms: c.timeout_ms.unwrap_or(response_timeout_ms),
        read_back: c
            .read_back
            .iter()
            .map(|r| ClassicReadBackDto {
                parameter: r.parameter.clone(),
                command: r.command.clone(),
                field: r.field.clone(),
            })
            .collect(),
    }
}

fn entity_dto(e: &rfcomm::StreamEntity) -> ClassicEntityDto {
    ClassicEntityDto {
        name: e.name.clone(),
        platform: e.platform.clone(),
        device_class: e.device_class.clone(),
        unit: e.unit.clone(),
        state_command: e.state_command.clone(),
        frame: e.frame.clone(),
        field: e.field.clone(),
        options: e
            .options
            .iter()
            .map(|(value, label)| ClassicOptionDto {
                value: *value,
                label: label.clone(),
            })
            .collect(),
        on_value: e.on_value,
        min: e.min,
        max: e.max,
        actions: e
            .actions
            .iter()
            .map(|a| ClassicActionDto {
                role: a.role.clone(),
                command: a.command.clone(),
                values: a
                    .values
                    .iter()
                    .map(|(name, value)| ClassicValueDto {
                        name: name.clone(),
                        value: *value,
                    })
                    .collect(),
                value_parameter: a.value_parameter.clone(),
            })
            .collect(),
    }
}

/// One way to know a device by its Bluetooth Classic name and services.
#[derive(Debug, Clone)]
pub struct ClassicMatcherDto {
    /// Any of these; empty when only the services tell.
    pub names: Vec<NameMatchDto>,
    pub service_uuids: Vec<String>,
}

/// What the catalogue says of a spec's Bluetooth Classic side.
#[derive(Debug, Clone)]
pub struct ClassicEntryDto {
    pub matchers: Vec<ClassicMatcherDto>,
    /// [`ClassicSession`] can drive it.
    pub drivable: bool,
    /// A BLE scan finds it, and leads to the same address over Classic: its
    /// GATT side is not to be opened.
    pub found_over_ble: bool,
}

impl ClassicEntryDto {
    #[frb(ignore)]
    pub(crate) fn of(spec: &DeviceSpec, yaml: &str) -> Option<Self> {
        spec.extensions.get("bluetooth_classic")?;
        let drivable = ClassicSpec::read(spec, yaml, "").is_ok();
        Some(Self {
            matchers: rfcomm::inquiries(spec)
                .into_iter()
                .map(|i| {
                    let names = i.name.map_or_else(Vec::new, |name| {
                        let kind = name.kind.unwrap_or_else(|| "prefix".into());
                        name.value
                            .into_iter()
                            .chain(name.values.into_iter().flatten())
                            .map(|value| NameMatchDto {
                                kind: kind.clone(),
                                value,
                            })
                            .collect()
                    });
                    ClassicMatcherDto {
                        names,
                        service_uuids: i.service_uuids,
                    }
                })
                .collect(),
            drivable,
            found_over_ble: drivable && rfcomm::found_over_ble(spec),
        })
    }
}

/// How well a device the system knows by `name`, offering `service_uuids`,
/// fits `matchers`: 0 for not at all, else more for more of its name, so
/// "OBDLink MX+" outdoes "OBDLink MX". The services narrow a name and never stand
/// in for it, as every serial module offers the same one; a matcher with no
/// name goes by services of the maker's own.
#[frb(sync)]
pub fn classic_device_fit(
    matchers: Vec<ClassicMatcherDto>,
    name: String,
    service_uuids: Vec<String>,
) -> u32 {
    let offers = |uuid: &String| service_uuids.iter().any(|u| u.eq_ignore_ascii_case(uuid));
    let fit = |m: &ClassicMatcherDto| {
        if m.names.is_empty() {
            let own = |u: &String| !u.eq_ignore_ascii_case(rfcomm::SPP_UUID) && offers(u);
            return u32::from(m.service_uuids.iter().any(own));
        }
        // A stack that has not asked the device for its services lists none,
        // which says nothing against it.
        let services_agree = m.service_uuids.is_empty()
            || service_uuids.is_empty()
            || m.service_uuids.iter().any(offers);
        if !services_agree {
            return 0;
        }
        m.names
            .iter()
            .filter(|n| value_matches(&n.kind, &n.value, name.trim()))
            .map(|n| n.value.len().max(1) as u32)
            .max()
            .unwrap_or(0)
    };
    matchers.iter().map(fit).max().unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn matcher(name: Option<(&str, &str)>, uuids: &[&str]) -> Vec<ClassicMatcherDto> {
        vec![ClassicMatcherDto {
            names: name
                .into_iter()
                .map(|(kind, value)| NameMatchDto {
                    kind: kind.into(),
                    value: value.into(),
                })
                .collect(),
            service_uuids: uuids.iter().map(|u| u.to_string()).collect(),
        }]
    }

    #[test]
    fn services_narrow_a_name_and_the_serial_one_never_makes_a_match() {
        const OWN: &str = "0ef0f502-f0ee-46c9-986c-54ed027807fb";
        let named = matcher(Some(("prefix", "OBDII")), &[rfcomm::SPP_UUID]);
        let hit = |m: &Vec<ClassicMatcherDto>, name: &str, uuids: &[&str]| {
            let uuids = uuids.iter().map(|u| u.to_string()).collect();
            classic_device_fit(m.clone(), name.into(), uuids) > 0
        };
        assert!(hit(&named, "OBDII ", &[rfcomm::SPP_UUID]));
        assert!(hit(&named, "OBDII", &[]));
        assert!(!hit(&named, "OBDII", &[OWN]));
        assert!(!hit(&named, "HC-05", &[rfcomm::SPP_UUID]));
        let fit = |value| {
            let m = matcher(Some(("prefix", value)), &[]);
            classic_device_fit(m, "OBDLink MX+ 1".into(), Vec::new())
        };
        assert!(fit("OBDLink MX+") > fit("OBDLink MX"));
        let unnamed = matcher(None, &[rfcomm::SPP_UUID, OWN]);
        assert!(!hit(&unnamed, "HC-05", &[rfcomm::SPP_UUID]));
        assert!(hit(&unnamed, "Anything", &[OWN]));
    }

    #[test]
    fn a_session_frames_encodes_and_decodes_an_a170() {
        let yaml = include_str!(
            "../../../vendor/protocol-specs/device-specs/devices/quin-pillcalendar.yaml"
        );
        let mut session = ClassicSession::new(yaml.into(), "A170".into()).unwrap();
        let plan = session.plan();
        assert_eq!(plan.handshake.len(), 2);
        let battery = plan.entities.iter().find(|e| e.name == "Battery").unwrap();
        assert_eq!(battery.frame.as_deref(), Some("query_battery"));
        assert_eq!(
            session
                .encode("query_battery".into(), HashMap::new())
                .unwrap(),
            [0x23, 0x47, 0x08, 0x00]
        );
        let frames = session.receive(vec![0x26, 0x47, 0x08, 0, 0, 90]);
        let values = session.decode("query_battery".into(), frames[0].bytes.clone());
        let level = values.iter().find(|v| v.name == "battery").unwrap();
        assert_eq!(level.decoded_text.as_deref(), Some("90"));
        assert_eq!(level.unit.as_deref(), Some("%"));
    }
}
