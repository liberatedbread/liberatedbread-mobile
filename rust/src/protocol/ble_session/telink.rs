// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Cync (C by GE) lights and plugs over Telink's Bluetooth mesh, as
//! `ge-cync-ble-mesh.yaml` states it. One connection to any node reaches
//! every node; this drives the one whose mesh address its owner gave.
//!
//! ```text
//! TE(key, x) = reverse(AES-128(reverse key, reverse x))
//! 1914  write 0c R[8] TE(R, name^pass)[:8],  read 0d D[8]
//!       key = TE(name^pass, R || D)
//! 1912  seq[3] mac[2] AES-CTR(node u16le, opcode, 11 02, values)
//! 1911  seq[3] source[2] mac[2] AES-CTR(dc 11 02, records)
//! ```
//!
//! The block cipher is `aes`'s; the login and the packet are the vendor's own
//! arrangement of it, which is why this module is left out of iOS builds.

use std::collections::{HashMap, VecDeque};

use aes::cipher::{BlockCipherEncrypt, KeyInit};
use aes::Aes128;

use super::{
    bind_state, byte, characteristic_mut, credential, number, random, state_format, take_commands,
    text, unhex, Credential, Handler, Io, Protocol, StateField, StateUpdate,
};
use crate::spec::types::{DeviceSpec, TemplateElement};

pub const HANDLER: &str = "telink_mesh";

pub(super) const SERVICE: &str = "00010203-0405-0607-0809-0a0b0c0d1910";
pub(super) const STATUS: &str = "00010203-0405-0607-0809-0a0b0c0d1911";
const COMMAND: &str = "00010203-0405-0607-0809-0a0b0c0d1912";
const LOGIN: &str = "00010203-0405-0607-0809-0a0b0c0d1914";

pub const CREDENTIALS: &[Credential] = &[
    Credential {
        name: "mesh_name",
        description: "The mesh's name, from a one-time export of your Cync account with a \
                      tool such as cync2mqtt. Usually 12 letters and digits.",
    },
    Credential {
        name: "mesh_password",
        description: "The mesh's password from the same export, sometimes called the access \
                      key. Usually a short number.",
    },
    Credential {
        name: "node_address",
        description: "This device's mesh address from the export: a number, usually under 256.",
    },
    Credential {
        name: "device_type",
        description: "This device's type number from the export. It decides which controls \
                      you get.",
    },
    Credential {
        name: "ble_address",
        description: "This device's Bluetooth address from the export, such as \
                      A4:C1:38:00:00:00.",
    },
];

const VENDOR: [u8; 2] = [0x11, 0x02];
const POWER: u8 = 0xD0;
const BRIGHTNESS: u8 = 0xD2;
const COLOUR: u8 = 0xE2;
const QUERY: u8 = 0xDA;
const REPORT: u8 = 0xDC;
const EVERY_NODE: u16 = 0xFFFF;
/// Below this a light may ignore the level it is sent.
const LEAST_LEVEL: u8 = 5;

/// What a device type can do, as the spec's table groups them.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Kind {
    OnOff,
    Dimmable,
    White,
    Colour,
}

impl Kind {
    const ALL: [Kind; 4] = [Kind::OnOff, Kind::Dimmable, Kind::White, Kind::Colour];

    /// The variant this module splits the spec's one light into.
    fn variant(self) -> &'static str {
        match self {
            Kind::OnOff => "Plug or switch",
            Kind::Dimmable => "Dimmable light",
            Kind::White => "Light with adjustable white",
            Kind::Colour => "Full-colour light",
        }
    }

    /// A type that is in no table gets what every device has.
    fn of(spec: &DeviceSpec, device_type: u16) -> Self {
        let listed = |table: &str| {
            spec.extensions
                .get("protocol_details")
                .and_then(|d| d.get("device_types")?.get(table)?.as_sequence())
                .is_some_and(|types| {
                    types
                        .iter()
                        .any(|t| t.as_u64() == Some(u64::from(device_type)))
                })
        };
        if listed("rgb") {
            Kind::Colour
        } else if listed("colour_temperature_without_rgb") {
            Kind::White
        } else if listed("dimmable_only") && !listed("fan") {
            Kind::Dimmable
        } else {
            Kind::OnOff
        }
    }

    fn has(self, role: &str) -> bool {
        match role {
            "turn_on" | "turn_off" => true,
            "set_brightness" => self >= Kind::Dimmable,
            "set_color_temperature" => self >= Kind::White,
            "set_color" => self == Kind::Colour,
            _ => false,
        }
    }
}

