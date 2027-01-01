// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The fourth shape [`super::plain_lan`] sends: a printable message between
//! angle brackets, its first token naming the device it is for.
//!
//! ```text
//! <20:F8:5E:AA:BB:CC;FAN;SPD;SET;3>
//! (Living Room Fan;FAN;SPD;ACTUAL;3)(Living Room Fan;FAN;PWR;ON)
//! ```
//!
//! The brackets are the framing, so nothing is appended here either. Two
//! things set it apart from a text line. The name in front is one the device
//! has to be asked for (`source: "state:get_device_id.mac"`), which the spec
//! says how to do: the command to send, the `payload_formats` entry its reply
//! has, and the field to take. And every setting comes back in the same shape
//! between round brackets, keyed by the very words an entity's
//! `state_mapping` uses, so a reply needs no table to read.
//!
//! None of this has been run against a device.

use std::collections::BTreeMap;

use super::plain_lan::PlainReply;
use crate::error::ProtocolError;
use crate::spec::types::{DeviceSpec, SpecCommand};

/// What to ask the device before a message can be addressed to it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Ask {
    /// The question, complete.
    pub payload: Vec<u8>,
    /// The words the answer opens with, after the device's name.
    pub key: String,
    /// How many tokens an answer has, and which of them is wanted.
    pub tokens: usize,
    pub token: usize,
    /// The blank in the message the wanted token fills, braces included.
    pub blank: String,
}

/// Whether `body` is one bracketed message whose every blank this can fill:
/// a number, a word from a list, something with a default, or the one name
/// [`ask_for`] knows how to get.
///
/// Free text (a room's name, a passphrase) stays refused. It needs escaping
/// this does not do, and an unescaped `>` starts a second message.
pub fn admits(spec: &DeviceSpec, command: &SpecCommand) -> bool {
    let Some(inner) = command
        .body
        .as_deref()
        .and_then(|b| b.strip_prefix('<')?.strip_suffix('>'))
    else {
        return false;
    };
    let printable = inner.bytes().all(|b| (0x20..0x7F).contains(&b));
    if !printable || inner.contains(['<', '>', '\\']) || !inner.contains(';') {
        return false;
    }
    let asked = command
        .parameters
        .values()
        .filter(|p| p.source.is_some())
        .count();
    asked <= 1
        && (asked == 0 || ask_for(spec, command).is_some())
        && command.parameters.values().all(|p| {
            p.source.is_some()
                || p.default.is_some()
                || !p.code_table().is_empty()
                || matches!(
                    super::http::declared_type(p.value_type.as_deref()),
                    super::http::DeclaredType::Integer(_)
                )
        })
}

/// The question that fills `command`'s `state:<command>.<field>` blank, or
/// `None` when it has none or the spec does not say how to read the answer.
pub fn ask_for(spec: &DeviceSpec, command: &SpecCommand) -> Option<Ask> {
    let (blank, source) = command.read_back_params().into_iter().next()?;
    let super::http::SourceScheme::State {
        command: question,
        field,
    } = super::http::parse_source(source)?
    else {
        return None;
    };
    let question = spec.commands.get(question)?;
    // The question itself must need no asking.
    if question.parameters.values().any(|p| p.source.is_some()) || !admits(spec, question) {
        return None;
    }
    let format = question
        .extensions
        .get("returns")?
        .as_sequence()?
        .iter()
        .filter_map(|r| spec.payload_formats.get(r.get("name")?.as_str()?))
        .find(|f| f.delimiter.as_deref() == Some(";"))?;
    let token = format.fields.iter().find(|f| f.name == field)?.index?;
    let last = format.fields.iter().filter_map(|f| f.index).max()?;
    let tokens = last.checked_add(1)?;
    let payload = super::plain_lan::render_words(question, "", &BTreeMap::new()).ok()?;
    let inner = payload.strip_prefix('<')?.strip_suffix('>')?;
    // `<ALL;DEVICE;ID;GET>`: the target, the key, the verb.
    let words: Vec<&str> = inner.split(';').collect();
    let key = words.get(1..words.len().checked_sub(1)?)?.join(";");
    (!key.is_empty() && token > key.matches(';').count() + 1).then(|| Ask {
        payload: payload.into_bytes(),
        key,
        tokens,
        token,
        blank: format!("{{{blank}}}"),
    })
}

