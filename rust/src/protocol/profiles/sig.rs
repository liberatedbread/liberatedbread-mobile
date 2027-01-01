// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The measurement and alert services the Bluetooth SIG defines for everyone:
//! heart-rate straps, thermometers, scales, bike sensors, gym machines and key
//! finders that speak nothing but the published standard.
//!
//! Such a device needs no spec, so none is asked for: the tables here say what
//! each characteristic holds, and [`decode`] reads it. Layouts follow the
//! public GATT Specification Supplement and the service specifications.
//!
//! Readings come out in one unit per quantity (°C, kg, m, mmHg) whatever the
//! device was set to, because a field's unit is stated once for the field and
//! not per record.
//!
//! Decoding is a pure function of the record and the few before it. Speed and
//! cadence sensors send running totals, so a rate only exists between two
//! records; the caller hands the earlier ones over rather than this module
//! keeping state per connection.

use super::{audio, cgm, simple};
use crate::codec::crc::crc16_ccitt_reflected;
use crate::codec::types::{DecodedValue, DecodedValues};
use crate::error::ProtocolError;
use crate::protocol::health::{decode_sfloat, is_leap, valid_timestamp, MMHG_PER_KPA};
use crate::protocol::traits::{DeviceProtocol, FieldMeta};
use crate::protocol::{EncodedFrame, EncodedWrite, ReplyField, ReplyWait};
use std::collections::HashMap;

/// One characteristic of a standard service.
#[derive(Debug, PartialEq, Eq)]
pub struct CharDef {
    /// Short UUID in [`super::normalize_uuid`] form.
    pub uuid: &'static str,
    pub name: &'static str,
    pub can_read: bool,
    pub can_notify: bool,
    /// Every field [`decode`] may report for it, with its unit.
    pub fields: &'static [(&'static str, Option<&'static str>)],
    pub commands: &'static [CommandDef],
    /// Set for a control point: a characteristic that answers every write.
    pub answers: Option<Answers>,
    /// What has to be read off the device before a command can be written.
    pub needs: Option<Needs>,
}

/// How a control point answers: `[code, the op it was sent, result]`, or just
/// `[op, result]` for one with no code, where a result of 1 means done.
#[derive(Debug, PartialEq, Eq)]
pub struct Answers {
    pub code: Option<u8>,
    /// How long the device may take to act before it answers.
    pub timeout_ms: u32,
    /// The op that must be sent before a command is listened to.
    pub ask_first: Option<u8>,
}

/// What a command is completed with, from another characteristic of the same
/// service read just before it.
#[derive(Debug, PartialEq, Eq)]
pub enum Needs {
    /// A counter the device moves on with every change, so that a command
    /// meant for how things were is refused. It goes right after the op.
    Counter { from: &'static str, at: usize },
    /// Whether `bit` of byte `at` is set: then each command ends in a CRC.
    Crc {
        from: &'static str,
        at: usize,
        bit: u8,
    },
}

impl Needs {
    pub fn from(&self) -> &'static str {
        match self {
            Needs::Counter { from, .. } | Needs::Crc { from, .. } => from,
        }
    }
}

/// A write a standard characteristic accepts: fixed bytes, then each
/// parameter, then the closing bytes.
#[derive(Debug, PartialEq, Eq)]
pub struct CommandDef {
    pub name: &'static str,
    pub description: &'static str,
    pub bytes: &'static [u8],
    pub params: &'static [ParamDef],
    pub tail: &'static [u8],
    /// Sent without waiting to be let in, because waiting is the greater risk.
    pub urgent: bool,
    /// The op that carries what was asked for, where that is not a result.
    pub reply: Option<u8>,
    /// What to know before sending it, for one that cannot be taken back.
    pub caution: Option<&'static str>,
}

/// One value of a [`CommandDef`]. The range is in raw counts, as a spec's is.
#[derive(Debug, PartialEq, Eq)]
pub struct ParamDef {
    pub name: &'static str,
    pub wire: Wire,
    pub min: i64,
    pub max: i64,
    /// Raw counts to one unit.
    pub per_unit: u32,
    pub unit: Option<&'static str>,
    /// What each value from [`Self::min`] up is called, for a choice.
    pub labels: &'static [&'static str],
}

/// How a [`ParamDef`] is written, little-endian.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Wire {
    U8,
    U16,
    I8,
    I16,
    /// 0 to 100 on the screen, 0 to 255 to the device.
    Percent,
    /// One of the six sensor types of the Binary Sensor service, in order.
    BinarySensor,
    /// The phone's own date and time as the Current Time record. The caller
    /// gives the seconds since 1970 on the clock on the wall, time zone and
    /// all; the user is never asked.
    Clock,
    /// The same clock as a glucose monitor's session start: the date and time,
    /// and that neither time zone nor summer time is known.
    SessionClock,
}

impl Wire {
    pub fn type_name(self) -> &'static str {
        match self {
            Wire::U8 | Wire::Percent | Wire::BinarySensor => "uint8",
            Wire::U16 => "uint16",
            Wire::I8 => "int8",
            Wire::I16 => "int16",
            Wire::Clock | Wire::SessionClock => "uint32",
        }
    }

    /// Whether the phone's clock fills it in, rather than the user.
    pub fn is_clock(self) -> bool {
        matches!(self, Wire::Clock | Wire::SessionClock)
    }
}

pub(super) const fn command(
    name: &'static str,
    description: &'static str,
    bytes: &'static [u8],
    params: &'static [ParamDef],
) -> CommandDef {
    CommandDef {
        name,
        description,
        bytes,
        params,
        tail: &[],
        urgent: false,
        reply: None,
        caution: None,
    }
}

/// A standard service: its short UUID, name and characteristics.
#[derive(Debug, PartialEq, Eq)]
pub struct ServiceDef {
    pub uuid: &'static str,
    pub name: &'static str,
    pub characteristics: &'static [CharDef],
}

impl ServiceDef {
    /// The definition of a characteristic, whichever of several it is: a
    /// client tells those apart with a `#1` after the UUID.
    pub fn characteristic(&self, char_uuid: &str) -> Option<&'static CharDef> {
        let uuid = char_uuid.split('#').next().unwrap_or(char_uuid);
        let short = super::normalize_uuid(uuid);
        self.characteristics.iter().find(|c| c.uuid == short)
    }
}

pub(super) const fn read(
    uuid: &'static str,
    name: &'static str,
    fields: &'static [(&'static str, Option<&'static str>)],
) -> CharDef {
    CharDef {
        uuid,
        name,
        can_read: true,
        can_notify: false,
        fields,
        commands: &[],
        answers: None,
        needs: None,
    }
}

pub(super) const fn notify(
    uuid: &'static str,
    name: &'static str,
    fields: &'static [(&'static str, Option<&'static str>)],
) -> CharDef {
    CharDef {
        uuid,
        name,
        can_read: false,
        can_notify: true,
        fields,
        commands: &[],
        answers: None,
        needs: None,
    }
}

pub(super) const fn write(
    uuid: &'static str,
    name: &'static str,
    commands: &'static [CommandDef],
) -> CharDef {
    CharDef {
        uuid,
        name,
        can_read: false,
        can_notify: false,
        fields: &[],
        commands,
        answers: None,
        needs: None,
    }
}

/// A control point. Its answer is a field so that it is subscribed to: a
/// device refuses a command nobody is listening for the answer to.
pub(super) const fn control(
    uuid: &'static str,
    name: &'static str,
    fields: &'static [(&'static str, Option<&'static str>)],
    commands: &'static [CommandDef],
    answers: Answers,
) -> CharDef {
    CharDef {
        uuid,
        name,
        can_read: false,
        can_notify: true,
        fields,
        commands,
        answers: Some(answers),
        needs: None,
    }
}

const ALERT_COMMANDS: &[CommandDef] = &[
    command(
        "high_alert",
        "Sound or flash the strongest alert the device has.",
        &[2],
        &[],
    ),
    command("mild_alert", "Sound or flash a gentler alert.", &[1], &[]),
    command("stop_alert", "Stop alerting.", &[0], &[]),
];

const LINK_LOSS_COMMANDS: &[CommandDef] = &[
    command(
        "high_alert_when_link_is_lost",
        "Alert loudly when the connection drops.",
        &[2],
        &[],
    ),
    command(
        "mild_alert_when_link_is_lost",
        "Alert gently when the connection drops.",
        &[1],
        &[],
    ),
    command(
        "stay_quiet_when_link_is_lost",
        "Do nothing when the connection drops.",
        &[0],
        &[],
    ),
];

/// Where a bike or running sensor can say it is mounted, by its number.
const SENSOR_LOCATIONS: &[&str] = &[
    "other",
    "top of shoe",
    "in shoe",
    "hip",
    "front wheel",
    "left crank",
    "right crank",
    "left pedal",
    "right pedal",
    "front hub",
    "rear dropout",
    "chainstay",
    "rear wheel",
    "rear hub",
    "chest",
    "spider",
    "chain ring",
];

const SENSOR_LOCATION: &[ParamDef] = &[ParamDef {
    name: "worn_on",
    wire: Wire::U8,
    min: 0,
    max: 16,
    per_unit: 1,
    unit: None,
    labels: SENSOR_LOCATIONS,
}];

const SET_SENSOR_LOCATION: &str =
    "Tell the sensor where it is mounted. It refuses places it was not made for.";

const RUNNING_CONTROLS: &[CommandDef] = &[
    command(
        "reset_distance",
        "Start counting distance from zero.",
        &[0x01, 0, 0, 0, 0],
        &[],
    ),
    command(
        "calibrate_sensor",
        "Start the sensor's own calibration. Its manual says how to hold or move it meanwhile.",
        &[0x02],
        &[],
    ),
    command(
        "set_sensor_location",
        SET_SENSOR_LOCATION,
        &[0x03],
        SENSOR_LOCATION,
    ),
];

const CYCLING_CONTROLS: &[CommandDef] = &[
    command(
        "reset_wheel_revolutions",
        "Start counting wheel turns from zero.",
        &[0x01, 0, 0, 0, 0],
        &[],
    ),
    command(
        "set_sensor_location",
        SET_SENSOR_LOCATION,
        &[0x03],
        SENSOR_LOCATION,
    ),
];

const POWER_CONTROLS: &[CommandDef] = &[
    command(
        "zero_offset",
        "Calibrate the power meter. Get off the bike and hold the cranks still, \
         straight up and down.",
        &[0x0C],
        &[],
    ),
    command(
        "set_crank_length",
        "Set the crank length the power is worked out from.",
        &[0x04],
        &[ParamDef {
            name: "crank_length",
            wire: Wire::U16,
            min: 200,
            max: 400,
            per_unit: 2,
            unit: Some("mm"),
            labels: &[],
        }],
    ),
    command(
        "set_sensor_location",
        SET_SENSOR_LOCATION,
        &[0x02],
        SENSOR_LOCATION,
    ),
];

const SPEED_CADENCE_ANSWERS: Answers = Answers {
    code: Some(0x10),
    timeout_ms: 30_000,
    ask_first: None,
};

/// The names here are the ones the app's treadmill card looks for.
const GYM_CONTROLS: &[CommandDef] = &[
    command(
        "start_or_resume",
        "Start the machine, or carry on after a pause. A treadmill's belt starts \
         moving, perhaps at its last speed.",
        &[0x07],
        &[],
    ),
    command(
        "pause",
        "Pause the workout. A treadmill's belt slows to a stop.",
        &[0x08, 0x02],
        &[],
    ),
    CommandDef {
        name: "stop",
        description: "Stop the machine.",
        bytes: &[0x08, 0x01],
        params: &[],
        tail: &[],
        urgent: true,
        reply: None,
        caution: None,
    },
    command(
        "set_target_speed",
        "Set the speed. A moving belt changes speed at once.",
        &[0x02],
        &[ParamDef {
            name: "target_speed",
            wire: Wire::U16,
            min: 0,
            max: 2500,
            per_unit: 100,
            unit: Some("km/h"),
            labels: &[],
        }],
    ),
    command(
        "set_target_incline",
        "Set how steep the deck is.",
        &[0x03],
        &[ParamDef {
            name: "target_incline",
            wire: Wire::I16,
            min: -100,
            max: 400,
            per_unit: 10,
            unit: Some("%"),
            labels: &[],
        }],
    ),
    command(
        "set_target_resistance",
        "Set how hard it is to turn, on the machine's own scale.",
        &[0x04],
        &[ParamDef {
            name: "target_resistance",
            wire: Wire::U8,
            min: 0,
            max: 255,
            per_unit: 10,
            unit: None,
            labels: &[],
        }],
    ),
    command(
        "set_target_power",
        "Have the machine hold you at this power, whatever your pace.",
        &[0x05],
        &[ParamDef {
            name: "target_power",
            wire: Wire::I16,
            min: 0,
            max: 1500,
            per_unit: 1,
            unit: Some("W"),
            labels: &[],
        }],
    ),
    command(
        "reset_machine",
        "Put the machine's targets back to how it starts up.",
        &[0x01],
        &[],
    ),
];

const TEMPERATURE_FIELDS: &[(&str, Option<&str>)] = &[
    ("temperature", Some("°C")),
    ("measured_at", None),
    ("measured_on", None),
];

