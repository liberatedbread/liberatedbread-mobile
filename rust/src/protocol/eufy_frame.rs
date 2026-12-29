// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The encrypted frames a eufyMake E1 trades over its maker's MQTT broker,
//! from `protocol_details.cloud_mqtt` of `eufymake-e1.yaml`.
//!
//! A frame is a header, AES-256-CBC ciphertext under the printer's own
//! `secret_key`, and one byte that is the XOR of all before it. What is
//! inside is JSON, and is Dart's to read (`lib/services/uv/e1_printer.dart`).
//!
//! A P2P session on the printer's own network carries the same frames under the
//! same key and IV, in a wrapper of its own: [`seal_local`], [`LocalReader`].

use aes::cipher::{block_padding::Pkcs7, BlockModeDecrypt, BlockModeEncrypt, KeyIvInit};

use crate::error::ProtocolError;
use crate::spec::types::parse_hex_bytes;

type Encryptor = cbc::Encryptor<aes::Aes256>;
type Decryptor = cbc::Decryptor<aes::Aes256>;

const IV: &[u8; 16] = b"3DPrintAnkerMake";
const BLOCK: usize = 16;

/// Who a frame is from, as byte 6 of the "MA" form has it. The printer
/// ignores a command that does not come in the app's form.
const FROM_APP: u8 = 2;
const FROM_PRINTER: u8 = 6;
const APP_HEADER: usize = 64;
const PRINTER_HEADER: usize = 24;

/// The one packet type read here: a whole message in one frame. 0xC1 to 0xC3
/// are the parts of a longer one, which no public client puts together.
const WHOLE: u8 = 0xC0;

/// Which way a frame from the app goes: the header says, and the printer
/// expects the one of the way it came.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Route {
    /// Through the maker's MQTT broker. The desktop app leaves the time zero.
    Cloud,
    /// Over a P2P session on the printer's own network, at this time in
    /// seconds since 1970.
    Local { at: u32 },
}

/// `json` as the app sends it through the cloud, to the printer whose
/// `secret_key` this is.
pub fn seal(secret_key: &str, json: &str) -> Result<Vec<u8>, ProtocolError> {
    seal_as(secret_key, json, &fresh_uuid()?, Route::Cloud)
}

/// `json` as the app sends it over a P2P session, ready for the command
/// channel: the same frame under the same key, in a header of that way's own,
/// inside an [`XZYH`](wrap_local) wrapper numbered `sign`.
///
/// Confirmed on one E1 (V8260): it answers a status query sent like this, and
/// what it says back opens with [`open`].
pub fn seal_local(
    secret_key: &str,
    json: &str,
    sign: u8,
    at: u32,
) -> Result<Vec<u8>, ProtocolError> {
    let frame = seal_as(secret_key, json, &fresh_uuid()?, Route::Local { at })?;
    Ok(wrap_local(LOCAL_FRAME, sign, &frame))
}

/// The `XZYH` command that carries a sealed frame.
pub const LOCAL_FRAME: u16 = 0x3A99;
const LOCAL_MAGIC: &[u8; 4] = b"XZYH";
const LOCAL_HEADER: usize = 16;
/// More than any message, and a reason to stop reading a stream that is not
/// one of these.
const LOCAL_MOST: usize = 4 << 20;

/// `body` in the wrapper everything on a P2P session travels in.
fn wrap_local(command: u16, sign: u8, body: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(LOCAL_HEADER + body.len());
    out.extend(LOCAL_MAGIC);
    out.extend(command.to_le_bytes());
    out.extend((body.len() as u32).to_le_bytes());
    // 3 and 0 are the same in all that was recorded. Then a channel that is
    // always zero, the number, "this is an answer", and a device type.
    out.extend([3, 0, 0, sign, 0, 0]);
    out.extend(body);
    out
}

/// One wrapper off a P2P session.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalUnit {
    pub command: u16,
    /// The number the sender gave it. An answer has that of what it answers.
    pub sign: u8,
    /// Whether it is the printer's answer to a wrapper of ours.
    pub is_answer: bool,
    pub body: Vec<u8>,
}

/// Puts the wrappers of one channel of a P2P session back together: they come
/// in pieces, and several to a piece.
#[derive(Debug, Default)]
pub struct LocalReader {
    pending: Vec<u8>,
}

