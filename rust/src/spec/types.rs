// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Rust types mapping to the OpenGreenIoT device spec YAML schema.
//! See the `opengreeniot-protocol-docs` repository — the upstream source of
//! the vendored specs under `rust/tests/specs/` — for the schema and the
//! real-world specs these types must tolerate.

use indexmap::IndexMap;
use serde::Deserialize;
use std::collections::HashMap;

/// Top-level device specification.
///
/// The top level is where protocol-docs specs accumulate metadata and
/// vendor-specific blocks that the mobile core does not (yet) execute:
/// `http_endpoints`, `mqtt_topics`, `initialization`, and bespoke keys like
/// admore's `protobuf` / `state_machine` / `version_fields`. Rather than
/// enumerate every one (and re-reject the next new spec), we drop
/// `deny_unknown_fields` here and sweep all unrecognized top-level keys into
/// `extensions`. `device` stays required; `services` is now optional (WiFi
/// specs carry `http_endpoints`/`mqtt_topics` and no GATT services), so it
/// defaults to an empty vec. Typo detection is preserved on the
/// protocol-execution structs below, not here.
#[derive(Debug, Clone, Deserialize)]
pub struct DeviceSpec {
    pub device: DeviceInfo,
    #[serde(default)]
    pub services: Vec<Service>,
    /// GATT services the CLIENT (phone) serves and the DEVICE uses — the
    /// reverse of [`Self::services`]. Never looked for on the device or
    /// written to as device characteristics; kept apart so no consumer can
    /// mistake them for the device's own.
    #[serde(default, deserialize_with = "tolerant_client_hosted_services")]
    pub client_hosted_services: Vec<ClientHostedService>,
    /// Sensor/control entities the spec declares, each binding a human-facing
    /// name and unit to the characteristic that carries its value.
    ///
    /// This is the block that lets a client render "Internal Temperature 63°F"
    /// instead of a GATT browser, so it is promoted out of `extensions` into a
    /// typed field. Entities are advisory: a spec may declare one whose
    /// `state_characteristic` isn't in `services`, so consumers must resolve
    /// them rather than assume they bind.
    #[serde(default)]
    pub entities: Vec<Entity>,
    /// Named consumer-side handler for protocols that cannot be fully
    /// expressed in YAML (image assembly, custom crypto). Promoted out of
    /// `extensions` because the image-upload path dispatches on it — see
    /// `crate::protocol::daniao` for the first implementation.
    #[serde(default)]
    pub protocol_handler: Option<String>,
    /// High-level capabilities beyond raw GATT reads/writes (`image_upload`,
    /// `firmware_update`, ...). Declarative: each entry says what the device
    /// accepts; whether this crate can drive it depends on
    /// [`DeviceSpec::protocol_handler`] naming an implemented handler.
    #[serde(default)]
    pub features: Vec<Feature>,
    /// Top-level `initialization:` — the device-wide half of the handshake a
    /// spec wants run after connecting and before any normal command.
    /// Promoted out of [`Self::extensions`], where it sat unexecuted, because
    /// a consumer now runs it: see [`crate::spec::initialization::handshake`].
    #[serde(default, deserialize_with = "tolerant_initialization")]
    pub initialization: Vec<InitializationStep>,
    /// Top-level `keep_alive:`, what a client must go on sending while it is
    /// connected: see [`crate::protocol::keep_alive`].
    #[serde(default, deserialize_with = "tolerant_keep_alive")]
    pub keep_alive: Vec<KeepAlive>,
    /// Top-level `commands:` — named invocations for a device with no GATT
    /// characteristic to hang a command on.
    ///
    /// An entity's role map resolves here exactly as it resolves to a
    /// characteristic's commands on a BLE device, which is the whole point of
    /// one block: `turn_on: plug_turn_on` reads the same either way and only
    /// the transport underneath differs. Promoted out of `extensions` because
    /// the network control path executes it — see [`crate::protocol::soap`].
    ///
    /// Deliberately tolerant of shapes this crate does not execute:
    /// `airthings-wave-family` has kept a BLE-flavoured catalogue here
    /// (keyed by `characteristic`/`template`/`value`) since before anything
    /// declared the block, and those entries must load rather than fail the
    /// spec they arrive in.
    #[serde(default, deserialize_with = "unique_keys")]
    pub commands: IndexMap<String, SpecCommand>,
    /// Top-level `payload_formats:` — how to read a returned value that is not
    /// self-describing, keyed by the value's name.
    ///
    /// Needed on the network path for the same reason a `format:` block is
    /// needed on the BLE one: `GetBinaryState` answers `1` on one firmware and
    /// `8|1492338954|0|922|...` on another, and only the spec knows that the
    /// state is field 0 of the second.
    #[serde(default)]
    pub payload_formats: IndexMap<String, PayloadFormat>,
    /// Top-level `camera:` — how to obtain a live/snapshot feed. Promoted out of
    /// `extensions` because a consumer now renders it (the MJPEG snapshot-poll
    /// viewer, with the WebSocket keepalive the Snapmaker's frames need). Only
    /// the fields a consumer executes are typed; the rest stay in
    /// [`Camera::extensions`] as human documentation.
    #[serde(default)]
    pub camera: Option<Camera>,
    /// Top-level `mqtt:` — broker-login declaration for a device whose readings
    /// ride MQTT but which declares no `commands` (so no `credential:` parameter
    /// names its login). Lets `required_credentials` surface a credentials card
    /// for e.g. a Dyson purifier that would otherwise be a silent dead end.
    #[serde(default)]
    pub mqtt: Option<Mqtt>,
    /// Parsed-but-ignored top-level extension blocks, preserved verbatim so no
    /// information is lost even though nothing interprets them yet.
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// A device's top-level `mqtt:` block.
#[derive(Debug, Clone, Deserialize)]
pub struct Mqtt {
    /// `plaintext` | `tls` — what the broker's socket speaks, declared so a
    /// consumer picks its connector from the spec rather than inferring it
    /// from the port number. Absent: the consumer falls back to the port
    /// convention (1883 plaintext, everything else TLS).
    #[serde(default)]
    pub transport_security: Option<String>,
    #[serde(default)]
    pub auth: Option<MqttAuth>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// How a client authenticates to the device's MQTT broker.
#[derive(Debug, Clone, Deserialize)]
pub struct MqttAuth {
    /// Broker-login credentials the user must supply. Each becomes a
    /// credentials-card field, because a readings-only MQTT device declares no
    /// command to name them via a `credential:` parameter.
    #[serde(default)]
    pub credentials: Vec<MqttCredential>,
    /// `generated` (the client picks an arbitrary client id the broker accepts —
    /// a Dyson purifier) or `required` (the device authorises a specific id, so
    /// it must be supplied). Absent is treated as `required`, preserving the
    /// pre-existing behaviour for sets that pair on a client id.
    #[serde(default)]
    pub client_id: Option<String>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// One broker-login credential the user must supply.
#[derive(Debug, Clone, Deserialize)]
pub struct MqttCredential {
    pub name: String,
    /// What the value is and where a person gets it — shown on the card.
    #[serde(default)]
    pub description: Option<String>,
    /// A transformation the client applies to what the person types before
    /// storing it (`base64_sha512` — Dyson's local MQTT password is derived
    /// from the sticker Wi-Fi password). Absent: stored as typed.
    #[serde(default)]
    pub derivation: Option<String>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// A device's `camera:` block — one or more selectable feeds, plus an optional
/// keepalive session some cameras need before their frames refresh.
#[derive(Debug, Clone, serde::Deserialize, PartialEq)]
pub struct Camera {
    #[serde(default)]
    pub streams: Vec<CameraStream>,
    #[serde(default)]
    pub keepalive: Option<CameraKeepalive>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// One selectable camera feed.
#[derive(Debug, Clone, serde::Deserialize, PartialEq)]
pub struct CameraStream {
    #[serde(default)]
    pub name: Option<String>,
    /// `mjpeg_snapshot_poll` | `mjpeg` | `rtsp` | `rtsps` | `hls` | `webrtc`.
    pub transport: String,
    /// Feed URL with `{address}` (and, where variable, `{port}`) placeholders.
    pub url_template: String,
    #[serde(default)]
    pub default_port: Option<u16>,
    #[serde(default)]
    pub served_by: Option<String>,
    /// For `mjpeg_snapshot_poll`: how often to fetch the JPEG.
    #[serde(default)]
    pub target_fps: Option<u32>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// The session some cameras hold open before frames flow. The typed fields are
/// the machine-readable form (`transport: websocket_jsonrpc`); the prose
/// `start`/`stop` stay in [`extensions`] for humans.
#[derive(Debug, Clone, serde::Deserialize, PartialEq)]
pub struct CameraKeepalive {
    /// Only `websocket_jsonrpc` is executed today. None ⇒ prose-only, unusable.
    #[serde(default)]
    pub transport: Option<String>,
    #[serde(default)]
    pub url_template: Option<String>,
    #[serde(default)]
    pub start_method: Option<String>,
    #[serde(default)]
    pub start_params: Option<serde_yaml::Value>,
    #[serde(default)]
    pub stop_method: Option<String>,
    #[serde(default)]
    pub stop_params: Option<serde_yaml::Value>,
    /// Re-send the start call at least this often to keep frames flowing.
    #[serde(default)]
    pub interval_seconds: Option<u32>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// How to read the real panel resolution from the BLE advertisement's
/// manufacturer-specific data. Offsets index into the manufacturer-data VALUE
/// — the bytes after the 2-byte company id, as most stacks report it (e.g.
/// BlueZ `ManufacturerData` keyed by company id). SmartDawn's JY25CUT curtain
/// advertises company `0x61EA` with width at byte 4 and height at byte 5
/// (`03 e8 00 64 14 14 …` → 20×20).
#[derive(Debug, Clone, Deserialize)]
pub struct ResolutionAdvertisement {
    pub company_id: u16,
    pub width_offset: usize,
    pub height_offset: usize,
}

/// One `features:` entry — a declared high-level capability.
///
/// Every field but `type` is optional and unknown keys sweep into
/// `extensions`: these blocks are hand-written across the catalogue and a new
/// annotation must not fail existing parses.
#[derive(Debug, Clone, Deserialize)]
pub struct Feature {
    #[serde(rename = "type")]
    pub feature_type: String,
    /// Binary format the device expects (e.g. `rgb888`, `gif`, `1bit-bitmap`).
    #[serde(default)]
    pub format: Option<String>,
    #[serde(default)]
    pub max_width: Option<u32>,
    #[serde(default)]
    pub max_height: Option<u32>,
    /// `"fixed"` when max_width/max_height are the panel's actual size,
    /// `"device_reported"` when they are platform bounds and the real
    /// resolution comes from the device at runtime.
    #[serde(default)]
    pub resolution_source: Option<String>,
    /// For `device_reported` panels: where the real width/height live in the
    /// BLE advertisement's manufacturer-specific data, so a client can default
    /// the canvas to the true panel size BEFORE connecting (the alternative is
    /// making the user guess). Absent when the resolution is not advertised.
    #[serde(default)]
    pub resolution_advertisement: Option<ResolutionAdvertisement>,
    /// Commands a client sends, in this order, before the first frame of an
    /// upload — named from the spec's own `commands`, so their bytes stay in
    /// the command templates and only the choreography lives here.
    ///
    /// This is the part of an upload flow a handler cannot derive: which
    /// commands open a session is device knowledge, where fragmentation and
    /// chunk sizing are properties the `framing` block states. SmartDawn's is
    /// `[ui_end_sync, doodle_start]`, and the wrong opener (`M_DEV_START`)
    /// blanks the canvas rather than failing — so a handler that hardcodes the
    /// names cannot be pointed at a sibling device without a code change.
    ///
    /// `Some(vec![])` and `None` are DIFFERENT and the difference is
    /// load-bearing. An empty list says "this device takes pixel data with no
    /// preamble"; an absent key says nothing, and a handler falls back to
    /// whatever it hardcoded before the key existed. Collapsing the two would
    /// send a legacy device's opener to a device that wants none.
    #[serde(default)]
    pub session_open: Option<Vec<String>>,
    /// Value of the framing scheme's channel-tag byte this flow writes under,
    /// when the bulk characteristic cannot state one because its tag varies
    /// per transfer. SmartDawn's BIN channel carries four buffer types and an
    /// image upload is a full-canvas redraw, so this flow is 4.
    #[serde(default)]
    pub channel_tag: Option<u8>,
    /// Whether the device accepts multi-frame sequences (animations), not
    /// just a single static image.
    #[serde(default)]
    pub animation: Option<bool>,
    #[serde(default)]
    pub max_frames: Option<u32>,
    /// Fastest frame flip the device supports, in milliseconds.
    #[serde(default)]
    pub min_frame_interval_ms: Option<u32>,
    #[serde(default)]
    pub default_frame_interval_ms: Option<u32>,
    /// Names the consumer-side container encoder a `stored_upload` feature uses
    /// to build the persisted file blob (e.g. `daniao_amx`). Like
    /// `protocol_handler` for the live path, the format cannot be expressed
    /// declaratively — it is protobuf assembly + CRC over a base template — so
    /// the spec names an algorithm and the Rust core runs it.
    #[serde(default)]
    pub container_format: Option<String>,
    /// The transport's file-kind tag for a stored upload (Daniao's
    /// `UploadRequest.type`: 3 = animation/microapp, 0 = effect `.eff`).
    #[serde(default)]
    pub file_type: Option<u32>,
    /// Payload bytes per uploader DATA packet, when the device's transport
    /// fixes one. Daniao's is 500.
    #[serde(default)]
    pub frame_size: Option<u32>,
    /// Command (named from this characteristic's `commands`) that plays a
    /// stored item by its id right after upload — the vendor app's
    /// store-then-show. Absent means the client stores without auto-playing.
    #[serde(default)]
    pub play_command: Option<String>,
    /// Characteristic UUID the device answers a stored upload on (Daniao: the
    /// DDP Notify char carrying M_UPLOAD_START_RESPONSE and
    /// M_UPLOAD_COMPLETE). A client waits for the completion there before
    /// sending `play_command` — playing an uncommitted cid is a silent no-op.
    #[serde(default)]
    pub response_characteristic: Option<String>,
    /// Characteristic UUID the transfer's own packets are WRITTEN to — the
    /// sibling of [`Self::response_characteristic`] for the outbound leg
    /// (Daniao: the "Uploader" char, which carries its own 8-byte header
    /// instead of the fragment framing the command channels use).
    ///
    /// Absent, the uploader is guessed: the first writable characteristic
    /// that declares no `framing` block. That heuristic is right on every
    /// spec in the catalogue today and is kept as the fallback, but it is a
    /// guess — a device that grew a second unframed writable characteristic
    /// would silently upload to whichever the spec listed first. Declaring
    /// this ends the guessing for that spec.
    #[serde(default)]
    pub uploader_characteristic: Option<String>,
    /// How a raster printer's head maps a row to paper (dpi, head width,
    /// dead zone), declared on the `image_upload` entry. Read leniently: a
    /// malformed block drops to `None` instead of failing the spec, since the
    /// printer is still identifiable and still has `max_width` to fall back on.
    #[serde(default, deserialize_with = "tolerant_option")]
    pub print_geometry: Option<PrintGeometry>,
    /// The rolls/tapes a raster printer takes, one entry per loadable size.
    /// Read one entry at a time: an entry that does not parse is dropped.
    #[serde(default, deserialize_with = "tolerant_media")]
    pub media: Vec<PrintMedia>,
    /// The darkness choices a print job opens with, and the command that sets
    /// one. Lenient like `print_geometry`.
    #[serde(default, deserialize_with = "tolerant_option")]
    pub print_density: Option<PrintChoice>,
    /// The stock choices (gap label, black mark, continuous) and the command
    /// that sets one. Lenient like `print_geometry`.
    #[serde(default, deserialize_with = "tolerant_option")]
    pub paper_type: Option<PrintChoice>,
    /// The `device.variants[]` this feature applies to; empty for every
    /// model. A family spec scopes a printer's head geometry this way (the
    /// NIIMBOT spec's 96-dot upload is the D110's, not the B21's).
    #[serde(default, deserialize_with = "tolerant_strings")]
    pub variants: Vec<String>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// `image_upload.print_geometry` — see the schema's field of the same name.
/// Every key is optional here; a consumer falls back to `max_width` and a
/// 203 dpi assumption for what a spec leaves out.
#[derive(Debug, Clone, Default, Deserialize)]
pub struct PrintGeometry {
    #[serde(default)]
    pub dpi: Option<u32>,
    #[serde(default)]
    pub dpi_feed: Option<u32>,
    #[serde(default)]
    pub bytes_per_row: Option<u32>,
    #[serde(default)]
    pub head_dots: Option<u32>,
    #[serde(default)]
    pub printable_dots: Option<u32>,
    #[serde(default)]
    pub invalidate_bytes: Option<u32>,
    #[serde(default)]
    pub min_length_dots: Option<u32>,
    #[serde(default)]
    pub max_length_dots: Option<u32>,
    #[serde(default)]
    pub additional_offset_right_dots: Option<u32>,
    #[serde(default)]
    pub feed_margin_dots: Option<u32>,
    #[serde(default)]
    pub mirror_rows: Option<bool>,
}

/// One loadable roll or tape from `image_upload.media`.
#[derive(Debug, Clone, Deserialize)]
pub struct PrintMedia {
    pub name: String,
    /// `continuous`, `die_cut` or `round_die_cut`.
    pub kind: String,
    /// Millimetres; the schema allows a fractional width (a 3.5 mm tape).
    pub width_mm: f64,
    /// Label length in millimetres; absent for continuous stock.
    #[serde(default)]
    pub length_mm: Option<f64>,
    #[serde(default)]
    pub total_width_dots: Option<u32>,
    #[serde(default)]
    pub print_width_dots: Option<u32>,
    #[serde(default)]
    pub total_length_dots: Option<u32>,
    #[serde(default)]
    pub print_length_dots: Option<u32>,
    #[serde(default)]
    pub right_margin_dots: Option<u32>,
    #[serde(default)]
    pub feed_margin_dots: Option<u32>,
    #[serde(default)]
    pub media_type_code: Option<u32>,
}

/// `print_density` / `paper_type`: a closed list of wire values, their
/// human labels, a default, and the command that sends one.
#[derive(Debug, Clone, Deserialize)]
pub struct PrintChoice {
    pub allowed: Vec<i64>,
    #[serde(default)]
    pub labels: Vec<String>,
    #[serde(default)]
    pub default: Option<i64>,
    #[serde(default)]
    pub command: Option<String>,
}

impl PrintChoice {
    /// Light, normal and dark, for a printer whose spec gives its darkness a
    /// range and a default but no steps. Normal is the default.
    pub(crate) fn darkness(steps: [i64; 3], command: &str) -> Self {
        Self {
            allowed: steps.to_vec(),
            labels: ["light", "normal", "dark"].map(str::to_string).to_vec(),
            default: Some(steps[1]),
            command: Some(command.to_string()),
        }
    }
}

/// Deserialize an optional block, dropping it to `None` when it does not
/// parse rather than failing the spec that carries it — the same trade
/// [`tolerant_initialization`] makes for handshake steps.
fn tolerant_option<'de, D, T>(deserializer: D) -> Result<Option<T>, D::Error>
where
    D: serde::Deserializer<'de>,
    T: serde::de::DeserializeOwned,
{
    let raw = serde_yaml::Value::deserialize(deserializer)?;
    Ok(serde_yaml::from_value(raw).ok())
}

/// A list of strings, or nothing when the key holds something else.
fn tolerant_strings<'de, D>(deserializer: D) -> Result<Vec<String>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw = serde_yaml::Value::deserialize(deserializer)?;
    Ok(serde_yaml::from_value(raw).unwrap_or_default())
}

/// `media:` read one roll at a time: an entry that does not parse is dropped
/// and the rest stay.
fn tolerant_media<'de, D>(deserializer: D) -> Result<Vec<PrintMedia>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw = serde_yaml::Value::deserialize(deserializer)?;
    Ok(match raw {
        serde_yaml::Value::Sequence(entries) => entries
            .into_iter()
            .filter_map(|v| serde_yaml::from_value(v).ok())
            .collect(),
        _ => Vec::new(),
    })
}

/// One entry of the top-level `commands:` block: an action plus the arguments
/// this particular invocation has already chosen.
///
/// The division of labour with `http_endpoints` is what makes the block worth
/// having. The endpoint catalogue says `SetBinaryState` exists and takes a
/// `BinaryState`; `plug_turn_on` is that action *with `1`*, and the `1` has
/// nowhere else to live — an entity's role map carries a name, not a payload.
///
/// Every field is optional. Entries this crate cannot execute (a BLE-flavoured
/// one, a transport not implemented) must load and then decline to resolve,
/// not fail the spec.
#[derive(Debug, Clone, Deserialize)]
pub struct SpecCommand {
    #[serde(default)]
    pub description: Option<String>,
    /// `soap` | `http` | `mqtt` | … — which transport block supplies the
    /// request template and the address. Absent means the spec's only
    /// transport, and an unrecognised value means this crate declines the
    /// command rather than guessing.
    #[serde(default)]
    pub transport: Option<String>,
    /// Service the action belongs to, as the device names it — for SOAP the
    /// `serviceType` URN, which is also the key the control URL is resolved
    /// by. A command names the service rather than a path because published
    /// paths vary across firmware generations and the device's own service
    /// list is authoritative.
    #[serde(default)]
    pub service: Option<String>,
    /// Action invoked, spelled as it goes on the wire (`SetBinaryState`).
    #[serde(default)]
    pub action: Option<String>,
    /// For a `transport: websocket` command, which of the spec's
    /// `websocket.channels` carries it. Absent means the default channel.
    ///
    /// Named per command rather than inferred from the action's shape: an LG
    /// button and an LG `ssap://` request differ in the SOCKET they reach, and
    /// a rule that guessed from the string is a rule the next firmware breaks.
    #[serde(default)]
    pub channel: Option<String>,
    /// Request path, for transports that address by path rather than service.
    /// May carry `{name}` placeholders substituted exactly as argument values
    /// are — Roku's whole control surface is the path (`/keypress/PowerOn`).
    #[serde(default)]
    pub path: Option<String>,
    /// A SECOND path for this same invocation, tried only when the primary
    /// answers an unambiguous "no such thing" — an HTTP 404, never a timeout,
    /// a refusal or a 5xx.
    ///
    /// Exists because a device family can address the same entity two ways
    /// across firmware generations: ESPHome up to 2025.12 names a cover by
    /// its slugified object_id (`/cover/door/open`), 2026.7 and later by the
    /// percent-encoded entity name (`/cover/Door/open`), and a ratgdo board
    /// in the field may be either. A spec covering that fleet has two correct
    /// paths and no way to know which board it is talking to until it asks,
    /// so both are rendered (see [`crate::protocol::http::HttpRequest`]) and
    /// the sender asks. Never a blind second send: a command that acts twice
    /// because the first send was merely slow is worse than the 404.
    #[serde(default)]
    pub path_fallback: Option<String>,
    /// HTTP method of a `transport: http` command, spelled as the wire wants
    /// it. Stated on the command so it is sendable without joining the
    /// endpoint catalogue by name.
    #[serde(default)]
    pub method: Option<String>,
    /// The literal request body a `transport: tcp-json` command sends — the
    /// JSON an invocation IS (`{"system":{"set_relay_state":{"state":1}}}`),
    /// what `arguments` is to SOAP and `path` is to HTTP. May carry `{name}`
    /// placeholders substituted from `parameters`, exactly as they are.
    #[serde(default)]
    pub body: Option<String>,
    /// Request headers a `transport: http` command sends, name → value, in
    /// declared order. A value may carry `{name}` placeholders filled from
    /// `parameters` exactly as a `body` template's are — which is how a
    /// header-borne credential is declared: `headers: {AUTH: "{auth_token}"}`
    /// with `auth_token: {source: "credential:auth_token"}`, so the same
    /// credential machinery that fills a body fills the header, and the
    /// credentials card asks for it. A declared `Content-Type` overrides the
    /// one the sender would otherwise infer from the body's first character.
    ///
    /// Not in the vendored schema yet (its command objects are open, so the
    /// key parses); Vizio SmartCast is the spec that needs it — every key
    /// press is a PUT with a JSON body and an `AUTH` header.
    #[serde(default)]
    pub headers: IndexMap<String, serde_yaml::Value>,
    /// Argument name → value as both go on the wire. `"{name}"` is substituted
    /// from the like-named parameter; anything else is a literal this
    /// invocation has already decided.
    #[serde(default)]
    pub arguments: IndexMap<String, serde_yaml::Value>,
    /// Ordered wire frames for a command whose single invocation is more than
    /// one frame (milight's night_mode: OFF then, ~100 ms later, OFF|0x80),
    /// declared instead of [`Self::arguments`]. Typed so the sequence survives
    /// parsing as data rather than prose; [`crate::protocol::limitlessled`]
    /// plays it. A consumer without multi-frame support must treat the command
    /// as documentation rather than render the first frame alone.
    #[serde(default)]
    pub frames: Vec<CommandFrame>,
    /// Values the caller supplies, keyed by the placeholder name.
    #[serde(default, deserialize_with = "unique_keys")]
    pub parameters: IndexMap<String, SpecCommandParameter>,
    /// The exact request this command renders to. Not used to send anything —
    /// it is what the tests diff the renderer against, which is how a spec
    /// change that breaks the rendering is caught in this crate rather than
    /// against somebody's hardware.
    #[serde(default)]
    pub example_body: Option<String>,
    /// The spec says to confirm this command before each send — it starts
    /// mains charging, cuts an output, rewrites a setting. Typed, as the BLE
    /// [`Command::advanced`] is, because the entity resolver must refuse it:
    /// an entity control sends on a tap with no confirmation step, and in the
    /// extensions bag the flag was read by nothing.
    #[serde(default)]
    pub advanced: bool,
    /// The text shown at the opt-in point when [`Self::advanced`] is set.
    #[serde(default)]
    pub advanced_reason: Option<String>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

impl SpecCommand {
    /// Parameters the caller supplies: the ones that are neither a spec
    /// constant (`default`) nor a device read-back (`source`).
    ///
    /// The gate every control passes before it is drawn. A command with two
    /// blanks cannot be sent by a control that owns one value, and drawing it
    /// anyway puts a button on screen that fails when pressed. A `source`
    /// parameter is not a blank — the client knows where to fetch it — but it
    /// is also not defaulted: rendering without the fetched value FAILS, by
    /// the spec's own rule, rather than quietly substituting anything. The
    /// first Wemo spec paired every `source` with `default: 0`, and the
    /// failure mode of honouring that default was a cleared cook timer (or a
    /// stopped cooker) whenever a read-back silently failed.
    ///
    /// Nor is a parameter the encoder computes (`auto: checksum`): nobody can
    /// supply it, and counting it as a blank refused Magic Home its colour.
    pub fn user_params(&self) -> Vec<&str> {
        self.parameters
            .iter()
            .filter(|(_, p)| {
                p.default.is_none() && p.source.is_none() && !p.extensions.contains_key("auto")
            })
            .map(|(name, _)| name.as_str())
            .collect()
    }

