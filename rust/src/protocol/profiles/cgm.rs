// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Continuous Glucose Monitoring (0x181F).
//!
//! Reads what the sensor says and nothing more: no reading is judged here, and
//! one that fails its checksum or carries no valid number is not shown as a
//! number. Of the controls, those that change what the sensor warns about, how
//! it is calibrated or that end a session are left out on purpose.

use super::sig::{
    command, label, notify, read, Answers, CharDef, CommandDef, Decoded, Fields, Needs, ParamDef,
    Record, ServiceDef, Wire, RECORDS,
};
use crate::codec::crc::crc16_ccitt_reflected;
use crate::error::ProtocolError;

/// A sensor that protects its values with a checksum says so in its features,
/// and then refuses a write without one.
const CHECKSUM: Option<Needs> = Some(Needs::Crc {
    from: "2aa8",
    at: 1,
    bit: 4,
});

const fn ask(
    name: &'static str,
    description: &'static str,
    bytes: &'static [u8],
    reply: u8,
) -> CommandDef {
    CommandDef {
        reply: Some(reply),
        ..command(name, description, bytes, &[])
    }
}

const MG_DL: Option<&str> = Some("mg/dL");
const MG_DL_MIN: Option<&str> = Some("mg/dL/min");

pub(super) const CONTINUOUS_GLUCOSE: ServiceDef = ServiceDef {
    uuid: "181f",
    name: "Continuous Glucose Monitoring",
    characteristics: &[
        notify(
            "2aa7",
            "Glucose",
            &[
                ("glucose", MG_DL),
                ("reading", None),
                ("trend", MG_DL_MIN),
                ("quality", Some("%")),
                ("time_since_session_start", Some("min")),
                ("sensor_status", None),
            ],
        ),
        read(
            "2aa9",
            "Sensor Status",
            &[
                ("sensor_status", None),
                ("time_since_session_start", Some("min")),
            ],
        ),
        read(
            "2aa8",
            "Sensor Type",
            &[("measures", None), ("worn_on", None)],
        ),
        CharDef {
            commands: &[CommandDef {
                caution: Some(
                    "The sensor works out the time of every reading of this session \
                     from this. Set it once, right after a session has started.",
                ),
                ..command(
                    "set_to_phone_time",
                    "Tell the sensor what time it is now.",
                    &[],
                    &[ParamDef {
                        name: "phone_time",
                        wire: Wire::SessionClock,
                        min: 0,
                        max: u32::MAX as i64,
                        per_unit: 1,
                        unit: None,
                        labels: &[],
                    }],
                )
            }],
            needs: CHECKSUM,
            ..read("2aaa", "Session Start", &[("session_started_at", None)])
        },
        read("2aab", "Session Length", &[("session_runs_for", Some("h"))]),
        RECORDS,
        CharDef {
            answers: Some(Answers {
                code: Some(0x1C),
                timeout_ms: 30_000,
                ask_first: None,
            }),
            needs: CHECKSUM,
            commands: &[
                ask(
                    "read_sending_interval",
                    "Ask how often the sensor sends a reading.",
                    &[0x02],
                    0x03,
                ),
                command(
                    "set_sending_interval",
                    "Set how often the sensor sends a reading.",
                    &[0x01],
                    &[ParamDef {
                        name: "sending_interval",
                        wire: Wire::U8,
                        min: 1,
                        max: 254,
                        per_unit: 1,
                        unit: Some("min"),
                        labels: &[],
                    }],
                ),
                command(
                    "send_as_often_as_possible",
                    "Send readings as fast as the sensor can.",
                    &[0x01, 0xFF],
                    &[],
                ),
                ask(
                    "read_low_alert_level",
                    "Ask below what the sensor alerts its wearer.",
                    &[0x0B],
                    0x0C,
                ),
                ask(
                    "read_high_alert_level",
                    "Ask above what the sensor alerts its wearer.",
                    &[0x08],
                    0x09,
                ),
                ask(
                    "read_hypo_alert_level",
                    "Ask the sensor's hypo alert level.",
                    &[0x0E],
                    0x0F,
                ),
                ask(
                    "read_hyper_alert_level",
                    "Ask the sensor's hyper alert level.",
                    &[0x11],
                    0x12,
                ),
                CommandDef {
                    caution: Some(
                        "Starting a session deletes every reading the sensor still \
                         holds from the last one. Start one only as the sensor's own \
                         instructions say.",
                    ),
                    ..command(
                        "start_session",
                        "Start measuring with a new sensor.",
                        &[0x1A],
                        &[],
                    )
                },
            ],
            ..notify(
                "2aac",
                "Sensor Controls",
                &[
                    ("sensor_answer", None),
                    ("sending_interval", Some("min")),
                    ("low_alert_level", MG_DL),
                    ("high_alert_level", MG_DL),
                    ("hypo_alert_level", MG_DL),
                    ("hyper_alert_level", MG_DL),
                ],
            )
        },
    ],
};