/// Let the answer that addresses a message also say which model it is.
///
/// The spec scopes most of its entities to `device.variants`, and tells the
/// variants apart by the `model_prefix` that answer carries. Nothing a scan
/// sees says it, so each such variant is given the `state_probe` that reads
/// it: every model's controls until the device answers, its own after.
pub fn bind_models(spec: &mut DeviceSpec) {
    let Some((question, key)) = spec.commands.values().find_map(|command| {
        let ask = ask_for(spec, command)?;
        let source = command.read_back_params().first()?.1;
        let question = source.strip_prefix("state:")?.split_once('.')?.0;
        Some((question.to_string(), ask.key))
    }) else {
        return;
    };
    // A token of its own, so the prefix is looked for where one starts.
    probe_models(spec, &question, &key, ";");
}

/// Give each variant told apart by a `model_prefix` the `state_probe` that
/// looks for it in `key` of the answer to `question`, after `lead`.
pub(super) fn probe_models(spec: &mut DeviceSpec, question: &str, key: &str, lead: &str) {
    let variants = spec.device.variants.as_mut();
    for variant in variants
        .and_then(|v| v.as_sequence_mut())
        .into_iter()
        .flatten()
    {
        let Some(identification) = variant
            .get_mut("identification")
            .and_then(|i| i.as_mapping_mut())
        else {
            continue;
        };
        let Some(prefix) = identification.get("model_prefix").and_then(|p| p.as_str()) else {
            continue;
        };
        if identification.contains_key("state_probe") {
            continue;
        }
        let starts = format!("{lead}{prefix}");
        let probe = serde_yaml::Mapping::from_iter([
            ("command".into(), question.into()),
            (
                "value_contains".into(),
                serde_yaml::Mapping::from_iter([(key.into(), starts.into())]).into(),
            ),
        ]);
        identification.insert("state_probe".into(), probe.into());
    }
}

/// `payload` with its blank filled from what the device answered `ask` with.
///
/// `None` while the answer has not arrived: a socket delivers it in pieces,
/// and a device that is being changed by somebody else sends that too.
pub fn address(payload: &[u8], ask: &Ask, answer: &[u8]) -> Result<Option<Vec<u8>>, ProtocolError> {
    let Some(value) = messages(answer)
        .into_iter()
        .filter(|m| m.len() == ask.tokens)
        .find(|m| m[1..].join(";").starts_with(&format!("{};", ask.key)))
        .and_then(|m| m.get(ask.token).cloned())
    else {
        return Ok(None);
    };
    // It goes back out inside a message, so nothing in it may end one.
    let plain = |b: u8| b.is_ascii_alphanumeric() || b":.-_".contains(&b);
    if value.is_empty() || !value.bytes().all(plain) {
        return Err(ProtocolError::ParameterValueInvalid {
            name: ask.blank.clone(),
            value,
            reason: "the device answered with something that is not a name".to_string(),
        });
    }
    let message = String::from_utf8_lossy(payload).replace(&ask.blank, &value);
    Ok(Some(message.into_bytes()))
}

/// The most words a setting's key is read as having; the spec's have three.
/// Without a limit, a long run of `;` costs its length squared in memory.
const MAX_KEY_WORDS: usize = 8;

/// Every setting in a burst of replies, keyed by its words.
///
/// How many of a message's tokens are the key and how many the value depends
/// on the key, so each way of splitting it is kept: `FAN;SPD;ACTUAL;3` is
/// `3` under `FAN;SPD;ACTUAL`, which is the one a `state_mapping` names.
pub fn decode_reply(payload: &[u8]) -> PlainReply {
    let mut reply = PlainReply::default();
    for message in messages(payload) {
        reply.is_reply = true;
        let words = &message[1..];
        if words[0] == "ERROR" {
            reply.error_message.get_or_insert(words[1..].join(" "));
            continue;
        }
        for split in 1..words.len().min(MAX_KEY_WORDS + 1) {
            let (key, value) = words.split_at(split);
            reply.fields.insert(key.join(";"), value.join(";"));
        }
    }
    reply
}

