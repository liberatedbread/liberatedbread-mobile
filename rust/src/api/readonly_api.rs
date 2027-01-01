// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! The read-only handlers' bridge. Everything crossing here reads; there is
//! deliberately no entry point that takes a command name, a function code, an
//! opcode or an address. See [`crate::protocol::readonly`].

use crate::api::device_api::SafetyAdvisoryDto;
use crate::protocol::{
    acinfinity, apple_acp, bisecur, inmotion, juicenet, modbus_sunspec, pax, readonly, yummly,
};

pub use crate::protocol::acinfinity::{
    AcInfinityFeedDto, AcInfinityLayout, AcInfinityPortDto, AcInfinitySensorDto,
    AcInfinityStatusDto, AcInfinityStoredDto,
};
pub use crate::protocol::apple_acp::{AcpHeader, AcpStatusDto};
pub use crate::protocol::bisecur::{
    BiSecurGroupDto, BiSecurPortDto, BiSecurReplyDto, BiSecurReplyKind, BiSecurSplitDto,
    BiSecurTransitionDto,
};
pub use crate::protocol::inmotion::{
    InMotionFeedDto, InMotionFrameDto, InMotionFrameKind, InMotionLayout, InMotionModelDto,
    InMotionRead, InMotionTelemetryDto, InMotionTotalsDto, InMotionVersionDto, InMotionVersionsDto,
};
pub use crate::protocol::juicenet::{JuiceNetFrameDto, JuiceNetFrameKind};
pub use crate::protocol::modbus_sunspec::{
    SunSpecCommonDto, SunSpecInverterDto, SunSpecMeterDto, SunSpecMeterPowerDto,
};
pub use crate::protocol::pax::{PaxReadingDto, PaxReadingKind};
pub use crate::protocol::readonly::ReadOnlyCommandDto;
pub use crate::protocol::yummly::{YummlyFrameDto, YummlyFrameKind};

/// What a read-only spec's screen needs to know before it reads anything.
#[derive(Debug, Clone)]
pub struct ReadOnlySurfaceDto {
    pub handler: String,
    pub default_port: Option<u16>,
    pub safety_advisory: Option<SafetyAdvisoryDto>,
    /// Every command the spec declares, and whether this app sends it.
    pub commands: Vec<ReadOnlyCommandDto>,
}

/// The read-only surface of a spec, or `None` if its handler is not one.
pub fn read_only_surface(spec_yaml: String) -> anyhow::Result<Option<ReadOnlySurfaceDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let Some(handler) = readonly::read_only_handler(&spec) else {
        return Ok(None);
    };
    Ok(Some(ReadOnlySurfaceDto {
        handler: handler.name.to_string(),
        default_port: spec
            .device
            .identification
            .as_ref()
            .and_then(|identification| identification.default_port),
        safety_advisory: spec
            .device
            .safety_advisory
            .as_ref()
            .map(SafetyAdvisoryDto::from),
        commands: readonly::command_policy(&spec),
    }))
}

/// A SunSpec read this app makes; the registers are the protocol module's.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SunSpecReadKind {
    CommonBlock,
    InverterBlock,
    Meter1Common,
    Meter1Power,
}

