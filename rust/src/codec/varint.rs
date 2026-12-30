// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The base-128 varint encoder every protobuf-speaking protocol shares.
//!
//! Only the writer lives here. The readers stay beside their protocols on
//! purpose: each one answers a truncated or over-long varint differently
//! (wait for more bytes, drop the high bits, refuse the message), and that
//! difference is part of how its device is parsed.

/// Append `value` as a protobuf varint: seven bits per byte, low group
/// first, the high bit set on every byte but the last.
pub fn push_varint(out: &mut Vec<u8>, mut value: u64) {
    while value >= 0x80 {
        out.push(value as u8 | 0x80);
        value >>= 7;
    }
    out.push(value as u8);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn varint(value: u64) -> Vec<u8> {
        let mut out = Vec::new();
        push_varint(&mut out, value);
        out
    }

    #[test]
    fn encodes_the_protobuf_documentation_values() {
        assert_eq!(varint(0), [0x00]);
        assert_eq!(varint(1), [0x01]);
        assert_eq!(varint(127), [0x7F]);
        assert_eq!(varint(128), [0x80, 0x01]);
        assert_eq!(varint(150), [0x96, 0x01]);
        assert_eq!(varint(300), [0xAC, 0x02]);
        let mut max = vec![0xFF; 9];
        max.push(0x01);
        assert_eq!(varint(u64::MAX), max);
    }
}
