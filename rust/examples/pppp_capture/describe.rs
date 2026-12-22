// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! What a PPPP conversation is made of, with its contents left out.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write;
use std::net::{Ipv4Addr, SocketAddrV4};

use liberated_bread_core::protocol::pppp::{Packet, PORT};
use serde_json::Value;

use crate::pcap::Datagram;

/// Starts every message of the E1's command and status channels.
const MAGIC: &[u8] = b"XZYH";

/// How many messages of a stream are shown one by one.
const SHOWN: usize = 40;

/// The longest header that is looked for.
const LONGEST_HEADER: usize = 64;

pub fn describe(datagrams: &[Datagram]) -> String {
    let mut out = String::new();
    let packets: Vec<_> = datagrams
        .iter()
        .filter_map(|d| Some((d, Packet::decode(d.bytes)?)))
        .collect();
    // Any datagram can begin like PPPP by chance, but not go on like it.
    let talkers: BTreeSet<Ipv4Addr> = packets
        .iter()
        .filter(|(_, p)| {
            matches!(
                p,
                Packet::Punch(_) | Packet::Ready(_) | Packet::Data { .. } | Packet::Ack { .. }
            )
        })
        .flat_map(|(d, _)| [*d.from.ip(), *d.to.ip()])
        .collect();
    if talkers.is_empty() {
        return no_pppp(datagrams);
    }
    let device = packets.iter().find_map(|(d, p)| match p {
        Packet::Punch(_) => Some(*d.from.ip()),
        _ => None,
    });
    let who = |address: &SocketAddrV4| match device {
        Some(device) if device == *address.ip() => "device",
        Some(_) => "app",
        // Seen from the middle on, so all that is known is that there are two.
        None if Some(address.ip()) == talkers.first() => "one side",
        None => "other side",
    };

    out += "Datagrams\n";
    let mut kinds = BTreeMap::<String, usize>::new();
    for (d, packet) in &packets {
        if talkers.contains(d.from.ip()) {
            let line = match packet {
                Packet::LanSearch => format!("app: search, to port {}", d.to.port()),
                Packet::Punch(id) => format!("{}: found, as {}", who(&d.from), id_shape(id)),
                Packet::Other(kind) => format!("{}: of unknown type {kind:#04x}", who(&d.from)),
                Packet::Ready(_) => format!("{}: ready", who(&d.from)),
                Packet::Data { channel, .. } => format!("{}: data {channel}", who(&d.from)),
                Packet::Ack { channel, .. } => format!("{}: ack {channel}", who(&d.from)),
                Packet::Alive | Packet::AliveAck => format!("{}: alive", who(&d.from)),
                Packet::Close => format!("{}: close", who(&d.from)),
            };
            *kinds.entry(line).or_default() += 1;
        }
    }
    for (line, count) in kinds {
        let _ = writeln!(out, "  {count:>6} x {line}");
    }

    let streams: Vec<_> = streams(&packets)
        .into_iter()
        .map(|((from, _, channel), runs)| (format!("{}, channel {channel}", who(&from)), runs))
        .collect();
    let messages: Vec<_> = streams
        .iter()
        .flat_map(|(_, runs)| runs.iter().flat_map(|run| split_at_magic(run)))
        .collect();
    let header = Header::of(&messages);
    if !messages.is_empty() {
        let _ = writeln!(out, "\nXZYH header\n  {header}");
    }
    for (name, runs) in &streams {
        let _ = writeln!(out, "\n{name}");
        if runs.len() > 1 {
            let _ = writeln!(
                out,
                "  ({} pieces missing from the capture)",
                runs.len() - 1
            );
        }
        let mut bodies = vec![];
        let mut lines = vec![];
        for run in runs {
            let parts = split_at_magic(run);
            if !parts.is_empty() {
                for part in parts {
                    lines.push(match header.length() {
                        Some(n) if n <= part.bytes.len() => {
                            let (head, body) = part.bytes.split_at(n);
                            bodies.push(body);
                            format!("{} + {}", hex(head), body_shape(body))
                        }
                        _ => format!("{} bytes in all", part.bytes.len()),
                    });
                }
            } else if let Some(frames) = file_frames(run) {
                for (head, body) in frames {
                    lines.push(format!("{} + {}", hex(head), body_shape(body)));
                }
            } else {
                let head = &run[..run.len().min(8)];
                lines.push(format!("{}…, {} bytes in all", hex(head), run.len()));
            }
        }
        for line in lines.iter().take(SHOWN) {
            let _ = writeln!(out, "  {line}");
        }
        if lines.len() > SHOWN {
            let _ = writeln!(out, "  and {} more", lines.len() - SHOWN);
        }
        out += &sealed(&bodies);
    }
    out
}

