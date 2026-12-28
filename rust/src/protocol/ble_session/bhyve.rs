// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Orbit B-hyve hose timers, as `orbit-bhyve-ble.yaml` states them.
//!
//! ```text
//! 6c71  write C[20], read D[20];  S = D[0:4] || C[4:20]
//!       nonce = S[0:12], counters = S[12:16] (ours), S[16:20] (theirs)
//! 6c72  magic len AES-CTR(plain) sum(magic len plain) u16le   → timer
//! 6c73  the same                                              ← timer
//! plain, protobuf timers:  aa 77 5a 0f len body crc
//! plain, HT25-0000:        mesh id, type, message id, body
//! ```
//!
//! The counter runs on for the whole connection and neither side says where it
//! is, so a frame is sealed only as it is written, and one that comes in is
//! opened exactly once and in order.
//!
//! A timer closes its own valve when a run is over, whether or not the app is
//! still there.

use std::collections::HashMap;
use std::time::{SystemTime, UNIX_EPOCH};

use aes::cipher::{BlockCipherEncrypt, KeyInit};
use aes::Aes128;

use super::protobuf::{push_varint, Message};
use super::{
    bind_state, byte, characteristic_mut, command_mut, credential, float, number, random, reading,
    state_format, take_commands, text, unhex, Credential, Handler, Io, Protocol, StateField,
    StateUpdate,
};
use crate::codec::crc::crc16_ccitt;
use crate::spec::bindings::entity_variants;
use crate::spec::types::{AskFirst, Command, DeviceSpec};

pub const HANDLER: &str = "bhyve_envelope";

pub(super) const SERVICE: &str = "0000fe32-0000-1000-8000-00805f9b34fb";
const HELLO: &str = "00006c71-fe32-4f58-8b78-98e42b2c047f";
const COMMAND: &str = "00006c72-fe32-4f58-8b78-98e42b2c047f";
pub(super) const REPLY: &str = "00006c73-fe32-4f58-8b78-98e42b2c047f";

pub const CREDENTIALS: &[Credential] = &[
    Credential {
        name: "network_key",
        description: "The key all your B-hyve timers share, exported once from your Orbit \
                      account: 32 letters and digits (0-9, a-f), or the base64 text the \
                      account gives.",
    },
    Credential {
        name: "model",
        description: "The timer's hardware version from the same export, such as HT34A-0001 \
                      or HT25-0000.",
    },
    Credential {
        name: "mesh_device_id",
        description: "The timer's own mesh number, ble_device_id in the export.",
    },
    Credential {
        name: "hub_mesh_device_id",
        description: "Your hub's mesh number, bridge_device_id in the export. Enter 0 if \
                      you have no hub.",
    },
];

// The bodies: the spec's own command bytes, less the mesh id.
const STOP: [u8; 6] = [0x72, 0x04, 0x08, 0x02, 0x12, 0x00];
const OFF: [u8; 6] = [0x72, 0x04, 0x08, 0x00, 0x12, 0x00];
const AUTO: [u8; 6] = [0x72, 0x04, 0x08, 0x01, 0x12, 0x00];
const STATUS: [u8; 2] = [0x7A, 0x00];
const BATTERY: [u8; 3] = [0xEA, 0x02, 0x00];
const MESH_STOP: [u8; 7] = [0xB7, 0x0D, 0x40, 0x02, 0, 0, 0];
const MESH_STATUS: [u8; 4] = [0x02, 0x02, 0x40, 0x00];
const MESH_HEALTH: [u8; 10] = [0x03, 0x03, 0x40, 0, 0, 0, 0, 0, 0, 0];

/// The longest run this app will ask for. A timer takes 18 hours; a garden
/// does not.
const MOST_SECONDS: u16 = 4 * 60 * 60;
/// What an HT25A-0001 runs for, whatever it is asked.
const HT25A_SECONDS: u16 = 1_800;

const STARTS: &str = "The valve opens and water starts to flow. The timer shuts it by itself \
                      when the run is over: after 10 minutes, unless you set another time.";
const STARTS_HT25A: &str = "The valve opens and water starts to flow. This model always runs \
                            for 30 minutes, unless you turn it off first.";
const PROGRAMS: &str = "The timer's stored programs will open the valve at their own times, \
                        with nobody there.";

const FIELDS: [StateField; 8] = [
    byte("zone_1"),
    byte("zone_2"),
    byte("zone_3"),
    byte("zone_4"),
    byte("run_state"),
    byte("programs"),
    float("seconds_left", "s"),
    float("battery_mv", "mV"),
];

pub(super) fn bind(spec: &mut DeviceSpec) -> Option<()> {
    let characteristic = characteristic_mut(spec, COMMAND)?;
    take_commands(characteristic, Handler::Bhyve);
    for (name, asks) in [
        ("start_zone_1", STARTS),
        ("start_zone_2", STARTS),
        ("start_zone_3", STARTS),
        ("start_zone_4", STARTS),
        ("ht25_start", STARTS),
        ("controller_auto", PROGRAMS),
    ] {
        let Some(command) = command_mut(characteristic, name) else {
            continue;
        };
        command.ask_first = Some(AskFirst::starts(asks));
        if let Some(duration) = command
            .parameters
            .as_mut()
            .and_then(|p| p.params.get_mut("duration"))
        {
            duration.max = Some(i64::from(MOST_SECONDS));
        }
    }
    let commands = characteristic.commands.as_mut()?;
    for command in commands.values_mut() {
        drop_parameter(command, "mesh_id");
    }
    // A valve that always runs its own 30 minutes, and that the family's stop
    // would start: the session stops it another way.
    let mut start: Command = serde_yaml::from_str("{description: x, value: []}").ok()?;
    start.description = "Open the valve for the 30 minutes this model always runs.".to_string();
    start.value = Some(start_body(0, HT25A_SECONDS));
    start.ask_first = Some(AskFirst::starts(STARTS_HT25A));
    let mut stop: Command = serde_yaml::from_str("{description: x, value: []}").ok()?;
    stop.description = "Close the valve.".to_string();
    stop.value = Some(STOP.to_vec());
    commands.insert("start_valve".to_string(), start);
    commands.insert("stop_valve".to_string(), stop);

    let table = |names: &[&str]| {
        names
            .iter()
            .enumerate()
            .map(|(code, name)| (code.to_string(), name.to_string()))
            .collect()
    };
    let format = state_format(
        &FIELDS,
        &[
            (
                "run_state",
                table(&[
                    "off",
                    "idle",
                    "battery too low to water",
                    "rain delay",
                    "watering",
                    "offline",
                ]),
            ),
            ("programs", table(&["off", "auto", "manual"])),
        ],
    );
    let reply = characteristic_mut(spec, REPLY)?;
    reply.encryption = None;
    reply.format_match = None;
    reply.format = Some(format);

    for entity in &mut spec.entities {
        if entity.platform.as_deref() == Some("switch") {
            let zone = match entity.name.strip_prefix("Zone ") {
                Some(zone) => format!("zone_{zone}"),
                None => "zone_1".to_string(),
            };
            bind_state(entity, REPLY, "is_on", &zone);
            if entity_variants(entity).is_some_and(|v| v == ["HT25A-0001"]) {
                entity
                    .commands
                    .insert("turn_on".into(), text("start_valve"));
                entity
                    .commands
                    .insert("turn_off".into(), text("stop_valve"));
            }
        } else if entity.device_class.as_deref() == Some("voltage") {
            // Every model says it once the session is open, with no poll.
            entity.extensions.remove("variants");
            entity.commands.clear();
            bind_state(entity, REPLY, "value", "battery_mv");
        }
    }
    for (name, class, field) in [
        ("Timer", None, "run_state"),
        ("Time left", Some("duration"), "seconds_left"),
        ("Stored programs", None, "programs"),
    ] {
        spec.entities.push(reading(name, class, REPLY, field)?);
    }
    Some(())
}

