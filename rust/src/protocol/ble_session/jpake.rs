// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! EC-JPAKE on P-256, as mbedTLS and `easee-charge-max.yaml`
//! (`protocol_details.authentication.ec_jpake`) write it down: RFC 8236's
//! exchange with the Schnorr proofs of RFC 8235 over SHA-256. The curve is
//! `p256`'s; what is here is the message layout and the order of the steps.
//!
//! Both sides are written, because the client can only be shown to be right
//! against a server.

use p256::elliptic_curve::ops::Reduce;
use p256::elliptic_curve::sec1::ToSec1Point;
use p256::elliptic_curve::PrimeField;
use p256::{FieldBytes, ProjectivePoint, PublicKey, Scalar};
use sha2::{Digest, Sha256};

/// An uncompressed point.
const POINT: usize = 65;
/// `named_curve`, secp256r1: what the server puts before its second message.
const CURVE: [u8; 3] = [3, 0, 23];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    /// The message stops short: more may be on its way.
    Incomplete,
    /// It is not a message this exchange allows.
    Invalid(&'static str),
}

/// Which end of the exchange a party is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role {
    Client,
    Server,
}

impl Role {
    fn identity(self) -> &'static [u8] {
        match self {
            Role::Client => b"client",
            Role::Server => b"server",
        }
    }

    fn peer(self) -> Self {
        match self {
            Role::Client => Role::Server,
            Role::Server => Role::Client,
        }
    }
}

struct Reader<'a>(&'a [u8]);

impl<'a> Reader<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8], Error> {
        let (head, tail) = self.0.split_at_checked(n).ok_or(Error::Incomplete)?;
        self.0 = tail;
        Ok(head)
    }

    fn point(&mut self) -> Result<ProjectivePoint, Error> {
        if self.take(1)?[0] as usize != POINT {
            return Err(Error::Invalid("a point has the wrong length"));
        }
        let bytes = self.take(POINT)?;
        if bytes[0] != 4 {
            return Err(Error::Invalid("a point is in the wrong form"));
        }
        // Refuses a point off the curve, and the point at infinity.
        PublicKey::from_sec1_bytes(bytes)
            .map(|key| key.to_projective())
            .map_err(|_| Error::Invalid("a point is not on the curve"))
    }

    fn scalar(&mut self) -> Result<Scalar, Error> {
        let length = self.take(1)?[0] as usize;
        if !(1..=32).contains(&length) {
            return Err(Error::Invalid("a proof has the wrong length"));
        }
        let mut wide = FieldBytes::default();
        wide[32 - length..].copy_from_slice(self.take(length)?);
        Option::from(Scalar::from_repr(wide)).ok_or(Error::Invalid("a proof is out of range"))
    }

    fn end(&self) -> Result<(), Error> {
        if self.0.is_empty() {
            Ok(())
        } else {
            Err(Error::Invalid("the message has bytes left over"))
        }
    }
}

fn encoded(point: &ProjectivePoint) -> Result<[u8; POINT], Error> {
    // The point at infinity encodes to one byte, and is refused here.
    point
        .to_affine()
        .to_sec1_point(false)
        .as_bytes()
        .try_into()
        .map_err(|_| Error::Invalid("the exchange came to nothing"))
}

fn push_point(out: &mut Vec<u8>, point: &ProjectivePoint) -> Result<(), Error> {
    out.push(POINT as u8);
    out.extend_from_slice(&encoded(point)?);
    Ok(())
}

/// Minimal big-endian, and zero as one zero byte.
fn push_scalar(out: &mut Vec<u8>, scalar: &Scalar) {
    let bytes = scalar.to_repr();
    let skip = bytes.iter().take_while(|b| **b == 0).count().min(31);
    out.push((32 - skip) as u8);
    out.extend_from_slice(&bytes[skip..]);
}

/// A uniformly random scalar in `[1, n-1]`.
fn random_scalar() -> Result<Scalar, Error> {
    for _ in 0..64 {
        let mut bytes = FieldBytes::default();
        getrandom::fill(&mut bytes).map_err(|_| Error::Invalid("no random numbers"))?;
        let scalar: Option<Scalar> = Scalar::from_repr(bytes).into();
        if let Some(scalar) = scalar.filter(|s| *s != Scalar::ZERO) {
            return Ok(scalar);
        }
    }
    Err(Error::Invalid("no random numbers"))
}