impl From<SunSpecReadKind> for modbus_sunspec::SunSpecRead {
    fn from(kind: SunSpecReadKind) -> Self {
        match kind {
            SunSpecReadKind::CommonBlock => Self::CommonBlock,
            SunSpecReadKind::InverterBlock => Self::InverterBlock,
            SunSpecReadKind::Meter1Common => Self::Meter1Common,
            SunSpecReadKind::Meter1Power => Self::Meter1Power,
        }
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn sunspec_encode_read(
    kind: SunSpecReadKind,
    transaction_id: u16,
    unit_id: u8,
) -> Result<Vec<u8>, crate::error::ProtocolError> {
    modbus_sunspec::encode_read(kind.into(), transaction_id, unit_id)
}

#[flutter_rust_bridge::frb(sync)]
pub fn sunspec_reply_length(head: Vec<u8>) -> Option<u32> {
    modbus_sunspec::reply_length(&head).map(|length| length as u32)
}

/// The exception code when `reply` is a Modbus exception to this transaction.
#[flutter_rust_bridge::frb(sync)]
pub fn sunspec_exception_code(reply: Vec<u8>, transaction_id: u16, unit_id: u8) -> Option<u8> {
    modbus_sunspec::exception_code(&reply, transaction_id, unit_id)
}

#[flutter_rust_bridge::frb(sync)]
pub fn sunspec_exception_meaning(code: u8) -> String {
    modbus_sunspec::exception_meaning(code).to_string()
}

pub fn sunspec_decode_common(
    reply: Vec<u8>,
    transaction_id: u16,
    unit_id: u8,
) -> anyhow::Result<SunSpecCommonDto> {
    Ok(modbus_sunspec::decode_common(
        &reply,
        transaction_id,
        unit_id,
    )?)
}

pub fn sunspec_decode_inverter(
    reply: Vec<u8>,
    transaction_id: u16,
    unit_id: u8,
) -> anyhow::Result<SunSpecInverterDto> {
    Ok(modbus_sunspec::decode_inverter(
        &reply,
        transaction_id,
        unit_id,
    )?)
}

pub fn sunspec_decode_meter_common(
    reply: Vec<u8>,
    transaction_id: u16,
    unit_id: u8,
) -> anyhow::Result<SunSpecMeterDto> {
    Ok(modbus_sunspec::decode_meter_common(
        &reply,
        transaction_id,
        unit_id,
    )?)
}

pub fn sunspec_decode_meter_power(
    reply: Vec<u8>,
    transaction_id: u16,
    unit_id: u8,
) -> anyhow::Result<SunSpecMeterPowerDto> {
    Ok(modbus_sunspec::decode_meter_power(
        &reply,
        transaction_id,
        unit_id,
    )?)
}

/// A Yummly XW2 read this app makes; the request bytes are the protocol
/// module's.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum YummlyReadKind {
    DockFirmware,
    DockBattery,
    ProbeMac,
    ProbeName,
    ProbeBattery,
}

impl From<YummlyReadKind> for yummly::YummlyRead {
    fn from(kind: YummlyReadKind) -> Self {
        match kind {
            YummlyReadKind::DockFirmware => Self::DockFirmware,
            YummlyReadKind::DockBattery => Self::DockBattery,
            YummlyReadKind::ProbeMac => Self::ProbeMac,
            YummlyReadKind::ProbeName => Self::ProbeName,
            YummlyReadKind::ProbeBattery => Self::ProbeBattery,
        }
    }
}

pub fn yummly_encode_challenge_reply(selector: u8) -> anyhow::Result<Vec<u8>> {
    Ok(yummly::encode_challenge_reply(selector)?)
}

pub fn yummly_encode_read(
    kind: YummlyReadKind,
    probe_address_reversed: Option<Vec<u8>>,
) -> anyhow::Result<Vec<u8>> {
    Ok(yummly::encode_read(
        kind.into(),
        probe_address_reversed.as_deref(),
    )?)
}

pub fn yummly_decode_frame(frame: Vec<u8>) -> anyhow::Result<YummlyFrameDto> {
    Ok(yummly::decode_frame(&frame)?)
}

pub fn acinfinity_encode_get_model_data(port: u8, sequence: u16) -> anyhow::Result<Vec<u8>> {
    Ok(acinfinity::encode_get_model_data(port, sequence)?)
}

/// `advertisement` is the unit's manufacturer payload for company 0x0902
/// (after the company id), which picks the status layout. `None` reads only
/// the multi-port controller layout.
pub fn acinfinity_decode_status(
    frame: Vec<u8>,
    advertisement: Option<Vec<u8>>,
) -> anyhow::Result<AcInfinityStatusDto> {
    Ok(acinfinity::decode_status(&frame, advertisement.as_deref())?)
}

pub fn acinfinity_decode_model_data(
    frame: Vec<u8>,
    sequence: u16,
    port: u8,
) -> anyhow::Result<AcInfinityStoredDto> {
    Ok(acinfinity::decode_model_data(&frame, sequence, port)?)
}

pub fn acinfinity_feed(
    frame_buffer: Vec<u8>,
    status_buffer: Vec<u8>,
    chunk: Vec<u8>,
) -> AcInfinityFeedDto {
    acinfinity::feed(&frame_buffer, &status_buffer, &chunk)
}

/// What a BiSecur caller is waiting for. Named, so nothing here takes a
/// command id; `SET_STATE` is not one of these.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BiSecurExchangeKind {
    Login,
    GetGroups,
    GetTransition,
}

