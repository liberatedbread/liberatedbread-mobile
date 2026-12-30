// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The Android TV Remote Protocol v2 (`android-tv-remote.yaml`,
//! `protocol_details.androidtv_remote_v2`): varint-framed protobuf inside
//! TLS, on port 6467 to pair and 6466 to drive.
//!
//! This owns every byte. The two sockets, their TLS and the clock are the
//! caller's: it feeds in what arrived and writes out what comes back. The
//! message and field numbers are those of the two `.proto` files the spec
//! names, `polo.proto` (Google's own) and `remotemessage.proto` (recovered).
//! Only the handful of messages a remote needs are here, so they are read and
//! written directly rather than through a protobuf compiler.

use std::time::{SystemTime, UNIX_EPOCH};

use rsa::pkcs1v15::SigningKey;
use rsa::pkcs8::EncodePrivateKey;
use rsa::signature::{SignatureEncoding, Signer};
use rsa::traits::PublicKeyParts;
use rsa::PrivateKey;
use sha2::{Digest, Sha256};

use crate::codec::varint::push_varint;
use crate::error::ProtocolError;
use crate::spec::types::{DeviceSpec, SpecCommand};

/// The handler name a spec gets when it declares this protocol, and the
/// transport its actions carry from then on.
pub const HANDLER_NAME: &str = "androidtv_remote_v2";

/// `protocol_details.androidtv_remote_v2.ports`.
pub const PAIRING_PORT: u16 = 6467;
pub const SESSION_PORT: u16 = 6466;

/// The name both halves call this client by.
const SERVICE_NAME: &str = "atvremote";

/// Far more than any message a television sends a remote; a length past it is
/// a broken stream, not something to wait for.
const MAX_MESSAGE: usize = 256 * 1024;

/// The state command the pushed readings are filed under.
pub const STATE_COMMAND: &str = "session_state";

/// What a client keeps from a pairing: its certificate, that certificate's
/// key, and the television's key ([`server_key_fingerprint`]).
pub const PAIRING_CREDENTIALS: [&str; 3] = [
    "androidtv_client_cert",
    "androidtv_client_key",
    "androidtv_server_key",
];

// ── The spec's side ─────────────────────────────────────────────────────────

/// Which key each of the spec's commands presses. The spec states the code
/// only in each command's `notes`; the numbers are Android's own `KeyEvent`.
const KEYS: &[(&str, u32)] = &[
    ("press_power", 26),
    ("press_tv_power", 177),
    ("press_back", 4),
    ("press_home", 3),
    ("press_up", 19),
    ("press_down", 20),
    ("press_left", 21),
    ("press_right", 22),
    ("press_select", 23),
    ("press_menu", 82),
    ("press_guide", 172),
    ("press_settings", 176),
    ("press_search", 84),
    ("press_rewind", 89),
    ("press_play_pause", 85),
    ("press_fast_forward", 90),
    ("press_previous", 88),
    ("press_next", 87),
    ("press_stop", 86),
    ("press_volume_up", 24),
    ("press_volume_down", 25),
    ("press_volume_mute", 164),
    ("press_channel_up", 166),
    ("press_channel_down", 167),
    ("press_tv", 170),
    ("press_input", 178),
    ("press_input_hdmi1", 243),
    ("press_input_hdmi2", 244),
    ("press_input_hdmi3", 245),
    ("press_input_hdmi4", 246),
];

/// The key a command presses, or `None` for one this module cannot send.
pub fn key_code(command_name: &str) -> Option<u32> {
    KEYS.iter()
        .find(|(name, _)| *name == command_name)
        .map(|(_, code)| *code)
}

/// The pushed message each reading comes from, as the entity's `notes` name
/// it, and the field it fills.
const PUSHED: &[(&str, &str)] = &[
    ("remote_ime_key_inject", FIELD_APP),
    ("remote_set_volume_level", FIELD_VOLUME),
    ("remote_start", FIELD_ON),
];

pub const FIELD_APP: &str = "app_package";
pub const FIELD_VOLUME: &str = "volume_level";
pub const FIELD_VOLUME_MAX: &str = "volume_max";
pub const FIELD_MUTED: &str = "volume_muted";
pub const FIELD_ON: &str = "started";

/// Adopt a spec that describes this protocol. It names no handler and binds
/// no state, because the schema has no way to say "pushed inside a session":
/// the three readings get a state command here, which the session answers
/// from what the television last said.
pub fn bind_handler(spec: &mut DeviceSpec) {
    let describes = spec
        .extensions
        .get("protocol_details")
        .and_then(|details| details.get(HANDLER_NAME))
        .is_some();
    if !describes || spec.protocol_handler.is_some() {
        return;
    }
    spec.protocol_handler = Some(HANDLER_NAME.to_string());
    if spec.commands.contains_key(STATE_COMMAND) {
        return;
    }
    let Ok(command) = serde_yaml::from_str::<SpecCommand>(
        "description: \"What the television last reported in the open session.\"",
    ) else {
        return;
    };
    spec.commands.insert(STATE_COMMAND.to_string(), command);
    for entity in &mut spec.entities {
        if entity.state_command.is_some() || !entity.commands.is_empty() {
            continue;
        }
        let notes = entity.extensions.get("notes").and_then(|n| n.as_str());
        let Some((_, field)) = notes.and_then(|notes| {
            PUSHED
                .iter()
                .find(|(message, _)| notes.contains(&format!("Pushed as {message}")))
        }) else {
            continue;
        };
        entity.state_command = Some(STATE_COMMAND.to_string());
        entity
            .state_mapping
            .insert("value".to_string(), (*field).into());
    }
}

