// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Image-frame encoder for iDotMatrix BLE pixel displays — the framed
//! CRC32 upload protocol behind `protocol_handler: "idotmatrix_image"`
//! (`vendor/protocol-specs/device-specs/devices/idotmatrix.yaml`).
//!
//! THE WIRE FORMAT (spec `device.notes`, hardware-verified on 0xFA02 per the
//! spec's evidence list — 8none1 btsnoop captures, derkalle4's library, the
//! Homey client — and byte-for-byte confirmed in the vendor app):
//!
//! The device accepts an encoded image FILE — every hardware-verified client
//! uploads a PNG (static) or GIF (animated) and the device decodes it; there
//! is no raw-pixel wire format. The file is cut into payload chunks (4096
//! bytes each), and every chunk is prefixed with a 16-byte header:
//!
//! ```text
//!   [0-1]   this framed packet's total length (payload + 16), uint16 LE
//!   [2]     command type: 1=GIF, 2=Image, 3=Text, 6=Phrase
//!   [3]     sub-type: 0x00 in framed uploads
//!   [4]     chunk flag: 0x00=first, 0x02=continuation
//!   [5-8]   total data (file) length, uint32 LE
//!   [9-12]  CRC32 of the ENTIRE file (java.util.zip.CRC32 = ISO-HDLC), LE
//!   [13-14] display seconds, uint16 LE (0 for a plain upload)
//!   [15]    material type (12 = 0x0C for a plain upload)
//!   [16+]   payload
//! ```
//!
//! Bytes [0-1] are LITTLE-endian (spec: 8none1's "de 0c" decodes 0x0cde =
//! 3294; on full chunks the 4096+16 = 0x1010 value is byte-palindromic, which
//! masked the endianness until a short final chunk exposed it). The framed
//! packets are then written to the 0xFA02 Write Data characteristic as plain
//! BLE-write-sized slices (509 bytes at a negotiated MTU, 18 otherwise — the
//! caller's `max_payload_per_write` decides).
//!
//! SPEC-DRIVEN: the DIY-mode opener's bytes come from the spec's
//! `enter_diy_mode` command template, the upload characteristic is resolved
//! as the writable characteristic DECLARING that command (the spec documents
//! the app routing every command through it), and the chunk ceiling honours a
//! `framing.max_chunk_size` on that characteristic when one is declared.
//! This module carries only the algorithms YAML cannot express: PNG assembly
//! and the CRC32.
//!
//! A still is a PNG under command type 2 ([`encode_framed_upload`]). An
//! animation is one GIF under command type 1, which the panel then loops by
//! itself ([`encode_animation`]). The panel answers each GIF chunk on 0xFA03,
//! `05 00 01 00 <status>`: 1 is "next chunk", 3 is "finished", 0 and 2 are
//! refusals.

use super::image_upload::{
    check_payload, declared_max_chunk_size, image_feature, is_writable, validate_rgb_canvas,
};
use super::{EncodedFrame, EncodedWrite, ReplyWait};
use crate::codec::types::encode_command;
use crate::error::ProtocolError;
use crate::spec::types::{Characteristic, CharacteristicProperty, DeviceSpec};
use std::collections::HashMap;

/// `protocol_handler` name this module implements (see the device spec's
/// top-level `protocol_handler` key).
pub const HANDLER_NAME: &str = "idotmatrix_image";

/// Framed-upload command type for an animated GIF (spec: "1=GIF").
const CMD_TYPE_GIF: u8 = 0x01;
/// Framed-upload command type for a static image (spec: "2=Image").
const CMD_TYPE_IMAGE: u8 = 0x02;
/// Framed-upload sub-type (spec: "always 0x00 in framed uploads").
const SUB_TYPE_FRAMED: u8 = 0x00;
/// Chunk flags (spec: "0=first, 2=continuation").
const CHUNK_FIRST: u8 = 0x00;
const CHUNK_CONTINUATION: u8 = 0x02;
const FRAME_HEADER_LEN: usize = 16;

/// Command that opens the DIY image canvas before the first frame, resolved
/// from the spec's command templates (jadx evidence in the spec: the app's
/// DIY flow, `BleProtocolN.java:138-140`). Sent with `mode: 1` (enable).
const SESSION_OPEN_DEFAULT: &str = "enter_diy_mode";

/// Payload bytes per framed chunk when the upload characteristic declares no
/// `framing.max_chunk_size` (the vendored 0xFA02 declares 4096; this is
/// only the fallback for a spec that does not).
const DEFAULT_CHUNK_PAYLOAD: usize = 4096;

