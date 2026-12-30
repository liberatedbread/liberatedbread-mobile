// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Byte-level encoding and decoding for BLE characteristic values.

use crate::error::ProtocolError;
use crate::spec::types::{
    AutoRole, Characteristic, Command, Endianness, FormatField, Parameter, TemplateElement,
    ValueType,
};
use std::collections::HashMap;

/// Format bytes as a hex string with the given separator.
pub(crate) fn bytes_to_hex(bytes: &[u8], sep: &str) -> String {
    bytes
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect::<Vec<_>>()
        .join(sep)
}

/// The bytes an even-length run of ASCII hex digits spells, or `None` for
/// anything else. Empty text is no bytes; a caller that needs some says so.
///
/// Over BYTES, not `&str[i..i + 2]`: slicing a str by byte index panics when
/// the index is not a char boundary, and this text arrives from devices and
/// from spec packs installed from arbitrary URLs. Each byte is checked as a
/// hex DIGIT too, because `u8::from_str_radix` accepts a leading sign and
/// would read "+1+2" as 0x01 0x02 rather than refuse it.
pub(crate) fn hex_to_bytes(text: &str) -> Option<Vec<u8>> {
    let (pairs, []) = text.as_bytes().as_chunks::<2>() else {
        return None;
    };
    pairs
        .iter()
        .map(|pair| {
            let nibble = |digit: u8| (digit as char).to_digit(16);
            Some((nibble(pair[0])? << 4 | nibble(pair[1])?) as u8)
        })
        .collect()
}

/// Text from a fixed-size string field: everything before the first NUL.
///
/// Firmware fills a fixed buffer C-style — the text, a terminator, then
/// whatever the buffer held before (`CHEF iQ\0\xff\xff…`). Trimming only
/// TRAILING NULs kept that tail: it failed UTF-8 and the whole field fell
/// back to hex, or it was valid and shown after an embedded NUL. Bytes that
/// are not UTF-8 before the terminator still fall back to space-separated hex
/// of the whole field, so the UI shows something legible for a device that
/// lies about its encoding.
pub(crate) fn decode_c_string(bytes: &[u8]) -> String {
    let text = bytes.split(|b| *b == 0).next().unwrap_or_default();
    std::str::from_utf8(text)
        .map(str::to_string)
        .unwrap_or_else(|_| bytes_to_hex(bytes, " "))
}

/// A decoded value from a characteristic read.
#[derive(Debug, Clone, PartialEq)]
pub enum DecodedValue {
    Bool(bool),
    Int(i64),
    Uint(u64),
    Float(f64),
    /// A number the device spelled out as text, and how many places it gave.
    /// Those places are its resolution, which a bare float loses: `02.500`
    /// is 2.500, not 2.5 and not 2.500000.
    Decimal {
        value: f64,
        places: u32,
    },
    Bytes(Vec<u8>),
    String(String),
    /// A device-reported state that takes the place of a measurement.
    Status(String),
}

impl DecodedValue {
    /// Return a human-readable string representation.
    pub fn display(&self) -> String {
        match self {
            DecodedValue::Bool(v) => if *v { "on" } else { "off" }.to_string(),
            DecodedValue::Int(v) => v.to_string(),
            DecodedValue::Uint(v) => v.to_string(),
            DecodedValue::Float(v) => v.to_string(),
            DecodedValue::Decimal { value, places } => super::number::render(*value, *places),
            DecodedValue::Bytes(v) => bytes_to_hex(v, " "),
            DecodedValue::String(v) | DecodedValue::Status(v) => v.clone(),
        }
    }

    /// The number this value carries, or `None` when it is not numeric.
    ///
    /// A `Bool` is deliberately NOT numeric here. It has no transform worth
    /// applying (the codec never attaches a `values:` label to one — the code
    /// table is resolved from integers only) and its own rendering, "on"/
    /// "off", is already the right answer; treating it as 0/1 would turn every
    /// power-state row into a bare "1".
    ///
    /// A `Uint` converts from the FULL `u64`, not from the `i64` the FFI
    /// clamps it into: above `i64::MAX` the clamp is a lie, and a reading is
    /// the one thing here that must not be.
    pub fn as_number(&self) -> Option<f64> {
        match self {
            DecodedValue::Int(v) => Some(*v as f64),
            DecodedValue::Uint(v) => Some(*v as f64),
            DecodedValue::Float(v) => Some(*v),
            DecodedValue::Decimal { value, .. } => Some(*value),
            _ => None,
        }
    }

    /// The integer this value carries, for a `values:` code-table lookup or an
    /// on/off comparison — both of which are exact-match questions a float
    /// cannot answer. Saturates at `i64::MAX`, which is also what the FFI
    /// carries; a code table with a key that large does not exist.
    pub fn as_int(&self) -> Option<i64> {
        match self {
            DecodedValue::Int(v) => Some(*v),
            DecodedValue::Uint(v) => Some((*v).min(i64::MAX as u64) as i64),
            _ => None,
        }
    }
}

/// A characteristic's decoded fields, in the order the characteristic lays them
/// out.
///
/// A `HashMap` would be the obvious container, but `format` order is meaningful
/// — it is how the device packs the value, and how the UI lists it — and a
/// `HashMap` hands callers a different order on every process start, so the
/// same device's readout shuffles between app launches.
///
/// Name lookups (`values["brightness"]`, `get`, `contains_key`) are spelled
/// like a map's but are a **linear scan** over the underlying `Vec`, so they
/// are O(n), not O(1). That is fine here: a characteristic's `format` is a
/// handful of fields (the largest bundled spec has five), and every caller
/// either iterates the whole thing or looks up one field.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct DecodedValues(Vec<(String, DecodedValue)>);

impl DecodedValues {
    pub fn new() -> Self {
        Self(Vec::new())
    }

    /// Append `name` -> `value`. A repeated name overwrites in place, so the
    /// first occurrence's position wins (matching a map's "one entry per key").
    pub fn insert(&mut self, name: String, value: DecodedValue) {
        match self.0.iter_mut().find(|(existing, _)| *existing == name) {
            Some(slot) => slot.1 = value,
            None => self.0.push((name, value)),
        }
    }

    pub fn get(&self, name: &str) -> Option<&DecodedValue> {
        self.0
            .iter()
            .find(|(existing, _)| existing == name)
            .map(|(_, value)| value)
    }

    pub fn contains_key(&self, name: &str) -> bool {
        self.get(name).is_some()
    }

    pub fn iter(&self) -> std::slice::Iter<'_, (String, DecodedValue)> {
        self.0.iter()
    }

    pub fn len(&self) -> usize {
        self.0.len()
    }

    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }
}

/// `values["brightness"]` for the assertion-heavy tests, which want the panic
/// on a missing field to BE the failure message.
///
/// Test-only on purpose: this is the one accessor here that panics, and a
/// decode result is built from bytes a device sent — a production caller that
/// indexed a field the device omitted would take the app down over a short
/// notification. Those callers use `get`, which says "absent" instead.
#[cfg(test)]
impl std::ops::Index<&str> for DecodedValues {
    type Output = DecodedValue;

    fn index(&self, name: &str) -> &DecodedValue {
        self.get(name)
            .unwrap_or_else(|| panic!("no decoded field named {name}"))
    }
}

impl<'a> IntoIterator for &'a DecodedValues {
    type Item = &'a (String, DecodedValue);
    type IntoIter = std::slice::Iter<'a, (String, DecodedValue)>;

    fn into_iter(self) -> Self::IntoIter {
        self.iter()
    }
}

/// Decode a single format field from a byte buffer.
///
/// No validated-spec precondition: parser-validated fields always satisfy
/// `length >= fixed_byte_size`, but this function is `pub` and may be handed a
/// hand-constructed [`FormatField`] that never went through
/// `parse_device_spec`, so a field slice shorter than the type's fixed width
/// is reported as [`ProtocolError::BufferTooShort`] (with slice-relative
/// `needed`/`got`) rather than panicking on the index below.
///
/// For `bytes` and `string` fields the declared `length` is a CEILING, not a
/// size: the field is whatever the device sent between `offset` and the end
/// of its reply, up to `length`. That is how the catalogue writes them — an
/// Ember mug's name is `length: 16` and reads five bytes ("EMBER"), a MiFlora
/// firmware string is `length: 8` at offset 2 of a 7-byte reply — and a
/// device that answers with fewer bytes than the ceiling has not answered
/// wrongly. Demanding the full extent turned every such read into
/// `BufferTooShort`, losing the field even when fixed-width siblings had
/// decoded. A reply that ends before the
/// field even starts is still too short: nothing of it was delivered.
pub fn decode_field(bytes: &[u8], field: &FormatField) -> Result<DecodedValue, ProtocolError> {
    let value = decode_unmasked_field(bytes, field)?;
    let Some(mask) = field.mask.filter(|m| *m != 0) else {
        return Ok(value);
    };
    let shift = mask.trailing_zeros();
    // On the raw integer, as the device sent it: a signed field's bits are
    // taken as they lie, and what a mask picks out is a plain number.
    Ok(match value {
        DecodedValue::Uint(raw) => DecodedValue::Uint((raw & mask) >> shift),
        DecodedValue::Int(raw) => {
            let width = field.field_type.fixed_byte_size().unwrap_or(8) as u32 * 8;
            let bits = if width >= 64 {
                raw as u64
            } else {
                (raw as u64) & ((1u64 << width) - 1)
            };
            DecodedValue::Uint((bits & mask) >> shift)
        }
        DecodedValue::Bool(_) => DecodedValue::Bool(
            bytes
                .get(field.offset)
                .is_some_and(|b| u64::from(*b) & mask != 0),
        ),
        other => other,
    })
}

fn decode_unmasked_field(bytes: &[u8], field: &FormatField) -> Result<DecodedValue, ProtocolError> {
    let end = field
        .offset
        .checked_add(field.length)
        .ok_or(ProtocolError::FieldOffsetOverflow {
            offset: field.offset,
            length: field.length,
        })?;
    // Only the two sequence types take the ceiling reading. A `varint` also
    // has no fixed width, but it is self-delimiting: cutting its slice at the
    // buffer's end would turn a short read into "malformed varint", blaming
    // the device's bytes for what was a short reply.
    let variable_length = matches!(field.field_type, ValueType::Bytes | ValueType::String);
    let end = if variable_length {
        if bytes.len() < field.offset {
            return Err(ProtocolError::BufferTooShort {
                needed: field.offset,
                got: bytes.len(),
            });
        }
        end.min(bytes.len())
    } else {
        if bytes.len() < end {
            return Err(ProtocolError::BufferTooShort {
                needed: end,
                got: bytes.len(),
            });
        }
        end
    };

    let slice = &bytes[field.offset..end];

    // Guard the fixed-width reads below: they index the low
    // `fixed_byte_size` bytes of the field slice, which only exists when the
    // declared `length` is at least that wide.
    if let Some(fixed) = field.field_type.fixed_byte_size() {
        if slice.len() < fixed {
            return Err(ProtocolError::BufferTooShort {
                needed: fixed,
                got: slice.len(),
            });
        }
    }

    // The spec's `endianness`, defaulting to little — BLE's convention, the
    // schema's default, and what this decoder assumed unconditionally before
    // the key was honoured. Only the multi-byte integers consult it: a single
    // byte has no order, and `bytes`/`string` are sequences the device already
    // laid out.
    let two = |a: [u8; 2]| {
        if field.is_big_endian() {
            [a[1], a[0]]
        } else {
            a
        }
    };
    let three = |a: [u8; 3]| {
        if field.is_big_endian() {
            [a[2], a[1], a[0]]
        } else {
            a
        }
    };
    let four = |a: [u8; 4]| {
        if field.is_big_endian() {
            [a[3], a[2], a[1], a[0]]
        } else {
            a
        }
    };

    match field.field_type {
        ValueType::Bool => Ok(DecodedValue::Bool(slice[0] != 0)),
        ValueType::Uint8 => Ok(DecodedValue::Uint(slice[0] as u64)),
        ValueType::Uint16 => Ok(DecodedValue::Uint(
            u16::from_le_bytes(two([slice[0], slice[1]])) as u64,
        )),
        ValueType::Int8 => Ok(DecodedValue::Int(slice[0] as i8 as i64)),
        ValueType::Int16 => Ok(DecodedValue::Int(
            i16::from_le_bytes(two([slice[0], slice[1]])) as i64,
        )),
        ValueType::Int32 => {
            Ok(DecodedValue::Int(
                i32::from_le_bytes(four([slice[0], slice[1], slice[2], slice[3]])) as i64,
            ))
        }
        // Three bytes, widened to four so the standard conversion applies.
        // `three` reorders for a big-endian field exactly as `two`/`four` do,
        // and the pad byte goes on the END because the result is read
        // little-endian either way.
        ValueType::Uint24 => {
            let [a, b, c] = three([slice[0], slice[1], slice[2]]);
            Ok(DecodedValue::Uint(u32::from_le_bytes([a, b, c, 0]) as u64))
        }
        ValueType::Uint32 => {
            Ok(DecodedValue::Uint(
                u32::from_le_bytes(four([slice[0], slice[1], slice[2], slice[3]])) as u64,
            ))
        }
        ValueType::Float32 => Ok(DecodedValue::Float(f32::from_le_bytes(four([
            slice[0], slice[1], slice[2], slice[3],
        ])) as f64)),
        ValueType::Bytes => Ok(DecodedValue::Bytes(slice.to_vec())),
        ValueType::String => {
            // Non-UTF-8 bytes in a `string` field fall back to a
            // space-separated hex rendering inside `DecodedValue::String`
            // (not `Bytes`), so the UI still shows *something* legible for a
            // device that lies about its encoding. Callers that need to
            // distinguish real text from the fallback must check the bytes
            // themselves — the DecodedValue variant alone cannot tell them.
            Ok(DecodedValue::String(decode_c_string(slice)))
        }
        ValueType::Varint => {
            // Unsigned LEB128. Format fields rarely declare varint, but keep
            // decode symmetric with the encoder rather than erroring.
            let mut v: u64 = 0;
            let mut shift = 0u32;
            let mut terminated = false;
            for &b in slice {
                // The tenth byte has room for exactly ONE value bit — the
                // shift below discards the rest silently, and a
                // terminated-but-oversized varint would decode to a
                // plausible wrong number: the exact failure this decoder
                // errors on everywhere else.
                if shift == 63 && (b & 0x7E) != 0 {
                    return Err(ProtocolError::MalformedReply(format!(
                        "field '{}' is a varint that overflows a u64: its \
                         tenth byte carries more than one value bit",
                        field.name
                    )));
                }
                v |= u64::from(b & 0x7F) << shift;
                if b & 0x80 == 0 {
                    terminated = true;
                    break;
                }
                shift += 7;
                // A u64 varint is at most 10 bytes; stop before the shift would
                // overflow (a malformed over-long continuation must not panic
                // the decode of an incoming notification).
                if shift >= 64 {
                    return Err(ProtocolError::MalformedReply(format!(
                        "field '{}' is an over-long varint: no terminator within \
                         the 10 bytes a u64 allows",
                        field.name
                    )));
                }
            }
            // Every byte carried a continuation bit and the field ran out, so
            // the value's high groups were never delivered. Returning the
            // low bits would be a plausible wrong number — a truncated
            // brightness reads as some other brightness, and nothing says the
            // read was short.
            if !terminated {
                return Err(ProtocolError::MalformedReply(format!(
                    "field '{}' is a truncated varint: its {}-byte field \
                     carries no terminating byte",
                    field.name,
                    slice.len()
                )));
            }
            Ok(DecodedValue::Uint(v))
        }
    }
}

/// Decode all format fields from a characteristic value.
///
/// A field that is absent or truncated fails the whole record. Protocols whose
/// record legitimately carries fewer fields than declared use
/// [`decode_leading_fields`] instead.
pub fn decode_all_fields(
    bytes: &[u8],
    fields: &[FormatField],
) -> Result<DecodedValues, ProtocolError> {
    let mut result = DecodedValues::new();
    for field in fields {
        result.insert(field.name.clone(), decode_field(bytes, field)?);
    }
    Ok(result)
}

