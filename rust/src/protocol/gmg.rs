// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! What a Green Mountain Grills pellet grill says and when it may be told
//! things. [`super::plain_lan`] sends its bare ASCII datagrams (`UR001!`,
//! `UT225!`); this reads the status frame that comes back and holds the rules
//! its spec gives under `client_interlocks`.
//!
//! `UK001!` lights a wood fire. Everything here is keyed on the bytes that go
//! out rather than on a command's name, so no renaming in a spec can take the
//! question or the checks off it.
//!
//! None of this has been run against a grill.

use std::collections::BTreeMap;

use super::plain_lan::PlainReply;
use crate::spec::types::{DeviceSpec, SpecCommand};

/// The request for a status frame.
pub const STATUS_REQUEST: &[u8] = b"UR001!";

const POWER_ON: &[u8] = b"UK001!";
const POWER_ON_COLD_SMOKE: &[u8] = b"UK002!";
const POWER_OFF: &[u8] = b"UK004!";

/// The shortest frame with every field read here: 36 bytes on older
/// controllers, 52 on newer ones, and the last field is at 33.
const STATUS_LENGTH: usize = 34;

/// A probe reading above this is an empty jack.
const UNPLUGGED_ABOVE_F: u16 = 557;

/// The set point may change once a lit grill has come up to this.
const WARM_F: u16 = 150;

/// Whether `body` is a message of this protocol, on a spec that can also ask
/// for the state every other message depends on.
pub fn admits(spec: &DeviceSpec, body: &str) -> bool {
    let word = body
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'{' | b'}' | b'_' | b'!'));
    word && body.starts_with('U') && body.ends_with('!') && status_command(spec).is_some()
}

/// The spec's own name for the status request.
fn status_command(spec: &DeviceSpec) -> Option<&String> {
    let polls =
        |command: &SpecCommand| command.body.as_deref().map(str::as_bytes) == Some(STATUS_REQUEST);
    spec.commands
        .iter()
        .find(|(_, c)| polls(c))
        .map(|(name, _)| name)
}

/// The question to ask before each send of `command`, when it lights a fire.
pub fn confirmation(command: &SpecCommand) -> Option<&'static str> {
    lights_fire(command.body.as_deref()?.as_bytes()).then_some(
        "This lights a wood-pellet fire in the grill. Someone should be \
         standing by it: check that the firepot and drip tray are clean and \
         that nothing near the grill can burn. To put the fire out, turn the \
         grill off and let its fan run until it stops.",
    )
}

fn lights_fire(payload: &[u8]) -> bool {
    payload == POWER_ON || payload == POWER_ON_COLD_SMOKE
}

fn is_write(payload: &[u8]) -> bool {
    lights_fire(payload)
        || payload == POWER_OFF
        || [&b"UT"[..], b"UF", b"Uf"]
            .iter()
            .any(|prefix| payload.starts_with(prefix))
}

/// How often `payload` may go out before the grill is called silent.
///
/// Once for a write: the spec says to look at the next status rather than
/// send again, and a second `UK001!` could light a grill somebody has just
/// turned off. Turning it off is the exception, since nothing worse than an
/// off grill comes of saying it twice.
pub fn attempts(payload: &[u8]) -> u32 {
    if is_write(payload) && payload != POWER_OFF {
        1
    } else {
        super::plain_lan::ATTEMPTS
    }
}

/// Whether the grill's state decides if `payload` may go out at all. Turning
/// it off waits for nothing.
pub fn needs_status(payload: &[u8]) -> bool {
    is_write(payload) && payload != POWER_OFF
}

/// The least a reading asked for by `payload` is long, or zero for a write.
pub fn reading_length(payload: &[u8]) -> usize {
    if payload == STATUS_REQUEST {
        STATUS_LENGTH
    } else {
        0
    }
}