impl LocalReader {
    /// Take in the next bytes of the channel, and give every wrapper they
    /// complete. Fails when the stream is not made of wrappers, after which
    /// nothing more can be read from it.
    pub fn push(&mut self, bytes: &[u8]) -> Result<Vec<LocalUnit>, ProtocolError> {
        let bad = |why: &str| ProtocolError::MalformedReply(format!("eufyMake P2P: {why}"));
        self.pending.extend(bytes);
        let mut out = Vec::new();
        loop {
            let Some((header, rest)) = self.pending.split_first_chunk::<LOCAL_HEADER>() else {
                if !LOCAL_MAGIC.starts_with(&self.pending[..self.pending.len().min(4)]) {
                    return Err(bad("it does not start with XZYH"));
                }
                return Ok(out);
            };
            if &header[..4] != LOCAL_MAGIC {
                return Err(bad("it does not start with XZYH"));
            }
            let length = u32::from_le_bytes([header[6], header[7], header[8], header[9]]) as usize;
            if length > LOCAL_MOST {
                return Err(bad("a message longer than any it sends"));
            }
            let Some(body) = rest.get(..length) else {
                return Ok(out);
            };
            out.push(LocalUnit {
                command: u16::from_le_bytes([header[4], header[5]]),
                sign: header[13],
                is_answer: header[14] == 1,
                body: body.to_vec(),
            });
            self.pending.drain(..LOCAL_HEADER + length);
        }
    }
}

fn fresh_uuid() -> Result<String, ProtocolError> {
    let mut id = [0u8; 16];
    getrandom::fill(&mut id)
        .map_err(|e| ProtocolError::MalformedReply(format!("no OS randomness: {e}")))?;
    // The version and variant bits of a random (v4) UUID.
    id[6] = (id[6] & 0x0F) | 0x40;
    id[8] = (id[8] & 0x3F) | 0x80;
    Ok(uuid_text(&id))
}

/// `client` is the 36 characters of a UUID.
fn seal_as(
    secret_key: &str,
    json: &str,
    client: &str,
    route: Route,
) -> Result<Vec<u8>, ProtocolError> {
    let ciphertext = Encryptor::new(&key_bytes(secret_key)?.into(), IV.into())
        .encrypt_padded_vec::<Pkcs7>(json.as_bytes());

    let short = APP_HEADER + ciphertext.len() + 1;
    let mut out = Vec::with_capacity(short + 2);
    // A length too long for two bytes takes four, and a header two longer.
    match u16::try_from(short) {
        Ok(total) => {
            out.extend(b"MA");
            out.extend(total.to_le_bytes());
        }
        Err(_) => {
            out.extend(b"MB");
            out.extend((short as u32 + 2).to_le_bytes());
        }
    }
    match route {
        Route::Cloud => {
            out.extend([5, 1, FROM_APP, 5, b'F', WHOLE, 0, 0]);
            out.extend([0; 4]);
        }
        Route::Local { at } => {
            out.extend([1, 1, FROM_APP, 4, b'F', WHOLE, 1, 0]);
            out.extend(at.to_le_bytes());
        }
    }
    out.extend(client.as_bytes());
    out.extend([0; 12]); // The end of that string, and 11 spare.
    out.extend(ciphertext);
    out.push(checksum(&out));
    Ok(out)
}

/// The JSON inside a `frame` from the printer.
pub fn open(secret_key: &str, frame: &[u8]) -> Result<String, ProtocolError> {
    let bad = |why: &str| ProtocolError::MalformedReply(format!("eufyMake frame: {why}"));
    let (total, wider) = match frame {
        [b'M', b'A', a, b, ..] => (u16::from_le_bytes([*a, *b]) as usize, 0),
        [b'M', b'B', a, b, c, d, ..] => (u32::from_le_bytes([*a, *b, *c, *d]) as usize, 2),
        _ => return Err(bad("it does not start with MA or MB")),
    };
    if total != frame.len() {
        return Err(bad("its length is not the one it states"));
    }
    let header = wider
        + match frame.get(6 + wider) {
            Some(&FROM_APP) => APP_HEADER,
            Some(&FROM_PRINTER) => PRINTER_HEADER,
            _ => return Err(bad("it is from neither an app nor a printer")),
        };
    let [body @ .., sum] = frame else {
        return Err(bad("it is empty"));
    };
    if checksum(body) != *sum {
        return Err(bad("its checksum is wrong"));
    }
    if body.get(9 + wider) != Some(&WHOLE) {
        return Err(bad("it is part of a longer message"));
    }
    let ciphertext = body.get(header..).unwrap_or_default();
    if ciphertext.is_empty() || !ciphertext.len().is_multiple_of(BLOCK) {
        return Err(bad("its body is not whole AES blocks"));
    }
    let plain = Decryptor::new(&key_bytes(secret_key)?.into(), IV.into())
        .decrypt_padded_vec::<Pkcs7>(ciphertext)
        .map_err(|_| bad("this printer's key does not open it"))?;
    String::from_utf8(plain).map_err(|_| bad("this printer's key does not open it"))
}

