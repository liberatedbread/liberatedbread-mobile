// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The Easee Charge Max's local session, as `easee-charge-max.yaml` states it.
//!
//! ```text
//! HELLO    → key1 proof key2 proof       ← the same
//!          → key proof                   ← 03 00 17 key proof
//! CONFIG   → seal({"uid":N,"sn":"..."})  ← 00 40 01 01 length protobuf
//! STATE    → the same                    ← 00 41 01 01 length protobuf
//! COMMAND  → seal({"Id":N,...})          ← {"id":N,"code":1}
//! seal(x) = hex(nonce[4] tag[16] AES-256-GCM(x))
//! ```
//!
//! A wrong PIN completes the exchange and gives a key the charger does not
//! share, so the session is open only once a sealed question is answered.
//!
//! A positive current is checked against what the charger says its circuit,
//! cable and self allow, and refused above that. Off and zero are sent first
//! and asked about afterwards. The charger's own protection is what keeps an
//! installation safe; nothing here stands in for it.

use std::collections::{HashMap, HashSet};

use aes_gcm::aead::consts::U4;
use aes_gcm::aead::{AeadInOut, KeyInit};
use aes_gcm::{aes::Aes256, AesGcm, Nonce};
use indexmap::IndexMap;

use super::jpake::{self, Party, Role};
use super::protobuf::Message;
use super::{
    bind_state, byte, characteristic_mut, code_table, credential, float, random, state_format,
    take_commands, Credential, Handler, Io, Protocol, StateField, StateUpdate,
};
use crate::spec::types::{AskFirst, Command, DeviceSpec};

pub const HANDLER: &str = "easee_charge_max_session";

pub(super) const SERVICE: &str = "be312306-9797-2ebc-c947-08eff95544bc";
const HELLO: &str = "2f7b83db-ae66-d0be-ae45-78ecf4509b3d";
const COMMAND: &str = "f4ef9f9e-540e-0497-1449-84fe940045be";
const CONFIG: &str = "7d0b575a-5f58-cf9c-c442-2cacd56e4102";
pub(super) const STATE: &str = "992166b7-8cb3-fba7-9f4b-166fb352c50d";

pub const CREDENTIALS: &[Credential] = &[
    Credential {
        name: "pin",
        description: "The PIN on the charger's label, also shown in the Easee app. \
                      Not your Easee account password.",
    },
    Credential {
        name: "serial",
        description: "The charger's serial number, on the same label.",
    },
];

// The bodies: a command and its value.
const ENABLE: u8 = 29;
const LED: u8 = 40;
const CURRENT: u8 = 48;
const BLUETOOTH: u8 = 96;
const BUTTON_ONLY: u8 = 1;
const ALWAYS: u8 = 3;
/// The spec's bound on what may be written, and not any charger's rating.
const MOST_AMPS: u8 = 40;

const STARTS: &str = "A car that is plugged in can start to charge at once, with nobody at the \
                      charger. Check that the cable, the car and the wiring can take it.";

/// The asked commands that a 0 in the named parameter makes a stop (see
/// [`Order::is_stop`]), which is sent without the question.
const STOPS: [(&str, &str); 1] = [("set_dynamic_charger_current", "amperes")];

/// What each of the spec's commands is called, what it must say, and the body
/// that stands for it. One the spec words differently is left alone.
const COMMANDS: [(&str, &str, &str, bool); 6] = [
    (
        "set_charger_enabled",
        r#"{"Id":29,"Arguments":[{"Id":1,"Value":"true"}]}"#,
        "{description: x, value: [29, 1]}",
        true,
    ),
    (
        "set_charger_disabled",
        r#"{"Id":29,"Arguments":[{"Id":1,"Value":"false"}]}"#,
        "{description: x, value: [29, 0]}",
        false,
    ),
    (
        "set_dynamic_charger_current",
        r#"{"Id":48,"Arguments":[{"Id":1,"Value":"{amperes}"}]}"#,
        r#"{description: x, template: [48, "{amperes}"], parameters: {amperes: {type: uint8, min: 0, max: 40, unit: A}}}"#,
        true,
    ),
    (
        "set_led_brightness",
        r#"{"Id":40,"Arguments":[{"Id":1,"Value":"{percent}"}]}"#,
        r#"{description: x, template: [40, "{percent}"], parameters: {percent: {type: uint8, min: 0, max: 100, unit: "%"}}}"#,
        false,
    ),
    (
        "set_bt_button_only",
        r#"{"Id":96,"Arguments":[{"Id":1,"Value":"1"}]}"#,
        "{description: x, value: [96, 1]}",
        false,
    ),
    (
        "set_bt_always",
        r#"{"Id":96,"Arguments":[{"Id":1,"Value":"3"}]}"#,
        "{description: x, value: [96, 3]}",
        false,
    ),
];

const FIELDS: [StateField; 16] = [
    byte("enabled"),
    byte("bluetooth"),
    byte("led"),
    byte("op_mode"),
    byte("blocked_by"),
    float("current_limit", "A"),
    float("power", "kW"),
    float("session_energy", "kWh"),
    float("lifetime_energy", "kWh"),
    float("cable_rating", "A"),
    float("current_l1", "A"),
    float("current_l2", "A"),
    float("current_l3", "A"),
    float("voltage_l1", "V"),
    float("voltage_l2", "V"),
    float("voltage_l3", "V"),
];

