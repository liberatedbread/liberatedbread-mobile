// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Bluetooth devices that only answer inside a session their owner's
//! credentials open: Easee chargers ([`easee`]), Orbit B-hyve hose timers
//! ([`bhyve`]) and Cync lights ([`telink`]).
//!
//! # How it fits together
//!
//! ```text
//! card → encode_command → marked body → SessionBleService → Session → radio
//! card ← decode_value   ← state body  ←        (Dart)     ← Session ← radio
//! ```
//!
//! * [`bind_handler`] gives the spec's command characteristic a `framing` that
//!   puts [`marker`] before every body, and its state characteristic a
//!   `format` this module defines, so the generic encoder, decoder and cards
//!   need no idea of any of this.
//! * [`Session`] is the whole protocol, with no radio in it: it says what to
//!   do next ([`Session::next_step`]) and is told what came of it. Dart moves
//!   the bytes. Keys and counters stay here.
//! * A body is checked against what its protocol allows before it is sealed,
//!   so nothing outside a spec's own controls can be sent, whoever asks.
//!
//! None of it has been run against a device.

use std::collections::{HashMap, VecDeque};

use crate::codec::types::{decode_field, DecodedValues, BLE_SESSION_SCHEME};
use crate::spec::types::{Characteristic, Command, DeviceSpec, Entity, FormatField, ValueType};

pub mod bhyve;
pub mod easee;
pub mod jpake;
mod protobuf;
// Telink's login and packet format are the vendor's own construction over
// AES, which the iOS export filing says the app does not contain:
// docs/APP_STORE_SUBMISSION.md, Step 6.
#[cfg(not(target_os = "ios"))]
pub mod telink;

/// Which protocol a session speaks. The number is the body marker's last byte.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Handler {
    Easee = 1,
    Bhyve = 2,
    #[cfg(not(target_os = "ios"))]
    Telink = 3,
}

impl Handler {
    fn from_name(name: &str) -> Option<Self> {
        match name {
            easee::HANDLER => Some(Self::Easee),
            bhyve::HANDLER => Some(Self::Bhyve),
            #[cfg(not(target_os = "ios"))]
            telink::HANDLER => Some(Self::Telink),
            _ => None,
        }
    }

    /// The session `spec`'s device needs, if this build has it.
    pub fn of(spec: &DeviceSpec) -> Option<Self> {
        Self::from_name(spec.protocol_handler.as_deref()?)
    }

    fn from_marker(bytes: &[u8]) -> Option<Self> {
        Self::from_id(*bytes.strip_prefix(&MARK)?.first()?)
    }

    /// The handler numbered `id`, if this build has it.
    pub fn from_id(id: u8) -> Option<Self> {
        [
            Self::Easee,
            Self::Bhyve,
            #[cfg(not(target_os = "ios"))]
            Self::Telink,
        ]
        .into_iter()
        .find(|h| *h as u8 == id)
    }
}

const MARK: [u8; 4] = *b"LBS1";
const MARKER: usize = MARK.len() + 1;

/// What goes before a body on its way to [`Session`], and before the state it
/// gives back. A body that reached a radio with this on it means nothing to
/// any device.
fn marker(handler: Handler) -> [u8; MARKER] {
    let mut out = [handler as u8; MARKER];
    out[..MARK.len()].copy_from_slice(&MARK);
    out
}

/// Whether `bytes` are for a session, rather than for the radio.
pub fn is_session_body(bytes: &[u8]) -> bool {
    Handler::from_marker(bytes).is_some()
}

/// The framing scheme's one fragment: the marked body.
pub fn fragment_packet(request: super::image_upload::FragmentRequest<'_>) -> Vec<Vec<u8>> {
    let mut out = MARK.to_vec();
    out.push(request.tag);
    out.extend_from_slice(request.packet);
    vec![out]
}

// ── Binding a spec ──────────────────────────────────────────────────────────