    /// Parameters whose value the client must read from the device as part of
    /// the send, as (parameter, `source`) pairs.
    ///
    /// This is the difference between a working Crock-Pot control and one that
    /// wipes the cook timer: `SetCrockpotState` carries mode and time
    /// together, so changing the mode means reading the time back and sending
    /// it along. Mandatory, not advisory — these parameters carry no default,
    /// so a send that skips the read-back errors instead of inventing a value.
    pub fn read_back_params(&self) -> Vec<(&str, &str)> {
        self.parameters
            .iter()
            .filter_map(|(name, p)| Some((name.as_str(), p.source.as_deref()?)))
            .collect()
    }
}

/// An entity's XML query source: which catalogue endpoint to fetch and how
/// to read entries out of its response. The schema's `options_source` /
/// `state_source` contract, verbatim.
#[derive(Debug, Clone, Deserialize)]
pub struct QuerySource {
    /// Name of the `http_endpoints` entry to fetch.
    pub command: String,
    /// Local element name matched anywhere in the response document.
    pub item: String,
    /// Attribute carrying the entry's raw value.
    pub value: String,
    /// Set instead of `command` for a list asked for over the device's
    /// WebSocket: the request to make. `item` is then the array in the
    /// reply's payload, and `value` a member of each entry. No spec writes
    /// this; [`crate::protocol::websocket::bind_pickers`] does.
    #[serde(skip)]
    pub socket_uri: Option<String>,
    /// The member of such an entry that a person reads.
    #[serde(skip)]
    pub label: Option<String>,
}

/// One wire frame of a multi-frame [`SpecCommand`] (see [`SpecCommand::frames`]).
#[derive(Debug, Clone, Deserialize)]
pub struct CommandFrame {
    /// The frame's command byte(s), spelled the way a single command's
    /// `arguments.command` is.
    pub command: String,
    /// The frame's argument value, exactly as a single command's
    /// `arguments.argument`.
    #[serde(default)]
    pub argument: Option<serde_yaml::Value>,
    /// Milliseconds to wait after this frame before sending the next.
    #[serde(default)]
    pub delay_after_ms: Option<u64>,
}

/// One parameter of a [`SpecCommand`].
#[derive(Debug, Clone, Deserialize)]
pub struct SpecCommandParameter {
    #[serde(default, rename = "type")]
    pub value_type: Option<String>,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub required: Option<bool>,
    #[serde(default)]
    pub unit: Option<String>,
    #[serde(default)]
    pub min: Option<f64>,
    #[serde(default)]
    pub max: Option<f64>,
    /// Value used when the caller supplies none — what lets a control that
    /// owns one of an action's arguments send it at all.
    #[serde(default)]
    pub default: Option<serde_yaml::Value>,
    /// Where a client reads this value when it is not the one being set, as
    /// `state:<command>.<field>`.
    #[serde(default)]
    pub source: Option<String>,
    /// Code table for a parameter that is really an enumeration: raw value →
    /// label. Keys arrive as whatever YAML made of them, so they are compared
    /// as strings.
    #[serde(default)]
    pub values: Option<serde_yaml::Value>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

impl SpecCommandParameter {
    /// One of the parameter's further keys (`auto`, `endianness`), as text.
    pub fn extension_str(&self, key: &str) -> Option<&str> {
        self.extensions.get(key)?.as_str()
    }

    /// The parameter's code table as (raw, label) pairs in declaration order.
    pub fn value_table(&self) -> Vec<(String, String)> {
        value_table(self.values.as_ref())
    }

    /// Every value this parameter accepts, as (raw, label) pairs in
    /// declaration order — the choices a control offers for it, or empty when
    /// it takes a range rather than a set.
    ///
    /// The catalogue states this two ways and a consumer must not care which.
    /// `values` is a code table, raw → label (Wemo's `set_cook_mode`:
    /// `50: warm`). `enum` is a bare list of accepted values with no labels
    /// (Frigidaire's `fan_mode`: `[AUTO, HIGH, …]`), so each entry labels
    /// itself — which is right, because those entries ARE the words the
    /// device speaks. Both are read here so neither spelling is the one that
    /// renders as a blank picker.
    ///
    /// A `values` table wins where a parameter writes both: it says strictly
    /// more (the same values, plus what each means), and no catalogue
    /// parameter disagrees between the two.
    pub fn code_table(&self) -> Vec<(String, String)> {
        let table = self.value_table();
        if !table.is_empty() {
            return table;
        }
        // `allowed` is `enum` by another name, with the words beside it.
        let Some(serde_yaml::Value::Sequence(values)) = self
            .extensions
            .get("enum")
            .or_else(|| self.extensions.get("allowed"))
        else {
            return Vec::new();
        };
        let labels = self
            .extensions
            .get("labels")
            .and_then(|l| l.as_sequence())
            .filter(|labels| labels.len() == values.len());
        values
            .iter()
            .enumerate()
            .filter_map(|(at, value)| {
                let raw = scalar_to_string(value)?;
                let label = labels.and_then(|l| scalar_to_string(&l[at]));
                Some((raw.clone(), label.unwrap_or(raw)))
            })
            .collect()
    }
}

/// A `payload_formats:` entry: how to read one returned value.
#[derive(Debug, Clone, Deserialize)]
pub struct PayloadFormat {
    #[serde(default)]
    pub description: Option<String>,
    /// Separator, when the value is several fields packed into one string.
    ///
    /// Declared rather than inferred: "split on `|` and take field 0" was
    /// prose for as long as this format has been documented, and prose is not
    /// something a decoder can follow. A payload with no delimiter is the
    /// whole value.
    #[serde(default)]
    pub delimiter: Option<String>,
    #[serde(default)]
    pub fields: Vec<PayloadFormatField>,
    /// Meaning of each value, for an enumerated payload.
    #[serde(default)]
    pub values: Option<serde_yaml::Value>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

impl PayloadFormat {
    /// Pull one field out of a raw returned value.
    ///
    /// With no delimiter the value is returned whole. With one, the field at
    /// `index` is taken — a short payload yields `None` rather than a
    /// plausible-looking wrong column, because firmware that answers with the
    /// short form is exactly the case this exists for.
    pub fn field_value<'a>(&self, raw: &'a str, index: usize) -> Option<&'a str> {
        let Some(delimiter) = self.delimiter.as_deref().filter(|d| !d.is_empty()) else {
            return Some(raw);
        };
        raw.split(delimiter).nth(index)
    }

    /// The value carrying this payload's own reading: field index 0 when the
    /// format declares fields, else the whole value.
    pub fn primary_value<'a>(&self, raw: &'a str) -> Option<&'a str> {
        self.field_value(raw, 0)
    }

    pub fn value_table(&self) -> Vec<(String, String)> {
        value_table(self.values.as_ref())
    }
}

/// One field of a delimited payload.
#[derive(Debug, Clone, Deserialize)]
pub struct PayloadFormatField {
    pub name: String,
    #[serde(default)]
    pub index: Option<usize>,
    #[serde(default)]
    pub unit: Option<String>,
    #[serde(default)]
    pub scale: Option<f64>,
    #[serde(default)]
    pub value_offset: Option<f64>,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// Normalize a YAML code table to (raw, label) string pairs.
///
/// Keys are compared as strings throughout because the catalogue writes them
/// both ways and means the same thing by both: `ember-mug` writes bare
/// integers, `wemo-devices` quotes them, and a consumer that honoured only one
/// spelling would silently render half the catalogue's enumerations as raw
/// numbers.
pub(crate) fn value_table(values: Option<&serde_yaml::Value>) -> Vec<(String, String)> {
    let Some(serde_yaml::Value::Mapping(map)) = values else {
        return Vec::new();
    };
    map.iter()
        .filter_map(|(key, label)| Some((scalar_to_string(key)?, scalar_to_string(label)?)))
        .collect()
}

/// A YAML scalar as the string a spec author wrote, or `None` for anything
/// that is not a scalar.
pub(crate) fn scalar_to_string(value: &serde_yaml::Value) -> Option<String> {
    match value {
        serde_yaml::Value::String(s) => Some(s.clone()),
        serde_yaml::Value::Number(n) => Some(n.to_string()),
        serde_yaml::Value::Bool(b) => Some(b.to_string()),
        _ => None,
    }
}

/// A declared sensor or control surface.
///
/// Field set is deliberately small and every field but `name` is optional:
/// across the spec catalogue these blocks are written by hand and vary, so a
/// missing `unit` or an unfamiliar `platform` must not fail the whole parse.
/// Unrecognized keys sweep into `extensions` for the same reason.
#[derive(Debug, Clone, Deserialize)]
pub struct Entity {
    pub name: String,
    /// Machine-stable semantic token from the schema's documented vocabulary
    /// (`ok`, `volume_up`, `start`, `stop`, …), so a curated layout — a
    /// remote grid, a treadmill card — can place this entity without
    /// matching its English display name. Optional; `name` stays the human
    /// label and the uniqueness handle.
    #[serde(default)]
    pub key: Option<String>,
    #[serde(default)]
    pub platform: Option<String>,
    #[serde(default)]
    pub device_class: Option<String>,
    /// Material Design Icons name (`mdi:heat-wave`) the spec asks for when
    /// `device_class` does not already imply the right picture — Gerbing's
    /// heat *level* is a percentage with no device_class that says "this
    /// warms you up". Advisory: a consumer that cannot draw MDI falls back to
    /// what it derives from `platform`/`device_class`.
    #[serde(default)]
    pub icon: Option<String>,
    /// Display rounding, as the smallest increment worth showing (`0.1` = one
    /// decimal, `1.0` = whole numbers).
    ///
    /// A presentation rule, not a decode rule: it never changes the value,
    /// only how many digits of it are honest to print. Distinct from
    /// [`Self::step`], which is how finely a control may be *set* — a
    /// thermostat settable in whole degrees can still report tenths.
    #[serde(default)]
    pub precision: Option<f64>,
    #[serde(default)]
    pub unit: Option<String>,
    #[serde(default)]
    pub state_characteristic: Option<String>,
    /// Endpoint the state call is made against, for an entity on a device with
    /// no GATT. The network counterpart of [`Self::state_characteristic`].
    ///
    /// Advisory: it is the conventional path, and a client should still
    /// resolve the real one from the device's own service list. Wemo ports and
    /// control-URL spellings both move across firmware generations.
    #[serde(default)]
    pub state_endpoint: Option<String>,
    /// Name of the action whose reply carries this entity's state, from the
    /// spec's own `http_endpoints`/command vocabulary.
    #[serde(default)]
    pub state_command: Option<String>,
    /// MQTT topic this entity's state arrives on, for a device that PUSHES its
    /// readings rather than answering a poll — a Roomba's `delta`, a Dyson's
    /// status topic.
    ///
    /// The sibling of [`Self::state_command`], not a spelling of it: there is
    /// no request whose reply is the value, so a resolver that only knows
    /// `state_command` cannot express this entity at all. `state_mapping.value`
    /// is then a dotted path into the topic's payload rather than into a
    /// response body.
    #[serde(default)]
    pub state_topic: Option<String>,
    /// A SECOND [`Self::state_topic`] for the same reading, on exactly the
    /// terms a command's [`SpecCommand::path_fallback`] carries: read the
    /// primary, and fall back only when the device answers that it is not
    /// there (an HTTP 404). For one family whose firmware generations name
    /// the same entity differently — never for two genuinely different
    /// readings, which are two entities.
    #[serde(default)]
    pub state_topic_fallback: Option<String>,
    /// Where the reading sits inside what `state_command` returns, when the
    /// returned value is a structure rather than the value itself.
    #[serde(default)]
    pub state_path: Option<String>,
    /// Where a `select` gets options the spec cannot enumerate because they
    /// live on the device — Roku's installed channels. Fetch the named
    /// endpoint; every element with `item`'s local name is one option, the
    /// `value` attribute its raw value, the element text its label.
    #[serde(default)]
    pub options_source: Option<QuerySource>,
    /// Where a dynamically-optioned `select` reads which option is current,
    /// in [`Self::options_source`]'s exact shape. An element without the
    /// value attribute means no option is current (Roku's home screen).
    #[serde(default)]
    pub state_source: Option<QuerySource>,
    /// Characteristic the entity's writes target when it differs from
    /// `state_characteristic` (spider-farmer's grow light) — and the first
    /// place role commands are looked up when resolving control bindings.
    #[serde(default)]
    pub command_characteristic: Option<String>,
    /// Role → command-name bindings, e.g. `turn_on: power_on` on a switch or
    /// `set_brightness: set_tail_brightness` on a light. Values are untyped
    /// because some specs put prose here instead of a command name (ember's
    /// "restore previous nonzero target temperature"); resolution treats a
    /// value that names no declared command as absent.
    #[serde(default)]
    pub commands: HashMap<String, serde_yaml::Value>,
    /// Advisory capability tags on control entities (`brightness`, `color`,
    /// `on_off`, ...). Untyped for the same tolerance reason as `commands`;
    /// use [`Entity::has_feature`] to query.
    #[serde(default)]
    pub features: Vec<serde_yaml::Value>,
    /// Smallest settable value for a `number` control, in the entity's `unit`
    /// — i.e. *after* the bound field's scale/value_offset, because this
    /// describes the control a user sees rather than the byte on the wire.
    #[serde(default)]
    pub min: Option<f64>,
    /// Largest settable value, in the same decoded terms as [`Self::min`].
    #[serde(default)]
    pub max: Option<f64>,
    /// Control granularity in `unit` terms — the device's real resolution,
    /// which decides whether the UI can express every state it can hold.
    #[serde(default)]
    pub step: Option<f64>,
    /// `climate` spelling of [`Self::min`]/[`Self::max`]/[`Self::step`].
    /// Hotwired's heated gear declares its 0-10 heat level this way.
    #[serde(default)]
    pub min_temp: Option<f64>,
    #[serde(default)]
    pub max_temp: Option<f64>,
    #[serde(default)]
    pub temp_step: Option<f64>,
    /// Maps entity roles onto the named fields of the characteristic's
    /// `format:` block — e.g. `value: battery_percent` for a sensor, or
    /// `is_on: power_state` for a light. Left untyped because the key set
    /// differs per platform. On an instanced HTTP entity the values are
    /// dotted JSON paths that resolve inside one child's object
    /// (`is_on: state.on`).
    #[serde(default)]
    pub state_mapping: HashMap<String, serde_yaml::Value>,
    /// Declares this entity a template stamped out per child behind a hub:
    /// the `state_command` reply is a JSON object keyed by child id, and
    /// each id fills the like-named `instance:` parameter of the bound
    /// commands. Tolerantly parsed — a block this crate cannot read yields
    /// `None`, and the entity degrades to a non-instanced one that resolves
    /// no readings, which is the schema's own documented fallback.
    #[serde(default, deserialize_with = "de_instances")]
    pub instances: Option<EntityInstances>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// The `instances:` block of a hub-child template entity.
#[derive(Debug, Clone, Deserialize)]
pub struct EntityInstances {
    /// Name of the identifier the state reply is keyed by — and of the
    /// `instance:` parameter the bound commands substitute it into. The
    /// shared name is the coupling.
    pub keyed_by: String,
    /// Dotted path, inside one child's object, to its human-facing name.
    /// Absent means callers fall back to the bare id.
    #[serde(default)]
    pub label_path: Option<String>,
    /// Dotted path to the ARRAY of children, when they are a nested array
    /// rather than the reply's top-level object. A Kasa power strip carries its
    /// outlets at `system.get_sysinfo.children`; a Hue bridge keys the reply
    /// itself by light id, so it leaves this absent. When it resolves to
    /// nothing (a single-outlet plug has no `children`), the entity enumerates
    /// no children — the caller then falls back to the plain switch.
    #[serde(default)]
    pub children_path: Option<String>,
    /// Field inside one array element that carries its id, when the id is a
    /// member rather than a map key. Kasa's children hold theirs in `id`. Only
    /// consulted alongside [`children_path`]; the object-keyed shape takes the
    /// id from the map key.
    #[serde(default)]
    pub id_field: Option<String>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// Tolerant `instances:` deserializer: a block whose shape this crate cannot
/// read yields `None` instead of failing the spec — the schema's documented
/// fallback for a consumer that predates the key. A consumer that DOES know
/// the key must not be stricter, so a future spec extending the block still
/// loads here.
fn de_instances<'de, D>(deserializer: D) -> Result<Option<EntityInstances>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw = Option::<serde_yaml::Value>::deserialize(deserializer)?;
    Ok(raw.and_then(|value| serde_yaml::from_value(value).ok()))
}

impl Entity {
    /// The decoded field carrying this entity's reading.
    ///
    /// A characteristic's `format:` block can decode several fields from one
    /// payload (battery percent alongside a status byte, say); `state_mapping`
    /// says which one is the value. When a spec omits the mapping the caller
    /// falls back to the first decoded field, which is the common single-field
    /// case.
    pub fn value_field(&self) -> Option<&str> {
        self.state_mapping.get("value").and_then(|v| v.as_str())
    }

