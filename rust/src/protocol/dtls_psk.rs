// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! A DTLS 1.2 client for one cipher suite, `TLS_PSK_WITH_AES_128_CCM_8`
//! (RFC 6347, RFC 4279, RFC 6655): the one CoAP devices share a key over.
//!
//! The handshake, retransmission, fragments, replay window and record layer
//! are the `dimpl` crate's. It is built without its own cryptography, which
//! would bring a dozen algorithms this suite never touches, so this module
//! supplies the four things the suite needs from the RustCrypto crates the
//! app already has: AES-128-CCM with an 8-byte tag, SHA-256, HMAC-SHA-256 and
//! OS randomness. What a certificate suite would need is refused by name.
//!
//! Nothing here opens a socket. A caller passes in the datagrams it received
//! and the time that went by, and gets back the datagrams to send.

use std::sync::Arc;
use std::time::Instant;

use ccm::aead::{AeadInOut, KeyInit};
use ccm::consts::{U12, U8};
use dimpl::crypto::{
    Aad, Buf, Cipher, CryptoProvider, Dtls12CipherSuite, Dtls13CipherSuite, HashAlgorithm,
    HashContext, HashProvider, HmacProvider, KeyProvider, Nonce, SecureRandom, SignatureAlgorithm,
    SignatureVerifier, SigningKey, SupportedDtls12CipherSuite, SupportedDtls13CipherSuite, TmpBuf,
};
use dimpl::{Config, CryptoError, CryptoOperation, Dtls, Output, PskResolver};
use sha2::{Digest, Sha256};

use crate::error::ProtocolError;

const TAG_LEN: usize = 8;
const SHA256_BLOCK: usize = 64;

/// Largest datagram this will take in or send.
const MAX_DATAGRAM: usize = 16 * 1024;

/// RFC 4279 section 5.3 asks for identities up to 128 bytes and keys up to 64.
const MAX_IDENTITY: usize = 128;
const MAX_KEY: usize = 64;

// ── The one suite's cryptography ────────────────────────────────────────────

struct Ccm8(ccm::Ccm<aes::Aes128, U8, U12>);

impl std::fmt::Debug for Ccm8 {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Ccm8")
    }
}

fn failed(operation: CryptoOperation) -> CryptoError {
    CryptoError::OperationFailed(operation)
}

/// Take the tag off the end of a record.
fn split_tag<const N: usize>(ciphertext: &mut TmpBuf) -> Result<[u8; N], CryptoError> {
    let data_len = ciphertext
        .len()
        .checked_sub(N)
        .ok_or_else(|| failed(CryptoOperation::Decrypt))?;
    let mut tag = [0u8; N];
    tag.copy_from_slice(&ciphertext.as_ref()[data_len..]);
    ciphertext.truncate(data_len);
    Ok(tag)
}

impl Cipher for Ccm8 {
    fn encrypt(&mut self, plaintext: &mut Buf, aad: Aad, nonce: Nonce) -> Result<(), CryptoError> {
        let tag = self
            .0
            .encrypt_inout_detached(&nonce.0.into(), &aad[..], plaintext.as_mut().into())
            .map_err(|_| failed(CryptoOperation::Encrypt))?;
        plaintext.extend_from_slice(&tag);
        Ok(())
    }

    fn decrypt(
        &mut self,
        ciphertext: &mut TmpBuf,
        aad: Aad,
        nonce: Nonce,
    ) -> Result<(), CryptoError> {
        let tag: [u8; TAG_LEN] = split_tag(ciphertext)?;
        self.0
            .decrypt_inout_detached(
                &nonce.0.into(),
                &aad[..],
                ciphertext.as_mut().into(),
                &tag.into(),
            )
            .map_err(|_| failed(CryptoOperation::Decrypt))
    }
}

#[derive(Debug)]
struct PskAes128Ccm8;

impl SupportedDtls12CipherSuite for PskAes128Ccm8 {
    fn suite(&self) -> Dtls12CipherSuite {
        Dtls12CipherSuite::PSK_AES128_CCM_8
    }
    fn hash_algorithm(&self) -> HashAlgorithm {
        HashAlgorithm::SHA256
    }
    /// No MAC key, a 16-byte key and a 4-byte salt (RFC 6655 section 3).
    fn key_lengths(&self) -> (usize, usize, usize) {
        (0, 16, 4)
    }
    fn explicit_nonce_len(&self) -> usize {
        8
    }
    fn tag_len(&self) -> usize {
        TAG_LEN
    }
    fn create_cipher(&self, key: &[u8]) -> Result<Box<dyn Cipher>, CryptoError> {
        ccm::Ccm::new_from_slice(key)
            .map(|cipher| Box::new(Ccm8(cipher)) as Box<dyn Cipher>)
            .map_err(|_| failed(CryptoOperation::CreateCipher))
    }
}