/// Decode a record that may carry FEWER fields than its format declares —
/// an iBBQ realtime notification holds one 2-byte reading per probe the unit
/// has, so a two-probe unit sends four bytes against a six-probe layout.
///
/// A record carrying fewer fields ends on a field boundary: a field wholly
/// past the end is omitted, but one the record ends INSIDE is a truncated or
/// malformed record, and fails it (`EB 00 14` is not "probe 1, and the rest
/// absent"). A record carrying no field at all fails too. Malformed present
/// fields always fail.
pub fn decode_leading_fields(
    bytes: &[u8],
    fields: &[FormatField],
) -> Result<DecodedValues, ProtocolError> {
    let mut result = DecodedValues::new();
    let mut first_missing = None;
    for field in fields {
        match decode_field(bytes, field) {
            Ok(value) => result.insert(field.name.clone(), value),
            Err(error @ ProtocolError::BufferTooShort { .. }) => {
                if bytes.len() > field.offset {
                    return Err(error);
                }
                first_missing.get_or_insert(error);
            }
            Err(error) => return Err(error),
        }
    }
    if result.is_empty() {
        if let Some(error) = first_missing {
            return Err(error);
        }
    }
    Ok(result)
}

/// A parameter value coerced into a typed integer ready for byte encoding.
///
/// Internal-only — the FFI keeps `HashMap<String, f64>` (FRB constraint).
/// `coerce_param` is the bridge.
#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) enum TypedParam {
    U8(u8),
    U16(u16),
    U32(u32),
    /// Three bytes, unsigned — see [`ValueType::Uint24`]. Carried as a u32
    /// whose top byte is always zero; the emitter drops it.
    U24(u32),
    I8(i8),
    I16(i16),
    I32(i32),
    /// A protobuf base-128 varint value (unsigned). Emitted variable-width,
    /// endianness-independent.
    Varint(u64),
    F32(f32),
}

/// Why this command cannot be sent as raw bytes on THIS characteristic, or
/// `None` when it can.
///
/// [`unsupported_encoding_kind`] answers the same question about the command
/// alone. That is not enough: a characteristic can declare an `encryption` or
/// `framing` transform that every payload written to it must pass through, and
/// this crate executes only some of them. A template's bytes written straight
/// to a characteristic with any other transform are a packet the device will
/// not answer.
///
/// The entity-binding path has always applied this rule. The generic
/// typed-command path did not, so a spec whose transform lives one level up
/// reached the UI as an ordinary sendable command.
pub fn unsupported_write_kind(
    characteristic: &Characteristic,
    command: &Command,
) -> Option<String> {
    if let Some(kind) = unsupported_characteristic_transform(characteristic) {
        return Some(kind);
    }
    if framing_scheme_name(characteristic).as_deref() == Some(SEEBLUE_ENVELOPE_SCHEME)
        && command.protocol_id_byte().is_none()
    {
        return Some(format!(
            "characteristic framing ({SEEBLUE_ENVELOPE_SCHEME}) needs a protocol_id on the command"
        ));
    }
    // Checked here rather than inside `unsupported_encoding_kind` so the
    // low-level encoder keeps reporting the precise
    // `UnsupportedParameterType` for a caller that reaches it directly. This
    // is the capability question — may the UI offer a Send at all — and the
    // answer is no.
    unsupported_parameter_kind(command).or_else(|| unsupported_encoding_kind(command))
}

/// The characteristic half of [`unsupported_write_kind`]: the byte transform
/// every payload written to `characteristic` must pass through that this
/// build does not execute, or `None` when a raw write lands as written.
///
/// `encryption` is executed when `protocol::static_ecb` has all it needs (the
/// Heaton family's static AES-128-ECB) and refused otherwise (pax's OFB, niu's
/// per-device key). A `framing` scheme this build DOES execute (Daniao's DDP
/// fragment header) is not a blocker — the generic encoder wraps the template's
/// bytes in it (see `protocol::image_upload::frame_command`). Nor is a block
/// that names no scheme but describes frames the commands already write out in
/// full (see [`frames_are_written_out`]). Anything else — a scheme this build
/// does not implement, or a prefix the commands leave to the encoder — makes a
/// raw write wrong.
///
/// Public on its own for the callers with no command to ask about — the
/// entity binder's direct write of a value to a one-field characteristic,
/// through [`unsupported_single_write_transform`].
pub fn unsupported_characteristic_transform(characteristic: &Characteristic) -> Option<String> {
    if characteristic.encryption.is_some()
        && !crate::protocol::static_ecb::can_encrypt(characteristic)
    {
        return Some("characteristic encryption".to_string());
    }
    if characteristic.framing.is_some() {
        let scheme = framing_scheme_name(characteristic);
        let sendable = match scheme.as_deref() {
            Some(name) => implemented_framing_scheme(name),
            None => frames_are_written_out(characteristic),
        };
        if !sendable {
            let label = scheme.unwrap_or_else(|| "framing".to_string());
            return Some(format!("characteristic framing ({label})"));
        }
    }
    None
}

/// The `framing` block of a characteristic that names no `scheme`: a
/// description of the frame, not the name of an algorithm to run.
#[derive(Debug, serde::Deserialize)]
// A key this build has never seen may well demand a transform, so a block
// carrying one fails to read here and stays refused.
#[serde(deny_unknown_fields)]
struct DescribedFraming {
    #[serde(default)]
    length_prefix: bool,
    checksum: Option<String>,
    max_chunk_size: Option<usize>,
    #[serde(default)]
    #[allow(dead_code)]
    notes: Option<serde_yaml::Value>,
}

fn described_framing(characteristic: &Characteristic) -> Option<DescribedFraming> {
    let raw = characteristic.framing.as_ref()?;
    if raw.get("scheme").is_some() {
        return None;
    }
    serde_yaml::from_value(raw.clone()).ok()
}

/// Whether a characteristic whose `framing` names no scheme has commands that
/// already ARE the frames the block describes, so they go out as written.
///
/// `length_prefix: true` is written both ways in the catalogue. An iPixel panel
/// spells its prefix into every command (`[05 00 07 01 {state}]`, five bytes
/// long); a CoolLEDX sign leaves it to the encoder. The commands themselves say
/// which: they are complete when EVERY one of them opens with its own length.
/// A declared `checksum` is judged the same way. A block that only bounds the
/// size of a write (`max_chunk_size`, `length_prefix: false`) asks for nothing.
fn frames_are_written_out(characteristic: &Characteristic) -> bool {
    let Some(framing) = described_framing(characteristic) else {
        return false;
    };
    let all_commands = |carries: &dyn Fn(&Command) -> bool| {
        let mut written = characteristic
            .commands
            .iter()
            .flat_map(|commands| commands.values())
            .filter(|c| unsupported_encoding_kind(c).is_none())
            .peekable();
        written.peek().is_some() && written.all(carries)
    };
    (!framing.length_prefix || all_commands(&carries_its_length))
        && framing
            .checksum
            .as_deref()
            .is_none_or(|kind| all_commands(&|c| carries_its_checksum(c, kind)))
}

/// Whether a command's first two bytes are its own total length, either order,
/// or are filled with it by the encoder (`auto: packet_length`).
fn carries_its_length(command: &Command) -> bool {
    let Some(head) = command_head(command) else {
        return false;
    };
    match head {
        CommandHead::LengthField => true,
        CommandHead::Bytes(a, b) => encoded_len(command).is_some_and(|len| {
            len == usize::from(u16::from_le_bytes([a, b]))
                || len == usize::from(u16::from_be_bytes([a, b]))
        }),
    }
}

enum CommandHead {
    /// An `auto: packet_length` parameter opens the frame.
    LengthField,
    Bytes(u8, u8),
}

fn command_head(command: &Command) -> Option<CommandHead> {
    if let Some(template) = &command.template {
        return match template.as_slice() {
            [TemplateElement::Param(name), ..] => (parameter(command, name)?.auto
                == Some(AutoRole::PacketLength))
            .then_some(CommandHead::LengthField),
            [TemplateElement::Byte(a), TemplateElement::Byte(b), ..] => {
                Some(CommandHead::Bytes(*a, *b))
            }
            _ => None,
        };
    }
    match written_bytes(command)?.as_slice() {
        [a, b, ..] => Some(CommandHead::Bytes(*a, *b)),
        _ => None,
    }
}

/// Whether a command states the checksum `kind` its characteristic's framing
/// declares: as an `auto` parameter the encoder fills, or as the last byte of a
/// fixed frame.
fn carries_its_checksum(command: &Command, kind: &str) -> bool {
    let role = match kind {
        "xor" => AutoRole::XorChecksum,
        "sum" => AutoRole::Checksum,
        _ => return false,
    };
    if let Some(template) = &command.template {
        return template.iter().any(|e| {
            matches!(e, TemplateElement::Param(name)
                if parameter(command, name).is_some_and(|p| p.auto == Some(role)))
        });
    }
    let Some((last, body)) =
        written_bytes(command).and_then(|b| b.split_last().map(|(l, b)| (*l, b.to_vec())))
    else {
        return false;
    };
    let computed = body.iter().fold(0u8, |acc, b| match role {
        AutoRole::XorChecksum => acc ^ b,
        _ => acc.wrapping_add(*b),
    });
    computed == last
}

fn parameter<'a>(command: &'a Command, name: &str) -> Option<&'a Parameter> {
    command.parameters.as_ref()?.params.get(name)
}

/// A fixed command's bytes, whichever envelope states them.
fn written_bytes(command: &Command) -> Option<Vec<u8>> {
    command.value.clone().or_else(|| command.payload_bytes())
}

/// How many bytes `command` encodes to, when that does not depend on the
/// values sent with it.
pub(crate) fn encoded_len(command: &Command) -> Option<usize> {
    let len = match &command.template {
        Some(template) => template.iter().try_fold(0, |len, element| {
            Some(
                len + match element {
                    TemplateElement::Byte(_) => 1,
                    TemplateElement::Param(name) => parameter(command, name)
                        .map_or(Some(1), |p| p.value_type.fixed_byte_size())?,
                },
            )
        })?,
        None => written_bytes(command)?.len(),
    };
    Some(command.fixed_length.map_or(len, |width| width.max(len)))
}

/// The most bytes one write to `characteristic` may carry, when its `framing`
/// is only a description and states a bound. A longer frame continues in the
/// next write with no header of its own.
pub fn plain_chunk_limit(characteristic: &Characteristic) -> Option<usize> {
    described_framing(characteristic)?
        .max_chunk_size
        .filter(|size| *size > 0)
}

/// Canonical names of fragment-framing schemes this build executes. Defined
/// at the codec layer so the encodability gates ([`unsupported_write_kind`],
/// [`unsupported_characteristic_transform`] and their single-write forms) and
/// protocol implementations name the same strings without a dependency cycle. `protocol::daniao` re-exports its constant as `FRAGMENT_SCHEME`.
pub const DANIAO_FRAGMENT_SCHEME: &str = "daniao_fragment";
pub const ORBA_FRAGMENT_SCHEME: &str = "orba_sysex_ble_midi";
/// A popled panel's `aa55` frame. Stated by `protocol::popled::bind_commands`
/// at parse time rather than by any spec.
pub const POPLED_FRAME_SCHEME: &str = "popled_frame";
/// The SEEBlue transport envelope, as `seeblue-motorcycle-led.yaml` names it.
pub const SEEBLUE_ENVELOPE_SCHEME: &str = "seeblue_envelope";
/// The decrypted body of a Mattel MPID frame. Stated by
/// `protocol::mattel_mpid::bind_commands` at parse time; the frame around the
/// body is sealed per connection by the session layer.
pub const MATTEL_MPID_SCHEME: &str = "mattel_mpid_body";
/// A basic CoolLEDX sign's escaped, delimited frame. Stated by
/// `protocol::coolledx::bind_commands` at parse time.
pub const COOLLEDX_FRAME_SCHEME: &str = "coolledx_frame";
/// A setting on a SPOTLED panel, which is a data transfer with its own
/// acknowledgements. Stated by `protocol::spotled::bind_handler` at parse
/// time; sent by `encode_command_exchange` and nothing else.
pub const SPOTLED_RECORD_SCHEME: &str = "spotled_record";

/// One operation on a Casambi network, before it is signed and addressed.
/// Stated by `protocol::casambi::bind_handler` at parse time; the session
/// layer seals it per connection.
pub const CASAMBI_SCHEME: &str = "casambi_operation";

/// A JSON object sent as the Base64 of its text. Stated by
/// `protocol::anova_mini::bind_handler` at parse time.
pub const BASE64_TEXT_SCHEME: &str = "base64_text";
/// A command for a device that answers only inside a session its owner's
/// credentials open. Stated by `protocol::ble_session::bind_handler` at parse
/// time; the session checks and seals it.
pub const BLE_SESSION_SCHEME: &str = "ble_session";

/// Whether `name` is a framing scheme this build wraps packets in, rather than
/// merely parses. A characteristic whose `framing.scheme` is implemented is
/// sendable through the generic encoder; an unknown one is not.
pub fn implemented_framing_scheme(name: &str) -> bool {
    matches!(
        name,
        DANIAO_FRAGMENT_SCHEME
            | ORBA_FRAGMENT_SCHEME
            | POPLED_FRAME_SCHEME
            | SEEBLUE_ENVELOPE_SCHEME
            | MATTEL_MPID_SCHEME
            | CASAMBI_SCHEME
            | BLE_SESSION_SCHEME
            | COOLLEDX_FRAME_SCHEME
            | BASE64_TEXT_SCHEME
    ) || exchange_framing_scheme(name)
}

/// Whether `name` is an implemented scheme whose one command is a
/// conversation: writes on more than one characteristic with replies to wait
/// for between them. No list of bytes for one characteristic is that command,
/// so the write encoders refuse it and `encode_command_exchange` sends it.
pub fn exchange_framing_scheme(name: &str) -> bool {
    name == SPOTLED_RECORD_SCHEME
}

/// Whether `name` is an implemented scheme whose one packet goes out as
/// SEVERAL ordered writes. Daniao's fragment header wraps a command into one
/// write; the Orba's BLE-MIDI SysEx framing splits it into a start, a run of
/// continuations and an end, and only `encode_command_writes` produces that.
pub fn multi_write_framing_scheme(name: &str) -> bool {
    name == ORBA_FRAGMENT_SCHEME || exchange_framing_scheme(name)
}

/// Why a command on `characteristic` cannot be sent as ONE write, or `None`
/// when it can.
///
/// [`unsupported_write_kind`] answers "can this be sent at all", which is the
/// question of every sender that goes through `encode_command_writes`: the
/// typed command list, the entity cards, a group op. The rest write once — a
/// locator, a repeated state poll, a setpoint through `encode_entity_value`.
/// For those an Orba-framed command, or a frame longer than its channel takes
/// at once, is unsendable, so the gates offering them ask this instead, and a
/// control that could only fail is never drawn.
pub fn unsupported_single_write_kind(
    characteristic: &Characteristic,
    command: &Command,
) -> Option<String> {
    unsupported_write_kind(characteristic, command).or_else(|| {
        requires_ordered_writes(characteristic, command)
            .then(|| "a command that takes several ordered writes".to_string())
    })
}

/// The characteristic half of [`unsupported_single_write_kind`], for the
/// direct write of a value that has no command to ask about.
///
/// Refuses what the command path can send but a bare value cannot be: an
/// encrypted block is a whole `[length][opcode]` command that no format field
/// describes, a SEEBlue envelope needs the protocol id a command carries, and a
/// length or checksum the commands spell out is one a bare value lacks.
pub fn unsupported_single_write_transform(characteristic: &Characteristic) -> Option<String> {
    if characteristic.encryption.is_some() {
        return Some("characteristic encryption".to_string());
    }
    if framing_scheme_name(characteristic).as_deref() == Some(SEEBLUE_ENVELOPE_SCHEME) {
        return Some(format!(
            "characteristic framing ({SEEBLUE_ENVELOPE_SCHEME}) needs a command's protocol_id"
        ));
    }
    if described_framing(characteristic).is_some_and(|f| f.length_prefix || f.checksum.is_some()) {
        return Some("characteristic framing (framing)".to_string());
    }
    unsupported_characteristic_transform(characteristic)
        .or_else(|| unsupported_multi_write_framing(characteristic))
}