/// Reads a value of this service. False for a characteristic of another.
pub(super) fn decode(def: &CharDef, r: &mut Record, f: &mut Fields) -> Decoded<bool> {
    match def.uuid {
        "2aa7" => {
            // Several records may come at once, oldest first.
            let mut left = r.bytes;
            loop {
                let size = left.first().map_or(0, |size| usize::from(*size));
                if size < 6 || size > left.len() {
                    return Err(ProtocolError::BufferTooShort {
                        needed: size.max(6),
                        got: left.len(),
                    });
                }
                let (record, after) = left.split_at(size);
                if after.is_empty() {
                    measurement(record, f)?;
                    break;
                }
                left = after;
            }
        }
        "2aa9" => {
            checked(r.bytes, 5)?;
            let minutes = r.uint(2)?;
            let status = status(r.uint(3)?);
            f.text(
                "sensor_status",
                status.unwrap_or_else(|| "nothing to report".to_string()),
            );
            f.count("time_since_session_start", minutes);
        }
        "2aa8" => {
            if r.bytes.get(1).is_some_and(|b| b & 0x10 != 0) {
                checked(r.bytes, 4)?;
            }
            r.take(3)?;
            let kind = r.uint(1)?;
            const SAMPLES: &[&str] = &[
                "not said",
                "capillary whole blood",
                "capillary plasma",
                "venous whole blood",
                "venous plasma",
                "arterial whole blood",
                "arterial plasma",
                "whole blood",
                "plasma",
                "fluid under the skin",
                "control solution",
            ];
            f.text("measures", label(kind & 0x0F, SAMPLES));
            const SITES: &[&str] = &[
                "not said",
                "finger",
                "another site",
                "ear lobe",
                "control solution",
                "under the skin",
            ];
            let site = kind >> 4;
            f.text("worn_on", label(if site == 15 { 0 } else { site }, SITES));
        }
        "2aaa" => {
            checked(r.bytes, 9)?;
            f.when("session_started_at", r.timestamp()?);
        }
        "2aab" => {
            checked(r.bytes, 2)?;
            f.count("session_runs_for", r.uint(2)?);
        }
        "2aac" => control(r, f)?,
        _ => return Ok(false),
    }
    Ok(true)
}

/// Refuse a value of `len` bytes whose trailing checksum, if any, is wrong.
fn checked(bytes: &[u8], len: usize) -> Decoded<()> {
    if bytes.len() != len + 2 {
        return Ok(());
    }
    let (value, sum) = bytes.split_at(len);
    if crc16_ccitt_reflected(0xFFFF, value).to_le_bytes() == sum {
        Ok(())
    } else {
        Err(ProtocolError::MalformedReply(
            "the checksum is wrong".to_string(),
        ))
    }
}

fn measurement(record: &[u8], f: &mut Fields) -> Decoded<()> {
    let r = &mut Record::new(record);
    r.uint(1)?;
    let flags = r.uint(1)?;
    let has = |bit: u32| flags & (1 << bit) != 0;
    // The three status octets, low to high; only those with something set.
    let status_bits = [(7, 0), (6, 8), (5, 16)];
    let len = 6
        + status_bits.iter().filter(|(bit, _)| has(*bit)).count()
        + if has(0) { 2 } else { 0 }
        + if has(1) { 2 } else { 0 };
    checked(record, len)?;
    let glucose = r.sfloat()?;
    let minutes = r.uint(2)?;
    let mut bits = 0;
    for (bit, shift) in status_bits {
        if has(bit) {
            bits |= r.uint(1)? << shift;
        }
    }
    match glucose {
        Some(value) => f.number("glucose", value, 0),
        None => f.text("reading", "the sensor sent no valid number"),
    }
    if has(0) {
        f.some("trend", r.sfloat()?, 1);
    }
    if has(1) {
        f.some("quality", r.sfloat()?, 0);
    }
    f.count("time_since_session_start", minutes);
    if let Some(status) = status(bits) {
        f.text("sensor_status", status);
    }
    Ok(())
}

/// What the sensor says about itself and the reading, in its own terms.
fn status(bits: u32) -> Option<String> {
    const FLAGS: &[(u32, &str)] = &[
        (0, "session stopped"),
        (1, "sensor battery low"),
        (2, "wrong type of sensor"),
        (3, "sensor malfunction"),
        (4, "alert particular to this device"),
        (5, "sensor fault"),
        (8, "sensor does not know the time"),
        (9, "calibration not allowed"),
        (10, "calibration recommended"),
        (11, "calibration required"),
        (12, "sensor too hot for a valid result"),
        (13, "sensor too cold for a valid result"),
        (14, "calibration pending"),
        (16, "below the low level set on the sensor"),
        (17, "above the high level set on the sensor"),
        (18, "below the hypo level set on the sensor"),
        (19, "above the hyper level set on the sensor"),
        (20, "falling faster than the rate set on the sensor"),
        (21, "rising faster than the rate set on the sensor"),
        (22, "lower than the sensor can measure"),
        (23, "higher than the sensor can measure"),
    ];
    let said: Vec<_> = FLAGS
        .iter()
        .filter(|(bit, _)| bits & (1 << bit) != 0)
        .map(|(_, name)| *name)
        .collect();
    (!said.is_empty()).then(|| said.join(", "))
}

fn control(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    match r.uint(1)? {
        0x03 => {
            // One byte or two depending on the sensor, then perhaps the
            // two of a checksum.
            let width = 2 - (r.bytes.len() - r.at) % 2;
            checked(r.bytes, 1 + width)?;
            f.count("sending_interval", r.uint(width)?);
        }
        op @ (0x09 | 0x0C | 0x0F | 0x12) => {
            checked(r.bytes, 3)?;
            let name = match op {
                0x09 => "high_alert_level",
                0x0C => "low_alert_level",
                0x0F => "hypo_alert_level",
                _ => "hyper_alert_level",
            };
            f.some(name, r.sfloat()?, 0);
        }
        0x1C => {
            checked(r.bytes, 3)?;
            const RESULTS: &[&str] = &[
                "unknown",
                "done",
                "not supported",
                "invalid request",
                "not completed",
                "value out of range",
            ];
            r.uint(1)?;
            f.text("sensor_answer", label(r.uint(1)?, RESULTS));
        }
        _ => {}
    }
    Ok(())
}