/// The DTLS 1.3 suite the library insists a provider has, and tests against
/// its own vectors whenever a session is configured. A session here is DTLS 1.2
/// only ([`Dtls::new_12_psk`]), so it is never offered or used.
#[derive(Debug)]
struct RequiredDtls13Suite;

struct Gcm(aes_gcm::Aes128Gcm);

impl std::fmt::Debug for Gcm {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Gcm")
    }
}

const GCM_TAG_LEN: usize = 16;

impl Cipher for Gcm {
    fn encrypt(&mut self, plaintext: &mut Buf, aad: Aad, nonce: Nonce) -> Result<(), CryptoError> {
        let tag = self
            .0
            .encrypt_inout_detached(&nonce.0.into(), &aad[..], plaintext.as_mut().into())
            .map_err(|_| failed(CryptoOperation::Encrypt))?;
        plaintext.extend_from_slice(&tag);
        Ok(())
    }

    fn decrypt(
        &mut self,
        ciphertext: &mut TmpBuf,
        aad: Aad,
        nonce: Nonce,
    ) -> Result<(), CryptoError> {
        let tag: [u8; GCM_TAG_LEN] = split_tag(ciphertext)?;
        self.0
            .decrypt_inout_detached(
                &nonce.0.into(),
                &aad[..],
                ciphertext.as_mut().into(),
                &tag.into(),
            )
            .map_err(|_| failed(CryptoOperation::Decrypt))
    }
}

impl SupportedDtls13CipherSuite for RequiredDtls13Suite {
    fn suite(&self) -> Dtls13CipherSuite {
        Dtls13CipherSuite::AES_128_GCM_SHA256
    }
    fn hash_algorithm(&self) -> HashAlgorithm {
        HashAlgorithm::SHA256
    }
    fn key_len(&self) -> usize {
        16
    }
    fn iv_len(&self) -> usize {
        12
    }
    fn tag_len(&self) -> usize {
        GCM_TAG_LEN
    }
    fn create_cipher(&self, key: &[u8]) -> Result<Box<dyn Cipher>, CryptoError> {
        aes_gcm::Aes128Gcm::new_from_slice(key)
            .map(|cipher| Box::new(Gcm(cipher)) as Box<dyn Cipher>)
            .map_err(|_| failed(CryptoOperation::CreateCipher))
    }
    fn encrypt_sn(&self, sn_key: &[u8], sample: &[u8; 16]) -> [u8; 16] {
        use aes::cipher::BlockCipherEncrypt;
        let mut block = *sample;
        if let Ok(cipher) = aes::Aes128::new_from_slice(sn_key) {
            cipher.encrypt_block((&mut block).into());
        }
        block
    }
}

/// `None` for a hash this suite never asks for, which hashes to nothing.
struct HandshakeHash(Option<Sha256>);

impl std::fmt::Debug for HandshakeHash {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("HandshakeHash")
    }
}

impl HashContext for HandshakeHash {
    fn update(&mut self, data: &[u8]) {
        if let Some(hash) = &mut self.0 {
            hash.update(data);
        }
    }
    fn clone_and_finalize(&self, out: &mut Buf) {
        out.clear();
        if let Some(hash) = &self.0 {
            out.extend_from_slice(&hash.clone().finalize());
        }
    }
}

/// HMAC-SHA-256 (RFC 2104).
pub fn hmac_sha256(key: &[u8], data: &[u8]) -> [u8; 32] {
    let mut block = [0u8; SHA256_BLOCK];
    if key.len() > SHA256_BLOCK {
        block[..32].copy_from_slice(&Sha256::digest(key));
    } else {
        block[..key.len()].copy_from_slice(key);
    }
    let inner = Sha256::new()
        .chain_update(block.map(|b| b ^ 0x36))
        .chain_update(data)
        .finalize();
    Sha256::new()
        .chain_update(block.map(|b| b ^ 0x5C))
        .chain_update(inner)
        .finalize()
        .into()
}

/// Everything but the cipher. A certificate suite's duties are refused.
#[derive(Debug)]
struct Primitives;