    /// A second place to find this entity's reading, for a device family
    /// whose firmware generations answer under different names
    /// (`state_mapping.value_fallback`), with the multiplier that turns it
    /// into the primary's unit.
    ///
    /// A Kasa HS110 hardware v1 reports `voltage_mv` where every later plug
    /// reports `voltage`: the same reading, a thousand times larger. Read
    /// only when the primary path is absent from the reply — never as a
    /// second opinion on a value that is there. `None` for a fallback that
    /// names no path, or a scale that is not a number (a typo must not turn
    /// millivolts into volts by defaulting to 1).
    pub fn value_fallback(&self) -> Option<(&str, f64)> {
        let fallback = self.state_mapping.get("value_fallback")?;
        let path = fallback.get("path")?.as_str()?;
        let scale = match fallback.get("scale") {
            Some(scale) => scale.as_f64()?,
            None => 1.0,
        };
        Some((path, scale))
    }

    /// Multiplier applied to the decoded value before display.
    ///
    /// Devices commonly report a fixed-point integer — Ember's mug sends
    /// centidegrees, so `5320` means 53.20 °C — and the spec carries the
    /// conversion as `state_mapping.scale`. Keeping it in the spec is the whole
    /// point: the scaling for a new device arrives as data, not as a patch.
    pub fn value_scale(&self) -> Option<f64> {
        self.state_mapping.get("scale")?.as_f64()
    }

    /// The command name bound to a control role (`turn_on`, `set_brightness`,
    /// ...), when the spec declares one and it is a plain string. Prose values
    /// (ember's switch describes behaviour instead of naming a command) come
    /// back too — the caller decides whether the string names a real command.
    pub fn command_for_role(&self, role: &str) -> Option<&str> {
        self.commands.get(role)?.as_str()
    }

    /// A role bound in the mapping form, `{command: name, values: {param:
    /// number, ...}}`: the command, and the parameter values the role always
    /// sends with it (the Lumalou's `turn_on` is `set_light_color` with
    /// `color: 0`). `None` for a plain binding, and for a mapping whose
    /// values are not all numbers — a binding this build cannot fill in
    /// exactly resolves nothing rather than half of it.
    pub fn command_with_values_for_role(&self, role: &str) -> Option<(&str, Vec<(String, f64)>)> {
        let binding = self.commands.get(role)?.as_mapping()?;
        let command = binding.get("command")?.as_str()?;
        let values = match binding.get("values") {
            None => Vec::new(),
            Some(values) => {
                let mut out = Vec::new();
                for (name, value) in values.as_mapping()? {
                    out.push((name.as_str()?.to_string(), value.as_f64()?));
                }
                out
            }
        };
        Some((command, values))
    }

    /// Whether the entity's advisory `features:` list carries a tag.
    pub fn has_feature(&self, feature: &str) -> bool {
        self.features.iter().any(|f| f.as_str() == Some(feature))
    }

    /// The decoded value that means "on" for a switch/binary_sensor
    /// (`state_mapping.on_value`). Ember's charging-base sensor reads a status
    /// byte where exactly 1 means docked.
    pub fn on_value(&self) -> Option<i64> {
        self.state_mapping.get("on_value")?.as_i64()
    }

    /// True when `state_mapping.on_when: nonzero` — any nonzero reading means
    /// "on". Ember's temperature-control switch is on whenever the target
    /// temperature is set at all.
    pub fn on_when_nonzero(&self) -> bool {
        self.state_mapping
            .get("on_when")
            .and_then(|v| v.as_str())
            .is_some_and(|s| s == "nonzero")
    }

    /// The decoded field carrying a light's power state
    /// (`state_mapping.is_on`).
    pub fn is_on_field(&self) -> Option<&str> {
        self.state_mapping.get("is_on")?.as_str()
    }

    /// The decoded field carrying a light's brightness
    /// (`state_mapping.brightness`).
    pub fn brightness_field(&self) -> Option<&str> {
        self.state_mapping.get("brightness")?.as_str()
    }

    /// Smallest settable value, accepting either the `number` spelling or the
    /// `climate` one.
    pub fn setpoint_min(&self) -> Option<f64> {
        self.min.or(self.min_temp)
    }

    /// Largest settable value, in the same decoded terms as
    /// [`Self::setpoint_min`].
    pub fn setpoint_max(&self) -> Option<f64> {
        self.max.or(self.max_temp)
    }

    /// Control granularity, in the same decoded terms as
    /// [`Self::setpoint_min`].
    pub fn setpoint_step(&self) -> Option<f64> {
        self.step.or(self.temp_step)
    }

    /// The `select` options this entity offers, as (raw, label) pairs in
    /// declaration order (`state_mapping.options`).
    ///
    /// Only a mapping counts. A bare list of labels says which options exist
    /// but not which value each one is, and a picker that cannot say what to
    /// send is not a control.
    ///
    /// A sensor may also write its codes straight into the mapping
    /// (`2: "startup"` beside `value: "fire_state"`).
    pub fn options(&self) -> Vec<(String, String)> {
        let table = value_table(self.state_mapping.get("options"));
        if !table.is_empty() || self.platform.as_deref() != Some("sensor") {
            return table;
        }
        let mut codes: Vec<(i64, String)> = self
            .state_mapping
            .iter()
            .filter_map(|(key, label)| Some((key.parse().ok()?, scalar_to_string(label)?)))
            .collect();
        codes.sort_by_key(|(code, _)| *code);
        codes
            .into_iter()
            .map(|(code, label)| (code.to_string(), label))
            .collect()
    }

    /// The label this entity shows for a raw reading, when it declares a code
    /// table. An unlisted value gets `None` — a Crock-Pot mode this table does
    /// not know must read as unknown, never fold into the first entry.
    pub fn option_label(&self, raw: &str) -> Option<String> {
        self.options()
            .into_iter()
            .find(|(value, _)| value == raw)
            .map(|(_, label)| label)
    }

    /// The decoded fields carrying a light's color, in red/green/blue order
    /// (`state_mapping.color_rgb: {red: ..., green: ..., blue: ...}`).
    pub fn color_rgb_fields(&self) -> Option<[String; 3]> {
        let map = self.state_mapping.get("color_rgb")?.as_mapping()?;
        let get = |key: &str| {
            map.get(serde_yaml::Value::String(key.to_string()))?
                .as_str()
                .map(str::to_owned)
        };
        Some([get("red")?, get("green")?, get("blue")?])
    }
}

impl DeviceSpec {
    /// Find a characteristic by UUID across all services (case-insensitive).
    /// Uses `eq_ignore_ascii_case` so neither side allocates a normalized
    /// copy — UUID strings are pure ASCII so this is correct and cheap.
    pub fn find_characteristic(&self, uuid: &str) -> Option<(&Service, &Characteristic)> {
        self.find_characteristic_where(uuid, |_| true)
    }

    /// Find a characteristic by UUID, preferring a declaration that satisfies
    /// `prefer` and falling back to the first match.
    ///
    /// A UUID usually appears once, but hand-authored specs sometimes declare
    /// the same characteristic twice with different detail:
    /// `airthings-wave-family` lists the SIG temperature and humidity
    /// characteristics in two places, and only the second carries a `format:`
    /// block. Taking the first match blindly lets the stub shadow the real
    /// declaration, and the reading then reports "no format block" — which is
    /// indistinguishable from a genuinely undocumented characteristic.
    pub(crate) fn find_characteristic_where(
        &self,
        uuid: &str,
        prefer: impl Fn(&Characteristic) -> bool,
    ) -> Option<(&Service, &Characteristic)> {
        let mut fallback = None;
        for service in &self.services {
            for characteristic in &service.characteristics {
                if !characteristic.uuid.eq_ignore_ascii_case(uuid) {
                    continue;
                }
                if prefer(characteristic) {
                    return Some((service, characteristic));
                }
                fallback.get_or_insert((service, characteristic));
            }
        }
        fallback
    }

    /// Find a characteristic by UUID, preferring one that carries the byte
    /// layout needed to decode a reading.
    pub fn find_decodable_characteristic(&self, uuid: &str) -> Option<(&Service, &Characteristic)> {
        self.find_characteristic_where(uuid, |c| c.format.is_some())
    }

    /// [`Self::find_decodable_characteristic`], confined to one service when
    /// the caller knows it. The decode-side twin of
    /// [`Self::find_writable_characteristic_in`], with the same fallback.
    pub(crate) fn find_decodable_characteristic_in(
        &self,
        service_uuid: Option<&str>,
        char_uuid: &str,
    ) -> Option<(&Service, &Characteristic)> {
        match service_uuid {
            Some(scope) => self.find_characteristic_in(scope, char_uuid, |c| c.format.is_some()),
            None => self.find_decodable_characteristic(char_uuid),
        }
    }

    /// Find a characteristic by UUID, preferring one that declares commands.
    /// The write-path mirror of [`Self::find_decodable_characteristic`].
    pub fn find_writable_characteristic(&self, uuid: &str) -> Option<(&Service, &Characteristic)> {
        self.find_characteristic_where(uuid, |c| c.commands.is_some())
    }

    /// The `http_endpoints` entry named `name`, out of the untyped extension
    /// block. Endpoints stay untyped — each transport reads two or three keys
    /// and the catalogue's entries vary widely — so this hands back the raw
    /// value for the caller to pick from.
    pub fn http_endpoint(&self, name: &str) -> Option<&serde_yaml::Value> {
        self.extensions
            .get("http_endpoints")?
            .as_sequence()?
            .iter()
            .find(|entry| entry.get("name").and_then(|n| n.as_str()) == Some(name))
    }

    /// [`Self::find_writable_characteristic`], confined to one service.
    ///
    /// Characteristic UUIDs repeat across services (vendor channels reuse
    /// 0xFFE1-style UUIDs, and one spec can bind the same UUID to different
    /// command tables per service), so a caller that knows which service it
    /// means — the group runner carries the resolved action's own pair — must
    /// not be answered from a twin under another service. Matching accepts
    /// short and long spellings of the same SIG-assigned UUID, since callers
    /// hand back what discovery reported.
    pub fn find_writable_characteristic_in(
        &self,
        service_uuid: &str,
        char_uuid: &str,
    ) -> Option<(&Service, &Characteristic)> {
        self.find_characteristic_in(service_uuid, char_uuid, |c| c.commands.is_some())
    }

    /// The body of both `*_characteristic_in` lookups: the characteristic in
    /// `service_uuid` (any spelling of it), preferring one `prefer` accepts.
    fn find_characteristic_in(
        &self,
        service_uuid: &str,
        char_uuid: &str,
        prefer: impl Fn(&Characteristic) -> bool,
    ) -> Option<(&Service, &Characteristic)> {
        let target = crate::protocol::profiles::normalize_uuid(service_uuid);
        let mut fallback = None;
        for service in &self.services {
            if crate::protocol::profiles::normalize_uuid(&service.uuid) != target {
                continue;
            }
            for characteristic in &service.characteristics {
                if !characteristic.uuid.eq_ignore_ascii_case(char_uuid) {
                    continue;
                }
                if prefer(characteristic) {
                    return Some((service, characteristic));
                }
                fallback.get_or_insert((service, characteristic));
            }
        }
        if fallback.is_some() {
            return fallback;
        }

        // Some protocols cannot know their containing service UUID until a
        // real discovery. Falling back is safe only when the characteristic
        // identifies exactly one declaration; repeated UUIDs stay scoped.
        let mut candidates = self.services.iter().filter_map(|service| {
            service
                .characteristics
                .iter()
                .find(|characteristic| characteristic.uuid.eq_ignore_ascii_case(char_uuid))
                .map(|characteristic| (service, characteristic))
        });
        let first = candidates.next()?;
        candidates.next().is_none().then_some(first)
    }

    /// Entities that actually bind to a characteristic in this spec.
    ///
    /// Specs are hand-authored and some declare an entity whose
    /// `state_characteristic` is absent from `services` (or omit the field
    /// entirely). Those can never produce a reading, so they are filtered here
    /// rather than surfaced as a control that never updates.
    pub fn resolved_entities(&self) -> Vec<(&Entity, &Characteristic)> {
        self.entities
            .iter()
            .filter_map(|entity| {
                let uuid = entity.state_characteristic.as_deref()?;
                let (_, characteristic) = self.find_decodable_characteristic(uuid)?;
                Some((entity, characteristic))
            })
            .collect()
    }
}

/// Device metadata and identification.
///
/// `deny_unknown_fields` was dropped here after vendoring the full catalogue:
/// it rejected 70 of 71 upstream specs outright, over descriptive keys the BLE
/// path never reads (`discovery`, `setup`, `model`, `transport`, `type`, …).
/// Losing a whole device because it documents its own setup steps
/// is far worse than missing a typo, and the catalogue is meant to be refreshed
/// as data — a new descriptive key upstream must not require a Rust change.
///
/// Unknown keys sweep into `extensions`, matching [`DeviceSpec`]. The named
/// optional fields below are kept typed because something reads them:
/// `variants` (a device family sharing UUIDs but differing in commands) and
/// admore's bespoke `protobuf` / `state_machine` / `version_fields`. Typo
/// detection still applies on the protocol-execution structs further down,
/// where a wrong key would actually change behaviour.
#[derive(Debug, Clone, Deserialize)]
pub struct DeviceInfo {
    pub name: String,
    pub manufacturer: String,
    pub manufacturer_status: ManufacturerStatus,
    pub protocol: Protocol,
    /// Broad device class from the schema's closed vocabulary — `light`,
    /// `display`, `sensor`, `motor`, `switch`, `lock`, `tv`, `printer`, and so
    /// on. Promoted out of `extensions` because it is what a consumer draws:
    /// the app's scan list picks a device's icon from it, so without one a
    /// documented device is rendered with the same anonymous radio glyph as a
    /// stranger's earbuds.
    ///
    /// Kept as a `String` rather than a Rust enum on purpose. The vocabulary is
    /// owned by the spec schema and will grow there first, and a consumer that
    /// refuses to parse a spec because it has not heard of `camera` yet loses
    /// the device entirely — where one that carries the string through loses
    /// only the icon. Optional for the same reason: a spec pack cached by an
    /// older build, or one still being written, must keep loading.
    #[serde(default)]
    pub category: Option<String>,
    /// Ordered domain/kind/subtype classification used by measurement surfaces.
    #[serde(default)]
    pub category_hierarchy: Vec<String>,
    /// Finer-grained glyph token than `category` (`nas`, `power-strip`, `phone`,
    /// `ip-camera`, `router`, …). Kept a `String` for the same
    /// forward-compat reason as `category`: the resolver owns the table, and an
    /// unknown token falls back to the category icon rather than losing the
    /// device. See the Dart `DevicePictogram` resolver.
    #[serde(default)]
    pub pictogram: Option<String>,
    /// URL template to the device's OWN admin page, with `{address}` for the
    /// discovered host (`https://{address}:5001/`, `http://{address}/webfig/`).
    /// A recognise-only device (see `integration`) can still hand the user off
    /// to the vendor's UI even when this app drives nothing.
    #[serde(default)]
    pub admin_url: Option<String>,
    /// How this app relates to the device: `supported` (default — it can be
    /// driven) vs `identify_only` (recognised and handed off via `admin_url` /
    /// a companion app, but not controlled). Kept a `String` for the same
    /// forward-compat reason as `category`. Absent means `supported`.
    #[serde(default)]
    pub integration: Option<String>,
    /// A known, named security problem with this device — a shared BLE key, a
    /// replayable command, or a device that should not be trusted at all (a
    /// card skimmer). Surfaced to the user as a warning ahead of any control
    /// surface. See [`SecurityAdvisory`].
    #[serde(default)]
    pub security_advisory: Option<SecurityAdvisory>,
    /// A physical-safety hazard in OPERATING the device — distinct from a
    /// security flaw. Unlike [`SecurityAdvisory`] it does not suppress control;
    /// the consumer keeps the controls and shows a persistent banner around
    /// them (an IPL handset can permanently burn skin). See [`SafetyAdvisory`].
    #[serde(default)]
    pub safety_advisory: Option<SafetyAdvisory>,
    /// Whether a host Bluetooth stack's own GATT client can drive this
    /// device, one verdict per stack (`device.host_compatibility`). Promoted
    /// out of `extensions` because the Linux BLE path routes on it: a device
    /// bluetoothd cannot enumerate but a raw ATT channel can is taken direct
    /// from its FIRST connect, rather than after bluetoothd has stalled on it
    /// for 32 s once. See [`DeviceInfo::bluez_raw_att`].
    ///
    /// Read one entry at a time, like `initialization`: an entry that does
    /// not parse is dropped, and the rest — and the device — stay. A lost
    /// entry costs only the pre-route (the runtime stall detector still
    /// catches the device); a failed parse would cost the device.
    #[serde(default, deserialize_with = "tolerant_host_compatibility")]
    pub host_compatibility: Vec<HostCompatibility>,
    pub notes: Option<String>,
    pub identification: Option<Identification>,
    /// Device variants sharing service UUIDs but differing in command sets.
    #[serde(default)]
    pub variants: Option<serde_yaml::Value>,
    /// Protobuf schema description (admore): message/enum types over NUS.
    #[serde(default)]
    pub protobuf: Option<serde_yaml::Value>,
    /// Connection/UI state-machine description (admore).
    #[serde(default)]
    pub state_machine: Option<serde_yaml::Value>,
    /// Version-field catalogue reported by the device (admore).
    #[serde(default)]
    pub version_fields: Option<serde_yaml::Value>,
    /// Descriptive keys the catalogue carries but this core does not execute —
    /// `discovery`, `setup`, `model`, `transport`, `type`, and whatever
    /// upstream adds next. Preserved verbatim so nothing is lost.
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// One condition on a device's mDNS TXT records — `identification.mdns_txt_match`
/// and `discovery.methods[].mdns.txt_match` share this shape and meaning.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct TxtMatch {
    /// The TXT key, spelled as the device publishes it (case-sensitive).
    pub key: String,
    /// `exact` (default) | `prefix` | `contains` | `regex` | `present` |
    /// `absent`. Unknown spellings are kept verbatim and never match.
    #[serde(rename = "match", default)]
    pub kind: Option<String>,
    #[serde(default)]
    pub value: Option<String>,
}

/// A `discovery.methods[].ble.local_name` matcher: how to compare its value
/// against an advertised BLE local name.
///
/// Two spellings, because the catalogue uses both: `value` for one needle
/// (what the schema documents) and `values` for a list any of which matches
/// — the form the Inkbird, Gerbing and Omron families are written with,
/// where a single `contains` needle could not cover their rebadged names.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct NameMatch {
    /// `prefix` (default) | `exact` | `contains` | `regex`.
    #[serde(rename = "match", default)]
    pub kind: Option<String>,
    #[serde(default)]
    pub value: Option<String>,
    #[serde(default)]
    pub values: Option<Vec<String>>,
}

/// A `discovery.methods[].ble.manufacturer_data` matcher: the shape of the
/// manufacturer-specific payload a device advertises under a company id.
///
/// `pattern` is hex over the PAYLOAD — the bytes after the two little-endian
/// company-id bytes, which is how every stack this app reads reports a record
/// (BlueZ keys `ManufacturerData` by company id, flutter_blue_plus likewise,
/// and [`ResolutionAdvertisement`] indexes from the same origin). The schema
/// states the origin because the catalogue once measured it from both, and
/// the four specs squatting company id 21076 differ in nothing but the two
/// bytes after it: a reader counting from the wrong end matches all four or
/// none.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct ManufacturerDataMatch {
    pub company_id: u16,
    /// Further ids this matcher accepts as equivalent to `company_id` —
    /// alternatives, as in the identification block.
    #[serde(default)]
    pub additional_company_ids: Option<Vec<u16>>,
    /// `prefix` (default) | `exact` | `masked`. Kept verbatim: a spelling
    /// this build does not know is never treated as the looser `prefix`.
    #[serde(rename = "match", default)]
    pub kind: Option<String>,
    #[serde(default)]
    pub pattern: Option<String>,
    #[serde(default)]
    pub mask: Option<String>,
}

impl ManufacturerDataMatch {
    /// Every company id this matcher covers, primary first, deduplicated in
    /// declaration order.
    pub fn company_ids(&self) -> Vec<u16> {
        let mut ids = vec![self.company_id];
        for id in self.additional_company_ids.iter().flatten().copied() {
            if !ids.contains(&id) {
                ids.push(id);
            }
        }
        ids
    }