// ── Protobuf, as much as is needed ──────────────────────────────────────────

fn put_uint(out: &mut Vec<u8>, field: u32, value: u64) {
    push_varint(out, u64::from(field) << 3);
    push_varint(out, value);
}

fn put_bytes(out: &mut Vec<u8>, field: u32, value: &[u8]) {
    push_varint(out, u64::from(field) << 3 | 2);
    push_varint(out, value.len() as u64);
    out.extend_from_slice(value);
}

/// A varint and what follows it. `Ok(None)` when the bytes end inside it.
fn take_varint(bytes: &[u8]) -> Result<Option<(u64, &[u8])>, ProtocolError> {
    let mut value = 0u64;
    for (i, byte) in bytes.iter().enumerate() {
        if i == 10 {
            return Err(bad("a number longer than any protobuf number"));
        }
        value |= u64::from(byte & 0x7F) << (7 * i).min(63);
        if byte & 0x80 == 0 {
            return Ok(Some((value, &bytes[i + 1..])));
        }
    }
    if bytes.len() >= 10 {
        return Err(bad("a number longer than any protobuf number"));
    }
    Ok(None)
}

fn bad(what: &str) -> ProtocolError {
    ProtocolError::InvalidStateReply(format!("the television sent {what}"))
}

/// One decoded message: its fields in wire order. Fixed-width fields are
/// skipped, since nothing here reads one.
#[derive(Debug, Default)]
struct Fields<'a> {
    numbers: Vec<(u64, u64)>,
    blobs: Vec<(u64, &'a [u8])>,
}

impl<'a> Fields<'a> {
    fn parse(mut bytes: &'a [u8]) -> Result<Self, ProtocolError> {
        let short = || bad("a message cut short");
        let mut fields = Self::default();
        while !bytes.is_empty() {
            let (tag, rest) = take_varint(bytes)?.ok_or_else(short)?;
            let number = tag >> 3;
            bytes = match tag & 7 {
                0 => {
                    let (value, rest) = take_varint(rest)?.ok_or_else(short)?;
                    fields.numbers.push((number, value));
                    rest
                }
                1 => rest.get(8..).ok_or_else(short)?,
                2 => {
                    let (len, rest) = take_varint(rest)?.ok_or_else(short)?;
                    let len = usize::try_from(len).map_err(|_| short())?;
                    let blob = rest.get(..len).ok_or_else(short)?;
                    fields.blobs.push((number, blob));
                    &rest[len..]
                }
                5 => rest.get(4..).ok_or_else(short)?,
                _ => return Err(bad("a field of no known kind")),
            };
        }
        Ok(fields)
    }

    /// The last value wins, as protobuf has it.
    fn number(&self, field: u64) -> Option<u64> {
        let found = self.numbers.iter().rev().find(|(n, _)| *n == field);
        found.map(|(_, value)| *value)
    }

    fn blob(&self, field: u64) -> Option<&'a [u8]> {
        let found = self.blobs.iter().rev().find(|(n, _)| *n == field);
        found.map(|(_, value)| *value)
    }

    fn message(&self, field: u64) -> Result<Option<Fields<'a>>, ProtocolError> {
        self.blob(field).map(Fields::parse).transpose()
    }

    /// Text the television chose, with anything unprintable taken out.
    fn text(&self, field: u64) -> String {
        String::from_utf8_lossy(self.blob(field).unwrap_or_default())
            .chars()
            .filter(|c| !c.is_control())
            .take(200)
            .collect()
    }
}

/// Reassembles length-prefixed messages out of a TLS stream.
#[derive(Debug, Default)]
struct Deframer {
    buffer: Vec<u8>,
}

impl Deframer {
    fn push(&mut self, data: &[u8]) -> Result<Vec<Vec<u8>>, ProtocolError> {
        self.buffer.extend_from_slice(data);
        let mut messages = Vec::new();
        let mut used = 0;
        while let Some((len, rest)) = take_varint(&self.buffer[used..])? {
            let len = usize::try_from(len).unwrap_or(usize::MAX);
            if len > MAX_MESSAGE {
                return Err(bad("a message larger than any it has a reason to"));
            }
            let Some(message) = rest.get(..len) else {
                break;
            };
            messages.push(message.to_vec());
            used = self.buffer.len() - rest.len() + len;
        }
        self.buffer.drain(..used);
        Ok(messages)
    }
}

fn framed(message: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(message.len() + 3);
    push_varint(&mut out, message.len() as u64);
    out.extend_from_slice(message);
    out
}

// ── The client certificate ──────────────────────────────────────────────────

/// A client's certificate and key, both PEM. The key is a secret.
#[derive(Clone, PartialEq, Eq)]
pub struct ClientIdentity {
    pub certificate_pem: String,
    pub private_key_pem: String,
}

impl std::fmt::Debug for ClientIdentity {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("ClientIdentity(..)")
    }
}

const CERTIFICATE_LABEL: &str = "CERTIFICATE";

