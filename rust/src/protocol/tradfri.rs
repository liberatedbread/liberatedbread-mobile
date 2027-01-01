// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! The IKEA TRÅDFRI gateway (`ikea-tradfri-gateway.yaml`,
//! `protocol_details.tradfri_coap`): numbered CoAP resources carrying JSON,
//! inside a DTLS session keyed with an identity the gateway enrolled.
//!
//! [`GatewaySession`] is one such session with one request in flight at a
//! time. The socket and the waiting are the caller's.

use std::collections::BTreeMap;
use std::time::{Duration, Instant};

use serde_json::Value;

use super::coap::{self, CoapOption, Message, MessageType};
use super::dtls_psk::{PskSession, Step};
use crate::error::ProtocolError;
use crate::spec::types::{DeviceSpec, SpecCommand, SpecCommandParameter};

/// The handler name a spec gets when it declares this protocol, and the
/// transport its actions carry from then on.
pub const HANDLER_NAME: &str = "tradfri_coap";

/// `identification.default_port`.
pub const PORT: u16 = 5684;

/// The identity the label's security code opens a session for.
pub const BOOTSTRAP_IDENTITY: &str = "Client_identity";
/// Characters in that code.
pub const SECURITY_CODE_LEN: usize = 16;

const TRANSPORT: &str = "coap";
const DEVICES_PATH: &str = "/15001";
const GROUPS_PATH: &str = "/15004";
const SCENES_PATH: &str = "/15005";
const ENROL_PATH: &str = "/15011/9063";
const GATEWAY_PATH: &str = "/15011/15012";
const REBOOT_PATH: &str = "/15011/9030";

// ── The spec's side ─────────────────────────────────────────────────────────

/// Adopt a spec that describes this protocol and names no handler.
pub fn bind_handler(spec: &mut DeviceSpec) {
    let describes = spec
        .extensions
        .get("protocol_details")
        .and_then(|details| details.get(HANDLER_NAME))
        .is_some();
    if describes && spec.protocol_handler.is_none() {
        spec.protocol_handler = Some(HANDLER_NAME.to_string());
    }
}

/// Whether a command is a write to one device or group, the only kind a
/// control sends. The gateway's own resources (reboot, reset, enrolment) are
/// not under these paths.
pub fn is_control_command(command: &SpecCommand) -> bool {
    let one_of =
        |root: &str| command.path.as_deref().and_then(|p| p.strip_prefix(root)) == Some("/{id}");
    command.transport.as_deref() == Some(TRANSPORT)
        && command.method.as_deref() == Some("PUT")
        && command.body.is_some()
        && !command.advanced
        && (one_of(DEVICES_PATH) || one_of(GROUPS_PATH))
}

/// One request, ready for [`GatewaySession::request`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Request {
    pub code: u8,
    pub path: String,
    pub body: String,
}

/// Render one of the spec's writes to one device or group. A parameter that
/// declares `scale`/`value_offset` takes its decoded value (a blind's percent
/// open) and sends the raw one.
pub fn render_control(
    spec: &DeviceSpec,
    command_name: &str,
    id: u32,
    values: &BTreeMap<String, String>,
) -> Result<Request, ProtocolError> {
    let unsupported = |what: String| Err(ProtocolError::UnsupportedCommandEncoding(what));
    super::require_handler(spec, HANDLER_NAME)?;
    let command = super::top_level_command(spec, command_name)?;
    if !is_control_command(command) {
        return unsupported(format!("{command_name} is not a device write"));
    }
    let mut values = values.clone();
    values.insert("id".to_string(), id.to_string());
    let render = |template| fill(command, command_name, template, &values);
    let body = render(command.body.as_deref().unwrap_or_default())?;
    // The template is the spec's; a body that is not an object is not sent.
    if !serde_json::from_str::<Value>(&body).is_ok_and(|v| v.is_object()) {
        return unsupported(format!("{command_name} renders no JSON object"));
    }
    Ok(Request {
        code: coap::code::PUT,
        path: render(command.path.as_deref().unwrap_or_default())?,
        body,
    })
}

