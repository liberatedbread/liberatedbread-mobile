// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Radtel RT-950 Pro programming over its stock Bluetooth link.
//!
//! The handshake answers, the memory map and the APRS block's own address
//! space are as measured on an RT-950 Pro by PE1HVH
//! (github.com/pe1hvh/chirp_radtel_rt950pro); the unlock and the write timings
//! by VK3NWG's Bluetooth bridge. Nothing here has been on a radio of ours.

use super::models::{RadioModel, RadioProtocol};
use super::uv17pro::{self, HandshakeExchange, HANDSHAKE_F};
use super::{Block, ACK, REPLY_HEADER_LEN};
use crate::error::ProtocolError;

pub const BLOCK_SIZE: u16 = 0x80;
/// Stands for the APRS block among a model's regions. No radio address: the
/// block has commands, and an address space, to itself.
pub const APRS_ADDR: u16 = 0xFFFF;
/// Where the block is in that space.
const APRS_WIRE_ADDR: u16 = 0x0000;
/// Ends a session, unanswered.
pub const CMD_END: &[u8] = &[0x45];
/// Written once per connection to the control characteristic: the radio
/// ignores the data channel until then. The maker's app sends four 0x3F, a
/// speed selector and random bytes, and the radio takes any.
pub const BLE_UNLOCK: &[u8] = &[
    0x3F, 0x3F, 0x3F, 0x3F, 0x02, 0x2E, 0x17, 0x1D, 0x5E, 0x57, 0x25, 0x2F, 0x57, 0x13, 0x62, 0x56,
    0x04, 0x4B, 0x23, 0x42,
];
/// Where the radio receives AM only: the airband. Its channels are written
/// AM and every other channel FM (memory map, "Band rules").
pub const AM_ONLY_HZ: std::ops::RangeInclusive<u32> = 118_000_000..=137_000_000;
pub const CMD_APRS_READ: u8 = 0x54;
pub const CMD_APRS_WRITE: u8 = 0x58;

pub const HANDSHAKE_M: HandshakeExchange = HandshakeExchange {
    request: &[0x4D],
    expected_reply_len: 12,
};

pub const HANDSHAKE_SEND: HandshakeExchange = HandshakeExchange {
    request: &[
        0x53, 0x45, 0x4E, 0x44, 0x20, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ],
    expected_reply_len: 1,
};

pub const HANDSHAKE_RT950: &[HandshakeExchange] = &[HANDSHAKE_F, HANDSHAKE_M, HANDSHAKE_SEND];

const PRO_FINGERPRINT: &[u8] = &[
    0x01, 0x36, 0x01, 0x74, 0x04, 0x00, 0x05, 0x20, 0x02, 0x00, 0x02, 0x60, 0x01, 0x03, 0x30, 0x04,
];
const PRO_MODEL: &[u8] = b"RT-950      ";

pub fn expected_handshake_reply(model: &RadioModel, step: usize) -> Option<Vec<u8>> {
    if model.protocol != RadioProtocol::Rt950Pro {
        return None;
    }
    match step {
        0 => Some(PRO_FINGERPRINT.to_vec()),
        1 => Some(PRO_MODEL.to_vec()),
        2 => Some(vec![ACK]),
        _ => None,
    }
}

pub fn handshake_reply_matches(model: &RadioModel, step: usize, reply: &[u8]) -> bool {
    expected_handshake_reply(model, step).is_none_or(|expected| expected == reply)
}

pub fn read_plan(model: &RadioModel) -> Vec<Block> {
    uv17pro::read_plan(model.regions, BLOCK_SIZE)
}

/// What is read into a backup but never written, as address ranges.
///
/// 0x7800 up holds channels 961-990 on firmware with 990 of them. On older
/// firmware, with 960, an owner found what looks like calibration there, and
/// their transmitter changed when it was written. Nothing the radio says tells
/// the two apart, so those thirty channels are left alone on both.
const NOT_WRITTEN: &[std::ops::Range<u16>] = &[0x7800..0x8000, 0x9080..0x9100];

/// The blocks of a full write: the read's own, less [`NOT_WRITTEN`].
///
/// Taken from the read plan rather than listed again, because the image is in
/// the order the regions are read, which on the Pro is not address order. A
/// second list that disagreed would restore one region's bytes into another.
pub fn write_plan(model: &RadioModel) -> Vec<Block> {
    if model.protocol == RadioProtocol::Uv17Pro {
        return Vec::new();
    }
    read_plan(model)
        .into_iter()
        .filter(|block| !NOT_WRITTEN.iter().any(|r| r.contains(&block.addr)))
        .collect()
}

pub fn aprs_read_command(len: u8) -> Vec<u8> {
    uv17pro::make_frame(CMD_APRS_READ, APRS_WIRE_ADDR, len, &[])
}