/// The spec command whose `parameters` carry the header's trailing defaults.
const UPLOAD_IMAGE_CHUNK: &str = "upload_image_chunk";
/// Fallbacks for header bytes [13-14] and [15] when the upload
/// characteristic declares no `upload_image_chunk` defaults. The vendored
/// spec states them: display_seconds 0 and material_type 12 (0x0C, "a plain
/// upload"; 8none1's app captures show `00 00 0c`). A 0 material type is
/// outside the declared 12..=13 range and is never what the vendor app
/// sends, so it is not a neutral value.
const DISPLAY_SECONDS_FALLBACK: u16 = 0;
const MATERIAL_TYPE_PLAIN: u8 = 0x0C;

/// The GIF counterpart, and what its header carries when the spec declares no
/// defaults: `05 00 0d` in the public capture.
const UPLOAD_GIF_CHUNK: &str = "upload_gif_chunk";
const GIF_DISPLAY_SECONDS: u16 = 5;
const GIF_MATERIAL_TYPE: u8 = 0x0D;

/// Statuses of a chunk's answer.
const STATUS_INVALID: u8 = 0;
const STATUS_NEXT: u8 = 1;
const STATUS_ERROR: u8 = 2;
const STATUS_FINISHED: u8 = 3;
/// The spec's pacing for image and GIF writes.
const GIF_WRITE_DELAY_MS: u32 = 20;
const ACK_TIMEOUT_MS: u32 = 8_000;

/// Encode one RGB888 frame as a complete framed static-image upload.
///
/// Frame 0 opens the DIY canvas first (the spec's `enter_diy_mode` template,
/// `mode: 1`); later frames re-upload the image only. Every write targets the
/// characteristic that declares the opener — the 0xFA02 Write Data channel on
/// the vendored spec.
pub fn encode_framed_upload(
    spec: &DeviceSpec,
    rgb: &[u8],
    width: u32,
    height: u32,
    frame_index: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    validate_rgb_canvas(spec, rgb, width, height)?;
    check_payload(max_payload_per_write)?;

    let upload_char = resolve_upload_characteristic(spec)?;
    let mut writes = Vec::new();
    let mut packets: u32 = 0;

    if frame_index == 0 {
        // An absent `session_open` falls back to the DIY opener this handler
        // always needed; an EMPTY declared list is a statement ("no
        // preamble") and is honoured as one — same contract as the generic
        // pipeline.
        let feature = image_feature(spec);
        let declared = feature.and_then(|f| f.session_open.as_ref());
        let openers: Vec<&str> = match declared {
            Some(names) => names.iter().map(String::as_str).collect(),
            None => vec![SESSION_OPEN_DEFAULT],
        };
        if !openers.is_empty() {
            let commands =
                upload_char
                    .commands
                    .as_ref()
                    .ok_or_else(|| ProtocolError::NoCommands {
                        uuid: upload_char.uuid.clone(),
                    })?;
            // `mode: 1` enables the DIY canvas; a declared opener that does
            // not reference {mode} simply ignores the entry.
            let params = HashMap::from([("mode".to_string(), 1.0)]);
            for name in openers {
                let command = commands
                    .get(name)
                    .ok_or_else(|| ProtocolError::CommandNotFound {
                        uuid: upload_char.uuid.clone(),
                        command: name.to_string(),
                    })?;
                let bytes = encode_command(command, &params)?;
                push_packet(&mut writes, &upload_char.uuid, bytes, max_payload_per_write);
                packets += 1;
            }
        }
    }

    // The image file the device decodes.
    let png = encode_png(rgb, width, height);
    // The header's trailing fields come from the spec's own
    // upload_image_chunk defaults, so a spec correction reaches the wire.
    let header = FileHeader {
        command_type: CMD_TYPE_IMAGE,
        display_seconds: header_default(upload_char, UPLOAD_IMAGE_CHUNK, "display_seconds")
            .unwrap_or(DISPLAY_SECONDS_FALLBACK),
        material_type: header_default(upload_char, UPLOAD_IMAGE_CHUNK, "material_type")
            .unwrap_or(MATERIAL_TYPE_PLAIN),
    };
    for packet in framed_file(upload_char, &header, &png)? {
        push_packet(
            &mut writes,
            &upload_char.uuid,
            packet,
            max_payload_per_write,
        );
        packets += 1;
    }

    Ok(EncodedFrame {
        writes,
        packets,
        ..Default::default()
    })
}

