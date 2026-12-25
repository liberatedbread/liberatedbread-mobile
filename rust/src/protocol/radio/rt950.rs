// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Radtel RT-950 and RT-950 Pro programming over their stock Bluetooth link.

use super::models::{RadioModel, RadioProtocol};
use super::uv17pro::{self, HandshakeExchange, HANDSHAKE_F};
use super::{Block, ACK, REPLY_HEADER_LEN};
use crate::error::ProtocolError;

pub const BLOCK_SIZE: u16 = 0x80;
pub const APRS_ADDR: u16 = 0xFFFF;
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
const BASE_MODEL: &[u8] = b"BT-9000     ";

pub fn expected_handshake_reply(model: &RadioModel, step: usize) -> Option<Vec<u8>> {
    match (model.protocol, step) {
        (RadioProtocol::Rt950Pro, 0) => Some(PRO_FINGERPRINT.to_vec()),
        (RadioProtocol::Rt950Pro | RadioProtocol::Rt950Base, 1) => {
            Some(if model.protocol == RadioProtocol::Rt950Pro {
                PRO_MODEL.to_vec()
            } else {
                BASE_MODEL.to_vec()
            })
        }
        (RadioProtocol::Rt950Pro | RadioProtocol::Rt950Base, 2) => Some(vec![ACK]),
        _ => None,
    }
}

pub fn handshake_reply_matches(model: &RadioModel, step: usize, reply: &[u8]) -> bool {
    expected_handshake_reply(model, step).is_none_or(|expected| expected == reply)
}

pub fn read_plan(model: &RadioModel) -> Vec<Block> {
    uv17pro::read_plan(model.regions, BLOCK_SIZE)
}

/// What is read into a backup but never written: both models' reserved
/// stretches, as address ranges.
const NOT_WRITTEN: &[std::ops::Range<u16>] = &[0x7C00..0x8000, 0x9080..0x9100];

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

pub fn aprs_read_command(addr: u16, len: u8) -> Vec<u8> {
    uv17pro::make_frame(CMD_APRS_READ, addr, len, &[])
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
        APRS_ADDR,
        BLOCK_SIZE as u8,
        &uv17pro::crypt(&padded),
    ))
}

pub fn parse_aprs_read_reply(reply: &[u8], addr: u16, len: u8) -> Result<Vec<u8>, ProtocolError> {
    let expected = super::read_reply_len(len);
    if reply.len() != expected {
        return Err(ProtocolError::MalformedReply(format!(
            "APRS read of 0x{addr:04X} wanted {expected} bytes, got {}",
            reply.len()
        )));
    }
    let echoed_addr = u16::from_be_bytes([reply[1], reply[2]]);
    if reply[0] != CMD_APRS_READ || echoed_addr != addr || reply[3] != len {
        return Err(ProtocolError::MalformedReply(format!(
            "APRS read reply header {:02X?} does not match a request for 0x{addr:04X} len {len}",
            &reply[..REPLY_HEADER_LEN]
        )));
    }
    Ok(uv17pro::crypt(&reply[REPLY_HEADER_LEN..]))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::radio::models::{RT950, RT950_PRO};

    #[test]
    fn model_identities_are_not_interchangeable() {
        assert_eq!(RT950_PRO.idents[0].len(), 14);
        assert!(handshake_reply_matches(&RT950_PRO, 0, PRO_FINGERPRINT));
        assert!(handshake_reply_matches(&RT950_PRO, 1, PRO_MODEL));
        assert!(!handshake_reply_matches(&RT950_PRO, 1, BASE_MODEL));
        assert!(handshake_reply_matches(&RT950, 1, BASE_MODEL));
        assert!(!handshake_reply_matches(&RT950, 1, PRO_MODEL));
        let mut other_firmware = PRO_FINGERPRINT.to_vec();
        other_firmware[0] ^= 1;
        assert!(!handshake_reply_matches(&RT950_PRO, 0, &other_firmware));
    }

    #[test]
    fn reads_use_128_byte_blocks_and_cover_the_images() {
        for model in [&RT950, &RT950_PRO] {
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
        assert!(read_plan(&RT950).iter().all(|b| b.addr != APRS_ADDR));
        assert!(read_plan(&RT950_PRO).iter().any(|b| b.addr == APRS_ADDR));
    }

    #[test]
    fn pro_writes_avoid_reserved_and_older_layout_regions() {
        let plan = write_plan(&RT950_PRO);
        assert!(plan.iter().all(|b| !(0x7C00..0x8000).contains(&b.addr)));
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
        for model in [&RT950, &RT950_PRO] {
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
        assert_eq!(
            aprs_read_command(APRS_ADDR, 0x80),
            vec![0x54, 0xFF, 0xFF, 0x80]
        );
        let data = [0x42u8; 16];
        let write = aprs_write_command(&data).unwrap();
        assert_eq!(&write[..4], &[0x58, 0xFF, 0xFF, 0x80]);
        assert_eq!(write.len(), 0x84);
        let mut reply = vec![0x54, 0xFF, 0xFF, 0x80];
        reply.extend_from_slice(&write[4..]);
        assert_eq!(
            parse_aprs_read_reply(&reply, APRS_ADDR, 0x80).unwrap()[..16],
            data
        );
        assert!(aprs_write_command(&[0; 0x81]).is_err());
    }
}
