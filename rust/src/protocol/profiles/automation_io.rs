// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Automation IO (0x1815): the switches, contacts, dials and meters of an I/O
//! module.
//!
//! Every signal is a Digital or an Analog characteristic and there may be many
//! of each, all with one UUID. What a value means is in its descriptors: how
//! many digitals it packs, and an analog's format, exponent and unit.

use super::sig::{Decoded, Record};
use crate::error::ProtocolError;
use crate::protocol::health::decode_sfloat;

/// One signal of a Digital characteristic.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DigitalState {
    Off,
    On,
    /// Neither driven high nor low.
    Floating,
    /// The module cannot say.
    Unknown,
}

/// The signals packed in `bytes`, two bits each from the lowest up. `count` is
/// the Number of Digitals descriptor; without it, every pair of bits.
pub fn decode_digitals(bytes: &[u8], count: Option<u8>) -> Vec<DigitalState> {
    let held = bytes.len() * 4;
    let count = count.map_or(held, |count| usize::from(count).min(held));
    (0..count)
        .map(|i| match bytes[i / 4] >> (i % 4 * 2) & 3 {
            0 => DigitalState::Off,
            1 => DigitalState::On,
            2 => DigitalState::Floating,
            _ => DigitalState::Unknown,
        })
        .collect()
}

/// Switch signal `index` of `count`, leaving the rest: a module does not touch
/// an output it is sent "unknown" for.
pub fn encode_digital(count: u8, index: u8, on: bool) -> Decoded<Vec<u8>> {
    if index >= count {
        return Err(ProtocolError::ParameterInvalid {
            name: "index".to_string(),
            value: f64::from(index),
            reason: format!("there are {count} signals"),
        });
    }
    let mut bytes = vec![0xFF; usize::from(count).div_ceil(4)];
    let (byte, shift) = (usize::from(index / 4), index % 4 * 2);
    bytes[byte] = bytes[byte] & !(3 << shift) | u8::from(on) << shift;
    Ok(bytes)
}

/// How an Analog characteristic's 16 bits are to be read.
#[derive(Debug, Clone, PartialEq)]
pub struct AnalogFormat {
    kind: u8,
    exponent: i8,
    pub unit: Option<String>,
    /// The lowest and highest value it takes, in `unit`.
    pub min: f64,
    pub max: f64,
}

impl AnalogFormat {
    /// From the Presentation Format and Valid Range descriptors. Without them
    /// an analog is a plain number from 0 to 65535.
    pub fn new(presentation: Option<&[u8]>, valid_range: Option<&[u8]>) -> Self {
        let r = &mut Record::new(presentation.unwrap_or_default());
        let mut parts =
            || -> Decoded<(u8, i8, u32)> { Ok((r.uint(1)? as u8, r.int(1)? as i8, r.uint(2)?)) };
        let (kind, exponent, unit) = parts().unwrap_or((UINT16, 0, 0));
        let mut format = Self {
            kind,
            exponent,
            unit: unit_symbol(unit),
            min: 0.0,
            max: 0.0,
        };
        let range = valid_range
            .filter(|range| range.len() == 4)
            .and_then(|range| Some((format.decode(&range[..2])?, format.decode(&range[2..])?)));
        let (min, max) = range.filter(|(min, max)| min < max).unwrap_or_else(|| {
            let (min, max) = format.raw_range();
            (format.scaled(min), format.scaled(max))
        });
        format.min = min;
        format.max = max;
        format
    }

    /// The bits the format uses and whether they carry a sign.
    fn bits(&self) -> (u32, bool) {
        match self.kind {
            0x04 => (8, false),
            0x05 => (12, false),
            0x0C => (8, true),
            0x0D => (12, true),
            0x0E => (16, true),
            _ => (16, false),
        }
    }

    fn raw_range(&self) -> (i32, i32) {
        if self.kind == SFLOAT {
            return (-2045, 2045);
        }
        match self.bits() {
            (bits, true) => (-(1 << (bits - 1)), (1 << (bits - 1)) - 1),
            (bits, false) => (0, (1 << bits) - 1),
        }
    }

