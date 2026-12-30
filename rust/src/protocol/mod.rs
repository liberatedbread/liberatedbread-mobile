// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

pub mod acinfinity;
pub mod android_tv;
pub mod anova_mini;
pub mod apple_acp;
pub mod bgh;
pub mod binary_discovery;
pub mod bisecur;
pub mod ble_session;
pub(crate) mod ble_stream;
pub mod brother_pt;
pub mod brother_ql;
pub mod casambi;
pub mod cat_printer;
pub mod cat_printer_mxw01;
pub mod cdbwsoft_ecb;
pub mod coap;
pub mod coolledx;
pub mod daniao;
pub mod daniao_store;
pub mod daniao_upload;
pub mod dispatch;
pub mod dither;
pub mod dohm;
pub mod dtls_psk;
pub mod enphase;
pub mod eufy_frame;
pub mod even_g1;
pub mod fichero_d11;
pub mod generic;
pub mod gmg;
pub mod health;
pub mod ht_w01;
pub mod http;
pub mod hunter_node;
pub mod ibbq;
pub mod idotmatrix;
pub mod iledcolor;
pub mod image_upload;
pub mod inmotion;
pub mod ipixel;
pub mod ipl;
pub mod ipp;
pub mod juicenet;
pub mod kasa;
pub mod keep_alive;
pub mod ledbadge_bitmap;
pub mod lifx;
pub mod limitlessled;
pub mod mattel_mpid;
pub mod modbus_sunspec;
pub mod mqtt;
pub mod niimbot;
pub mod orba_midi;
pub mod pax;
pub mod philips_air;
pub mod plain_lan;
pub mod plain_slip;
pub mod plain_tagged;
pub mod popled;
pub mod popled_udp;
pub mod pppp;
pub mod precaster_ldm;
pub mod profiles;
pub mod rabbit_air;
pub mod rabbit_air_ble;
pub mod radio;
pub mod raster_print;
pub mod readonly;
pub mod rfcomm;
pub mod roomba;
pub mod sdp;
pub mod seeblue;
pub mod senseme;
pub mod soap;
pub mod spotled;
pub mod static_ecb;
pub mod stored_upload;
mod text_command;
pub mod tradfri;
pub mod traits;
pub mod tuya;
pub mod tuya_control;
pub mod websocket;
pub mod wemo_setup;
pub mod wyze_mesh;
pub mod yeelight;
pub mod yummly;
pub mod yummly_xw3;

use crate::error::ProtocolError;
use crate::spec::types::{DeviceSpec, SpecCommand};

/// Stands in for a characteristic UUID when the lookup that failed was in the
/// spec's TOP-LEVEL `commands:` block rather than on a GATT characteristic.
///
/// [`ProtocolError::CommandNotFound`] was shaped for BLE, where every command
/// hangs off a characteristic and the UUID says which. The network transports
/// have no characteristic to name, so they name the block. One home for the
/// sentinel because the string is what a reader of the error message sees:
/// five copies is five chances for one of them to say something else.
pub const TOP_LEVEL_COMMANDS: &str = "commands";

/// Look one of the spec's top-level `commands:` up by name.
///
/// The five network transports each resolve a command this way before
/// rendering it, and each reports the same miss — a role bound to a command
/// the spec never declared, or a caller asking for one by a name that has
/// since changed.
pub fn top_level_command<'a>(
    spec: &'a DeviceSpec,
    command_name: &str,
) -> Result<&'a SpecCommand, ProtocolError> {
    // The network renderers all arrive here, so this is their one gate. An
    // inverter's power limit is a declared command with a template that a
    // renderer would fill in without complaint.
    readonly::refuse_generic_send(spec, command_name)?;
    spec.commands
        .get(command_name)
        .ok_or_else(|| ProtocolError::CommandNotFound {
            uuid: TOP_LEVEL_COMMANDS.to_string(),
            command: command_name.to_string(),
        })
}

/// Refuses a spec that does not name `handler`.
///
/// Every handler-owned network renderer opens with this, before it looks the
/// command up: the group runner and the FFI reach the renderers by name
/// without going through the resolver, so each has to decline a spec that is
/// not its own (see [`kasa::render_request`]). The error names what the spec
/// asked for instead.
pub(crate) fn require_handler(spec: &DeviceSpec, handler: &str) -> Result<(), ProtocolError> {
    if spec.protocol_handler.as_deref() != Some(handler) {
        return Err(ProtocolError::UnsupportedCommandEncoding(
            spec.protocol_handler.clone().unwrap_or_default(),
        ));
    }
    Ok(())
}

