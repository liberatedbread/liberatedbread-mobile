// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! Shared fixtures for unit tests across the crate.
//!
//! The module is already gated behind `#[cfg(test)]` at its declaration in
//! `lib.rs`, so no inner `#![cfg(test)]` is needed here (a redundant one trips
//! clippy's `duplicated_attributes` lint under `-D warnings`).

/// Hex text to bytes, for test vectors: `"0a0b"`, `"0A 0B"` and a vector
/// wrapped over several lines all read the same. Panics on anything else.
///
/// Every test module used to carry its own copy in one of three spellings.
/// This sits on [`parse_hex_bytes`](crate::spec::types::parse_hex_bytes) so
/// there is one reading of hex in the crate; the two things that function
/// deliberately refuses and a test vector needs — line breaks and the empty
/// string — are handled here.
pub(crate) fn hex(text: &str) -> Vec<u8> {
    let compact: String = text.split_whitespace().collect();
    if compact.is_empty() {
        return Vec::new();
    }
    crate::spec::types::parse_hex_bytes(&compact).unwrap_or_else(|| panic!("not hex: {text:?}"))
}

/// Wrap a characteristic-level YAML block in a minimal device-spec skeleton:
/// one service, one characteristic, sentinel names. Use for tests that only
/// care about the contents of the characteristic block (e.g. parameter-bound
/// or format-field validation).
pub(crate) fn make_minimal_spec(char_block: &str) -> String {
    format!(
        r#"
device:
  name: x
  manufacturer: x
  manufacturer_status: abandoned
  protocol: ble
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: s
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: c
{char_block}
"#
    )
}