/// Render one of the two things the gateway itself may be asked to do: open
/// for new remotes and sensors, or restart. By path and body, so that a reset
/// or an enrolment is refused whatever its command is called.
pub fn render_gateway_action(
    spec: &DeviceSpec,
    command_name: &str,
    values: &BTreeMap<String, String>,
) -> Result<Request, ProtocolError> {
    let refused = || {
        Err(ProtocolError::UnsupportedCommandEncoding(format!(
            "{command_name} is not a gateway action"
        )))
    };
    super::require_handler(spec, HANDLER_NAME)?;
    let command = super::top_level_command(spec, command_name)?;
    if command.transport.as_deref() != Some(TRANSPORT) || command.advanced {
        return refused();
    }
    let path = command.path.as_deref().unwrap_or_default();
    let (code, body) = match (command.method.as_deref(), path, command.body.as_deref()) {
        (Some("PUT"), GATEWAY_PATH, Some(template)) => {
            let body = fill(command, command_name, template, values)?;
            let only_opens = serde_json::from_str::<Value>(&body).is_ok_and(|v| {
                v.as_object()
                    .is_some_and(|o| o.len() == 1 && o.contains_key("9061"))
            });
            if !only_opens {
                return refused();
            }
            (coap::code::PUT, body)
        }
        (Some("POST"), REBOOT_PATH, None) => (coap::code::POST, String::new()),
        _ => return refused(),
    };
    Ok(Request {
        code,
        path: path.to_string(),
        body,
    })
}

fn fill(
    command: &SpecCommand,
    command_name: &str,
    template: &str,
    values: &BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    super::walk_placeholders(template, |name| {
        let Some(parameter) = command.parameters.get(name) else {
            return Ok(None);
        };
        let value = super::resolve_parameter(command, command_name, name, values)?;
        let raw = to_raw(parameter, name, &value)?;
        super::http::typed_json(Some(parameter), name, &raw).map(|v| Some(v.to_string()))
    })
}

fn to_raw(
    parameter: &SpecCommandParameter,
    name: &str,
    value: &str,
) -> Result<String, ProtocolError> {
    let number = |key: &str| parameter.extensions.get(key).and_then(|v| v.as_f64());
    let (scale, offset) = (number("scale"), number("value_offset"));
    if scale.is_none() && offset.is_none() {
        return Ok(value.to_string());
    }
    let decoded = value.trim().parse::<f64>().ok().filter(|v| v.is_finite());
    let raw = decoded.map(|v| (v - offset.unwrap_or(0.0)) / scale.unwrap_or(1.0));
    match raw.filter(|v| v.is_finite()) {
        // Adding zero turns a negative zero into a plain one.
        Some(raw) => Ok((raw.round() + 0.0).to_string()),
        None => Err(ProtocolError::ParameterValueInvalid {
            name: name.to_string(),
            value: value.to_string(),
            reason: "not a number".to_string(),
        }),
    }
}

/// GET one path.
fn get(path: String) -> Request {
    Request {
        code: coap::code::GET,
        path,
        body: String::new(),
    }
}

/// Ask for the ids of every device, or of every group.
pub fn list(groups: bool) -> Request {
    get(if groups { GROUPS_PATH } else { DEVICES_PATH }.to_string())
}

/// Ask for one device or group.
pub fn read(groups: bool, id: u32) -> Request {
    let root = if groups { GROUPS_PATH } else { DEVICES_PATH };
    get(format!("{root}/{id}"))
}

/// Ask for the ids of a group's scenes.
pub fn list_scenes(group_id: u32) -> Request {
    get(format!("{SCENES_PATH}/{group_id}"))
}

/// Ask for one scene.
pub fn read_scene(group_id: u32, scene_id: u32) -> Request {
    get(format!("{SCENES_PATH}/{group_id}/{scene_id}"))
}

// ── Enrolment ───────────────────────────────────────────────────────────────

/// A fresh identity for this install: 32 random hex digits.
pub fn new_identity() -> Result<String, ProtocolError> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes)
        .map_err(|_| ProtocolError::UnsupportedCommandEncoding("no randomness".to_string()))?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

/// The enrolment, sent inside a session opened with the security code.
pub fn enrol(identity: &str) -> Request {
    Request {
        code: coap::code::POST,
        path: ENROL_PATH.to_string(),
        body: serde_json::json!({ "9090": identity }).to_string(),
    }
}

/// The key the gateway issued.
pub fn read_enrolment(payload: &[u8]) -> Result<String, ProtocolError> {
    // Never quote the payload: it is the credential.
    object(payload)
        .ok()
        .and_then(|reply| reply["9091"].as_str().map(str::to_string))
        .filter(|key| !key.is_empty())
        .ok_or_else(|| malformed("the enrolment reply carries no key"))
}

// ── Replies ─────────────────────────────────────────────────────────────────

fn malformed(what: &str) -> ProtocolError {
    ProtocolError::InvalidStateReply(what.to_string())
}