/// Refuses a command that does not explicitly name `transport`.
///
/// An absent `transport` means the spec's single declared one, which the
/// renderer asking cannot assume is its own — so only an explicit match
/// qualifies, and a command for another transport is never rendered as though
/// it were this one. SOAP is the deliberate exception (absent means SOAP) and
/// keeps its own check.
pub(crate) fn require_transport(
    command: &SpecCommand,
    transport: &str,
) -> Result<(), ProtocolError> {
    if command.transport.as_deref() != Some(transport) {
        return Err(ProtocolError::UnsupportedCommandEncoding(
            command.transport.clone().unwrap_or_default(),
        ));
    }
    Ok(())
}

/// A JSON reply as one entry per scalar leaf, keyed by its dotted path from
/// the root (`state.reported.batPct`) — which is how an entity's
/// `state_mapping.value` addresses a nested reply.
///
/// A boolean is rendered as 1/0 so the entity layer's `on_when: nonzero`
/// reads it the way it reads an integer relay state: Roomba's `bin.full` and
/// WiZ's `"state":true` are booleans their specs test as nonzero, and without
/// this they would never agree. A null is no value and is skipped.
///
/// `keep_arrays` is the one thing the callers differ on. With it an array is
/// kept whole as its JSON text under its own path; without it arrays are
/// dropped. Neither indexes into one: nothing in a spec binds an element, and
/// a subscript syntax no spec uses would be a second addressing scheme for a
/// consumer to get wrong.
pub(crate) fn flatten_json(
    value: &serde_json::Value,
    keep_arrays: bool,
) -> std::collections::BTreeMap<String, String> {
    fn walk(
        value: &serde_json::Value,
        prefix: String,
        keep_arrays: bool,
        out: &mut std::collections::BTreeMap<String, String>,
    ) {
        match value {
            serde_json::Value::Object(map) => {
                for (key, child) in map {
                    let path = if prefix.is_empty() {
                        key.clone()
                    } else {
                        format!("{prefix}.{key}")
                    };
                    walk(child, path, keep_arrays, out);
                }
            }
            serde_json::Value::String(s) => {
                out.insert(prefix, s.clone());
            }
            serde_json::Value::Number(n) => {
                out.insert(prefix, n.to_string());
            }
            serde_json::Value::Bool(b) => {
                out.insert(prefix, if *b { "1" } else { "0" }.to_string());
            }
            serde_json::Value::Array(_) if keep_arrays => {
                out.insert(prefix, value.to_string());
            }
            serde_json::Value::Null | serde_json::Value::Array(_) => {}
        }
    }
    let mut out = std::collections::BTreeMap::new();
    walk(value, String::new(), keep_arrays, &mut out);
    out
}

/// Fill `{name}` placeholders in one left-to-right pass.
///
/// Every template byte is read exactly once and every value is written as
/// opaque text — never re-scanned for further placeholders, so data cannot
/// become template. A brace pair naming nothing in `fills` passes through
/// untouched, as does a lone `{` with no closing brace: what the caller did
/// not fill is the template's own prose. The websocket text frames and the
/// MQTT state-topic fill share this discipline through this one definition;
/// a second scanner would be a second chance for data to become template.
pub(crate) fn fill_placeholders_once(template: &str, fills: &[(String, String)]) -> String {
    let mut out = String::with_capacity(template.len());
    let mut rest = template;
    loop {
        let Some(open) = rest.find('{') else {
            out.push_str(rest);
            return out;
        };
        out.push_str(&rest[..open]);
        let brace_on = &rest[open..];
        let Some(close) = brace_on.find('}') else {
            out.push_str(brace_on);
            return out;
        };
        let key = &brace_on[..=close];
        match fills.iter().find(|(placeholder, _)| placeholder == key) {
            Some((_, value)) => out.push_str(value),
            None => out.push_str(key),
        }
        rest = &brace_on[close + 1..];
    }
}