const BLOOD_PRESSURE_FIELDS: &[(&str, Option<&str>)] = &[
    ("systolic", Some("mmHg")),
    ("diastolic", Some("mmHg")),
    ("mean_arterial_pressure", Some("mmHg")),
    ("pulse_rate", Some("bpm")),
    ("measured_at", None),
    ("user", None),
    ("body_movement", None),
    ("cuff_too_loose", None),
    ("irregular_pulse", None),
    ("improper_position", None),
];

const FITNESS_FIELDS: &[(&str, Option<&str>)] = &[
    ("speed", Some("km/h")),
    ("average_speed", Some("km/h")),
    ("cadence", Some("rpm")),
    ("average_cadence", Some("rpm")),
    ("step_rate", Some("steps/min")),
    ("average_step_rate", Some("steps/min")),
    ("strides", None),
    ("stroke_rate", Some("strokes/min")),
    ("average_stroke_rate", Some("strokes/min")),
    ("strokes", None),
    ("distance", Some("m")),
    ("pace_per_500_m", Some("s")),
    ("average_pace_per_500_m", Some("s")),
    ("incline", Some("%")),
    ("ramp_angle", Some("°")),
    ("elevation_gained", Some("m")),
    ("elevation_lost", Some("m")),
    ("resistance_level", None),
    ("power", Some("W")),
    ("average_power", Some("W")),
    ("belt_force", Some("N")),
    ("energy", Some("kcal")),
    ("energy_per_hour", Some("kcal/h")),
    ("energy_per_minute", Some("kcal/min")),
    ("heart_rate", Some("bpm")),
    ("metabolic_equivalent", Some("MET")),
    ("elapsed_time", Some("s")),
    ("remaining_time", Some("s")),
];

const MICROGRAMS: Option<&str> = Some("µg/m³");

/// The control point that has a sensor send the readings it kept. Its answer
/// is a field so that it is subscribed to: a meter refuses a request nobody
/// is listening for the answer to. Deleting them is not offered.
pub(super) const RECORDS: CharDef = CharDef {
    uuid: "2a52",
    name: "Stored Records",
    can_read: false,
    can_notify: true,
    fields: &[("meter_answer", None), ("stored_records", None)],
    answers: None,
    needs: None,
    commands: &[
        command(
            "send_latest_record",
            "Ask for the newest stored reading.",
            &[0x01, 0x06],
            &[],
        ),
        command(
            "send_all_records",
            "Ask for every stored reading.",
            &[0x01, 0x01],
            &[],
        ),
        command(
            "count_records",
            "Ask how many readings are stored.",
            &[0x04, 0x01],
            &[],
        ),
        command(
            "stop_sending_records",
            "Stop sending stored readings.",
            &[0x03, 0x00],
            &[],
        ),
    ],
};

/// Every service this module answers for. Battery and Device Information have
/// modules of their own.
pub const SERVICES: &[ServiceDef] = &[
    ServiceDef {
        uuid: "1802",
        name: "Immediate Alert",
        characteristics: &[write("2a06", "Alert", ALERT_COMMANDS)],
    },
    ServiceDef {
        uuid: "1803",
        name: "Link Loss",
        characteristics: &[CharDef {
            uuid: "2a06",
            name: "Alert When Link Is Lost",
            can_read: true,
            can_notify: false,
            fields: &[("alert_level", None)],
            commands: LINK_LOSS_COMMANDS,
            answers: None,
            needs: None,
        }],
    },
    ServiceDef {
        uuid: "1804",
        name: "Tx Power",
        characteristics: &[read(
            "2a07",
            "Transmit Power",
            &[("transmit_power", Some("dBm"))],
        )],
    },
    ServiceDef {
        uuid: "1805",
        name: "Current Time",
        characteristics: &[CharDef {
            uuid: "2a2b",
            name: "Current Time",
            can_read: true,
            can_notify: true,
            fields: &[("device_time", None)],
            commands: &[command(
                "set_to_phone_time",
                "Set the device's clock to this phone's date and time.",
                &[],
                &[ParamDef {
                    name: "phone_time",
                    wire: Wire::Clock,
                    min: 0,
                    max: u32::MAX as i64,
                    per_unit: 1,
                    unit: None,
                    labels: &[],
                }],
            )],
            answers: None,
            needs: None,
        }],
    },
    ServiceDef {
        uuid: "1808",
        name: "Glucose",
        characteristics: &[
            notify(
                "2a18",
                "Glucose Measurement",
                &[
                    ("glucose", Some("mg/dL")),
                    ("glucose_molar", Some("mmol/L")),
                    ("measured_at", None),
                    ("time_offset", Some("min")),
                    ("record_number", None),
                ],
            ),
            RECORDS,
        ],
    },
    ServiceDef {
        uuid: "1809",
        name: "Health Thermometer",
        characteristics: &[
            notify("2a1c", "Temperature Measurement", TEMPERATURE_FIELDS),
            notify("2a1e", "Intermediate Temperature", TEMPERATURE_FIELDS),
            read("2a1d", "Temperature Type", &[("measured_on", None)]),
        ],
    },
    ServiceDef {
        uuid: "180d",
        name: "Heart Rate",
        characteristics: &[
            notify(
                "2a37",
                "Heart Rate Measurement",
                &[
                    ("heart_rate", Some("bpm")),
                    ("skin_contact", None),
                    ("energy_expended", Some("kJ")),
                    ("beat_interval", Some("ms")),
                ],
            ),
            read("2a38", "Body Sensor Location", &[("worn_on", None)]),
            write(
                "2a39",
                "Heart Rate Control",
                &[command(
                    "reset_energy_expended",
                    "Start counting energy expended from zero.",
                    &[0x01],
                    &[],
                )],
            ),
        ],
    },
    ServiceDef {
        uuid: "1810",
        name: "Blood Pressure",
        characteristics: &[
            notify("2a35", "Blood Pressure Measurement", BLOOD_PRESSURE_FIELDS),
            notify(
                "2a36",
                "Cuff Pressure",
                &[("cuff_pressure", Some("mmHg")), ("pulse_rate", Some("bpm"))],
            ),
        ],
    },
    ServiceDef {
        uuid: "1814",
        name: "Running Speed and Cadence",
        characteristics: &[
            notify(
                "2a53",
                "Running Measurement",
                &[
                    ("speed", Some("km/h")),
                    ("cadence", Some("steps/min")),
                    ("stride_length", Some("m")),
                    ("distance", Some("m")),
                    ("gait", None),
                ],
            ),
            read("2a5d", "Sensor Location", &[("worn_on", None)]),
            control(
                "2a55",
                "Sensor Controls",
                &[("sensor_answer", None)],
                RUNNING_CONTROLS,
                SPEED_CADENCE_ANSWERS,
            ),
        ],
    },
    ServiceDef {
        uuid: "1816",
        name: "Cycling Speed and Cadence",
        characteristics: &[
            notify(
                "2a5b",
                "Cycling Measurement",
                &[
                    ("cadence", Some("rpm")),
                    ("wheel_speed", Some("rpm")),
                    ("wheel_revolutions", None),
                    ("crank_revolutions", None),
                ],
            ),
            read("2a5d", "Sensor Location", &[("worn_on", None)]),
            control(
                "2a55",
                "Sensor Controls",
                &[("sensor_answer", None)],
                CYCLING_CONTROLS,
                SPEED_CADENCE_ANSWERS,
            ),
        ],
    },
    ServiceDef {
        uuid: "1818",
        name: "Cycling Power",
        characteristics: &[
            notify(
                "2a63",
                "Cycling Power Measurement",
                &[
                    ("power", Some("W")),
                    ("cadence", Some("rpm")),
                    ("wheel_speed", Some("rpm")),
                    ("pedal_power_balance", Some("%")),
                    ("accumulated_torque", Some("N·m")),
                    ("accumulated_energy", Some("kJ")),
                ],
            ),
            read("2a5d", "Sensor Location", &[("worn_on", None)]),
            control(
                "2a66",
                "Power Meter Controls",
                &[("sensor_answer", None), ("zero_offset", None)],
                POWER_CONTROLS,
                Answers {
                    code: Some(0x20),
                    timeout_ms: 30_000,
                    ask_first: None,
                },
            ),
        ],
    },
    ServiceDef {
        uuid: "181a",
        name: "Environmental Sensing",
        characteristics: &[
            environment("2a6e", "Temperature", &[("temperature", Some("°C"))]),
            environment("2a6f", "Humidity", &[("humidity", Some("%"))]),
            environment("2a6d", "Pressure", &[("pressure", Some("hPa"))]),
            environment("2a6c", "Elevation", &[("elevation", Some("m"))]),
            environment("2a76", "UV Index", &[("uv_index", None)]),
            environment("2a77", "Irradiance", &[("irradiance", Some("W/m²"))]),
            environment("2a7b", "Dew Point", &[("dew_point", Some("°C"))]),
            environment("2a7a", "Heat Index", &[("heat_index", Some("°C"))]),
            environment("2a79", "Wind Chill", &[("wind_chill", Some("°C"))]),
            environment("2a70", "True Wind Speed", &[("wind_speed", Some("m/s"))]),
            environment(
                "2a71",
                "True Wind Direction",
                &[("wind_direction", Some("°"))],
            ),
            environment(
                "2a72",
                "Apparent Wind Speed",
                &[("apparent_wind_speed", Some("m/s"))],
            ),
            environment(
                "2a73",
                "Apparent Wind Direction",
                &[("apparent_wind_direction", Some("°"))],
            ),
            environment("2afb", "Illuminance", &[("illuminance", Some("lx"))]),
            environment("2b8c", "CO₂ Concentration", &[("co2", Some("ppm"))]),
            environment(
                "2a75",
                "Pollen Concentration",
                &[("pollen", Some("grains/m³"))],
            ),
            environment("2be4", "Noise", &[("noise", Some("dB"))]),
            environment("2bcf", "Ammonia", &[("ammonia", MICROGRAMS)]),
            environment(
                "2bd0",
                "Carbon Monoxide",
                &[("carbon_monoxide", MICROGRAMS)],
            ),
            environment("2bd1", "Methane", &[("methane", Some("ppb"))]),
            environment(
                "2bd2",
                "Nitrogen Dioxide",
                &[("nitrogen_dioxide", MICROGRAMS)],
            ),
            environment(
                "2bd3",
                "Volatile Organic Compounds",
                &[("volatile_organic_compounds", MICROGRAMS)],
            ),
            environment("2bd4", "Ozone", &[("ozone", MICROGRAMS)]),
            environment("2bd5", "Particulate Matter PM1", &[("pm1", MICROGRAMS)]),
            environment("2bd6", "Particulate Matter PM2.5", &[("pm2_5", MICROGRAMS)]),
            environment("2bd7", "Particulate Matter PM10", &[("pm10", MICROGRAMS)]),
            environment("2bd8", "Sulfur Dioxide", &[("sulfur_dioxide", MICROGRAMS)]),
        ],
    },
    ServiceDef {
        uuid: "181b",
        name: "Body Composition",
        characteristics: &[notify(
            "2a9c",
            "Body Composition Measurement",
            &[
                ("body_fat", Some("%")),
                ("weight", Some("kg")),
                ("muscle", Some("%")),
                ("muscle_mass", Some("kg")),
                ("fat_free_mass", Some("kg")),
                ("soft_lean_mass", Some("kg")),
                ("body_water_mass", Some("kg")),
                ("impedance", Some("Ω")),
                ("basal_metabolism", Some("kJ")),
                ("height", Some("m")),
                ("measured_at", None),
                ("user", None),
            ],
        )],
    },
    ServiceDef {
        uuid: "181d",
        name: "Weight Scale",
        characteristics: &[notify(
            "2a9d",
            "Weight Measurement",
            &[
                ("weight", Some("kg")),
                ("body_mass_index", None),
                ("height", Some("m")),
                ("measured_at", None),
                ("user", None),
            ],
        )],
    },
    ServiceDef {
        uuid: "1822",
        name: "Pulse Oximeter",
        characteristics: &[
            notify(
                "2a5e",
                "Spot-Check Measurement",
                &[
                    ("oxygen_saturation", Some("%")),
                    ("pulse_rate", Some("bpm")),
                    ("pulse_amplitude_index", Some("%")),
                    ("measured_at", None),
                ],
            ),
            notify(
                "2a5f",
                "Continuous Measurement",
                &[
                    ("oxygen_saturation", Some("%")),
                    ("pulse_rate", Some("bpm")),
                    ("pulse_amplitude_index", Some("%")),
                ],
            ),
            RECORDS,
        ],
    },
    audio::INPUT_CONTROL,
    audio::VOLUME_CONTROL,
    audio::VOLUME_OFFSET,
    audio::COORDINATED_SET,
    audio::MEDIA_CONTROL,
    audio::GENERIC_MEDIA_CONTROL,
    audio::MICROPHONE_CONTROL,
    audio::HEARING_ACCESS,
    cgm::CONTINUOUS_GLUCOSE,
    simple::HUMAN_INTERFACE,
    simple::AUTOMATION_IO,
    simple::LOCATION,
    simple::BINARY_SENSOR,
    simple::ELAPSED_TIME,
    ServiceDef {
        uuid: "1826",
        name: "Fitness Machine",
        characteristics: &[
            control(
                "2ad9",
                "Machine Controls",
                &[("machine_answer", None)],
                GYM_CONTROLS,
                Answers {
                    code: Some(0x80),
                    timeout_ms: 5_000,
                    ask_first: Some(0x00),
                },
            ),
            notify("2ada", "Machine Status", &[("machine_status", None)]),
            notify("2acd", "Treadmill", FITNESS_FIELDS),
            notify("2ace", "Cross Trainer", FITNESS_FIELDS),
            notify("2ad1", "Rower", FITNESS_FIELDS),
            notify("2ad2", "Indoor Bike", FITNESS_FIELDS),
            CharDef {
                uuid: "2ad3",
                name: "Training Status",
                can_read: true,
                can_notify: true,
                fields: &[("training_status", None)],
                commands: &[],
                answers: None,
                needs: None,
            },
            read("2acc", "Machine Features", &[("can_be_set", None)]),
            read(
                "2ad4",
                "Speed Range",
                &[
                    ("lowest_speed", Some("km/h")),
                    ("highest_speed", Some("km/h")),
                    ("speed_step", Some("km/h")),
                ],
            ),
            read(
                "2ad5",
                "Incline Range",
                &[
                    ("lowest_incline", Some("%")),
                    ("highest_incline", Some("%")),
                    ("incline_step", Some("%")),
                ],
            ),
            read(
                "2ad6",
                "Resistance Range",
                &[
                    ("lowest_resistance", None),
                    ("highest_resistance", None),
                    ("resistance_step", None),
                ],
            ),
            read(
                "2ad8",
                "Power Range",
                &[
                    ("lowest_power", Some("W")),
                    ("highest_power", Some("W")),
                    ("power_step", Some("W")),
                ],
            ),
        ],
    },
];