const FIELDS: [StateField; 6] = [
    byte("on"),
    byte("brightness"),
    byte("color_temp"),
    byte("red"),
    byte("green"),
    byte("blue"),
];

pub(super) fn bind(spec: &mut DeviceSpec) -> Option<()> {
    let characteristic = characteristic_mut(spec, COMMAND)?;
    take_commands(characteristic, Handler::Telink);
    for command in characteristic.commands.as_mut()?.values_mut() {
        // The session knows which node it drives.
        if let Some(template) = &mut command.template {
            template.retain(
                |e| !matches!(e, TemplateElement::Param(p) if p.as_str() == "node_address"),
            );
            if template
                .iter()
                .all(|e| matches!(e, TemplateElement::Byte(_)))
            {
                command.value = Some(
                    template
                        .iter()
                        .filter_map(|e| match e {
                            TemplateElement::Byte(b) => Some(*b),
                            TemplateElement::Param(_) => None,
                        })
                        .collect(),
                );
                command.template = None;
            }
        }
        if let Some(parameters) = &mut command.parameters {
            parameters.params.shift_remove("node_address");
        }
    }
    let status = characteristic_mut(spec, STATUS)?;
    status.encryption = None;
    status.format_match = None;
    status.format = Some(state_format(&FIELDS, &[]));

    // The spec's one light stands for whatever the owner has, and only its
    // type number says what that is.
    let at = spec
        .entities
        .iter()
        .position(|e| e.platform.as_deref() == Some("light"))?;
    let light = spec.entities.remove(at);
    for (i, kind) in Kind::ALL.into_iter().enumerate() {
        let mut entity = light.clone();
        entity
            .extensions
            .insert("variants".to_string(), vec![text(kind.variant())].into());
        entity.commands.retain(|role, _| kind.has(role));
        entity.state_mapping.clear();
        bind_state(&mut entity, STATUS, "is_on", "on");
        if kind == Kind::OnOff {
            entity.platform = Some("switch".to_string());
            entity.name = "Power".to_string();
        } else {
            bind_state(&mut entity, STATUS, "brightness", "brightness");
        }
        if kind == Kind::Colour {
            let rgb = serde_yaml::from_str("{red: red, green: green, blue: blue}").ok()?;
            entity.state_mapping.insert("color_rgb".to_string(), rgb);
        }
        spec.entities.insert(at + i, entity);
    }
    Some(())
}

/// Telink's AES: every 16 bytes in and out are back to front.
fn te(key: &[u8; 16], data: &[u8; 16]) -> [u8; 16] {
    let reversed = |bytes: &[u8; 16]| {
        let mut out = *bytes;
        out.reverse();
        out
    };
    let mut block = reversed(data).into();
    Aes128::new(&reversed(key).into()).encrypt_block(&mut block);
    reversed(&block.into())
}

fn padded(parts: &[&[u8]]) -> [u8; 16] {
    let mut out = [0; 16];
    for (to, from) in out.iter_mut().zip(parts.iter().copied().flatten()) {
        *to = *from;
    }
    out
}

fn xor(into: &mut [u8], with: &[u8]) {
    for (a, b) in into.iter_mut().zip(with) {
        *a ^= b;
    }
}

/// The CBC-MAC's first two bytes, over at most one block.
fn mac(key: &[u8; 16], first: &[u8; 16], plain: &[u8]) -> [u8; 2] {
    let mut t = te(key, first);
    xor(&mut t, plain);
    let m = te(key, &t);
    [m[0], m[1]]
}

const PACKET: usize = 20;

fn seal_packet(
    key: &[u8; 16],
    address: &[u8; 6],
    sequence: u16,
    node: u16,
    body: &[u8],
) -> [u8; PACKET] {
    let mut packet = [0; PACKET];
    packet[..2].copy_from_slice(&sequence.to_le_bytes());
    packet[5..7].copy_from_slice(&node.to_le_bytes());
    packet[7..7 + body.len()].copy_from_slice(body);
    let head = [&address[..4], &[1], &packet[..3]].concat();
    let tag = mac(key, &padded(&[&head, &[15]]), &packet[5..]);
    packet[3..5].copy_from_slice(&tag);
    let stream = te(key, &padded(&[&[0], &head]));
    xor(&mut packet[5..], &stream);
    packet
}

