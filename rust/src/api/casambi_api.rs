// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The Casambi session's bridge (`protocol::casambi`). Dart owns the
//! connection and holds the session's values for its lifetime; every byte of
//! crypto and framing is computed here.

use crate::protocol::casambi::{self, Envelope, Target};

/// Where the session lives on a node.
#[derive(Debug, Clone)]
pub struct CasambiChannelsDto {
    pub service_uuid: String,
    pub session_uuid: String,
}

#[flutter_rust_bridge::frb(sync)]
pub fn casambi_channels() -> CasambiChannelsDto {
    CasambiChannelsDto {
        service_uuid: casambi::SERVICE_UUID.to_string(),
        session_uuid: casambi::SESSION_UUID.to_string(),
    }
}

/// The network a node's manufacturer data says it is in, as 12 hex digits.
#[flutter_rust_bridge::frb(sync)]
pub fn casambi_advertised_network(company_id: u16, payload: Vec<u8>) -> Option<String> {
    casambi::advertised_network(company_id, &payload)
}

/// What a node said when its session characteristic was read.
#[derive(Debug, Clone)]
pub struct CasambiHelloDto {
    /// Whether the key is agreed first (Evolution) or signs as it is.
    pub evolution: bool,
    pub nonce: Vec<u8>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn casambi_read_hello(bytes: Vec<u8>) -> anyhow::Result<CasambiHelloDto> {
    let hello = casambi::read_hello(&bytes)?;
    Ok(CasambiHelloDto {
        evolution: hello.evolution,
        nonce: hello.nonce,
    })
}

/// A key agreed with an Evolution node. Ephemeral: nothing stores it.
#[derive(Debug, Clone)]
pub struct CasambiAgreementDto {
    pub transport_key: Vec<u8>,
    pub client_public: Vec<u8>,
    /// What to write back.
    pub reply: Vec<u8>,
}

/// Answer the public key an Evolution node opened with.
pub fn casambi_agree(node_packet: Vec<u8>) -> anyhow::Result<CasambiAgreementDto> {
    let agreed = casambi::agree(&node_packet)?;
    Ok(CasambiAgreementDto {
        transport_key: agreed.transport_key.to_vec(),
        client_public: agreed.client_public.to_vec(),
        reply: agreed.reply,
    })
}

/// The packet that starts a session: Classic's signed startup, or the proof
/// that we hold an Evolution network's key. It is packet number 1.
#[flutter_rust_bridge::frb(sync)]
pub fn casambi_sign_in(
    evolution: bool,
    network_key: Vec<u8>,
    key_id: u8,
    nonce: Vec<u8>,
    transport_key: Vec<u8>,
) -> anyhow::Result<Vec<u8>> {
    let network_key = key_of(&network_key)?;
    Ok(if evolution {
        casambi::authenticate(&network_key, key_id, &nonce, &key_of(&transport_key)?)?
    } else {
        casambi::classic_startup(&network_key, &nonce)?
    })
}

/// Check an Evolution node's decrypted answer to [`casambi_sign_in`].
#[flutter_rust_bridge::frb(sync)]
pub fn casambi_check_access(
    payload: Vec<u8>,
    network_key: Vec<u8>,
    client_public: Vec<u8>,
    transport_key: Vec<u8>,
) -> anyhow::Result<()> {
    let client_public: [u8; 64] = client_public
        .as_slice()
        .try_into()
        .map_err(|_| anyhow::anyhow!("a Casambi public key is 64 bytes"))?;
    casambi::check_access(
        &payload,
        &key_of(&network_key)?,
        &client_public,
        &key_of(&transport_key)?,
    )?;
    Ok(())
}

/// One decrypted Evolution packet.
#[derive(Debug, Clone)]
pub struct CasambiPacketDto {
    pub counter: u32,
    pub payload: Vec<u8>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn casambi_open(
    transport_key: Vec<u8>,
    nonce: Vec<u8>,
    last_counter: u32,
    frame: Vec<u8>,
) -> anyhow::Result<CasambiPacketDto> {
    let (counter, payload) = casambi::open(&key_of(&transport_key)?, &nonce, last_counter, &frame)?;
    Ok(CasambiPacketDto { counter, payload })
}

/// What part of the network an operation is for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CasambiTargetKind {
    Network,
    Unit,
    Group,
    Scene,
}

/// Seal the body a spec command rendered, addressed to one target.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn casambi_seal(
    evolution: bool,
    key: Vec<u8>,
    nonce: Vec<u8>,
    counter: u32,
    origin: u8,
    target_kind: CasambiTargetKind,
    target_id: u8,
    body: Vec<u8>,
) -> anyhow::Result<Vec<u8>> {
    let target = match target_kind {
        CasambiTargetKind::Network => Target::Network,
        CasambiTargetKind::Unit => Target::Unit(target_id),
        CasambiTargetKind::Group => Target::Group(target_id),
        CasambiTargetKind::Scene => Target::Scene(target_id),
    };
    let envelope = Envelope {
        key: &key_of(&key)?,
        nonce: &nonce,
        counter,
        origin,
        target,
    };
    Ok(casambi::seal(evolution, envelope, &body)?)
}

fn key_of(key: &[u8]) -> anyhow::Result<[u8; 16]> {
    key.try_into()
        .map_err(|_| anyhow::anyhow!("a Casambi key is 16 bytes"))
}