impl From<BiSecurExchangeKind> for bisecur::BiSecurExchange {
    fn from(kind: BiSecurExchangeKind) -> Self {
        match kind {
            BiSecurExchangeKind::Login => Self::Login,
            BiSecurExchangeKind::GetGroups => Self::GetGroups,
            BiSecurExchangeKind::GetTransition => Self::GetTransition,
        }
    }
}

pub fn bisecur_encode_login(
    gateway_mac: String,
    tag: u8,
    user: String,
    password: String,
) -> anyhow::Result<Vec<u8>> {
    Ok(bisecur::encode_login(&gateway_mac, tag, &user, &password)?)
}

pub fn bisecur_encode_get_groups(
    gateway_mac: String,
    tag: u8,
    token: u32,
) -> anyhow::Result<Vec<u8>> {
    Ok(bisecur::encode_get_groups(&gateway_mac, tag, token)?)
}

pub fn bisecur_encode_get_transition(
    gateway_mac: String,
    tag: u8,
    token: u32,
    port: u8,
) -> anyhow::Result<Vec<u8>> {
    Ok(bisecur::encode_get_transition(
        &gateway_mac,
        tag,
        token,
        port,
    )?)
}

pub fn bisecur_encode_logout(gateway_mac: String, tag: u8, token: u32) -> anyhow::Result<Vec<u8>> {
    Ok(bisecur::encode_logout(&gateway_mac, tag, token)?)
}

pub fn bisecur_split_stream(buffer: Vec<u8>) -> anyhow::Result<BiSecurSplitDto> {
    Ok(bisecur::split_stream(&buffer)?)
}

pub fn bisecur_decode_reply(
    frame: Vec<u8>,
    expected_tag: u8,
    exchange: BiSecurExchangeKind,
) -> anyhow::Result<BiSecurReplyDto> {
    let exchange: bisecur::BiSecurExchange = exchange.into();
    Ok(bisecur::decode_reply(
        &frame,
        expected_tag,
        exchange.command(),
    )?)
}

pub fn bisecur_decode_login(payload: Vec<u8>) -> anyhow::Result<u32> {
    Ok(bisecur::decode_login(&payload)?)
}

pub fn bisecur_decode_groups(payload: Vec<u8>) -> anyhow::Result<Vec<BiSecurGroupDto>> {
    Ok(bisecur::decode_groups(&payload)?)
}

pub fn bisecur_decode_transition(payload: Vec<u8>) -> anyhow::Result<BiSecurTransitionDto> {
    Ok(bisecur::decode_transition(&payload)?)
}

#[flutter_rust_bridge::frb(sync)]
pub fn bisecur_error_meaning(code: u8) -> String {
    bisecur::error_meaning(code).to_string()
}

/// An AirPort base station's SRP stage 3: the message to send and what the
/// session needs to check its answer. Held by the caller for one exchange.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AcpStage3Dto {
    pub message: Vec<u8>,
    pub expected_m2: Vec<u8>,
    pub session_key: Vec<u8>,
    pub client_iv: Vec<u8>,
}

/// The two AES-128-CTR keystreams of an authenticated ACP session.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AcpSessionKeysDto {
    pub client_key: Vec<u8>,
    pub client_iv: Vec<u8>,
    pub server_key: Vec<u8>,
    pub server_iv: Vec<u8>,
}

fn array16(bytes: &[u8], what: &str) -> anyhow::Result<[u8; 16]> {
    bytes
        .try_into()
        .map_err(|_| anyhow::anyhow!("{what} must be 16 bytes"))
}

