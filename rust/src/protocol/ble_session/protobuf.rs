// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! A schema-less protobuf reader for the sessions whose replies are one.
//! Every length comes from a radio peer, so every read is checked.

/// How deep, and how many fields, a reply may reasonably be.
const MAX_FIELDS: usize = 512;

#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Varint(u64),
    Fixed64([u8; 8]),
    Bytes(Vec<u8>),
    Fixed32([u8; 4]),
}

/// One message's fields, in wire order.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Message(Vec<(u32, Value)>);

fn take<'a>(bytes: &mut &'a [u8], n: usize) -> Option<&'a [u8]> {
    let (head, tail) = bytes.split_at_checked(n)?;
    *bytes = tail;
    Some(head)
}

fn take_varint(bytes: &mut &[u8]) -> Option<u64> {
    let mut value = 0u64;
    for shift in (0..64).step_by(7) {
        let byte = take(bytes, 1)?[0];
        let bits = u64::from(byte & 0x7F);
        // The tenth byte holds one bit; more than that overflows.
        if shift == 63 && bits > 1 {
            return None;
        }
        value |= bits << shift;
        if byte & 0x80 == 0 {
            return Some(value);
        }
    }
    None
}

pub fn push_varint(out: &mut Vec<u8>, mut value: u64) {
    while value >= 0x80 {
        out.push(value as u8 | 0x80);
        value >>= 7;
    }
    out.push(value as u8);
}

impl Message {
    /// `None` for anything truncated, overlong or of an unknown wire type.
    pub fn parse(mut bytes: &[u8]) -> Option<Self> {
        let mut fields = Vec::new();
        while !bytes.is_empty() {
            if fields.len() == MAX_FIELDS {
                return None;
            }
            let key = take_varint(&mut bytes)?;
            let number = u32::try_from(key >> 3).ok().filter(|n| *n != 0)?;
            let value = match key & 7 {
                0 => Value::Varint(take_varint(&mut bytes)?),
                1 => Value::Fixed64(take(&mut bytes, 8)?.try_into().ok()?),
                2 => {
                    let len = usize::try_from(take_varint(&mut bytes)?).ok()?;
                    Value::Bytes(take(&mut bytes, len)?.to_vec())
                }
                5 => Value::Fixed32(take(&mut bytes, 4)?.try_into().ok()?),
                _ => return None,
            };
            fields.push((number, value));
        }
        Some(Self(fields))
    }

    /// The last value of a field, which is the one that counts.
    pub fn get(&self, number: u32) -> Option<&Value> {
        self.0
            .iter()
            .rev()
            .find(|(n, _)| *n == number)
            .map(|(_, v)| v)
    }

    pub fn has(&self, number: u32) -> bool {
        self.get(number).is_some()
    }

    pub fn varint(&self, number: u32) -> Option<u64> {
        match self.get(number)? {
            Value::Varint(v) => Some(*v),
            _ => None,
        }
    }

    pub fn message(&self, number: u32) -> Option<Message> {
        match self.get(number)? {
            Value::Bytes(bytes) => Message::parse(bytes),
            _ => None,
        }
    }

    /// Any numeric field. Infinities and NaN are not readings.
    pub fn number(&self, number: u32) -> Option<f64> {
        match self.get(number)? {
            Value::Varint(v) => Some(*v as f64),
            Value::Fixed64(b) => Some(f64::from_le_bytes(*b)),
            Value::Fixed32(b) => Some(f64::from(f32::from_le_bytes(*b))),
            Value::Bytes(_) => None,
        }
        .filter(|v| v.is_finite())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_every_wire_type() {
        let mut bytes = vec![0x08, 0x96, 0x01];
        bytes.push(0x11);
        bytes.extend(1.5f64.to_le_bytes());
        bytes.extend([0x1A, 0x02, 0x08, 0x05]);
        bytes.push(0x25);
        bytes.extend(f32::NAN.to_le_bytes());
        let message = Message::parse(&bytes).unwrap();
        assert_eq!(message.varint(1), Some(150));
        assert_eq!(message.number(2), Some(1.5));
        assert_eq!(message.message(3).unwrap().varint(1), Some(5));
        assert_eq!(message.number(4), None);
        assert!(message.has(4) && !message.has(5));
    }

    #[test]
    fn refuses_what_does_not_add_up() {
        for bad in [
            &[0x08][..],
            &[0x00, 0x01],
            &[0x0A, 0x05, 0x01],
            &[0x0B],
            &[0x0D, 0x00],
            &[
                0x0A, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01,
            ],
            &[
                0x08, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x02,
            ],
        ] {
            assert_eq!(Message::parse(bad), None, "{bad:02x?}");
        }
    }

    #[test]
    fn varints_round_trip() {
        for value in [0, 127, 128, 600, 16_383, u64::MAX] {
            let mut bytes = Vec::new();
            push_varint(&mut bytes, value);
            assert_eq!(take_varint(&mut bytes.as_slice()), Some(value));
        }
    }
}