const fn environment(
    uuid: &'static str,
    name: &'static str,
    fields: &'static [(&'static str, Option<&'static str>)],
) -> CharDef {
    CharDef {
        uuid,
        name,
        can_read: true,
        can_notify: true,
        fields,
        commands: &[],
        answers: None,
        needs: None,
    }
}

/// The definition for a service's short UUID.
pub fn service(short_uuid: &str) -> Option<&'static ServiceDef> {
    SERVICES.iter().find(|s| s.uuid == short_uuid)
}

/// [`DeviceProtocol`] over one [`ServiceDef`].
pub struct SigServiceProtocol(pub &'static ServiceDef);

impl SigServiceProtocol {
    fn char_def(&self, char_uuid: &str) -> Option<&'static CharDef> {
        self.0.characteristic(char_uuid)
    }
}

impl SigServiceProtocol {
    fn find(
        &self,
        char_uuid: &str,
        command_name: &str,
    ) -> Decoded<(&'static CharDef, &'static CommandDef)> {
        let def =
            self.char_def(char_uuid)
                .ok_or_else(|| ProtocolError::CharacteristicNotFound {
                    uuid: char_uuid.to_string(),
                })?;
        let command = def
            .commands
            .iter()
            .find(|c| c.name == command_name)
            .ok_or_else(|| ProtocolError::CommandNotFound {
                uuid: char_uuid.to_string(),
                command: command_name.to_string(),
            })?;
        Ok((def, command))
    }

    /// The characteristic to read before a command to `char_uuid`, whose value
    /// [`Self::exchange`] then wants.
    pub fn needs(&self, char_uuid: &str) -> Option<&'static str> {
        self.char_def(char_uuid)?.needs.as_ref().map(Needs::from)
    }

    /// The conversation a command to a control point is, or `None` for one
    /// that is only a write. `state` is the value of the characteristic
    /// [`Self::needs`] names.
    pub fn exchange(
        &self,
        char_uuid: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
        state: Option<&[u8]>,
    ) -> Result<Option<EncodedFrame>, ProtocolError> {
        let (def, command) = self.find(char_uuid, command_name)?;
        if def.answers.is_none() && def.needs.is_none() {
            return Ok(None);
        }
        let mut plan = EncodedFrame::default();
        let mut write = |bytes| {
            plan.writes.push(EncodedWrite {
                characteristic_uuid: char_uuid.to_string(),
                bytes,
            });
            plan.writes.len() - 1
        };
        let mut waits = Vec::new();
        let bytes = encode(def, command, params, state)?;
        let op = bytes[0];
        if let Some(answers) = &def.answers {
            let answer = |op| answers.code.into_iter().chain([op]).collect::<Vec<u8>>();
            let wait = |after_write, expect_prefix, must_carry, error_prefixes| ReplyWait {
                after_write,
                characteristic_uuid: char_uuid.to_string(),
                expect_prefix,
                must_carry,
                error_prefixes,
                timeout_ms: answers.timeout_ms,
            };
            if let Some(ask) = answers.ask_first {
                let asked = write(vec![ask]);
                // Any answer will do: some machines refuse the request and
                // then obey, and one that will not obey says so to the
                // command itself.
                if !command.urgent {
                    waits.push(wait(asked, answer(ask), None, Vec::new()));
                }
            }
            let sent = write(bytes);
            waits.push(match command.reply {
                Some(reply) => wait(sent, vec![reply], None, vec![answer(op)]),
                None => {
                    let expect = answer(op);
                    let done = ReplyField {
                        offset: expect.len(),
                        bytes: vec![1],
                    };
                    wait(sent, expect, Some(done), Vec::new())
                }
            });
        } else {
            write(bytes);
        }
        plan.packets = plan.writes.len() as u32;
        plan.reply_waits = waits;
        Ok(Some(plan))
    }
}

/// A command's fixed bytes, then its parameters, completed with what `state`
/// says where [`CharDef::needs`] asks for it.
fn encode(
    def: &CharDef,
    command: &CommandDef,
    params: &HashMap<String, f64>,
    state: Option<&[u8]>,
) -> Result<Vec<u8>, ProtocolError> {
    let needed = |at: usize| {
        let state = state.ok_or_else(|| ProtocolError::ParameterMissing("device state".into()))?;
        state.get(at).copied().ok_or(ProtocolError::BufferTooShort {
            needed: at + 1,
            got: state.len(),
        })
    };
    let mut bytes = command.bytes.to_vec();
    if let Some(Needs::Counter { at, .. }) = def.needs {
        bytes.push(needed(at)?);
    }
    for param in command.params {
        let value = *params
            .get(param.name)
            .ok_or_else(|| ProtocolError::ParameterMissing(param.name.to_string()))?;
        let raw = value.round();
        // NaN is in no range, so this refuses it too.
        if !(param.min as f64..=param.max as f64).contains(&raw) {
            return Err(ProtocolError::ParameterInvalid {
                name: param.name.to_string(),
                value,
                reason: format!("must be between {} and {}", param.min, param.max),
            });
        }
        let raw = raw as i64;
        match param.wire {
            Wire::U8 => bytes.push(raw as u8),
            Wire::U16 => bytes.extend((raw as u16).to_le_bytes()),
            Wire::I8 => bytes.push(raw as i8 as u8),
            Wire::I16 => bytes.extend((raw as i16).to_le_bytes()),
            Wire::Percent => bytes.push((raw as f64 * 255.0 / 100.0).round() as u8),
            // The second three are for a sensor with several parts.
            Wire::BinarySensor => bytes.push(raw as u8 % 3 + if raw > 2 { 0x80 } else { 0 }),
            Wire::Clock => bytes.extend(current_time(raw)),
            Wire::SessionClock => {
                bytes.extend(&current_time(raw)[..7]);
                bytes.extend([0x80, 0xFF]);
            }
        }
    }
    bytes.extend(command.tail);
    if let Some(Needs::Crc { at, bit, .. }) = def.needs {
        if needed(at)? & (1 << bit) != 0 {
            bytes.extend(crc16_ccitt_reflected(0xFFFF, &bytes).to_le_bytes());
        }
    }
    Ok(bytes)
}

/// The year, month, day, hour, minute and second `seconds` after 1970 began.
pub(super) fn civil(seconds: i64) -> (u16, u8, u8, u8, u8, u8) {
    let (days, second) = (seconds / 86_400, seconds % 86_400);
    let (mut year, mut day) = (1970u16, days);
    let leap = |year: u16| is_leap(i32::from(year));
    while day >= 365 + i64::from(leap(year)) {
        day -= 365 + i64::from(leap(year));
        year += 1;
    }
    let february = 28 + i64::from(leap(year));
    let mut month = 1;
    for length in [31, february, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31] {
        if day < length {
            break;
        }
        day -= length;
        month += 1;
    }
    (
        year,
        month,
        day as u8 + 1,
        (second / 3600) as u8,
        (second / 60 % 60) as u8,
        (second % 60) as u8,
    )
}

/// The Current Time record for `seconds` since 1970, set by hand.
fn current_time(seconds: i64) -> [u8; 10] {
    let (year, month, day, hour, minute, second) = civil(seconds);
    let [low, high] = year.to_le_bytes();
    // Monday is 1, and 1970 began on a Thursday.
    let weekday = ((seconds / 86_400 + 3) % 7) as u8 + 1;
    // The last byte: adjusted by hand.
    [low, high, month, day, hour, minute, second, weekday, 0, 1]
}

impl DeviceProtocol for SigServiceProtocol {
    fn encode_command(
        &self,
        char_uuid: &str,
        command_name: &str,
        params: &HashMap<String, f64>,
    ) -> Result<Vec<u8>, ProtocolError> {
        let (def, command) = self.find(char_uuid, command_name)?;
        encode(def, command, params, None)
    }

    fn decode_value(&self, char_uuid: &str, bytes: &[u8]) -> Result<DecodedValues, ProtocolError> {
        self.decode_after(char_uuid, &[], bytes)
    }

    fn decode_after(
        &self,
        char_uuid: &str,
        recent: &[Vec<u8>],
        bytes: &[u8],
    ) -> Result<DecodedValues, ProtocolError> {
        let def = self
            .char_def(char_uuid)
            .filter(|c| !c.fields.is_empty())
            .ok_or_else(|| ProtocolError::CharacteristicNotFound {
                uuid: char_uuid.to_string(),
            })?;
        decode(def, recent, bytes)
    }

    fn commands_for_characteristic(&self, char_uuid: &str) -> Vec<String> {
        self.char_def(char_uuid)
            .map(|c| c.commands.iter().map(|c| c.name.to_string()).collect())
            .unwrap_or_default()
    }

    fn fields_for_characteristic(&self, char_uuid: &str) -> Vec<String> {
        self.char_def(char_uuid)
            .map(|c| c.fields.iter().map(|(name, _)| name.to_string()).collect())
            .unwrap_or_default()
    }

    fn field_meta_for_characteristic(&self, char_uuid: &str) -> Vec<FieldMeta> {
        self.char_def(char_uuid)
            .map(|c| {
                c.fields
                    .iter()
                    .map(|(name, unit)| FieldMeta {
                        name: name.to_string(),
                        scale: None,
                        value_offset: None,
                        unit: unit.map(str::to_string),
                        values: None,
                        unit_source: None,
                    })
                    .collect()
            })
            .unwrap_or_default()
    }
}

/// Little-endian reader over one record.
pub(super) struct Record<'a> {
    pub bytes: &'a [u8],
    pub at: usize,
}

pub(super) type Decoded<T> = Result<T, ProtocolError>;

impl<'a> Record<'a> {
    pub fn new(bytes: &'a [u8]) -> Self {
        Self { bytes, at: 0 }
    }

    pub fn take(&mut self, len: usize) -> Decoded<&'a [u8]> {
        let field = self.bytes.get(self.at..self.at + len).ok_or({
            ProtocolError::BufferTooShort {
                needed: self.at + len,
                got: self.bytes.len(),
            }
        })?;
        self.at += len;
        Ok(field)
    }

    /// An unsigned integer of `len` bytes, at most 4.
    pub fn uint(&mut self, len: usize) -> Decoded<u32> {
        Ok(self
            .take(len)?
            .iter()
            .rev()
            .fold(0, |acc, b| (acc << 8) | u32::from(*b)))
    }

    /// A two's-complement integer of `len` bytes, at most 4.
    pub fn int(&mut self, len: usize) -> Decoded<i32> {
        let shift = 32 - 8 * len as u32;
        Ok(((self.uint(len)? << shift) as i32) >> shift)
    }

    /// The bytes not read yet.
    pub fn rest(&mut self) -> &'a [u8] {
        let rest = &self.bytes[self.at..];
        self.at = self.bytes.len();
        rest
    }

    pub fn sfloat(&mut self) -> Decoded<Option<f64>> {
        Ok(decode_sfloat(self.uint(2)? as u16))
    }

    /// IEEE 11073 32-bit FLOAT: 24-bit mantissa, 8-bit decimal exponent, with
    /// five mantissas set aside for "no value".
    pub fn float(&mut self) -> Decoded<Option<f64>> {
        let mantissa = self.int(3)?;
        let exponent = self.int(1)?;
        if matches!(mantissa, 0x7F_FFFE | 0x7F_FFFF | -0x80_0000..=-0x7F_FFFE) {
            return Ok(None);
        }
        let value = f64::from(mantissa) * 10_f64.powi(exponent);
        Ok(value.is_finite().then_some(value))
    }

    /// The SIG's seven-byte date and time. `None` when any part is unset.
    pub fn timestamp(&mut self) -> Decoded<Option<String>> {
        let year = self.uint(2)? as i32;
        let mut part = || self.uint(1);
        let (month, day, hour, minute, second) = (part()?, part()?, part()?, part()?, part()?);
        // Year 0 is the standard's "not known".
        Ok(valid_timestamp(year, month, day, hour, minute, second).filter(|_| year != 0))
    }
}