/// SRP stage 1: the only message an ACP session sends before it knows
/// anything.
#[flutter_rust_bridge::frb(sync)]
pub fn acp_auth_start_message() -> Vec<u8> {
    apple_acp::auth_start_message()
}

/// The one read this app makes of a base station, in plaintext; the caller
/// encrypts it with the client keystream.
#[flutter_rust_bridge::frb(sync)]
pub fn acp_status_request() -> Vec<u8> {
    apple_acp::status_request()
}

#[flutter_rust_bridge::frb(sync)]
pub fn acp_decode_header(header: Vec<u8>) -> anyhow::Result<AcpHeader> {
    Ok(apple_acp::decode_header(&header)?)
}

/// Read the stage-1 reply and build stage 3. The password is used here and
/// returned nowhere, and no error repeats it.
pub fn acp_srp_stage3(
    challenge_header: Vec<u8>,
    challenge_body: Vec<u8>,
    password: String,
    a_private: Vec<u8>,
    client_iv: Vec<u8>,
) -> anyhow::Result<AcpStage3Dto> {
    let header = apple_acp::decode_header(&challenge_header)?;
    apple_acp::check_auth_reply(&header, &challenge_body)?;
    let challenge = apple_acp::parse_challenge(&challenge_body)?;
    let iv = array16(&client_iv, "the client IV")?;
    let stage3 = apple_acp::srp_stage3(&challenge, &password, &a_private, &iv)?;
    Ok(AcpStage3Dto {
        message: stage3.message,
        expected_m2: stage3.expected_m2.to_vec(),
        session_key: stage3.session_key.to_vec(),
        client_iv,
    })
}

/// Check the stage-3 reply (a wrong password is said as such), verify the
/// base station's proof, and derive the session keys.
pub fn acp_finish_auth(
    header: Vec<u8>,
    body: Vec<u8>,
    stage3: AcpStage3Dto,
) -> anyhow::Result<AcpSessionKeysDto> {
    let decoded = apple_acp::decode_header(&header)?;
    apple_acp::check_auth_reply(&decoded, &body)?;
    let client_iv = array16(&stage3.client_iv, "the client IV")?;
    let bad = || anyhow::anyhow!("bad stage-3 state");
    let inner = apple_acp::SrpStage3 {
        message: stage3.message,
        expected_m2: stage3
            .expected_m2
            .as_slice()
            .try_into()
            .map_err(|_| bad())?,
        session_key: stage3
            .session_key
            .as_slice()
            .try_into()
            .map_err(|_| bad())?,
    };
    let keys = apple_acp::finish_auth(&body, &inner, &client_iv)?;
    Ok(AcpSessionKeysDto {
        client_key: keys.client_key.to_vec(),
        client_iv: keys.client_iv.to_vec(),
        server_key: keys.server_key.to_vec(),
        server_iv: keys.server_iv.to_vec(),
    })
}

/// AES-128-CTR over `data`, `offset` bytes into the stream that began at
/// `iv`: one direction of an ACP session.
#[flutter_rust_bridge::frb(sync)]
pub fn acp_ctr_apply(
    key: Vec<u8>,
    iv: Vec<u8>,
    offset: u64,
    data: Vec<u8>,
) -> anyhow::Result<Vec<u8>> {
    Ok(apple_acp::ctr_apply(
        &array16(&key, "the key")?,
        &array16(&iv, "the IV")?,
        offset,
        &data,
    ))
}

