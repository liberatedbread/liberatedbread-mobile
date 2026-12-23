// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Casambi lighting networks, both generations, as
//! `casambi-classic-ble.yaml` (network protocols 5-9) and
//! `casambi-evolution-ble.yaml` (10-11) state them. The vectors in the tests
//! are those specs' `protocol_details.test_vectors`.
//!
//! One node is the way in to the whole network: connect to any fixture, prove
//! you hold the network's key, and address an operation to every light, one
//! light, a group or a scene.
//!
//! ```text
//! Classic   read 0001 = hash[8] [unit flags mtu protocol flags]
//!           write 0001 = 2 | CMAC(key, hash|seq|payload)[4] | seq u16be | payload
//! Evolution read 0001 = 1 | version | mtu | unit u16be | flags u16be | nonce[16]
//!           node → 2 | X le | Y le,  client → 2 | X le | Y le | 0d,  node → 3
//!           then counter u32le | AES-CTR(payload) | CMAC(counter|ciphertext)
//! ```
//!
//! # Where the line is
//!
//! The same place as [`super::mattel_mpid`]. [`bind_handler`] gives the
//! session characteristic commands whose templates are a small BODY this
//! module defines, one shape for both generations, so the generic encoder and
//! the light card need no idea of Casambi. Dart's `CasambiBleService` runs the
//! handshake and calls [`seal`] on every body. A body that reached the radio
//! without that layer carries no signature, and a node ignores it.
//!
//! What is not here: decoding light state, which needs the fixture definition
//! of every light, and everything the specs mark as a manager's job.
//!
//! None of this has been run against a fixture.

use aes::cipher::{BlockCipherEncrypt, KeyInit};
use p256::elliptic_curve::sec1::ToSec1Point;
use sha2::{Digest, Sha256};

use crate::codec::types::CASAMBI_SCHEME;
use crate::error::ProtocolError;
use crate::spec::types::{Characteristic, Command, DeviceSpec};

pub const CLASSIC_HANDLER: &str = "casambi_classic";
pub const EVOLUTION_HANDLER: &str = "casambi_evolution";
pub const SERVICE_UUID: &str = "0000fe4d-0000-1000-8000-00805f9b34fb";
/// The characteristic both sessions live on.
pub const SESSION_UUID: &str = "c9ffde48-ca5a-0001-ab83-8f519b482f77";

const TAG: usize = 16;

// The bodies: an operation and its values, before a target or a generation.
const OP_LEVEL: u8 = 1;
const OP_RESTORE: u8 = 2;
const OP_TEMPERATURE: u8 = 3;
const OP_COLOR: u8 = 4;

/// Colour temperature is not bounded by the network, only by each fixture,
/// and no fixture is known here. This is the range of the spec's own example
/// fixture; a light that reaches less far clamps it.
const COMMANDS: &str = r#"
turn_on:
  description: "Turn on, at the level the light last had."
  value: [2]
turn_off:
  description: "Turn off."
  value: [1, 0]
set_brightness:
  description: "Set the brightness."
  template: [1, "{level}"]
  parameters:
    level: {type: "uint8", min: 0, max: 255}
set_color_temperature:
  description: "Set the white's colour temperature. Lights without a tunable white ignore it."
  template: [3, "{kelvin}"]
  parameters:
    kelvin: {type: "uint8", min: 54, max: 130, scale: 50, unit: "K"}
set_color:
  description: "Set the colour. Lights without colour ignore it."
  template: [4, "{red}", "{green}", "{blue}"]
  parameters:
    red: {type: "uint8", min: 0, max: 255}
    green: {type: "uint8", min: 0, max: 255}
    blue: {type: "uint8", min: 0, max: 255}
"#;

fn invalid(reason: impl Into<String>) -> ProtocolError {
    ProtocolError::InvalidFraming {
        reason: reason.into(),
    }
}

/// Which network protocols a spec says it covers, from its `scope` block.
fn scope_of(spec: &DeviceSpec) -> Option<&'static str> {
    let versions: Vec<u64> = spec
        .extensions
        .get("protocol_details")?
        .get("scope")?
        .get("network_protocols")?
        .as_sequence()?
        .iter()
        .map(|v| v.as_u64())
        .collect::<Option<_>>()?;
    match versions.as_slice() {
        [] => None,
        v if v.iter().all(|v| (5..=9).contains(v)) => Some(CLASSIC_HANDLER),
        v if v.iter().all(|v| (10..=11).contains(v)) => Some(EVOLUTION_HANDLER),
        _ => None,
    }
}

fn is_session_channel(service: &str, c: &Characteristic) -> bool {
    service.eq_ignore_ascii_case(SERVICE_UUID) && c.uuid.eq_ignore_ascii_case(SESSION_UUID)
}