/// Adopt a spec whose session this module speaks.
pub fn bind_handler(spec: &mut DeviceSpec) {
    let bound = match Handler::of(spec) {
        Some(Handler::Easee) => easee::bind(spec),
        Some(Handler::Bhyve) => bhyve::bind(spec),
        #[cfg(not(target_os = "ios"))]
        Some(Handler::Telink) => telink::bind(spec),
        None => return,
    };
    if bound.is_none() {
        // The spec no longer says what this module knows: leave it as a
        // description.
        return;
    }
    // Steps for a client that has the keys, which the session is.
    spec.initialization.clear();
    spec.device.integration = Some("supported".to_string());
}

fn characteristic_mut<'a>(spec: &'a mut DeviceSpec, uuid: &str) -> Option<&'a mut Characteristic> {
    spec.services
        .iter_mut()
        .flat_map(|s| s.characteristics.iter_mut())
        .find(|c| c.uuid.eq_ignore_ascii_case(uuid))
}

/// Have a characteristic's commands go to the session.
fn take_commands(characteristic: &mut Characteristic, handler: Handler) {
    let mut framing = serde_yaml::Mapping::new();
    framing.insert("scheme".into(), BLE_SESSION_SCHEME.into());
    framing.insert("channel_tag".into(), (handler as u8 as u64).into());
    characteristic.framing = Some(framing.into());
    characteristic.encryption = None;
}

fn command_mut<'a>(characteristic: &'a mut Characteristic, name: &str) -> Option<&'a mut Command> {
    characteristic.commands.as_mut()?.get_mut(name)
}

fn text(value: &str) -> serde_yaml::Value {
    serde_yaml::Value::String(value.to_string())
}

/// Read `entity`'s state from a field of the session's state.
fn bind_state(entity: &mut Entity, characteristic: &str, role: &str, field: &str) {
    entity.state_characteristic = Some(characteristic.to_string());
    entity.state_mapping.insert(role.to_string(), text(field));
}

/// A reading the spec describes but could not bind.
fn reading(name: &str, class: Option<&str>, characteristic: &str, field: &str) -> Option<Entity> {
    let mut entity: Entity = serde_yaml::from_str("{name: x, platform: sensor}").ok()?;
    entity.name = name.to_string();
    entity.device_class = class.map(str::to_string);
    bind_state(&mut entity, characteristic, "value", field);
    Some(entity)
}

// ── State ───────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    Byte,
    Float,
}

/// One value in a session's state. On the wire between Rust and Rust it is a
/// byte that says whether the value is known, then the value.
#[derive(Debug, Clone, Copy)]
struct StateField {
    name: &'static str,
    kind: Kind,
    unit: Option<&'static str>,
}

const fn byte(name: &'static str) -> StateField {
    StateField {
        name,
        kind: Kind::Byte,
        unit: None,
    }
}

const fn float(name: &'static str, unit: &'static str) -> StateField {
    StateField {
        name,
        kind: Kind::Float,
        unit: Some(unit),
    }
}

/// The `format` that reads `fields`, with the spec's code tables on the ones
/// that have one.
fn state_format(
    fields: &[StateField],
    tables: &[(&str, indexmap::IndexMap<String, String>)],
) -> Vec<FormatField> {
    let mut offset = MARKER;
    fields
        .iter()
        .map(|field| {
            let (length, field_type) = match field.kind {
                Kind::Byte => (1, ValueType::Uint8),
                Kind::Float => (4, ValueType::Float32),
            };
            let at = offset + 1;
            offset = at + length;
            FormatField {
                offset: at,
                length,
                name: field.name.to_string(),
                field_type,
                unit: field.unit.map(str::to_string),
                values: tables
                    .iter()
                    .find(|(name, _)| *name == field.name)
                    .map(|(_, table)| table.clone()),
                ..FormatField::default()
            }
        })
        .collect()
}

