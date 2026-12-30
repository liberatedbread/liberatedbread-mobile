// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Standard services of a characteristic or two each: position, doors and
//! motion, clocks, and the two whose controls are drawn elsewhere.

use super::sig::{
    civil, command, label, notify, read, write, CharDef, CommandDef, Decoded, Fields, ParamDef,
    Record, ServiceDef, Wire,
};
use crate::protocol::health::valid_timestamp;

/// A keyboard, mouse or game controller. The phone keeps this service for
/// itself, so nothing is read: the names only say what the device is.
pub(super) const HUMAN_INTERFACE: ServiceDef = ServiceDef {
    uuid: "1812",
    name: "Human Interface Device",
    characteristics: &[
        read("2a4a", "HID Information", &[]),
        read("2a4b", "Report Map", &[]),
        read("2a4c", "HID Control Point", &[]),
        read("2a4d", "Report", &[]),
        read("2a4e", "Protocol Mode", &[]),
        read("2a22", "Boot Keyboard Input Report", &[]),
        read("2a32", "Boot Keyboard Output Report", &[]),
        read("2a33", "Boot Mouse Input Report", &[]),
    ],
};

/// What each input and output is depends on its descriptors, which a table
/// cannot hold: see [`super::automation_io`].
pub(super) const AUTOMATION_IO: ServiceDef = ServiceDef {
    uuid: "1815",
    name: "Automation IO",
    characteristics: &[
        read("2a56", "Digital", &[]),
        read("2a58", "Analog", &[]),
        read("2a5a", "Aggregate", &[]),
    ],
};

pub(super) const LOCATION: ServiceDef = ServiceDef {
    uuid: "1819",
    name: "Location and Navigation",
    characteristics: &[notify(
        "2a67",
        "Location and Speed",
        &[
            ("position_status", None),
            ("latitude", Some("°")),
            ("longitude", Some("°")),
            ("elevation", Some("m")),
            ("speed", Some("km/h")),
            ("distance", Some("m")),
            ("heading", Some("°")),
            ("measured_at", None),
        ],
    )],
};

const SENSORS: &[&str] = &[
    "door or window",
    "people",
    "vibration",
    "several doors or windows",
    "several for people",
    "several for vibration",
];

const SENSOR: &[ParamDef] = &[ParamDef {
    name: "sensor",
    wire: Wire::BinarySensor,
    min: 0,
    max: 5,
    per_unit: 1,
    unit: None,
    labels: SENSORS,
}];

/// A message in one piece: `[last piece, 0, id, 0, parameters]`, then each
/// parameter as `[id, length, 0, 0, value]`.
const BINARY_SENSOR_COMMANDS: &[CommandDef] = &[
    command(
        "read_sensor",
        "Ask how the sensor is now.",
        &[0x01, 0, 0x00, 0, 1, 0x02, 1, 0, 0],
        SENSOR,
    ),
    CommandDef {
        tail: &[0x03, 1, 0, 0, 1],
        ..command(
            "start_reports",
            "Have the sensor say when it changes.",
            &[0x01, 0, 0x02, 0, 2, 0x02, 1, 0, 0],
            SENSOR,
        )
    },
    CommandDef {
        tail: &[0x03, 1, 0, 0, 0],
        ..command(
            "stop_reports",
            "Have the sensor stop saying when it changes.",
            &[0x01, 0, 0x02, 0, 2, 0x02, 1, 0, 0],
            SENSOR,
        )
    },
];

pub(super) const BINARY_SENSOR: ServiceDef = ServiceDef {
    uuid: "183b",
    name: "Binary Sensor",
    characteristics: &[
        notify(
            "2b2c",
            "Sensor",
            &[
                ("sensor_answer", None),
                ("sensor", None),
                ("state", None),
                ("times_triggered", None),
                ("sensor_name", None),
                ("reports", None),
            ],
        ),
        write("2b2b", "Sensor Controls", BINARY_SENSOR_COMMANDS),
    ],
};