/// One left-to-right pass over a template, handing each `{name}` to `fill`.
///
/// Shared by the two renderers whose templates are DOCUMENTS rather than
/// paths — MQTT's `body:` payloads and the Kasa/Rabbit Air/HTTP literal JSON
/// bodies. Both need a scanner that tells a placeholder from the author's own
/// braces, and both had a bug the other did not until they shared one.
///
/// Single-pass on purpose. Replacing placeholders one parameter at a time —
/// the obvious loop, and what this used to do — re-scans its own output, so a
/// value that happens to contain `{other}` has `other`'s value substituted
/// into it on a later turn. The values are credentials and device replies,
/// which makes that a way to pull one parameter somewhere the spec never put
/// it. Walking the template once cannot: what `fill` returns is never looked
/// at again.
///
/// What counts as a placeholder is `{` + a parameter-shaped name + `}`, not
/// any pair of braces. That distinction is what lets a JSON payload be
/// written as a `body` template: in `{"id": "{id}"}` the outer brace is
/// followed by a quote, so it is object syntax and is emitted as written,
/// while `{id}` is filled. Scanning for brace PAIRS instead would swallow
/// everything up to the first `}` and substitute nothing.
///
/// `fill` returning `None` means "not a placeholder after all" — the caller's
/// way of saying a name it does not know is the author's literal text.
pub(crate) fn walk_placeholders(
    template: &str,
    mut fill: impl FnMut(&str) -> Result<Option<String>, ProtocolError>,
) -> Result<String, ProtocolError> {
    let mut out = String::with_capacity(template.len());
    let mut rest = template;
    while let Some(open) = rest.find('{') {
        let (literal, tail) = rest.split_at(open);
        out.push_str(literal);
        match placeholder_name(tail) {
            Some(name) => {
                match fill(name)? {
                    Some(value) => out.push_str(&value),
                    None => {
                        out.push('{');
                        out.push_str(name);
                        out.push('}');
                    }
                }
                rest = &tail[name.len() + 2..];
            }
            None => {
                // Not a placeholder: a JSON object's brace, or an unclosed one
                // the author meant literally. Emit it and keep looking — the
                // rest of the template may still hold real placeholders.
                out.push('{');
                rest = &tail[1..];
            }
        }
    }
    out.push_str(rest);
    Ok(out)
}

/// The parameter name in `{name}` at the head of `tail`, if that is what it
/// is. A name is what the schema allows a parameter to be called: one or more
/// of `[A-Za-z0-9_]`, nothing else.
fn placeholder_name(tail: &str) -> Option<&str> {
    let after_brace = tail.strip_prefix('{')?;
    let end = after_brace.find('}')?;
    let name = &after_brace[..end];
    let shaped = !name.is_empty() && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_');
    shaped.then_some(name)
}

/// Resolve one command parameter's value for a render.
///
/// The order is the contract, and every network transport shares it because
/// four copies of it had already drifted into being four chances to disagree
/// (the same duplication `Parameter::is_user_settable` was written to end):
///
/// 1. What the caller supplied. A read-back value the send just fetched, or a
///    value the user picked, is more current than anything stored.
/// 2. A STORED CREDENTIAL, looked up by the credential's OWN name rather than
///    the parameter's. This is the step that was missing everywhere. The two
///    names differ in most of the catalogue that uses them — Frigidaire's
///    `applianceId` parameter is sourced from `credential:appliance_id`,
///    Hisense's `client_id` from `credential:mqtt_client_id` — and a client
///    stores what a spec's `issues_credentials` NAMES, which is the credential
///    name. Without this step every such render failed on a value the app was
///    holding, reporting a parameter name the person who typed it had never
///    seen.
/// 3. The parameter's declared `default`.
/// 4. A visible failure. Never a blank: a request sent with an empty
///    placeholder is the plausible-but-wrong one that is hardest to debug.
pub fn resolve_parameter(
    command: &SpecCommand,
    command_name: &str,
    param: &str,
    values: &std::collections::BTreeMap<String, String>,
) -> Result<String, ProtocolError> {
    if let Some(value) = values.get(param) {
        return Ok(value.clone());
    }
    let declared = command.parameters.get(param);
    if let Some(name) = declared
        .and_then(|p| p.source.as_deref())
        .and_then(|s| s.strip_prefix("credential:"))
        .filter(|name| !name.is_empty())
    {
        if let Some(value) = values.get(name) {
            return Ok(value.clone());
        }
    }
    if declared.is_some_and(|p| p.source.is_some()) {
        return Err(ProtocolError::ParameterMissing(format!(
            "{command_name}.{param}"
        )));
    }
    declared
        .and_then(|p| p.default.as_ref())
        .and_then(crate::spec::types::scalar_to_string)
        .ok_or_else(|| ProtocolError::ParameterMissing(format!("{command_name}.{param}")))
}