/// Take a parameter the session fills in out of a command.
fn drop_parameter(command: &mut Command, name: &str) {
    use crate::spec::types::TemplateElement;
    if let Some(template) = &mut command.template {
        template.retain(|e| !matches!(e, TemplateElement::Param(p) if p == name));
    }
    if let Some(parameters) = &mut command.parameters {
        parameters.params.shift_remove(name);
    }
}

/// A manual run of `station` (from 0), as the spec's general start body.
fn start_body(station: u8, seconds: u16) -> Vec<u8> {
    let mut entry = vec![0x08, station, 0x10];
    push_varint(&mut entry, u64::from(seconds));
    let l3 = entry.len() as u8;
    let mut out = vec![0x72, l3 + 6, 0x08, 0x02, 0x12, l3 + 2, 0x1A, l3];
    out.extend(entry);
    out
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Order {
    Start {
        station: u8,
        seconds: u16,
    },
    Stop,
    /// Off, and the stored programs with it.
    Off,
    Auto,
    Status,
    Battery,
}

/// What a timer speaks, by its hardware version.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Family {
    Protobuf {
        stations: u8,
        /// The one that ignores the time it is given, and that the ordinary
        /// stop starts.
        ht25a: bool,
    },
    Mesh {
        id: u16,
        hub: u16,
    },
}

impl Family {
    fn magic(self) -> u8 {
        match self {
            Family::Protobuf { .. } => 0x11,
            Family::Mesh { .. } => 0x10,
        }
    }

    fn read(self, body: &[u8]) -> Option<Order> {
        let order = match self {
            Family::Protobuf { stations, .. } => {
                if body == STOP {
                    Order::Stop
                } else if body == OFF {
                    Order::Off
                } else if body == AUTO {
                    Order::Auto
                } else if body == STATUS {
                    Order::Status
                } else if body == BATTERY {
                    Order::Battery
                } else {
                    let station = *body.get(9)?;
                    let seconds = Message::parse(body)?
                        .message(14)?
                        .message(2)?
                        .message(3)?
                        .varint(2)?;
                    let seconds = u16::try_from(seconds).ok()?;
                    if station >= stations || body != start_body(station, seconds) {
                        return None;
                    }
                    Order::Start { station, seconds }
                }
            }
            Family::Mesh { .. } => {
                if body == MESH_STOP {
                    Order::Stop
                } else if body == MESH_STATUS || body == MESH_HEALTH {
                    Order::Status
                } else {
                    let &[0xB6, 0x0D, 0x40, 0x04, low, high, 0, 0, 0, 0] = body else {
                        return None;
                    };
                    Order::Start {
                        station: 0,
                        seconds: u16::from_le_bytes([low, high]),
                    }
                }
            }
        };
        match order {
            Order::Start { seconds, .. } if !(1..=MOST_SECONDS).contains(&seconds) => None,
            order => Some(order),
        }
    }
}

/// The upstream routing rule, and the spec's name for the variant.
fn family(held: &HashMap<String, String>) -> Result<(Family, &'static str), String> {
    let model = credential(held, "model").to_ascii_uppercase();
    let of = |stations| Family::Protobuf {
        stations,
        ht25a: false,
    };
    Ok(if model.starts_with("HT25G2") {
        (of(1), "HT25G2-0001")
    } else if model.starts_with("HT25A") {
        (
            Family::Protobuf {
                stations: 1,
                ht25a: true,
            },
            "HT25A-0001",
        )
    } else if model.starts_with("HT25-") && model.ends_with("-0000") {
        let id = |name| number(credential(held, name));
        let own = id("mesh_device_id")
            .filter(|id| *id != 0)
            .ok_or("Enter this timer's mesh number: a number from 1 to 65535.")?;
        let hub = id("hub_mesh_device_id")
            .ok_or("Enter your hub's mesh number, or 0 if you have no hub.")?;
        (Family::Mesh { id: own, hub }, "HT25-0000")
    } else if model.starts_with("HT25-") {
        (of(1), "HT25-0001")
    } else if model.starts_with("HT31") {
        (of(1), "HT31-0001")
    } else if model.starts_with("HT32") {
        (of(2), "HT32A-0001")
    } else if model.starts_with("HT34A") {
        (of(4), "HT34A-0001")
    } else if model.starts_with("HT34") {
        (of(4), "HT34-0001")
    } else {
        return Err(
            "Enter the timer's hardware version in full, such as HT34A-0001 or HT25-0000."
                .to_string(),
        );
    })
}

/// Whether a timer of the model in `held` needs the credential `name`.
pub(super) fn wants(name: &str, held: &HashMap<String, String>) -> bool {
    let model = credential(held, "model").to_ascii_uppercase();
    match name {
        "mesh_device_id" | "hub_mesh_device_id" => {
            model.starts_with("HT25-") && model.ends_with("-0000")
        }
        _ => true,
    }
}

pub(super) fn variant(held: &HashMap<String, String>) -> Result<&'static str, String> {
    family(held).map(|(_, variant)| variant)
}

fn network_key(held: &HashMap<String, String>) -> Option<[u8; 16]> {
    use base64::Engine as _;
    let typed = credential(held, "network_key");
    unhex(typed)
        .filter(|key| key.len() == 16)
        .or_else(|| base64::engine::general_purpose::STANDARD.decode(typed).ok())?
        .try_into()
        .ok()
}

/// One direction's keystream.
struct Stream {
    nonce: [u8; 12],
    counter: u32,
}