impl HashProvider for Primitives {
    fn create_hash(&self, algorithm: HashAlgorithm) -> Box<dyn HashContext> {
        let hash = (algorithm == HashAlgorithm::SHA256).then(Sha256::new);
        Box::new(HandshakeHash(hash))
    }
}

impl HmacProvider for Primitives {
    fn hmac(
        &self,
        hash: HashAlgorithm,
        key: &[u8],
        data: &[u8],
        out: &mut [u8],
    ) -> Result<usize, CryptoError> {
        if hash != HashAlgorithm::SHA256 {
            return Err(CryptoError::UnsupportedHmacHash(hash));
        }
        out.get_mut(..32)
            .ok_or_else(|| failed(CryptoOperation::ComputeHmac))?
            .copy_from_slice(&hmac_sha256(key, data));
        Ok(32)
    }
}

impl SecureRandom for Primitives {
    fn fill(&self, buf: &mut [u8]) -> Result<(), CryptoError> {
        getrandom::fill(buf).map_err(|_| failed(CryptoOperation::CreateCipher))
    }
}

impl SignatureVerifier for Primitives {
    fn verify_signature(
        &self,
        _cert_der: &[u8],
        _data: &[u8],
        _signature: &[u8],
        _hash_alg: HashAlgorithm,
        _sig_alg: SignatureAlgorithm,
    ) -> Result<(), CryptoError> {
        Err(failed(CryptoOperation::CreateCipher))
    }
}

impl KeyProvider for Primitives {
    fn load_private_key(&self, _key_der: &[u8]) -> Result<Box<dyn SigningKey>, CryptoError> {
        Err(failed(CryptoOperation::CreateCipher))
    }
}

static PRIMITIVES: Primitives = Primitives;

fn provider() -> CryptoProvider {
    CryptoProvider {
        kx_groups: &[],
        signature_verification: &PRIMITIVES,
        key_provider: &PRIMITIVES,
        secure_random: &PRIMITIVES,
        hash_provider: &PRIMITIVES,
        hmac_provider: &PRIMITIVES,
        cipher_suites: &[&PskAes128Ccm8],
        dtls13_cipher_suites: &[&RequiredDtls13Suite],
    }
}

// ── The session ─────────────────────────────────────────────────────────────

struct FixedKey(Vec<u8>);

impl PskResolver for FixedKey {
    fn resolve(&self, _identity: &[u8]) -> Option<Vec<u8>> {
        Some(self.0.clone())
    }
}

/// What the caller has to do after handing the session something.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Step {
    /// Datagrams to send, in order.
    pub datagrams: Vec<Vec<u8>>,
    /// Application data that arrived, one entry a record.
    pub received: Vec<Vec<u8>>,
    /// The handshake is done and application data can be sent.
    pub connected: bool,
    /// The session is over: the peer closed it, or it failed.
    pub closed: bool,
    /// Why it failed, when it did. Names no key material.
    pub failure: Option<String>,
    /// Call [`PskSession::tick`] when this many milliseconds have gone by.
    pub wake_after_ms: u32,
}

/// One client session with one peer.
pub struct PskSession {
    dtls: Dtls,
    connected: bool,
    closed: bool,
}

impl std::fmt::Debug for PskSession {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("PskSession")
            .field("connected", &self.connected)
            .field("closed", &self.closed)
            .finish()
    }
}

impl PskSession {
    /// A session that will present `identity` and prove it holds `key`.
    pub fn new(identity: &[u8], key: &[u8]) -> Result<Self, ProtocolError> {
        let invalid = |name: &str, reason: String| ProtocolError::ParameterValueInvalid {
            name: name.to_string(),
            // Never the value: it is a credential.
            value: "(not shown)".to_string(),
            reason,
        };
        if identity.is_empty() || identity.len() > MAX_IDENTITY {
            return Err(invalid("identity", format!("1 to {MAX_IDENTITY} bytes")));
        }
        if key.is_empty() || key.len() > MAX_KEY {
            return Err(invalid("key", format!("1 to {MAX_KEY} bytes")));
        }
        let config = Config::builder()
            .with_crypto_provider(provider())
            .dtls13_cipher_suites(&[])
            .with_psk_client(identity.to_vec(), Arc::new(FixedKey(key.to_vec())))
            .handshake_timeout(std::time::Duration::from_secs(12))
            .build()
            .map_err(|e| ProtocolError::UnsupportedCommandEncoding(format!("DTLS: {e}")))?;
        let mut dtls = Dtls::new_12_psk(Arc::new(config), Instant::now());
        dtls.set_active(true);
        Ok(Self {
            dtls,
            connected: false,
            closed: false,
        })
    }

