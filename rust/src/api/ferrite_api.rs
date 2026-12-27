// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Ferrite link protocol and record archives, exposed to Flutter.
//!
//! Every function is pure. Dart owns BLE I/O, pacing and timeouts; this module
//! owns framing, identity, record bytes and restore planning.

use crate::protocol::radio::ferrite::{self as ferrite, Archive, Channel, Hello, Record, Tone};

#[derive(Debug, Clone)]
pub struct FerriteFrameDto {
    pub message_type: u8,
    pub sequence: u8,
    pub status: Option<u8>,
    pub payload: Vec<u8>,
    pub event: bool,
}

#[derive(Debug, Clone)]
pub struct FerriteHelloDto {
    pub protocol: u8,
    pub max_payload: u8,
    pub auth_required: bool,
    pub firmware: String,
    pub build: u8,
    pub capabilities: u8,
    pub layout_firmware: u8,
    pub layout_chip: u8,
    pub lists_generation: u32,
    pub model: u8,
    pub flavour: String,
}

impl From<Hello> for FerriteHelloDto {
    fn from(hello: Hello) -> Self {
        Self {
            protocol: hello.protocol,
            max_payload: hello.max_payload,
            auth_required: hello.auth_required,
            firmware: hello.firmware,
            build: hello.build,
            capabilities: hello.capabilities,
            layout_firmware: hello.layout_firmware,
            layout_chip: hello.layout_chip,
            lists_generation: hello.lists_generation,
            model: hello.model,
            flavour: hello.flavour,
        }
    }
}

impl From<FerriteHelloDto> for Hello {
    fn from(dto: FerriteHelloDto) -> Self {
        Self {
            protocol: dto.protocol,
            max_payload: dto.max_payload,
            auth_required: dto.auth_required,
            firmware: dto.firmware,
            build: dto.build,
            capabilities: dto.capabilities,
            layout_firmware: dto.layout_firmware,
            layout_chip: dto.layout_chip,
            lists_generation: dto.lists_generation,
            model: dto.model,
            flavour: dto.flavour,
        }
    }
}

#[derive(Debug, Clone)]
pub struct FerriteRecordDto {
    pub what: u8,
    pub index: u16,
    pub data: Vec<u8>,
}

impl From<Record> for FerriteRecordDto {
    fn from(record: Record) -> Self {
        Self {
            what: record.what,
            index: record.index,
            data: record.data,
        }
    }
}

impl From<FerriteRecordDto> for Record {
    fn from(dto: FerriteRecordDto) -> Self {
        Self {
            what: dto.what,
            index: dto.index,
            data: dto.data,
        }
    }
}

#[derive(Debug, Clone)]
pub struct FerriteRecordKindDto {
    pub what: u8,
    pub index_count: u16,
    pub single_record: bool,
}

#[derive(Debug, Clone)]
pub struct FerriteReadChunkDto {
    pub total: u16,
    pub data: Vec<u8>,
}

#[derive(Debug, Clone)]
pub struct FerriteReadManyDto {
    pub next: u16,
    pub records: Vec<FerriteRecordDto>,
}

#[derive(Debug, Clone)]
pub struct FerriteArchiveDto {
    pub hello: FerriteHelloDto,
    pub records: Vec<FerriteRecordDto>,
}