fn pem(label: &str, der: &[u8]) -> String {
    use base64::Engine;
    let text = base64::engine::general_purpose::STANDARD.encode(der);
    let mut out = format!("-----BEGIN {label}-----\n");
    for line in text.as_bytes().chunks(64) {
        out.push_str(&String::from_utf8_lossy(line));
        out.push('\n');
    }
    out.push_str(&format!("-----END {label}-----\n"));
    out
}

fn certificate_der(pem: &str) -> Option<Vec<u8>> {
    use base64::Engine;
    let begin = format!("-----BEGIN {CERTIFICATE_LABEL}-----");
    let end = format!("-----END {CERTIFICATE_LABEL}-----");
    let body = pem.split_once(&begin)?.1.split_once(&end)?.0;
    let body: String = body.split_whitespace().collect();
    base64::engine::general_purpose::STANDARD.decode(body).ok()
}

/// One DER element.
fn der(tag: u8, content: &[u8]) -> Vec<u8> {
    let mut out = vec![tag];
    let len = content.len();
    if len < 0x80 {
        out.push(len as u8);
    } else {
        let bytes = len.to_be_bytes();
        let bytes = strip_zeros(&bytes);
        out.push(0x80 | bytes.len() as u8);
        out.extend_from_slice(bytes);
    }
    out.extend_from_slice(content);
    out
}

const SEQUENCE: u8 = 0x30;

fn sequence(parts: &[&[u8]]) -> Vec<u8> {
    der(SEQUENCE, &parts.concat())
}

/// A positive INTEGER from big-endian bytes.
fn der_integer(bytes: &[u8]) -> Vec<u8> {
    let bytes = strip_zeros(bytes);
    let mut content = Vec::with_capacity(bytes.len() + 1);
    if bytes.first().is_none_or(|b| b & 0x80 != 0) {
        content.push(0);
    }
    content.extend_from_slice(bytes);
    der(0x02, &content)
}

fn strip_zeros(bytes: &[u8]) -> &[u8] {
    let zeros = bytes.iter().take_while(|b| **b == 0).count();
    &bytes[zeros..]
}

/// A UTCTime, which covers the years to 2049.
fn der_time(unix_seconds: u64) -> Vec<u8> {
    // Howard Hinnant's days-to-civil, for dates after 1970.
    let days = (unix_seconds / 86_400) as i64 + 719_468;
    let era = days / 146_097;
    let day_of_era = days % 146_097;
    let year_of_era =
        (day_of_era - day_of_era / 1_460 + day_of_era / 36_524 - day_of_era / 146_096) / 365;
    let day_of_year = day_of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
    let shifted_month = (5 * day_of_year + 2) / 153;
    let day = day_of_year - (153 * shifted_month + 2) / 5 + 1;
    let month = if shifted_month < 10 {
        shifted_month + 3
    } else {
        shifted_month - 9
    };
    let year = year_of_era + era * 400 + i64::from(month <= 2);
    let second = unix_seconds % 86_400;
    let text = format!(
        "{:02}{month:02}{day:02}{:02}{:02}{:02}Z",
        year % 100,
        second / 3_600,
        second / 60 % 60,
        second % 60
    );
    der(0x17, text.as_bytes())
}

/// `sha256WithRSAEncryption` and `rsaEncryption`, each with its NULL.
const SHA256_WITH_RSA: &[u8] = &[
    0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x0B, 0x05, 0x00,
];
const RSA_ENCRYPTION: &[u8] = &[
    0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00,
];

const DAY: u64 = 86_400;

/// Make the certificate the television will know this phone by: RSA-2048,
/// self-signed with SHA-256, CN `atvremote`, a CA, good for ten years
/// (`tls.client_certificate`). Slow: seconds on a phone.
pub fn generate_identity() -> Result<ClientIdentity, ProtocolError> {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or_default();
    let key = PrivateKey::new(&mut getrandom::SysRng, 2048)
        .map_err(|_| ProtocolError::UnsupportedCommandEncoding("no RSA key was made".into()))?;
    identity_from_key(key, now)
}

fn identity_from_key(key: PrivateKey, now: u64) -> Result<ClientIdentity, ProtocolError> {
    let failed = || ProtocolError::UnsupportedCommandEncoding("the RSA key is unusable".into());
    let public = key.to_public_key();
    let public_key = sequence(&[
        &der_integer(&public.n_bytes()),
        &der_integer(&public.e_bytes()),
    ]);
    let mut bits = vec![0u8];
    bits.extend_from_slice(&public_key);
    let key_info = sequence(&[RSA_ENCRYPTION, &der(0x03, &bits)]);

    // CN=atvremote, issuer and subject alike.
    let common_name = sequence(&[
        &[0x06, 0x03, 0x55, 0x04, 0x03],
        &der(0x0C, SERVICE_NAME.as_bytes()),
    ]);
    let name = sequence(&[&der(0x31, &common_name)]);
    // A day back, for a television whose clock is behind the phone's.
    let validity = sequence(&[
        &der_time(now.saturating_sub(DAY)),
        &der_time(now + 3_650 * DAY),
    ]);
    // basicConstraints { cA TRUE, pathLen 0 } and subjectAltName, as the
    // clients the spec was written from issue theirs.
    let constraints = sequence(&[
        &[0x06, 0x03, 0x55, 0x1D, 0x13],
        &der(0x04, &sequence(&[&[0x01, 0x01, 0xFF], &[0x02, 0x01, 0x00]])),
    ]);
    let alt_name = sequence(&[
        &[0x06, 0x03, 0x55, 0x1D, 0x11],
        &der(0x04, &sequence(&[&der(0x82, SERVICE_NAME.as_bytes())])),
    ]);
    let extensions = der(0xA3, &sequence(&[&constraints, &alt_name]));

    let to_sign = sequence(&[
        &der(0xA0, &der_integer(&[2])), // v3
        &der_integer(&1000u16.to_be_bytes()),
        SHA256_WITH_RSA,
        &name,
        &validity,
        &name,
        &key_info,
        &extensions,
    ]);
    let private_key = key.to_pkcs8_der().map_err(|_| failed())?;
    let signature = SigningKey::<Sha256>::new(key)
        .try_sign(&to_sign)
        .map_err(|_| failed())?;
    let mut signature_bits = vec![0u8];
    signature_bits.extend_from_slice(&signature.to_bytes());
    let certificate = sequence(&[&to_sign, SHA256_WITH_RSA, &der(0x03, &signature_bits)]);
    Ok(ClientIdentity {
        certificate_pem: pem(CERTIFICATE_LABEL, &certificate),
        private_key_pem: pem("PRIVATE KEY", private_key.as_bytes()),
    })
}