/// The plaintext of a notification from its opcode on. `None` when its MAC is
/// not the mesh's.
fn open_packet(key: &[u8; 16], address: &[u8; 6], packet: &[u8]) -> Option<Vec<u8>> {
    if packet.len() != PACKET {
        return None;
    }
    let nonce = [&address[..3], &packet[..5]].concat();
    let mut plain = packet[7..].to_vec();
    xor(&mut plain, &te(key, &padded(&[&[0], &nonce])));
    let tag = mac(key, &padded(&[&nonce, &[plain.len() as u8]]), &plain);
    (tag == packet[5..7]).then_some(plain)
}

fn address(text: &str) -> Option<[u8; 6]> {
    let digits: String = text.chars().filter(|c| !matches!(c, ':' | '-')).collect();
    let mut bytes: [u8; 6] = unhex(&digits)?.try_into().ok()?;
    // Least significant first, as it goes on air.
    bytes.reverse();
    Some(bytes)
}

/// Whether a person has to give the credential `name`.
pub(super) fn wants(name: &str, device_id: &str) -> bool {
    // The phone knows this one, except on Apple's platforms.
    name != "ble_address" || address(device_id).is_none()
}

pub(super) fn variant(
    spec: &DeviceSpec,
    held: &HashMap<String, String>,
) -> Result<&'static str, String> {
    let device_type =
        number(credential(held, "device_type")).ok_or("Enter this device's type: a number.")?;
    Ok(Kind::of(spec, device_type).variant())
}

/// What the open clients give a node to answer a login.
const LOGIN_MS: u32 = 300;

/// Packets seen lately, so that one played back is not news.
const REMEMBERED: usize = 64;

pub(super) struct Telink {
    kind: Kind,
    /// Name XOR password, both padded.
    secret: [u8; 16],
    address: [u8; 6],
    node: u16,
    ours: [u8; 8],
    key: Option<[u8; 16]>,
    sequence: u16,
    /// Packets left before a sequence number would come round again.
    left: u16,
    seen: VecDeque<[u8; 5]>,
    level: Option<u8>,
}

impl Telink {
    pub(super) fn new(held: &HashMap<String, String>, device_id: &str) -> Result<Self, String> {
        let text = |name: &str, what: &str| {
            let value = credential(held, name);
            if value.is_empty() || value.len() > 16 || !value.is_ascii() {
                return Err(format!(
                    "Enter the mesh's {what} as your export gives it: up to 16 characters."
                ));
            }
            Ok(padded(&[value.as_bytes()]))
        };
        let mut secret = text("mesh_name", "name")?;
        xor(&mut secret, &text("mesh_password", "password")?);
        let node = number(credential(held, "node_address"))
            .filter(|n| (1..0x8000).contains(n))
            .ok_or("Enter this device's mesh address: a number from 1 to 32767.")?;
        // A phone that is told the address knows it better than an export.
        let address = address(device_id)
            .or_else(|| address(credential(held, "ble_address")))
            .ok_or("Enter this device's Bluetooth address, such as A4:C1:38:00:00:00.")?;
        Ok(Self {
            // Without a word on what it is, what every device has.
            kind: Kind::ALL
                .into_iter()
                .find(|kind| kind.variant() == credential(held, super::VARIANT))
                .unwrap_or(Kind::OnOff),
            secret,
            address,
            node,
            ours: [0; 8],
            key: None,
            sequence: 0,
            left: u16::MAX,
            seen: VecDeque::new(),
            level: None,
        })
    }

    fn session_key(&self, theirs: &[u8]) -> [u8; 16] {
        te(&self.secret, &padded(&[&self.ours, theirs]))
    }