/// Whether `command` goes out on `characteristic` as several ordered writes:
/// its scheme splits every packet ([`multi_write_framing_scheme`]), or the
/// frame is longer than one write may be ([`plain_chunk_limit`]).
pub fn requires_ordered_writes(characteristic: &Characteristic, command: &Command) -> bool {
    unsupported_multi_write_framing(characteristic).is_some()
        || plain_chunk_limit(characteristic)
            .zip(encoded_len(command))
            .is_some_and(|(limit, len)| len > limit)
}

/// `characteristic`'s framing, when it is a scheme that needs ordered writes.
fn unsupported_multi_write_framing(characteristic: &Characteristic) -> Option<String> {
    let scheme = framing_scheme_name(characteristic)?;
    multi_write_framing_scheme(&scheme)
        .then(|| format!("characteristic framing ({scheme}) requires ordered writes"))
}

/// The `framing.scheme` a characteristic declares, if it declares a framing
/// block naming one. The block is stored untyped (most devices have none), so
/// this reads the one field the gates care about.
pub fn framing_scheme_name(characteristic: &Characteristic) -> Option<String> {
    characteristic
        .framing
        .as_ref()?
        .get("scheme")
        .and_then(|v| v.as_str())
        .map(str::to_string)
}

/// A template parameter whose declared type the encoder cannot carry.
///
/// The FFI passes parameters as `HashMap<String, f64>`, so a `bytes` or
/// `string` parameter has no representation: `coerce_param` rejects it with
/// `UnsupportedParameterType`. Without this check a command like Fardriver's
/// `write_parameter` — whose `data` is 1-26 raw octets — reports itself
/// encodable, the UI enables Send, and every press fails after the user has
/// filled in the form.
///
/// Only parameters the template actually references count. A spec may declare
/// a parameter it does not use, and an unused `bytes` definition costs the
/// command nothing.
///
/// A `bytes` parameter naming a stored credential is carried: its value comes
/// from the credential store, through [`encode_command_with_bytes`].
fn unsupported_parameter_kind(command: &Command) -> Option<String> {
    let template = command.template.as_ref()?;
    let defs = command.parameters.as_ref()?;
    for element in template {
        let TemplateElement::Param(name) = element else {
            continue;
        };
        let def = defs.params.get(name.as_str())?;
        let stored = def.value_type == ValueType::Bytes && def.credential_name().is_some();
        if !stored && !def.carried_type().is_encodable_param() {
            return Some(format!("{} parameter '{name}'", def.value_type));
        }
    }
    None
}

/// Refuse a value of the wrong length. A short one would shift every byte
/// after it, and padding to `fixed_length` would then hide that.
fn check_byte_length(name: &str, len: usize, def: &Parameter) -> Result<(), ProtocolError> {
    if def.min_length.is_none_or(|min| len >= min) && def.max_length.is_none_or(|max| len <= max) {
        return Ok(());
    }
    let wants = match (def.min_length, def.max_length) {
        (Some(min), Some(max)) if min == max => format!("{min}"),
        (Some(min), Some(max)) => format!("{min} to {max}"),
        (Some(min), None) => format!("{min} or more"),
        (None, max) => format!("up to {}", max.unwrap_or_default()),
    };
    Err(ProtocolError::ParameterInvalid {
        name: name.to_string(),
        value: len as f64,
        reason: format!("must be {wants} bytes long"),
    })
}

/// The text a number stands for; see [`Parameter::carried_type`].
fn text_for(name: &str, value: f64, def: &Parameter) -> Result<String, ProtocolError> {
    let invalid = |reason: &str| ProtocolError::ParameterInvalid {
        name: name.to_string(),
        value,
        reason: reason.into(),
    };
    if let Some(decimals @ 1..) = def.decimals {
        if !value.is_finite() {
            return Err(invalid("must be a number"));
        }
        return Ok(format!("{value:.0$}", usize::from(decimals)));
    }
    if value.fract() != 0.0 || !(0.0..=f64::from(u32::MAX)).contains(&value) {
        return Err(invalid("must be a whole number, 0 or more"));
    }
    match &def.texts {
        Some(texts) => texts
            .get(value as usize)
            .cloned()
            .ok_or_else(|| invalid("is not one of the choices")),
        None => Ok(format!("{value:.0}")),
    }
}

/// The higher-level encoding a command declares when it has no raw-byte
/// `value`/`template`, or `None` when the command is byte-encodable (or is
/// simply empty, which is a spec error rather than an unsupported encoding).
///
/// Single source of truth: `encode_command` rejects on it and `CommandDto`
/// flags the UI from it, so the encoder and the control can never disagree.
pub fn unsupported_encoding_kind(command: &Command) -> Option<String> {
    if command.value.is_some() || command.template.is_some() {
        return None;
    }
    // `encoding: bytes` + `payload.bytes` is a fixed byte write filed under
    // the wrong key, so it is still encodable; the same encoding with a
    // missing or malformed payload is not — there is nothing to send. The
    // spec schema rejects that key now; see Command::payload_bytes for why
    // the reader stays anyway.
    if command.payload_bytes().is_some() {
        return None;
    }
    if let Some(enc) = command.encoding.as_deref() {
        return Some(enc.to_string());
    }
    if command.setting_id.is_some() {
        return Some("protobuf setting_id".to_string());
    }
    if command.payload.is_some() {
        return Some("structured payload".to_string());
    }
    // Nothing at all to send. Reported here rather than at send time
    // because this is the predicate the UI enables Send on: ~60 vendored
    // commands (a `read`-only role, a name with only prose) were listed as
    // encodable and then failed every press with EmptyCommand.
    Some("nothing to send (no value, template or payload)".to_string())
}

/// Encode a command to bytes for a BLE write.
///
/// For fixed commands, returns the `value` directly without consulting any
/// parameters — fixed commands are by definition parameterless.
///
/// For templated commands, every `{param}` placeholder is looked up in
/// `params`, validated against the parameter's declared type and `min`/`max`
/// bounds, and encoded little-endian per the type's byte width.
pub fn encode_command(
    command: &Command,
    params: &HashMap<String, f64>,
) -> Result<Vec<u8>, ProtocolError> {
    encode_command_with_bytes(command, params, &HashMap::new())
}

/// Like [`encode_command`], but a Rust caller can also supply values for
/// `bytes`-typed template parameters (a `{payload}` a protobuf/CRC builder
/// produced). The header, message-type and framing still come from the spec
/// template — only the opaque payload is filled here. The FFI's numeric-only
/// param map cannot carry these, so they come from a Rust payload builder
/// (set_playlist) or, for a `source: credential:<name>` parameter, from the
/// credential store, filed under the credential's name.
pub fn encode_command_with_bytes(
    command: &Command,
    params: &HashMap<String, f64>,
    bytes_params: &HashMap<String, Vec<u8>>,
) -> Result<Vec<u8>, ProtocolError> {
    // A command declaring BOTH `value` and `template` is encoded from the
    // template. `parse_device_spec` already drops the `value` of such a
    // command, so a parsed spec never reaches this branch with both; the
    // rule is restated here because this encoder is `pub` and a hand-built
    // `Command` must send the same bytes a parsed one would. See
    // `spec::parser::prefer_template_over_value` for why template wins.
    if let (Some(value), None) = (&command.value, &command.template) {
        return pad_to_fixed_length(value.clone(), command);
    }
    if let Some(bytes) = command.payload_bytes() {
        return pad_to_fixed_length(bytes, command);
    }

    // Commands with setting_id or encoding need typed-control handlers
    // (protobuf, JSON, TLV); the legacy raw-byte encoder cannot serve them.
    // The kind rides along in the error so the failure names the encoding
    // the command actually wanted, not just "something unsupported".
    if let Some(kind) = unsupported_encoding_kind(command) {
        return Err(ProtocolError::UnsupportedCommandEncoding(kind));
    }

    let template = command
        .template
        .as_ref()
        .ok_or(ProtocolError::EmptyCommand)?;
    let param_defs = command.parameters.as_ref();

    // `auto: packet_length` needs the TOTAL encoded length, but a variable-width
    // param (a protobuf `varint`) before or after it means the total is not
    // known until every element is emitted. So reserve fixed-width zero
    // placeholders for length fields, then patch them once the packet is built.
    //
    // An `auto` CHECKSUM is reserved the same way, and for a sharper reason:
    // it covers frame bytes, and the frame is not final until the lengths are
    // patched in and any `fixed_length` padding is laid down. Computed inline
    // it summed a length field that was still a zero placeholder, so a frame
    // declaring both roles went out with a checksum over bytes the device
    // never receives — valid-looking, silently dropped, and impossible to see
    // from the app. Reserving defers the sum to the finished frame; the span
    // still ends at the checksum's own offset, so nothing that follows it
    // (trailing padding included) is folded in.
    let mut bytes = Vec::new();
    let mut length_fixups: Vec<(usize, usize, bool)> = Vec::new(); // (offset, width, be)
                                                                   // (offset, width, big_endian, role, parameter name)
    let mut checksum_fixups: Vec<(usize, usize, bool, AutoRole, String)> = Vec::new();
    for element in template {
        match element {
            TemplateElement::Byte(b) => bytes.push(*b),
            TemplateElement::Param(name) => {
                let def = param_defs.and_then(|d| d.params.get(name.as_str()));
                let big_endian = matches!(def.and_then(|d| d.endianness), Some(Endianness::Big));
                if def.and_then(|d| d.auto) == Some(AutoRole::PacketLength) {
                    let width = def
                        .map(|d| &d.value_type)
                        .unwrap_or(&ValueType::Uint8)
                        .fixed_byte_size()
                        .ok_or_else(|| ProtocolError::ParameterInvalid {
                            name: name.clone(),
                            value: 0.0,
                            reason: "auto: packet_length must be a fixed-width type".into(),
                        })?;
                    length_fixups.push((bytes.len(), width, big_endian));
                    bytes.resize(bytes.len() + width, 0);
                    continue;
                }
                // A `bytes` template param (an opaque payload a Rust builder
                // produced) is appended verbatim — it has no numeric coercion.
                if let Some(def) = def.filter(|d| d.value_type == ValueType::Bytes) {
                    let credential = def.credential_name();
                    let payload = bytes_params
                        .get(name.as_str())
                        .or_else(|| credential.and_then(|c| bytes_params.get(c)))
                        .ok_or_else(|| {
                            ProtocolError::ParameterMissing(credential.unwrap_or(name).to_string())
                        })?;
                    check_byte_length(name, payload.len(), def)?;
                    bytes.extend_from_slice(payload);
                    continue;
                }
                // Resolution order: `auto: sequence` is the encoder's (a
                // supplied value is honored so stateful callers can increment);
                // `auto: checksum` is computed from the bytes emitted so far
                // (a supplied value is honored too, so stateless callers are
                // not forced to recompute); otherwise a supplied value wins,
                // then the spec's default, then the parameter is genuinely
                // missing. The supplied-then-default fallback lets a
                // high-level control (brightness slider, color picker) send
                // only the parameters it owns while protocol bytes like
                // `seq`/`flag` come from the spec.
                let val = match def.and_then(|d| d.auto) {
                    Some(AutoRole::Sequence) => params.get(name.as_str()).copied().unwrap_or(0.0),
                    Some(
                        role @ (AutoRole::Checksum
                        | AutoRole::XorChecksum
                        | AutoRole::SubtractChecksum
                        | AutoRole::Crc16Modbus
                        | AutoRole::Crc8),
                    ) => match params.get(name.as_str()) {
                        // A supplied value is still honoured, so a stateless
                        // caller that already knows the checksum is not made
                        // to let the encoder recompute it.
                        Some(v) => *v,
                        None => {
                            let width = def
                                .map(|d| &d.value_type)
                                .unwrap_or(&ValueType::Uint8)
                                .fixed_byte_size()
                                .ok_or_else(|| ProtocolError::ParameterInvalid {
                                    name: name.clone(),
                                    value: 0.0,
                                    reason: "an auto checksum must be a fixed-width type".into(),
                                })?;
                            checksum_fixups.push((
                                bytes.len(),
                                width,
                                big_endian,
                                role,
                                name.clone(),
                            ));
                            bytes.resize(bytes.len() + width, 0);
                            continue;
                        }
                    },
                    _ => match params.get(name.as_str()) {
                        Some(v) => *v,
                        None => def
                            .and_then(|d| d.default)
                            .ok_or_else(|| ProtocolError::ParameterMissing(name.clone()))?,
                    },
                };
                if let Some(def) = def {
                    validate_param_range(name, val, def)?;
                    if def.value_type == ValueType::String && def.carried_type() != def.value_type {
                        bytes.extend_from_slice(text_for(name, val, def)?.as_bytes());
                        continue;
                    }
                }
                let param_type = def.map(|d| &d.value_type).unwrap_or(&ValueType::Uint8);
                let typed = coerce_param(val, param_type, name)?;
                append_typed(&mut bytes, typed, big_endian);
            }
        }
    }

    // Pad BEFORE patching lengths, so `auto: packet_length` reports the bytes
    // that actually go on the wire. On a fixed-width frame that is the padded
    // width, and a length field carrying the pre-padding count would describe
    // a packet the device is not receiving. No command in the catalogue
    // declares both today; this is the rule for the first one that does.
    let mut bytes = pad_to_fixed_length(bytes, command)?;

    // Patch the total length into every reserved packet_length field.
    let total = bytes.len();
    for (offset, width, big_endian) in length_fixups {
        // Refuse to silently truncate: a length that doesn't fit the field
        // would put a wrong length on the wire and make the device mis-parse.
        let capacity = if width >= 8 {
            u64::MAX
        } else {
            (1u64 << (width * 8)) - 1
        };
        if total as u64 > capacity {
            return Err(ProtocolError::ParameterInvalid {
                name: "packet_length".to_string(),
                value: total as f64,
                reason: format!("packet length {total} does not fit the {width}-byte length field"),
            });
        }
        let le = (total as u64).to_le_bytes();
        for i in 0..width {
            let src = if big_endian { width - 1 - i } else { i };
            bytes[offset + i] = le[src];
        }
    }

    // Now the frame is what goes on the wire, so the checksums can cover it.
    // Each spans `checksum_start` up to its own offset — "the bytes already
    // emitted", exactly as before, but read off the FINISHED frame, so a
    // patched length is summed as the number the device will see.
    for (offset, width, big_endian, role, name) in checksum_fixups {
        let def = param_defs
            .and_then(|d| d.params.get(name.as_str()))
            .expect("a reserved checksum implies a def");
        let sum = compute_checksum(&bytes[..offset], def, &name, role)?;
        validate_param_range(&name, sum as f64, def)?;
        let typed = coerce_param(sum as f64, &def.value_type, &name)?;
        let mut encoded = Vec::with_capacity(width);
        append_typed(&mut encoded, typed, big_endian);
        // The reservation was made from the same `fixed_byte_size`, so the
        // two agree by construction; asserting it here is what keeps a future
        // widening of one from silently shifting the frame.
        debug_assert_eq!(encoded.len(), width);
        bytes[offset..offset + encoded.len()].copy_from_slice(&encoded);
    }
    Ok(bytes)
}

/// The widest frame a spec may declare.
///
/// A BLE ATT payload is 512 bytes at the protocol's own ceiling and every
/// framed command in the catalogue is far under it; the bound is generous
/// rather than tight because its job is to stop an ALLOCATION, not to police
/// spec authors. `fixed_length` goes straight to `Vec::resize`, so without it
/// a spec declaring `fixed_length: 67108864` on a one-byte command makes the
/// device allocate 64 MB the moment someone presses Send — a multi-gigabyte
/// memset on 64-bit, an allocation failure and process abort on 32-bit
/// Android. Specs arrive from a user-configurable remote manifest, so "the
/// catalogue would never" is not a bound.
pub const MAX_FIXED_LENGTH: usize = 4096;