/// The modulus and exponent of a certificate's RSA key, without leading
/// zeros.
#[derive(Debug, Clone, PartialEq, Eq)]
struct RsaPublic {
    modulus: Vec<u8>,
    exponent: Vec<u8>,
}

/// One DER element off the front: its tag, its content, what follows.
fn take_der(bytes: &[u8]) -> Option<(u8, &[u8], &[u8])> {
    let (&tag, rest) = bytes.split_first()?;
    let (&first, rest) = rest.split_first()?;
    let (len, rest) = if first < 0x80 {
        (usize::from(first), rest)
    } else {
        let count = usize::from(first & 0x7F);
        if count == 0 || count > 4 {
            return None;
        }
        let (len, rest) = (rest.get(..count)?, rest.get(count..)?);
        let len = len.iter().fold(0usize, |n, b| n << 8 | usize::from(*b));
        (len, rest)
    };
    Some((tag, rest.get(..len)?, rest.get(len..)?))
}

impl RsaPublic {
    /// Read it out of an X.509 certificate (RFC 5280 section 4.1).
    fn from_certificate(certificate: &[u8]) -> Option<Self> {
        let expect = |tag: u8, bytes| take_der(bytes).filter(|(found, ..)| *found == tag);
        let (_, body, _) = expect(SEQUENCE, certificate)?;
        let (_, mut fields, _) = expect(SEQUENCE, body)?;
        if let Some((_, _, rest)) = expect(0xA0, fields) {
            fields = rest;
        }
        // Serial, signature algorithm, issuer, validity, subject.
        for _ in 0..5 {
            fields = take_der(fields)?.2;
        }
        let (_, key_info, _) = expect(SEQUENCE, fields)?;
        let (_, algorithm, rest) = expect(SEQUENCE, key_info)?;
        if !RSA_ENCRYPTION[2..].starts_with(&algorithm[..algorithm.len().min(11)]) {
            return None;
        }
        let (_, bits, _) = expect(0x03, rest)?;
        let (_, key, _) = expect(SEQUENCE, bits.strip_prefix(&[0])?)?;
        let (_, modulus, rest) = expect(0x02, key)?;
        let (_, exponent, _) = expect(0x02, rest)?;
        let (modulus, exponent) = (strip_zeros(modulus), strip_zeros(exponent));
        (!modulus.is_empty() && !exponent.is_empty()).then(|| Self {
            modulus: modulus.to_vec(),
            exponent: exponent.to_vec(),
        })
    }
}

/// What a television is recognised by after pairing: the SHA-256 of its public
/// key, in hex. The pairing secret binds to the key, so the key and not the
/// certificate around it is what is kept.
pub fn server_key_fingerprint(certificate: &[u8]) -> Option<String> {
    let key = RsaPublic::from_certificate(certificate)?;
    let mut hash = Sha256::new();
    hash.update(&key.modulus);
    hash.update(&key.exponent);
    Some(hash.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

// ── Pairing (port 6467) ─────────────────────────────────────────────────────

/// `OuterMessage.Status`.
const STATUS_OK: u64 = 200;
const STATUS_BAD_SECRET: u64 = 402;

/// `Options.Encoding { HEXADECIMAL, 6 }`.
fn hex_encoding() -> Vec<u8> {
    let mut out = Vec::new();
    put_uint(&mut out, 1, 3);
    put_uint(&mut out, 2, 6);
    out
}

const ROLE_INPUT: u64 = 1;

/// Where a pairing has got to.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PairingStage {
    /// The hello and the options are being exchanged.
    Opening,
    /// The television is showing its code.
    CodeShown,
    /// The proof is on its way.
    Proving,
    /// The television took it: the certificate is paired.
    Paired,
}

/// What a pairing does with what arrived.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PairingStep {
    pub send: Vec<u8>,
    pub stage: PairingStage,
}

/// Why a pairing stopped, or why a code was not sent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PairingError {
    /// Not the six characters 0-9 and A-F, or not the ones on the screen. The
    /// television has not been told; another try is free.
    WrongCode,
    /// The television turned the code down, or the code expired.
    CodeRefused,
    /// Anything else the television answered with.
    Refused(String),
}