/// One ordered BLE write of an encoded frame: the payload and the
/// characteristic it targets. Per-write targets exist because a protocol can
/// span channels — Daniao's doodle flow opens the session on the command
/// characteristic and streams pixels on the bulk one.
#[derive(Debug, Clone)]
pub struct EncodedWrite {
    pub characteristic_uuid: String,
    pub bytes: Vec<u8>,
}

/// A reply that does not parse, as the error every parser reports it with.
/// Shared so the parsers that say "malformed" a dozen times each keep the
/// short name without each defining it.
pub(crate) fn malformed(reason: impl Into<String>) -> ProtocolError {
    ProtocolError::MalformedReply(reason.into())
}

/// `bytes` as consecutive writes of at most `max` bytes to one
/// characteristic — what every handler does with a frame, or a whole byte
/// stream, that outgrows a write. `max` must not be zero: `chunks` panics on
/// it, so callers check their write budget first.
pub(crate) fn chunked_writes<'a>(
    uuid: &'a str,
    bytes: &'a [u8],
    max: usize,
) -> impl Iterator<Item = EncodedWrite> + 'a {
    bytes.chunks(max).map(move |part| EncodedWrite {
        characteristic_uuid: uuid.to_string(),
        bytes: part.to_vec(),
    })
}

/// One image frame encoded for the wire, plus how many logical packets — and
/// therefore sequence numbers — it consumed. Callers advance their frame
/// index by [`Self::packets`], not by 1: a frame that splits into P packets
/// uses P serials, and advancing by less would make the next frame reuse
/// them, corrupting fragment reassembly on the device.
///
/// "Packet" here means whatever unit the HANDLER's wire protocol numbers,
/// and today that genuinely differs: the thermal printers count logical
/// ESC/POS frames, while the badge and Magic Display count BLE writes.
/// Nothing observes the difference — none of the four uses a serial — but a
/// handler that starts numbering fragments must pick the unit ITS device
/// sequences, not copy a sibling's.
#[derive(Debug, Default)]
pub struct EncodedFrame {
    pub writes: Vec<EncodedWrite>,
    pub packets: u32,
    /// Minimum gap between consecutive BLE writes; zero writes back to back.
    pub inter_write_delay_ms: u32,
    /// Replies the device must send before the writes after them go out —
    /// a request/response protocol (NIIMBOT) where a packet sent before the
    /// last one was acknowledged is dropped. Empty for a write-only stream,
    /// which every other handler is, and then the caller writes back to back.
    pub reply_waits: Vec<ReplyWait>,
    /// A status request to repeat, before one write, until the reply says
    /// the device is done — NIIMBOT's page must finish printing before
    /// PrintEnd, or the job is cut short. None for most handlers.
    pub completion_poll: Option<CompletionPoll>,
    /// A payload the device takes one receive window at a time, sent between
    /// two of [`Self::writes`]. None for most handlers.
    pub stream: Option<WindowedStream>,
    /// A reply opening with this, to any of [`Self::reply_waits`], says the
    /// device needs nothing more: it already holds what is being sent. The
    /// writes after it are not sent, and the upload succeeded.
    pub finished_reply: Option<Vec<u8>>,
}

/// A long payload whose pace the DEVICE sets: it states how many bytes it can
/// hold, takes that many, and then names the offset to go on from. How the
/// bytes are cut into writes therefore depends on an answer only a connected
/// panel has, so the plan carries the payload whole and the runner cuts it.
///
/// Before write [`Self::before_write`]: send [`Self::window_query`], read the
/// window as a big-endian u32 at [`Self::window_offset`] of the reply that
/// starts with [`Self::window_reply_prefix`], then send [`Self::bytes`] in
/// writes of at most [`Self::chunk`]. Each time a full window has gone out and
/// bytes remain, wait for a reply starting with [`Self::resume_prefix`] and go
/// on from the big-endian u32 offset at [`Self::resume_offset`] in it. Every
/// reply comes on [`Self::notify_characteristic_uuid`].
#[derive(Debug, Clone)]
pub struct WindowedStream {
    pub before_write: usize,
    pub characteristic_uuid: String,
    pub bytes: Vec<u8>,
    pub chunk: usize,
    pub window_query: EncodedWrite,
    pub window_reply_prefix: Vec<u8>,
    pub window_offset: usize,
    pub resume_prefix: Vec<u8>,
    pub resume_offset: usize,
    pub notify_characteristic_uuid: String,
    pub timeout_ms: u32,
}

