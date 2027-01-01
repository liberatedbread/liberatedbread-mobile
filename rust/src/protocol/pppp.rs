// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! PPPP, the peer-to-peer transport of ThroughTek / CS2 devices: IP cameras by
//! the million, and the eufyMake E1. It finds a device on the local network by
//! its id and gives eight ordered byte streams to it over UDP, with no server
//! in between.
//!
//! This is the transport alone, and holds no socket and no clock: datagrams in
//! ([`Session::receive`]), datagrams out. What a device says over it is the
//! device's own.
//!
//! # Where this comes from
//!
//! The message types, their sizes and the port are as published in Wladimir
//! Palant's overview of the protocol
//! (<https://palant.info/2025/11/05/an-overview-of-the-pppp-protocol-for-iot-cameras/>).
//! The order of the opening, the big-endian fields and the four bytes in front
//! of a stream's data are how clients for such cameras generally do it.
//! An E1 answers the search, whatever port it came from, with
//! [`Packet::Punch`], opens a session, and carries its commands and status
//! over it as laid out here: tried on one, by
//! `test/live/eufy_e1_lan_live_test.dart`. It ends every session about
//! fifteen seconds in, with [`Packet::Close`].
//!
//! Not here: servers and relays, since the point is to need neither, and the
//! scrambling some devices put over whole datagrams, whose key a device's init
//! string would carry. A device that uses it stays silent to this.

use std::collections::BTreeMap;
use std::fmt;
use std::str::FromStr;

use crate::error::ProtocolError;

/// Where a device listens for [`Packet::LanSearch`]. It answers from a port of
/// its own choosing, and the session goes on there.
pub const PORT: u16 = 32108;

pub const CHANNELS: u8 = 8;

const MAGIC: u8 = 0xF1;
/// Starts the body of every message that belongs to a stream.
const STREAM: u8 = 0xD1;

/// The most data put in one datagram: well inside what any network carries
/// whole.
const CHUNK: usize = 1024;

/// How far ahead of the next piece one may arrive and still be kept.
const AHEAD: u16 = 512;
/// Total bytes held in the reorder buffer across all channels.
const MAX_EARLY_BYTES: usize = CHANNELS as usize * CHUNK * AHEAD as usize;

/// A device's id, which reads `ABCDEF-012345-WXYZ`: a prefix, a number and a
/// check code.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceId {
    prefix: String,
    number: u32,
    check: String,
}

impl DeviceId {
    const LENGTH: usize = 20;

    fn to_bytes(&self) -> [u8; Self::LENGTH] {
        let mut out = [0; Self::LENGTH];
        out[..self.prefix.len()].copy_from_slice(self.prefix.as_bytes());
        out[8..12].copy_from_slice(&self.number.to_be_bytes());
        out[12..][..self.check.len()].copy_from_slice(self.check.as_bytes());
        out
    }

    fn from_bytes(bytes: &[u8; Self::LENGTH]) -> Self {
        let text = |field: &[u8]| {
            let end = field.iter().position(|b| *b == 0).unwrap_or(field.len());
            String::from_utf8_lossy(&field[..end]).into_owned()
        };
        Self {
            prefix: text(&bytes[..8]),
            number: u32::from_be_bytes([bytes[8], bytes[9], bytes[10], bytes[11]]),
            check: text(&bytes[12..]),
        }
    }
}

/// With its dashes or, as some apps show it, without.
impl FromStr for DeviceId {
    type Err = ProtocolError;

    fn from_str(text: &str) -> Result<Self, ProtocolError> {
        let parts = || {
            let (prefix, rest) = text.split_at(text.find(|c: char| c.is_ascii_digit())?);
            let (number, check) = rest.split_at(rest.find(|c: char| !c.is_ascii_digit())?);
            let field = |s: &str| {
                let fits =
                    (1..=8).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_alphanumeric());
                fits.then(|| s.to_string())
            };
            Some(Self {
                prefix: field(prefix.trim_end_matches('-'))?,
                number: number.parse().ok()?,
                check: field(check.trim_start_matches('-'))?,
            })
        };
        // The id is not repeated: with the printer's key it is a way in.
        parts().ok_or_else(|| ProtocolError::ParameterMissing("a P2P device id".to_string()))
    }
}

impl fmt::Display for DeviceId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}-{:06}-{}", self.prefix, self.number, self.check)
    }
}