/// Adopt a spec that describes one of the two sessions and declares no
/// commands, because no table of bytes could hold them.
pub fn bind_handler(spec: &mut DeviceSpec) {
    if spec.protocol_handler.is_some() {
        return;
    }
    let Some(handler) = scope_of(spec) else {
        return;
    };
    let Some(session) = spec
        .services
        .iter_mut()
        .flat_map(|s| {
            let uuid = s.uuid.clone();
            s.characteristics
                .iter_mut()
                .filter(move |c| is_session_channel(&uuid, c))
        })
        .find(|c| {
            c.commands
                .as_ref()
                .is_none_or(|commands| commands.is_empty())
        })
    else {
        return;
    };
    let Ok(commands) = serde_yaml::from_str::<indexmap::IndexMap<String, Command>>(COMMANDS) else {
        debug_assert!(false, "unparseable Casambi commands");
        return;
    };
    let names: Vec<String> = commands.keys().cloned().collect();
    let mut framing = serde_yaml::Mapping::new();
    framing.insert("scheme".into(), CASAMBI_SCHEME.into());
    session.framing = Some(serde_yaml::Value::Mapping(framing));
    session.commands = Some(commands);

    // The spec's one light stands for each light the network turns out to
    // have. Which of them a command reaches is the session's business, so
    // here it is one light.
    for entity in &mut spec.entities {
        if entity.platform.as_deref() == Some("light") && entity.commands.is_empty() {
            entity.name = "Lights".to_string();
            entity.extensions.remove("instances");
            for name in &names {
                entity.commands.insert(name.clone(), name.as_str().into());
            }
        }
    }
    identify(spec);
    // Session steps written for a client that has a key; the session layer
    // is that client.
    spec.initialization.clear();
    spec.protocol_handler = Some(handler.to_string());
    // The specs say "identify only" because no consumer had this session.
    spec.device.integration = Some("supported".to_string());
}

/// Say how to recognise a node, which both specs leave out because a matcher
/// that sees only a company id and a service cannot tell the generations
/// apart. A masked matcher can: the network's protocol is five bits of the
/// advertisement, at the offsets the specs' `advertisements` block states.
///
/// After connecting there is only the service to go by, so both specs match
/// and the app asks. Either answer works: the session reads the generation
/// from the node ([`read_hello`]).
fn identify(spec: &mut DeviceSpec) {
    let matchers = advertisement_matchers(spec).unwrap_or_default();
    let device = &mut spec.device;
    if device.identification.is_none() {
        device.identification = serde_yaml::from_str("{}").ok();
    }
    if let Some(identification) = device.identification.as_mut() {
        identification
            .service_uuids
            .get_or_insert_with(|| vec![SERVICE_UUID.to_string()]);
    }
    if matchers.is_empty() {
        return;
    }
    let discovery = device
        .extensions
        .entry("discovery".to_string())
        .or_insert_with(|| serde_yaml::Mapping::new().into());
    if let Some(discovery) = discovery.as_mapping_mut() {
        if !discovery.contains_key("methods") {
            discovery.insert("methods".into(), matchers.into());
        }
    }
}

/// One `ble_scan` method per protocol version and record shape.
fn advertisement_matchers(spec: &DeviceSpec) -> Option<Vec<serde_yaml::Value>> {
    let adverts = spec
        .extensions
        .get("protocol_details")?
        .get("advertisements")?;
    let company = adverts.get("company_id")?.as_u64()?;
    let versions = adverts
        .get("network_record")?
        .get("accepted_versions")?
        .as_sequence()?;
    let mut methods = Vec::new();
    for record in ["network_record", "unit_record"] {
        let Some(record) = adverts.get(record) else {
            continue;
        };
        let number = |name: &str| record.get(name).and_then(|v| v.as_u64());
        let (Some(offset), Some(mask)) = (number("version_byte_offset"), number("version_mask"))
        else {
            continue;
        };
        // An advertisement is 31 bytes; an offset past that is not one.
        if offset > 31 || mask == 0 || mask > 0xFF {
            continue;
        }
        let lead = "00".repeat(offset as usize);
        for version in versions.iter().filter_map(|v| v.as_u64()) {
            let method = format!(
                "type: ble_scan\nble:\n  manufacturer_data:\n    company_id: {company}\n    \
                 match: masked\n    pattern: \"{lead}{:02x}\"\n    mask: \"{lead}{mask:02x}\"\n",
                version & 0xFF
            );
            methods.extend(serde_yaml::from_str(&method).ok());
        }
    }
    Some(methods)
}

/// The company Casambi nodes advertise under.
const COMPANY_ID: u16 = 0x03C3;