    /// Whether application data can be sent.
    pub fn is_connected(&self) -> bool {
        self.connected && !self.closed
    }

    /// Whether the session is over.
    pub fn is_closed(&self) -> bool {
        self.closed
    }

    /// Time went by. The first call starts the handshake.
    pub fn tick(&mut self) -> Step {
        self.after(|dtls| dtls.handle_timeout(Instant::now()))
    }

    /// A datagram arrived from the peer. One that is not a valid record is
    /// dropped, as RFC 6347 section 4.1.2.7 asks.
    pub fn receive(&mut self, datagram: &[u8]) -> Step {
        if datagram.is_empty() || datagram.len() > MAX_DATAGRAM {
            return self.after(|_| Ok(()));
        }
        self.after(|dtls| {
            dtls.handle_timeout(Instant::now())?;
            dtls.handle_packet(datagram)
        })
    }

    /// Send `data` as one record.
    pub fn send(&mut self, data: &[u8]) -> Result<Step, ProtocolError> {
        if !self.is_connected() {
            return Err(ProtocolError::UnsupportedCommandEncoding(
                "the DTLS session is not open".to_string(),
            ));
        }
        Ok(self.after(|dtls| {
            dtls.handle_timeout(Instant::now())?;
            dtls.send_application_data(data).map(|_| ())
        }))
    }

    /// Say goodbye. The datagrams returned carry the close_notify.
    pub fn close(&mut self) -> Step {
        let step = self.after(|dtls| dtls.close());
        self.closed = true;
        step
    }

    fn after(&mut self, act: impl FnOnce(&mut Dtls) -> Result<(), dimpl::Error>) -> Step {
        let mut step = Step {
            connected: self.connected,
            closed: self.closed,
            ..Step::default()
        };
        if self.closed {
            return step;
        }
        // Every error the library returns ends the session: garbage and
        // records that do not authenticate are dropped inside it.
        let failure = act(&mut self.dtls).err();
        let mut buffer = vec![0u8; MAX_DATAGRAM + 512];
        loop {
            match self.dtls.poll_output(&mut buffer) {
                Output::Packet(packet) => step.datagrams.push(packet.to_vec()),
                Output::ApplicationData(data) => step.received.push(data.to_vec()),
                Output::Connected => self.connected = true,
                Output::CloseNotify => self.closed = true,
                Output::Timeout(at) => {
                    let wait = at.saturating_duration_since(Instant::now()).as_millis();
                    step.wake_after_ms = u32::try_from(wait).unwrap_or(u32::MAX);
                    break;
                }
                Output::BufferTooSmall { needed } => {
                    if needed > 1 << 20 {
                        break;
                    }
                    buffer.resize(needed, 0);
                }
                _ => {}
            }
        }
        if let Some(error) = failure {
            self.closed = true;
            step.failure = Some(error.to_string());
        }
        step.connected = self.connected && !self.closed;
        step.closed = self.closed;
        step
    }
}

/// A server for one key, for tests that need the other end of a session. It
/// is the library's own server under the same primitives; the handshake has
/// also been run against OpenSSL (`tests/dtls_psk_openssl.rs`).
pub struct PskServer {
    dtls: Dtls,
}

struct KnownIdentity(Vec<u8>, Vec<u8>);

impl PskResolver for KnownIdentity {
    fn resolve(&self, identity: &[u8]) -> Option<Vec<u8>> {
        (identity == self.0).then(|| self.1.clone())
    }
}

impl PskServer {
    pub fn new(identity: &[u8], key: &[u8]) -> Result<Self, ProtocolError> {
        let resolver = Arc::new(KnownIdentity(identity.to_vec(), key.to_vec()));
        let config = Config::builder()
            .with_crypto_provider(provider())
            .dtls13_cipher_suites(&[])
            .with_psk_server(None, resolver)
            .build()
            .map_err(|e| ProtocolError::UnsupportedCommandEncoding(format!("DTLS: {e}")))?;
        Ok(Self {
            dtls: Dtls::new_12_psk(Arc::new(config), Instant::now()),
        })
    }

    /// Take a datagram in; `reply` answers each application record.
    pub fn receive(
        &mut self,
        datagram: &[u8],
        mut reply: impl FnMut(&[u8]) -> Vec<Vec<u8>>,
    ) -> Vec<Vec<u8>> {
        let mut out = Vec::new();
        if self.dtls.handle_timeout(Instant::now()).is_err()
            || self.dtls.handle_packet(datagram).is_err()
        {
            self.drain(&mut out);
            return out;
        }
        for data in self.drain(&mut out) {
            for answer in reply(&data) {
                let _ = self.dtls.send_application_data(&answer);
                self.drain(&mut out);
            }
        }
        out
    }