/// Why `payload` must not be sent to a grill in the state `fields` describes.
pub fn refusal(payload: &[u8], fields: &BTreeMap<String, String>) -> Option<String> {
    if !needs_status(payload) {
        return None;
    }
    let number = |name: &str| fields.get(name)?.parse::<u16>().ok();
    let Some(power) = number("power_state") else {
        return Some("The grill did not say whether it is lit, so nothing was sent.".into());
    };
    let lit = matches!(power, 1 | 3);
    let why = if lights_fire(payload) {
        match power {
            0 => return None,
            2 => {
                "The grill is still burning off its last fire. Wait until the \
                 fan stops, then try again."
            }
            _ if lit => "The grill is already lit.",
            _ => "The grill is in a state this app does not know, so it was not lit.",
        }
    } else if payload.starts_with(b"UT") {
        let warm = number("grill_temperature").is_some_and(|f| f >= WARM_F);
        match power {
            1 if warm => return None,
            1 => {
                "The grill is still starting up. Set its temperature once it \
                 has reached 150 °F."
            }
            _ => "The grill's temperature can only be set while it is lit.",
        }
    } else if lit {
        return None;
    } else {
        "The grill forgets a probe target that is set while it is off. Set it \
         once the grill is lit."
    };
    Some(why.to_string())
}

/// Read the datagram that answered `request`, which is one of this protocol's.
/// `None` when it is not.
pub fn decode(request: &[u8], payload: &[u8]) -> Option<PlainReply> {
    if request == STATUS_REQUEST {
        return Some(decode_status(payload));
    }
    is_write(request).then(|| PlainReply {
        // "OK" by most accounts, a status frame by one.
        is_reply: payload.starts_with(b"OK") || decode_status(payload).is_reply,
        ..PlainReply::default()
    })
}

fn decode_status(frame: &[u8]) -> PlainReply {
    if frame.len() < STATUS_LENGTH || !frame.starts_with(b"UR") {
        return PlainReply::default();
    }
    let word = |at: usize| u16::from_le_bytes([frame[at], frame[at + 1]]);
    let probe = |at: usize| match word(at) {
        f if f > UNPLUGGED_ABOVE_F => "Not plugged in".to_string(),
        f => f.to_string(),
    };
    let warning = u32::from_le_bytes([frame[24], frame[25], frame[26], frame[27]]);
    let power = match frame[30] {
        0 => "Off",
        1 => "Lit",
        2 => "Cooling down",
        3 => "Cold smoke",
        _ => "Unknown",
    };
    let fields = [
        ("grill_temperature", word(2).to_string()),
        ("probe1_temperature", probe(4)),
        ("grill_setpoint", word(6).to_string()),
        ("probe2_temperature", probe(16)),
        ("probe2_target", word(18).to_string()),
        ("warn_state", warning.to_string()),
        ("probe1_target", word(28).to_string()),
        ("power_state", frame[30].to_string()),
        (POWER_WORDS, power.to_string()),
        ("fire_state", frame[32].to_string()),
        ("fire_state_progress", frame[33].to_string()),
    ];
    PlainReply {
        is_reply: true,
        error_message: None,
        fields: fields
            .into_iter()
            .map(|(name, value)| (name.to_string(), value))
            .collect(),
    }
}

/// `power_state` in words, for the grill's card.
const POWER_WORDS: &str = "power_state_text";

/// What a grill's answer to the discovery probe names it by.
pub fn discovery_fields(datagram: &[u8]) -> Option<BTreeMap<String, String>> {
    let serial = std::str::from_utf8(datagram).ok()?.trim_end_matches('\0');
    let named = serial.len() > 3
        && serial.starts_with("GMG")
        && serial.bytes().all(|b| b.is_ascii_alphanumeric());
    named.then(|| BTreeMap::from([("serial".to_string(), serial.to_string())]))
}