/// [`super::AnimationEncoder`]: a GIF the panel stores and loops by itself.
pub fn encode_animation(
    spec: &DeviceSpec,
    frames: &[&[u8]],
    width: u32,
    height: u32,
    delay_ms: u32,
    max_payload_per_write: usize,
) -> Result<EncodedFrame, ProtocolError> {
    if frames.is_empty() {
        return Err(ProtocolError::ImageDimensionsInvalid {
            reason: "an animation needs at least one frame".to_string(),
        });
    }
    for rgb in frames {
        validate_rgb_canvas(spec, rgb, width, height)?;
    }
    check_payload(max_payload_per_write)?;
    let upload_char = resolve_upload_characteristic(spec)?;
    let notify = resolve_ack_characteristic(spec, upload_char)?;
    let gif = super::popled::encode_animated_gif(frames, width, height, delay_ms)?;
    let header = FileHeader {
        command_type: CMD_TYPE_GIF,
        display_seconds: header_default(upload_char, UPLOAD_GIF_CHUNK, "display_seconds")
            .unwrap_or(GIF_DISPLAY_SECONDS),
        material_type: header_default(upload_char, UPLOAD_GIF_CHUNK, "material_type")
            .unwrap_or(GIF_MATERIAL_TYPE),
    };
    let packets = framed_file(upload_char, &header, &gif)?;

    let mut plan = EncodedFrame {
        packets: packets.len() as u32,
        inter_write_delay_ms: GIF_WRITE_DELAY_MS,
        finished_reply: Some(gif_ack(STATUS_FINISHED)),
        ..Default::default()
    };
    let last = packets.len() - 1;
    for (i, packet) in packets.into_iter().enumerate() {
        push_packet(
            &mut plan.writes,
            &upload_char.uuid,
            packet,
            max_payload_per_write,
        );
        plan.reply_waits.push(ReplyWait {
            after_write: plan.writes.len() - 1,
            characteristic_uuid: notify.uuid.clone(),
            expect_prefix: gif_ack(if i == last {
                STATUS_FINISHED
            } else {
                STATUS_NEXT
            }),
            must_carry: None,
            error_prefixes: vec![gif_ack(STATUS_INVALID), gif_ack(STATUS_ERROR)],
            timeout_ms: ACK_TIMEOUT_MS,
        });
    }
    Ok(plan)
}

/// The panel's answer to a GIF chunk.
fn gif_ack(status: u8) -> Vec<u8> {
    vec![0x05, 0x00, CMD_TYPE_GIF, SUB_TYPE_FRAMED, status]
}

/// The notify characteristic beside the upload one.
fn resolve_ack_characteristic<'a>(
    spec: &'a DeviceSpec,
    upload: &Characteristic,
) -> Result<&'a Characteristic, ProtocolError> {
    spec.services
        .iter()
        .filter(|s| {
            s.characteristics
                .iter()
                .any(|c| c.uuid.eq_ignore_ascii_case(&upload.uuid))
        })
        .flat_map(|s| &s.characteristics)
        .find(|c| c.properties.contains(&CharacteristicProperty::Notify))
        .ok_or_else(|| ProtocolError::ImageUploadUnsupported {
            reason: "spec has no notify characteristic beside the upload one, where the panel \
                     answers each part of an animation"
                .to_string(),
        })
}

/// What a file's chunk headers say beyond its length and checksum.
struct FileHeader {
    command_type: u8,
    display_seconds: u16,
    material_type: u8,
}

/// `file` as the framed packets that carry it.
fn framed_file(
    upload_char: &Characteristic,
    header: &FileHeader,
    file: &[u8],
) -> Result<Vec<Vec<u8>>, ProtocolError> {
    // Whole-file facts every chunk header repeats.
    let total_len =
        u32::try_from(file.len()).map_err(|_| ProtocolError::ImageDimensionsInvalid {
            reason: "the picture is too large for the panel's length field".to_string(),
        })?;
    let crc = crc32_ieee(file);
    // Chunk ceiling: the upload characteristic's own declaration when it
    // makes one, the protocol's documented 4096 otherwise. The u16 packet
    // length field bounds it either way.
    let chunk_payload = declared_max_chunk_size(upload_char)
        .unwrap_or(DEFAULT_CHUNK_PAYLOAD)
        .min(u16::MAX as usize - FRAME_HEADER_LEN);
    Ok(file
        .chunks(chunk_payload)
        .enumerate()
        .map(|(i, chunk)| {
            let mut packet = Vec::with_capacity(FRAME_HEADER_LEN + chunk.len());
            packet.extend_from_slice(&((chunk.len() + FRAME_HEADER_LEN) as u16).to_le_bytes());
            packet.push(header.command_type);
            packet.push(SUB_TYPE_FRAMED);
            packet.push(if i == 0 {
                CHUNK_FIRST
            } else {
                CHUNK_CONTINUATION
            });
            packet.extend_from_slice(&total_len.to_le_bytes());
            packet.extend_from_slice(&crc.to_le_bytes());
            packet.extend_from_slice(&header.display_seconds.to_le_bytes());
            packet.push(header.material_type);
            packet.extend_from_slice(chunk);
            packet
        })
        .collect())
}