/// The complete `(name;WORD;…)` messages in `payload`, unescaped. A piece of
/// one at the end is left out; so is one with nothing after the name.
fn messages(payload: &[u8]) -> Vec<Vec<String>> {
    let text = String::from_utf8_lossy(payload);
    let mut found = Vec::new();
    let mut open: Option<Vec<String>> = None;
    let mut escaped = false;
    for c in text.chars() {
        let Some(tokens) = open.as_mut() else {
            if c == '(' {
                open = Some(vec![String::new()]);
            }
            continue;
        };
        let last = tokens.last_mut().expect("starts with one token");
        match c {
            _ if escaped => {
                last.push(c);
                escaped = false;
            }
            '\\' => escaped = true,
            ';' => tokens.push(String::new()),
            ')' => found.extend(open.take().filter(|t| t.len() > 1)),
            _ => last.push(c),
        }
    }
    found
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::plain_lan::{kind_of, render_request, PlainKind};
    use crate::spec::parser::parse_device_spec;
    use crate::test_fixtures::values;

    const FAN: &str = r#"
device:
  name: Fan
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
  category: fan
  transport: tcp
  identification: { default_port: 31415 }
  pairing: { required: false }
payload_formats:
  Hello:
    delimiter: ";"
    fields:
      - { index: 0, name: name }
      - { index: 3, name: mac }
      - { index: 4, name: model }
commands:
  who:
    body: "<{target};DEVICE;ID;GET>"
    parameters: { target: { type: string, default: ALL } }
    returns: [{ name: Hello, type: string }]
  speed:
    body: "<{target};FAN;SPD;SET;{speed}>"
    parameters:
      target: { type: string, source: "state:who.mac" }
      speed: { type: integer, min: 0, max: 7 }
  direction:
    body: "<{target};FAN;DIR;SET;{direction}>"
    parameters:
      target: { type: string, source: "state:who.mac" }
      direction: { type: string, values: { FWD: forward, REV: reverse } }
  rename:
    body: "<{target};NAME;SET;{name}>"
    parameters:
      target: { type: string, source: "state:who.mac" }
      name: { type: string }
  unreadable:
    body: "<{target};FAN;PWR;ON>"
    parameters: { target: { type: string, source: "state:who.serial" } }
"#;
    const HELLO: &[u8] = b"(Den \\(up\\);DEVICE;ID;20:F8:5E:AA:BB:CC;FAN,HAIKU)";

    fn spec() -> DeviceSpec {
        parse_device_spec(FAN).expect("loads")
    }

    #[test]
    fn a_message_is_addressed_with_what_the_device_answers() {
        let spec = spec();
        let sent = render_request(&spec, "speed", &values(&[("speed", "3")])).expect("renders");
        assert_eq!(sent.kind, PlainKind::TcpTagged);
        assert_eq!(sent.port, 31415);
        let ask = sent.ask.expect("the address has to be asked for");
        assert_eq!(ask.payload, b"<ALL;DEVICE;ID;GET>");

        for early in [&b""[..], &HELLO[..20], b"(Den;FAN;PWR;ON)"] {
            assert_eq!(address(&sent.payload, &ask, early).expect("waits"), None);
        }
        let mut answer = b"(Den;FAN;PWR;ON)".to_vec();
        answer.extend(HELLO);
        assert_eq!(
            address(&sent.payload, &ask, &answer).expect("fills"),
            Some(b"<20:F8:5E:AA:BB:CC;FAN;SPD;SET;3>".to_vec())
        );
        let hostile = b"(Den;DEVICE;ID;x\\>\\<ALL;m)";
        assert!(address(&sent.payload, &ask, hostile).is_err());
    }

    #[test]
    fn a_word_goes_out_only_if_the_spec_lists_it() {
        let spec = spec();
        let set = |word: &str| render_request(&spec, "direction", &values(&[("direction", word)]));
        let sent = set("REV").expect("renders");
        assert_eq!(sent.payload, b"<{target};FAN;DIR;SET;REV>");
        assert!(set("REV><ALL;FAN;PWR;OFF").is_err());
    }

    #[test]
    fn free_text_and_an_unreadable_address_keep_a_command_off() {
        let spec = spec();
        for refused in ["rename", "unreadable"] {
            assert_eq!(kind_of(&spec, &spec.commands[refused]), None, "{refused}");
        }
    }

    #[test]
    fn a_burst_is_read_by_its_words() {
        let burst = b"(Den;FAN;PWR;ON)(Den;FAN;SPD;ACTUAL;3)(Den;ERROR;PARSE)(Den;LIGHT;LEV";
        let reply = decode_reply(burst);
        assert!(reply.is_reply);
        assert_eq!(reply.fields["FAN;PWR"], "ON");
        assert_eq!(reply.fields["FAN;SPD;ACTUAL"], "3");
        assert_eq!(reply.error_message.as_deref(), Some("PARSE"));
        assert!(!reply.fields.keys().any(|k| k.starts_with("LIGHT")));

        let long = [&b"(Den;"[..], &[b';'; 60_000], b")"].concat();
        assert!(decode_reply(&long).fields.len() <= MAX_KEY_WORDS);

        for noise in [&b""[..], b"()", b"(Den)", b"\xff\xfe)", b"(((;"] {
            assert!(!decode_reply(noise).is_reply, "{noise:?}");
        }
    }
}