    fn drain(&mut self, out: &mut Vec<Vec<u8>>) -> Vec<Vec<u8>> {
        let mut received = Vec::new();
        let mut buffer = vec![0u8; MAX_DATAGRAM + 512];
        loop {
            match self.dtls.poll_output(&mut buffer) {
                Output::Packet(packet) => out.push(packet.to_vec()),
                Output::ApplicationData(data) => received.push(data.to_vec()),
                Output::Timeout(_) | Output::BufferTooSmall { .. } => return received,
                _ => {}
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(text: &str) -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&text[i..i + 2], 16).unwrap())
            .collect()
    }

    /// RFC 4231 test cases 1, 2 and 6 (a key longer than a block).
    #[test]
    fn hmac_matches_rfc_4231() {
        assert_eq!(
            hmac_sha256(&[0x0b; 20], b"Hi There").to_vec(),
            hex("b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7")
        );
        assert_eq!(
            hmac_sha256(b"Jefe", b"what do ya want for nothing?").to_vec(),
            hex("5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
        );
        assert_eq!(
            hmac_sha256(
                &[0xaa; 131],
                b"Test Using Larger Than Block-Size Key - Hash Key First"
            )
            .to_vec(),
            hex("60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54")
        );
    }

    /// Run both ends against each other until nothing is left to send.
    fn run(client: &mut PskSession, server: &mut PskServer, first: Step) -> Vec<Vec<u8>> {
        let mut received = first.received;
        let mut pending = first.datagrams;
        while let Some(datagram) = (!pending.is_empty()).then(|| pending.remove(0)) {
            for answer in server.receive(&datagram, |data| vec![data.to_vec()]) {
                let step = client.receive(&answer);
                pending.extend(step.datagrams);
                received.extend(step.received);
            }
        }
        received
    }

    #[test]
    fn a_shared_key_opens_a_session_both_ways() {
        let mut client = PskSession::new(b"Client_identity", b"0123456789abcdef").unwrap();
        let mut server = PskServer::new(b"Client_identity", b"0123456789abcdef").unwrap();
        assert!(client.send(b"early").is_err());
        let first = client.tick();
        run(&mut client, &mut server, first);
        assert!(client.is_connected());
        let sent = client.send(b"echo me").unwrap();
        // Nothing readable goes out.
        assert!(!sent.datagrams[0].windows(4).any(|w| w == b"echo"));
        assert_eq!(
            run(&mut client, &mut server, sent),
            vec![b"echo me".to_vec()]
        );
    }

    #[test]
    fn a_wrong_key_never_connects() {
        let mut client = PskSession::new(b"Client_identity", b"0123456789abcdeX").unwrap();
        let mut server = PskServer::new(b"Client_identity", b"0123456789abcdef").unwrap();
        let first = client.tick();
        run(&mut client, &mut server, first);
        assert!(!client.is_connected());
    }

    #[test]
    fn garbage_and_a_changed_record_are_dropped() {
        let mut client = PskSession::new(b"id", b"0123456789abcdef").unwrap();
        let mut server = PskServer::new(b"id", b"0123456789abcdef").unwrap();
        let first = client.tick();
        run(&mut client, &mut server, first);
        for junk in [&b""[..], b"hello", &[0x17; 40], &[0xFF; 200]] {
            let step = client.receive(junk);
            assert!(!step.closed && step.received.is_empty(), "{junk:?}");
        }
        let sent = client.send(b"one").unwrap();
        let mut answers = server.receive(&sent.datagrams[0], |d| vec![d.to_vec()]);
        let mut changed = answers[0].clone();
        *changed.last_mut().unwrap() ^= 1;
        assert!(client.receive(&changed).received.is_empty());
        // The untouched one still counts, and only once.
        let good = answers.remove(0);
        assert_eq!(client.receive(&good).received, vec![b"one".to_vec()]);
        assert!(client.receive(&good).received.is_empty());
    }

    #[test]
    fn a_credential_out_of_range_is_refused_without_being_quoted() {
        let error = PskSession::new(b"id", &[b's'; 65]).unwrap_err().to_string();
        assert!(!error.contains("sss"));
        assert!(PskSession::new(b"", b"key").is_err());
        assert!(PskSession::new(b"id", b"").is_err());
    }
}
