// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Driving a Tuya device on the LAN (`tuya-wifi-gas-sensor.yaml`,
//! `protocol_details.tuya_lan_protocol`): JSON "data points" in AES-128-ECB
//! under the owner's local key, framed in `0x55aa`, on TCP 6668.
//!
//! Protocol 3.3 encrypts with the local key itself; 3.4 first agrees a session
//! key. The spec names both and defers their exact bytes to tinytuya, "the
//! executable reference", and in one place says of 3.3 what is true of 3.4
//! (an HMAC where 3.3 carries a CRC32). The bytes here are tinytuya's, and
//! the tests hold this to frames it produced. Versions 3.1 and 3.5 frame
//! differently, the spec does not say how, and they are refused.
//!
//! This owns every byte; the socket is the caller's.

use std::collections::{BTreeMap, BTreeSet};
use std::time::{SystemTime, UNIX_EPOCH};

use aes::cipher::{BlockCipherDecrypt, BlockCipherEncrypt, KeyInit};
use aes::Aes128;
use serde_json::Value;

use super::dtls_psk::hmac_sha256;
use super::idotmatrix::crc32_ieee;
use crate::error::ProtocolError;
use crate::spec::types::{DeviceSpec, SpecCommand};

/// The `protocol_handler` a spec declares to be driven from here, and the
/// transport its actions carry from then on.
pub const HANDLER_NAME: &str = "tuya_lan";

/// `protocol_details.tuya_lan_protocol.ports.control_tcp`.
pub const PORT: u16 = 6668;

/// The state command: every reading comes from this one query.
pub const STATE_COMMAND: &str = "dp_query";

/// The credential the owner types.
pub const LOCAL_KEY: &str = "local_key";
pub const LOCAL_KEY_LEN: usize = 16;

/// `transport` the spec's commands declare.
const TRANSPORT: &str = "tcp-json";

// ── The spec's side ─────────────────────────────────────────────────────────

