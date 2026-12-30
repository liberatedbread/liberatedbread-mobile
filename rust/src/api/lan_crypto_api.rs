// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The bridge to the LAN protocols that hold an encrypted conversation: an
//! Android TV's remote, an IKEA gateway's DTLS and a Tuya device's data
//! points. Each session is an opaque handle Dart feeds with what its socket
//! received. The keys go in once and never come back out.

use std::collections::{BTreeMap, HashMap};
use std::sync::{Mutex, MutexGuard, PoisonError};

use crate::protocol::{android_tv, coap, tradfri, tuya_control};

/// A panic elsewhere poisons nothing here worth refusing to use.
fn held<T>(session: &Mutex<T>) -> MutexGuard<'_, T> {
    session.lock().unwrap_or_else(PoisonError::into_inner)
}

// ── Android TV ──────────────────────────────────────────────────────────────

/// The certificate a television knows this phone by, and its key, as PEM.
pub struct AndroidTvIdentityDto {
    pub certificate_pem: String,
    pub private_key_pem: String,
}

/// Make one. Takes seconds, so it runs off the UI isolate.
pub fn android_tv_make_identity() -> anyhow::Result<AndroidTvIdentityDto> {
    let made = android_tv::generate_identity()?;
    Ok(AndroidTvIdentityDto {
        certificate_pem: made.certificate_pem,
        private_key_pem: made.private_key_pem,
    })
}

/// What a television is recognised by after pairing, from its certificate in
/// DER. `None` for a certificate that holds no RSA key.
#[flutter_rust_bridge::frb(sync)]
pub fn android_tv_server_key(certificate: Vec<u8>) -> Option<String> {
    android_tv::server_key_fingerprint(&certificate)
}

/// How far a pairing has got.
pub enum AndroidTvPairingState {
    Opening,
    /// The television is showing its code.
    CodeShown,
    Proving,
    Paired,
    /// The code is not the one on the screen. Nothing was sent.
    WrongCode,
    /// The television turned the code down.
    CodeRefused,
    /// Anything else went wrong; `detail` says what.
    Failed,
}

pub struct AndroidTvPairingStepDto {
    pub send: Vec<u8>,
    pub state: AndroidTvPairingState,
    pub detail: String,
}

/// One pairing over one TLS connection.
#[flutter_rust_bridge::frb(opaque)]
pub struct AndroidTvPairing(Mutex<android_tv::Pairing>);

fn pairing_step(
    result: Result<android_tv::PairingStep, android_tv::PairingError>,
) -> AndroidTvPairingStepDto {
    use android_tv::{PairingError, PairingStage};
    let (send, state, detail) = match result {
        Ok(step) => {
            let state = match step.stage {
                PairingStage::Opening => AndroidTvPairingState::Opening,
                PairingStage::CodeShown => AndroidTvPairingState::CodeShown,
                PairingStage::Proving => AndroidTvPairingState::Proving,
                PairingStage::Paired => AndroidTvPairingState::Paired,
            };
            (step.send, state, String::new())
        }
        Err(PairingError::WrongCode) => {
            (Vec::new(), AndroidTvPairingState::WrongCode, String::new())
        }
        Err(PairingError::CodeRefused) => (
            Vec::new(),
            AndroidTvPairingState::CodeRefused,
            String::new(),
        ),
        Err(PairingError::Refused(why)) => (Vec::new(), AndroidTvPairingState::Failed, why),
    };
    AndroidTvPairingStepDto {
        send,
        state,
        detail,
    }
}