    /// Whether this matcher compares the START of the payload — the schema's
    /// default when `match` is absent. Used by the legacy prefix projection.
    pub fn is_prefix(&self) -> bool {
        self.kind.as_deref().is_none_or(|kind| kind == "prefix")
    }

    /// Evaluate the declared comparison against payload bytes (company id
    /// excluded). A malformed or unconstrained mask never supplies evidence.
    pub fn matches(&self, company_id: u16, payload: &[u8]) -> bool {
        if !self.company_ids().contains(&company_id) {
            return false;
        }
        let Some(pattern) = self.pattern_bytes() else {
            return false;
        };
        match self.kind.as_deref().unwrap_or("prefix") {
            "prefix" => payload.starts_with(&pattern),
            "exact" => payload == pattern,
            "masked" => {
                let Some(mask) = self.mask.as_deref().and_then(parse_hex_bytes) else {
                    return false;
                };
                mask.len() == pattern.len()
                    && payload.len() >= pattern.len()
                    && mask.iter().any(|&byte| byte != 0)
                    && pattern
                        .iter()
                        .zip(&mask)
                        .zip(payload)
                        .all(|((&expected, &mask), &actual)| actual & mask == expected & mask)
            }
            _ => false,
        }
    }

    /// The declared `pattern` as bytes, or `None` when the matcher declares
    /// none, or declares one that is not whole bytes of hex.
    pub fn pattern_bytes(&self) -> Option<Vec<u8>> {
        parse_hex_bytes(self.pattern.as_deref()?)
    }
}

/// One `identification.service_data` entry: a service-data UUID, and what the
/// bytes after it hold. Loose without a `pattern`, strict with one.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct ServiceDataMatch {
    pub uuid: String,
    #[serde(default)]
    pub pattern: Option<String>,
    #[serde(default)]
    pub mask: Option<String>,
    #[serde(default)]
    pub offset: Option<u8>,
}

impl ServiceDataMatch {
    /// `(pattern, mask)` counted from the first byte after the UUID, both empty
    /// for a loose entry. `None` for one that could never be right: bad hex, a
    /// mask of another length, or a mask that reads nothing.
    pub fn shape(&self) -> Option<(Vec<u8>, Vec<u8>)> {
        let Some(pattern) = self.pattern.as_deref() else {
            return (self.mask.is_none()).then(Default::default);
        };
        let pattern = parse_hex_bytes(pattern)?;
        let mask = match self.mask.as_deref() {
            Some(mask) => parse_hex_bytes(mask)?,
            None => vec![0xFF; pattern.len()],
        };
        if mask.len() != pattern.len() || mask.iter().all(|&byte| byte == 0) {
            return None;
        }
        let mut from_start = vec![0; usize::from(self.offset.unwrap_or(0))];
        let mut reads = from_start.clone();
        from_start.extend(pattern);
        reads.extend(mask);
        Some((from_start, reads))
    }
}

/// Hex text to bytes, or `None` when it is not a whole number of bytes of hex.
///
/// Tolerates the spellings a hand-written catalogue reaches for — either
/// case, and `:`, `-` or a space between bytes — because a pattern that fails
/// to parse is a pattern that silently never matches, and the schema's
/// `^[0-9a-fA-F]+$` is the only guard upstream. Deliberately NOT tolerant of
/// an empty string: an empty prefix matches every record under its company
/// id, which is the bare company-id axis wearing a stronger tier's badge.
pub fn parse_hex_bytes(raw: &str) -> Option<Vec<u8>> {
    let nibbles: Vec<u8> = raw
        .chars()
        .filter(|c| !matches!(c, ':' | '-' | ' '))
        .map(|c| c.to_digit(16).map(|d| d as u8))
        .collect::<Option<_>>()?;
    let (pairs, rest) = nibbles.as_chunks::<2>();
    if pairs.is_empty() || !rest.is_empty() {
        return None;
    }
    Some(pairs.iter().map(|[hi, lo]| (hi << 4) | lo).collect())
}

/// One `discovery.methods[].udp_broadcast` block: a vendor's LAN probe, as the
/// spec states it.
///
/// Thirteen specs declare one of these and the app executed none of them — it
/// carried eight probes as Dart constants instead, so six devices whose spec
/// is complete were undiscoverable and adding a ninth meant editing a
/// 2700-line service. This is the block read as data, so the catalogue can
/// answer "what do I send, where, and what does the reply mean".
///
/// Deliberately tolerant: every field is optional and a malformed entry is
/// skipped rather than fatal, the same rule the rest of this block follows.
/// A spec that states only `port` and `passive_ok: true` is a device that
/// announces itself unprompted, which is a complete declaration.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct UdpBroadcastProbe {
    pub port: Option<u16>,
    /// Where the probe goes. A subnet broadcast (`255.255.255.255`) for most,
    /// but Aqara states a multicast group (`230.0.0.1`) in the same field, so
    /// this is an address rather than a flag.
    #[serde(default)]
    pub broadcast_address: Option<String>,
    /// The multicast group to send to INSTEAD of `broadcast_address` (Govee's
    /// LAN API and Yeelight's search use 239.255.255.250). The schema: "When
    /// present, `broadcast_address` is ignored". Unread, it was dropped by
    /// serde and the probe went to the broadcast address the device does not
    /// listen on.
    #[serde(default)]
    pub multicast_group: Option<String>,
    /// The port replies arrive on when it differs from `port` (Govee: probed
    /// on 4001, answers to 4002). A consumer must bind it before sending or
    /// it never hears the reply.
    #[serde(default)]
    pub listen_port: Option<u16>,
    /// The probe payload as hex. Absent means listen-only.
    #[serde(default)]
    pub probe_hex: Option<String>,
    /// Whether the device announces itself without being asked.
    #[serde(default)]
    pub passive_ok: Option<bool>,
    /// `json` | `json_xor` | `json_aes` | `tlv` | `binary` | `http` | `xml`,
    /// as the schema names them. Absent means the reply needs no decoding beyond
    /// what `identity_mapping` asks for.
    #[serde(default)]
    pub response_format: Option<String>,
    #[serde(default)]
    pub identity_mapping: Option<UdpIdentityMapping>,
    /// Conditions on the reply that narrow the probe from "a device speaking
    /// this protocol" to this spec's product, ANDed. Absent (or empty) means
    /// the probe says nothing about which product answered: a probe that any
    /// module of a chipset family answers (the Hi-Flying `HF-A11ASSISTHREAD`
    /// on 48899) is such a probe.
    #[serde(default)]
    pub response_match: Option<Vec<UdpResponseMatch>>,
    /// This spec is the CATCH-ALL for whatever answers the probe: it claims
    /// such a device only when no spec whose `response_match` held did — the
    /// `mdns.platform_fallback` rule, for a LAN protocol token. The generic
    /// Tuya spec is the case: every Tuya beacon is one, and a product spec
    /// narrowing the beacon to its `productKey` is the better answer.
    #[serde(default)]
    pub platform_fallback: Option<bool>,
}

/// Where a device found over SSDP says what its owner calls it. See
/// [`DeviceInfo::ssdp_name_queries`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SsdpNameQuery {
    /// The search targets whose answer earns the request.
    pub search_targets: Vec<String>,
    /// The path to GET, starting with a single `/`.
    pub path: String,
    /// Element names from the document's root to the one holding the name:
    /// `xml://device-info/user-device-name`, split.
    pub name_path: Vec<String>,
}

impl UdpBroadcastProbe {
    /// Whether the probe states anything a reply must carry to be this
    /// spec's device.
    pub fn declares_response_match(&self) -> bool {
        self.response_match
            .as_ref()
            .is_some_and(|conditions| !conditions.is_empty())
    }

    /// The `response_match` conditions a scan can check against a reply's
    /// parsed fields, as alternative AND-groups of (field, kind, value).
    ///
    /// Checkable means the condition reads a field this probe's own
    /// `identity_mapping` lifts: those are the fields a listener files on the
    /// device it reports, so their absence is an answer. A condition on any
    /// other part of the reply (a BiSecur `xml:protocol`, a Slingbox
    /// `binary:message_id`) is not something a reported device carries, and
    /// it stays the unexecuted prose it was rather than failing every reply.
    ///
    /// A lifted field is filed under its mapped `key` by the catalogue probe
    /// path and under the source's own name by a hand-written listener (the
    /// Tuya beacon's `productKey`), so where the two spellings differ both
    /// groups are returned; either holding is enough. Empty when nothing is
    /// checkable.
    pub fn checkable_response_match(&self) -> Vec<Vec<(String, String, String)>> {
        let Some(conditions) = self.response_match.as_ref() else {
            return Vec::new();
        };
        let lifted: Vec<&UdpIdentityField> = self
            .identity_mapping
            .iter()
            .flat_map(|m| m.stable_keys.iter().chain(m.display.iter()))
            .collect();
        let mut by_key = Vec::new();
        let mut by_source = Vec::new();
        for condition in conditions {
            let Some(field) = lifted
                .iter()
                .find(|f| f.source == condition.source && !f.name().is_empty())
            else {
                continue;
            };
            let raw = UdpIdentityField {
                source: field.source.clone(),
                key: None,
            }
            .name();
            for (group, key) in [(&mut by_key, field.name()), (&mut by_source, raw)] {
                group.push((key, condition.kind.clone(), condition.value.clone()));
            }
        }
        let mut groups = Vec::new();
        if !by_key.is_empty() {
            let differs = by_key != by_source;
            groups.push(by_key);
            if differs {
                groups.push(by_source);
            }
        }
        groups
    }
}

/// One `response_match` condition: where in the reply, how to compare, and
/// against what.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct UdpResponseMatch {
    /// The same `<dialect>:<key>` spelling as `identity_mapping` sources.
    pub source: String,
    /// `exact` | `prefix` | `contains` | `regex`.
    #[serde(rename = "match")]
    pub kind: String,
    pub value: String,
}

/// How to lift an identity out of a probe reply.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Default)]
pub struct UdpIdentityMapping {
    #[serde(default)]
    pub stable_keys: Vec<UdpIdentityField>,
    #[serde(default)]
    pub display: Option<UdpIdentityField>,
}

/// One field lifted from a reply: where it is, and what to call it.
///
/// `source` carries a dialect prefix — `json:<dotted.path>`, `tlv:<name>`,
/// `csv:<index>`, or the bare `payload` for a reply whose whole body is the
/// value. The catalogue uses all four today.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct UdpIdentityField {
    pub source: String,
    /// What to file the value under. Absent means the source's own last
    /// segment names it.
    #[serde(default)]
    pub key: Option<String>,
}

impl UdpIdentityField {
    /// The dialect and its argument: `json:a.b` -> `("json", "a.b")`, and a
    /// bare `payload` -> `("payload", "")`.
    pub fn dialect(&self) -> (&str, &str) {
        match self.source.split_once(':') {
            Some((prefix, rest)) => (prefix, rest),
            None => (self.source.as_str(), ""),
        }
    }

    /// What this field should be filed under: the stated key, else the last
    /// segment of the source path.
    pub fn name(&self) -> String {
        if let Some(key) = self.key.as_ref().filter(|k| !k.is_empty()) {
            return key.clone();
        }
        let (_, rest) = self.dialect();
        rest.rsplit('.').next().unwrap_or(rest).to_string()
    }
}

impl NameMatch {
    /// Every needle this matcher offers, singular and plural forms together.
    pub fn needles(&self) -> Vec<String> {
        self.value
            .iter()
            .cloned()
            .chain(self.values.iter().flatten().cloned())
            .filter(|needle| !needle.is_empty())
            .collect()
    }
}

impl DeviceInfo {
    /// Whether this spec says BlueZ's GATT client cannot drive the device but
    /// a raw ATT channel can — so a Linux consumer should own the ATT fixed
    /// channel from the first connect instead of handing the link to
    /// bluetoothd and waiting out its stall.
    ///
    /// True only for an entry that says all of it: `stack: bluez`, `status:
    /// incompatible`, `workaround: raw_att`, and no `variants`. A
    /// variant-scoped claim is left out on purpose: which variant a device is
    /// cannot be known before connecting (SwitchBot's Curtain and Curtain 3
    /// share one name prefix), and reading it as the whole family's would
    /// take every sibling BlueZ drives fine off BlueZ. Exact, case-sensitive
    /// comparisons for the same reason: a claim read wider than it was
    /// written costs working devices, one read narrower costs one stall.
    pub fn bluez_raw_att(&self) -> bool {
        self.host_compatibility.iter().any(|entry| {
            entry.stack == "bluez"
                && entry.status == "incompatible"
                && entry.workaround.as_deref() == Some("raw_att")
                && entry.variants.is_none()
        })
    }

    /// The `discovery.methods` entries, as raw YAML — the block this core
    /// otherwise preserves unexecuted.
    fn discovery_methods(&self) -> impl Iterator<Item = &serde_yaml::Value> {
        self.extensions
            .get("discovery")
            .and_then(|d| d.get("methods"))
            .and_then(|m| m.as_sequence())
            .into_iter()
            .flatten()
    }

    /// Every `udp_broadcast` probe this spec declares.
    ///
    /// A malformed entry is skipped rather than fatal: the block is advisory
    /// to every other reader of this core, and a spec whose probe cannot be
    /// parsed should still identify its device over mDNS or SSDP.
    pub fn udp_broadcast_probes(&self) -> Vec<UdpBroadcastProbe> {
        self.discovery_methods()
            .filter(|m| m.get("type").and_then(|t| t.as_str()) == Some("udp_broadcast"))
            .filter_map(|m| m.get("udp_broadcast"))
            .filter_map(|v| serde_yaml::from_value(v.clone()).ok())
            .collect()
    }

    /// Every `ssdp` discovery method that states a document of its own to read
    /// after a reply, and where in it the user's name for the device is.
    ///
    /// An SSDP reply names nothing: a Roku's says `roku:ecp` and an address,
    /// and "Living Room TV" is `user-device-name` in `/query/device-info`.
    ///
    /// Only targets the `identification` block also lists. A method may be
    /// asked with a target half the network answers (hisense-vidaa's
    /// `MediaRenderer:1`), and requesting one vendor's path from every
    /// renderer would be noise. A malformed entry is skipped, never fatal,
    /// and so is a name that is not read out of the document
    /// (sony-bravia's `jsonrpc://`).
    pub fn ssdp_name_queries(&self) -> Vec<SsdpNameQuery> {
        let identifying = self
            .identification
            .as_ref()
            .and_then(|i| i.ssdp_search_targets.as_deref())
            .unwrap_or_default();
        self.discovery_methods()
            .filter(|m| m.get("type").and_then(|t| t.as_str()) == Some("ssdp"))
            .filter_map(|m| m.get("ssdp"))
            .filter_map(|ssdp| {
                let path = ssdp.get("query_path")?.as_str()?.trim();
                // A path on the device that answered, never another host's:
                // `//elsewhere/x` is a network-path reference.
                if !path.starts_with('/') || path.starts_with("//") {
                    return None;
                }
                let location = ssdp.get("response_mapping")?.get("location")?;
                if location.get("action")?.as_str()? != "fetch_xml" {
                    return None;
                }
                let name_path: Vec<String> = location
                    .get("parse")?
                    .get("device_identity")?
                    .get("display")?
                    .get("source")?
                    .as_str()?
                    .strip_prefix("xml://")?
                    .split('/')
                    .map(str::to_string)
                    .collect();
                if name_path.iter().any(String::is_empty) {
                    return None;
                }
                let search_targets: Vec<String> = ssdp
                    .get("search_targets")?
                    .as_sequence()?
                    .iter()
                    .filter_map(|t| t.as_str())
                    .filter(|t| identifying.iter().any(|i| i.eq_ignore_ascii_case(t)))
                    .map(str::to_string)
                    .collect();
                (!search_targets.is_empty()).then(|| SsdpNameQuery {
                    search_targets,
                    path: path.to_string(),
                    name_path,
                })
            })
            .collect()
    }

    /// Every BLE local-name matcher the discovery block declares (one per
    /// `ble_scan` method that states a `local_name`). A malformed entry is
    /// skipped, never fatal — the block is advisory to every other reader.
    pub fn discovery_name_matchers(&self) -> Vec<NameMatch> {
        self.discovery_methods()
            .filter(|m| m.get("type").and_then(|t| t.as_str()) == Some("ble_scan"))
            .filter_map(|m| m.get("ble")?.get("local_name"))
            .filter_map(|v| serde_yaml::from_value(v.clone()).ok())
            .collect()
    }

    /// Every manufacturer-data matcher the discovery block declares (one per
    /// `ble_scan` method that states a `manufacturer_data`). A malformed
    /// entry — a company id written as a string, say — is skipped, never
    /// fatal, on the same grounds as [`Self::discovery_name_matchers`].
    pub fn discovery_manufacturer_matchers(&self) -> Vec<ManufacturerDataMatch> {
        self.discovery_methods()
            .filter(|m| m.get("type").and_then(|t| t.as_str()) == Some("ble_scan"))
            .filter_map(|m| m.get("ble")?.get("manufacturer_data"))
            .filter_map(|v| serde_yaml::from_value(v.clone()).ok())
            .collect()
    }