    fn report(&mut self, io: &mut Io, record: &[u8]) {
        let &[_, online, level, colour] = record else {
            return;
        };
        if online == 0 {
            return;
        }
        let rgb = level & 0x80 != 0;
        let level = level & 0x7F;
        self.level = Some(level);
        let part = |shift: u8, most: u8| {
            rgb.then(|| (f64::from((colour >> shift) & most) * 255.0 / f64::from(most)).round())
        };
        let values = [
            Some(f64::from(u8::from(level != 0))),
            // Off is not a brightness to come back to.
            (level != 0).then_some(f64::from(level)),
            (!rgb).then_some(f64::from(colour)),
            part(5, 7),
            part(2, 7),
            part(0, 3),
        ];
        let fields: Vec<_> = FIELDS.into_iter().zip(values).collect();
        io.states.push(StateUpdate {
            characteristic: STATUS,
            value: super::encode_state(Handler::Telink, &fields),
        });
    }
}

impl Protocol for Telink {
    fn service(&self) -> &'static str {
        SERVICE
    }

    fn open(&mut self, io: &mut Io) -> Result<(), String> {
        self.ours = random()?;
        let sequence = u16::from_le_bytes(random()?);
        self.sequence = sequence.max(1);
        let proof = te(&padded(&[&self.ours]), &self.secret);
        io.raw(LOGIN, [&[0x0C], &self.ours[..], &proof[..8]].concat());
        io.sleep(LOGIN_MS);
        io.read(LOGIN);
        Ok(())
    }

    fn on_read(&mut self, io: &mut Io, characteristic: &str, bytes: &[u8]) -> Result<(), String> {
        if characteristic != LOGIN || self.key.is_some() {
            return Ok(());
        }
        match bytes.first() {
            Some(0x0D) if bytes.len() >= 9 => {}
            Some(0x0E) => {
                return Err(
                    "This device did not accept the mesh name and password. Check them \
                     against your export."
                        .to_string(),
                )
            }
            _ => {
                return Err(
                    "This device did not answer as a Cync device does. Connect again.".to_string(),
                )
            }
        }
        self.key = Some(self.session_key(&bytes[1..9]));
        io.subscribe(STATUS);
        // Starts the reports.
        io.raw(STATUS, vec![1]);
        io.seal(COMMAND, vec![QUERY, VENDOR[0], VENDOR[1]]);
        io.ready();
        Ok(())
    }

    fn on_notify(&mut self, io: &mut Io, characteristic: &str, bytes: &[u8]) -> Result<(), String> {
        let (STATUS, Some(key)) = (characteristic, &self.key) else {
            return Ok(());
        };
        let Some(plain) = open_packet(key, &self.address, bytes) else {
            return Ok(());
        };
        let Some(id) = bytes.first_chunk::<5>() else {
            return Ok(());
        };
        if self.seen.contains(id) {
            return Ok(());
        }
        if self.seen.len() == REMEMBERED {
            self.seen.pop_front();
        }
        self.seen.push_back(*id);
        if plain[0] != REPORT || plain[1..3] != VENDOR {
            return Ok(());
        }
        // A record names a node by its low byte alone, so one past 255 cannot
        // be told from another.
        for record in plain[3..11].chunks(4) {
            if self.node <= 0xFF && u16::from(record[0]) == self.node {
                self.report(io, record);
            }
        }
        Ok(())
    }

    fn on_timeout(&mut self, _: &mut Io) -> Result<(), String> {
        Ok(())
    }

    fn check(&self, body: &[u8]) -> Result<(), String> {
        let (role, allowed) = match *body {
            [POWER, 0x11, 0x02, on] => ("turn_on", on <= 1),
            [BRIGHTNESS, 0x11, 0x02, level] => ("set_brightness", level <= 100),
            [COLOUR, 0x11, 0x02, 5, white] => ("set_color_temperature", (1..=100).contains(&white)),
            [COLOUR, 0x11, 0x02, 4, _, _, _] => ("set_color", true),
            [QUERY, 0x11, 0x02] => ("turn_on", true),
            _ => ("", false),
        };
        if allowed && self.kind.has(role) {
            Ok(())
        } else {
            Err("This device has no such control.".to_string())
        }
    }

    fn is_stop(&self, _: &[u8]) -> bool {
        // Every command goes out at once, so none can be in the way of another.
        false
    }

    fn begin(&mut self, io: &mut Io, body: &[u8]) -> Result<(), String> {
        let mut body = body.to_vec();
        match body.as_mut_slice() {
            [BRIGHTNESS, _, _, level] if *level > 0 => {
                *level = (*level).max(LEAST_LEVEL);
                // A level alone does not turn a light on.
                if self.level == Some(0) {
                    io.seal(COMMAND, vec![POWER, VENDOR[0], VENDOR[1], 1]);
                }
            }
            _ => {}
        }
        io.seal(COMMAND, body);
        io.finish(Ok(()));
        Ok(())
    }

    fn refresh(&mut self, io: &mut Io) -> Result<(), String> {
        io.finish(Ok(()));
        Ok(())
    }

    fn abandon(&mut self) {}

    fn refresh_after(&self) -> Option<u32> {
        // Reports come by themselves.
        None
    }

    fn seal(&mut self, _: &str, plain: &[u8]) -> Result<Vec<u8>, String> {
        let key = self.key.as_ref().ok_or("The session is not open yet.")?;
        self.left = self
            .left
            .checked_sub(1)
            .ok_or("This session has run its course. Connect again.")?;
        // Whoever asks what is on asks everyone, as the open clients do.
        let node = if plain.first() == Some(&QUERY) {
            EVERY_NODE
        } else {
            self.node
        };
        let packet = seal_packet(key, &self.address, self.sequence, node, plain);
        self.sequence = self.sequence.checked_add(1).unwrap_or(1);
        Ok(packet.to_vec())
    }
}

