// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The LE Audio services a speaker, headset or hearing aid answers for:
//! volume, inputs, microphone, hearing presets, the media player it runs and
//! its place in a pair.
//!
//! A control point here refuses a command that does not carry the counter its
//! state characteristic last showed, so each is read first ([`Needs`]).

use super::sig::{
    command, control, label, notify, read, write, Answers, CharDef, CommandDef, Decoded, Fields,
    Needs, ParamDef, Record, ServiceDef, Wire,
};

type FieldDefs = &'static [(&'static str, Option<&'static str>)];

/// A value that is read and announces its changes.
const fn state(uuid: &'static str, name: &'static str, fields: FieldDefs) -> CharDef {
    CharDef {
        can_read: true,
        ..notify(uuid, name, fields)
    }
}

/// A control point whose commands carry byte `at` of `from`.
const fn counted(
    uuid: &'static str,
    name: &'static str,
    commands: &'static [CommandDef],
    from: &'static str,
    at: usize,
) -> CharDef {
    CharDef {
        needs: Some(Needs::Counter { from, at }),
        ..write(uuid, name, commands)
    }
}

const MUTE_STATES: &[&str] = &["no", "yes", "cannot be muted"];

pub(super) const VOLUME_CONTROL: ServiceDef = ServiceDef {
    uuid: "1844",
    name: "Volume Control",
    characteristics: &[
        state("2b7d", "Volume", &[("volume", Some("%")), ("muted", None)]),
        counted(
            "2b7e",
            "Volume Controls",
            &[
                command(
                    "set_volume",
                    "Set how loud it is.",
                    &[0x04],
                    &[ParamDef {
                        name: "volume",
                        wire: Wire::Percent,
                        min: 0,
                        max: 100,
                        per_unit: 1,
                        unit: Some("%"),
                        labels: &[],
                    }],
                ),
                command("volume_down", "Turn it down one step.", &[0x00], &[]),
                command("volume_up", "Turn it up one step.", &[0x01], &[]),
                command("mute", "Silence it, keeping the volume.", &[0x06], &[]),
                command("unmute", "Let it sound again.", &[0x05], &[]),
            ],
            "2b7d",
            2,
        ),
        state("2b7f", "Volume Memory", &[("keeps_its_volume", None)]),
    ],
};

pub(super) const VOLUME_OFFSET: ServiceDef = ServiceDef {
    uuid: "1845",
    name: "Volume Offset",
    characteristics: &[
        state("2b80", "Volume Offset", &[("volume_offset", None)]),
        state("2b81", "Audio Location", &[("plays", None)]),
        counted(
            "2b82",
            "Volume Offset Controls",
            &[command(
                "set_volume_offset",
                "Make this output louder or quieter than the others.",
                &[0x01],
                &[ParamDef {
                    name: "volume_offset",
                    wire: Wire::I16,
                    min: -255,
                    max: 255,
                    per_unit: 1,
                    unit: None,
                    labels: &[],
                }],
            )],
            "2b80",
            2,
        ),
        state("2b83", "Output Name", &[("output", None)]),
    ],
};

pub(super) const INPUT_CONTROL: ServiceDef = ServiceDef {
    uuid: "1843",
    name: "Audio Input Control",
    characteristics: &[
        state(
            "2b77",
            "Audio Input",
            &[("gain", None), ("muted", None), ("gain_mode", None)],
        ),
        read(
            "2b78",
            "Gain Range",
            &[
                ("gain_step", Some("dB")),
                ("lowest_gain", None),
                ("highest_gain", None),
            ],
        ),
        read("2b79", "Input Type", &[("input_type", None)]),
        state("2b7a", "Input Status", &[("input_active", None)]),
        counted(
            "2b7b",
            "Audio Input Controls",
            &[
                command(
                    "set_gain",
                    "Set how strongly this input is amplified, in the input's own \
                     steps. It refuses a gain outside its range.",
                    &[0x01],
                    &[ParamDef {
                        name: "gain",
                        wire: Wire::I8,
                        min: -128,
                        max: 127,
                        per_unit: 1,
                        unit: None,
                        labels: &[],
                    }],
                ),
                command("mute", "Silence this input.", &[0x03], &[]),
                command("unmute", "Let this input through again.", &[0x02], &[]),
                command(
                    "set_gain_by_hand",
                    "Keep the gain where you put it.",
                    &[0x04],
                    &[],
                ),
                command(
                    "set_gain_automatically",
                    "Let the device choose the gain.",
                    &[0x05],
                    &[],
                ),
            ],
            "2b77",
            3,
        ),
        state("2b7c", "Input Name", &[("input", None)]),
    ],
};

pub(super) const MICROPHONE_CONTROL: ServiceDef = ServiceDef {
    uuid: "184d",
    name: "Microphone Control",
    characteristics: &[CharDef {
        commands: &[
            command("mute", "Silence the device's microphones.", &[1], &[]),
            command("unmute", "Let the microphones listen again.", &[0], &[]),
        ],
        ..state("2bc3", "Microphone", &[("muted", None)])
    }],
};

