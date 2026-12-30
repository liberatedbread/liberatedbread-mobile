// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! Shared fixtures for unit tests across the crate.
//!
//! The module is already gated behind `#[cfg(test)]` at its declaration in
//! `lib.rs`, so no inner `#![cfg(test)]` is needed here (a redundant one trips
//! clippy's `duplicated_attributes` lint under `-D warnings`).

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use crate::spec::parser::parse_device_spec;
use crate::spec::types::DeviceSpec;

/// The vendored device catalogue: every spec the app ships, one file each.
///
/// The one place in the crate's unit tests that spells this path, so an
/// upstream move of the subtree's layout is one line here and not one in
/// every test module that reads a real spec.
pub(crate) fn vendored_devices_dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../vendor/protocol-specs/device-specs/devices")
}

/// The text of one vendored spec, by file name (`"pax-vape.yaml"`). For a
/// test that hands YAML to an API, edits it first, or greps its prose.
pub(crate) fn vendored_yaml(file: &str) -> String {
    let path = vendored_devices_dir().join(file);
    std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()))
}

/// One vendored spec, parsed. Panics naming the file when it does not parse,
/// which a test reading a shipped spec has no other answer to.
pub(crate) fn vendored_spec(file: &str) -> DeviceSpec {
    parse_device_spec(&vendored_yaml(file)).unwrap_or_else(|e| panic!("parsing {file}: {e:?}"))
}

/// One vendored spec as YAML text, after `edit` has changed its parsed
/// form. For a test that needs a shipped spec with one thing different.
///
/// Editing the text with `str::replace` matches on indentation, quoting
/// and the very number being replaced, so an upstream reflow turns the
/// edit into a silent no-op and the test fails somewhere unrelated (or
/// keeps passing while testing nothing). Indexing the parsed value by key
/// survives all of that, and `expect` on the way down says what moved.
pub(crate) fn vendored_yaml_edited(
    file: &str,
    edit: impl FnOnce(&mut serde_yaml::Value),
) -> String {
    let mut yaml: serde_yaml::Value = serde_yaml::from_str(&vendored_yaml(file))
        .unwrap_or_else(|e| panic!("parsing {file}: {e}"));
    edit(&mut yaml);
    serde_yaml::to_string(&yaml).unwrap_or_else(|e| panic!("writing {file}: {e}"))
}

/// Asserts each of `vectors` appears in the text of vendored spec `file`.
///
/// For a module whose test frames were copied by hand out of a spec: a
/// refresh that changes a frame should fail there, not leave the tests
/// proving an old format. Runs of whitespace and letter case are folded
/// on both sides, so re-wrapping a long example or re-casing its hex is
/// not a change; separators are kept, because with them stripped a short
/// vector would match across unrelated tokens almost anywhere.
pub(crate) fn assert_vendored_prints(file: &str, vectors: &[&str]) {
    let fold = |text: &str| {
        let words: Vec<_> = text.split_whitespace().collect();
        words.join(" ").to_ascii_lowercase()
    };
    let text = fold(&vendored_yaml(file));
    for vector in vectors {
        assert!(text.contains(&fold(vector)), "{vector} is not in {file}");
    }
}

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

/// Owned parameter values from string pairs: the `BTreeMap` the network
/// handlers' render functions take, written at a call site as
/// `values(&[("power", "on")])`.
pub(crate) fn values(pairs: &[(&str, &str)]) -> BTreeMap<String, String> {
    pairs
        .iter()
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect()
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