/// The 12 hex digits of the network a node advertises, which is what the
/// network's owner signs in to. `None` for any other advertisement.
pub fn advertised_network(company_id: u16, payload: &[u8]) -> Option<String> {
    // A network's own record, or one light's: address, fixture, vendor,
    // firmware and update state come first there.
    let (at, version) = match payload.len() {
        7 => (0, 6),
        23 => (12, 19),
        _ => return None,
    };
    if company_id != COMPANY_ID || !(5..=11).contains(&(payload[version] & 0x1F)) {
        return None;
    }
    Some(
        payload[at..at + 6]
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect(),
    )
}

/// The body as rendered: the session layer adds everything around it.
pub fn fragment_packet(request: super::image_upload::FragmentRequest<'_>) -> Vec<Vec<u8>> {
    vec![request.packet.to_vec()]
}

/// What reading the session characteristic said.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Hello {
    pub evolution: bool,
    /// Classic's connection hash (8 bytes) or Evolution's nonce (16).
    pub nonce: Vec<u8>,
}

/// Read a node's greeting. The two generations are told apart by length, and
/// an Evolution node says its protocol outright.
pub fn read_hello(bytes: &[u8]) -> Result<Hello, ProtocolError> {
    let unsupported = |protocol: u8| {
        invalid(format!(
            "this network uses Casambi protocol {protocol}, which this app does not know"
        ))
    };
    match bytes.len() {
        8 => {}
        13 => {
            if !(5..=9).contains(&bytes[11]) {
                return Err(unsupported(bytes[11]));
            }
            if bytes[10] == 0 {
                return Err(invalid("the node says it takes no data at all"));
            }
        }
        23 if bytes[0] == 1 => {
            let protocol = bytes[1] & 0x1F;
            if !(10..=11).contains(&protocol) {
                return Err(unsupported(protocol));
            }
            let mtu = u16::from(bytes[2]);
            if mtu == 0 || bytes[3] != 0 {
                return Err(invalid("the node's information packet does not add up"));
            }
            return Ok(Hello {
                evolution: true,
                nonce: bytes[7..].to_vec(),
            });
        }
        length => {
            return Err(invalid(format!(
                "a Casambi node does not open with {length} bytes"
            )))
        }
    }
    Ok(Hello {
        evolution: false,
        nonce: bytes[..8].to_vec(),
    })
}

/// What an operation is addressed to.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Target {
    Network,
    Unit(u8),
    Group(u8),
    Scene(u8),
}

impl Target {
    /// `(low byte, high byte)` of an Evolution target word.
    fn evolution(self) -> [u8; 2] {
        match self {
            Target::Network => [0, 0],
            Target::Unit(id) => [id, 1],
            Target::Group(id) => [id, 2],
            Target::Scene(id) => [id, 4],
        }
    }

    fn id(self) -> Option<u8> {
        match self {
            Target::Network => None,
            Target::Unit(id) | Target::Group(id) | Target::Scene(id) => Some(id),
        }
    }
}

/// Everything around one sealed operation that is not the operation.
#[derive(Debug, Clone, Copy)]
pub struct Envelope<'a> {
    /// The visitor key on Classic, the agreed transport key on Evolution.
    pub key: &'a [u8; 16],
    /// [`Hello::nonce`].
    pub nonce: &'a [u8],
    /// Classic's packet sequence or Evolution's packet counter.
    pub counter: u32,
    /// The rolling 1..=255 number of the operation itself.
    pub origin: u8,
    pub target: Target,
}

/// Seal one body for the network `envelope` was opened on.
pub fn seal(
    evolution: bool,
    envelope: Envelope<'_>,
    body: &[u8],
) -> Result<Vec<u8>, ProtocolError> {
    if envelope.origin == 0 || envelope.target.id() == Some(0) {
        return Err(invalid("Casambi numbers operations and lights from 1"));
    }
    if matches!(envelope.target, Target::Scene(_))
        && !matches!(body.first(), Some(&(OP_LEVEL | OP_RESTORE)))
    {
        return Err(invalid(
            "a scene only takes on, off and brightness; pick a light or a group for colour",
        ));
    }
    if evolution {
        let mut plaintext = vec![7];
        plaintext.extend(invocation(envelope.origin, envelope.target, body)?);
        encrypt(envelope.key, envelope.nonce, envelope.counter, &plaintext)
    } else {
        let record = classic_record(envelope.origin, envelope.target, body)?;
        classic_sign(envelope.key, envelope.nonce, envelope.counter, &record)
    }
}

// ── Classic ───────────────────────────────────────────────────────────────

/// The first signed packet of a Classic session. The spec's `00 01 0b` is the
/// payload: sequence 1 goes in front of it like any other, which is what the
/// client the spec pins does.
pub fn classic_startup(key: &[u8; 16], hash: &[u8]) -> Result<Vec<u8>, ProtocolError> {
    classic_sign(key, hash, 1, &[0x00, 0x01, 0x0B])
}