#[cfg(test)]
mod tests {
    use super::super::testing::{body, held, outcome, run, spec, state, Peer};
    use super::super::{Session, Step};
    use super::*;

    const FILE: &str = "ge-cync-ble-mesh.yaml";
    const ADDRESS: &str = "00:00:5e:00:53:2a";

    fn vectors() -> serde_yaml::Value {
        spec(FILE).extensions["protocol_details"]["test_vectors"].clone()
    }

    fn bytes(value: &serde_yaml::Value) -> Vec<u8> {
        unhex(value.as_str().unwrap()).unwrap()
    }

    fn credentials(device_type: &str) -> HashMap<String, String> {
        let mut held = held(&[
            ("mesh_name", "b7d0e2c4a615"),
            ("mesh_password", "246813"),
            ("node_address", "7"),
            ("device_type", device_type),
            ("ble_address", ADDRESS),
        ]);
        let variant = variant(&spec(FILE), &held).unwrap();
        held.insert(super::super::VARIANT.to_string(), variant.to_string());
        held
    }

    fn vector_key() -> [u8; 16] {
        bytes(&vectors()["session_key_hex"]).try_into().unwrap()
    }

    #[test]
    fn the_login_is_the_spec_s_login() {
        let v = vectors();
        let mut telink = Telink::new(&credentials("6"), "").unwrap();
        assert_eq!(telink.secret.as_slice(), bytes(&v["np_hex"]));
        telink.ours = bytes(&v["client_random_hex"]).try_into().unwrap();
        let proof = te(&padded(&[&telink.ours]), &telink.secret);
        assert_eq!(
            [&[0x0C], &telink.ours[..], &proof[..8]].concat(),
            bytes(&v["login_write_hex"])
        );
        assert_eq!(
            telink.session_key(&bytes(&v["device_random_hex"])),
            vector_key()
        );
    }

    #[test]
    fn packets_are_the_spec_s_packets() {
        let address = address(ADDRESS).unwrap();
        for (name, vector) in vectors()["commands"].as_mapping().unwrap() {
            let plain = bytes(&vector["plain_hex"]);
            let packet = seal_packet(
                &vector_key(),
                &address,
                vector["sequence"].as_u64().unwrap() as u16,
                vector["destination"].as_u64().unwrap() as u16,
                &plain[7..],
            );
            assert_eq!(packet.as_slice(), bytes(&vector["wire_hex"]), "{name:?}");
        }
    }

    #[test]
    fn a_report_opens_only_as_it_was_sent() {
        let v = vectors()["notification_dc"].clone();
        let address = address(ADDRESS).unwrap();
        let wire = bytes(&v["wire_hex"]);
        assert_eq!(
            open_packet(&vector_key(), &address, &wire).unwrap(),
            bytes(&v["plain_hex"])[7..]
        );
        for at in 0..wire.len() {
            let mut bad = wire.clone();
            bad[at] ^= 1;
            assert_eq!(open_packet(&vector_key(), &address, &bad), None, "{at}");
        }
        assert_eq!(open_packet(&vector_key(), &address, &wire[..19]), None);
    }