    /// The payload prefixes discovery declares, as `(company_id, bytes)`: one
    /// entry per company id a matcher covers, deduplicated in declaration
    /// order.
    ///
    /// Only a `match: prefix` matcher (the default) with a parseable
    /// `pattern` counts. An `exact` or `masked` matcher is left out rather
    /// than read as a prefix (the retained catalogue evaluates masks against
    /// the actual advertisement): reporting "the spec's declared shape held"
    /// when only its leading bytes were compared would be a claim the spec
    /// never made. A matcher with no pattern at all (Ember, Hyperice) is
    /// documentation of the company id, which the identification block
    /// already carries.
    pub fn discovery_manufacturer_prefixes(&self) -> Vec<(u16, Vec<u8>)> {
        let mut prefixes: Vec<(u16, Vec<u8>)> = Vec::new();
        for matcher in self.discovery_manufacturer_matchers() {
            if !matcher.is_prefix() {
                continue;
            }
            let Some(bytes) = matcher.pattern_bytes() else {
                continue;
            };
            for id in matcher.company_ids() {
                let entry = (id, bytes.clone());
                if !prefixes.contains(&entry) {
                    prefixes.push(entry);
                }
            }
        }
        prefixes
    }

    /// The masked payload shapes discovery declares, as `(company_id,
    /// pattern, mask)`: the `match: masked` sibling of
    /// [`Self::discovery_manufacturer_prefixes`], one entry per company id.
    ///
    /// Only shapes [`ManufacturerDataMatch::matches`] could ever accept: a
    /// mask that does not parse, is not the pattern's length or compares no
    /// bit is left out.
    pub fn discovery_manufacturer_masks(&self) -> Vec<(u16, Vec<u8>, Vec<u8>)> {
        let mut masks: Vec<(u16, Vec<u8>, Vec<u8>)> = Vec::new();
        for matcher in self.discovery_manufacturer_matchers() {
            if matcher.kind.as_deref() != Some("masked") {
                continue;
            }
            let (Some(pattern), Some(mask)) = (
                matcher.pattern_bytes(),
                matcher.mask.as_deref().and_then(parse_hex_bytes),
            ) else {
                continue;
            };
            if mask.len() != pattern.len() || mask.iter().all(|&byte| byte == 0) {
                continue;
            }
            for id in matcher.company_ids() {
                let entry = (id, pattern.clone(), mask.clone());
                if !masks.contains(&entry) {
                    masks.push(entry);
                }
            }
        }
        masks
    }

    /// The TXT-record condition groups this spec declares, each paired with
    /// the mDNS service type it governs (`None` = the identification block's
    /// own `mdns_service_type`).
    ///
    /// Narrowing is PER SERVICE TYPE, which is the whole subtlety: the
    /// ESPHome spec conditions `_http._tcp` on a `config_hash` record while
    /// claiming `_esphomelib._tcp` outright, and pooling the two would
    /// silently apply a web-server condition to the native API's service.
    /// Conditions AND within a group; a device satisfies a service type when
    /// ANY of its groups holds.
    pub fn mdns_txt_groups(&self) -> Vec<(Option<String>, Vec<TxtMatch>)> {
        let mut groups: Vec<(Option<String>, Vec<TxtMatch>)> = Vec::new();
        if let Some(conditions) = self
            .identification
            .as_ref()
            .and_then(|i| i.mdns_txt_match.as_ref())
            .filter(|c| !c.is_empty())
        {
            groups.push((None, conditions.clone()));
        }
        for method in self.discovery_methods() {
            if method.get("type").and_then(|t| t.as_str()) != Some("mdns") {
                continue;
            }
            let Some(mdns) = method.get("mdns") else {
                continue;
            };
            let Some(conditions) = mdns.get("txt_match") else {
                continue;
            };
            let Ok(parsed) = serde_yaml::from_value::<Vec<TxtMatch>>(conditions.clone()) else {
                continue;
            };
            if parsed.is_empty() {
                continue;
            }
            let service_type = mdns
                .get("service_type")
                .and_then(|t| t.as_str())
                .map(str::to_string);
            groups.push((service_type, parsed));
        }
        groups
    }

    /// The mDNS service types this spec is the CATCH-ALL for: it claims one
    /// only when no narrowed spec's conditions held for it
    /// (`discovery.methods[].mdns.platform_fallback`). `None` in the pair
    /// means the method stated no service type, so the identification
    /// block's own applies.
    pub fn mdns_fallback_types(&self) -> Vec<Option<String>> {
        self.discovery_methods()
            .filter(|m| m.get("type").and_then(|t| t.as_str()) == Some("mdns"))
            .filter_map(|m| m.get("mdns"))
            .filter(|mdns| {
                mdns.get("platform_fallback")
                    .and_then(|f| f.as_bool())
                    .unwrap_or(false)
            })
            .map(|mdns| {
                mdns.get("service_type")
                    .and_then(|t| t.as_str())
                    .map(str::to_string)
            })
            .collect()
    }

    /// Every SSDP search target this spec names, identification block first
    /// and then each `discovery.methods[].ssdp.search_targets` in declaration
    /// order, deduplicated case-insensitively.
    ///
    /// The schema puts a target in two places, exactly as it does an mDNS
    /// type, and reading only the first lost the specs that use only the
    /// second. hue-bridge and denon-avr-s720w do that ON PURPOSE: their
    /// targets are `upnp:rootdevice` and `MediaRenderer:1`, which every
    /// router and DLNA renderer answers, and listing them under
    /// `identification` once badged every UPnP root device a Hue bridge.
    /// Reading them here is safe because the matcher no longer lets such a
    /// target name anything by itself: a shared target admits a spec only
    /// when the spec's own OUI also holds (see `match_network_axes`), and
    /// otherwise the host stays what it is, a generic UPnP device.
    ///
    /// A method on another multicast port is left out. yeelight-wifi's
    /// `wifi_bulb` is asked on 1982, by its own transport; putting it in this
    /// list would only send a question on 1900 that nothing answers.
    pub fn ssdp_search_targets(&self) -> Vec<String> {
        let declared = self
            .identification
            .as_ref()
            .and_then(|i| i.ssdp_search_targets.as_ref())
            .into_iter()
            .flatten()
            .map(String::as_str)
            .chain(
                self.discovery_methods()
                    .filter(|m| m.get("type").and_then(|t| t.as_str()) == Some("ssdp"))
                    .filter_map(|m| m.get("ssdp"))
                    .filter(|ssdp| {
                        ssdp.get("multicast_port")
                            .and_then(|p| p.as_u64())
                            .is_none_or(|port| port == 1900)
                    })
                    .filter_map(|ssdp| ssdp.get("search_targets")?.as_sequence())
                    .flatten()
                    .filter_map(|t| t.as_str()),
            );
        let mut targets: Vec<String> = Vec::new();
        for target in declared {
            let target = target.trim();
            if target.is_empty() || targets.iter().any(|t| t.eq_ignore_ascii_case(target)) {
                continue;
            }
            targets.push(target.to_string());
        }
        targets
    }

    /// Every mDNS/DNS-SD service type this spec names, identification block
    /// first and then the discovery methods in declaration order.
    ///
    /// The schema puts a service type in TWO places — `identification
    /// .mdns_service_type` and each `discovery.methods[].mdns.service_type` —
    /// and reading only the first lost every spec that uses only the second.
    /// That is 34 of the vendored 187, including every `_miio._udp` Xiaomi,
    /// every `_arsdk._udp` Parrot, and the sixteen whose only type is
    /// `_http._tcp`: the scan's DNS-SD meta-query found them on the wire, no
    /// spec claimed them, and they listed as unrecognised hosts with no
    /// controls. A spec that writes its type where the schema puts it has to
    /// be findable there.
    ///
    /// Deduplicated on the [`normalize_service_type`] stem, because the two
    /// blocks usually restate the same type and `_hue._tcp.local.` and
    /// `_hue._tcp` are one type spelled two ways. What comes back is the
    /// DECLARED spelling of the first occurrence: consumers echo these into an
    /// mDNS query and into "what matched", where the fully qualified form the
    /// catalogue writes is the useful one.
    pub fn mdns_service_types(&self) -> Vec<String> {
        let declared = self
            .identification
            .as_ref()
            .and_then(|i| i.mdns_service_type.as_deref())
            .into_iter()
            .chain(
                self.discovery_methods()
                    .filter(|m| m.get("type").and_then(|t| t.as_str()) == Some("mdns"))
                    .filter_map(|m| m.get("mdns")?.get("service_type")?.as_str()),
            );
        let mut types: Vec<String> = Vec::new();
        let mut stems: Vec<String> = Vec::new();
        for service_type in declared {
            let stem = normalize_service_type(service_type);
            // An empty type would be a claim on nothing, and carrying it would
            // put a meaningless query on the wire when a consumer seeds its
            // scan from this list.
            if stem.is_empty() || stems.contains(&stem) {
                continue;
            }
            stems.push(stem);
            types.push(service_type.to_string());
        }
        types
    }
}

/// Whether `value` starts with `prefix`, ASCII-case-insensitively.
///
/// The one prefix test both matchers use. Case-insensitive because BLE local
/// names and DNS names are ASCII and vendors are not consistent about casing
/// across firmware revisions (SmartDawn units advertise DN*-style names and the
/// vendor app itself filters them case-insensitively) — and DNS names are
/// case-insensitive by definition anyway. `get(..len)` rather than slicing so a
/// multi-byte value can't panic mid-char; a `None` there cannot equal an ASCII
/// prefix.
///
/// An empty prefix is treated as absent, not as a wildcard: an empty prefix
/// matches every name, so a spec carrying `local_name_prefix: ""` would
/// otherwise claim every scanned device.
pub fn name_has_prefix(value: &str, prefix: &str) -> bool {
    !prefix.is_empty()
        && value
            .get(..prefix.len())
            .is_some_and(|head| head.eq_ignore_ascii_case(prefix))
}

/// Reduce a DNS-SD service type to a comparable stem: lowercase, no trailing
/// dot, no `.local` suffix.
///
/// Specs write `_hue._tcp.local.`, `_hue._tcp.local` and `_hue._tcp`
/// interchangeably, and so do devices. Every comparison of two service types
/// goes through this — here, in the scan matcher, and mirrored in
/// `scripts/regen-bonjour-services.sh` — because a mismatch in either
/// direction is a device that never appears.
pub fn normalize_service_type(raw: &str) -> String {
    let lower = raw.trim().trim_end_matches('.').to_ascii_lowercase();
    lower
        .strip_suffix(".local")
        .map(str::to_owned)
        .unwrap_or(lower)
}

/// A named security problem with a device, for the app to warn about rather
/// than quietly control. Deliberately small: a severity, a one-line summary,
/// the writeup to link to, and — when the vendor shipped one — how to fix it.
#[derive(Debug, Clone, Deserialize)]
pub struct SecurityAdvisory {
    pub severity: AdvisorySeverity,
    /// One line, shown on the scan badge and at the top of the warning.
    pub summary: String,
    /// The fuller explanation for the warning page.
    #[serde(default)]
    pub detail: Option<String>,
    /// The public writeup or advisory (a news story, a CVE, a research page).
    #[serde(default)]
    pub advisory_url: Option<String>,
    /// How the owner can fix it, when the vendor shipped a patch. Absent means
    /// there is no known fix yet.
    #[serde(default)]
    pub mitigation: Option<AdvisoryMitigation>,
}

/// How bad, and how sure. `vulnerable` is a confirmed, practical exploit;
/// `reported` is a weaker or unconfirmed problem (harder to pull off, or the
/// vendor never answered disclosure); `malicious` is a device that should not
/// be there at all — a Bluetooth card skimmer — and warrants an alert, not a
/// control screen.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum AdvisorySeverity {
    Vulnerable,
    Reported,
    Malicious,
}

impl std::fmt::Display for AdvisorySeverity {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            AdvisorySeverity::Vulnerable => write!(f, "vulnerable"),
            AdvisorySeverity::Reported => write!(f, "reported"),
            AdvisorySeverity::Malicious => write!(f, "malicious"),
        }
    }
}

/// The fix for a [`SecurityAdvisory`], when one exists.
#[derive(Debug, Clone, Deserialize)]
pub struct AdvisoryMitigation {
    /// One line: what the owner does — "Update the firmware in the KARR app".
    pub summary: String,
    /// Where to do it, when there is a link.
    #[serde(default)]
    pub url: Option<String>,
}

/// A physical-safety hazard in operating the device (an IPL hair-removal
/// handset can permanently burn skin or injure eyes). The sibling of
/// [`SecurityAdvisory`], with a deliberately different consumer contract: it
/// does NOT withhold control. The device is meant to be used, carefully, so the
/// app keeps the full control surface and shows this as a persistent banner —
/// optionally behind a one-time acknowledgement — rather than a warning page.
#[derive(Debug, Clone, Deserialize)]
pub struct SafetyAdvisory {
    pub severity: SafetySeverity,
    /// One line, shown at the top of the safety banner.
    pub summary: String,
    /// The fuller safety explanation for the banner / acknowledgement.
    #[serde(default)]
    pub detail: Option<String>,
    /// When true, the consumer requires a one-time acknowledgement per device
    /// before the controls become interactive — informed consent that still
    /// leads to full control.
    #[serde(default)]
    pub acknowledge_required: bool,
    /// A safety reference (the manufacturer's safety guide, a writeup).
    #[serde(default)]
    pub advisory_url: Option<String>,
    /// A Wayback Machine snapshot of `advisory_url`, shown as a fallback when
    /// the live page is gone.
    #[serde(default)]
    pub advisory_archive_url: Option<String>,
}

/// How dangerous misuse is. `caution` is minor/temporary harm; `warning` is a
/// real injury that takes care to avoid; `danger` is permanent or serious
/// injury — burns, scarring, eye damage.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum SafetySeverity {
    Caution,
    Warning,
    Danger,
}

impl std::fmt::Display for SafetySeverity {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SafetySeverity::Caution => write!(f, "caution"),
            SafetySeverity::Warning => write!(f, "warning"),
            SafetySeverity::Danger => write!(f, "danger"),
        }
    }
}

/// One `device.host_compatibility` entry: what happens when `stack`'s own
/// GATT client drives this device, and what gets a consumer past it.
///
/// Every vocabulary is a raw `String`, not a Rust enum — `stack` (`bluez`,
/// `android`, `corebluetooth`, `windows`), `status` (`compatible`,
/// `degraded`, `incompatible`, `unknown`), `workaround`, `symptom`,
/// `verification`. The schema owns them and grows them first; a value this
/// build has not heard of then fails only the comparison looking for it,
/// never the entry, and never the spec.
///
/// Unknown KEYS are the other way round: an entry carrying one is dropped
/// (see `tolerant_host_compatibility`), not read without it. This entry is
/// a routing claim, and a key this build does not know may be one that
/// narrows it — a scope it cannot honour, or a misspelt `variants` — so
/// reading on without it could route a whole family that only one variant
/// of needs. Dropping costs the pre-route, which the runtime stall detector
/// backs up. The schema closes the entry too, so a vendored spec never
/// trips this; a pack installed from a URL might.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct HostCompatibility {
    pub stack: String,
    pub status: String,
    /// What a consumer on this stack does instead: `raw_att` (own the ATT
    /// fixed channel, L2CAP CID 4, before the link comes up, so the stack's
    /// GATT client never attaches), `host_config`, `none_known`.
    #[serde(default)]
    pub workaround: Option<String>,
    /// The `device.variants` models this verdict is scoped to. Absent means
    /// the whole family — the only reading [`DeviceInfo::bluez_raw_att`]
    /// routes on.
    #[serde(default)]
    pub variants: Option<Vec<String>>,
    /// How the failure shows (`stall_then_empty`, `partial_services`,
    /// `disconnect`, `pairing_failure`).
    #[serde(default)]
    pub symptom: Option<String>,
    /// The ATT exchange the stack trips on, when known.
    #[serde(default)]
    pub cause: Option<HostCompatibilityCause>,
    /// Stack versions the verdict was observed on (`"5.85"`).
    #[serde(default)]
    pub observed_versions: Vec<String>,
    /// `confirmed` | `reported` | `hypothesis`.
    #[serde(default)]
    pub verification: Option<String>,
    /// Where an unconfirmed verdict comes from (an issue, a single report).
    #[serde(default)]
    pub basis: Option<String>,
    #[serde(default)]
    pub notes: Option<String>,
}

/// The device-side fact under a [`HostCompatibility`] verdict: which ATT
/// request, and what the device did with it. Descriptive only — nothing
/// routes on it, so it keeps the house tolerance for keys it does not know.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct HostCompatibilityCause {
    /// The request, snake_case (`read_by_type`, `exchange_mtu`).
    #[serde(default)]
    pub att_opcode: Option<String>,
    /// The attribute type it asked about, when it names one (the LDM330
    /// never answers Server Supported Features, 0x2B3A).
    #[serde(default)]
    pub uuid: Option<String>,
    /// `none` | `late` | `duplicate` | `wrong_error` | `disconnect`.
    #[serde(default)]
    pub response: Option<String>,
}

/// `device.host_compatibility` read one entry at a time, as
/// [`tolerant_initialization`] reads `initialization`: an entry that does
/// not parse — a wrong type, a missing `stack`/`status`, a key this build
/// does not know — is dropped, and a block that is not a list at all reads
/// as empty. Either way the spec loads; the worst case is a device that
/// takes the runtime stall hand-over instead of the pre-route.
fn tolerant_host_compatibility<'de, D>(deserializer: D) -> Result<Vec<HostCompatibility>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw = serde_yaml::Value::deserialize(deserializer)?;
    Ok(match raw {
        serde_yaml::Value::Sequence(entries) => entries
            .into_iter()
            .filter_map(|v| serde_yaml::from_value(v).ok())
            .collect(),
        _ => Vec::new(),
    })
}

/// Why this device needs open-source rescue.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum ManufacturerStatus {
    Abandoned,
    /// Manufacturer still active; device documented for interoperability
    /// (e.g. reverse-engineered protocol) rather than abandonment rescue.
    Active,
    Shutdown,
    Unsupported,
}

impl std::fmt::Display for ManufacturerStatus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ManufacturerStatus::Abandoned => write!(f, "abandoned"),
            ManufacturerStatus::Active => write!(f, "active"),
            ManufacturerStatus::Shutdown => write!(f, "shutdown"),
            ManufacturerStatus::Unsupported => write!(f, "unsupported"),
        }
    }
}

/// Primary communication protocol.
///
/// The catalogue carries transports this core does not execute (`uart`, `can`,
/// `obd2`, …). Rejecting them would make an entire spec unloadable over a field
/// the BLE path never reads, so unknown values are preserved verbatim in
/// [`Protocol::Other`] rather than failing the parse. Callers that only handle
/// BLE match on [`Protocol::Ble`] and ignore the rest.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Protocol {
    Ble,
    Wifi,
    Zigbee,
    Zwave,
    #[serde(untagged)]
    Other(String),
}

impl std::fmt::Display for Protocol {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Protocol::Ble => write!(f, "ble"),
            Protocol::Wifi => write!(f, "wifi"),
            Protocol::Zigbee => write!(f, "zigbee"),
            Protocol::Zwave => write!(f, "zwave"),
            Protocol::Other(raw) => write!(f, "{raw}"),
        }
    }
}