fn classic_sign(
    key: &[u8; 16],
    hash: &[u8],
    counter: u32,
    payload: &[u8],
) -> Result<Vec<u8>, ProtocolError> {
    if hash.len() != 8 {
        return Err(invalid("a Classic connection hash is 8 bytes"));
    }
    // 65535 is followed by 1: zero is not a sequence number.
    let sequence = match counter {
        0 => return Err(invalid("a Classic sequence starts at 1")),
        n => ((n - 1) % 0xFFFF + 1) as u16,
    };
    let mut signed = hash.to_vec();
    signed.extend_from_slice(&sequence.to_be_bytes());
    signed.extend_from_slice(payload);
    let mut out = vec![2];
    out.extend_from_slice(&cmac(key, &signed)[..4]);
    out.extend_from_slice(&signed[8..]);
    Ok(out)
}

/// One operation record: `f0|len-1, type and flags, origin, [target],
/// lifetime, payload`.
fn classic_record(origin: u8, target: Target, body: &[u8]) -> Result<Vec<u8>, ProtocolError> {
    let (operation, payload): (u8, Vec<u8>) = match (body, target) {
        (&[OP_LEVEL, level], Target::Network) => (4, vec![level]),
        (&[OP_LEVEL, level], Target::Unit(_)) => (7, vec![level]),
        (&[OP_LEVEL, level], Target::Group(_)) => (26, vec![level]),
        (&[OP_LEVEL, level], Target::Scene(_)) => (1, vec![level]),
        (&[OP_RESTORE], Target::Scene(_)) => (1, vec![0xFF, 0, 0, 1]),
        (&[OP_RESTORE], Target::Network) => (4, vec![0xFF, 1, 0, 0, 1]),
        (&[OP_RESTORE], Target::Unit(_)) => (7, vec![0xFF, 1, 0, 0, 1]),
        (&[OP_RESTORE], Target::Group(_)) => (26, vec![0xFF, 1, 0, 0, 1]),
        (&[OP_TEMPERATURE, raw], Target::Network) => (5, vec![raw]),
        (&[OP_TEMPERATURE, raw], Target::Unit(_)) => (8, vec![raw]),
        (&[OP_TEMPERATURE, raw], Target::Group(_)) => (27, vec![raw]),
        (&[OP_COLOR, r, g, b], Target::Network) => (6, vec![r, g, b]),
        (&[OP_COLOR, r, g, b], Target::Unit(_)) => (9, vec![r, g, b]),
        (&[OP_COLOR, r, g, b], Target::Group(_)) => (28, vec![r, g, b]),
        _ => return Err(invalid("not an operation a Classic network takes")),
    };
    const ORIGIN_FOLLOWS: u8 = 0x40;
    const TARGET_FOLLOWS: u8 = 0x80;
    const LIFETIME: u8 = 200;
    let mut record = vec![0, operation | ORIGIN_FOLLOWS, origin];
    if let Some(id) = target.id() {
        record[1] |= TARGET_FOLLOWS;
        record.push(id);
    }
    record.push(LIFETIME);
    record.extend(payload);
    record[0] = 0xF0 | (record.len() - 1) as u8;
    Ok(record)
}

// ── Evolution ─────────────────────────────────────────────────────────────

/// What agreeing a key with an Evolution node produced.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Agreement {
    pub transport_key: [u8; 16],
    /// Our public key as it went out, which the node's proof covers.
    pub client_public: [u8; 64],
    /// The packet that answers the node's.
    pub reply: Vec<u8>,
}

/// Answer the node's public key with a fresh one of our own.
pub fn agree(node_packet: &[u8]) -> Result<Agreement, ProtocolError> {
    let mut scalar = [0u8; 32];
    // A random 256-bit number is a valid scalar all but once in 2^32.
    for _ in 0..8 {
        getrandom::fill(&mut scalar).map_err(|_| invalid("no randomness to make a key from"))?;
        if let Ok(secret) = p256::SecretKey::from_slice(&scalar) {
            return agree_with(node_packet, &secret);
        }
    }
    Err(invalid("could not make a key"))
}