pub(super) const HEARING_ACCESS: ServiceDef = ServiceDef {
    uuid: "1854",
    name: "Hearing Access",
    characteristics: &[
        state(
            "2bda",
            "Hearing Aid",
            &[("hearing_aid_type", None), ("tells_the_other_side", None)],
        ),
        state("2bdc", "Active Preset", &[("active_preset", None)]),
        CharDef {
            commands: &[
                command(
                    "list_presets",
                    "Ask for the presets and their numbers.",
                    &[0x01, 0x01, 0xFF],
                    &[],
                ),
                command(
                    "set_preset",
                    "Switch to the preset with this number.",
                    &[0x05],
                    &[ParamDef {
                        name: "preset",
                        wire: Wire::U8,
                        min: 1,
                        max: 255,
                        per_unit: 1,
                        unit: None,
                        labels: &[],
                    }],
                ),
                command("next_preset", "Switch to the next preset.", &[0x06], &[]),
                command(
                    "previous_preset",
                    "Switch to the preset before this one.",
                    &[0x07],
                    &[],
                ),
            ],
            ..notify("2bdb", "Hearing Presets", &[("presets", None)])
        },
    ],
};

pub(super) const COORDINATED_SET: ServiceDef = ServiceDef {
    uuid: "1846",
    name: "Coordinated Set",
    characteristics: &[
        // The key that ties the set together: named, and not made much of.
        read("2b84", "Set Key", &[]),
        state("2b85", "Set Size", &[("devices_in_the_set", None)]),
        state("2b86", "Set Lock", &[("locked", None)]),
        read("2b87", "Set Rank", &[("number_in_the_set", None)]),
    ],
};

/// By their number, from 1.
const PLAYING_ORDERS: &[&str] = &[
    "one track once",
    "one track over and over",
    "in order once",
    "in order over and over",
    "oldest first once",
    "oldest first over and over",
    "newest first once",
    "newest first over and over",
    "shuffled once",
    "shuffled over and over",
];

const PLAYER: &[CharDef] = &[
    state("2b93", "Media Player", &[("player", None)]),
    state("2ba3", "Playback", &[("playback", None)]),
    control(
        "2ba4",
        "Media Controls",
        &[("player_answer", None)],
        &[
            command("play", "Start playing, or carry on.", &[0x01], &[]),
            command("pause", "Pause where it is.", &[0x02], &[]),
            command("stop", "Stop playing.", &[0x05], &[]),
            command("next_track", "Skip to the next track.", &[0x31], &[]),
            command("previous_track", "Go back a track.", &[0x30], &[]),
            command("fast_forward", "Wind forward.", &[0x04], &[]),
            command("fast_rewind", "Wind back.", &[0x03], &[]),
        ],
        Answers {
            code: None,
            timeout_ms: 10_000,
            ask_first: None,
        },
    ),
    state("2b97", "Track Title", &[("title", None)]),
    state("2b98", "Track Duration", &[("duration", Some("s"))]),
    state("2b99", "Track Position", &[("position", Some("s"))]),
    state("2b9a", "Playback Speed", &[("playback_speed", Some("×"))]),
    CharDef {
        commands: &[command(
            "set_playing_order",
            "Choose what plays after this track. The player refuses orders it does \
             not have.",
            &[],
            &[ParamDef {
                name: "playing_order",
                wire: Wire::U8,
                min: 1,
                max: 10,
                per_unit: 1,
                unit: None,
                labels: PLAYING_ORDERS,
            }],
        )],
        ..state("2ba1", "Playing Order", &[("playing_order", None)])
    },
];

pub(super) const MEDIA_CONTROL: ServiceDef = ServiceDef {
    uuid: "1848",
    name: "Media Control",
    characteristics: PLAYER,
};

pub(super) const GENERIC_MEDIA_CONTROL: ServiceDef = ServiceDef {
    uuid: "1849",
    name: "Generic Media Control",
    characteristics: PLAYER,
};

