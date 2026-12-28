// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The Hunter NODE-BT session's bridge (`protocol::hunter_node`). Dart owns
//! the connection and the PIN's storage; every packet is made and judged
//! here. No error raised here repeats the PIN or a login packet.

use crate::protocol::hunter_node::{self, RequestKind};
use flutter_rust_bridge::frb;

/// What a request does to the valves.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HunterRequestKind {
    Read,
    Start,
    Stop,
}

impl From<HunterRequestKind> for RequestKind {
    fn from(kind: HunterRequestKind) -> Self {
        match kind {
            HunterRequestKind::Read => Self::Read,
            HunterRequestKind::Start => Self::Start,
            HunterRequestKind::Stop => Self::Stop,
        }
    }
}

/// What `body` asks a controller to do, or `None` when it is no request this
/// app sends.
#[frb(sync)]
pub fn hunter_request_kind(body: Vec<u8>) -> Option<HunterRequestKind> {
    Some(match hunter_node::request_kind(&body)? {
        RequestKind::Read => HunterRequestKind::Read,
        RequestKind::Start => HunterRequestKind::Start,
        RequestKind::Stop => HunterRequestKind::Stop,
    })
}

/// Whether one whole reply answers a request of `kind`: true for accepted,
/// false for refused, `None` for a reply to something else.
#[frb(sync)]
pub fn hunter_reply_accepts(
    kind: HunterRequestKind,
    reply: Vec<u8>,
) -> anyhow::Result<Option<bool>> {
    Ok(hunter_node::reply_accepts(kind.into(), &reply)?)
}

/// Whether `pin` is four digits.
#[frb(sync)]
pub fn hunter_pin_is_valid(pin: String) -> bool {
    hunter_node::parse_pin(&pin).is_some()
}

#[frb(sync)]
pub fn hunter_login_request() -> Vec<u8> {
    hunter_node::login_request().to_vec()
}

/// The packet answering `challenge`, or `None` to ask for a new challenge.
#[frb(sync)]
pub fn hunter_login_response(pin: String, challenge: Vec<u8>) -> anyhow::Result<Option<Vec<u8>>> {
    let pin = hunter_node::parse_pin(&pin)
        .ok_or_else(|| anyhow::anyhow!("a controller PIN is four digits"))?;
    Ok(hunter_node::login_response(pin, &challenge)?.map(|packet| packet.to_vec()))
}

/// Whether the controller took the PIN.
#[frb(sync)]
pub fn hunter_login_accepted(result: Vec<u8>) -> anyhow::Result<bool> {
    Ok(hunter_node::login_accepted(&result)?)
}
