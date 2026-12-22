// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The UDP datagrams in a packet capture, as tcpdump (pcap) and Wireshark
//! (pcapng) save it. IPv4 only, and nothing that was split into fragments.

use std::net::SocketAddrV4;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Datagram<'a> {
    pub from: SocketAddrV4,
    pub to: SocketAddrV4,
    pub bytes: &'a [u8],
}

/// None when `file` is not a capture. One that is cut short gives what there
/// is.
pub fn datagrams(file: &[u8]) -> Option<Vec<Datagram<'_>>> {
    let frames = match file.first_chunk()? {
        [0x0A, 0x0D, 0x0D, 0x0A] => pcapng(file),
        [0xD4, 0xC3, 0xB2, 0xA1] | [0x4D, 0x3C, 0xB2, 0xA1] => pcap(file, false),
        [0xA1, 0xB2, 0xC3, 0xD4] | [0xA1, 0xB2, 0x3C, 0x4D] => pcap(file, true),
        _ => return None,
    };
    Some(
        frames
            .into_iter()
            .filter_map(|(link, frame)| udp(ipv4(link, frame)?))
            .collect(),
    )
}

/// A frame, and what kind of network it is from.
type Frame<'a> = (u32, &'a [u8]);

fn u16_be(bytes: &[u8], at: usize) -> Option<u16> {
    Some(u16::from_be_bytes(*bytes.get(at..)?.first_chunk()?))
}

fn u32_at(bytes: &[u8], at: usize, big: bool) -> Option<usize> {
    let word = *bytes.get(at..)?.first_chunk()?;
    let value = if big {
        u32::from_be_bytes(word)
    } else {
        u32::from_le_bytes(word)
    };
    Some(value as usize)
}

fn pcap(file: &[u8], big: bool) -> Vec<Frame<'_>> {
    let mut frames = vec![];
    let mut at = 24;
    while let (Some(link), Some(length)) = (u32_at(file, 20, big), u32_at(file, at + 8, big)) {
        let Some(frame) = file[at..].get(16..).and_then(|f| f.get(..length)) else {
            break;
        };
        frames.push((link as u32 & 0xFFFF, frame));
        at += 16 + length;
    }
    frames
}

fn pcapng(mut file: &[u8]) -> Vec<Frame<'_>> {
    let mut frames = vec![];
    let mut big = false;
    let mut links = vec![];
    loop {
        if file.starts_with(&[0x0A, 0x0D, 0x0D, 0x0A]) {
            big = file.get(8) == Some(&0x1A);
            links.clear();
        }
        let (Some(kind), Some(length)) = (u32_at(file, 0, big), u32_at(file, 4, big)) else {
            return frames;
        };
        let Some(block) = file.get(..length).filter(|b| b.len() >= 12) else {
            return frames;
        };
        match kind {
            1 => links.push(u32_at(block, 8, big).map_or(0, |link| {
                // Two bytes of it, and two that are reserved.
                (if big { link >> 16 } else { link & 0xFFFF }) as u32
            })),
            6 => {
                let frame = u32_at(block, 20, big).and_then(|n| block.get(28..)?.get(..n));
                let link = u32_at(block, 8, big).and_then(|i| links.get(i));
                if let (Some(link), Some(frame)) = (link, frame) {
                    frames.push((*link, frame));
                }
            }
            _ => {}
        }
        file = &file[length..];
    }
}

/// The IPv4 packet in a frame.
fn ipv4(link: u32, frame: &[u8]) -> Option<&[u8]> {
    const IPV4: u16 = 0x0800;
    let packet = match link {
        // Ethernet, with or without VLAN tags.
        1 => {
            let mut at = 12;
            while matches!(u16_be(frame, at)?, 0x8100 | 0x88A8) {
                at += 4;
            }
            (u16_be(frame, at)? == IPV4).then(|| &frame[at + 2..])?
        }
        // Loopback.
        0 | 108 => frame.get(4..)?,
        // IP and nothing around it.
        12 | 14 | 101 | 228 => frame,
        // "Any interface" on Linux, before and since 2020.
        113 => (u16_be(frame, 14)? == IPV4).then(|| &frame[16..])?,
        276 => (u16_be(frame, 0)? == IPV4).then(|| frame.get(20..))??,
        _ => return None,
    };
    (packet.first()? >> 4 == 4).then_some(packet)
}

fn udp(packet: &[u8]) -> Option<Datagram<'_>> {
    const UDP: u8 = 17;
    let fragment = u16_be(packet, 6)? & 0x3FFF != 0;
    if fragment || *packet.get(9)? != UDP {
        return None;
    }
    let address = |at: usize| Some(*packet.get(at..)?.first_chunk::<4>()?);
    let segment = packet.get((packet[0] & 0xF) as usize * 4..)?;
    Some(Datagram {
        from: SocketAddrV4::new(address(12)?.into(), u16_be(segment, 0)?),
        to: SocketAddrV4::new(address(16)?.into(), u16_be(segment, 2)?),
        // Short frames are padded, so not simply the rest.
        bytes: segment.get(8..u16_be(segment, 4)? as usize)?,
    })
}
