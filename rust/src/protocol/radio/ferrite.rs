// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Ferrite link protocol 1 and its record-level configuration.
//!
//! This is deliberately separate from the stock RT-950 clone protocol. The
//! wire facts come from Ferrite's published protocol and signed 0.9.18 source;
//! no Ferrite implementation is linked into this crate.

use std::collections::{BTreeMap, BTreeSet};

use crate::error::ProtocolError;

pub const PROTOCOL: u8 = 1;
pub const MODEL_RT950_PRO: u8 = 1;
pub const LAYOUT: u8 = 3;
pub const MAX_PAYLOAD: usize = 240;
pub const CHANNEL_CAPACITY: u16 = 4000;
pub const CHANNEL_RECORD_LEN: usize = 41;
/// The zone of a channel that is in none.
pub const NO_ZONE: u16 = 0xFFFF;
pub const ARCHIVE_MAGIC: &[u8; 7] = b"FERRITE";
pub const ARCHIVE_VERSION: u8 = 1;
pub const ARCHIVE_COUNT_OFFSET: usize = 20;
pub const ARCHIVE_FLAGS_OFFSET: usize = 22;
pub const ARCHIVE_FLAG_SETTINGS: u32 = 1;
pub const ARCHIVE_FLAG_APRS: u32 = 2;
pub const ARCHIVE_FLAG_RECORDS: u32 = 4;

pub mod msg {
    pub const HELLO: u8 = 0x01;
    pub const AUTH: u8 = 0x04;
    pub const READ: u8 = 0x10;
    pub const WRITE: u8 = 0x11;
    pub const DELETE: u8 = 0x12;
    pub const BEGIN: u8 = 0x13;
    pub const END: u8 = 0x14;
    pub const READ_MANY: u8 = 0x17;
    pub const WRITE_MANY: u8 = 0x18;
}

pub mod what {
    pub const SETTINGS: u8 = 1;
    pub const CHANNEL: u8 = 2;
    pub const ZONE: u8 = 3;
    pub const PRESET: u8 = 4;
    pub const APRS: u8 = 5;
    pub const CONTACT: u8 = 6;
    pub const POSITION: u8 = 7;
    pub const QUICK: u8 = 8;
    pub const WAYPOINT: u8 = 9;
    pub const DTMF: u8 = 10;
    pub const PRESET_SKIPS: u8 = 11;
    pub const SATELLITE: u8 = 12;
    pub const SATELLITE_INFO: u8 = 13;
    pub const RADIO: u8 = 14;
    pub const ACARS_OWN: u8 = 16;
    pub const PAGER_NAME: u8 = 17;
}

fn malformed<T>(reason: impl Into<String>) -> Result<T, ProtocolError> {
    Err(ProtocolError::MalformedReply(reason.into()))
}

fn invalid<T>(reason: impl Into<String>) -> Result<T, ProtocolError> {
    Err(ProtocolError::InvalidFraming {
        reason: reason.into(),
    })
}

pub fn crc16(bytes: &[u8]) -> u16 {
    let mut crc = 0xFFFFu16;
    for &byte in bytes {
        crc ^= u16::from(byte) << 8;
        for _ in 0..8 {
            crc = if crc & 0x8000 != 0 {
                (crc << 1) ^ 0x1021
            } else {
                crc << 1
            };
        }
    }
    crc
}

fn cobs_encode(bytes: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(bytes.len() + bytes.len() / 254 + 1);
    out.push(0);
    let mut code_at = 0;
    let mut code = 1u8;
    for &byte in bytes {
        if byte == 0 {
            out[code_at] = code;
            code_at = out.len();
            out.push(0);
            code = 1;
        } else {
            out.push(byte);
            code = code.wrapping_add(1);
            if code == 0xFF {
                out[code_at] = code;
                code_at = out.len();
                out.push(0);
                code = 1;
            }
        }
    }
    out[code_at] = code;
    out
}

fn cobs_decode(bytes: &[u8]) -> Result<Vec<u8>, ProtocolError> {
    let mut out = Vec::with_capacity(bytes.len());
    let mut at = 0;
    while at < bytes.len() {
        let code = usize::from(bytes[at]);
        if code == 0 || at + code > bytes.len() {
            return malformed("invalid COBS frame");
        }
        out.extend_from_slice(&bytes[at + 1..at + code]);
        at += code;
        if code < 0xFF && at < bytes.len() {
            out.push(0);
        }
    }
    Ok(out)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub ty: u8,
    pub sequence: u8,
    pub payload: Vec<u8>,
}

pub fn encode_request(
    ty: u8,
    sequence: u8,
    payload: &[u8],
    sync: bool,
) -> Result<Vec<u8>, ProtocolError> {
    if ty == 0 || ty >= 0x80 || payload.len() > MAX_PAYLOAD {
        return invalid("request type or payload length is outside protocol 1");
    }
    let mut body = Vec::with_capacity(payload.len() + 4);
    body.extend([ty, sequence]);
    body.extend_from_slice(payload);
    body.extend_from_slice(&crc16(&body).to_le_bytes());
    let mut wire = cobs_encode(&body);
    wire.push(0);
    if sync {
        wire.insert(0, 0);
    }
    Ok(wire)
}