/// The characteristic the upload runs over: the writable characteristic that
/// declares the DIY opener this flow sends. On the vendored spec that is the
/// 0xFA02 Write Data characteristic — the one the spec documents every
/// command routing through — and never the app-proven-unused 0xFEE9 pair.
fn resolve_upload_characteristic(spec: &DeviceSpec) -> Result<&Characteristic, ProtocolError> {
    spec.services
        .iter()
        .flat_map(|s| &s.characteristics)
        .filter(|c| is_writable(c))
        .find(|c| {
            c.commands
                .as_ref()
                .is_some_and(|m| m.contains_key(SESSION_OPEN_DEFAULT))
        })
        .ok_or_else(|| ProtocolError::ImageUploadUnsupported {
            reason: format!(
                "spec has no writable characteristic declaring '{SESSION_OPEN_DEFAULT}', \
                 which anchors the framed upload channel"
            ),
        })
}

/// The declared `default` of one parameter of `command` on the upload
/// characteristic, when it is a whole number that fits the header field.
/// `None` (the caller's fallback applies) when the command, the parameter or
/// a usable default is absent — a default that does not fit is a spec error
/// that must not be truncated onto the wire.
fn header_default<T: TryFrom<i64>>(
    upload_char: &Characteristic,
    command: &str,
    param: &str,
) -> Option<T> {
    let default = upload_char
        .commands
        .as_ref()?
        .get(command)?
        .parameters
        .as_ref()?
        .params
        .get(param)?
        .default?;
    if default.fract() != 0.0 {
        return None;
    }
    T::try_from(default as i64).ok()
}

/// One logical packet, split into BLE-write-sized slices in order. The
/// protocol has no per-write framing — the characteristic is a byte stream —
/// so slicing at the write budget reproduces exactly what the documented
/// clients send (509-byte chunks at a negotiated MTU, 18 otherwise).
fn push_packet(
    writes: &mut Vec<EncodedWrite>,
    uuid: &str,
    packet: Vec<u8>,
    max_payload_per_write: usize,
) {
    for part in packet.chunks(max_payload_per_write) {
        writes.push(EncodedWrite {
            characteristic_uuid: uuid.to_string(),
            bytes: part.to_vec(),
        });
    }
}

// ── PNG assembly ─────────────────────────────────────────────────────────────
//
// A minimal, deterministic PNG writer: 8-bit truecolor, filter 0 on every
// row, and STORED (uncompressed) deflate blocks inside the zlib stream. A
// stored-block PNG is a fully conformant PNG — the device runs a real
// decoder — and determinism is what makes golden-byte tests possible. At the
// panel's 64x64 ceiling the file is ~12 KiB, so compression buys nothing
// worth a dependency.

/// Deterministic PNG encoding of a row-major RGB888 canvas.
fn encode_png(rgb: &[u8], width: u32, height: u32) -> Vec<u8> {
    let mut png = Vec::with_capacity(rgb.len() + rgb.len() / 32 + 128);
    // Signature.
    png.extend_from_slice(&[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A]);

    // IHDR: dimensions, bit depth 8, color type 2 (truecolor), default
    // compression/filter, no interlace.
    let mut ihdr = Vec::with_capacity(13);
    ihdr.extend_from_slice(&width.to_be_bytes());
    ihdr.extend_from_slice(&height.to_be_bytes());
    ihdr.extend_from_slice(&[8, 2, 0, 0, 0]);
    push_png_chunk(&mut png, b"IHDR", &ihdr);

    // Raw scanline data: each row prefixed by filter byte 0 (None).
    let row_len = width as usize * 3;
    let mut raw = Vec::with_capacity((row_len + 1) * height as usize);
    for row in rgb.chunks(row_len) {
        raw.push(0);
        raw.extend_from_slice(row);
    }

    // zlib stream: CMF/FLG 0x78 0x01 (deflate, 32K window, fastest — valid
    // for stored blocks), stored blocks of <= 65535 bytes, Adler-32 trailer.
    let mut idat = vec![0x78, 0x01];
    let mut blocks = raw.chunks(65535).peekable();
    loop {
        let block = blocks.next().unwrap_or(&[]);
        let last = blocks.peek().is_none();
        idat.push(u8::from(last));
        idat.extend_from_slice(&(block.len() as u16).to_le_bytes());
        idat.extend_from_slice(&(!(block.len() as u16)).to_le_bytes());
        idat.extend_from_slice(block);
        if last {
            break;
        }
    }
    idat.extend_from_slice(&adler32(&raw).to_be_bytes());
    push_png_chunk(&mut png, b"IDAT", &idat);

    push_png_chunk(&mut png, b"IEND", &[]);
    png
}

/// One PNG chunk: length (BE), type, data, CRC32 over type + data (BE).
fn push_png_chunk(png: &mut Vec<u8>, chunk_type: &[u8; 4], data: &[u8]) {
    png.extend_from_slice(&(data.len() as u32).to_be_bytes());
    png.extend_from_slice(chunk_type);
    png.extend_from_slice(data);
    let mut crc = Crc32::new();
    crc.update(chunk_type);
    crc.update(data);
    png.extend_from_slice(&crc.finish().to_be_bytes());
}