/// Wait, after write [`Self::after_write`] (an index into
/// [`EncodedFrame::writes`]), for a notification on
/// [`Self::characteristic_uuid`] containing [`Self::expect_prefix`]. A
/// notification containing any of [`Self::error_prefixes`] first is the
/// device refusing; nothing within [`Self::timeout_ms`] is it not answering.
/// A reply that arrives but lacks [`Self::must_carry`] is also a refusal.
#[derive(Debug, Clone)]
pub struct ReplyWait {
    pub after_write: usize,
    pub characteristic_uuid: String,
    pub expect_prefix: Vec<u8>,
    pub must_carry: Option<ReplyField>,
    pub error_prefixes: Vec<Vec<u8>>,
    pub timeout_ms: u32,
}

/// Bytes a reply must hold at an offset from its start, for a protocol whose
/// verdict sits past a header byte no prefix can pin (the MXW01's replies vary
/// in the byte after their command id).
#[derive(Debug, Clone)]
pub struct ReplyField {
    pub offset: usize,
    pub bytes: Vec<u8>,
}

/// Before write [`Self::before_write`], send [`Self::request`] every
/// [`Self::interval_ms`] until a reply on [`Self::characteristic_uuid`]
/// that starts with [`Self::reply_prefix`] carries [`Self::done_bytes`] at
/// [`Self::done_offset`] (from the start of that reply), for at most
/// [`Self::timeout_ms`] in all.
#[derive(Debug, Clone)]
pub struct CompletionPoll {
    pub before_write: usize,
    pub request: EncodedWrite,
    pub characteristic_uuid: String,
    pub reply_prefix: Vec<u8>,
    pub done_offset: usize,
    pub done_bytes: Vec<u8>,
    pub interval_ms: u32,
    pub timeout_ms: u32,
}

/// Signature every image-frame encoder implements:
/// `(spec, rgb, width, height, frame_index, max_payload_per_write)`. The spec
/// is passed so the encoder resolves message types, framing, and target
/// characteristics from the YAML rather than hardcoding them — see
/// [`daniao::encode_doodle_frame`] for the contract.
pub type FrameEncoder =
    fn(&DeviceSpec, &[u8], u32, u32, u32, usize) -> Result<EncodedFrame, ProtocolError>;

/// [`FrameEncoder`] for a printer that takes the user's darkness and stock:
/// `(spec, rgb, width, height, max_payload_per_write, options)`.
pub type PrintEncoder = fn(
    &DeviceSpec,
    &[u8],
    u32,
    u32,
    usize,
    raster_print::PrintOptions,
) -> Result<EncodedFrame, ProtocolError>;

/// The darkness steps a printer offers where its spec declares none.
pub type DensitySteps = fn(&DeviceSpec) -> Option<crate::spec::types::PrintChoice>;

/// Encodes a looping animation the DEVICE then plays by itself:
/// `(spec, frames, width, height, delay_ms, max_payload_per_write)`.
pub type AnimationEncoder =
    fn(&DeviceSpec, &[&[u8]], u32, u32, u32, usize) -> Result<EncodedFrame, ProtocolError>;

/// Encodes a command that is a conversation rather than a write:
/// `(spec, command_name, encoded_template, max_payload_per_write)`.
pub type ExchangeEncoder =
    fn(&DeviceSpec, &str, &[u8], usize) -> Result<EncodedFrame, ProtocolError>;

/// Reads `(width, height)` out of the notifications a panel answered with.
pub type PanelSizeDecoder = fn(&[Vec<u8>]) -> Option<(u32, u32)>;

/// How a `device_reported` panel is asked for its size, and how its answer is
/// read. `query` is given the phone's local time of day in seconds, which one
/// panel's only size query also sets its clock from.
#[derive(Clone, Copy)]
pub struct PanelProbe {
    pub query: fn(&DeviceSpec, u32) -> Result<PanelQuery, ProtocolError>,
    pub decode: PanelSizeDecoder,
}

/// One manufacturer-specific advertisement record: company id, and the bytes
/// after it.
pub type ManufacturerRecord = (u16, Vec<u8>);