/// Whether a command is a data-point write: CONTROL (0x07) with a body that
/// is only `{"dps": …}`. The spec's `set_dp` is a prose template, not one.
pub fn is_control_command(command: &SpecCommand) -> bool {
    let code = command.extensions.get("command").and_then(|c| c.as_str());
    command.transport.as_deref() == Some(TRANSPORT)
        && code.is_some_and(|code| code.starts_with("0x07"))
        && command
            .body
            .as_deref()
            .is_some_and(|body| body.starts_with(r#"{"dps":"#) && !body.contains('<'))
}

/// The entity key naming the reply field that is its reading.
const STATE_FIELD: &str = "state_field";

/// Give the entities the binding the reader knows. The spec writes the field
/// as `state_field`, and an alarm's rule as `on_when: <word>`; the reader
/// takes `value` and `on_value`.
pub fn bind_state(spec: &mut DeviceSpec) {
    if spec.protocol_handler.as_deref() != Some(HANDLER_NAME) {
        return;
    }
    for entity in &mut spec.entities {
        if entity.state_command.as_deref() != Some(STATE_COMMAND) {
            continue;
        }
        let mapping = &mut entity.state_mapping;
        if let Some(field) = entity.extensions.get(STATE_FIELD) {
            mapping
                .entry("value".to_string())
                .or_insert_with(|| field.clone());
        }
        let word = mapping
            .get("on_when")
            .filter(|w| w.as_str().is_some_and(|w| w != "nonzero"))
            .cloned();
        if let Some(word) = word {
            mapping.entry("on_value".to_string()).or_insert(word);
        }
    }
}

/// The data points the entities read (`dps.2` is `2`).
fn read_points(spec: &DeviceSpec) -> BTreeSet<String> {
    spec.entities
        .iter()
        .filter_map(|e| e.value_field()?.strip_prefix("dps."))
        .filter(|dp| dp.bytes().all(|b| b.is_ascii_digit()))
        .map(str::to_string)
        .collect()
}

/// The words the spec lists for each enumerated data point an on/off entity
/// reads. "Not the alarm word" is only safe to show as "no alarm" for a word
/// the spec knows.
fn alarm_words(spec: &DeviceSpec) -> BTreeMap<String, Vec<String>> {
    let table = spec
        .extensions
        .get("protocol_details")
        .and_then(|d| d.get("dps")?.get("table"))
        .and_then(|t| t.as_sequence());
    let words = |dp: &str| -> Vec<String> {
        table
            .into_iter()
            .flatten()
            .filter(|row| {
                row.get("dp")
                    .and_then(|v| v.as_u64())
                    .is_some_and(|v| v.to_string() == dp)
            })
            .filter_map(|row| row.get("values")?.as_sequence())
            .flatten()
            .filter_map(|v| v.as_str().map(str::to_string))
            .collect()
    };
    spec.entities
        .iter()
        .filter_map(|entity| {
            let alarm = entity.state_mapping.get("on_value")?.as_str()?.to_string();
            let dp = entity.value_field()?.strip_prefix("dps.")?;
            let mut known = words(dp);
            known.push(alarm);
            Some((dp.to_string(), known))
        })
        .collect()
}

/// Render one of the spec's writes to its `{"dps": …}` object.
fn render_points(
    spec: &DeviceSpec,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    let unsupported = |what: String| Err(ProtocolError::UnsupportedCommandEncoding(what));
    let command = super::top_level_command(spec, command_name)?;
    if !is_control_command(command) {
        return unsupported(format!("{command_name} is not a data-point write"));
    }
    let body = command.body.as_deref().unwrap_or_default();
    let rendered = super::walk_placeholders(body, |name| {
        let Some(parameter) = command.parameters.get(name) else {
            return Ok(None);
        };
        let value = super::resolve_parameter(command, command_name, name, values)?;
        let allowed = parameter.code_table();
        if !allowed.is_empty() && !allowed.iter().any(|(raw, _)| *raw == value) {
            return Err(ProtocolError::ParameterValueInvalid {
                name: name.to_string(),
                value,
                reason: "not one of the values the spec lists".to_string(),
            });
        }
        Ok(Some(
            match super::http::typed_json(Some(parameter), name, &value)? {
                // The template carries the quotes.
                Value::String(text) => super::kasa::json_escape(&text),
                other => other.to_string(),
            },
        ))
    })?;
    // Only a body of data points is sent, whatever the template became.
    let parsed: Option<Value> = serde_json::from_str(&rendered).ok();
    let points = parsed.as_ref().and_then(|v| {
        let object = v.as_object().filter(|o| o.len() == 1)?;
        object.get("dps")?.as_object().filter(|o| !o.is_empty())
    });
    match points {
        Some(points) => serde_json::to_string(points)
            .map_err(|e| ProtocolError::InvalidStateReply(e.to_string())),
        None => unsupported(format!("{command_name} renders no data points")),
    }
}

// ── Frames ──────────────────────────────────────────────────────────────────

const PREFIX: [u8; 4] = [0x00, 0x00, 0x55, 0xAA];
const SUFFIX: [u8; 4] = [0x00, 0x00, 0xAA, 0x55];
const HEADER_LEN: usize = 16;
/// The largest frame tinytuya takes is 1440 bytes; this leaves room.
const MAX_FRAME: usize = 8 * 1024;

const SESSION_START: u32 = 0x03;
const SESSION_REPLY: u32 = 0x04;
const SESSION_FINISH: u32 = 0x05;
const CONTROL: u32 = 0x07;
const DP_QUERY: u32 = 0x0A;
const CONTROL_NEW: u32 = 0x0D;
const DP_QUERY_NEW: u32 = 0x10;

fn ecb_encrypt(key: &[u8; 16], plain: &[u8], pad: bool) -> Vec<u8> {
    let mut out = plain.to_vec();
    if pad {
        let fill = 16 - out.len() % 16;
        out.extend(std::iter::repeat_n(fill as u8, fill));
    }
    let cipher = Aes128::new(key.into());
    for block in out.as_chunks_mut::<16>().0 {
        cipher.encrypt_block(block.into());
    }
    out
}

/// Decrypt and take the padding off; `None` when it is not whole blocks or
/// the padding is wrong, which is what the wrong key looks like.
fn ecb_decrypt(key: &[u8; 16], data: &[u8]) -> Option<Vec<u8>> {
    if data.is_empty() || !data.len().is_multiple_of(16) {
        return None;
    }
    let mut out = data.to_vec();
    let cipher = Aes128::new(key.into());
    for block in out.as_chunks_mut::<16>().0 {
        cipher.decrypt_block(block.into());
    }
    let fill = usize::from(*out.last()?);
    let body = out
        .len()
        .checked_sub(fill)
        .filter(|_| (1..=16).contains(&fill))?;
    if out[body..].iter().any(|b| usize::from(*b) != fill) {
        return None;
    }
    out.truncate(body);
    Some(out)
}

/// The versions this speaks.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Version {
    V33,
    V34,
}

impl Version {
    /// The marker that goes before a control payload: outside the cipher in
    /// 3.3, inside it in 3.4.
    fn marker(self) -> [u8; 15] {
        let mut marker = [0u8; 15];
        marker[..3].copy_from_slice(match self {
            Self::V33 => b"3.3",
            Self::V34 => b"3.4",
        });
        marker
    }
}

/// What one frame from the device came to.
struct Incoming {
    command: u32,
    return_code: u32,
    payload: Vec<u8>,
}

/// What a session does with what arrived.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct TuyaStep {
    /// Bytes to send, possibly none.
    pub send: Vec<u8>,
    /// Queries and writes can go out.
    pub ready: bool,
    /// Every data point heard so far, as `dps.<n>`.
    pub readings: BTreeMap<String, String>,
    /// Data points arrived in this step.
    pub reported: bool,
    /// The device's word on the last write: taken, or refused.
    pub accepted: Option<bool>,
    /// The device and this session do not share a key.
    pub wrong_key: bool,
}