/// CRC-32/ISO-HDLC — the algorithm of both PNG chunks and
/// `java.util.zip.CRC32`, which the spec names for the upload header's
/// whole-file checksum. Bitwise: the inputs are a few KiB at most.
///
/// Also the CRC the Even G1 calls CRC-32/XZ (`even_g1.rs`): the same
/// reflected 0xEDB88320 polynomial, init and xorout, so one table-free
/// implementation serves both.
pub(crate) struct Crc32(u32);

impl Crc32 {
    pub(crate) fn new() -> Self {
        Crc32(0xFFFF_FFFF)
    }
    pub(crate) fn update(&mut self, bytes: &[u8]) {
        for &b in bytes {
            self.0 ^= u32::from(b);
            for _ in 0..8 {
                let low = self.0 & 1;
                self.0 >>= 1;
                if low != 0 {
                    self.0 ^= 0xEDB8_8320;
                }
            }
        }
    }
    pub(crate) fn finish(self) -> u32 {
        !self.0
    }
}

pub(crate) fn crc32_ieee(bytes: &[u8]) -> u32 {
    let mut crc = Crc32::new();
    crc.update(bytes);
    crc.finish()
}

/// Adler-32 (RFC 1950), the zlib stream trailer.
fn adler32(bytes: &[u8]) -> u32 {
    const MOD: u32 = 65_521;
    let (mut a, mut b) = (1u32, 0u32);
    for chunk in bytes.chunks(5552) {
        for &byte in chunk {
            a += u32::from(byte);
            b += a;
        }
        a %= MOD;
        b %= MOD;
    }
    (b << 16) | a
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    /// A minimal spec shaped like the vendored `idotmatrix.yaml`: the same
    /// characteristic layout (an unused 0xFEE9 pair carrying the only
    /// `framing` block, the 0xFA02 command/upload channel), the same command
    /// template, the same feature bounds.
    const SPEC_YAML: &str = r#"
device:
  name: "iDotMatrix"
  manufacturer: "iDotMatrix / Tech"
  manufacturer_status: "unsupported"
  protocol: "ble"
  category: "display"
  identification:
    local_name_prefix: "IDM-"
protocol_handler: "idotmatrix_image"
features:
  - type: "image_upload"
    format: "png"
    animation: true
    max_width: 64
    max_height: 64
services:
  - uuid: "0000fee9-0000-1000-8000-00805f9b34fb"
    name: "Unused library-default service"
    characteristics:
      - uuid: "d44bc439-abfd-45a2-b575-925416129600"
        name: "Data Write/Read (app-proven-unused)"
        properties: ["write", "read"]
        framing:
          length_prefix: true
          checksum: "crc32"
          max_chunk_size: 4096
  - uuid: "0000fa02-0000-1000-8000-00805f9b34fb"
    name: "iDotMatrix Command/Upload Service"
    characteristics:
      - uuid: "0000fa02-0000-1000-8000-00805f9b34fb"
        name: "Write Data"
        properties: ["write"]
        commands:
          enter_diy_mode:
            description: "Enter DIY image mode"
            template: [0x05, 0x00, 0x04, 0x01, "{mode}"]
            parameters:
              mode:
                type: "uint8"
                min: 0
                max: 1
      - uuid: "0000fa03-0000-1000-8000-00805f9b34fb"
        name: "Notify/Ack Data"
        properties: ["read", "notify"]
"#;

    const UPLOAD_CHAR: &str = "0000fa02-0000-1000-8000-00805f9b34fb";

    fn spec() -> DeviceSpec {
        parse_device_spec(SPEC_YAML).unwrap()
    }

    /// A 2x2 canvas: red, green / blue, white.
    fn tiny() -> Vec<u8> {
        vec![255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255]
    }

    /// The exact PNG this encoder must produce for the 2x2 canvas, derived
    /// field by field from the PNG/zlib RFCs (checksums cross-checked
    /// against Python's zlib, an independent implementation):
    ///
    /// - signature `89 50 4E 47 0D 0A 1A 0A`
    /// - IHDR: len 13, `49 48 44 52`, width/height 2 (u32 BE), bit depth 8,
    ///   color type 2, compression/filter/interlace 0; CRC32 `FD D4 9A 73`
    /// - IDAT: len 25, `49 44 41 54`; zlib header `78 01`; one final stored
    ///   block `01`, LEN `0E 00` (14 = 2 rows x (1 filter byte + 6 px
    ///   bytes)), NLEN `F1 FF`; raw scanlines `00 FF 00 00 00 FF 00` and
    ///   `00 00 00 FF FF FF FF`; Adler-32 `1F EE 05 FB`; CRC32
    ///   `DE DD EC 2B`
    /// - IEND: len 0, `49 45 4E 44`, CRC32 `AE 42 60 82`
    const TINY_PNG: [u8; 82] = [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // signature
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR len + type
        0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, // 2 x 2
        0x08, 0x02, 0x00, 0x00, 0x00, // depth 8, truecolor
        0xFD, 0xD4, 0x9A, 0x73, // IHDR CRC
        0x00, 0x00, 0x00, 0x19, 0x49, 0x44, 0x41, 0x54, // IDAT len + type
        0x78, 0x01, // zlib CMF/FLG
        0x01, 0x0E, 0x00, 0xF1, 0xFF, // final stored block, LEN, NLEN
        0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00, // row 0 (filter 0)
        0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, // row 1 (filter 0)
        0x1F, 0xEE, 0x05, 0xFB, // Adler-32
        0xDE, 0xDD, 0xEC, 0x2B, // IDAT CRC
        0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, // IEND len + type
        0xAE, 0x42, 0x60, 0x82, // IEND CRC
    ];

    #[test]
    fn png_assembly_matches_the_rfc_derivation() {
        assert_eq!(encode_png(&tiny(), 2, 2), TINY_PNG);
    }

    #[test]
    fn first_frame_opens_diy_mode_then_uploads_one_framed_chunk() {
        let frame = encode_framed_upload(&spec(), &tiny(), 2, 2, 0, 509).unwrap();
        assert_eq!(frame.packets, 2, "one opener + one framed chunk");
        assert_eq!(frame.writes.len(), 2, "both fit a 509-byte write");
        for w in &frame.writes {
            assert_eq!(w.characteristic_uuid, UPLOAD_CHAR);
        }
        // The opener's bytes come from the spec template with mode=1.
        assert_eq!(frame.writes[0].bytes, vec![0x05, 0x00, 0x04, 0x01, 0x01]);

        // The framed packet, header derived field by field from the spec's
        // documented layout: the 82-byte PNG fits one chunk, so
        // [0-1] = 82 + 16 = 98 = 0x0062 LE; type 2 (Image); sub-type 0;
        // flag 0 (first); total length 82 u32 LE; CRC32 of the whole PNG
        // 0x0B87B603 (java.util.zip.CRC32, cross-checked against Python's
        // zlib.crc32) LE; display seconds 0; material type 12 (0x0C, the
        // fallback: this fixture declares no upload_image_chunk); the file.
        let packet = &frame.writes[1].bytes;
        assert_eq!(
            &packet[..FRAME_HEADER_LEN],
            &[
                0x62, 0x00, // packet length 98 LE
                0x02, 0x00, // Image, framed sub-type
                0x00, // first chunk
                0x52, 0x00, 0x00, 0x00, // total data length 82 LE
                0x03, 0xB6, 0x87, 0x0B, // CRC32 0x0B87B603 LE
                0x00, 0x00, // display seconds
                0x0C, // material type: plain upload
            ]
        );
        assert_eq!(&packet[FRAME_HEADER_LEN..], TINY_PNG);
    }

    /// The vendored spec's `upload_image_chunk` declares display_seconds 0
    /// and material_type 12; the header must carry exactly those (the old
    /// encoder sent material type 0, outside the declared 12..=13 range).
    #[test]
    fn the_vendored_spec_header_defaults_reach_the_wire() {
        let vendored = parse_device_spec(include_str!(
            "../../../vendor/protocol-specs/device-specs/devices/idotmatrix.yaml"
        ))
        .unwrap();
        let frame = encode_framed_upload(&vendored, &tiny(), 2, 2, 1, 509).unwrap();
        assert_eq!(&frame.writes[0].bytes[13..16], &[0x00, 0x00, 0x0C]);
    }

    /// Change the spec's declared defaults and the header follows them —
    /// the bytes come from the spec, not from a constant.
    #[test]
    fn the_header_defaults_follow_the_spec() {
        let yaml = SPEC_YAML.replace(
            "        commands:\n",
            "        commands:\n          upload_image_chunk:\n            description: \"chunk\"\n            template: [\"{display_seconds}\", \"{material_type}\"]\n            parameters:\n              display_seconds: { type: \"uint16\", default: 300 }\n              material_type: { type: \"uint8\", min: 12, max: 13, default: 13 }\n",
        );
        let s = parse_device_spec(&yaml).unwrap();
        let frame = encode_framed_upload(&s, &tiny(), 2, 2, 1, 509).unwrap();
        // 300 = 0x012C LE, then material type 13.
        assert_eq!(&frame.writes[0].bytes[13..16], &[0x2C, 0x01, 0x0D]);
    }

    #[test]
    fn later_frames_skip_the_opener() {
        let frame = encode_framed_upload(&spec(), &tiny(), 2, 2, 3, 509).unwrap();
        assert_eq!(frame.packets, 1);
        assert_eq!(&frame.writes[0].bytes[2..4], &[0x02, 0x00], "image chunk");
    }

    #[test]
    fn an_empty_declared_session_open_means_no_preamble() {
        let yaml = SPEC_YAML.replace("animation: true", "animation: true\n    session_open: []");
        let s = parse_device_spec(&yaml).unwrap();
        let frame = encode_framed_upload(&s, &tiny(), 2, 2, 0, 509).unwrap();
        assert_eq!(frame.packets, 1, "no opener even on frame 0");
        assert_eq!(&frame.writes[0].bytes[2..4], &[0x02, 0x00]);
    }

    #[test]
    fn a_declared_session_open_names_the_commands_it_wants() {
        // Point the opener list at a second command and the bytes must
        // follow the spec, not this module's default.
        let yaml = SPEC_YAML
            .replace(
                "animation: true",
                r#"animation: true
    session_open: ["screen_on"]"#,
            )
            .replace(
                "        commands:\n",
                "        commands:\n          screen_on:\n            description: \"on\"\n            value: [0x05, 0x00, 0x07, 0x01, 0x01]\n",
            );
        let s = parse_device_spec(&yaml).unwrap();
        let frame = encode_framed_upload(&s, &tiny(), 2, 2, 0, 509).unwrap();
        assert_eq!(frame.writes[0].bytes, vec![0x05, 0x00, 0x07, 0x01, 0x01]);
    }

    #[test]
    fn a_small_write_budget_slices_the_framed_packet() {
        // 18-byte writes are the protocol's own unnegotiated-MTU case... but
        // the pipeline floor is 20, so use that: the 98-byte packet becomes
        // ceil(98/20) = 5 writes after the opener.
        let frame = encode_framed_upload(&spec(), &tiny(), 2, 2, 0, 20).unwrap();
        assert_eq!(frame.packets, 2, "slicing does not change packet count");
        assert_eq!(frame.writes.len(), 1 + 5);
        let rebuilt: Vec<u8> = frame.writes[1..]
            .iter()
            .flat_map(|w| w.bytes.iter().copied())
            .collect();
        assert_eq!(&rebuilt[FRAME_HEADER_LEN..], TINY_PNG, "stream is intact");
    }

    #[test]
    fn a_file_larger_than_the_chunk_ceiling_continues_with_flag_two() {
        // Shrink the declared ceiling instead of inflating the canvas: give
        // the upload characteristic a 64-byte max_chunk_size and the 82-byte
        // PNG must split into a first + a continuation packet.
        let yaml = SPEC_YAML.replace(
            "        commands:",
            "        framing: { max_chunk_size: 64 }\n        commands:",
        );
        let s = parse_device_spec(&yaml).unwrap();
        let frame = encode_framed_upload(&s, &tiny(), 2, 2, 1, 509).unwrap();
        assert_eq!(frame.packets, 2);
        let first = &frame.writes[0].bytes;
        let second = &frame.writes[1].bytes;
        // First: 64 payload bytes -> length 80, flag 0.
        assert_eq!(&first[..2], &[80, 0]);
        assert_eq!(first[4], CHUNK_FIRST);
        // Continuation: remaining 18 bytes -> length 34, flag 2; the
        // whole-file length and CRC repeat unchanged.
        assert_eq!(&second[..2], &[34, 0]);
        assert_eq!(second[4], CHUNK_CONTINUATION);
        assert_eq!(&second[5..13], &first[5..13]);
        // Payloads concatenate back to the file.
        let mut file = first[FRAME_HEADER_LEN..].to_vec();
        file.extend_from_slice(&second[FRAME_HEADER_LEN..]);
        assert_eq!(file, TINY_PNG);
    }

    #[test]
    fn canvas_over_the_declared_ceiling_is_rejected() {
        let err =
            encode_framed_upload(&spec(), &vec![0u8; 65 * 64 * 3], 65, 64, 0, 509).unwrap_err();
        assert!(
            format!("{err:?}").contains("65"),
            "the error should quote the offending width, got {err:?}"
        );
    }

    #[test]
    fn wrong_buffer_length_is_rejected() {
        let err = encode_framed_upload(&spec(), &[0; 5], 2, 2, 0, 509).unwrap_err();
        assert!(matches!(err, ProtocolError::ImageDimensionsInvalid { .. }));
    }

    #[test]
    fn a_spec_without_the_diy_opener_errors_helpfully() {
        let yaml = SPEC_YAML.replace("enter_diy_mode:", "not_the_command:");
        let s = parse_device_spec(&yaml).unwrap();
        let err = encode_framed_upload(&s, &tiny(), 2, 2, 0, 509).unwrap_err();
        assert!(
            format!("{err:?}").contains("enter_diy_mode"),
            "the error should name the missing anchor command, got {err:?}"
        );
    }

    #[test]
    fn the_unused_fee9_characteristic_is_never_the_target() {
        // The library-default 0xFEE9 pair is writable and carries the only
        // framing block, which is exactly the trap: resolution anchors on
        // the DIY opener, so every write must land on 0xFA02.
        let frame = encode_framed_upload(&spec(), &tiny(), 2, 2, 0, 509).unwrap();
        assert!(frame
            .writes
            .iter()
            .all(|w| w.characteristic_uuid == UPLOAD_CHAR));
    }

    /// 8none1's capture of the app: 10127 bytes, CRC 834AE4E8, in chunks of
    /// 4096 whose headers it prints.
    #[test]
    fn gif_chunk_headers_match_the_public_capture() {
        let spec = spec();
        let upload = resolve_upload_characteristic(&spec).unwrap();
        let header = FileHeader {
            command_type: CMD_TYPE_GIF,
            display_seconds: GIF_DISPLAY_SECONDS,
            material_type: GIF_MATERIAL_TYPE,
        };
        let sent = framed_file(upload, &header, &[0x47; 10_127]).unwrap();
        assert_eq!(sent.len(), 3);
        let captured: [[u8; 9]; 3] = [
            [0x10, 0x10, 0x01, 0x00, 0x00, 0x8F, 0x27, 0x00, 0x00],
            [0x10, 0x10, 0x01, 0x00, 0x02, 0x8F, 0x27, 0x00, 0x00],
            [0x9F, 0x07, 0x01, 0x00, 0x02, 0x8F, 0x27, 0x00, 0x00],
        ];
        for (packet, captured) in sent.iter().zip(captured) {
            assert_eq!(packet[..9], captured);
            assert_eq!(packet[9..13], sent[0][9..13]);
            assert_eq!(packet[13..16], [0x05, 0x00, 0x0D]);
        }
    }

    #[test]
    fn an_animation_is_one_gif_acknowledged_chunk_by_chunk() {
        // Noise, so the file outgrows one chunk.
        let mut seed = 1u32;
        let frames: Vec<Vec<u8>> = (0..4)
            .map(|_| {
                (0..32 * 32 * 3)
                    .map(|_| {
                        seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
                        (seed >> 16) as u8
                    })
                    .collect()
            })
            .collect();
        let slices: Vec<&[u8]> = frames.iter().map(Vec::as_slice).collect();
        let plan = encode_animation(&spec(), &slices, 32, 32, 120, 509).unwrap();
        assert!(plan.packets > 1);
        assert_eq!(plan.reply_waits.len(), plan.packets as usize);
        assert!(plan
            .writes
            .iter()
            .all(|w| w.characteristic_uuid == UPLOAD_CHAR && w.bytes.len() <= 509));

        // The acknowledgements 8none1 records: one per chunk, then the end.
        let (last, earlier) = plan.reply_waits.split_last().unwrap();
        assert!(earlier.iter().all(|w| w.expect_prefix == [5, 0, 1, 0, 1]));
        assert_eq!(last.expect_prefix, [5, 0, 1, 0, 3]);
        assert_eq!(last.after_write, plan.writes.len() - 1);
        assert!(last.characteristic_uuid.contains("fa03"));

        // Strip each chunk's header and the file is a looping GIF.
        let mut file = Vec::new();
        let mut from = 0;
        for wait in &plan.reply_waits {
            let packet: Vec<u8> = plan.writes[from..=wait.after_write]
                .iter()
                .flat_map(|w| w.bytes.clone())
                .collect();
            assert_eq!(packet[..2], (packet.len() as u16).to_le_bytes());
            file.extend_from_slice(&packet[FRAME_HEADER_LEN..]);
            from = wait.after_write + 1;
        }
        let mut decoder = gif::DecodeOptions::new().read_info(&file[..]).unwrap();
        let mut delays = Vec::new();
        while let Some(frame) = decoder.read_next_frame().unwrap() {
            delays.push(frame.delay);
        }
        assert_eq!(delays, [12; 4]);
        assert!(encode_animation(&spec(), &[], 32, 32, 120, 509).is_err());
        assert!(encode_animation(&spec(), &[&[0; 5]], 32, 32, 120, 509).is_err());
    }

    #[test]
    fn crc32_matches_the_java_util_zip_reference() {
        // zlib.crc32(b"123456789") == 0xCBF43926, the ISO-HDLC check value.
        assert_eq!(crc32_ieee(b"123456789"), 0xCBF4_3926);
    }

    #[test]
    fn adler32_matches_the_rfc_1950_reference() {
        // zlib.adler32(b"123456789") == 0x091E01DE.
        assert_eq!(adler32(b"123456789"), 0x091E_01DE);
    }
}