/// What there is to say when nothing decodes: scrambled PPPP is still a
/// search of four bytes to everyone.
fn no_pppp(datagrams: &[Datagram]) -> String {
    let to_port = datagrams.iter().filter(|d| d.to.port() == PORT).count();
    let searches: BTreeSet<u16> = datagrams
        .iter()
        .filter(|d| d.bytes.len() == 4 && d.to.ip().octets()[3] == 255)
        .map(|d| d.to.port())
        .collect();
    format!(
        "No PPPP that can be read, in {} UDP datagrams.\n\
         {to_port} of them went to its usual port, {PORT}.\n\
         Broadcasts of four bytes, as its search is, went to these ports: {searches:?}.\n\
         If there are any, the device scrambles its datagrams.\n",
        datagrams.len()
    )
}

fn id_shape(id: &impl ToString) -> String {
    let id = id.to_string();
    let parts: Vec<_> = id.split('-').map(|p| p.len().to_string()).collect();
    format!("an id of {} characters", parts.join(" + "))
}

fn hex(bytes: &[u8]) -> String {
    let each: Vec<_> = bytes.iter().map(|b| format!("{b:02x}")).collect();
    each.join(" ")
}

/// From, to, and channel.
type Stream = (SocketAddrV4, SocketAddrV4, u8);

/// Each stream put back in order, in as many runs as there are gaps in it.
fn streams(packets: &[(&Datagram, Packet)]) -> BTreeMap<Stream, Vec<Vec<u8>>> {
    let mut pieces = BTreeMap::<Stream, BTreeMap<i64, &[u8]>>::new();
    for (d, packet) in packets {
        if let Packet::Data {
            channel,
            index,
            bytes,
        } = packet
        {
            let stream = pieces.entry((d.from, d.to, *channel)).or_default();
            // Pieces are numbered in two bytes, and a print has more of them.
            let last = stream.last_key_value().map_or(0, |(i, _)| *i);
            let ahead = index.wrapping_sub(last as u16) as i16;
            stream.insert(last + i64::from(ahead), bytes);
        }
    }
    pieces
        .into_iter()
        .map(|(stream, pieces)| {
            let mut runs: Vec<Vec<u8>> = vec![];
            let mut next = None;
            for (index, bytes) in pieces {
                if next != Some(index) {
                    runs.push(vec![]);
                }
                runs.last_mut().expect("just pushed").extend(bytes);
                next = Some(index + 1);
            }
            (stream, runs)
        })
        .collect()
}

struct Message<'a> {
    bytes: &'a [u8],
    /// Nothing follows it, so it may go on after what was captured.
    last: bool,
}

/// The messages in a run, from the first that begins in it.
fn split_at_magic(run: &[u8]) -> Vec<Message<'_>> {
    let starts: Vec<_> = (0..run.len())
        .filter(|i| run[*i..].starts_with(MAGIC))
        .collect();
    let ends = starts.iter().skip(1).copied().chain([run.len()]);
    starts
        .iter()
        .zip(ends)
        .map(|(start, end)| Message {
            bytes: &run[*start..end],
            last: end == run.len(),
        })
        .collect()
}

/// What the messages have in common.
#[derive(Default)]
struct Header {
    /// Where the length is, how wide, whether big-endian, and how much more
    /// than it a message is long.
    field: Option<(usize, usize, bool, usize)>,
    /// Where the JSON begins, in messages that have it in the clear.
    json_at: Option<usize>,
}

impl Header {
    fn of(messages: &[Message]) -> Self {
        let json_at = messages.iter().find_map(|m| {
            let at = m
                .bytes
                .iter()
                .take(LONGEST_HEADER)
                .position(|b| *b == b'{')?;
            json(&m.bytes[at..]).map(|_| at)
        });
        let whole: Vec<_> = messages.iter().filter(|m| !m.last).collect();
        let lengths: BTreeSet<_> = whole.iter().map(|m| m.bytes.len()).collect();
        // Fewer would agree on something by chance.
        let field = (whole.len() >= 3 && lengths.len() >= 2).then(|| {
            [(4, false), (4, true), (2, false), (2, true)]
                .into_iter()
                .flat_map(|(width, big)| (4..=28).map(move |at| (at, width, big)))
                .find_map(|(at, width, big)| {
                    let rests: BTreeSet<_> = whole
                        .iter()
                        .map(|m| m.bytes.len().checked_sub(number(m.bytes, at, width, big)?))
                        .collect();
                    match (rests.first()?, rests.len()) {
                        (Some(rest), 1) if *rest == 0 || (at + width..=64).contains(rest) => {
                            Some((at, width, big, *rest))
                        }
                        _ => None,
                    }
                })
        });
        Self {
            field: field.flatten(),
            json_at,
        }
    }

    fn length(&self) -> Option<usize> {
        match self.field {
            Some((.., rest)) if rest > 0 => Some(rest),
            _ => self.json_at,
        }
    }
}

impl std::fmt::Display for Header {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self.length() {
            Some(n) => write!(f, "{n} bytes long. ")?,
            None => write!(f, "Its length does not show. ")?,
        }
        match self.field {
            Some((at, width, big, rest)) => write!(
                f,
                "The length of {} is at byte {at}, {width} bytes {}-endian.",
                if rest > 0 {
                    "what follows it"
                } else {
                    "the whole message"
                },
                if big { "big" } else { "little" },
            ),
            None => write!(f, "Where a message's length is does not show."),
        }
    }
}