fn agree_with(node_packet: &[u8], secret: &p256::SecretKey) -> Result<Agreement, ProtocolError> {
    let [2, coordinates @ ..] = node_packet else {
        return Err(invalid("the node did not offer a key"));
    };
    if coordinates.len() != 64 {
        return Err(invalid("the node's key is not 64 bytes"));
    }
    let mut sec1 = vec![4];
    sec1.extend(coordinates[..32].iter().rev());
    sec1.extend(coordinates[32..].iter().rev());
    let node = p256::PublicKey::from_sec1_bytes(&sec1)
        .map_err(|_| invalid("the node's key is not a point on the curve"))?;
    let shared = p256::ecdh::diffie_hellman(secret.to_nonzero_scalar(), node.as_affine());
    let mut secret_le = shared.raw_secret_bytes().to_vec();
    secret_le.reverse();
    let digest = Sha256::digest(&secret_le);
    let mut transport_key = [0u8; 16];
    for (i, byte) in transport_key.iter_mut().enumerate() {
        *byte = digest[i] ^ digest[i + 16];
    }

    let ours = secret.public_key().to_sec1_point(false);
    let ours = ours.as_bytes();
    if ours.len() != 65 {
        return Err(invalid("could not write our key"));
    }
    let mut client_public = [0u8; 64];
    for i in 0..32 {
        client_public[i] = ours[32 - i];
        client_public[32 + i] = ours[64 - i];
    }
    // The capability byte the vendor app sends. The pinned Python client
    // sends 01 (SPECS_TO_FIX.md).
    let mut reply = vec![2];
    reply.extend_from_slice(&client_public);
    reply.push(0x0D);
    Ok(Agreement {
        transport_key,
        client_public,
        reply,
    })
}

/// The first encrypted packet: proof that we hold network key `key_id`.
pub fn authenticate(
    network_key: &[u8; 16],
    key_id: u8,
    nonce: &[u8],
    transport_key: &[u8; 16],
) -> Result<Vec<u8>, ProtocolError> {
    let mut plaintext = vec![4, key_id];
    plaintext.extend(
        Sha256::new()
            .chain_update(network_key)
            .chain_update(nonce)
            .chain_update(transport_key)
            .finalize(),
    );
    encrypt(transport_key, nonce, 1, &plaintext)
}

/// Check the node's answer to [`authenticate`]. An error says why this key
/// does not open the network.
pub fn check_access(
    payload: &[u8],
    network_key: &[u8; 16],
    client_public: &[u8; 64],
    transport_key: &[u8; 16],
) -> Result<(), ProtocolError> {
    let (&[5, role], proof) = payload
        .split_first_chunk::<2>()
        .ok_or_else(|| invalid("the node's answer is cut short"))?
    else {
        return Err(invalid("the node did not answer the sign-in"));
    };
    if role == 0 {
        return Err(invalid("the network refused this key"));
    }
    let expected = Sha256::new()
        .chain_update(network_key)
        .chain_update(client_public)
        .chain_update(transport_key)
        .finalize();
    if !same(proof, &expected) {
        return Err(invalid(
            "the node could not prove it belongs to this network",
        ));
    }
    Ok(())
}

/// Decrypt one packet from the node. `last_counter` is the counter of the
/// last one accepted: a repeat, or a jump past the window, is not opened.
pub fn open(
    transport_key: &[u8; 16],
    nonce: &[u8],
    last_counter: u32,
    frame: &[u8],
) -> Result<(u32, Vec<u8>), ProtocolError> {
    if frame.len() < 4 + TAG {
        return Err(invalid("too short to be an encrypted packet"));
    }
    let (covered, tag) = frame.split_at(frame.len() - TAG);
    let mut head = [0u8; 4];
    head.copy_from_slice(&covered[..4]);
    let counter = u32::from_le_bytes(head);
    if !same(tag, &cmac(transport_key, covered)) {
        return Err(invalid("a packet that is not from this session"));
    }
    let ahead = counter.checked_sub(last_counter);
    if !ahead.is_some_and(|n| (1..100).contains(&n)) {
        return Err(invalid("a packet that was already seen"));
    }
    let mut base = nonce_of(nonce)?;
    base[..4].copy_from_slice(&head);
    let mut payload = covered[4..].to_vec();
    ctr(transport_key, base, &mut payload);
    Ok((counter, payload))
}

fn encrypt(
    transport_key: &[u8; 16],
    nonce: &[u8],
    counter: u32,
    plaintext: &[u8],
) -> Result<Vec<u8>, ProtocolError> {
    let mut base = nonce_of(nonce)?;
    base[4..8].copy_from_slice(&counter.to_le_bytes());
    let mut payload = plaintext.to_vec();
    ctr(transport_key, base, &mut payload);
    let mut out = counter.to_le_bytes().to_vec();
    out.extend(payload);
    let tag = cmac(transport_key, &out);
    out.extend_from_slice(&tag);
    Ok(out)
}

fn nonce_of(nonce: &[u8]) -> Result<[u8; 16], ProtocolError> {
    nonce
        .try_into()
        .map_err(|_| invalid("an Evolution nonce is 16 bytes"))
}