pub fn aprs_write_command(data: &[u8]) -> Result<Vec<u8>, ProtocolError> {
    if data.len() > usize::from(BLOCK_SIZE) {
        return Err(ProtocolError::InvalidFraming {
            reason: format!("APRS block of {} bytes exceeds 0x80", data.len()),
        });
    }
    let mut padded = data.to_vec();
    padded.resize(usize::from(BLOCK_SIZE), 0xFF);
    Ok(uv17pro::make_frame(
        CMD_APRS_WRITE,
        APRS_WIRE_ADDR,
        BLOCK_SIZE as u8,
        &uv17pro::crypt(&padded),
    ))
}

pub fn parse_aprs_read_reply(reply: &[u8], len: u8) -> Result<Vec<u8>, ProtocolError> {
    let expected = super::read_reply_len(len);
    if reply.len() != expected {
        return Err(ProtocolError::MalformedReply(format!(
            "APRS read wanted {expected} bytes, got {}",
            reply.len()
        )));
    }
    let echoed_addr = u16::from_be_bytes([reply[1], reply[2]]);
    if reply[0] != CMD_APRS_READ || echoed_addr != APRS_WIRE_ADDR || reply[3] != len {
        return Err(ProtocolError::MalformedReply(format!(
            "APRS read reply header {:02X?} does not match a request for len {len}",
            &reply[..REPLY_HEADER_LEN]
        )));
    }
    Ok(uv17pro::crypt(&reply[REPLY_HEADER_LEN..]))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::radio::models::RT950_PRO;

    #[test]
    fn another_radio_or_firmware_is_not_taken_for_the_pro() {
        assert_eq!(RT950_PRO.idents[0].len(), 14);
        assert!(handshake_reply_matches(&RT950_PRO, 0, PRO_FINGERPRINT));
        assert!(handshake_reply_matches(&RT950_PRO, 1, PRO_MODEL));
        // What the plain RT-950 calls itself.
        assert!(!handshake_reply_matches(&RT950_PRO, 1, b"BT-9000     "));
        let mut other_firmware = PRO_FINGERPRINT.to_vec();
        other_firmware[0] ^= 1;
        assert!(!handshake_reply_matches(&RT950_PRO, 0, &other_firmware));
    }

    #[test]
    fn reads_use_128_byte_blocks_and_cover_the_images() {
        {
            let model = &RT950_PRO;
            let plan = read_plan(model);
            assert!(plan.iter().all(|b| b.len == 0x80));
            assert_eq!(
                plan.last().unwrap().image_offset + 0x80,
                model.image_len as usize
            );
            assert_eq!(
                plan.iter().map(|b| usize::from(b.len)).sum::<usize>(),
                model.image_len as usize
            );
        }
        assert!(read_plan(&RT950_PRO).iter().any(|b| b.addr == APRS_ADDR));
    }

    #[test]
    fn pro_writes_avoid_reserved_and_older_layout_regions() {
        let plan = write_plan(&RT950_PRO);
        assert!(plan.iter().all(|b| !(0x7800..0x8000).contains(&b.addr)));
        assert!(plan.iter().all(|b| !(0x9080..0x9100).contains(&b.addr)));
        assert!(plan.iter().all(|b| b.addr < 0xE000 || b.addr == APRS_ADDR));
        for start in [
            0x0000, 0x8000, 0x9000, 0xA000, 0xB000, 0xC000, 0xD000, APRS_ADDR,
        ] {
            assert!(plan.iter().any(|b| b.addr == start), "{start:#06X}");
        }
    }

    #[test]
    fn a_restore_puts_every_block_back_where_it_was_read_from() {
        {
            let model = &RT950_PRO;
            let read = read_plan(model);
            for block in write_plan(model) {
                assert!(read.contains(&block), "{}: {block:?}", model.id);
            }
        }
        // The Pro is read 0xD000 before 0xC000.
        let offset = |addr| {
            let plan = write_plan(&RT950_PRO);
            plan.iter().find(|b| b.addr == addr).unwrap().image_offset
        };
        assert_eq!((offset(0xD000), offset(0xC000)), (0x8600, 0x8900));
    }

    #[test]
    fn aprs_uses_its_own_commands_and_header() {
        assert_eq!(aprs_read_command(0x80), vec![0x54, 0x00, 0x00, 0x80]);
        let data = [0x42u8; 16];
        let write = aprs_write_command(&data).unwrap();
        assert_eq!(&write[..4], &[0x58, 0x00, 0x00, 0x80]);
        assert_eq!(write.len(), 0x84);
        let mut reply = vec![0x54, 0x00, 0x00, 0x80];
        reply.extend_from_slice(&write[4..]);
        assert_eq!(parse_aprs_read_reply(&reply, 0x80).unwrap()[..16], data);
        assert!(aprs_write_command(&[0; 0x81]).is_err());
    }
}