    /// Ten to the exponent. An SFLOAT has an exponent of its own.
    fn scaled(&self, raw: i32) -> f64 {
        let raw = f64::from(raw);
        let power = 10_f64.powi(i32::from(self.exponent).abs());
        match self.exponent {
            _ if self.kind == SFLOAT => raw,
            // Divided, so that 330 hundredths are 3.3 exactly.
            ..0 => raw / power,
            _ => raw * power,
        }
    }

    /// Digits after the point that this format can tell apart.
    pub fn places(&self) -> u32 {
        if self.kind == SFLOAT {
            2
        } else {
            u32::from(self.exponent.min(0).unsigned_abs()).min(6)
        }
    }

    /// The value in `unit`, or `None` for one that is no number.
    pub fn decode(&self, bytes: &[u8]) -> Option<f64> {
        // Always 16 bits by the standard; a module that sends one byte for an
        // 8-bit format is understood too.
        let raw = Record::new(bytes).uint(bytes.len().clamp(1, 2)).ok()?;
        if self.kind == SFLOAT {
            return decode_sfloat(raw as u16);
        }
        let (bits, signed) = self.bits();
        let raw = (raw & ((1 << bits) - 1)) as i32;
        let raw = if signed && raw >= 1 << (bits - 1) {
            raw - (1 << bits)
        } else {
            raw
        };
        Some(self.scaled(raw))
    }

    /// The write that sets `value`, given in `unit`.
    pub fn encode(&self, value: f64) -> Decoded<Vec<u8>> {
        let refuse = |reason: String| ProtocolError::ParameterInvalid {
            name: "value".to_string(),
            value,
            reason,
        };
        // NaN is in no range, so this refuses it too.
        if !(self.min..=self.max).contains(&value) {
            return Err(refuse(format!(
                "must be between {} and {}",
                self.min, self.max
            )));
        }
        if self.kind == SFLOAT {
            // The finest exponent whose mantissa still holds it.
            let (exponent, mantissa) = (-8..8)
                .map(|e| (e, (value / 10_f64.powi(e)).round()))
                .find(|(_, mantissa)| mantissa.abs() <= 2045.0)
                .ok_or_else(|| refuse("too large".to_string()))?;
            let raw = (exponent & 0xF) << 12 | mantissa as i32 & 0x0FFF;
            return Ok((raw as u16).to_le_bytes().to_vec());
        }
        let raw = (value / self.scaled(1)).round() as i32;
        Ok((raw as u16).to_le_bytes().to_vec())
    }
}

const UINT16: u8 = 0x06;
const SFLOAT: u8 = 0x16;