/// One invocation: the nine-byte header, then the opcode's payload.
fn invocation(origin: u8, target: Target, body: &[u8]) -> Result<Vec<u8>, ProtocolError> {
    let (opcode, payload): (u8, Vec<u8>) = match *body {
        [OP_LEVEL, level] => (1, vec![level]),
        [OP_RESTORE] => (1, vec![0xFF, 5]),
        [OP_TEMPERATURE, raw] => (3, vec![raw]),
        [OP_COLOR, r, g, b] => (7, hue_saturation(r, g, b).to_vec()),
        _ => return Err(invalid("not an operation an Evolution network takes")),
    };
    const LIFETIME: u16 = 5;
    let header = LIFETIME << 11 | payload.len() as u16;
    let mut out = header.to_be_bytes().to_vec();
    out.extend_from_slice(&[opcode, 0, origin]);
    out.extend_from_slice(&target.evolution());
    out.extend_from_slice(&[0, 0]);
    out.extend(payload);
    Ok(out)
}

/// An RGB pick as Evolution's `hue u16le (0..=1023) | saturation`. How bright
/// the pick is stays with the brightness slider, which is its own operation.
fn hue_saturation(r: u8, g: u8, b: u8) -> [u8; 3] {
    let (r, g, b) = (f64::from(r), f64::from(g), f64::from(b));
    let max = r.max(g).max(b);
    let range = max - r.min(g).min(b);
    let sixths = if range == 0.0 {
        0.0
    } else if max == r {
        ((g - b) / range).rem_euclid(6.0)
    } else if max == g {
        (b - r) / range + 2.0
    } else {
        (r - g) / range + 4.0
    };
    let hue = (sixths / 6.0 * 1023.0).round() as u16;
    let saturation = if max == 0.0 { 0.0 } else { range / max };
    let [low, high] = hue.min(1023).to_le_bytes();
    [low, high, (saturation * 255.0).round() as u8]
}

// ── The published primitives ──────────────────────────────────────────────

/// AES-128-CTR with the block number in the nonce's last four bytes, little
/// end first.
fn ctr(key: &[u8; 16], nonce: [u8; 16], data: &mut [u8]) {
    let cipher = aes::Aes128::new(key.into());
    for (i, chunk) in data.chunks_mut(16).enumerate() {
        let mut pad = nonce;
        pad[12..].copy_from_slice(&(i as u32).to_le_bytes());
        cipher.encrypt_block((&mut pad).into());
        for (byte, key) in chunk.iter_mut().zip(pad) {
            *byte ^= key;
        }
    }
}

/// AES-CMAC (RFC 4493).
fn cmac(key: &[u8; 16], message: &[u8]) -> [u8; TAG] {
    let cipher = aes::Aes128::new(key.into());
    let double = |block: [u8; 16]| {
        let n = u128::from_be_bytes(block);
        (n << 1 ^ if n >> 127 == 1 { 0x87 } else { 0 }).to_be_bytes()
    };
    let mut zero = [0u8; 16];
    cipher.encrypt_block((&mut zero).into());
    let whole_key = double(zero);

    let last_start = message.len().saturating_sub(1) / 16 * 16;
    let (head, tail) = message.split_at(last_start);
    let mut last = [0u8; 16];
    last[..tail.len()].copy_from_slice(tail);
    let mask = if tail.len() == 16 {
        whole_key
    } else {
        last[tail.len()] = 0x80;
        double(whole_key)
    };
    let mut state = [0u8; 16];
    let mut absorb = |block: &[u8]| {
        for (s, b) in state.iter_mut().zip(block) {
            *s ^= b;
        }
        cipher.encrypt_block((&mut state).into());
    };
    head.chunks(16).for_each(&mut absorb);
    for (l, m) in last.iter_mut().zip(mask) {
        *l ^= m;
    }
    absorb(&last);
    state
}