fn encode_state(handler: Handler, fields: &[(StateField, Option<f64>)]) -> Vec<u8> {
    let mut out = marker(handler).to_vec();
    for (field, value) in fields {
        out.push(u8::from(value.is_some()));
        let value = value.unwrap_or(0.0);
        match field.kind {
            Kind::Byte => out.push(value as u8),
            Kind::Float => out.extend((value as f32).to_le_bytes()),
        }
    }
    out
}

/// Decode what [`Session`] reports. `None` when `spec` has no session; no
/// values at all for bytes that came from the radio, which are sealed or are
/// another protocol's.
pub fn decode_state(
    spec: &DeviceSpec,
    format: &[FormatField],
    bytes: &[u8],
) -> Option<DecodedValues> {
    let handler = Handler::of(spec)?;
    let mut decoded = DecodedValues::new();
    if Handler::from_marker(bytes) != Some(handler) {
        return Some(decoded);
    }
    for field in format {
        let known = field.offset.checked_sub(1).and_then(|at| bytes.get(at));
        if known == Some(&1) {
            if let Ok(value) = decode_field(bytes, field) {
                decoded.insert(field.name.clone(), value);
            }
        }
    }
    Some(decoded)
}

/// A `values:` table out of the free part of a spec.
fn code_table(value: Option<&serde_yaml::Value>) -> indexmap::IndexMap<String, String> {
    let Some(map) = value.and_then(|v| v.as_mapping()) else {
        return indexmap::IndexMap::new();
    };
    map.iter()
        .filter_map(|(code, name)| {
            let code = code
                .as_str()
                .map(str::to_string)
                .or_else(|| Some(code.as_u64()?.to_string()))?;
            Some((code, name.as_str()?.to_string()))
        })
        .collect()
}

/// Where each session's state is read, as (service, characteristic).
pub const STATE_CHANNELS: &[(&str, &str)] = &[
    (easee::SERVICE, easee::STATE),
    (bhyve::SERVICE, bhyve::REPLY),
    #[cfg(not(target_os = "ios"))]
    (telink::SERVICE, telink::STATUS),
];

// ── Credentials ─────────────────────────────────────────────────────────────

/// What a person must hold for this device, and where they find it.
#[derive(Debug, PartialEq, Eq)]
pub struct Credential {
    pub name: &'static str,
    pub description: &'static str,
}

/// How far a device's credentials are from opening its session.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Setup {
    /// These have still to be given.
    Missing(Vec<&'static Credential>),
    /// One that was given cannot be right, and why, for whoever typed it.
    Invalid(String),
    /// All there. The spec's variant they say this device is, if it has any.
    Ready { variant: Option<String> },
}

/// Where the setup's variant is kept beside the credentials it came from.
/// Whoever opens the session later has no spec to work it out from again.
pub const VARIANT: &str = "session_variant";

/// Look at what is held for `spec`'s device. `None` when it needs no session.
pub fn setup(
    spec: &DeviceSpec,
    held: &HashMap<String, String>,
    device_id: &str,
) -> Option<(Handler, Setup)> {
    let handler = Handler::of(spec)?;
    let all = match handler {
        Handler::Easee => easee::CREDENTIALS,
        Handler::Bhyve => bhyve::CREDENTIALS,
        #[cfg(not(target_os = "ios"))]
        Handler::Telink => telink::CREDENTIALS,
    };
    let wanted = |name: &str| match handler {
        Handler::Easee => true,
        Handler::Bhyve => bhyve::wants(name, held),
        #[cfg(not(target_os = "ios"))]
        Handler::Telink => telink::wants(name, device_id),
    };
    let missing: Vec<_> = all
        .iter()
        .filter(|c| credential(held, c.name).is_empty() && wanted(c.name))
        .collect();
    if !missing.is_empty() {
        return Some((handler, Setup::Missing(missing)));
    }
    let variant = match handler {
        Handler::Easee => Ok(None),
        Handler::Bhyve => bhyve::variant(held).map(Some),
        #[cfg(not(target_os = "ios"))]
        Handler::Telink => telink::variant(spec, held).map(Some),
    };
    let ready =
        variant.and_then(|variant| open_protocol(handler, held, device_id, 0).map(|_| variant));
    Some((
        handler,
        match ready {
            Ok(variant) => Setup::Ready {
                variant: variant.map(str::to_string),
            },
            Err(why) => Setup::Invalid(why),
        },
    ))
}