/// The key itself is never put in the error: that ends up in a log.
fn key_bytes(secret_key: &str) -> Result<[u8; 32], ProtocolError> {
    parse_hex_bytes(secret_key)
        .and_then(|bytes| bytes.try_into().ok())
        .ok_or_else(|| ProtocolError::ParameterMissing("a 32-byte key, in hex".to_string()))
}

fn checksum(bytes: &[u8]) -> u8 {
    bytes.iter().fold(0, |sum, byte| sum ^ byte)
}

fn uuid_text(id: &[u8; 16]) -> String {
    let hex = |bytes: &[u8]| crate::codec::types::bytes_to_hex(bytes, "");
    [&id[..4], &id[4..6], &id[6..8], &id[8..10], &id[10..]]
        .map(hex)
        .join("-")
}

#[cfg(test)]
mod tests {
    use super::*;

    // The spec's own synthetic vector: an invented key, a documentation UUID.
    const KEY: &str = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f";
    const CLIENT: &str = "123e4567-e89b-12d3-a456-426614174000";
    const QUERY: &str = r#"{"commandType":1027,"value":0}"#;
    const SEALED_QUERY: &str = "4eefff5462a6254d523742cbbfea3a462eb8b99795fc98b2f674b31ad2a1c9a3";

    /// What a printer would send: its header is shorter, and has no client id.
    fn from_printer(json: &str) -> Vec<u8> {
        let app = seal_as(KEY, json, CLIENT, Route::Cloud).unwrap();
        let ciphertext = &app[APP_HEADER..app.len() - 1];
        let total = (PRINTER_HEADER + ciphertext.len() + 1) as u16;
        let mut out = b"MA".to_vec();
        out.extend(total.to_le_bytes());
        out.extend([5, 1, FROM_PRINTER, 5, b'F', WHOLE, 9, 0]);
        out.extend([7; 12]);
        out.extend(ciphertext);
        out.push(checksum(&out));
        out
    }

    fn why(frame: &[u8]) -> String {
        open(KEY, frame).unwrap_err().to_string()
    }

    #[test]
    fn a_query_is_sealed_as_the_spec_lays_it_out() {
        let frame = seal_as(KEY, QUERY, CLIENT, Route::Cloud).unwrap();
        assert_eq!(&frame[..12], b"MA\x61\x00\x05\x01\x02\x05F\xC0\x00\x00");
        assert_eq!(&frame[12..16], &[0; 4]);
        assert_eq!(&frame[16..52], CLIENT.as_bytes());
        assert_eq!(&frame[52..64], &[0; 12]);
        assert_eq!(&frame[64..96], parse_hex_bytes(SEALED_QUERY).unwrap());
        assert_eq!(frame.len(), 97);
        assert_eq!(checksum(&frame), 0, "XORed with its own checksum");
    }

    #[test]
    fn every_seal_goes_out_under_a_fresh_uuid() {
        let ids = [(); 2].map(|()| seal(KEY, QUERY).unwrap()[16..52].to_vec());
        assert_ne!(ids[0], ids[1]);
        for id in ids {
            let id = String::from_utf8(id).unwrap();
            let parts: Vec<usize> = id.split('-').map(str::len).collect();
            assert_eq!(parts, [8, 4, 4, 4, 12]);
            assert_eq!(&id[14..15], "4", "a random UUID");
        }
    }

    #[test]
    fn frames_of_both_lengths_and_from_both_ends_open() {
        for json in [QUERY.to_string(), format!("[{}]", "1,".repeat(40_000))] {
            let frame = seal(KEY, &json).unwrap();
            assert_eq!(&frame[..2], if json == QUERY { b"MA" } else { b"MB" });
            assert_eq!(open(KEY, &frame).unwrap(), json);
        }
        assert_eq!(open(KEY, &from_printer(QUERY)).unwrap(), QUERY);
    }

