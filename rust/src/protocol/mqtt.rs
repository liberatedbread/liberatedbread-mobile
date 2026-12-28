// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

//! MQTT 3.1.1, enough of it to talk to a device's own broker.
//!
//! Hand-rolled rather than pulled in: the client half of 3.1.1 that a LAN
//! appliance needs is CONNECT, SUBSCRIBE, PUBLISH at QoS 0 and a keepalive,
//! and every crate that offers it also brings an async runtime this crate
//! deliberately does not have. What crosses the FFI is bytes; the socket is
//! Dart's.
//!
//! Written for the Roomba first and extracted here unchanged in behaviour so
//! the other MQTT devices in the catalogue can use it. Nothing in this module
//! knows about any device: what a client id means, which topics exist, what a
//! payload says are all the caller's, read from the spec.

use std::collections::BTreeMap;

use crate::protocol::ProtocolError;
use crate::spec::types::{DeviceSpec, SpecCommand};

// ── MQTT 3.1.1 ───────────────────────────────────────────────────────────────

/// The keepalive to advertise when a caller has no reason to pick another.
///
/// Short on purpose. A device broker often serves one client at a time, so a
/// client that lingers holds the owner's own app out; a minute is long enough
/// not to churn and short enough that a wedged connection is dropped rather
/// than occupying the slot until a TCP timeout.
pub const KEEPALIVE_SECONDS: u16 = 60;

/// The largest body MQTT 3.1.1 can frame: the remaining-length field is a
/// varint of at most four bytes, seven value bits each.
pub const MAX_REMAINING_LENGTH: usize = 268_435_455;

/// What a CONNACK said.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConnectOutcome {
    Accepted,
    /// The broker refused, with its 3.1.1 return code.
    Refused(u8),
}

/// A packet parsed off the wire.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Incoming {
    ConnAck(ConnectOutcome),
    SubAck {
        packet_id: u16,
        /// True when the broker answered any filter with 0x80, the 3.1.1
        /// failure code. A refused subscription sends no messages, so a
        /// caller that only sees "a SUBACK arrived" waits for state forever.
        refused: bool,
    },
    Publish {
        topic: String,
        /// As it came: most devices send text, but a eufyMake printer sends
        /// encrypted frames that no text decoding would survive.
        payload: Vec<u8>,
    },
    PingResp,
    /// A packet type this client does not act on. Kept rather than dropped so
    /// a caller can log what a device sent that we did not expect.
    Other {
        packet_type: u8,
    },
}

/// Who is connecting, and how.
///
/// A struct rather than four positional arguments because three of them are
/// strings and two are optional: `connect(id, None, Some(pw), ...)` is exactly
/// the call site that gets username and password the wrong way round.
#[derive(Debug, Clone)]
pub struct ConnectOptions<'a> {
    /// The client id. Brokers differ on what they accept — a Roomba insists on
    /// its BLID and refuses anything else — so this is always the caller's.
    pub client_id: &'a str,
    /// Username and password, when the broker wants them. Each is sent only
    /// when present: MQTT flags them separately, and a broker that expects
    /// neither refuses a CONNECT carrying empty strings. A password needs a
    /// username (MQTT 3.1.1 §3.1.2.9, MQTT-3.1.2-22); [`connect_packet`]
    /// refuses a password alone.
    pub username: Option<&'a str>,
    pub password: Option<&'a str>,
    /// Keepalive advertised to the broker. Zero disables the broker's timeout,
    /// which is rarely what anyone wants on a LAN appliance.
    pub keepalive_seconds: u16,
    /// Clean session. False resumes a session the broker held for this client
    /// id, which only makes sense for a client that subscribes at QoS > 0.
    pub clean_session: bool,
}

impl<'a> ConnectOptions<'a> {
    /// The ordinary case: a clean session at the default keepalive, with
    /// credentials.
    pub fn with_credentials(client_id: &'a str, username: &'a str, password: &'a str) -> Self {
        Self {
            client_id,
            username: Some(username),
            password: Some(password),
            keepalive_seconds: KEEPALIVE_SECONDS,
            clean_session: true,
        }
    }
}

/// CONNECT.
///
/// Fallible because the three caller-supplied strings are length-prefixed: see
/// [`encode_string`]. A client id, username or password past 65535 bytes is
/// refused by name rather than silently truncated into a packet the broker
/// reads as a different one.
pub fn connect_packet(options: &ConnectOptions<'_>) -> Result<Vec<u8>, ProtocolError> {
    // MQTT-3.1.2-22: no password flag without the username flag. The two
    // credentials are resolved separately, so a stored password with no
    // stored username built a CONNECT a conforming broker drops without a
    // CONNACK — a hang-up where the user should hear which credential is
    // missing.
    if options.password.is_some() && options.username.is_none() {
        return Err(ProtocolError::ParameterMissing(
            "username (an MQTT password is only sent with a username)".to_string(),
        ));
    }
    let mut variable = Vec::new();
    encode_string(&mut variable, "protocol name", "MQTT")?;
    variable.push(0x04); // protocol level 4 = MQTT 3.1.1

    // Flags: username (0x80), password (0x40), clean session (0x02). Built
    // from what is actually present rather than written as one constant, so a
    // broker that wants no credentials gets a CONNECT that says so.
    let mut flags = 0u8;
    if options.username.is_some() {
        flags |= 0x80;
    }
    if options.password.is_some() {
        flags |= 0x40;
    }
    if options.clean_session {
        flags |= 0x02;
    }
    variable.push(flags);
    variable.extend_from_slice(&options.keepalive_seconds.to_be_bytes());

    encode_string(&mut variable, "client id", options.client_id)?;
    // Order is fixed by the spec: client id, then username, then password.
    if let Some(username) = options.username {
        encode_string(&mut variable, "username", username)?;
    }
    if let Some(password) = options.password {
        encode_string(&mut variable, "password", password)?;
    }

    Ok(packet(0x10, &variable))
}

/// SUBSCRIBE at QoS 0.
///
/// The topic is the caller's, `#` included: which topic shape a given firmware
/// publishes on is a spec question, and for some devices the honest answer is
/// "subscribe to everything and see".
pub fn subscribe_packet(topic: &str, packet_id: u16) -> Result<Vec<u8>, ProtocolError> {
    let mut variable = Vec::new();
    variable.extend_from_slice(&packet_id.to_be_bytes());
    encode_string(&mut variable, "topic filter", topic)?;
    variable.push(0x00); // requested QoS
    Ok(packet(0x82, &variable))
}