impl AndroidTvPairing {
    /// `server_certificate` is the DER the television presented.
    #[flutter_rust_bridge::frb(sync)]
    pub fn open(
        client_certificate_pem: String,
        server_certificate: Vec<u8>,
    ) -> anyhow::Result<AndroidTvPairing> {
        android_tv::Pairing::new(&client_certificate_pem, &server_certificate)
            .map(|pairing| AndroidTvPairing(Mutex::new(pairing)))
            .ok_or_else(|| anyhow::anyhow!("a certificate holds no RSA key"))
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn hello(&self, client_name: String) -> Vec<u8> {
        held(&self.0).hello(&client_name)
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn receive(&self, data: Vec<u8>) -> AndroidTvPairingStepDto {
        pairing_step(held(&self.0).receive(&data))
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn enter_code(&self, code: String) -> AndroidTvPairingStepDto {
        let mut pairing = held(&self.0);
        let sent = pairing.enter_code(&code);
        let stage = pairing.stage();
        pairing_step(sent.map(|send| android_tv::PairingStep { send, stage }))
    }
}

pub struct AndroidTvStepDto {
    pub send: Vec<u8>,
    pub ready: bool,
    pub readings: HashMap<String, String>,
    pub complained: bool,
}

/// One remote session over one TLS connection.
#[flutter_rust_bridge::frb(opaque)]
pub struct AndroidTvSession(Mutex<android_tv::RemoteSession>);

impl AndroidTvSession {
    #[flutter_rust_bridge::frb(sync)]
    pub fn open() -> AndroidTvSession {
        AndroidTvSession(Mutex::new(android_tv::RemoteSession::new()))
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn receive(&self, data: Vec<u8>) -> anyhow::Result<AndroidTvStepDto> {
        let step = held(&self.0).receive(&data)?;
        Ok(AndroidTvStepDto {
            send: step.send,
            ready: step.ready,
            readings: step.readings.into_iter().collect(),
            complained: step.complained,
        })
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn press(&self, command_name: String) -> anyhow::Result<Vec<u8>> {
        Ok(held(&self.0).press(&command_name)?)
    }

    /// Open the app a link or a package name belongs to.
    #[flutter_rust_bridge::frb(sync)]
    pub fn launch(&self, app_link: String) -> anyhow::Result<Vec<u8>> {
        Ok(held(&self.0).launch(&app_link)?)
    }
}

// ── IKEA TRÅDFRI ────────────────────────────────────────────────────────────

pub struct TradfriRequestDto {
    pub method: u8,
    pub path: String,
    pub body: String,
}

impl From<tradfri::Request> for TradfriRequestDto {
    fn from(request: tradfri::Request) -> Self {
        Self {
            method: request.code,
            path: request.path,
            body: request.body,
        }
    }
}

pub struct TradfriReplyDto {
    /// `2.05`, or empty when the gateway reset the request.
    pub code: String,
    pub success: bool,
    pub payload: Vec<u8>,
}

pub struct TradfriStepDto {
    pub datagrams: Vec<Vec<u8>>,
    pub connected: bool,
    pub closed: bool,
    pub failure: Option<String>,
    pub wake_after_ms: u32,
    pub reply: Option<TradfriReplyDto>,
}

impl From<tradfri::GatewayStep> for TradfriStepDto {
    fn from(step: tradfri::GatewayStep) -> Self {
        Self {
            datagrams: step.datagrams,
            connected: step.connected,
            closed: step.closed,
            failure: step.failure,
            wake_after_ms: step.wake_after_ms,
            reply: step.reply.map(|reply| TradfriReplyDto {
                code: match reply.code {
                    coap::code::EMPTY => String::new(),
                    code => coap::code::dotted(code),
                },
                success: coap::code::class(reply.code) == 2,
                payload: reply.payload,
            }),
        }
    }
}

pub enum TradfriItemKind {
    Light,
    Outlet,
    Blind,
    Group,
    Other,
}

/// One device or group. Brightness is 0-254, a blind's position percent open.
pub struct TradfriItemDto {
    pub id: u32,
    pub name: String,
    pub kind: TradfriItemKind,
    pub reachable: bool,
    pub is_on: Option<bool>,
    pub brightness: Option<u32>,
    pub mireds: Option<u32>,
    pub has_colour: bool,
    pub percent_open: Option<u32>,
    pub battery_percent: Option<u32>,
    /// The scene a group was last given.
    pub current_scene: Option<u32>,
    pub model: String,
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_default_port() -> u16 {
    tradfri::PORT
}

/// Characters in the label's security code.
#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_security_code_length() -> u32 {
    tradfri::SECURITY_CODE_LEN as u32
}

/// The identity a session keyed with the security code presents.
#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_bootstrap_identity() -> String {
    tradfri::BOOTSTRAP_IDENTITY.to_string()
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_new_identity() -> anyhow::Result<String> {
    Ok(tradfri::new_identity()?)
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_enrol_request(identity: String) -> TradfriRequestDto {
    tradfri::enrol(&identity).into()
}

/// The key the gateway issued, a secret.
#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_read_enrolment(payload: Vec<u8>) -> anyhow::Result<String> {
    Ok(tradfri::read_enrolment(&payload)?)
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_list_request(groups: bool) -> TradfriRequestDto {
    tradfri::list(groups).into()
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_read_request(groups: bool, id: u32) -> TradfriRequestDto {
    tradfri::read(groups, id).into()
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_list_scenes_request(group_id: u32) -> TradfriRequestDto {
    tradfri::list_scenes(group_id).into()
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_read_scene_request(group_id: u32, scene_id: u32) -> TradfriRequestDto {
    tradfri::read_scene(group_id, scene_id).into()
}

/// `None` for a scene without a name.
#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_read_scene_name(payload: Vec<u8>) -> anyhow::Result<Option<String>> {
    Ok(tradfri::read_scene_name(&payload)?)
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_read_ids(payload: Vec<u8>) -> anyhow::Result<Vec<u32>> {
    Ok(tradfri::read_ids(&payload)?)
}

#[flutter_rust_bridge::frb(sync)]
pub fn tradfri_read_item(payload: Vec<u8>, id: u32, group: bool) -> anyhow::Result<TradfriItemDto> {
    let item = tradfri::read_item(&payload, id, group)?;
    Ok(TradfriItemDto {
        id: item.id,
        name: item.name,
        kind: match item.kind {
            tradfri::ItemKind::Light => TradfriItemKind::Light,
            tradfri::ItemKind::Outlet => TradfriItemKind::Outlet,
            tradfri::ItemKind::Blind => TradfriItemKind::Blind,
            tradfri::ItemKind::Group => TradfriItemKind::Group,
            tradfri::ItemKind::Other => TradfriItemKind::Other,
        },
        reachable: item.reachable,
        is_on: item.on,
        brightness: item.brightness,
        mireds: item.mireds,
        has_colour: item.has_colour,
        percent_open: item.percent_open,
        battery_percent: item.battery_percent,
        current_scene: item.current_scene,
        model: item.model,
    })
}

/// Render one of the spec's writes to one device or group.
pub fn tradfri_render_control(
    spec_yaml: String,
    command_name: String,
    id: u32,
    values: HashMap<String, String>,
) -> anyhow::Result<TradfriRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let values: BTreeMap<String, String> = values.into_iter().collect();
    Ok(tradfri::render_control(&spec, &command_name, id, &values)?.into())
}

/// Render the spec's command to open the gateway for new accessories, or to
/// restart it. Any other is an error.
pub fn tradfri_render_gateway_action(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<TradfriRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let values: BTreeMap<String, String> = values.into_iter().collect();
    Ok(tradfri::render_gateway_action(&spec, &command_name, &values)?.into())
}

/// One DTLS session with a gateway.
#[flutter_rust_bridge::frb(opaque)]
pub struct TradfriSession(Mutex<tradfri::GatewaySession>);

impl TradfriSession {
    #[flutter_rust_bridge::frb(sync)]
    pub fn open(identity: String, key: String) -> anyhow::Result<TradfriSession> {
        let session = tradfri::GatewaySession::new(&identity, &key)?;
        Ok(TradfriSession(Mutex::new(session)))
    }

    /// The first call starts the handshake; later ones say time went by.
    #[flutter_rust_bridge::frb(sync)]
    pub fn tick(&self) -> TradfriStepDto {
        held(&self.0).tick().into()
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn receive(&self, datagram: Vec<u8>) -> TradfriStepDto {
        held(&self.0).receive(&datagram).into()
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn request(&self, request: TradfriRequestDto) -> anyhow::Result<TradfriStepDto> {
        let request = tradfri::Request {
            code: request.method,
            path: request.path,
            body: request.body,
        };
        Ok(held(&self.0).request(request)?.into())
    }

    /// Say goodbye; the datagrams returned carry it.
    #[flutter_rust_bridge::frb(sync)]
    pub fn close(&self) -> TradfriStepDto {
        held(&self.0).close().into()
    }
}

// ── Tuya ────────────────────────────────────────────────────────────────────

pub struct TuyaStepDto {
    pub send: Vec<u8>,
    pub ready: bool,
    /// Every data point heard so far, as `dps.<n>`.
    pub readings: HashMap<String, String>,
    pub reported: bool,
    /// The device's word on the last write.
    pub accepted: Option<bool>,
    pub wrong_key: bool,
}

impl From<tuya_control::TuyaStep> for TuyaStepDto {
    fn from(step: tuya_control::TuyaStep) -> Self {
        Self {
            send: step.send,
            ready: step.ready,
            readings: step.readings.into_iter().collect(),
            reported: step.reported,
            accepted: step.accepted,
            wrong_key: step.wrong_key,
        }
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn tuya_control_port() -> u16 {
    tuya_control::PORT
}

/// The name the local key is stored under.
#[flutter_rust_bridge::frb(sync)]
pub fn tuya_local_key_name() -> String {
    tuya_control::LOCAL_KEY.to_string()
}

/// One conversation with a Tuya device over one TCP connection.
#[flutter_rust_bridge::frb(opaque)]
pub struct TuyaSession(Mutex<tuya_control::TuyaSession>);

impl TuyaSession {
    /// `version` and `device_id` come from the device's own broadcast.
    pub fn open(
        spec_yaml: String,
        version: String,
        device_id: String,
        local_key: String,
    ) -> anyhow::Result<TuyaSession> {
        let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
        let session = tuya_control::TuyaSession::new(&spec, &version, &device_id, &local_key)?;
        Ok(TuyaSession(Mutex::new(session)))
    }

    /// What to send on connecting.
    #[flutter_rust_bridge::frb(sync)]
    pub fn start(&self) -> TuyaStepDto {
        held(&self.0).start().into()
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn receive(&self, data: Vec<u8>) -> anyhow::Result<TuyaStepDto> {
        Ok(held(&self.0).receive(&data)?.into())
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn query(&self) -> anyhow::Result<Vec<u8>> {
        Ok(held(&self.0).query()?)
    }

    pub fn control(
        &self,
        spec_yaml: String,
        command_name: String,
        values: HashMap<String, String>,
    ) -> anyhow::Result<Vec<u8>> {
        let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
        let values: BTreeMap<String, String> = values.into_iter().collect();
        Ok(held(&self.0).control(&spec, &command_name, &values)?)
    }
}