/// The status, once the whole decrypted reply body is in; `None` while more
/// is needed.
///
/// A reply states its body's length and Adler-32, or states neither (-1) and
/// streams its elements up to an end marker. The cipher does not notice a
/// changed byte, so a stated checksum is held to before anything is shown. A
/// streamed reply has none to hold.
#[flutter_rust_bridge::frb(sync)]
pub fn acp_feed_status(header: Vec<u8>, body: Vec<u8>) -> anyhow::Result<Option<AcpStatusDto>> {
    let header = apple_acp::decode_header(&header)?;
    if header.error_code != 0 {
        // A refusal need not carry a body: say what it was, not wait for one.
        return Ok(Some(apple_acp::decode_status(&header, &[])?));
    }
    // Read before the length is, for its bound on how much may pile up.
    let streamed = apple_acp::feed_property_list(&body)?;
    let elements = if header.body_size == -1 {
        streamed
    } else {
        let size = usize::try_from(header.body_size)
            .map_err(|_| anyhow::anyhow!("ACP: the reply states an impossible body size"))?;
        let Some(stated) = body.get(..size) else {
            return Ok(None);
        };
        if apple_acp::adler32(stated) != header.body_checksum {
            anyhow::bail!("ACP: body checksum does not match");
        }
        let whole = apple_acp::feed_property_list(stated)?
            .ok_or_else(|| anyhow::anyhow!("ACP: the reply ends before its end marker"))?;
        Some(whole)
    };
    elements
        .map(|elements| Ok(apple_acp::decode_status(&header, &elements)?))
        .transpose()
}

/// Read one datagram a JuiceBox sent to this phone's listener. There is no
/// JuiceNet function that builds a reply.
#[flutter_rust_bridge::frb(sync)]
pub fn juicenet_parse_datagram(datagram: Vec<u8>) -> JuiceNetFrameDto {
    juicenet::parse_datagram(&datagram)
}

/// The port a listener offers by default.
#[flutter_rust_bridge::frb(sync)]
pub fn juicenet_default_listen_port() -> u16 {
    juicenet::DEFAULT_LISTEN_PORT
}

/// What an ACP error code means.
#[flutter_rust_bridge::frb(sync)]
pub fn acp_error_meaning(code: i32) -> String {
    apple_acp::error_meaning(code).to_string()
}

/// PAX: the status-update request for temperature and battery, encrypted for
/// the unit whose Device Information serial is `serial`. The only frame the
/// PAX handler builds; it takes no attribute.
pub fn pax_encode_status_request(serial: String) -> anyhow::Result<Vec<u8>> {
    Ok(pax::encode_status_request_random(&serial)?)
}

/// PAX: one value of the read characteristic, decrypted and read.
pub fn pax_decode_read(serial: String, packet: Vec<u8>) -> anyhow::Result<PaxReadingDto> {
    Ok(pax::decode_read(&serial, &packet)?)
}

/// PAX: why this unit is not read, from its discovered services, or `None`.
pub fn pax_model_refusal(service_uuids: Vec<String>) -> Option<String> {
    pax::refuses_model(&service_uuids)
}

/// InMotion: one of the four read requests. There is no other way to build a
/// frame for a wheel.
pub fn inmotion_encode_read(read: InMotionRead) -> Vec<u8> {
    inmotion::encode_read(read)
}

/// InMotion: add notification bytes and take out whole, checked frames.
pub fn inmotion_feed(buffer: Vec<u8>, chunk: Vec<u8>) -> InMotionFeedDto {
    inmotion::feed(&buffer, &chunk)
}

pub fn inmotion_decode_car_type(data: Vec<u8>) -> anyhow::Result<InMotionModelDto> {
    Ok(inmotion::decode_car_type(&data)?)
}

pub fn inmotion_decode_versions(data: Vec<u8>) -> anyhow::Result<InMotionVersionsDto> {
    Ok(inmotion::decode_versions(&data)?)
}

/// InMotion: the layout a wheel's real-time data is read with, or `None`
/// while that is not known (a V11 before its versions reply, an unlisted
/// model).
pub fn inmotion_layout_for(
    model_code: u32,
    main_board: Option<InMotionVersionDto>,
) -> Option<InMotionLayout> {
    inmotion::layout_for(model_code, main_board)
}

pub fn inmotion_decode_realtime(
    layout: InMotionLayout,
    data: Vec<u8>,
) -> anyhow::Result<InMotionTelemetryDto> {
    Ok(inmotion::decode_realtime(layout, &data)?)
}

pub fn inmotion_decode_totals(data: Vec<u8>) -> anyhow::Result<InMotionTotalsDto> {
    Ok(inmotion::decode_totals(&data)?)
}