fn challenge(
    generator: &ProjectivePoint,
    commitment: &ProjectivePoint,
    public: &ProjectivePoint,
    identity: &[u8],
) -> Result<Scalar, Error> {
    let mut hash = Sha256::new();
    for point in [generator, commitment, public] {
        hash.update((POINT as u32).to_be_bytes());
        hash.update(encoded(point)?);
    }
    hash.update((identity.len() as u32).to_be_bytes());
    hash.update(identity);
    let digest: [u8; 32] = hash.finalize().into();
    Ok(<Scalar as Reduce<FieldBytes>>::reduce(&digest.into()))
}

/// `public`, and the proof that whoever sends it knows its secret.
fn push_key(
    out: &mut Vec<u8>,
    generator: &ProjectivePoint,
    secret: &Scalar,
    identity: &[u8],
) -> Result<ProjectivePoint, Error> {
    let public = *generator * *secret;
    let nonce = random_scalar()?;
    let commitment = *generator * nonce;
    let h = challenge(generator, &commitment, &public, identity)?;
    push_point(out, &public)?;
    push_point(out, &commitment)?;
    push_scalar(out, &(nonce - *secret * h));
    Ok(public)
}

fn read_key(
    reader: &mut Reader<'_>,
    generator: &ProjectivePoint,
    identity: &[u8],
) -> Result<ProjectivePoint, Error> {
    let public = reader.point()?;
    let commitment = reader.point()?;
    let r = reader.scalar()?;
    let h = challenge(generator, &commitment, &public, identity)?;
    if public * h + *generator * r != commitment {
        return Err(Error::Invalid("a proof does not hold"));
    }
    Ok(public)
}

/// One party, holding its two ephemeral secrets and the PIN.
pub struct Party {
    role: Role,
    own: [Scalar; 2],
    own_public: [ProjectivePoint; 2],
    pin: Scalar,
    peer: Option<[ProjectivePoint; 2]>,
}

impl Party {
    pub fn new(role: Role, pin: &[u8]) -> Result<Self, Error> {
        Self::with_secrets(role, pin, [random_scalar()?, random_scalar()?])
    }

    fn with_secrets(role: Role, pin: &[u8], own: [Scalar; 2]) -> Result<Self, Error> {
        // The PIN's bytes are one big-endian number, taken modulo the order.
        let base = Scalar::from(256u64);
        let pin = pin
            .iter()
            .fold(Scalar::ZERO, |acc, b| acc * base + Scalar::from(*b as u64));
        if pin == Scalar::ZERO {
            return Err(Error::Invalid("the PIN is empty"));
        }
        Ok(Self {
            role,
            own_public: own.map(|x| ProjectivePoint::GENERATOR * x),
            own,
            pin,
            peer: None,
        })
    }

    pub fn round_one(&self) -> Result<Vec<u8>, Error> {
        let mut out = Vec::with_capacity(330);
        for secret in &self.own {
            push_key(
                &mut out,
                &ProjectivePoint::GENERATOR,
                secret,
                self.role.identity(),
            )?;
        }
        Ok(out)
    }

    /// The peer's two keys. [`Error::Incomplete`] leaves this party as it was.
    pub fn read_round_one(&mut self, message: &[u8]) -> Result<(), Error> {
        let mut reader = Reader(message);
        let identity = self.role.peer().identity();
        let first = read_key(&mut reader, &ProjectivePoint::GENERATOR, identity)?;
        let second = read_key(&mut reader, &ProjectivePoint::GENERATOR, identity)?;
        reader.end()?;
        self.peer = Some([first, second]);
        Ok(())
    }

    fn peers(&self) -> Result<[ProjectivePoint; 2], Error> {
        self.peer
            .ok_or(Error::Invalid("the second message came first"))
    }

    pub fn round_two(&self) -> Result<Vec<u8>, Error> {
        let [first, second] = self.peers()?;
        let generator = first + second + self.own_public[0];
        let mut out = Vec::with_capacity(168);
        if self.role == Role::Server {
            out.extend_from_slice(&CURVE);
        }
        push_key(
            &mut out,
            &generator,
            &(self.own[1] * self.pin),
            self.role.identity(),
        )?;
        Ok(out)
    }