    /// A node: a level and a colour, and the mesh's own secret.
    struct Node {
        secret: [u8; 16],
        key: Option<[u8; 16]>,
        answer: Vec<u8>,
        on: bool,
        level: u8,
        sequence: u8,
        sequences: Vec<[u8; 3]>,
        heard: Vec<Vec<u8>>,
    }

    impl Node {
        fn new() -> Self {
            Self {
                secret: bytes(&vectors()["np_hex"]).try_into().unwrap(),
                key: None,
                answer: vec![0x0E],
                on: false,
                level: 50,
                sequence: 0,
                sequences: Vec::new(),
                heard: Vec::new(),
            }
        }

        fn report(&mut self) -> Vec<u8> {
            self.sequence += 1;
            let key = self.key.unwrap();
            let address = address(ADDRESS).unwrap();
            let level = if self.on { self.level } else { 0 };
            let mut packet = vec![self.sequence, 0, 0, 7, 0, 0, 0, REPORT, 0x11, 0x02];
            packet.extend([9, 1, 100, 1, 7, 1, level, 30, 0, 0]);
            let nonce = [&address[..3], &packet[..5]].concat();
            let tag = mac(&key, &padded(&[&nonce, &[13]]), &packet[7..]);
            packet[5..7].copy_from_slice(&tag);
            xor(&mut packet[7..], &te(&key, &padded(&[&[0], &nonce])));
            packet
        }
    }

    impl Peer for Node {
        fn on_read(&mut self, _: &str) -> Vec<u8> {
            self.answer.clone()
        }

        fn on_write(&mut self, to: &str, wire: &[u8]) -> Vec<(&'static str, Vec<u8>)> {
            if to == LOGIN {
                let proof = te(&padded(&[&wire[1..9]]), &self.secret);
                if wire[0] == 0x0C && wire[9..] == proof[..8] {
                    self.key = Some(te(&self.secret, &padded(&[&wire[1..9], &[3; 8]])));
                    self.answer = [&[0x0D][..], &[3; 8], &[0; 8]].concat();
                }
                return Vec::new();
            }
            if to == STATUS {
                assert_eq!(wire, [1]);
                return Vec::new();
            }
            let head = [&address(ADDRESS).unwrap()[..4], &[1], &wire[..3]].concat();
            let mut plain = wire[5..].to_vec();
            let key = self.key.unwrap();
            xor(&mut plain, &te(&key, &padded(&[&[0], &head])));
            assert_eq!(mac(&key, &padded(&[&head, &[15]]), &plain), wire[3..5]);
            self.sequences.push(wire[..3].try_into().unwrap());
            let node = u16::from_le_bytes([plain[0], plain[1]]);
            assert_eq!(node, if plain[2] == QUERY { EVERY_NODE } else { 7 });
            self.heard.push(plain[2..].to_vec());
            match plain[2] {
                POWER => self.on = plain[5] == 1,
                BRIGHTNESS => self.level = plain[5],
                _ => {}
            }
            vec![(STATUS, self.report())]
        }
    }

    fn connected(device_type: &str) -> (Session, Node) {
        let mut session = Session::new(Handler::Telink, &credentials(device_type), "", 0).unwrap();
        let mut node = Node::new();
        run(&mut session, &mut node, 0);
        assert!(session.is_ready());
        node.heard.clear();
        (session, node)
    }

    fn send(session: &mut Session, node: &mut Node, order: &[u8]) -> Option<String> {
        session.submit(&body(Handler::Telink, order)).unwrap();
        run(session, node, 0);
        outcome(session)
    }