/// PUBLISH at QoS 0 — no packet id, no acknowledgement.
///
/// QoS 0 only, deliberately: a higher QoS needs packet-id bookkeeping and a
/// retransmit timer, which is state this codec does not hold. Every device
/// broker in the catalogue publishes commands this way.
pub fn publish_packet(topic: &str, payload: &[u8]) -> Result<Vec<u8>, ProtocolError> {
    let mut variable = Vec::new();
    encode_string(&mut variable, "topic", topic)?;
    variable.extend_from_slice(payload);
    // The payload is NOT length-prefixed — it is whatever is left of the
    // packet — so its own ceiling is the remaining-length varint's, which is
    // four bytes wide and no more.
    if variable.len() > MAX_REMAINING_LENGTH {
        return Err(ProtocolError::ParameterInvalid {
            name: "payload".to_string(),
            value: variable.len() as f64,
            reason: format!(
                "an MQTT packet's remaining length is a four-byte varint, so a \
                 PUBLISH cannot carry more than {MAX_REMAINING_LENGTH} bytes"
            ),
        });
    }
    Ok(packet(0x30, &variable))
}

pub fn pingreq_packet() -> Vec<u8> {
    packet(0xC0, &[])
}

pub fn disconnect_packet() -> Vec<u8> {
    packet(0xE0, &[])
}

/// Parse whole packets out of a receive buffer.
///
/// Returns the packets it could read and how many bytes they consumed; the
/// caller keeps the remainder and calls again when more arrives. A TLS stream
/// splits and coalesces at whatever boundaries it likes, so treating each read
/// as a packet is the bug this exists to prevent.
///
/// A malformed remaining-length is an error rather than a skip: the stream's
/// framing is lost at that point and every later packet would be garbage.
pub fn parse_incoming(buffer: &[u8]) -> Result<(Vec<Incoming>, usize), ProtocolError> {
    let mut packets = Vec::new();
    let mut cursor = 0usize;

    while cursor < buffer.len() {
        let header = buffer[cursor];
        let length = match decode_remaining_length(&buffer[cursor + 1..]) {
            Ok(length) => length,
            // As below: return what parsed, report the break on the next call.
            Err(_) if !packets.is_empty() => break,
            Err(error) => return Err(error),
        };
        let Some((remaining, length_bytes)) = length else {
            break; // length field not fully arrived
        };
        let start = cursor + 1 + length_bytes;
        let Some(body) = buffer.get(start..start + remaining) else {
            break; // body not fully arrived
        };

        match decode_packet(header, body) {
            Ok(packet) => packets.push(packet),
            // Hand back the packets already parsed and stop at this one: the
            // caller acts on them, and the next call starts here and reports
            // the error. Failing outright would throw away a good CONNACK or
            // state push for the sake of the packet behind it.
            Err(_) if !packets.is_empty() => break,
            Err(error) => return Err(error),
        }
        cursor = start + remaining;
    }

    Ok((packets, cursor))
}

fn decode_packet(header: u8, body: &[u8]) -> Result<Incoming, ProtocolError> {
    match header >> 4 {
        2 => {
            let code = body.get(1).copied().ok_or_else(|| {
                ProtocolError::MalformedReply("CONNACK carries no return code".to_string())
            })?;
            Ok(Incoming::ConnAck(if code == 0 {
                ConnectOutcome::Accepted
            } else {
                ConnectOutcome::Refused(code)
            }))
        }
        9 => {
            let id = body
                .get(..2)
                .map(|b| u16::from_be_bytes([b[0], b[1]]))
                .ok_or_else(|| {
                    ProtocolError::MalformedReply("SUBACK carries no packet id".to_string())
                })?;
            // One return code per filter follows the id: 0x00-0x02 is the
            // QoS granted, 0x80 is failure.
            let refused = body.get(2..).unwrap_or_default().contains(&0x80);
            Ok(Incoming::SubAck {
                packet_id: id,
                refused,
            })
        }
        3 => {
            let (topic, consumed) = decode_string(body)?;
            // QoS 1 and 2 publishes carry a packet id after the topic. Most
            // device brokers publish at QoS 0, but one that did not would
            // otherwise prepend two bytes of id to every payload and the JSON
            // would fail to parse for reasons nothing explains.
            let qos = (header >> 1) & 0x03;
            let skip = if qos > 0 { 2 } else { 0 };
            let payload = body
                .get(consumed + skip..)
                .ok_or_else(|| {
                    ProtocolError::MalformedReply(
                        "PUBLISH is shorter than its own topic".to_string(),
                    )
                })?
                .to_vec();
            Ok(Incoming::Publish { topic, payload })
        }
        13 => Ok(Incoming::PingResp),
        other => Ok(Incoming::Other { packet_type: other }),
    }
}

/// Fixed header + remaining-length varint + body.
fn packet(header: u8, body: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(body.len() + 5);
    out.push(header);
    encode_remaining_length(&mut out, body.len());
    out.extend_from_slice(body);
    out
}

/// MQTT's length-prefixed UTF-8 string: two big-endian bytes, then the bytes.
///
/// Two bytes is the whole of the format's vocabulary for a length, so 65535
/// bytes is the ceiling and a longer value has no encoding at all. Written as
/// `len as u16` this wrapped: a 65536-byte topic went out as a two-byte length
/// of 0 followed by 65536 bytes, which the broker reads as an empty topic
/// followed by 65536 bytes of whatever packet it thinks comes next — the
/// stream's framing is gone from there on, and nothing upstream would ever say
/// why. `what` names the field so the refusal points at the value the caller
/// supplied rather than at "a string".
fn encode_string(out: &mut Vec<u8>, what: &str, value: &str) -> Result<(), ProtocolError> {
    let bytes = value.as_bytes();
    let length = u16::try_from(bytes.len()).map_err(|_| ProtocolError::ParameterInvalid {
        name: what.to_string(),
        value: bytes.len() as f64,
        reason: format!(
            "an MQTT string is prefixed with a two-byte length, so it cannot \
             carry more than {} bytes",
            u16::MAX
        ),
    })?;
    out.extend_from_slice(&length.to_be_bytes());
    out.extend_from_slice(bytes);
    Ok(())
}