fn object(payload: &[u8]) -> Result<Value, ProtocolError> {
    serde_json::from_slice::<Value>(payload)
        .ok()
        .filter(Value::is_object)
        .ok_or_else(|| malformed("the gateway's reply is not a JSON object"))
}

/// More accessories than the gateway is sold for, by a wide margin.
const MAX_IDS: usize = 400;

/// The ids a list answers with.
pub fn read_ids(payload: &[u8]) -> Result<Vec<u32>, ProtocolError> {
    let list: Vec<Value> = serde_json::from_slice(payload)
        .map_err(|_| malformed("the gateway's list is not a JSON array"))?;
    if list.len() > MAX_IDS {
        return Err(malformed("the gateway's list is longer than it can be"));
    }
    list.iter()
        .map(|id| id.as_u64().and_then(|id| u32::try_from(id).ok()))
        .collect::<Option<_>>()
        .ok_or_else(|| malformed("the gateway's list holds something that is no id"))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ItemKind {
    Light,
    Outlet,
    Blind,
    Group,
    /// A remote, a sensor, a repeater, or something this has no control for.
    Other,
}

/// One device or group as the gateway describes it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Item {
    pub id: u32,
    pub name: String,
    pub kind: ItemKind,
    /// The gateway's own word. A bulb switched off at the wall keeps its last
    /// state and is not reachable.
    pub reachable: bool,
    pub on: Option<bool>,
    /// 0-254.
    pub brightness: Option<u32>,
    /// Present only on a light that has a colour temperature to set.
    pub mireds: Option<u32>,
    /// Whether the light takes a colour. Told by its hue or saturation: a
    /// white-spectrum bulb reports an x and y as well.
    pub has_colour: bool,
    /// A blind's position, turned round from the wire's percent closed.
    pub percent_open: Option<u32>,
    pub battery_percent: Option<u32>,
    /// The scene a group was last given.
    pub current_scene: Option<u32>,
    pub model: String,
}

fn text(value: &Value) -> String {
    let raw = value.as_str().unwrap_or_default();
    raw.chars().filter(|c| !c.is_control()).take(80).collect()
}

/// A scene's name, or `None` for one that has none.
pub fn read_scene_name(payload: &[u8]) -> Result<Option<String>, ProtocolError> {
    let name = text(&object(payload)?["9001"]);
    Ok(Some(name).filter(|name| !name.trim().is_empty()))
}

/// A number within `0..=max`, written as an integer, a float or a boolean.
fn number(value: &Value, max: u32) -> Option<u32> {
    let raw = match value {
        Value::Bool(on) => f64::from(u8::from(*on)),
        other => other.as_f64()?,
    };
    (0.0..=f64::from(max))
        .contains(&raw)
        .then(|| raw.round() as u32)
}

/// Read a device or group object. `id` is the one that was asked for.
pub fn read_item(payload: &[u8], id: u32, group: bool) -> Result<Item, ProtocolError> {
    let reply = object(payload)?;
    let (kind, state) = if group {
        (ItemKind::Group, &reply)
    } else {
        [
            ("3311", ItemKind::Light),
            ("3312", ItemKind::Outlet),
            ("15015", ItemKind::Blind),
        ]
        .into_iter()
        .find_map(|(key, kind)| Some((kind, reply.get(key)?.get(0)?)))
        .unwrap_or((ItemKind::Other, &Value::Null))
    };
    let name = text(&reply["9001"]);
    Ok(Item {
        id,
        name: if name.is_empty() {
            id.to_string()
        } else {
            name
        },
        kind,
        // A group carries no 9019.
        reachable: group || number(&reply["9019"], 1) == Some(1),
        on: number(&state["5850"], 1).map(|on| on == 1),
        brightness: number(&state["5851"], 254),
        mireds: number(&state["5711"], 1_000).filter(|m| *m > 0 && !group),
        has_colour: kind == ItemKind::Light
            && ["5707", "5708"].iter().any(|key| state.get(key).is_some()),
        percent_open: number(&state["5536"], 100).map(|closed| 100 - closed),
        battery_percent: number(&reply["3"]["9"], 100),
        current_scene: reply["9039"]
            .as_u64()
            .and_then(|id| u32::try_from(id).ok())
            .filter(|_| group),
        model: text(&reply["3"]["1"]),
    })
}

// ── The session ─────────────────────────────────────────────────────────────

/// RFC 7252 section 4.8: the first retransmission, and how many.
const ACK_TIMEOUT: Duration = Duration::from_millis(2_500);
const MAX_RETRANSMIT: u32 = 3;