    #[test]
    fn a_light_is_read_and_driven() {
        let (mut session, mut node) = connected("6");
        let now = state(&mut session, &spec(FILE));
        assert_eq!((now["on"], now["color_temp"]), (0.0, 30.0));
        assert!(!now.contains_key("brightness") && !now.contains_key("red"));

        // Off, so it is turned on before it is given a level.
        assert_eq!(
            send(&mut session, &mut node, &[BRIGHTNESS, 0x11, 2, 1]),
            None
        );
        assert_eq!(node.heard[0][..4], [POWER, 0x11, 2, 1]);
        assert_eq!(node.heard[1][..4], [BRIGHTNESS, 0x11, 2, LEAST_LEVEL]);
        let now = state(&mut session, &spec(FILE));
        assert_eq!((now["on"], now["brightness"]), (1.0, 5.0));

        assert_eq!(
            send(&mut session, &mut node, &[COLOUR, 0x11, 2, 4, 1, 2, 3]),
            None
        );
        assert_eq!(node.heard[2][..7], [COLOUR, 0x11, 2, 4, 1, 2, 3]);
        let mut unique = node.sequences.clone();
        unique.sort();
        unique.dedup();
        assert_eq!(unique.len(), node.sequences.len());
    }

    #[test]
    fn a_report_played_back_or_forged_is_not_news() {
        let (mut session, mut node) = connected("6");
        let report = node.report();
        session.states();
        session.on_notify(STATUS, &report);
        assert_eq!(session.states().len(), 1);
        session.on_notify(STATUS, &report);
        let mut forged = node.report();
        // A tag byte, not a payload one: the tag is two bytes and the key is
        // random, so a payload flip gets through about once in 65,536 runs.
        forged[5] ^= 1;
        session.on_notify(STATUS, &forged);
        session.on_notify(STATUS, &[]);
        assert!(session.states().is_empty());
        assert!(session.is_ready());
    }

    #[test]
    fn a_wrong_password_is_said() {
        let mut wrong = credentials("6");
        wrong.insert("mesh_password".into(), "999999".into());
        let mut session = Session::new(Handler::Telink, &wrong, "", 0).unwrap();
        run(&mut session, &mut Node::new(), 0);
        let Step::Failed { message } = session.next_step() else {
            panic!("still going");
        };
        assert!(message.contains("password") && !message.contains("999999"));
    }

    #[test]
    fn a_device_is_sent_only_what_its_type_can_do() {
        let allows = |device_type: &str, order: &[u8]| {
            Session::new(Handler::Telink, &credentials(device_type), "", 0)
                .unwrap()
                .submit(&body(Handler::Telink, order))
                .is_ok()
        };
        let (on, dim, white, rgb) = (
            [POWER, 0x11, 2, 1],
            [BRIGHTNESS, 0x11, 2, 50],
            [COLOUR, 0x11, 2, 5, 50],
            [COLOUR, 0x11, 2, 4, 1, 2, 3],
        );
        // Colour, white, dimmable, a plug, a fan and a type nobody listed.
        for (device_type, able) in [
            ("6", [true, true, true, true]),
            ("5", [true, true, true, false]),
            ("1", [true, true, false, false]),
            ("64", [true, false, false, false]),
            ("81", [true, false, false, false]),
            ("9999", [true, false, false, false]),
        ] {
            let said = [&on[..], &dim, &white, &rgb].map(|order| allows(device_type, order));
            assert_eq!(said, able, "{device_type}");
        }
        // A new address, a mesh reset, a firmware packet, another vendor.
        for order in [
            &[0xE0, 0x11, 2, 9, 0][..],
            &[0xE3, 0x11, 2],
            &[0xC6, 0x11, 2],
            &[POWER, 0x60, 1, 1],
            &[BRIGHTNESS, 0x11, 2, 101],
            &[COLOUR, 0x11, 2, 5, 0],
            &[],
        ] {
            assert!(!allows("6", order), "{order:02x?}");
        }
    }

    #[test]
    fn the_phone_s_address_is_preferred_to_the_export_s() {
        let mut held = credentials("6");
        let made = |held: &_, id: &str| Telink::new(held, id).map(|t| t.address);
        assert_eq!(
            made(&held, "A4:C1:38:01:02:03").unwrap(),
            [3, 2, 1, 0x38, 0xC1, 0xA4]
        );
        // What iOS and macOS give instead of one.
        let id = "0B1C2D3E-0000-1111-2222-333344445555";
        assert_eq!(made(&held, id).unwrap(), address(ADDRESS).unwrap());
        held.remove("ble_address");
        assert!(made(&held, id).is_err());
        assert!(made(&held, "A4:C1:38:01:02:03").is_ok());
    }
}