    /// The peer's second message, and the session key it leads to. The key is
    /// the same on both sides only if both had the same PIN.
    pub fn read_round_two(&self, message: &[u8]) -> Result<[u8; 32], Error> {
        let [first, second] = self.peers()?;
        let mut reader = Reader(message);
        if self.role == Role::Client && reader.take(CURVE.len())? != CURVE {
            return Err(Error::Invalid("the peer chose another curve"));
        }
        let generator = self.own_public[0] + self.own_public[1] + first;
        let public = read_key(&mut reader, &generator, self.role.peer().identity())?;
        reader.end()?;
        let shared = (public - second * (self.own[1] * self.pin)) * self.own[1];
        Ok(Sha256::digest(&encoded(&shared)?[1..33]).into())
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

    fn scalar(text: &str) -> Scalar {
        Scalar::from_repr(FieldBytes::try_from(hex(text).as_slice()).unwrap()).unwrap()
    }

    /// The spec's reference values, which are mbedTLS's own test.
    fn reference() -> serde_yaml::Value {
        let spec = std::fs::read_to_string(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../vendor/protocol-specs/device-specs/devices/easee-charge-max.yaml"
        ))
        .unwrap();
        let spec: serde_yaml::Value = serde_yaml::from_str(&spec).unwrap();
        spec["protocol_details"]["authentication"]["ec_jpake"]["reference_vectors"].clone()
    }

    fn reference_client() -> (Party, serde_yaml::Value) {
        let v = reference();
        let text = |name: &str| v[name].as_str().unwrap().to_string();
        let party = Party::with_secrets(
            Role::Client,
            &hex(&text("password_hex")),
            [scalar(&text("x1_hex")), scalar(&text("x2_hex"))],
        )
        .unwrap();
        (party, v)
    }

    #[test]
    fn the_reference_exchange_gives_the_reference_key() {
        let (mut client, v) = reference_client();
        client
            .read_round_one(&hex(v["srv_one_hex"].as_str().unwrap()))
            .unwrap();
        let key = client
            .read_round_two(&hex(v["srv_two_hex"].as_str().unwrap()))
            .unwrap();
        assert_eq!(key.as_slice(), hex(v["expected_pms_hex"].as_str().unwrap()));
    }

    fn exchange(client_pin: &[u8], server_pin: &[u8]) -> ([u8; 32], [u8; 32]) {
        let mut client = Party::new(Role::Client, client_pin).unwrap();
        let mut server = Party::new(Role::Server, server_pin).unwrap();
        server.read_round_one(&client.round_one().unwrap()).unwrap();
        client.read_round_one(&server.round_one().unwrap()).unwrap();
        (
            client.read_round_two(&server.round_two().unwrap()).unwrap(),
            server.read_round_two(&client.round_two().unwrap()).unwrap(),
        )
    }

    #[test]
    fn both_sides_agree_only_on_the_same_pin() {
        for _ in 0..4 {
            let (client, server) = exchange(b"1234", b"1234");
            assert_eq!(client, server);
        }
        let (client, server) = exchange(b"1234", b"1235");
        assert_ne!(client, server);
    }

    #[test]
    fn a_long_pin_is_reduced_and_an_empty_one_refused() {
        let (client, server) = exchange(&[b'9'; 40], &[b'9'; 40]);
        assert_eq!(client, server);
        assert!(Party::new(Role::Client, b"").is_err());
        assert!(Party::new(Role::Client, &[0, 0]).is_err());
    }

    #[test]
    fn a_message_in_pieces_is_incomplete_until_it_is_whole() {
        let (mut client, v) = reference_client();
        let one = hex(v["srv_one_hex"].as_str().unwrap());
        for cut in 0..one.len() {
            assert_eq!(
                client.read_round_one(&one[..cut]),
                Err(Error::Incomplete),
                "{cut}"
            );
        }
        let long = [&one[..], &[0]].concat();
        assert!(matches!(
            client.read_round_one(&long),
            Err(Error::Invalid(_))
        ));
        client.read_round_one(&one).unwrap();
    }

    #[test]
    fn one_changed_byte_anywhere_is_refused() {
        let (mut client, v) = reference_client();
        let one = hex(v["srv_one_hex"].as_str().unwrap());
        let two = hex(v["srv_two_hex"].as_str().unwrap());
        for at in 0..one.len() {
            let mut bad = one.clone();
            bad[at] ^= 1;
            assert!(client.read_round_one(&bad).is_err(), "round one, byte {at}");
        }
        client.read_round_one(&one).unwrap();
        for at in 0..two.len() {
            let mut bad = two.clone();
            bad[at] ^= 1;
            assert!(client.read_round_two(&bad).is_err(), "round two, byte {at}");
        }
    }

    #[test]
    fn a_reflected_message_is_refused() {
        // Our own proofs name us, not the peer.
        let mut client = Party::new(Role::Client, b"1234").unwrap();
        let own = client.round_one().unwrap();
        assert!(matches!(
            client.read_round_one(&own),
            Err(Error::Invalid(_))
        ));
        assert!(client.round_two().is_err());
    }
}