/// The fields read so far, in the order they are shown.
#[derive(Default)]
pub(super) struct Fields(pub DecodedValues);

impl Fields {
    pub fn number(&mut self, name: &str, value: f64, places: u32) {
        self.0
            .insert(name.to_string(), DecodedValue::Decimal { value, places });
    }

    pub fn some(&mut self, name: &str, value: Option<f64>, places: u32) {
        if let Some(value) = value {
            self.number(name, value, places);
        }
    }

    pub fn count(&mut self, name: &str, value: u32) {
        self.0
            .insert(name.to_string(), DecodedValue::Uint(u64::from(value)));
    }

    pub fn text(&mut self, name: &str, value: impl Into<String>) {
        self.0
            .insert(name.to_string(), DecodedValue::Status(value.into()));
    }

    /// The text a characteristic holds, if any.
    pub fn string(&mut self, name: &str, bytes: &[u8]) {
        let text = String::from_utf8_lossy(bytes);
        let text = text.trim_end_matches('\0');
        if !text.is_empty() {
            self.text(name, text);
        }
    }

    pub fn when(&mut self, name: &str, value: Option<String>) {
        if let Some(value) = value {
            self.text(name, value);
        }
    }

    pub fn yes_no(&mut self, name: &str, value: bool) {
        self.text(name, if value { "yes" } else { "no" });
    }

    /// A user slot; 0xFF is "unknown user".
    pub fn user(&mut self, id: u32) {
        if id != 0xFF {
            self.count("user", id);
        }
    }
}

/// How many earlier records a rate is worked out over. At the usual one a
/// second, enough to tell a slow cadence from a stop.
const RATE_WINDOW: usize = 4;

const KG_PER_LB: f64 = 0.453_592_37;
const M_PER_INCH: f64 = 0.0254;

/// Decode one record of `def`. `recent` holds the notifications just before
/// it, oldest first, for the records that only mean something together.
fn decode(def: &CharDef, recent: &[Vec<u8>], bytes: &[u8]) -> Decoded<DecodedValues> {
    let r = &mut Record::new(bytes);
    let f = &mut Fields::default();
    // The caller hands over enough for a list sent an item at a time. A rate
    // or a reading in parts is only about the last few.
    let all = recent;
    let recent = &recent[recent.len().saturating_sub(RATE_WINDOW)..];
    match def.uuid {
        "2a06" => {
            let level = r.uint(1)?;
            f.text("alert_level", label(level, &["none", "mild", "high"]));
        }
        "2a07" => f.number("transmit_power", f64::from(r.int(1)?), 0),
        "2a2b" => f.when("device_time", r.timestamp()?),
        "2a18" => glucose(r, f)?,
        "2a52" => {
            const ANSWERS: &[&str] = &[
                "unknown",
                "records sent",
                "request not supported",
                "invalid request",
                "request not supported",
                "invalid request",
                "no records found",
                "could not stop",
                "not completed",
                "request not supported",
                "busy",
            ];
            match r.uint(1)? {
                0x05 => {
                    r.take(1)?;
                    f.count("stored_records", r.uint(2)?);
                }
                0x06 => {
                    r.take(1)?;
                    let (asked, code) = (r.uint(1)?, r.uint(1)?);
                    let said = if (asked, code) == (3, 1) {
                        "stopped".to_string()
                    } else {
                        label(code, ANSWERS)
                    };
                    f.text("meter_answer", said);
                }
                _ => {}
            }
        }
        "2a1c" | "2a1e" => temperature(r, f)?,
        "2a1d" => f.text("measured_on", temperature_site(r.uint(1)?)),
        "2a37" => heart_rate(r, f)?,
        "2a38" => {
            const SITES: &[&str] = &[
                "other", "chest", "wrist", "finger", "hand", "ear lobe", "foot",
            ];
            f.text("worn_on", label(r.uint(1)?, SITES));
        }
        "2a35" => blood_pressure(r, f, false)?,
        "2a36" => blood_pressure(r, f, true)?,
        "2a5d" => f.text("worn_on", label(r.uint(1)?, SENSOR_LOCATIONS)),
        "2a55" => {
            control_answer(def, "sensor_answer", r, f)?;
        }
        "2a66" => {
            // Calibrating answers with the offset it found.
            if control_answer(def, "sensor_answer", r, f)? == Some((0x0C, 1)) {
                f.number("zero_offset", f64::from(r.int(2)?), 0);
            }
        }
        "2ad9" => {
            control_answer(def, "machine_answer", r, f)?;
        }
        "2a53" => running(r, f)?,
        "2a5b" => cycling(recent, bytes, f)?,
        "2a63" => cycling_power(recent, bytes, f)?,
        "2a9c" => body_composition(r, f)?,
        "2a9d" => weight(r, f)?,
        "2a5e" => {
            let flags = r.uint(1)?;
            oxygen(r, f)?;
            let at = if flags & 0x01 != 0 {
                r.timestamp()?
            } else {
                None
            };
            r.take(if flags & 0x02 != 0 { 2 } else { 0 })?;
            r.take(if flags & 0x04 != 0 { 3 } else { 0 })?;
            if flags & 0x08 != 0 {
                f.some("pulse_amplitude_index", r.sfloat()?, 1);
            }
            // Bit 4: the device's clock was never set, so its date is not one.
            if flags & 0x10 == 0 {
                f.when("measured_at", at);
            }
        }
        "2a5f" => {
            let flags = r.uint(1)?;
            oxygen(r, f)?;
            // The fast and slow averages, the status words: skipped over.
            for (bit, len) in [(0x01, 4), (0x02, 4), (0x04, 2), (0x08, 3)] {
                r.take(if flags & bit != 0 { len } else { 0 })?;
            }
            if flags & 0x10 != 0 {
                f.some("pulse_amplitude_index", r.sfloat()?, 1);
            }
        }
        "2acd" | "2ace" | "2ad1" | "2ad2" => {
            // One set of readings may span several records ("More Data"), so
            // each one fills in what the latest leaves out.
            for frame in recent {
                if let Ok(earlier) = fitness(def.uuid, frame) {
                    for (name, value) in earlier.0.iter() {
                        f.0.insert(name.to_string(), value.clone());
                    }
                }
            }
            for (name, value) in fitness(def.uuid, bytes)?.0.iter() {
                f.0.insert(name.to_string(), value.clone());
            }
        }
        "2ad3" => {
            r.uint(1)?;
            const STATES: &[&str] = &[
                "other",
                "idle",
                "warming up",
                "low intensity interval",
                "high intensity interval",
                "recovery interval",
                "isometric",
                "heart rate control",
                "fitness test",
                "speed below control region",
                "speed above control region",
                "cool down",
                "watt control",
                "manual mode",
                "pre-workout",
                "post-workout",
            ];
            f.text("training_status", label(r.uint(1)?, STATES));
        }
        "2ada" => machine_status(r, f)?,
        "2acc" => {
            r.take(4)?;
            let settable = r.uint(4)?;
            const TARGETS: &[(u32, &str)] = &[
                (0, "speed"),
                (1, "incline"),
                (2, "resistance"),
                (3, "power"),
                (4, "heart rate"),
                (16, "cadence"),
            ];
            let names: Vec<_> = TARGETS
                .iter()
                .filter(|(bit, _)| settable & (1 << bit) != 0)
                .map(|(_, name)| *name)
                .collect();
            let said = if names.is_empty() {
                "nothing".to_string()
            } else {
                names.join(", ")
            };
            f.text("can_be_set", said);
        }
        "2ad4" => {
            for name in ["lowest_speed", "highest_speed", "speed_step"] {
                f.number(name, f64::from(r.uint(2)?) / 100.0, 2);
            }
        }
        "2ad5" | "2ad8" => {
            let (names, per_unit) = match def.uuid {
                "2ad5" => (["lowest_incline", "highest_incline", "incline_step"], 10.0),
                _ => (["lowest_power", "highest_power", "power_step"], 1.0),
            };
            let places = u32::from(per_unit > 1.0);
            f.number(names[0], f64::from(r.int(2)?) / per_unit, places);
            f.number(names[1], f64::from(r.int(2)?) / per_unit, places);
            f.number(names[2], f64::from(r.uint(2)?) / per_unit, places);
        }
        "2ad6" => {
            for name in ["lowest_resistance", "highest_resistance", "resistance_step"] {
                f.number(name, f64::from(r.uint(1)?), 0);
            }
        }
        "2a75" | "2a6e" | "2a6f" | "2a6d" | "2a6c" | "2a76" | "2a77" | "2a7b" | "2a7a" | "2a79"
        | "2a70" | "2a71" | "2a72" | "2a73" | "2afb" | "2b8c" => environmental(def, r, f)?,
        "2be4" => {
            let level = r.uint(1)?;
            if level != 0xFF {
                f.count("noise", level);
            }
        }
        "2bcf" | "2bd0" | "2bd2" | "2bd3" | "2bd4" | "2bd5" | "2bd6" | "2bd7" | "2bd8" => {
            // Sent in kg/m³; people read µg/m³.
            f.some(def.fields[0].0, r.sfloat()?.map(|v| v * 1e9), 1);
        }
        "2bd1" => f.some("methane", r.sfloat()?, 0),
        _ => {
            let known = audio::decode(def, all, r, f)?
                || cgm::decode(def, r, f)?
                || simple::decode(def, all, r, f)?;
            if !known {
                return Err(ProtocolError::CharacteristicNotFound {
                    uuid: def.uuid.to_string(),
                });
            }
        }
    }
    Ok(std::mem::take(&mut f.0))
}

/// What a control point said to the last command, as (op, result). `None`,
/// and no field, for a frame that is not an answer.
fn control_answer(
    def: &CharDef,
    field: &str,
    r: &mut Record,
    f: &mut Fields,
) -> Decoded<Option<(u32, u32)>> {
    const RESULTS: &[&str] = &[
        "unknown",
        "done",
        "not supported",
        "value out of range",
        "failed",
        "not allowed right now",
    ];
    let code = r.uint(1)?;
    if def.answers.as_ref().and_then(|a| a.code).map(u32::from) != Some(code) {
        return Ok(None);
    }
    let (op, result) = (r.uint(1)?, r.uint(1)?);
    // Being let in is not what was asked for.
    if def
        .answers
        .as_ref()
        .and_then(|a| a.ask_first)
        .map(u32::from)
        != Some(op)
    {
        f.text(field, label(result, RESULTS));
    }
    Ok(Some((op, result)))
}

fn machine_status(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let said = match r.uint(1)? {
        0x01 => "reset",
        0x02 => match r.uint(1)? {
            2 => "paused on the machine",
            _ => "stopped on the machine",
        },
        0x03 => "stopped by the safety key",
        0x04 => "started",
        0x05 => "speed changed",
        0x06 => "incline changed",
        0x07 => "resistance changed",
        0x08 => "power target changed",
        0xFF => "no longer taking commands from this phone",
        // Changes nothing here can make, and codes to come.
        _ => return Ok(()),
    };
    f.text("machine_status", said);
    Ok(())
}

pub(super) fn label(value: u32, names: &[&str]) -> String {
    names
        .get(value as usize)
        .map_or_else(|| format!("unknown ({value})"), |name| name.to_string())
}

fn temperature_site(value: u32) -> String {
    const SITES: &[&str] = &[
        "unknown",
        "armpit",
        "body",
        "ear",
        "finger",
        "gastrointestinal tract",
        "mouth",
        "rectum",
        "toe",
        "eardrum",
    ];
    label(value, SITES)
}

fn heart_rate(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(1)?;
    let bpm = r.uint(if flags & 0x01 != 0 { 2 } else { 1 })?;
    // A strap off the body reports zero, which is not a heart rate.
    if bpm != 0 {
        f.count("heart_rate", bpm);
    }
    if flags & 0x04 != 0 {
        f.yes_no("skin_contact", flags & 0x02 != 0);
    }
    if flags & 0x08 != 0 {
        f.count("energy_expended", r.uint(2)?);
    }
    if flags & 0x10 != 0 {
        // As many intervals as fit, oldest first: the last is current.
        let mut latest = None;
        while r.at + 2 <= r.bytes.len() {
            latest = Some(f64::from(r.uint(2)?) * 1000.0 / 1024.0);
        }
        f.some("beat_interval", latest, 0);
    }
    Ok(())
}

fn temperature(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(1)?;
    let value = r.float()?.map(|v| {
        if flags & 0x01 != 0 {
            (v - 32.0) * 5.0 / 9.0
        } else {
            v
        }
    });
    f.some("temperature", value, 1);
    if flags & 0x02 != 0 {
        f.when("measured_at", r.timestamp()?);
    }
    if flags & 0x04 != 0 {
        f.text("measured_on", temperature_site(r.uint(1)?));
    }
    Ok(())
}