/// How to identify this device during scanning (BLE or WiFi).
///
/// Vendors add their own discovery hints here — admore declares several
/// `local_name_*` variants (DFU, armband, …) beyond `local_name_prefix`, and
/// WiFi specs use `mdns_service_type` / `ssid_prefix` / `default_port`. We name
/// the schema-defined WiFi keys and sweep the rest into `extensions` rather
/// than reject them.
#[derive(Debug, Clone, Deserialize)]
pub struct Identification {
    pub local_name_prefix: Option<String>,
    /// Further names the same family advertises under, for hardware sold as
    /// several rebadged models. Alternatives, not a conjunction: a match on any
    /// one of them means what a `local_name_prefix` match means. Read both
    /// through [`Identification::local_name_prefixes`].
    #[serde(default)]
    pub local_name_prefixes: Option<Vec<String>>,
    /// EXACT advertised names (whole-string, not a prefix), for when a bare
    /// factory-default name is the signal and a configured one is not — a
    /// skimmer leaves an HC-05 module named exactly "HC-05", where a hobby
    /// project renames it. Distinct from `local_name_prefixes`, which matches
    /// any name that STARTS with the value. Read through
    /// [`Identification::local_names`].
    #[serde(default)]
    pub local_names: Option<Vec<String>>,
    pub service_uuids: Option<Vec<String>>,
    /// A name match and a `service_uuids` match are both needed: the UUID is
    /// one that unrelated devices also use.
    #[serde(default)]
    pub require_name_and_service: bool,
    /// The owner can change the device's name, so a different one is no
    /// evidence against this spec.
    #[serde(default)]
    pub local_name_advisory: bool,
    /// Service data that breaks ties between specs. Never admits one.
    #[serde(default)]
    pub service_data: Option<Vec<ServiceDataMatch>>,
    /// BLE manufacturer-specific advertisement data (AD type 0xFF).
    #[serde(default)]
    pub manufacturer_data: Option<ManufacturerData>,
    /// IEEE OUI prefixes seen on this device's MAC address, e.g. `C4:7C:8D`.
    ///
    /// The weakest signal the catalogue carries: an OUI belongs to a vendor,
    /// not a product. How weak depends on the block, which is what each entry's
    /// `confidence` says. See
    /// [`MatchConfidence`](crate::api::device_api::MatchConfidence).
    #[serde(default)]
    pub mac_prefixes: Option<Vec<MacPrefix>>,
    /// mDNS/Bonjour service type for WiFi discovery (e.g. `_http._tcp`).
    ///
    /// One of the two places the schema puts a service type, and never read on
    /// its own: [`DeviceInfo::mdns_service_types`] unions it with the ones the
    /// discovery methods name, because most of the catalogue states its type
    /// only there.
    #[serde(default)]
    pub mdns_service_type: Option<String>,
    /// SSDP/UPnP search targets the device answers to, e.g.
    /// `urn:Belkin:device:controllee:1`. The only way to find hardware with no
    /// meaningful mDNS presence — Wemo, and pre-2020 Hue bridges.
    #[serde(default)]
    pub ssdp_search_targets: Option<Vec<String>>,
    /// Vendor LAN protocols the device identifies itself by *answering* a probe
    /// — `tplink-smarthome` for Kasa, which is found by a UDP broadcast it
    /// answers rather than by any mDNS/SSDP advertisement. A strong identifier:
    /// only a device that speaks the protocol replies, so a scanner that
    /// completed the handshake matches this against the token it tagged the
    /// device with.
    #[serde(default)]
    pub lan_protocols: Option<Vec<String>>,
    /// WiFi SSID prefix when the device is in AP mode.
    #[serde(default)]
    pub ssid_prefix: Option<String>,
    /// Default TCP port for the device's local API.
    #[serde(default)]
    pub default_port: Option<u16>,
    /// Conditions on the TXT records of `mdns_service_type` that narrow it
    /// from a platform to THIS device (ANDed). `_esphomelib._tcp` finds every
    /// ESPHome node; `project_name` starting `ratgdo.` is what makes one a
    /// garage-door controller. See [`DeviceInfo::mdns_txt_groups`].
    #[serde(default)]
    pub mdns_txt_match: Option<Vec<TxtMatch>>,
    /// URL scheme of the local API at `default_port` — absent means `http`.
    /// `https` is what authorizes a consumer to open TLS to a LAN address
    /// (the Envoy's 443, SmartCast's 7345), whose certificate is almost
    /// never publicly verifiable.
    #[serde(default)]
    pub default_scheme: Option<String>,
    /// What to do about that certificate. See [`TlsPolicy`].
    #[serde(default)]
    pub tls: Option<TlsPolicy>,
    /// The port the device ADVERTISES is not the port its API answers on, so
    /// a consumer uses [`Self::default_port`] instead of what discovery
    /// captured.
    ///
    /// Two devices are like this and both were reached at the wrong port by
    /// anything that trusted the announcement: the Envoy's mDNS answer still
    /// says 80 while firmware 8.x serves the API only over HTTPS on 443, and a
    /// Roku serves its control paths only on 8060 whatever its SSDP LOCATION
    /// carried. The Roku half used to be a consumer-side branch on "is this a
    /// Roku", which is a fact about the device living in code.
    #[serde(default)]
    pub advertised_port_unreliable: bool,
    /// Other discovery hints (e.g. admore's `local_name_dfu`,
    /// `local_name_armband*`), parsed and preserved but not yet interpreted.
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

impl Identification {
    /// Every local name prefix this device family advertises under: the
    /// singular key plus the plural one, deduplicated in declaration order.
    ///
    /// Empty strings are dropped rather than passed on. `"anything"
    /// .starts_with("")` is true, so one would turn the spec into a claim on
    /// every device the scanner sees.
    pub fn local_name_prefixes(&self) -> Vec<String> {
        let mut prefixes: Vec<String> = Vec::new();
        for prefix in self
            .local_name_prefix
            .iter()
            .chain(self.local_name_prefixes.iter().flatten())
        {
            if !prefix.is_empty() && !prefixes.contains(prefix) {
                prefixes.push(prefix.clone());
            }
        }
        prefixes
    }

    /// Exact advertised names this device is matched on whole-string, empty
    /// ones dropped. See [`local_names`](Self::local_names) the field.
    pub fn local_names(&self) -> Vec<String> {
        self.local_names
            .iter()
            .flatten()
            .filter(|name| !name.is_empty())
            .cloned()
            .collect()
    }

    /// Every company ID this device family advertises: the primary one plus
    /// any `additional_company_ids`, deduplicated in declaration order.
    pub fn company_ids(&self) -> Vec<u16> {
        let Some(data) = self.manufacturer_data.as_ref() else {
            return Vec::new();
        };
        let mut ids = Vec::new();
        for id in data
            .company_id
            .into_iter()
            .chain(data.additional_company_ids.iter().flatten().copied())
        {
            if !ids.contains(&id) {
                ids.push(id);
            }
        }
        ids
    }
}

/// One MAC prefix, with how much of its block belongs to this device.
///
/// Accepts either a bare string or a `{prefix, confidence, notes}` map, because
/// the catalogue is hand-written and most entries have nothing interesting to
/// say. A bare string means [`MacPrefixConfidence::Low`] — the safe reading,
/// and the right one for a prefix nobody has checked.
#[derive(Debug, Clone, Deserialize)]
#[serde(untagged)]
pub enum MacPrefix {
    Bare(String),
    Detailed {
        prefix: String,
        #[serde(default)]
        confidence: MacPrefixConfidence,
        #[serde(flatten)]
        extensions: HashMap<String, serde_yaml::Value>,
    },
}

impl MacPrefix {
    pub fn prefix(&self) -> &str {
        match self {
            MacPrefix::Bare(prefix) => prefix,
            MacPrefix::Detailed { prefix, .. } => prefix,
        }
    }

    pub fn confidence(&self) -> MacPrefixConfidence {
        match self {
            MacPrefix::Bare(_) => MacPrefixConfidence::Low,
            MacPrefix::Detailed { confidence, .. } => *confidence,
        }
    }
}

/// How much of an address block belongs to this device.
///
/// An OUI names whoever bought the block, which is frequently not who built the
/// product, so the default is deliberately the pessimistic one.
#[derive(Debug, Clone, Copy, Default, Deserialize, PartialEq, Eq, PartialOrd, Ord)]
#[serde(rename_all = "lowercase")]
pub enum MacPrefixConfidence {
    /// The block is shared — subdivided into MA-M/MA-S assignments held by
    /// unrelated companies, or belonging to a third-party radio module's
    /// vendor. Ranks a device, and nothing more.
    #[default]
    Low,
    /// The block really is this manufacturer's, but covers their whole
    /// catalogue: "something this vendor made", not "this device".
    Medium,
    /// The block is used by this device family and effectively nothing else.
    /// Rare, and it needs evidence.
    High,
}

/// The identifying part of a spec's BLE manufacturer-specific advertisement
/// data.
///
/// Unknown keys sweep into `extensions` rather than failing the parse: the
/// catalogue attaches `company_id_hex`, `description`, `format` and
/// `discovery_patterns` here, none of which change who a device is. The
/// payload-level matching rules (offsets, byte patterns) live under the spec's
/// `discovery` block, which this core does not execute.
#[derive(Debug, Clone, Deserialize)]
pub struct ManufacturerData {
    /// Bluetooth SIG company identifier from the advertisement header.
    ///
    /// Note this identifies an advertisement shape rather than a vendor —
    /// squatting on an unassigned ID is common — so it is a weaker signal than
    /// a service UUID.
    #[serde(default)]
    pub company_id: Option<u16>,
    /// Further IDs the same family advertises (older firmware, rebadges),
    /// treated as equivalent to `company_id`.
    #[serde(default)]
    pub additional_company_ids: Option<Vec<u16>>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// A BLE GATT service.
///
/// Unknown keys sweep into `extensions` rather than failing the parse: the
/// upstream catalogue attaches descriptive keys here (`description`,
/// `verification`, `variants`, vendor envelopes) that do not change how bytes
/// are encoded. Rejecting them cost 16 devices outright. The typed fields
/// below are still the only ones that drive protocol execution.
/// Previously strict — `uuid`/`name`/`characteristics` drive protocol
/// execution, so a typo in any of them should still fail loudly. `notes` is the
/// one documented optional extension (admore annotates services).
#[derive(Debug, Clone, Deserialize)]
pub struct Service {
    pub uuid: String,
    pub name: String,
    #[serde(default)]
    pub characteristics: Vec<Characteristic>,
    /// Free-form documentation about the service.
    #[serde(default)]
    pub notes: Option<String>,
    /// Ordered handshake steps this service wants run after connecting and
    /// before any normal command — the per-service half of the schema's
    /// `initialization`. Typed rather than swept into [`Self::extensions`]
    /// because it is executed: see
    /// [`crate::spec::initialization::handshake`].
    #[serde(default, deserialize_with = "tolerant_initialization")]
    pub initialization: Vec<InitializationStep>,
    /// Unknown keys, kept verbatim so the doc comment above is true — the
    /// struct claimed a sweep it did not have, which is how
    /// `services[].initialization` was silently dropped for six devices.
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// One GATT service the phone hosts for the device (`client_hosted_services`).
#[derive(Debug, Clone, Deserialize)]
pub struct ClientHostedService {
    pub uuid: String,
    #[serde(default)]
    pub name: String,
    /// `required`, `optional` or `unknown`.
    #[serde(default)]
    pub requirement: Option<String>,
    /// `client_connects`, `device_connects`, `either` or `unknown`.
    #[serde(default)]
    pub link: Option<String>,
    #[serde(default)]
    pub advertised: Option<bool>,
    #[serde(default)]
    pub characteristics: Vec<ClientHostedCharacteristic>,
    #[serde(default)]
    pub verification: Option<serde_yaml::Value>,
    #[serde(default)]
    pub notes: Option<String>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// `client_hosted_services:` read one entry at a time: the block is
/// informational, so a malformed entry is dropped rather than costing the
/// device its parse.
fn tolerant_client_hosted_services<'de, D>(
    deserializer: D,
) -> Result<Vec<ClientHostedService>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw = serde_yaml::Value::deserialize(deserializer)?;
    Ok(match raw {
        serde_yaml::Value::Sequence(entries) => entries
            .into_iter()
            .filter_map(|v| serde_yaml::from_value(v).ok())
            .collect(),
        _ => Vec::new(),
    })
}

/// One characteristic on a client-hosted GATT service.
#[derive(Debug, Clone, Deserialize)]
pub struct ClientHostedCharacteristic {
    pub uuid: String,
    #[serde(default)]
    pub name: String,
    /// Properties of the client's characteristic (`read`, `write`, `notify`).
    #[serde(default)]
    pub properties: Vec<String>,
    #[serde(default)]
    pub notes: Option<String>,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

/// `initialization:` read one step at a time: a step that does not parse
/// ENDS the handshake there, and the device stays.
///
/// Every other advisory block on a spec is read tolerantly (`udp_broadcast`,
/// `local_name`, `mdns`), and this one once was not. The schema lets `write`
/// carry any integer, so a pack installed from a URL that writes `[0, 256]`,
/// or says `delay_ms: -1`, or omits `characteristic`, used to fail the whole
/// spec's parse and make the device unmatchable, although every command and
/// format in it was fine.
///
/// But the steps are ORDERED because they depend on each other, so a step
/// cannot simply be filtered out: dropping a middle one put a different byte
/// sequence on the wire (the steps after it, without it) and nothing said
/// so — the handshake ran "complete". An unreadable step is treated the way
/// the executor treats a step that fails at runtime: the steps before it
/// stay, it and everything after it do not run, and in its place goes a
/// prose step naming what could not be read. [`crate::spec::initialization`]
/// routes prose into `Handshake::described`, which the caller already logs as
/// "this handshake is only part of one".
fn tolerant_initialization<'de, D>(deserializer: D) -> Result<Vec<InitializationStep>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let raw = serde_yaml::Value::deserialize(deserializer)?;
    let serde_yaml::Value::Sequence(entries) = raw else {
        return Ok(Vec::new());
    };
    let total = entries.len();
    let mut steps = Vec::with_capacity(total);
    for (index, entry) in entries.into_iter().enumerate() {
        match serde_yaml::from_value::<InitializationStep>(entry) {
            Ok(step) => steps.push(step),
            Err(error) => {
                let skipped = total - index - 1;
                let mut description = format!(
                    "initialization step {} could not be read ({error}); the \
                     handshake stops before it",
                    index + 1
                );
                if skipped > 0 {
                    description.push_str(&format!(
                        ", so the {skipped} step(s) after it were not run either"
                    ));
                }
                steps.push(InitializationStep::unreadable(description));
                break;
            }
        }
    }
    Ok(steps)
}

/// One entry of a spec's `keep_alive`: a `command` of the characteristic or
/// bare bytes, sent on a timer or in answer to a notification.
#[derive(Debug, Clone, Deserialize)]
pub struct KeepAlive {
    pub characteristic: String,
    #[serde(default)]
    pub command: Option<String>,
    #[serde(default)]
    pub value: Option<Vec<u8>>,
    #[serde(default)]
    pub every_ms: Option<u32>,
    #[serde(default)]
    pub on_notify: Option<KeepAliveQuestion>,
}

/// The notification a [`KeepAlive`] answers.
#[derive(Debug, Clone, Deserialize)]
pub struct KeepAliveQuestion {
    pub characteristic: String,
    pub starts_with: Vec<u8>,
}

/// Read each entry by itself: one that does not parse says nothing about the
/// others, and must not cost the device its controls.
fn tolerant_keep_alive<'de, D>(deserializer: D) -> Result<Vec<KeepAlive>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let serde_yaml::Value::Sequence(entries) = serde_yaml::Value::deserialize(deserializer)? else {
        return Ok(Vec::new());
    };
    Ok(entries
        .into_iter()
        .filter_map(|entry| serde_yaml::from_value(entry).ok())
        .collect())
}

/// One step of a spec's `initialization` handshake.
///
/// The schema's words: "Ordered handshake / setup steps executed after
/// connecting and before normal commands", allowed at the top level and
/// per-service. A step names a characteristic and then says what to do with
/// it — write these bytes, read it, subscribe to it — optionally waiting
/// afterwards.
///
/// A step that says none of those three is PROSE, not an instruction:
/// schlage's session resumption describes a SPAKE2 exchange whose bytes are
/// fresh per session and cannot be written from a spec. Those are counted and
/// reported rather than executed or silently dropped — see
/// [`crate::spec::initialization::Handshake`].
#[derive(Debug, Clone, Deserialize)]
pub struct InitializationStep {
    /// The GATT characteristic this step acts on, as the spec spells it
    /// (case is not significant — hyperice writes it upper-case).
    pub characteristic: String,
    /// Bytes to write in this step.
    #[serde(default)]
    pub write: Option<Vec<u8>>,
    /// Read the characteristic in this step — e.g. to capture a handshake
    /// response or an encryption seed.
    #[serde(default)]
    pub read: bool,
    /// Subscribe to the characteristic's notifications in this step, before
    /// anything is sent (smartdawn wants both of its notify channels open
    /// first).
    #[serde(default)]
    pub subscribe: bool,
    /// Milliseconds to wait after this step.
    #[serde(default)]
    pub delay_ms: Option<u32>,
    /// What the step does, when the spec can only say it in prose.
    #[serde(default)]
    pub description: Option<String>,
    /// Set only on the placeholder [`tolerant_initialization`] leaves where a
    /// step could not be read. Never read from YAML: a spec cannot claim it.
    #[serde(skip)]
    pub unreadable: bool,
    #[serde(flatten)]
    pub extensions: HashMap<String, serde_yaml::Value>,
}

impl InitializationStep {
    /// A prose-only placeholder for a step that could not be read, so the
    /// loss is reported through `Handshake::described` rather than silent.
    /// Addresses nothing: `is_executable` is false by construction.
    fn unreadable(description: String) -> Self {
        Self {
            characteristic: String::new(),
            write: None,
            read: false,
            subscribe: false,
            delay_ms: None,
            description: Some(description),
            unreadable: true,
            extensions: HashMap::new(),
        }
    }

    /// Whether this step states an action a GATT client can carry out.
    ///
    /// The gate between the two kinds of step the catalogue actually holds:
    /// spotled's three fixed writes, which are executable, and schlage's
    /// procedural crypto, which is not.
    pub fn is_executable(&self) -> bool {
        self.write.is_some() || self.read || self.subscribe
    }
}

/// A BLE GATT characteristic.
///
/// Unknown keys sweep into `extensions` rather than failing the parse: the
/// upstream catalogue attaches descriptive keys here (`description`,
/// `verification`, `variants`, vendor envelopes) that do not change how bytes
/// are encoded. Rejecting them cost 16 devices outright. The typed fields
/// below are still the only ones that drive protocol execution.
/// Previously strict so typos in `uuid`/`properties`/`commands`/
/// `format` (the fields that drive reads/writes) are caught. `notes`,
/// `encryption`, and `framing` are documented optional extensions; the latter
/// two are parsed-and-preserved as opaque values since the mobile core does not
/// yet implement AES or packet framing.
#[derive(Debug, Clone, Deserialize)]
pub struct Characteristic {
    pub uuid: String,
    pub name: String,
    pub properties: Vec<CharacteristicProperty>,
    /// Commands keyed by name, in the order the spec declares them — that
    /// order is what the UI renders, so it must survive parsing.
    #[serde(default, deserialize_with = "optional_unique_keys")]
    pub commands: Option<IndexMap<String, Command>>,
    pub format: Option<Vec<FormatField>>,
    /// Free-form documentation about the characteristic.
    #[serde(default)]
    pub notes: Option<String>,
    /// Encryption declaration (algorithm/key derivation). Executed for
    /// commands where `protocol::static_ecb` can, and refused otherwise.
    #[serde(default)]
    pub encryption: Option<serde_yaml::Value>,
    /// Packet framing declaration (length prefix/checksum/chunking). Not yet
    /// executed.
    #[serde(default)]
    pub framing: Option<serde_yaml::Value>,
    /// Which values `format` describes, on a characteristic that carries
    /// more than one kind of frame. See [`FormatMatch`].
    #[serde(default)]
    pub format_match: Option<FormatMatch>,
}

/// `format_match`: a value whose byte at `offset` is not `value` is not
/// decoded by the characteristic's `format`, and the entities bound to it
/// keep their last state (the schema's words). Hotwired's echoes and the
/// Lumalou's clock ticks share a characteristic with the state they would
/// otherwise be decoded as.
#[derive(Debug, Clone, Deserialize)]
pub struct FormatMatch {
    pub offset: usize,
    pub value: u8,
}

impl FormatMatch {
    /// Whether `bytes` is a value `format` describes.
    pub fn matches(&self, bytes: &[u8]) -> bool {
        bytes.get(self.offset) == Some(&self.value)
    }
}

/// BLE characteristic property.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum CharacteristicProperty {
    Read,
    Write,
    WriteWithoutResponse,
    Notify,
    Indicate,
}