/// InMotion: why this wheel is not read, from its discovered services.
pub fn inmotion_wheel_refusal(service_uuids: Vec<String>) -> Option<String> {
    inmotion::refuses_wheel(&service_uuids)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_fixtures::vendored_yaml;

    #[test]
    fn each_read_only_spec_names_its_surface() {
        let solar = read_only_surface(vendored_yaml("solaredge-modbus-tcp.yaml"))
            .unwrap()
            .unwrap();
        assert_eq!(solar.handler, modbus_sunspec::HANDLER_NAME);
        assert!(solar.default_port.is_some());
        assert!(solar.safety_advisory.is_some());
        // Which writes the spec names is its business (readonly.rs holds
        // each one refused); the surface has to list what it will not send.
        assert!(solar.commands.iter().any(|c| !c.sent));

        let yummly = read_only_surface(vendored_yaml("yummly-smart-thermometer.yaml"))
            .unwrap()
            .unwrap();
        assert_eq!(yummly.handler, yummly::HANDLER_NAME);
        assert!(yummly.safety_advisory.is_some());

        let acinfinity = read_only_surface(vendored_yaml("acinfinity-uis-controller.yaml"))
            .unwrap()
            .unwrap();
        assert_eq!(acinfinity.handler, acinfinity::HANDLER_NAME);
        assert!(acinfinity.safety_advisory.is_some());
    }

    #[test]
    fn a_spec_under_another_handler_has_no_read_only_surface() {
        assert!(
            read_only_surface(vendored_yaml("tplink-kasa-smart-plug.yaml"))
                .unwrap()
                .is_none()
        );
    }

    /// A GET_PROPERTY reply header, sealed with its own checksum.
    fn acp_reply_header(body_checksum: u32, body_size: i32, error: i32) -> Vec<u8> {
        let mut h = vec![0u8; apple_acp::HEADER_LEN];
        h[..4].copy_from_slice(b"acpp");
        h[4..8].copy_from_slice(&0x0003_0001u32.to_be_bytes());
        h[12..16].copy_from_slice(&body_checksum.to_be_bytes());
        h[16..20].copy_from_slice(&body_size.to_be_bytes());
        h[28..32].copy_from_slice(&0x14u32.to_be_bytes());
        h[32..36].copy_from_slice(&error.to_be_bytes());
        let sum = apple_acp::adler32(&h);
        h[8..12].copy_from_slice(&sum.to_be_bytes());
        h
    }

    #[test]
    fn a_base_stations_sized_reply_is_held_to_its_checksum() {
        let mut body = b"syNm\0\0\0\0\0\0\0\x04Loft".to_vec();
        body.extend([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0, 0, 0]);
        let (sum, size) = (apple_acp::adler32(&body), body.len() as i32);
        let name = |header: Vec<u8>, body: &[u8]| {
            acp_feed_status(header, body.to_vec()).map(|s| s.and_then(|s| s.name))
        };
        let sized = || acp_reply_header(sum, size, 0);
        assert_eq!(name(sized(), &body).unwrap().as_deref(), Some("Loft"));
        // Still arriving, up to the last byte.
        assert_eq!(name(sized(), &body[..body.len() - 1]).unwrap(), None);

        let mut changed = body.clone();
        changed[12] ^= 1;
        let error = name(sized(), &changed).unwrap_err().to_string();
        assert!(error.contains("checksum"), "{error}");

        // Elements that close before the stated length, or never do.
        let long = acp_reply_header(sum, size + 1, 0);
        assert_eq!(name(long.clone(), &body).unwrap(), None);
        assert!(name(long, &[&body[..], &[0]].concat()).is_err());
        let open = &body[..16];
        assert!(name(acp_reply_header(apple_acp::adler32(open), 16, 0), open).is_err());
        assert!(name(acp_reply_header(sum, -2, 0), &body).is_err());

        // A streamed reply states no length, and 1 where a checksum would be.
        let streamed = acp_reply_header(1, -1, 0);
        assert_eq!(name(streamed, &body).unwrap().as_deref(), Some("Loft"));
        // A refusal is said at once, body or none.
        let error = name(acp_reply_header(1, -1, -16), &[]).unwrap_err();
        assert!(error.to_string().contains("invalid key"), "{error}");
    }
}