/// The longest reply put together from blocks.
const MAX_REPLY: usize = 64 * 1024;

struct Exchange {
    request: Request,
    token: [u8; 4],
    message_id: u16,
    /// The encoded message, for sending again.
    message: Vec<u8>,
    /// No more retransmissions: the gateway has it.
    acknowledged: bool,
    tries: u32,
    retry_at: Instant,
    collected: Vec<u8>,
}

/// The answer to the request in flight.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Reply {
    pub code: u8,
    pub payload: Vec<u8>,
}

/// What the caller does next.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GatewayStep {
    pub datagrams: Vec<Vec<u8>>,
    pub connected: bool,
    pub closed: bool,
    pub failure: Option<String>,
    pub wake_after_ms: u32,
    pub reply: Option<Reply>,
}

/// One DTLS session with the gateway.
pub struct GatewaySession {
    dtls: PskSession,
    next_message_id: u16,
    exchange: Option<Exchange>,
}

impl GatewaySession {
    pub fn new(identity: &str, key: &str) -> Result<Self, ProtocolError> {
        let mut seed = [0u8; 2];
        getrandom::fill(&mut seed)
            .map_err(|_| ProtocolError::UnsupportedCommandEncoding("no randomness".to_string()))?;
        Ok(Self {
            dtls: PskSession::new(identity.as_bytes(), key.as_bytes())?,
            next_message_id: u16::from_be_bytes(seed),
            exchange: None,
        })
    }

    /// Time went by. The first call starts the handshake.
    pub fn tick(&mut self) -> GatewayStep {
        let step = self.dtls.tick();
        let mut out = self.absorb(step);
        let again = match &mut self.exchange {
            Some(exchange)
                if !exchange.acknowledged
                    && exchange.tries < MAX_RETRANSMIT
                    && Instant::now() >= exchange.retry_at =>
            {
                exchange.tries += 1;
                exchange.retry_at = Instant::now() + ACK_TIMEOUT * 2u32.pow(exchange.tries);
                Some(exchange.message.clone())
            }
            _ => None,
        };
        if let Some(message) = again {
            self.transmit(&message, &mut out);
        }
        self.finish(out)
    }

    pub fn receive(&mut self, datagram: &[u8]) -> GatewayStep {
        let step = self.dtls.receive(datagram);
        let out = self.absorb(step);
        self.finish(out)
    }

    /// Send a request. The one before it, if unanswered, is given up.
    pub fn request(&mut self, request: Request) -> Result<GatewayStep, ProtocolError> {
        if !self.dtls.is_connected() {
            return Err(ProtocolError::UnsupportedCommandEncoding(
                "the gateway session is not open".to_string(),
            ));
        }
        let mut out = GatewayStep::default();
        self.start(request, None, Vec::new(), &mut out)?;
        Ok(self.finish(out))
    }

    pub fn close(&mut self) -> GatewayStep {
        self.exchange = None;
        let step = self.dtls.close();
        let out = self.absorb(step);
        self.finish(out)
    }

    fn start(
        &mut self,
        request: Request,
        block: Option<u32>,
        collected: Vec<u8>,
        out: &mut GatewayStep,
    ) -> Result<(), ProtocolError> {
        let message_id = self.next_message_id;
        self.next_message_id = message_id.wrapping_add(1);
        let mut token = [0u8; 4];
        getrandom::fill(&mut token)
            .map_err(|_| ProtocolError::UnsupportedCommandEncoding("no randomness".to_string()))?;
        let mut options = coap::uri_path_options(&request.path);
        if let Some(block) = block {
            options.push(CoapOption {
                number: coap::option::BLOCK2,
                value: coap::uint_value(block),
            });
        }
        let message = coap::encode(&Message {
            message_type: MessageType::Confirmable,
            code: request.code,
            message_id,
            token: token.to_vec(),
            options,
            payload: request.body.clone().into_bytes(),
        })?;
        self.exchange = Some(Exchange {
            request,
            token,
            message_id,
            message: message.clone(),
            acknowledged: false,
            tries: 0,
            retry_at: Instant::now() + ACK_TIMEOUT,
            collected,
        });
        self.transmit(&message, out);
        Ok(())
    }

    fn transmit(&mut self, message: &[u8], out: &mut GatewayStep) {
        if let Ok(step) = self.dtls.send(message) {
            out.datagrams.extend(step.datagrams);
            if step.failure.is_some() {
                out.failure = step.failure;
            }
        }
    }