/// A named command for a writable characteristic.
///
/// Unknown keys sweep into `extensions` rather than failing the parse: the
/// upstream catalogue attaches descriptive keys here (`description`,
/// `verification`, `variants`, vendor envelopes) that do not change how bytes
/// are encoded. Rejecting them cost 16 devices outright. The typed fields
/// below are still the only ones that drive protocol execution.
/// Previously strict so a typo in `value`/`template`/`parameters`
/// (which build the actual write payload) is caught. `setting_id`, `encoding`,
/// and `payload` are documented optional extensions for higher-level command
/// encodings (admore's protobuf `setting_id`; JSON/TLV `encoding`+`payload`);
/// they are parsed but not yet executed — raw-byte commands still go through
/// `value`/`template`.
#[derive(Debug, Clone, Deserialize)]
pub struct Command {
    pub description: String,
    /// Fixed byte sequence for this command.
    pub value: Option<Vec<u8>>,
    /// Parameterized byte sequence. Strings are parameter references like "{brightness}".
    pub template: Option<Vec<TemplateElement>>,
    /// Parameter definitions for template commands.
    pub parameters: Option<ParameterSet>,
    /// Symbolic setting/enum identifier for protobuf-style commands (admore).
    #[serde(default)]
    pub setting_id: Option<String>,
    /// Payload encoding for non-raw-byte commands: `bytes` | `json` | `tlv`.
    #[serde(default)]
    pub encoding: Option<String>,
    /// Structured payload description for `json`/`tlv` encodings.
    #[serde(default)]
    pub payload: Option<serde_yaml::Value>,
    /// `sound` | `flash` | `both` when this command's whole effect is to make
    /// the device noticeable so a user can find it — the vendor-opcode
    /// equivalent of the SIG Immediate Alert service.
    ///
    /// Never inferred: the schema forbids it on an `advanced` command, and the
    /// spec author is the only one who knows that `blink_led` locates the
    /// device while `set_mode` (whose mode 2 is "blink") configures it.
    /// Untyped for the usual tolerance reason — an unrecognised value reads as
    /// "not a locator" rather than failing the spec.
    #[serde(default)]
    pub locate: Option<String>,
    /// Marks an opcode that can damage hardware or carries consequences a
    /// user should opt into — a treadmill's calibration or a factory reset.
    /// A signpost for UI confirmation, NOT a gate: the encoder does not
    /// refuse to encode an advanced command, because the spec's job is to
    /// describe the protocol, not to police it.
    #[serde(default)]
    pub advanced: bool,
    /// The text shown at the opt-in point when [`Self::advanced`] is set —
    /// what the command actually does and why it warrants a confirmation.
    /// Kept as free text because the right warning is device-specific.
    #[serde(default)]
    pub advanced_reason: Option<String>,
    /// Total bytes on the wire for a command whose frame is a fixed width
    /// whatever the payload, so the encoder zero-pads up to it.
    ///
    /// An ENCODING instruction, not documentation, and it was read by nothing:
    /// four specs declare it and the encoder emitted the template's own length,
    /// so a Veryfit `bind` went out as six bytes where the band expects twenty
    /// and a ProGlow colour packet as seven. The device drops a short frame
    /// without answering, which reaches the user as a button that does nothing
    /// — the encoder having reported the command perfectly encodable.
    ///
    /// Trailing zeros, because that is what every declaring spec's own
    /// `packet_layout` says the padding is. A frame that ALREADY exceeds the
    /// width is a spec error and refused rather than truncated: half a command
    /// on the wire is worse than none.
    #[serde(default)]
    pub fixed_length: Option<usize>,
    /// Which of a framing scheme's protocols this command's packet goes under
    /// (`seeblue_envelope` byte 3). Part of the envelope, not the packet.
    /// Untyped for the usual tolerance reason: read through
    /// [`Self::protocol_id_byte`], a bad value makes the command unsendable
    /// rather than failing the whole spec.
    #[serde(default)]
    pub protocol_id: Option<serde_yaml::Value>,
    /// What to ask before sending this, for a command that starts heat, water
    /// or motion. Stated by the handler that makes the command sendable, not
    /// by a spec.
    #[serde(skip)]
    pub ask_first: Option<AskFirst>,
}

impl AskFirst {
    /// A plain question, for a command that starts something.
    pub fn starts(message: &str) -> Self {
        Self {
            message: message.to_string(),
            confirm_label: "Start".to_string(),
            ..Self::default()
        }
    }
}

/// The question a control puts before it sends a [`Command`], and what it
/// checks on the device first.
///
/// Unlike [`Command::advanced`], which keeps a command off the entity cards,
/// this one is drawn on a card that asks. Whatever the template leaves to the
/// user is asked for in the same place.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct AskFirst {
    pub message: String,
    /// The word on the button that sends it.
    pub confirm_label: String,
    /// A characteristic to read and show with the question. Unreadable means
    /// unsent.
    pub read: Option<String>,
    /// Of [`Self::read`]'s fields, the one naming the unit the user's numbers
    /// are in. Unknown means unsent.
    pub unit_field: Option<String>,
    /// What [`Self::read`] must say for the command to be sent at all.
    pub require: Option<AskRequirement>,
    /// The values that make this command a stop, which is sent without the
    /// question: every one named, at the value given. Empty when it never
    /// is. Stated by the handler that knows; a value of 0 is not a stop by
    /// itself (a cooker's timer of 0 still starts it).
    pub stop_when: Vec<(String, f64)>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AskRequirement {
    pub field: String,
    pub value: String,
    /// What to tell the user when it says something else.
    pub refusal: String,
}

/// What a locator command does to make the device noticeable.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LocateKind {
    Sound,
    Flash,
    /// The device does whichever it has — the same latitude the SIG's high
    /// alert level gives it.
    Both,
}

impl LocateKind {
    fn parse(value: &str) -> Option<Self> {
        match value {
            "sound" => Some(Self::Sound),
            "flash" => Some(Self::Flash),
            "both" => Some(Self::Both),
            _ => None,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Sound => "sound",
            Self::Flash => "flash",
            Self::Both => "both",
        }
    }
}

impl Command {
    /// The declared `protocol_id`, when it is one byte.
    pub fn protocol_id_byte(&self) -> Option<u8> {
        u8::try_from(self.protocol_id.as_ref()?.as_u64()?).ok()
    }

    /// The declared locator modality, or `None` when this is not a locator.
    ///
    /// An unrecognised spelling is `None`: offering a button that writes an
    /// unknown opcode because a spec said something this build does not
    /// understand is worse than not offering it.
    pub fn locate_kind(&self) -> Option<LocateKind> {
        LocateKind::parse(self.locate.as_deref()?)
    }

    /// The fixed byte sequence of an `encoding: bytes` command whose bytes
    /// were filed under `payload.bytes` rather than under `value`.
    ///
    /// COMPATIBILITY ONLY. Two Govee specs wrote fixed commands this way.
    /// Upstream has rewritten both to use `value`/`template` and the spec
    /// schema now rejects the key outright, so once the next subtree refresh
    /// lands, a spec reaching this path is one no schema validated — a
    /// bundled spec pack, or a spec being edited. Until then the vendored
    /// copies still take it. Either way it is not a second spelling of
    /// `value`; do not write one.
    ///
    /// Reading it back is what let the misfiling go unnoticed here: the plug
    /// worked, so nothing reported that every other consumer of the same YAML
    /// saw a command with no bytes at all. It stays because dropping a spec
    /// pack's commands on a rename is worse than parsing a shape we no longer
    /// emit, not because the shape is supported.
    ///
    /// `None` for any other encoding, for an absent or empty list, or for
    /// entries outside 0..=255. Note that "well-formed" is all this can
    /// check: the bulb's entries were valid bytes and still only a prefix of
    /// the 20-byte frame the hardware wants, and no accessor can see that.
    pub fn payload_bytes(&self) -> Option<Vec<u8>> {
        if self.encoding.as_deref() != Some("bytes") {
            return None;
        }
        let bytes = self.payload.as_ref()?.get("bytes")?.as_sequence()?;
        if bytes.is_empty() {
            return None;
        }
        bytes
            .iter()
            .map(|v| u8::try_from(v.as_u64()?).ok())
            .collect()
    }
}

/// The `parameters` block of a command.
///
/// Every key is a parameter — the block has no reserved siblings. It used to
/// have one: `color_order`, declaring the RGB channel order for a command
/// with colour parameters. It was removed upstream because the `template`
/// already states that order by naming `{red}`/`{green}`/`{blue}` in the
/// sequence the bytes go out, so the two could disagree with nothing to say
/// which won. A device wanting GRB is written
/// `template: ["{green}", "{red}", "{blue}"]`, which is also what the encoder
/// walks.
///
/// `params` is an [`IndexMap`] for the same reason [`Characteristic::commands`]
/// is: declaration order is the order the sliders appear in.
#[derive(Debug, Clone, Default, Deserialize)]
pub struct ParameterSet {
    /// Absorbs the retired `color_order` key so a spec pack written against
    /// the older schema still loads.
    ///
    /// Without this the string `"rbg"` would be handed to [`Parameter`]'s
    /// deserializer, which wants a map, and the error would fail the entire
    /// spec — one retired documentation key costing a whole device. The
    /// catalogue no longer ships the key; third-party packs update on their
    /// own schedule.
    #[serde(default, rename = "color_order")]
    pub retired_color_order: Option<serde_yaml::Value>,
    /// Parameter definitions, keyed by name.
    #[serde(flatten, deserialize_with = "unique_keys")]
    pub params: IndexMap<String, Parameter>,
}

/// An element in a command template — either a fixed byte or a parameter reference.
#[derive(Debug, Clone)]
pub enum TemplateElement {
    Byte(u8),
    Param(String),
}

impl<'de> Deserialize<'de> for TemplateElement {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: serde::Deserializer<'de>,
    {
        use serde::de;

        struct TemplateElementVisitor;

        impl<'de> de::Visitor<'de> for TemplateElementVisitor {
            type Value = TemplateElement;

            fn expecting(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
                f.write_str("an integer (0-255) or a string like \"{param_name}\"")
            }

            fn visit_i64<E: de::Error>(self, v: i64) -> Result<Self::Value, E> {
                u8::try_from(v)
                    .map(TemplateElement::Byte)
                    .map_err(|_| E::custom(format!("byte value out of range: {v}")))
            }

            fn visit_u64<E: de::Error>(self, v: u64) -> Result<Self::Value, E> {
                u8::try_from(v)
                    .map(TemplateElement::Byte)
                    .map_err(|_| E::custom(format!("byte value out of range: {v}")))
            }

            fn visit_str<E: de::Error>(self, v: &str) -> Result<Self::Value, E> {
                let inner = v
                    .strip_prefix('{')
                    .and_then(|s| s.strip_suffix('}'))
                    .ok_or_else(|| {
                        E::custom(format!(
                            "parameter reference must be wrapped in braces: {v}"
                        ))
                    })?;
                if inner.is_empty() {
                    return Err(E::custom("parameter name cannot be empty"));
                }
                Ok(TemplateElement::Param(inner.to_string()))
            }
        }

        deserializer.deserialize_any(TemplateElementVisitor)
    }
}

/// A command parameter definition.
///
/// Unrecognised keys are ignored rather than swept into an extensions bag:
/// `type`/`min`/`max` bound the encoded value, so a typo in one should fail
/// loudly. `allowed`/`labels`/`values`/`notes`/`description` are documented
/// optional extensions (admore declares enumerated allowed values with UI
/// labels); they do not change how a value encodes, only how it is offered.
#[derive(Debug, Clone, Deserialize)]
pub struct Parameter {
    #[serde(rename = "type")]
    pub value_type: ValueType,
    pub min: Option<i64>,
    pub max: Option<i64>,
    /// Value the encoder uses when the caller supplies nothing for this
    /// parameter. This is what lets a high-level control send a command
    /// without understanding every protocol byte: elk-bledom's
    /// `set_brightness` takes `seq`, `light_mode` and `flag` alongside the
    /// brightness itself, and the spec defaults all three, so a brightness
    /// slider only needs to provide `brightness`.
    ///
    /// `f64` because the schema types this key `number` while it types
    /// `min`/`max` `integer`. Read as an integer, the perfectly ordinary
    /// `default: 2.0` — the same raw value written with a decimal point —
    /// was a serde type error, and a type error here fails the WHOLE spec:
    /// one punctuation choice cost a device. Carried as a number instead, a
    /// fractional default costs only the send that relies on it, where
    /// `coerce_param` already refuses a fractional value by name.
    #[serde(default)]
    pub default: Option<f64>,
    /// Enumerated set of allowed integer values (admore setting_id commands).
    #[serde(default)]
    pub allowed: Option<Vec<i64>>,
    /// The texts a `string` parameter chooses between. `allowed` then counts
    /// them from 0, a number being all that crosses to a control.
    #[serde(default)]
    pub texts: Option<Vec<String>>,
    /// The number of decimals a `string` parameter's number is written with.
    /// Such a parameter is a number to everything but the wire, so it may be
    /// bounded and defaulted like one. Stated by the handlers whose devices
    /// take their numbers as text.
    #[serde(skip)]
    pub decimals: Option<u8>,
    /// Human-readable labels paired with `allowed`, for UI display.
    #[serde(default)]
    pub labels: Option<Vec<String>>,
    /// Code table for a parameter whose raw numbers are really an
    /// enumeration: raw value → label, exactly as [`FormatField::values`]
    /// spells the same idea on the decode side.
    ///
    /// Nine catalogue parameters carry one — elk-bledom's `state`
    /// (`0: off, 1: on`), wl-smartled's `light_mode` (`0: all, 1: RGB, …`) —
    /// and dropping it drew each of them as a raw 0..255 slider with no hint
    /// that only two or four values mean anything. The schema does not
    /// declare the key on a BLE parameter (it spells the same table
    /// `allowed` + `labels`), which is filed in SPECS_TO_FIX.md; the
    /// catalogue writes `values` regardless, and reading what the catalogue
    /// says is cheaper than a device rendered as a mystery number.
    ///
    /// See [`Self::allowed_with_labels`] for how the two spellings fold into
    /// the one pair a control surface draws.
    #[serde(default, deserialize_with = "de_value_table")]
    pub values: Option<IndexMap<String, String>>,
    /// What this parameter means, in the spec author's own words.
    ///
    /// Parsed because it is the sentence a client shows when it has to ask a
    /// person for the value: [`crate::spec::credentials`] reads it off a
    /// `source: credential:<name>` parameter, which is the BLE half of the
    /// join it already does for network commands.
    #[serde(default)]
    pub description: Option<String>,
    /// Number semantics of the value this parameter carries, shared with
    /// [`FormatField`]: the client encodes by inverting
    /// `raw = round((value - value_offset) / scale)`, which is why the
    /// transform is linear.
    #[serde(default)]
    pub scale: Option<f64>,
    #[serde(default)]
    pub value_offset: Option<f64>,
    #[serde(default)]
    pub unit: Option<String>,
    /// How many bytes a `bytes` value may hold.
    #[serde(default)]
    pub min_length: Option<usize>,
    #[serde(default)]
    pub max_length: Option<usize>,
    /// Free-form documentation about the parameter.
    #[serde(default)]
    pub notes: Option<String>,
    /// Byte order for multi-byte parameters. Defaults to little-endian when
    /// absent; protocols with big-endian headers (e.g. Daniao DNX) declare it.
    #[serde(default)]
    pub endianness: Option<Endianness>,
    /// Transport role the ENCODER fills, rather than the caller: `sequence`
    /// (a message serial), `packet_length` (the total encoded length), and
    /// `checksum` (an additive frame checksum). This is what lets a spec
    /// declare header/trailer fields the client computes without the caller
    /// having to.
    #[serde(default)]
    pub auto: Option<AutoRole>,
    /// Where the CLIENT obtains this value when it is not one the user sets:
    /// `credential:<name>`, a secret stored at pairing time.
    ///
    /// The BLE sibling of [`SpecCommandParameter::source`], and it shares that
    /// field's contract exactly: obtaining the value is part of the send, so a
    /// client reaching the wire without it must fail visibly rather than
    /// substitute anything — which is why a `source` parameter carries no
    /// `default` and is never a control.
    ///
    /// Parsed here so it cannot become one. The struct had no such field and
    /// no extensions bag, so `source:` on a BLE parameter was discarded at
    /// parse and the generic command surface would have drawn it as a free
    /// slider seeded at its minimum — a device's stored password rendered as a
    /// knob, and a wrong secret sent instead of an honest "not paired yet".
    /// No vendored spec declares one today; the point is that the first one
    /// will not have to discover this.
    #[serde(default)]
    pub source: Option<String>,
    /// First frame byte an `auto: checksum` sums over, counting from the
    /// start of the encoded frame. Defaults to 1 when absent: treadmills like
    /// the KingSmith WalkingPad checksum everything after their fixed header
    /// byte, so the common case must cost the spec author nothing. Only read
    /// when [`Self::auto`] is `Checksum`.
    #[serde(default)]
    pub checksum_start: Option<usize>,
    /// Value XORed into an `auto: checksum` after the sum is reduced mod 256.
    /// Vendors rebadge the same protocol with a different constant (UREVO's
    /// variant of the WalkingPad frame XORs with 0x5A), so it is data, not a
    /// hardcoded step. Only read when [`Self::auto`] is `Checksum`.
    #[serde(default)]
    pub checksum_xor: Option<i64>,
}

/// Byte order for a multi-byte [`Parameter`] / template field.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Endianness {
    Little,
    Big,
}

/// A transport field the encoder fills in rather than the caller.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AutoRole {
    /// The total encoded packet length in bytes.
    PacketLength,
    /// A per-message sequence number (0 unless a stateful caller supplies one).
    Sequence,
    /// An additive frame checksum: the sum of the bytes already emitted (from
    /// `checksum_start` on) mod 256, then XORed with `checksum_xor`.
    Checksum,
    /// The same span reduced with XOR instead of addition — every Govee
    /// 20-byte frame ends in one, over bytes 0..18 (`checksum_start: 0`).
    ///
    /// A distinct role rather than a flag on [`AutoRole::Checksum`] because
    /// the two produce different bytes from the same frame, and a reader that
    /// took an unknown modifier as "additive" would send a packet the device
    /// silently drops. `checksum_xor` does not apply: it salts the additive
    /// result, and no XOR frame in the catalogue carries one.
    XorChecksum,
    /// CRC-16/MODBUS over the same span: reflected polynomial 0xA001, init
    /// 0xFFFF, no final xor. MODBUS-RTU framing, as Bluetti carries over GATT
    /// (`[addr][function][payload][crc lo][crc hi]`, `checksum_start: 0`
    /// because the address byte is covered).
    ///
    /// Two bytes wide, unlike the other checksum roles — the parameter
    /// declares `type: uint16` and the ordinary numeric path emits it, so
    /// MODBUS's low-byte-first convention falls out of the default
    /// little-endian rather than being special-cased here.
    ///
    /// Named as a whole algorithm rather than assembled from width/poly/init/
    /// reflect/xorout knobs: a spec that got one knob wrong would still
    /// validate and still produce a plausible wrong CRC, which is the failure
    /// mode this vocabulary exists to avoid.
    Crc16Modbus,
    /// The additive span sum SUBTRACTED FROM `checksum_xor`:
    /// `(checksum_xor - sum) & 0xFF`. The seed-minus-sum idiom on BIO-key
    /// TouchLock frames (`checksum_start: 0`, `checksum_xor: 0x5A`).
    ///
    /// Its own role rather than `checksum` with a negative salt, for the
    /// reason [`AutoRole::XorChecksum`] is: the two differ in every byte, and
    /// a reader that did not know the spelling must refuse the command rather
    /// than send the additive one. `checksum_xor` is reused as the seed so one
    /// constant travels with either seed-flavoured idiom.
    SubtractChecksum,
    /// CRC-8/SMBUS over the same span: polynomial 0x07, init 0x00, no
    /// reflection, no final xor. One byte. The cat printers frame
    /// `[0x51 0x78 cmd 0x00 len 0x00][payload][crc][0xFF]` and compute it over
    /// the payload alone, so they say `checksum_start: 6`.
    ///
    /// A whole named algorithm for the reason [`AutoRole::Crc16Modbus`] is.
    Crc8,
}

impl std::fmt::Display for AutoRole {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        // The wire spelling, matching the serde snake_case names — DTOs render
        // the role through this so Dart sees exactly what the spec wrote.
        match self {
            AutoRole::PacketLength => write!(f, "packet_length"),
            AutoRole::Sequence => write!(f, "sequence"),
            AutoRole::Checksum => write!(f, "checksum"),
            AutoRole::XorChecksum => write!(f, "xor_checksum"),
            AutoRole::Crc16Modbus => write!(f, "crc16_modbus"),
            AutoRole::SubtractChecksum => write!(f, "subtract_checksum"),
            AutoRole::Crc8 => write!(f, "crc8"),
        }
    }
}