/// One datagram.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Packet {
    /// "Is anyone here?", to the whole network.
    LanSearch,
    /// A device's answer to it.
    Punch(DeviceId),
    /// "Ready", from each side in turn.
    Ready(DeviceId),
    /// The piece of a channel's stream numbered `index`.
    Data {
        channel: u8,
        index: u16,
        bytes: Vec<u8>,
    },
    /// The pieces of it that arrived.
    Ack {
        channel: u8,
        indices: Vec<u16>,
    },
    Alive,
    AliveAck,
    Close,
    /// Something only servers and relays are sent, or that is not known here.
    Other(u8),
}

impl Packet {
    pub fn encode(&self) -> Vec<u8> {
        let (kind, body) = match self {
            Packet::LanSearch => (0x30, vec![]),
            Packet::Punch(id) => (0x41, id.to_bytes().to_vec()),
            Packet::Ready(id) => (0x42, id.to_bytes().to_vec()),
            Packet::Data {
                channel,
                index,
                bytes,
            } => {
                let [hi, lo] = index.to_be_bytes();
                (0xD0, [&[STREAM, *channel, hi, lo], &bytes[..]].concat())
            }
            Packet::Ack { channel, indices } => {
                let mut body = vec![STREAM, *channel];
                body.extend((indices.len() as u16).to_be_bytes());
                body.extend(indices.iter().flat_map(|i| i.to_be_bytes()));
                (0xD1, body)
            }
            Packet::Alive => (0xE0, vec![]),
            Packet::AliveAck => (0xE1, vec![]),
            Packet::Close => (0xF0, vec![]),
            Packet::Other(kind) => (*kind, vec![]),
        };
        let mut out = vec![MAGIC, kind];
        out.extend((body.len() as u16).to_be_bytes());
        out.extend(body);
        out
    }

    /// None for a datagram that is not PPPP, or not whole.
    pub fn decode(datagram: &[u8]) -> Option<Self> {
        let [MAGIC, kind, hi, lo, body @ ..] = datagram else {
            return None;
        };
        let body = body.get(..u16::from_be_bytes([*hi, *lo]) as usize)?;
        let id = || body.first_chunk().map(DeviceId::from_bytes);
        Some(match kind {
            0x30 => Packet::LanSearch,
            0x41 => Packet::Punch(id()?),
            0x42 => Packet::Ready(id()?),
            0xD0 | 0xD1 => {
                let [STREAM, channel @ 0..CHANNELS, hi, lo, rest @ ..] = body else {
                    return None;
                };
                let (channel, number) = (*channel, u16::from_be_bytes([*hi, *lo]));
                if *kind == 0xD0 {
                    Packet::Data {
                        channel,
                        index: number,
                        bytes: rest.to_vec(),
                    }
                } else {
                    let (pairs, _) = rest.as_chunks::<2>();
                    Packet::Ack {
                        channel,
                        indices: pairs
                            .iter()
                            .take(number as usize)
                            .map(|pair| u16::from_be_bytes(*pair))
                            .collect(),
                    }
                }
            }
            0xE0 => Packet::Alive,
            0xE1 => Packet::AliveAck,
            0xF0 => Packet::Close,
            other => Packet::Other(*other),
        })
    }
}

/// What a device's answer to [`Packet::LanSearch`] says, by the names a spec's
/// `binary:` fields use: its id, and nothing else. Cameras by the million
/// answer like this too, so a spec has to say how its own devices' ids start.
pub fn discovery_fields(datagram: &[u8]) -> Option<BTreeMap<String, String>> {
    let Packet::Punch(id) = Packet::decode(datagram)? else {
        return None;
    };
    // Written out and read back, so that only what is an id gives one.
    let text = id.to_string();
    text.parse()
        .is_ok_and(|read: DeviceId| read == id)
        .then(|| BTreeMap::from([("p2p_did".to_string(), text)]))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum State {
    /// The device has not been heard from.
    Searching,
    /// It answered, and has yet to say it is ready.
    Found,
    Open,
    Closed,
}

/// What came of one datagram.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Received {
    /// Datagrams to send the device now.
    pub reply: Vec<Vec<u8>>,
    /// What it said, by channel, in order.
    pub data: Vec<(u8, Vec<u8>)>,
}

/// The client's end of a session with one device.
///
/// The caller sends [`Session::tick`]'s datagrams about once a second: to the
/// whole network at [`PORT`] while searching, and from then on to wherever the
/// answer came from.
#[derive(Debug)]
pub struct Session {
    device: DeviceId,
    state: State,
    /// By channel, the number of the next piece to send and to receive.
    outgoing: [u16; CHANNELS as usize],
    incoming: [u16; CHANNELS as usize],
    /// Sent, and not yet known to have arrived.
    unacked: BTreeMap<(u8, u16), Vec<u8>>,
    /// Arrived ahead of a piece that has not.
    early: BTreeMap<(u8, u16), Vec<u8>>,
    early_bytes: usize,
}