/// Reads `(width, height)` out of a panel's advertisement, where the spec's
/// one-byte `resolution_advertisement` cannot say how.
pub type AdvertisedSizeDecoder = fn(&[ManufacturerRecord]) -> Option<(u32, u32)>;

/// The write that makes a panel state its size, and where it answers.
#[derive(Debug, Clone)]
pub struct PanelQuery {
    pub write: EncodedWrite,
    pub notify_characteristic_uuid: String,
}

/// One thing a person may set about an upload, where the setting travels with
/// the picture and not as a command of its own.
#[derive(Debug, Clone)]
pub struct UploadOption {
    pub name: &'static str,
    /// What to call it on screen.
    pub label: &'static str,
    pub allowed: Vec<i64>,
    /// One for each of `allowed`.
    pub labels: Vec<String>,
    pub default: i64,
    /// The values under which a picture wider than the panel is scrolled
    /// through, and not cut off.
    pub wide: Vec<i64>,
}

/// How a handler takes [`UploadOption`]s. `encode` is
/// `(spec, rgb, width, height, max_payload_per_write, chosen)`.
#[derive(Clone, Copy)]
pub struct UploadOptions {
    pub list: fn(&DeviceSpec) -> Vec<UploadOption>,
    pub encode: OptionsEncoder,
    /// The most pixel data the device holds.
    pub max_bitmap_bytes: fn(&DeviceSpec) -> usize,
}

pub type OptionsEncoder = fn(
    &DeviceSpec,
    &[u8],
    u32,
    u32,
    usize,
    &std::collections::HashMap<String, i64>,
) -> Result<EncodedFrame, ProtocolError>;

/// A named image-upload encoder — the registry entry a spec's
/// `protocol_handler` resolves to. Each write names its own characteristic
/// (from the spec), and the GATT service those characteristics belong to is
/// resolved from the spec too, via [`service_for_characteristic`] — a handler
/// carries no UUIDs of its own, so pointing it at a sibling device is a spec
/// edit, not a code change.
pub struct ImageUploadHandler {
    pub name: &'static str,
    pub encode: FrameEncoder,
    /// Set where the device holds whole animations.
    pub animate: Option<AnimationEncoder>,
    /// Set where the device states its own size on request.
    pub panel: Option<PanelProbe>,
    /// Set where the advertisement states the size.
    pub advertised: Option<AdvertisedSizeDecoder>,
    /// Set where a setting travels as a transfer of its own (see
    /// `codec::types::exchange_framing_scheme`).
    pub exchange: Option<ExchangeEncoder>,
    /// Set where a picture carries settings.
    pub options: Option<UploadOptions>,
    /// Set where the device is a printer.
    pub print: Option<PrintEncoder>,
    /// Set where the spec leaves the darkness steps to the handler.
    pub density: Option<DensitySteps>,
}

impl ImageUploadHandler {
    /// A handler that draws one still frame and nothing more.
    const fn still(name: &'static str, encode: FrameEncoder) -> Self {
        Self {
            name,
            encode,
            animate: None,
            panel: None,
            advertised: None,
            exchange: None,
            options: None,
            print: None,
            density: None,
        }
    }

    /// A printer.
    const fn printer(name: &'static str, encode: FrameEncoder, print: PrintEncoder) -> Self {
        let mut handler = Self::still(name, encode);
        handler.print = Some(print);
        handler
    }
}