impl Stream {
    fn apply(&mut self, cipher: &Aes128, data: &mut [u8]) {
        for part in data.chunks_mut(16) {
            let mut block = [0u8; 16];
            block[..12].copy_from_slice(&self.nonce);
            block[12..].copy_from_slice(&self.counter.to_le_bytes());
            let mut block = block.into();
            cipher.encrypt_block(&mut block);
            for (byte, key) in part.iter_mut().zip(block.iter()) {
                *byte ^= key;
            }
            self.counter = self.counter.wrapping_add(1);
        }
    }
}

/// The two streams a handshake fixes.
struct Streams {
    ours: Stream,
    theirs: Stream,
}

fn agree(challenge: &[u8; 20], answer: &[u8]) -> Option<Streams> {
    let answer: &[u8; 20] = answer.try_into().ok()?;
    if answer[..4] == [0; 4] || answer[4..].iter().any(|b| *b != 0) {
        return None;
    }
    let mut s = *challenge;
    s[..4].copy_from_slice(&answer[..4]);
    let nonce: [u8; 12] = s[..12].try_into().ok()?;
    let counter = |at: usize| Some(u32::from_le_bytes(s[at..at + 4].try_into().ok()?));
    Some(Streams {
        ours: Stream {
            nonce,
            counter: counter(12)?,
        },
        theirs: Stream {
            nonce,
            counter: counter(16)?,
        },
    })
}

fn trailer(magic: u8, plain: &[u8]) -> [u8; 2] {
    plain
        .iter()
        .fold(
            u16::from(magic).wrapping_add(plain.len() as u16),
            |sum, b| sum.wrapping_add(u16::from(*b)),
        )
        .to_le_bytes()
}

fn frame(cipher: &Aes128, stream: &mut Stream, magic: u8, plain: &[u8]) -> Option<Vec<u8>> {
    let mut out = vec![magic, u8::try_from(plain.len()).ok()?];
    out.extend_from_slice(plain);
    stream.apply(cipher, &mut out[2..]);
    out.extend(trailer(magic, plain));
    Some(out)
}

const INNER: [u8; 4] = [0xAA, 0x77, 0x5A, 0x0F];

/// The protobuf timers' inner message.
fn wrap(body: &[u8]) -> Vec<u8> {
    let mut out = INNER.to_vec();
    out.extend((body.len() as u16 + 2).to_le_bytes());
    out.extend_from_slice(body);
    out.extend(crc16_ccitt(0, &out).to_le_bytes());
    out
}

/// What the timer last said of itself.
#[derive(Debug, Clone, Copy, Default)]
struct Known {
    run_state: Option<u8>,
    station: Option<u8>,
    seconds_left: Option<f64>,
    mode: Option<u8>,
    battery: Option<f64>,
    /// Whether stored programs were to run, before any run by hand.
    programs: Option<bool>,
}

const WATERING: u8 = 4;