    #[test]
    fn a_damaged_frame_is_refused_by_what_is_wrong_with_it() {
        let frame = from_printer(QUERY);
        assert!(why(b"").contains("MA or MB"));
        assert!(why(&frame[..frame.len() - 1]).contains("length"));

        let changed = |at: usize, to: u8, keep_sum: bool| {
            let mut frame = frame.clone();
            frame[at] = to;
            if !keep_sum {
                let last = frame.len() - 1;
                frame[last] = checksum(&frame[..last]);
            }
            why(&frame)
        };
        assert!(changed(30, 0, true).contains("checksum"));
        assert!(changed(6, 3, false).contains("neither"));
        assert!(changed(9, 0xC1, false).contains("part of"));
        // The last block changed: the padding inside it no longer adds up.
        assert!(changed(frame.len() - 2, 0, false).contains("key"));

        // Every cut-off frame that states its own short length is refused
        // too, not read past its end.
        for length in 4..frame.len() {
            let mut cut = frame[..length].to_vec();
            cut[2..4].copy_from_slice(&(length as u16).to_le_bytes());
            let last = length - 1;
            if last > 3 {
                cut[last] = checksum(&cut[..last]);
            }
            assert!(open(KEY, &cut).is_err(), "{length} bytes");
        }
    }

    #[test]
    fn a_query_for_a_p2p_session_is_wrapped_as_the_printer_takes_it() {
        let sent = seal_local(KEY, QUERY, 7, 0x6B33_3EB1).unwrap();
        assert_eq!(&sent[..4], b"XZYH");
        assert_eq!(&sent[4..6], &[0x99, 0x3A]);
        assert_eq!(&sent[6..10], &97u32.to_le_bytes());
        assert_eq!(&sent[10..16], &[3, 0, 0, 7, 0, 0]);
        let frame = &sent[16..];
        assert_eq!(&frame[..12], b"MA\x61\x00\x01\x01\x02\x04F\xC0\x01\x00");
        assert_eq!(&frame[12..16], &[0xB1, 0x3E, 0x33, 0x6B]);
        assert_eq!(&frame[64..96], parse_hex_bytes(SEALED_QUERY).unwrap());
        assert_eq!(open(KEY, frame).unwrap(), QUERY);
    }

    #[test]
    fn wrappers_are_read_whole_however_they_arrive() {
        let said = wrap_local(LOCAL_FRAME, 9, &from_printer(QUERY));
        let mut answer = wrap_local(LOCAL_FRAME, 7, &[0; 36]);
        answer[14] = 1;
        let stream = [said.clone(), answer, said].concat();

        // Byte by byte, and all at once.
        for step in [1, 5, stream.len()] {
            let mut reader = LocalReader::default();
            let units: Vec<LocalUnit> = stream
                .chunks(step)
                .flat_map(|piece| reader.push(piece).unwrap())
                .collect();
            assert_eq!(units.len(), 3, "in pieces of {step}");
            assert_eq!(open(KEY, &units[0].body).unwrap(), QUERY);
            assert!(!units[0].is_answer);
            assert_eq!((units[1].sign, units[1].is_answer), (7, true));
            assert_eq!(units[1].body, [0; 36]);
            assert_eq!(units[2], units[0]);
        }
    }

    #[test]
    fn a_stream_that_is_not_wrappers_is_refused() {
        for bytes in [&b"XZYQ"[..], b"MA", b"XZYH\x99\x3A\xFF\xFF\xFF\xFF000000"] {
            assert!(LocalReader::default().push(bytes).is_err(), "{bytes:?}");
        }
        // The start of one is not yet wrong.
        assert_eq!(LocalReader::default().push(b"XZ").unwrap(), []);
    }

    #[test]
    fn a_key_that_is_not_one_is_refused_without_repeating_it() {
        for key in ["", "0011", "not hex at all"] {
            let error = seal(key, QUERY).unwrap_err().to_string();
            assert!(error.contains("32-byte key"), "{error}");
            assert!(key.is_empty() || !error.contains(key));
        }
        let other = KEY.replace("00", "ff");
        assert!(open(&other, &from_printer(QUERY)).is_err());
    }
}