    fn absorb(&mut self, step: Step) -> GatewayStep {
        let mut out = GatewayStep {
            datagrams: step.datagrams,
            failure: step.failure,
            wake_after_ms: step.wake_after_ms,
            ..GatewayStep::default()
        };
        for record in step.received {
            self.take(&record, &mut out);
        }
        out
    }

    /// Read one CoAP message against the request in flight.
    fn take(&mut self, record: &[u8], out: &mut GatewayStep) {
        let Ok(message) = coap::decode(record) else {
            return;
        };
        let Some(exchange) = &mut self.exchange else {
            // A late copy of an answer already had. Told apart from a stray
            // observation it cannot be, and a Reset stops either.
            if let Some(owed) = coap::read_reply(record, &[]).owe {
                self.transmit(&owed, out);
            }
            return;
        };
        if message.message_id == exchange.message_id {
            match message.message_type {
                MessageType::Acknowledgement => exchange.acknowledged = true,
                MessageType::Reset => {
                    self.exchange = None;
                    out.reply = Some(Reply {
                        code: coap::code::EMPTY,
                        payload: Vec::new(),
                    });
                    return;
                }
                _ => {}
            }
        }
        let reply = coap::read_reply(record, &exchange.token);
        if let Some(owed) = &reply.owe {
            let owed = owed.clone();
            self.transmit(&owed, out);
        }
        if !reply.answers_request {
            return;
        }
        let Some(mut exchange) = self.exchange.take() else {
            return;
        };
        exchange.collected.extend_from_slice(&reply.payload);
        // RFC 7959: `num << 4 | more << 3 | size exponent`.
        let more = message
            .uint_option(coap::option::BLOCK2)
            .filter(|block| block & 8 != 0);
        if let Some(block) = more {
            if exchange.collected.len() > MAX_REPLY {
                out.failure = Some("the gateway's reply is too long".to_string());
                return;
            }
            let Some(next) = (block >> 4)
                .checked_add(1)
                .and_then(|number| number.checked_mul(16))
                .map(|number| number | (block & 7))
            else {
                out.failure = Some("the gateway's reply has an invalid block number".to_string());
                return;
            };
            // The same request, asking for the next piece.
            if let Err(e) = self.start(exchange.request, Some(next), exchange.collected, out) {
                out.failure = Some(e.to_string());
            }
            return;
        }
        out.reply = Some(Reply {
            code: reply.code,
            payload: exchange.collected,
        });
    }