impl Known {
    fn watering(&self) -> bool {
        self.run_state == Some(WATERING)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Stage {
    Hello,
    /// The first question, and how often it has been asked.
    Opening(u8),
    Idle,
    /// Waiting for a status, and nothing more.
    Asking,
    /// Waiting for the battery.
    Weighing,
    Starting {
        station: u8,
        acked: bool,
        asked: u8,
    },
    /// Waiting for a stop to be acknowledged, and how often it was sent.
    Stopping(Order, u8),
    /// Acknowledged: waiting for the status to agree.
    Checking(Order, u8),
    /// Putting stored programs back on.
    Restoring,
    Automating,
}

const ANSWER_MS: u32 = 6_000;
const STOP_MS: u32 = 3_000;
const MESH_GAP_MS: u32 = 150;
const WATERING_REFRESH_MS: u32 = 30_000;
const TRIES: u8 = 3;
/// A timer's longest reply is about 100 bytes.
const MAX_INNER: usize = 2_048;
const MAX_EARLY: usize = 16;

pub(super) struct Bhyve {
    family: Family,
    cipher: Aes128,
    utc_offset_minutes: i16,
    challenge: [u8; 20],
    streams: Option<Streams>,
    /// What arrived before the handshake's answer did.
    early: Vec<Vec<u8>>,
    last: Vec<u8>,
    outer: Vec<u8>,
    inner: Vec<u8>,
    /// The timer's replies stopped making sense: what we send still does.
    deaf: bool,
    known: Known,
    stage: Stage,
}

impl Bhyve {
    pub(super) fn new(
        held: &HashMap<String, String>,
        utc_offset_minutes: i16,
    ) -> Result<Self, String> {
        let key = network_key(held).ok_or(
            "The network key is 32 letters and digits (0-9, a-f), or 24 characters of base64.",
        )?;
        let (family, _) = family(held)?;
        Ok(Self {
            family,
            cipher: Aes128::new(&key.into()),
            utc_offset_minutes,
            challenge: [0; 20],
            streams: None,
            early: Vec::new(),
            last: Vec::new(),
            outer: Vec::new(),
            inner: Vec::new(),
            deaf: false,
            known: Known::default(),
            stage: Stage::Hello,
        })
    }

    fn is_mesh(&self) -> bool {
        matches!(self.family, Family::Mesh { .. })
    }

    /// One plaintext message, wrapped as the family wants it.
    fn say(&self, io: &mut Io, body: &[u8]) {
        let plain = match self.family {
            Family::Protobuf { .. } => wrap(body),
            Family::Mesh { id, .. } => [&id.to_le_bytes(), body].concat(),
        };
        io.seal(COMMAND, plain);
    }

    fn ask_status(&self, io: &mut Io) {
        if self.is_mesh() {
            self.say(io, &MESH_STATUS);
        } else {
            self.say(io, &STATUS);
        }
        io.wait(ANSWER_MS);
    }

    /// The seven messages an HT25-0000 wants before it will do anything.
    fn prepare(&self, io: &mut Io) {
        let Family::Mesh { id, hub } = self.family else {
            return;
        };
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.as_secs()) as u32;
        let clock = |kind: u8| {
            let mut out = vec![kind, 0x05, 0x40];
            out.extend(now.to_le_bytes());
            out.extend(self.utc_offset_minutes.to_le_bytes());
            out
        };
        let address = |which: u8, id: u16| {
            let [low, high] = id.to_le_bytes();
            vec![0x85, 0x00, 0x40, which, low, high, 0, 0, 0, 0]
        };
        for step in [
            clock(0x81),
            MESH_STATUS.to_vec(),
            MESH_HEALTH.to_vec(),
            vec![0x04, 0x01, 0x40, 0, 0, 0],
            address(1, id),
            address(0, hub),
            clock(0x86),
        ] {
            self.say(io, &step);
            io.sleep(MESH_GAP_MS);
        }
    }

    fn stop(&mut self, io: &mut Io, order: Order, tries: u8) {
        self.stage = Stage::Stopping(order, tries);
        if self.is_mesh() {
            self.prepare(io);
            self.say(io, &MESH_STOP);
        } else if order == Order::Off || self.is_ht25a() {
            // The ordinary stop starts a run on an HT25A.
            self.say(io, &OFF);
        } else {
            self.say(io, &STOP);
        }
        io.wait(STOP_MS);
    }

    fn is_ht25a(&self) -> bool {
        matches!(self.family, Family::Protobuf { ht25a: true, .. })
    }

    fn done(&mut self, io: &mut Io, result: Result<(), String>) {
        self.stage = Stage::Idle;
        io.finish(result);
    }

    /// The valve is shut.
    fn stopped(&mut self, io: &mut Io, order: Order) {
        if !(self.is_ht25a() && order == Order::Stop) {
            return self.done(io, Ok(()));
        }
        // Closing this model's valve turned its programs off too.
        match self.known.programs {
            Some(true) => {
                self.stage = Stage::Restoring;
                self.say(io, &AUTO);
                io.wait(ANSWER_MS);
            }
            Some(false) => self.done(io, Ok(())),
            None => self.done(
                io,
                Err(
                    "The water is off. The timer's stored programs are off too now: send \
                     controller_auto if they should run."
                        .to_string(),
                ),
            ),
        }
    }

    fn acknowledged(&mut self, io: &mut Io) {
        match self.stage {
            Stage::Stopping(order, tries) => {
                self.stage = Stage::Checking(order, tries);
                self.ask_status(io);
            }
            Stage::Starting {
                station,
                acked: false,
                asked,
            } if self.is_mesh() => {
                self.stage = Stage::Starting {
                    station,
                    acked: true,
                    asked,
                };
                self.ask_status(io);
            }
            Stage::Restoring | Stage::Automating => self.done(io, Ok(())),
            _ => {}
        }
    }

    fn on_status(&mut self, io: &mut Io) {
        // While this is turning it off, the mode says nothing of what was
        // wanted before.
        let stopping = matches!(
            self.stage,
            Stage::Stopping(..) | Stage::Checking(..) | Stage::Restoring
        );
        match self.known.mode.filter(|_| !stopping) {
            Some(0) => self.known.programs = Some(false),
            Some(1) => self.known.programs = Some(true),
            _ => {}
        }
        self.report(io);
        let watering = self.known.watering();
        match self.stage {
            Stage::Opening(_) => {
                self.stage = Stage::Idle;
                io.ready();
            }
            Stage::Asking => self.done(io, Ok(())),
            Stage::Starting {
                station,
                acked: true,
                ..
            } => {
                if watering && self.known.station.is_none_or(|s| s == station) {
                    self.done(io, Ok(()));
                } else if self.known.run_state == Some(2) {
                    self.done(
                        io,
                        Err("The timer's battery is too low for it to water.".to_string()),
                    );
                }
            }
            Stage::Checking(order, _) if !watering => self.stopped(io, order),
            Stage::Checking(order, tries) if tries < TRIES => self.stop(io, order, tries + 1),
            Stage::Checking(..) => self.done(
                io,
                Err(
                    "The timer says it is still watering. Close the tap if it does not stop."
                        .to_string(),
                ),
            ),
            Stage::Restoring if self.known.mode == Some(1) => self.done(io, Ok(())),
            Stage::Automating if self.known.mode == Some(1) => self.done(io, Ok(())),
            _ => {}
        }
    }

    fn report(&self, io: &mut Io) {
        let known = &self.known;
        let stations = match self.family {
            Family::Protobuf { stations, .. } => stations,
            Family::Mesh { .. } => 1,
        };
        let zone = |n: u8| {
            if n >= stations || known.run_state.is_none() {
                None
            } else if !known.watering() {
                Some(0.0)
            } else if stations == 1 {
                Some(1.0)
            } else {
                known.station.map(|s| f64::from(u8::from(s == n)))
            }
        };
        let values = [
            zone(0),
            zone(1),
            zone(2),
            zone(3),
            known.run_state.map(f64::from),
            known.mode.map(f64::from),
            known.seconds_left,
            known.battery,
        ];
        let fields: Vec<_> = FIELDS.into_iter().zip(values).collect();
        io.states.push(StateUpdate {
            characteristic: REPLY,
            value: super::encode_state(Handler::Bhyve, &fields),
        });
    }

    fn on_outer(&mut self, io: &mut Io, bytes: &[u8]) -> Result<(), String> {
        // Opening a frame twice would leave every later one unreadable.
        if self.deaf || bytes == self.last {
            return Ok(());
        }
        self.last = bytes.to_vec();
        self.outer.extend_from_slice(bytes);
        loop {
            let magic = self.family.magic();
            if self.outer.first().is_some_and(|b| *b != magic) {
                // Not a frame, so it used up no counter.
                self.outer.clear();
            }
            let Some(length) = self.outer.get(1).map(|l| usize::from(*l) + 4) else {
                return Ok(());
            };
            if self.outer.len() < length {
                return Ok(());
            }
            let frame: Vec<u8> = self.outer.drain(..length).collect();
            let mut plain = frame[2..length - 2].to_vec();
            let Some(streams) = &mut self.streams else {
                return Ok(());
            };
            streams.theirs.apply(&self.cipher, &mut plain);
            if frame[length - 2..] != trailer(magic, &plain) {
                return self.unreadable(io);
            }
            if self.is_mesh() {
                self.on_mesh(io, &plain);
            } else {
                self.on_inner(io, &plain);
            }
        }
    }

    fn unreadable(&mut self, io: &mut Io) -> Result<(), String> {
        self.deaf = true;
        self.outer.clear();
        match self.stage {
            Stage::Hello | Stage::Opening(_) => Err(
                "The timer's answer cannot be read. Check the network key and the model."
                    .to_string(),
            ),
            Stage::Idle => Ok(()),
            _ => {
                self.done(io, Err(LOST.to_string()));
                Ok(())
            }
        }
    }

    fn on_inner(&mut self, io: &mut Io, plain: &[u8]) {
        if self.inner.len() + plain.len() > MAX_INNER {
            self.inner.clear();
        }
        self.inner.extend_from_slice(plain);
        loop {
            let Some(at) = self.inner.windows(INNER.len()).position(|w| *w == INNER) else {
                // Keep what could be the start of a header.
                let keep = self.inner.len().min(INNER.len() - 1);
                self.inner.drain(..self.inner.len() - keep);
                return;
            };
            self.inner.drain(..at);
            let Some(length) = self
                .inner
                .get(4..6)
                .map(|l| usize::from(u16::from_le_bytes([l[0], l[1]])) + 6)
            else {
                return;
            };
            if !(8..=MAX_INNER).contains(&length) {
                self.inner.drain(..INNER.len());
                continue;
            }
            if self.inner.len() < length {
                return;
            }
            let crc = u16::from_le_bytes([self.inner[length - 2], self.inner[length - 1]]);
            if crc16_ccitt(0, &self.inner[..length - 2]) != crc {
                self.inner.drain(..INNER.len());
                continue;
            }
            let message: Vec<u8> = self.inner.drain(..length).collect();
            if let Some(message) = Message::parse(&message[6..length - 2]) {
                self.on_message(io, &message);
            }
        }
    }

    fn on_message(&mut self, io: &mut Io, message: &Message) {
        if let Some(status) = message.message(16) {
            // Protobuf leaves a zero out.
            self.known.run_state = Some(byte_of(status.varint(1).unwrap_or(0)));
            if let Some(mode) = status.message(2) {
                self.known.mode = Some(byte_of(mode.varint(1).unwrap_or(0)));
            }
            let run = status.message(6).filter(|_| self.known.watering());
            self.known.station = run.as_ref().map(|r| byte_of(r.varint(4).unwrap_or(0)));
            self.known.seconds_left = run.as_ref().and_then(|r| r.number(5));
            self.weigh(status.message(14).and_then(|b| b.number(3)));
            self.on_status(io);
        }
        if let Some(battery) = message.message(46) {
            self.weigh(battery.number(3));
            self.report(io);
            if self.stage == Stage::Weighing {
                self.done(io, Ok(()));
            }
        }
        if message.has(30) {
            self.acknowledged(io);
        }
    }

    fn weigh(&mut self, millivolts: Option<f64>) {
        if let Some(mv) = millivolts.filter(|mv| (1_500.0..=4_000.0).contains(mv)) {
            self.known.battery = Some(mv);
        }
    }

    fn on_mesh(&mut self, io: &mut Io, plain: &[u8]) {
        let Family::Mesh { id, .. } = self.family else {
            return;
        };
        let (Some(header), Some(body)) = (plain.get(..5), plain.get(5..)) else {
            return;
        };
        if header[..2] != id.to_le_bytes() || header[4] != 0x40 {
            return;
        }
        match (header[2], header[3]) {
            // The device's status, answering a read.
            (kind, 0x02) if kind & 0xC0 == 0x40 => {
                let Some(state) = body.first() else { return };
                self.known.run_state = Some(*state);
                self.on_status(io);
            }
            (kind, 0x03) if kind & 0xC0 == 0x40 => {
                if let Some(mv) = body.get(4..6) {
                    self.weigh(Some(f64::from(u16::from_le_bytes([mv[0], mv[1]]))));
                    self.report(io);
                }
            }
            (0xF6, 0x0D) if matches!(self.stage, Stage::Starting { .. }) => self.acknowledged(io),
            (0xF7, 0x0D) if matches!(self.stage, Stage::Stopping(..)) => self.acknowledged(io),
            _ => {}
        }
    }
}

const LOST: &str = "This was sent, but the timer's answers can no longer be read. Check the \
                    valve, then disconnect and connect again.";

fn byte_of(value: u64) -> u8 {
    u8::try_from(value).unwrap_or(u8::MAX)
}

impl Protocol for Bhyve {
    fn service(&self) -> &'static str {
        SERVICE
    }