impl Session {
    pub fn new(device: DeviceId) -> Self {
        Self {
            device,
            state: State::Searching,
            outgoing: Default::default(),
            incoming: Default::default(),
            unacked: BTreeMap::new(),
            early: BTreeMap::new(),
            early_bytes: 0,
        }
    }

    pub fn state(&self) -> State {
        self.state
    }

    /// What to send when time has passed: whatever may have been lost, and a
    /// sign of life.
    pub fn tick(&self) -> Vec<Vec<u8>> {
        match self.state {
            State::Searching => vec![Packet::LanSearch.encode()],
            State::Found => vec![Packet::Ready(self.device.clone()).encode()],
            State::Open => self
                .unacked
                .values()
                .cloned()
                .chain([Packet::Alive.encode()])
                .collect(),
            State::Closed => vec![],
        }
    }

    /// The datagrams that say `bytes` on `channel`.
    pub fn send(&mut self, channel: u8, bytes: &[u8]) -> Result<Vec<Vec<u8>>, ProtocolError> {
        if self.state != State::Open || channel >= CHANNELS {
            return Err(ProtocolError::ParameterMissing(
                "an open session, and one of its eight channels".to_string(),
            ));
        }
        Ok(bytes
            .chunks(CHUNK)
            .map(|chunk| {
                let next = &mut self.outgoing[channel as usize];
                let index = std::mem::replace(next, next.wrapping_add(1));
                let datagram = Packet::Data {
                    channel,
                    index,
                    bytes: chunk.to_vec(),
                }
                .encode();
                self.unacked.insert((channel, index), datagram.clone());
                datagram
            })
            .collect())
    }

    /// Take in a datagram. One that is not from this device, or makes no
    /// sense, changes nothing.
    pub fn receive(&mut self, datagram: &[u8]) -> Received {
        let mut out = Received::default();
        let Some(packet) = Packet::decode(datagram) else {
            return out;
        };
        match (self.state, packet) {
            (State::Closed, _) => {}
            (State::Searching, Packet::Punch(id)) if id == self.device => {
                self.state = State::Found;
                out.reply = self.tick();
            }
            (State::Searching | State::Found, Packet::Ready(id)) if id == self.device => {
                // Said again, in case it was the device that began.
                out.reply = vec![Packet::Ready(id).encode()];
                self.state = State::Open;
            }
            (State::Searching, _) => {}
            (_, Packet::Alive) => out.reply = vec![Packet::AliveAck.encode()],
            (_, Packet::Close) => {
                self.state = State::Closed;
                self.unacked.clear();
                self.early.clear();
                self.early_bytes = 0;
            }
            (State::Open, Packet::Ack { channel, indices }) => {
                for index in indices {
                    self.unacked.remove(&(channel, index));
                }
            }
            (
                State::Open,
                Packet::Data {
                    channel,
                    index,
                    bytes,
                },
            ) => self.take(channel, index, bytes, &mut out),
            _ => {}
        }
        out
    }

    fn take(&mut self, channel: u8, index: u16, bytes: Vec<u8>, out: &mut Received) {
        let next = &mut self.incoming[channel as usize];
        let ahead = index.wrapping_sub(*next);
        if ahead < AHEAD {
            if ahead == 0 {
                // The next piece is delivered at once, never left waiting for
                // room in the buffer it would itself drain.
                out.data.push((channel, bytes));
                *next = next.wrapping_add(1);
            } else {
                let key = (channel, index);
                if !self.early.contains_key(&key) {
                    if self.early_bytes.saturating_add(bytes.len()) > MAX_EARLY_BYTES {
                        // Not acknowledged, so it comes again once room is made.
                        return;
                    }
                    self.early_bytes += bytes.len();
                    self.early.insert(key, bytes);
                }
            }
            while let Some(bytes) = self.early.remove(&(channel, *next)) {
                self.early_bytes -= bytes.len();
                out.data.push((channel, bytes));
                *next = next.wrapping_add(1);
            }
        } else if ahead <= u16::MAX / 2 {
            // Too far ahead to keep. Not acknowledged, so it comes again.
            return;
        }
        // One had already is acknowledged too: its first acknowledgement must
        // have been lost.
        let ack = Packet::Ack {
            channel,
            indices: vec![index],
        };
        out.reply.push(ack.encode());
    }