fn decode_string(body: &[u8]) -> Result<(String, usize), ProtocolError> {
    let len = body
        .get(..2)
        .map(|b| u16::from_be_bytes([b[0], b[1]]) as usize)
        .ok_or_else(|| {
            ProtocolError::MalformedReply("string is shorter than its length prefix".to_string())
        })?;
    let bytes = body.get(2..2 + len).ok_or_else(|| {
        ProtocolError::MalformedReply(format!("string declares {len} bytes that do not follow"))
    })?;
    Ok((String::from_utf8_lossy(bytes).into_owned(), 2 + len))
}

/// The remaining-length varint: seven bits per byte, high bit means continue.
fn encode_remaining_length(out: &mut Vec<u8>, mut length: usize) {
    loop {
        let mut byte = (length % 128) as u8;
        length /= 128;
        if length > 0 {
            byte |= 0x80;
        }
        out.push(byte);
        if length == 0 {
            break;
        }
    }
}

/// `Ok(None)` when the varint has not fully arrived yet — the caller waits for
/// more bytes rather than treating a partial read as a protocol error.
fn decode_remaining_length(bytes: &[u8]) -> Result<Option<(usize, usize)>, ProtocolError> {
    let mut value = 0usize;
    let mut multiplier = 1usize;
    for (index, byte) in bytes.iter().enumerate() {
        value += (byte & 0x7F) as usize * multiplier;
        if byte & 0x80 == 0 {
            return Ok(Some((value, index + 1)));
        }
        multiplier *= 128;
        if index == 3 {
            return Err(ProtocolError::MalformedReply(
                "remaining-length field is longer than the 4 bytes MQTT allows".to_string(),
            ));
        }
    }
    Ok(None)
}

// ── Rendering a spec's MQTT commands ────────────────────────────────────────
// The other half: turning a `transport: mqtt` command into the topic to
// publish on and the payload to publish. The codec above is device-blind and
// so is this — every fact comes from the spec.

/// The transport string a command must declare to be rendered from here.
pub const TRANSPORT: &str = "mqtt";

/// A rendered command: where to publish, and what.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MqttRequest {
    /// The full topic, every `{placeholder}` filled.
    pub topic: String,
    /// The payload. Empty is a legitimate payload — several commands are a
    /// poke at a topic and carry nothing.
    pub payload: String,
}

/// Render one of a spec's `commands` for publication.
///
/// Two payload shapes, and the choice is the spec author's:
///
/// - `arguments:` builds a JSON object exactly as the HTTP transport does —
///   declared order, each value taking the JSON type its parameter declares.
///   One rule, one implementation, one set of tests.
/// - `body:` is a literal payload template, for the many device commands whose
///   payload is not JSON at all (a Hisense key press publishes the bare string
///   `KEY_POWER`), and for the JSON that `arguments` cannot build (Sengled's
///   payload is an ARRAY). Which of the two a body is decides how a value is
///   written into it — see `json_shaped`.
///
/// Neither means an empty payload, which is what a "please republish your
/// state" poke sends.
///
/// A command declaring both is a spec bug rather than a merge: they are two
/// answers to one question, and picking one silently would hide the mistake
/// until someone wondered why half their payload went missing.
pub fn render_command(
    command_name: &str,
    command: &SpecCommand,
    values: &BTreeMap<String, String>,
) -> Result<MqttRequest, ProtocolError> {
    // Absent transport means the spec's single declared one, which for every
    // spec carrying SOAP commands is SOAP — so only an explicit `mqtt`
    // qualifies. The same rule the HTTP and Kasa modules apply.
    if command.transport.as_deref() != Some(TRANSPORT) {
        return Err(ProtocolError::UnsupportedCommandEncoding(
            command.transport.clone().unwrap_or_default(),
        ));
    }
    let Some(topic_template) = command.path.as_deref() else {
        // A publish with no topic has nowhere to go. Named as an empty command
        // for the same reason an HTTP command without a path is.
        return Err(ProtocolError::EmptyCommand);
    };

    if !command.arguments.is_empty() && command.body.is_some() {
        // Named as an unsupported encoding rather than a missing parameter:
        // nothing is missing, the command asks for two payloads at once.
        return Err(ProtocolError::UnsupportedCommandEncoding(format!(
            "{command_name} declares both `arguments` and `body`; an MQTT \
             command has one payload, so declare one or the other"
        )));
    }

    let payload = if !command.arguments.is_empty() {
        crate::protocol::http::render_body(command, command_name, values)?
    } else if let Some(body) = command.body.as_deref() {
        // This payload is a bare string as often as it is JSON, and the two
        // need opposite treatment. In JSON a `string` value must be escaped,
        // or a quote in it closes the string and the rest is syntax: a stored
        // Sengled `mac` of `AA","type":"reset",...` wrote members into the
        // bulb's command. In a bare string there is no syntax to protect, and
        // escaping `KEY_POWER`-style payloads would corrupt a value carrying a
        // quote. So the body's own shape decides, as it does on HTTP.
        if json_shaped(body, command) {
            crate::protocol::kasa::substitute(body, command, command_name, values)?
        } else {
            substitute_plain(body, command, command_name, values)?
        }
    } else {
        String::new()
    };

    Ok(MqttRequest {
        topic: substitute_topic(topic_template, command, command_name, values)?,
        payload,
    })
}

/// The three characters that ARE the MQTT topic language: the level
/// separator and the two wildcards.
///
/// A substituted value carrying one of these does not fill a level, it
/// rewrites the topic — and there is no quoting in an MQTT topic name, so the
/// only safe answer is refusal. Named once because two call sites must refuse
/// exactly the same set: this module's command topics, and the state topics
/// `device_api::fill_mqtt_state_topic` fills for the subscribe path.
pub(crate) const TOPIC_LANGUAGE: [char; 3] = ['/', '+', '#'];

