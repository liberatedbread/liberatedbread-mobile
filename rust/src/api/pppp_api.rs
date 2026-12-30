// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//! PPPP for Dart, which has the socket and the clock
//! (`lib/services/pppp_link.dart`). See [`crate::protocol::pppp`].

use std::net::Ipv4Addr;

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

/// The broadcast address of each network this machine is on, which takes its
/// netmask to know: something Dart does not say. Empty when that fails.
#[frb(sync)]
pub fn lan_broadcast_addresses() -> Vec<String> {
    let mut out: Vec<String> = if_addrs::get_if_addrs()
        .unwrap_or_default()
        .into_iter()
        .filter_map(|interface| match interface.addr {
            if_addrs::IfAddr::V4(v4) if !v4.ip.is_loopback() && !v4.ip.is_link_local() => {
                broadcast_of(v4.ip, v4.netmask)
            }
            _ => None,
        })
        .map(|address| address.to_string())
        .collect();
    out.sort();
    out.dedup();
    out
}

/// None for a link to one other machine, as a VPN's is: nobody else is there.
fn broadcast_of(ip: Ipv4Addr, netmask: Ipv4Addr) -> Option<Ipv4Addr> {
    let host = !u32::from(netmask);
    (host > 1 && host != u32::MAX).then(|| Ipv4Addr::from(u32::from(ip) | host))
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_broadcast_address_follows_the_netmask() {
        let of = |ip: [u8; 4], mask: [u8; 4]| broadcast_of(ip.into(), mask.into());
        assert_eq!(
            of([192, 168, 1, 78], [255, 255, 255, 0]),
            Some([192, 168, 1, 255].into())
        );
        // A network wider than most, where the usual guess of a /24 is wrong.
        assert_eq!(
            of([10, 69, 3, 4], [255, 255, 0, 0]),
            Some([10, 69, 255, 255].into())
        );
        for single in [[255, 255, 255, 255], [255, 255, 255, 254], [0, 0, 0, 0]] {
            assert_eq!(of([10, 8, 0, 2], single), None);
        }
    }
}