/// Same rationale as [`FormatField`]'s: only `type` is load-bearing, and the
/// optional set grows with the schema. `Bytes` is the placeholder because it
/// carries no numeric range, so a literal that forgets to state its real type
/// fails validation loudly rather than silently encoding as a byte.
impl Default for Parameter {
    fn default() -> Self {
        Self {
            min_length: None,
            max_length: None,
            value_type: ValueType::Bytes,
            min: None,
            max: None,
            default: None,
            allowed: None,
            texts: None,
            decimals: None,
            labels: None,
            values: None,
            description: None,
            scale: None,
            value_offset: None,
            unit: None,
            notes: None,
            endianness: None,
            source: None,
            auto: None,
            checksum_start: None,
            checksum_xor: None,
        }
    }
}

impl Parameter {
    /// Whether a generic control surface should draw a control for this
    /// parameter — the schema's rule, in one place.
    ///
    /// The schema states it on both the BLE and the network parameter:
    /// "a consumer building a generic control surface draws controls only for
    /// parameters that are none of `auto`, `default`, `source`". Each of the
    /// three answers the same question — what happens when the caller supplies
    /// nothing — and answers it without the user: the encoder computes an
    /// `auto`, substitutes a `default`, and fetches a `source`.
    ///
    /// Written here rather than at each call site because it was written at
    /// each call site and they disagreed. The entity resolver tested
    /// `default || auto`; the raw command browser tested `auto` alone, so 150
    /// defaulted parameters across eight specs drew knobs — SmartDawn's
    /// `power_on`, a fixed "turn on", offered four sliders for DDP filler,
    /// one of them a 0..4294967295 range over a connection id. Neither tested
    /// `source`, which nothing parsed.
    pub fn is_user_settable(&self) -> bool {
        self.auto.is_none() && self.default.is_none() && self.source.is_none()
    }

    /// The stored credential this parameter is filled from, if it names one.
    pub fn credential_name(&self) -> Option<&str> {
        use crate::protocol::http::{parse_source, SourceScheme};
        match self.source.as_deref().and_then(parse_source)? {
            SourceScheme::Credential(name) => Some(name),
            _ => None,
        }
    }

    /// The type a client gives this parameter's value as. A number stands for
    /// some text parameters: the digits of a whole number, for one counted in
    /// a `unit`, and which of [`Self::texts`] to send.
    pub fn carried_type(&self) -> ValueType {
        if self.value_type == ValueType::String {
            match self.decimals {
                Some(0) => return ValueType::Uint32,
                Some(_) => return ValueType::Float32,
                None => {}
            }
        }
        let text = self.value_type == ValueType::String && self.is_user_settable();
        match (text, &self.texts, &self.unit) {
            (true, Some(_), _) => ValueType::Uint8,
            (true, None, Some(_)) => ValueType::Uint32,
            _ => self.value_type.clone(),
        }
    }

    /// The choices this parameter offers, as (raw value, label) pairs in the
    /// order the spec declares them — or `None` when it offers a range rather
    /// than a set.
    ///
    /// The catalogue states the same fact two ways and a control surface must
    /// not care which: `allowed` (+ optional `labels`) is what the schema
    /// declares, `values` is the raw→label code table nine parameters write
    /// instead. `allowed` wins where both are present, because it is the one
    /// the schema defines and the one the parser bounds-checks; the `values`
    /// table then only supplies labels for the values `allowed` lists.
    ///
    /// With no `allowed`, `labels` name the values of a contiguous
    /// `min`..`max` range instead, `min` first — a range is the natural way
    /// to write a set with no gaps.
    ///
    /// A label is never paired by guesswork: `labels` shorter or longer than
    /// `allowed` (or the range) is dropped entirely rather than zipped, because mislabelling
    /// a value the device really acts on is worse than showing the number.
    /// That is why the label is an `Option` per value and not a parallel
    /// list — a value nobody named says so, and a consumer shows the number.
    ///
    /// Entries outside the declared type are NOT filtered here — the parser
    /// rejects such a spec outright (`AllowedValueOutsideBounds`), so by the
    /// time anything asks, every entry is sendable.
    pub fn allowed_with_labels(&self) -> Option<Vec<(i64, Option<String>)>> {
        if let Some(allowed) = self.allowed.as_ref().filter(|a| !a.is_empty()) {
            let paired = match &self.labels {
                Some(labels) if labels.len() == allowed.len() => Some(labels),
                _ => None,
            };
            return Some(
                allowed
                    .iter()
                    .enumerate()
                    .map(|(i, &value)| {
                        let label = paired
                            .map(|labels| labels[i].clone())
                            .or_else(|| self.values.as_ref()?.get(&value.to_string()).cloned());
                        (value, label)
                    })
                    .collect(),
            );
        }
        // `labels` beside a contiguous `min`..`max` range name its values, one
        // per value, `min` first — how the catalogue writes a two-position
        // switch (`min: 0, max: 1, labels: [off, on]`); `allowed` is kept for
        // sets with gaps. Only an exact count pairs them, for the reason the
        // `allowed` arm drops a mismatched list: a label on the wrong value
        // is worse than a number.
        if let (Some(labels), Some(lo), Some(hi)) = (self.labels.as_ref(), self.min, self.max) {
            if hi >= lo && (hi - lo + 1) as usize == labels.len() {
                return Some(
                    (lo..=hi)
                        .zip(labels.iter())
                        .map(|(value, label)| (value, Some(label.clone())))
                        .collect(),
                );
            }
        }
        // A `values` table on its own IS the set: the keys are the raw values
        // the device accepts. A key that is not an integer is not a raw wire
        // value — `de_value_table` keeps `default:`-style keys verbatim — so
        // it is skipped rather than allowed to collapse the table.
        let table = self.values.as_ref().filter(|t| !t.is_empty())?;
        let pairs: Vec<(i64, Option<String>)> = table
            .iter()
            .filter_map(|(raw, label)| Some((raw.parse::<i64>().ok()?, Some(label.clone()))))
            .collect();
        (!pairs.is_empty()).then_some(pairs)
    }

    /// Whether this parameter states the meaning of its value rather than
    /// only its width — i.e. carries a transform worth inverting.
    pub fn has_number_semantics(&self) -> bool {
        self.scale.is_some() || self.value_offset.is_some()
    }
}

/// The trust policy for a `default_scheme: https` LAN device's certificate.
///
/// A LAN device's certificate is almost never publicly verifiable — the chain
/// ends at a self-signed leaf or a vendor CA no platform store carries — so
/// every client has to make a decision the platform cannot make for it. This
/// block is the spec making that decision explicit instead of leaving each
/// consumer to invent one.
///
/// It was parsed by nothing. Two specs (the Envoy and SmartCast) declare
/// `verification: trust_on_first_use`, and what they got was every TLS client
/// in the consumer accepting any certificate from anyone — the exact policy
/// `none` names, applied to devices that asked for pinning.
#[derive(Debug, Clone, Deserialize, Default)]
pub struct TlsPolicy {
    /// The certificate will never validate against a public chain, so the
    /// consumer's trust decision is its own to make and to state.
    #[serde(default)]
    pub self_signed: bool,
    /// `standard` | `trust_on_first_use` | `vendor_ca` | `none`.
    ///
    /// Untyped for the usual tolerance reason: a policy this build has not
    /// heard of must read as "unknown" — which a consumer treats as its most
    /// cautious known behaviour — rather than failing the whole spec.
    #[serde(default)]
    pub verification: Option<String>,
    #[serde(default)]
    pub notes: Option<String>,
}

/// Binary format field for parsing readable/notifiable characteristic values.
#[derive(Debug, Clone, Deserialize)]
pub struct FormatField {
    pub offset: usize,
    pub length: usize,
    pub name: String,
    #[serde(rename = "type")]
    pub field_type: ValueType,
    /// Optional default value the mock simulator returns for unwritten reads.
    /// Use a YAML scalar matching the field type — e.g. `mock_default: 80` for
    /// numeric types, `mock_default: true` for `bool`. When absent the
    /// simulator falls back to a name-based heuristic (see `mock/simulator.rs`).
    #[serde(default)]
    pub mock_default: Option<serde_yaml::Value>,
    /// Multiplier converting the raw integer into the physical quantity the
    /// field's `unit` names — a Bluetooth SIG temperature characteristic is
    /// `int16` with `scale: 0.01`, so a raw 2350 is 23.5 °C.
    ///
    /// This is the per-field twin of an entity's `state_mapping.scale`. Both
    /// exist upstream: `airthings-wave-family` and `xiaomi-miflora` declare it
    /// here, `ember-mug` declares it on the entity. Ignoring this one made the
    /// affected readings wrong by two orders of magnitude.
    #[serde(default)]
    pub scale: Option<f64>,
    /// Additive term applied after [`Self::scale`]:
    /// `value = raw * scale + value_offset`.
    ///
    /// Most real scalings carry one — the automotive `x - 40` idiom, or the
    /// Gerbing heat controller's `raw * 0.5 + 85` °F — and dropping it makes
    /// the reading quietly wrong rather than visibly broken. Named
    /// `value_offset` upstream because bare `offset` already means a byte
    /// position on this struct.
    ///
    /// The transform is linear on purpose: a command parameter carrying the
    /// same semantics is encoded by inverting it,
    /// `raw = round((value - value_offset) / scale)`.
    #[serde(default)]
    pub value_offset: Option<f64>,
    /// Unit symbol for the decoded field, used when the entity that surfaces
    /// this reading does not name one itself.
    #[serde(default)]
    pub unit: Option<String>,
    /// Code table for an enumerated number: raw value → human name, e.g.
    /// Ember's `liquid_state` (`5: heating`) or its C/F display preference.
    /// Keys are integers in YAML; normalized to strings so a consumer never
    /// has to care whether the author wrote `0`, `0x46` or `"0"`.
    #[serde(default, deserialize_with = "de_value_table")]
    pub values: Option<IndexMap<String, String>>,
    /// Whether the wire unit is a constant of the protocol (`fixed`, the
    /// default) or follows a device setting (`device_setting`).
    ///
    /// Confusing the two corrupts every reading: Ember always encodes
    /// centi-°C and its C/F characteristic changes only the display, while the
    /// Inkbird iBBQ transmits raw numbers in whichever unit the device is
    /// currently set to — the same raw 165 is 165 °C or 165 °F.
    #[serde(default)]
    pub unit_source: Option<String>,
    /// Where to learn the unit when [`Self::unit_source`] is `device_setting`.
    /// The schema requires it in that case, so a consumer always has an exit.
    #[serde(default)]
    pub unit_reference: Option<String>,
    /// Byte order of a multi-byte integer field: `little` (the default and
    /// BLE's overwhelming convention) or `big`.
    ///
    /// Parsed as a string rather than an enum so an unrecognised spelling
    /// degrades to the default instead of failing the whole spec — the
    /// difference between one field reading a plausible wrong number and a
    /// device disappearing from the catalogue. [`Self::is_big_endian`] is the
    /// only reader.
    #[serde(default)]
    pub endianness: Option<String>,
    /// Bit mask picking a bit field out of a packed integer, applied before
    /// anything else: `raw = (raw & mask) >> trailing_zeros(mask)` (the
    /// schema's definition). Several fields may share one byte this way —
    /// the Lumalou packs two nibbles per byte, Hotwired a gauge step beside
    /// a charger flag.
    #[serde(default)]
    pub mask: Option<u64>,
}

/// Every field but the four that locate and size the value is optional, and
/// the optional set grows as upstream's number-semantics vocabulary does.
/// Written by hand so `ValueType` keeps no arbitrary default of its own; the
/// placeholder here only ever applies to a `..Default::default()` literal,
/// which must then state the type it means.
impl Default for FormatField {
    fn default() -> Self {
        Self {
            offset: 0,
            length: 0,
            name: String::new(),
            field_type: ValueType::Bytes,
            mock_default: None,
            scale: None,
            value_offset: None,
            unit: None,
            values: None,
            unit_source: None,
            unit_reference: None,
            endianness: None,
            mask: None,
        }
    }
}

impl FormatField {
    /// True when this field's unit is not a constant of the protocol, so a
    /// reading rendered with a fixed unit would be a guess.
    pub fn unit_follows_device_setting(&self) -> bool {
        self.unit_source.as_deref() == Some("device_setting")
    }

    /// Whether this field's bytes are most-significant-first.
    ///
    /// Anything other than an explicit `big` is little-endian: that is the
    /// schema's default, BLE's convention, and what every spec in the
    /// catalogue currently states. Defaulting an unrecognised spelling to
    /// little rather than rejecting it keeps a typo to one wrong field
    /// instead of one missing device — and little is the reading that was
    /// already being given before this key was honoured at all.
    pub fn is_big_endian(&self) -> bool {
        self.endianness.as_deref() == Some("big")
    }
}

/// Deserialize a `values:` code table, accepting integer, hex-string or
/// string keys and normalizing all of them to decimal strings.
///
/// Authors write `0: standby` (a YAML integer) and `0x46: F` (which YAML
/// parses as the string "0x46", since YAML 1.2 has no hex scalar). Both mean
/// a raw numeric code, so both normalize to the same decimal form a decoded
/// value will be looked up by. Anything genuinely non-numeric (`default:` in
/// upstream's `unit_values`) is kept verbatim rather than rejected.
fn de_value_table<'de, D>(deserializer: D) -> Result<Option<IndexMap<String, String>>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let Some(raw) =
        Option::<IndexMap<serde_yaml::Value, serde_yaml::Value>>::deserialize(deserializer)?
    else {
        return Ok(None);
    };

    let mut table = IndexMap::with_capacity(raw.len());
    for (key, value) in raw {
        let key = match &key {
            serde_yaml::Value::Number(n) => n.to_string(),
            serde_yaml::Value::Bool(b) => b.to_string(),
            serde_yaml::Value::String(s) => s
                .strip_prefix("0x")
                .or_else(|| s.strip_prefix("0X"))
                .and_then(|hex| i64::from_str_radix(hex, 16).ok())
                .map_or_else(|| s.clone(), |n| n.to_string()),
            other => {
                return Err(serde::de::Error::custom(format!(
                    "value table keys must be scalars, got {other:?}"
                )))
            }
        };
        // Values are names; a YAML author may leave one unquoted and have it
        // parse as a number or bool, so render whatever arrived as text.
        let value = match value {
            serde_yaml::Value::String(s) => s,
            serde_yaml::Value::Number(n) => n.to_string(),
            serde_yaml::Value::Bool(b) => b.to_string(),
            other => {
                return Err(serde::de::Error::custom(format!(
                    "value table entries must be scalars, got {other:?}"
                )))
            }
        };
        table.insert(key, value);
    }
    Ok(Some(table))
}

/// Supported value types for encoding/decoding.
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum ValueType {
    Bool,
    Uint8,
    Uint16,
    Int8,
    Int16,
    Int32,
    /// Three bytes, unsigned. Not a width any language has a name for, and
    /// that is exactly why it needs one here: fitness hardware counts
    /// distance, steps and elapsed seconds in 24 bits because two bytes run
    /// out at 65535 and four would waste one on a 20-byte notification.
    /// KingSmith's WalkingPad reports all three that way. Without this the
    /// fields could only be typed `bytes`, and a `bytes` field renders as
    /// hex — a step count displayed as `4E 12 00`.
    Uint24,
    Uint32,
    /// A protobuf base-128 varint (LEB128, unsigned): 1 byte for values
    /// <= 127, more for larger ones. Variable width, so it has no
    /// `fixed_byte_size`. Used for protobuf command fields whose value can
    /// exceed 127 (e.g. SmartDawn brightness 0-255, packed pixel colors).
    Varint,
    Float32,
    Bytes,
    String,
}

impl std::fmt::Display for ValueType {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ValueType::Bool => write!(f, "bool"),
            ValueType::Uint8 => write!(f, "uint8"),
            ValueType::Uint16 => write!(f, "uint16"),
            ValueType::Int8 => write!(f, "int8"),
            ValueType::Int16 => write!(f, "int16"),
            ValueType::Int32 => write!(f, "int32"),
            ValueType::Uint24 => write!(f, "uint24"),
            ValueType::Uint32 => write!(f, "uint32"),
            ValueType::Varint => write!(f, "varint"),
            ValueType::Float32 => write!(f, "float32"),
            ValueType::Bytes => write!(f, "bytes"),
            ValueType::String => write!(f, "string"),
        }
    }
}

impl ValueType {
    /// Required byte width for fixed-size types. Returns `None` for
    /// variable-length types (`Bytes`, `String`).
    pub fn fixed_byte_size(&self) -> Option<usize> {
        match self {
            ValueType::Bool | ValueType::Uint8 | ValueType::Int8 => Some(1),
            ValueType::Uint16 | ValueType::Int16 => Some(2),
            ValueType::Uint24 => Some(3),
            ValueType::Int32 | ValueType::Uint32 | ValueType::Float32 => Some(4),
            // Varint width depends on the value, so it is not fixed.
            ValueType::Varint | ValueType::Bytes | ValueType::String => None,
        }
    }

    /// Whether `coerce_param` can turn an FFI `f64` into wire bytes of this
    /// type.
    ///
    /// `bytes` and `string` cannot: the FFI carries parameters as
    /// `HashMap<String, f64>`, and there is no number that means "these 26
    /// octets". A template referencing one can never encode, which is why
    /// `CommandDto` must report such a command unencodable rather than
    /// offering a Send that fails on every press — the same rule the `Bool`
    /// arm of `coerce_param` already exists to keep.
    pub fn is_encodable_param(&self) -> bool {
        !matches!(self, ValueType::Bytes | ValueType::String)
    }

    /// Inclusive `[min, max]` range that fits in this type, used to validate
    /// `Parameter.min`/`max` declarations at parse time. Returns `None` for
    /// variable-length types where bounds don't apply.
    pub fn integer_range(&self) -> Option<(i64, i64)> {
        match self {
            ValueType::Bool => Some((0, 1)),
            ValueType::Uint8 => Some((u8::MIN as i64, u8::MAX as i64)),
            ValueType::Uint16 => Some((u16::MIN as i64, u16::MAX as i64)),
            ValueType::Int8 => Some((i8::MIN as i64, i8::MAX as i64)),
            ValueType::Int16 => Some((i16::MIN as i64, i16::MAX as i64)),
            ValueType::Int32 => Some((i32::MIN as i64, i32::MAX as i64)),
            ValueType::Uint24 => Some((0, 0xFF_FFFF)),
            ValueType::Uint32 | ValueType::Varint => Some((0, u32::MAX as i64)),
            // The schema's parameter bounds are integers even for a float;
            // 2^53 is the widest magnitude every f64 represents exactly.
            ValueType::Float32 => Some((-(1_i64 << 53), 1_i64 << 53)),
            ValueType::Bytes | ValueType::String => None,
        }
    }
}

// Unlike IndexMap's default visitor, reject an entry before it can replace
// the first one with the same key: a command name, a network command's
// parameter, or a characteristic command's parameter. A hostile spec could
// otherwise show a reviewer one definition and run another. Deserialize directly from YAML to
// preserve serde_yaml's scalar-to-string handling in the surrounding spec.
fn unique_keys<'de, D, T>(deserializer: D) -> Result<IndexMap<String, T>, D::Error>
where
    D: serde::Deserializer<'de>,
    T: Deserialize<'de>,
{
    struct Commands<T>(std::marker::PhantomData<T>);
    impl<'de, T: Deserialize<'de>> serde::de::Visitor<'de> for Commands<T> {
        type Value = IndexMap<String, T>;
        fn expecting(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
            f.write_str("a mapping with unique keys")
        }
        fn visit_map<M: serde::de::MapAccess<'de>>(
            self,
            mut map: M,
        ) -> Result<Self::Value, M::Error> {
            let mut commands = IndexMap::new();
            while let Some(name) = map.next_key::<String>()? {
                if commands.contains_key(&name) {
                    return Err(serde::de::Error::custom(format!(
                        "duplicate mapping key '{name}'"
                    )));
                }
                commands.insert(name, map.next_value()?);
            }
            Ok(commands)
        }
    }
    deserializer.deserialize_map(Commands(std::marker::PhantomData))
}

fn optional_unique_keys<'de, D, T>(deserializer: D) -> Result<Option<IndexMap<String, T>>, D::Error>
where
    D: serde::Deserializer<'de>,
    T: Deserialize<'de>,
{
    #[derive(Deserialize)]
    #[serde(bound(deserialize = "T: Deserialize<'de>"))]
    struct Commands<T>(#[serde(deserialize_with = "unique_keys")] IndexMap<String, T>);
    Ok(Option::<Commands<T>>::deserialize(deserializer)?.map(|commands| commands.0))
}