    /// End the session, with what tells the device so.
    pub fn close(&mut self) -> Vec<Vec<u8>> {
        let was = std::mem::replace(&mut self.state, State::Closed);
        self.unacked.clear();
        self.early.clear();
        self.early_bytes = 0;
        match was {
            State::Found | State::Open => vec![Packet::Close.encode()],
            State::Searching | State::Closed => vec![],
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ID: &str = "ABCDEF-012345-WXYZ";

    fn id() -> DeviceId {
        ID.parse().unwrap()
    }

    fn open() -> Session {
        let mut session = Session::new(id());
        session.receive(&Packet::Punch(id()).encode());
        session.receive(&Packet::Ready(id()).encode());
        assert_eq!(session.state(), State::Open);
        session
    }

    fn data(index: u16, bytes: &[u8]) -> Vec<u8> {
        Packet::Data {
            channel: 2,
            index,
            bytes: bytes.to_vec(),
        }
        .encode()
    }

    fn ack(index: u16) -> Vec<u8> {
        Packet::Ack {
            channel: 2,
            indices: vec![index],
        }
        .encode()
    }

    #[test]
    fn a_device_id_reads_the_same_with_and_without_its_dashes() {
        assert_eq!("ABCDEF012345WXYZ".parse::<DeviceId>().unwrap(), id());
        assert_eq!(id().to_string(), ID);
        assert_eq!(&id().to_bytes(), b"ABCDEF\0\0\x00\x00\x30\x39WXYZ\0\0\0\0");
        assert_eq!(DeviceId::from_bytes(&id().to_bytes()), id());
        for bad in [
            "",
            "ABC",
            "ABC-123",
            "-123-ABC",
            "ABCDEFGHI-1-A",
            "A-99999999999-B",
        ] {
            let error = bad.parse::<DeviceId>().unwrap_err().to_string();
            assert!(bad.is_empty() || !error.contains(bad), "{error}");
        }
    }

    #[test]
    fn packets_are_laid_out_as_published() {
        assert_eq!(Packet::LanSearch.encode(), [0xF1, 0x30, 0, 0]);
        assert_eq!(&Packet::Punch(id()).encode()[..4], [0xF1, 0x41, 0, 20]);
        assert_eq!(
            data(258, b"hi"),
            [0xF1, 0xD0, 0, 6, 0xD1, 2, 1, 2, b'h', b'i']
        );
        let two = Packet::Ack {
            channel: 2,
            indices: vec![1, 258],
        };
        assert_eq!(two.encode(), [0xF1, 0xD1, 0, 8, 0xD1, 2, 0, 2, 0, 1, 1, 2]);
        for packet in [
            Packet::LanSearch,
            Packet::Ready(id()),
            two,
            Packet::Alive,
            Packet::AliveAck,
            Packet::Close,
            Packet::Other(0x20),
        ] {
            assert_eq!(Packet::decode(&packet.encode()), Some(packet));
        }
    }

    #[test]
    fn the_search_goes_on_until_the_right_device_is_ready() {
        let mut session = Session::new(id());
        let search = vec![Packet::LanSearch.encode()];
        let ready = vec![Packet::Ready(id()).encode()];
        assert_eq!(session.tick(), search);

        let someone_else: DeviceId = "OTHER-000001-AAAAA".parse().unwrap();
        assert_eq!(
            session.receive(&Packet::Punch(someone_else).encode()),
            Received::default()
        );
        assert_eq!(session.state(), State::Searching);

        assert_eq!(session.receive(&Packet::Punch(id()).encode()).reply, ready);
        assert_eq!(session.state(), State::Found);
        assert_eq!(session.tick(), ready, "in case it was lost");
        assert!(session.send(0, b"too soon").is_err());

        session.receive(&ready[0]);
        assert_eq!(session.state(), State::Open);
        assert_eq!(session.tick(), [Packet::Alive.encode()]);
        assert_eq!(
            session.receive(&Packet::Alive.encode()).reply,
            [Packet::AliveAck.encode()]
        );
    }

    #[test]
    fn what_arrives_out_of_order_or_twice_is_read_once_and_in_order() {
        let mut session = open();
        let late = session.receive(&data(1, b"b"));
        assert_eq!((late.reply, late.data), (vec![ack(1)], vec![]));
        let both = session.receive(&data(0, b"a"));
        assert_eq!(both.data, [(2, b"a".to_vec()), (2, b"b".to_vec())]);
        let again = session.receive(&data(0, b"a"));
        assert_eq!((again.reply, again.data), (vec![ack(0)], vec![]));
        // Too far ahead to be kept, so not to be called received either.
        assert_eq!(session.receive(&data(9000, b"z")), Received::default());
    }

    #[test]
    fn the_reorder_buffer_is_bounded_in_bytes() {
        let mut session = open();
        let big = vec![0x55; 65_000];
        let mut kept = 0;
        for index in 1..AHEAD {
            let received = session.receive(&data(index, &big));
            if !received.reply.is_empty() {
                kept += big.len();
            }
        }
        assert_eq!(session.early_bytes, kept);
        assert!(kept <= MAX_EARLY_BYTES);
        assert!(kept + big.len() > MAX_EARLY_BYTES);
        // The withheld piece still arrives even when it is itself too large
        // for the space left, and only what was kept follows.
        let received = session.receive(&data(0, &big));
        assert_eq!(received.data.len(), 1 + kept / big.len());
        assert_eq!(session.early_bytes, 0);
    }

    #[test]
    fn piece_numbers_wrap_around() {
        let mut session = open();
        session.incoming[2] = u16::MAX;
        assert_eq!(session.receive(&data(0, b"b")).data, []);
        let both = session.receive(&data(u16::MAX, b"a"));
        assert_eq!(both.data, [(2, b"a".to_vec()), (2, b"b".to_vec())]);
        assert_eq!(session.receive(&data(u16::MAX, b"a")).data, []);
    }

    #[test]
    fn what_is_sent_is_sent_again_until_it_is_known_to_have_arrived() {
        let mut session = open();
        let long = vec![7; CHUNK + 1];
        let sent = session.send(2, &long).unwrap();
        assert_eq!(sent, [data(0, &long[..CHUNK]), data(1, &[7])]);
        let alive = Packet::Alive.encode();
        assert_eq!(
            session.tick(),
            [sent[0].clone(), sent[1].clone(), alive.clone()]
        );
        session.receive(&ack(0));
        assert_eq!(session.tick(), [sent[1].clone(), alive.clone()]);
        session.receive(&ack(1));
        assert_eq!(session.tick(), [alive]);
        assert!(session.send(CHANNELS, b"x").is_err());
    }

    #[test]
    fn either_side_can_end_it() {
        let mut session = open();
        assert_eq!(session.close(), [Packet::Close.encode()]);
        assert_eq!(session.close(), Vec::<Vec<u8>>::new());

        let mut session = open();
        session.receive(&Packet::Close.encode());
        assert_eq!(session.state(), State::Closed);
        assert_eq!(session.tick(), Vec::<Vec<u8>>::new());
        assert_eq!(session.receive(&data(0, b"a")), Received::default());
    }

    #[test]
    fn a_datagram_that_makes_no_sense_changes_nothing() {
        let mut session = open();
        let whole = data(0, b"abc");
        for length in 0..whole.len() {
            assert_eq!(session.receive(&whole[..length]), Received::default());
        }
        for bad in [
            &[0xF2, 0xD0, 0, 0][..],
            &[0xF1, 0xD0, 0, 4, 0xD2, 0, 0, 0],
            &[0xF1, 0xD0, 0, 4, 0xD1, 8, 0, 0],
            &[0xF1, 0x41, 0, 3, 1, 2, 3],
            // An acknowledgement of more pieces than it names.
            &[0xF1, 0xD1, 0, 5, 0xD1, 0, 0xFF, 0xFF, 0],
        ] {
            assert_eq!(session.receive(bad), Received::default());
        }
        assert_eq!(session.state(), State::Open);
    }

    #[test]
    fn an_answer_to_the_search_names_the_device() {
        // The shape an E1 was recorded giving, with an invented number and code.
        let answer = b"\xF1\x41\x00\x14USPRAKM\0\x00\x00\x30\x39ABCDE\0\0\0";
        let fields = crate::protocol::binary_discovery::fields(answer).unwrap();
        assert_eq!(fields["p2p_did"], "USPRAKM-012345-ABCDE");

        for stray in [
            // The search itself, which a broadcast can bring back.
            &b"\xF1\x30\x00\x00"[..],
            &answer[..20],
            b"\xF1\x41\x00\x14\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0",
            b"\xF1\xE0\x00\x00",
        ] {
            assert_eq!(discovery_fields(stray), None);
        }
    }
}