pub fn decode_frame(segment: &[u8]) -> Result<Frame, ProtocolError> {
    if segment.is_empty() || segment.contains(&0) {
        return malformed("frame segment is empty or contains a delimiter");
    }
    let body = cobs_decode(segment)?;
    if body.len() < 4 || body.len() > MAX_PAYLOAD + 4 {
        return malformed("frame body has an invalid length");
    }
    let crc_at = body.len() - 2;
    let expected = u16::from_le_bytes([body[crc_at], body[crc_at + 1]]);
    if crc16(&body[..crc_at]) != expected {
        return malformed("frame CRC does not match");
    }
    Ok(Frame {
        ty: body[0],
        sequence: body[1],
        payload: body[2..crc_at].to_vec(),
    })
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Hello {
    pub protocol: u8,
    pub max_payload: u8,
    pub auth_required: bool,
    pub firmware: String,
    pub build: u8,
    pub capabilities: u8,
    pub layout_firmware: u8,
    pub layout_chip: u8,
    pub lists_generation: u32,
    pub model: u8,
    pub flavour: String,
}

impl Hello {
    pub fn for_archive(&self) -> Result<(), ProtocolError> {
        if self.protocol != PROTOCOL {
            return invalid(format!(
                "Ferrite protocol {} is unsupported; this client speaks {PROTOCOL}",
                self.protocol
            ));
        }
        if self.model != MODEL_RT950_PRO {
            return invalid(format!("Ferrite model {} is not an RT-950 Pro", self.model));
        }
        if self.layout_firmware != LAYOUT || self.layout_chip != LAYOUT {
            return invalid(format!(
                "Ferrite data layout {}/{} needs Console before record programming",
                self.layout_firmware, self.layout_chip
            ));
        }
        if self.max_payload == 0 || usize::from(self.max_payload) > MAX_PAYLOAD {
            return invalid("Ferrite advertised an invalid maximum payload");
        }
        Ok(())
    }
}

pub fn hello_payload(client_name: &str) -> Result<Vec<u8>, ProtocolError> {
    if client_name.is_empty()
        || client_name.len() > 200
        || !client_name.bytes().all(|b| (0x20..0x7F).contains(&b))
    {
        return invalid("client name must be 1-200 printable ASCII bytes");
    }
    let mut payload = Vec::with_capacity(9 + client_name.len());
    payload.push(PROTOCOL);
    // No compression: every later frame remains plain protocol 1.
    payload.extend_from_slice(&[0; 8]);
    payload.extend_from_slice(client_name.as_bytes());
    Ok(payload)
}

fn take_text(bytes: &[u8]) -> Result<(String, &[u8]), ProtocolError> {
    let Some((&len, rest)) = bytes.split_first() else {
        return malformed("missing length-prefixed text");
    };
    if rest.len() < usize::from(len) {
        return malformed("truncated length-prefixed text");
    }
    let text = String::from_utf8(rest[..usize::from(len)].to_vec())
        .map_err(|_| ProtocolError::MalformedReply("identity text is not UTF-8".into()))?;
    Ok((text, &rest[usize::from(len)..]))
}

pub fn parse_hello(payload: &[u8]) -> Result<Hello, ProtocolError> {
    if payload.len() < 4 {
        return malformed("short HELLO answer");
    }
    let protocol = payload[0];
    let max_payload = payload[1];
    let auth_required = payload[2] == 0;
    let (firmware, after) = take_text(&payload[3..])?;
    if after.len() < 8 {
        return malformed("HELLO answer lacks build, capabilities, layouts and hash");
    }
    let model = after.get(8).copied().unwrap_or(MODEL_RT950_PRO);
    let flavour = match after.get(9..) {
        Some(bytes) if !bytes.is_empty() => take_text(bytes)?.0,
        _ => String::new(),
    };
    Ok(Hello {
        protocol,
        max_payload,
        auth_required,
        firmware,
        build: after[0],
        capabilities: after[1],
        layout_firmware: after[2],
        layout_chip: after[3],
        lists_generation: u32::from_le_bytes([after[4], after[5], after[6], after[7]]),
        model,
        flavour,
    })
}

pub fn auth_payload(pin: &str) -> Result<Vec<u8>, ProtocolError> {
    if !(4..=6).contains(&pin.len()) || !pin.bytes().all(|b| b.is_ascii_digit()) {
        return invalid("the radio PIN is 4-6 ASCII digits");
    }
    Ok(pin.as_bytes().to_vec())
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Record {
    pub what: u8,
    pub index: u16,
    pub data: Vec<u8>,
}

impl Record {
    pub fn new(what: u8, index: u16, data: Vec<u8>) -> Self {
        Self { what, index, data }
    }
}

pub fn read_record_payload(what: u8, index: u16, offset: u16, length: u8) -> Vec<u8> {
    let mut payload = vec![what];
    payload.extend_from_slice(&index.to_le_bytes());
    payload.extend_from_slice(&offset.to_le_bytes());
    payload.push(length);
    payload
}

pub fn write_record_payload(record: &Record, offset: u16, part: &[u8]) -> Vec<u8> {
    let mut payload = vec![record.what];
    payload.extend_from_slice(&record.index.to_le_bytes());
    payload.extend_from_slice(&offset.to_le_bytes());
    payload.extend_from_slice(&(record.data.len() as u16).to_le_bytes());
    payload.extend_from_slice(part);
    payload
}

pub fn read_many_payload(what: u8, first: u16, count: u16) -> Vec<u8> {
    let mut payload = vec![what];
    payload.extend_from_slice(&first.to_le_bytes());
    payload.extend_from_slice(&count.to_le_bytes());
    payload
}

pub fn write_many_payload(what: u8, records: &[Record]) -> Result<Vec<u8>, ProtocolError> {
    let mut payload = vec![what];
    for record in records {
        if record.what != what || record.data.len() > u8::MAX as usize {
            return invalid("WRITE_MANY contains a different type or oversized record");
        }
        payload.extend_from_slice(&record.index.to_le_bytes());
        payload.push(record.data.len() as u8);
        payload.extend_from_slice(&record.data);
    }
    if payload.len() > MAX_PAYLOAD {
        return invalid("WRITE_MANY payload exceeds 240 bytes");
    }
    Ok(payload)
}

pub fn delete_payload(what: u8, index: u16) -> Vec<u8> {
    let mut payload = vec![what];
    payload.extend_from_slice(&index.to_le_bytes());
    payload
}

pub fn begin_payload(records: u16) -> Vec<u8> {
    records.to_le_bytes().to_vec()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReadChunk {
    pub total: u16,
    pub data: Vec<u8>,
}

pub fn parse_read_chunk(payload: &[u8], offset: u16) -> Result<ReadChunk, ProtocolError> {
    if payload.len() < 2 {
        return malformed("short READ answer");
    }
    let total = u16::from_le_bytes([payload[0], payload[1]]);
    if usize::from(offset) + payload.len() - 2 > usize::from(total) {
        return malformed("READ answer exceeds its declared record length");
    }
    Ok(ReadChunk {
        total,
        data: payload[2..].to_vec(),
    })
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReadManyAnswer {
    pub next: u16,
    pub records: Vec<Record>,
}

pub fn parse_read_many(what: u8, payload: &[u8]) -> Result<ReadManyAnswer, ProtocolError> {
    if payload.len() < 2 {
        return malformed("short READ_MANY answer");
    }
    let next = u16::from_le_bytes([payload[0], payload[1]]);
    let mut records = Vec::new();
    let mut at = 2;
    while at < payload.len() {
        if at + 3 > payload.len() {
            return malformed("truncated READ_MANY record header");
        }
        let index = u16::from_le_bytes([payload[at], payload[at + 1]]);
        let len = usize::from(payload[at + 2]);
        at += 3;
        if at + len > payload.len() {
            return malformed("truncated READ_MANY record");
        }
        records.push(Record::new(what, index, payload[at..at + len].to_vec()));
        at += len;
    }
    Ok(ReadManyAnswer { next, records })
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Archive {
    pub hello: Hello,
    pub records: Vec<Record>,
}

fn rank(what: u8) -> usize {
    [
        what::SETTINGS,
        what::APRS,
        what::RADIO,
        what::ACARS_OWN,
        what::ZONE,
        what::PRESET,
        what::CHANNEL,
        what::POSITION,
        what::CONTACT,
        what::QUICK,
        what::WAYPOINT,
        what::DTMF,
        what::PRESET_SKIPS,
        what::SATELLITE,
        what::SATELLITE_INFO,
        what::PAGER_NAME,
    ]
    .iter()
    .position(|candidate| *candidate == what)
    .unwrap_or(usize::MAX)
}

fn validate_record(record: &Record) -> Result<(), ProtocolError> {
    let max_index = match record.what {
        what::SETTINGS | what::APRS | what::RADIO | what::ACARS_OWN => 0,
        what::CHANNEL | what::POSITION => CHANNEL_CAPACITY - 1,
        what::ZONE => 511,
        what::PRESET | what::PRESET_SKIPS | what::DTMF | what::PAGER_NAME => 15,
        what::CONTACT => 1015,
        what::QUICK => 8,
        what::WAYPOINT => 2031,
        what::SATELLITE => 31,
        what::SATELLITE_INFO => 0,
        _ => return invalid(format!("unsupported configuration record {}", record.what)),
    };
    if record.index > max_index {
        return invalid(format!(
            "record {} index {} exceeds {max_index}",
            record.what, record.index
        ));
    }
    if matches!(
        record.what,
        what::SETTINGS | what::APRS | what::RADIO | what::ACARS_OWN
    ) {
        if record.data.is_empty() || record.data.len() > 512 {
            return invalid(format!("record {} has an invalid length", record.what));
        }
    } else if record.data.len() > u8::MAX as usize {
        return invalid(format!("record {} is too large", record.what));
    }
    if record.what == what::CHANNEL
        && !record.data.is_empty()
        && record.data.len() != CHANNEL_RECORD_LEN
        && record.data.len() != CHANNEL_RECORD_LEN - 1
    {
        return invalid("channel records are 40 or 41 bytes");
    }
    Ok(())
}

impl Archive {
    pub fn new(hello: Hello, mut records: Vec<Record>) -> Result<Self, ProtocolError> {
        hello.for_archive()?;
        let mut keys = BTreeSet::new();
        for record in &records {
            validate_record(record)?;
            if !keys.insert((record.what, record.index)) {
                return invalid(format!(
                    "duplicate record {} index {}",
                    record.what, record.index
                ));
            }
        }
        if !records.iter().any(|r| r.what == what::SETTINGS) {
            return invalid("a Ferrite backup needs its settings record");
        }
        records.sort_by_key(|record| (rank(record.what), record.index));
        Ok(Self { hello, records })
    }

    pub fn factory() -> Self {
        Self {
            hello: Hello {
                protocol: PROTOCOL,
                max_payload: MAX_PAYLOAD as u8,
                auth_required: false,
                firmware: "demo".into(),
                build: 1,
                capabilities: 0,
                layout_firmware: LAYOUT,
                layout_chip: LAYOUT,
                lists_generation: 0,
                model: MODEL_RT950_PRO,
                flavour: String::new(),
            },
            records: vec![Record::new(what::SETTINGS, 0, vec![0])],
        }
    }

    pub fn get(&self, what: u8, index: u16) -> Option<&Record> {
        self.records
            .iter()
            .find(|record| record.what == what && record.index == index)
    }

    pub fn has(&self, what: u8) -> bool {
        self.records.iter().any(|record| record.what == what)
    }

    pub fn encode(&self) -> Vec<u8> {
        let mut out = Vec::new();
        out.extend_from_slice(ARCHIVE_MAGIC);
        out.push(ARCHIVE_VERSION);
        out.extend([
            self.hello.protocol,
            self.hello.model,
            self.hello.layout_firmware,
            self.hello.layout_chip,
            self.hello.build,
            self.hello.capabilities,
        ]);
        out.extend_from_slice(&u16::from(self.hello.max_payload).to_le_bytes());
        out.extend_from_slice(&self.hello.lists_generation.to_le_bytes());
        out.extend_from_slice(&(self.records.len() as u16).to_le_bytes());
        let flags = (if self.has(what::SETTINGS) {
            ARCHIVE_FLAG_SETTINGS
        } else {
            0
        }) | (if self.has(what::APRS) {
            ARCHIVE_FLAG_APRS
        } else {
            0
        }) | (if self.records.is_empty() {
            0
        } else {
            ARCHIVE_FLAG_RECORDS
        });
        out.extend_from_slice(&flags.to_le_bytes());
        out.push(self.hello.firmware.len() as u8);
        out.extend_from_slice(self.hello.firmware.as_bytes());
        out.push(self.hello.flavour.len() as u8);
        out.extend_from_slice(self.hello.flavour.as_bytes());
        for record in &self.records {
            out.push(record.what);
            out.extend_from_slice(&record.index.to_le_bytes());
            out.extend_from_slice(&(record.data.len() as u16).to_le_bytes());
            out.extend_from_slice(&record.data);
        }
        out.extend_from_slice(&crc16(&out).to_le_bytes());
        out
    }

    pub fn decode(bytes: &[u8]) -> Result<Self, ProtocolError> {
        if bytes.len() < 30 || &bytes[..7] != ARCHIVE_MAGIC || bytes[7] != ARCHIVE_VERSION {
            return invalid("not a version 1 Ferrite record backup");
        }
        let crc_at = bytes.len() - 2;
        let expected = u16::from_le_bytes([bytes[crc_at], bytes[crc_at + 1]]);
        if crc16(&bytes[..crc_at]) != expected {
            return invalid("Ferrite backup CRC does not match");
        }
        let max_payload = u16::from_le_bytes([bytes[14], bytes[15]]);
        if max_payload > MAX_PAYLOAD as u16 || max_payload > u8::MAX as u16 {
            return invalid("backup maximum payload is invalid");
        }
        let count = usize::from(u16::from_le_bytes([
            bytes[ARCHIVE_COUNT_OFFSET],
            bytes[ARCHIVE_COUNT_OFFSET + 1],
        ]));
        let firmware_len = usize::from(bytes[26]);
        if bytes.len() < 28 + firmware_len + 1 {
            return invalid("truncated firmware identity in Ferrite backup");
        }
        let firmware = String::from_utf8(bytes[27..27 + firmware_len].to_vec()).map_err(|_| {
            ProtocolError::InvalidFraming {
                reason: "firmware identity is not UTF-8".into(),
            }
        })?;
        let flavour_at = 27 + firmware_len;
        let flavour_len = usize::from(bytes[flavour_at]);
        let records_at = flavour_at + 1 + flavour_len;
        if records_at > crc_at {
            return invalid("truncated flavour in Ferrite backup");
        }
        let flavour =
            String::from_utf8(bytes[flavour_at + 1..records_at].to_vec()).map_err(|_| {
                ProtocolError::InvalidFraming {
                    reason: "flavour identity is not UTF-8".into(),
                }
            })?;
        let hello = Hello {
            protocol: bytes[8],
            max_payload: max_payload as u8,
            auth_required: false,
            firmware,
            build: bytes[12],
            capabilities: bytes[13],
            layout_firmware: bytes[10],
            layout_chip: bytes[11],
            lists_generation: u32::from_le_bytes([bytes[16], bytes[17], bytes[18], bytes[19]]),
            model: bytes[9],
            flavour,
        };
        let mut records = Vec::with_capacity(count);
        let mut at = records_at;
        for _ in 0..count {
            if at + 5 > crc_at {
                return invalid("truncated record header in Ferrite backup");
            }
            let what = bytes[at];
            let index = u16::from_le_bytes([bytes[at + 1], bytes[at + 2]]);
            let len = usize::from(u16::from_le_bytes([bytes[at + 3], bytes[at + 4]]));
            at += 5;
            if at + len > crc_at {
                return invalid("truncated record in Ferrite backup");
            }
            records.push(Record::new(what, index, bytes[at..at + len].to_vec()));
            at += len;
        }
        if at != crc_at {
            return invalid("record count does not match the Ferrite backup");
        }
        Self::new(hello, records)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WriteOperation {
    Begin(u16),
    Record(Record),
    Many { what: u8, records: Vec<Record> },
    Delete { what: u8, index: u16 },
    End,
}

fn push_many(ops: &mut Vec<WriteOperation>, what: u8, records: Vec<Record>) {
    let mut frame = Vec::new();
    let mut frame_len = 1;
    for record in records {
        let item_len = 3 + record.data.len();
        if !frame.is_empty() && frame_len + item_len > MAX_PAYLOAD {
            ops.push(WriteOperation::Many {
                what,
                records: std::mem::take(&mut frame),
            });
            frame_len = 1;
        }
        frame_len += item_len;
        frame.push(record);
    }
    if !frame.is_empty() {
        ops.push(WriteOperation::Many {
            what,
            records: frame,
        });
    }
}

fn map(records: &[Record], what: u8) -> BTreeMap<u16, &Record> {
    records
        .iter()
        .filter(|record| record.what == what)
        .map(|record| (record.index, record))
        .collect()
}

fn changed(backup: &Archive, current: &Archive, what: u8) -> Vec<Record> {
    let now = map(&current.records, what);
    backup
        .records
        .iter()
        .filter(|record| record.what == what)
        .filter(|record| {
            now.get(&record.index).map(|old| old.data.as_slice()) != Some(record.data.as_slice())
        })
        .cloned()
        .collect()
}

fn missing(current: &Archive, backup: &Archive, what: u8) -> Vec<Record> {
    let wanted = map(&backup.records, what);
    current
        .records
        .iter()
        .filter(|record| record.what == what && !wanted.contains_key(&record.index))
        .cloned()
        .collect()
}

fn push_changed(ops: &mut Vec<WriteOperation>, backup: &Archive, current: &Archive, what: u8) {
    push_many(ops, what, changed(backup, current, what));
}

fn push_missing_empty(
    ops: &mut Vec<WriteOperation>,
    backup: &Archive,
    current: &Archive,
    what: u8,
) {
    push_many(
        ops,
        what,
        missing(current, backup, what)
            .into_iter()
            .map(|record| Record::new(what, record.index, Vec::new()))
            .collect(),
    );
}

fn push_simple_list(ops: &mut Vec<WriteOperation>, backup: &Archive, current: &Archive, what: u8) {
    push_missing_empty(ops, backup, current, what);
    push_changed(ops, backup, current, what);
}

pub fn restore_plan(
    backup: &Archive,
    current: &Archive,
) -> Result<Vec<WriteOperation>, ProtocolError> {
    if backup.hello.model != current.hello.model {
        return invalid("the backup and current radio are different Ferrite models");
    }
    let mut ops = Vec::new();
    for what in [what::SETTINGS, what::APRS, what::RADIO, what::ACARS_OWN] {
        let Some(record) = backup.records.iter().find(|record| record.what == what) else {
            if what == what::SETTINGS {
                return invalid("the backup has no settings record");
            }
            continue;
        };
        if current.get(what, 0).map(|old| &old.data) != Some(&record.data) {
            ops.push(WriteOperation::Record(record.clone()));
        }
    }

    push_missing_empty(&mut ops, backup, current, what::CHANNEL);

    for what in [what::ZONE, what::PRESET] {
        let mut gone = missing(current, backup, what);
        gone.sort_by_key(|record| std::cmp::Reverse(record.index));
        for record in gone {
            ops.push(WriteOperation::Delete {
                what,
                index: record.index,
            });
        }
        push_changed(&mut ops, backup, current, what);
    }

    push_changed(&mut ops, backup, current, what::CONTACT);
    for mut record in missing(current, backup, what::CONTACT) {
        if record.data.len() == 23 {
            record.data[22] |= 1;
            push_many(&mut ops, what::CONTACT, vec![record]);
        }
    }

    push_simple_list(&mut ops, backup, current, what::QUICK);

    let backup_waypoints = map(&backup.records, what::WAYPOINT);
    let current_waypoints = map(&current.records, what::WAYPOINT);
    if backup_waypoints.len() != current_waypoints.len()
        || backup_waypoints.iter().any(|(index, record)| {
            current_waypoints.get(index).map(|old| &old.data) != Some(&record.data)
        })
    {
        let mut gone = current_waypoints.keys().copied().collect::<Vec<_>>();
        gone.sort_by_key(|index| std::cmp::Reverse(*index));
        push_many(
            &mut ops,
            what::WAYPOINT,
            gone.into_iter()
                .map(|index| Record::new(what::WAYPOINT, index, Vec::new()))
                .collect(),
        );
        let mut additions = backup
            .records
            .iter()
            .filter(|record| record.what == what::WAYPOINT)
            .cloned()
            .collect::<Vec<_>>();
        additions.reverse();
        push_many(
            &mut ops,
            what::WAYPOINT,
            additions
                .into_iter()
                .map(|record| Record::new(what::WAYPOINT, u16::MAX, record.data))
                .collect(),
        );
    }

    for what in [what::DTMF, what::SATELLITE, what::PAGER_NAME] {
        push_simple_list(&mut ops, backup, current, what);
    }
    // The ones not in the backup went first, above, to make room in the zones.
    push_changed(&mut ops, backup, current, what::CHANNEL);
    for what in [what::POSITION, what::PRESET_SKIPS, what::SATELLITE_INFO] {
        push_simple_list(&mut ops, backup, current, what);
    }

    let count = ops.iter().fold(0usize, |count, op| {
        count
            + match op {
                WriteOperation::Record(_) | WriteOperation::Delete { .. } => 1,
                WriteOperation::Many { records, .. } => records.len(),
                _ => 0,
            }
    });
    if count > u16::MAX as usize {
        return invalid("too many changed records for one Ferrite write session");
    }
    ops.insert(0, WriteOperation::Begin(count as u16));
    ops.push(WriteOperation::End);
    Ok(ops)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Tone {
    pub mode: String,
    pub ctcss_tenth_hz: u16,
    pub dcs_code: u16,
    pub dcs_inverted: bool,
}

impl Tone {
    pub fn none() -> Self {
        Self {
            mode: "none".into(),
            ctcss_tenth_hz: 0,
            dcs_code: 0,
            dcs_inverted: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Channel {
    pub slot: u16,
    pub name: String,
    pub rx_freq_hz: u32,
    pub tx_freq_hz: u32,
    pub rx_only: bool,
    pub tx_tone: Tone,
    pub rx_tone: Tone,
    pub narrow: bool,
    pub power: String,
    pub skip: bool,
    pub mode_raw: Option<u8>,
}

fn tone_decode(word: u16) -> Tone {
    if word == 0 {
        return Tone::none();
    }
    if word & 0x8000 == 0 {
        return Tone {
            mode: "ctcss".into(),
            ctcss_tenth_hz: word,
            dcs_code: 0,
            dcs_inverted: false,
        };
    }
    let raw = word & 0x01FF;
    let digits = format!("{raw:03o}").parse::<u16>().unwrap_or(0);
    Tone {
        mode: "dcs".into(),
        ctcss_tenth_hz: 0,
        dcs_code: digits,
        dcs_inverted: word & 0x4000 != 0,
    }
}

fn tone_encode(tone: &Tone) -> Result<u16, ProtocolError> {
    match tone.mode.as_str() {
        "none" => Ok(0),
        "ctcss" if (600..=2600).contains(&tone.ctcss_tenth_hz) => Ok(tone.ctcss_tenth_hz),
        "dcs" => {
            let digits = tone.dcs_code.to_string();
            if digits.len() > 3 || !digits.bytes().all(|b| (b'0'..=b'7').contains(&b)) {
                return invalid("DCS code must have three octal digits");
            }
            let raw =
                u16::from_str_radix(&digits, 8).map_err(|_| ProtocolError::InvalidFraming {
                    reason: "invalid DCS code".into(),
                })?;
            if raw > 0o777 {
                return invalid("DCS code is outside 000-777");
            }
            Ok(0x8000 | if tone.dcs_inverted { 0x4000 } else { 0 } | raw)
        }
        _ => invalid("unsupported tone"),
    }
}

fn name_decode(bytes: &[u8]) -> String {
    let end = bytes
        .iter()
        .position(|byte| *byte == 0)
        .unwrap_or(bytes.len());
    String::from_utf8_lossy(&bytes[..end]).into_owned()
}

pub fn channel_from_record(record: &Record) -> Result<Channel, ProtocolError> {
    if record.what != what::CHANNEL
        || ![CHANNEL_RECORD_LEN, CHANNEL_RECORD_LEN - 1].contains(&record.data.len())
    {
        return invalid("not a Ferrite channel record");
    }
    let b = &record.data;
    let rx = u32::from_le_bytes([b[4], b[5], b[6], b[7]]);
    let offset = i32::from_le_bytes([b[30], b[31], b[32], b[33]]);
    let split = b[38] & 2 != 0;
    let tx = if split {
        i64::from(offset)
    } else {
        i64::from(rx) + i64::from(offset)
    };
    // Counted in tens of hertz on the wire, and shown in hertz.
    let hertz = |tens: i64| u32::try_from(tens * 10).ok().filter(|hz| *hz > 0);
    let (Some(rx_freq_hz), Some(tx_freq_hz)) = (hertz(rx.into()), hertz(tx)) else {
        return invalid("channel frequency is outside the range of a radio");
    };
    let mode = b[24];
    let power = match b[34] {
        0 => "low",
        1 => "medium",
        2 => "high",
        _ => "low",
    };
    Ok(Channel {
        slot: record.index + 1,
        name: name_decode(&b[8..24]),
        rx_freq_hz,
        tx_freq_hz,
        rx_only: b[39] & 4 != 0,
        tx_tone: tone_decode(u16::from_le_bytes([b[28], b[29]])),
        rx_tone: tone_decode(u16::from_le_bytes([b[26], b[27]])),
        narrow: mode == 1 || mode == 7,
        power: power.into(),
        skip: b[39] & 1 != 0,
        mode_raw: Some(mode),
    })
}

pub fn channel_to_record(
    channel: &Channel,
    base: Option<&Record>,
) -> Result<Record, ProtocolError> {
    if channel.slot == 0 || channel.slot > CHANNEL_CAPACITY {
        return invalid("channel slot is outside 1-4000");
    }
    if channel.rx_freq_hz == 0
        || channel.tx_freq_hz == 0
        || !channel.rx_freq_hz.is_multiple_of(10)
        || !channel.tx_freq_hz.is_multiple_of(10)
    {
        return invalid("Ferrite frequencies are nonzero multiples of 10 Hz");
    }
    if channel.name.len() > 16 || !channel.name.bytes().all(|b| (0x20..0x7F).contains(&b)) {
        return invalid("channel names are up to 16 printable ASCII bytes");
    }
    // An erased slot reads back as a record with nothing in it.
    let base = base.filter(|r| r.what != what::CHANNEL || !r.data.is_empty());
    let mut data = match base {
        Some(record) if record.what == what::CHANNEL => {
            if ![CHANNEL_RECORD_LEN, CHANNEL_RECORD_LEN - 1].contains(&record.data.len()) {
                return invalid("base channel record has the wrong length");
            }
            record.data.clone()
        }
        Some(_) => return invalid("base record is not a channel"),
        None => vec![0; CHANNEL_RECORD_LEN],
    };
    if data.len() == CHANNEL_RECORD_LEN - 1 {
        data.push(0);
    }
    let index = channel.slot - 1;
    data[0..2].copy_from_slice(&index.to_le_bytes());
    data[4..8].copy_from_slice(&(channel.rx_freq_hz / 10).to_le_bytes());
    data[8..24].fill(0);
    data[8..8 + channel.name.len()].copy_from_slice(channel.name.as_bytes());

    let mode = match channel.mode_raw {
        Some(mode) if mode <= 7 && channel.narrow == (mode == 1 || mode == 7) => mode,
        _ if channel.narrow => 1,
        _ => 0,
    };
    data[24] = mode;
    data[25] = u8::from(mode == 1 || mode == 7);
    data[26..28].copy_from_slice(&tone_encode(&channel.rx_tone)?.to_le_bytes());
    data[28..30].copy_from_slice(&tone_encode(&channel.tx_tone)?.to_le_bytes());
    let difference = i64::from(channel.tx_freq_hz) - i64::from(channel.rx_freq_hz);
    if difference.unsigned_abs() <= 10_000_000 {
        if difference % 10 != 0 {
            return invalid("channel offset is finer than 10 Hz");
        }
        data[30..34].copy_from_slice(&((difference / 10) as i32).to_le_bytes());
        data[38] &= !2;
    } else {
        data[30..34].copy_from_slice(&(channel.tx_freq_hz / 10).to_le_bytes());
        data[38] |= 2;
    }
    data[34] = match channel.power.as_str() {
        "low" => 0,
        "medium" => 1,
        "high" => 2,
        _ => return invalid("unknown power level"),
    };
    if base.is_none() {
        data[2..4].copy_from_slice(&NO_ZONE.to_le_bytes());
        data[35] = 6; // 5 kHz, Ferrite's default step
        data[36] = 10; // Global squelch
    }
    data[39] = (data[39] & !5) | u8::from(channel.skip) | if channel.rx_only { 4 } else { 0 };
    Ok(Record::new(what::CHANNEL, index, data))
}

pub fn decode_channels(archive: &Archive) -> Result<Vec<Channel>, ProtocolError> {
    archive
        .records
        .iter()
        .filter(|record| record.what == what::CHANNEL && !record.data.is_empty())
        .map(channel_from_record)
        .collect()
}

pub fn encode_channels(archive: &Archive, channels: &[Channel]) -> Result<Archive, ProtocolError> {
    if channels.len() > CHANNEL_CAPACITY as usize {
        return invalid("more than 4000 channels");
    }
    let mut records = archive
        .records
        .iter()
        .filter(|record| {
            record.what != what::CHANNEL
                && (record.what != what::POSITION || record.index < channels.len() as u16)
        })
        .cloned()
        .collect::<Vec<_>>();
    for (index, channel) in channels.iter().enumerate() {
        let mut channel = channel.clone();
        channel.slot = index as u16 + 1;
        records.push(channel_to_record(
            &channel,
            archive.get(what::CHANNEL, index as u16),
        )?);
    }
    Archive::new(archive.hello.clone(), records)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hello() -> Hello {
        Archive::factory().hello
    }

    fn channel() -> Channel {
        Channel {
            slot: 1,
            name: "W1AW".into(),
            rx_freq_hz: 146_940_000,
            tx_freq_hz: 146_340_000,
            rx_only: false,
            tx_tone: Tone {
                mode: "ctcss".into(),
                ctcss_tenth_hz: 1000,
                dcs_code: 0,
                dcs_inverted: false,
            },
            rx_tone: Tone {
                mode: "dcs".into(),
                ctcss_tenth_hz: 0,
                dcs_code: 23,
                dcs_inverted: true,
            },
            narrow: false,
            power: "medium".into(),
            skip: true,
            mode_raw: Some(2),
        }
    }

    fn answer(ty: u8, sequence: u8, status: u8, rest: &[u8]) -> Vec<u8> {
        let mut payload = vec![status];
        payload.extend_from_slice(rest);
        let mut body = vec![ty | 0x80, sequence];
        body.extend_from_slice(&payload);
        body.extend_from_slice(&crc16(&body).to_le_bytes());
        let mut wire = cobs_encode(&body);
        wire.push(0);
        wire
    }

    #[test]
    fn crc_and_cobs_match_protocol_vectors() {
        assert_eq!(crc16(b"123456789"), 0x29B1);
        for source in [
            &[][..],
            &[0][..],
            &[0, 0][..],
            &[1, 2, 3][..],
            &[0x11, 0, 0x22, 0, 0][..],
            &[0x55; 254][..],
        ] {
            assert_eq!(cobs_decode(&cobs_encode(source)).unwrap(), source);
        }
        assert!(cobs_decode(&[0, 1]).is_err());
        assert!(cobs_decode(&[5, 1]).is_err());
    }

    #[test]
    fn frames_round_trip_and_reject_damage() {
        let wire = encode_request(
            msg::HELLO,
            1,
            &hello_payload("Liberated Bread").unwrap(),
            true,
        )
        .unwrap();
        assert_eq!(wire[0], 0);
        assert_eq!(wire.last(), Some(&0));
        assert!(!wire[1..wire.len() - 1].contains(&0));
        let frame = decode_frame(&wire[1..wire.len() - 1]).unwrap();
        assert_eq!((frame.ty, frame.sequence), (msg::HELLO, 1));
        assert_eq!(&frame.payload[..9], &[1, 0, 0, 0, 0, 0, 0, 0, 0]);
        let mut damaged = wire[1..wire.len() - 1].to_vec();
        damaged[2] ^= 1;
        assert!(decode_frame(&damaged).is_err());
        assert!(encode_request(msg::HELLO, 1, &[0; 241], false).is_err());
    }

    #[test]
    fn hello_is_checked_for_protocol_model_and_layout() {
        let mut rest = vec![1, 240, 1, 6];
        rest.extend_from_slice(b"0.9.18");
        rest.extend([1, 0, 3, 3]);
        rest.extend_from_slice(&0x12345678u32.to_le_bytes());
        let parsed = parse_hello(&rest).unwrap();
        assert_eq!(parsed.firmware, "0.9.18");
        assert_eq!(parsed.model, MODEL_RT950_PRO);
        assert_eq!(parsed.lists_generation, 0x12345678);
        parsed.for_archive().unwrap();

        let mut wrong = rest.clone();
        wrong[0] = 3;
        assert!(parse_hello(&wrong).unwrap().for_archive().is_err());
        let mut wrong = rest.clone();
        wrong.push(2);
        assert!(parse_hello(&wrong).unwrap().for_archive().is_err());
        let mut wrong = rest;
        let build_at = wrong.len() - 8;
        wrong[build_at + 3] = 2;
        assert!(parse_hello(&wrong).unwrap().for_archive().is_err());
    }

    #[test]
    fn a_channel_goes_into_an_erased_slot_as_into_a_new_one() {
        let mut archive = Archive::factory();
        archive.records.retain(|r| r.what != what::CHANNEL);
        let new = encode_channels(&archive, &[channel()]).unwrap();
        archive
            .records
            .push(Record::new(what::CHANNEL, 0, Vec::new()));
        let archive = Archive::new(archive.hello, archive.records).unwrap();
        let erased = encode_channels(&archive, &[channel()]).unwrap();
        assert_eq!(erased.records, new.records);
        assert_eq!(decode_channels(&erased).unwrap().len(), 1);
    }

    #[test]
    fn record_payloads_and_fragmented_answers() {
        let read = read_record_payload(what::SETTINGS, 0, 200, 200);
        assert_eq!(read, [1, 0, 0, 200, 0, 200]);
        let wire = answer(msg::READ, 7, 0, &[2, 0, 0x55, 0x66]);
        let response = decode_frame(&wire[..wire.len() - 1]).unwrap().payload;
        assert_eq!(parse_read_chunk(&response[1..], 0).unwrap().total, 2);

        let payload = write_many_payload(
            what::CHANNEL,
            &[
                Record::new(what::CHANNEL, 0, vec![0; 41]),
                Record::new(what::CHANNEL, 7, vec![1; 40]),
            ],
        )
        .unwrap();
        // An answer leads with the index to go on from, then the same records.
        let mut answer = 8u16.to_le_bytes().to_vec();
        answer.extend_from_slice(&payload[1..]);
        let parsed = parse_read_many(what::CHANNEL, &answer).unwrap();
        assert_eq!(parsed.next, 8);
        assert_eq!(parsed.records.len(), 2);
        assert_eq!(parsed.records[1].index, 7);
    }

    #[test]
    fn archive_round_trip_retains_raw_records() {
        let archive = Archive::new(
            hello(),
            vec![
                Record::new(what::SETTINGS, 0, vec![1, 2, 3]),
                Record::new(what::APRS, 0, vec![4; 129]),
                Record::new(what::CHANNEL, 0, vec![0; 41]),
                Record::new(what::ZONE, 0, vec![5; 28]),
            ],
        )
        .unwrap();
        let bytes = archive.encode();
        assert_eq!(u16::from_le_bytes([bytes[20], bytes[21]]), 4);
        assert_eq!(Archive::decode(&bytes).unwrap(), archive);
        let mut damaged = bytes;
        damaged[30] ^= 1;
        assert!(Archive::decode(&damaged).is_err());
        assert!(Archive::new(hello(), vec![]).is_err());
    }

    #[test]
    fn channels_round_trip_and_keep_unmodelled_fields() {
        let mut base = Archive::factory();
        let original = channel();
        let mut record = channel_to_record(&original, None).unwrap();
        assert_eq!(record.data[2..4], NO_ZONE.to_le_bytes());
        record.data[2..4].copy_from_slice(&3u16.to_le_bytes());
        record.data[35] = 9;
        record.data[36] = 4;
        record.data[40] = 0x12;
        base.records.push(record.clone());
        let decoded = channel_from_record(&record).unwrap();
        assert_eq!(decoded.name, "W1AW");
        assert_eq!(decoded.tx_freq_hz, 146_340_000);
        assert_eq!(decoded.mode_raw, Some(2));
        assert!(!decoded.narrow);
        assert_eq!(decoded.rx_tone.dcs_code, 23);
        assert!(decoded.rx_tone.dcs_inverted);
        assert_eq!(decoded.power, "medium");
        assert!(decoded.skip);

        let rewritten = channel_to_record(&decoded, Some(&record)).unwrap();
        assert_eq!(rewritten.data, record.data);
        let updated = encode_channels(&base, &[decoded]).unwrap();
        assert!(updated.get(what::ZONE, 3).is_none());
        assert_eq!(updated.get(what::CHANNEL, 0).unwrap().data[2..4], [3, 0]);
        assert_eq!(updated.get(what::CHANNEL, 0).unwrap().data[40], 0x12);
    }

    #[test]
    fn a_frequency_no_radio_has_is_refused() {
        for rx in [0, u32::MAX] {
            let mut data = vec![0; CHANNEL_RECORD_LEN];
            data[4..8].copy_from_slice(&rx.to_le_bytes());
            let record = Record::new(what::CHANNEL, 0, data);
            assert!(channel_from_record(&record).is_err(), "{rx}");
        }
    }

    #[test]
    fn restore_plan_is_scoped_to_changes() {
        let current = Archive::new(
            hello(),
            vec![
                Record::new(what::SETTINGS, 0, vec![1]),
                Record::new(what::CHANNEL, 0, vec![0; 41]),
                Record::new(what::CHANNEL, 2, vec![2; 41]),
                Record::new(what::ZONE, 0, vec![3; 28]),
            ],
        )
        .unwrap();
        let backup = Archive::new(
            hello(),
            vec![
                Record::new(what::SETTINGS, 0, vec![1]),
                Record::new(what::CHANNEL, 0, vec![1; 41]),
                Record::new(what::ZONE, 0, vec![3; 28]),
            ],
        )
        .unwrap();
        let plan = restore_plan(&backup, &current).unwrap();
        assert!(matches!(plan.first(), Some(WriteOperation::Begin(2))));
        assert!(plan.iter().any(|op| matches!(op, WriteOperation::Many { what: what::CHANNEL, records } if records.iter().any(|r| r.index == 0 && r.data == vec![1; 41]))));
        assert!(plan.iter().any(|op| matches!(op, WriteOperation::Many { what: what::CHANNEL, records } if records.iter().any(|r| r.index == 2 && r.data.is_empty()))));
        assert!(!plan
            .iter()
            .any(|op| matches!(op, WriteOperation::Record(_))));
        assert!(matches!(plan.last(), Some(WriteOperation::End)));
    }

    #[test]
    fn answer_helper_has_a_valid_crc() {
        let wire = answer(msg::HELLO, 1, 0, &[1, 240, 1]);
        let frame = decode_frame(&wire[..wire.len() - 1]).unwrap();
        assert_eq!((frame.ty, frame.sequence, frame.payload[0]), (0x81, 1, 0));
    }
}