/// Equality that takes as long whether or not it holds.
fn same(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0, |diff, (x, y)| diff | (x ^ y)) == 0
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(s: &str) -> Vec<u8> {
        (0..s.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
            .collect()
    }

    fn key(s: &str) -> [u8; 16] {
        hex(s).try_into().unwrap()
    }

    const VISITOR: &str = "0102030405060708090a0b0c0d0e0f10";
    const HASH: &str = "a1b2c3d4e5f60718";
    const TRANSPORT: &str = "3847b6e06aec7aafb91d40be2788dee7";
    const NONCE: &str = "000102030405060708090a0b0c0d0e0f";
    const NETWORK: &str = "101112131415161718191a1b1c1d1e1f";

    #[test]
    fn cmac_is_rfc_4493() {
        let k = key("2b7e151628aed2a6abf7158809cf4f3c");
        let message = hex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e5130c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710");
        for (length, tag) in [
            (0, "bb1d6929e95937287fa37d129b756746"),
            (16, "070a16b46b4d4144f79bdd9dd04a287c"),
            (40, "dfa66747de9ae63030ca32611497c827"),
            (64, "51f0bebf7e3b9d92fc49741779363cfe"),
        ] {
            assert_eq!(cmac(&k, &message[..length]).to_vec(), hex(tag));
        }
    }

    #[test]
    fn a_classic_packet_is_signed_the_way_the_vectors_are() {
        let sign =
            |n, payload: &str| classic_sign(&key(VISITOR), &hex(HASH), n, &hex(payload)).unwrap();
        assert_eq!(sign(1, "0301ff"), hex("021459c58300010301ff"));
        assert_eq!(sign(2, "04010bb8"), hex("02b6eea225000204010bb8"));
        // The startup packet is the same envelope: sequence, then payload.
        let startup = classic_startup(&key(VISITOR), &hex(HASH)).unwrap();
        assert_eq!(startup[5..], [0, 1, 0, 1, 0x0B]);
        // The sequence never reads zero.
        assert_eq!(sign(65_535, "")[5..], [0xFF, 0xFF]);
        assert_eq!(sign(65_536, "")[5..], [0, 1]);
    }

    #[test]
    fn classic_records_match_the_vectors() {
        use Target::*;
        for (target, body, want) in [
            (Network, vec![OP_LEVEL, 0xFF], "f44401c8ff"),
            (Unit(5), vec![OP_LEVEL, 0x80], "f5c70105c880"),
            (Group(10), vec![OP_LEVEL, 0x40], "f5da010ac840"),
            (Scene(12), vec![OP_LEVEL, 0xFF], "f5c1010cc8ff"),
            (Network, vec![OP_TEMPERATURE, 0x36], "f44501c836"),
            (Unit(5), vec![OP_TEMPERATURE, 0x36], "f5c80105c836"),
            (Group(10), vec![OP_TEMPERATURE, 0x36], "f5db010ac836"),
            (Network, vec![OP_COLOR, 0xFF, 0x80, 0], "f64601c8ff8000"),
            (Unit(5), vec![OP_COLOR, 0xFF, 0x80, 0], "f7c90105c8ff8000"),
            (Group(10), vec![OP_COLOR, 0xFF, 0x80, 0], "f7dc010ac8ff8000"),
        ] {
            assert_eq!(classic_record(1, target, &body).unwrap(), hex(want));
        }
    }

    #[test]
    fn an_evolution_key_is_agreed_from_the_vectors() {
        let mut one = [0u8; 32];
        one[31] = 1;
        let secret = p256::SecretKey::from_slice(&one).unwrap();
        let node = hex("0278996647fc480ba6351bf277e26989c0c31ab5040338528a7e4f038d187bf27cd17378229db7049e2982e93ce6ad7dbadb30749fc69a3d2940d08edb10557707");
        let agreed = agree_with(&node, &secret).unwrap();
        assert_eq!(agreed.transport_key, key(TRANSPORT));
        assert_eq!(
            agreed.client_public.to_vec(),
            hex("96c298d84539a1f4a033eb2d817d0377f240a463e5e6bcf847422ce1f2d1176bf551bf376840b6cbce5e316b5733ce2b169e0f7c4aebe78e9b7f1afee242e34f")
        );
        assert_eq!((agreed.reply.len(), agreed.reply[65]), (66, 0x0D));

        // Off the curve, short, or not an offer at all.
        let mut off = node.clone();
        off[1] ^= 1;
        for bad in [&off[..], &node[..64], &[3]] {
            assert!(agree(bad).is_err());
        }
        assert_ne!(
            agree(&node).unwrap().client_public,
            agree(&node).unwrap().client_public
        );
    }

    #[test]
    fn an_evolution_session_matches_the_vectors() {
        let (transport, nonce, network) = (key(TRANSPORT), hex(NONCE), key(NETWORK));
        assert_eq!(
            authenticate(&network, 7, &nonce, &transport).unwrap(),
            hex("010000002319ced9b8ceb9f0b6fbe831ecee5f28ca37285e6f3114408056809afb81be45eecce9175662b75fc70adb398f89c9278a47")
        );
        let envelope = Envelope {
            key: &transport,
            nonce: &nonce,
            counter: 2,
            origin: 1,
            target: Target::Unit(5),
        };
        assert_eq!(
            seal(true, envelope, &[OP_LEVEL, 0x80]).unwrap(),
            hex("02000000448ce7509b354f7213aef704cb440b5003e5ecb48d86a450314997")
        );

        let frame =
            hex("0900000037d42bcbe2ff4fb5f57308e77faa842193963abf9cf2aa2b250eb283f28d6d8cb7");
        let (counter, payload) = open(&transport, &nonce, 8, &frame).unwrap();
        assert_eq!(
            (counter, payload),
            (9, hex("06099f73112280800002020a2000020000"))
        );
        // A replay, a counter from too far on, and a changed byte.
        assert!(open(&transport, &nonce, 9, &frame).is_err());
        let mut changed = frame.clone();
        changed[6] ^= 1;
        assert!(open(&transport, &nonce, 8, &changed).is_err());
        assert!(open(&transport, &nonce, 8, &frame[..19]).is_err());
    }

    #[test]
    fn an_invocation_names_its_target_and_value() {
        let unit = Target::Unit(5);
        assert_eq!(
            invocation(1, unit, &[OP_TEMPERATURE, 0x36]).unwrap(),
            hex("28010300010501000036")
        );
        assert_eq!(
            invocation(1, Target::Network, &[OP_RESTORE]).unwrap(),
            hex("280201000100000000ff05")
        );
        // Hue is on a 1023-step circle and saturation on a byte.
        assert_eq!(hue_saturation(255, 0, 0), [0, 0, 255]);
        assert_eq!(hue_saturation(0, 255, 0), [0x55, 0x01, 255]);
        assert_eq!(hue_saturation(0, 0, 255), [0xAA, 0x02, 255]);
        assert_eq!(hue_saturation(255, 255, 255), [0, 0, 0]);
        assert_eq!(hue_saturation(0, 0, 0), [0, 0, 0]);
    }

    #[test]
    fn access_needs_a_role_and_the_right_proof() {
        let (network, transport, public) = (key(NETWORK), key(TRANSPORT), [9u8; 64]);
        let proof = Sha256::new()
            .chain_update(network)
            .chain_update(public)
            .chain_update(transport)
            .finalize();
        let answer = |role: u8, proof: &[u8]| [&[5, role], proof].concat();
        let check = |payload: &[u8]| check_access(payload, &network, &public, &transport);
        assert!(check(&answer(1, &proof)).is_ok());
        assert!(check(&answer(1, &[0; 32])).is_err());
        assert!(check(&answer(1, &[])).is_err());
        assert!(check(&[5, 0]).unwrap_err().to_string().contains("refused"));
        assert!(check(&[6, 1]).is_err());
        assert!(check(&[]).is_err());
    }

    #[test]
    fn a_greeting_says_which_generation_it_is() {
        assert!(!read_hello(&hex(HASH)).unwrap().evolution);
        let gateway = hex("a1b2c3d4e5f607180502170901");
        assert_eq!(read_hello(&gateway).unwrap().nonce, hex(HASH));
        let node = hex("012b9e00051234000102030405060708090a0b0c0d0e0f");
        let hello = read_hello(&node).unwrap();
        assert_eq!((hello.evolution, hello.nonce), (true, hex(NONCE)));

        let with = |bytes: &[u8], at: usize, value: u8| {
            let mut bytes = bytes.to_vec();
            bytes[at] = value;
            read_hello(&bytes)
        };
        assert!(with(&gateway, 11, 10).is_err());
        assert!(with(&node, 1, 12).is_err());
        assert!(with(&node, 0, 2).is_err());
        assert!(read_hello(&[]).is_err());
    }

    #[test]
    fn an_advertisement_names_its_network() {
        let id = "0a1b2c3d4e5f";
        let network = hex(&format!("{id}0b"));
        // Address, fixture, vendor, firmware, update, network, unit,
        // protocol, misc, flags.
        let unit = hex(&format!("0102030405061234070810 01{id}052b000000").replace(' ', ""));
        assert_eq!(advertised_network(0x03C3, &network).as_deref(), Some(id));
        assert_eq!(advertised_network(0x03C3, &unit).as_deref(), Some(id));
        assert_eq!(advertised_network(0x004C, &network), None);
        assert_eq!(advertised_network(0x03C3, &network[..6]), None);
        assert_eq!(advertised_network(0x03C3, &hex(&format!("{id}0c"))), None);
        assert_eq!(advertised_network(0x03C3, &[]), None);
    }

    #[test]
    fn a_scene_takes_no_colour_and_nothing_is_numbered_zero() {
        let (visitor, hash) = (key(VISITOR), hex(HASH));
        let send = |target, origin, body: &[u8]| {
            let envelope = Envelope {
                key: &visitor,
                nonce: &hash,
                counter: 2,
                origin,
                target,
            };
            seal(false, envelope, body)
        };
        assert!(send(Target::Scene(1), 1, &[OP_LEVEL, 9]).is_ok());
        assert!(send(Target::Scene(1), 1, &[OP_COLOR, 1, 2, 3]).is_err());
        assert!(send(Target::Unit(0), 1, &[OP_LEVEL, 9]).is_err());
        assert!(send(Target::Unit(1), 0, &[OP_LEVEL, 9]).is_err());
        assert!(send(Target::Unit(1), 1, &[OP_LEVEL]).is_err());
        assert!(send(Target::Unit(1), 1, &[9]).is_err());
    }
}