/// Every implemented image-upload handler. The single source of truth for
/// both the DTO's `encodable` flag and `encode_image_frame`'s dispatch, so a
/// handler cannot be half-registered (advertised but not encodable, or
/// encodable but hidden).
const IMAGE_UPLOAD_HANDLERS: &[ImageUploadHandler] = &[
    ImageUploadHandler::still(daniao::HANDLER_NAME, daniao::encode_doodle_frame),
    ImageUploadHandler {
        animate: Some(idotmatrix::encode_animation),
        ..ImageUploadHandler::still(idotmatrix::HANDLER_NAME, idotmatrix::encode_framed_upload)
    },
    ImageUploadHandler {
        animate: Some(iledcolor::encode_animation),
        advertised: Some(iledcolor::advertised_size),
        ..ImageUploadHandler::still(iledcolor::HANDLER_NAME, iledcolor::encode_image)
    },
    ImageUploadHandler {
        animate: Some(coolledx::encode_animation),
        advertised: Some(coolledx::advertised_size),
        ..ImageUploadHandler::still(coolledx::HANDLER_NAME, coolledx::encode_image)
    },
    ImageUploadHandler {
        options: Some(ledbadge_bitmap::OPTIONS),
        ..ImageUploadHandler::still(
            ledbadge_bitmap::HANDLER_NAME,
            ledbadge_bitmap::encode_badge_bitmap,
        )
    },
    ImageUploadHandler {
        density: Some(cat_printer::density_choice),
        ..ImageUploadHandler::printer(
            cat_printer::HANDLER_NAME,
            cat_printer::encode_print_job,
            cat_printer::encode_with_options,
        )
    },
    ImageUploadHandler {
        density: Some(cat_printer_mxw01::density_choice),
        ..ImageUploadHandler::printer(
            cat_printer_mxw01::HANDLER_NAME,
            cat_printer_mxw01::encode_print_job,
            cat_printer_mxw01::encode_with_options,
        )
    },
    ImageUploadHandler::printer(
        fichero_d11::HANDLER_NAME,
        fichero_d11::encode_print_job,
        fichero_d11::encode_with_options,
    ),
    ImageUploadHandler::printer(
        niimbot::HANDLER_NAME,
        niimbot::encode_print_job,
        niimbot::encode_with_options,
    ),
    ImageUploadHandler::still(
        cdbwsoft_ecb::HANDLER_NAME,
        cdbwsoft_ecb::encode_bitmap_transfer,
    ),
    ImageUploadHandler {
        animate: Some(popled::encode_animation),
        panel: Some(PanelProbe {
            query: popled::panel_query,
            decode: popled::decode_panel_size,
        }),
        ..ImageUploadHandler::still(popled::HANDLER_NAME, popled::encode_image)
    },
    ImageUploadHandler {
        animate: Some(spotled::encode_animation),
        panel: Some(PanelProbe {
            query: spotled::panel_query,
            decode: spotled::decode_panel_size,
        }),
        exchange: Some(spotled::encode_exchange),
        ..ImageUploadHandler::still(spotled::HANDLER_NAME, spotled::encode_image)
    },
    ImageUploadHandler {
        animate: Some(ipixel::encode_animation),
        panel: Some(PanelProbe {
            query: ipixel::panel_query,
            decode: ipixel::decode_panel_size,
        }),
        ..ImageUploadHandler::still(ipixel::HANDLER_NAME, ipixel::encode_image)
    },
    ImageUploadHandler::still(even_g1::HANDLER_NAME, even_g1::encode_image),
];

/// Look up the implemented handler for a spec's `protocol_handler` name.
pub fn image_upload_handler(name: &str) -> Option<&'static ImageUploadHandler> {
    IMAGE_UPLOAD_HANDLERS.iter().find(|h| h.name == name)
}

/// The implemented handler `spec` names, if it names one.
pub fn image_upload_handler_of(spec: &DeviceSpec) -> Option<&'static ImageUploadHandler> {
    image_upload_handler(spec.protocol_handler.as_deref()?)
}

/// [`image_upload_handler_of`], or why there is none.
pub(crate) fn require_image_upload_handler(
    spec: &DeviceSpec,
) -> Result<&'static ImageUploadHandler, ProtocolError> {
    image_upload_handler_of(spec).ok_or_else(|| ProtocolError::ImageUploadUnsupported {
        reason: match &spec.protocol_handler {
            None => "the device spec declares no protocol_handler".to_string(),
            Some(name) => format!("protocol handler '{name}' has no encoder in this build"),
        },
    })
}

/// The UUID of the service that declares `char_uuid` — the GATT service a
/// caller must open to reach a write an encoder produced. Resolved from the
/// spec rather than pinned per handler: which service carries a
/// characteristic is the spec's fact, and a handler that hardcoded it could
/// not drive a sibling device on a different service without a code change.
pub fn service_for_characteristic(spec: &DeviceSpec, char_uuid: &str) -> Option<String> {
    for service in &spec.services {
        if service
            .characteristics
            .iter()
            .any(|c| c.uuid.eq_ignore_ascii_case(char_uuid))
        {
            return Some(service.uuid.clone());
        }
    }
    None
}

/// Whether this build can encode the persisted container a spec's
/// `stored_upload.container_format` names — the storage counterpart to
/// [`image_upload_handler`], read by the DTO's `encodable` flag and the encode
/// path alike so a format cannot be advertised without an encoder behind it.
pub fn stored_container_encodable(container_format: &str) -> bool {
    stored_upload::container_encoder(container_format).is_some()
}
