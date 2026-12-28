// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The bridge to `protocol::ble_session`. Dart owns the connection and moves
//! the bytes; the keys, the counters and every decision stay on this side.

use std::collections::HashMap;
use std::sync::{Mutex, MutexGuard};

use flutter_rust_bridge::frb;

use crate::protocol::ble_session::{self, Handler, Session, Setup, Step};

/// A value a person has to give before a session can open.
#[derive(Debug, Clone)]
pub struct BleSessionCredentialDto {
    pub name: String,
    pub description: String,
}

/// How far a device is from opening its session.
#[derive(Debug, Clone)]
pub struct BleSessionSetupDto {
    /// What [`BleSession::open`] wants.
    pub handler: u8,
    /// What has still to be given. With nothing here and no `problem`, the
    /// session can open.
    pub missing: Vec<BleSessionCredentialDto>,
    /// What is wrong with a value that was given.
    pub problem: Option<String>,
    /// The spec's variant this device turns out to be. Kept beside the
    /// credentials, under [`ble_session_variant_name`].
    pub variant: Option<String>,
}

/// `None` for a device that needs no session.
pub fn ble_session_setup(
    spec_yaml: String,
    held: HashMap<String, String>,
    device_id: String,
) -> anyhow::Result<Option<BleSessionSetupDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(
        ble_session::setup(&spec, &held, &device_id).map(|(handler, setup)| {
            let mut dto = BleSessionSetupDto {
                handler: handler as u8,
                missing: Vec::new(),
                problem: None,
                variant: None,
            };
            match setup {
                Setup::Missing(missing) => {
                    dto.missing = missing
                        .into_iter()
                        .map(|c| BleSessionCredentialDto {
                            name: c.name.to_string(),
                            description: c.description.to_string(),
                        })
                        .collect();
                }
                Setup::Invalid(why) => dto.problem = Some(why),
                Setup::Ready { variant } => dto.variant = variant,
            }
            dto
        }),
    )
}

/// The name the variant is kept under.
#[frb(sync)]
pub fn ble_session_variant_name() -> String {
    ble_session::VARIANT.to_string()
}

/// Whether `bytes` are a command for a session, and so never for a radio.
#[frb(sync)]
pub fn ble_session_is_body(bytes: Vec<u8>) -> bool {
    ble_session::is_session_body(&bytes)
}

#[derive(Debug, Clone)]
pub struct BleSessionChannelDto {
    pub service_uuid: String,
    pub characteristic_uuid: String,
}