/// One conversation over one TCP connection.
pub struct TuyaSession {
    version: Version,
    device_id: String,
    local_key: [u8; 16],
    /// What frames are encrypted under: the local key until a 3.4 session
    /// agrees another.
    key: [u8; 16],
    nonce: [u8; 16],
    sequence: u32,
    ready: bool,
    /// The device answered a query with "data unvalid" and wants the other
    /// form, which names the points it is asked for.
    names_points: bool,
    points: BTreeSet<String>,
    alarm_words: BTreeMap<String, Vec<String>>,
    readings: BTreeMap<String, String>,
    buffer: Vec<u8>,
}

impl std::fmt::Debug for TuyaSession {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("TuyaSession")
            .field("version", &self.version)
            .field("ready", &self.ready)
            .finish()
    }
}

impl TuyaSession {
    /// `version` and `device_id` are the device's own broadcast's; the key is
    /// its owner's.
    pub fn new(
        spec: &DeviceSpec,
        version: &str,
        device_id: &str,
        local_key: &str,
    ) -> Result<Self, ProtocolError> {
        let version = match version.trim() {
            "3.3" => Version::V33,
            "3.4" => Version::V34,
            other => {
                return Err(ProtocolError::UnsupportedCommandEncoding(format!(
                    "Tuya protocol {:?}",
                    other.chars().take(8).collect::<String>()
                )))
            }
        };
        let id = device_id.trim();
        if id.is_empty() || id.len() > 64 || !id.bytes().all(|b| b.is_ascii_alphanumeric()) {
            return Err(ProtocolError::ParameterMissing("device id".to_string()));
        }
        // Never quoted: it is the credential.
        let local_key: [u8; 16] = local_key.trim().as_bytes().try_into().map_err(|_| {
            ProtocolError::ParameterValueInvalid {
                name: LOCAL_KEY.to_string(),
                value: "(not shown)".to_string(),
                reason: format!("{LOCAL_KEY_LEN} characters"),
            }
        })?;
        let mut nonce = [0u8; 16];
        getrandom::fill(&mut nonce)
            .map_err(|_| ProtocolError::UnsupportedCommandEncoding("no randomness".into()))?;
        Ok(Self {
            version,
            device_id: id.to_string(),
            local_key,
            key: local_key,
            nonce,
            sequence: 1,
            ready: version == Version::V33,
            names_points: false,
            points: read_points(spec),
            alarm_words: alarm_words(spec),
            readings: BTreeMap::new(),
            buffer: Vec::new(),
        })
    }

    /// What to send on connecting: nothing in 3.3, the client's nonce in 3.4.
    pub fn start(&mut self) -> TuyaStep {
        let mut step = self.step();
        if self.version == Version::V34 {
            let nonce = self.nonce;
            step.send = self.frame(SESSION_START, &nonce);
        }
        step
    }

    fn step(&self) -> TuyaStep {
        TuyaStep {
            ready: self.ready,
            readings: self.readings.clone(),
            ..TuyaStep::default()
        }
    }

    fn require_ready(&self) -> Result<(), ProtocolError> {
        if self.ready {
            return Ok(());
        }
        Err(ProtocolError::UnsupportedCommandEncoding(
            "the session is not open yet".to_string(),
        ))
    }