fn blood_pressure(r: &mut Record, f: &mut Fields, cuff: bool) -> Decoded<()> {
    let flags = r.uint(1)?;
    let factor = if flags & 0x01 != 0 { MMHG_PER_KPA } else { 1.0 };
    let mut pressure = || -> Decoded<Option<f64>> {
        // Zero is how a cuff says it has no result.
        Ok(r.sfloat()?.map(|v| v * factor).filter(|v| *v > 0.0))
    };
    let (systolic, diastolic, mean) = (pressure()?, pressure()?, pressure()?);
    if cuff {
        f.some("cuff_pressure", systolic, 0);
    } else {
        f.some("systolic", systolic, 0);
        f.some("diastolic", diastolic, 0);
        f.some("mean_arterial_pressure", mean, 0);
    }
    let at = if flags & 0x02 != 0 {
        r.timestamp()?
    } else {
        None
    };
    if flags & 0x04 != 0 {
        f.some("pulse_rate", r.sfloat()?.filter(|v| *v > 0.0), 0);
    }
    if cuff {
        return Ok(());
    }
    f.when("measured_at", at);
    if flags & 0x08 != 0 {
        f.user(r.uint(1)?);
    }
    if flags & 0x10 != 0 {
        let status = r.uint(2)?;
        for (bit, name) in [
            (0x01, "body_movement"),
            (0x02, "cuff_too_loose"),
            (0x04, "irregular_pulse"),
            (0x20, "improper_position"),
        ] {
            f.yes_no(name, status & bit != 0);
        }
    }
    Ok(())
}

fn glucose(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(1)?;
    let sequence = r.uint(2)?;
    let at = r.timestamp()?;
    let offset = if flags & 0x01 != 0 {
        Some(r.int(2)?)
    } else {
        None
    };
    if flags & 0x02 != 0 {
        // Sent in kg/L or mol/L; people read mg/dL or mmol/L.
        match (r.sfloat()?, flags & 0x04 != 0) {
            (Some(v), false) => f.number("glucose", v * 100_000.0, 0),
            (Some(v), true) => f.number("glucose_molar", v * 1000.0, 1),
            (None, _) => {}
        }
        r.uint(1)?;
    }
    f.when("measured_at", at);
    f.some("time_offset", offset.map(f64::from), 0);
    f.count("record_number", sequence);
    Ok(())
}

fn oxygen(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    // Zero is what a sensor sends with no finger in it.
    f.some("oxygen_saturation", r.sfloat()?.filter(|v| *v > 0.0), 0);
    f.some("pulse_rate", r.sfloat()?.filter(|v| *v > 0.0), 0);
    Ok(())
}

fn running(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(1)?;
    f.number("speed", f64::from(r.uint(2)?) / 256.0 * 3.6, 1);
    f.count("cadence", r.uint(1)?);
    if flags & 0x01 != 0 {
        f.number("stride_length", f64::from(r.uint(2)?) / 100.0, 2);
    }
    if flags & 0x02 != 0 {
        f.number("distance", f64::from(r.uint(4)?) / 10.0, 1);
    }
    f.text(
        "gait",
        if flags & 0x04 != 0 {
            "running"
        } else {
            "walking"
        },
    );
    Ok(())
}

/// A sensor's running total and when it last went up.
#[derive(Clone, Copy)]
struct Turns {
    count: u32,
    /// Wraps at 16 bits, in units of 1/`per_second`.
    time: u16,
    per_second: f64,
    /// Whether `count` wraps at 16 bits rather than 32.
    short: bool,
}

/// Turns per minute between the oldest of `earlier` and `now`.
///
/// Over several records rather than the last two: a sensor repeats its record
/// unchanged between turns, and at one record a second any cadence under 60
/// would flicker to zero. Unchanged across all of them is a stop. `None` with
/// nothing earlier to compare, or when the total went backwards (a sensor
/// that restarted).
fn turns_per_minute(earlier: &[Turns], now: Turns) -> Option<f64> {
    let first = earlier.first()?;
    let turned = if now.short {
        u32::from((now.count as u16).wrapping_sub(first.count as u16))
    } else {
        now.count.wrapping_sub(first.count)
    };
    let ticks = now.time.wrapping_sub(first.time);
    if turned == 0 {
        return Some(0.0);
    }
    if ticks == 0 {
        return None;
    }
    let rate = f64::from(turned) * 60.0 * now.per_second / f64::from(ticks);
    // Nothing pedalled or rolled turns this fast.
    (rate <= 3000.0).then_some(rate)
}

fn cycling_turns(bytes: &[u8]) -> Decoded<(Option<Turns>, Option<Turns>)> {
    let r = &mut Record::new(bytes);
    let flags = r.uint(1)?;
    let wheel = turns(r, flags & 0x01 != 0, 4, 1024.0)?;
    let crank = turns(r, flags & 0x02 != 0, 2, 1024.0)?;
    Ok((wheel, crank))
}

fn turns(r: &mut Record, present: bool, width: usize, per_second: f64) -> Decoded<Option<Turns>> {
    if !present {
        return Ok(None);
    }
    Ok(Some(Turns {
        count: r.uint(width)?,
        time: r.uint(2)? as u16,
        per_second,
        short: width == 2,
    }))
}

fn rates(
    f: &mut Fields,
    recent: &[(Option<Turns>, Option<Turns>)],
    (wheel, crank): (Option<Turns>, Option<Turns>),
) {
    let wheels: Vec<_> = recent.iter().filter_map(|t| t.0).collect();
    let cranks: Vec<_> = recent.iter().filter_map(|t| t.1).collect();
    let rate = |earlier: &[Turns], now: Option<Turns>| turns_per_minute(earlier, now?);
    f.some("cadence", rate(&cranks, crank), 0);
    f.some("wheel_speed", rate(&wheels, wheel), 0);
}

fn cycling(recent: &[Vec<u8>], bytes: &[u8], f: &mut Fields) -> Decoded<()> {
    let now = cycling_turns(bytes)?;
    let before: Vec<_> = recent
        .iter()
        .filter_map(|b| cycling_turns(b).ok())
        .collect();
    rates(f, &before, now);
    if let Some(wheel) = now.0 {
        f.count("wheel_revolutions", wheel.count);
    }
    if let Some(crank) = now.1 {
        f.count("crank_revolutions", crank.count);
    }
    Ok(())
}

struct PowerRecord {
    power: i32,
    balance: Option<u32>,
    torque: Option<u32>,
    energy: Option<u32>,
    turns: (Option<Turns>, Option<Turns>),
}

fn power_record(bytes: &[u8]) -> Decoded<PowerRecord> {
    let r = &mut Record::new(bytes);
    let flags = r.uint(2)?;
    let has = |bit: u32| flags & (1 << bit) != 0;
    let power = r.int(2)?;
    let balance = has(0).then(|| r.uint(1)).transpose()?;
    let torque = has(2).then(|| r.uint(2)).transpose()?;
    let wheel = turns(r, has(4), 4, 2048.0)?;
    let crank = turns(r, has(5), 2, 1024.0)?;
    // Extreme forces, torques and angles, then the dead spots.
    for (bit, len) in [(6, 4), (7, 4), (8, 3), (9, 2), (10, 2)] {
        r.take(if has(bit) { len } else { 0 })?;
    }
    let energy = has(11).then(|| r.uint(2)).transpose()?;
    Ok(PowerRecord {
        power,
        balance,
        torque,
        energy,
        turns: (wheel, crank),
    })
}

fn cycling_power(recent: &[Vec<u8>], bytes: &[u8], f: &mut Fields) -> Decoded<()> {
    let now = power_record(bytes)?;
    f.number("power", f64::from(now.power), 0);
    let before: Vec<_> = recent
        .iter()
        .filter_map(|b| power_record(b).ok().map(|p| p.turns))
        .collect();
    rates(f, &before, now.turns);
    f.some(
        "pedal_power_balance",
        now.balance.map(|v| f64::from(v) / 2.0),
        1,
    );
    f.some(
        "accumulated_torque",
        now.torque.map(|v| f64::from(v) / 32.0),
        1,
    );
    f.some("accumulated_energy", now.energy.map(f64::from), 0);
    Ok(())
}

/// A mass field; 0xFFFF is "measurement unsuccessful".
fn mass(raw: u32, imperial: bool) -> Option<f64> {
    (raw != 0xFFFF).then(|| {
        if imperial {
            f64::from(raw) * 0.01 * KG_PER_LB
        } else {
            f64::from(raw) * 0.005
        }
    })
}

fn height(raw: u32, imperial: bool) -> f64 {
    if imperial {
        f64::from(raw) * 0.1 * M_PER_INCH
    } else {
        f64::from(raw) * 0.001
    }
}

fn weight(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(1)?;
    let imperial = flags & 0x01 != 0;
    f.some("weight", mass(r.uint(2)?, imperial), 2);
    let at = if flags & 0x02 != 0 {
        r.timestamp()?
    } else {
        None
    };
    let user = if flags & 0x04 != 0 { r.uint(1)? } else { 0xFF };
    if flags & 0x08 != 0 {
        f.number("body_mass_index", f64::from(r.uint(2)?) / 10.0, 1);
        f.number("height", height(r.uint(2)?, imperial), 2);
    }
    f.when("measured_at", at);
    f.user(user);
    Ok(())
}

fn body_composition(r: &mut Record, f: &mut Fields) -> Decoded<()> {
    let flags = r.uint(2)?;
    let imperial = flags & 0x01 != 0;
    let has = |bit: u32| flags & (1 << bit) != 0;
    let fat = r.uint(2)?;
    if fat != 0xFFFF {
        f.number("body_fat", f64::from(fat) / 10.0, 1);
    }
    if has(1) {
        f.when("measured_at", r.timestamp()?);
    }
    if has(2) {
        f.user(r.uint(1)?);
    }
    if has(3) {
        f.count("basal_metabolism", r.uint(2)?);
    }
    if has(4) {
        f.number("muscle", f64::from(r.uint(2)?) / 10.0, 1);
    }
    for (bit, name) in [
        (5, "muscle_mass"),
        (6, "fat_free_mass"),
        (7, "soft_lean_mass"),
        (8, "body_water_mass"),
    ] {
        if has(bit) {
            f.some(name, mass(r.uint(2)?, imperial), 2);
        }
    }
    if has(9) {
        f.number("impedance", f64::from(r.uint(2)?) / 10.0, 1);
    }
    if has(10) {
        f.some("weight", mass(r.uint(2)?, imperial), 2);
    }
    if has(11) {
        f.number("height", height(r.uint(2)?, imperial), 2);
    }
    Ok(())
}

/// The single-number characteristics of Environmental Sensing. A device sends
/// its type's extreme for "not known", which is no reading.
fn environmental(def: &CharDef, r: &mut Record, f: &mut Fields) -> Decoded<()> {
    // Width, signed, multiplier, places.
    let (width, signed, scale, places) = match def.uuid {
        "2a6e" => (2, true, 0.01, 2),
        "2a6f" | "2a70" | "2a71" | "2a72" | "2a73" => (2, false, 0.01, 2),
        // 0.1 Pa, shown in hPa.
        "2a6d" => (4, false, 0.001, 1),
        "2a6c" => (3, true, 0.01, 2),
        "2a76" => (1, false, 1.0, 0),
        "2a77" => (2, false, 0.1, 1),
        "2a7b" | "2a7a" | "2a79" => (1, true, 1.0, 0),
        "2afb" => (3, false, 0.01, 2),
        "2b8c" => (2, false, 1.0, 0),
        "2a75" => (3, false, 1.0, 0),
        _ => {
            return Err(ProtocolError::CharacteristicNotFound {
                uuid: def.uuid.to_string(),
            })
        }
    };
    let bits = 8 * width as u32;
    let (raw, unknown) = if signed {
        let raw = i64::from(r.int(width)?);
        // Only Temperature sets a value aside; an 8-bit -128 °C is no reading
        // either, and a 24-bit elevation has none.
        (raw, width < 3 && raw == -(1_i64 << (bits - 1)))
    } else {
        let raw = i64::from(r.uint(width)?);
        (raw, width > 1 && raw == (1_i64 << bits) - 1)
    };
    if !unknown {
        f.number(def.fields[0].0, raw as f64 * scale, places);
    }
    Ok(())
}