/// Every characteristic a session's state is read from.
#[frb(sync)]
pub fn ble_session_state_channels() -> Vec<BleSessionChannelDto> {
    ble_session::STATE_CHANNELS
        .iter()
        .map(|(service, characteristic)| BleSessionChannelDto {
            service_uuid: service.to_string(),
            characteristic_uuid: characteristic.to_string(),
        })
        .collect()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BleSessionStepKind {
    Subscribe,
    /// Read `characteristic`, and hand the bytes to `on_read`.
    Read,
    Write,
    /// Do nothing at all for `ms`.
    Sleep,
    /// Wait for something to arrive. After `ms` from when this `id` was first
    /// seen, call `on_timeout`.
    Wait,
    /// Wait for something to arrive, however long it takes.
    Idle,
    /// Over, for the reason in `message`.
    Failed,
}

/// One step. Only the fields its kind names mean anything.
#[derive(Debug, Clone)]
pub struct BleSessionStepDto {
    pub kind: BleSessionStepKind,
    pub characteristic: String,
    pub bytes: Vec<u8>,
    pub id: u32,
    pub ms: u32,
    pub message: String,
}

#[derive(Debug, Clone)]
pub struct BleSessionOutcomeDto {
    pub job: u32,
    pub error: Option<String>,
}

#[derive(Debug, Clone)]
pub struct BleSessionStateDto {
    pub characteristic_uuid: String,
    pub value: Vec<u8>,
}

/// One connection's session.
#[frb(opaque)]
pub struct BleSession {
    session: Mutex<Session>,
}

impl BleSession {
    #[frb(sync)]
    pub fn open(
        protocol: u8,
        held: HashMap<String, String>,
        device_id: String,
        utc_offset_minutes: i16,
    ) -> anyhow::Result<BleSession> {
        let handler = Handler::from_id(protocol)
            .ok_or_else(|| anyhow::anyhow!("This device cannot be driven from this phone."))?;
        Session::new(handler, &held, &device_id, utc_offset_minutes)
            .map(|session| BleSession {
                session: Mutex::new(session),
            })
            .map_err(|why| anyhow::anyhow!(why))
    }

    fn lock(&self) -> MutexGuard<'_, Session> {
        self.session
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    /// The service every step's characteristic is on.
    #[frb(sync)]
    pub fn service_uuid(&self) -> String {
        self.lock().service().to_string()
    }

    #[frb(sync)]
    pub fn is_ready(&self) -> bool {
        self.lock().is_ready()
    }

    /// Take a command. The number names it in `take_outcomes`.
    #[frb(sync)]
    pub fn submit(&self, body: Vec<u8>) -> anyhow::Result<u32> {
        self.lock()
            .submit(&body)
            .map_err(|why| anyhow::anyhow!(why))
    }

    #[frb(sync)]
    pub fn next_step(&self) -> BleSessionStepDto {
        let mut dto = BleSessionStepDto {
            kind: BleSessionStepKind::Idle,
            characteristic: String::new(),
            bytes: Vec::new(),
            id: 0,
            ms: 0,
            message: String::new(),
        };
        match self.lock().next_step() {
            Step::Subscribe { characteristic } => {
                dto.kind = BleSessionStepKind::Subscribe;
                dto.characteristic = characteristic.to_string();
            }
            Step::Read { characteristic } => {
                dto.kind = BleSessionStepKind::Read;
                dto.characteristic = characteristic.to_string();
            }
            Step::Write {
                characteristic,
                bytes,
            } => {
                dto.kind = BleSessionStepKind::Write;
                dto.characteristic = characteristic.to_string();
                dto.bytes = bytes;
            }
            Step::Sleep { ms } => {
                dto.kind = BleSessionStepKind::Sleep;
                dto.ms = ms;
            }
            Step::Wait { id, ms } => {
                dto.kind = BleSessionStepKind::Wait;
                dto.id = id;
                dto.ms = ms;
            }
            Step::Idle => {}
            Step::Failed { message } => {
                dto.kind = BleSessionStepKind::Failed;
                dto.message = message;
            }
        }
        dto
    }

    #[frb(sync)]
    pub fn on_read(&self, characteristic: String, bytes: Vec<u8>) {
        self.lock().on_read(&characteristic, &bytes);
    }

    #[frb(sync)]
    pub fn on_notify(&self, characteristic: String, bytes: Vec<u8>) {
        self.lock().on_notify(&characteristic, &bytes);
    }

    #[frb(sync)]
    pub fn on_timeout(&self, id: u32) {
        self.lock().on_timeout(id);
    }

    /// A step could not be done, or the link is gone.
    #[frb(sync)]
    pub fn fail(&self, message: String) {
        self.lock().fail(message);
    }

    /// The commands that have finished since this was last called.
    #[frb(sync)]
    pub fn take_outcomes(&self) -> Vec<BleSessionOutcomeDto> {
        self.lock()
            .outcomes()
            .into_iter()
            .map(|o| BleSessionOutcomeDto {
                job: o.job,
                error: o.error,
            })
            .collect()
    }

    /// The states learned since this was last called.
    #[frb(sync)]
    pub fn take_states(&self) -> Vec<BleSessionStateDto> {
        self.lock()
            .states()
            .into_iter()
            .map(|s| BleSessionStateDto {
                characteristic_uuid: s.characteristic.to_string(),
                value: s.value,
            })
            .collect()
    }
}
