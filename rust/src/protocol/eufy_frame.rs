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
//! The fixed IV below belongs to this framing alone. The printer's P2P
//! sessions negotiate a key of their own.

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

/// `json` as the app sends it, to the printer whose `secret_key` this is.
pub fn seal(secret_key: &str, json: &str) -> Result<Vec<u8>, ProtocolError> {
    let mut id = [0u8; 16];
    getrandom::fill(&mut id)
        .map_err(|e| ProtocolError::MalformedReply(format!("no OS randomness: {e}")))?;
    // The version and variant bits of a random (v4) UUID.
    id[6] = (id[6] & 0x0F) | 0x40;
    id[8] = (id[8] & 0x3F) | 0x80;
    seal_as(secret_key, json, &uuid_text(&id))
}

/// `client` is the 36 characters of a UUID.
fn seal_as(secret_key: &str, json: &str, client: &str) -> Result<Vec<u8>, ProtocolError> {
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
    out.extend([5, 1, FROM_APP, 5, b'F', WHOLE, 0, 0]);
    out.extend([0; 4]); // The time, which the desktop app leaves at zero.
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
        let app = seal_as(KEY, json, CLIENT).unwrap();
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
        let frame = seal_as(KEY, QUERY, CLIENT).unwrap();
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
