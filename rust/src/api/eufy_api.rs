// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//! Sealing a eufyMake / AnkerMake account password for the cloud sign-in.
//!
//! The passport login never sends the password in the clear. The client runs
//! an ephemeral ECDH-P256 exchange against a fixed, app-embedded server key,
//! takes the shared secret's X coordinate (32 bytes) as an AES-256 key with
//! the IV its first 16 bytes, and posts `base64(AES-256-CBC/PKCS7(password))`
//! together with its own ephemeral public key. The server runs the same
//! exchange from its side and decrypts.
//!
//! This was confirmed end to end against the live API: a password sealed this
//! way was decrypted server-side (a wrong password answers application code
//! 26006, not a crypto error). Only the crypto lives here — where the P-256
//! and AES/CBC crates already are; the HTTP flow around it is in Dart
//! (`lib/services/eufy_cloud_service.dart`), the way the iRobot route is.

use aes::cipher::{block_padding::Pkcs7, BlockModeEncrypt, KeyIvInit};
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use p256::elliptic_curve::sec1::ToSec1Point;

type Aes256CbcEnc = cbc::Encryptor<aes::Aes256>;

/// The fixed eufyMake / AnkerMake passport server public key: an uncompressed
/// P-256 point, hex. It is baked into every shipped client and published
/// verbatim across independent public projects, so it is a protocol constant
/// rather than a secret — the precedent the clean-room notes lean on.
const SERVER_PUBLIC_KEY_HEX: &str = concat!(
    "04c5c00c4f8d1197cc7c3167c52bf7acb054d722f0ef08dcd7e0883236e0d72a",
    "3868d9750cb47fa4619248f3d83f0f662671dadc6e2d31c2f41db0161651c7c076",
);

/// A sealed password and the ephemeral public key the server needs to unseal
/// it, both ready to drop straight into the login body.
pub struct EufySealedPassword {
    /// `base64(AES-256-CBC/PKCS7(password))` — the login body's `password`.
    pub sealed_base64: String,
    /// The client's ephemeral P-256 public key, uncompressed (`04‖X‖Y`), hex —
    /// the login body's `client_secret_info.public_key`.
    pub client_public_key_hex: String,
}

/// Seal `password` for a eufyMake passport sign-in against the fixed server
/// key. A fresh ephemeral key is drawn per call, so the sealed text and the
/// public key differ every time even for the same password.
pub fn seal_eufy_password(password: String) -> anyhow::Result<EufySealedPassword> {
    seal_with_server_key(&password, SERVER_PUBLIC_KEY_HEX)
}

/// The sealing itself, against an arbitrary server key so a test can supply a
/// key it also holds the private half of and check the round trip.
fn seal_with_server_key(
    password: &str,
    server_key_hex: &str,
) -> anyhow::Result<EufySealedPassword> {
    let server_bytes = decode_hex(server_key_hex)?;
    let server_key = p256::PublicKey::from_sec1_bytes(&server_bytes)
        .map_err(|_| anyhow::anyhow!("the eufyMake server key is not a P-256 point"))?;

    // A uniformly random 32 bytes is a valid scalar bar negligible odds; the
    // loop is only for those odds, exactly as the MPID session code does it.
    let secret = loop {
        let mut bytes = [0u8; 32];
        getrandom::fill(&mut bytes).map_err(|e| anyhow::anyhow!("no OS randomness: {e}"))?;
        if let Ok(secret) = p256::SecretKey::from_slice(&bytes) {
            break secret;
        }
    };

    let shared = secret.diffie_hellman(&server_key);
    let mut key = [0u8; 32];
    key.copy_from_slice(shared.raw_secret_bytes());
    let mut iv = [0u8; 16];
    iv.copy_from_slice(&key[..16]);

    let sealed =
        Aes256CbcEnc::new(&key.into(), &iv.into()).encrypt_padded_vec::<Pkcs7>(password.as_bytes());

    Ok(EufySealedPassword {
        sealed_base64: BASE64.encode(sealed),
        client_public_key_hex: encode_hex(secret.public_key().to_sec1_point(false).as_bytes()),
    })
}