    /// Ask for every data point.
    pub fn query(&mut self) -> Result<Vec<u8>, ProtocolError> {
        self.require_ready()?;
        let id = self.device_id.clone();
        let t = now();
        Ok(match self.version {
            Version::V34 => self.frame(DP_QUERY_NEW, b"{}"),
            Version::V33 if self.names_points => {
                let points: Vec<String> = self
                    .points
                    .iter()
                    .map(|dp| format!(r#""{dp}":null"#))
                    .collect();
                let points = points.join(",");
                let body =
                    format!(r#"{{"devId":"{id}","uid":"{id}","t":"{t}","dps":{{{points}}}}}"#);
                self.frame(CONTROL_NEW, body.as_bytes())
            }
            Version::V33 => {
                let body = format!(r#"{{"gwId":"{id}","devId":"{id}","uid":"{id}","t":"{t}"}}"#);
                self.frame(DP_QUERY, body.as_bytes())
            }
        })
    }

    /// Send one of the spec's writes.
    pub fn control(
        &mut self,
        spec: &DeviceSpec,
        command_name: &str,
        values: &BTreeMap<String, String>,
    ) -> Result<Vec<u8>, ProtocolError> {
        let points = render_points(spec, command_name, values)?;
        self.require_ready()?;
        let id = self.device_id.clone();
        let t = now();
        Ok(match self.version {
            Version::V33 => {
                let body = format!(r#"{{"devId":"{id}","uid":"{id}","t":"{t}","dps":{points}}}"#);
                self.frame(CONTROL, body.as_bytes())
            }
            Version::V34 => {
                let body = format!(r#"{{"protocol":5,"t":{t},"data":{{"dps":{points}}}}}"#);
                self.frame(CONTROL_NEW, body.as_bytes())
            }
        })
    }

    fn frame(&mut self, command: u32, plain: &[u8]) -> Vec<u8> {
        let marked = matches!(command, CONTROL | CONTROL_NEW);
        let marker = self.version.marker();
        let payload = match (self.version, marked) {
            (_, false) => ecb_encrypt(&self.key, plain, true),
            (Version::V33, true) => [&marker[..], &ecb_encrypt(&self.key, plain, true)].concat(),
            (Version::V34, true) => ecb_encrypt(&self.key, &[&marker, plain].concat(), true),
        };
        let check_len = self.check_len();
        let mut out = PREFIX.to_vec();
        out.extend_from_slice(&self.sequence.to_be_bytes());
        out.extend_from_slice(&command.to_be_bytes());
        out.extend_from_slice(&((payload.len() + check_len + 4) as u32).to_be_bytes());
        out.extend_from_slice(&payload);
        let check = self.check(&out);
        out.extend_from_slice(&check);
        out.extend_from_slice(&SUFFIX);
        self.sequence = self.sequence.wrapping_add(1);
        out
    }

    fn check_len(&self) -> usize {
        match self.version {
            Version::V33 => 4,
            Version::V34 => 32,
        }
    }

    fn check(&self, bytes: &[u8]) -> Vec<u8> {
        match self.version {
            Version::V33 => crc32_ieee(bytes).to_be_bytes().to_vec(),
            Version::V34 => hmac_sha256(&self.key, bytes).to_vec(),
        }
    }

    /// Take the next whole frame off the buffer. `Err` is a stream that has
    /// lost its framing; `Ok(Some(None))` a whole frame whose check fails.
    fn next_frame(&mut self) -> Result<Option<Option<Incoming>>, ProtocolError> {
        let broken = || ProtocolError::InvalidStateReply("not a Tuya frame".to_string());
        let start = self.buffer.len().min(4);
        if self.buffer[..start] != PREFIX[..start] {
            return Err(broken());
        }
        let word = |at: usize| -> Option<u32> {
            Some(u32::from_be_bytes(
                self.buffer.get(at..at + 4)?.try_into().ok()?,
            ))
        };
        let (Some(command), Some(len)) = (word(8), word(12)) else {
            return Ok(None);
        };
        let tail = self.check_len() + 4;
        // Checked before it is a `usize`: on a 32-bit phone a length near
        // `u32::MAX` would wrap the sum to a small end and panic below.
        let len = usize::try_from(len)
            .ok()
            .filter(|len| (tail..=MAX_FRAME - HEADER_LEN).contains(len))
            .ok_or_else(broken)?;
        let end = HEADER_LEN + len;
        if self.buffer.len() < end {
            return Ok(None);
        }
        let frame: Vec<u8> = self.buffer.drain(..end).collect();
        let (signed, rest) = frame.split_at(end - tail);
        if rest[tail - 4..] != SUFFIX || self.check(signed) != rest[..tail - 4] {
            return Ok(Some(None));
        }
        // A reply leads with a return code, whose top three bytes are zero;
        // a ciphertext or a version marker does not start so.
        let mut payload = &signed[HEADER_LEN..];
        let mut return_code = 0;
        if let Some((code, body)) = payload.split_first_chunk::<4>() {
            if code[..3] == [0, 0, 0] {
                return_code = u32::from_be_bytes(*code);
                payload = body;
            }
        }
        Ok(Some(Some(Incoming {
            command,
            return_code,
            payload: payload.to_vec(),
        })))
    }

    /// The JSON inside a payload; `None` for the wrong key.
    fn open(&self, payload: &[u8]) -> Option<Vec<u8>> {
        if payload.is_empty() {
            return Some(Vec::new());
        }
        let marker = self.version.marker();
        match self.version {
            Version::V33 => {
                let body = match payload.strip_prefix(&marker[..3]) {
                    // Twelve bytes follow the version, zero or not.
                    Some(rest) => rest.get(12..)?,
                    None => payload,
                };
                ecb_decrypt(&self.key, body)
            }
            Version::V34 => {
                let plain = ecb_decrypt(&self.key, payload)?;
                Some(match plain.strip_prefix(&marker[..3]) {
                    Some(rest) => rest.get(12..)?.to_vec(),
                    None => plain,
                })
            }
        }
    }

    pub fn receive(&mut self, data: &[u8]) -> Result<TuyaStep, ProtocolError> {
        self.buffer.extend_from_slice(data);
        let mut out = TuyaStep::default();
        while let Some(frame) = self.next_frame()? {
            let Some(frame) = frame else {
                // A 3.4 check is keyed: failing it is failing to share a key.
                out.wrong_key |= self.version == Version::V34;
                continue;
            };
            let Some(plain) = self.open(&frame.payload) else {
                out.wrong_key = true;
                continue;
            };
            if frame.command == SESSION_REPLY && self.version == Version::V34 && !self.ready {
                match self.agree(&plain) {
                    Some(finish) => out.send.extend(finish),
                    None => out.wrong_key = true,
                }
                continue;
            }
            if !self.ready {
                continue;
            }
            if plain.windows(12).any(|w| w == b"data unvalid") && self.version == Version::V33 {
                if !self.names_points && !self.points.is_empty() {
                    self.names_points = true;
                    out.send.extend(self.query()?);
                }
                continue;
            }
            if self.take_points(&plain) {
                out.reported = true;
                if frame.return_code == 0 {
                    continue;
                }
            }
            if matches!(frame.command, CONTROL | CONTROL_NEW) {
                out.accepted = Some(frame.return_code == 0);
            }
        }
        out.ready = self.ready;
        out.readings = self.readings.clone();
        Ok(out)
    }

    /// The 3.4 key agreement: check that the device's proof is over our
    /// nonce, prove its nonce back, and take the key made of both.
    fn agree(&mut self, plain: &[u8]) -> Option<Vec<u8>> {
        let theirs: [u8; 16] = plain.get(..16)?.try_into().ok()?;
        if plain.get(16..48)? != hmac_sha256(&self.local_key, &self.nonce) {
            return None;
        }
        let proof = hmac_sha256(&self.local_key, &theirs);
        let finish = self.frame(SESSION_FINISH, &proof);
        let mixed: Vec<u8> = self.nonce.iter().zip(theirs).map(|(a, b)| a ^ b).collect();
        self.key = ecb_encrypt(&self.local_key, &mixed, false)
            .try_into()
            .ok()?;
        self.ready = true;
        Some(finish)
    }

    /// Keep the data points of a reply or a push. True when it held any.
    fn take_points(&mut self, plain: &[u8]) -> bool {
        let Ok(reply) = serde_json::from_slice::<Value>(plain) else {
            return false;
        };
        let points = reply.get("dps").or_else(|| reply.get("data")?.get("dps"));
        let Some(points) = points.and_then(Value::as_object) else {
            return false;
        };
        for (dp, value) in points {
            if dp.len() > 3 || !dp.bytes().all(|b| b.is_ascii_digit()) {
                continue;
            }
            let text = match value {
                Value::String(text) => text.chars().filter(|c| !c.is_control()).take(200).collect(),
                Value::Number(number) => number.to_string(),
                Value::Bool(on) => on.to_string(),
                _ => continue,
            };
            let field = format!("dps.{dp}");
            // An alarm point saying a word the spec does not list is not
            // "no alarm". It reads as nothing, not as the last word either.
            let known = self.alarm_words.get(dp);
            if known.is_some_and(|words| !words.contains(&text)) {
                self.readings.remove(&field);
            } else {
                self.readings.insert(field, text);
            }
        }
        true
    }
}

fn now() -> u64 {
    if cfg!(test) {
        return 1_700_000_000;
    }
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    const KEY: &str = "0123456789abcdef";
    const ID: &str = "bf0000000000000000test";

    // Every frame below was produced by tinytuya 1.x with this key and id, at
    // time 1700000000, with fixed nonces for 3.4.
    const QUERY_33: &str = "000055aa000000010000000a0000008851fd05636f95317b33b19c404fc2360acf0545150034305f184dd405914bc3316548aebc81850480ec1ad4cf3b463b7611ae1d8da0ef348eb0298b038df701cc8fc41d5d006239f84c5db356c6ef6c98cf0545150034305f184dd405914bc331f9645c25b6fa8a9bfbe41e4dd4d1f3300efea48a0091daa595a3a780fe13bd0ea20674940000aa55";
    const CONTROL_33: &str = "000055aa000000020000000700000087332e33000000000000000000000000692cbbef37f7c782afdf7c5fe9c2479c11ae1d8da0ef348eb0298b038df701cc8fc41d5d006239f84c5db356c6ef6c98cf0545150034305f184dd405914bc331f9645c25b6fa8a9bfbe41e4dd4d1f330940a91895c2bd32b26fe515b063513f9966b9c62350422878a31183c31bbd4a32065e3f40000aa55";
    const QUERY_33_NAMED: &str = "000055aa000000010000000d00000087332e33000000000000000000000000692cbbef37f7c782afdf7c5fe9c2479c11ae1d8da0ef348eb0298b038df701cc8fc41d5d006239f84c5db356c6ef6c98cf0545150034305f184dd405914bc331f9645c25b6fa8a9bfbe41e4dd4d1f330c514004b1250788cbadeb4061108a425d801e3f8da8a63e04d29b8197101ae97c1d0e9390000aa55";
    const ANSWER_33: &str = "000055aa000000010000000a0000005c000000001dd89c1281a1deb692d9e15dfe1c332c803323d25106c0186d200083db41345fca5ec6400948d11b02dcde556b13bdec276620cde59337b6c0f07551142b94356238557db5ce1b96671a69b68369a88d6c301cc20000aa55";
    const PUSH_33: &str = "000055aa00000000000000080000004b00000000332e330000000000000000000000001dd89c1281a1deb692d9e15dfe1c332c65c9ac1c664d0f9696192c834d367bb603000aeb4ff51d29188f82e4a162a1f6663fbeb30000aa55";
    const ACK_33: &str = "000055aa00000002000000070000000c0000000018cfc5da0000aa55";
    const UNVALID_33: &str = "000055aa000000010000000a0000002c000000018cd3914133e1552e781df7a7dcde56e97204d3b73bef1d848be753291d91804b90f56fb10000aa55";
    const START_34: &str = "000055aa000000010000000300000044a07999f0e2bfbe16f99593e984a449b7377222e061a924c591cd9c27ea163ed484a896dcb29647fa6e5c5024c9533704640e90001c9f4d52f8b4480cc12648340000aa55";
    const REPLY_34: &str = "000055aa00000001000000040000006800000000a2fdb3d7d2718d5d066a71dc6f7d3bcb133d7ef10fca101a5416af7bf5abf5cc204370fd8642db07ea0c5c880c5bce11377222e061a924c591cd9c27ea163ed41dbe5802150dd68d1380b8c77203a374c10326058536a1bffa09bbd552803cb50000aa55";
    const FINISH_34: &str = "000055aa000000020000000500000054f2ee4fb84410d0a07350a3963fc47afd2ae2a5e112391e098c019de471676dd0377222e061a924c591cd9c27ea163ed49defaafe947985937c21a58a8127ec91f4e9f457526d16e957b719f7c487a8030000aa55";
    const QUERY_34: &str = "000055aa000000030000001000000034f8e578311586b02560b7bb2510a312ca2795ef6b9ff275ead09f1ee283da813d4ca907fc690fac51841bb0a0e0af8d410000aa55";
    const CONTROL_34: &str = "000055aa000000040000000d0000007412b02a451b7f9da9e03974bc14ddbc821ce523ba51f1d8bc569fbc8a1518370abfc87fb7aab8d073ed9379afd2b8d4a143c3dd0c6249f1d3b044af0252a8de800ffa91792ec13ec330632cd4842da5ec5aa0743b10fa441c69cacefea91c8359f6cb9d93fd4c0d90472a7d64a909e2910000aa55";
    const ANSWER_34: &str = "000055aa0000000300000010000000480000000031bb7b887cb73dbfc0b72fef6ec77e763a411cb21593482d5515c9573de7ab6af141169c321118c8d628fc27f32aa604bcdb29ecabe83ddd5e9cf4be26241f3a0000aa55";
    const PUSH_34: &str = "000055aa0000000000000008000000780000000012b02a451b7f9da9e03974bc14ddbc82fc5bb2e25fc44e5652098d385b53ff2cbfc87fb7aab8d073ed9379afd2b8d4a1a8a93df31661407818c0645e57f32ccd3f13e0f91df2994ac799f1afedd44949765cc3c92a2adb1cd7cb881929a149ed2d45afdec6678e4d14f7a1068c3b7f430000aa55";
    const ACK_34: &str = "000055aa000000040000000d00000038000000006edff27634cdfcd8cceb4531ad95c13260183e0fde8149b013a4b6f5d9c8b4b824db9c0af5cdacc79706938ead95c3a00000aa55";

    const SPEC: &str = r#"
device:
  name: "Sensor"
  manufacturer: "M"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "sensor"
protocol_handler: "tuya_lan"
protocol_details:
  dps:
    table:
      - dp: 2
        values: ["alarm", "normal"]
commands:
  dp_query:
    transport: "tcp-json"
    command: "0x0a (DP_QUERY)"
    body: '{"gwId":"<device_id>"}'
  set_dp:
    transport: "tcp-json"
    command: "0x07 (CONTROL)"
    body: '{"dps":{"<dp>":<value>}}'
  muffle:
    transport: "tcp-json"
    command: "0x07"
    body: '{"dps":{"14":true}}'
  duration:
    transport: "tcp-json"
    command: "0x07"
    body: '{"dps":{"3":{seconds}}}'
    parameters:
      seconds: { type: "integer", min: 0, max: 180, required: true }
  melody:
    transport: "tcp-json"
    command: "0x07"
    body: '{"dps":{"8":"{melody}"}}'
    parameters:
      melody: { type: "string", enum: ["0", "1"], required: true }
entities:
  - platform: "binary_sensor"
    name: "Gas"
    state_command: "dp_query"
    state_field: "dps.2"
    state_mapping: { value: "dps.2", on_when: "alarm" }
  - platform: "sensor"
    name: "Check"
    state_command: "dp_query"
    state_field: "dps.1"
  - platform: "button"
    name: "Muffle"
    commands: { press: "muffle" }
"#;

    fn hex(text: &str) -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&text[i..i + 2], 16).unwrap())
            .collect()
    }

    fn spec() -> DeviceSpec {
        crate::spec::parser::parse_device_spec(SPEC).unwrap()
    }

    fn session(version: &str) -> TuyaSession {
        TuyaSession::new(&spec(), version, ID, KEY).unwrap()
    }

    fn none() -> BTreeMap<String, String> {
        BTreeMap::new()
    }

    #[test]
    fn version_3_3_speaks_the_reference_s_bytes() {
        let mut session = session("3.3");
        let start = session.start();
        assert!(start.ready && start.send.is_empty());
        assert_eq!(session.query().unwrap(), hex(QUERY_33));
        let sent = session.control(&spec(), "muffle", &none()).unwrap();
        assert_eq!(sent, hex(CONTROL_33));

        let step = session.receive(&hex(ANSWER_33)).unwrap();
        assert!(step.reported);
        assert_eq!(step.readings["dps.2"], "normal");
        assert_eq!(step.readings["dps.5"], "12");
        assert_eq!(step.readings["dps.12"], "true");
        // A push cut in two, with an acknowledgement on its tail.
        let stream = [hex(PUSH_33), hex(ACK_33)].concat();
        assert!(!session.receive(&stream[..30]).unwrap().reported);
        let step = session.receive(&stream[30..]).unwrap();
        assert_eq!(step.readings["dps.2"], "alarm");
        assert_eq!(step.accepted, Some(true));
    }

    #[test]
    fn a_device_that_wants_its_points_named_is_asked_again() {
        let mut session = session("3.3");
        let step = session.receive(&hex(UNVALID_33)).unwrap();
        assert_eq!(step.send, hex(QUERY_33_NAMED));
        // Once: a device that still refuses is not asked in a circle.
        assert!(session.receive(&hex(UNVALID_33)).unwrap().send.is_empty());
    }

    #[test]
    fn version_3_4_agrees_a_key_and_then_speaks_under_it() {
        let mut session = session("3.4");
        session.nonce = std::array::from_fn(|i| i as u8);
        let start = session.start();
        assert_eq!(start.send, hex(START_34));
        assert!(!start.ready && session.query().is_err());
        let step = session.receive(&hex(REPLY_34)).unwrap();
        assert_eq!(step.send, hex(FINISH_34));
        assert!(step.ready);
        assert_eq!(session.query().unwrap(), hex(QUERY_34));
        let sent = session.control(&spec(), "muffle", &none()).unwrap();
        assert_eq!(sent, hex(CONTROL_34));
        let step = session.receive(&hex(ANSWER_34)).unwrap();
        assert_eq!(step.readings["dps.3"], "60");
        let step = session.receive(&hex(PUSH_34)).unwrap();
        assert_eq!(step.readings["dps.2"], "alarm");
        assert_eq!(session.receive(&hex(ACK_34)).unwrap().accepted, Some(true));
    }

    #[test]
    fn a_wrong_key_is_told_apart_from_silence() {
        for (version, frame) in [("3.3", ANSWER_33), ("3.4", REPLY_34)] {
            let mut other = TuyaSession::new(&spec(), version, ID, "fedcba9876543210").unwrap();
            let step = other.receive(&hex(frame)).unwrap();
            assert!(step.wrong_key && step.readings.is_empty(), "{version}");
        }
        // A proof over some other nonce is a replay, not an agreement.
        let step = session("3.4").receive(&hex(REPLY_34)).unwrap();
        assert!(step.wrong_key && !step.ready);
    }

    #[test]
    fn an_alarm_word_the_spec_does_not_know_is_not_no_alarm() {
        let mut session = session("3.3");
        assert!(session.take_points(br#"{"dps":{"2":"normal","1":"odd"}}"#));
        assert_eq!(session.readings["dps.2"], "normal");
        assert!(session.take_points(br#"{"dps":{"2":"0"}}"#));
        assert!(!session.readings.contains_key("dps.2"));
        // Only the alarm points are held to their words.
        assert_eq!(session.readings["dps.1"], "odd");
    }

    #[test]
    fn hostile_streams_and_bad_credentials_are_refused() {
        assert!(session("3.3").receive(b"HTTP/1.1 200").is_err());
        let mut huge = hex(ACK_33);
        huge[12] = 0x7F;
        assert!(session("3.3").receive(&huge).is_err());
        // A length that would wrap a 32-bit sum is refused, not a panic.
        let mut wrapping = hex(ACK_33);
        wrapping[12..16].copy_from_slice(&0xFFFF_FFF8u32.to_be_bytes());
        assert!(session("3.3").receive(&wrapping).is_err());
        let mut short = hex(ACK_33);
        short[15] = 3;
        assert!(session("3.3").receive(&short).is_err());
        let mut flipped = hex(ANSWER_33);
        flipped[30] ^= 1;
        let step = session("3.3").receive(&flipped).unwrap();
        assert!(!step.reported && !step.wrong_key);

        let refuse = |version: &str, id: &str, key: &str| {
            TuyaSession::new(&spec(), version, id, key)
                .unwrap_err()
                .to_string()
        };
        refuse("3.1", ID, KEY);
        refuse("3.5", ID, KEY);
        refuse("3.3", "a\",\"x\":\"", KEY);
        assert!(!refuse("3.3", ID, "sekrit").contains("sekrit"));
    }

    #[test]
    fn writes_are_the_spec_s_and_nothing_else() {
        let spec = spec();
        let one = |name: &str, value: &str| BTreeMap::from([(name.to_string(), value.to_string())]);
        let points = |command: &str, name: &str, value: &str| {
            render_points(&spec, command, &one(name, value))
        };
        assert_eq!(points("duration", "seconds", "60").unwrap(), r#"{"3":60}"#);
        assert_eq!(points("melody", "melody", "1").unwrap(), r#"{"8":"1"}"#);
        for (command, name, value) in [
            ("duration", "seconds", "181"),
            ("duration", "seconds", "1,\"12\":false"),
            ("melody", "melody", "7"),
            ("set_dp", "dp", "12"),
            ("dp_query", "x", "1"),
        ] {
            assert!(points(command, name, value).is_err(), "{command} {value}");
        }
    }

    #[test]
    fn the_spec_s_entities_read_and_send_through_this() {
        use crate::protocol::soap::{read_entity, EntityReading};
        use crate::spec::bindings::{resolve_network_actions, state_binding};
        let spec = spec();
        let reply =
            |dp: &str, value: &str| BTreeMap::from([(format!("dps.{dp}"), value.to_string())]);
        let gas = &spec.entities[0];
        assert!(state_binding(&spec, gas).is_some());
        for (word, on) in [("alarm", true), ("normal", false)] {
            assert_eq!(
                read_entity(&spec, gas, &reply("2", word)),
                Some(EntityReading::OnOff(on))
            );
        }
        assert_eq!(
            read_entity(&spec, &spec.entities[1], &reply("1", "checking")),
            Some(EntityReading::Text("checking".to_string()))
        );
        let muffle = resolve_network_actions(&spec, &spec.entities[2]);
        assert_eq!(muffle[0].transport, HANDLER_NAME);
        let asked = crate::spec::credentials::required_credentials(&spec);
        assert!(asked
            .iter()
            .any(|c| c.name == LOCAL_KEY && c.must_be_asked_for()));
    }
}