/// Fill `{name}` placeholders in a topic.
///
/// A substituted value may not contain `/`, `+` or `#`. Those three are the
/// topic language itself — a separator and the two wildcards — so a value
/// carrying one does not fill a level, it rewrites the topic. The values here
/// are rarely the author's (a client id the app generated, a serial off a
/// device announcement), and publishing a command to a topic the spec never
/// named is the failure worth refusing: at best nothing happens, at worst it
/// lands somewhere that acts on it. The parallel is Kasa's JSON escaping one
/// layer up: same class of bug, and a topic cannot be escaped — there is no
/// quoting in MQTT topic names — so the only safe answer is no.
///
/// A placeholder the command never declared is refused too. Left standing it
/// would publish a topic containing a literal `{client_id}`, which succeeds at
/// the socket and does nothing at the device — the worst kind of failure to
/// debug.
fn substitute_topic(
    template: &str,
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    crate::protocol::walk_placeholders(template, |param| {
        // Unlike a payload, a topic has no legitimate braces, so a
        // parameter-shaped name the command does not declare is a mistake
        // rather than literal text.
        if !command.parameters.contains_key(param) {
            return Err(ProtocolError::ParameterMissing(format!(
                "{command_name}'s topic holds {{{param}}}, which the command \
                 does not declare as a parameter"
            )));
        }
        let value = resolve(command, command_name, param, values)?;
        if value.contains(TOPIC_LANGUAGE) {
            return Err(ProtocolError::ParameterValueInvalid {
                name: format!("{command_name}.{param}"),
                value,
                reason: "it carries a topic separator or wildcard, which \
                         would rewrite the topic rather than fill it"
                    .to_string(),
            });
        }
        Ok(Some(value))
    })
}

/// Whether a literal `body` is a JSON document, by its first non-space
/// character: `[` or `{` is JSON, anything else a bare string.
///
/// The dispatch `http::render_literal_body` makes, with one difference the
/// MQTT catalogue needs. A body OPENING with a declared `{name}` is a
/// placeholder, not object syntax: Hisense's `set_volume` publishes `{volume}`
/// as its whole payload, and `{id}|{secret}` is a bare string that happens to
/// start with a brace. No JSON object starts that way (its first brace is
/// followed by a quote, a space or `}`), so the test cannot misread one.
fn json_shaped(body: &str, command: &SpecCommand) -> bool {
    let trimmed = body.trim_start();
    match trimmed.as_bytes().first() {
        Some(b'[') => true,
        Some(b'{') => !super::placeholder_name(trimmed)
            .is_some_and(|name| command.parameters.contains_key(name)),
        _ => false,
    }
}

/// Fill `{name}` placeholders in a bare-string payload.
///
/// No ESCAPING, unlike a JSON body ([`json_shaped`], filled by
/// `kasa::substitute`): a bare-string payload has no syntax to inject into,
/// and escaping `KEY_POWER` would corrupt a value carrying a quote rather than
/// protect it.
///
/// A value IS validated against its parameter's declared type, which is the
/// half escaping could not have covered anyway. Hisense's `set_volume`
/// declares `volume` as an `integer` and publishes the bare decimal as its
/// whole payload (`body: "{volume}"`); with no check, a value picked up from
/// a device reply or a stored credential went out verbatim, so a TV asked for
/// `"KEY_POWER"` on the volume topic got exactly that. Every other transport
/// already validates here — `arguments` through `http::render_body`, a Kasa or
/// HTTP literal body through `kasa::substitute`, an XML body through
/// `substitute_markup` — and this was the one payload shape that did not.
///
/// A validated non-string is written BARE (`typed_json`'s rendering of the
/// number or boolean), not quoted: the payload is not JSON, and `"50"` is a
/// different payload from `50`. A `string` parameter still passes through
/// verbatim — a bare-string payload has no syntax to inject into.
///
/// A brace naming something the command does not declare is left as written
/// rather than refused — the body is the author's text, and a brace in it
/// need not be a placeholder (the JSON-shaped ones never reach here).
fn substitute_plain(
    template: &str,
    command: &SpecCommand,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    crate::protocol::walk_placeholders(template, |param| {
        let Some(parameter) = command.parameters.get(param) else {
            return Ok(None);
        };
        let raw = resolve(command, command_name, param, values)?;
        let rendered = match crate::protocol::http::declared_type(parameter.value_type.as_deref()) {
            crate::protocol::http::DeclaredType::String => raw,
            _ => crate::protocol::http::typed_json(Some(parameter), param, &raw)?.to_string(),
        };
        Ok(Some(rendered))
    })
}

/// A parameter's value: the caller's, else the spec's declared default, else
/// a visible failure. Never a blank — a command published with an empty
/// placeholder is the plausible-but-wrong request that is hardest to debug.
fn resolve(
    command: &SpecCommand,
    command_name: &str,
    param: &str,
    values: &BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    crate::protocol::resolve_parameter(command, command_name, param, values)
}