/// One pairing, over one TLS connection.
pub struct Pairing {
    client: RsaPublic,
    server: RsaPublic,
    deframer: Deframer,
    stage: PairingStage,
}

impl Pairing {
    /// `None` when either certificate holds no RSA key.
    pub fn new(client_certificate_pem: &str, server_certificate: &[u8]) -> Option<Self> {
        Some(Self {
            client: RsaPublic::from_certificate(&certificate_der(client_certificate_pem)?)?,
            server: RsaPublic::from_certificate(server_certificate)?,
            deframer: Deframer::default(),
            stage: PairingStage::Opening,
        })
    }

    pub fn stage(&self) -> PairingStage {
        self.stage
    }

    fn outer(field: u32, message: &[u8]) -> Vec<u8> {
        let mut out = Vec::new();
        put_uint(&mut out, 1, 2);
        put_uint(&mut out, 2, STATUS_OK);
        put_bytes(&mut out, field, message);
        framed(&out)
    }

    /// The PairingRequest that opens it. `client_name` is what the television
    /// shows.
    pub fn hello(&self, client_name: &str) -> Vec<u8> {
        let mut request = Vec::new();
        put_bytes(&mut request, 1, SERVICE_NAME.as_bytes());
        put_bytes(&mut request, 2, client_name.as_bytes());
        Self::outer(10, &request)
    }

    pub fn receive(&mut self, data: &[u8]) -> Result<PairingStep, PairingError> {
        let refused = |e: ProtocolError| PairingError::Refused(e.to_string());
        let mut send = Vec::new();
        for message in self.deframer.push(data).map_err(refused)? {
            let message = Fields::parse(&message).map_err(refused)?;
            match message.number(2) {
                Some(STATUS_OK) => {}
                Some(STATUS_BAD_SECRET) => return Err(PairingError::CodeRefused),
                status => {
                    return Err(PairingError::Refused(match status {
                        Some(status) => format!("status {status}"),
                        None => "no status".to_string(),
                    }))
                }
            }
            if message.blob(11).is_some() {
                // The spec's prose puts the encoding under
                // `output_encodings`; this client enters the code, and the
                // clients in use send `input_encodings` (field 1).
                let mut options = Vec::new();
                put_bytes(&mut options, 1, &hex_encoding());
                put_uint(&mut options, 3, ROLE_INPUT);
                send.extend(Self::outer(20, &options));
            } else if message.blob(20).is_some() {
                let mut configuration = Vec::new();
                put_bytes(&mut configuration, 1, &hex_encoding());
                put_uint(&mut configuration, 2, ROLE_INPUT);
                send.extend(Self::outer(30, &configuration));
            } else if message.blob(31).is_some() {
                if self.stage == PairingStage::Opening {
                    self.stage = PairingStage::CodeShown;
                }
            } else if message.blob(41).is_some() {
                if self.stage != PairingStage::Proving {
                    return Err(PairingError::Refused("an answer to no code".into()));
                }
                self.stage = PairingStage::Paired;
            } else {
                return Err(PairingError::Refused("a message out of turn".into()));
            }
        }
        Ok(PairingStep {
            send,
            stage: self.stage,
        })
    }

    /// The Secret that proves the code on the screen was read. The code's
    /// first byte must be the hash's, which catches a slip before the
    /// television hears of it.
    pub fn enter_code(&mut self, code: &str) -> Result<Vec<u8>, PairingError> {
        if self.stage != PairingStage::CodeShown {
            return Err(PairingError::Refused("the TV is not showing a code".into()));
        }
        let digits: Vec<u8> = code
            .chars()
            .filter(|c| !c.is_whitespace())
            .map(|c| c.to_digit(16).map(|d| d as u8))
            .collect::<Option<_>>()
            .ok_or(PairingError::WrongCode)?;
        let &[a, b, c, d, e, f] = digits.as_slice() else {
            return Err(PairingError::WrongCode);
        };
        let secret = Sha256::new()
            .chain_update(&self.client.modulus)
            .chain_update(&self.client.exponent)
            .chain_update(&self.server.modulus)
            .chain_update(&self.server.exponent)
            .chain_update([c << 4 | d, e << 4 | f])
            .finalize();
        if secret[0] != a << 4 | b {
            return Err(PairingError::WrongCode);
        }
        self.stage = PairingStage::Proving;
        let mut message = Vec::new();
        put_bytes(&mut message, 1, &secret);
        Ok(Self::outer(40, &message))
    }
}

// ── The remote session (port 6466) ──────────────────────────────────────────

/// `code1` bits: PING, KEY, IME, POWER, VOLUME and APP_LINK. IME is what makes
/// the television report the app in front. No voice, since nothing here sends
/// it.
const FEATURE_KEY: u64 = 2;
const FEATURE_APP_LINK: u64 = 512;
const WANTED_FEATURES: u64 = 1 | FEATURE_KEY | 4 | 32 | 64 | FEATURE_APP_LINK;

/// The command that opens an app, which [`RemoteSession::launch`] sends.
pub const LAUNCH_COMMAND: &str = "launch_app";

/// Longer than any deep link worth typing.
const MAX_APP_LINK: usize = 2048;

/// `RemoteDirection.SHORT`: a press and its release.
const SHORT: u64 = 3;