pub(super) const ELAPSED_TIME: ServiceDef = ServiceDef {
    uuid: "183f",
    name: "Elapsed Time",
    characteristics: &[CharDef {
        can_notify: true,
        ..read(
            "2bf2",
            "Device Clock",
            &[
                ("device_time", None),
                ("clock_shows", None),
                ("running_for", Some("s")),
                ("clock_needs_setting", None),
            ],
        )
    }],
};

/// Reads a value of these services. False for a characteristic of another.
pub(super) fn decode(
    def: &CharDef,
    recent: &[Vec<u8>],
    r: &mut Record,
    f: &mut Fields,
) -> Decoded<bool> {
    match def.uuid {
        "2a67" => location(r, f)?,
        "2b2c" => {
            if let Some(message) = whole_message(recent, r.bytes)? {
                binary_sensor(&message, f)?;
            }
        }
        "2bf2" => elapsed_time(r, f)?,
        _ => return Ok(false),
    }
    Ok(true)
}

fn location(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(2)?;
    let has = |bit: u32| flags & (1 << bit) != 0;
    const STATES: &[&str] = &["no position", "found", "estimated", "last known"];
    f.text("position_status", label(flags >> 7 & 3, STATES));
    if has(0) {
        f.number("speed", f64::from(r.uint(2)?) / 100.0 * 3.6, 1);
    }
    if has(1) {
        f.number("distance", f64::from(r.uint(3)?) / 10.0, 1);
    }
    if has(2) {
        f.number("latitude", f64::from(r.int(4)?) / 1e7, 5);
        f.number("longitude", f64::from(r.int(4)?) / 1e7, 5);
    }
    if has(3) {
        f.number("elevation", f64::from(r.int(3)?) / 100.0, 1);
    }
    if has(4) {
        f.number("heading", f64::from(r.uint(2)?) / 100.0, 0);
    }
    if has(5) {
        r.take(1)?;
    }
    if has(6) {
        f.when("measured_at", r.timestamp()?);
    }
    Ok(())
}

/// Put a message back together: each piece starts with whether it is the last
/// (bit 0) and its number (bits 1 to 5). `None` until the last piece is in, or
/// when one before it went missing.
fn whole_message(recent: &[Vec<u8>], bytes: &[u8]) -> Decoded<Option<Vec<u8>>> {
    let header = |piece: &[u8]| Record::new(piece).uint(1);
    let last = header(bytes)?;
    if last & 1 == 0 {
        return Ok(None);
    }
    let count = (last >> 1 & 0x1F) as usize;
    let Some(first) = recent.len().checked_sub(count) else {
        return Ok(None);
    };
    let mut message = Vec::new();
    for (number, piece) in recent[first..].iter().enumerate() {
        let header = header(piece)?;
        if header & 1 != 0 || (header >> 1 & 0x1F) as usize != number {
            return Ok(None);
        }
        message.extend(&piece[1..]);
    }
    message.extend(&bytes[1..]);
    Ok(Some(message))
}

fn binary_sensor(message: &[u8], f: &mut Fields) -> Decoded<()> {
    let r = &mut Record::new(message);
    r.take(3)?;
    let parameters = r.uint(1)?;
    let mut kind = None;
    let mut names = Vec::new();
    for _ in 0..parameters {
        let id = r.uint(1)?;
        let len = r.uint(1)? as usize;
        r.take(2)?;
        let value = &mut Record::new(r.take(len)?);
        match id {
            0x00 => f.text(
                "sensor_answer",
                label(value.uint(1)?, &["done", "the sensor could not"]),
            ),
            0x01 => f.text("reports", "stopped by the sensor"),
            0x02 => {
                let sensor = value.uint(1)?;
                kind = Some(sensor & 0x7F);
                let place = (sensor & 0x7F) + if sensor & 0x80 != 0 { 3 } else { 0 };
                let known = sensor & 0x7F < 3;
                f.text("sensor", label(if known { place } else { sensor }, SENSORS));
            }
            0x0A => {
                let status = value.uint(2)?;
                f.text("state", sensor_state(kind, status));
                f.count("times_triggered", status & 0x07FF);
            }
            0x0B => {
                let mut states = Vec::new();
                while value.at < len {
                    let state = sensor_state(kind, value.uint(2)?);
                    states.push(format!("{}: {state}", states.len() + 1));
                }
                f.text("state", states.join(", "));
            }
            0x0C => names.push(String::from_utf8_lossy(value.rest()).into_owned()),
            _ => {}
        }
    }
    if !names.is_empty() {
        f.text("sensor_name", names.join(", "));
    }
    Ok(())
}