    fn open(&mut self, io: &mut Io) -> Result<(), String> {
        // Before the handshake: a timer may stay silent otherwise.
        io.subscribe(REPLY);
        self.challenge = random()?;
        // As the vendor's app does.
        self.challenge[11] = 0;
        io.raw(HELLO, self.challenge.to_vec());
        io.read(HELLO);
        Ok(())
    }

    fn on_read(&mut self, io: &mut Io, characteristic: &str, bytes: &[u8]) -> Result<(), String> {
        if characteristic != HELLO || self.stage != Stage::Hello {
            return Ok(());
        }
        self.streams =
            Some(agree(&self.challenge, bytes).ok_or(
                "The timer refused the handshake. Close the B-hyve app, then connect again.",
            )?);
        self.stage = Stage::Opening(1);
        if self.is_mesh() {
            self.prepare(io);
            io.wait(ANSWER_MS);
        } else {
            self.ask_status(io);
        }
        for bytes in std::mem::take(&mut self.early) {
            self.on_outer(io, &bytes)?;
        }
        Ok(())
    }

    fn on_notify(&mut self, io: &mut Io, characteristic: &str, bytes: &[u8]) -> Result<(), String> {
        if characteristic != REPLY {
            return Ok(());
        }
        if self.streams.is_none() {
            if self.early.len() < MAX_EARLY {
                self.early.push(bytes.to_vec());
            }
            return Ok(());
        }
        self.on_outer(io, bytes)
    }

    fn on_timeout(&mut self, io: &mut Io) -> Result<(), String> {
        match self.stage {
            Stage::Hello | Stage::Idle => {}
            Stage::Opening(asked) if asked < TRIES => {
                self.stage = Stage::Opening(asked + 1);
                self.ask_status(io);
            }
            Stage::Opening(_) => {
                return Err(
                    "The timer did not answer. Check the network key and the model, and close \
                     the B-hyve app."
                        .to_string(),
                )
            }
            Stage::Asking => self.done(io, Err("The timer did not answer.".to_string())),
            Stage::Weighing => {
                self.done(io, Err("The timer did not give its battery.".to_string()))
            }
            Stage::Starting {
                station,
                acked,
                asked,
            } if asked < TRIES && acked => {
                self.stage = Stage::Starting {
                    station,
                    acked,
                    asked: asked + 1,
                };
                self.ask_status(io);
            }
            Stage::Starting { .. } => {
                let why = if self.known.run_state == Some(3) {
                    "The timer is in a rain delay and has not started."
                } else {
                    "The timer has not said that it is watering. Check the valve."
                };
                self.done(io, Err(why.to_string()));
            }
            Stage::Stopping(order, tries) if tries < TRIES => self.stop(io, order, tries + 1),
            Stage::Stopping(..) => self.done(
                io,
                Err(
                    "The timer has not answered. The water may still be on: check the valve."
                        .to_string(),
                ),
            ),
            // It took the stop, and only the second look is missing.
            Stage::Checking(order, _) => self.stopped(io, order),
            Stage::Restoring => self.done(
                io,
                Err(
                    "The water is off, but the timer's stored programs may be off too: send \
                     controller_auto to turn them back on."
                        .to_string(),
                ),
            ),
            Stage::Automating => self.done(io, Err("The timer did not answer.".to_string())),
        }
        Ok(())
    }

    fn check(&self, body: &[u8]) -> Result<(), String> {
        match self.family.read(body) {
            Some(_) => Ok(()),
            None => Err("This timer has no such command, or not for that long.".to_string()),
        }
    }

    fn is_stop(&self, body: &[u8]) -> bool {
        matches!(self.family.read(body), Some(Order::Stop) | Some(Order::Off))
    }