/// A unit's symbol from its assigned number. One without a symbol here keeps
/// its number, since a value shown bare would pass for a count.
fn unit_symbol(uuid: u32) -> Option<String> {
    let symbol = match uuid {
        0 | 0x2700 => return None,
        0x2701 => "m",
        0x2702 => "kg",
        0x2703 => "s",
        0x2704 => "A",
        0x2705 => "K",
        0x2711 => "m³",
        0x2712 => "m/s",
        0x2713 => "m/s²",
        0x271C => "cd/m²",
        0x2720 => "rad",
        0x2722 => "Hz",
        0x2723 => "N",
        0x2724 => "Pa",
        0x2725 => "J",
        0x2726 => "W",
        0x2727 => "C",
        0x2728 => "V",
        0x2729 => "F",
        0x272A => "Ω",
        0x272B => "S",
        0x272D => "T",
        0x272E => "H",
        0x272F => "°C",
        0x2730 => "lm",
        0x2731 => "lx",
        0x2760 => "min",
        0x2761 => "h",
        0x2763 => "°",
        0x2767 => "L",
        0x2780 => "bar",
        0x2781 => "mmHg",
        0x27A5 => "psi",
        0x27A6 => "km/h",
        0x27A7 => "mph",
        0x27A8 => "rpm",
        0x27AB => "kWh",
        0x27AC => "°F",
        0x27AD => "%",
        0x27AE => "‰",
        0x27AF => "bpm",
        0x27B0 => "Ah",
        0x27B6 => "W/m²",
        0x27C1 => "g/s",
        0x27C2 => "L/s",
        0x27C3 => "dB",
        0x27C4 => "ppm",
        0x27C5 => "ppb",
        0x27C7 => "kVAh",
        0x27C8 => "VA",
        _ => return Some(format!("(unit 0x{uuid:04X})")),
    };
    Some(symbol.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use DigitalState::*;

    #[test]
    fn digitals_are_two_bits_each_from_the_lowest() {
        assert_eq!(
            decode_digitals(&[0b11_10_01_00, 0b01], Some(5)),
            [Off, On, Floating, Unknown, On]
        );
        // Padding means nothing, and a count past the value is not invented.
        assert_eq!(decode_digitals(&[0xFD], Some(1)), [On]);
        assert_eq!(decode_digitals(&[0x00], Some(9)).len(), 4);
        assert_eq!(decode_digitals(&[0x55], None).len(), 4);
        assert!(decode_digitals(&[], Some(3)).is_empty());
    }

    #[test]
    fn switching_one_digital_leaves_the_others() {
        assert_eq!(encode_digital(1, 0, true).unwrap(), [0b11_11_11_01]);
        assert_eq!(encode_digital(5, 1, false).unwrap(), [0b11_11_00_11, 0xFF]);
        assert_eq!(encode_digital(5, 4, true).unwrap(), [0xFF, 0b11_11_11_01]);
        assert!(encode_digital(2, 2, true).is_err());
    }

    fn format(kind: u8, exponent: i8, unit: u16) -> [u8; 7] {
        let [low, high] = unit.to_le_bytes();
        [kind, exponent as u8, low, high, 1, 1, 0]
    }

    #[test]
    fn an_analog_is_read_and_set_in_its_unit() {
        // Hundredths of a volt.
        let volts = AnalogFormat::new(Some(&format(0x06, -2, 0x2728)), None);
        assert_eq!(volts.unit.as_deref(), Some("V"));
        assert_eq!(volts.places(), 2);
        assert_eq!(volts.decode(&[0x4A, 0x01]), Some(3.30));
        assert_eq!(volts.encode(3.3).unwrap(), [0x4A, 0x01]);
        assert!(volts.encode(-0.1).is_err());
        assert!(volts.encode(f64::NAN).is_err());

        let celsius = AnalogFormat::new(Some(&format(0x0E, -1, 0x272F)), None);
        assert_eq!(celsius.decode(&[0xCE, 0xFF]), Some(-5.0));
        assert_eq!(celsius.encode(-5.0).unwrap(), [0xCE, 0xFF]);

        let twelve = AnalogFormat::new(Some(&format(0x0D, 0, 0x2700)), None);
        assert_eq!(twelve.decode(&[0xFF, 0x0F]), Some(-1.0));
        assert_eq!((twelve.min, twelve.max), (-2048.0, 2047.0));
        assert_eq!(twelve.unit, None);
    }

    #[test]
    fn an_analog_with_no_descriptors_is_a_plain_number() {
        let plain = AnalogFormat::new(None, None);
        assert_eq!(plain.decode(&[0xFF, 0xFF]), Some(65535.0));
        assert_eq!(plain.encode(513.0).unwrap(), [1, 2]);
        assert_eq!(plain.decode(&[]), None);
    }

    #[test]
    fn a_valid_range_bounds_what_is_sent() {
        let dial = AnalogFormat::new(Some(&format(0x06, 0, 0x27AD)), Some(&[10, 0, 100, 0]));
        assert_eq!((dial.min, dial.max), (10.0, 100.0));
        assert!(dial.encode(101.0).is_err());
        assert!(dial.encode(5.0).is_err());
    }

    #[test]
    fn an_sfloat_analog_goes_both_ways() {
        let format = AnalogFormat::new(Some(&format(0x16, 0, 0x2728)), None);
        for value in [0.0, 12.5, -3.25, 2000.0] {
            let bytes = format.encode(value).unwrap();
            assert_eq!(format.decode(&bytes), Some(value), "{value}");
        }
        assert_eq!(format.decode(&[0xFF, 0x07]), None);
    }

    #[test]
    fn a_unit_with_no_symbol_is_not_dropped() {
        assert_eq!(unit_symbol(0x2754).as_deref(), Some("(unit 0x2754)"));
    }
}