/// Zero-pad an encoded frame up to the command's declared [`Command::fixed_length`].
///
/// Applied BEFORE the length fixups, deliberately: `auto: packet_length` means
/// the bytes on the wire, and on a fixed-width frame that is the padded width.
/// No command in the catalogue declares both today, so this is a rule for the
/// first one that does rather than a behaviour anything relies on — which is
/// exactly why it is worth getting right now, while nothing depends on the
/// other answer.
///
/// Padding is TRAILING, which is right only because every declaring spec says
/// so in its own `packet_layout` ("rest zero", "zero padding through byte 18").
/// A frame that carries a trailing checksum cannot be completed this way — the
/// checksum has to land at the last byte, not before the padding — and those
/// specs list their pad bytes in the template instead, which leaves this a
/// no-op for them. That is the honest division: this pads, it does not
/// rearrange.
fn pad_to_fixed_length(mut bytes: Vec<u8>, command: &Command) -> Result<Vec<u8>, ProtocolError> {
    let Some(width) = command.fixed_length else {
        return Ok(bytes);
    };
    if width > MAX_FIXED_LENGTH {
        return Err(ProtocolError::ParameterInvalid {
            name: "fixed_length".to_string(),
            value: width as f64,
            reason: format!(
                "declared fixed_length of {width} exceeds the {MAX_FIXED_LENGTH}-byte \
                 ceiling; no framed command is this wide and padding to it \
                 would allocate that much on the device"
            ),
        });
    }
    if bytes.len() > width {
        return Err(ProtocolError::ParameterInvalid {
            name: "fixed_length".to_string(),
            value: bytes.len() as f64,
            reason: format!(
                "encoded {} bytes, which does not fit the declared fixed_length of {width}",
                bytes.len()
            ),
        });
    }
    bytes.resize(width, 0);
    Ok(bytes)
}

/// Compute the value an `auto` checksum parameter emits, over every frame byte
/// from `checksum_start` up to the current end of the buffer.
///
/// - [`AutoRole::Checksum`] sums them mod 256, then XORs `checksum_xor`
///   (default 0).
/// - [`AutoRole::XorChecksum`] folds them with XOR instead, which is how the
///   Govee 20-byte frames end.
/// - [`AutoRole::SubtractChecksum`] subtracts their sum from `checksum_xor`
///   (the seed), mod 256 — the BIO-key TouchLock idiom.
/// - [`AutoRole::Crc16Modbus`] runs CRC-16/MODBUS over them (reflected poly
///   0xA001, init 0xFFFF, no final xor), which is MODBUS-RTU framing.
/// - [`AutoRole::Crc8`] runs CRC-8/SMBUS over them (poly 0x07, init 0x00, no
///   reflection, no final xor), which is how the cat printers end a frame.
///
/// `checksum_xor` is a salt on the additive result, and the seed of the
/// subtractive one; it is deliberately not applied to the XOR or CRC roles —
/// no spec pairs them, and doing it silently would make one spelling mean two
/// things.
///
/// Returns `u16` because the MODBUS CRC is two bytes; the one-byte roles widen.
/// The caller emits the value through the ordinary numeric path, so the
/// parameter's declared `type` and `endianness` place the bytes — which is how
/// MODBUS's low-byte-first convention comes out of the default little-endian
/// without a special case here.
///
/// `checksum_start` defaults to 1, the additive idiom's convention of skipping
/// the frame leader; Govee's XOR frames and MODBUS-RTU both cover the whole
/// frame and say 0.
///
/// `emitted` is the frame built so far — the checksum itself is not yet in it,
/// so "up to but not including the checksum position" falls out of the call
/// site. `checksum_start` beyond the emitted length is a spec error
/// (`ParameterInvalid`), not a silent zero-sum over an empty range: a frame
/// whose checksum never sees its bytes fails on the device in a way nobody
/// can debug from the app.
fn compute_checksum(
    emitted: &[u8],
    def: &Parameter,
    name: &str,
    role: AutoRole,
) -> Result<u16, ProtocolError> {
    let start = def.checksum_start.unwrap_or(1);
    if emitted.len() <= start {
        return Err(ProtocolError::ParameterInvalid {
            name: name.to_string(),
            value: start as f64,
            reason: format!(
                "checksum_start {start} leaves nothing to sum (only {} bytes emitted)",
                emitted.len()
            ),
        });
    }
    let span = &emitted[start..];
    match role {
        AutoRole::XorChecksum => Ok(u16::from(span.iter().fold(0u8, |acc, b| acc ^ b))),
        AutoRole::Crc16Modbus => Ok(crc16_modbus(span)),
        AutoRole::Crc8 => Ok(u16::from(crc8_smbus(span))),
        AutoRole::SubtractChecksum => {
            let sum = span.iter().fold(0u8, |acc, b| acc.wrapping_add(*b));
            let seed = (def.checksum_xor.unwrap_or(0) & 0xFF) as u8;
            Ok(u16::from(seed.wrapping_sub(sum)))
        }
        _ => {
            let sum: u32 = span.iter().map(|b| u32::from(*b)).sum();
            // `checksum_xor` is i64 like every spec number; only its low byte
            // can affect a one-byte checksum, so mask rather than reject a
            // wider value.
            let xor = (def.checksum_xor.unwrap_or(0) & 0xFF) as u8;
            Ok(u16::from((sum % 256) as u8 ^ xor))
        }
    }
}

/// CRC-16/MODBUS: reflected polynomial 0xA001, init 0xFFFF, no final xor.
fn crc16_modbus(data: &[u8]) -> u16 {
    super::crc::crc16_reflected(0xFFFF, data)
}

/// CRC-8/SMBUS: polynomial 0x07, init 0x00, no reflection, no final xor.
///
/// The cat-printer clients all ship this as a 256-entry table; the table is
/// this loop, precomputed.
fn crc8_smbus(data: &[u8]) -> u8 {
    super::crc::crc8(0x07, 0, data)
}

/// Validate that `val` is within `[def.min, def.max]` if either bound is set.
fn validate_param_range(name: &str, val: f64, def: &Parameter) -> Result<(), ProtocolError> {
    let min_f = def.min.map(|m| m as f64);
    let max_f = def.max.map(|m| m as f64);
    let out_of_range = min_f.is_some_and(|m| val < m) || max_f.is_some_and(|m| val > m);
    if out_of_range {
        return Err(ProtocolError::ParameterOutOfRange {
            name: name.to_string(),
            value: val,
            min: min_f.unwrap_or(f64::NEG_INFINITY),
            max: max_f.unwrap_or(f64::INFINITY),
        });
    }
    Ok(())
}

/// Coerce an `f64` parameter value into its declared wire type. Rejects:
/// - NaN or infinity (`ParameterInvalid`)
/// - fractional values for integer types (`ParameterInvalid`)
/// - values outside the declared type's range (`ParameterOutOfRange`)
/// - declared types with no numeric representation (`UnsupportedParameterType`)
pub(crate) fn coerce_param(
    val: f64,
    ty: &ValueType,
    name: &str,
) -> Result<TypedParam, ProtocolError> {
    if !val.is_finite() {
        return Err(ProtocolError::ParameterInvalid {
            name: name.to_string(),
            value: val,
            reason: "value is NaN or infinity".into(),
        });
    }
    if matches!(ty, ValueType::Float32) {
        let narrowed = val as f32;
        if narrowed.is_finite() {
            return Ok(TypedParam::F32(narrowed));
        }
        return Err(ProtocolError::ParameterOutOfRange {
            name: name.to_string(),
            value: val,
            min: f32::MIN as f64,
            max: f32::MAX as f64,
        });
    }
    // Accept values that are integers to within a small tolerance: params
    // arrive as f64 across the FFI, so an exact integer can show up as e.g.
    // 254.9999999997. Anything genuinely fractional (1.5) is still rejected,
    // and range validation below still bounds the rounded result.
    if (val - val.round()).abs() > 1e-9 {
        return Err(ProtocolError::ParameterInvalid {
            name: name.to_string(),
            value: val,
            reason: "value has a fractional component".into(),
        });
    }

    let as_int = val.round() as i64;
    let oor = || ProtocolError::ParameterOutOfRange {
        name: name.to_string(),
        value: val,
        min: ty
            .integer_range()
            .map(|(lo, _)| lo as f64)
            .unwrap_or(f64::NEG_INFINITY),
        max: ty
            .integer_range()
            .map(|(_, hi)| hi as f64)
            .unwrap_or(f64::INFINITY),
    };

    match ty {
        // `bool` encodes as a single 0/1 byte. `ValueType::Bool` reports an
        // integer_range of (0, 1), so the parser accepts `type: bool`
        // template parameters — the encoder must accept them too, or
        // `CommandDto::is_encodable` would advertise a command that can
        // never actually encode.
        ValueType::Bool => match as_int {
            0 | 1 => Ok(TypedParam::U8(as_int as u8)),
            _ => Err(oor()),
        },
        ValueType::Uint8 => u8::try_from(as_int).map(TypedParam::U8).map_err(|_| oor()),
        ValueType::Uint16 => u16::try_from(as_int)
            .map(TypedParam::U16)
            .map_err(|_| oor()),
        ValueType::Uint32 => u32::try_from(as_int)
            .map(TypedParam::U32)
            .map_err(|_| oor()),
        ValueType::Uint24 => u32::try_from(as_int)
            .ok()
            .filter(|v| *v <= 0xFF_FFFF)
            .map(TypedParam::U24)
            .ok_or_else(oor),
        ValueType::Int8 => i8::try_from(as_int).map(TypedParam::I8).map_err(|_| oor()),
        ValueType::Int16 => i16::try_from(as_int)
            .map(TypedParam::I16)
            .map_err(|_| oor()),
        ValueType::Int32 => i32::try_from(as_int)
            .map(TypedParam::I32)
            .map_err(|_| oor()),
        ValueType::Varint => u32::try_from(as_int)
            .map(|v| TypedParam::Varint(v as u64))
            .map_err(|_| oor()),
        other => Err(ProtocolError::UnsupportedParameterType { ty: other.clone() }),
    }
}

/// Encode one numeric value as the bytes of `ty`.
///
/// The direct-write counterpart of [`encode_command`]: a `number` entity
/// whose spec nominates a writable characteristic with a single-field format
/// has no command to place its bytes, so the value *is* the payload. Range
/// and integrality are checked exactly as a template parameter's would be, so
/// an out-of-range setpoint fails here rather than on the wire.
///
/// `big_endian` is the format field's own declaration: the byte order the
/// decode side already honors must be the one the write takes, or a big
/// -endian uint16 setpoint reads correctly and writes byte-swapped.
pub fn encode_scalar(
    value: f64,
    ty: &ValueType,
    name: &str,
    big_endian: bool,
) -> Result<Vec<u8>, ProtocolError> {
    let mut bytes = Vec::new();
    append_typed(&mut bytes, coerce_param(value, ty, name)?, big_endian);
    Ok(bytes)
}