impl From<Archive> for FerriteArchiveDto {
    fn from(archive: Archive) -> Self {
        Self {
            hello: archive.hello.into(),
            records: archive.records.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone)]
pub struct FerriteToneDto {
    pub mode: String,
    pub ctcss_tenth_hz: u16,
    pub dcs_code: u16,
    pub dcs_inverted: bool,
}

impl From<Tone> for FerriteToneDto {
    fn from(tone: Tone) -> Self {
        Self {
            mode: tone.mode,
            ctcss_tenth_hz: tone.ctcss_tenth_hz,
            dcs_code: tone.dcs_code,
            dcs_inverted: tone.dcs_inverted,
        }
    }
}

impl From<FerriteToneDto> for Tone {
    fn from(dto: FerriteToneDto) -> Self {
        Self {
            mode: dto.mode,
            ctcss_tenth_hz: dto.ctcss_tenth_hz,
            dcs_code: dto.dcs_code,
            dcs_inverted: dto.dcs_inverted,
        }
    }
}

#[derive(Debug, Clone)]
pub struct FerriteChannelDto {
    /// One-based channel number, as shown on the radio.
    pub slot: u16,
    pub name: String,
    pub rx_freq_hz: u32,
    pub tx_freq_hz: u32,
    pub rx_only: bool,
    pub tx_tone: FerriteToneDto,
    pub rx_tone: FerriteToneDto,
    pub narrow: bool,
    pub power: String,
    pub skip: bool,
    /// Ferrite's actual mode, kept while the generic FM/NFM choice is unchanged.
    pub mode_raw: Option<u8>,
}

impl From<Channel> for FerriteChannelDto {
    fn from(channel: Channel) -> Self {
        Self {
            slot: channel.slot,
            name: channel.name,
            rx_freq_hz: channel.rx_freq_hz,
            tx_freq_hz: channel.tx_freq_hz,
            rx_only: channel.rx_only,
            tx_tone: channel.tx_tone.into(),
            rx_tone: channel.rx_tone.into(),
            narrow: channel.narrow,
            power: channel.power,
            skip: channel.skip,
            mode_raw: channel.mode_raw,
        }
    }
}

impl From<FerriteChannelDto> for Channel {
    fn from(dto: FerriteChannelDto) -> Self {
        Self {
            slot: dto.slot,
            name: dto.name,
            rx_freq_hz: dto.rx_freq_hz,
            tx_freq_hz: dto.tx_freq_hz,
            rx_only: dto.rx_only,
            tx_tone: dto.tx_tone.into(),
            rx_tone: dto.rx_tone.into(),
            narrow: dto.narrow,
            power: dto.power,
            skip: dto.skip,
            mode_raw: dto.mode_raw,
        }
    }
}

#[derive(Debug, Clone)]
pub struct FerriteWriteOperationDto {
    /// "begin", "record", "many", "delete" or "end".
    pub kind: String,
    pub what: u8,
    pub index: u16,
    pub count: u16,
    pub record: Option<FerriteRecordDto>,
    pub records: Vec<FerriteRecordDto>,
}

pub fn ferrite_encode_request(
    message_type: u8,
    sequence: u8,
    payload: Vec<u8>,
    sync: bool,
) -> anyhow::Result<Vec<u8>> {
    Ok(ferrite::encode_request(
        message_type,
        sequence,
        &payload,
        sync,
    )?)
}

pub fn ferrite_decode_frame(segment: Vec<u8>) -> anyhow::Result<FerriteFrameDto> {
    let frame = ferrite::decode_frame(&segment)?;
    let event = frame.ty & 0x80 == 0;
    let (status, payload) = if event {
        (None, frame.payload)
    } else {
        let Some((&status, rest)) = frame.payload.split_first() else {
            anyhow::bail!("answer has no status byte");
        };
        (Some(status), rest.to_vec())
    };
    Ok(FerriteFrameDto {
        message_type: frame.ty,
        sequence: frame.sequence,
        status,
        payload,
        event,
    })
}

pub fn ferrite_hello_payload(client_name: String) -> anyhow::Result<Vec<u8>> {
    Ok(ferrite::hello_payload(&client_name)?)
}

pub fn ferrite_parse_hello(payload: Vec<u8>) -> anyhow::Result<FerriteHelloDto> {
    Ok(ferrite::parse_hello(&payload)?.into())
}

pub fn ferrite_check_identity(hello: FerriteHelloDto) -> anyhow::Result<()> {
    Hello::from(hello).for_archive()?;
    Ok(())
}

pub fn ferrite_auth_payload(pin: String) -> anyhow::Result<Vec<u8>> {
    Ok(ferrite::auth_payload(&pin)?)
}

pub fn ferrite_read_record_payload(what: u8, index: u16, offset: u16, length: u8) -> Vec<u8> {
    ferrite::read_record_payload(what, index, offset, length)
}

pub fn ferrite_write_record_payload(
    record: FerriteRecordDto,
    offset: u16,
    part: Vec<u8>,
) -> Vec<u8> {
    ferrite::write_record_payload(&record.into(), offset, &part)
}

pub fn ferrite_read_many_payload(what: u8, first: u16, count: u16) -> Vec<u8> {
    ferrite::read_many_payload(what, first, count)
}

pub fn ferrite_write_many_payload(
    what: u8,
    records: Vec<FerriteRecordDto>,
) -> anyhow::Result<Vec<u8>> {
    let records = records.into_iter().map(Into::into).collect::<Vec<_>>();
    Ok(ferrite::write_many_payload(what, &records)?)
}

pub fn ferrite_delete_payload(what: u8, index: u16) -> Vec<u8> {
    ferrite::delete_payload(what, index)
}

pub fn ferrite_begin_payload(count: u16) -> Vec<u8> {
    ferrite::begin_payload(count)
}

pub fn ferrite_parse_read_chunk(
    payload: Vec<u8>,
    offset: u16,
) -> anyhow::Result<FerriteReadChunkDto> {
    let chunk = ferrite::parse_read_chunk(&payload, offset)?;
    Ok(FerriteReadChunkDto {
        total: chunk.total,
        data: chunk.data,
    })
}

pub fn ferrite_parse_read_many(what: u8, payload: Vec<u8>) -> anyhow::Result<FerriteReadManyDto> {
    let answer = ferrite::parse_read_many(what, &payload)?;
    Ok(FerriteReadManyDto {
        next: answer.next,
        records: answer.records.into_iter().map(Into::into).collect(),
    })
}

pub fn ferrite_configuration_kinds() -> Vec<FerriteRecordKindDto> {
    [
        (ferrite::what::SETTINGS, 1, true),
        (ferrite::what::APRS, 1, true),
        (ferrite::what::RADIO, 1, true),
        (ferrite::what::ACARS_OWN, 1, true),
        (ferrite::what::ZONE, 512, false),
        (ferrite::what::PRESET, 16, false),
        (ferrite::what::CHANNEL, ferrite::CHANNEL_CAPACITY, false),
        (ferrite::what::POSITION, ferrite::CHANNEL_CAPACITY, false),
        (ferrite::what::CONTACT, 1016, false),
        (ferrite::what::QUICK, 9, false),
        (ferrite::what::WAYPOINT, 2032, false),
        (ferrite::what::DTMF, 16, false),
        (ferrite::what::PRESET_SKIPS, 16, false),
        (ferrite::what::SATELLITE, 32, false),
        (ferrite::what::SATELLITE_INFO, 1, false),
        (ferrite::what::PAGER_NAME, 16, false),
    ]
    .into_iter()
    .map(|(what, index_count, single_record)| FerriteRecordKindDto {
        what,
        index_count,
        single_record,
    })
    .collect()
}

pub fn ferrite_archive_from_records(
    hello: FerriteHelloDto,
    records: Vec<FerriteRecordDto>,
) -> anyhow::Result<Vec<u8>> {
    let records = records.into_iter().map(Into::into).collect();
    Ok(Archive::new(hello.into(), records)?.encode())
}

pub fn ferrite_archive_read(image: Vec<u8>) -> anyhow::Result<FerriteArchiveDto> {
    Ok(Archive::decode(&image)?.into())
}

pub fn ferrite_factory_archive() -> Vec<u8> {
    Archive::factory().encode()
}

pub fn ferrite_decode_channels(image: Vec<u8>) -> anyhow::Result<Vec<FerriteChannelDto>> {
    let archive = Archive::decode(&image)?;
    Ok(ferrite::decode_channels(&archive)?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub fn ferrite_encode_channels(
    image: Vec<u8>,
    channels: Vec<FerriteChannelDto>,
) -> anyhow::Result<Vec<u8>> {
    let archive = Archive::decode(&image)?;
    let channels = channels.into_iter().map(Into::into).collect::<Vec<_>>();
    Ok(ferrite::encode_channels(&archive, &channels)?.encode())
}

pub fn ferrite_restore_plan(
    backup: Vec<u8>,
    current: Vec<u8>,
) -> anyhow::Result<Vec<FerriteWriteOperationDto>> {
    let backup = Archive::decode(&backup)?;
    let current = Archive::decode(&current)?;
    let operations = ferrite::restore_plan(&backup, &current)?;
    Ok(operations
        .into_iter()
        .map(|operation| match operation {
            ferrite::WriteOperation::Begin(count) => FerriteWriteOperationDto {
                kind: "begin".into(),
                what: 0,
                index: 0,
                count,
                record: None,
                records: vec![],
            },
            ferrite::WriteOperation::Record(record) => FerriteWriteOperationDto {
                kind: "record".into(),
                what: record.what,
                index: record.index,
                count: 1,
                record: Some(record.into()),
                records: vec![],
            },
            ferrite::WriteOperation::Many { what, records } => FerriteWriteOperationDto {
                kind: "many".into(),
                what,
                index: 0,
                count: records.len() as u16,
                record: None,
                records: records.into_iter().map(Into::into).collect(),
            },
            ferrite::WriteOperation::Delete { what, index } => FerriteWriteOperationDto {
                kind: "delete".into(),
                what,
                index,
                count: 1,
                record: None,
                records: vec![],
            },
            ferrite::WriteOperation::End => FerriteWriteOperationDto {
                kind: "end".into(),
                what: 0,
                index: 0,
                count: 0,
                record: None,
                records: vec![],
            },
        })
        .collect())
}

pub fn ferrite_status_text(status: u8, payload: Vec<u8>) -> String {
    let name = match status {
        0 => "ok",
        1 => "bad frame",
        2 => "unknown type",
        3 => "bad argument",
        4 => "refused",
        5 => "not authorised",
        6 => "pending",
        7 => "busy",
        8 => "not found",
        9 => "invalid",
        10 => "cancelled",
        _ => return format!("unknown status {status}"),
    };
    if status == 9 && !payload.is_empty() {
        format!("{name}: {}", String::from_utf8_lossy(&payload))
    } else {
        name.into()
    }
}