/// Which field each of the spec's entities shows, and as what.
const ENTITIES: [(&str, &str, &str); 16] = [
    ("Charger Enabled", "is_on", "enabled"),
    ("Dynamic Charger Current", "value", "current_limit"),
    ("LED Brightness", "value", "led"),
    ("Charger Operating State", "value", "op_mode"),
    ("Charging Blocked By", "value", "blocked_by"),
    ("Total Power", "value", "power"),
    ("Session Energy", "value", "session_energy"),
    ("Lifetime Energy", "value", "lifetime_energy"),
    ("Cable Rating", "value", "cable_rating"),
    ("Current L1", "value", "current_l1"),
    ("Current L2", "value", "current_l2"),
    ("Current L3", "value", "current_l3"),
    ("Voltage L1-N", "value", "voltage_l1"),
    ("Voltage L2-N", "value", "voltage_l2"),
    ("Voltage L3-N", "value", "voltage_l3"),
    ("Dynamic Charger Current Reading", "value", "current_limit"),
];

pub(super) fn bind(spec: &mut DeviceSpec) -> Option<()> {
    let mut commands = IndexMap::new();
    for (name, says, body, asks) in COMMANDS {
        let Some(declared) = spec.commands.get(name) else {
            continue;
        };
        if declared.body.as_deref() != Some(says) {
            continue;
        }
        let mut command: Command = serde_yaml::from_str(body).ok()?;
        command.description = declared.description.clone().unwrap_or_default();
        command.advanced = declared.advanced;
        command.advanced_reason = declared.advanced_reason.clone();
        command.ask_first = asks.then(|| AskFirst {
            stop_when: STOPS
                .iter()
                .filter(|(command, _)| *command == name)
                .map(|(_, param)| (param.to_string(), 0.0))
                .collect(),
            ..AskFirst::starts(STARTS)
        });
        commands.insert(name.to_string(), command);
    }
    if commands.is_empty() {
        return None;
    }

    let codes = |channel: &str, field: &str| {
        code_table(
            spec.extensions
                .get("protocol_details")
                .and_then(|d| d.get("telemetry")?.get(channel)?.get(field)?.get("values")),
        )
    };
    let format = state_format(
        &FIELDS,
        &[
            ("op_mode", codes("state_fields", "12")),
            ("blocked_by", codes("state_fields", "5")),
            ("bluetooth", codes("config_fields", "20")),
        ],
    );
    characteristic_mut(spec, STATE)?.format = Some(format);
    let characteristic = characteristic_mut(spec, COMMAND)?;
    take_commands(characteristic, Handler::Easee);
    characteristic.commands = Some(commands);

    for entity in &mut spec.entities {
        if let Some((_, role, field)) = ENTITIES.iter().find(|(n, _, _)| *n == entity.name) {
            bind_state(entity, STATE, role, field);
        }
    }
    // They are the characteristic's now, not a network device's.
    spec.commands.clear();
    Some(())
}

/// One allowed command, as the charger is to be asked for it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Order {
    id: u8,
    value: u8,
}

impl Order {
    fn read(body: &[u8]) -> Result<Self, String> {
        let &[id, value] = body else {
            return Err("The charger has no such command.".to_string());
        };
        let allowed = match id {
            ENABLE => value <= 1,
            CURRENT => value <= MOST_AMPS,
            LED => value <= 100,
            BLUETOOTH => value == BUTTON_ONLY || value == ALWAYS,
            _ => false,
        };
        if !allowed {
            return Err("The charger has no such command.".to_string());
        }
        Ok(Self { id, value })
    }

    fn json(self) -> String {
        let value = match self.id {
            ENABLE => (self.value == 1).to_string(),
            _ => self.value.to_string(),
        };
        format!(
            r#"{{"Id":{},"Arguments":[{{"Id":1,"Value":"{value}"}}]}}"#,
            self.id
        )
    }

    fn is_stop(self) -> bool {
        matches!(self.id, ENABLE | CURRENT) && self.value == 0
    }

    /// Where the charger says it took this, and what it says then.
    fn reported(self, config: &Message, state: &Message) -> Option<f64> {
        match self.id {
            ENABLE => Some(zeroed(config, 1)),
            LED => config.number(13),
            BLUETOOTH => config.number(20),
            _ => Some(zeroed(state, 11)),
        }
    }

