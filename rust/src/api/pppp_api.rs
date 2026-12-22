// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//! PPPP for Dart, which has the socket and the clock
//! (`lib/services/pppp_link.dart`). See [`crate::protocol::pppp`].

use flutter_rust_bridge::frb;

use crate::protocol::pppp::{Session, State};

pub enum PpppState {
    Searching,
    Found,
    Open,
    Closed,
}

/// Bytes the device sent on one channel.
pub struct PpppData {
    pub channel: u8,
    pub bytes: Vec<u8>,
}

/// What came of a datagram: what to send back, and what it said.
pub struct PpppReceived {
    pub reply: Vec<Vec<u8>>,
    pub data: Vec<PpppData>,
}

/// The UDP port a device listens for a search on.
#[frb(sync)]
pub fn pppp_port() -> u16 {
    crate::protocol::pppp::PORT
}

#[frb(opaque)]
pub struct PpppSession(Session);

impl PpppSession {
    /// Fails when `device_id` is not one.
    #[frb(sync)]
    pub fn new(device_id: String) -> anyhow::Result<Self> {
        Ok(Self(Session::new(device_id.parse()?)))
    }

    #[frb(sync)]
    pub fn state(&self) -> PpppState {
        match self.0.state() {
            State::Searching => PpppState::Searching,
            State::Found => PpppState::Found,
            State::Open => PpppState::Open,
            State::Closed => PpppState::Closed,
        }
    }

    #[frb(sync)]
    pub fn tick(&self) -> Vec<Vec<u8>> {
        self.0.tick()
    }

    #[frb(sync)]
    pub fn send(&mut self, channel: u8, bytes: Vec<u8>) -> anyhow::Result<Vec<Vec<u8>>> {
        Ok(self.0.send(channel, &bytes)?)
    }

    #[frb(sync)]
    pub fn receive(&mut self, datagram: Vec<u8>) -> PpppReceived {
        let received = self.0.receive(&datagram);
        PpppReceived {
            reply: received.reply,
            data: received
                .data
                .into_iter()
                .map(|(channel, bytes)| PpppData { channel, bytes })
                .collect(),
        }
    }

    #[frb(sync)]
    pub fn close(&mut self) -> Vec<Vec<u8>> {
        self.0.close()
    }
}
