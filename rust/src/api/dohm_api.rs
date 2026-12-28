// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The Dohm Connect session's bridge (`protocol::dohm`). Dart owns the
//! connection; what the lines say is decided here.

use crate::protocol::dohm;
use flutter_rust_bridge::frb;

/// The command that asks a unit for its ID.
#[frb(sync)]
pub fn dohm_ask_id() -> Vec<u8> {
    dohm::ASK_ID.to_vec()
}

/// The ID in a reply, or `None` when it is some other reply.
#[frb(sync)]
pub fn dohm_device_id(reply: Vec<u8>) -> Option<String> {
    dohm::device_id(&reply)
}

/// An encoded command with the unit's ID in its place.
#[frb(sync)]
pub fn dohm_addressed(command: Vec<u8>, device_id: String) -> Vec<u8> {
    dohm::addressed(&command, &device_id)
}

/// Whether `reply` answers `sent`: true for yes, false for a refusal, `None`
/// for a reply to something else.
#[frb(sync)]
pub fn dohm_answers(sent: Vec<u8>, reply: Vec<u8>) -> Option<bool> {
    match dohm::answer(&sent, &reply) {
        dohm::Answer::Yes => Some(true),
        dohm::Answer::Refused => Some(false),
        dohm::Answer::Unrelated => None,
    }
}

#[frb(sync)]
pub fn dohm_is_off(command: Vec<u8>) -> bool {
    dohm::is_off(&command)
}