/// One field of a fitness machine record, in the order the record holds them.
enum Fit {
    /// Reported as `raw * scale`; signed when the first number is negative.
    Num(i8, &'static str, f64, u32),
    /// Present but not reported.
    Skip(usize),
    /// Written with one of two widths depending on which revision of the
    /// standard the machine was built to: wide in 1.0, one byte since, or the
    /// reverse. Told apart by the record's length.
    Either(&'static str),
}

use Fit::{Either, Num, Skip};

const ENERGY: &[Fit] = &[
    Num(2, "energy", 1.0, 0),
    Num(2, "energy_per_hour", 1.0, 0),
    Num(1, "energy_per_minute", 1.0, 0),
];
const HEART_RATE: &[Fit] = &[Num(1, "heart_rate", 1.0, 0)];
const METABOLIC: &[Fit] = &[Num(1, "metabolic_equivalent", 0.1, 1)];
const ELAPSED: &[Fit] = &[Num(2, "elapsed_time", 1.0, 0)];
const REMAINING: &[Fit] = &[Num(2, "remaining_time", 1.0, 0)];
const SPEED: &[Fit] = &[Num(2, "speed", 0.01, 2)];
const AVERAGE_SPEED: &[Fit] = &[Num(2, "average_speed", 0.01, 2)];
const DISTANCE: &[Fit] = &[Num(3, "distance", 1.0, 0)];
const INCLINE: &[Fit] = &[Num(-2, "incline", 0.1, 1), Num(-2, "ramp_angle", 0.1, 1)];
const RESISTANCE: &[Fit] = &[Either("resistance_level")];
const POWER: &[Fit] = &[Num(-2, "power", 1.0, 0)];
const AVERAGE_POWER: &[Fit] = &[Num(-2, "average_power", 1.0, 0)];

/// What each flag bit adds to a record, by bit. Bit 0 is "More Data" and works
/// backwards: its fields are there when it is clear.
fn fitness_layout(uuid: &str) -> (usize, &'static [&'static [Fit]]) {
    match uuid {
        "2acd" => (
            2,
            &[
                SPEED,
                AVERAGE_SPEED,
                DISTANCE,
                INCLINE,
                &[
                    Num(2, "elevation_gained", 0.1, 1),
                    Num(2, "elevation_lost", 0.1, 1),
                ],
                // Instantaneous and average pace: speed says the same, and the
                // two revisions disagree on their unit as well as their width.
                &[Either("")],
                &[Either("")],
                ENERGY,
                HEART_RATE,
                METABOLIC,
                ELAPSED,
                REMAINING,
                &[Num(-2, "belt_force", 1.0, 0), Num(-2, "power", 1.0, 0)],
            ],
        ),
        "2ace" => (
            3,
            &[
                SPEED,
                AVERAGE_SPEED,
                DISTANCE,
                &[
                    Num(2, "step_rate", 1.0, 0),
                    Num(2, "average_step_rate", 1.0, 0),
                ],
                &[Num(2, "strides", 0.1, 1)],
                &[Skip(4)],
                INCLINE,
                RESISTANCE,
                POWER,
                AVERAGE_POWER,
                ENERGY,
                HEART_RATE,
                METABOLIC,
                ELAPSED,
                REMAINING,
            ],
        ),
        "2ad1" => (
            2,
            &[
                &[Num(1, "stroke_rate", 0.5, 1), Num(2, "strokes", 1.0, 0)],
                &[Num(1, "average_stroke_rate", 0.5, 1)],
                DISTANCE,
                &[Num(2, "pace_per_500_m", 1.0, 0)],
                &[Num(2, "average_pace_per_500_m", 1.0, 0)],
                POWER,
                AVERAGE_POWER,
                RESISTANCE,
                ENERGY,
                HEART_RATE,
                METABOLIC,
                ELAPSED,
                REMAINING,
            ],
        ),
        _ => (
            2,
            &[
                SPEED,
                AVERAGE_SPEED,
                &[Num(2, "cadence", 0.5, 1)],
                &[Num(2, "average_cadence", 0.5, 1)],
                DISTANCE,
                RESISTANCE,
                POWER,
                AVERAGE_POWER,
                ENERGY,
                HEART_RATE,
                METABOLIC,
                ELAPSED,
                REMAINING,
            ],
        ),
    }
}

fn fitness(uuid: &str, bytes: &[u8]) -> Decoded<Fields> {
    let (flag_bytes, layout) = fitness_layout(uuid);
    let r = &mut Record::new(bytes);
    let flags = r.uint(flag_bytes)?;
    let present: Vec<&Fit> = layout
        .iter()
        .enumerate()
        .filter(|(bit, _)| (flags >> bit) & 1 == u32::from(*bit != 0))
        .flat_map(|(_, fields)| fields.iter())
        .collect();

    let fixed: usize = present
        .iter()
        .map(|field| match field {
            Num(width, ..) => usize::from(width.unsigned_abs()),
            Skip(len) => *len,
            Either(_) => 0,
        })
        .sum();
    let doubtful = present.iter().filter(|x| matches!(x, Either(_))).count();
    let left = bytes.len().saturating_sub(flag_bytes + fixed);
    // Whichever width makes the fields fill the record exactly. When neither
    // does, nothing from the doubtful field on can be placed.
    let either = [2, 1].into_iter().find(|width| width * doubtful == left);

    let mut f = Fields::default();
    for field in present {
        match field {
            Num(width, name, scale, places) => {
                let len = usize::from(width.unsigned_abs());
                let (raw, unknown) = if *width < 0 {
                    let raw = r.int(len)?;
                    (f64::from(raw), raw == 0x7FFF)
                } else {
                    let raw = r.uint(len)?;
                    // Energy alone sets a value aside for "not available".
                    let top = (1_u32 << (8 * len)) - 1;
                    (f64::from(raw), name.starts_with("energy") && raw == top)
                };
                // Zero is a machine with no pulse sensor in use.
                let no_pulse = *name == "heart_rate" && raw == 0.0;
                if !unknown && !no_pulse {
                    f.number(name, raw * scale, *places);
                }
            }
            Skip(len) => {
                r.take(*len)?;
            }
            Either(name) => {
                let Some(width) = either else { break };
                let raw = r.int(width)?;
                let raw = if width == 1 { raw & 0xFF } else { raw };
                if !name.is_empty() {
                    f.number(name, f64::from(raw), 0);
                }
            }
        }
    }
    Ok(f)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decoded(service_uuid: &str, char_uuid: &str, recent: &[&[u8]], bytes: &[u8]) -> Vec<String> {
        try_decode(service_uuid, char_uuid, recent, bytes).unwrap()
    }

    fn try_decode(
        service_uuid: &str,
        char_uuid: &str,
        recent: &[&[u8]],
        bytes: &[u8],
    ) -> Decoded<Vec<String>> {
        let proto = SigServiceProtocol(service(service_uuid).unwrap());
        let recent: Vec<Vec<u8>> = recent.iter().map(|b| b.to_vec()).collect();
        Ok(proto
            .decode_after(char_uuid, &recent, bytes)?
            .iter()
            .map(|(name, value)| format!("{name}={}", value.display()))
            .collect())
    }

    #[test]
    fn heart_rate_narrow_and_wide_with_everything() {
        assert_eq!(decoded("180d", "2a37", &[], &[0x00, 72]), ["heart_rate=72"]);
        assert_eq!(
            decoded(
                "180d",
                "2a37",
                &[],
                // Wide, contact seen, energy, two beat intervals.
                &[0x1F, 0x48, 0x00, 0x10, 0x00, 0x00, 0x04, 0x00, 0x02]
            ),
            [
                "heart_rate=72",
                "skin_contact=yes",
                "energy_expended=16",
                "beat_interval=500"
            ]
        );
    }

    #[test]
    fn a_strap_off_the_body_has_no_heart_rate() {
        assert_eq!(
            decoded("180d", "2a37", &[], &[0x04, 0]),
            ["skin_contact=no"]
        );
    }

    #[test]
    fn thermometer_converts_fahrenheit_and_drops_no_value() {
        // 36.6 °C: mantissa 366, exponent -1.
        assert_eq!(
            decoded("1809", "2a1c", &[], &[0x04, 0x6E, 0x01, 0x00, 0xFF, 0x06]),
            ["temperature=36.6", "measured_on=mouth"]
        );
        // 98.6 °F is 37.0 °C.
        assert_eq!(
            decoded("1809", "2a1c", &[], &[0x01, 0xDA, 0x03, 0x00, 0xFF]),
            ["temperature=37.0"]
        );
        for special in [
            [0xFF, 0xFF, 0x7F],
            [0x00, 0x00, 0x80],
            [0xFE, 0xFF, 0x7F],
            [0x02, 0x00, 0x80],
            [0x01, 0x00, 0x80],
        ] {
            let bytes = [0x00, special[0], special[1], special[2], 0x00];
            assert!(decoded("1809", "2a1c", &[], &bytes).is_empty());
        }
    }

    #[test]
    fn blood_pressure_with_time_pulse_and_status() {
        assert_eq!(
            decoded(
                "1810",
                "2a35",
                &[],
                &[0x16, 120, 0, 80, 0, 93, 0, 0xEA, 0x07, 12, 26, 9, 30, 0, 65, 0, 0x04, 0x00]
            )
            .iter()
            .map(String::as_str)
            .collect::<Vec<_>>()[..4],
            [
                "systolic=120",
                "diastolic=80",
                "mean_arterial_pressure=93",
                "pulse_rate=65"
            ]
        );
        // 16.0 kPa.
        assert_eq!(
            decoded("1810", "2a35", &[], &[0x01, 0xA0, 0xF0, 0, 0, 0, 0]),
            ["systolic=120"]
        );
    }

    #[test]
    fn cuff_pressure_ignores_the_unused_fields() {
        assert_eq!(
            decoded("1810", "2a36", &[], &[0x00, 90, 0, 0xFF, 0x07, 0xFF, 0x07]),
            ["cuff_pressure=90"]
        );
    }

    #[test]
    fn scale_in_kilograms_pounds_and_failure() {
        assert_eq!(
            decoded("181d", "2a9d", &[], &[0x00, 0x98, 0x3A]),
            ["weight=75.00"]
        );
        // 165.35 lb.
        assert_eq!(
            decoded("181d", "2a9d", &[], &[0x01, 0x97, 0x40]),
            ["weight=75.00"]
        );
        assert!(decoded("181d", "2a9d", &[], &[0x00, 0xFF, 0xFF]).is_empty());
    }

    #[test]
    fn body_composition_walks_its_optional_fields() {
        // Body fat 21.5 %, impedance 500.0 Ω, weight 75 kg.
        assert_eq!(
            decoded(
                "181b",
                "2a9c",
                &[],
                &[0x00, 0x06, 215, 0, 0x88, 0x13, 0x98, 0x3A]
            ),
            ["body_fat=21.5", "impedance=500.0", "weight=75.00"]
        );
    }

    #[test]
    fn cadence_needs_an_earlier_record() {
        let first = [0x02, 10, 0, 0x00, 0x04];
        assert_eq!(
            decoded("1816", "2a5b", &[], &first),
            ["crank_revolutions=10"]
        );
        // Three turns in two seconds.
        assert_eq!(
            decoded("1816", "2a5b", &[&first], &[0x02, 13, 0, 0x00, 0x0C]),
            ["cadence=90", "crank_revolutions=13"]
        );
    }

    #[test]
    fn cadence_survives_both_counters_wrapping() {
        // From 65535 turns at 63.5 s to 1 turn at 0.5 s: two turns, one second.
        assert_eq!(
            decoded(
                "1816",
                "2a5b",
                &[&[0x02, 0xFF, 0xFF, 0x00, 0xFE]],
                &[0x02, 1, 0, 0x00, 0x02]
            )[0],
            "cadence=120"
        );
    }

    #[test]
    fn a_repeated_record_keeps_the_rate_until_the_window_is_still() {
        let a: &[u8] = &[0x02, 10, 0, 0x00, 0x04];
        let b: &[u8] = &[0x02, 11, 0, 0x00, 0x08];
        assert_eq!(decoded("1816", "2a5b", &[a, b], b)[0], "cadence=60");
        assert_eq!(decoded("1816", "2a5b", &[b, b, b], b)[0], "cadence=0");
    }

    #[test]
    fn a_sensor_that_restarted_has_no_rate() {
        let before: &[u8] = &[0x01, 0x10, 0x27, 0, 0, 0x00, 0x04];
        assert_eq!(
            decoded("1816", "2a5b", &[before], &[0x01, 1, 0, 0, 0, 0x00, 0x08]),
            ["wheel_revolutions=1"]
        );
    }

    #[test]
    fn power_meter_reads_power_and_crank_cadence() {
        let first: &[u8] = &[0x20, 0x00, 0xC8, 0x00, 1, 0, 0x00, 0x04];
        assert_eq!(
            decoded(
                "1818",
                "2a63",
                &[first],
                &[0x20, 0x00, 0xFA, 0x00, 2, 0, 0x00, 0x08]
            ),
            ["power=250", "cadence=60"]
        );
    }

    #[test]
    fn running_pod() {
        // 3 m/s, 170 steps a minute, running.
        assert_eq!(
            decoded("1814", "2a53", &[], &[0x04, 0x00, 0x03, 170]),
            ["speed=10.8", "cadence=170", "gait=running"]
        );
    }

    #[test]
    fn environment_scales_signs_and_unknowns() {
        let one = |uuid: &str, bytes: &[u8]| decoded("181a", uuid, &[], bytes);
        assert_eq!(one("2a6e", &[0x0C, 0xFE]), ["temperature=-5.00"]);
        assert_eq!(one("2a6f", &[0x88, 0x13]), ["humidity=50.00"]);
        // 101325.0 Pa.
        assert_eq!(one("2a6d", &[0x12, 0x76, 0x0F, 0x00]), ["pressure=1013.3"]);
        assert_eq!(one("2a6c", &[0x9C, 0xFF, 0xFF]), ["elevation=-1.00"]);
        assert_eq!(one("2b8c", &[0x20, 0x03]), ["co2=800"]);
        assert!(one("2a6e", &[0x00, 0x80]).is_empty());
        assert!(one("2a6f", &[0xFF, 0xFF]).is_empty());
        assert!(one("2afb", &[0xFF, 0xFF, 0xFF]).is_empty());
    }

    #[test]
    fn every_environment_characteristic_has_a_layout() {
        for def in service("181a").unwrap().characteristics {
            assert!(decode(def, &[], &[1, 0, 0, 0]).is_ok(), "{}", def.uuid);
        }
    }

    #[test]
    fn treadmill() {
        // Speed 8.00 km/h, distance 1000 m, incline 1.5 %, elapsed 600 s.
        assert_eq!(
            decoded(
                "1826",
                "2acd",
                &[],
                &[0x0C, 0x04, 0x20, 0x03, 0xE8, 0x03, 0x00, 0x0F, 0x00, 0x00, 0x00, 0x58, 0x02]
            ),
            [
                "speed=8.00",
                "distance=1000",
                "incline=1.5",
                "ramp_angle=0.0",
                "elapsed_time=600"
            ]
        );
    }

    #[test]
    fn a_bike_reads_the_same_whichever_width_its_resistance_is() {
        // Speed 25 km/h, cadence 90, resistance 12, power 180 W.
        let want = [
            "speed=25.00",
            "cadence=90.0",
            "resistance_level=12",
            "power=180",
        ];
        let wide: &[u8] = &[0x64, 0x00, 0xC4, 0x09, 0xB4, 0x00, 12, 0, 0xB4, 0x00];
        let narrow: &[u8] = &[0x64, 0x00, 0xC4, 0x09, 0xB4, 0x00, 12, 0xB4, 0x00];
        assert_eq!(decoded("1826", "2ad2", &[], wide), want);
        assert_eq!(decoded("1826", "2ad2", &[], narrow), want);
        // A record neither width explains gives up at the doubtful field
        // rather than read a power out of the wrong bytes.
        let odd: &[u8] = &[0x64, 0x00, 0xC4, 0x09, 0xB4, 0x00, 12, 0, 0xB4, 0x00, 0xEE];
        assert_eq!(decoded("1826", "2ad2", &[], odd), want[..2]);
    }

    #[test]
    fn a_reading_split_over_two_records_is_whole() {
        // "More Data" set: power only. Then the speed half.
        let first: &[u8] = &[0x41, 0x00, 0xB4, 0x00];
        let second: &[u8] = &[0x00, 0x00, 0xC4, 0x09];
        assert_eq!(
            decoded("1826", "2ad2", &[first], second),
            ["power=180", "speed=25.00"]
        );
    }

    #[test]
    fn rower_and_cross_trainer() {
        // 24 strokes a minute, 100 strokes, pace 2:05 per 500 m.
        assert_eq!(
            decoded("1826", "2ad1", &[], &[0x08, 0x00, 48, 100, 0, 125, 0]),
            ["stroke_rate=24.0", "strokes=100", "pace_per_500_m=125"]
        );
        // 24-bit flags; bit 8 is power.
        assert_eq!(
            decoded(
                "1826",
                "2ace",
                &[],
                &[0x00, 0x01, 0x00, 0xE8, 0x03, 0x96, 0x00]
            ),
            ["speed=10.00", "power=150"]
        );
    }

    #[test]
    fn oximeter_and_glucose() {
        assert_eq!(
            decoded("1822", "2a5f", &[], &[0x00, 98, 0, 64, 0]),
            ["oxygen_saturation=98", "pulse_rate=64"]
        );
        assert!(decoded("1822", "2a5f", &[], &[0x00, 0xFF, 0x07, 0xFF, 0x07]).is_empty());
        // 100 mg/dL is 100e-5 kg/L.
        let record = [0x02, 1, 0, 0xEA, 0x07, 12, 26, 9, 30, 0, 100, 0xB0, 0x11];
        assert_eq!(decoded("1808", "2a18", &[], &record)[0], "glucose=100");
        let mut molar = record;
        molar[0] = 0x06;
        molar[10] = 55;
        molar[11] = 0xC0;
        assert_eq!(decoded("1808", "2a18", &[], &molar)[0], "glucose_molar=5.5");
    }

    #[test]
    fn a_date_with_no_year_is_not_one() {
        let clock = |low, high| {
            let record = [low, high, 3, 1, 9, 30, 0, 0, 0, 0];
            decoded("1805", "2a2b", &[], &record)
        };
        assert!(clock(0, 0).is_empty());
        assert_eq!(clock(0xEA, 0x07), ["device_time=2026-03-01T09:30:00"]);
    }

    #[test]
    fn a_glucose_meter_answers_a_request_for_records() {
        let answer = |code| decoded("1808", "2a52", &[], &[0x06, 0x00, 0x01, code]);
        assert_eq!(answer(1), ["meter_answer=records sent"]);
        assert_eq!(answer(6), ["meter_answer=no records found"]);
    }

    #[test]
    fn a_short_record_is_an_error_and_never_a_panic() {
        for service in SERVICES {
            for def in service.characteristics {
                if def.fields.is_empty() {
                    continue;
                }
                // A name may be empty: a track with no title, say.
                let text = ["2b7c", "2b83", "2b93", "2b97"].contains(&def.uuid);
                assert_eq!(decode(def, &[], &[]).is_err(), !text, "{}", def.uuid);
                // Every flag set, at every length.
                for len in 0..40 {
                    for fill in [0xFF, 0x00, 0x55, 0xAA] {
                        let bytes = vec![fill; len];
                        let _ = decode(def, std::slice::from_ref(&bytes), &bytes);
                    }
                }
            }
        }
    }

    #[test]
    fn every_reported_field_is_declared() {
        // A name missing from the table would reach the screen without a unit.
        for service in SERVICES {
            for def in service.characteristics {
                if def.fields.is_empty() {
                    continue;
                }
                for fill in [0x00, 0x01, 0x05, 0x33, 0x55, 0xAA] {
                    for len in 1..40 {
                        let bytes = vec![fill; len];
                        let Ok(values) = decode(def, std::slice::from_ref(&bytes), &bytes) else {
                            continue;
                        };
                        for (name, _) in values.iter() {
                            assert!(
                                def.fields.iter().any(|(n, _)| *n == name),
                                "{} reports undeclared {name}",
                                def.uuid
                            );
                        }
                    }
                }
            }
        }
        for uuid in ["2acd", "2ace", "2ad1", "2ad2"] {
            for field in fitness_layout(uuid).1.iter().flat_map(|g| g.iter()) {
                if let Num(_, name, ..) | Either(name) = field {
                    assert!(
                        name.is_empty() || FITNESS_FIELDS.iter().any(|(n, _)| n == name),
                        "{name}"
                    );
                }
            }
        }
    }

    #[test]
    fn alert_commands_are_the_published_levels() {
        let proto = SigServiceProtocol(service("1802").unwrap());
        let send = |name| proto.encode_command("2a06", name, &HashMap::new());
        assert_eq!(send("high_alert").unwrap(), [2]);
        assert_eq!(send("stop_alert").unwrap(), [0]);
        assert!(send("explode").is_err());
        // Write-only here, readable under Link Loss.
        assert!(proto.decode_value("2a06", &[1]).is_err());
        assert_eq!(decoded("1803", "2a06", &[], &[1]), ["alert_level=mild"]);
    }

    fn plan(
        service_uuid: &str,
        char_uuid: &str,
        name: &str,
        value: Option<(&str, f64)>,
    ) -> EncodedFrame {
        let params = value.map(|(k, v)| (k.to_string(), v)).into_iter().collect();
        SigServiceProtocol(service(service_uuid).unwrap())
            .exchange(char_uuid, name, &params, None)
            .unwrap()
            .unwrap()
    }

    fn bytes_of(plan: &EncodedFrame) -> Vec<&[u8]> {
        plan.writes.iter().map(|w| w.bytes.as_slice()).collect()
    }

    #[test]
    fn a_gym_machine_is_asked_for_control_before_every_command() {
        for (name, value, bytes) in [
            ("start_or_resume", None, &[0x07][..]),
            ("pause", None, &[0x08, 0x02]),
            (
                "set_target_speed",
                Some(("target_speed", 850.0)),
                &[0x02, 0x52, 0x03],
            ),
            (
                "set_target_incline",
                Some(("target_incline", -15.0)),
                &[0x03, 0xF1, 0xFF],
            ),
            (
                "set_target_resistance",
                Some(("target_resistance", 25.0)),
                &[0x04, 25],
            ),
            (
                "set_target_power",
                Some(("target_power", 260.0)),
                &[0x05, 0x04, 0x01],
            ),
        ] {
            let plan = plan("1826", "2ad9", name, value);
            assert_eq!(bytes_of(&plan), [&[0x00][..], bytes], "{name}");
            let waits: Vec<_> = plan
                .reply_waits
                .iter()
                .map(|w| {
                    (
                        w.after_write,
                        w.expect_prefix.clone(),
                        w.must_carry.is_some(),
                    )
                })
                .collect();
            assert_eq!(
                waits,
                [
                    (0, vec![0x80, 0x00], false),
                    (1, vec![0x80, bytes[0]], true)
                ]
            );
        }
    }

    #[test]
    fn stopping_waits_for_nothing() {
        let plan = plan("1826", "2ad9", "stop", None);
        assert_eq!(bytes_of(&plan), [&[0x00][..], &[0x08, 0x01]]);
        assert_eq!(plan.reply_waits.len(), 1);
        assert_eq!(plan.reply_waits[0].after_write, 1);
    }

    #[test]
    fn a_value_out_of_range_or_missing_is_refused() {
        let gym = SigServiceProtocol(service("1826").unwrap());
        for value in [2501.0, -1.0, f64::NAN, f64::INFINITY] {
            let params = HashMap::from([("target_speed".to_string(), value)]);
            assert!(gym
                .exchange("2ad9", "set_target_speed", &params, None)
                .is_err());
        }
        assert!(gym
            .exchange("2ad9", "set_target_speed", &HashMap::new(), None)
            .is_err());
    }

    #[test]
    fn bike_and_running_sensors_are_calibrated() {
        let zero = plan("1818", "2a66", "zero_offset", None);
        assert_eq!(bytes_of(&zero), [&[0x0C]]);
        assert_eq!(zero.reply_waits[0].expect_prefix, [0x20, 0x0C]);
        let crank = plan(
            "1818",
            "2a66",
            "set_crank_length",
            Some(("crank_length", 345.0)),
        );
        assert_eq!(bytes_of(&crank), [&[0x04, 0x59, 0x01]]);
        let reset = plan("1816", "2a55", "reset_wheel_revolutions", None);
        assert_eq!(bytes_of(&reset), [&[1, 0, 0, 0, 0]]);
        assert_eq!(
            decoded("1818", "2a66", &[], &[0x20, 0x0C, 0x01, 0xFE, 0xFF]),
            ["sensor_answer=done", "zero_offset=-2"]
        );
        assert_eq!(
            decoded("1814", "2a55", &[], &[0x10, 0x03, 0x03]),
            ["sensor_answer=value out of range"]
        );
        assert_eq!(decoded("1816", "2a5d", &[], &[4]), ["worn_on=front wheel"]);
    }

    #[test]
    fn a_choice_names_every_value_it_offers() {
        for param in SERVICES
            .iter()
            .flat_map(|s| s.characteristics)
            .flat_map(|c| c.commands)
            .flat_map(|c| c.params)
            .filter(|p| !p.labels.is_empty())
        {
            assert_eq!(param.labels.len() as i64, param.max - param.min + 1);
        }
    }

    #[test]
    fn a_gym_machine_says_what_it_takes_and_what_it_did() {
        assert_eq!(
            decoded("1826", "2acc", &[], &[0xFF, 0, 0, 0, 0x03, 0, 0, 0]),
            ["can_be_set=speed, incline"]
        );
        assert_eq!(
            decoded("1826", "2ad4", &[], &[0x64, 0, 0xD0, 0x07, 0x0A, 0]),
            [
                "lowest_speed=1.00",
                "highest_speed=20.00",
                "speed_step=0.10"
            ]
        );
        assert_eq!(
            decoded("1826", "2ad5", &[], &[0xE2, 0xFF, 0x96, 0, 5, 0]),
            [
                "lowest_incline=-3.0",
                "highest_incline=15.0",
                "incline_step=0.5"
            ]
        );
        assert_eq!(
            decoded("1826", "2ada", &[], &[0x02, 0x02]),
            ["machine_status=paused on the machine"]
        );
        assert_eq!(
            decoded("1826", "2ad9", &[], &[0x80, 0x02, 0x05]),
            ["machine_answer=not allowed right now"]
        );
        // Answers to being asked for control are not the user's business.
        assert!(decoded("1826", "2ad9", &[], &[0x80, 0x00, 0x01]).is_empty());
    }

    #[test]
    fn resistance_range_is_three_unsigned_bytes() {
        assert_eq!(
            decoded("1826", "2ad6", &[], &[10, 200, 5]),
            [
                "lowest_resistance=10",
                "highest_resistance=200",
                "resistance_step=5"
            ]
        );
    }

    #[test]
    fn a_clock_is_set_to_the_time_on_the_wall() {
        let clock = SigServiceProtocol(service("1805").unwrap());
        let set = |seconds: f64| {
            let params = HashMap::from([("phone_time".to_string(), seconds)]);
            clock
                .encode_command("2a2b", "set_to_phone_time", &params)
                .unwrap()
        };
        // Sunday 27 December 2026, 21:05:09.
        assert_eq!(
            set(1_798_405_509.0),
            [0xEA, 0x07, 12, 27, 21, 5, 9, 7, 0, 1]
        );
        // Leap day, a Thursday.
        assert_eq!(set(1_709_164_800.0), [0xE8, 0x07, 2, 29, 0, 0, 0, 4, 0, 1]);
        assert_eq!(
            decoded("1805", "2a2b", &[], &set(1_798_405_509.0)),
            ["device_time=2026-12-27T21:05:09"]
        );
        assert!(clock
            .exchange(
                "2a2b",
                "set_to_phone_time",
                &HashMap::from([("phone_time".into(), 0.0)]),
                None
            )
            .unwrap()
            .is_none());
    }

    fn sent(
        service_uuid: &str,
        char_uuid: &str,
        name: &str,
        params: &[(&str, f64)],
        state: Option<&[u8]>,
    ) -> Result<EncodedFrame, ProtocolError> {
        let params = params.iter().map(|(n, v)| (n.to_string(), *v)).collect();
        SigServiceProtocol(service(service_uuid).unwrap())
            .exchange(char_uuid, name, &params, state)
            .map(Option::unwrap)
    }

    #[test]
    fn what_a_command_needs_is_a_readable_part_of_the_same_service() {
        for service in SERVICES {
            for def in service.characteristics {
                let Some(needs) = &def.needs else { continue };
                let from = service.characteristic(needs.from());
                assert!(from.is_some_and(|c| c.can_read), "{}", def.uuid);
            }
        }
    }

    #[test]
    fn an_audio_command_carries_the_counter_after_its_op() {
        let state = Some(&[200, 0, 7][..]);
        let volume = |name, params: &[(&str, f64)]| {
            sent("1844", "2b7e", name, params, state).unwrap().writes[0]
                .bytes
                .clone()
        };
        assert_eq!(volume("set_volume", &[("volume", 100.0)]), [4, 7, 255]);
        assert_eq!(volume("set_volume", &[("volume", 50.0)]), [4, 7, 128]);
        assert_eq!(volume("mute", &[]), [6, 7]);
        let refused = |params: &[(&str, f64)], state| {
            sent("1844", "2b7e", "set_volume", params, state).is_err()
        };
        assert!(refused(&[("volume", 101.0)], state));
        assert!(refused(&[("volume", 10.0)], None));
        assert!(refused(&[("volume", 10.0)], Some(&[200, 0])));
        let offset = [("volume_offset", -2.0)];
        let plan = sent(
            "1845",
            "2b82",
            "set_volume_offset",
            &offset,
            Some(&[0, 0, 9]),
        );
        assert_eq!(plan.unwrap().writes[0].bytes, [1, 9, 0xFE, 0xFF]);
        let gain = [("gain", -3.0)];
        let plan = sent("1843", "2b7b", "set_gain", &gain, Some(&[0, 0, 2, 5]));
        assert_eq!(plan.unwrap().writes[0].bytes, [1, 5, 0xFD]);
    }

    #[test]
    fn audio_state_is_read() {
        assert_eq!(
            decoded("1844", "2b7d", &[], &[255, 1, 3]),
            ["volume=100", "muted=yes"]
        );
        assert_eq!(
            decoded("1845", "2b81", &[], &[3, 0, 0, 0]),
            ["plays=front left, front right"]
        );
        assert_eq!(decoded("1845", "2b81", &[], &[0; 4]), ["plays=mono"]);
        assert_eq!(
            decoded("1843", "2b77", &[], &[0xFB, 2, 1, 0]),
            [
                "gain=-5",
                "muted=cannot be muted",
                "gain_mode=always automatic"
            ]
        );
        assert_eq!(
            decoded("1849", "2b98", &[], &18_100_i32.to_le_bytes()),
            ["duration=181"]
        );
        // Not known.
        assert!(decoded("1849", "2b98", &[], &[0xFF; 4]).is_empty());
        assert_eq!(decoded("1849", "2b9a", &[], &[64]), ["playback_speed=2.00"]);
        assert_eq!(
            decoded("1849", "2ba4", &[], &[0x01, 3]),
            ["player_answer=no player is active"]
        );
    }

    #[test]
    fn a_player_answers_with_the_op_and_a_result() {
        let plan = sent("1849", "2ba4", "next_track", &[], None).unwrap();
        assert_eq!(plan.writes[0].bytes, [0x31]);
        let wait = &plan.reply_waits[0];
        assert_eq!(wait.expect_prefix, [0x31]);
        let done = wait.must_carry.as_ref().unwrap();
        assert_eq!((done.offset, done.bytes.as_slice()), (1, &[1][..]));
    }

    #[test]
    fn hearing_presets_add_up_to_a_list() {
        let quiet = b"\x02\x00\x01\x02Quiet";
        let noise = b"\x02\x01\x03\x00Noise";
        let other = b"\x02\x01\x09\x02Old list";
        assert_eq!(
            decoded("1854", "2bdb", &[other, quiet], noise),
            ["presets=1 Quiet, 3 Noise (not available now)"]
        );
        // A change of availability is no item of the list.
        assert!(decoded("1854", "2bdb", &[quiet], &[3, 2, 1, 1]).is_empty());
    }

    #[test]
    fn a_glucose_sensor_reading() {
        // 100 mg/dL, five minutes in, rising 1.5 mg/dL/min, quality 95%.
        let record = [10, 0x03, 100, 0, 5, 0, 0x0F, 0xF0, 95, 0];
        let read = [
            "glucose=100",
            "trend=1.5",
            "quality=95",
            "time_since_session_start=5",
        ];
        assert_eq!(decoded("181f", "2aa7", &[], &record), read);
        // The last of several is the newest.
        let several = [&[6, 0, 90, 0, 4, 0], &record[..]].concat();
        assert_eq!(decoded("181f", "2aa7", &[], &several), read);
        // Status octets low to high: battery low, then calibration required.
        assert_eq!(
            decoded("181f", "2aa7", &[], &[8, 0xC0, 100, 0, 5, 0, 0x02, 0x08]),
            [
                "glucose=100",
                "time_since_session_start=5",
                "sensor_status=sensor battery low, calibration required"
            ]
        );
    }

    #[test]
    fn a_glucose_reading_that_is_none_is_never_a_number() {
        // NaN, "not at this resolution", both infinities and the reserved one.
        for special in [0x07FF_u16, 0x0800, 0x07FE, 0x0802, 0x0801] {
            let [low, high] = special.to_le_bytes();
            assert_eq!(
                decoded("181f", "2aa7", &[], &[6, 0, low, high, 5, 0]),
                [
                    "reading=the sensor sent no valid number",
                    "time_since_session_start=5"
                ]
            );
        }
        for short in [
            &[6, 0, 100, 0, 5][..],
            &[5, 0, 100, 0, 5],
            &[6, 0x80, 1, 0, 5, 0],
        ] {
            assert!(try_decode("181f", "2aa7", &[], short).is_err());
        }
    }

    /// CGMS 1.0.2 section 3.11: this value's checksum is 0x2F01.
    #[test]
    fn a_glucose_checksum_is_checked_and_added() {
        let crc = |bytes: &[u8]| {
            let sum = crc16_ccitt_reflected(0xFFFF, bytes).to_le_bytes();
            [bytes, &sum[..]].concat()
        };
        assert_eq!(crc(&[0x3E, 1, 2, 3, 4, 5, 6, 7, 8, 9])[10..], [0x01, 0x2F]);
        let mut record = crc(&[8, 0, 100, 0, 5, 0]);
        assert_eq!(
            decoded("181f", "2aa7", &[], &record),
            ["glucose=100", "time_since_session_start=5"]
        );
        record[2] ^= 1;
        assert!(try_decode("181f", "2aa7", &[], &record).is_err());

        let start = |features: &[u8]| {
            sent("181f", "2aac", "start_session", &[], Some(features))
                .unwrap()
                .writes[0]
                .bytes
                .clone()
        };
        assert_eq!(start(&[0, 0, 0, 0x59, 0xFF, 0xFF]), [0x1A]);
        assert_eq!(start(&[0, 0x10, 0, 0x59, 0, 0]), crc(&[0x1A]));
    }

    #[test]
    fn a_glucose_sensor_is_asked_and_answers() {
        let features = Some(&[0, 0, 0, 0x59, 0xFF, 0xFF][..]);
        let plan = sent("181f", "2aac", "read_low_alert_level", &[], features).unwrap();
        assert_eq!(plan.writes[0].bytes, [0x0B]);
        assert_eq!(plan.reply_waits[0].expect_prefix, [0x0C]);
        assert_eq!(plan.reply_waits[0].error_prefixes, [[0x1C, 0x0B]]);
        assert_eq!(
            decoded("181f", "2aac", &[], &[0x0C, 70, 0]),
            ["low_alert_level=70"]
        );
        assert_eq!(
            decoded("181f", "2aac", &[], &[3, 5]),
            ["sending_interval=5"]
        );
        assert_eq!(
            decoded("181f", "2aac", &[], &[3, 5, 0]),
            ["sending_interval=5"]
        );
        assert_eq!(
            decoded("181f", "2aac", &[], &[0x1C, 0x1A, 4]),
            ["sensor_answer=not completed"]
        );
        // 2026-12-27 12:34:56, time zone and summer time not known.
        let time = [("phone_time", 1_798_374_896.0)];
        let plan = sent("181f", "2aaa", "set_to_phone_time", &time, features).unwrap();
        assert_eq!(
            plan.writes[0].bytes,
            [0xEA, 0x07, 12, 27, 12, 34, 56, 0x80, 0xFF]
        );
        // What cannot be undone says so first.
        let control = service("181f").unwrap().characteristic("2aac").unwrap();
        for command in control.commands {
            let starts = command.name == "start_session";
            assert_eq!(command.caution.is_some(), starts, "{}", command.name);
        }
    }

    #[test]
    fn stored_records_are_counted_and_stopped() {
        assert_eq!(
            decoded("1808", "2a52", &[], &[5, 0, 0x2C, 1]),
            ["stored_records=300"]
        );
        assert_eq!(
            decoded("1808", "2a52", &[], &[6, 0, 3, 1]),
            ["meter_answer=stopped"]
        );
        assert_eq!(
            decoded("1808", "2a52", &[], &[6, 0, 1, 6]),
            ["meter_answer=no records found"]
        );
    }

    #[test]
    fn a_binary_sensor_says_what_it_sees() {
        let frame = |params: &[(&str, f64)], name| {
            let params = params.iter().map(|(n, v)| (n.to_string(), *v)).collect();
            SigServiceProtocol(service("183b").unwrap())
                .encode_command("2b2b", name, &params)
                .unwrap()
        };
        assert_eq!(
            frame(&[("sensor", 1.0)], "read_sensor"),
            [1, 0, 0, 0, 1, 2, 1, 0, 0, 1]
        );
        assert_eq!(
            frame(&[("sensor", 5.0)], "start_reports"),
            [1, 0, 2, 0, 2, 2, 1, 0, 0, 0x82, 3, 1, 0, 0, 1]
        );
        // An event: a door, open, for the third time.
        let event = [0x81, 0, 4, 0, 2, 2, 1, 0, 0, 0, 0x0A, 2, 0, 0, 3, 8];
        let said = ["sensor=door or window", "state=open", "times_triggered=3"];
        assert_eq!(decoded("183b", "2b2c", &[], &event), said);
        // The same in two pieces, and with the first one lost.
        let first = [&[0x80], &event[1..9]].concat();
        let last = [&[0x83], &event[9..]].concat();
        assert!(decoded("183b", "2b2c", &[], &first).is_empty());
        assert_eq!(decoded("183b", "2b2c", &[&first], &last), said);
        assert!(decoded("183b", "2b2c", &[], &last).is_empty());
    }

    #[test]
    fn a_position_and_a_clock_are_read() {
        // Position found, speed 10 m/s, 47.6 N 122.3 W.
        let mut bytes = vec![0x85, 0x00, 0xE8, 0x03];
        bytes.extend(476_000_000_i32.to_le_bytes());
        bytes.extend((-1_223_000_000_i32).to_le_bytes());
        assert_eq!(
            decoded("1819", "2a67", &[], &bytes),
            [
                "position_status=found",
                "speed=36.0",
                "latitude=47.60000",
                "longitude=-122.30000"
            ]
        );
        // A day and an hour into 2000, UTC with the zone an hour ahead.
        let clock = [0x12, 0x90, 0x5F, 1, 0, 0, 0, 0, 4, 1, 0];
        assert_eq!(
            decoded("183f", "2bf2", &[], &clock),
            [
                "device_time=2000-01-02T02:00:00",
                "clock_shows=local time",
                "clock_needs_setting=yes"
            ]
        );
        // ETS 1.0 appendix A.2, its clock status and capabilities clear.
        let example = [0x3A, 0xB7, 0x16, 0xB1, 0xDC, 0xA0, 0, 2, 0, 0, 0];
        assert_eq!(
            decoded("183f", "2bf2", &[], &example)[0],
            "device_time=2021-11-22T11:56:00"
        );
    }

    #[test]
    fn air_quality_is_in_micrograms() {
        // 120e-8 kg/m³.
        assert_eq!(
            decoded("181a", "2bd6", &[], &[0x78, 0x80]),
            ["pm2_5=1200.0"]
        );
        assert!(decoded("181a", "2bd6", &[], &[0xFF, 0x07]).is_empty());
        assert_eq!(decoded("181a", "2be4", &[], &[55]), ["noise=55"]);
        assert!(decoded("181a", "2be4", &[], &[0xFF]).is_empty());
    }

    #[test]
    fn one_of_several_characteristics_is_the_same_kind() {
        let input = service("1843").unwrap();
        assert_eq!(input.characteristic("2b77#2").unwrap().uuid, "2b77");
    }
}