fn credential<'a>(held: &'a HashMap<String, String>, name: &str) -> &'a str {
    held.get(name).map(|v| v.trim()).unwrap_or_default()
}

/// A 16-bit id as a person would copy it: decimal, or hex after `0x`.
fn number(text: &str) -> Option<u16> {
    match text.strip_prefix("0x").or_else(|| text.strip_prefix("0X")) {
        Some(hex) => u16::from_str_radix(hex, 16).ok(),
        None => text.parse().ok(),
    }
}

fn unhex(text: &str) -> Option<Vec<u8>> {
    if !text.len().is_multiple_of(2) || !text.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    (0..text.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&text[i..i + 2], 16).ok())
        .collect()
}

fn random<const N: usize>() -> Result<[u8; N], String> {
    let mut bytes = [0; N];
    getrandom::fill(&mut bytes).map_err(|_| "This phone gave no random numbers.".to_string())?;
    Ok(bytes)
}

// ── The session ─────────────────────────────────────────────────────────────

/// What to do next. Characteristics are all on [`Session::service`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Step {
    Subscribe {
        characteristic: &'static str,
    },
    /// Read, and give the bytes to [`Session::on_read`].
    Read {
        characteristic: &'static str,
    },
    Write {
        characteristic: &'static str,
        bytes: Vec<u8>,
    },
    Sleep {
        ms: u32,
    },
    /// Nothing until something arrives. If `ms` pass first, counted from when
    /// this `id` was first seen, call [`Session::on_timeout`].
    Wait {
        id: u32,
        ms: u32,
    },
    /// Nothing until something arrives.
    Idle,
    /// The session is over; a new one has to be opened.
    Failed {
        message: String,
    },
}

/// How a body [`Session::submit`] took turned out.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Outcome {
    pub job: u32,
    /// Why it did not happen, or may not have.
    pub error: Option<String>,
}

/// A state for the subscribers of `characteristic`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StateUpdate {
    pub characteristic: &'static str,
    pub value: Vec<u8>,
}