fn number(bytes: &[u8], at: usize, width: usize, big: bool) -> Option<usize> {
    let field = bytes.get(at..at + width)?;
    let add = |n: usize, b: &u8| n << 8 | *b as usize;
    Some(if big {
        field.iter().fold(0, add)
    } else {
        field.iter().rev().fold(0, add)
    })
}

/// The frames of a run on the E1's file channel, as its spec has them: two
/// bytes that are always the same, a type, a byte that is reserved and the
/// length. None when they do not add up.
fn file_frames(run: &[u8]) -> Option<Vec<(&[u8], &[u8])>> {
    let mut frames = vec![];
    let mut rest = run;
    while !rest.is_empty() {
        let (head, after) = rest.split_at_checked(8)?;
        if head[..2] != run[..2] {
            return None;
        }
        let length = number(head, 4, 4, false)?;
        // The last one may go on after what was captured.
        let (body, after) = after.split_at(length.min(after.len()));
        if body.len() < length && frames.is_empty() {
            return None;
        }
        frames.push((head, body));
        rest = after;
    }
    Some(frames)
}

/// The JSON at the start of `bytes`, and how much comes after it.
fn json(bytes: &[u8]) -> Option<(Value, usize)> {
    let mut values = serde_json::Deserializer::from_slice(bytes).into_iter();
    let value: Value = values.next()?.ok()?;
    (value.is_object() || value.is_array()).then(|| (value, bytes.len() - values.byte_offset()))
}

fn body_shape(body: &[u8]) -> String {
    let size = format!("{} bytes", body.len());
    match json(body) {
        Some((value, 0)) => format!("{size}: {}", shape(&value)),
        Some((value, more)) => format!("{size}: {} and {more} bytes", shape(&value)),
        None => size,
    }
}

/// `value` with the kind of each thing in it in place of the thing.
fn shape(value: &Value) -> String {
    match value {
        Value::Null | Value::Bool(_) => value.to_string(),
        // A code or a switch, and nobody's id.
        Value::Number(n) if n.as_u64().is_some_and(|n| n < 100) => n.to_string(),
        Value::Number(_) => "number".to_string(),
        Value::String(text) => text_shape(text),
        Value::Array(items) => match items.first() {
            Some(first) => format!("[{} x {}]", items.len(), shape(first)),
            None => "[]".to_string(),
        },
        Value::Object(fields) => {
            let fields: Vec<_> = fields
                .iter()
                .map(|(key, value)| match (key.as_str(), value) {
                    ("commandType", Value::Number(n)) => format!("{key}: {n}"),
                    // Named after some machine, by the look of it.
                    _ if key.bytes().filter(u8::is_ascii_digit).count() > 3 => {
                        format!("(a name): {}", shape(value))
                    }
                    _ => format!("{key}: {}", shape(value)),
                })
                .collect();
            format!("{{{}}}", fields.join(", "))
        }
    }
}

fn text_shape(text: &str) -> String {
    /// What a handshake says that is about the handshake.
    const PLAIN: [&str; 6] = ["handshake", "ecdh", "aes", "p256", "p-256", "secp256"];
    if let Some((value, 0)) = json(text.as_bytes()) {
        return format!("text of {}", shape(&value));
    }
    let lower = text.to_ascii_lowercase();
    if text.len() <= 32 && PLAIN.iter().any(|p| lower.contains(p)) {
        return format!("{text:?}");
    }
    let all = |f: fn(&u8) -> bool| !text.is_empty() && text.bytes().all(|b| f(&b));
    let kind = if all(u8::is_ascii_digit) {
        "digits"
    } else if all(u8::is_ascii_hexdigit) {
        "hex digits"
    } else if all(|b| b.is_ascii_alphanumeric() || b"+/=-_".contains(b)) {
        "letters and digits"
    } else {
        "characters"
    };
    format!("{} {kind}", text.chars().count())
}

/// What the bodies that cannot be read give away of how they are encrypted.
fn sealed(bodies: &[&[u8]]) -> String {
    let sealed: Vec<_> = bodies
        .iter()
        .filter(|b| b.len() >= 16 && json(b).is_none())
        .collect();
    if sealed.is_empty() {
        return String::new();
    }
    let blocks = sealed.iter().filter(|b| b.len() % 16 == 0).count();
    let starts: BTreeSet<_> = sealed.iter().map(|b| &b[..16]).collect();
    format!(
        "  Of {} that cannot be read, {blocks} are a multiple of 16 bytes long. Different\n  \
         first blocks among them: {}. Most messages say {{\"commandType\":1 first, which\n  \
         is one block: few different ones mean one IV for all, and as many as there\n  \
         are messages mean one for each.\n",
        sealed.len(),
        starts.len(),
    )
}