/// What an open session does with what arrived.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SessionStep {
    pub send: Vec<u8>,
    /// The television has finished its hello and takes keys.
    pub ready: bool,
    /// Every reading it has pushed so far.
    pub readings: Vec<(String, String)>,
    /// It reported an error with something it was sent.
    pub complained: bool,
}

/// One remote session, over one TLS connection.
#[derive(Debug, Default)]
pub struct RemoteSession {
    deframer: Deframer,
    features: Option<u64>,
    ready: bool,
    readings: Vec<(String, String)>,
}

impl RemoteSession {
    pub fn new() -> Self {
        Self::default()
    }

    fn read(&mut self, field: &str, value: String) {
        match self.readings.iter_mut().find(|(name, _)| name == field) {
            Some((_, held)) => *held = value,
            None => self.readings.push((field.to_string(), value)),
        }
    }

    pub fn receive(&mut self, data: &[u8]) -> Result<SessionStep, ProtocolError> {
        let mut send = Vec::new();
        let mut complained = false;
        for message in self.deframer.push(data)? {
            let message = Fields::parse(&message)?;
            let mut reply = Vec::new();
            if let Some(configure) = message.message(1)? {
                let features = WANTED_FEATURES & configure.number(1).unwrap_or(0);
                self.features = Some(features);
                let mut info = Vec::new();
                put_uint(&mut info, 3, 1);
                put_bytes(&mut info, 4, b"1");
                put_bytes(&mut info, 5, SERVICE_NAME.as_bytes());
                put_bytes(&mut info, 6, b"1.0.0");
                let mut configure = Vec::new();
                put_uint(&mut configure, 1, features);
                put_bytes(&mut configure, 2, &info);
                put_bytes(&mut reply, 1, &configure);
            } else if message.blob(2).is_some() {
                let mut active = Vec::new();
                put_uint(&mut active, 1, self.features.unwrap_or(0));
                put_bytes(&mut reply, 2, &active);
                self.ready = true;
            } else if let Some(ping) = message.message(8)? {
                let mut pong = Vec::new();
                put_uint(&mut pong, 1, ping.number(1).unwrap_or(0));
                put_bytes(&mut reply, 9, &pong);
            } else if let Some(inject) = message.message(20)? {
                if let Some(app) = inject.message(1)? {
                    let package = app.text(12);
                    if !package.is_empty() {
                        self.read(FIELD_APP, package);
                    }
                }
            } else if let Some(start) = message.message(40)? {
                self.ready = true;
                let on = start.number(1).unwrap_or(0) != 0;
                self.read(FIELD_ON, on.to_string());
            } else if let Some(volume) = message.message(50)? {
                // proto3 leaves a zero out, so an absent level is a level.
                let number = |field| volume.number(field).unwrap_or(0).to_string();
                self.read(FIELD_VOLUME, number(7));
                self.read(FIELD_VOLUME_MAX, number(6));
                let muted = volume.number(8).unwrap_or(0) != 0;
                self.read(FIELD_MUTED, muted.to_string());
            } else if message.blob(3).is_some() {
                complained = true;
            }
            if !reply.is_empty() {
                send.extend(framed(&reply));
            }
        }
        Ok(SessionStep {
            send,
            ready: self.ready,
            readings: self.readings.clone(),
            complained,
        })
    }

    /// One press of the key a command names.
    pub fn press(&self, command_name: &str) -> Result<Vec<u8>, ProtocolError> {
        let code = key_code(command_name).ok_or_else(|| ProtocolError::CommandNotFound {
            uuid: super::TOP_LEVEL_COMMANDS.to_string(),
            command: command_name.to_string(),
        })?;
        self.takes(FEATURE_KEY, "this television takes no remote keys")?;
        let mut key = Vec::new();
        put_uint(&mut key, 1, u64::from(code));
        put_uint(&mut key, 2, SHORT);
        let mut message = Vec::new();
        put_bytes(&mut message, 10, &key);
        Ok(framed(&message))
    }

    /// Open the app registered for a link, or named by its package.
    pub fn launch(&self, app_link: &str) -> Result<Vec<u8>, ProtocolError> {
        let link = app_link.trim();
        if link.is_empty() || link.len() > MAX_APP_LINK || link.chars().any(char::is_control) {
            return Err(ProtocolError::ParameterValueInvalid {
                name: "app_link".to_string(),
                value: String::new(),
                reason: "it is not an app link or a package name".to_string(),
            });
        }
        self.takes(FEATURE_APP_LINK, "this television opens no app links")?;
        let mut request = Vec::new();
        put_bytes(&mut request, 1, link.as_bytes());
        let mut message = Vec::new();
        put_bytes(&mut message, 90, &request);
        Ok(framed(&message))
    }