/// Render a command by name out of a spec.
pub fn render_request(
    spec: &DeviceSpec,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<MqttRequest, ProtocolError> {
    let command = super::top_level_command(spec, command_name)?;
    render_command(command_name, command, values)
}

/// Say how a VIDAA set's Power is read.
///
/// The spec binds the switch to the retained state message and says in its
/// notes what is in it: `statetype` is `fake_sleep_0` in standby and anything
/// else while the set is on (`fake_sleep_1` is a set waking up). Without a
/// mapping the switch had a place to read and nothing to take from it, so its
/// only command, a toggle, was withheld.
pub fn bind_vidaa_power(spec: &mut DeviceSpec) {
    for entity in &mut spec.entities {
        if entity.platform.as_deref() == Some("switch")
            && entity.state_mapping.is_empty()
            && entity.state_topic.as_deref() == Some("/remoteapp/mobile/broadcast/ui_service/state")
        {
            entity.state_mapping.extend([
                ("value".to_string(), "statetype".into()),
                ("off_value".to_string(), "fake_sleep_0".into()),
            ]);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// `publish_packet` for the cases where every string obviously fits — the
    /// length ceiling has its own tests below.
    fn publish(topic: &str, payload: &str) -> Vec<u8> {
        publish_packet(topic, payload.as_bytes()).expect("topic fits its length prefix")
    }

    #[test]
    fn connect_carries_the_client_id_username_and_password_in_order() {
        let packet = connect_packet(&ConnectOptions::with_credentials(
            "BLID123",
            "BLID123",
            "  :1:secret",
        ))
        .expect("every string fits its length prefix");
        assert_eq!(packet[0], 0x10);
        // MQTT 3.1.1 protocol name and level.
        assert_eq!(&packet[2..8], b"\x00\x04MQTT");
        assert_eq!(packet[8], 0x04);
        assert_eq!(packet[9], 0xC2, "username + password + clean session");
        // client id, username, password, in that order.
        let tail = &packet[12..];
        assert_eq!(&tail[..9], b"\x00\x07BLID123");
        assert_eq!(&tail[9..18], b"\x00\x07BLID123");
        // Length-prefixed verbatim: the leading spaces are part of the password.
        // Real Roomba passwords start with ':' and a client that trims either end
        // sends a credential the broker refuses.
        assert_eq!(&tail[18..], b"\x00\x0b  :1:secret");
    }

    #[test]
    fn publish_and_subscribe_round_trip_through_the_parser() {
        let mut stream = Vec::new();
        stream.extend(publish("cmd", r#"{"command":"clean"}"#));
        stream.extend(pingreq_packet());

        let (packets, consumed) = parse_incoming(&stream).unwrap();
        assert_eq!(consumed, stream.len());
        assert_eq!(
            packets[0],
            Incoming::Publish {
                topic: "cmd".to_string(),
                payload: br#"{"command":"clean"}"#.to_vec(),
            }
        );
    }

    /// Encrypted frames are not UTF-8, and one mangled byte is a frame that
    /// does not decrypt.
    #[test]
    fn a_binary_payload_arrives_byte_for_byte() {
        let payload: Vec<u8> = (0..=255).collect();
        let raw = publish_packet("notice", &payload).unwrap();
        let (packets, _) = parse_incoming(&raw).unwrap();
        assert_eq!(
            packets[0],
            Incoming::Publish {
                topic: "notice".to_string(),
                payload,
            }
        );
    }

    #[test]
    fn connack_reports_acceptance_and_refusal() {
        let accepted = parse_incoming(&[0x20, 0x02, 0x00, 0x00]).unwrap().0;
        assert_eq!(accepted[0], Incoming::ConnAck(ConnectOutcome::Accepted));

        // 4 = bad username or password: the wrong credential, not a bad network.
        let refused = parse_incoming(&[0x20, 0x02, 0x00, 0x04]).unwrap().0;
        assert_eq!(refused[0], Incoming::ConnAck(ConnectOutcome::Refused(4)));
    }

    /// A TLS stream splits and coalesces wherever it likes. Treating one read
    /// as one packet is the bug `parse_incoming`'s consumed count prevents.
    #[test]
    fn a_partial_packet_is_left_in_the_buffer() {
        let whole = publish("delta", r#"{"state":{}}"#);
        for split in 1..whole.len() {
            let (packets, consumed) = parse_incoming(&whole[..split]).unwrap();
            assert!(packets.is_empty(), "parsed a packet from {split} bytes");
            assert_eq!(consumed, 0, "consumed bytes it could not parse");
        }
        let (packets, consumed) = parse_incoming(&whole).unwrap();
        assert_eq!(packets.len(), 1);
        assert_eq!(consumed, whole.len());
    }

    /// A payload longer than 127 bytes needs a two-byte remaining-length, and a
    /// device's state payloads are routinely far longer than that.
    #[test]
    fn multi_byte_remaining_lengths_round_trip() {
        for size in [0usize, 1, 127, 128, 16_383, 16_384] {
            let payload = "x".repeat(size);
            let whole = publish("delta", &payload);
            let (packets, consumed) = parse_incoming(&whole).unwrap();
            assert_eq!(consumed, whole.len(), "size {size}");
            assert_eq!(
                packets[0],
                Incoming::Publish {
                    topic: "delta".to_string(),
                    payload: payload.into_bytes(),
                },
                "size {size}"
            );
        }
    }

    /// A QoS>0 publish carries a packet id between topic and payload. The devices
    /// in the catalogue publish at QoS 0, but firmware that did not would
    /// otherwise prepend two bytes to the JSON and the parse would fail for no
    /// visible reason.
    #[test]
    fn a_qos1_publish_skips_its_packet_id() {
        let mut variable = Vec::new();
        encode_string(&mut variable, "topic", "delta").expect("fits");
        variable.extend_from_slice(&7u16.to_be_bytes());
        variable.extend_from_slice(br#"{"ok":1}"#);
        let raw = packet(0x32, &variable); // 0x32 = PUBLISH, QoS 1

        let (packets, _) = parse_incoming(&raw).unwrap();
        assert_eq!(
            packets[0],
            Incoming::Publish {
                topic: "delta".to_string(),
                payload: br#"{"ok":1}"#.to_vec(),
            }
        );
    }

    #[test]
    fn several_packets_in_one_read_are_all_returned() {
        let mut stream = Vec::new();
        stream.extend([0x20, 0x02, 0x00, 0x00]);
        stream.extend(publish("delta", "{}"));
        stream.extend([0xD0, 0x00]);

        let (packets, consumed) = parse_incoming(&stream).unwrap();
        assert_eq!(consumed, stream.len());
        assert_eq!(packets.len(), 3);
        assert_eq!(packets[2], Incoming::PingResp);
    }

    #[test]
    fn a_refused_subscription_is_told_apart_from_a_granted_one() {
        let (granted, _) = parse_incoming(&[0x90, 0x03, 0x00, 0x01, 0x00]).unwrap();
        assert_eq!(
            granted,
            vec![Incoming::SubAck {
                packet_id: 1,
                refused: false
            }]
        );
        let (refused, _) = parse_incoming(&[0x90, 0x03, 0x00, 0x01, 0x80]).unwrap();
        assert_eq!(
            refused,
            vec![Incoming::SubAck {
                packet_id: 1,
                refused: true
            }]
        );
    }

    /// A good CONNACK must survive the broken packet behind it: the caller
    /// gets it now, and the error on the next call, starting at the bad one.
    #[test]
    fn a_malformed_packet_does_not_take_the_good_ones_before_it() {
        let mut stream = vec![0x20, 0x02, 0x00, 0x00];
        let bad_at = stream.len();
        // A PUBLISH whose topic length (0x00ff) runs past its 3-byte body.
        stream.extend([0x30, 0x03, 0x00, 0xff, b'x']);

        let (packets, consumed) = parse_incoming(&stream).unwrap();
        assert_eq!(packets, vec![Incoming::ConnAck(ConnectOutcome::Accepted)]);
        assert_eq!(consumed, bad_at);
        assert!(parse_incoming(&stream[consumed..]).is_err());

        // The same for a remaining length that has lost its framing.
        let mut stream = vec![0x20, 0x02, 0x00, 0x00];
        stream.extend([0x30, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]);
        let (packets, consumed) = parse_incoming(&stream).unwrap();
        assert_eq!(packets.len(), 1);
        assert!(parse_incoming(&stream[consumed..]).is_err());
    }

    #[test]
    fn a_five_byte_remaining_length_is_an_error_not_a_hang() {
        let error = parse_incoming(&[0x30, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]).unwrap_err();
        assert!(matches!(error, ProtocolError::MalformedReply(_)), "{error}");
    }

    /// Credentials are flagged independently, so a broker that wants none gets a
    /// CONNECT that says none — not one carrying two empty strings, which some
    /// brokers refuse and others read as an empty username.
    #[test]
    fn a_connect_without_credentials_sets_neither_flag() {
        let packet = connect_packet(&ConnectOptions {
            client_id: "anon",
            username: None,
            password: None,
            keepalive_seconds: 30,
            clean_session: true,
        })
        .expect("every string fits its length prefix");
        assert_eq!(packet[9], 0x02, "clean session only");
        assert_eq!(&packet[10..12], &30u16.to_be_bytes());
        // Client id and nothing after it.
        assert_eq!(&packet[12..], b"\x00\x04anon");
    }

    /// A username with no password is legal in 3.1.1 and is what a token-style
    /// broker takes.
    #[test]
    fn a_username_without_a_password_sets_only_its_own_flag() {
        let packet = connect_packet(&ConnectOptions {
            client_id: "c",
            username: Some("u"),
            password: None,
            keepalive_seconds: KEEPALIVE_SECONDS,
            clean_session: false,
        })
        .expect("every string fits its length prefix");
        assert_eq!(packet[9], 0x80, "username flag, no clean session");
    }

    /// MQTT-3.1.2-22 forbids the password flag without the username flag;
    /// this built one (flags 0x42) and the broker hung up with no CONNACK.
    #[test]
    fn a_password_without_a_username_is_refused_by_name() {
        let error = connect_packet(&ConnectOptions {
            client_id: "c",
            username: None,
            password: Some("p"),
            keepalive_seconds: KEEPALIVE_SECONDS,
            clean_session: true,
        })
        .expect_err("a password alone is not a legal CONNECT");
        assert!(
            matches!(&error, ProtocolError::ParameterMissing(n) if n.starts_with("username")),
            "{error}"
        );
    }

    /// An MQTT string is prefixed with a TWO-byte length, so 65535 bytes is
    /// the whole of what the format can say. Written as `len as u16` the count
    /// wrapped: a 65536-byte topic went out as a length of 0 followed by
    /// 65536 bytes, and the broker lost the stream's framing from there on
    /// with nothing anywhere able to say why.
    #[test]
    fn a_string_past_the_two_byte_length_is_refused_not_wrapped() {
        let long = "t".repeat(u16::MAX as usize + 1);

        let error = publish_packet(&long, b"x").expect_err("no encoding exists for this topic");
        assert!(
            matches!(&error, ProtocolError::ParameterInvalid { name, .. } if name == "topic"),
            "{error}"
        );
        // The reason reaches the UI; a joined source line once left a run of
        // indentation spaces in the middle of it.
        assert!(!error.to_string().contains("  "), "{error:?}");

        let error =
            subscribe_packet(&long, 1).expect_err("no encoding exists for this topic filter");
        assert!(
            matches!(&error, ProtocolError::ParameterInvalid { name, .. } if name == "topic filter"),
            "{error}"
        );

        for (label, options) in [
            (
                "client id",
                ConnectOptions::with_credentials(&long, "u", "p"),
            ),
            (
                "username",
                ConnectOptions::with_credentials("c", &long, "p"),
            ),
            (
                "password",
                ConnectOptions::with_credentials("c", "u", &long),
            ),
        ] {
            let error = connect_packet(&options).expect_err("no encoding exists for this string");
            assert!(
                matches!(&error, ProtocolError::ParameterInvalid { name, .. } if name == label),
                "{label}: {error}"
            );
        }
    }

    /// And the boundary itself still encodes: exactly 65535 bytes is a legal
    /// MQTT string, so the refusal must not be an off-by-one that rejects it.
    #[test]
    fn a_string_of_exactly_sixty_five_thousand_five_hundred_and_thirty_five_bytes_encodes() {
        let topic = "t".repeat(u16::MAX as usize);
        let raw = publish_packet(&topic, b"").expect("65535 bytes is a legal MQTT string");
        let (packets, consumed) = parse_incoming(&raw).unwrap();
        assert_eq!(consumed, raw.len());
        assert_eq!(
            packets[0],
            Incoming::Publish {
                topic,
                payload: Vec::new(),
            }
        );
    }
}

#[cfg(test)]
mod command_tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    /// A Hisense-shaped spec: topics carrying a client id the app chose, one
    /// bare-string payload, one JSON payload, one poke with no payload.
    const TV: &str = r#"
device:
  name: "Test TV"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "media_player"
  transport: "mqtt"
commands:
  press_power:
    description: "Power toggle."
    transport: "mqtt"
    path: "/remoteapp/tv/remote_service/{client_id}/actions/sendkey"
    parameters:
      client_id:
        type: "string"
        required: true
        source: "credential:mqtt_client_id"
    body: "KEY_POWER"
  change_source:
    description: "Switch input."
    transport: "mqtt"
    path: "/remoteapp/tv/ui_service/{client_id}/actions/changesource"
    parameters:
      client_id:
        type: "string"
        required: true
        source: "credential:mqtt_client_id"
      sourceid:
        type: "string"
        required: true
    arguments:
      sourceid: "{sourceid}"
  get_state:
    description: "Ask the set to republish its state."
    transport: "mqtt"
    path: "/remoteapp/tv/ui_service/{client_id}/actions/gettvstate"
    parameters:
      client_id:
        type: "string"
        required: true
        source: "credential:mqtt_client_id"
  set_volume:
    description: "Absolute volume; the payload is the bare decimal level."
    transport: "mqtt"
    path: "/remoteapp/tv/platform_service/{client_id}/actions/changevolume"
    parameters:
      client_id:
        type: "string"
        required: true
        source: "credential:mqtt_client_id"
      volume:
        type: "integer"
        required: true
        min: 0
        max: 100
    body: "{volume}"
"#;

    fn values(pairs: &[(&str, &str)]) -> BTreeMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    fn spec() -> DeviceSpec {
        parse_device_spec(TV).expect("fixture parses")
    }

    #[test]
    fn a_literal_body_publishes_verbatim_on_the_filled_topic() {
        let request = render_request(&spec(), "press_power", &values(&[("client_id", "phone1")]))
            .expect("renders");
        assert_eq!(
            request.topic,
            "/remoteapp/tv/remote_service/phone1/actions/sendkey"
        );
        // Not JSON, not quoted, not escaped — the payload IS the key name.
        assert_eq!(request.payload, "KEY_POWER");
    }

    #[test]
    fn arguments_build_a_json_payload_the_way_they_do_over_http() {
        let request = render_request(
            &spec(),
            "change_source",
            &values(&[("client_id", "phone1"), ("sourceid", "3")]),
        )
        .expect("renders");
        assert_eq!(request.payload, r#"{"sourceid":"3"}"#);
    }

    #[test]
    fn a_command_with_neither_payload_shape_publishes_nothing() {
        // A poke: the topic is the whole message.
        let request =
            render_request(&spec(), "get_state", &values(&[("client_id", "p")])).expect("renders");
        assert_eq!(
            request.topic,
            "/remoteapp/tv/ui_service/p/actions/gettvstate"
        );
        assert!(request.payload.is_empty());
    }

    /// The injection case. A client id is generated by the app or read off a
    /// device announcement, so it is not the spec author's string, and MQTT
    /// has no quoting: a value carrying `/`, `+` or `#` would rewrite the
    /// topic rather than fill a level of it.
    #[test]
    fn a_topic_separator_or_wildcard_in_a_value_is_refused() {
        for hostile in ["a/../b", "phone+1", "#"] {
            let error = render_request(&spec(), "press_power", &values(&[("client_id", hostile)]))
                .expect_err("a topic-rewriting value must be refused");
            // The value WAS supplied, so "missing" would send whoever reads
            // the error looking for a credential that is already stored.
            assert!(
                matches!(
                    &error,
                    ProtocolError::ParameterValueInvalid { name, value, .. }
                        if name == "press_power.client_id" && value == hostile
                ),
                "{hostile:?} gave {error}"
            );
        }
        // An ordinary id with the characters MQTT does not reserve is fine.
        assert!(render_request(
            &spec(),
            "press_power",
            &values(&[("client_id", "56:b8:88:4e$his$256DBF")])
        )
        .is_ok());
    }

    /// Hisense's `set_volume` declares `volume` as an `integer` and publishes
    /// the bare decimal as its whole payload. A `body:` placeholder used to go
    /// out verbatim — the one payload shape in the crate that skipped the
    /// declared-type check every other one applies — so a value picked up from
    /// a device reply or a stored credential reached the set unexamined.
    #[test]
    fn a_body_placeholder_is_validated_against_its_declared_type() {
        let request = render_request(
            &spec(),
            "set_volume",
            &values(&[("client_id", "phone1"), ("volume", "50")]),
        )
        .expect("renders");
        assert_eq!(
            request.topic,
            "/remoteapp/tv/platform_service/phone1/actions/changevolume"
        );
        // Bare, unquoted: the payload is not JSON, and "50" is a different
        // payload from 50.
        assert_eq!(request.payload, "50");

        let error = render_request(
            &spec(),
            "set_volume",
            &values(&[("client_id", "phone1"), ("volume", "KEY_POWER")]),
        )
        .expect_err("a non-numeric volume must not reach the set");
        assert!(
            matches!(&error, ProtocolError::ParameterInvalid { name, .. } if name == "volume"),
            "{error}"
        );
    }

    /// `volume` declares `min: 0, max: 100`. The BLE codec has always refused
    /// a value outside a parameter's declared bounds; the network renderers
    /// checked only the type's width, so 500 went out to the TV as-is.
    #[test]
    fn a_body_placeholder_outside_its_declared_bounds_is_refused() {
        for (raw, value) in [("500", 500.0), ("-1", -1.0), ("101", 101.0)] {
            let error = render_request(
                &spec(),
                "set_volume",
                &values(&[("client_id", "phone1"), ("volume", raw)]),
            )
            .expect_err("an out-of-range volume must not reach the set");
            assert!(
                matches!(
                    &error,
                    ProtocolError::ParameterOutOfRange { name, value: v, min, max }
                        if name == "volume" && *v == value && *min == 0.0 && *max == 100.0
                ),
                "{raw}: {error}"
            );
        }
        for edge in ["0", "100"] {
            let request = render_request(
                &spec(),
                "set_volume",
                &values(&[("client_id", "phone1"), ("volume", edge)]),
            )
            .expect("the declared bounds are inclusive");
            assert_eq!(request.payload, edge);
        }
    }

    /// A `string` parameter still goes out verbatim: a bare-string payload has
    /// no syntax to inject into, and escaping `KEY_POWER` would corrupt a value
    /// carrying a quote rather than protect it.
    #[test]
    fn a_string_body_placeholder_is_still_verbatim() {
        let yaml = TV.replace(
            r#"      volume:
        type: "integer"
        required: true
        min: 0
        max: 100"#,
            r#"      volume:
        type: "string"
        required: true"#,
        );
        let spec = parse_device_spec(&yaml).expect("fixture parses");
        let request = render_request(
            &spec,
            "set_volume",
            &values(&[("client_id", "p"), ("volume", r#"a"b\c"#)]),
        )
        .expect("renders");
        assert_eq!(request.payload, r#"a"b\c"#);
    }

    /// The Sengled shape: a JSON ARRAY written as a literal `body`, because
    /// `arguments` can only build an object. Its `mac` is a stored credential
    /// — whatever the bulb's provisioning reply said — and a `string` value
    /// went into the template verbatim, so one carrying a quote closed the
    /// `"dn"` string and wrote members of its own choosing into the command.
    #[test]
    fn a_string_value_in_a_json_body_is_escaped_not_pasted() {
        const BULB: &str = r#"
device:
  name: "Test Bulb"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "light"
  transport: "mqtt"
commands:
  turn_on:
    description: "A JSON array body."
    transport: "mqtt"
    path: "wifielement/{mac}/update"
    body: '[{"dn":"{mac}","type":"switch","value":"1","time":{time}}]'
    parameters:
      mac:
        type: "string"
        source: "credential:mac"
      time:
        type: "integer"
        required: true
  set_name:
    description: "A JSON object body, padded."
    transport: "mqtt"
    path: "wifielement/name"
    body: '  {"name":"{label}"}'
    parameters:
      label:
        type: "string"
        required: true
"#;
        let spec = parse_device_spec(BULB).expect("fixture parses");
        let hostile = r#"AA","type":"reset","value":"1","x":""#;
        let request = render_request(
            &spec,
            "turn_on",
            &values(&[("mac", hostile), ("time", "1700000000000")]),
        )
        .expect("renders");
        let parsed: serde_json::Value =
            serde_json::from_str(&request.payload).expect("the payload is still JSON");
        let member = &parsed[0];
        assert_eq!(member["dn"], hostile, "{}", request.payload);
        assert_eq!(member["type"], "switch", "{}", request.payload);
        assert_eq!(
            member.as_object().map(|m| m.len()),
            Some(4),
            "no member may be added: {}",
            request.payload
        );

        let request =
            render_request(&spec, "set_name", &values(&[("label", r#"a"b\c"#)])).expect("renders");
        assert_eq!(request.payload, r#"  {"name":"a\"b\\c"}"#);

        // An ordinary MAC is untouched by the escaping.
        let request = render_request(
            &spec,
            "turn_on",
            &values(&[("mac", "B0:CE:18:00:00:01"), ("time", "5")]),
        )
        .expect("renders");
        assert_eq!(
            request.payload,
            r#"[{"dn":"B0:CE:18:00:00:01","type":"switch","value":"1","time":5}]"#
        );
    }

    /// A topic placeholder the command never declared as a parameter would be
    /// left standing, and a publish to a topic containing a literal
    /// `{client_id}` succeeds while nothing happens — the worst kind of
    /// failure. Refused, naming what the spec forgot.
    #[test]
    fn an_undeclared_topic_placeholder_is_refused_not_published_literally() {
        let yaml = TV.replace(
            r#"    parameters:
      client_id:
        type: "string"
        required: true
        source: "credential:mqtt_client_id"
    body: "KEY_POWER"#,
            r#"    body: "KEY_POWER"#,
        );
        let spec = parse_device_spec(&yaml).expect("fixture parses");
        let error = render_request(&spec, "press_power", &values(&[("client_id", "phone1")]))
            .expect_err("an undeclared placeholder must not reach the wire");
        let message = error.to_string();
        assert!(message.contains("client_id"), "{message}");
    }

    #[test]
    fn a_missing_value_fails_rather_than_publishing_a_blank_topic_level() {
        let error =
            render_request(&spec(), "press_power", &BTreeMap::new()).expect_err("no client id");
        assert!(
            matches!(error, ProtocolError::ParameterMissing(_)),
            "{error}"
        );
    }

    #[test]
    fn a_command_on_another_transport_is_refused() {
        let yaml = TV.replace(
            r#"    transport: "mqtt"
    path: "/remoteapp/tv/remote_service"#,
            r#"    transport: "http"
    path: "/remoteapp/tv/remote_service"#,
        );
        let spec = parse_device_spec(&yaml).expect("fixture parses");
        let error = render_request(&spec, "press_power", &values(&[("client_id", "p")]))
            .expect_err("an http command must not render as mqtt");
        assert!(
            matches!(error, ProtocolError::UnsupportedCommandEncoding(_)),
            "{error}"
        );
    }
}

#[cfg(test)]
mod substitution_tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    /// Two parameters, one of whose values names the other. The obvious
    /// replace-per-parameter loop would substitute `secret`'s value into the
    /// topic where `id` went; a single pass cannot.
    const TWO_PARAMS: &str = r#"
device:
  name: "Test"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "sensor"
  transport: "mqtt"
commands:
  poke:
    description: "Poke."
    transport: "mqtt"
    path: "tv/{id}/go"
    parameters:
      id:
        type: "string"
        required: true
      secret:
        type: "string"
        required: true
    body: "{id}|{secret}"
"#;

    #[test]
    fn a_value_naming_another_parameter_is_not_expanded_again() {
        let spec = parse_device_spec(TWO_PARAMS).expect("fixture parses");
        let values = BTreeMap::from([
            ("id".to_string(), "{secret}".to_string()),
            ("secret".to_string(), "hunter2".to_string()),
        ]);
        // The topic refuses it — `{` is not a topic separator, so what stops
        // it is the single pass, not the wildcard check.
        let request = render_request(&spec, "poke", &values).expect("renders");
        assert_eq!(request.topic, "tv/{secret}/go");
        assert_eq!(request.payload, "{secret}|hunter2");
        assert!(
            !request.topic.contains("hunter2") && !request.payload.starts_with("hunter2"),
            "one parameter's value must not pull in another's: {request:?}"
        );
    }

    /// A JSON payload written as a `body` template keeps its braces: they are
    /// object syntax, not placeholders the command forgot to declare.
    #[test]
    fn a_json_body_keeps_the_braces_that_are_not_placeholders() {
        let yaml = TWO_PARAMS.replace(
            r#"    body: "{id}|{secret}""#,
            r#"    body: '{"on": true, "id": "{id}", "extra": {}}'"#,
        );
        let spec = parse_device_spec(&yaml).expect("fixture parses");
        let values = BTreeMap::from([
            ("id".to_string(), "abc".to_string()),
            ("secret".to_string(), "x".to_string()),
        ]);
        let request = render_request(&spec, "poke", &values).expect("renders");
        assert_eq!(request.payload, r#"{"on": true, "id": "abc", "extra": {}}"#);
    }

    /// A body that OPENS with a brace is not therefore JSON: `{id}|{secret}`
    /// opens with a placeholder, and is the bare-string payload it looks like.
    /// Escaping it as though it were JSON would corrupt a value carrying a
    /// quote rather than protect anything.
    #[test]
    fn a_bare_body_that_opens_with_a_placeholder_stays_verbatim() {
        let spec = parse_device_spec(TWO_PARAMS).expect("fixture parses");
        let values = BTreeMap::from([
            ("id".to_string(), r#"a"b"#.to_string()),
            ("secret".to_string(), r#"c\d"#.to_string()),
        ]);
        let request = render_request(&spec, "poke", &values).expect("renders");
        assert_eq!(request.payload, r#"a"b|c\d"#);
    }

    /// An unclosed brace is the author's literal, the same reading the HTTP
    /// path takes — not a parse failure and not a silent truncation.
    #[test]
    fn an_unclosed_brace_is_emitted_as_written() {
        let yaml = TWO_PARAMS.replace(
            r#"    body: "{id}|{secret}""#,
            r#"    body: "set {id} to {unfinished""#,
        );
        let spec = parse_device_spec(&yaml).expect("fixture parses");
        let values = BTreeMap::from([
            ("id".to_string(), "abc".to_string()),
            ("secret".to_string(), "x".to_string()),
        ]);
        let request = render_request(&spec, "poke", &values).expect("renders");
        assert_eq!(request.payload, "set abc to {unfinished");
    }
}
