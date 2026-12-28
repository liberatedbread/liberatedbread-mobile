// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The checksum loops the protocols share. Each protocol names its own
//! variant beside its frames, and pins it to a captured or published value.
//!
//! Bitwise rather than table-driven: these frames are a handful of bytes sent
//! on a user action, so a table would cost more to carry than it saves.

/// CRC-8, high bit first, no reflection, no final xor.
pub fn crc8(polynomial: u8, init: u8, data: &[u8]) -> u8 {
    data.iter().fold(init, |crc, byte| {
        (0..8).fold(crc ^ byte, |crc, _| {
            let carry = crc & 0x80 != 0;
            (crc << 1) ^ if carry { polynomial } else { 0 }
        })
    })
}

/// CRC-16 over polynomial 0x1021, high bit first: XMODEM from 0, CCITT-FALSE
/// from 0xFFFF.
pub fn crc16_ccitt(init: u16, data: &[u8]) -> u16 {
    data.iter().fold(init, |crc, byte| {
        (0..8).fold(crc ^ (u16::from(*byte) << 8), |crc, _| {
            let carry = crc & 0x8000 != 0;
            (crc << 1) ^ if carry { 0x1021 } else { 0 }
        })
    })
}

/// CRC-16 over the reflected polynomial 0xA001, low bit first: ARC from 0,
/// MODBUS from 0xFFFF.
pub fn crc16_reflected(init: u16, data: &[u8]) -> u16 {
    reflected(0xA001, init, data)
}

/// CRC-16 over the reflected polynomial 0x8408, low bit first: KERMIT from 0,
/// MCRF4XX from 0xFFFF.
pub fn crc16_ccitt_reflected(init: u16, data: &[u8]) -> u16 {
    reflected(0x8408, init, data)
}

fn reflected(polynomial: u16, init: u16, data: &[u8]) -> u16 {
    data.iter().fold(init, |crc, byte| {
        (0..8).fold(crc ^ u16::from(*byte), |crc, _| {
            let carry = crc & 1 != 0;
            (crc >> 1) ^ if carry { polynomial } else { 0 }
        })
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The published check value of each: the checksum of these nine digits.
    #[test]
    fn check_values() {
        const DIGITS: &[u8] = b"123456789";
        assert_eq!(crc8(0x07, 0x00, DIGITS), 0xF4); // SMBUS
        assert_eq!(crc8(0x07, 0xFF, DIGITS), 0xFB); // ROHC's, unreflected
        assert_eq!(crc16_ccitt(0x0000, DIGITS), 0x31C3); // XMODEM
        assert_eq!(crc16_ccitt(0xFFFF, DIGITS), 0x29B1); // CCITT-FALSE
        assert_eq!(crc16_ccitt_reflected(0x0000, DIGITS), 0x2189); // KERMIT
        assert_eq!(crc16_ccitt_reflected(0xFFFF, DIGITS), 0x6F91); // MCRF4XX
        assert_eq!(crc16_reflected(0x0000, DIGITS), 0xBB3D); // ARC
        assert_eq!(crc16_reflected(0xFFFF, DIGITS), 0x4B37); // MODBUS
    }
}