/// Finish what the spec says in prose about its own entities and commands.
pub fn bind(spec: &mut DeviceSpec) {
    let Some(status) = status_command(spec).cloned() else {
        return;
    };
    for command in spec.commands.values_mut() {
        // "Rendered as exactly three decimal digits."
        if ["UT", "UF", "Uf"]
            .iter()
            .any(|p| command.body.as_deref().is_some_and(|b| b.starts_with(p)))
        {
            for parameter in command.parameters.values_mut() {
                parameter.extensions.insert("digits".into(), 3.into());
            }
        }
    }
    for entity in &mut spec.entities {
        if entity.state_command.as_deref() != Some(status.as_str()) {
            continue;
        }
        // Nothing on the wire says which model answered, and a probe jack
        // that is empty or absent says so itself.
        entity.extensions.remove("variants");
        if let Some(mode) = entity.state_mapping.get_mut("hvac_mode") {
            *mode = POWER_WORDS.into();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(text: &str) -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|at| u8::from_str_radix(&text[at..at + 2], 16).unwrap())
            .collect()
    }

    fn fields(pairs: &[(&str, &str)]) -> BTreeMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    /// The spec's `status_vectors`, field by field.
    #[test]
    fn the_status_vectors_decode_to_their_stated_values() {
        for (frame, expected) in [
            (
                "5552e100a000e100060000000000000059020000ffffffff00000000cb00010003640003",
                fields(&[
                    ("grill_temperature", "225"),
                    ("probe1_temperature", "160"),
                    ("grill_setpoint", "225"),
                    ("probe2_temperature", "Not plugged in"),
                    ("probe2_target", "0"),
                    ("warn_state", "0"),
                    ("probe1_target", "203"),
                    ("power_state", "1"),
                    ("power_state_text", "Lit"),
                    ("fire_state", "3"),
                    ("fire_state_progress", "100"),
                ]),
            ),
            (
                "55527c015902900105000000000000005f020000ffffffff80000000000002000432\
                 000000000000034442303230303032312e32",
                fields(&[
                    ("grill_temperature", "380"),
                    ("probe1_temperature", "Not plugged in"),
                    ("grill_setpoint", "400"),
                    ("probe2_temperature", "Not plugged in"),
                    ("probe2_target", "0"),
                    ("warn_state", "128"),
                    ("probe1_target", "0"),
                    ("power_state", "2"),
                    ("power_state_text", "Cooling down"),
                    ("fire_state", "4"),
                    ("fire_state_progress", "50"),
                ]),
            ),
        ] {
            let bytes = hex(frame);
            let reply = decode(STATUS_REQUEST, &bytes).unwrap();
            assert!(reply.is_reply);
            assert_eq!(reply.fields, expected);
            // Cut short, or somebody else's, it is no reading at all.
            assert!(!decode(STATUS_REQUEST, &bytes[..33]).unwrap().is_reply);
            assert!(!decode(STATUS_REQUEST, &bytes[1..]).unwrap().is_reply);
        }
    }

    #[test]
    fn a_grill_is_lit_only_from_cold() {
        for fire in [POWER_ON, POWER_ON_COLD_SMOKE] {
            assert_eq!(refusal(fire, &fields(&[("power_state", "0")])), None);
            for state in ["1", "2", "3", "4"] {
                assert!(refusal(fire, &fields(&[("power_state", state)])).is_some());
            }
            // Not knowing is a no.
            assert!(refusal(fire, &BTreeMap::new()).is_some());
            assert_eq!(attempts(fire), 1);
        }
    }

    #[test]
    fn turning_off_waits_for_nothing_and_may_be_said_again() {
        assert!(!needs_status(POWER_OFF));
        assert_eq!(refusal(POWER_OFF, &BTreeMap::new()), None);
        assert!(attempts(POWER_OFF) > 1);
    }

    #[test]
    fn temperatures_wait_for_a_lit_grill() {
        let state = |power, temperature| {
            fields(&[("power_state", power), ("grill_temperature", temperature)])
        };
        assert_eq!(refusal(b"UT225!", &state("1", "150")), None);
        assert!(refusal(b"UT225!", &state("1", "149")).is_some());
        assert!(refusal(b"UT225!", &state("2", "300")).is_some());
        assert_eq!(refusal(b"UF165!", &state("1", "70")), None);
        assert!(refusal(b"Uf165!", &state("0", "70")).is_some());
    }

    #[test]
    fn only_a_grill_answers_the_probe() {
        assert_eq!(
            discovery_fields(b"GMG12345678").unwrap()["serial"],
            "GMG12345678"
        );
        for other in [&b"UL!"[..], b"GMG", b"GMG 1", b"\xffGMG1", b""] {
            assert!(discovery_fields(other).is_none());
        }
    }
}