fn append_typed(bytes: &mut Vec<u8>, val: TypedParam, big_endian: bool) {
    macro_rules! push {
        ($v:expr) => {
            if big_endian {
                bytes.extend_from_slice(&$v.to_be_bytes())
            } else {
                bytes.extend_from_slice(&$v.to_le_bytes())
            }
        };
    }
    match val {
        TypedParam::U8(v) => bytes.push(v),
        TypedParam::I8(v) => bytes.push(v as u8),
        TypedParam::U16(v) => push!(v),
        TypedParam::I16(v) => push!(v),
        TypedParam::U32(v) => push!(v),
        // The four-byte encoding minus the byte that is always zero: drop
        // the last for little-endian, the first for big.
        TypedParam::U24(v) => {
            let all = if big_endian {
                v.to_be_bytes()
            } else {
                v.to_le_bytes()
            };
            let three = if big_endian { &all[1..4] } else { &all[0..3] };
            bytes.extend_from_slice(three);
        }
        TypedParam::I32(v) => push!(v),
        TypedParam::F32(v) => push!(v),
        // Protobuf base-128 varint: 7 bits per byte, high bit = "more".
        // Byte order is intrinsic, so `big_endian` does not apply.
        TypedParam::Varint(v) => super::varint::push_varint(bytes, v),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::types::{Parameter, ParameterSet};

    #[test]
    fn hex_text_decodes_strictly_and_empty_is_no_bytes() {
        assert_eq!(hex_to_bytes("00fFa5"), Some(vec![0x00, 0xFF, 0xA5]));
        assert_eq!(hex_to_bytes(""), Some(vec![]));
        assert_eq!(hex_to_bytes("abc"), None); // odd length
        assert_eq!(hex_to_bytes("+1+2"), None); // a sign is not a digit
        assert_eq!(hex_to_bytes("a\u{a0}b"), None); // no char-boundary panic
        assert_eq!(hex_to_bytes("0g"), None);
    }

    /// Build a bare parameter with only a type and optional bounds; the
    /// documentation-only extension fields default to `None`.
    fn param(value_type: ValueType, min: Option<i64>, max: Option<i64>) -> Parameter {
        Parameter {
            value_type,
            min,
            max,
            ..Default::default()
        }
    }

    /// Wrap named parameters into a [`ParameterSet`].
    fn pset(entries: impl IntoIterator<Item = (&'static str, Parameter)>) -> ParameterSet {
        ParameterSet {
            retired_color_order: None,
            params: entries
                .into_iter()
                .map(|(name, p)| (name.to_string(), p))
                .collect(),
        }
    }

    #[test]
    fn decode_bool_field() {
        let field = FormatField {
            offset: 0,
            length: 1,
            name: "power".into(),
            field_type: ValueType::Bool,
            ..Default::default()
        };
        assert_eq!(
            decode_field(&[1], &field).unwrap(),
            DecodedValue::Bool(true)
        );
        assert_eq!(
            decode_field(&[0], &field).unwrap(),
            DecodedValue::Bool(false)
        );
    }

    fn varint_field(length: usize) -> FormatField {
        FormatField {
            offset: 0,
            length,
            name: "count".into(),
            field_type: ValueType::Varint,
            ..Default::default()
        }
    }

    #[test]
    fn decode_varint_reads_one_and_two_byte_values() {
        // 0x7F terminates immediately; 0xE5 0x8E 0x26 is protobuf's canonical
        // 624485.
        assert_eq!(
            decode_field(&[0x7F], &varint_field(1)).unwrap(),
            DecodedValue::Uint(127)
        );
        assert_eq!(
            decode_field(&[0xE5, 0x8E, 0x26], &varint_field(3)).unwrap(),
            DecodedValue::Uint(624_485)
        );
        // A field wider than the value: the terminator ends the read and the
        // trailing bytes are simply not part of it.
        assert_eq!(
            decode_field(&[0x7F, 0xFF, 0xFF, 0xFF], &varint_field(4)).unwrap(),
            DecodedValue::Uint(127)
        );
    }

    /// A varint whose every byte sets the continuation bit never delivered
    /// its high groups. Returning the low bits would be a plausible wrong
    /// number — a truncated reading decodes as some other reading, with
    /// nothing anywhere saying the read was short.
    #[test]
    fn a_truncated_varint_is_an_error_not_a_partial_value() {
        let error = decode_field(&[0xE5, 0x8E], &varint_field(2)).unwrap_err();
        match &error {
            ProtocolError::MalformedReply(message) => {
                assert!(message.contains("truncated varint"), "{message}");
                assert!(message.contains("count"), "names the field: {message}");
            }
            other => panic!("expected MalformedReply, got {other:?}"),
        }
    }

    #[test]
    fn decode_uint8_field() {
        let field = FormatField {
            offset: 1,
            length: 1,
            name: "brightness".into(),
            field_type: ValueType::Uint8,
            ..Default::default()
        };
        assert_eq!(
            decode_field(&[0x00, 0x64], &field).unwrap(),
            DecodedValue::Uint(100)
        );
    }

    #[test]
    fn decode_uint16_le() {
        let field = FormatField {
            offset: 0,
            length: 2,
            name: "value".into(),
            field_type: ValueType::Uint16,
            ..Default::default()
        };
        // 0x0100 in little-endian = 256
        assert_eq!(
            decode_field(&[0x00, 0x01], &field).unwrap(),
            DecodedValue::Uint(256)
        );
    }

    /// The 24-bit width, in the shape the hardware that needs it uses.
    ///
    /// A three-byte counter is not a width any language names, which is why
    /// it was previously typed `bytes` — and a `bytes` field renders as hex,
    /// so a KingSmith WalkingPad displayed its step count as `4E 12 00`. The
    /// pad reports distance, steps and elapsed seconds this way; the round
    /// trip is what says the decoder and the encoder agree about the missing
    /// fourth byte.
    #[test]
    fn a_uint24_field_round_trips_at_its_declared_width() {
        let field = |endianness: Option<&str>| FormatField {
            offset: 0,
            length: 3,
            name: "steps".into(),
            field_type: ValueType::Uint24,
            endianness: endianness.map(str::to_string),
            ..Default::default()
        };

        // 4686 steps: the value that used to reach the screen as "4E 12 00".
        assert_eq!(
            decode_field(&[0x4E, 0x12, 0x00], &field(None)).unwrap(),
            DecodedValue::Uint(4686)
        );
        // The full range fits, and the byte above it does not.
        assert_eq!(
            decode_field(&[0xFF, 0xFF, 0xFF], &field(None)).unwrap(),
            DecodedValue::Uint(0xFF_FFFF)
        );
        assert_eq!(ValueType::Uint24.fixed_byte_size(), Some(3));
        assert_eq!(ValueType::Uint24.integer_range(), Some((0, 0xFF_FFFF)));

        // Encoding emits three bytes, in the declared order, and refuses a
        // value that would need a fourth.
        let mut le = Vec::new();
        append_typed(
            &mut le,
            coerce_param(4686.0, &ValueType::Uint24, "steps").unwrap(),
            false,
        );
        assert_eq!(le, vec![0x4E, 0x12, 0x00]);

        let mut be = Vec::new();
        append_typed(
            &mut be,
            coerce_param(4686.0, &ValueType::Uint24, "steps").unwrap(),
            true,
        );
        assert_eq!(be, vec![0x00, 0x12, 0x4E]);

        assert!(coerce_param(0x100_0000 as f64, &ValueType::Uint24, "steps").is_err());
    }

    /// The same bytes, both ways round, for every multi-byte width.
    ///
    /// `endianness` is a spec key the decoder ignored until recently: six
    /// fields in the catalogue declared it, all saying `little`, so nothing
    /// decoded wrong and nothing would have reported it if it had. That is the
    /// hazard worth pinning — a byte-swapped reading is not obviously broken,
    /// it is a different plausible number, so only a test comparing the two
    /// orders can tell them apart.
    #[test]
    fn decode_honours_declared_endianness() {
        fn field(ty: ValueType, endianness: Option<&str>) -> FormatField {
            FormatField {
                offset: 0,
                length: ty.fixed_byte_size().unwrap(),
                name: "value".into(),
                field_type: ty,
                endianness: endianness.map(str::to_string),
                ..Default::default()
            }
        }

        let two = &[0x00, 0x01];
        // 0x0100: 256 read low-byte-first, 1 read high-byte-first. Both are
        // ordinary sensor readings, which is the whole problem.
        assert_eq!(
            decode_field(two, &field(ValueType::Uint16, None)).unwrap(),
            DecodedValue::Uint(256)
        );
        assert_eq!(
            decode_field(two, &field(ValueType::Uint16, Some("little"))).unwrap(),
            DecodedValue::Uint(256)
        );
        assert_eq!(
            decode_field(two, &field(ValueType::Uint16, Some("big"))).unwrap(),
            DecodedValue::Uint(1)
        );

        // Signed widths swap the same way, and the sign follows the swap: the
        // high byte is the one that carries it.
        assert_eq!(
            decode_field(&[0x00, 0xFF], &field(ValueType::Int16, None)).unwrap(),
            DecodedValue::Int(-256)
        );
        assert_eq!(
            decode_field(&[0xFF, 0x00], &field(ValueType::Int16, Some("big"))).unwrap(),
            DecodedValue::Int(-256)
        );

        let three = &[0x01, 0x02, 0x03];
        assert_eq!(
            decode_field(three, &field(ValueType::Uint24, None)).unwrap(),
            DecodedValue::Uint(0x0003_0201)
        );
        assert_eq!(
            decode_field(three, &field(ValueType::Uint24, Some("big"))).unwrap(),
            DecodedValue::Uint(0x0001_0203)
        );

        let four = &[0x01, 0x02, 0x03, 0x04];
        assert_eq!(
            decode_field(four, &field(ValueType::Uint32, None)).unwrap(),
            DecodedValue::Uint(0x0403_0201)
        );
        assert_eq!(
            decode_field(four, &field(ValueType::Uint32, Some("big"))).unwrap(),
            DecodedValue::Uint(0x0102_0304)
        );
        assert_eq!(
            decode_field(four, &field(ValueType::Int32, Some("big"))).unwrap(),
            DecodedValue::Int(0x0102_0304)
        );

        // A single byte has no order to get wrong, and `bytes` is a sequence
        // the device already laid out — neither may be reversed by the key.
        assert_eq!(
            decode_field(&[0x7F], &field(ValueType::Uint8, Some("big"))).unwrap(),
            DecodedValue::Uint(0x7F)
        );
        let blob = FormatField {
            offset: 0,
            length: 3,
            name: "blob".into(),
            field_type: ValueType::Bytes,
            endianness: Some("big".into()),
            ..Default::default()
        };
        assert_eq!(
            decode_field(&[1, 2, 3], &blob).unwrap(),
            DecodedValue::Bytes(vec![1, 2, 3])
        );
    }

    /// An unrecognised spelling reads as the default rather than failing.
    ///
    /// The alternative — rejecting the field — turns a typo in one line of one
    /// spec into a device that will not load, and "little" is the answer that
    /// was being given before the key was honoured at all.
    #[test]
    fn an_unrecognised_endianness_falls_back_to_little() {
        let field = FormatField {
            offset: 0,
            length: 2,
            name: "value".into(),
            field_type: ValueType::Uint16,
            endianness: Some("BIG".into()),
            ..Default::default()
        };
        assert_eq!(
            decode_field(&[0x00, 0x01], &field).unwrap(),
            DecodedValue::Uint(256)
        );
    }

    #[test]
    fn decode_all() {
        let fields = vec![
            FormatField {
                offset: 0,
                length: 1,
                name: "power_state".into(),
                field_type: ValueType::Bool,
                ..Default::default()
            },
            FormatField {
                offset: 1,
                length: 1,
                name: "brightness".into(),
                field_type: ValueType::Uint8,
                ..Default::default()
            },
            FormatField {
                offset: 2,
                length: 1,
                name: "red".into(),
                field_type: ValueType::Uint8,
                ..Default::default()
            },
        ];
        let bytes = &[1, 80, 255];
        let result = decode_all_fields(bytes, &fields).unwrap();
        assert_eq!(result["power_state"], DecodedValue::Bool(true));
        assert_eq!(result["brightness"], DecodedValue::Uint(80));
        assert_eq!(result["red"], DecodedValue::Uint(255));

        // Order follows the spec's `format` list, not a hash seed, so the UI
        // lists the fields the same way on every launch.
        let names: Vec<&str> = result.iter().map(|(name, _)| name.as_str()).collect();
        assert_eq!(names, ["power_state", "brightness", "red"]);
    }

    #[test]
    fn decode_leading_fields_omits_the_fields_a_shorter_record_lacks() {
        let field = |offset, name: &str| FormatField {
            offset,
            length: 2,
            name: name.into(),
            field_type: ValueType::Int16,
            ..Default::default()
        };
        let fields = vec![
            field(0, "probe_1_temp"),
            field(2, "probe_2_temp"),
            field(4, "probe_3_temp"),
            field(6, "probe_4_temp"),
        ];

        let decoded = decode_leading_fields(&[0xEB, 0x00, 0xF6, 0xFF], &fields).unwrap();

        assert_eq!(decoded["probe_1_temp"], DecodedValue::Int(235));
        assert_eq!(decoded["probe_2_temp"], DecodedValue::Int(-10));
        assert!(!decoded.contains_key("probe_3_temp"));
        assert!(!decoded.contains_key("probe_4_temp"));
        assert_eq!(decoded.len(), 2);

        // A record that ends inside a field is truncated, not shorter.
        assert!(matches!(
            decode_leading_fields(&[0xEB, 0x00, 0xF6], &fields),
            Err(ProtocolError::BufferTooShort { needed: 4, got: 3 })
        ));
    }

    #[test]
    fn decode_leading_fields_with_no_complete_fields_reports_the_short_read() {
        let fields = vec![FormatField {
            offset: 0,
            length: 2,
            name: "temperature".into(),
            field_type: ValueType::Int16,
            ..Default::default()
        }];

        assert!(matches!(
            decode_leading_fields(&[0xEB], &fields),
            Err(ProtocolError::BufferTooShort { needed: 2, got: 1 })
        ));
    }

    #[test]
    fn decode_int8_field() {
        let field = FormatField {
            offset: 0,
            length: 1,
            name: "temp".into(),
            field_type: ValueType::Int8,
            ..Default::default()
        };
        // -10 as i8 = 0xF6
        assert_eq!(
            decode_field(&[0xF6], &field).unwrap(),
            DecodedValue::Int(-10)
        );
        assert_eq!(decode_field(&[22], &field).unwrap(), DecodedValue::Int(22));
    }

    #[test]
    fn decode_int16_le() {
        let field = FormatField {
            offset: 0,
            length: 2,
            name: "temp".into(),
            field_type: ValueType::Int16,
            ..Default::default()
        };
        // -1000 as i16 in LE = [0x18, 0xFC]
        assert_eq!(
            decode_field(&[0x18, 0xFC], &field).unwrap(),
            DecodedValue::Int(-1000)
        );
    }

    #[test]
    fn decode_bytes_field() {
        let field = FormatField {
            offset: 0,
            length: 3,
            name: "payload".into(),
            field_type: ValueType::Bytes,
            ..Default::default()
        };
        assert_eq!(
            decode_field(&[0xDE, 0xAD, 0xBE], &field).unwrap(),
            DecodedValue::Bytes(vec![0xDE, 0xAD, 0xBE])
        );
    }

    #[test]
    fn decode_string_field() {
        let field = FormatField {
            offset: 0,
            length: 5,
            name: "label".into(),
            field_type: ValueType::String,
            ..Default::default()
        };
        assert_eq!(
            decode_field(b"hello", &field).unwrap(),
            DecodedValue::String("hello".into())
        );
        // Null-terminated string
        assert_eq!(
            decode_field(b"hi\0\0\0", &field).unwrap(),
            DecodedValue::String("hi".into())
        );
    }

    /// ember-mug's `Mug Name`: `length: 16`, and the hardware reads five
    /// bytes. The sixteen is a ceiling, so the five are the value.
    #[test]
    fn decode_string_shorter_than_its_declared_length_is_the_bytes_sent() {
        let field = FormatField {
            offset: 0,
            length: 16,
            name: "name".into(),
            field_type: ValueType::String,
            ..Default::default()
        };
        assert_eq!(
            decode_field(b"EMBER", &field).unwrap(),
            DecodedValue::String("EMBER".into())
        );
    }

    /// A fixed buffer filled C-style: the name, its terminator, then whatever
    /// the buffer held before. The text ends at the first NUL; the tail used
    /// to fail UTF-8 and turn the whole field into hex, or (when it happened
    /// to be valid) to be shown after an embedded NUL.
    #[test]
    fn decode_string_ends_at_its_first_nul() {
        let field = FormatField {
            offset: 0,
            length: 12,
            name: "device_name".into(),
            field_type: ValueType::String,
            ..Default::default()
        };
        for (bytes, want) in [
            (&b"CHEF iQ\0\xff\xff\xff\xff"[..], "CHEF iQ"),
            (&b"ABC\0leftover"[..], "ABC"),
            (&b"\0\0\0\0\0\0\0\0\0\0\0\0"[..], ""),
            (&b"Mug Name"[..], "Mug Name"),
        ] {
            assert_eq!(
                decode_field(bytes, &field).unwrap(),
                DecodedValue::String(want.into()),
                "{bytes:?}"
            );
        }
        // Not UTF-8 BEFORE the terminator is still the hex fallback, of the
        // whole field so nothing the device sent is hidden.
        assert_eq!(
            decode_field(b"\xffAB\0", &field).unwrap(),
            DecodedValue::String("ff 41 42 00".into())
        );
    }

    #[test]
    fn decode_bytes_shorter_than_its_declared_length_is_the_bytes_sent() {
        let field = FormatField {
            offset: 1,
            length: 8,
            name: "payload".into(),
            field_type: ValueType::Bytes,
            ..Default::default()
        };
        assert_eq!(
            decode_field(&[0x00, 0xDE, 0xAD], &field).unwrap(),
            DecodedValue::Bytes(vec![0xDE, 0xAD])
        );
        // A reply that stops exactly where the field starts has sent an
        // empty field, not a short one.
        assert_eq!(
            decode_field(&[0x00], &field).unwrap(),
            DecodedValue::Bytes(vec![])
        );
    }

    /// A reply that ends BEFORE a variable-length field starts is still too
    /// short: the tolerance is for a short field, not an absent one.
    #[test]
    fn decode_variable_field_starting_past_the_buffer_is_too_short() {
        let field = FormatField {
            offset: 2,
            length: 8,
            name: "firmware_version".into(),
            field_type: ValueType::String,
            ..Default::default()
        };
        match decode_field(&[0x63], &field) {
            Err(ProtocolError::BufferTooShort { needed, got }) => {
                assert_eq!(needed, 2);
                assert_eq!(got, 1);
            }
            other => panic!("expected BufferTooShort, got {other:?}"),
        }
    }

    /// xiaomi-miflora 0x1a02: `battery` (uint8 at 0) beside
    /// `firmware_version` (string, offset 2, length 8), and the device
    /// answers with seven bytes. The string must come back as what was sent
    /// AND the battery beside it must survive — before, the short string
    /// aborted the whole decode and the app showed "could not read" for the
    /// spec's only battery source.
    #[test]
    fn decode_all_fields_keeps_fixed_siblings_when_a_trailing_string_is_short() {
        let fields = vec![
            FormatField {
                offset: 0,
                length: 1,
                name: "battery".into(),
                field_type: ValueType::Uint8,
                ..Default::default()
            },
            FormatField {
                offset: 2,
                length: 8,
                name: "firmware_version".into(),
                field_type: ValueType::String,
                ..Default::default()
            },
        ];
        let reply = [0x63, 0x27, b'3', b'.', b'2', b'.', b'2'];
        let decoded = decode_all_fields(&reply, &fields).unwrap();
        assert_eq!(decoded["battery"], DecodedValue::Uint(99));
        assert_eq!(
            decoded["firmware_version"],
            DecodedValue::String("3.2.2".into())
        );
    }

    /// The strict rule stays for fixed-width types: a short `uint16` is a
    /// short read, not a smaller number.
    #[test]
    fn decode_fixed_width_field_short_of_its_extent_is_still_too_short() {
        let field = FormatField {
            offset: 1,
            length: 2,
            name: "raw".into(),
            field_type: ValueType::Uint16,
            ..Default::default()
        };
        match decode_field(&[0x00, 0x01], &field) {
            Err(ProtocolError::BufferTooShort { needed, got }) => {
                assert_eq!(needed, 3);
                assert_eq!(got, 2);
            }
            other => panic!("expected BufferTooShort, got {other:?}"),
        }
    }

    #[test]
    fn decode_offset_overflow_returns_typed_error() {
        let field = FormatField {
            offset: usize::MAX,
            length: 1,
            name: "boom".into(),
            field_type: ValueType::Uint8,
            ..Default::default()
        };
        match decode_field(&[0u8; 4], &field) {
            Err(ProtocolError::FieldOffsetOverflow { offset, length }) => {
                assert_eq!(offset, usize::MAX);
                assert_eq!(length, 1);
            }
            other => panic!("expected FieldOffsetOverflow, got {other:?}"),
        }
    }

    #[test]
    fn decode_buffer_too_short() {
        let field = FormatField {
            offset: 2,
            length: 3,
            name: "data".into(),
            field_type: ValueType::Uint8,
            ..Default::default()
        };
        assert!(decode_field(&[0x00, 0x01], &field).is_err());
    }

    #[test]
    fn encode_fixed_command() {
        let cmd = Command {
            description: "power on".into(),
            value: Some(vec![0x01, 0x01]),
            template: None,
            parameters: None,
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let bytes = encode_command(&cmd, &HashMap::new()).unwrap();
        assert_eq!(bytes, vec![0x01, 0x01]);
    }

    /// xkglow-chrome's `set_rgb_color` shape: a `value` AND a `template`
    /// with parameters. The parser strips such a `value`, but this encoder
    /// is `pub`, so a hand-built command must make the same choice — the
    /// template, filled from the caller's parameters — rather than sending
    /// the fixed bytes and discarding the sliders' values.
    #[test]
    fn encode_prefers_template_when_a_command_declares_both() {
        let mut cmd = Command {
            description: "Set solid RGB colour for a zone".into(),
            value: Some(vec![0x00, 0x00, 0x04, 0xFF, 0x00, 0x00]),
            template: Some(vec![
                TemplateElement::Byte(0x00),
                TemplateElement::Param("zone".into()),
                TemplateElement::Byte(0x04),
                TemplateElement::Param("red".into()),
                TemplateElement::Param("green".into()),
                TemplateElement::Param("blue".into()),
            ]),
            parameters: None,
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        cmd.parameters = Some(pset([
            ("zone", param(ValueType::Uint8, None, None)),
            ("red", param(ValueType::Uint8, None, None)),
            ("green", param(ValueType::Uint8, None, None)),
            ("blue", param(ValueType::Uint8, None, None)),
        ]));
        let params = HashMap::from([
            ("zone".to_string(), 2.0),
            ("red".to_string(), 0.0),
            ("green".to_string(), 0x80 as f64),
            ("blue".to_string(), 0xFF as f64),
        ]);
        let bytes = encode_command(&cmd, &params).unwrap();
        assert_eq!(bytes, vec![0x00, 0x02, 0x04, 0x00, 0x80, 0xFF]);
    }

    /// A fixed-width frame goes out at its declared width, not the template's.
    ///
    /// The Veryfit band's `bind` is six template bytes and a twenty-byte
    /// frame; the band drops the short one without answering, so the symptom
    /// is a button that does nothing while the encoder calls the command
    /// perfectly encodable.
    #[test]
    fn fixed_length_zero_pads_a_short_frame() {
        let mut cmd = Command {
            description: "bind".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x04),
                TemplateElement::Byte(0x01),
                TemplateElement::Param("sdk".into()),
            ]),
            parameters: Some(pset([("sdk", param(ValueType::Uint8, None, None))])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: Some(8),
            protocol_id: None,
            ask_first: None,
        };
        let params = HashMap::from([("sdk".to_string(), 34.0)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            vec![0x04, 0x01, 34, 0, 0, 0, 0, 0]
        );

        // The same rule for a fixed `value:` — the Veryfit's `unbind` writes
        // its twenty bytes out in full, and a spec that wrote fewer would
        // otherwise be padded by nobody.
        cmd.template = None;
        cmd.parameters = None;
        cmd.value = Some(vec![0x04, 0x02]);
        assert_eq!(
            encode_command(&cmd, &HashMap::new()).unwrap(),
            vec![0x04, 0x02, 0, 0, 0, 0, 0, 0]
        );
    }

    /// `auto: packet_length` on a fixed-width frame reports the PADDED width.
    ///
    /// Nothing in the catalogue declares both yet, which is the reason to pin
    /// it: the first spec that does will read the length field off a capture
    /// and expect the number the wire carries, not the number the template
    /// happened to reach.
    #[test]
    fn a_packet_length_field_on_a_padded_frame_counts_the_padding() {
        let mut params = ParameterSet::default();
        params.params.insert(
            "len".to_string(),
            Parameter {
                value_type: ValueType::Uint8,
                auto: Some(AutoRole::PacketLength),
                ..Parameter::default()
            },
        );
        let cmd = Command {
            description: "header, length, payload, then zeros".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0xF0),
                TemplateElement::Param("len".into()),
                TemplateElement::Byte(0x08),
            ]),
            parameters: Some(params),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: Some(8),
            protocol_id: None,
            ask_first: None,
        };
        let bytes = encode_command(&cmd, &HashMap::new()).unwrap();
        assert_eq!(bytes.len(), 8);
        assert_eq!(
            bytes[1], 8,
            "the length field must describe the packet the device receives"
        );
    }

    /// A frame already wider than its declared width is a spec error, and
    /// truncating it would put half a command on the wire — worse than none.
    #[test]
    fn fixed_length_refuses_a_frame_that_is_already_too_long() {
        let cmd = Command {
            description: "too wide".into(),
            value: Some(vec![1, 2, 3, 4]),
            template: None,
            parameters: None,
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: Some(3),
            protocol_id: None,
            ask_first: None,
        };
        assert!(matches!(
            encode_command(&cmd, &HashMap::new()),
            Err(ProtocolError::ParameterInvalid { ref name, .. }) if name == "fixed_length"
        ));
    }

    #[test]
    fn encode_template_command() {
        let cmd = Command {
            description: "set brightness".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x02),
                TemplateElement::Param("brightness".into()),
            ]),
            parameters: Some(pset([(
                "brightness",
                param(ValueType::Uint8, Some(0), Some(100)),
            )])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let params = HashMap::from([("brightness".into(), 75.0)]);
        let bytes = encode_command(&cmd, &params).unwrap();
        assert_eq!(bytes, vec![0x02, 75]);
    }

    #[test]
    fn encode_rejects_out_of_range() {
        let cmd = Command {
            description: "set brightness".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x02),
                TemplateElement::Param("brightness".into()),
            ]),
            parameters: Some(pset([(
                "brightness",
                param(ValueType::Uint8, Some(0), Some(100)),
            )])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let params = HashMap::from([("brightness".into(), 150.0)]);
        assert!(encode_command(&cmd, &params).is_err());
    }

    // ── coerce_param edge cases ─────────────────────────────────────────────

    fn brightness_cmd() -> Command {
        Command {
            description: "set".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x02),
                TemplateElement::Param("n".into()),
            ]),
            parameters: Some(pset([("n", param(ValueType::Uint8, None, None))])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        }
    }

    #[test]
    fn varint_param_and_auto_packet_length_account_for_width() {
        // A DNX-style header: [0xF0][len: auto packet_length, u16 BE][0x08]
        // [brightness: varint]. The length field must include the varint's
        // width, which changes with the value.
        let cmd = Command {
            description: "brightness".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0xF0),
                TemplateElement::Param("len".into()),
                TemplateElement::Byte(0x08),
                TemplateElement::Param("brightness".into()),
            ]),
            parameters: Some(pset([
                (
                    "len",
                    Parameter {
                        value_type: ValueType::Uint16,
                        endianness: Some(Endianness::Big),
                        auto: Some(AutoRole::PacketLength),
                        ..Default::default()
                    },
                ),
                (
                    "brightness",
                    Parameter {
                        value_type: ValueType::Varint,
                        min: Some(1),
                        max: Some(255),
                        ..Default::default()
                    },
                ),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        // 200 -> two-byte varint [0xC8, 0x01], total length 6 (BE in len).
        let bytes = encode_command(&cmd, &HashMap::from([("brightness".into(), 200.0)])).unwrap();
        assert_eq!(bytes, vec![0xF0, 0x00, 0x06, 0x08, 0xC8, 0x01]);
        // 100 -> single-byte varint [0x64], total length 5.
        let bytes = encode_command(&cmd, &HashMap::from([("brightness".into(), 100.0)])).unwrap();
        assert_eq!(bytes, vec![0xF0, 0x00, 0x05, 0x08, 0x64]);
        // 256 is out of the varint param's declared max (255).
        assert!(encode_command(&cmd, &HashMap::from([("brightness".into(), 256.0)])).is_err());
    }

    #[test]
    fn packet_length_that_overflows_the_field_is_rejected() {
        // A uint8 auto:packet_length field with a packet longer than 255 bytes
        // must error, not silently truncate the length.
        let mut template = vec![TemplateElement::Param("len".into())];
        template.extend((0..300).map(|_| TemplateElement::Byte(0)));
        let cmd = Command {
            description: "x".into(),
            value: None,
            template: Some(template),
            parameters: Some(pset([(
                "len",
                Parameter {
                    value_type: ValueType::Uint8,
                    auto: Some(AutoRole::PacketLength),
                    ..Default::default()
                },
            )])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        assert!(matches!(
            encode_command(&cmd, &HashMap::new()),
            Err(ProtocolError::ParameterInvalid { .. })
        ));
    }

    // ── auto: checksum ──────────────────────────────────────────────────────

    /// The KingSmith WalkingPad frame shape: a header the checksum skips
    /// (`checksum_start` defaults to 1), one caller-owned parameter, and a
    /// trailing checksum byte the encoder computes.
    fn treadmill_cmd(checksum: Parameter) -> Command {
        Command {
            description: "set speed".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0xF7),
                TemplateElement::Byte(0xA2),
                TemplateElement::Byte(0x01),
                TemplateElement::Param("speed".into()),
                TemplateElement::Param("checksum".into()),
                TemplateElement::Byte(0xFD),
            ]),
            parameters: Some(pset([
                ("speed", param(ValueType::Uint8, Some(0), Some(60))),
                ("checksum", checksum),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        }
    }

    fn checksum_param() -> Parameter {
        Parameter {
            value_type: ValueType::Uint8,
            auto: Some(AutoRole::Checksum),
            ..Default::default()
        }
    }

    #[test]
    fn checksum_sums_from_index_one_by_default() {
        // KingSmith set_speed at 30: bytes so far F7 A2 01 1E, sum from
        // index 1 is A2+01+1E = 0xC1.
        let cmd = treadmill_cmd(checksum_param());
        let params = HashMap::from([("speed".into(), 30.0)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            vec![0xF7, 0xA2, 0x01, 0x1E, 0xC1, 0xFD]
        );
    }

    #[test]
    fn checksum_xor_is_applied_after_the_sum() {
        // The UREVO variant of the same protocol XORs the sum with 0x5A.
        // Template 02 {b} {c} {chk} 03 with b=0x53, c=0x0A: sum from index 1
        // is 0x5D, 0x5D ^ 0x5A = 0x07.
        let cmd = Command {
            description: "x".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x02),
                TemplateElement::Param("b".into()),
                TemplateElement::Param("c".into()),
                TemplateElement::Param("chk".into()),
                TemplateElement::Byte(0x03),
            ]),
            parameters: Some(pset([
                ("b", param(ValueType::Uint8, None, None)),
                ("c", param(ValueType::Uint8, None, None)),
                (
                    "chk",
                    Parameter {
                        checksum_xor: Some(0x5A),
                        ..checksum_param()
                    },
                ),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let params = HashMap::from([("b".into(), 0x53 as f64), ("c".into(), 0x0A as f64)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            vec![0x02, 0x53, 0x0A, 0x07, 0x03]
        );
    }

    #[test]
    fn checksum_honors_a_caller_supplied_value() {
        // Like `auto: sequence`, a caller that already knows the checksum
        // (a stateful or passthrough caller) is not forced to recompute it.
        let cmd = treadmill_cmd(checksum_param());
        let params = HashMap::from([("speed".into(), 30.0), ("checksum".into(), 0x99 as f64)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            vec![0xF7, 0xA2, 0x01, 0x1E, 0x99, 0xFD]
        );
    }

    #[test]
    fn checksum_start_beyond_emitted_length_errors() {
        // The checksum comes first in the template but `checksum_start` skips
        // past every byte emitted so far — a spec error that must fail loudly
        // rather than emit a checksum over nothing.
        let cmd = treadmill_cmd(Parameter {
            checksum_start: Some(6),
            ..checksum_param()
        });
        let params = HashMap::from([("speed".into(), 30.0)]);
        match encode_command(&cmd, &params) {
            Err(ProtocolError::ParameterInvalid { name, reason, .. }) => {
                assert_eq!(name, "checksum");
                assert!(reason.contains("checksum_start"), "got: {reason}");
            }
            other => panic!("expected ParameterInvalid, got {other:?}"),
        }
    }

    #[test]
    fn a_checksum_covers_the_patched_packet_length_not_its_placeholder() {
        // The one frame shape that made the ordering visible: an
        // `auto: packet_length` field BEFORE an `auto: checksum`. The length
        // is not known until the packet is built, so it is emitted as a zero
        // placeholder and patched at the end — and a checksum computed inline
        // summed the placeholder. The device sums the real length, so every
        // such frame went out with a checksum that could not verify.
        //
        // Template 02 {len} {b} {chk}: four bytes total, so len = 4. Sum from
        // index 1 is 04 + 53 = 0x57 — 0x53 alone (0x53) is what the old order
        // produced.
        let cmd = Command {
            description: "x".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x02),
                TemplateElement::Param("len".into()),
                TemplateElement::Param("b".into()),
                TemplateElement::Param("chk".into()),
            ]),
            parameters: Some(pset([
                (
                    "len",
                    Parameter {
                        value_type: ValueType::Uint8,
                        auto: Some(AutoRole::PacketLength),
                        ..Default::default()
                    },
                ),
                ("b", param(ValueType::Uint8, None, None)),
                ("chk", checksum_param()),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let params = HashMap::from([("b".into(), 0x53 as f64)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            vec![0x02, 0x04, 0x53, 0x57]
        );
    }

    #[test]
    fn a_checksum_still_ends_at_its_own_position_when_the_frame_is_padded() {
        // The other half of the ordering: `fixed_length` pads AFTER the
        // checksum's slot, and those pad bytes are not part of the span —
        // "up to but not including this parameter's own position" is a
        // statement about the checksum's OFFSET, not about the buffer's end.
        // Govee's frames list their pad bytes in the template for exactly
        // this reason; a spec that leaves them to `fixed_length` must still
        // get the checksum of what precedes the byte.
        let cmd = Command {
            description: "x".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x33),
                TemplateElement::Param("b".into()),
                TemplateElement::Param("chk".into()),
            ]),
            parameters: Some(pset([
                ("b", param(ValueType::Uint8, None, None)),
                ("chk", checksum_param()),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: Some(6),
            protocol_id: None,
            ask_first: None,
        };
        let params = HashMap::from([("b".into(), 0x05 as f64)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            vec![0x33, 0x05, 0x05, 0x00, 0x00, 0x00]
        );
    }

    // ── auto: xor_checksum ──────────────────────────────────────────────────

    /// The Govee 20-byte frame shape: `set_brightness` is `33 04 <val>` then
    /// thirteen zero-padding bytes and a trailing XOR over bytes 0..18, so the
    /// checksum covers the whole frame and says `checksum_start: 0`.
    fn govee_brightness_cmd() -> Command {
        let mut template = vec![
            TemplateElement::Byte(0x33),
            TemplateElement::Byte(0x04),
            TemplateElement::Param("brightness".into()),
        ];
        template.extend(std::iter::repeat_n(TemplateElement::Byte(0x00), 16));
        template.push(TemplateElement::Param("checksum".into()));
        Command {
            description: "set brightness".into(),
            value: None,
            template: Some(template),
            parameters: Some(pset([
                ("brightness", param(ValueType::Uint8, Some(0), Some(255))),
                (
                    "checksum",
                    Parameter {
                        value_type: ValueType::Uint8,
                        auto: Some(AutoRole::XorChecksum),
                        checksum_start: Some(0),
                        ..Default::default()
                    },
                ),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        }
    }

    #[test]
    fn xor_checksum_folds_the_frame_from_checksum_start() {
        // brightness 0x80: 0x33 ^ 0x04 ^ 0x80 = 0xB7, the zero padding being
        // transparent to an XOR fold.
        let out = encode_command(
            &govee_brightness_cmd(),
            &HashMap::from([("brightness".into(), 128.0)]),
        )
        .unwrap();
        assert_eq!(out.len(), 20, "Govee frames are a fixed 20 bytes");
        assert_eq!(out[..3], [0x33, 0x04, 0x80]);
        assert_eq!(out[19], 0xB7);
        assert_eq!(out[..19].iter().fold(0u8, |a, b| a ^ b), out[19]);
    }

    #[test]
    fn xor_checksum_differs_from_the_additive_role() {
        // The reason this is a separate role and not a flag: over the same
        // span the two reductions disagree (0x33+0x04+0x80 = 0xB7 by luck
        // here, so use a frame where they do not).
        let out = encode_command(
            &govee_brightness_cmd(),
            &HashMap::from([("brightness".into(), 0x21 as f64)]),
        )
        .unwrap();
        let xor = 0x33u8 ^ 0x04 ^ 0x21;
        let additive = (0x33u32 + 0x04 + 0x21) as u8;
        assert_ne!(xor, additive, "picked a value where the two agree");
        assert_eq!(out[19], xor);
    }

    #[test]
    fn xor_checksum_honors_a_caller_supplied_value() {
        // Same contract as the additive role: a caller that already knows the
        // byte is not forced to let the encoder recompute it.
        let params = HashMap::from([
            ("brightness".into(), 128.0),
            ("checksum".into(), 0x99 as f64),
        ]);
        let out = encode_command(&govee_brightness_cmd(), &params).unwrap();
        assert_eq!(out[19], 0x99);
    }

    #[test]
    fn xor_checksum_is_not_a_user_control() {
        // The whole point of the review that prompted this role: an auto
        // parameter must never be presented as, or required from, a control.
        let cmd = govee_brightness_cmd();
        let checksum = &cmd.parameters.as_ref().unwrap().params["checksum"];
        assert!(checksum.auto.is_some(), "checksum must carry an auto role");
        assert!(
            encode_command(&cmd, &HashMap::from([("brightness".into(), 10.0)])).is_ok(),
            "brightness alone must be enough to send"
        );
    }

    // ── auto: crc16_modbus ──────────────────────────────────────────────────

    #[test]
    fn crc16_modbus_matches_the_standard_check_vector() {
        // The catalogue check value for CRC-16/MODBUS: "123456789" -> 0x4B37.
        assert_eq!(crc16_modbus(b"123456789"), 0x4B37);
    }

    /// Bluetti's MODBUS-RTU write: `01 06 0B BF 00 <on> <crc lo> <crc hi>`,
    /// the CRC covering the frame from the address byte (`checksum_start: 0`).
    fn bluetti_set_ac_output() -> Command {
        Command {
            description: "AC output on/off".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x01),
                TemplateElement::Byte(0x06),
                TemplateElement::Byte(0x0B),
                TemplateElement::Byte(0xBF),
                TemplateElement::Byte(0x00),
                TemplateElement::Param("on".into()),
                TemplateElement::Param("crc".into()),
            ]),
            parameters: Some(pset([
                ("on", param(ValueType::Uint8, Some(0), Some(1))),
                (
                    "crc",
                    Parameter {
                        value_type: ValueType::Uint16,
                        auto: Some(AutoRole::Crc16Modbus),
                        checksum_start: Some(0),
                        ..Default::default()
                    },
                ),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        }
    }

    #[test]
    fn crc16_modbus_appends_low_byte_first() {
        // MODBUS puts the CRC low byte first, which must fall out of the
        // parameter's default little-endian rather than a special case.
        let out = encode_command(
            &bluetti_set_ac_output(),
            &HashMap::from([("on".into(), 1.0)]),
        )
        .unwrap();
        assert_eq!(out.len(), 8, "MODBUS write frame is 8 bytes");
        assert_eq!(out[..6], [0x01, 0x06, 0x0B, 0xBF, 0x00, 0x01]);
        let expected = crc16_modbus(&out[..6]);
        assert_eq!(
            [out[6], out[7]],
            [(expected & 0xFF) as u8, (expected >> 8) as u8],
            "low byte first"
        );
    }

    #[test]
    fn crc16_modbus_is_not_a_user_control() {
        // The whole point of the role: `on` alone must be enough to send.
        let cmd = bluetti_set_ac_output();
        let crc = &cmd.parameters.as_ref().unwrap().params["crc"];
        assert_eq!(crc.auto, Some(AutoRole::Crc16Modbus));
        assert!(encode_command(&cmd, &HashMap::from([("on".into(), 0.0)])).is_ok());
    }

    #[test]
    fn crc16_modbus_differs_from_the_other_checksum_roles() {
        // Three roles, three answers over the same span — which is why each
        // is a named algorithm rather than a knob on one.
        let span = [0x01u8, 0x06, 0x0B, 0xBF, 0x00, 0x01];
        let crc = crc16_modbus(&span);
        let xor = span.iter().fold(0u8, |a, b| a ^ b);
        let additive = span.iter().fold(0u32, |a, b| a + u32::from(*b)) as u8;
        assert_ne!(crc & 0xFF, u16::from(xor) & 0xFF);
        assert_ne!(crc & 0xFF, u16::from(additive) & 0xFF);
    }

    // ── auto: crc8 ────────────────────────────────────────────────────────────

    #[test]
    fn crc8_smbus_matches_the_standard_check_vector() {
        // The catalogue check value for CRC-8/SMBUS: "123456789" -> 0xF4.
        assert_eq!(crc8_smbus(b"123456789"), 0xF4);
    }

    /// A cat printer's `set_speed`: `51 78 BD 00 01 00 <speed> <crc> FF`, the
    /// CRC over the one payload byte (`checksum_start: 6`), then the trailer.
    fn cat_printer_set_speed() -> Command {
        Command {
            description: "feed speed".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x51),
                TemplateElement::Byte(0x78),
                TemplateElement::Byte(0xBD),
                TemplateElement::Byte(0x00),
                TemplateElement::Byte(0x01),
                TemplateElement::Byte(0x00),
                TemplateElement::Param("speed".into()),
                TemplateElement::Param("crc".into()),
                TemplateElement::Byte(0xFF),
            ]),
            parameters: Some(pset([
                ("speed", param(ValueType::Uint8, Some(0), Some(255))),
                (
                    "crc",
                    Parameter {
                        value_type: ValueType::Uint8,
                        auto: Some(AutoRole::Crc8),
                        checksum_start: Some(6),
                        ..Default::default()
                    },
                ),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        }
    }

    #[test]
    fn crc8_covers_the_payload_and_leaves_the_trailer_alone() {
        // 0x32 -> 0x9E is the pair every cat-printer client sends as its fixed
        // "200 dpi" frame, so the encoder must reproduce it byte for byte.
        let out = encode_command(
            &cat_printer_set_speed(),
            &HashMap::from([("speed".into(), 0x32 as f64)]),
        )
        .unwrap();
        assert_eq!(out, [0x51, 0x78, 0xBD, 0x00, 0x01, 0x00, 0x32, 0x9E, 0xFF]);
    }

    #[test]
    fn crc8_is_not_a_user_control() {
        let cmd = cat_printer_set_speed();
        let crc = &cmd.parameters.as_ref().unwrap().params["crc"];
        assert_eq!(crc.auto, Some(AutoRole::Crc8));
        assert!(
            encode_command(&cmd, &HashMap::from([("speed".into(), 8.0)])).is_ok(),
            "speed alone must be enough to send"
        );
    }

    // ── auto: subtract_checksum ─────────────────────────────────────────────

    #[test]
    fn subtract_checksum_is_the_seed_minus_the_span_sum() {
        // BIO-key TouchLock framing: the whole frame is summed
        // (`checksum_start: 0`) and subtracted from the 0x5A seed. The sum
        // here overflows a byte, so the wrap is exercised too.
        let cmd = Command {
            description: "subtractive frame".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0xAA),
                TemplateElement::Byte(0x55),
                TemplateElement::Param("arg".into()),
                TemplateElement::Param("sum".into()),
            ]),
            parameters: Some(pset([
                ("arg", param(ValueType::Uint8, Some(0), Some(255))),
                (
                    "sum",
                    Parameter {
                        value_type: ValueType::Uint8,
                        auto: Some(AutoRole::SubtractChecksum),
                        checksum_start: Some(0),
                        checksum_xor: Some(0x5A),
                        ..Default::default()
                    },
                ),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let out = encode_command(&cmd, &HashMap::from([("arg".into(), 0x10 as f64)])).unwrap();
        let sum = (0xAAu32 + 0x55 + 0x10) as u8;
        assert_eq!(out[3], 0x5Au8.wrapping_sub(sum));
        // And it is not the additive answer with the seed as a salt, which
        // is the mistake a reader that ignored the role would make.
        assert_ne!(out[3], sum ^ 0x5A);
    }

    /// 12 continuation bytes (all high-bit set) must not overflow the shift —
    /// and must not come back as a number either. More than the ten bytes a
    /// u64 allows is a malformed reply, and saying so beats handing the
    /// caller whatever had accumulated before the guard tripped.
    #[test]
    fn varint_decode_does_not_panic_on_overlong_continuation() {
        let field = FormatField {
            offset: 0,
            length: 12,
            name: "v".into(),
            field_type: ValueType::Varint,
            ..Default::default()
        };
        let error = decode_field(&[0x80; 12], &field).unwrap_err();
        assert!(error.to_string().contains("over-long varint"), "{error:?}");
    }

    fn assert_invalid(result: Result<Vec<u8>, ProtocolError>, want_reason: &str) {
        match result {
            Err(ProtocolError::ParameterInvalid { reason, .. }) => {
                assert!(
                    reason.contains(want_reason),
                    "expected reason containing {want_reason:?}, got {reason:?}"
                );
            }
            other => panic!("expected ParameterInvalid({want_reason:?}), got {other:?}"),
        }
    }

    #[test]
    fn coerce_rejects_nan() {
        let params = HashMap::from([("n".into(), f64::NAN)]);
        assert_invalid(encode_command(&brightness_cmd(), &params), "NaN");
    }

    #[test]
    fn coerce_rejects_positive_infinity() {
        let params = HashMap::from([("n".into(), f64::INFINITY)]);
        assert_invalid(encode_command(&brightness_cmd(), &params), "infinity");
    }

    #[test]
    fn coerce_rejects_negative_infinity() {
        let params = HashMap::from([("n".into(), f64::NEG_INFINITY)]);
        assert_invalid(encode_command(&brightness_cmd(), &params), "infinity");
    }

    #[test]
    fn coerce_rejects_fractional_value() {
        let params = HashMap::from([("n".into(), 1.5)]);
        assert_invalid(encode_command(&brightness_cmd(), &params), "fractional");
    }

    #[test]
    fn coerce_accepts_near_integer_float() {
        // An exact integer can arrive across the FFI with tiny float error;
        // it should round to the intended byte, not be rejected as fractional.
        let params = HashMap::from([("n".into(), 254.9999999997)]);
        assert_eq!(
            encode_command(&brightness_cmd(), &params).unwrap(),
            vec![0x02, 255]
        );
        let params_low = HashMap::from([("n".into(), 0.0000000003)]);
        assert_eq!(
            encode_command(&brightness_cmd(), &params_low).unwrap(),
            vec![0x02, 0]
        );
    }

    #[test]
    fn coerce_rejects_out_of_range_u8_high() {
        let params = HashMap::from([("n".into(), 256.0)]);
        match encode_command(&brightness_cmd(), &params) {
            Err(ProtocolError::ParameterOutOfRange { value, .. }) => {
                assert_eq!(value, 256.0);
            }
            other => panic!("expected ParameterOutOfRange, got {other:?}"),
        }
    }

    #[test]
    fn coerce_rejects_out_of_range_u8_low() {
        let params = HashMap::from([("n".into(), -1.0)]);
        match encode_command(&brightness_cmd(), &params) {
            Err(ProtocolError::ParameterOutOfRange { value, .. }) => {
                assert_eq!(value, -1.0);
            }
            other => panic!("expected ParameterOutOfRange, got {other:?}"),
        }
    }

    #[test]
    fn coerce_accepts_exact_u8_bounds() {
        let params_lo = HashMap::from([("n".into(), 0.0)]);
        assert_eq!(
            encode_command(&brightness_cmd(), &params_lo).unwrap(),
            vec![0x02, 0]
        );
        let params_hi = HashMap::from([("n".into(), 255.0)]);
        assert_eq!(
            encode_command(&brightness_cmd(), &params_hi).unwrap(),
            vec![0x02, 255]
        );
    }

    #[test]
    fn coerce_accepts_exact_i8_bounds() {
        let cmd = Command {
            description: "set".into(),
            value: None,
            template: Some(vec![TemplateElement::Param("n".into())]),
            parameters: Some(pset([("n", param(ValueType::Int8, None, None))])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let lo = HashMap::from([("n".into(), -128.0)]);
        assert_eq!(encode_command(&cmd, &lo).unwrap(), vec![0x80]);
        let hi = HashMap::from([("n".into(), 127.0)]);
        assert_eq!(encode_command(&cmd, &hi).unwrap(), vec![0x7F]);
    }

    #[test]
    fn encode_int32_param_little_endian() {
        // M1: int32 must be encodable, not just decodable. -2 → 0xFE_FF_FF_FF LE.
        let cmd = Command {
            description: "set".into(),
            value: None,
            template: Some(vec![TemplateElement::Param("n".into())]),
            parameters: Some(pset([("n", param(ValueType::Int32, None, None))])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let params = HashMap::from([("n".into(), -2.0)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            vec![0xFE, 0xFF, 0xFF, 0xFF]
        );
        // A large positive admore setting value (2000) round-trips too.
        let params = HashMap::from([("n".into(), 2000.0)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            2000i32.to_le_bytes().to_vec()
        );
    }

    #[test]
    fn encode_uint32_param_little_endian() {
        let cmd = Command {
            description: "set".into(),
            value: None,
            template: Some(vec![TemplateElement::Param("n".into())]),
            parameters: Some(pset([("n", param(ValueType::Uint32, None, None))])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        let params = HashMap::from([("n".into(), 4_000_000_000.0)]);
        assert_eq!(
            encode_command(&cmd, &params).unwrap(),
            4_000_000_000u32.to_le_bytes().to_vec()
        );
    }

    #[test]
    fn coerce_accepts_exact_i32_bounds() {
        assert_eq!(
            coerce_param(i32::MIN as f64, &ValueType::Int32, "n").unwrap(),
            TypedParam::I32(i32::MIN)
        );
        assert_eq!(
            coerce_param(i32::MAX as f64, &ValueType::Int32, "n").unwrap(),
            TypedParam::I32(i32::MAX)
        );
        // Just outside i32 range is rejected.
        assert!(matches!(
            coerce_param(i32::MAX as f64 + 1.0, &ValueType::Int32, "n"),
            Err(ProtocolError::ParameterOutOfRange { .. })
        ));
    }

    #[test]
    fn coerce_accepts_exact_u32_bounds() {
        assert_eq!(
            coerce_param(0.0, &ValueType::Uint32, "n").unwrap(),
            TypedParam::U32(0)
        );
        assert_eq!(
            coerce_param(u32::MAX as f64, &ValueType::Uint32, "n").unwrap(),
            TypedParam::U32(u32::MAX)
        );
        assert!(matches!(
            coerce_param(-1.0, &ValueType::Uint32, "n"),
            Err(ProtocolError::ParameterOutOfRange { .. })
        ));
    }

    #[test]
    fn decode_uint32_le() {
        let field = FormatField {
            offset: 0,
            length: 4,
            name: "value".into(),
            field_type: ValueType::Uint32,
            ..Default::default()
        };
        // 0xFFFFFFFF LE = 4294967295
        assert_eq!(
            decode_field(&[0xFF, 0xFF, 0xFF, 0xFF], &field).unwrap(),
            DecodedValue::Uint(4_294_967_295)
        );
    }

    #[test]
    fn fixed_value_command_skips_parameter_validation() {
        // Regression: fixed commands have no template and no params. They
        // should encode unchanged regardless of what's in the params map.
        let cmd = Command {
            description: "power on".into(),
            value: Some(vec![0x01, 0x01]),
            template: None,
            parameters: None,
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        };
        // Even pathological parameter values should be ignored.
        let params = HashMap::from([("nonsense".into(), f64::NAN)]);
        let bytes = encode_command(&cmd, &params).unwrap();
        assert_eq!(bytes, vec![0x01, 0x01]);
    }

    // ── encoder error paths (M4) ────────────────────────────────────────────

    /// A command with only a description — every optional field `None`.
    /// Tests mutate exactly the field under test.
    fn bare_cmd() -> Command {
        Command {
            description: "test".into(),
            value: None,
            template: None,
            parameters: None,
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        }
    }

    #[test]
    fn encode_unsupported_encoding_error_names_the_kind() {
        // Table: how the command opts out of raw bytes → the kind the error
        // must carry. Precedence mirrors `unsupported_encoding_kind`:
        // a declared `encoding` wins over `setting_id`, which wins over
        // a bare `payload`.
        let cases: Vec<(&str, Command, &str)> = vec![
            (
                "encoding: json",
                {
                    let mut c = bare_cmd();
                    c.encoding = Some("json".into());
                    c
                },
                "json",
            ),
            (
                "setting_id only",
                {
                    let mut c = bare_cmd();
                    c.setting_id = Some("LOS_TAIL_LIGHT_BRIGHTNESS".into());
                    c
                },
                "protobuf setting_id",
            ),
            (
                "payload only",
                {
                    let mut c = bare_cmd();
                    c.payload = Some(serde_yaml::Value::Null);
                    c
                },
                "structured payload",
            ),
        ];
        for (label, cmd, want_kind) in cases {
            let err = encode_command(&cmd, &HashMap::new())
                .expect_err("commands without value/template must not encode");
            match &err {
                ProtocolError::UnsupportedCommandEncoding(kind) => {
                    assert_eq!(kind, want_kind, "{label}: wrong kind");
                }
                other => panic!("{label}: expected UnsupportedCommandEncoding, got {other:?}"),
            }
            // The whole point of carrying the kind: the rendered message
            // names the encoding the command wanted.
            assert!(
                err.to_string().contains(want_kind),
                "{label}: message should name '{want_kind}', got: {err}"
            );
        }
    }

    #[test]
    fn encode_command_with_neither_value_nor_template_is_refused_up_front() {
        // Reported by the same predicate the UI enables Send on, so a
        // command with nothing to send is listed as unsupported rather than
        // enabled and then failing every press with EmptyCommand.
        assert!(unsupported_encoding_kind(&bare_cmd()).is_some());
        match encode_command(&bare_cmd(), &HashMap::new()) {
            Err(ProtocolError::UnsupportedCommandEncoding(kind)) => {
                assert!(kind.contains("nothing to send"), "got kind {kind}")
            }
            other => panic!("expected UnsupportedCommandEncoding, got {other:?}"),
        }
    }

    /// govee's fixed-command envelope: `encoding: bytes` + `payload.bytes` is
    /// the same information as `value:`, and must encode identically.
    #[test]
    fn encode_payload_bytes_command_returns_fixed_bytes() {
        let mut cmd = bare_cmd();
        cmd.encoding = Some("bytes".into());
        cmd.payload = Some(serde_yaml::from_str("{bytes: [51, 1, 255, 205]}").unwrap());

        assert_eq!(
            unsupported_encoding_kind(&cmd),
            None,
            "a well-formed payload.bytes command is encodable"
        );
        assert_eq!(
            encode_command(&cmd, &HashMap::new()).unwrap(),
            vec![51, 1, 255, 205]
        );
    }

    /// A malformed `payload.bytes` must stay unsupported, not send a
    /// truncated or reinterpreted write. Table over the ways it goes wrong:
    /// no payload at all (obd2's `encoding: bytes` commands), a payload
    /// without `bytes`, an empty list, and entries outside 0..=255.
    #[test]
    fn malformed_payload_bytes_stays_unsupported() {
        let cases: Vec<(&str, Option<&str>)> = vec![
            ("no payload", None),
            ("payload without bytes key", Some("{ascii: ATZ}")),
            ("empty bytes list", Some("{bytes: []}")),
            ("byte out of range", Some("{bytes: [51, 300]}")),
            ("non-integer byte", Some("{bytes: [51, hi]}")),
        ];
        for (label, payload) in cases {
            let mut cmd = bare_cmd();
            cmd.encoding = Some("bytes".into());
            cmd.payload = payload.map(|p| serde_yaml::from_str(p).unwrap());
            assert_eq!(
                unsupported_encoding_kind(&cmd).as_deref(),
                Some("bytes"),
                "{label}: must stay unsupported"
            );
            match encode_command(&cmd, &HashMap::new()) {
                Err(ProtocolError::UnsupportedCommandEncoding(kind)) => {
                    assert_eq!(kind, "bytes", "{label}");
                }
                other => panic!("{label}: expected UnsupportedCommandEncoding, got {other:?}"),
            }
        }
    }

    /// elk-bledom's template shape: protocol bytes (`seq`, `flag`) carry
    /// spec-declared defaults, so a caller owning only `brightness` can send.
    fn defaulted_cmd() -> Command {
        Command {
            description: "brightness with defaulted protocol bytes".into(),
            value: None,
            template: Some(vec![
                TemplateElement::Byte(0x7E),
                TemplateElement::Param("seq".into()),
                TemplateElement::Param("brightness".into()),
                TemplateElement::Param("flag".into()),
                TemplateElement::Byte(0xEF),
            ]),
            parameters: Some(pset([
                ("seq", {
                    let mut p = param(ValueType::Uint8, None, None);
                    p.default = Some(0.0);
                    p
                }),
                ("brightness", param(ValueType::Uint8, Some(0), Some(100))),
                ("flag", {
                    let mut p = param(ValueType::Uint8, None, None);
                    p.default = Some(16.0);
                    p
                }),
            ])),
            setting_id: None,
            encoding: None,
            payload: None,
            locate: None,
            advanced: false,
            advanced_reason: None,
            fixed_length: None,
            protocol_id: None,
            ask_first: None,
        }
    }

    #[test]
    fn encode_template_fills_missing_params_from_declared_defaults() {
        let params = HashMap::from([("brightness".to_string(), 42.0)]);
        assert_eq!(
            encode_command(&defaulted_cmd(), &params).unwrap(),
            vec![0x7E, 0x00, 42, 16, 0xEF]
        );
    }

    #[test]
    fn encode_caller_value_overrides_declared_default() {
        let params = HashMap::from([("brightness".to_string(), 42.0), ("flag".to_string(), 1.0)]);
        assert_eq!(
            encode_command(&defaulted_cmd(), &params).unwrap(),
            vec![0x7E, 0x00, 42, 1, 0xEF]
        );
    }

    #[test]
    fn encode_undefaulted_missing_param_still_errors() {
        // `brightness` has no default, so omitting it keeps failing loudly —
        // defaults must not paper over genuinely missing input.
        let params = HashMap::from([("flag".to_string(), 1.0)]);
        match encode_command(&defaulted_cmd(), &params) {
            Err(ProtocolError::ParameterMissing(name)) => assert_eq!(name, "brightness"),
            other => panic!("expected ParameterMissing, got {other:?}"),
        }
    }

    #[test]
    fn encode_missing_parameter_returns_parameter_missing() {
        // brightness_cmd's template references "n"; supply nothing.
        match encode_command(&brightness_cmd(), &HashMap::new()) {
            Err(ProtocolError::ParameterMissing(name)) => assert_eq!(name, "n"),
            other => panic!("expected ParameterMissing, got {other:?}"),
        }
    }

    #[test]
    fn encode_string_typed_parameter_is_unsupported() {
        // A `string` template parameter parses (it is only bounds that are
        // rejected on non-numeric types) but has no integer representation,
        // so encoding must fail with the offending type named.
        let mut cmd = bare_cmd();
        cmd.template = Some(vec![TemplateElement::Param("s".into())]);
        cmd.parameters = Some(pset([("s", param(ValueType::String, None, None))]));
        let params = HashMap::from([("s".into(), 1.0)]);
        match encode_command(&cmd, &params) {
            Err(ProtocolError::UnsupportedParameterType { ty }) => {
                assert_eq!(ty, ValueType::String);
            }
            other => panic!("expected UnsupportedParameterType, got {other:?}"),
        }
    }

    #[test]
    fn a_stored_credential_fills_a_bytes_parameter() {
        let stored = || {
            let mut p = param(ValueType::Bytes, None, None);
            p.source = Some("credential:unlock_password".into());
            p.min_length = Some(2);
            p.max_length = Some(2);
            p
        };
        let mut sum = param(ValueType::Uint8, None, None);
        sum.auto = Some(AutoRole::SubtractChecksum);
        sum.checksum_start = Some(0);
        sum.checksum_xor = Some(0x5A);
        let mut cmd = bare_cmd();
        cmd.template = Some(vec![
            TemplateElement::Byte(0x01),
            TemplateElement::Param("old".into()),
            TemplateElement::Param("new".into()),
            TemplateElement::Param("sum".into()),
        ]);
        cmd.parameters = Some(pset([("old", stored()), ("new", stored()), ("sum", sum)]));
        assert_eq!(unsupported_parameter_kind(&cmd), None);

        let send = |held: &[(&str, &[u8])]| {
            let held = held
                .iter()
                .map(|(k, v)| (k.to_string(), v.to_vec()))
                .collect();
            encode_command_with_bytes(&cmd, &HashMap::new(), &held)
        };
        // 0x5A - (0x01 + 0x10 + 0x20 + 0x10 + 0x20) = 0xF9, mod 256.
        assert_eq!(
            send(&[("unlock_password", &[0x10, 0x20])]).unwrap(),
            [0x01, 0x10, 0x20, 0x10, 0x20, 0xF9]
        );
        // The error names what to ask for, not the parameter.
        assert!(matches!(
            send(&[]),
            Err(ProtocolError::ParameterMissing(name)) if name == "unlock_password"
        ));
        for wrong in [&[0x10][..], &[0x10, 0x20, 0x30][..]] {
            assert!(matches!(
                send(&[("unlock_password", wrong)]),
                Err(ProtocolError::ParameterInvalid { .. })
            ));
        }

        // Bytes nobody stored still have no way in.
        let mut typed = stored();
        typed.source = None;
        cmd.parameters
            .as_mut()
            .unwrap()
            .params
            .insert("old".into(), typed);
        assert!(unsupported_parameter_kind(&cmd).is_some());
    }

    #[test]
    fn a_text_parameter_with_a_unit_is_a_whole_number_in_digits() {
        let mut cmd = bare_cmd();
        cmd.template = Some(vec![
            TemplateElement::Param("minutes".into()),
            TemplateElement::Byte(13),
        ]);
        let mut minutes = param(ValueType::String, None, None);
        minutes.unit = Some("min".into());
        cmd.parameters = Some(pset([("minutes", minutes)]));
        assert_eq!(unsupported_parameter_kind(&cmd), None);
        let send = |n: f64| encode_command(&cmd, &HashMap::from([("minutes".into(), n)]));
        assert_eq!(send(90.0).unwrap(), b"90\r");
        assert_eq!(send(0.0).unwrap(), b"0\r");
        for refused in [1.5, -1.0, f64::NAN, f64::INFINITY] {
            assert!(send(refused).is_err(), "{refused}");
        }
    }

    // ── bool parameters (M2) ────────────────────────────────────────────────

    fn bool_cmd() -> Command {
        let mut cmd = bare_cmd();
        cmd.template = Some(vec![
            TemplateElement::Byte(0x0A),
            TemplateElement::Param("on".into()),
        ]);
        cmd.parameters = Some(pset([("on", param(ValueType::Bool, None, None))]));
        cmd
    }

    #[test]
    fn encode_bool_parameter_as_single_byte() {
        // M2: `type: bool` passes parse-time validation (integer_range is
        // (0, 1)), so the encoder must accept it too — one byte, 0 or 1.
        for (input, want) in [(0.0, 0u8), (1.0, 1u8)] {
            let params = HashMap::from([("on".into(), input)]);
            assert_eq!(
                encode_command(&bool_cmd(), &params).unwrap(),
                vec![0x0A, want],
                "bool {input} should encode as byte {want}"
            );
        }
    }

    #[test]
    fn encode_bool_parameter_rejects_out_of_range() {
        let params = HashMap::from([("on".into(), 2.0)]);
        match encode_command(&bool_cmd(), &params) {
            Err(ProtocolError::ParameterOutOfRange {
                value, min, max, ..
            }) => {
                assert_eq!(value, 2.0);
                assert_eq!(min, 0.0);
                assert_eq!(max, 1.0);
            }
            other => panic!("expected ParameterOutOfRange, got {other:?}"),
        }
    }

    #[test]
    fn decode_fixed_type_shorter_than_width_errors_instead_of_panicking() {
        // The parser rejects `uint16` with length 1 at load time, but
        // `decode_field` is `pub` — a hand-constructed field must produce an
        // error, not an out-of-bounds panic on `slice[1]`.
        let field = FormatField {
            offset: 0,
            length: 1,
            name: "bad".into(),
            field_type: ValueType::Uint16,
            ..Default::default()
        };
        // The buffer is plenty long; the *declared field* is what's too
        // short, so needed/got are slice-relative.
        match decode_field(&[0xAA, 0xBB, 0xCC, 0xDD], &field) {
            Err(ProtocolError::BufferTooShort { needed, got }) => {
                assert_eq!(needed, 2);
                assert_eq!(got, 1);
            }
            other => panic!("expected BufferTooShort, got {other:?}"),
        }
    }

    #[test]
    fn encode_scalar_honors_declared_byte_order() {
        // A direct-write setpoint must take the byte order the field
        // declares — the decode side already honors it, and a field that
        // reads correctly but writes byte-swapped would set 0x012C (300)
        // as 0x2C01 (11265).
        let le = encode_scalar(300.0, &ValueType::Uint16, "target", false).unwrap();
        assert_eq!(le, vec![0x2C, 0x01]);
        let be = encode_scalar(300.0, &ValueType::Uint16, "target", true).unwrap();
        assert_eq!(be, vec![0x01, 0x2C]);
    }

    #[test]
    fn float32_decodes_and_encodes_fractional_values_in_both_orders() {
        let field = |endianness| FormatField {
            offset: 0,
            length: 4,
            name: "speed".into(),
            field_type: ValueType::Float32,
            endianness,
            ..Default::default()
        };
        for (bytes, endianness) in [
            (&[0xB0, 0x1C, 0x14, 0x3E][..], None),
            (&[0x3E, 0x14, 0x1C, 0xB0][..], Some("big".into())),
        ] {
            let DecodedValue::Float(value) = decode_field(bytes, &field(endianness)).unwrap()
            else {
                panic!("expected float32");
            };
            assert!((value - 0.1446).abs() < 0.00005, "{value}");
        }
        assert_eq!(
            encode_scalar(0.5, &ValueType::Float32, "speed", false).unwrap(),
            vec![0x00, 0x00, 0x00, 0x3F]
        );
        assert_eq!(
            encode_scalar(-1.5, &ValueType::Float32, "angle", true).unwrap(),
            vec![0xBF, 0xC0, 0x00, 0x00]
        );
        assert!(encode_scalar(f64::MAX, &ValueType::Float32, "speed", false).is_err());
    }
}