/// An answer does not repeat which kind of sensor was asked, so both meanings
/// are given for it.
fn sensor_state(kind: Option<u32>, status: u32) -> &'static str {
    match (kind, status & 0x0800 != 0) {
        (Some(0), true) => "open",
        (Some(0), false) => "closed",
        (Some(_), true) => "detected",
        (Some(_), false) => "not detected",
        (None, true) => "open or detected",
        (None, false) => "closed or not detected",
    }
}

fn elapsed_time(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(1)?;
    let count = u64::from(r.uint(4)?) | u64::from(r.uint(2)?) << 32;
    r.uint(1)?;
    let quarters = r.int(1)?;
    let needs_setting = r.uint(1)? & 1 != 0;
    let per_second = [1, 10, 1000, 10_000][(flags >> 2 & 3) as usize];
    let seconds = (count / per_second) as i64;
    if flags & 0x01 != 0 {
        f.number("running_for", seconds as f64, 0);
    } else {
        // Counted from 2000, with the time zone beside it when it is used.
        const YEAR_2000: i64 = 946_684_800;
        let (utc, zoned) = (flags & 0x02 != 0, flags & 0x10 != 0);
        let offset = if utc && zoned { quarters } else { 0 };
        let at = YEAR_2000 + seconds + i64::from(offset) * 900;
        // Past any clock's reach, and past what four digits of year hold.
        if at < 253_402_300_800 {
            let (year, month, day, hour, minute, second) = civil(at);
            f.when(
                "device_time",
                valid_timestamp(
                    year.into(),
                    month.into(),
                    day.into(),
                    hour.into(),
                    minute.into(),
                    second.into(),
                ),
            );
        }
        f.text(
            "clock_shows",
            if utc && !zoned { "UTC" } else { "local time" },
        );
    }
    f.yes_no("clock_needs_setting", needs_setting);
    Ok(())
}

pub(super) const BATTERY_STATUS_FIELDS: &[&str] = &[
    "battery_present",
    "charging",
    "charge_level",
    "wired_power",
    "wireless_power",
    "service_required",
    "charging_fault",
];

/// Battery Level Status, a part of the Battery service.
pub(super) fn battery_status(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(1)?;
    let power = r.uint(2)?;
    let part = |shift: u32, mask: u32| power >> shift & mask;
    // Each says nothing where the device does not know.
    let mut say = |name: &str, value: u32, names: &[&str]| {
        if let Some(said) = names.get(value as usize).filter(|said| !said.is_empty()) {
            f.text(name, *said);
        }
    };
    say("battery_present", part(0, 1), &["no", "yes"]);
    say(
        "charging",
        part(5, 3),
        &["", "charging", "in use", "not in use"],
    );
    say("charge_level", part(7, 3), &["", "good", "low", "critical"]);
    say("wired_power", part(1, 3), &["no", "yes"]);
    say("wireless_power", part(3, 3), &["no", "yes"]);
    r.take(if flags & 0x01 != 0 { 2 } else { 0 })?;
    r.take(if flags & 0x02 != 0 { 1 } else { 0 })?;
    let more = if flags & 0x04 != 0 { r.uint(1)? } else { 2 };
    say("service_required", more & 3, &["no", "yes"]);
    if part(12, 7) != 0 {
        f.yes_no("charging_fault", true);
    }
    Ok(())
}