    fn takes(&self, feature: u64, otherwise: &str) -> Result<(), ProtocolError> {
        let why = if !self.ready {
            "the session is not open yet"
        } else if self.features.is_some_and(|f| f & feature == 0) {
            otherwise
        } else {
            return Ok(());
        };
        Err(ProtocolError::UnsupportedCommandEncoding(why.to_string()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_fixtures::hex;

    // Throwaway certificates made with `openssl req -x509` for these tests.
    const CLIENT: &str = include_str!("../../../test/fixtures/android_tv_tls/client.crt");
    const SERVER: &str = include_str!("../../../test/fixtures/android_tv_tls/server.crt");

    // Messages below were encoded by `protoc` from the two published .proto
    // files, and the secret computed in Python from the two certificates.
    const HELLO: &str = "19080210c80152120a0961747672656d6f7465120550686f6e65";
    const HELLO_ACK: &str = "0b080210c8015a040a025456";
    const OPTIONS: &str = "10080210c801a201080a04080310061801";
    const TV_OPTIONS: &str = "10080210c801a201081204080310061802";
    const CONFIGURATION: &str = "10080210c801f201080a04080310061001";
    const CONFIGURATION_ACK: &str = "08080210c801fa0100";
    const SECRET_ACK: &str = "0b080210c801ca02030a0178";
    const BAD_SECRET: &str = "050802109203";
    const CODE: &str = "3AA1B2";
    const SECRET: &str = "3a2fa4e2c81bad68d60bebc5070851ea859ce3787ed64dba2284528f98322206";
    const SERVER_FINGERPRINT: &str =
        "0b7311afe0686489329fa2abbb4e6c74848c2b8120cab992b7e600db033b1005";

    const CONFIGURE: &str = "1d0a1b08ee0412160a03426f78120441636d6518012201312a0170320136";
    const CONFIGURE_REPLY: &str = "1e0a1c08e604121718012201312a0961747672656d6f74653205312e302e30";
    const SET_ACTIVE: &str = "021200";
    const SET_ACTIVE_REPLY: &str = "05120308e604";
    const STARTED: &str = "05c202020801";
    const STOPPED: &str = "03c20200";
    const APP: &str = "18a201150a130803620f636f6d2e6578616d706c652e617070";
    const VOLUME: &str = "0c9203091a0178306438254001";
    const PING: &str = "07420508ac021007";
    const PONG: &str = "054a0308ac02";
    const HDMI_1: &str = "07520508f3011003";
    const ERROR: &str = "041a020801";

    fn pairing() -> Pairing {
        Pairing::new(CLIENT, &certificate_der(SERVER).unwrap()).unwrap()
    }

    fn showing_a_code() -> Pairing {
        let mut pairing = pairing();
        assert_eq!(pairing.hello("Phone"), hex(HELLO));
        let step = pairing.receive(&hex(HELLO_ACK)).unwrap();
        assert_eq!(step.send, hex(OPTIONS));
        assert_eq!(step.stage, PairingStage::Opening);
        let step = pairing.receive(&hex(TV_OPTIONS)).unwrap();
        assert_eq!(step.send, hex(CONFIGURATION));
        let step = pairing.receive(&hex(CONFIGURATION_ACK)).unwrap();
        assert!(step.send.is_empty());
        assert_eq!(step.stage, PairingStage::CodeShown);
        pairing
    }

    #[test]
    fn a_pairing_proves_the_code_on_the_screen() {
        let mut pairing = showing_a_code();
        // A slip is caught here and costs nothing.
        for wrong in ["", "12345", "00A1B2", "GGA1B2", "1234567"] {
            assert_eq!(pairing.enter_code(wrong), Err(PairingError::WrongCode));
        }
        let sent = pairing.enter_code(&CODE.to_lowercase()).unwrap();
        assert!(sent.ends_with(&hex(SECRET)));
        let step = pairing.receive(&hex(SECRET_ACK)).unwrap();
        assert_eq!(step.stage, PairingStage::Paired);
    }

    #[test]
    fn a_refused_code_and_answers_out_of_turn_stop_a_pairing() {
        let mut pairing = showing_a_code();
        assert!(matches!(
            pairing.receive(&hex(SECRET_ACK)),
            Err(PairingError::Refused(_))
        ));
        let mut pairing = showing_a_code();
        pairing.enter_code(CODE).unwrap();
        assert_eq!(
            pairing.receive(&hex(BAD_SECRET)),
            Err(PairingError::CodeRefused)
        );
        assert!(self::pairing().enter_code(CODE).is_err());
    }

    #[test]
    fn a_television_is_known_by_its_key() {
        let der = certificate_der(SERVER).unwrap();
        assert_eq!(
            server_key_fingerprint(&der).as_deref(),
            Some(SERVER_FINGERPRINT)
        );
        for cut in 0..der.len().min(400) {
            let _ = server_key_fingerprint(&der[..cut]);
        }
        assert_eq!(server_key_fingerprint(b"not a certificate"), None);
    }

    #[test]
    fn a_session_answers_the_hello_and_the_pings() {
        let mut session = RemoteSession::new();
        assert!(session.press("press_home").is_err());
        let step = session.receive(&hex(CONFIGURE)).unwrap();
        assert_eq!(step.send, hex(CONFIGURE_REPLY));
        assert!(!step.ready);
        let step = session.receive(&hex(SET_ACTIVE)).unwrap();
        assert_eq!(step.send, hex(SET_ACTIVE_REPLY));
        assert!(step.ready);
        assert_eq!(session.receive(&hex(PING)).unwrap().send, hex(PONG));
        assert_eq!(session.press("press_input_hdmi1").unwrap(), hex(HDMI_1));
        assert!(session.press(LAUNCH_COMMAND).is_err());
        assert!(session.receive(&hex(ERROR)).unwrap().complained);
    }

    #[test]
    fn an_app_link_is_one_message_whatever_its_length() {
        let mut session = RemoteSession::new();
        assert!(session.launch("plex://").is_err());
        session.receive(&hex(CONFIGURE)).unwrap();
        session.receive(&hex(SET_ACTIVE)).unwrap();
        assert_eq!(
            session.launch(" plex:// ").unwrap(),
            hex("0cd205090a07706c65783a2f2f")
        );
        // Past 127 bytes every length takes two.
        let long = "a".repeat(200);
        let want = [hex("cf01d205cb010ac801"), long.clone().into_bytes()].concat();
        assert_eq!(session.launch(&long).unwrap()[..], want[..]);
        for bad in ["", "  ", "plex://\nx", &"a".repeat(MAX_APP_LINK + 1)] {
            assert!(session.launch(bad).is_err());
        }
        // A television that never offered to open links is not sent one.
        let mut session = RemoteSession::new();
        session.receive(&hex("060a04086e1200")).unwrap();
        session.receive(&hex(SET_ACTIVE)).unwrap();
        assert!(session.press("press_home").is_ok());
        assert!(session.launch("plex://").is_err());
    }

    #[test]
    fn pushed_state_is_kept_however_the_stream_is_cut() {
        let stream = hex(&[STARTED, APP, VOLUME].concat());
        let want = [
            (FIELD_ON, "true"),
            (FIELD_APP, "com.example.app"),
            (FIELD_VOLUME, "37"),
            (FIELD_VOLUME_MAX, "100"),
            (FIELD_MUTED, "true"),
        ]
        .map(|(name, value)| (name.to_string(), value.to_string()));
        for size in [1, 2, 7, stream.len()] {
            let mut session = RemoteSession::new();
            let mut last = SessionStep::default();
            for piece in stream.chunks(size) {
                last = session.receive(piece).unwrap();
            }
            assert_eq!(last.readings, want, "pieces of {size}");
            let off = session.receive(&hex(STOPPED)).unwrap();
            assert_eq!(off.readings[0].1, "false");
        }
    }

    #[test]
    fn a_broken_stream_is_an_error_and_not_a_wait() {
        assert!(RemoteSession::new().receive(&[0xFF; 12]).is_err());
        assert!(RemoteSession::new()
            .receive(&[0xFF, 0xFF, 0xFF, 0x7F])
            .is_err());
        // A field that claims more than its message holds.
        assert!(RemoteSession::new()
            .receive(&[3, 0x0A, 0x7F, 0x00])
            .is_err());
    }

    #[test]
    fn dates_are_civil() {
        assert_eq!(der_time(951_782_400)[2..], *b"000229000000Z");
        assert_eq!(der_time(1_798_329_599)[2..], *b"261226235959Z");
    }

    #[test]
    fn a_made_certificate_is_signed_by_its_own_key() {
        use rsa::pkcs1v15::{Signature, VerifyingKey};
        use rsa::pkcs8::DecodePrivateKey;
        use rsa::signature::Verifier;
        let made = generate_identity().unwrap();
        assert!(!format!("{made:?}").contains("BEGIN"));
        let certificate = certificate_der(&made.certificate_pem).unwrap();
        let key = PrivateKey::from_pkcs8_pem(&made.private_key_pem).unwrap();
        let public = RsaPublic::from_certificate(&certificate).unwrap();
        assert_eq!(public.modulus.len(), 256);
        assert_eq!(public.modulus, key.n_bytes().to_vec());
        assert_eq!(public.exponent, [1, 0, 1]);
        let (_, body, _) = take_der(&certificate).unwrap();
        let (_, signed, rest) = take_der(body).unwrap();
        let signed = der(SEQUENCE, signed);
        let (_, _, rest) = take_der(rest).unwrap();
        let (_, signature, _) = take_der(rest).unwrap();
        VerifyingKey::<Sha256>::new(key.to_public_key())
            .verify(&signed, &Signature::try_from(&signature[1..]).unwrap())
            .unwrap();
        if let Ok(path) = std::env::var("ANDROID_TV_CERT_OUT") {
            std::fs::write(path, &made.certificate_pem).unwrap();
        }
    }

    #[test]
    fn a_spec_describing_the_protocol_is_adopted() {
        let yaml = r#"
device:
  name: "TV"
  manufacturer: "M"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "tv"
  transport: "tls"
protocol_details:
  androidtv_remote_v2:
    transport: "TLS"
commands:
  press_home:
    description: "Home"
  launch_app:
    description: "Launch"
entities:
  - platform: "button"
    name: "Home"
    commands: { press: "press_home" }
  - platform: "button"
    name: "App"
    commands: { press: "launch_app" }
  - platform: "sensor"
    name: "Volume"
    notes: "Pushed as remote_set_volume_level { volume_level }."
"#;
        let spec = crate::spec::parser::parse_device_spec(yaml).unwrap();
        assert_eq!(spec.protocol_handler.as_deref(), Some(HANDLER_NAME));
        let home = crate::spec::bindings::resolve_network_actions(&spec, &spec.entities[0]);
        assert_eq!(home[0].transport, HANDLER_NAME);
        // Opening an app is no key: it needs to be told which.
        assert!(
            crate::spec::bindings::resolve_network_actions(&spec, &spec.entities[1]).is_empty()
        );
        assert_eq!(
            spec.entities[2].state_command.as_deref(),
            Some(STATE_COMMAND)
        );
        let bare = yaml.replace("androidtv_remote_v2", "something_else");
        let bare = crate::spec::parser::parse_device_spec(&bare).unwrap();
        assert_eq!(bare.protocol_handler, None);
    }
}