    fn finish(&self, mut out: GatewayStep) -> GatewayStep {
        out.connected = self.dtls.is_connected();
        out.closed = self.dtls.is_closed();
        if out.wake_after_ms == 0 {
            out.wake_after_ms = u32::MAX;
        }
        if let Some(exchange) = &self.exchange {
            if !exchange.acknowledged && exchange.tries < MAX_RETRANSMIT {
                let wait = exchange.retry_at.saturating_duration_since(Instant::now());
                let wait = u32::try_from(wait.as_millis()).unwrap_or(u32::MAX);
                out.wake_after_ms = out.wake_after_ms.min(wait);
            }
        }
        out.wake_after_ms = out.wake_after_ms.max(10);
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::dtls_psk::PskServer;

    // The spec's own example objects (`payload_formats`).
    const BULB: &str = r#"{"9001":"Hallway","9002":1600000000,"9003":65537,"9019":1,"5750":2,"3":{"0":"IKEA of Sweden","1":"TRADFRI bulb E27 WS opal 980lm","3":"2.3.095","6":1},"3311":[{"5850":1,"5851":203,"5706":"f1e0b5","5709":30138,"5710":26909,"5711":370,"9003":0}]}"#;
    const COLOUR_BULB: &str = r#"{"9001":"Lamp","9019":1,"5750":2,"3311":[{"5850":1,"5851":203,"5707":0,"5708":0,"5709":30138,"5710":26909,"9003":0}]}"#;
    const GROUP: &str = r#"{"9001":"Living room","9003":131073,"5850":1,"5851":254,"9018":{"15002":{"9003":[65537,65538]}}}"#;
    const BLIND: &str =
        r#"{"9001":"Blind","9019":1,"5750":7,"3":{"9":87},"15015":[{"5536":25.0}]}"#;

    #[test]
    fn objects_read_as_the_spec_documents_them() {
        let bulb = read_item(BULB.as_bytes(), 65537, false).unwrap();
        assert_eq!(bulb.kind, ItemKind::Light);
        assert_eq!((bulb.on, bulb.brightness), (Some(true), Some(203)));
        assert_eq!(bulb.mireds, Some(370));
        assert!(bulb.reachable && bulb.battery_percent.is_none());
        // An x and y alone is a white-spectrum bulb.
        assert!(!bulb.has_colour);
        let colour = read_item(COLOUR_BULB.as_bytes(), 1, false).unwrap();
        assert!(colour.has_colour && colour.mireds.is_none());
        let group = read_item(GROUP.as_bytes(), 131073, true).unwrap();
        assert_eq!((group.kind, group.brightness), (ItemKind::Group, Some(254)));
        let blind = read_item(BLIND.as_bytes(), 1, false).unwrap();
        // 25 % closed on the wire.
        assert_eq!(blind.percent_open, Some(75));
        assert_eq!(blind.battery_percent, Some(87));
        // A remote has nothing to control, and is not reachable by omission.
        let remote = read_item(br#"{"5750":0}"#, 5, false).unwrap();
        assert_eq!((remote.kind, remote.reachable), (ItemKind::Other, false));
        assert_eq!(remote.name, "5");
        for bad in ["", "[]", "{", "7"] {
            assert!(read_item(bad.as_bytes(), 1, false).is_err(), "{bad}");
        }
    }

    #[test]
    fn lists_and_enrolments_are_checked() {
        assert_eq!(read_ids(b"[65536,65537]").unwrap(), [65536, 65537]);
        for bad in ["{}", "[-1]", "[\"a\"]", "[1.5]"] {
            assert!(read_ids(bad.as_bytes()).is_err(), "{bad}");
        }
        assert_eq!(read_enrolment(br#"{"9091":"k","9029":"1"}"#).unwrap(), "k");
        let error = read_enrolment(br#"{"9092":"sekrit"}"#).unwrap_err();
        assert!(!error.to_string().contains("sekrit"));
        assert_eq!(enrol("abc").body, r#"{"9090":"abc"}"#);
        assert_eq!(new_identity().unwrap().len(), 32);
    }

    const SPEC: &str = r#"
device:
  name: "Gateway"
  manufacturer: "M"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "hub"
protocol_details:
  tradfri_coap:
    transport: "CoAP over DTLS"
commands:
  light_set_brightness:
    transport: "coap"
    method: "PUT"
    path: "/15001/{id}"
    body: '{"3311":[{"5851":{brightness}}]}'
    parameters:
      id: { type: "integer", source: "instance:id" }
      brightness: { type: "integer", required: true, min: 0, max: 254 }
  blind_set_position:
    transport: "coap"
    method: "PUT"
    path: "/15001/{id}"
    body: '{"15015":[{"5536":{position}}]}'
    parameters:
      id: { type: "integer", source: "instance:id" }
      position: { type: "integer", required: true, min: 0, max: 100, scale: -1, value_offset: 100 }
  factory_reset:
    transport: "coap"
    method: "POST"
    path: "/15011/9031"
  reboot_like:
    transport: "coap"
    method: "PUT"
    path: "/15011/15012"
    body: '{"9061":60}'
entities:
  - platform: "light"
    name: "Light"
    commands: { set_brightness: "light_set_brightness" }
  - platform: "button"
    name: "Reset"
    commands: { press: "factory_reset" }
"#;

    fn one(name: &str, value: &str) -> BTreeMap<String, String> {
        BTreeMap::from([(name.to_string(), value.to_string())])
    }

    #[test]
    fn writes_render_from_the_spec() {
        let spec = crate::spec::parser::parse_device_spec(SPEC).unwrap();
        assert_eq!(spec.protocol_handler.as_deref(), Some(HANDLER_NAME));
        let dim = render_control(
            &spec,
            "light_set_brightness",
            65537,
            &one("brightness", "127"),
        )
        .unwrap();
        assert_eq!(dim.code, coap::code::PUT);
        assert_eq!(dim.path, "/15001/65537");
        assert_eq!(dim.body, r#"{"3311":[{"5851":127}]}"#);
        // 75 % open sends 25 % closed, the spec's own example.
        for (open, closed) in [("75", 25), ("100", 0), ("0", 100)] {
            let sent =
                render_control(&spec, "blind_set_position", 1, &one("position", open)).unwrap();
            assert_eq!(sent.body, format!(r#"{{"15015":[{{"5536":{closed}}}]}}"#));
        }
        for (command, name, value) in [
            ("light_set_brightness", "brightness", "255"),
            ("light_set_brightness", "brightness", "1}],\"9\":[{"),
            ("blind_set_position", "position", "101"),
            ("blind_set_position", "position", "wide"),
            ("factory_reset", "id", "1"),
            ("reboot_like", "id", "1"),
        ] {
            assert!(
                render_control(&spec, command, 1, &one(name, value)).is_err(),
                "{command} {value}"
            );
        }
        let resolve = |i: usize| {
            crate::spec::bindings::resolve_network_actions(&spec, &spec.entities[i]).len()
        };
        assert_eq!((resolve(0), resolve(1)), (1, 0));
    }

    #[test]
    fn scenes_are_read_and_recalled() {
        assert_eq!(list_scenes(131073).path, "/15005/131073");
        assert_eq!(read_scene(131073, 196608).path, "/15005/131073/196608");
        let name = |payload: &[u8]| read_scene_name(payload);
        assert_eq!(
            name(br#"{"9001":"Relax"}"#).unwrap().as_deref(),
            Some("Relax")
        );
        assert_eq!(name(br#"{"9003":196608}"#).unwrap(), None);
        assert!(name(b"[]").is_err());
        let scene = |payload: &[u8], group| read_item(payload, 1, group).unwrap().current_scene;
        assert_eq!(scene(br#"{"9039":196608}"#, true), Some(196608));
        assert_eq!(scene(br#"{"9039":196608}"#, false), None);
        assert_eq!(scene(GROUP.as_bytes(), true), None);

        let spec = crate::spec::parser::parse_device_spec(ACTIONS).unwrap();
        let recall = render_control(&spec, "recall", 7, &one("scene_id", "196608")).unwrap();
        assert_eq!(recall.path, "/15004/7");
        assert_eq!(recall.body, r#"{"5850":1,"9039":196608}"#);
    }

    const ACTIONS: &str = r#"
device:
  name: "Gateway"
  manufacturer: "M"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "hub"
protocol_details:
  tradfri_coap:
    transport: "CoAP over DTLS"
commands:
  recall:
    transport: "coap"
    method: "PUT"
    path: "/15004/{id}"
    body: '{"5850":1,"9039":{scene_id}}'
    parameters:
      id: { type: "integer", source: "instance:id" }
      scene_id: { type: "integer", required: true }
  open:
    transport: "coap"
    method: "PUT"
    path: "/15011/15012"
    body: '{"9061":{seconds}}'
    parameters:
      seconds: { type: "integer", required: true, min: 0 }
  restart: { transport: "coap", method: "POST", path: "/15011/9030" }
  hidden_restart: { transport: "coap", method: "POST", path: "/15011/9030", advanced: true }
  reset: { transport: "coap", method: "POST", path: "/15011/9031" }
  enrol: { transport: "coap", method: "POST", path: "/15011/9063", body: '{"9090":"x"}' }
  other_setting: { transport: "coap", method: "PUT", path: "/15011/15012", body: '{"9023":"x"}' }
  open_and_more: { transport: "coap", method: "PUT", path: "/15011/15012", body: '{"9061":1,"9023":"x"}' }
  over_http: { transport: "http", method: "POST", path: "/15011/9030" }
"#;

    #[test]
    fn a_gateway_opens_or_restarts_and_nothing_else() {
        let spec = crate::spec::parser::parse_device_spec(ACTIONS).unwrap();
        let render = |name: &str| render_gateway_action(&spec, name, &one("seconds", "60"));
        let open = render("open").unwrap();
        assert_eq!(
            (open.code, open.path.as_str(), open.body.as_str()),
            (coap::code::PUT, "/15011/15012", r#"{"9061":60}"#)
        );
        let restart = render("restart").unwrap();
        assert_eq!(
            (restart.code, restart.path.as_str(), restart.body.as_str()),
            (coap::code::POST, "/15011/9030", "")
        );
        for name in [
            "hidden_restart",
            "reset",
            "enrol",
            "other_setting",
            "open_and_more",
            "over_http",
            "recall",
        ] {
            assert!(render(name).is_err(), "{name}");
        }
    }

    /// Drive the session against a server, whose answers `serve` makes, until
    /// a reply comes or nothing is left to say.
    fn run(
        session: &mut GatewaySession,
        server: &mut PskServer,
        first: GatewayStep,
        mut serve: impl FnMut(Message) -> Vec<Message>,
    ) -> Option<Reply> {
        let mut reply = first.reply;
        let mut pending = first.datagrams;
        while !pending.is_empty() {
            let datagram = pending.remove(0);
            let answers = server.receive(&datagram, |data| {
                serve(coap::decode(data).unwrap())
                    .iter()
                    .map(|m| coap::encode(m).unwrap())
                    .collect()
            });
            for answer in answers {
                let step = session.receive(&answer);
                pending.extend(step.datagrams);
                reply = reply.or(step.reply);
            }
        }
        reply
    }

    fn open() -> (GatewaySession, PskServer) {
        let mut session = GatewaySession::new("me", "a-key").unwrap();
        let mut server = PskServer::new(b"me", b"a-key").unwrap();
        assert!(session.request(list(false)).is_err());
        let first = session.tick();
        run(&mut session, &mut server, first, |_| Vec::new());
        assert!(session.dtls.is_connected());
        (session, server)
    }

    fn answer(to: &Message, kind: MessageType, code: u8, payload: &[u8]) -> Message {
        Message {
            message_type: kind,
            code,
            message_id: to.message_id,
            token: to.token.clone(),
            options: Vec::new(),
            payload: payload.to_vec(),
        }
    }

    #[test]
    fn a_reply_rides_the_acknowledgement_or_follows_it() {
        let (mut session, mut server) = open();
        let step = session.request(list(false)).unwrap();
        let reply = run(&mut session, &mut server, step, |m| {
            assert_eq!(m.message_type, MessageType::Confirmable);
            assert_eq!(m.option(coap::option::URI_PATH), Some(&b"15001"[..]));
            let mut other = answer(&m, MessageType::NonConfirmable, coap::code::CONTENT, b"no");
            other.token = vec![9; 4];
            vec![
                other,
                answer(
                    &m,
                    MessageType::Acknowledgement,
                    coap::code::CONTENT,
                    b"[1]",
                ),
            ]
        });
        assert_eq!(reply.unwrap().payload, b"[1]");

        let step = session.request(read(true, 7)).unwrap();
        let mut acked = false;
        let reply = run(&mut session, &mut server, step, |m| {
            if m.code == coap::code::EMPTY {
                acked = m.message_type == MessageType::Acknowledgement;
                return Vec::new();
            }
            let mut empty = answer(&m, MessageType::Acknowledgement, coap::code::EMPTY, b"");
            empty.token.clear();
            let mut late = answer(&m, MessageType::Confirmable, coap::code::CONTENT, b"{}");
            late.message_id = 77;
            vec![empty, late]
        });
        assert_eq!(reply.unwrap().payload, b"{}");
        assert!(acked, "the separate reply is acknowledged");
    }

    #[test]
    fn a_long_reply_is_asked_for_in_pieces() {
        let (mut session, mut server) = open();
        let step = session.request(list(true)).unwrap();
        let pieces = [&b"[1,2,"[..], b"3]"];
        let reply = run(&mut session, &mut server, step, |m| {
            let n = m.uint_option(coap::option::BLOCK2).unwrap_or(0) >> 4;
            let mut part = answer(
                &m,
                MessageType::Acknowledgement,
                coap::code::CONTENT,
                pieces[n as usize],
            );
            part.options.push(CoapOption {
                number: coap::option::BLOCK2,
                value: coap::uint_value(n << 4 | u32::from(n == 0) << 3 | 6),
            });
            vec![part]
        });
        assert_eq!(read_ids(&reply.unwrap().payload).unwrap(), [1, 2, 3]);
    }

    #[test]
    fn a_malformed_block_number_does_not_overflow() {
        let (mut session, mut server) = open();
        let step = session.request(list(true)).unwrap();
        let reply = run(&mut session, &mut server, step, |m| {
            let mut part = answer(
                &m,
                MessageType::Acknowledgement,
                coap::code::CONTENT,
                b"[1]",
            );
            part.options.push(CoapOption {
                number: coap::option::BLOCK2,
                value: coap::uint_value(u32::MAX),
            });
            vec![part]
        });
        assert!(reply.is_none());
        assert!(session.exchange.is_none());
    }

    #[test]
    fn an_unanswered_request_is_sent_again() {
        let (mut session, _server) = open();
        let step = session.request(list(false)).unwrap();
        assert!(step.wake_after_ms <= 2_500);
        assert!(session.tick().datagrams.is_empty());
        if let Some(exchange) = &mut session.exchange {
            exchange.retry_at = Instant::now();
        }
        assert_eq!(session.tick().datagrams.len(), 1);
        // The next wait is longer.
        assert!(session.tick().wake_after_ms > 2_500);
    }
}