fn encode_hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        out.push(char::from_digit((b >> 4) as u32, 16).unwrap());
        out.push(char::from_digit((b & 0x0f) as u32, 16).unwrap());
    }
    out
}

fn decode_hex(text: &str) -> anyhow::Result<Vec<u8>> {
    if !text.len().is_multiple_of(2) {
        anyhow::bail!("a hex string has an even number of digits");
    }
    (0..text.len())
        .step_by(2)
        .map(|i| {
            u8::from_str_radix(&text[i..i + 2], 16)
                .map_err(|_| anyhow::anyhow!("not hex: {:?}", &text[i..i + 2]))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use aes::cipher::BlockModeDecrypt;
    use p256::elliptic_curve::sec1::ToSec1Point;

    type Aes256CbcDec = cbc::Decryptor<aes::Aes256>;

    /// Decrypt the way the server would: ECDH from the server's private key and
    /// the client's ephemeral public key reaches the same X, hence the same
    /// AES key and IV, hence the plaintext.
    fn server_unseal(server: &p256::SecretKey, sealed: &EufySealedPassword) -> Vec<u8> {
        let client_pub =
            p256::PublicKey::from_sec1_bytes(&decode_hex(&sealed.client_public_key_hex).unwrap())
                .unwrap();
        let shared = server.diffie_hellman(&client_pub);
        let mut key = [0u8; 32];
        key.copy_from_slice(shared.raw_secret_bytes());
        let mut iv = [0u8; 16];
        iv.copy_from_slice(&key[..16]);
        Aes256CbcDec::new(&key.into(), &iv.into())
            .decrypt_padded_vec::<Pkcs7>(&BASE64.decode(&sealed.sealed_base64).unwrap())
            .unwrap()
    }

    fn test_server_key() -> (p256::SecretKey, String) {
        let secret = loop {
            let mut bytes = [0u8; 32];
            getrandom::fill(&mut bytes).unwrap();
            if let Ok(s) = p256::SecretKey::from_slice(&bytes) {
                break s;
            }
        };
        let hex = encode_hex(secret.public_key().to_sec1_point(false).as_bytes());
        (secret, hex)
    }

    #[test]
    fn the_server_recovers_the_password_from_the_seal() {
        let (server, server_hex) = test_server_key();
        for password in ["hunter2", "", "üñïçØdé pass 🔐", &"x".repeat(200)] {
            let sealed = seal_with_server_key(password, &server_hex).unwrap();
            assert_eq!(server_unseal(&server, &sealed), password.as_bytes());
        }
    }

    #[test]
    fn each_seal_draws_a_fresh_ephemeral_key() {
        let (_, server_hex) = test_server_key();
        let a = seal_with_server_key("same", &server_hex).unwrap();
        let b = seal_with_server_key("same", &server_hex).unwrap();
        assert_ne!(a.client_public_key_hex, b.client_public_key_hex);
        assert_ne!(a.sealed_base64, b.sealed_base64);
    }

    #[test]
    fn the_shipped_server_key_is_a_valid_point() {
        // The constant the app actually uses must parse, or every real sign-in
        // fails at the first step.
        let sealed = seal_eufy_password("pw".to_string()).unwrap();
        assert!(!sealed.sealed_base64.is_empty());
        // Uncompressed P-256 point: 0x04 then two 32-byte coordinates = 65
        // bytes = 130 hex chars.
        assert_eq!(sealed.client_public_key_hex.len(), 130);
        assert!(sealed.client_public_key_hex.starts_with("04"));
    }

    #[test]
    fn decode_hex_rejects_odd_and_non_hex() {
        assert!(decode_hex("abc").is_err());
        assert!(decode_hex("zz").is_err());
        assert_eq!(decode_hex("00ff10").unwrap(), vec![0x00, 0xff, 0x10]);
    }
}