    fn channel(self) -> Channel {
        if self.id == CURRENT {
            Channel::State
        } else {
            Channel::Config
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Channel {
    Config,
    State,
}

impl Channel {
    fn uuid(self) -> &'static str {
        match self {
            Channel::Config => CONFIG,
            Channel::State => STATE,
        }
    }

    fn kind(self) -> u8 {
        match self {
            Channel::Config => 0x40,
            Channel::State => 0x41,
        }
    }
}

/// A field the spec says is left out when it is zero.
fn zeroed(message: &Message, field: u32) -> f64 {
    if message.has(field) {
        message.number(field).unwrap_or(f64::NAN)
    } else {
        0.0
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Stage {
    Hello,
    Agreeing,
    /// The first questions, which prove the key.
    Opening,
    Idle,
    Refreshing,
    /// Asking what this much current has to stay under.
    Limits(Order),
    /// Waiting for the charger to take it.
    Reply(Order),
    /// Asking whether it did, and how often that has been asked.
    Confirm(Order, u8),
    /// Letting it settle before asking again.
    Settle(Order, u8),
}

const REPLY_MS: u32 = 15_000;
const HANDSHAKE_MS: u32 = 45_000;
const SETTLE_MS: u32 = 1_000;
const REFRESH_MS: u32 = 30_000;
const CONFIRMATIONS: u8 = 4;
/// The two handshake messages are 330 and 168 bytes, a reply a few hundred.
const MAX_MESSAGE: usize = 4_096;

pub(super) struct Easee {
    party: Party,
    serial: String,
    cipher: Option<AesGcm<Aes256, U4>>,
    nonces: HashSet<[u8; 4]>,
    uid: u32,
    stage: Stage,
    /// The question in hand.
    asked: Option<Channel>,
    hello: Vec<u8>,
    replies: [Vec<u8>; 3],
    config: Option<Message>,
    state: Option<Message>,
}

impl Easee {
    pub(super) fn new(held: &HashMap<String, String>) -> Result<Self, String> {
        let pin = credential(held, "pin");
        if pin.is_empty() || pin.len() > 64 || !pin.bytes().all(|b| b.is_ascii_graphic()) {
            return Err("Enter the PIN from the charger's label.".to_string());
        }
        let serial = credential(held, "serial");
        // It goes into JSON as it is.
        if serial.is_empty()
            || serial.len() > 32
            || !serial.bytes().all(|b| b.is_ascii_alphanumeric())
        {
            return Err(
                "Enter the charger's serial number: letters and digits, as on its label."
                    .to_string(),
            );
        }
        Ok(Self {
            party: Party::new(Role::Client, pin.as_bytes()).map_err(refused)?,
            serial: serial.to_string(),
            cipher: None,
            nonces: HashSet::new(),
            uid: 0,
            stage: Stage::Hello,
            asked: None,
            hello: Vec::new(),
            replies: Default::default(),
            config: None,
            state: None,
        })
    }

    fn poll(&mut self, io: &mut Io, channel: Channel) {
        self.uid += 1;
        self.asked = Some(channel);
        self.replies[channel as usize].clear();
        io.seal(
            channel.uuid(),
            format!(r#"{{"uid":{},"sn":"{}"}}"#, self.uid, self.serial).into_bytes(),
        );
        io.wait(REPLY_MS);
    }

    fn send(&mut self, io: &mut Io, order: Order) {
        self.stage = Stage::Reply(order);
        self.replies[2].clear();
        io.seal(COMMAND, order.json().into_bytes());
        io.wait(REPLY_MS);
    }

    /// The most the charger may be told to draw, or why that is not known.
    fn most_amps(&self) -> Result<f64, String> {
        let unknown = |what: &str| {
            Err(format!(
                "The charger did not say {what}, so no current was set."
            ))
        };
        let (Some(config), Some(state)) = (&self.config, &self.state) else {
            return unknown("what it allows");
        };
        let mut most = zeroed(config, 2);
        let circuit: Vec<u32> = (8..=10).filter(|f| config.has(*f)).collect();
        if circuit.is_empty() {
            return unknown("what its circuit allows");
        }
        // With no car there may be no cable to rate.
        if !state.has(2) && state.varint(12) != Some(1) {
            return unknown("what its cable is rated for");
        }
        for limit in circuit.into_iter().map(|f| zeroed(config, f)).chain(
            [2, 14, 15, 16]
                .into_iter()
                .filter(|f| state.has(*f))
                .map(|f| zeroed(state, f)),
        ) {
            // A limit that is not a number allows nothing.
            most = if limit.is_nan() || most.is_nan() {
                f64::NAN
            } else {
                most.min(limit)
            };
        }
        if most.is_nan() {
            return unknown("what it allows");
        }
        Ok(most.floor())
    }

    fn report(&self, io: &mut Io) {
        let of = |message: &Option<Message>, field: u32| message.as_ref()?.number(field);
        // Left out means zero, but only once there is something to be left
        // out of.
        let zero = |message: &Option<Message>, field: u32| {
            Some(zeroed(message.as_ref()?, field)).filter(|v| v.is_finite())
        };
        let (config, state) = (&self.config, &self.state);
        let values = [
            zero(config, 1),
            of(config, 20),
            of(config, 13),
            of(state, 12),
            zero(state, 5),
            zero(state, 11),
            zero(state, 18),
            zero(state, 19),
            zero(state, 3),
            of(state, 2),
            zero(state, 26),
            zero(state, 27),
            zero(state, 28),
            of(state, 33),
            of(state, 34),
            of(state, 35),
        ];
        let fields: Vec<_> = FIELDS
            .into_iter()
            .zip(values)
            .map(|(field, value)| {
                // A code past a byte is not one of the spec's.
                let fits = field.kind != super::Kind::Byte;
                (field, value.filter(|v| fits || (0.0..=255.0).contains(v)))
            })
            .collect();
        io.states.push(StateUpdate {
            characteristic: STATE,
            value: super::encode_state(Handler::Easee, &fields),
        });
    }

    /// The answer to the question in hand has come.
    fn answered(&mut self, io: &mut Io, channel: Channel) {
        self.asked = None;
        self.report(io);
        match self.stage {
            Stage::Opening | Stage::Refreshing | Stage::Limits(_) if channel == Channel::Config => {
                self.poll(io, Channel::State)
            }
            Stage::Opening => {
                self.stage = Stage::Idle;
                io.ready();
            }
            Stage::Refreshing => self.done(io, Ok(())),
            Stage::Limits(order) => match self.most_amps() {
                Ok(most) if f64::from(order.value) <= most => self.send(io, order),
                Ok(most) => self.done(
                    io,
                    Err(format!(
                        "This charger, its circuit and cable allow {most} A at most. \
                         Nothing was changed."
                    )),
                ),
                Err(why) => self.done(io, Err(why)),
            },
            Stage::Confirm(order, asked) => {
                let empty = Message::default();
                let reported = order.reported(
                    self.config.as_ref().unwrap_or(&empty),
                    self.state.as_ref().unwrap_or(&empty),
                );
                if reported == Some(f64::from(order.value)) {
                    self.done(io, Ok(()));
                } else if asked < CONFIRMATIONS {
                    self.stage = Stage::Settle(order, asked);
                    io.wait(SETTLE_MS);
                } else {
                    self.done(
                        io,
                        Err(
                            "The charger took the command, but still reports its old setting."
                                .to_string(),
                        ),
                    );
                }
            }
            _ => {}
        }
    }

    fn done(&mut self, io: &mut Io, result: Result<(), String>) {
        self.stage = Stage::Idle;
        self.asked = None;
        io.finish(result);
    }

    fn on_hello(&mut self, io: &mut Io, bytes: &[u8]) -> Result<(), String> {
        if !matches!(self.stage, Stage::Hello | Stage::Agreeing) {
            return Ok(());
        }
        push_bounded(&mut self.hello, bytes)?;
        match self.stage {
            Stage::Hello => match self.party.read_round_one(&self.hello) {
                Err(jpake::Error::Incomplete) => return Ok(()),
                read => read.map_err(refused)?,
            },
            _ => {
                let key = match self.party.read_round_two(&self.hello) {
                    Err(jpake::Error::Incomplete) => return Ok(()),
                    read => read.map_err(refused)?,
                };
                self.cipher = Some(AesGcm::new(&key.into()));
                self.hello.clear();
                self.stage = Stage::Opening;
                self.poll(io, Channel::Config);
                return Ok(());
            }
        }
        self.hello.clear();
        self.stage = Stage::Agreeing;
        io.raw(HELLO, self.party.round_two().map_err(refused)?);
        io.wait(HANDSHAKE_MS);
        Ok(())
    }

    fn on_reply(&mut self, io: &mut Io, bytes: &[u8]) -> Result<(), String> {
        let Stage::Reply(order) = self.stage else {
            return Ok(());
        };
        push_bounded(&mut self.replies[2], bytes)?;
        let reply = match serde_json::from_slice::<serde_json::Value>(&self.replies[2]) {
            Ok(reply) => reply,
            Err(e) if e.is_eof() => return Ok(()),
            Err(_) => {
                self.replies[2].clear();
                return Ok(());
            }
        };
        self.replies[2].clear();
        // The answer to a command that has since been given up on.
        if reply["id"].as_u64() != Some(u64::from(order.id)) {
            return Ok(());
        }
        if reply["code"].as_u64() == Some(1) {
            self.stage = Stage::Confirm(order, 1);
            self.poll(io, order.channel());
            return Ok(());
        }
        let why: String = reply["Comment"]
            .as_str()
            .unwrap_or_default()
            .chars()
            .filter(|c| !c.is_control())
            .take(120)
            .collect();
        let message = if why.is_empty() {
            "The charger refused.".to_string()
        } else {
            format!("The charger refused: {why}")
        };
        self.done(io, Err(message));
        Ok(())
    }

    fn on_frame(&mut self, io: &mut Io, channel: Channel, bytes: &[u8]) -> Result<(), String> {
        if self.asked != Some(channel) {
            return Ok(());
        }
        push_bounded(&mut self.replies[channel as usize], bytes)?;
        loop {
            let buffer = &mut self.replies[channel as usize];
            if buffer.first().is_some_and(|b| *b != 0) {
                buffer.clear();
            }
            if buffer.len() < 6 {
                return Ok(());
            }
            let length = usize::from(u16::from_be_bytes([buffer[4], buffer[5]]));
            if !(6..=MAX_MESSAGE).contains(&length) {
                buffer.clear();
                return Ok(());
            }
            if buffer.len() < length {
                return Ok(());
            }
            let frame: Vec<u8> = buffer.drain(..length).collect();
            if frame[1] != channel.kind() {
                continue;
            }
            let Some(message) = Message::parse(&frame[6..]) else {
                continue;
            };
            match channel {
                Channel::Config => self.config = Some(message),
                Channel::State => self.state = Some(message),
            }
            self.answered(io, channel);
            return Ok(());
        }
    }
}

/// Why the exchange failed. It never says what the charger or the PIN said.
fn refused(error: jpake::Error) -> String {
    match error {
        jpake::Error::Incomplete => "The charger's answer stopped short.".to_string(),
        jpake::Error::Invalid(why) => {
            format!("This does not look like the charger it says it is: {why}.")
        }
    }
}

fn push_bounded(buffer: &mut Vec<u8>, bytes: &[u8]) -> Result<(), String> {
    if buffer.len() + bytes.len() > MAX_MESSAGE {
        return Err("The charger's answer is longer than any it should give.".to_string());
    }
    buffer.extend_from_slice(bytes);
    Ok(())
}

/// The record layer: `hex(nonce || tag || ciphertext)`.
fn seal(cipher: &AesGcm<Aes256, U4>, nonce: [u8; 4], plain: &[u8]) -> Result<Vec<u8>, String> {
    let mut text = plain.to_vec();
    let tag = cipher
        .encrypt_inout_detached(&Nonce::<U4>::from(nonce), b"", text.as_mut_slice().into())
        .map_err(|_| "The command could not be encrypted.".to_string())?;
    let digits = b"0123456789abcdef";
    Ok(nonce
        .iter()
        .chain(tag.iter())
        .chain(text.iter())
        .flat_map(|b| [digits[usize::from(b >> 4)], digits[usize::from(b & 15)]])
        .collect())
}

impl Protocol for Easee {
    fn service(&self) -> &'static str {
        SERVICE
    }

    fn open(&mut self, io: &mut Io) -> Result<(), String> {
        for characteristic in [HELLO, COMMAND, CONFIG, STATE] {
            io.subscribe(characteristic);
        }
        io.raw(HELLO, self.party.round_one().map_err(refused)?);
        io.wait(HANDSHAKE_MS);
        Ok(())
    }

    fn on_read(&mut self, _: &mut Io, _: &str, _: &[u8]) -> Result<(), String> {
        Ok(())
    }

    fn on_notify(&mut self, io: &mut Io, characteristic: &str, bytes: &[u8]) -> Result<(), String> {
        match characteristic {
            HELLO => self.on_hello(io, bytes),
            COMMAND => self.on_reply(io, bytes),
            CONFIG => self.on_frame(io, Channel::Config, bytes),
            STATE => self.on_frame(io, Channel::State, bytes),
            _ => Ok(()),
        }
    }

    fn on_timeout(&mut self, io: &mut Io) -> Result<(), String> {
        match self.stage {
            Stage::Hello | Stage::Agreeing => {
                return Err("The charger did not answer. Close the Easee app, hold the \
                            charger's touch button for 5 seconds, and connect again."
                    .to_string())
            }
            Stage::Opening => {
                return Err(
                    "The charger did not accept the PIN or the serial number. Check \
                            both against its label."
                        .to_string(),
                )
            }
            Stage::Idle => {}
            Stage::Refreshing => self.done(io, Ok(())),
            Stage::Limits(_) => self.done(
                io,
                Err("The charger did not say what it allows, so no current was set.".to_string()),
            ),
            Stage::Reply(_) => self.done(
                io,
                Err(
                    "The charger has not answered, so it may or may not have done this."
                        .to_string(),
                ),
            ),
            Stage::Confirm(..) => self.done(
                io,
                Err("The charger took the command, but has not confirmed it.".to_string()),
            ),
            Stage::Settle(order, asked) => {
                self.stage = Stage::Confirm(order, asked + 1);
                self.poll(io, order.channel());
            }
        }
        Ok(())
    }

    fn check(&self, body: &[u8]) -> Result<(), String> {
        Order::read(body).map(|_| ())
    }

    fn is_stop(&self, body: &[u8]) -> bool {
        Order::read(body).is_ok_and(Order::is_stop)
    }

    fn begin(&mut self, io: &mut Io, body: &[u8]) -> Result<(), String> {
        let order = Order::read(body)?;
        if order.id == CURRENT && !order.is_stop() {
            self.stage = Stage::Limits(order);
            self.poll(io, Channel::Config);
        } else {
            self.send(io, order);
        }
        Ok(())
    }

    fn refresh(&mut self, io: &mut Io) -> Result<(), String> {
        self.stage = Stage::Refreshing;
        self.poll(io, Channel::Config);
        Ok(())
    }

    fn abandon(&mut self) {
        self.stage = Stage::Idle;
        self.asked = None;
    }

    fn refresh_after(&self) -> Option<u32> {
        Some(REFRESH_MS)
    }

    fn seal(&mut self, _: &str, plain: &[u8]) -> Result<Vec<u8>, String> {
        let cipher = self.cipher.as_ref().ok_or("The session is not open yet.")?;
        // Random, and never twice under one key: with four bytes chance alone
        // would repeat one within a long session.
        for _ in 0..64 {
            let nonce = random()?;
            if self.nonces.insert(nonce) {
                return seal(cipher, nonce, plain);
            }
        }
        Err("This session has run its course. Connect again.".to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::super::testing::{body, held, outcome, run, spec, state, Peer};
    use super::super::{unhex, Session};
    use super::*;

    const FILE: &str = "easee-charge-max.yaml";
    const PIN: &str = "1234";

    fn details() -> serde_yaml::Value {
        spec(FILE).extensions["protocol_details"].clone()
    }

    fn open(cipher: &AesGcm<Aes256, U4>, wire: &[u8]) -> Option<Vec<u8>> {
        let frame = unhex(std::str::from_utf8(wire).ok()?)?;
        let (nonce, rest) = frame.split_at_checked(4)?;
        let (tag, text) = rest.split_at_checked(16)?;
        let mut plain = text.to_vec();
        cipher
            .decrypt_inout_detached(
                &Nonce::<U4>::try_from(nonce).ok()?,
                b"",
                plain.as_mut_slice().into(),
                tag.try_into().ok()?,
            )
            .ok()?;
        Some(plain)
    }

    /// The charger's commands as the session binds them.
    fn bound() -> IndexMap<String, Command> {
        let mut spec = spec(FILE);
        characteristic_mut(&mut spec, COMMAND)
            .and_then(|c| c.commands.take())
            .unwrap()
    }

    #[test]
    fn zero_amps_is_the_one_stop_sent_without_the_question() {
        let commands = bound();
        let current = commands["set_dynamic_charger_current"].ask_first.clone();
        assert_eq!(current.unwrap().stop_when, [("amperes".to_string(), 0.0)]);
        let enable = commands["set_charger_enabled"].ask_first.clone();
        assert!(enable.unwrap().stop_when.is_empty());
    }

    #[test]
    fn a_command_the_spec_marks_advanced_stays_advanced() {
        let path = format!(
            "{}/../vendor/protocol-specs/device-specs/devices/{FILE}",
            env!("CARGO_MANIFEST_DIR")
        );
        let yaml = std::fs::read_to_string(path).unwrap().replacen(
            "  set_led_brightness:\n",
            "  set_led_brightness:\n    advanced: true\n    advanced_reason: \"Why.\"\n",
            1,
        );
        let mut spec = crate::spec::parser::parse_device_spec(&yaml).unwrap();
        let commands = characteristic_mut(&mut spec, COMMAND)
            .and_then(|c| c.commands.take())
            .unwrap();
        let led = &commands["set_led_brightness"];
        assert!(led.advanced);
        assert_eq!(led.advanced_reason.as_deref(), Some("Why."));
        assert!(!commands["set_bt_always"].advanced);
    }

    #[test]
    fn a_record_is_the_reference_record() {
        let v = details()["record_layer"]["reference_vector"].clone();
        let key: [u8; 32] = unhex(v["key_hex"].as_str().unwrap())
            .unwrap()
            .try_into()
            .unwrap();
        let cipher = AesGcm::new(&key.into());
        let wire = v["binary_frame_hex"].as_str().unwrap();
        let nonce = unhex(&wire[..8]).unwrap().try_into().unwrap();
        let plain = v["plaintext"].as_str().unwrap().as_bytes();
        assert_eq!(seal(&cipher, nonce, plain).unwrap(), wire.as_bytes());
        assert_eq!(open(&cipher, wire.as_bytes()).unwrap(), plain);
    }

    /// A charger: the other side of the exchange, and enough of its memory to
    /// answer questions about.
    struct Charger {
        party: Party,
        cipher: Option<AesGcm<Aes256, U4>>,
        /// Protobuf varint fields, as `Config` and `State` hold them.
        config: IndexMap<u8, u8>,
        state: IndexMap<u8, u8>,
        /// What it was sent, opened.
        heard: Vec<String>,
        refuses: bool,
        deaf_to_commands: bool,
        obeys: bool,
        /// The most bytes one notification carries.
        mtu: usize,
    }

    impl Charger {
        fn new(pin: &str) -> Self {
            Self {
                party: Party::new(Role::Server, pin.as_bytes()).unwrap(),
                cipher: None,
                config: [(1, 1), (2, 32), (8, 25), (9, 20), (13, 75), (20, 1)].into(),
                state: [(2, 32), (11, 10), (12, 3)].into(),
                heard: Vec::new(),
                refuses: false,
                deaf_to_commands: false,
                obeys: true,
                mtu: 200,
            }
        }

        fn frame(kind: u8, fields: &IndexMap<u8, u8>) -> Vec<u8> {
            let mut body = Vec::new();
            for (field, value) in fields {
                super::super::protobuf::push_varint(&mut body, u64::from(*field) << 3);
                super::super::protobuf::push_varint(&mut body, u64::from(*value));
            }
            let mut out = vec![0, kind, 1, 1, 0, body.len() as u8 + 6];
            out.extend(body);
            out
        }

        fn commands(&self) -> Vec<&String> {
            self.heard.iter().filter(|h| h.contains("Id")).collect()
        }
    }

    impl Peer for Charger {
        fn on_write(&mut self, to: &str, bytes: &[u8]) -> Vec<(&'static str, Vec<u8>)> {
            let (from, reply) = if to == HELLO {
                let reply = if bytes.len() > 200 {
                    self.party.read_round_one(bytes).unwrap();
                    self.party.round_one().unwrap()
                } else {
                    let key = self.party.read_round_two(bytes).unwrap();
                    self.cipher = Some(AesGcm::new(&key.into()));
                    self.party.round_two().unwrap()
                };
                (HELLO, reply)
            } else {
                // A charger with another key has nothing to say to this.
                let Some(plain) = open(self.cipher.as_ref().unwrap(), bytes) else {
                    return Vec::new();
                };
                let text = String::from_utf8(plain).unwrap();
                self.heard.push(text.clone());
                if to == CONFIG {
                    (CONFIG, Self::frame(0x40, &self.config))
                } else if to == STATE {
                    (STATE, Self::frame(0x41, &self.state))
                } else {
                    if self.deaf_to_commands {
                        return Vec::new();
                    }
                    let json: serde_json::Value = serde_json::from_str(&text).unwrap();
                    let id = json["Id"].as_u64().unwrap();
                    if self.refuses {
                        let no = format!(r#"{{"id":{id},"code":0,"Comment":"not now"}}"#);
                        return vec![(COMMAND, no.into_bytes())];
                    }
                    if self.obeys {
                        let value = json["Arguments"][0]["Value"].as_str().unwrap();
                        let number = match value {
                            "true" => 1,
                            "false" => 0,
                            other => other.parse().unwrap(),
                        };
                        let (memory, field) = match id {
                            29 => (&mut self.config, 1),
                            40 => (&mut self.config, 13),
                            96 => (&mut self.config, 20),
                            48 => (&mut self.state, 11),
                            _ => panic!("sent {text}"),
                        };
                        // Protobuf leaves a zero out.
                        memory.shift_remove(&field);
                        if number != 0 {
                            memory.insert(field, number);
                        }
                    }
                    let yes = format!(r#"{{"id":{id},"code":1,"res":{{"nws":3}}}}"#);
                    (COMMAND, yes.into_bytes())
                }
            };
            reply
                .chunks(self.mtu)
                .map(|part| (from, part.to_vec()))
                .collect()
        }
    }

    fn session() -> Session {
        Session::new(
            Handler::Easee,
            &held(&[("pin", PIN), ("serial", "EMX00000")]),
            "",
            0,
        )
        .unwrap()
    }

    fn connected() -> (Session, Charger) {
        let (mut session, mut charger) = (session(), Charger::new(PIN));
        run(&mut session, &mut charger, 0);
        assert!(session.is_ready());
        charger.heard.clear();
        (session, charger)
    }

    fn send(session: &mut Session, charger: &mut Charger, order: [u8; 2]) -> Option<String> {
        session.submit(&body(Handler::Easee, &order)).unwrap();
        run(session, charger, 6);
        outcome(session)
    }

    #[test]
    fn opens_and_reads_the_charger() {
        for mtu in [20, 200, 512] {
            let (mut session, mut charger) = (session(), Charger::new(PIN));
            charger.mtu = mtu;
            run(&mut session, &mut charger, 0);
            assert!(session.is_ready(), "{mtu}");
            let state = state(&mut session, &spec(FILE));
            assert_eq!(state["enabled"], 1.0);
            assert_eq!(state["current_limit"], 10.0);
            assert_eq!(state["op_mode"], 3.0);
            assert_eq!(state["led"], 75.0);
            // Left out and meaning zero, against left out and unknown.
            assert_eq!(state["current_l1"], 0.0);
            assert!(!state.contains_key("voltage_l1"));
            assert_eq!(charger.heard[0], r#"{"uid":1,"sn":"EMX00000"}"#);
            assert_eq!(charger.heard[1], r#"{"uid":2,"sn":"EMX00000"}"#);
        }
    }

    #[test]
    fn a_wrong_pin_never_opens() {
        let (mut session, mut charger) = (session(), Charger::new("9999"));
        run(&mut session, &mut charger, 1);
        assert!(!session.is_ready());
        let super::super::Step::Failed { message } = session.next_step() else {
            panic!("still going");
        };
        assert!(message.contains("PIN") && !message.contains(PIN));
        assert!(charger.heard.is_empty());
    }

    #[test]
    fn a_charger_that_cannot_prove_itself_ends_it() {
        struct Parrot;
        impl Peer for Parrot {
            fn on_write(&mut self, _: &str, bytes: &[u8]) -> Vec<(&'static str, Vec<u8>)> {
                vec![(HELLO, bytes.to_vec())]
            }
        }
        let mut session = session();
        run(&mut session, &mut Parrot, 0);
        assert!(matches!(
            session.next_step(),
            super::super::Step::Failed { .. }
        ));
    }

    #[test]
    fn a_flood_during_the_handshake_ends_it() {
        let mut session = session();
        while !matches!(session.next_step(), super::super::Step::Wait { .. }) {}
        let mut start = vec![65, 4];
        start.extend([1; 8_000]);
        for part in start.chunks(500) {
            session.on_notify(HELLO, part);
        }
        assert!(matches!(
            session.next_step(),
            super::super::Step::Failed { .. }
        ));
    }

    #[test]
    fn current_is_kept_to_what_the_installation_allows() {
        let (mut session, mut charger) = connected();
        // 20 A is the smaller of its two phases.
        let refused = send(&mut session, &mut charger, [CURRENT, 21]).unwrap();
        assert!(refused.contains("20 A"), "{refused}");
        assert!(charger.commands().is_empty());

        assert_eq!(send(&mut session, &mut charger, [CURRENT, 20]), None);
        assert_eq!(
            charger.commands(),
            [r#"{"Id":48,"Arguments":[{"Id":1,"Value":"20"}]}"#]
        );
        assert_eq!(charger.state[&11], 20);
    }

    #[test]
    fn every_limit_counts_and_a_missing_one_refuses() {
        type Change = fn(&mut Charger);
        let cases: [(Change, &str); 7] = [
            (|c| _ = c.config.insert(2, 13), "13 A"),
            (|c| _ = c.config.insert(10, 12), "12 A"),
            (|c| _ = c.state.insert(2, 11), "11 A"),
            (|c| _ = c.state.insert(15, 9), "9 A"),
            (|c| _ = c.config.shift_remove(&2), "0 A"),
            (|c| c.config.retain(|f, _| !(8..=10).contains(f)), "circuit"),
            (|c| _ = c.state.shift_remove(&2), "cable"),
        ];
        for (change, says) in cases {
            let (mut session, mut charger) = connected();
            change(&mut charger);
            let refused = send(&mut session, &mut charger, [CURRENT, 16]).unwrap();
            assert!(refused.contains(says), "{refused} / {says}");
            assert!(charger.commands().is_empty(), "{says}");
        }
    }

    #[test]
    fn off_and_zero_are_sent_before_anything_is_asked() {
        for (order, field) in [([ENABLE, 0], 1), ([CURRENT, 0], 11)] {
            let (mut session, mut charger) = connected();
            assert_eq!(send(&mut session, &mut charger, order), None);
            assert!(charger.heard[0].contains("Id"), "{:?}", charger.heard);
            assert!(!charger.config.contains_key(&field) || !charger.state.contains_key(&field));
        }
    }

    #[test]
    fn a_stop_overtakes_a_start_that_is_still_asking() {
        let (mut session, mut charger) = connected();
        session
            .submit(&body(Handler::Easee, &[CURRENT, 16]))
            .unwrap();
        session.submit(&body(Handler::Easee, &[LED, 5])).unwrap();
        // The start has asked for its limits and has no answer yet.
        assert!(matches!(
            session.next_step(),
            super::super::Step::Write { .. }
        ));
        session.submit(&body(Handler::Easee, &[ENABLE, 0])).unwrap();
        run(&mut session, &mut charger, 3);
        let outcomes = session.outcomes();
        assert!(outcomes[0].error.is_some() && outcomes[1].error.is_some());
        assert_eq!((outcomes[2].job, &outcomes[2].error), (3, &None));
        assert_eq!(charger.commands().len(), 1);
        assert!(charger.commands()[0].contains("false"));
    }

    #[test]
    fn success_is_what_the_charger_reports_afterwards() {
        let (mut session, mut charger) = connected();
        assert_eq!(send(&mut session, &mut charger, [LED, 30]), None);
        assert_eq!(send(&mut session, &mut charger, [BLUETOOTH, ALWAYS]), None);
        assert_eq!(send(&mut session, &mut charger, [ENABLE, 1]), None);

        charger.obeys = false;
        let error = send(&mut session, &mut charger, [ENABLE, 0]).unwrap();
        assert!(error.contains("old setting"), "{error}");

        charger.refuses = true;
        let error = send(&mut session, &mut charger, [LED, 1]).unwrap();
        assert!(error.contains("not now"), "{error}");

        charger.deaf_to_commands = true;
        session.submit(&body(Handler::Easee, &[LED, 2])).unwrap();
        run(&mut session, &mut charger, 1);
        assert!(outcome(&mut session).unwrap().contains("may or may not"));
        assert!(session.is_ready());
    }

    #[test]
    fn nothing_outside_the_spec_s_list_can_be_sent() {
        let (mut session, _) = connected();
        for order in [
            &[1u8, 0][..],
            &[16, 1],
            &[97, 1],
            &[22, 32],
            &[30, 1],
            &[CURRENT, 41],
            &[LED, 101],
            &[BLUETOOTH, 2],
            &[ENABLE, 2],
            &[ENABLE],
            &[],
            &[ENABLE, 1, 1],
        ] {
            assert!(
                session.submit(&body(Handler::Easee, order)).is_err(),
                "{order:?}"
            );
        }
        assert!(session.submit(&[ENABLE, 1]).is_err());
        assert!(session.submit(&body(Handler::Bhyve, &[ENABLE, 1])).is_err());
    }

    #[test]
    fn malformed_state_changes_nothing() {
        let (mut session, _) = connected();
        session.states();
        session
            .submit(&body(Handler::Easee, &[CURRENT, 16]))
            .unwrap();
        session.next_step();
        for bad in [
            &[0u8, 0x40, 1, 1, 0, 5][..],
            &[0, 0x40, 1, 1, 0xFF, 0xFF],
            &[0, 0x42, 1, 1, 0, 8, 0x08, 1],
            &[0, 0x40, 1, 1, 0, 7, 0x08],
            &[9, 9, 9, 9, 9, 9, 9, 9],
        ] {
            session.on_notify(CONFIG, bad);
        }
        assert!(session.states().is_empty() && session.outcomes().is_empty());
        assert!(session.is_ready());
    }

    #[test]
    fn the_spec_s_own_frames_read_as_it_says() {
        let vectors = details()["telemetry"]["vectors"].clone();
        let read = |name: &str| {
            let hex: String = vectors[name]["hex"].as_str().unwrap().replace(' ', "");
            Message::parse(&unhex(&hex).unwrap()[6..]).unwrap()
        };
        assert_eq!(zeroed(&read("dynamic_current_state"), 11), 32.0);
        assert_eq!(read("config_phase_led").number(13), Some(75.0));
    }

    #[test]
    fn bad_credentials_say_which() {
        let make = |pin: &str, serial: &str| {
            Session::new(
                Handler::Easee,
                &held(&[("pin", pin), ("serial", serial)]),
                "",
                0,
            )
            .err()
            .unwrap_or_default()
        };
        assert!(make("", "EMX1").contains("PIN"));
        assert!(make("1234", "").contains("serial"));
        assert!(make("1234", "E\",\"x\":\"").contains("serial"));
        assert_eq!(make(" 1234 ", " EMX1 "), "");
    }
}