    fn begin(&mut self, io: &mut Io, body: &[u8]) -> Result<(), String> {
        let order = self.family.read(body).ok_or("No such command.")?;
        if self.deaf && !self.is_stop(body) {
            // Nothing it answers could be read. Only a stop is worth sending.
            return Err("The timer's answers could no longer be read. Try again.".to_string());
        }
        match order {
            Order::Start { station, .. } => {
                self.stage = Stage::Starting {
                    station,
                    // The protobuf timers answer with a status outright.
                    acked: !self.is_mesh(),
                    asked: 1,
                };
                self.prepare(io);
                self.say(io, body);
                io.wait(ANSWER_MS);
            }
            Order::Stop | Order::Off => {
                self.stop(io, order, 1);
                if self.deaf {
                    self.done(io, Err(LOST.to_string()));
                }
            }
            Order::Auto => {
                self.stage = Stage::Automating;
                self.say(io, body);
                io.wait(ANSWER_MS);
            }
            Order::Status => self.refresh(io)?,
            Order::Battery => {
                self.stage = Stage::Weighing;
                self.say(io, body);
                io.wait(ANSWER_MS);
            }
        }
        Ok(())
    }

    fn refresh(&mut self, io: &mut Io) -> Result<(), String> {
        self.stage = Stage::Asking;
        self.ask_status(io);
        Ok(())
    }

    fn abandon(&mut self) {
        self.stage = Stage::Idle;
    }

    fn refresh_after(&self) -> Option<u32> {
        // It runs on batteries: only a running tap is worth watching.
        (self.known.watering() && !self.deaf).then_some(WATERING_REFRESH_MS)
    }