enum Action {
    Subscribe(&'static str),
    Read(&'static str),
    /// Bytes as they are: a handshake.
    Raw(&'static str, Vec<u8>),
    /// Sealed when its turn comes and not before, so that one that is dropped
    /// uses up no counter the device goes by.
    Sealed(&'static str, Vec<u8>),
    Sleep(u32),
}

/// What a protocol asks of the engine.
#[derive(Default)]
struct Io {
    actions: VecDeque<Action>,
    wait: Option<(u32, u32)>,
    waits: u32,
    ready: bool,
    finished: Option<Result<(), String>>,
    states: Vec<StateUpdate>,
}

impl Io {
    fn subscribe(&mut self, characteristic: &'static str) {
        self.actions.push_back(Action::Subscribe(characteristic));
    }

    fn read(&mut self, characteristic: &'static str) {
        self.actions.push_back(Action::Read(characteristic));
    }

    fn raw(&mut self, characteristic: &'static str, bytes: Vec<u8>) {
        self.actions.push_back(Action::Raw(characteristic, bytes));
    }

    fn seal(&mut self, characteristic: &'static str, plain: Vec<u8>) {
        self.actions
            .push_back(Action::Sealed(characteristic, plain));
    }

    fn sleep(&mut self, ms: u32) {
        self.actions.push_back(Action::Sleep(ms));
    }

    /// Expect something within `ms` of the last action.
    fn wait(&mut self, ms: u32) {
        self.waits += 1;
        self.wait = Some((self.waits, ms));
    }

    /// The handshake is done.
    fn ready(&mut self) {
        self.ready = true;
        self.wait = None;
    }

    /// The job in hand is done.
    fn finish(&mut self, result: Result<(), String>) {
        self.finished = Some(result);
        self.wait = None;
    }
}

/// One vendor's protocol. An `Err` from any of these ends the session.
trait Protocol: Send {
    fn service(&self) -> &'static str;

    /// Begin the handshake; it ends with [`Io::ready`].
    fn open(&mut self, io: &mut Io) -> Result<(), String>;
    fn on_read(&mut self, io: &mut Io, characteristic: &str, bytes: &[u8]) -> Result<(), String>;
    fn on_notify(&mut self, io: &mut Io, characteristic: &str, bytes: &[u8]) -> Result<(), String>;
    /// The wait last asked for ran out.
    fn on_timeout(&mut self, io: &mut Io) -> Result<(), String>;

    /// Whether `body` is one this session may send.
    fn check(&self, body: &[u8]) -> Result<(), String>;
    /// Whether `body` turns something off, and so goes before all else.
    fn is_stop(&self, body: &[u8]) -> bool;
    /// Do `body`, which [`Self::check`] passed; it ends with [`Io::finish`].
    fn begin(&mut self, io: &mut Io, body: &[u8]) -> Result<(), String>;
    /// Read the state again; ends with [`Io::finish`] too.
    fn refresh(&mut self, io: &mut Io) -> Result<(), String>;
    /// Forget the job in hand: another is about to begin.
    fn abandon(&mut self);
    /// How long to sit idle before the state is worth another look.
    fn refresh_after(&self) -> Option<u32>;

    fn seal(&mut self, characteristic: &str, plain: &[u8]) -> Result<Vec<u8>, String>;
}

fn open_protocol(
    handler: Handler,
    held: &HashMap<String, String>,
    device_id: &str,
    utc_offset_minutes: i16,
) -> Result<Box<dyn Protocol>, String> {
    // Only a protocol that iOS builds leave out wants the address.
    let _ = device_id;
    Ok(match handler {
        Handler::Easee => Box::new(easee::Easee::new(held)?),
        Handler::Bhyve => Box::new(bhyve::Bhyve::new(held, utc_offset_minutes)?),
        #[cfg(not(target_os = "ios"))]
        Handler::Telink => Box::new(telink::Telink::new(held, device_id)?),
    })
}

/// The job in hand. The engine's own, a refresh, has no number.
#[derive(Clone, Copy, PartialEq, Eq)]
struct Current {
    job: Option<u32>,
    stop: bool,
}

/// Jobs waiting for their turn. More than this is a runaway caller.
const MAX_QUEUE: usize = 32;
const REPLACED: &str = "Not sent, or not confirmed: it was stopped instead.";

/// One connection's session, from the handshake to the last command.
pub struct Session {
    handler: Handler,
    protocol: Box<dyn Protocol>,
    io: Io,
    queue: VecDeque<(u32, Vec<u8>)>,
    current: Option<Current>,
    jobs: u32,
    outcomes: Vec<Outcome>,
    failed: Option<String>,
}

impl Session {
    /// A session under what [`setup`] found complete. `device_id` is the
    /// device's address where the platform gives one.
    pub fn new(
        handler: Handler,
        held: &HashMap<String, String>,
        device_id: &str,
        utc_offset_minutes: i16,
    ) -> Result<Self, String> {
        let protocol = open_protocol(handler, held, device_id, utc_offset_minutes)?;
        Ok(Self::over(handler, protocol))
    }

    fn over(handler: Handler, protocol: Box<dyn Protocol>) -> Self {
        let mut session = Self {
            handler,
            protocol,
            io: Io::default(),
            queue: VecDeque::new(),
            current: None,
            jobs: 0,
            outcomes: Vec::new(),
            failed: None,
        };
        let opened = session.protocol.open(&mut session.io);
        session.settle(opened);
        session
    }

    pub fn service(&self) -> &'static str {
        self.protocol.service()
    }

    /// Whether the handshake is done and commands go out as they come.
    pub fn is_ready(&self) -> bool {
        self.io.ready && self.failed.is_none()
    }

    /// Take a marked body to send. The number names it in [`Self::outcomes`].
    pub fn submit(&mut self, marked: &[u8]) -> Result<u32, String> {
        if let Some(message) = &self.failed {
            return Err(message.clone());
        }
        if Handler::from_marker(marked) != Some(self.handler) {
            return Err("This command is not for this device.".to_string());
        }
        let body = &marked[MARKER..];
        self.protocol.check(body)?;
        self.jobs += 1;
        if self.protocol.is_stop(body) {
            for (job, _) in std::mem::take(&mut self.queue) {
                self.refuse(job);
            }
            // Another stop is let finish. Anything else gives way.
            if let Some(current) = self.current.filter(|c| !c.stop) {
                self.current = None;
                self.io.actions.clear();
                self.io.wait = None;
                self.io.finished = None;
                self.protocol.abandon();
                if let Some(job) = current.job {
                    self.refuse(job);
                }
            }
        } else if self.queue.len() >= MAX_QUEUE {
            return Err("The device is still busy with the last commands.".to_string());
        }
        self.queue.push_back((self.jobs, body.to_vec()));
        Ok(self.jobs)
    }

    fn refuse(&mut self, job: u32) {
        self.outcomes.push(Outcome {
            job,
            error: Some(REPLACED.to_string()),
        });
    }

    pub fn next_step(&mut self) -> Step {
        loop {
            if let Some(message) = &self.failed {
                return Step::Failed {
                    message: message.clone(),
                };
            }
            if let Some(action) = self.io.actions.pop_front() {
                match self.perform(action) {
                    Ok(step) => return step,
                    Err(message) => self.fail(message),
                }
                continue;
            }
            if self.io.ready && self.current.is_none() {
                if let Some((job, body)) = self.queue.pop_front() {
                    self.current = Some(Current {
                        job: Some(job),
                        stop: self.protocol.is_stop(&body),
                    });
                    self.io.wait = None;
                    let begun = self.protocol.begin(&mut self.io, &body);
                    self.settle(begun);
                    continue;
                }
                if self.io.wait.is_none() {
                    if let Some(ms) = self.protocol.refresh_after() {
                        self.io.wait(ms);
                    }
                }
            }
            return match self.io.wait {
                Some((id, ms)) => Step::Wait { id, ms },
                None => Step::Idle,
            };
        }
    }

    fn perform(&mut self, action: Action) -> Result<Step, String> {
        let (characteristic, bytes) = match action {
            Action::Subscribe(characteristic) => return Ok(Step::Subscribe { characteristic }),
            Action::Read(characteristic) => return Ok(Step::Read { characteristic }),
            Action::Sleep(ms) => return Ok(Step::Sleep { ms }),
            Action::Raw(characteristic, bytes) => (characteristic, bytes),
            Action::Sealed(characteristic, plain) => {
                (characteristic, self.protocol.seal(characteristic, &plain)?)
            }
        };
        Ok(Step::Write {
            characteristic,
            bytes,
        })
    }

    pub fn on_read(&mut self, characteristic: &str, bytes: &[u8]) {
        let result = self.protocol.on_read(&mut self.io, characteristic, bytes);
        self.settle(result);
    }

    pub fn on_notify(&mut self, characteristic: &str, bytes: &[u8]) {
        if self.failed.is_some() {
            return;
        }
        let result = self.protocol.on_notify(&mut self.io, characteristic, bytes);
        self.settle(result);
    }

    /// The wait numbered `id` ran out. One that is no longer waited for is
    /// ignored.
    pub fn on_timeout(&mut self, id: u32) {
        if self.failed.is_some() || self.io.wait.map(|w| w.0) != Some(id) {
            return;
        }
        self.io.wait = None;
        let result = if self.io.ready && self.current.is_none() {
            self.current = Some(Current {
                job: None,
                stop: false,
            });
            self.protocol.refresh(&mut self.io)
        } else {
            self.protocol.on_timeout(&mut self.io)
        };
        self.settle(result);
    }

    /// End the session: a step failed, or the link is gone.
    pub fn fail(&mut self, message: String) {
        if self.failed.is_some() {
            return;
        }
        let waiting = self.current.take().and_then(|c| c.job);
        let queued = std::mem::take(&mut self.queue);
        for job in waiting.into_iter().chain(queued.into_iter().map(|q| q.0)) {
            self.outcomes.push(Outcome {
                job,
                error: Some(message.clone()),
            });
        }
        self.io.actions.clear();
        self.io.wait = None;
        self.failed = Some(message);
    }

    fn settle(&mut self, result: Result<(), String>) {
        if let Err(message) = result {
            return self.fail(message);
        }
        if let Some(result) = self.io.finished.take() {
            if let Some(job) = self.current.take().and_then(|c| c.job) {
                self.outcomes.push(Outcome {
                    job,
                    error: result.err(),
                });
            }
        }
    }

    /// What has finished since this was last asked.
    pub fn outcomes(&mut self) -> Vec<Outcome> {
        std::mem::take(&mut self.outcomes)
    }

    /// What has been learned since this was last asked.
    pub fn states(&mut self) -> Vec<StateUpdate> {
        std::mem::take(&mut self.io.states)
    }
}

/// Drives a [`Session`] against a device written for the test.
#[cfg(test)]
mod testing {
    use super::*;

    /// What a device does with what it is sent: the notifications it answers
    /// with.
    pub trait Peer {
        fn on_write(&mut self, characteristic: &str, bytes: &[u8]) -> Vec<(&'static str, Vec<u8>)>;
        fn on_read(&mut self, _characteristic: &str) -> Vec<u8> {
            Vec::new()
        }
    }

    /// Run until the session has nothing to do or `limit` waits have run out.
    /// Returns how many did.
    pub fn run(session: &mut Session, peer: &mut dyn Peer, limit: usize) -> usize {
        let mut waited = 0;
        for _ in 0..500 {
            match session.next_step() {
                Step::Subscribe { .. } | Step::Sleep { .. } => {}
                Step::Read { characteristic } => {
                    let bytes = peer.on_read(characteristic);
                    session.on_read(characteristic, &bytes);
                }
                Step::Write {
                    characteristic,
                    bytes,
                } => {
                    for (from, reply) in peer.on_write(characteristic, &bytes) {
                        session.on_notify(from, &reply);
                    }
                }
                Step::Wait { id, .. } => {
                    if waited == limit {
                        return waited;
                    }
                    waited += 1;
                    session.on_timeout(id);
                }
                Step::Idle | Step::Failed { .. } => return waited,
            }
        }
        panic!("the session never settled");
    }

    pub fn body(handler: Handler, body: &[u8]) -> Vec<u8> {
        [&marker(handler), body].concat()
    }

    pub fn spec(file: &str) -> DeviceSpec {
        let path = format!(
            "{}/../vendor/protocol-specs/device-specs/devices/{file}",
            env!("CARGO_MANIFEST_DIR")
        );
        crate::spec::parser::parse_device_spec(&std::fs::read_to_string(path).unwrap()).unwrap()
    }

    pub fn held(values: &[(&str, &str)]) -> HashMap<String, String> {
        values
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    /// The last state, decoded by the spec's own format as a card would.
    pub fn state(session: &mut Session, spec: &DeviceSpec) -> HashMap<String, f64> {
        let update = session.states().pop().expect("a state");
        let format = spec
            .services
            .iter()
            .flat_map(|s| &s.characteristics)
            .find(|c| c.uuid == update.characteristic)
            .and_then(|c| c.format.as_ref())
            .expect("a format");
        decode_state(spec, format, &update.value)
            .unwrap()
            .iter()
            .map(|(name, value)| {
                let number = match value {
                    crate::codec::types::DecodedValue::Uint(v) => *v as f64,
                    crate::codec::types::DecodedValue::Float(v) => *v,
                    other => panic!("{name} is {other:?}"),
                };
                (name.clone(), number)
            })
            .collect()
    }

    /// The one job's outcome.
    pub fn outcome(session: &mut Session) -> Option<String> {
        let outcomes = session.outcomes();
        assert_eq!(outcomes.len(), 1, "{outcomes:?}");
        outcomes[0].error.clone()
    }
}

#[cfg(test)]
mod tests {
    use super::testing::{held, spec};
    use super::*;

    const FILES: [&str; 3] = [
        "easee-charge-max.yaml",
        "orbit-bhyve-ble.yaml",
        "ge-cync-ble-mesh.yaml",
    ];

    fn missing(spec: &DeviceSpec, held: &HashMap<String, String>, id: &str) -> Vec<&'static str> {
        match setup(spec, held, id) {
            Some((_, Setup::Missing(missing))) => missing.iter().map(|c| c.name).collect(),
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn only_what_is_needed_is_asked_for() {
        let [easee, bhyve, cync] = FILES.map(spec);
        assert_eq!(missing(&easee, &held(&[("pin", "1")]), ""), ["serial"]);
        let mut timer = held(&[("network_key", "00112233445566778899aabbccddeeff")]);
        assert_eq!(missing(&bhyve, &timer, ""), ["model"]);
        timer.insert("model".into(), "HT34A-0001".into());
        assert_eq!(
            setup(&bhyve, &timer, "").unwrap().1,
            Setup::Ready {
                variant: Some("HT34A-0001".to_string())
            }
        );
        timer.insert("model".into(), "HT25-0000".into());
        assert_eq!(
            missing(&bhyve, &timer, ""),
            ["mesh_device_id", "hub_mesh_device_id"]
        );
        // The phone knows a device's address, except where it is not told.
        let none = HashMap::new();
        let known = missing(&cync, &none, "A4:C1:38:01:02:03");
        assert!(!known.contains(&"ble_address"));
        assert_eq!(missing(&cync, &none, "an-id").len(), known.len() + 1);
    }

    #[test]
    fn a_value_that_cannot_be_right_is_said_to_be() {
        let [_, bhyve, _] = FILES.map(spec);
        let bad = held(&[("network_key", "secret"), ("model", "HT34A-0001")]);
        let Some((_, Setup::Invalid(why))) = setup(&bhyve, &bad, "") else {
            panic!("accepted");
        };
        assert!(why.contains("32") && !why.contains("secret"));
        assert!(setup(&spec("ember-mug.yaml"), &bad, "").is_none());
    }

    #[test]
    fn a_state_leaves_out_what_is_not_known() {
        let spec = spec(FILES[1]);
        let fields = [byte("a"), float("b", "V"), byte("c")];
        let format = state_format(&fields, &[]);
        let bytes = encode_state(
            Handler::Bhyve,
            &[
                (fields[0], Some(7.0)),
                (fields[1], None),
                (fields[2], Some(9.0)),
            ],
        );
        let decoded = decode_state(&spec, &format, &bytes).unwrap();
        let names: Vec<_> = decoded.iter().map(|(name, _)| name.as_str()).collect();
        assert_eq!(names, ["a", "c"]);
        // Radio bytes, another session's state, and one cut short.
        for not_state in [&[0x11, 2, 3][..], &marker(Handler::Easee), &bytes[..5], &[]] {
            assert!(decode_state(&spec, &format, not_state).unwrap().is_empty());
        }
    }
}