/// Reads a value of these services. False for a characteristic of another.
pub(super) fn decode(
    def: &CharDef,
    recent: &[Vec<u8>],
    r: &mut Record,
    f: &mut Fields,
) -> Decoded<bool> {
    match def.uuid {
        "2b7d" => {
            f.number("volume", f64::from(r.uint(1)?) / 2.55, 0);
            f.text("muted", label(r.uint(1)?, MUTE_STATES));
        }
        "2b7f" => f.yes_no("keeps_its_volume", r.uint(1)? & 1 != 0),
        "2b80" => f.number("volume_offset", f64::from(r.int(2)?), 0),
        "2b81" => f.text("plays", locations(r.uint(4)?)),
        "2b83" => f.string("output", r.rest()),
        "2b77" => {
            f.number("gain", f64::from(r.int(1)?), 0);
            f.text("muted", label(r.uint(1)?, MUTE_STATES));
            const MODES: &[&str] = &["always by hand", "always automatic", "by hand", "automatic"];
            f.text("gain_mode", label(r.uint(1)?, MODES));
        }
        "2b78" => {
            f.number("gain_step", f64::from(r.uint(1)?) / 10.0, 1);
            f.number("lowest_gain", f64::from(r.int(1)?), 0);
            f.number("highest_gain", f64::from(r.int(1)?), 0);
        }
        "2b79" => {
            const TYPES: &[&str] = &[
                "not said",
                "Bluetooth",
                "microphone",
                "analog",
                "digital",
                "radio",
                "streaming",
                "surroundings",
            ];
            f.text("input_type", label(r.uint(1)?, TYPES));
        }
        "2b7a" => f.yes_no("input_active", r.uint(1)? == 1),
        "2b7c" => f.string("input", r.rest()),
        "2bc3" => f.text("muted", label(r.uint(1)?, MUTE_STATES)),
        "2bda" => {
            let features = r.uint(1)?;
            const TYPES: &[&str] = &["one of a pair", "for one ear", "both ears in one"];
            f.text("hearing_aid_type", label(features & 3, TYPES));
            f.yes_no("tells_the_other_side", features & 4 != 0);
        }
        "2bdc" => match r.uint(1)? {
            0 => f.text("active_preset", "none"),
            index => f.count("active_preset", index),
        },
        "2bdb" => presets(recent, r, f)?,
        "2b85" => f.count("devices_in_the_set", r.uint(1)?),
        "2b86" => f.text("locked", label(r.uint(1)?, &["unknown", "no", "yes"])),
        "2b87" => f.count("number_in_the_set", r.uint(1)?),
        "2b93" => f.string("player", r.rest()),
        "2b97" => f.string("title", r.rest()),
        "2b98" | "2b99" => {
            // Hundredths of a second; -1 is "not known".
            let hundredths = r.int(4)?;
            if hundredths >= 0 {
                f.number(def.fields[0].0, f64::from(hundredths) / 100.0, 0);
            }
        }
        "2b9a" => f.number("playback_speed", (f64::from(r.int(1)?) / 64.0).exp2(), 2),
        "2ba1" => {
            let order = r.uint(1)?;
            let named = (order as usize)
                .checked_sub(1)
                .and_then(|i| PLAYING_ORDERS.get(i));
            f.text(
                "playing_order",
                named.map_or_else(|| label(order, &[]), |name| name.to_string()),
            );
        }
        "2ba3" => {
            const STATES: &[&str] = &["nothing to play", "playing", "paused", "winding"];
            f.text("playback", label(r.uint(1)?, STATES));
        }
        "2ba4" => {
            const RESULTS: &[&str] = &[
                "unknown",
                "done",
                "not supported",
                "no player is active",
                "not possible right now",
            ];
            r.uint(1)?;
            f.text("player_answer", label(r.uint(1)?, RESULTS));
        }
        _ => return Ok(false),
    }
    Ok(true)
}

/// Where an output sounds from, by its bits.
fn locations(bits: u32) -> String {
    const NAMES: &[&str] = &[
        "front left",
        "front right",
        "front center",
        "low frequency effects 1",
        "back left",
        "back right",
        "front left of center",
        "front right of center",
        "back center",
        "low frequency effects 2",
        "side left",
        "side right",
        "top front left",
        "top front right",
        "top front center",
        "top center",
        "top back left",
        "top back right",
        "top side left",
        "top side right",
        "top back center",
        "bottom front center",
        "bottom front left",
        "bottom front right",
        "front left wide",
        "front right wide",
        "left surround",
        "right surround",
    ];
    let named: Vec<_> = NAMES
        .iter()
        .enumerate()
        .filter(|(bit, _)| bits & (1 << bit) != 0)
        .map(|(_, name)| *name)
        .collect();
    if named.is_empty() {
        "mono".to_string()
    } else {
        named.join(", ")
    }
}

/// Presets arrive one to a record, so the list is this record and those before
/// it, back to the end of the list before.
fn presets(recent: &[Vec<u8>], r: &mut Record, f: &mut Fields) -> Decoded<()> {
    if r.uint(1)? != 0x02 {
        return Ok(());
    }
    let mut listed = vec![preset(r.bytes)?];
    for frame in recent.iter().rev() {
        if frame.first() != Some(&0x02) {
            continue;
        }
        if frame.get(1) != Some(&0) {
            break;
        }
        listed.push(preset(frame)?);
    }
    listed.reverse();
    f.text("presets", listed.join(", "));
    Ok(())
}

/// "2 Restaurant", from `[op, last, number, properties, name]`.
fn preset(frame: &[u8]) -> Decoded<String> {
    let r = &mut Record::new(frame);
    r.take(2)?;
    let (index, properties) = (r.uint(1)?, r.uint(1)?);
    let name = String::from_utf8_lossy(r.rest());
    let missing = if properties & 0x02 == 0 {
        " (not available now)"
    } else {
        ""
    };
    Ok(format!("{index} {name}{missing}"))
}