    fn seal(&mut self, _: &str, plain: &[u8]) -> Result<Vec<u8>, String> {
        let magic = self.family.magic();
        let streams = self
            .streams
            .as_mut()
            .ok_or("The session is not open yet.")?;
        frame(&self.cipher, &mut streams.ours, magic, plain)
            .ok_or_else(|| "The command is too long.".to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::super::testing::{body, held, outcome, run, spec, state, Peer};
    use super::super::{Session, Step};
    use super::*;

    const FILE: &str = "orbit-bhyve-ble.yaml";
    const KEY: &str = "00112233445566778899aabbccddeeff";
    const MESH: u16 = 0x1234;

    fn vectors() -> serde_yaml::Value {
        spec(FILE).extensions["protocol_details"]["envelope"]["test_vectors"].clone()
    }

    fn bytes(value: &serde_yaml::Value) -> Vec<u8> {
        unhex(value.as_str().unwrap()).unwrap()
    }

    fn cipher() -> Aes128 {
        Aes128::new(&<[u8; 16]>::try_from(unhex(KEY).unwrap()).unwrap().into())
    }

    #[test]
    fn frames_are_the_spec_s_frames() {
        let v = vectors();
        let challenge: [u8; 20] = bytes(&v["handshake_write"]).try_into().unwrap();
        let mut streams = agree(&challenge, &bytes(&v["handshake_read"])).unwrap();
        assert_eq!(streams.ours.nonce.as_slice(), bytes(&v["nonce"]));
        for vector in v["frames"].as_sequence().unwrap() {
            let counter = vector["counter"].as_u64().unwrap() as u32;
            let magic = vector["magic"].as_u64().unwrap() as u8;
            let stream = if u64::from(counter) == v["ctr_rx"].as_u64().unwrap() {
                &mut streams.theirs
            } else {
                &mut streams.ours
            };
            // The last vector begins a fresh session.
            stream.counter = counter;
            let wire = frame(&cipher(), stream, magic, &bytes(&vector["plaintext"])).unwrap();
            assert_eq!(wire, bytes(&vector["frame"]), "{:?}", vector["name"]);
            assert_eq!(
                u64::from(stream.counter),
                vector["next_counter"].as_u64().unwrap()
            );
        }
        let published = &v["published_inner_messages"];
        assert_eq!(wrap(&STATUS), bytes(&published["get_status"]));
        assert_eq!(wrap(&BATTERY), bytes(&published["get_battery"]));
        assert_eq!(
            wrap(&start_body(0, 30)),
            bytes(&published["start_station0_30s"])
        );
    }

    #[test]
    fn a_handshake_that_does_not_add_up_is_refused() {
        let good = [&[1, 0, 0, 0][..], &[0; 16]].concat();
        assert!(agree(&[7; 20], &good).is_some());
        assert!(agree(&[7; 20], &[0; 20]).is_none());
        assert!(agree(&[7; 20], &good[..19]).is_none());
        let mut bad = good;
        bad[19] = 1;
        assert!(agree(&[7; 20], &bad).is_none());
    }

    /// A timer, down to the counters: one frame lost or repeated and nothing
    /// after it makes sense to it.
    struct Timer {
        model: &'static str,
        streams: Option<Streams>,
        cipher: Aes128,
        state: u8,
        station: u8,
        mode: u8,
        heard: Vec<Vec<u8>>,
        prepared: usize,
        /// Stops it does not act on.
        deaf_stops: usize,
        repeats: bool,
        /// The state it stays in whatever it is asked to water.
        stuck_in: Option<u8>,
        mtu: usize,
    }

    impl Timer {
        fn new(model: &'static str) -> Self {
            Self {
                model,
                streams: None,
                cipher: cipher(),
                state: 1,
                station: 0,
                mode: 1,
                heard: Vec::new(),
                prepared: 0,
                deaf_stops: 0,
                repeats: false,
                stuck_in: None,
                mtu: 247,
            }
        }

        fn is_mesh(&self) -> bool {
            self.model.ends_with("-0000")
        }

        fn status(&self) -> Vec<u8> {
            let mut status = vec![0x08, self.state, 0x12, 2, 0x08, self.mode];
            if self.state == WATERING {
                status.extend([0x32, 7, 0x20, self.station, 0x28, 0xD8, 0x04, 0x38, 1]);
            }
            status.extend([0x72, 3, 0x18, 0x96, 0x16]);
            // A device id and a clock make it longer than one block.
            let mut out = vec![0x0A, 6, 1, 2, 3, 4, 5, 6, 0x82, 0x01, status.len() as u8];
            out.extend(status);
            out
        }

        fn protobuf(&mut self, body: &[u8]) -> Option<Vec<u8>> {
            let ack = vec![0xF2, 0x01, 2, 0x08, 1];
            let ht25a = self.model.starts_with("HT25A");
            if body == STATUS {
                return Some(self.status());
            }
            self.heard.push(body.to_vec());
            if body == BATTERY {
                return Some(vec![0xF2, 0x02, 3, 0x18, 0x96, 0x16]);
            }
            if body == AUTO {
                self.mode = 1;
                return Some(ack);
            }
            if body == OFF || (body == STOP && !ht25a) {
                if self.deaf_stops > 0 {
                    self.deaf_stops -= 1;
                    return Some(ack);
                }
                self.state = 1;
                if body == OFF {
                    self.mode = 0;
                }
                return Some(ack);
            }
            // A start, or the stop that is one.
            self.mode = 2;
            self.state = self.stuck_in.unwrap_or(WATERING);
            self.station = body.get(9).copied().unwrap_or(0);
            Some(self.status())
        }

        fn mesh(&mut self, plain: &[u8]) -> Option<Vec<u8>> {
            let [low, high] = MESH.to_le_bytes();
            assert_eq!(plain[..2], [low, high]);
            let body = &plain[2..];
            let reply =
                |kind: u8, rest: &[u8]| Some([&[low, high, kind | 0x40][..], rest].concat());
            match (body[0], body[1]) {
                (0xB6, _) | (0xB7, _) => {
                    self.heard.push(body.to_vec());
                    if self.prepared >= 7 {
                        self.state = if body[0] == 0xB6 { WATERING } else { 1 };
                    }
                    self.prepared = 0;
                    reply(body[0], &body[1..])
                }
                (kind, 2) => {
                    self.prepared += 1;
                    reply(kind, &[2, 0x40, self.state, 0, 0, 0, 0, 0, 0])
                }
                (kind, 3) => {
                    self.prepared += 1;
                    reply(kind, &[3, 0x40, 0, 0, 0, 0, 0x16, 0x0B, 0])
                }
                _ => {
                    self.prepared += 1;
                    None
                }
            }
        }
    }

    impl Peer for Timer {
        fn on_read(&mut self, _: &str) -> Vec<u8> {
            [&[0xC0, 0xFF, 0xEE, 1][..], &[0; 16]].concat()
        }

        fn on_write(&mut self, to: &str, bytes: &[u8]) -> Vec<(&'static str, Vec<u8>)> {
            if to == HELLO {
                assert_eq!((bytes.len(), bytes[11]), (20, 0));
                let answer = self.on_read(HELLO);
                self.streams = agree(bytes.try_into().unwrap(), &answer);
                return Vec::new();
            }
            let streams = self.streams.as_mut().unwrap();
            let magic = bytes[0];
            let mut plain = bytes[2..bytes.len() - 2].to_vec();
            streams.ours.apply(&self.cipher, &mut plain);
            if trailer(magic, &plain) != bytes[bytes.len() - 2..] {
                return Vec::new();
            }
            let reply = if self.is_mesh() {
                self.mesh(&plain)
            } else {
                assert_eq!(wrap(&plain[6..plain.len() - 2]), plain);
                self.protobuf(&plain[6..plain.len() - 2]).map(|r| wrap(&r))
            };
            let Some(reply) = reply else {
                return Vec::new();
            };
            // A long reply is several frames.
            let mut out = Vec::new();
            for part in reply.chunks(30) {
                let theirs = &mut self.streams.as_mut().unwrap().theirs;
                let wire = frame(&self.cipher, theirs, magic, part).unwrap();
                for piece in wire.chunks(self.mtu) {
                    out.push((REPLY, piece.to_vec()));
                    if self.repeats {
                        out.push((REPLY, piece.to_vec()));
                    }
                }
            }
            out
        }
    }

    fn session(model: &str) -> Session {
        Session::new(
            Handler::Bhyve,
            &held(&[
                ("network_key", KEY),
                ("model", model),
                ("mesh_device_id", "0x1234"),
                ("hub_mesh_device_id", "0"),
            ]),
            "",
            -300,
        )
        .unwrap()
    }

    fn connected(model: &'static str) -> (Session, Timer) {
        let (mut session, mut timer) = (session(model), Timer::new(model));
        run(&mut session, &mut timer, 0);
        assert!(session.is_ready(), "{model}");
        (session, timer)
    }

    fn send(session: &mut Session, timer: &mut Timer, order: &[u8]) -> Option<String> {
        session.submit(&body(Handler::Bhyve, order)).unwrap();
        run(session, timer, 0);
        outcome(session)
    }

    #[test]
    fn opens_every_model_and_reads_it() {
        for model in ["HT25G2-0001", "HT25A-0001", "HT34A-0001", "HT25-0000"] {
            let (mut session, _) = connected(model);
            let state = state(&mut session, &spec(FILE));
            assert_eq!(state["battery_mv"], 2838.0, "{model}");
            assert_eq!(state["run_state"], 1.0);
            assert_eq!(state["zone_1"], 0.0);
            assert_eq!(state.contains_key("zone_4"), model.starts_with("HT34"));
        }
    }

    #[test]
    fn a_zone_starts_and_stops() {
        let (mut session, mut timer) = connected("HT34A-0001");
        let start = start_body(2, 600);
        assert_eq!(send(&mut session, &mut timer, &start), None);
        assert_eq!(timer.heard, [start]);
        let now = state(&mut session, &spec(FILE));
        assert_eq!((now["zone_3"], now["zone_1"]), (1.0, 0.0));
        assert_eq!(now["seconds_left"], 600.0);
        assert_eq!(send(&mut session, &mut timer, &STOP), None);
        assert_eq!(timer.heard.last().unwrap(), &STOP);
        let now = state(&mut session, &spec(FILE));
        assert_eq!(now["zone_3"], 0.0);
        assert!(!now.contains_key("seconds_left"));
    }

    #[test]
    fn replies_in_pieces_and_twice_over_still_read() {
        for (mtu, repeats) in [(20, false), (247, true)] {
            let mut timer = Timer::new("HT34A-0001");
            (timer.mtu, timer.repeats) = (mtu, repeats);
            let mut session = session("HT34A-0001");
            run(&mut session, &mut timer, 0);
            assert!(session.is_ready(), "{mtu}");
            assert_eq!(send(&mut session, &mut timer, &start_body(0, 128)), None);
            assert_eq!(send(&mut session, &mut timer, &STOP), None);
        }
    }

    #[test]
    fn an_ht25a_is_never_sent_the_stop_that_starts_it() {
        let (mut session, mut timer) = connected("HT25A-0001");
        assert_eq!(send(&mut session, &mut timer, &start_body(0, 1_800)), None);
        assert_eq!(send(&mut session, &mut timer, &STOP), None);
        assert_eq!(timer.state, 1);
        // Its programs were on, and are again.
        assert_eq!(timer.heard[1..], [OFF.to_vec(), AUTO.to_vec()]);
        assert_eq!(timer.mode, 1);
        // Asked to turn everything off, it stays off.
        assert_eq!(send(&mut session, &mut timer, &OFF), None);
        assert_eq!(timer.mode, 0);
        assert!(!timer.heard.contains(&STOP.to_vec()));
    }

    #[test]
    fn an_ht25a_found_running_says_its_programs_are_off() {
        let mut timer = Timer::new("HT25A-0001");
        (timer.state, timer.mode) = (WATERING, 2);
        let mut session = session("HT25A-0001");
        run(&mut session, &mut timer, 0);
        let error = send(&mut session, &mut timer, &STOP).unwrap();
        assert!(error.contains("water is off") && error.contains("programs"));
        assert_eq!(timer.heard, [OFF.to_vec()]);
    }

    #[test]
    fn an_ht25_0000_is_prepared_before_every_command() {
        let (mut session, mut timer) = connected("HT25-0000");
        let start = [0xB6, 0x0D, 0x40, 0x04, 0x58, 0x02, 0, 0, 0, 0];
        assert_eq!(send(&mut session, &mut timer, &start), None);
        assert_eq!(timer.state, WATERING);
        assert_eq!(send(&mut session, &mut timer, &MESH_STOP), None);
        assert_eq!(timer.state, 1);
        assert_eq!(timer.heard, [start.to_vec(), MESH_STOP.to_vec()]);
    }

    #[test]
    fn a_stop_is_sent_until_the_water_is_off() {
        let (mut session, mut timer) = connected("HT34A-0001");
        send(&mut session, &mut timer, &start_body(0, 600));
        timer.deaf_stops = 1;
        assert_eq!(send(&mut session, &mut timer, &STOP), None);
        assert_eq!(timer.state, 1);

        send(&mut session, &mut timer, &start_body(0, 600));
        timer.deaf_stops = 9;
        let error = send(&mut session, &mut timer, &STOP).unwrap();
        assert!(error.contains("still watering"), "{error}");
    }

    #[test]
    fn a_stop_drops_a_start_and_keeps_the_count() {
        let (mut session, mut timer) = connected("HT34A-0001");
        for station in 0..3 {
            session
                .submit(&body(Handler::Bhyve, &start_body(station, 600)))
                .unwrap();
        }
        session.submit(&body(Handler::Bhyve, &STOP)).unwrap();
        run(&mut session, &mut timer, 0);
        let outcomes = session.outcomes();
        assert_eq!(outcomes.len(), 4);
        assert!(outcomes[..3].iter().all(|o| o.error.is_some()));
        assert_eq!(outcomes[3].error, None);
        assert_eq!(timer.heard, [STOP.to_vec()]);
        // Whatever was dropped used no counter.
        assert_eq!(send(&mut session, &mut timer, &start_body(1, 600)), None);
    }

    #[test]
    fn a_start_that_does_not_water_says_why() {
        for (state, says) in [(2, "battery"), (3, "rain delay"), (1, "Check the valve")] {
            let (mut session, mut timer) = connected("HT34A-0001");
            timer.stuck_in = Some(state);
            session
                .submit(&body(Handler::Bhyve, &start_body(0, 600)))
                .unwrap();
            run(&mut session, &mut timer, 5);
            let error = outcome(&mut session).unwrap();
            assert!(error.contains(says), "{error}");
        }
    }

    #[test]
    fn a_wrong_key_or_a_silent_timer_does_not_open() {
        let mut timer = Timer::new("HT34A-0001");
        timer.cipher = Aes128::new(&[9; 16].into());
        let mut session = session("HT34A-0001");
        run(&mut session, &mut timer, 5);
        let Step::Failed { message } = session.next_step() else {
            panic!("still going");
        };
        assert!(message.contains("network key") && !message.contains(KEY));
    }

    #[test]
    fn a_reply_that_cannot_be_read_still_lets_a_stop_out() {
        let (mut session, mut timer) = connected("HT34A-0001");
        send(&mut session, &mut timer, &start_body(0, 600));
        session.on_notify(REPLY, &[0x11, 1, 0, 0, 0]);
        let error = send(&mut session, &mut timer, &STOP).unwrap();
        assert!(error.contains("connect again"), "{error}");
        assert_eq!(timer.state, 1);
        // A start is not worth the risk: the session ends instead.
        let error = send(&mut session, &mut timer, &start_body(0, 600)).unwrap();
        assert!(error.contains("no longer"), "{error}");
        assert!(matches!(session.next_step(), Step::Failed { .. }));
        assert_eq!(timer.state, 1);
    }

    #[test]
    fn only_the_model_s_own_commands_are_sent() {
        let refused = |model: &str, order: &[u8]| {
            session(model).submit(&body(Handler::Bhyve, order)).is_err()
        };
        assert!(refused("HT25G2-0001", &start_body(1, 600)));
        assert!(refused("HT32A-0001", &start_body(2, 600)));
        assert!(!refused("HT34A-0001", &start_body(3, 600)));
        assert!(refused("HT34A-0001", &start_body(4, 600)));
        assert!(refused("HT34A-0001", &start_body(0, 0)));
        assert!(refused("HT34A-0001", &start_body(0, MOST_SECONDS + 1)));
        assert!(refused("HT34A-0001", &MESH_STOP));
        assert!(refused("HT25-0000", &STOP));
        assert!(refused("HT25-0000", &[0x85, 0, 0x40, 1, 0, 0, 0, 0, 0, 0]));
        assert!(refused("HT34A-0001", &[]));
        // A firmware block, and a longer run hidden behind a short one.
        assert!(refused("HT34A-0001", &[0xBA, 0x02, 0x00]));
        let mut twice = start_body(0, 600);
        twice.extend(start_body(0, 9_000));
        assert!(refused("HT34A-0001", &twice));
    }

    #[test]
    fn models_are_routed_as_the_spec_says() {
        for (model, variant) in [
            ("HT25-0000", "HT25-0000"),
            ("ht25g2-0001", "HT25G2-0001"),
            ("HT25A-0001", "HT25A-0001"),
            ("HT25-0001", "HT25-0001"),
            ("HT31-0001", "HT31-0001"),
            ("HT32A-0001", "HT32A-0001"),
            ("HT34A-0001", "HT34A-0001"),
            ("HT34-0001", "HT34-0001"),
        ] {
            let held = held(&[
                ("model", model),
                ("mesh_device_id", "7"),
                ("hub_mesh_device_id", "0"),
            ]);
            assert_eq!(family(&held).unwrap().1, variant);
        }
        assert!(family(&held(&[("model", "BH1-0001")])).is_err());
        assert!(family(&held(&[("model", "HT25-0000")])).is_err());
    }

    #[test]
    fn the_key_is_hex_or_base64() {
        let key = |text: &str| network_key(&held(&[("network_key", text)]));
        assert_eq!(key(KEY), key("ABEiM0RVZneImaq7zN3u/w=="));
        assert!(key(KEY).is_some());
        assert_eq!(key(&KEY[2..]), None);
        assert_eq!(key("not a key"), None);
    }
}
