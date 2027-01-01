// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Public API exposed to Flutter via flutter_rust_bridge.
//! This module defines the FFI boundary — keep types simple and serializable.

use std::collections::HashMap;

use flutter_rust_bridge::frb;

use crate::codec::types::DecodedValue;
use crate::protocol::dispatch::select_protocol;
use crate::protocol::profiles;
use crate::protocol::profiles::normalize_uuid;
use crate::protocol::traits::DeviceProtocol;
use crate::spec::bindings;
use crate::spec::parser::parse_device_spec;
use crate::spec::types::{
    name_has_prefix, normalize_service_type, Characteristic, CharacteristicProperty, Command,
    DeviceSpec, Entity, FormatField, Identification, MacPrefix, MacPrefixConfidence, Parameter,
    SafetyAdvisory, SecurityAdvisory, Service, TemplateElement,
};

// ── DTO types for the FFI boundary ──────────────────────────────────────────
// These are simpler, FRB-friendly versions of the internal types.

/// A device's known security problem, flattened for the FFI. The mitigation is
/// split into two optional scalars rather than a nested struct so the whole
/// advisory crosses as one flat record. See [`SecurityAdvisory`].
#[derive(Debug, Clone)]
pub struct SecurityAdvisoryDto {
    /// `vulnerable`, `reported`, or `malicious` — the app colours and words the
    /// warning by this, and treats `malicious` (a skimmer) as a scan alert.
    pub severity: String,
    pub summary: String,
    pub detail: Option<String>,
    pub advisory_url: Option<String>,
    pub mitigation_summary: Option<String>,
    pub mitigation_url: Option<String>,
}

impl From<&SecurityAdvisory> for SecurityAdvisoryDto {
    fn from(a: &SecurityAdvisory) -> Self {
        Self {
            severity: a.severity.to_string(),
            summary: a.summary.clone(),
            detail: a.detail.clone(),
            advisory_url: a.advisory_url.clone(),
            mitigation_summary: a.mitigation.as_ref().map(|m| m.summary.clone()),
            mitigation_url: a.mitigation.as_ref().and_then(|m| m.url.clone()),
        }
    }
}

/// A physical-safety hazard in operating the device, flattened for FFI. Unlike a
/// [`SecurityAdvisoryDto`] the app keeps the controls and shows this as a
/// banner; when `acknowledge_required` is set it asks once before enabling them.
/// See [`SafetyAdvisory`].
#[derive(Debug, Clone)]
pub struct SafetyAdvisoryDto {
    /// `caution`, `warning`, or `danger` — the app colours the banner by this.
    pub severity: String,
    pub summary: String,
    pub detail: Option<String>,
    pub acknowledge_required: bool,
    pub advisory_url: Option<String>,
    /// A Wayback Machine snapshot of `advisory_url`, offered as a fallback.
    pub advisory_archive_url: Option<String>,
}

impl From<&SafetyAdvisory> for SafetyAdvisoryDto {
    fn from(a: &SafetyAdvisory) -> Self {
        Self {
            severity: a.severity.to_string(),
            summary: a.summary.clone(),
            detail: a.detail.clone(),
            acknowledge_required: a.acknowledge_required,
            advisory_url: a.advisory_url.clone(),
            advisory_archive_url: a.advisory_archive_url.clone(),
        }
    }
}

/// One entry of a spec's `local_access.software`: known third-party software
/// that provides or restores local control.
#[derive(Debug, Clone)]
pub struct LocalAccessSoftwareDto {
    pub name: String,
    pub vendor: Option<String>,
    pub url: Option<String>,
    /// `controller`, `bridge_daemon`, `credential_tool` or
    /// `reference_implementation`.
    pub role: String,
    pub language: Option<String>,
    pub license: Option<String>,
    pub covers: Option<String>,
    pub transcribed: Option<bool>,
    pub notes: Option<String>,
}

/// One GATT service the phone hosts for the device.
#[derive(Debug, Clone)]
pub struct ClientHostedServiceDto {
    pub uuid: String,
    pub name: String,
    pub requirement: Option<String>,
    pub link: Option<String>,
    pub advertised: Option<bool>,
    pub characteristics: Vec<ClientHostedCharacteristicDto>,
    pub notes: Option<String>,
}

/// One characteristic on a client-hosted GATT service.
#[derive(Debug, Clone)]
pub struct ClientHostedCharacteristicDto {
    pub uuid: String,
    pub name: String,
    pub properties: Vec<String>,
    pub notes: Option<String>,
}

/// A parsed device specification, ready for use by the Flutter app.
// `#[frb]` on the struct is what lets the field-level `frb(default)` below
// exist: the attribute macro strips its own field attributes.
#[frb]
#[derive(Debug, Clone)]
pub struct DeviceSpecDto {
    pub device_name: String,
    pub manufacturer: String,
    pub manufacturer_status: String,
    pub protocol: String,
    /// Broad device class from the spec schema's closed vocabulary (`light`,
    /// `display`, `sensor`, `motor`, `switch`, `tv`, …), which the app maps to
    /// the icon it draws for the device. Carried across as the raw string so a
    /// category added upstream after this build still reaches Dart, which
    /// decides what to do with a value it does not recognise.
    pub category: Option<String>,
    /// Ordered domain/kind/subtype classification (`measurement`, `health`,
    /// `pulse_oximetry`), used to select a measurement surface without matching
    /// a device's display name. Empty for older catalogue entries.
    #[frb(default = "const []")]
    pub category_hierarchy: Vec<String>,
    /// Finer-grained glyph token than `category` (`nas`, `power-strip`, `phone`,
    /// …), carried as the raw string; the Dart resolver owns the table and
    /// falls back to the category icon for one it does not know.
    pub pictogram: Option<String>,
    /// URL template to the device's own admin page, `{address}` for the host.
    pub admin_url: Option<String>,
    /// `supported` (default) vs `identify_only` — whether this app drives the
    /// device or only recognises it and hands off. Raw string, absent =
    /// supported.
    pub integration: Option<String>,
    /// A known security problem with this device, when the spec declares one —
    /// the app warns rather than controls. See [`SecurityAdvisoryDto`].
    pub security_advisory: Option<SecurityAdvisoryDto>,
    /// A physical-safety hazard in operating the device (an IPL handset), when
    /// the spec declares one — the app warns AND keeps the controls. See
    /// [`SafetyAdvisoryDto`].
    pub safety_advisory: Option<SafetyAdvisoryDto>,
    /// `Some(true)` when the spec says BlueZ's GATT client cannot drive this
    /// device but a raw ATT channel can (`device.host_compatibility`: `stack:
    /// bluez`, `status: incompatible`, `workaround: raw_att`, no `variants`);
    /// `None` otherwise — never `Some(false)`, so the generated Dart
    /// parameter stays optional. A Linux consumer owns the device's ATT
    /// fixed channel from its FIRST connect rather than handing it to
    /// bluetoothd, which would stall on it for 32 s and then publish no
    /// services. Every other platform ignores it.
    pub bluez_raw_att: Option<bool>,
    pub notes: Option<String>,
    /// Every BLE local name prefix this device family advertises under, in
    /// spec order. Plural because a family sold as several rebadged models has
    /// several -- the Inkbird thermometer ships under eight names with no
    /// shared prefix. Empty when the spec declares none.
    pub local_name_prefixes: Vec<String>,
    /// EXACT advertised names this spec matches whole-string (not a prefix).
    /// Empty when the spec declares none.
    pub local_names: Vec<String>,
    pub service_uuids: Vec<String>,
    /// Whether a name and an advertised service UUID are both needed: the UUID
    /// is one unrelated devices share. See `match_axes`.
    #[frb(default = "false")]
    pub require_name_and_service: bool,
    /// Whether the owner can rename the device, so that a name which does not
    /// match is no evidence against this spec.
    #[frb(default = "false")]
    pub local_name_advisory: bool,
    /// Service data that breaks ties. See [`ServiceDataShapeDto`].
    #[frb(default = "const []")]
    pub service_data: Vec<ServiceDataShapeDto>,
    /// Bluetooth SIG company IDs this device family advertises in its
    /// manufacturer-specific data, primary first. Empty when the spec declares
    /// none.
    pub company_ids: Vec<u16>,
    /// Manufacturer-data payload prefixes from the `discovery` block, one per
    /// company id each matcher covers. What narrows a company id a whole
    /// platform advertises under to this product; see
    /// [`ManufacturerPrefixDto`]. Empty when the spec declares none.
    /// Defaulted on the Dart side so the fixtures that build a spec by hand
    /// need not name it.
    #[frb(default = "const []")]
    pub manufacturer_data_prefixes: Vec<ManufacturerPrefixDto>,
    /// The `match: masked` payload shapes from the same block; see
    /// [`ManufacturerMaskDto`].
    #[frb(default = "const []")]
    pub manufacturer_data_masks: Vec<ManufacturerMaskDto>,
    /// IEEE OUI prefixes seen on this device's MAC address, e.g. `C4:7C:8D`.
    /// Empty when the spec declares none. See [`MatchConfidence`] for why these
    /// only ever rank a device rather than identify one, and
    /// [`MacPrefixConfidence`] for how much any one of them is worth.
    pub mac_prefixes: Vec<MacPrefixDto>,
    /// Every mDNS/DNS-SD service type this device announces itself under, e.g.
    /// `_hue._tcp`. The network counterpart of a vendor service UUID.
    ///
    /// Plural because the schema states a type in two places and most of the
    /// catalogue uses only the second; `DeviceInfo::mdns_service_types` unions
    /// them and states why. Empty on a spec that names none.
    pub mdns_service_types: Vec<String>,
    /// SSDP/UPnP search targets this device answers to.
    pub ssdp_search_targets: Vec<String>,
    /// Vendor LAN protocols this device is identified by answering (Kasa's
    /// `tplink-smarthome`). A strong network identifier for hardware with no
    /// mDNS/SSDP presence.
    pub lan_protocols: Vec<String>,
    /// Default TCP port for the device's local API.
    pub default_port: Option<u16>,
    /// BLE local-name matchers from the `discovery` block — the regex and
    /// substring comparisons `local_name_prefixes`/`local_names` cannot
    /// express. See [`NameMatchDto`].
    pub name_matchers: Vec<NameMatchDto>,
    /// TXT-record conditions narrowing one of this spec's mDNS service types
    /// from a platform to this device. See [`TxtMatchGroupDto`].
    pub txt_match_groups: Vec<TxtMatchGroupDto>,
    /// The service types this spec is the catch-all for, as
    /// `normalize_service_type` stems. See [`SpecIdentityDto`].
    pub platform_fallback_types: Vec<String>,
    pub services: Vec<ServiceDto>,
    /// The spec's `local_access.status`, as written: `native` (the device can
    /// be driven locally as shipped), `bridge_hardware` /
    /// `replacement_hardware` (only with extra or swapped hardware), or
    /// `none_known` — no local path exists and this app cannot control it,
    /// which a UI should say BEFORE someone adopts or buys one. `None` when
    /// the spec makes no statement (most BLE specs: being here is the
    /// statement). Carried raw so a status added upstream still crosses.
    pub local_access_status: Option<String>,
    /// The spec's own sentence or two on what that status means for this
    /// device — what works, what does not, what it would take.
    pub local_access_summary: Option<String>,
    /// Third-party software the spec names as providing or restoring local
    /// control (`local_access.software`) — a controller library, bridge
    /// daemon, credential tool or reference implementation.
    #[frb(default = "const []")]
    pub local_access_software: Vec<LocalAccessSoftwareDto>,
    /// GATT services the phone hosts for the device (`client_hosted_services`).
    /// Never part of the device's own [`Self::services`].
    #[frb(default = "const []")]
    pub client_hosted_services: Vec<ClientHostedServiceDto>,
    /// Named consumer-side protocol handler (`daniao_ddp`, `rabbit_air`,
    /// `roomba_mqtt`, …), when the spec declares one. Surfaced so Dart can
    /// select a spec by the handler it implements instead of matching
    /// discovery strings.
    pub protocol_handler: Option<String>,
    /// Declared sensor/control surfaces that resolve to a real characteristic,
    /// in spec order. This is what lets the app render named readings with
    /// units instead of a raw GATT browser.
    pub entities: Vec<EntityDto>,
    /// Names of declared entities that did NOT cross — nothing about them
    /// resolves against this spec (their characteristic is absent, their
    /// commands unsendable). The honest half of the hide rule: the UI hides
    /// them as controls but can say "N controls not yet supported" instead
    /// of silently pretending the spec never declared them.
    pub hidden_entity_names: Vec<String>,
    /// The spec's `image_upload` feature, when it declares one — pixel
    /// displays (LED matrices, curtain lights, badges, printers) that accept
    /// a raster image and possibly animations. Drives the app's generic LED
    /// image widget; `None` for devices without a pixel surface.
    pub image_upload: Option<ImageUploadDto>,
    /// The spec's `stored_upload` feature, when it declares one — device-side
    /// storage of a picture that plays standalone after disconnect. Drives the
    /// LED editor's "Save to device" action; `None` for devices that only take
    /// live frames.
    pub stored_upload: Option<StoredUploadDto>,
}

/// A spec's declared image/animation capability, plus whether this crate can
/// actually encode uploads for it.
///
/// The split matters: the capability is *declarative* (any spec may carry
/// it), while encoding needs a named `protocol_handler` implemented in
/// `crate::protocol`. The UI renders the full editor when [`Self::encodable`]
/// and an honest "not wired up yet" state otherwise, so new specs light up by
/// data alone once their handler lands.
#[flutter_rust_bridge::frb]
#[derive(Debug, Clone)]
pub struct ImageUploadDto {
    /// The spec's `protocol_handler` name, e.g. `daniao_ddp`.
    pub handler: Option<String>,
    /// True when [`Self::handler`] names a handler this crate implements —
    /// i.e. `encode_image_frame` will succeed rather than error.
    pub encodable: bool,
    /// Wire pixel format the device expects (e.g. `rgb888`, `gif`).
    pub format: Option<String>,
    pub max_width: Option<u32>,
    pub max_height: Option<u32>,
    /// True when max_width/max_height are platform bounds and the panel's
    /// real resolution is reported by the device at runtime (so the editor
    /// should let the user set the canvas size).
    pub resolution_device_reported: bool,
    /// Whether multi-frame sequences (animations) are supported.
    pub animation: bool,
    /// Whether [`encode_image_animation`] can put a whole animation on the
    /// device, which then plays it with no connection held. `animation` is
    /// the spec's statement about the live editor; this is about storage.
    pub animated_upload: bool,
    pub max_frames: Option<u32>,
    /// Fastest supported frame flip in milliseconds, when the spec knows it.
    pub min_frame_interval_ms: Option<u32>,
    pub default_frame_interval_ms: Option<u32>,
    /// What [`encode_image_frame_with_options`] can be told about a picture,
    /// for a device whose pictures carry settings. Empty for the rest.
    #[frb(default = "const []")]
    pub upload_options: Vec<UploadOptionDto>,
    /// The most one-bit pixel data a picture may take, where there are
    /// `upload_options`: how long a scrolling message can be.
    pub max_bitmap_bytes: Option<u32>,
}

/// One setting that travels with a picture, such as how a badge moves it.
#[derive(Debug, Clone)]
pub struct UploadOptionDto {
    pub name: String,
    /// What to call it on screen.
    pub label: String,
    pub allowed: Vec<i32>,
    /// One for each of `allowed`.
    pub labels: Vec<String>,
    pub default_value: i32,
    /// The values under which a picture wider than the panel scrolls through
    /// it instead of being cut off.
    pub wide: Vec<i32>,
}

impl From<crate::protocol::UploadOption> for UploadOptionDto {
    fn from(o: crate::protocol::UploadOption) -> Self {
        let narrow = |values: Vec<i64>| values.into_iter().map(|v| v as i32).collect();
        Self {
            name: o.name.to_string(),
            label: o.label.to_string(),
            allowed: narrow(o.allowed),
            labels: o.labels,
            default_value: o.default as i32,
            wide: narrow(o.wide),
        }
    }
}

/// A panel's real pixel resolution, resolved from the device's advertisement.
#[derive(Debug, Clone)]
pub struct PanelResolutionDto {
    pub width: u32,
    pub height: u32,
}

/// A spec's declared device-side STORAGE capability: whether this device can
/// persist content that plays standalone after disconnect, and whether this
/// build can encode the container it wants.
///
/// The split mirrors [`ImageUploadDto`]: storing is *declarative* (a spec says
/// it can), while encoding needs a `container_format` this crate implements.
/// The UI offers "Save to device" only when [`Self::encodable`].
#[derive(Debug, Clone)]
pub struct StoredUploadDto {
    /// The spec's `container_format` name, e.g. `daniao_amx`.
    pub container_format: Option<String>,
    /// True when [`Self::container_format`] names a container encoder this crate
    /// implements — i.e. `encode_stored_image` will succeed rather than error.
    pub encodable: bool,
}

/// One BLE write of an image frame: the bytes and the characteristic they go
/// to. Per-write targets because the doodle flow spans channels (session-open
/// on the command characteristic, pixels on the bulk one).
#[derive(Debug, Clone)]
pub struct ImageWriteDto {
    pub characteristic_uuid: String,
    pub bytes: Vec<u8>,
}

impl From<crate::protocol::EncodedWrite> for ImageWriteDto {
    fn from(write: crate::protocol::EncodedWrite) -> Self {
        Self {
            characteristic_uuid: write.characteristic_uuid,
            bytes: write.bytes,
        }
    }
}

/// The BLE writes that persist one image on the device, in send order, plus the
/// optional command that plays it immediately after.
#[derive(Debug, Clone)]
pub struct StoredUploadPlanDto {
    /// The GATT service every write's characteristic belongs to.
    pub service_uuid: String,
    /// Writes to the Uploader characteristic: a START packet then DATA packets.
    /// The caller sends them back-to-back to the one characteristic.
    pub upload_writes: Vec<ImageWriteDto>,
    /// The play-by-id command, fragment-framed and ready to write, when the
    /// spec declares a `play_command`. Sent once the upload completes so the
    /// stored item shows immediately (it also persists without this).
    pub play_write: Option<ImageWriteDto>,
    /// Where the device answers the upload, when the spec names it. Subscribe
    /// here before the first upload write and hold `play_write` until
    /// [`decode_stored_upload_event`] reports completion — the device plays a
    /// cid only once it has committed it, so an early play is a silent no-op.
    pub response_characteristic_uuid: Option<String>,
    /// The id the stored item now lives under; the device can be told to play
    /// it again by this later.
    pub cid: u32,
}

/// What one notification on the stored-upload response characteristic said.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StoredUploadEventKind {
    /// The device accepts the transfer; `resume_offset` says where to start.
    StartAccepted,
    /// The device refuses the transfer (`code` is its error).
    StartRejected,
    /// Transfer progress (`progress` is the device's counter).
    Progress,
    /// The item is committed and playable — safe to send the play write now.
    Complete,
    /// The transfer failed device-side (`code` is its error).
    Failed,
}

/// A decoded stored-upload response. Fields not named by [`kind`] are 0.
#[derive(Debug, Clone)]
pub struct StoredUploadEventDto {
    pub kind: StoredUploadEventKind,
    /// Device error code, for `StartRejected` / `Failed`.
    pub code: u64,
    /// Byte offset to resume from, for `StartAccepted` (0 = fresh).
    pub resume_offset: u64,
    /// The device's progress counter, for `Progress`.
    pub progress: u64,
}

/// The single play-by-cid write for RE-triggering an already stored item.
#[derive(Debug, Clone)]
pub struct StoredPlayDto {
    /// The GATT service the write's characteristic belongs to.
    pub service_uuid: String,
    /// The framed play command, ready to write.
    pub write: ImageWriteDto,
}

/// The `(service, write)` pair every single-write stored-item encoder in
/// `stored_upload` returns, as the DTO the bridge carries.
fn stored_play_dto(
    (service_uuid, write): (String, crate::protocol::EncodedWrite),
) -> StoredPlayDto {
    StoredPlayDto {
        service_uuid,
        write: write.into(),
    }
}

/// The framed writes that set a looping playlist of stored effects — the
/// set-playlist command then loop mode. Written in order to the command
/// characteristic; this is how a multi-frame animation plays (each frame a
/// stored microapp, looped).
#[derive(Debug, Clone)]
pub struct PlaylistWritesDto {
    pub service_uuid: String,
    pub writes: Vec<ImageWriteDto>,
}

/// One entry of the device's stored-effect list: a stored item's id, its
/// device-assigned slot, the `type` the firmware filed it under, and whether it
/// is a user "DIY" effect. `type`/`diy` are diagnostic: they reveal which
/// family the device accepted an upload as (e.g. a `.eff` we sent as `type = 0`
/// versus the `type = 3` AMX microapps the captures show playing).
#[derive(Debug, Clone)]
pub struct EffectEntryDto {
    pub cid: u32,
    pub slot: u32,
    pub type_: u32,
    pub diy: u32,
}

/// The BLE writes that push one image frame to a device, in send order.
#[frb]
#[derive(Debug, Clone)]
pub struct ImageWritePlanDto {
    /// The GATT service every write's characteristic belongs to.
    pub service_uuid: String,
    /// Ordered writes, each to its own characteristic; ordering is part of
    /// the protocol (fragment reassembly).
    pub writes: Vec<ImageWriteDto>,
    /// The frame index to pass for the NEXT frame. A frame spanning P wire
    /// packets consumes P sequence numbers, so advancing by 1 would make the
    /// next frame's serials collide with this one's and corrupt fragment
    /// reassembly on the device — always continue from this value.
    pub next_frame_index: u32,
    /// Replies to wait for between writes. Empty for a stream that needs no
    /// replies; inter_write_delay_ms controls pacing independently.
    pub reply_waits: Vec<ReplyWaitDto>,
    /// A status request to repeat before one write until the device reports
    /// it is done, when the protocol needs one.
    pub completion_poll: Option<CompletionPollDto>,
    /// Minimum gap between consecutive BLE writes; zero writes back to back.
    #[frb(default = "0")]
    pub inter_write_delay_ms: u32,
    /// A payload the device takes a window at a time, sent between two of
    /// [`Self::writes`].
    pub stream: Option<WindowedStreamDto>,
    /// A reply to one of `reply_waits` that opens with this says the device
    /// already holds what is being sent: stop there, successfully.
    pub finished_reply: Option<Vec<u8>>,
}

/// Before write `before_write`, send `window_query` and read the device's
/// receive window (a big-endian u32 at `window_offset` of the reply starting
/// with `window_reply_prefix`); then send `bytes` in writes of at most
/// `chunk`. Whenever a window is full and bytes remain, wait for a reply
/// starting with `resume_prefix` and go on from the big-endian u32 offset at
/// `resume_offset` in it. Replies come on `notify_characteristic_uuid`.
#[derive(Debug, Clone)]
pub struct WindowedStreamDto {
    pub before_write: u32,
    pub characteristic_uuid: String,
    pub bytes: Vec<u8>,
    pub chunk: u32,
    pub window_query: ImageWriteDto,
    pub window_reply_prefix: Vec<u8>,
    pub window_offset: u32,
    pub resume_prefix: Vec<u8>,
    pub resume_offset: u32,
    pub notify_characteristic_uuid: String,
    pub timeout_ms: u32,
}

/// After write `after_write`, wait up to `timeout_ms` for a notification on
/// `characteristic_uuid` containing `expect_prefix`; one containing any of
/// `error_prefixes` first is the device refusing the job, and so is a reply
/// that does not hold `must_carry` at `must_carry_offset` from its start.
#[frb]
#[derive(Debug, Clone)]
pub struct ReplyWaitDto {
    pub after_write: u32,
    pub characteristic_uuid: String,
    pub expect_prefix: Vec<u8>,
    pub error_prefixes: Vec<Vec<u8>>,
    pub timeout_ms: u32,
    #[frb(default = "0")]
    pub must_carry_offset: u32,
    pub must_carry: Option<Vec<u8>>,
}

/// Before write `before_write`, send `request` every `interval_ms` until a
/// notification on `characteristic_uuid` that starts with `reply_prefix`
/// carries `done_bytes` at `done_offset` into it; give up after `timeout_ms`.
#[derive(Debug, Clone)]
pub struct CompletionPollDto {
    pub before_write: u32,
    pub request: ImageWriteDto,
    pub characteristic_uuid: String,
    pub reply_prefix: Vec<u8>,
    pub done_offset: u32,
    pub done_bytes: Vec<u8>,
    pub interval_ms: u32,
    pub timeout_ms: u32,
}

/// A spec-declared sensor or control surface: what to call it, which
/// characteristic carries its state, and which commands drive it.
#[derive(Debug, Clone)]
pub struct EntityDto {
    pub name: String,
    /// The `device.variants[]` this entity belongs to, empty when it applies
    /// to every model.
    ///
    /// Carried because a name is not an identity: a family spec declares one
    /// entity per model and two of them can share a name — seeblue's Direct
    /// and LEDGlow-V2 lights are both "Motorcycle LEDs", on different command
    /// dialects. Checked against `ble_variant_names_for_device`, which is the
    /// half that knows which model is in front of us.
    pub variants: Vec<String>,
    /// This entity's position in the spec's `entities:` list — its identity,
    /// where the name is not one. Pass it back to [`encode_entity_value`] so a
    /// setpoint is encoded against THIS entity: kingsmith-walkingpad declares
    /// "Target Speed" twice (WiLink, max 6; FTMS, max 12), and a lookup by
    /// name alone encoded the FTMS card's value against the WiLink command.
    ///
    /// Always set for an entity this crate builds. Optional only so a DTO
    /// assembled by hand (the Dart test fakes) need not state it; the name
    /// then addresses the entity, and an ambiguous name is refused.
    pub entity_index: Option<u32>,
    /// Machine-stable semantic token from the spec's documented vocabulary
    /// (`ok`, `volume_up`, `start`, `stop`, …), so a curated layout — a
    /// remote grid, a treadmill card — can place this entity without
    /// matching its English display name. `None` for the many entities that
    /// need none.
    pub key: Option<String>,
    /// e.g. "sensor". Absent in some hand-written specs.
    pub platform: Option<String>,
    /// e.g. "temperature", "battery". Drives icon/formatting choices.
    pub device_class: Option<String>,
    /// Material Design Icons name the spec asks for (`mdi:heat-wave`), when
    /// `device_class` does not already imply the right picture. Advisory: a
    /// UI that cannot draw the named icon falls back to what it derives from
    /// `device_class`, so nothing depends on it resolving.
    pub icon: Option<String>,
    /// Display rounding as the smallest increment worth showing (`0.1` = one
    /// decimal). `None` means the number's own transform decides, which is
    /// the right answer whenever the device's resolution and its encoding
    /// agree.
    pub precision: Option<f64>,
    /// e.g. "F", "%". Rendered next to the value.
    pub unit: Option<String>,
    /// UUID of the characteristic carrying this value. When present it is
    /// guaranteed to resolve to a characteristic in this spec. `None` for
    /// command-only entities (govee's plug declares on/off commands and no
    /// state at all) — an entity crosses the FFI when *either* its state
    /// resolves or at least one action does; with neither it is dropped.
    pub state_characteristic: Option<String>,
    /// Whether the bound characteristic supports notifications, i.e. whether
    /// this reading can stream rather than being polled by read.
    pub can_notify: bool,
    /// Whether the bound characteristic declares a `format:` block. False means
    /// the value cannot be decoded yet — a spec gap, not an app failure.
    pub has_format: bool,
    /// Name of the decoded field carrying this entity's value, when the spec
    /// declares one. `None` means "use the first decoded field".
    pub value_field: Option<String>,
    /// Multiplier for the decoded value, e.g. 0.01 when a device reports
    /// centidegrees. `None` means the decoded value is already in `unit`.
    pub value_scale: Option<f64>,
    /// The decoded value that means "on" for a switch/binary_sensor, from
    /// `state_mapping.on_value` (ember's charging base reads 1 when docked).
    pub on_value: Option<i64>,
    /// True when `state_mapping.on_when: nonzero` — any nonzero reading is
    /// "on".
    pub on_when_nonzero: bool,
    /// Decoded field carrying a light's power state (`state_mapping.is_on`).
    pub is_on_field: Option<String>,
    /// Decoded field carrying a light's brightness
    /// (`state_mapping.brightness`).
    pub brightness_field: Option<String>,
    /// Decoded fields carrying a light's color channels
    /// (`state_mapping.color_rgb`). Either all three are present or none.
    pub color_red_field: Option<String>,
    pub color_green_field: Option<String>,
    pub color_blue_field: Option<String>,
    /// Option table for a `select`, in declaration order — (raw, label)
    /// pairs from `state_mapping.options`. Empty otherwise. Shares the
    /// network side's option DTO because the shape is identical and the
    /// consumer is the same select card.
    pub options: Vec<NetworkOptionDto>,
    /// Sendable control actions resolved from the spec (`turn_on`,
    /// `set_brightness`, ...), in role order. Empty for sensors. Every entry
    /// is ready to send: encode the named command with the listed user
    /// parameters and the spec's declared defaults fill the rest.
    pub actions: Vec<EntityActionDto>,
    /// Bounds and granularity of a `number`/`climate` setpoint control, in
    /// DECODED units (what the user sees and picks), not raw bytes. Taken
    /// from the entity's own `min`/`max`/`step` — or the `climate` spelling
    /// `min_temp`/`max_temp`/`temp_step` — falling back to what the bound
    /// parameter or field can physically hold.
    pub setpoint_min: Option<f64>,
    pub setpoint_max: Option<f64>,
    pub setpoint_step: Option<f64>,
    /// The request this reading has to be ASKED for, on a request/response
    /// device: the spec's `commands: {poll: ...}` or a BLE `state_command`.
    /// Write it (role `poll`, a fixed command, no parameters) once the
    /// subscription to [`Self::state_characteristic`] is up, and the reply
    /// arrives there as a notification. `None` for the ordinary case — a
    /// characteristic that can simply be read or that streams unprompted —
    /// and for any request this crate will not send unattended; see
    /// [`bindings::resolve_state_poll`]. Never listed in [`Self::actions`]:
    /// it is not a control and no card may draw it as one.
    ///
    /// A UI should send it sparingly (on open, and when the user asks):
    /// Blue Connect's poll powers a pool probe for an 8-second measurement
    /// off a battery nobody can change.
    pub poll: Option<EntityActionDto>,
}

/// One resolved control action: which command a role sends and what the UI
/// supplies.
#[derive(Debug, Clone)]
pub struct EntityActionDto {
    /// `turn_on` | `turn_off` | `press` | `set_brightness` | `set_color` |
    /// `set_value`.
    pub role: String,
    /// GATT service/characteristic the encoded command is written to.
    pub service_uuid: String,
    pub characteristic_uuid: String,
    /// The command this action sends. `None` for a `set_value` action that
    /// writes the encoded value directly to the characteristic — send those
    /// through [`encode_entity_value`], which handles both shapes.
    pub command_name: Option<String>,
    /// Template parameters the UI owns for this role (e.g. `brightness`;
    /// `red`/`green`/`blue`). Extra card state sent alongside is harmless —
    /// the encoder only reads what the template references.
    pub user_params: Vec<String>,
    /// Declared bounds of the role's primary numeric parameter, so a
    /// brightness slider matches the device's real range (elk-bledom tops out
    /// at 100, not 255). `f64` for the same reason as [`ParameterDto`]'s
    /// bounds: sliders consume doubles.
    pub min: Option<f64>,
    pub max: Option<f64>,
    /// Parameter values the spec binds this role to (`turn_on: {command:
    /// set_light_color, values: {color: 0}}`). A sender merges them into what
    /// it sends; without them the command is missing a parameter and the
    /// encoder refuses it. Empty for a plain binding.
    pub fixed_params: HashMap<String, f64>,
    /// The characteristic to read just before a `set_value`, and hand to
    /// [`encode_entity_value`] as `current`: the value goes out inside the
    /// frame that is there. `None` when it stands alone.
    pub current_from: Option<String>,
    /// What to ask before sending this. `None` sends on the tap.
    pub ask_first: Option<AskFirstDto>,
}

/// The question to put before a command that starts heat, water or motion,
/// and what to check on the device first. See
/// [`crate::spec::types::AskFirst`].
#[derive(Debug, Clone)]
pub struct AskFirstDto {
    pub message: String,
    pub confirm_label: String,
    /// What the user supplies or may change: every parameter the command
    /// leaves open, and every defaulted one.
    pub params: Vec<ParameterDto>,
    /// Read this and show it with the question; if it cannot be read, do not
    /// send. Both or neither are set.
    pub read_service_uuid: Option<String>,
    pub read_characteristic_uuid: Option<String>,
    /// The decoded field naming the unit the numbers are in.
    pub unit_field: Option<String>,
    /// The decoded field that must read [`Self::require_value`], and what to
    /// say when it does not. All three or none are set.
    pub require_field: Option<String>,
    pub require_value: Option<String>,
    pub refusal: Option<String>,
    /// The chosen values that make this send a stop, which goes without the
    /// question: every one named, at the value given. `None` when the
    /// command is never one.
    pub stop_when: Option<HashMap<String, f64>>,
}

fn ask_first_dto(spec: &DeviceSpec, command: &Command) -> Option<AskFirstDto> {
    let ask = command.ask_first.as_ref()?;
    let referenced = |name: &str| {
        command.template.as_ref().is_some_and(|template| {
            template
                .iter()
                .any(|e| matches!(e, TemplateElement::Param(p) if p == name))
        })
    };
    let read = ask
        .read
        .as_deref()
        .and_then(|uuid| spec.find_decodable_characteristic(uuid));
    Some(AskFirstDto {
        message: ask.message.clone(),
        confirm_label: ask.confirm_label.clone(),
        params: command
            .parameters
            .iter()
            .flat_map(|set| set.params.iter())
            .filter(|(name, p)| referenced(name) && p.auto.is_none() && p.source.is_none())
            .map(|(name, p)| ParameterDto::from((name.as_str(), p)))
            .collect(),
        read_service_uuid: read.map(|(service, _)| service.uuid.clone()),
        read_characteristic_uuid: read.map(|(_, c)| c.uuid.clone()),
        unit_field: ask.unit_field.clone(),
        require_field: ask.require.as_ref().map(|r| r.field.clone()),
        require_value: ask.require.as_ref().map(|r| r.value.clone()),
        refusal: ask.require.as_ref().map(|r| r.refusal.clone()),
        stop_when: (!ask.stop_when.is_empty()).then(|| ask.stop_when.iter().cloned().collect()),
    })
}

#[derive(Debug, Clone)]
pub struct ServiceDto {
    pub uuid: String,
    pub name: String,
    pub characteristics: Vec<CharacteristicDto>,
}

#[derive(Debug, Clone)]
pub struct CharacteristicDto {
    pub uuid: String,
    pub name: String,
    pub can_read: bool,
    pub can_write: bool,
    pub can_notify: bool,
    /// Commands in the order the spec declares them. Meaningful — do not sort.
    pub commands: Vec<CommandDto>,
    /// Format fields in the order the spec declares them, which is also how the
    /// device packs the value. Meaningful — consumers must not sort this; the
    /// UI lists decoded values in exactly this order.
    pub format_fields: Vec<FormatFieldDto>,
}

#[derive(Debug, Clone)]
pub struct CommandDto {
    pub name: String,
    pub description: String,
    /// Parameters in the order the spec declares them. Meaningful — do not sort.
    pub parameters: Vec<ParameterDto>,
    /// true if this is a fixed-value command (no parameters needed).
    pub is_fixed: bool,
    /// true when this command can be encoded to bytes.
    pub is_encodable: bool,
    /// Human-readable encoding name when is_encodable is false.
    pub unsupported_encoding: Option<String>,
    /// `sound` | `flash` | `both` when the spec declares this command a
    /// locator — its whole effect is to make the device noticeable. `None`
    /// for every other command, including one whose *name* sounds like a
    /// locator.
    pub locate: Option<String>,
    /// The spec flags this opcode as able to damage hardware or carry other
    /// consequences (a treadmill's calibration, a factory reset). A signpost
    /// for a UI confirmation, NOT a gate: the command still encodes, the app
    /// decides how to ask.
    pub advanced: bool,
    /// The text to show at the opt-in point when `advanced` is set. Free text
    /// from the spec, because the right warning is device-specific.
    pub advanced_reason: Option<String>,
    /// See [`EntityActionDto::ask_first`].
    pub ask_first: Option<AskFirstDto>,
}

#[derive(Debug, Clone)]
pub struct ParameterDto {
    pub name: String,
    pub value_type: String,
    pub min: Option<f64>,
    pub max: Option<f64>,
    /// Enumerated set of allowed values. When present (and non-empty) the
    /// device accepts only these values, so the UI should offer a choice
    /// among them instead of a free min..max range.
    ///
    /// Resolved by [`Parameter::allowed_with_labels`], so the two spellings
    /// the catalogue uses for one fact arrive here as one list: the schema's
    /// `allowed` (+ `labels`), and the `values` raw→label code table nine
    /// BLE parameters write instead. A consumer sees a choice either way.
    pub allowed: Option<Vec<i64>>,
    /// Human-readable labels for `allowed`, paired 1:1 by index — and
    /// present ONLY when every allowed value has one. A spec that labels
    /// some values and not others ships `allowed` and no `labels` at all,
    /// so the consumer renders every choice as its number rather than
    /// pairing a short list off by position (all or nothing; see the `From`
    /// impl, and `mismatched_labels_are_dropped_at_dto_boundary_but_allowed_kept`
    /// in rust/tests/spec_tolerance.rs). Absent whenever `allowed` is.
    pub labels: Option<Vec<String>>,
    /// What this parameter means, in the spec's own words — the sentence a
    /// control surface can show beside a knob whose name is `flag` or `mcu`.
    /// `None` when the spec says nothing.
    pub description: Option<String>,
    /// Multiplier of the parameter's linear transform, when the spec declares
    /// one. A treadmill's `speed` is wire-units with `scale: 0.1` and
    /// `unit: km/h`: the UI works in km/h and the encoder inverts the
    /// transform. Same semantics as [`DecodedValueDto::scale`].
    pub scale: Option<f64>,
    /// Additive term completing the parameter's transform,
    /// `value = raw * scale + value_offset`. Same semantics as
    /// [`DecodedValueDto::value_offset`].
    pub value_offset: Option<f64>,
    /// Unit symbol the parameter's value is expressed in after the transform
    /// (`km/h`, `%`, ...), so the UI can label a slider without hardcoding
    /// per-device knowledge.
    pub unit: Option<String>,
    /// Value the encoder substitutes when the caller supplies nothing — the
    /// reason a speed slider does not need to know the protocol's `flag`
    /// byte. Surfaced so the UI can pre-fill or omit the control entirely.
    ///
    /// A number, like `min` and `max` beside it, because the schema types the
    /// key `number`: a spec writing `default: 2.0` used to fail to parse at
    /// all, taking the whole device with it.
    pub default: Option<f64>,
    /// Transport role the encoder fills rather than the caller
    /// (`packet_length` | `sequence` | `checksum`), rendered as the spec's
    /// snake_case wire string. When set, the UI must NOT offer a control for
    /// this parameter — a "checksum" slider is nonsense, and that exact bug
    /// is why this field exists. `None` for ordinary caller-owned parameters.
    pub auto: Option<String>,
    /// Where the client fetches this value: `credential:<name>`, a secret
    /// stored at pairing, or `phone_clock`, the seconds since 1970 as the
    /// clock on the wall shows them. Never a control, and never defaulted — a send that
    /// reaches the wire without it must fail visibly.
    pub source: Option<String>,
    /// Whether a generic control surface should draw a control for this
    /// parameter at all — the schema's own rule (`auto`, `default` and
    /// `source` each answer "what if the caller supplies nothing?" without
    /// the user), already applied.
    ///
    /// The DECISION crosses the FFI, not just the three fields it is made
    /// from, because it was made twice in Rust and once more in Dart and the
    /// three disagreed: the raw command surface tested `auto` alone and drew
    /// knobs for 150 defaulted parameters across eight specs. A consumer
    /// renders what this says and holds no rule of its own.
    pub user_settable: bool,
}

#[derive(Debug, Clone)]
pub struct FormatFieldDto {
    pub name: String,
    pub field_type: String,
    pub offset: u32,
    pub length: u32,
}

/// A decoded value from a characteristic read.
#[derive(Debug, Clone)]
pub struct DecodedValueDto {
    pub name: String,
    pub value_type: String,
    pub display: String,
    pub bool_value: Option<bool>,
    pub int_value: Option<i64>,
    pub uint_value: Option<i64>, // FRB doesn't support u64, use i64
    pub string_value: Option<String>,
    /// Multiplier from the spec's `format:` block, when it declares one. The
    /// decoded value stays raw so the caller keeps both halves; applying this
    /// is what turns a SIG temperature's 2350 into 23.5.
    pub scale: Option<f64>,
    /// Additive term completing the spec's linear transform,
    /// `value = raw * scale + value_offset`. Gerbing's thermometer is
    /// `raw * 0.5 + 85` °F, and dropping the offset makes every reading wrong
    /// by 85 degrees.
    pub value_offset: Option<f64>,
    /// Unit symbol from the spec's `format:` block, used when the entity
    /// surfacing this reading does not name one.
    pub unit: Option<String>,
    /// Human name for an enumerated value or a device-reported status that
    /// replaces a measurement — Ember's liquid state 5 arrives as "heating",
    /// and an iBBQ's disconnected probe arrives as "disconnected".
    pub value_label: Option<String>,
    /// The spec's `unit_source` (`fixed` | `device_setting`). The Inkbird
    /// iBBQ sends whichever unit the device is currently set to, so a UI must
    /// not present [`Self::unit`] as fact when this reads `device_setting`.
    pub unit_source: Option<String>,
    /// The raw integer this field carries, as a float — `None` for a bool, a
    /// string or a byte blob (see [`DecodedValue::as_number`] for why a bool
    /// is not a number here).
    ///
    /// Unlike [`Self::uint_value`] this is NOT clamped into `i64` range: a
    /// `u64` above `i64::MAX` arrives here as the value the device really
    /// sent, so a control seeded from it is seeded from the truth.
    pub raw_number: Option<f64>,
    /// [`Self::raw_number`] through the spec's linear transform — the number
    /// a person is reading, and the one to forward to Home Assistant.
    ///
    /// Computed here, by [`crate::codec::number`], rather than left for each
    /// consumer to derive from [`Self::scale`] and [`Self::value_offset`]:
    /// three consumers derived it three different ways, and one of them wrote
    /// centidegrees into somebody's long-term statistics.
    pub decoded_number: Option<f64>,
    /// The reading as text: [`Self::decoded_number`] at the decimal places
    /// the transform implies, or the codec's own rendering for a non-numeric
    /// field. Never carries the unit or the `values:` label — those are
    /// separate statements ([`Self::unit`], [`Self::value_label`]) a caller
    /// combines as its layout needs.
    pub decoded_text: Option<String>,
    /// Decimal places [`Self::decoded_text`] was rendered at, for a consumer
    /// that has to re-render the number itself (Home Assistant wants a JSON
    /// number, not a string, and an untransformed field must stay an integer).
    pub decimals: Option<u32>,
    /// Whether this field on its own reads as "on": a bool speaks for itself,
    /// and a number is on when it is nonzero. `None` for a string or a blob.
    ///
    /// The entity layer can overrule this with `state_mapping.on_value`, which
    /// names a specific code as the only "on"; this is the answer when it does
    /// not.
    pub is_on: Option<bool>,
}

/// One match returned by [`match_device_to_spec`]. Callers pick whichever
/// match suits them — sort by `matched_service_uuids.len()`, prefer name-prefix
/// matches, etc.
#[derive(Debug, Clone)]
pub struct MatchResult {
    pub spec: DeviceSpecDto,
    pub matched_by_name_prefix: bool,
    /// The advertised service UUIDs (lowercased) that intersect with the
    /// spec's identification and are VENDOR-allocated. A SIG-assigned match
    /// (0x1802, 0x1826, 0x181A …) is left out: it admits the match at
    /// `Possible` but says nothing about who built the device, and a caller
    /// ranking on this list would otherwise let it outrank a name. Empty when
    /// no vendor UUID matched.
    pub matched_service_uuids: Vec<String>,
    /// How much this match is worth. See [`MatchConfidence`].
    pub confidence: MatchConfidence,
}

/// How much weight a match carries.
///
/// The four things a scanner can see about a BLE device before it connects are
/// not equally telling, and collapsing them into one boolean is what makes a
/// device list either miss real devices or confidently mislabel them. Ordered
/// weakest to strongest so callers can compare and sort directly.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum MatchConfidence {
    /// Only the MAC OUI matched. An OUI is assigned to a vendor, not a product
    /// — `C4:7C:8D` is every Xiaomi radio ever built, not just the plant
    /// monitor — so this is a hint worth ranking on and nothing more. Never
    /// bind a spec's characteristics to a device on this alone.
    Possible,
    /// The local name prefix matched, or a manufacturer-data company ID did.
    /// Both are good evidence and neither is proof: users rename devices, and
    /// vendors routinely squat on company IDs they were never assigned.
    Likely,
    /// An advertised service UUID matched, or two or more of the weaker signals
    /// agreed. A vendor-allocated 128-bit UUID in an advertisement is about as
    /// close to proof as pre-connect scanning gets.
    Strong,
}

/// One MAC prefix a spec declares, and how much of the block is really this
/// device's.
///
/// Two prefixes of the same length are not worth the same thing. `C4:7C:8D` is
/// an IEEE Registration Authority block that fifteen unrelated companies hold
/// 28-bit slices of, while `00:17:88` is Philips Lighting's own. Both are three
/// octets; only one of them tells you anything. Carrying the spec author's
/// verdict alongside the prefix is what lets the matcher rank them differently
/// instead of treating every OUI as equally weak — or, worse, equally strong.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MacPrefixDto {
    /// The prefix as the spec wrote it, e.g. `C4:7C:8D`.
    pub prefix: String,
    pub confidence: MacPrefixConfidence,
}

impl From<&MacPrefix> for MacPrefixDto {
    fn from(prefix: &MacPrefix) -> Self {
        Self {
            prefix: prefix.prefix().to_string(),
            confidence: prefix.confidence(),
        }
    }
}

/// One service-data record as a scan saw it: the bytes after the UUID.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServiceDataRecordDto {
    pub uuid: String,
    pub data: Vec<u8>,
}

/// Service data a spec says its device advertises. Both lists count from the
/// first byte after the UUID and are equally long; both empty when the spec
/// asks only that the UUID be there.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServiceDataShapeDto {
    pub uuid: String,
    pub pattern: Vec<u8>,
    pub mask: Vec<u8>,
}

/// How far a device's service data agrees with a spec. It only orders specs
/// that matched on something else.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord)]
pub enum ServiceDataEvidence {
    #[default]
    None,
    /// A declared UUID is present.
    Loose,
    /// Declared bytes hold too.
    Strict,
}

/// One manufacturer-specific record (AD type 0xFF) from an advertisement: the
/// company id and the payload AFTER it. That origin — not the whole AD value —
/// is how every stack this app reads reports a record (BlueZ keys
/// `ManufacturerData` by company id, flutter_blue_plus likewise, and Dart's
/// `IoTDevice.manufacturerData` carries exactly that), and it is the origin
/// the catalogue's patterns are written against.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ManufacturerRecordDto {
    pub company_id: u16,
    pub data: Vec<u8>,
}

/// One payload prefix a spec's discovery block declares under a company id,
/// parsed from its hex. The evidence that turns a company id anyone may
/// advertise into a claim about one product: 0x004C is every Apple device and
/// every iBeacon of any make, but 0x004C whose payload starts `02 15` + the
/// Nuki command-service UUID is a paired Nuki and nothing else.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ManufacturerPrefixDto {
    pub company_id: u16,
    pub prefix: Vec<u8>,
}

/// One masked payload shape a spec's discovery block declares: the payload
/// under `company_id` holds it when every bit set in `mask` agrees with
/// `pattern`. Both are the same length.
///
/// Matching itself evaluates the spec's own rules
/// ([`crate::spec::types::ManufacturerDataMatch::matches`]). This is for the
/// scan list, which hands matching only the payload bytes some spec reads: a
/// caller that was not told about a masked shape dropped the byte that tells
/// a Braun IPL handset from an Oral-B toothbrush, and listed the one as the
/// other.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ManufacturerMaskDto {
    pub company_id: u16,
    pub pattern: Vec<u8>,
    pub mask: Vec<u8>,
}

/// What a scanner saw about one device, before connecting to it.
// `#[frb]` on the struct is what lets the field-level `frb(default)` below
// exist: the attribute macro strips its own field attributes.
#[frb]
#[derive(Debug, Clone)]
pub struct ScannedDeviceDto {
    /// Advertised local name. Empty when the device advertises none.
    pub name: String,
    /// Service UUIDs carried in the advertisement — NOT the GATT services
    /// discovered after connecting, which is a much richer list.
    pub service_uuids: Vec<String>,
    /// Company IDs from the manufacturer-specific data (AD type 0xFF). A
    /// device may advertise several records.
    pub company_ids: Vec<u16>,
    /// The manufacturer-specific records themselves, payload after the
    /// company id, for the specs whose evidence is the payload's SHAPE rather
    /// than the id it rides under — a paired Nuki is an iBeacon (Apple's id)
    /// whose proximity UUID is the Nuki command service, and the id alone is
    /// every Apple device in the room. Read only for those declared prefixes:
    /// a record here does not stand in for its id in `company_ids`, which the
    /// caller still fills. Defaulted on the Dart side because the callers
    /// with no advertisement in hand — the post-connect matchers, a saved
    /// device looked up by name — are the majority.
    #[frb(default = "const []")]
    pub manufacturer_data: Vec<ManufacturerRecordDto>,
    /// Service data by UUID. Only breaks ties.
    #[frb(default = "const []")]
    pub service_data: Vec<ServiceDataRecordDto>,
    /// The hardware address, when the platform reports one.
    ///
    /// `None` on Apple platforms: CoreBluetooth substitutes a per-host UUID for
    /// the address, so there is no OUI to read. Also useless — though not
    /// absent — for a peripheral in BLE privacy mode, which advertises a
    /// rotating random address that matches no OUI.
    pub mac_address: Option<String>,
}

/// What a scanner saw about one device on the local network.
///
/// The Wi-Fi counterpart of [`ScannedDeviceDto`]. Separate because the signals
/// genuinely differ: there is no RSSI, no manufacturer data, and the address is
/// a DHCP lease rather than a hardware identity.
#[derive(Debug, Clone)]
pub struct NetworkDeviceDto {
    /// Service instance name (mDNS) or friendly name (SSDP). Empty when the
    /// device advertised none.
    pub name: String,
    /// Hostname the device claims, e.g. `Lutron-083e013d.local`.
    pub hostname: Option<String>,
    /// mDNS/DNS-SD service types it advertises.
    pub service_types: Vec<String>,
    /// SSDP search targets it answered to.
    pub ssdp_targets: Vec<String>,
    /// Vendor LAN protocols this device *answered* during discovery — Kasa's
    /// `tplink-smarthome`, set when a get_sysinfo probe got a reply. Matched
    /// against a spec's `lan_protocols`; the strong identifier for hardware
    /// that advertises no mDNS/SSDP.
    pub answered_lan_protocols: Vec<String>,
    /// Port the advertised service listens on.
    pub port: Option<u16>,
    /// The device's mDNS TXT records, as published. What tells one ESPHome
    /// node from another — the platform's service type is identical across
    /// every board it ever flashed.
    pub txt: std::collections::HashMap<String, String>,
    /// The device's hardware address, when discovery recovered one.
    ///
    /// The one thing on the network side that does not move: an IP is a DHCP
    /// lease and a hostname is whatever the owner typed, while the OUI names
    /// the company that built the thing. Twelve specs declare `mac_prefixes`
    /// and the network matcher had no axis to spend them on — the Ubiquiti and
    /// MikroTik transports were parsing a real address out of the wire and
    /// leaving it in the TXT map, where nothing looked.
    ///
    /// The CALLER decides what counts as one; on the Dart side that is
    /// `NetworkDevice.advertisedMac`, which deliberately declines HomeKit's
    /// `id` record — MAC-shaped, randomly generated, and worth a confident lie
    /// about who made the device.
    pub mac: Option<String>,
    /// The UPnP device UUID out of an SSDP reply's `USN` header
    /// (`uuid:2f402f80-da50-11e1-9b23-001788102201`), when one was heard.
    ///
    /// Kept apart from [`mac`](Self::mac) because it is not one: most UPnP
    /// stacks write the hardware address into the UUID's last twelve digits,
    /// but nothing obliges them to, so a registry lookup on it could name a
    /// company from random bits. What it is good for is the narrower
    /// question the matcher asks — "does this end in an OUI THIS SPEC
    /// declared" — where a coincidence is one in sixteen million, and where
    /// on iOS it is the only hardware address a host ever shows the app.
    pub ssdp_udn: Option<String>,
}

/// The identifying fields of a spec, without the services, characteristics and
/// entities that make a [`DeviceSpecDto`] large.
///
/// Exists so the scan path can ask about the whole catalogue on every newly
/// seen device without pushing the full catalogue across the FFI boundary each
/// time. Dart builds these once from its parsed specs and reuses them.
// `#[frb]` on the struct is what lets the field-level `frb(default)` below
// exist: the attribute macro strips its own field attributes.
#[frb]
#[derive(Debug, Clone)]
pub struct SpecIdentityDto {
    pub device_name: String,
    pub manufacturer: String,
    /// Broad device class, carried so a caller can say what kind of thing a
    /// scan result is without fetching the whole spec back. Alongside
    /// `manufacturer` rather than behind `spec_index` because it is answering
    /// the same question that field does — who/what is this — and a caller
    /// that has to index back into its own list to draw an icon will sooner or
    /// later index into a stale one.
    pub category: Option<String>,
    /// Finer-grained glyph token than `category`, carried so the scan list can
    /// draw a NAS/power-strip/phone glyph without fetching the whole spec back.
    pub pictogram: Option<String>,
    /// URL template to the device's own admin page (`{address}` for the host),
    /// so a recognise-only scan result can offer an "Open admin" deep link.
    pub admin_url: Option<String>,
    /// `supported` vs `identify_only`, so the scan badge can say "recognised,
    /// not controlled" instead of claiming a device it cannot drive.
    pub integration: Option<String>,
    /// The matched spec's security advisory, carried so the scan list can badge
    /// (and alert on) a known-bad device without fetching the whole spec back.
    pub security_advisory: Option<SecurityAdvisoryDto>,
    /// [`DeviceSpecDto::bluez_raw_att`], carried because the decision it
    /// drives is taken before connecting, from what the scan saw: the
    /// router has to own the ATT channel before the link comes up, so it
    /// cannot wait for the post-connect match. `None` when not declared.
    pub bluez_raw_att: Option<bool>,
    pub local_name_prefixes: Vec<String>,
    /// EXACT advertised names this spec matches whole-string (not a prefix) —
    /// a bare factory-default name only. Empty when the spec declares none.
    pub local_names: Vec<String>,
    pub service_uuids: Vec<String>,
    /// Whether a name and an advertised service UUID are both needed: the UUID
    /// is one unrelated devices share. See `match_axes`.
    #[frb(default = "false")]
    pub require_name_and_service: bool,
    /// Whether the owner can rename the device, so that a name which does not
    /// match is no evidence against this spec.
    #[frb(default = "false")]
    pub local_name_advisory: bool,
    /// Service data that breaks ties. See [`ServiceDataShapeDto`].
    #[frb(default = "const []")]
    pub service_data: Vec<ServiceDataShapeDto>,
    pub company_ids: Vec<u16>,
    /// [`DeviceSpecDto::manufacturer_data_prefixes`]: the payload shapes that
    /// make a company id evidence. Without them here the scan path had only
    /// the id, and a spec declaring Apple's id (Nuki, whose paired lock is an
    /// iBeacon) claimed every Apple device in the room.
    #[frb(default = "const []")]
    pub manufacturer_data_prefixes: Vec<ManufacturerPrefixDto>,
    /// [`DeviceSpecDto::manufacturer_data_masks`]: with the prefixes, all a
    /// scan has to keep of a payload for matching to read what it needs.
    #[frb(default = "const []")]
    pub manufacturer_data_masks: Vec<ManufacturerMaskDto>,
    pub mac_prefixes: Vec<MacPrefixDto>,
    /// Every mDNS service type this spec claims, for the Wi-Fi scan path.
    /// Empty on a BLE-only spec. Plural because the schema states a type in
    /// two blocks and 34 vendored specs use only the discovery one; a consumer
    /// also seeds its DNS-SD queries from this, so a type missing here is a
    /// device the scan never even asks for.
    pub mdns_service_types: Vec<String>,
    /// SSDP search targets, for the Wi-Fi scan path.
    pub ssdp_search_targets: Vec<String>,
    /// Vendor LAN protocols this device is identified by answering (Kasa). A
    /// strong signal: matched against the protocols a discovered device
    /// actually answered.
    pub lan_protocols: Vec<String>,
    /// Default TCP port. The weakest network signal by far -- port 80 says
    /// nothing -- so it only ever ranks, never identifies.
    pub default_port: Option<u16>,
    /// BLE local-name matchers from the spec's `discovery` block, for the
    /// comparisons `local_name_prefixes`/`local_names` cannot express: the
    /// regex a security advisory hangs on, the substring an OBD adapter is
    /// known by. Matched alongside those two, into the same name axis.
    pub name_matchers: Vec<NameMatchDto>,
    /// TXT-record conditions that narrow an mDNS service type from a PLATFORM
    /// to this device. Any group governing that type and holding admits it;
    /// declaring groups that all fail withholds it — which is what stops
    /// ratgdo claiming every ESPHome node on the LAN.
    pub txt_match_groups: Vec<TxtMatchGroupDto>,
    /// The service types this spec is the catch-all for, as
    /// `normalize_service_type` stems: it claims one of these only when no
    /// narrowed spec did (esphome-device on `_esphomelib._tcp`). See
    /// [`match_network_device`].
    ///
    /// A list rather than a flag because a spec can hold both roles at once:
    /// esphome-device is the catch-all for `_esphomelib._tcp` and, on the very
    /// same spec, a NARROWED claimant of `_http._tcp` (a `config_hash` record
    /// is what separates an API-less node from every other web server). One
    /// flag would have made it stand aside from a claim it had earned.
    pub platform_fallback_types: Vec<String>,
}

/// One spec that a scanned device might be, and why we think so.
// `#[frb]` on the struct is what lets the field-level `frb(default)` below
// exist: the attribute macro strips its own field attributes.
#[frb]
#[derive(Debug, Clone)]
pub struct ScanMatch {
    /// Position of the matched identity in the list that was passed in, so the
    /// caller can recover the full spec it built the identity from.
    pub spec_index: u32,
    pub device_name: String,
    pub manufacturer: String,
    /// The matched spec's device class, copied through from
    /// [`SpecIdentityDto::category`]. `None` when the spec states none.
    pub category: Option<String>,
    /// The matched spec's finer glyph token, admin-page URL template, and
    /// integration mode, copied through so the scan tile can draw the right
    /// pictogram, offer an admin deep link, and badge recognise-only devices
    /// without fetching the whole spec back.
    pub pictogram: Option<String>,
    pub admin_url: Option<String>,
    pub integration: Option<String>,
    /// The matched spec's security advisory, copied through so a scan result
    /// can warn or alert the moment it is recognised. `None` for a device with
    /// no known problem.
    pub security_advisory: Option<SecurityAdvisoryDto>,
    /// The matched spec's [`SpecIdentityDto::bluez_raw_att`], copied through
    /// so the connect path can route the device straight to a raw ATT
    /// channel on Linux. Weigh it with `confidence` like any copied field: a
    /// [`MatchConfidence::Possible`] match is not grounds to take a device
    /// off BlueZ. `None` when the spec does not declare it.
    pub bluez_raw_att: Option<bool>,
    pub confidence: MatchConfidence,
    pub matched_by_name_prefix: bool,
    /// Matched advertised service UUIDs, lowercased.
    pub matched_service_uuids: Vec<String>,
    /// Every declared company id the device advertised — including the
    /// platform ids (`is_platform_company_id`) that were matched, reported,
    /// and counted for nothing. A user asking why a device was flagged wants
    /// the whole list; only the confidence verdict tells the ids apart.
    pub matched_company_ids: Vec<u16>,
    /// The declared payload prefixes the device's manufacturer data started
    /// with, under the matching company id. Strong evidence: the spec named
    /// a payload shape and it held. Defaulted on the Dart side so the fixtures
    /// that build a match by hand need not name it.
    #[frb(default = "const []")]
    pub matched_manufacturer_prefixes: Vec<ManufacturerPrefixDto>,
    /// How far the device's service data bears this match out.
    #[frb(default = "ServiceDataEvidence.none")]
    pub service_data_evidence: ServiceDataEvidence,
    /// The spec MAC prefix that the device's address starts with, as the spec
    /// wrote it, with the spec's verdict on how much that block is worth.
    /// `None` when the address did not match (or was not available).
    pub matched_mac_prefix: Option<MacPrefixDto>,
    /// mDNS service types and SSDP search targets that matched, on the Wi-Fi
    /// path. Always empty for a BLE match.
    pub matched_service_types: Vec<String>,
    /// One opaque key per piece of evidence that counted towards
    /// `confidence`: the matched identifiers minus the ones reported and
    /// counted for nothing (a `low` MAC block, a SIG-assigned service UUID, a
    /// platform company id, an un-narrowed shared service type). Two matches
    /// at one tier compare on THIS, never on the `matched_*` lists: a rival
    /// whose evidence is a strict subset of the best match's is not a tie
    /// (Dart's `ScanGuess.outranks`), and a diagnostic-only identifier must
    /// not be what makes it a subset. Keys are equal exactly when the
    /// evidence is the same; nothing else about their text is promised.
    /// Defaulted on the Dart side so the fixtures that build a match by hand
    /// need not name it.
    #[frb(default = "const []")]
    pub promotion_evidence: Vec<String>,
}

// ── Conversions from internal types ─────────────────────────────────────────
// All conversions go through `From` for symmetry. The tuple impls
// (`From<(&str, ...)>`) carry a HashMap key into the DTO.

/// Build the image-upload DTO from a spec's `features` + `protocol_handler`.
///
/// Only the first `image_upload` feature is used — the schema models one
/// pixel surface per device. `encodable` is the registry check: it is what
/// keeps the app generic, asking "can this spec's uploads be encoded" instead
/// of matching device names.
fn image_upload_dto(spec: &DeviceSpec) -> Option<ImageUploadDto> {
    let feature = spec
        .features
        .iter()
        .find(|f| f.feature_type == "image_upload")?;
    // Same registry encode_image_frame dispatches on, so a handler can never
    // be advertised as encodable without an encoder (or vice versa).
    let handler = crate::protocol::image_upload_handler_of(spec);
    let options = handler.and_then(|h| h.options);
    Some(ImageUploadDto {
        handler: spec.protocol_handler.clone(),
        encodable: handler.is_some(),
        format: feature.format.clone(),
        max_width: feature.max_width,
        max_height: feature.max_height,
        resolution_device_reported: feature.resolution_source.as_deref() == Some("device_reported"),
        animation: feature.animation.unwrap_or(false),
        animated_upload: handler.is_some_and(|h| h.animate.is_some()),
        max_frames: feature.max_frames,
        min_frame_interval_ms: feature.min_frame_interval_ms,
        default_frame_interval_ms: feature.default_frame_interval_ms,
        upload_options: options
            .map(|o| (o.list)(spec).into_iter().map(Into::into).collect())
            .unwrap_or_default(),
        max_bitmap_bytes: options.map(|o| (o.max_bitmap_bytes)(spec) as u32),
    })
}

/// Resolve a `device_reported` panel's REAL width/height from its BLE
/// advertisement, per the spec's `image_upload.resolution_advertisement`.
///
/// `manufacturer_data` is the advertisement's manufacturer-specific records as
/// `(company_id, value_bytes)` — the value being the bytes after the 2-byte
/// company id, the way most BLE stacks report it. Returns `None` (canvas falls
/// back to a default the user can adjust) when: the spec declares no
/// advertisement layout, no record matches the declared company id, an offset
/// is out of range, or a byte is 0 / above the platform bound. This is what
/// lets the editor default the canvas to the true panel size before connecting
/// — a 16×16 default on a 20×20 curtain leaves the outer strands unwritten.
pub fn advertised_resolution(
    spec_yaml: String,
    manufacturer_data: Vec<(u16, Vec<u8>)>,
) -> anyhow::Result<Option<PanelResolutionDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let Some(feature) = spec
        .features
        .iter()
        .find(|f| f.feature_type == "image_upload")
    else {
        return Ok(None);
    };
    if let Some(read) = crate::protocol::image_upload_handler_of(&spec).and_then(|h| h.advertised) {
        let size = read(&manufacturer_data).filter(|(width, height)| {
            feature.max_width.is_none_or(|max| *width <= max)
                && feature.max_height.is_none_or(|max| *height <= max)
        });
        return Ok(size.map(|(width, height)| PanelResolutionDto { width, height }));
    }
    let Some(adv) = feature.resolution_advertisement.as_ref() else {
        return Ok(None);
    };
    // Each axis is checked against its OWN declared bound. This used to take
    // the larger of the two as one shared ceiling, which quietly let a wide,
    // short panel report a height it cannot have — a 255×20 strip advertising
    // height 200 passed, and the canvas came back 200 rows tall.
    //
    // 255 is the fallback because these are single advertisement BYTES: a
    // spec that declares no bound can still be held to what the field can
    // physically carry.
    let max_width = feature.max_width.unwrap_or(255);
    let max_height = feature.max_height.unwrap_or(255);
    let Some((_, bytes)) = manufacturer_data
        .iter()
        .find(|(cid, _)| *cid == adv.company_id)
    else {
        return Ok(None);
    };
    let read = |off: usize, max: u32| -> Option<u32> {
        let v = *bytes.get(off)? as u32;
        (v >= 1 && v <= max).then_some(v)
    };
    match (
        read(adv.width_offset, max_width),
        read(adv.height_offset, max_height),
    ) {
        (Some(width), Some(height)) => Ok(Some(PanelResolutionDto { width, height })),
        _ => Ok(None),
    }
}

/// Resolve a panel's REAL width/height from its M_DEVICE_INFO_NOTIFY push
/// (mt=2103) — the second source, used when the advertisement is not on hand
/// (a reconnect with no fresh scan). `notifications` is the raw notify events
/// collected in a short window off the DDP notify characteristic; they are
/// reassembled (a ~130-byte DeviceInfo spans ~9 notifications at a 23-byte MTU)
/// and searched for the DeviceInfo frame, whose protobuf field 8 is width and
/// field 9 is height. Also tries each notification whole, in case a higher MTU
/// delivered it unfragmented. `None` when no DeviceInfo is present or a value is
/// out of the 1..=255 u8 range.
pub fn device_info_resolution(notifications: Vec<Vec<u8>>) -> Option<PanelResolutionDto> {
    use crate::protocol::daniao_upload::{
        device_info_resolution as decode, reassemble_notifications,
    };
    let mut frames = reassemble_notifications(&notifications);
    for n in &notifications {
        if n.len() > 4 {
            frames.push(n[4..].to_vec());
        }
    }
    for frame in frames {
        if let Some((w, h)) = decode(&frame) {
            if (1..=255).contains(&w) && (1..=255).contains(&h) {
                return Some(PanelResolutionDto {
                    width: w,
                    height: h,
                });
            }
        }
    }
    None
}

/// Build the stored-upload DTO from a spec's `stored_upload` feature.
///
/// `encodable` is the same registry check `encode_stored_image` dispatches on,
/// so a container format can never be advertised as storable without an encoder
/// behind it.
fn stored_upload_dto(spec: &DeviceSpec) -> Option<StoredUploadDto> {
    let feature = crate::protocol::stored_upload::stored_feature(spec)?;
    let container_format = feature.container_format.clone();
    let encodable = container_format
        .as_deref()
        .is_some_and(crate::protocol::stored_container_encodable);
    Some(StoredUploadDto {
        container_format,
        encodable,
    })
}

impl From<&DeviceSpecDto> for SpecIdentityDto {
    fn from(spec: &DeviceSpecDto) -> Self {
        Self {
            device_name: spec.device_name.clone(),
            manufacturer: spec.manufacturer.clone(),
            category: spec.category.clone(),
            pictogram: spec.pictogram.clone(),
            admin_url: spec.admin_url.clone(),
            integration: spec.integration.clone(),
            security_advisory: spec.security_advisory.clone(),
            bluez_raw_att: spec.bluez_raw_att,
            local_name_prefixes: spec.local_name_prefixes.clone(),
            local_names: spec.local_names.clone(),
            service_uuids: spec.service_uuids.clone(),
            require_name_and_service: spec.require_name_and_service,
            local_name_advisory: spec.local_name_advisory,
            service_data: spec.service_data.clone(),
            company_ids: spec.company_ids.clone(),
            manufacturer_data_prefixes: spec.manufacturer_data_prefixes.clone(),
            manufacturer_data_masks: spec.manufacturer_data_masks.clone(),
            mac_prefixes: spec.mac_prefixes.clone(),
            mdns_service_types: spec.mdns_service_types.clone(),
            ssdp_search_targets: spec.ssdp_search_targets.clone(),
            lan_protocols: spec.lan_protocols.clone(),
            default_port: spec.default_port,
            name_matchers: spec.name_matchers.clone(),
            txt_match_groups: spec.txt_match_groups.clone(),
            platform_fallback_types: spec.platform_fallback_types.clone(),
        }
    }
}

impl From<&DeviceSpec> for DeviceSpecDto {
    fn from(spec: &DeviceSpec) -> Self {
        let ident = spec.device.identification.as_ref();
        // Only entities with something real behind them cross the FFI
        // boundary: a resolvable state characteristic, at least one
        // sendable action, or both. An entity with neither (its UUID is
        // absent from `services` and no command qualifies) would put a
        // permanently dead tile in the UI, so it is dropped — and its
        // name recorded, so the screen can count what it is not showing.
        // An `identify_only` spec resolves NO entities at all, whatever
        // it declares: that is the integration field's meaning, and
        // enforcing it here means a spec growing resolvable bindings
        // later cannot leak controls past the handoff page.
        let identify_only = spec.device.integration.as_deref() == Some("identify_only");
        let mut entities = Vec::new();
        let mut hidden_entity_names = Vec::new();
        for entity in &spec.entities {
            match (!identify_only).then(|| entity_dto(spec, entity)).flatten() {
                Some(dto) => entities.push(dto),
                None => hidden_entity_names.push(entity.name.clone()),
            }
        }

        // Both narrowing rules — a TXT group and the catch-all flag — are
        // stated per service type, and the schema lets one name no type at
        // all. Resolved here, once, into the concrete stems the matcher
        // compares against, so no consumer has to re-derive the association:
        // a rule that names a type governs that type, and a rule that names
        // none is about the identification block's own — falling back to
        // every type the spec declares when it has no identification type
        // either, which is the reading a `None` used to get.
        let mdns_service_types = spec.device.mdns_service_types();
        let declared_stems: Vec<String> = mdns_service_types
            .iter()
            .map(|t| normalize_service_type(t))
            .collect();
        let own_stem = ident
            .and_then(|i| i.mdns_service_type.as_deref())
            .map(normalize_service_type);
        let lan_protocols = answered_protocol_tokens(spec);
        let governed = |named: Option<String>| -> Vec<String> {
            match named
                .map(|t| normalize_service_type(&t))
                .or_else(|| own_stem.clone())
            {
                Some(one) => vec![one],
                None => declared_stems.clone(),
            }
        };

        Self {
            image_upload: image_upload_dto(spec),
            stored_upload: stored_upload_dto(spec),
            device_name: spec.device.name.clone(),
            manufacturer: spec.device.manufacturer.clone(),
            manufacturer_status: spec.device.manufacturer_status.to_string(),
            protocol: spec.device.protocol.to_string(),
            category: spec.device.category.clone(),
            category_hierarchy: spec.device.category_hierarchy.clone(),
            pictogram: spec.device.pictogram.clone(),
            admin_url: spec.device.admin_url.clone(),
            integration: spec.device.integration.clone(),
            security_advisory: spec
                .device
                .security_advisory
                .as_ref()
                .map(SecurityAdvisoryDto::from),
            safety_advisory: spec
                .device
                .safety_advisory
                .as_ref()
                .map(SafetyAdvisoryDto::from),
            bluez_raw_att: spec.device.bluez_raw_att().then_some(true),
            notes: spec.device.notes.clone(),
            local_name_prefixes: ident
                .map(Identification::local_name_prefixes)
                .unwrap_or_default(),
            local_names: ident.map(Identification::local_names).unwrap_or_default(),
            service_uuids: ident
                .and_then(|i| i.service_uuids.clone())
                .unwrap_or_default(),
            require_name_and_service: ident.is_some_and(|i| i.require_name_and_service),
            local_name_advisory: ident.is_some_and(|i| i.local_name_advisory),
            service_data: ident
                .and_then(|i| i.service_data.as_ref())
                .into_iter()
                .flatten()
                .filter_map(|entry| {
                    let (pattern, mask) = entry.shape()?;
                    Some(ServiceDataShapeDto {
                        uuid: entry.uuid.to_ascii_lowercase(),
                        pattern,
                        mask,
                    })
                })
                .collect(),
            company_ids: ident.map(Identification::company_ids).unwrap_or_default(),
            manufacturer_data_prefixes: spec
                .device
                .discovery_manufacturer_prefixes()
                .into_iter()
                .map(|(company_id, prefix)| ManufacturerPrefixDto { company_id, prefix })
                .collect(),
            manufacturer_data_masks: spec
                .device
                .discovery_manufacturer_masks()
                .into_iter()
                .map(|(company_id, pattern, mask)| ManufacturerMaskDto {
                    company_id,
                    pattern,
                    mask,
                })
                .collect(),
            mac_prefixes: ident
                .and_then(|i| i.mac_prefixes.as_ref())
                .map(|prefixes| prefixes.iter().map(MacPrefixDto::from).collect())
                .unwrap_or_default(),
            mdns_service_types,
            // Both places the schema puts one; see
            // [`Device::ssdp_search_targets`].
            ssdp_search_targets: spec.device.ssdp_search_targets(),
            lan_protocols: lan_protocols.clone(),
            default_port: ident.and_then(|i| i.default_port),
            name_matchers: spec
                .device
                .discovery_name_matchers()
                .into_iter()
                .flat_map(|m| {
                    // The schema's default when a matcher states no `match`:
                    // a prefix, the comparison the plain lists already make.
                    // A `values` list flattens to one matcher per needle —
                    // they are alternatives, which is what the name axis
                    // already means.
                    let kind = m.kind.clone().unwrap_or_else(|| "prefix".to_string());
                    m.needles()
                        .into_iter()
                        .map(move |value| NameMatchDto {
                            kind: kind.clone(),
                            value,
                        })
                        .collect::<Vec<_>>()
                })
                .collect(),
            // Every group crosses the boundary now, each carrying the types it
            // governs. Groups naming a type other than the identification
            // block's used to be DROPPED here, on the reasoning that this
            // build matched no other type — which was true only while a spec
            // had one type. It cost esphome-device its `_http._tcp` condition
            // and Denon its `_airplay._tcp`/`_raop._tcp` ones, so those types
            // would have come back unnarrowed the moment the union admitted
            // them: every web server on the link an ESPHome node, every
            // AirPlay speaker a Denon receiver.
            txt_match_groups: spec
                .device
                .mdns_txt_groups()
                .into_iter()
                .map(|(service_type, conditions)| TxtMatchGroupDto {
                    service_types: governed(service_type),
                    conditions: conditions
                        .into_iter()
                        .map(|c| TxtMatchDto {
                            key: c.key,
                            kind: c.kind.unwrap_or_else(|| "exact".to_string()),
                            value: c.value,
                        })
                        .collect(),
                })
                .chain(lan_protocol_groups(spec, &lan_protocols))
                .collect(),
            platform_fallback_types: spec
                .device
                .mdns_fallback_types()
                .into_iter()
                .flat_map(governed)
                .chain(lan_protocol_fallbacks(spec, &lan_protocols))
                .collect(),
            services: services_dto(spec),
            local_access_status: local_access_text(spec, "status"),
            local_access_summary: local_access_text(spec, "summary"),
            local_access_software: local_access_software(spec),
            client_hosted_services: spec
                .client_hosted_services
                .iter()
                .map(|s| ClientHostedServiceDto {
                    uuid: s.uuid.clone(),
                    name: s.name.clone(),
                    requirement: s.requirement.clone(),
                    link: s.link.clone(),
                    advertised: s.advertised,
                    characteristics: s
                        .characteristics
                        .iter()
                        .map(|c| ClientHostedCharacteristicDto {
                            uuid: c.uuid.clone(),
                            name: c.name.clone(),
                            properties: c.properties.clone(),
                            notes: c.notes.clone(),
                        })
                        .collect(),
                    notes: s.notes.clone(),
                })
                .collect(),
            protocol_handler: spec.protocol_handler.clone(),
            entities,
            hidden_entity_names,
        }
    }
}

/// The spec's services, each command with the question to put before it.
fn services_dto(spec: &DeviceSpec) -> Vec<ServiceDto> {
    let mut services: Vec<ServiceDto> = spec.services.iter().map(ServiceDto::from).collect();
    for (service, dto) in spec.services.iter().zip(&mut services) {
        for (characteristic, dto) in service.characteristics.iter().zip(&mut dto.characteristics) {
            for dto in &mut dto.commands {
                dto.ask_first = characteristic
                    .commands
                    .as_ref()
                    .and_then(|commands| commands.get(&dto.name))
                    .and_then(|command| ask_first_dto(spec, command));
            }
        }
    }
    services
}

/// One string out of the spec's top-level `local_access:` block, trimmed
/// (the summaries are folded YAML scalars and end in a newline). `None` for
/// a missing block, a missing key, or text that is empty.
fn local_access_text(spec: &DeviceSpec, key: &str) -> Option<String> {
    spec.extensions
        .get("local_access")?
        .get(key)?
        .as_str()
        .map(str::trim)
        .filter(|text| !text.is_empty())
        .map(str::to_string)
}

/// The spec's `local_access.software` entries, trimmed. An entry without a
/// name and role is not usable and is left out rather than failing the spec.
fn local_access_software(spec: &DeviceSpec) -> Vec<LocalAccessSoftwareDto> {
    let Some(entries) = spec
        .extensions
        .get("local_access")
        .and_then(|v| v.get("software"))
        .and_then(|v| v.as_sequence())
    else {
        return Vec::new();
    };
    let text = |item: &serde_yaml::Value, key: &str| -> Option<String> {
        item.get(key)
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
    };
    entries
        .iter()
        .filter_map(|item| {
            let name = text(item, "name")?;
            let role = text(item, "role")?;
            Some(LocalAccessSoftwareDto {
                name,
                vendor: text(item, "vendor"),
                url: text(item, "url"),
                role,
                language: text(item, "language"),
                license: text(item, "license"),
                covers: text(item, "covers"),
                transcribed: item.get("transcribed").and_then(|v| v.as_bool()),
                notes: text(item, "notes"),
            })
        })
        .collect()
}

/// Build the DTO for one entity, or `None` when neither its state nor any
/// control action resolves against this spec.
fn entity_dto(spec: &DeviceSpec, entity: &Entity) -> Option<EntityDto> {
    // The state binding keeps the historical resolution: prefer a declaration
    // of the UUID that carries a `format:` block, fall back to any
    // declaration (has_format then reports the gap).
    let state = entity
        .state_characteristic
        .as_deref()
        .and_then(|uuid| spec.find_decodable_characteristic(uuid));

    let resolved = bindings::resolve_entity_actions(spec, entity);

    // Setpoint bounds are shown to the user, so they are in decoded units.
    // The entity's own declarations win; otherwise the action's raw bounds
    // (the parameter's, or what the field type can hold) are mapped through
    // the same transform the value itself uses. A negative scale flips which
    // raw bound is the larger decoded one, so the pair is re-ordered rather
    // than assumed.
    // The entity's own declarations always stand — they describe the quantity,
    // not the write, so they are worth carrying even for a read-only setpoint
    // whose command never resolved. Only the fallback needs an action.
    let action_bounds = resolved
        .iter()
        .find(|a| a.role == "set_value")
        .and_then(|action| {
            let transform = bindings::setpoint_transform(spec, entity, action);
            let (min, max) = (action.min?, action.max?);
            let (a, b) = (transform.decode(min as f64), transform.decode(max as f64));
            Some((a.min(b), a.max(b)))
        });
    let setpoint = (
        finite(entity.setpoint_min()).or_else(|| finite(action_bounds.map(|(lo, _)| lo))),
        finite(entity.setpoint_max()).or_else(|| finite(action_bounds.map(|(_, hi)| hi))),
        finite(entity.setpoint_step()),
    );

    let action_dto = |action: &bindings::ResolvedAction<'_>| EntityActionDto {
        role: action.role.to_string(),
        service_uuid: action.service.uuid.clone(),
        characteristic_uuid: action.characteristic.uuid.clone(),
        command_name: action.command_name.map(str::to_owned),
        user_params: action.user_params.iter().map(|p| p.to_string()).collect(),
        min: action.min.map(|v| v as f64),
        max: action.max.map(|v| v as f64),
        fixed_params: action.fixed_values.iter().cloned().collect(),
        current_from: action
            .needs_current
            .then(|| action.characteristic.uuid.clone()),
        ask_first: action
            .command_name
            .and_then(|name| action.characteristic.commands.as_ref()?.get(name))
            .and_then(|command| ask_first_dto(spec, command)),
    };
    let actions: Vec<EntityActionDto> = resolved.iter().map(action_dto).collect();
    // Only worth asking when the answer can be decoded: without a `format:`
    // on the state characteristic the reply is bytes nothing here can read,
    // and the write would be traffic for its own sake.
    let poll = state
        .filter(|(_, characteristic)| {
            characteristic
                .format
                .as_ref()
                .is_some_and(|f| !f.is_empty())
        })
        .and_then(|_| bindings::resolve_state_poll(spec, entity))
        .as_ref()
        .map(action_dto);

    if state.is_none() && actions.is_empty() {
        return None;
    }

    let color_fields = entity.color_rgb_fields();
    Some(EntityDto {
        name: entity.name.clone(),
        variants: crate::spec::bindings::entity_variants(entity).unwrap_or_default(),
        entity_index: spec
            .entities
            .iter()
            .position(|e| std::ptr::eq(e, entity))
            .and_then(|i| u32::try_from(i).ok()),
        key: entity.key.clone(),
        options: entity
            .options()
            .into_iter()
            .map(|(raw, label)| NetworkOptionDto { raw, label })
            .collect(),
        platform: entity.platform.clone(),
        device_class: entity.device_class.clone(),
        icon: entity.icon.clone(),
        precision: finite(entity.precision),
        unit: entity.unit.clone(),
        state_characteristic: state
            .is_some()
            .then(|| entity.state_characteristic.clone())
            .flatten(),
        // Indicate counts: it is the same subscription from the app's side
        // (the CCCD write differs by one bit, and the platform handles it)
        // and several SIG profiles — Blood Pressure Measurement 0x2A35 among
        // them — are indicate-only. Reporting those as not subscribable
        // left the entity on a permanent read error.
        can_notify: state.is_some_and(|(_, characteristic)| {
            characteristic.properties.iter().any(|p| {
                matches!(
                    p,
                    CharacteristicProperty::Notify | CharacteristicProperty::Indicate
                )
            })
        }),
        // Whether the bound characteristic declares a byte layout. Without
        // one there is nothing to decode the payload with, so the UI shows
        // the entity as awaiting a spec update rather than rendering a raw
        // blob under a friendly name.
        has_format: state.is_some_and(|(_, characteristic)| {
            characteristic
                .format
                .as_ref()
                .is_some_and(|f| !f.is_empty())
        }),
        value_field: entity.value_field().map(str::to_owned),
        value_scale: finite(entity.value_scale()),
        on_value: entity.on_value(),
        on_when_nonzero: entity.on_when_nonzero(),
        is_on_field: entity.is_on_field().map(str::to_owned),
        brightness_field: entity.brightness_field().map(str::to_owned),
        color_red_field: color_fields.as_ref().map(|[r, _, _]| r.clone()),
        color_green_field: color_fields.as_ref().map(|[_, g, _]| g.clone()),
        color_blue_field: color_fields.as_ref().map(|[_, _, b]| b.clone()),
        actions,
        setpoint_min: setpoint.0,
        setpoint_max: setpoint.1,
        setpoint_step: setpoint.2,
        poll,
    })
}

impl From<&Service> for ServiceDto {
    fn from(service: &Service) -> Self {
        Self {
            uuid: service.uuid.clone(),
            name: service.name.clone(),
            characteristics: service
                .characteristics
                .iter()
                .map(CharacteristicDto::from)
                .collect(),
        }
    }
}

impl From<&Characteristic> for CharacteristicDto {
    fn from(c: &Characteristic) -> Self {
        Self {
            uuid: c.uuid.clone(),
            name: c.name.clone(),
            can_read: c.properties.contains(&CharacteristicProperty::Read),
            can_write: c.properties.contains(&CharacteristicProperty::Write)
                || c.properties
                    .contains(&CharacteristicProperty::WriteWithoutResponse),
            can_notify: c.properties.contains(&CharacteristicProperty::Notify)
                || c.properties.contains(&CharacteristicProperty::Indicate),
            // Straight iteration: `commands` is an IndexMap, so this is the
            // spec's declaration order.
            commands: c
                .commands
                .as_ref()
                .map(|cmds| {
                    cmds.iter()
                        .map(|(name, cmd)| CommandDto::from((c, name.as_str(), cmd)))
                        .collect()
                })
                .unwrap_or_default(),
            format_fields: c
                .format
                .as_ref()
                .map(|fields| fields.iter().map(FormatFieldDto::from).collect())
                .unwrap_or_default(),
        }
    }
}

impl From<&FormatField> for FormatFieldDto {
    fn from(f: &FormatField) -> Self {
        Self {
            name: f.name.clone(),
            field_type: f.field_type.to_string(),
            // Lossless: the parser caps offset+length at MAX_FIELD_EXTENT
            // (64 KiB, spec/parser.rs), so both always fit in u32.
            offset: f.offset as u32,
            length: f.length as u32,
        }
    }
}

/// Built from the characteristic as well as the command: whether a command can
/// be sent depends on the transform its characteristic declares, not only on
/// the command's own encoding. See `unsupported_write_kind`.
impl From<(&Characteristic, &str, &Command)> for CommandDto {
    fn from((characteristic, name, cmd): (&Characteristic, &str, &Command)) -> Self {
        let enc = crate::codec::types::unsupported_write_kind(characteristic, cmd);
        Self {
            name: name.to_string(),
            description: cmd.description.clone(),
            is_fixed: cmd.value.is_some(),
            is_encodable: enc.is_none(),
            unsupported_encoding: enc,
            // Normalized through `locate_kind` rather than forwarded raw, so
            // a spelling this build does not understand crosses the FFI as
            // "not a locator" instead of as a string the Dart side would have
            // to re-validate. And only for a command one write can carry: the
            // find-device button sends a single `encode_command` write, which
            // an Orba-framed command can never be, so offering it as a
            // locator drew a button whose every press failed. It stays
            // encodable — the command browser sends every write it takes.
            locate: cmd
                .locate_kind()
                .filter(|_| !crate::codec::types::requires_ordered_writes(characteristic, cmd))
                .map(|kind| kind.as_str().to_string()),
            advanced: cmd.advanced,
            advanced_reason: cmd.advanced_reason.clone(),
            // The spec has the reading a question may need: see `services_dto`.
            ask_first: None,
            // Same as commands: `params` is an IndexMap, so plain iteration
            // yields the spec's declaration order.
            parameters: cmd
                .parameters
                .as_ref()
                .map(|params| {
                    params
                        .params
                        .iter()
                        .map(|(pname, p)| ParameterDto::from((pname.as_str(), p)))
                        .collect()
                })
                .unwrap_or_default(),
        }
    }
}

impl From<(&str, &Parameter)> for ParameterDto {
    fn from((name, p): (&str, &Parameter)) -> Self {
        // The choice set and its labels are resolved once, in the spec
        // layer, so `allowed` + `labels` + `values` cannot be read three
        // different ways by three consumers. `allowed_with_labels` is also
        // where mispairing is refused: specs load from untrusted packs, and
        // zipping a short `labels` list would silently attach the wrong name
        // to a value the device really acts on.
        let (allowed, labels) = match p.allowed_with_labels() {
            Some(pairs) => {
                // All or nothing, as it has always been at this boundary: a
                // list that names only some of the values would be paired by
                // index on the far side, and the unnamed ones would read as
                // their own number twice over ("1 (1)").
                let labels = pairs
                    .iter()
                    .map(|(_, label)| label.clone())
                    .collect::<Option<Vec<String>>>();
                (
                    Some(pairs.into_iter().map(|(value, _)| value).collect()),
                    labels,
                )
            }
            None => (None, None),
        };
        Self {
            name: name.to_string(),
            value_type: p.carried_type().to_string(),
            min: p.min.map(|v| v as f64),
            max: p.max.map(|v| v as f64),
            allowed,
            labels,
            description: p.description.clone(),
            scale: finite(p.scale),
            value_offset: finite(p.value_offset),
            unit: p.unit.clone(),
            default: finite(p.default),
            // Rendered through Display, which spells the role exactly as the
            // spec's snake_case wire string — Dart pattern-matches on it.
            auto: p.auto.map(|role| role.to_string()),
            source: p.source.clone(),
            user_settable: p.is_user_settable(),
        }
    }
}

/// [`DecodedValueDto`]'s numbers only when they are numbers.
///
/// A float32 field is four bytes straight from the device, and NaN or an
/// infinity is a bit pattern like any other. Dart clamps a decoded number into
/// a `Slider`, which asserts on NaN, and a setpoint seeded from infinity is no
/// setpoint. So a non-finite reading crosses as no number at all, while
/// [`DecodedValueDto::display`] and `decoded_text` still say what was sent.
fn finite(number: Option<f64>) -> Option<f64> {
    number.filter(|n| n.is_finite())
}

impl From<(&str, &DecodedValue)> for DecodedValueDto {
    fn from((name, value): (&str, &DecodedValue)) -> Self {
        let mut dto = Self {
            name: name.to_string(),
            value_type: match value {
                DecodedValue::Bool(_) => "bool",
                DecodedValue::Int(_) => "int",
                DecodedValue::Uint(_) => "uint",
                DecodedValue::Float(_) | DecodedValue::Decimal { .. } => "float",
                DecodedValue::Bytes(_) => "bytes",
                DecodedValue::String(_) | DecodedValue::Status(_) => "string",
            }
            .to_string(),
            display: value.display(),
            bool_value: None,
            int_value: None,
            uint_value: None,
            string_value: None,
            scale: None,
            value_offset: None,
            unit: None,
            value_label: None,
            unit_source: None,
            // No `format:` metadata is in hand at this point, so the reading
            // is its own transform. `decode_value` re-states all four once it
            // has looked the field's semantics up.
            raw_number: finite(value.as_number()),
            decoded_number: finite(value.as_number()),
            decoded_text: Some(value.display()),
            decimals: Some(match value {
                DecodedValue::Decimal { places, .. } => *places,
                _ => 0,
            }),
            is_on: match value {
                DecodedValue::Bool(v) => Some(*v),
                _ => value
                    .as_int()
                    .map(|raw| crate::codec::number::is_on(raw, None)),
            },
        };
        match value {
            DecodedValue::Bool(v) => dto.bool_value = Some(*v),
            DecodedValue::Int(v) => dto.int_value = Some(*v),
            DecodedValue::Uint(v) => {
                // FRB lacks u64 support; clamp into i64 and, when the
                // clamp actually fired, also surface the truthful value
                // as a string so the UI doesn't silently see i64::MAX.
                if *v > i64::MAX as u64 {
                    dto.string_value = Some(v.to_string());
                }
                dto.uint_value = Some((*v).min(i64::MAX as u64) as i64);
            }
            DecodedValue::Float(_) | DecodedValue::Decimal { .. } => {}
            DecodedValue::Bytes(_) => dto.string_value = Some(value.display()),
            DecodedValue::String(v) | DecodedValue::Status(v) => dto.string_value = Some(v.clone()),
        }
        dto
    }
}

// ── Public API functions (exposed to Dart via FRB) ──────────────────────────

/// Parse a device spec from a YAML string and return a DTO.
///
/// Deliberately NOT routed through the dispatcher's spec cache, unlike the
/// per-command and per-poll entry points below. This is the catalogue sweep:
/// the match provider hands it every bundled spec in turn, and filing 136
/// one-shot parses would blow past the cache's bound and clear it — evicting
/// the one spec the open device screen is polling with. A cache earns its
/// keep on repeated hits, and this call site has none.
pub fn load_device_spec(yaml: String) -> anyhow::Result<DeviceSpecDto> {
    let spec = parse_device_spec(&yaml)?;
    Ok(DeviceSpecDto::from(&spec))
}

/// The handshake a spec wants run on every BLE connect, before anything else
/// is read or written.
///
/// The schema has called `initialization` "ordered handshake / setup steps
/// executed after connecting and before normal commands" since the beginning,
/// and six vendored specs declare one — a SpotLED panel's three writes to
/// `ff21`, a SmartDawn's two subscriptions, an xkglow's chained read — but
/// nothing parsed it, so a user tapped a command the spec says only works
/// after the sequence and the device ignored it. This is the whole decision
/// in one call: which steps, in which order, against which service, and which
/// of them a GATT client can carry out at all. The caller is meant to be a
/// loop with no opinions.
///
/// [`BleHandshakeDto::described`] is the honesty half: schlage's session
/// resumption is a fresh SPAKE2 exchange per connect, stated in prose because
/// no YAML can hold its bytes. Those steps are reported, never executed, so a
/// client that ran the executable prefix knows it did not finish a handshake
/// rather than believing it did.
///
/// Empty steps and empty `described` for the overwhelming majority of the
/// catalogue, which declares no handshake and must not pay a round trip for
/// one.
pub fn spec_ble_handshake(spec_yaml: String) -> anyhow::Result<BleHandshakeDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let mut handshake = crate::spec::initialization::handshake(&spec);
    let keep_alives = crate::protocol::keep_alive::keep_alives(&spec);
    // A question can only be answered by whoever is listening for it.
    for step in keep_alives.unheard(&handshake.steps) {
        handshake.steps.push(step);
    }
    Ok(BleHandshakeDto {
        steps: handshake
            .steps
            .into_iter()
            .map(|step| BleHandshakeStepDto {
                service_uuid: step.service_uuid,
                characteristic_uuid: step.characteristic_uuid,
                write: step.write,
                read: step.read,
                subscribe: step.subscribe,
                delay_ms: step.delay_ms,
            })
            .collect(),
        described: handshake.described,
        replies: keep_alives
            .replies
            .into_iter()
            .map(|reply| BleAutoReplyDto {
                service_uuid: reply.service_uuid,
                notify_characteristic_uuid: reply.notify_uuid,
                prefix: reply.prefix,
                write_characteristic_uuid: reply.write_uuid,
                write: reply.write,
            })
            .collect(),
        timers: keep_alives
            .timers
            .into_iter()
            .map(|timer| BleKeepAliveDto {
                service_uuid: timer.service_uuid,
                characteristic_uuid: timer.write_uuid,
                every_ms: timer.every_ms,
                writes: timer.writes,
            })
            .collect(),
    })
}

/// A spec's connect-time handshake: what to run, and what it could not say.
#[frb]
#[derive(Debug, Clone)]
pub struct BleHandshakeDto {
    /// The executable steps, in the order they must run.
    pub steps: Vec<BleHandshakeStepDto>,
    /// Steps the spec states only in prose, in order — nothing to execute,
    /// and a warning worth logging rather than a silence.
    pub described: Vec<String>,
    /// Questions the device goes on asking while it is connected. Each is
    /// answered from the subscription a step in [`Self::steps`] opened on its
    /// characteristic.
    pub replies: Vec<BleAutoReplyDto>,
    /// What to go on sending, once the steps are done, for as long as the
    /// link is up.
    #[frb(default = "const []")]
    pub timers: Vec<BleKeepAliveDto>,
}

/// A write to repeat while connected, so that the device does not hang up.
#[derive(Debug, Clone)]
pub struct BleKeepAliveDto {
    pub service_uuid: String,
    pub characteristic_uuid: String,
    pub every_ms: u32,
    /// One is sent each time, in order and then from the first again: a frame
    /// that carries a counter is a different frame every time.
    pub writes: Vec<Vec<u8>>,
}

/// A notification the device expects an answer to, and the answer.
#[derive(Debug, Clone)]
pub struct BleAutoReplyDto {
    pub service_uuid: String,
    /// The characteristic the question arrives on.
    pub notify_characteristic_uuid: String,
    /// The bytes a notification opens with when it is this question.
    pub prefix: Vec<u8>,
    pub write_characteristic_uuid: String,
    pub write: Vec<u8>,
}

/// One step of a connect-time handshake, addressed and ready to run.
#[derive(Debug, Clone)]
pub struct BleHandshakeStepDto {
    /// The service the characteristic was found under. `None` when no service
    /// in the spec declares it and the step named no owning service either —
    /// there is nothing to address the operation to, and a caller must skip
    /// it rather than guess a service.
    pub service_uuid: Option<String>,
    /// The characteristic to act on.
    pub characteristic_uuid: String,
    /// Bytes to write, or `None` for a read/subscribe-only step.
    pub write: Option<Vec<u8>>,
    /// Read the characteristic once the write (if any) has gone out.
    pub read: bool,
    /// Open notifications on the characteristic.
    pub subscribe: bool,
    /// Milliseconds to wait after the step; 0 for no wait.
    pub delay_ms: u32,
}

/// The bytes that set a `number`/`climate` entity to a value, and where to
/// write them.
#[derive(Debug, Clone)]
pub struct EntityWriteDto {
    pub service_uuid: String,
    pub characteristic_uuid: String,
    pub bytes: Vec<u8>,
}

/// Encode a setpoint the user picked into the write that applies it.
///
/// `value` is in DECODED units — degrees, percent, whatever the entity's
/// `unit` says — because that is what the user chose. Converting to the raw
/// wire value happens here rather than in the UI so the rule lives in one
/// place: the spec's linear transform is inverted
/// (`raw = round((value - value_offset) / scale)`), which is exactly why the
/// schema keeps that transform linear.
///
/// Both `set_value` shapes are handled: a command carrying the value in its
/// single un-defaulted parameter, and a direct write of the encoded value to
/// a characteristic the entity explicitly nominates.
///
/// `entity_index` is [`EntityDto::entity_index`]: which of several entities
/// sharing `entity_name` is meant. `None` addresses by name alone, and is
/// refused when the name is ambiguous rather than guessing the first.
pub fn encode_entity_value(
    spec_yaml: String,
    entity_name: String,
    entity_index: Option<u32>,
    value: f64,
) -> anyhow::Result<EntityWriteDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    encode_entity_value_with_spec(&spec, entity_name, entity_index, value, None)
}

/// [`encode_entity_value`] for an action that names an
/// [`EntityActionDto::current_from`]: `current` is what that characteristic
/// just read.
pub fn encode_entity_value_into(
    spec_yaml: String,
    entity_name: String,
    entity_index: Option<u32>,
    value: f64,
    current: Vec<u8>,
) -> anyhow::Result<EntityWriteDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    encode_entity_value_with_spec(&spec, entity_name, entity_index, value, Some(current))
}

/// [`encode_entity_value`] against a spec that is already parsed — the body
/// both the by-YAML entry point and [`super::spec_handle::LoadedSpec`] run.
pub(crate) fn encode_entity_value_with_spec(
    spec: &DeviceSpec,
    entity_name: String,
    entity_index: Option<u32>,
    value: f64,
    current: Option<Vec<u8>>,
) -> anyhow::Result<EntityWriteDto> {
    let entity = select_entity(spec, &entity_name, entity_index)?;

    let actions = bindings::resolve_entity_actions(spec, entity);
    let action = actions
        .iter()
        .find(|a| a.role == "set_value")
        .ok_or_else(|| anyhow::anyhow!("entity '{entity_name}' has no settable value"))?;

    // The entity's declared bounds are in decoded units, the same units
    // `value` arrives in. The UI slider clamps too, but this is the API
    // surface: Gerbing's spec says values above its max are untested on the
    // firmware and must be treated as unsafe, so the refusal belongs here,
    // not one caller up.
    if let Some(min) = entity.setpoint_min() {
        if value < min {
            anyhow::bail!("entity '{entity_name}' declares min {min}, refusing {value}");
        }
    }
    if let Some(max) = entity.setpoint_max() {
        if value > max {
            anyhow::bail!("entity '{entity_name}' declares max {max}, refusing {value}");
        }
    }

    let value_type = bindings::setpoint_value_type(action)
        .ok_or_else(|| anyhow::anyhow!("entity '{entity_name}' does not declare a value type"))?;
    // Inverted for the type it is written as: an integer field rounds to the
    // nearest whole raw value, a float32 keeps its fraction.
    let transform = bindings::setpoint_transform(spec, entity, action);
    let raw = transform.encode_for(value, &value_type).ok_or_else(|| {
        anyhow::anyhow!("entity '{entity_name}' declares scale 0, which cannot be inverted")
    })?;

    if action.needs_current {
        let current = current.ok_or_else(|| {
            anyhow::anyhow!("'{entity_name}' is set inside the device's current frame, unread")
        })?;
        return Ok(EntityWriteDto {
            service_uuid: action.service.uuid.clone(),
            characteristic_uuid: action.characteristic.uuid.clone(),
            bytes: patch_current(action, current, raw)?,
        });
    }

    let mut sent_command = None;
    let bytes = match action.command_name {
        // The command owns the byte layout; hand it the raw value for its one
        // un-defaulted parameter and let the encoder place it, defaults and
        // all.
        Some(command_name) => {
            let command = action
                .characteristic
                .commands
                .as_ref()
                .and_then(|cmds| cmds.get(command_name))
                .ok_or_else(|| {
                    anyhow::anyhow!("command '{command_name}' vanished from the spec")
                })?;
            let mut params: HashMap<String, f64> = action.fixed_values.iter().cloned().collect();
            if let Some(name) = action.user_params.first() {
                params.insert((*name).to_string(), raw);
            }
            sent_command = Some(command);
            crate::codec::types::encode_command(command, &params)?
        }
        // Direct write: the value IS the payload, at the width — and byte
        // order — the single format field declares.
        None => {
            let big_endian = action
                .characteristic
                .format
                .as_ref()
                .and_then(|fields| fields.first())
                .is_some_and(|f| f.is_big_endian());
            crate::codec::types::encode_scalar(raw, &value_type, &entity_name, big_endian)?
        }
    };

    // Wrap in the characteristic's framing when it declares an implemented
    // scheme, matching the generic command path. A one-shot setpoint names no
    // serial, so it uses fragment serial 0 unless the scheme owns its sequence.
    let bytes = match sent_command {
        Some(command) => crate::protocol::image_upload::frame_sent_command(
            action.characteristic,
            command,
            bytes,
            None,
        )?,
        None => crate::protocol::image_upload::frame_command(action.characteristic, bytes, 0)?,
    };

    Ok(EntityWriteDto {
        service_uuid: action.service.uuid.clone(),
        characteristic_uuid: action.characteristic.uuid.clone(),
        bytes,
    })
}

/// `current` with the field an action's one parameter is named after set to
/// `raw`, and every other byte as the device had it.
fn patch_current(
    action: &bindings::ResolvedAction<'_>,
    mut current: Vec<u8>,
    raw: f64,
) -> anyhow::Result<Vec<u8>> {
    let name = action.user_params.first().copied().unwrap_or_default();
    let command = action
        .command_name
        .and_then(|command| action.characteristic.commands.as_ref()?.get(command));
    let field = action
        .characteristic
        .format
        .iter()
        .flatten()
        .find(|f| f.name == name);
    let (Some(command), Some(field)) = (command, field) else {
        anyhow::bail!("'{name}' vanished from the spec");
    };
    let expected = crate::codec::types::encoded_len(command);
    if expected != Some(current.len()) {
        anyhow::bail!(
            "the device's frame is {} bytes, not the {expected:?} this command writes",
            current.len()
        );
    }
    let (min, max) = (action.min.map(|v| v as f64), action.max.map(|v| v as f64));
    if min.is_some_and(|m| raw < m) || max.is_some_and(|m| raw > m) {
        anyhow::bail!("{raw} is outside what '{name}' may be");
    }
    let value =
        crate::codec::types::encode_scalar(raw, &field.field_type, name, field.is_big_endian())?;
    current
        .get_mut(field.offset..field.offset + value.len())
        .ok_or_else(|| anyhow::anyhow!("'{name}' is past the end of the frame"))?
        .copy_from_slice(&value);
    Ok(current)
}

// ── Network (SOAP) control ──────────────────────────────────────────────────
//
// The same three jobs the BLE surface does — list the controls, encode a
// write, decode a reading — for a device whose control surface is SOAP
// actions rather than GATT characteristics. The split with Dart mirrors the
// BLE one exactly: Dart owns the I/O (fetch setup.xml, resolve the control
// URL from the device's own service list, POST, parse the reply into
// name→value pairs) and this side owns everything the spec knows.

/// One option of a network `select` control: the raw wire value and the label
/// a user sees. `raw` is a string because that is how it goes on the wire —
/// the Crock-Pot's `51` is SOAP text, not a byte.
#[derive(Debug, Clone)]
pub struct NetworkOptionDto {
    pub raw: String,
    pub label: String,
}

/// A defaulted command parameter whose real value the client must read from
/// the device before sending — parsed out of the spec's
/// `source: "state:<command>.<field>"` so Dart never parses that string.
///
/// This is the Crock-Pot rule: `SetCrockpotState` carries mode and cook time
/// together, so a control changing one must fetch the other and send it back,
/// or the write clears a setting the user never touched.
#[derive(Debug, Clone)]
pub struct NetworkReadBackDto {
    /// Parameter of the command being sent that this value fills.
    pub param: String,
    /// State command whose reply carries the current value.
    pub command: String,
    /// Name of the returned value to read.
    pub field: String,
}

/// A value the spec itself decides for one parameter of a control's command.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetworkFixedParamDto {
    pub param: String,
    pub value: String,
}

/// One resolved control action on a network entity.
#[frb]
#[derive(Debug, Clone)]
pub struct NetworkActionDto {
    /// `turn_on` | `turn_off` | `press` | `set_value` | `select_option` | …
    pub role: String,
    /// Name in the spec's top-level `commands` block; what
    /// [`render_network_command`] takes.
    pub command_name: String,
    /// `soap` | `http` — which renderer and which wire client the send goes
    /// through. Carried per action rather than per device because one spec
    /// may mix transports; the caller dispatches on this instead of
    /// rediscovering it from a failed render.
    pub transport: String,
    /// The parameters the UI supplies — at most one today (the picked option,
    /// the chosen number). Empty for a fixed action.
    pub user_params: Vec<String>,
    /// Values to read from the device and pass along with the send. Not
    /// optional bookkeeping: skipping these clears settings.
    pub read_back: Vec<NetworkReadBackDto>,
    /// Parameters filled from stored pairing credentials (`credential:` on an
    /// http command). Sending without one must fail visibly — an unpaired
    /// client improvising a request is the bug the spec's no-default rule
    /// exists to prevent.
    pub credentials: Vec<NetworkSourceParamDto>,
    /// Parameters filled with the addressed child's id (`instance:`), for
    /// actions bound by an instanced entity.
    pub instance_params: Vec<NetworkSourceParamDto>,
    /// Declared bounds of the value parameter, in the wire's own units.
    pub min: Option<f64>,
    pub max: Option<f64>,
    /// Display unit of the value parameter, when the spec declares one.
    pub unit: Option<String>,
    /// Values sent with every press, under whatever the user supplies. Without
    /// them the command is missing a parameter and the renderer refuses it.
    #[frb(default = "const []")]
    pub fixed_params: Vec<NetworkFixedParamDto>,
    /// What to ask a person before every send of this action. Null for one a
    /// tap may simply send. A caller with nobody to ask must not send it: on
    /// a grill it lights a fire.
    pub confirm: Option<String>,
    /// The values [`Self::confirm`] is about, or empty for all of them.
    #[frb(default = "const []")]
    pub confirm_values: Vec<String>,
    /// The choices for this action's own value, on an entity that states no
    /// list for itself. An air conditioner's mode and fan speed differ.
    #[frb(default = "const []")]
    pub choices: Vec<NetworkOptionDto>,
}

/// A command parameter filled from a client-held value rather than the UI:
/// `credential:<name>` (a per-device secret stored at pairing) or
/// `instance:<key>` (the id of the child a hub command addresses). Parsed
/// out of the spec's `source` so Dart never parses that string.
#[derive(Debug, Clone)]
pub struct NetworkSourceParamDto {
    /// Parameter of the command being sent that this value fills.
    pub param: String,
    /// The credential's name (`username`) or the instance key (`id`).
    pub name: String,
}

/// A resolved XML query source: the request to make and how to read entries
/// out of its response.
///
/// The spec's `options_source`/`state_source` with the endpoint join already
/// done — the entity names an endpoint, this carries that endpoint's method
/// and path so Dart never joins the two blocks by name. The contract for the
/// response is the schema's: every element whose local name is [`Self::item`]
/// is one entry, the attribute named [`Self::value_attribute`] is its raw
/// value, the element's trimmed text is its label.
///
/// With [`Self::socket_uri`] it is asked for on the device's WebSocket
/// instead, and answered in JSON: [`Self::item`] is the array in the reply's
/// payload (empty for the payload itself), [`Self::value_attribute`] and
/// [`Self::label_attribute`] members of each entry.
#[frb]
#[derive(Debug, Clone)]
pub struct QuerySourceDto {
    pub method: String,
    pub path: String,
    pub item: String,
    pub value_attribute: String,
    pub socket_uri: Option<String>,
    pub label_attribute: Option<String>,
}

/// A spec-declared control or reading on a network device: what to draw,
/// where its state comes from, and what each role sends.
#[derive(Debug, Clone)]
pub struct NetworkEntityDto {
    pub name: String,
    /// Machine-stable semantic token from the spec's documented vocabulary
    /// (`ok`, `volume_up`, …) for curated layouts — see [`EntityDto::key`].
    pub key: Option<String>,
    pub platform: Option<String>,
    pub device_class: Option<String>,
    pub icon: Option<String>,
    pub unit: Option<String>,
    /// Conventional path of the state endpoint. A fallback for display and
    /// for a client that has not fetched the description yet — the real
    /// address comes from the device's own service list.
    pub state_endpoint: Option<String>,
    /// Action whose reply carries this entity's state. Pass to
    /// [`render_network_state_request`]; one call serves every entity bound
    /// to the same command.
    pub state_command: String,
    /// The one transport this entity's actions ride (`soap` | `http` |
    /// `tcp-json`). For a pure reading with no actions, the transport its
    /// state command declares, when it declares one — so the screen can route
    /// the state poll the same way it routes a send. Surfaced at entity level
    /// because it is what routes the whole device screen — a hub gets a
    /// different screen from a Wemo plug.
    pub transport: Option<String>,
    /// True when the entity is a template stamped out per child behind a
    /// hub: enumerate with [`list_network_instances`], read each child with
    /// [`read_network_instance`], and fill each action's `instance_params`
    /// with the child's id when sending.
    pub is_instanced: bool,
    /// Name of the returned value carrying the reading.
    pub value_field: Option<String>,
    /// Option table for a `select`, in declaration order. Empty otherwise.
    pub options: Vec<NetworkOptionDto>,
    /// Where a `select` fetches options the spec could not enumerate (the
    /// installed-channel list). None for statically-optioned entities.
    pub options_source: Option<QuerySourceDto>,
    /// Where such a select reads which option is current. None means the
    /// control launches without showing a current selection.
    pub state_source: Option<QuerySourceDto>,
    /// Sendable actions, role order. Empty for a pure reading.
    pub actions: Vec<NetworkActionDto>,
    pub setpoint_min: Option<f64>,
    pub setpoint_max: Option<f64>,
    pub setpoint_step: Option<f64>,
}

/// A rendered SOAP request, ready for Dart to POST.
#[frb]
#[derive(Debug, Clone)]
pub struct SoapRequestDto {
    /// serviceType URN — the key the control URL is resolved by from the
    /// device's own serviceList. Never trust a path over this.
    pub service: String,
    pub action: String,
    /// The SOAPACTION header value, quotes included (they are part of it).
    pub soap_action: String,
    /// Conventional control path, when the spec states one.
    pub path: Option<String>,
    /// The exact request body to send.
    pub body: String,
    /// Headers to send beside the content type and [`Self::soap_action`]: the
    /// stored key of a device whose spec authenticates its actions.
    #[frb(default = "const []")]
    pub headers: Vec<HttpHeaderDto>,
}

/// What kind of value a network entity reading is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NetworkReadingKind {
    /// A switch/binary sensor; `is_on` carries the answer.
    OnOff,
    /// A `select` whose raw value matched its option table; `label` is what
    /// to show.
    Option,
    /// A `select` whose raw value matched nothing. Shown as unknown, never
    /// folded into the first option — on the Crock-Pot that fold reads "off"
    /// while the thing is heating.
    UnknownOption,
    Number,
    Text,
}

/// One entity's decoded state.
#[derive(Debug, Clone)]
pub struct NetworkReadingDto {
    pub kind: NetworkReadingKind,
    pub is_on: Option<bool>,
    pub label: Option<String>,
    pub number: Option<f64>,
    /// The raw value the reading came from, always present — it is what an
    /// unknown option displays, and what a bug report needs.
    pub raw: String,
}

impl NetworkActionDto {
    fn from(action: &bindings::NetworkAction<'_>) -> Self {
        use crate::protocol::http::SourceScheme;
        let mut read_back = Vec::new();
        let mut credentials = Vec::new();
        let mut instance_params = Vec::new();
        for (param, source) in &action.read_back {
            // The three source schemes, each to its own surface. A source in
            // a shape this does not understand is dropped rather than guessed
            // at: the caller then cannot pre-fill that parameter, and the
            // spec's `default` carries the send (or, on http, resolution
            // already declined the command).
            match crate::protocol::http::parse_source(source) {
                Some(SourceScheme::State { command, field }) => {
                    read_back.push(NetworkReadBackDto {
                        param: (*param).to_string(),
                        command: command.to_string(),
                        field: field.to_string(),
                    });
                }
                Some(SourceScheme::Credential(name)) => credentials.push(NetworkSourceParamDto {
                    param: (*param).to_string(),
                    name: name.to_string(),
                }),
                Some(SourceScheme::Instance(key)) => instance_params.push(NetworkSourceParamDto {
                    param: (*param).to_string(),
                    name: key.to_string(),
                }),
                None => {}
            }
        }
        Self {
            role: action.role.to_string(),
            command_name: action.command_name.to_string(),
            // The transport the resolver ADMITTED this action on, carried on
            // the action rather than re-derived from `command.transport`. The
            // two differ whenever a spec states its transport once on the
            // device and omits it per command, which is how both WebSocket TV
            // specs are written — re-deriving here called seventy of their
            // commands `soap`.
            transport: action.transport.to_string(),
            user_params: action.user_params.iter().map(|p| p.to_string()).collect(),
            read_back,
            credentials,
            instance_params,
            min: finite(action.min),
            max: finite(action.max),
            unit: action.unit.clone(),
            fixed_params: action
                .fixed_values
                .iter()
                .map(|(param, value)| NetworkFixedParamDto {
                    param: param.clone(),
                    value: value.clone(),
                })
                .collect(),
            confirm: action.confirm.as_ref().map(|(ask, _)| ask.to_string()),
            confirm_values: action
                .confirm
                .iter()
                .flat_map(|(_, values)| values.clone())
                .collect(),
            choices: Vec::new(),
        }
    }

    /// A LIFX control as a network action. LIFX actions are synthesised from the
    /// entity's `features` rather than resolved from spec `commands`, so they
    /// carry no read-back and always the `lifx` transport — the UI dispatches on
    /// that to the UDP client and calls [`render_lifx_command`] rather than
    /// rendering a SOAP/HTTP request.
    fn from_lifx(control: &crate::protocol::lifx::LifxControl) -> Self {
        Self {
            role: control.role.to_string(),
            command_name: control.command_name.to_string(),
            transport: crate::protocol::lifx::TRANSPORT.to_string(),
            user_params: control
                .user_params
                .iter()
                .map(|p| (*p).to_string())
                .collect(),
            read_back: Vec::new(),
            // LIFX is unauthenticated and single-device: no paired credential
            // to fill, no hub child to address.
            credentials: Vec::new(),
            instance_params: Vec::new(),
            min: finite(control.min),
            max: finite(control.max),
            unit: (control.role == "set_color_temperature").then(|| "K".to_string()),
            fixed_params: Vec::new(),
            confirm: None,
            confirm_values: Vec::new(),
            choices: Vec::new(),
        }
    }
}

/// The controllable LIFX entities of a spec, as network entity DTOs. LIFX has
/// no `commands`/`services` the generic resolver could execute, so its `light`
/// entities are synthesised directly from `features` — see
/// [`crate::protocol::lifx::network_entities`]. State is not polled through a
/// SOAP `state_command` (there is none); the UI reads it live with
/// [`build_lifx_state_request`] + [`decode_lifx_state`], so `state_command` is
/// left empty and the entity survives on its actions alone.
fn lifx_network_entities(spec: &DeviceSpec) -> Vec<NetworkEntityDto> {
    crate::protocol::lifx::network_entities(spec)
        .into_iter()
        .map(|entity| NetworkEntityDto {
            name: entity.name,
            key: None,
            platform: Some("light".to_string()),
            // The whole device screen routes on this: a lifx entity gets the
            // LIFX light card and the UDP client, not a SOAP/HTTP path.
            transport: Some(crate::protocol::lifx::TRANSPORT.to_string()),
            // A strip is one device, not a hub of children.
            is_instanced: false,
            device_class: None,
            icon: None,
            unit: None,
            state_endpoint: None,
            state_command: String::new(),
            value_field: None,
            options: Vec::new(),
            options_source: None,
            state_source: None,
            actions: entity
                .controls
                .iter()
                .map(NetworkActionDto::from_lifx)
                .collect(),
            setpoint_min: None,
            setpoint_max: None,
            setpoint_step: None,
        })
        .collect()
}

/// Roomba entities as [`NetworkEntityDto`]s.
///
/// Two fields are carrying MQTT meanings here, and both are documented on the
/// DTO as the transport's business: `state_command` holds the TOPIC the
/// reading arrives on (`delta`) rather than a command to send, and
/// `value_field` holds a dotted path into that topic's payload
/// (`state.reported.batPct`) rather than a field name in a reply. The
/// alternative was widening the shared DTO with two MQTT-only fields every
/// other transport would leave empty; a client that dispatches on
/// `transport: mqtt` — which is the only client that ever sees these — reads
/// them correctly, and one that does not never gets here.
fn roomba_network_entities(spec: &DeviceSpec) -> Vec<NetworkEntityDto> {
    crate::protocol::roomba::network_entities(spec)
        .into_iter()
        .map(|entity| NetworkEntityDto {
            name: entity.name,
            key: None,
            platform: Some(entity.platform),
            device_class: entity.device_class,
            icon: entity.icon,
            unit: entity.unit,
            state_endpoint: None,
            state_command: entity.state_topic.unwrap_or_default(),
            // Routes the whole device screen onto the MQTT client, exactly as
            // the LIFX token routes onto the UDP one.
            transport: Some(crate::protocol::roomba::TRANSPORT.to_string()),
            is_instanced: false,
            value_field: entity.value_path,
            options: Vec::new(),
            options_source: None,
            state_source: None,
            actions: entity
                .actions
                .into_iter()
                .map(|action| NetworkActionDto {
                    role: action.role,
                    command_name: action.command_name,
                    transport: crate::protocol::roomba::TRANSPORT.to_string(),
                    // Every Roomba command is a fixed envelope: the only blank
                    // is the timestamp, and the client owns its own clock.
                    user_params: Vec::new(),
                    read_back: Vec::new(),
                    credentials: Vec::new(),
                    instance_params: Vec::new(),
                    min: None,
                    max: None,
                    unit: None,
                    fixed_params: Vec::new(),
                    confirm: None,
                    confirm_values: Vec::new(),
                    choices: Vec::new(),
                })
                .collect(),
            setpoint_min: None,
            setpoint_max: None,
            setpoint_step: None,
        })
        .collect()
}

fn option_dtos(table: Vec<(String, String)>) -> Vec<NetworkOptionDto> {
    table
        .into_iter()
        .map(|(raw, label)| NetworkOptionDto { raw, label })
        .collect()
}

/// Resolve an entity's query source against the spec's endpoint catalogue.
///
/// None when the entity declares none, and also when the named endpoint is
/// missing or sunset — the same rule the admission gate applies, so a source
/// this returns is always fetchable as declared.
fn resolve_query_source(
    spec: &crate::spec::types::DeviceSpec,
    source: Option<&crate::spec::types::QuerySource>,
) -> Option<QuerySourceDto> {
    let source = source?;
    if source.socket_uri.is_some() {
        return Some(QuerySourceDto {
            method: String::new(),
            path: String::new(),
            item: source.item.clone(),
            value_attribute: source.value.clone(),
            socket_uri: source.socket_uri.clone(),
            label_attribute: source.label.clone(),
        });
    }
    let (method, path) = crate::protocol::http::endpoint_request(spec, &source.command)?;
    Some(QuerySourceDto {
        method,
        path,
        item: source.item.clone(),
        value_attribute: source.value.clone(),
        socket_uri: None,
        label_attribute: None,
    })
}

/// A network device's whole control surface: what renders, and what the spec
/// declares for this model that cannot render yet.
///
/// The two halves of the hide rule. `entities` is everything resolvable;
/// `hidden_names` is every declared entity present on this model that
/// resolves nothing — a transport this crate cannot send, a prose role
/// binding, an `identify_only` spec — so the screen can count what it is not
/// showing instead of silently pretending the spec never declared it.
#[frb]
#[derive(Debug, Clone)]
pub struct NetworkEntitySurfaceDto {
    pub entities: Vec<NetworkEntityDto>,
    pub hidden_names: Vec<String>,
    /// The state commands the spec's variant probes read, which the caller
    /// must poll alongside the entities' own before the post-poll surface
    /// ([`network_entities_for_state_keys`]) can decide a probe variant.
    /// Empty for a spec with no probes, and for a handler-owned surface.
    pub state_probes: Vec<NetworkStateProbeDto>,
    /// The probe variants the state replies matched: which model this is, for
    /// the caller to keep and hand to [`network_entities_for_variants`]. Empty
    /// on a surface no reply has settled.
    pub probe_variants: Vec<String>,
    /// Commands worth offering that no entity binds. Each one's `role` is a
    /// name to show, not one of the roles an entity's action has.
    #[frb(default = "const []")]
    pub extra_actions: Vec<NetworkActionDto>,
    /// Opens an app a person names, on a television with no list of its own.
    pub app_launcher: Option<NetworkActionDto>,
    /// What this hub does to a light whose address a person types in: `turn_on`,
    /// `turn_off` and, where it dims, `set_brightness`, which takes two hex
    /// digits. Empty for a hub that lists its own.
    #[frb(default = "const []")]
    pub addressed_light_actions: Vec<NetworkActionDto>,
}

/// One command a variant `state_probe` reads, with the transport its poll
/// rides. A probe command need not be any entity's state command (the
/// Elgato family's `get_accessory_info`), so the caller cannot borrow an
/// entity's transport for it.
#[derive(Debug, Clone)]
pub struct NetworkStateProbeDto {
    pub command: String,
    /// The command's declared transport; None when it declares none.
    pub transport: Option<String>,
}

/// The controls a spec declares for one discovered network device.
///
/// `ssdp_targets` is what the device itself answered to — it is how a family
/// spec's variant-scoped entities are narrowed to the model actually found.
/// A Wemo plug must not grow a Cook Mode picker because its spec also covers
/// a slow cooker; when the model cannot be identified at all, scoped entities
/// are dropped rather than guessed.
pub fn network_entities_for_device(
    spec_yaml: String,
    ssdp_targets: Vec<String>,
) -> anyhow::Result<NetworkEntitySurfaceDto> {
    network_surface_for(&spec_yaml, &ssdp_targets, &[], None)
}

/// [`network_entities_for_device`] for a device whose model an earlier reply
/// settled: `variants` is the `probe_variants` that surface carried. It keeps
/// a device nobody has open, one in a group, from being offered every
/// model's controls. Names the spec no longer declares are ignored, and with
/// none left the surface is the optimistic one.
pub fn network_entities_for_variants(
    spec_yaml: String,
    ssdp_targets: Vec<String>,
    variants: Vec<String>,
) -> anyhow::Result<NetworkEntitySurfaceDto> {
    network_surface_for(&spec_yaml, &ssdp_targets, &variants, None)
}

/// [`network_entities_for_device`] with the device's state replies in hand:
/// probe-identified variants (`identification.state_probe`) resolve strictly
/// against the flattened reply keys instead of optimistically, so the surface
/// settles on what the device actually is — a Kasa bulb loses the plug
/// family's relay switch and gains its variant's light the moment
/// get_sysinfo answers. `state_keys` maps each state command's name to the
/// flattened key→value map of its reply (dotted keys for nested members,
/// exactly as the entity `state_mapping` paths are written — the map the
/// reply decoder already reads).
pub fn network_entities_for_state_keys(
    spec_yaml: String,
    ssdp_targets: Vec<String>,
    state_keys: HashMap<String, HashMap<String, String>>,
) -> anyhow::Result<NetworkEntitySurfaceDto> {
    network_surface_for(&spec_yaml, &ssdp_targets, &[], Some(&state_keys))
}

fn network_surface_for(
    spec_yaml: &str,
    ssdp_targets: &[String],
    known_variants: &[String],
    state_keys: Option<&HashMap<String, HashMap<String, String>>>,
) -> anyhow::Result<NetworkEntitySurfaceDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(spec_yaml)?;
    // An identify_only spec never resolves controls, whatever its entities
    // declare (lutron-caseta carries descriptive entities with prose role
    // bindings): the handoff page is its whole surface. Enforced here at the
    // resolver so a future spec edit cannot leak controls past it.
    if spec.device.integration.as_deref() == Some("identify_only") {
        return Ok(NetworkEntitySurfaceDto {
            entities: Vec::new(),
            hidden_names: spec.entities.iter().map(|e| e.name.clone()).collect(),
            state_probes: Vec::new(),
            probe_variants: Vec::new(),
            extra_actions: Vec::new(),
            app_launcher: None,
            addressed_light_actions: Vec::new(),
        });
    }
    // LIFX is driven by a dedicated binary-UDP handler, not the generic
    // command resolver (which rejects a non-SOAP/HTTP transport). Its light
    // entities are synthesised from `features` before the generic path runs.
    if spec.protocol_handler.as_deref() == Some(crate::protocol::lifx::HANDLER_NAME) {
        return Ok(handler_surface(&spec, lifx_network_entities(&spec)));
    }
    // A Roomba pushes its readings on an MQTT topic; the generic resolver is
    // built around `state_command`, which asks a question and reads the reply.
    // There is no such question here, so the entities are synthesised the same
    // way LIFX's are.
    if spec.protocol_handler.as_deref() == Some(crate::protocol::roomba::HANDLER_NAME) {
        return Ok(handler_surface(&spec, roomba_network_entities(&spec)));
    }
    let present = match state_keys {
        Some(keys) => bindings::entities_for_state_keys(&spec, ssdp_targets, keys),
        None => bindings::entities_for_targets(&spec, ssdp_targets, known_variants),
    };
    let surfaced = match state_keys {
        Some(keys) => bindings::network_entities_for_state_keys(&spec, ssdp_targets, keys),
        None => bindings::network_entities_for_targets(&spec, ssdp_targets, known_variants),
    };
    let entities: Vec<NetworkEntityDto> = surfaced
        .into_iter()
        .map(|entity| {
            let actions = bindings::resolve_network_actions(&spec, entity);
            let binding = bindings::state_binding(&spec, entity);
            NetworkEntityDto {
                name: entity.name.clone(),
                key: entity.key.clone(),
                platform: entity.platform.clone(),
                device_class: entity.device_class.clone(),
                icon: entity.icon.clone(),
                unit: entity.unit.clone(),
                state_endpoint: entity.state_endpoint.clone(),
                // Present for every stateful entity —
                // `network_entities_for_targets` requires it of them. Empty
                // for a `button`, which has no state to poll; a caller
                // gathering state commands must skip the empty string rather
                // than render a request from it.
                //
                // A command name, an MQTT topic or a bare HTTP path — whatever
                // the resolved binding's location is, it rides this one field,
                // the convention the Roomba synthesiser above already follows.
                // One field for "where the reading comes from"; the transport
                // below says which it is, and the two are read off the SAME
                // resolution so they cannot disagree.
                state_command: binding
                    .map(|b| b.location().to_string())
                    .unwrap_or_default(),
                // Every resolved action on one entity rides one transport —
                // a spec binding a light's toggle to SOAP and its slider to
                // HTTP would be describing two devices — so the first
                // action's answer is the entity's. A pure reading has no
                // action to answer for it, and its transport is the one its
                // state binding rides: the command's declared transport (the
                // Envoy's http telemetry poll), `http` for a bare path, `mqtt`
                // for a subscribed topic. Without this last arm a Dyson
                // purifier — three readings, no commands at all, because its
                // command keys were never recovered — reached the screen with
                // no transport on any entity, and the screen went looking for
                // the UPnP description a purifier has never served.
                transport: actions.first().map(|a| a.transport.to_string()).or_else(
                    || match binding {
                        Some(bindings::StateBinding::Command(name)) => {
                            bindings::transport_of_command(&spec, name).map(str::to_string)
                        }
                        Some(bindings::StateBinding::HttpPath(_)) => {
                            Some(crate::protocol::http::TRANSPORT.to_string())
                        }
                        Some(bindings::StateBinding::MqttTopic(_)) => {
                            Some(crate::protocol::mqtt::TRANSPORT.to_string())
                        }
                        None => None,
                    },
                ),
                is_instanced: entity.instances.is_some(),
                value_field: entity.value_field().map(str::to_string),
                // Resolved from the entity's own table when it has one and
                // from the bound command's parameter when it does not — see
                // `bindings::entity_options`, which is the one place that
                // decides it.
                options: option_dtos(bindings::entity_options(entity, &actions)),
                options_source: resolve_query_source(&spec, entity.options_source.as_ref()),
                state_source: resolve_query_source(&spec, entity.state_source.as_ref()),
                actions: actions
                    .iter()
                    .map(|action| NetworkActionDto {
                        choices: if entity.options().is_empty() {
                            option_dtos(bindings::action_choices(action))
                        } else {
                            Vec::new()
                        },
                        ..NetworkActionDto::from(action)
                    })
                    .collect(),
                setpoint_min: finite(entity.setpoint_min()).or_else(|| {
                    finite(
                        actions
                            .iter()
                            .find(|a| a.role == "set_value")
                            .and_then(|a| a.min),
                    )
                }),
                setpoint_max: finite(entity.setpoint_max()).or_else(|| {
                    finite(
                        actions
                            .iter()
                            .find(|a| a.role == "set_value")
                            .and_then(|a| a.max),
                    )
                }),
                setpoint_step: finite(entity.setpoint_step()),
            }
        })
        // A stateless entity that resolved no sendable action is nothing at
        // all — no reading to show, no button to press. A stateful one still
        // renders as a reading, so only the stateless kind is dropped.
        .filter(|entity| !entity.state_command.is_empty() || !entity.actions.is_empty())
        .collect();
    let hidden_names = present
        .iter()
        .filter(|e| !entities.iter().any(|dto| dto.name == e.name))
        .map(|e| e.name.clone())
        .collect();
    let state_probes = bindings::probe_commands(&spec)
        .into_iter()
        .map(|command| NetworkStateProbeDto {
            command: command.to_string(),
            transport: bindings::transport_of_command(&spec, command).map(str::to_string),
        })
        .collect();
    let probe_variants = state_keys
        .map(|keys| bindings::probe_matched_variant_names(&spec, keys))
        .unwrap_or_default();
    let extra_actions = bindings::extra_network_actions(&spec)
        .into_iter()
        .map(|(role, action)| NetworkActionDto {
            role,
            ..NetworkActionDto::from(&action)
        })
        .collect();
    Ok(NetworkEntitySurfaceDto {
        entities,
        hidden_names,
        state_probes,
        probe_variants,
        extra_actions,
        app_launcher: bindings::app_launcher(&spec)
            .as_ref()
            .map(NetworkActionDto::from),
        // Whatever became of the entities: nothing an Insteon hub answers
        // says which model it is, so the ones scoped to a model never show.
        addressed_light_actions: bindings::addressed_light_actions(&spec)
            .iter()
            .map(NetworkActionDto::from)
            .collect(),
    })
}

/// Wrap a protocol handler's synthesised entities in the surface DTO,
/// counting as hidden every declared entity the handler did not synthesise —
/// the handler owns its surface, and what it left out is exactly what the
/// spec declares but the client cannot show.
fn handler_surface(spec: &DeviceSpec, entities: Vec<NetworkEntityDto>) -> NetworkEntitySurfaceDto {
    let hidden_names = spec
        .entities
        .iter()
        .filter(|e| !entities.iter().any(|dto| dto.name == e.name))
        .map(|e| e.name.clone())
        .collect();
    // The handler owns its surface and polls (or listens) on its own terms.
    NetworkEntitySurfaceDto {
        entities,
        hidden_names,
        state_probes: Vec::new(),
        probe_variants: Vec::new(),
        extra_actions: Vec::new(),
        app_launcher: None,
        addressed_light_actions: Vec::new(),
    }
}

/// Spec-declared capabilities of a network device's control path, so the
/// Dart transport layer routes on what the spec says instead of on
/// per-device discovery-string checks.
#[derive(Debug, Clone)]
pub struct NetworkCapabilitiesDto {
    /// Authenticated-session protocol the device's control path prefers,
    /// when the spec documents one — `ecp2` when the spec carries an `ecp2:`
    /// block (Roku's signed WebSocket session; the block's presence IS the
    /// capability), `xled` for a Twinkly's login over HTTP, whose token goes
    /// on every request after it. `None` for the plain paths.
    pub signed_session: Option<String>,
    /// The spec's declared control port. A Roku serves control on 8060
    /// whatever port its SSDP LOCATION advertised.
    pub default_port: Option<u16>,
    /// The spec's declared URL scheme (`https` for the Envoy or SmartCast),
    /// `None` meaning plain http.
    pub default_scheme: Option<String>,
    /// The trust policy for that scheme's certificate, from
    /// `identification.tls.verification`: `standard`, `trust_on_first_use`,
    /// `vendor_ca` or `none`. `None` when the spec states none.
    ///
    /// Carried because a LAN certificate is almost never publicly verifiable,
    /// so a client must decide something, and this is the spec deciding it.
    /// Two specs ask for `trust_on_first_use` and every TLS client in the app
    /// was excusing any certificate from anyone — `none`'s behaviour, applied
    /// to devices that asked to be pinned.
    pub tls_verification: Option<String>,
    /// `identification.tls.self_signed` — the certificate will never validate
    /// against a public chain, so refusing it outright is not an option and
    /// the client owes the user a real policy instead.
    pub tls_self_signed: bool,
    /// `identification.advertised_port_unreliable` — use [`Self::default_port`]
    /// rather than the port discovery captured, because this device's
    /// announcement does not describe where its API is.
    pub advertised_port_unreliable: bool,
    /// The spec's `protocol_handler`, when it names one — `roomba_mqtt`,
    /// `rabbit_air_lan`, `lifx_lan`.
    ///
    /// Surfaced because a transport string cannot tell two devices apart when
    /// they share one: a Roomba and a Hisense set both ride `mqtt`, and only
    /// the Roomba wants the bespoke session-and-credentials load path. The
    /// handler is the spec's own answer to "which conversation is this", so a
    /// consumer forks on it rather than on a device name.
    pub protocol_handler: Option<String>,
    /// `mqtt.auth.client_id: generated` — the client picks an arbitrary client
    /// id the broker accepts (a Dyson purifier), so a consumer synthesizes one
    /// rather than refusing to connect for lack of a paired id. False (the
    /// default, and `required`) keeps the pre-existing rule: a set that pairs on
    /// a specific client id has no session without it.
    pub mqtt_client_id_generated: bool,
    /// `mqtt.transport_security` — `plaintext` | `tls`, the spec's own
    /// declaration of what the broker's socket speaks. Absent: the consumer
    /// falls back to the port convention (1883 plaintext, everything else TLS).
    pub mqtt_transport_security: Option<String>,
}

/// Which of a spec's `device.variants[]` the BLE device in front of us could be.
///
/// Separate from [`load_device_spec`] rather than folded into it, and that is
/// the whole design: that function is cached by spec string and called from
/// everywhere, so a device-dependent answer there would serve one device's
/// narrowing to the next. The spec DTO stays device-independent; this is the
/// device-aware half, and what crosses is the matched variant NAMES, which the
/// caller checks against each entity's own [`EntityDto::variants`].
///
/// Not the surviving entity names, which was the obvious shape and is wrong:
/// seeblue's two dialects are BOTH called "Motorcycle LEDs", so a name is not
/// an identity here and filtering by one keeps both — the very failure this
/// exists to fix.
///
/// `device_name` is the advertised local name and `service_uuids` the services
/// actually discovered on the connection — the richer list, and the one that
/// tells an Airthings Wave Plus from a Wave Mini.
///
/// Empty means DO NOT NARROW: narrowing a device we cannot identify would
/// blank it, and the honest fallback is what shipped before this existed. See
/// `bindings::matched_ble_variant_names` for the matching rule.
pub fn ble_variant_names_for_device(
    spec_yaml: String,
    device_name: String,
    service_uuids: Vec<String>,
) -> anyhow::Result<Vec<String>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(bindings::matched_ble_variant_names(
        &spec,
        &device_name,
        &service_uuids,
    ))
}

/// Read [`NetworkCapabilitiesDto`] out of a spec.
pub fn network_capabilities(spec_yaml: String) -> anyhow::Result<NetworkCapabilitiesDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let ident = spec.device.identification.as_ref();
    Ok(NetworkCapabilitiesDto {
        // Under `protocol_details:`, where the schema now gathers every
        // named wire-protocol block — the top level is closed, so this is
        // the only place an `ecp2:` can legally be written.
        signed_session: spec
            .extensions
            .get("protocol_details")
            .and_then(|d| d.get("ecp2"))
            .is_some()
            .then(|| "ecp2".to_string())
            .or_else(|| {
                let login = spec.commands.get("login")?.path.as_deref();
                (login == Some("/xled/v1/login")).then(|| "xled".to_string())
            }),
        default_port: ident.and_then(|i| i.default_port),
        default_scheme: ident.and_then(|i| i.default_scheme.clone()),
        tls_verification: ident
            .and_then(|i| i.tls.as_ref())
            .and_then(|t| t.verification.clone()),
        tls_self_signed: ident
            .and_then(|i| i.tls.as_ref())
            .is_some_and(|t| t.self_signed),
        advertised_port_unreliable: ident.is_some_and(|i| i.advertised_port_unreliable),
        protocol_handler: spec.protocol_handler.clone(),
        mqtt_client_id_generated: spec
            .mqtt
            .as_ref()
            .and_then(|m| m.auth.as_ref())
            .and_then(|a| a.client_id.as_deref())
            .map(|c| c == "generated")
            .unwrap_or(false),
        mqtt_transport_security: spec
            .mqtt
            .as_ref()
            .and_then(|m| m.transport_security.clone()),
    })
}

/// Render a named command from the spec's `commands` block into a POSTable
/// request. `values` supplies the parameters the caller owns plus any
/// read-back values it fetched; the spec's defaults fill the rest.
pub fn render_network_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<SoapRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request =
        crate::protocol::soap::render_request(&spec, &command_name, &values.into_iter().collect())?;
    Ok(SoapRequestDto::from(request))
}

/// A rendered plain-HTTP request, ready for Dart to send.
///
/// The sibling of [`SoapRequestDto`] for transports where the method and the
/// path ARE the request — Roku ECP's keypresses. The address is the caller's:
/// discovery already knows the host and port.
// `#[frb]` on the struct is what lets the field-level `frb(default)` below
// exist: the attribute macro strips its own field attributes.
#[frb]
#[derive(Debug, Clone)]
pub struct HttpRequestDto {
    /// `GET` | `POST` | …, as the spec spelled it.
    pub method: String,
    /// Path with every placeholder substituted, starting with `/`.
    pub path: String,
    /// Request body — empty for the ECP style, carried for the day a spec
    /// declares one.
    pub body: String,
    /// URL scheme the device's local API answers on, from the spec's
    /// `identification.default_scheme`. `None` means `http`; `https` tells
    /// the sender to open TLS and to tolerate the self-signed certificate a
    /// LAN device carries. Device-level, not per-command: no spec mixes
    /// schemes across commands.
    pub scheme: Option<String>,
    /// Headers the command declares, rendered — placeholders filled, a
    /// credential-sourced one from the same stored value a body placeholder
    /// reads. The sender puts every one on the wire as given; a
    /// `Content-Type` here wins over the one it would infer from the body.
    /// Empty for every command that declares none; Vizio SmartCast's `AUTH`
    /// was the first user, Sony Bravia and the Harmony hub followed.
    /// Defaulted on the Dart side so the many callers that build a request
    /// by hand — an ECP keypress, a Hue config read — need not name it.
    #[frb(default = "const []")]
    pub headers: Vec<HttpHeaderDto>,
    /// The SECOND spelling of [`Self::path`] this same invocation may be
    /// addressed by, when the spec declares one (`path_fallback` on a
    /// command, `state_topic_fallback` on an entity) — rendered here so the
    /// sender needs no spec knowledge of its own.
    ///
    /// The contract is the schema's: send `path`, and fall back to this ONLY
    /// when the device answers an unambiguous "no such thing" — an HTTP 404 —
    /// never on a timeout, a refusal, or a 5xx. ESPHome is why it exists:
    /// firmware up to 2025.12 addresses a ratgdo's cover by slugified
    /// object_id (`/cover/door/open`) and 2026.7 and later by percent-encoded
    /// entity name (`/cover/Door/open`), and a spec covering that fleet has
    /// two correct paths and no way to know which board answered until it
    /// asks. Defaulted on the Dart side so the callers that build a request
    /// by hand need not name it.
    pub path_fallback: Option<String>,
}

/// One rendered request header, name and value as they go on the wire.
#[derive(Debug, Clone)]
pub struct HttpHeaderDto {
    pub name: String,
    pub value: String,
}

impl From<crate::protocol::http::HttpRequest> for HttpRequestDto {
    fn from(request: crate::protocol::http::HttpRequest) -> Self {
        Self {
            method: request.method,
            path: request.path,
            path_fallback: request.path_fallback,
            body: request.body,
            scheme: None,
            headers: header_dtos(request.headers),
        }
    }
}

fn header_dtos(headers: Vec<(String, String)>) -> Vec<HttpHeaderDto> {
    headers
        .into_iter()
        .map(|(name, value)| HttpHeaderDto { name, value })
        .collect()
}

/// The spec's declared URL scheme for its local HTTP API, if any.
fn http_scheme_of(spec: &crate::spec::types::DeviceSpec) -> Option<String> {
    spec.device
        .identification
        .as_ref()
        .and_then(|ident| ident.default_scheme.clone())
}

/// Render a named `transport: http` command from the spec's `commands` block
/// into a sendable request — [`render_network_command`]'s sibling for the
/// transport with no envelope. A SOAP command handed here is declined, and
/// vice versa; the action's `transport` field says which to call.
pub fn render_network_http_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<HttpRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request =
        crate::protocol::http::render_request(&spec, &command_name, &values.into_iter().collect())?;
    let mut dto = HttpRequestDto::from(request);
    dto.scheme = http_scheme_of(&spec);
    Ok(dto)
}

/// The tokens a device that answered this spec's probe is matched back by.
///
/// `identification.lan_protocols` when it states them. A spec that declares a
/// `udp_broadcast` probe and a `protocol_handler` but no token has named the
/// protocol once already, so that name stands in, but only for a probe whose
/// answer says which product sent it: one that declares a `response_match`,
/// or one with no fixed `probe_hex`, whose bytes are the handler's own framed
/// query (the LED space panel's dev_info), answered only by its protocol. A
/// fixed string with nothing required of the reply is not that: the legacy
/// Mi-Light bridge's `HF-A11ASSISTHREAD` on 48899 (SPECS_TO_FIX.md S-21) is
/// answered by every Hi-Flying Wi-Fi module, and standing the handler name in
/// for it labelled each Magic Home controller a LimitlessLED bridge.
pub(crate) fn answered_protocol_tokens(spec: &DeviceSpec) -> Vec<String> {
    let declared = spec
        .device
        .identification
        .as_ref()
        .and_then(|i| i.lan_protocols.clone())
        .unwrap_or_default();
    if !declared.is_empty() {
        return declared;
    }
    let probes = spec.device.udp_broadcast_probes();
    let identifying = |probe: &crate::spec::types::UdpBroadcastProbe| {
        probe.declares_response_match() || probe.probe_hex.is_none()
    };
    if probes.is_empty() || !probes.iter().all(identifying) {
        return declared;
    }
    spec.protocol_handler.iter().cloned().collect()
}

/// A spec's `udp_broadcast.response_match` conditions, as TXT groups that
/// govern its LAN protocol tokens.
///
/// The token says only which protocol answered, and several specs can share
/// one: every Tuya beacon carries `tuya-udp`, which the generic Tuya spec and
/// BlissLights both declare. What says WHICH product answered is the reply's
/// own fields, which the listener files on the device exactly where mDNS TXT
/// records go — so the narrowing is a TXT group, keyed on the token rather
/// than a service type, and [`match_network_axes`] judges it with the very
/// rule it applies to an mDNS type. Tokens are never `_`-prefixed service
/// stems, so the two kinds of group cannot govern each other's keys.
///
/// Only when EVERY probe narrows: the token tags whatever answered any of
/// them, so a probe with nothing checkable leaves the token unconditional,
/// the same rule [`answered_protocol_tokens`] applies to the handler name.
fn lan_protocol_groups(spec: &DeviceSpec, tokens: &[String]) -> Vec<TxtMatchGroupDto> {
    if tokens.is_empty() {
        return Vec::new();
    }
    let per_probe: Vec<_> = spec
        .device
        .udp_broadcast_probes()
        .iter()
        .map(|probe| probe.checkable_response_match())
        .collect();
    if per_probe.is_empty() || per_probe.iter().any(Vec::is_empty) {
        return Vec::new();
    }
    per_probe
        .into_iter()
        .flatten()
        .map(|conditions| TxtMatchGroupDto {
            service_types: tokens.to_vec(),
            conditions: conditions
                .into_iter()
                .map(|(key, kind, value)| TxtMatchDto {
                    key,
                    kind,
                    value: Some(value),
                })
                .collect(),
        })
        .collect()
}

/// The LAN protocol tokens this spec is the catch-all for: all of them, when
/// any of its probes says `platform_fallback: true`. Filed with the mDNS
/// catch-all types, and judged by the same stand-aside rule.
fn lan_protocol_fallbacks(spec: &DeviceSpec, tokens: &[String]) -> Vec<String> {
    let fallback = spec
        .device
        .udp_broadcast_probes()
        .iter()
        .any(|probe| probe.platform_fallback == Some(true));
    if fallback {
        tokens.to_vec()
    } else {
        Vec::new()
    }
}

/// A rendered Yeelight request: the JSON to send, before its CRLF.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct YeelightRequestDto {
    pub json: String,
}

/// Render one Yeelight LAN command to its JSON.
pub fn render_network_yeelight_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<YeelightRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request = crate::protocol::yeelight::render_request(
        &spec,
        &command_name,
        &values.into_iter().collect(),
    )?;
    Ok(YeelightRequestDto { json: request.json })
}

/// Render the JSON that polls a Yeelight state command (`get_prop`).
pub fn render_network_yeelight_state_request(
    spec_yaml: String,
    state_command: String,
) -> anyhow::Result<YeelightRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request = crate::protocol::yeelight::render_state_request(&spec, &state_command)?;
    Ok(YeelightRequestDto { json: request.json })
}

/// One Yeelight message as the bytes that go on the socket.
pub fn yeelight_encode_line(json: String) -> Vec<u8> {
    crate::protocol::yeelight::encode_line(&json)
}

/// What one line off a Yeelight socket means for the request in flight.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct YeelightReplyDto {
    /// False for a pushed notification or anything else: keep reading.
    pub answers_request: bool,
    pub error_code: Option<i64>,
    pub error_message: Option<String>,
    /// A `get_prop` result, keyed by the names it was requested under: the
    /// name-to-value pairs the entity decoder reads.
    pub fields: HashMap<String, String>,
}

/// Read one line off a Yeelight socket against the request it may answer.
pub fn yeelight_decode_reply(request_json: String, line: String) -> YeelightReplyDto {
    let reply = crate::protocol::yeelight::decode_reply(&request_json, &line);
    YeelightReplyDto {
        answers_request: reply.answers_request,
        error_code: reply.error_code,
        error_message: reply.error_message,
        fields: reply.fields.into_iter().collect(),
    }
}

/// A rendered request for a device that needs no framing: the bytes to send,
/// complete, and how.
#[frb]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlainLanRequestDto {
    /// `plain_udp_json` (one datagram, a JSON reply expected),
    /// `plain_udp_text` and `plain_udp_frame` (one datagram, answered as
    /// [`plain_lan_decode_binary_reply`] reads it),
    /// `plain_tcp_text` (one line down a socket, terminator included),
    /// `plain_tcp_hex` (one frame of bytes down a socket, complete),
    /// `plain_tcp_tagged` (one bracketed message, with [`Self::ask`]) or
    /// `plain_tcp_slip` (numbered properties, named by [`Self::names`]).
    pub transport: String,
    pub payload: Vec<u8>,
    /// The port the spec says this protocol listens on.
    pub port: u16,
    /// Bytes to wait for after a `plain_tcp_hex` state request, or zero when
    /// no answer is expected. Read them with
    /// [`plain_lan_decode_binary_reply`]. After a `plain_tcp_tagged` or
    /// `plain_tcp_slip` one, anything but zero means "until it stops talking".
    /// For a datagram read by the same function, not zero marks a reading and
    /// zero a command.
    #[frb(default = "0")]
    pub reply_length: u32,
    /// What to ask first, on the same socket: [`plain_lan_address`] turns the
    /// answer into the payload to send.
    pub ask: Option<PlainLanAskDto>,
    /// What the numbers in the answer are called, for
    /// [`plain_lan_decode_slip_reply`].
    #[frb(default = "const {}")]
    pub names: HashMap<u32, String>,
    /// What [`plain_lan_settle`] has to fill in before `payload` can go out.
    #[frb(default = "const []")]
    pub blanks: Vec<PlainLanBlankDto>,
    /// How many times a datagram may be sent before the device is called
    /// silent. One means never again without a person asking.
    #[frb(default = "3")]
    pub attempts: u32,
    /// What to ask the device first. [`plain_lan_refusal`] says whether the
    /// answer allows this request at all.
    pub check: Option<PlainLanCheckDto>,
    /// A datagram to send just ahead of this one, when it can be filled.
    pub lead: Option<PlainLanFrameDto>,
    /// The port to send from and listen on, or zero for any.
    #[frb(default = "0")]
    pub local_port: u16,
}

/// Bytes of a datagram to be filled from a reply field, or from the client's
/// own counter when `field` is `sequence`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlainLanBlankDto {
    pub offset: u32,
    pub length: u32,
    pub field: String,
}

/// A datagram and what is still missing from it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlainLanFrameDto {
    pub payload: Vec<u8>,
    pub blanks: Vec<PlainLanBlankDto>,
}

/// A question to put to the device ahead of a request.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlainLanCheckDto {
    pub question: PlainLanFrameDto,
    /// What this device answered earlier will do.
    pub remembered: bool,
    /// Send the request even if nothing answers.
    pub optional: bool,
}

impl From<crate::protocol::plain_lan::Blank> for PlainLanBlankDto {
    fn from(blank: crate::protocol::plain_lan::Blank) -> Self {
        Self {
            offset: blank.offset as u32,
            length: blank.length as u32,
            field: blank.field,
        }
    }
}

impl From<crate::protocol::plain_lan::Frame> for PlainLanFrameDto {
    fn from(frame: crate::protocol::plain_lan::Frame) -> Self {
        Self {
            payload: frame.bytes,
            blanks: frame.blanks.into_iter().map(Into::into).collect(),
        }
    }
}

/// A question whose answer completes a `plain_tcp_tagged` payload.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlainLanAskDto {
    pub payload: Vec<u8>,
    pub key: String,
    pub tokens: u32,
    pub token: u32,
    pub blank: String,
}

impl From<crate::protocol::plain_lan::PlainRequest> for PlainLanRequestDto {
    fn from(request: crate::protocol::plain_lan::PlainRequest) -> Self {
        Self {
            transport: request.kind.transport().to_string(),
            payload: request.payload,
            port: request.port,
            reply_length: request.reply_length as u32,
            ask: request.ask.map(|ask| PlainLanAskDto {
                payload: ask.payload,
                key: ask.key,
                tokens: ask.tokens as u32,
                token: ask.token as u32,
                blank: ask.blank,
            }),
            names: request.names.into_iter().collect(),
            blanks: request.blanks.into_iter().map(Into::into).collect(),
            attempts: request.attempts,
            check: request.check.map(|check| PlainLanCheckDto {
                question: check.question.into(),
                remembered: check.remembered,
                optional: check.optional,
            }),
            lead: request.lead.map(Into::into),
            local_port: request.local_port,
        }
    }
}

/// Render one handler-less LAN command (see `protocol::plain_lan`): a WiZ
/// bulb's JSON datagram, a TiVo's text line. Refused for anything whose
/// framing or encryption the spec leaves unstated.
pub fn render_network_plain_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<PlainLanRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(crate::protocol::plain_lan::render_request(
        &spec,
        &command_name,
        &values.into_iter().collect(),
    )?
    .into())
}

/// Render the request that polls a handler-less state command.
pub fn render_network_plain_state_request(
    spec_yaml: String,
    state_command: String,
) -> anyhow::Result<PlainLanRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(crate::protocol::plain_lan::render_state_request(&spec, &state_command)?.into())
}

/// What one datagram back from a JSON-datagram device means.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlainLanReplyDto {
    /// False for bytes that are not a JSON object: keep waiting.
    pub is_reply: bool,
    /// The device's own refusal, when it sent one.
    pub error_message: Option<String>,
    /// The reply flattened to the dotted paths a `state_mapping` names.
    pub fields: HashMap<String, String>,
}

impl From<crate::protocol::plain_lan::PlainReply> for PlainLanReplyDto {
    fn from(reply: crate::protocol::plain_lan::PlainReply) -> Self {
        Self {
            is_reply: reply.is_reply,
            error_message: reply.error_message,
            fields: reply.fields.into_iter().collect(),
        }
    }
}

/// Read one datagram back from a JSON-datagram device.
pub fn plain_lan_decode_reply(payload: Vec<u8>) -> PlainLanReplyDto {
    crate::protocol::plain_lan::decode_reply(&payload).into()
}

/// Fill a datagram's blanks from what the device has said and the client's
/// own `sequence`. An error names the first one nothing was given for.
pub fn plain_lan_settle(
    frame: PlainLanFrameDto,
    fields: HashMap<String, String>,
) -> anyhow::Result<Vec<u8>> {
    let blanks: Vec<_> = frame
        .blanks
        .into_iter()
        .map(|blank| crate::protocol::plain_lan::Blank {
            offset: blank.offset as usize,
            length: blank.length as usize,
            field: blank.field,
        })
        .collect();
    Ok(crate::protocol::plain_lan::settle(
        &frame.payload,
        &blanks,
        &fields.into_iter().collect(),
    )?)
}

/// Why a device that answered its check with `fields` must not be sent
/// `payload`, in words for the person who asked. `None` when it may be.
pub fn plain_lan_refusal(payload: Vec<u8>, fields: HashMap<String, String>) -> Option<String> {
    crate::protocol::plain_lan::refusal(&payload, &fields.into_iter().collect())
}

/// Read a discovery reply that is a struct of bytes rather than text: what a
/// spec's `binary:` identity keys name. `None` for a datagram that is not one
/// of the kinds known here, this app's own broadcast coming back included.
pub fn binary_discovery_fields(datagram: Vec<u8>) -> Option<HashMap<String, String>> {
    crate::protocol::binary_discovery::fields(&datagram).map(|f| f.into_iter().collect())
}

/// The frame that asks a device's main WebSocket for a [`QuerySourceDto`].
pub fn render_network_websocket_query(
    spec_yaml: String,
    uri: String,
    request_id: i64,
) -> anyhow::Result<String> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(crate::protocol::websocket::render_query(
        &spec, &uri, request_id,
    )?)
}

/// Read the status frame a `plain_tcp_hex` state request was answered with,
/// or the datagram that answered a `plain_udp_text` or `plain_udp_frame` one.
/// `request` is the payload that was sent, which is what says how to read it.
pub fn plain_lan_decode_binary_reply(request: Vec<u8>, payload: Vec<u8>) -> PlainLanReplyDto {
    crate::protocol::plain_lan::decode_binary_reply(&request, &payload).into()
}

/// The complete payload of a `plain_tcp_tagged` request, once `answer` (all
/// that has come back so far) holds what `ask` asked for. `None` until then.
pub fn plain_lan_address(
    payload: Vec<u8>,
    ask: PlainLanAskDto,
    answer: Vec<u8>,
) -> anyhow::Result<Option<Vec<u8>>> {
    let ask = crate::protocol::plain_tagged::Ask {
        payload: ask.payload,
        key: ask.key,
        tokens: ask.tokens as usize,
        token: ask.token as usize,
        blank: ask.blank,
    };
    Ok(crate::protocol::plain_tagged::address(
        &payload, &ask, &answer,
    )?)
}

/// Read what a `plain_tcp_tagged` device sent back.
pub fn plain_lan_decode_tagged_reply(payload: Vec<u8>) -> PlainLanReplyDto {
    crate::protocol::plain_tagged::decode_reply(&payload).into()
}

/// Read what a `plain_tcp_slip` device sent back, by the request's names.
pub fn plain_lan_decode_slip_reply(
    payload: Vec<u8>,
    names: HashMap<u32, String>,
) -> PlainLanReplyDto {
    crate::protocol::plain_slip::decode_reply(&payload, &names.into_iter().collect()).into()
}

/// One datagram of a legacy LimitlessLED send, and the wait after it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LimitlessledFrameDto {
    pub bytes: Vec<u8>,
    pub delay_after_ms: u32,
}

/// Render one LimitlessLED command to its complete timed sequence: zone
/// addressing, repeats and pacing included. `values` may carry `zone` (1-4)
/// beside the command's own parameters; absent addresses all zones.
pub fn render_network_limitlessled_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<Vec<LimitlessledFrameDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let frames = crate::protocol::limitlessled::render_request(
        &spec,
        &command_name,
        &values.into_iter().collect(),
    )?;
    Ok(frames
        .into_iter()
        .map(|frame| LimitlessledFrameDto {
            bytes: frame.bytes.to_vec(),
            delay_after_ms: u32::try_from(frame.delay_after_ms).unwrap_or(u32::MAX),
        })
        .collect())
}

/// One popled frame as the UDP datagrams that carry it to a Wi-Fi panel, and
/// the pause the spec asks for between them.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PopledUdpSendDto {
    pub seq: u16,
    pub datagrams: Vec<Vec<u8>>,
    pub gap_ms: u32,
}

/// Frame `body` with sequence `seq` and split it into the panel's datagrams.
/// Untested on hardware: see `protocol::popled_udp`.
pub fn popled_udp_frame(seq: u16, body: Vec<u8>) -> PopledUdpSendDto {
    PopledUdpSendDto {
        seq,
        datagrams: crate::protocol::popled_udp::command_datagrams(seq, &body),
        gap_ms: crate::protocol::popled_udp::INTER_DATAGRAM_MS,
    }
}

/// Render one Wi-Fi popled panel command to its frame body; the client frames
/// it with its own sequence number through [`popled_udp_frame`].
pub fn render_network_popled_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<Vec<u8>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(crate::protocol::popled_udp::render_command(
        &spec,
        &command_name,
        &values.into_iter().collect(),
    )?)
}

/// One frame a Wi-Fi panel sent back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PopledUdpReplyDto {
    pub seq: u16,
    /// A write's acknowledgement status, 0 being success.
    pub ack_status: Option<u8>,
    /// Whether the frame answers a query.
    pub answer: bool,
    pub width: Option<u32>,
    pub height: Option<u32>,
    /// The device-information record, when the answer carries one.
    pub fields: HashMap<String, String>,
}

/// Every complete frame in the datagrams a panel sent, in order. Anything
/// that is not one — garbage, a bad checksum — reads as nothing.
pub fn popled_udp_read_replies(datagrams: Vec<Vec<u8>>) -> Vec<PopledUdpReplyDto> {
    crate::protocol::popled_udp::read_replies(&datagrams)
        .into_iter()
        .map(|reply| PopledUdpReplyDto {
            seq: reply.seq,
            ack_status: reply.ack_status,
            answer: reply.answer,
            width: reply.size.map(|(w, _)| w),
            height: reply.size.map(|(_, h)| h),
            fields: reply.fields.into_iter().collect(),
        })
        .collect()
}

/// The identity in a datagram that answered the Wi-Fi panel's discovery probe
/// (the `popled` identity dialect), or null for one that names no panel.
pub fn popled_udp_discovery_fields(datagram: Vec<u8>) -> Option<HashMap<String, String>> {
    crate::protocol::popled_udp::discovery_fields(&datagram).map(|f| f.into_iter().collect())
}

/// The body of the query that makes a panel state its size, for
/// [`popled_udp_read_replies`] to read.
pub fn popled_udp_panel_query() -> Vec<u8> {
    crate::protocol::popled::PANEL_QUERY_BODY.to_vec()
}

/// The frame bodies that store and show `frames` on a Wi-Fi panel, each sent
/// in its own acknowledged frame: the BLE backpack's GIF upload, NOT the
/// spec's own zlib-bmp program, and untested over Wi-Fi. One frame is a still;
/// more loop, each shown for `delay_ms`.
pub fn popled_udp_upload_bodies(
    spec_yaml: String,
    width: u32,
    height: u32,
    frames: Vec<Vec<u8>>,
    delay_ms: u32,
) -> anyhow::Result<Vec<Vec<u8>>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let frames: Vec<&[u8]> = frames.iter().map(Vec::as_slice).collect();
    Ok(crate::protocol::popled_udp::upload_bodies(
        &spec, &frames, width, height, delay_ms,
    )?)
}

/// The fields of a SenseME discovery reply, the `field:N` identity dialect:
/// null for a datagram that is not one.
pub fn parse_senseme_discovery_reply(datagram: Vec<u8>) -> Option<Vec<String>> {
    crate::protocol::senseme::parse_discovery_reply(&datagram)
}

/// A rendered Kasa request: the JSON to send, before the cipher and framing.
///
/// The third transport's sibling of [`SoapRequestDto`] / [`HttpRequestDto`].
/// The whole invocation is this JSON; the caller turns it into wire bytes with
/// [`kasa_encode_frame`] (TCP control) or [`kasa_encrypt_datagram`] (UDP
/// discovery), and the address is the one discovery established.
#[derive(Debug, Clone)]
pub struct KasaRequestDto {
    pub json: String,
}

impl From<crate::protocol::kasa::KasaRequest> for KasaRequestDto {
    fn from(request: crate::protocol::kasa::KasaRequest) -> Self {
        Self { json: request.json }
    }
}

/// Render a named `transport: tcp-json` command into the JSON to send — the
/// Kasa sibling of [`render_network_command`] / [`render_network_http_command`].
/// A command for another transport is declined; the action's `transport` says
/// which renderer to call.
pub fn render_network_kasa_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<KasaRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request =
        crate::protocol::kasa::render_request(&spec, &command_name, &values.into_iter().collect())?;
    Ok(KasaRequestDto::from(request))
}

/// Render the JSON that polls a Kasa state command (`get_sysinfo`). The Kasa
/// counterpart of [`render_network_state_request`]; the poll is a first-class
/// command with a `body`, so it renders the same way a control does.
pub fn render_network_kasa_state_request(
    spec_yaml: String,
    state_command: String,
) -> anyhow::Result<KasaRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request = crate::protocol::kasa::render_state_request(&spec, &state_command)?;
    Ok(KasaRequestDto::from(request))
}

/// Encrypt and length-frame a Kasa JSON request for the TCP control socket
/// (port 9999). Dart writes the returned bytes and reads the reply back through
/// [`kasa_decode_frame`]; the cipher stays in one tested place rather than
/// re-implemented in Dart.
pub fn kasa_encode_frame(json: String) -> Vec<u8> {
    crate::protocol::kasa::encode_frame(json.as_bytes())
}

/// Decode a length-framed Kasa TCP reply back to its JSON text, for Dart to
/// parse with `dart:convert`. Errors on a short/truncated frame or non-UTF-8
/// payload rather than returning garbage.
pub fn kasa_decode_frame(frame: Vec<u8>) -> anyhow::Result<String> {
    let plaintext = crate::protocol::kasa::decode_frame(&frame)?;
    String::from_utf8(plaintext).map_err(|e| anyhow::anyhow!("Kasa reply is not UTF-8: {e}"))
}

/// Encrypt a Kasa JSON request as a UDP discovery datagram — the same cipher
/// as [`kasa_encode_frame`] but with no length prefix, which is how the
/// broadcast probe and its replies are framed.
pub fn kasa_encrypt_datagram(json: String) -> Vec<u8> {
    crate::protocol::kasa::encrypt(json.as_bytes())
}

/// Decode a Kasa UDP reply datagram (no length prefix) back to its JSON text.
pub fn kasa_decode_datagram(datagram: Vec<u8>) -> anyhow::Result<String> {
    let plaintext = crate::protocol::kasa::decrypt(&datagram);
    String::from_utf8(plaintext).map_err(|e| anyhow::anyhow!("Kasa datagram is not UTF-8: {e}"))
}

/// What a Tuya discovery broadcast identifies about its sender — the FFI face
/// of [`crate::protocol::tuya::TuyaBroadcast`]. Every field optional: a partial
/// datagram still identifies the device by whatever it carried.
#[derive(Debug, Clone)]
pub struct TuyaBroadcastDto {
    pub gw_id: Option<String>,
    pub ip: Option<String>,
    pub version: Option<String>,
    pub product_key: Option<String>,
    pub encrypted: bool,
}

impl From<crate::protocol::tuya::TuyaBroadcast> for TuyaBroadcastDto {
    fn from(b: crate::protocol::tuya::TuyaBroadcast) -> Self {
        Self {
            gw_id: b.gw_id,
            ip: b.ip,
            version: b.version,
            product_key: b.product_key,
            encrypted: b.encrypted,
        }
    }
}

/// Parse a Tuya discovery datagram (UDP 6666 plaintext or 6667 fixed-key
/// AES-128-ECB) into the identity it advertises, or `None` when the bytes are
/// not a Tuya broadcast we can read. Identify-only: the cipher here unwraps the
/// device's own beacon, never its control channel (which needs the per-device
/// local key this project does not hold). The decrypt stays in Rust under test,
/// like the Kasa cipher, rather than being re-implemented in Dart.
pub fn tuya_parse_broadcast(datagram: Vec<u8>) -> Option<TuyaBroadcastDto> {
    crate::protocol::tuya::parse_broadcast(&datagram).map(TuyaBroadcastDto::from)
}

/// A rendered Rabbit Air request: the plaintext envelope JSON, and the client
/// nonce it carries.
///
/// The fourth transport's sibling of [`KasaRequestDto`]. The envelope is
/// complete — `id` and the device-clock `ts` stamped, `data` last — so the
/// caller's whole job is [`rabbit_air_encrypt_datagram`], one UDP datagram to
/// port 9009, and matching the reply on `request_id` (the response echoes it).
#[derive(Debug, Clone)]
pub struct RabbitAirRequestDto {
    pub json: String,
    pub request_id: u32,
}

impl From<crate::protocol::rabbit_air::RabbitAirRequest> for RabbitAirRequestDto {
    fn from(request: crate::protocol::rabbit_air::RabbitAirRequest) -> Self {
        Self {
            json: request.json,
            request_id: request.id,
        }
    }
}

// ── Roomba: discovery, credentials, MQTT ─────────────────────────────────────
//
// The protocol behind all of this is koalazak/dorita980's work (MIT); see
// `crate::protocol::roomba` and the vendored spec for the full credit.

/// One robot's answer to the UDP-5678 discovery probe.
#[derive(Debug, Clone)]
pub struct RoombaAnnouncementDto {
    pub ver: String,
    pub hostname: String,
    /// The MQTT username, and the key credentials are stored against. Never
    /// the IP: that is a DHCP lease, this is the robot.
    pub blid: String,
    pub robotname: String,
    pub ip: String,
    pub mac: String,
    pub sw: String,
    pub sku: String,
    pub proto: String,
}

impl From<crate::protocol::roomba::Announcement> for RoombaAnnouncementDto {
    fn from(a: crate::protocol::roomba::Announcement) -> Self {
        Self {
            ver: a.ver,
            hostname: a.hostname,
            blid: a.blid,
            robotname: a.robotname,
            ip: a.ip,
            mac: a.mac,
            sw: a.sw,
            sku: a.sku,
            proto: a.proto,
        }
    }
}

/// Render a named `transport: udp` command into the envelope JSON to send —
/// the Rabbit Air sibling of [`render_network_kasa_command`]. `request_id` is
/// the caller's fresh nonce (Dart owns it, because Dart matches replies on
/// it); `device_ts` is the device-clock timestamp — the local clock plus the
/// offset [`rabbit_air_time_sync_offset`] learned, zero offset for the
/// time-sync request itself.
pub fn render_network_rabbit_air_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
    request_id: u32,
    device_ts: u32,
) -> anyhow::Result<RabbitAirRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request = crate::protocol::rabbit_air::render_request(
        &spec,
        &command_name,
        &values.into_iter().collect(),
        request_id,
        device_ts,
    )?;
    Ok(RabbitAirRequestDto::from(request))
}

/// Render the envelope that polls a Rabbit Air state command (`get_state`) —
/// the counterpart of [`render_network_kasa_state_request`], and of
/// [`render_network_rabbit_air_command`] for the `time_sync` handshake
/// command, which is rendered through here too (it takes no caller values).
pub fn render_network_rabbit_air_state_request(
    spec_yaml: String,
    state_command: String,
    request_id: u32,
    device_ts: u32,
) -> anyhow::Result<RabbitAirRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request = crate::protocol::rabbit_air::render_state_request(
        &spec,
        &state_command,
        request_id,
        device_ts,
    )?;
    Ok(RabbitAirRequestDto::from(request))
}

/// The UDP port every Rabbit Air purifier listens on (9009), sourced from the
/// codec so the client never hardcodes a second copy that could drift.
pub fn rabbit_air_port() -> u16 {
    crate::protocol::rabbit_air::PORT
}

/// Encrypt an envelope for the wire: AES-128-CBC with PKCS7 padding under the
/// 16-byte user key (its 32-hex-character spelling as the vendor app shows
/// it), a random 16-byte IV appended as the last 16 bytes. Dart writes the
/// returned bytes as one UDP datagram and reads replies back through
/// [`rabbit_air_decrypt_datagram`]; the cipher stays in one tested place.
pub fn rabbit_air_encrypt_datagram(user_key: String, plaintext: String) -> anyhow::Result<Vec<u8>> {
    let key = crate::protocol::rabbit_air::parse_user_key(&user_key)?;
    Ok(crate::protocol::rabbit_air::encrypt(
        &key,
        plaintext.as_bytes(),
    ))
}

/// Decrypt a reply datagram (IV = last 16 bytes) back to its JSON text, for
/// Dart to parse with `dart:convert`. Errors on a wrong key, a short/mis-sized
/// datagram, or non-UTF-8 payload rather than returning garbage — an
/// undecryptable datagram is how an unmatched or corrupt reply reads.
pub fn rabbit_air_decrypt_datagram(user_key: String, datagram: Vec<u8>) -> anyhow::Result<String> {
    let key = crate::protocol::rabbit_air::parse_user_key(&user_key)?;
    let plaintext = crate::protocol::rabbit_air::decrypt(&key, &datagram)?;
    String::from_utf8(plaintext)
        .map_err(|e| anyhow::anyhow!("Rabbit Air datagram is not UTF-8: {e}"))
}

/// The clock offset a `time_sync` reply teaches: the reply's `data.ts` minus
/// the local clock (`local_now_secs`, seconds). The client stamps every later
/// request with `local_now + offset`, and re-learns the offset whenever it
/// re-creates the socket. Errors on a reply carrying `error` or no `data.ts`.
/// The offset is the one signed value here — a device behind the local clock
/// yields a negative one.
pub fn rabbit_air_time_sync_offset(reply_json: String, local_now_secs: u32) -> anyhow::Result<i64> {
    Ok(crate::protocol::rabbit_air::time_sync_offset(
        &reply_json,
        local_now_secs,
    )?)
}

/// Frame a Rabbit Air payload for the BLE command characteristic: the 2-byte
/// little-endian payload-length prefix, then chunks of `chunk_size` bytes,
/// in write order. Dart writes each chunk with response and reads the reply
/// back through [`rabbit_air_ble_expected_payload_len`]; the payload itself —
/// cleartext setup JSON or an AES datagram's bytes — is unchanged from what a
/// UDP datagram would carry.
pub fn rabbit_air_ble_frame(payload: Vec<u8>, chunk_size: u32) -> anyhow::Result<Vec<Vec<u8>>> {
    Ok(crate::protocol::rabbit_air_ble::frame_payload(
        &payload,
        chunk_size as usize,
    )?)
}

/// The total payload length the first notification of a BLE reply announces
/// (the 2-byte little-endian prefix), or `None` when the chunk is shorter
/// than the prefix and must be ignored. Dart accumulates notification bodies
/// — skipping only the first chunk's prefix — until this many payload bytes
/// have arrived.
pub fn rabbit_air_ble_expected_payload_len(first_chunk: Vec<u8>) -> Option<u32> {
    crate::protocol::rabbit_air_ble::expected_payload_len(&first_chunk).map(|len| len as u32)
}

/// Render a setup-phase envelope: minified cleartext `{"id":id,"cmd":cmd}`
/// with `,"data":<object>` appended when `data_json` is supplied — no `ts`,
/// no encryption, `id` the caller's per-client counter starting at 0. Errors
/// when `data_json` is not a JSON object.
pub fn render_rabbit_air_setup_envelope(
    id: u32,
    cmd: u32,
    data_json: Option<String>,
) -> anyhow::Result<String> {
    Ok(crate::protocol::rabbit_air_ble::render_setup_envelope(
        id,
        cmd,
        data_json.as_deref(),
    )?)
}

/// Generate a user key the way the vendor app does: 32 random uppercase hex
/// characters. The client pushes it during setup (cmd 5, type 4) and keeps it
/// as the AES key for every later exchange.
pub fn rabbit_air_generate_user_key() -> String {
    crate::protocol::rabbit_air_ble::generate_user_key()
}

/// The GATT service UUID the Rabbit Air BLE protocol lives on.
pub fn rabbit_air_ble_service_uuid() -> String {
    crate::protocol::rabbit_air_ble::SERVICE_UUID.to_string()
}

/// The command characteristic UUID: write-with-response for requests,
/// notifications for responses.
pub fn rabbit_air_ble_command_characteristic_uuid() -> String {
    crate::protocol::rabbit_air_ble::COMMAND_CHARACTERISTIC_UUID.to_string()
}

/// The ATT MTU the client requests (515); the negotiated chunk size is
/// MTU - 5, and the pre-negotiation default is 512.
pub fn rabbit_air_ble_mtu() -> u32 {
    u32::from(crate::protocol::rabbit_air_ble::NEGOTIATED_MTU)
}

/// The nine ASCII bytes broadcast to 255.255.255.255:5678 to find robots.
pub fn roomba_discovery_probe() -> Vec<u8> {
    crate::protocol::roomba::DISCOVERY_PROBE.to_vec()
}

/// Parse one discovery datagram.
///
/// `None` — not an error — for a datagram that is not from a robot. The probe
/// is a broadcast and reaches every host on the segment, so a scan must not
/// fail because a printer answered.
pub fn roomba_parse_announcement(
    datagram: Vec<u8>,
) -> anyhow::Result<Option<RoombaAnnouncementDto>> {
    Ok(crate::protocol::roomba::parse_announcement(&datagram)?.map(RoombaAnnouncementDto::from))
}

/// The 7-byte password-disclosure probe, written on a TLS connection to
/// `<robot>:8883` while the robot is in disclosure mode.
pub fn roomba_password_probe() -> Vec<u8> {
    crate::protocol::roomba::PASSWORD_PROBE.to_vec()
}

/// Extract the password from a disclosure reply.
///
/// The whole returned string is the credential — Roomba passwords begin with
/// `:` and contain `:` separators, so a caller must not split it. Errors carry
/// text meant to be shown: "not in disclosure mode" (retry the button) reads
/// differently from "this model cannot disclose locally" (use the account
/// route), and a client that collapses them sends the user in a circle.
pub fn roomba_parse_password_reply(reply: Vec<u8>) -> anyhow::Result<String> {
    Ok(crate::protocol::roomba::parse_password_reply(&reply)?)
}

/// A rendered Roomba command: the topic to publish on, and the JSON payload.
#[derive(Debug, Clone)]
pub struct RoombaRequestDto {
    pub topic: String,
    pub payload: String,
}

impl From<crate::protocol::roomba::RoombaRequest> for RoombaRequestDto {
    fn from(request: crate::protocol::roomba::RoombaRequest) -> Self {
        Self {
            topic: request.topic,
            payload: request.payload,
        }
    }
}

/// Where a device's WebSocket control socket is, and what it takes to be
/// authorised on it — everything Dart needs to open one.
#[derive(Debug, Clone)]
pub struct WebSocketSurfaceDto {
    /// `ws://host:port/path` assembled by the caller from these three.
    pub port: u16,
    pub scheme: String,
    /// The path, with its `{name}` placeholders still in place: the values
    /// that fill them are stored credentials, which the Rust side never holds.
    pub path: String,
    /// The address to try when the first is refused, if the spec declares one.
    /// LG's clients are required to: late firmware listens on TLS only.
    pub fallback_port: Option<u16>,
    pub fallback_scheme: Option<String>,
    pub fallback_path: Option<String>,
    /// Handshake headers the device requires, as name/value pairs.
    pub headers: Vec<WebSocketHeaderDto>,
    /// The certificate is self-signed with no chain, so validating it cannot
    /// succeed.
    pub tls_self_signed: bool,
    /// What the spec says a client should do about that: `none` is an honest
    /// record that TLS here buys obfuscation, not authentication.
    pub tls_verification: Option<String>,
    pub heartbeat_seconds: Option<f64>,
    /// `token_query` | `register_frame`, absent when the socket needs no
    /// authorisation at all.
    pub pairing_mode: Option<String>,
    /// What the issued secret is stored as, and the name the connect path or
    /// register frame fills from it.
    pub credential_name: Option<String>,
    /// Dotted path into the device's reply where the issued secret appears.
    pub issued_at: Option<String>,
    /// The registration frame to send, as JSON, for `register_frame` pairing.
    pub register_frame: Option<String>,
    /// What the viewer must do, so a client can say it rather than appearing
    /// to hang.
    pub prompt_notes: Option<String>,
    pub channels: Vec<WebSocketChannelDto>,
}

#[derive(Debug, Clone)]
pub struct WebSocketHeaderDto {
    pub name: String,
    pub value: String,
}

/// One frame shape, and — for a socket the device hands out at runtime —
/// where to find its address.
#[derive(Debug, Clone)]
pub struct WebSocketChannelDto {
    pub name: String,
    pub is_default: bool,
    /// `json` | `text`.
    pub encoding: String,
    /// The command whose reply carries this channel's own address. Absent for
    /// a channel that rides the socket already open.
    pub obtained_by: Option<String>,
    /// Dotted path into that reply where the address is.
    pub address_path: Option<String>,
}

/// A spec's WebSocket surface, or null when it declares none.
pub fn websocket_surface(spec_yaml: String) -> anyhow::Result<Option<WebSocketSurfaceDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(
        crate::protocol::websocket::surface(&spec).map(|s| WebSocketSurfaceDto {
            port: s.connect.port,
            scheme: s.connect.scheme,
            path: s.connect.path,
            fallback_port: s.fallback.as_ref().map(|f| f.port),
            fallback_scheme: s.fallback.as_ref().map(|f| f.scheme.clone()),
            fallback_path: s.fallback.as_ref().map(|f| f.path.clone()),
            headers: s
                .headers
                .into_iter()
                .map(|(name, value)| WebSocketHeaderDto { name, value })
                .collect(),
            tls_self_signed: s.tls_self_signed,
            tls_verification: s.tls_verification,
            heartbeat_seconds: s.heartbeat_seconds,
            pairing_mode: s.pairing.as_ref().map(|p| p.mode.clone()),
            credential_name: s.pairing.as_ref().and_then(|p| p.credential_name.clone()),
            issued_at: s.pairing.as_ref().and_then(|p| p.issued_at.clone()),
            register_frame: s.pairing.as_ref().and_then(|p| p.register_frame.clone()),
            prompt_notes: s.pairing.as_ref().and_then(|p| p.prompt_notes.clone()),
            channels: s
                .channels
                .into_iter()
                .map(|c| WebSocketChannelDto {
                    name: c.name,
                    is_default: c.is_default,
                    encoding: c.encoding,
                    obtained_by: c.obtained_by,
                    address_path: c.address_path,
                })
                .collect(),
        }),
    )
}

/// One rendered WebSocket frame: which channel it goes to, and the text.
#[derive(Debug, Clone)]
pub struct WebSocketFrameDto {
    /// The channel's name — which socket the caller writes this to.
    pub channel: String,
    pub text: String,
}

/// Render one of a spec's `transport: websocket` commands.
///
/// `request_id` is the client's correlation integer, required rather than
/// invented here for the reason the Roomba's timestamp is: this crate has no
/// counter, and a frame rendered with a fixed id would match every reply to
/// the same request.
pub fn render_network_websocket_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
    request_id: i64,
) -> anyhow::Result<WebSocketFrameDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let command = crate::protocol::top_level_command(&spec, &command_name)?;
    let frame = crate::protocol::websocket::render_command(
        &spec,
        &command_name,
        command,
        &values.into_iter().collect(),
        request_id,
    )?;
    Ok(WebSocketFrameDto {
        channel: frame.channel,
        text: frame.text,
    })
}

/// A rendered MQTT publish: the topic and the payload.
///
/// The generic sibling of [`RoombaRequestDto`], for specs whose MQTT commands
/// are declarative all the way down (a Hisense set's key presses and input
/// switches). The Roomba keeps its own entry point because its payload needs a
/// timestamp this crate refuses to invent.
#[derive(Debug, Clone)]
pub struct MqttRequestDto {
    pub topic: String,
    pub payload: String,
}

/// Render one of a spec's `transport: mqtt` commands.
///
/// `values` carries the caller's parameters — the user-chosen ones and the
/// session identity the topic is addressed with (a client id the app
/// generated, held as a credential). A placeholder with no value, or one the
/// command never declared, is an error rather than a blank: a publish to a
/// half-rendered topic succeeds at the socket and does nothing at the device.
pub fn render_network_mqtt_command(
    spec_yaml: String,
    command_name: String,
    values: HashMap<String, String>,
) -> anyhow::Result<MqttRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let request =
        crate::protocol::mqtt::render_request(&spec, &command_name, &values.into_iter().collect())?;
    Ok(MqttRequestDto {
        topic: request.topic,
        payload: request.payload,
    })
}

/// Fill an MQTT state topic's `{name}` placeholders from stored values.
///
/// State topics are subscribed rather than rendered from a command, so their
/// placeholders (`{serial}`, `{productType}` — names the spec's own prose
/// defines) resolve against what the app already holds: stored credentials
/// and any device facts the caller knows, keyed by exactly those names. The
/// splice is the same single-pass discipline every other template fill in
/// this crate uses — a value is data, never template.
///
/// A placeholder nothing fills is a REFUSAL, not a returned string: a literal
/// `{serial}` on the wire is a topic no broker publishes on, and subscribing
/// to it is how an entity renders forever-Unknown while the code claims a
/// stream is filling it. The rule used to be stated only in this doc comment
/// and enforced by the caller re-scanning the answer for a `{` — a protocol
/// rule living in the UI layer, where the next caller would not find it, and
/// one that could not tell an unfilled placeholder from a brace that arrived
/// inside a VALUE. Asked of the template instead, the two are never confused,
/// and the error names the placeholder that went unanswered, so a log says
/// which value is missing rather than that the topic "still has a
/// placeholder".
///
/// A value carrying the topic language itself is REFUSED, exactly as the
/// command-topic renderer refuses it (see [`mqtt::TOPIC_LANGUAGE`]). These
/// values come off a device announcement — a serial, a product type — so a
/// malformed or spoofed one carrying `#` would not fill a level, it would
/// widen the subscription to every topic on the broker. The caller skips
/// that topic rather than subscribing to something the spec never named.
pub fn fill_mqtt_state_topic(
    topic: String,
    values: HashMap<String, String>,
) -> anyhow::Result<String> {
    // Walked once, so a value is data and never template: a serial that
    // happens to contain `{productType}` lands verbatim rather than having
    // the product type spliced into it on a second pass.
    let mut unanswered: Option<String> = None;
    let mut hostile: Option<(String, String)> = None;
    let filled = crate::protocol::walk_placeholders(&topic, |name| {
        let Some(value) = values.get(name) else {
            unanswered.get_or_insert_with(|| name.to_string());
            return Ok(None);
        };
        // Only what this topic actually uses is examined: a stored credential
        // carrying a slash is nobody's business here unless the topic names
        // it, which is what walking the template (rather than the store)
        // buys.
        if value.contains(crate::protocol::mqtt::TOPIC_LANGUAGE) {
            hostile.get_or_insert_with(|| (name.to_string(), value.clone()));
            return Ok(None);
        }
        Ok(Some(value.clone()))
    })?;
    if let Some((name, value)) = hostile {
        anyhow::bail!(
            "the value for {{{name}}} carries a topic separator or \
             wildcard ({value:?}); it would rewrite the state topic \
             rather than fill it"
        );
    }
    if let Some(name) = unanswered {
        anyhow::bail!(
            "the state topic {topic:?} names {{{name}}}, which nothing this \
             device is known by answers; it cannot be subscribed until that \
             value is known"
        );
    }
    Ok(filled)
}

/// The second spelling of each state topic the spec declares one for.
///
/// A `state_topic_fallback` is the MQTT/state-read sibling of a command's
/// `path_fallback`: one family whose firmware generations name the same
/// entity two ways, and a client with no way to know which generation
/// answered until it asks. On the HTTP path the answer is a 404 and the
/// renderer carries both candidates on the request itself; a subscription has
/// no 404 to wait for — a topic that is simply never published looks exactly
/// like a quiet device — so the honest move is to listen on both spellings
/// and let the device decide which it uses. This hands the caller the pairs
/// so it can, and reports them as the spec DECLARED them: filling is the
/// caller's, through [`fill_mqtt_state_topic`], exactly as for the primary.
///
/// Empty for every spec that declares no fallback, which is all but ratgdo.
pub fn spec_state_topic_fallbacks(spec_yaml: String) -> anyhow::Result<Vec<StateTopicFallbackDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(spec
        .entities
        .iter()
        .filter_map(|entity| {
            Some(StateTopicFallbackDto {
                topic: entity.state_topic.clone()?,
                fallback: entity.state_topic_fallback.clone()?,
            })
        })
        .collect())
}

/// One entity's two spellings of the same state location.
#[derive(Debug, Clone)]
pub struct StateTopicFallbackDto {
    /// The `state_topic` as declared — the spelling to try first.
    pub topic: String,
    /// The `state_topic_fallback` as declared.
    pub fallback: String,
}

/// MQTT CONNECT for a spec-declared broker.
///
/// The generic sibling of [`roomba_connect_packet`]. Username and password are
/// each sent only when supplied: a broker that expects neither refuses a
/// CONNECT carrying two empty strings, and one that expects a token takes a
/// username with no password.
///
/// Fails rather than truncating when a client id or credential is longer than
/// the two-byte length prefix MQTT gives it.
pub fn mqtt_connect_packet(
    client_id: String,
    username: Option<String>,
    password: Option<String>,
) -> anyhow::Result<Vec<u8>> {
    Ok(crate::protocol::mqtt::connect_packet(
        &crate::protocol::mqtt::ConnectOptions {
            client_id: &client_id,
            username: username.as_deref(),
            password: password.as_deref(),
            keepalive_seconds: crate::protocol::mqtt::KEEPALIVE_SECONDS,
            clean_session: true,
        },
    )?)
}

/// Render a named `transport: mqtt` command — the Roomba sibling of
/// [`render_network_kasa_command`].
///
/// `epoch_seconds` is the caller's clock, and is required: this crate has no
/// clock of its own, and a command rendered with a silently defaulted
/// timestamp is a plausible-but-wrong request that is painful to debug against
/// hardware.
pub fn render_network_roomba_command(
    spec_yaml: String,
    command_name: String,
    epoch_seconds: i64,
) -> anyhow::Result<RoombaRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let values =
        std::collections::BTreeMap::from([("time".to_string(), epoch_seconds.to_string())]);
    let request = crate::protocol::roomba::render_request(&spec, &command_name, &values)?;
    Ok(RoombaRequestDto::from(request))
}

/// Flatten a state payload into the dotted paths entities bind to
/// (`state.reported.batPct`). Booleans come back as `1`/`0` so an entity's
/// `on_when: nonzero` reads them the way it reads a Kasa relay state.
///
/// An unparseable payload yields an empty map rather than an error: a dropped
/// connection can deliver half a message, and that must not take the control
/// screen down.
pub fn roomba_state_fields(payload: String) -> HashMap<String, String> {
    crate::protocol::roomba::state_fields(&payload)
        .into_iter()
        .collect()
}

/// MQTT CONNECT, with the BLID as both client id and username.
pub fn roomba_connect_packet(blid: String, password: String) -> anyhow::Result<Vec<u8>> {
    Ok(crate::protocol::roomba::connect_packet(&blid, &password)?)
}

/// MQTT SUBSCRIBE at QoS 0.
///
/// The topic filter is the caller's. `#` is a legitimate choice where a spec
/// cannot say which shape a given firmware publishes on — the Roomba's case —
/// and a named topic is the ordinary one.
pub fn mqtt_subscribe_packet(topic: String, packet_id: u16) -> anyhow::Result<Vec<u8>> {
    Ok(crate::protocol::mqtt::subscribe_packet(&topic, packet_id)?)
}

/// MQTT PUBLISH at QoS 0. No packet id, no acknowledgement: a higher QoS
/// needs bookkeeping the codec deliberately does not hold, and no device
/// broker in the catalogue acknowledges commands.
pub fn mqtt_publish_packet(topic: String, payload: Vec<u8>) -> anyhow::Result<Vec<u8>> {
    Ok(crate::protocol::mqtt::publish_packet(&topic, &payload)?)
}

/// MQTT PINGREQ, sent inside the keepalive window to hold the session open.
pub fn mqtt_pingreq_packet() -> Vec<u8> {
    crate::protocol::mqtt::pingreq_packet()
}

/// MQTT DISCONNECT. Sent on the way out, always: a device that serves one
/// local client at a time (the Roomba does) leaves the owner locked out of
/// their own app until it notices a client that merely dropped the socket.
pub fn mqtt_disconnect_packet() -> Vec<u8> {
    crate::protocol::mqtt::disconnect_packet()
}

/// One packet read off the MQTT stream.
#[derive(Debug, Clone)]
pub struct MqttIncomingDto {
    /// `connack` | `suback` | `suback_refused` | `publish` | `pingresp` | `other`.
    pub kind: String,
    /// PUBLISH only.
    pub topic: String,
    /// PUBLISH only, as it came: not every device's payload is text.
    pub payload: Vec<u8>,
    /// CONNACK's return code — 0 is accepted, 4 is a bad username or
    /// password. SUBACK's packet id. For `other`, the MQTT control packet
    /// type (the fixed header's high nibble: 4 is PUBACK, 14 DISCONNECT), so
    /// a reader must not take a nonzero value there for a return code. Zero
    /// for publish and pingresp.
    pub code: u16,
}

/// Whole packets parsed out of a receive buffer, and how many bytes they
/// consumed.
#[derive(Debug, Clone)]
pub struct MqttParsedDto {
    pub packets: Vec<MqttIncomingDto>,
    /// Bytes the caller may now drop. The remainder is a partial packet and
    /// must be kept: a TLS stream splits and coalesces wherever it likes, and
    /// treating one read as one packet is the bug this count prevents.
    pub consumed: u32,
}

/// Parse whole MQTT packets out of whatever has arrived so far.
pub fn mqtt_parse_incoming(buffer: Vec<u8>) -> anyhow::Result<MqttParsedDto> {
    use crate::protocol::mqtt::{ConnectOutcome, Incoming};
    let (packets, consumed) = crate::protocol::mqtt::parse_incoming(&buffer)?;
    Ok(MqttParsedDto {
        consumed: consumed as u32,
        packets: packets
            .into_iter()
            .map(|packet| match packet {
                Incoming::ConnAck(outcome) => MqttIncomingDto {
                    kind: "connack".to_string(),
                    topic: String::new(),
                    payload: Vec::new(),
                    code: match outcome {
                        ConnectOutcome::Accepted => 0,
                        ConnectOutcome::Refused(code) => u16::from(code),
                    },
                },
                Incoming::SubAck { packet_id, refused } => MqttIncomingDto {
                    kind: if refused { "suback_refused" } else { "suback" }.to_string(),
                    topic: String::new(),
                    payload: Vec::new(),
                    code: packet_id,
                },
                Incoming::Publish { topic, payload } => MqttIncomingDto {
                    kind: "publish".to_string(),
                    topic,
                    payload,
                    code: 0,
                },
                Incoming::PingResp => MqttIncomingDto {
                    kind: "pingresp".to_string(),
                    topic: String::new(),
                    payload: Vec::new(),
                    code: 0,
                },
                Incoming::Other { packet_type } => MqttIncomingDto {
                    kind: "other".to_string(),
                    topic: String::new(),
                    payload: Vec::new(),
                    code: u16::from(packet_type),
                },
            })
            .collect(),
    })
}

/// Render the argument-less request that reads a state command's values —
/// what a client sends to poll `GetCrockpotState` or `GetBinaryState`.
pub fn render_network_state_request(
    spec_yaml: String,
    state_command: String,
) -> anyhow::Result<SoapRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    render_network_state_request_with_spec(&spec, state_command)
}

/// [`render_network_state_request`] against a spec that is already parsed —
/// the body both the by-YAML entry point and
/// [`super::spec_handle::LoadedSpec`] run.
pub(crate) fn render_network_state_request_with_spec(
    spec: &DeviceSpec,
    state_command: String,
) -> anyhow::Result<SoapRequestDto> {
    let request = crate::protocol::soap::render_state_request(spec, &state_command)?;
    Ok(SoapRequestDto::from(request))
}

impl From<crate::protocol::soap::SoapRequest> for SoapRequestDto {
    fn from(request: crate::protocol::soap::SoapRequest) -> Self {
        Self {
            service: request.service,
            action: request.action,
            soap_action: request.soap_action,
            path: request.path,
            body: request.body,
            headers: header_dtos(request.headers),
        }
    }
}

/// Decode one entity's state from the name→value pairs a state call
/// returned. `None` when the reply did not carry the entity's value — which
/// renders as unknown, never as a fabricated zero.
pub fn read_network_entity(
    spec_yaml: String,
    entity_name: String,
    returned: HashMap<String, String>,
) -> anyhow::Result<Option<NetworkReadingDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    read_network_entity_with_spec(&spec, entity_name, returned)
}

/// [`read_network_entity`] against a spec that is already parsed — the body
/// both the by-YAML entry point and [`super::spec_handle::LoadedSpec`] run.
pub(crate) fn read_network_entity_with_spec(
    spec: &DeviceSpec,
    entity_name: String,
    returned: HashMap<String, String>,
) -> anyhow::Result<Option<NetworkReadingDto>> {
    let returned: std::collections::BTreeMap<String, String> = returned.into_iter().collect();
    let entity = select_reading_entity(spec, &entity_name, &returned)?;
    Ok(crate::protocol::soap::read_entity(spec, entity, &returned).map(reading_to_dto))
}

/// Decode every role an entity's `state_mapping` names — besides its one
/// `value`, which is [`read_network_entity`]'s — from the name→value pairs a
/// state call returned: a light's `is_on`, `brightness` and
/// `color_temperature`. A light declares no `value`, so the single read
/// answers None for it and its card never learned the bulb was on.
///
/// The non-instanced sibling of [`read_network_instance`], in the same
/// shape. Empty when the reply carried none of the roles — which renders as
/// unknown, never as a fabricated "off".
pub fn read_network_entity_roles(
    spec_yaml: String,
    entity_name: String,
    returned: HashMap<String, String>,
) -> anyhow::Result<Vec<NetworkRoleReadingDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    read_network_entity_roles_with_spec(&spec, entity_name, returned)
}

/// [`read_network_entity_roles`] against a spec that is already parsed — the
/// body both the by-YAML entry point and [`super::spec_handle::LoadedSpec`]
/// run. It rides the four-second poll beside [`read_network_entity`].
pub(crate) fn read_network_entity_roles_with_spec(
    spec: &DeviceSpec,
    entity_name: String,
    returned: HashMap<String, String>,
) -> anyhow::Result<Vec<NetworkRoleReadingDto>> {
    let returned: std::collections::BTreeMap<String, String> = returned.into_iter().collect();
    let entity = select_reading_entity(spec, &entity_name, &returned)?;
    Ok(
        crate::protocol::soap::read_entity_roles(spec, entity, &returned)
            .into_iter()
            .map(|(role, reading)| NetworkRoleReadingDto {
                role,
                reading: reading_to_dto(reading),
            })
            .collect(),
    )
}

/// One [`EntityReading`] as the DTO Dart draws — shared by the SOAP and HTTP
/// read paths so a reading means the same thing whichever transport carried
/// it.
fn reading_to_dto(reading: crate::protocol::soap::EntityReading) -> NetworkReadingDto {
    use crate::protocol::soap::EntityReading;
    match reading {
        EntityReading::OnOff(on) => NetworkReadingDto {
            kind: NetworkReadingKind::OnOff,
            is_on: Some(on),
            label: None,
            number: None,
            raw: if on { "1" } else { "0" }.to_string(),
        },
        EntityReading::Option { raw, label } => NetworkReadingDto {
            kind: NetworkReadingKind::Option,
            is_on: None,
            label: Some(label),
            number: None,
            raw,
        },
        EntityReading::UnknownOption { raw } => NetworkReadingDto {
            kind: NetworkReadingKind::UnknownOption,
            is_on: None,
            label: None,
            number: None,
            raw,
        },
        EntityReading::Number(n) => NetworkReadingDto {
            kind: NetworkReadingKind::Number,
            is_on: None,
            label: None,
            number: Some(n),
            raw: format_number(n),
        },
        EntityReading::Text(raw) => NetworkReadingDto {
            kind: NetworkReadingKind::Text,
            is_on: None,
            label: None,
            number: None,
            raw,
        },
    }
}

/// A number as its shortest honest string: `240` not `240.0`, `53.2` intact.
fn format_number(n: f64) -> String {
    if n.fract() == 0.0 && n.abs() < 1e15 {
        format!("{}", n as i64)
    } else {
        n.to_string()
    }
}

// ── Network (HTTP) hub control ──────────────────────────────────────────────
//
// A hub is a population rather than a device, so two jobs join the render
// side (`render_network_http_command`, above): enumerating the children one
// state reply carries, and reading one child's roles out of it. Dart owns the
// I/O (TLS, the credential store, the socket); this side owns everything the
// spec knows.

/// One child behind a hub, as enumerated from a state reply.
#[derive(Debug, Clone)]
pub struct NetworkInstanceDto {
    /// The hub's own id for the child — what fills each action's
    /// `instance_params` when sending.
    pub id: String,
    /// The child's human-facing name, falling back to the id.
    pub label: String,
}

/// One role's reading on one child — `is_on`, `brightness`, … paired with
/// its decoded value.
#[derive(Debug, Clone)]
pub struct NetworkRoleReadingDto {
    pub role: String,
    pub reading: NetworkReadingDto,
}

/// Render the request that reads a state command's values over HTTP — on an
/// instanced entity, the one GET that enumerates every child and carries all
/// their state. `values` fills the path's placeholders (the pairing
/// credential, on the Hue bridge); a missing one fails the render, the same
/// visible failure a credential-less write gets.
pub fn render_network_http_state_request(
    spec_yaml: String,
    state_command: String,
    values: HashMap<String, String>,
) -> anyhow::Result<HttpRequestDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    render_network_http_state_request_with_spec(&spec, state_command, values)
}

/// [`render_network_http_state_request`] against a spec that is already
/// parsed — the body both the by-YAML entry point and
/// [`super::spec_handle::LoadedSpec`] run. This is the 4-second network poll,
/// so it is the one that most wants the spec to stay on this side.
pub(crate) fn render_network_http_state_request_with_spec(
    spec: &DeviceSpec,
    state_command: String,
    values: HashMap<String, String>,
) -> anyhow::Result<HttpRequestDto> {
    let request = crate::protocol::http::render_state_request(
        spec,
        &state_command,
        &values.into_iter().collect(),
    )?;
    let mut dto = HttpRequestDto::from(request);
    dto.scheme = http_scheme_of(spec);
    Ok(dto)
}

/// Enumerate the children an instanced entity's state reply carries, in the
/// hub's own order (numeric ids numerically, so light 2 lists before 10).
pub fn list_network_instances(
    spec_yaml: String,
    entity_name: String,
    state_reply: String,
) -> anyhow::Result<Vec<NetworkInstanceDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    list_network_instances_with_spec(&spec, entity_name, state_reply)
}

/// [`list_network_instances`] against a spec that is already parsed — the
/// body both the by-YAML entry point and [`super::spec_handle::LoadedSpec`]
/// run.
pub(crate) fn list_network_instances_with_spec(
    spec: &DeviceSpec,
    entity_name: String,
    state_reply: String,
) -> anyhow::Result<Vec<NetworkInstanceDto>> {
    let entity = find_entity(spec, &entity_name)?;
    Ok(crate::protocol::http::list_instances(entity, &state_reply)?
        .into_iter()
        .map(|instance| NetworkInstanceDto {
            id: instance.id,
            label: instance.label,
        })
        .collect())
}

/// Read one child's roles out of an instanced entity's state reply. Empty
/// for a child the reply no longer carries — which renders as unknown, never
/// as a fabricated "off".
pub fn read_network_instance(
    spec_yaml: String,
    entity_name: String,
    state_reply: String,
    instance_id: String,
) -> anyhow::Result<Vec<NetworkRoleReadingDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    read_network_instance_with_spec(&spec, entity_name, state_reply, instance_id)
}

/// [`read_network_instance`] against a spec that is already parsed — the body
/// both the by-YAML entry point and [`super::spec_handle::LoadedSpec`] run.
pub(crate) fn read_network_instance_with_spec(
    spec: &DeviceSpec,
    entity_name: String,
    state_reply: String,
    instance_id: String,
) -> anyhow::Result<Vec<NetworkRoleReadingDto>> {
    let entity = find_entity(spec, &entity_name)?;
    Ok(
        crate::protocol::http::read_instance_entity(entity, &state_reply, &instance_id)?
            .into_iter()
            .map(|(role, reading)| NetworkRoleReadingDto {
                role,
                reading: reading_to_dto(reading),
            })
            .collect(),
    )
}

fn find_entity<'a>(
    spec: &'a crate::spec::types::DeviceSpec,
    entity_name: &str,
) -> anyhow::Result<&'a crate::spec::types::Entity> {
    select_entity(spec, entity_name, None)
}

/// The entity a state reply is read against. A family spec names one entity
/// per model, and a reply says which model answered: the variant probe it
/// satisfies, or the one entity whose mapping the reply's fields fill. No
/// reply to settle a repeated name is still refused rather than guessed.
fn select_reading_entity<'a>(
    spec: &'a crate::spec::types::DeviceSpec,
    entity_name: &str,
    returned: &std::collections::BTreeMap<String, String>,
) -> anyhow::Result<&'a crate::spec::types::Entity> {
    let named: Vec<&crate::spec::types::Entity> = spec
        .entities
        .iter()
        .filter(|entity| entity.name == entity_name)
        .collect();
    match named.as_slice() {
        [] => anyhow::bail!("no entity named '{entity_name}' in this spec"),
        [only] => Ok(only),
        _ => {
            let matched = |entity: &crate::spec::types::Entity| -> bool {
                let Some(command) = entity.state_command.as_deref() else {
                    return false;
                };
                let reply: HashMap<String, String> = returned
                    .iter()
                    .map(|(k, v)| (k.clone(), v.clone()))
                    .collect();
                let keys = HashMap::from([(command.to_string(), reply)]);
                let variants = bindings::probe_matched_variant_names(spec, &keys);
                bindings::entity_variants(entity)
                    .is_some_and(|scoped| scoped.iter().any(|v| variants.contains(v)))
            };
            let by_variant: Vec<_> = named.iter().copied().filter(|e| matched(e)).collect();
            if let [only] = by_variant.as_slice() {
                return Ok(only);
            }
            let yields = |entity: &crate::spec::types::Entity| -> bool {
                crate::protocol::soap::read_entity(spec, entity, returned).is_some()
                    || !crate::protocol::soap::read_entity_roles(spec, entity, returned).is_empty()
            };
            let filled: Vec<_> = named.iter().copied().filter(|e| yields(e)).collect();
            match filled.as_slice() {
                [only] => Ok(only),
                _ => anyhow::bail!(
                    "more than one entity is named '{entity_name}'; address it by its entity_index"
                ),
            }
        }
    }
}

/// The entity a caller means: the one at `index` when it gives one (checked
/// against `name`, so a DTO from a different spec cannot address the wrong
/// entity), otherwise the ONE entity carrying `name`.
///
/// A name is not an identity — a family spec declares one entity per model,
/// and two can share a name (kingsmith-walkingpad's WiLink and FTMS "Target
/// Speed"). Taking the first match encoded one model's value against the
/// other's command, so an ambiguous name is refused instead.
fn select_entity<'a>(
    spec: &'a crate::spec::types::DeviceSpec,
    name: &str,
    index: Option<u32>,
) -> anyhow::Result<&'a crate::spec::types::Entity> {
    if let Some(index) = index {
        let entity = spec
            .entities
            .get(index as usize)
            .ok_or_else(|| anyhow::anyhow!("no entity {index} in this spec"))?;
        anyhow::ensure!(
            entity.name == name,
            "entity {index} is '{}', not '{name}'",
            entity.name
        );
        return Ok(entity);
    }
    let mut named = spec.entities.iter().filter(|e| e.name == name);
    let entity = named
        .next()
        .ok_or_else(|| anyhow::anyhow!("no entity named '{name}' in this spec"))?;
    anyhow::ensure!(
        named.next().is_none(),
        "more than one entity is named '{name}'; address it by its entity_index"
    );
    Ok(entity)
}

// ── Credentials ─────────────────────────────────────────────────────────────
//
// The values a client must hold before it can drive a device, joined to the
// setup flow that mints them. See `crate::spec::credentials` for why the join
// belongs on this side: the coupling between a `credential:<name>` parameter
// and an `issues_credentials` entry is the NAME, and a consumer that has to
// re-derive that mapping per device is the per-device credential table the
// schema exists to avoid.

/// The setup flow that mints a credential, when the spec declares one.
#[derive(Debug, Clone)]
pub struct NetworkCredentialIssuanceDto {
    /// The setup method's `type` — which flow to run.
    pub method: String,
    /// The command whose reply carries the value, when the spec names one.
    pub command: Option<String>,
    /// Dotted path with bracketed indices into that reply.
    pub reply_path: String,
    /// A request argument that must be set for the field to appear at all.
    pub request_condition: Option<String>,
}

/// One value a client must hold to drive this device.
#[derive(Debug, Clone)]
pub struct NetworkCredentialDto {
    /// The name it is referred to and stored under.
    pub name: String,
    /// The spec's own words for what this is and where a person gets it —
    /// what a client shows when it has to ask, so no per-device UI copy is
    /// written for a device the catalogue already describes.
    pub description: Option<String>,
    /// Commands that cannot be sent without it.
    pub needed_by: Vec<String>,
    /// The flow that issues it, or absent when it comes from outside every
    /// flow this spec describes.
    pub issued_by: Option<NetworkCredentialIssuanceDto>,
    /// Whether a client should ask a person for this value: something needs
    /// it and no declared flow can mint it.
    pub must_be_asked_for: bool,
    /// A transformation the client applies to what the person types before
    /// storing it — see [`derive_credential_value`]. Absent: store as typed.
    pub derivation: Option<String>,
}

/// Every credential this spec refers to, by name.
///
/// Answered for the whole device rather than per action, because that is the
/// question a client actually has: "what do I need before this screen works?"
/// A per-action answer forces the caller to union them itself and gets the
/// issued-but-unconsumed case (Hue's `clientkey`) wrong, since no action
/// mentions it at all.
pub fn credentials_for_device(spec_yaml: String) -> anyhow::Result<Vec<NetworkCredentialDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(crate::spec::credentials::required_credentials(&spec)
        .into_iter()
        .map(|requirement| NetworkCredentialDto {
            must_be_asked_for: requirement.must_be_asked_for(),
            name: requirement.name,
            description: requirement.description,
            needed_by: requirement.needed_by,
            derivation: requirement.derivation,
            issued_by: requirement
                .issued_by
                .map(|issued| NetworkCredentialIssuanceDto {
                    method: issued.method,
                    command: issued.command,
                    reply_path: issued.reply_path,
                    request_condition: issued.request_condition,
                }),
        })
        .collect())
}

/// A pairing by a PIN the device shows. See
/// [`crate::spec::credentials::PinPairing`].
#[derive(Debug, Clone)]
pub struct NetworkPinPairingDto {
    /// The name the issued credential is stored under.
    pub credential: String,
    pub start_command: String,
    pub confirm_command: String,
    pub cancel_command: Option<String>,
    /// Where the credential is in the confirming command's reply.
    pub reply_path: String,
    pub pin_param: String,
    /// What the confirming command sends back from the start command's reply:
    /// `command` is the start command, `field` a path into that reply.
    pub echoes: Vec<NetworkReadBackDto>,
}

/// How to pair with this device by a PIN on its screen, when its spec
/// describes the whole of it.
pub fn network_pin_pairing(spec_yaml: String) -> anyhow::Result<Option<NetworkPinPairingDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(
        crate::spec::credentials::pin_pairing(&spec).map(|pairing| NetworkPinPairingDto {
            echoes: pairing
                .echoes
                .into_iter()
                .map(|(param, field)| NetworkReadBackDto {
                    param,
                    command: pairing.start_command.clone(),
                    field,
                })
                .collect(),
            credential: pairing.credential,
            start_command: pairing.start_command,
            confirm_command: pairing.confirm_command,
            cancel_command: pairing.cancel_command,
            reply_path: pairing.reply_path,
            pin_param: pairing.pin_param,
        }),
    )
}

/// Apply a spec-declared credential derivation to what the person typed.
///
/// `base64_sha512` — the only derivation the schema declares — is base64 of the
/// SHA-512 digest of the entered value: Dyson's local MQTT password, computed
/// from the sticker Wi-Fi password so the person types what is printed rather
/// than a hash. An unknown name errors instead of silently storing the raw
/// value under a credential the broker expects derived.
pub fn derive_credential_value(derivation: String, value: String) -> anyhow::Result<String> {
    match derivation.as_str() {
        "base64_sha512" => {
            use base64::Engine as _;
            use sha2::{Digest, Sha512};
            Ok(base64::engine::general_purpose::STANDARD.encode(Sha512::digest(value.as_bytes())))
        }
        other => anyhow::bail!("unknown credential derivation `{other}`"),
    }
}

// ── LIFX (binary UDP) ───────────────────────────────────────────────────────
// LIFX speaks a binary LAN protocol over UDP unicast, not text-over-TCP like
// SOAP/HTTP. So instead of a rendered request DTO the caller POSTs, these return
// the datagram *bytes* the caller sends over its own UDP socket, and take the
// reply bytes back to decode — the byte-in/byte-out shape of the BLE codec, one
// transport over. See `crate::protocol::lifx`.

/// The UDP port every LIFX device listens on. Exposed so the Dart client need
/// not hardcode it separately from the protocol module.
pub fn lifx_port() -> u16 {
    crate::protocol::lifx::PORT
}

/// The sequence byte a LIFX reply echoes, or `None` when the datagram is too
/// short to be a LIFX frame at all.
///
/// R-160: the Dart client used to read `data[23]` itself, which is the wire
/// layout stated twice — once here in `lifx::parse_header` and once as a
/// magic number in a socket callback. Correlating a reply to the request that
/// asked for it is the one thing that keeps two bulbs' answers apart, so the
/// offset being right matters and it should be stated once.
pub fn lifx_reply_sequence(datagram: Vec<u8>) -> Option<u8> {
    crate::protocol::lifx::parse_header(&datagram)
        .ok()
        .map(|header| header.sequence)
}

/// Render one LIFX control action into the datagram bytes to send.
///
/// `action` is a `command_name` from [`network_entities_for_device`] on a LIFX
/// spec (`turn_on`, `set_color`, `set_zone_color`, …); `params` carries the
/// UI-owned values (`red`/`green`/`blue`/`brightness` on 0..=255, `kelvin` on
/// 1500..=9000, `zone` a zone index). `target_mac` is `d0:73:d5:…` or empty for
/// a device not yet identified (the all-zero target unicast firmware accepts).
/// `sequence` is the caller's counter, echoed in any reply for correlation.
pub fn render_lifx_command(
    action: String,
    params: HashMap<String, f64>,
    target_mac: String,
    sequence: u8,
) -> anyhow::Result<Vec<u8>> {
    let target = crate::protocol::lifx::parse_mac(&target_mac);
    Ok(crate::protocol::lifx::render_command(
        &action, &params, target, sequence,
    )?)
}

/// The tagged-broadcast `GetService` datagram — the discovery probe every LIFX
/// device answers with a `StateService`.
pub fn build_lifx_discovery_probe(sequence: u8) -> Vec<u8> {
    crate::protocol::lifx::get_service(sequence)
}

/// The `LightGet` datagram that asks a device for its current colour and power.
pub fn build_lifx_state_request(target_mac: String, sequence: u8) -> Vec<u8> {
    crate::protocol::lifx::get_color(crate::protocol::lifx::parse_mac(&target_mac), sequence)
}

/// The `GetColorZones` datagram asking for the colours of zones `start..=end`.
pub fn build_lifx_zones_request(target_mac: String, start: u8, end: u8, sequence: u8) -> Vec<u8> {
    crate::protocol::lifx::get_color_zones(
        crate::protocol::lifx::parse_mac(&target_mac),
        start,
        end,
        sequence,
    )
}

/// A decoded `StateService` reply: which device answered (MAC), on which
/// service (1 = UDP) and port. The IP is the datagram's source address, which
/// the socket already knows.
#[derive(Debug, Clone)]
pub struct LifxServiceDto {
    pub mac: String,
    pub service: u8,
    pub port: u32,
}

/// A decoded light `State` reply, in the units the UI works in: RGB and
/// brightness on 0..=255 for the colour swatch and slider, plus the raw HSBK
/// channels and the device's label.
#[derive(Debug, Clone)]
pub struct LifxStateDto {
    pub power_on: bool,
    pub red: u8,
    pub green: u8,
    pub blue: u8,
    pub brightness: u8,
    pub hue: u16,
    pub saturation: u16,
    pub kelvin: u16,
    pub label: String,
}

/// One zone's colour, RGB + brightness on 0..=255.
#[derive(Debug, Clone)]
pub struct LifxZoneColorDto {
    pub red: u8,
    pub green: u8,
    pub blue: u8,
    pub brightness: u8,
}

/// A decoded multizone reply: the strip's total zone count, the index this
/// batch starts at, and the colours it carries.
#[derive(Debug, Clone)]
pub struct LifxZonesDto {
    pub zones_count: u8,
    pub zone_index: u8,
    pub colors: Vec<LifxZoneColorDto>,
}

/// Format a 6-byte MAC as the `d0:73:d5:aa:bb:cc` string the UI and discovery
/// key on.
fn format_mac(mac: [u8; 6]) -> String {
    crate::codec::types::bytes_to_hex(&mac, ":")
}

fn brightness_to_byte(brightness: u16) -> u8 {
    (f64::from(brightness) / f64::from(u16::MAX) * 255.0).round() as u8
}

/// Decode a `StateService` datagram (the discovery reply).
pub fn parse_lifx_state_service(bytes: Vec<u8>) -> anyhow::Result<LifxServiceDto> {
    let s = crate::protocol::lifx::parse_state_service(&bytes)?;
    Ok(LifxServiceDto {
        mac: format_mac(s.mac),
        service: s.service,
        port: s.port,
    })
}

/// Decode a light `State` (107) datagram into a UI-facing reading.
pub fn decode_lifx_state(bytes: Vec<u8>) -> anyhow::Result<LifxStateDto> {
    let s = crate::protocol::lifx::parse_state(&bytes)?;
    let (red, green, blue) = crate::protocol::lifx::hsbk_to_rgb(&s.color);
    Ok(LifxStateDto {
        power_on: s.power_on,
        red,
        green,
        blue,
        brightness: brightness_to_byte(s.color.brightness),
        hue: s.color.hue,
        saturation: s.color.saturation,
        kelvin: s.color.kelvin,
        label: s.label,
    })
}

/// Decode a `StateMultiZone` (506) or `StateZone` (503) datagram into per-zone
/// colours. Routed by the datagram's own message type.
pub fn decode_lifx_zones(bytes: Vec<u8>) -> anyhow::Result<LifxZonesDto> {
    use crate::protocol::lifx::{decode_reply, Reply};
    let mz = match decode_reply(&bytes)? {
        Reply::Zones(mz) => mz,
        other => anyhow::bail!("expected a zone reply, got {other:?}"),
    };
    Ok(LifxZonesDto {
        zones_count: mz.zones_count,
        zone_index: mz.zone_index,
        colors: mz
            .colors
            .iter()
            .map(|c| {
                let (red, green, blue) = crate::protocol::lifx::hsbk_to_rgb(c);
                LifxZoneColorDto {
                    red,
                    green,
                    blue,
                    brightness: brightness_to_byte(c.brightness),
                }
            })
            .collect(),
    })
}

// ── LIFX SoftAP provisioning ─────────────────────────────────────────────────
// The legacy access-point family that onboards an unprovisioned strip onto WiFi,
// spoken over the device's own setup AP. The exchange is unauthenticated and the
// passphrase is plaintext (the setup AP is the only transport protection), so the
// caller must send it once and never persist it. Unverified against hardware and
// legacy-firmware only — Matter-era units onboard over BLE and ignore these.

/// One network an unprovisioned device reported it can see (a `StateAccessPoint`
/// reply), for the user to pick from.
#[derive(Debug, Clone)]
pub struct LifxAccessPointDto {
    pub ssid: String,
    /// The `SECURITY_PROTOCOL` byte (1 OPEN, 3 WPA-TKIP, 5 WPA2-AES, …), passed
    /// straight back in the `SetAccessPoint` for the chosen network.
    pub security: u8,
    /// Whether this is an open network (no passphrase) — resolved from
    /// [security] here so the caller never re-spells the OPEN value.
    pub is_open: bool,
    /// Signal strength as the device reported it (higher is stronger).
    pub strength: i32,
    pub channel: u16,
}

/// The default `SECURITY_PROTOCOL` (WPA2-AES) to try for a manually-typed SSID
/// that never appeared in a scan.
pub fn lifx_default_security() -> u8 {
    crate::protocol::lifx::SECURITY_WPA2_AES
}

/// The `GetAccessPoints` datagram that asks an unprovisioned device to scan.
pub fn build_lifx_get_access_points(sequence: u8) -> Vec<u8> {
    crate::protocol::lifx::get_access_points(sequence)
}

/// The `SetAccessPoint` datagram handing the device its home-network
/// credentials. `password` is sent in plaintext (the legacy exchange has no
/// credential encryption) — do not persist it.
pub fn render_lifx_set_access_point(
    ssid: String,
    password: String,
    security: u8,
    sequence: u8,
) -> Vec<u8> {
    crate::protocol::lifx::set_access_point(&ssid, &password, security, sequence)
}

/// Decode a `StateAccessPoint` (0x132) scan-result datagram.
pub fn decode_lifx_access_point(bytes: Vec<u8>) -> anyhow::Result<LifxAccessPointDto> {
    let ap = crate::protocol::lifx::parse_state_access_point(&bytes)?;
    Ok(LifxAccessPointDto {
        ssid: ap.ssid,
        security: ap.security,
        is_open: crate::protocol::lifx::is_open(ap.security),
        strength: i32::from(ap.strength),
        channel: ap.channel,
    })
}

/// The axes on which one spec identity matched one observation. Every field is
/// empty/false when nothing matched at all.
///
/// `frb(ignore)` because this is internal bookkeeping between the two public
/// matchers: without it flutter_rust_bridge sees a struct in an `api` module
/// and generates Dart bindings that reach for its private fields.
#[frb(ignore)]
#[derive(Default)]
struct MatchAxes {
    by_name_prefix: bool,
    /// Strong tier: a vendor-allocated identifier the device volunteered.
    /// Only UUIDs [`is_sig_assigned_service`] rejects land here.
    service_uuids: Vec<String>,
    /// The BLE counterpart of [`shared_service_types`](Self::shared_service_types):
    /// services the Bluetooth SIG defined for everyone, which say what a device
    /// can do and never who made it. Reported, never promoting.
    shared_service_uuids: Vec<String>,
    /// GAP, GATT, Device Information and Battery: SIG services nearly every
    /// peripheral exposes once connected, whatever it is
    /// ([`crate::protocol::profiles::INFRASTRUCTURE_SERVICE_UUIDS`]). Reported
    /// beside the shared ones and, unlike them, never admitting: a spec that
    /// lists 0x180F (HYDRAO once did) otherwise claimed every connected device
    /// with a battery service.
    infrastructure_service_uuids: Vec<String>,
    /// Strong tier, network side: mDNS service types and SSDP search targets
    /// that identify a vendor. Only ones [`is_shared_service_type`] rejects
    /// land here.
    service_types: Vec<String>,
    /// The network counterpart of a low-confidence OUI: identifiers a whole
    /// category of hardware answers to, like `upnp:rootdevice` or `_hap._tcp`.
    /// Reported so the caller can say what matched, but never promoting.
    shared_service_types: Vec<String>,
    /// Whether any of those shared types was one this spec NARROWED — declared
    /// TXT conditions for, and had them hold.
    ///
    /// This is what decides whether a shared type is evidence at all, and it
    /// is the same rule the absent port axis below states: an identifier a
    /// whole category volunteers ranks a device, it does not name one. A spec
    /// saying "`_http._tcp` where the TXT records look like THIS" has named
    /// one; a spec saying "`_http._tcp`" has named every web server on the
    /// link. Before this, twenty-six specs claimed `_http._tcp` on the
    /// strength of a discovery method mentioning it, and a bare web server
    /// came back as twenty-one Possible smart devices.
    narrowed_shared: bool,
    /// Whether this spec matched a shared type it is the declared
    /// `platform_fallback` for, and no OTHER spec narrowed that type for this
    /// device. Unlike `narrowed_shared` this admits WITHOUT a TXT narrowing —
    /// it is how a deliberate catch-all (an `identify_only` generic printer on
    /// `_ipp._tcp`, say) recognises a device that has no product spec of its
    /// own, while still standing aside for any product that DID narrow the type.
    /// A weaker signal than a narrowed match (it names the platform, not the
    /// product), so it promotes only to Likely.
    platform_fallback_match: bool,
    /// Whether a shared SSDP search target matched on a host whose hardware
    /// address is in a block this spec declared at `medium` or better.
    ///
    /// The SSDP counterpart of [`narrowed_shared`](Self::narrowed_shared) for
    /// the transport that has no TXT records to narrow by. It admits — this
    /// is how a Hue bridge or a Denon receiver that answers only the generic
    /// UPnP announcements is found at all — but, like the catch-all above, it
    /// names a maker's device class rather than proving a product, so by
    /// itself it promotes only to Likely.
    oui_narrowed_shared: bool,
    /// Strong tier: a manufacturer-data payload whose leading bytes are the
    /// shape the spec declared under that company id. Proof-shaped for the
    /// same reason a vendor UUID is — the spec named a payload and it held —
    /// and the only thing that lets a platform id below count for anything.
    manufacturer_prefixes: Vec<ManufacturerPrefixDto>,
    /// Breaks ties; neither admits nor promotes, so `is_empty`, `agreeing` and
    /// `confidence` leave it out.
    service_data: ServiceDataEvidence,
    /// Likely tier.
    company_ids: Vec<u16>,
    /// The manufacturer-data counterpart of
    /// [`shared_service_uuids`](Self::shared_service_uuids): ids
    /// [`is_platform_company_id`] names, which a whole platform's hardware
    /// advertises under. Reported, never admitting, never promoting.
    shared_company_ids: Vec<u16>,
    /// Identifies a vendor, not a product — except where the spec says
    /// otherwise. Worth what its [`MacPrefixConfidence`] says it is.
    mac_prefix: Option<MacPrefixDto>,
    // There is deliberately no port axis. A matched `default_port` used to sit
    // here and count towards `is_empty`, which made it *admitting*: the two
    // specs whose only network signal is a port claimed every host answering on
    // it, so any router admin page or NAS on the link came back "Possibly
    // Rachio". A port is not a weak identifier, it is not an identifier —
    // nothing about port 80 distinguishes one listener from the next. The
    // declaration still gates a spec into the network path (see
    // [`match_network_axes`]) so its name prefix gets a hearing; it just cannot
    // be the evidence itself.
}

impl MatchAxes {
    fn is_empty(&self) -> bool {
        !self.by_name_prefix
            && self.service_uuids.is_empty()
            && self.shared_service_uuids.is_empty()
            // `infrastructure_service_uuids` is deliberately absent: GAP,
            // GATT, Device Information and Battery are on every table.
            && self.service_types.is_empty()
            // A shared type counts only where the spec earned it. See
            // [`Self::narrowed_shared`].
            && !self.narrowed_shared
            // ...or where the spec is the deliberate catch-all for it and no
            // product claimed it more specifically. See [`platform_fallback_match`].
            && !self.platform_fallback_match
            // ...or where the maker's own address block stood behind a
            // generic SSDP announcement. See [`Self::oui_narrowed_shared`].
            && !self.oui_narrowed_shared
            && self.manufacturer_prefixes.is_empty()
            // `shared_company_ids` is deliberately absent, as
            // `shared_service_uuids` is: a platform id admits nothing.
            && self.company_ids.is_empty()
            && self.mac_prefix.is_none()
    }

    /// Every network identifier that matched, shared ones last. What the UI
    /// reports; the confidence rule reads the two lists separately.
    fn all_service_types(&self) -> Vec<String> {
        let mut all = self.service_types.clone();
        all.extend(self.shared_service_types.iter().cloned());
        all
    }

    /// The same, for BLE service UUIDs. A user asking why a device was flagged
    /// wants to see every UUID that matched, including the standard ones — it
    /// is only the confidence verdict that has to tell them apart.
    fn all_service_uuids(&self) -> Vec<String> {
        let mut all = self.service_uuids.clone();
        all.extend(self.shared_service_uuids.iter().cloned());
        all.extend(self.infrastructure_service_uuids.iter().cloned());
        all
    }

    /// The same, for company ids: the diagnostics keep showing a matched
    /// platform id, it just no longer counts.
    fn all_company_ids(&self) -> Vec<u16> {
        let mut all = self.company_ids.clone();
        all.extend(self.shared_company_ids.iter().copied());
        all
    }

    /// How much the matched OUI is worth, or `Low` when none matched. `Low` is
    /// also what an unannotated prefix is worth, so the two are deliberately
    /// indistinguishable here: neither one may promote a match on its own.
    fn mac_prefix_confidence(&self) -> MacPrefixConfidence {
        self.mac_prefix
            .as_ref()
            .map(|p| p.confidence)
            .unwrap_or_default()
    }

    /// How many distinct axes agreed. Used to promote a pile of weak signals:
    /// a name prefix on its own is ordinary, a name prefix on a device whose
    /// OUI also belongs to that vendor is not.
    ///
    /// Three axes deliberately do not count, because each can match by
    /// coincidence rather than by design, and letting one be half of an
    /// "everything agrees" verdict is exactly how a scanner ends up confidently
    /// naming the wrong product:
    ///
    /// - a low-confidence OUI (a block IEEE subdivided among fifteen companies,
    ///   or a radio module vendor's block carried by every product using the
    ///   chip);
    /// - a SIG-assigned service UUID (0x180F Battery, 0x181A Environmental
    ///   Sensing — services the specification defines for everyone, so matching
    ///   one says what the device does and nothing about who built it);
    /// - a shared service type or search target (`upnp:rootdevice` is answered
    ///   by every router, printer and NAS on the link);
    /// - a platform company id (0x004C is in every advertisement every Apple
    ///   device sends, so "the name matched AND the company id matched" is
    ///   the name matching on an iPhone).
    ///
    /// A default port does not appear at all — not because it cannot promote,
    /// but because it is not an axis; see the note on [`MatchAxes`].
    fn agreeing(&self) -> usize {
        usize::from(self.by_name_prefix)
            + usize::from(!self.service_uuids.is_empty())
            + usize::from(!self.manufacturer_prefixes.is_empty())
            + usize::from(!self.service_types.is_empty())
            // A shared type the spec EARNED by narrowing it counts, and counts
            // here rather than in `service_types` so the two stay
            // distinguishable. It was wired into `is_empty` — enough to admit
            // the match — and into neither of the ranking questions, so
            // ESPHome narrowed by `config_hash` and a Chromecast narrowed by
            // `id` (the two cases the narrowing was written for) admitted at
            // Possible and were then too weak to name the product. The device
            // stayed "Unknown" on evidence the code had deliberately
            // collected.
            + usize::from(self.narrowed_shared)
            + usize::from(!self.company_ids.is_empty())
            + usize::from(self.mac_prefix_confidence() >= MacPrefixConfidence::Medium)
    }

    /// Drop the advertised-UUID evidence, all three kinds of it.
    fn forget_service_uuids(&mut self) {
        self.service_uuids.clear();
        self.shared_service_uuids.clear();
        self.infrastructure_service_uuids.clear();
    }

    /// Hold a scanned device to `require_name_and_service`: a name or a UUID
    /// without the other is no evidence. The remaining axes stand.
    fn require_name_and_service(&mut self) {
        let served = !self.all_service_uuids().is_empty();
        if !(self.by_name_prefix && served) {
            self.by_name_prefix = false;
            self.forget_service_uuids();
        }
    }

    /// The individual pieces of evidence [`agreeing`](Self::agreeing) counts,
    /// one key each, for [`ScanMatch::promotion_evidence`].
    ///
    /// Exactly the classes `agreeing` admits, item by item rather than axis
    /// by axis -- keep the two in step. Everything `agreeing` leaves out is
    /// left out here for the same reason: a low-confidence OUI, a SIG service
    /// UUID, a platform company id and a shared service type are reported in
    /// the `matched_*` lists and never count, so a caller comparing two
    /// matches' evidence must not count them either. Before this existed the
    /// app compared the diagnostic lists, and a Govee H5075's shared Telink
    /// block (A4:C1:38, declared `low`) made its spec "better evidenced" than
    /// the RGBIC light's, which it honestly ties with.
    fn promotion_evidence(&self) -> Vec<String> {
        let mut keys = Vec::new();
        if self.by_name_prefix {
            keys.push("name".to_string());
        }
        keys.extend(
            self.service_uuids
                .iter()
                .map(|u| format!("service:{}", normalize_uuid(u))),
        );
        keys.extend(self.manufacturer_prefixes.iter().map(|p| {
            let hex: String = p.prefix.iter().map(|b| format!("{b:02x}")).collect();
            format!("data:{:04x}:{hex}", p.company_id)
        }));
        keys.extend(
            self.service_types
                .iter()
                .map(|t| format!("type:{}", t.to_ascii_lowercase())),
        );
        if self.narrowed_shared {
            keys.push("narrowed-shared-type".to_string());
        }
        keys.extend(
            self.company_ids
                .iter()
                .map(|id| format!("company:{id:04x}")),
        );
        if self.mac_prefix_confidence() >= MacPrefixConfidence::Medium {
            if let Some(mac) = &self.mac_prefix {
                keys.push(format!("mac:{}", mac.prefix.to_ascii_lowercase()));
            }
        }
        keys
    }

    fn confidence(&self) -> MatchConfidence {
        // Both lists here are only the vendor-specific half. A match on
        // `_hue._tcp` is proof-shaped, a match on `upnp:rootdevice` is not, and
        // before that split every UPnP root device on the link was reported as
        // a Strong "Philips Hue Bridge". A SIG-assigned UUID is the same thing
        // one axis over: 0x181A is the Environmental Sensing service every
        // thermometer on the market exposes, and matching it was reporting each
        // of them as a Strong "Xiaomi LYWSD03MMC".
        if !self.service_uuids.is_empty()
            // A declared payload shape that held is the manufacturer-data
            // form of a vendor UUID. It is also the ONLY route by which a
            // platform company id promotes: through the prefix, never through
            // the id, which `shared_company_ids` keeps out of every branch
            // below.
            || !self.manufacturer_prefixes.is_empty()
            || !self.service_types.is_empty()
            // A narrowed shared type is proof-shaped for the same reason a
            // vendor type is: the spec named conditions, and they held. An
            // ESPHome node publishing the declared `config_hash` really is
            // that board — which is the whole point of letting a spec narrow.
            || self.narrowed_shared
            || self.agreeing() >= 2
        {
            MatchConfidence::Strong
        } else if self.by_name_prefix
            || !self.company_ids.is_empty()
            // A block a spec author checked and found to be this device family's
            // and effectively nothing else's is evidence in its own right —
            // the same standing as a local name, which users can rename anyway.
            || self.mac_prefix_confidence() >= MacPrefixConfidence::High
            // The catch-all recognised the platform (a printer, an ESPHome
            // node): enough to name the class and hand off, not enough to claim
            // a specific product — Likely, never Strong.
            || self.platform_fallback_match
            // A generic UPnP announcement from the maker's own address
            // block: the maker and the device class, not the model.
            || self.oui_narrowed_shared
        {
            MatchConfidence::Likely
        } else {
            MatchConfidence::Possible
        }
    }
}

/// Reduce a MAC address to its bare lowercase hex digits, or `None` when the
/// string is not one.
///
/// The length check is what keeps Apple platforms out: CoreBluetooth reports a
/// per-host UUID in place of the address, and a UUID's hex digits strip to 32
/// rather than 12. Without it, every iOS device would be compared against the
/// OUI list as though its address meant something.
fn normalize_mac(raw: &str) -> Option<String> {
    strip_hex(raw).filter(|hex| hex.len() == 12)
}

/// The node field of a UPnP device UUID as twelve lowercase hex digits: the
/// last group of `uuid:xxxxxxxx-xxxx-xxxx-xxxx-NNNNNNNNNNNN`, with or
/// without the `uuid:` scheme and anything after a `::` (a USN carries the
/// search target there). `None` for anything that is not UUID-shaped — some
/// stacks announce `uuid:Upnp-BasicDevice-1_0-…`, which has no node.
fn udn_node(raw: &str) -> Option<String> {
    let uuid = raw.trim();
    let uuid = uuid.split("::").next().unwrap_or(uuid);
    let uuid = uuid
        .get(..5)
        .filter(|scheme| scheme.eq_ignore_ascii_case("uuid:"))
        .map_or(uuid, |_| &uuid[5..]);
    let groups: Vec<&str> = uuid.split('-').collect();
    let shape = [8usize, 4, 4, 4, 12];
    if groups.len() != shape.len()
        || groups
            .iter()
            .zip(shape)
            .any(|(g, len)| g.len() != len || !g.bytes().all(|b| b.is_ascii_hexdigit()))
    {
        return None;
    }
    Some(groups[4].to_ascii_lowercase())
}

/// Reduce a spec's MAC prefix to bare lowercase hex digits, or `None` when it
/// is not a usable 3-to-5-octet OUI. Deliberately stricter than "any hex":
/// a one-octet prefix would match a sixteenth of all hardware.
fn normalize_mac_prefix(raw: &str) -> Option<String> {
    strip_hex(raw).filter(|hex| (6..=10).contains(&hex.len()))
}

/// Drop `:`/`-` separators and lowercase, or `None` when what remains is not
/// pure hex. The shared step of both MAC normalizers; the length rule is what
/// distinguishes an address from a prefix, so it stays at each call site.
fn strip_hex(raw: &str) -> Option<String> {
    let hex: String = raw
        .chars()
        .filter(|c| *c != ':' && *c != '-')
        .map(|c| c.to_ascii_lowercase())
        .collect();
    hex.chars().all(|c| c.is_ascii_hexdigit()).then_some(hex)
}

/// One `discovery.methods[].ble.local_name` matcher, flattened for the FFI.
///
/// The schema's four comparisons against an advertised BLE local name, of
/// which only `prefix` and `exact` had code behind them before — the rest
/// lived in the catalogue as documentation, which is how a renamed HC-05
/// skimmer walked past the malicious-device warning its spec declares.
#[derive(Debug, Clone)]
pub struct NameMatchDto {
    /// `prefix` | `exact` | `contains` | `regex`. Carried verbatim: a value
    /// this build does not know never matches, rather than falling back to a
    /// looser comparison than the spec asked for.
    pub kind: String,
    pub value: String,
}

/// One condition on a device's mDNS TXT records, flattened for the FFI.
#[derive(Debug, Clone)]
pub struct TxtMatchDto {
    pub key: String,
    /// `exact` | `prefix` | `contains` | `regex` | `present` | `absent`.
    pub kind: String,
    /// Absent for `present`/`absent`, which test the key itself.
    pub value: Option<String>,
}

/// One AND-group of TXT conditions, and the mDNS service types it narrows. A
/// spec is satisfied for a type when ANY group governing that type holds; a
/// struct rather than a bare `Vec<Vec<_>>` because the FFI has no nesting.
#[derive(Debug, Clone)]
pub struct TxtMatchGroupDto {
    /// The service types these conditions govern, as `normalize_service_type`
    /// stems.
    ///
    /// Narrowing is PER SERVICE TYPE and pooling it is a real bug, not a
    /// simplification: esphome-device conditions `_http._tcp` on a
    /// `config_hash` record while claiming `_esphomelib._tcp` outright, so a
    /// pooled group would apply the web server's condition to the native API's
    /// service and drop every ESPHome node that publishes `config_hash` on the
    /// other one. Denon is the same shape three ways over — a `deviceid` OUI
    /// on `_airplay._tcp`, an `am` model prefix on `_raop._tcp`, a `cpath` on
    /// `_spotify-connect._tcp`.
    ///
    /// Empty means the group governs nothing, which only happens on a spec
    /// that declares no service types at all — there is nothing for it to
    /// narrow either way.
    pub service_types: Vec<String>,
    pub conditions: Vec<TxtMatchDto>,
}

/// Compiled regexes, keyed by pattern.
///
/// Matching runs per newly-seen device across the whole catalogue, so the
/// dozen-odd regex specs would otherwise recompile on every scan tick. A
/// pattern that fails to compile caches its failure too: a malformed spec
/// must not be retried 137 times a second, and it must never match.
fn regex_for(pattern: &str) -> Option<std::sync::Arc<fancy_regex::Regex>> {
    use std::collections::HashMap;
    use std::sync::{Arc, Mutex, OnceLock};
    static CACHE: OnceLock<Mutex<HashMap<String, Option<Arc<fancy_regex::Regex>>>>> =
        OnceLock::new();
    /// Remote spec packs can feed a stream of never-repeating patterns, so
    /// the map is bounded the way the spec cache is — one arbitrary entry
    /// evicted per insert at the bound — tiny against hostility, generous
    /// for a catalogue's worth of matchers.
    /// The catalogue alone has over 64.
    const CACHE_MAX_ENTRIES: usize = 256;
    let cache = CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    // Poisoning is taken back, not swallowed: `.ok()?` here meant one panic
    // anywhere while the lock was held silently disabled EVERY regex matcher
    // for the life of the process — and a matcher that exists to EXCLUDE
    // devices then excluded nothing. The map is plain data; the same rule
    // dispatch.rs applies to its cache.
    let mut cache = match cache.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };
    if cache.len() >= CACHE_MAX_ENTRIES && !cache.contains_key(pattern) {
        // Evict ONE entry, never the whole map — dispatch.rs's cache learned
        // that a working set one past the bound turns clear-on-full into a
        // 0% hit rate that recompiles the whole catalogue every scan tick.
        // One policy for both caches, so neither comment lies about the
        // other again.
        if let Some(evict) = cache.keys().next().cloned() {
            cache.remove(&evict);
        }
    }
    cache
        .entry(pattern.to_string())
        .or_insert_with(|| crate::spec::matcher_regex::compile(pattern).map(Arc::new))
        .clone()
}

/// Apply one string comparison from the schema's matcher vocabulary.
///
/// Case-insensitive for every kind but `regex`, matching [`name_has_prefix`]'s
/// reasoning: BLE local names and DNS labels are ASCII and vendors are not
/// consistent about casing. A regex is left exactly as the spec wrote it —
/// a pattern's own flags (`(?i)`) are the author's to set, and quietly
/// case-folding one would change what an anchored character class means.
///
/// An empty needle is treated as absent rather than as a wildcard, the same
/// rule an empty prefix gets: a matcher that claims every device is never
/// what the author meant.
pub(crate) fn value_matches(kind: &str, needle: &str, haystack: &str) -> bool {
    if needle.is_empty() {
        return false;
    }
    match kind {
        "prefix" => name_has_prefix(haystack, needle),
        "exact" => haystack.eq_ignore_ascii_case(needle),
        "contains" => haystack
            .to_ascii_lowercase()
            .contains(&needle.to_ascii_lowercase()),
        "regex" => regex_for(needle).is_some_and(|re| re.is_match(haystack).unwrap_or(false)),
        // A comparison this build does not implement matches nothing. The
        // spec asked for something specific; guessing a looser rule is how a
        // matcher that exists to EXCLUDE devices starts including them.
        _ => false,
    }
}

/// Whether every condition in one AND-group holds against a device's TXT
/// records. An empty group holds nothing — see [`value_matches`].
fn txt_group_holds(
    group: &TxtMatchGroupDto,
    txt: &std::collections::HashMap<String, String>,
) -> bool {
    !group.conditions.is_empty()
        && group.conditions.iter().all(|condition| {
            let observed = txt.get(&condition.key);
            match condition.kind.as_str() {
                "present" => observed.is_some(),
                "absent" => observed.is_none(),
                kind => observed.is_some_and(|value| {
                    condition
                        .value
                        .as_deref()
                        .is_some_and(|needle| value_matches(kind, needle, value))
                }),
            }
        })
}

/// The groups that narrow ONE service type — the ones whose `service_types`
/// name it.
///
/// The filter is the whole point: a spec's groups are not interchangeable.
/// esphome-device's `config_hash` condition is about `_http._tcp` alone, and
/// letting it speak for `_esphomelib._tcp` would drop every ESPHome node that
/// publishes that record on the native API's service instead — which, per the
/// spec's own notes, is every node that has an API at all.
fn groups_governing<'a>(
    groups: &'a [TxtMatchGroupDto],
    wanted: &'a str,
) -> impl Iterator<Item = &'a TxtMatchGroupDto> {
    groups
        .iter()
        .filter(move |group| group.service_types.iter().any(|t| t == wanted))
}

/// Whether this spec narrows `wanted` at all, rather than claiming it
/// outright. A spec is only a candidate to displace a catch-all when it does.
fn is_narrowed(groups: &[TxtMatchGroupDto], wanted: &str) -> bool {
    groups_governing(groups, wanted).next().is_some()
}

/// Whether the device's TXT records satisfy a spec's narrowing OF ONE SERVICE
/// TYPE — any group governing that type and holding is enough. A spec that
/// declares no group for it is unnarrowed there and claims it outright, which
/// is the historical behaviour.
fn txt_conditions_hold(
    groups: &[TxtMatchGroupDto],
    txt: &std::collections::HashMap<String, String>,
    wanted: &str,
) -> bool {
    let mut narrowed = false;
    for group in groups_governing(groups, wanted) {
        narrowed = true;
        if txt_group_holds(group, txt) {
            return true;
        }
    }
    !narrowed
}

fn service_data_evidence(
    declared: &[ServiceDataShapeDto],
    heard: &[ServiceDataRecordDto],
) -> ServiceDataEvidence {
    declared
        .iter()
        .filter_map(|shape| {
            let uuid = normalize_uuid(&shape.uuid);
            let record = heard.iter().find(|r| normalize_uuid(&r.uuid) == uuid)?;
            if shape.pattern.is_empty() {
                return Some(ServiceDataEvidence::Loose);
            }
            let fits = record.data.len() >= shape.pattern.len()
                && (shape.pattern.iter().zip(&shape.mask).zip(&record.data))
                    .all(|((want, mask), byte)| byte & mask == want & mask);
            fits.then_some(ServiceDataEvidence::Strict)
        })
        .max()
        .unwrap_or(ServiceDataEvidence::None)
}

/// Compare one spec identity against one observation. The single place the
/// matching rules live — both public matchers go through it, so the post-connect
/// path and the scan path can never disagree about what "matched" means.
/// `device_mac` is the device's address already through [`normalize_mac`],
/// computed once by the caller: this runs per identity, and re-normalizing the
/// same address ~70 times per scanned device is the kind of waste a scan tick
/// notices.
fn match_axes(
    identity: &SpecIdentityDto,
    device: &ScannedDeviceDto,
    device_mac: Option<&str>,
) -> MatchAxes {
    // Any prefix matching is a match: the list holds the names one family ships
    // under, not names a device must carry all of. `local_names` is the
    // whole-string variant — a bare factory-default name only, where a prefix
    // would also catch a configured one (an HC-05 skimmer vs a renamed hobby
    // module). Either kind of name match counts the same.
    let by_name_prefix = identity
        .local_name_prefixes
        .iter()
        .any(|prefix| name_has_prefix(&device.name, prefix))
        || identity
            .local_names
            .iter()
            .any(|name| name.eq_ignore_ascii_case(&device.name))
        // The discovery block's own matchers, for the comparisons those two
        // lists cannot express. Same axis, same weight: a name is a name
        // however the spec spelled the test.
        || identity
            .name_matchers
            .iter()
            .any(|m| value_matches(&m.kind, &m.value, &device.name));

    // Return the lowercased intersection. Matches the docstring's contract and
    // gives Dart callers a predictable casing. We only allocate the lowercased
    // copy when a spec UUID actually matches; the per-element compare uses
    // `eq_ignore_ascii_case`.
    // Split as they are collected, on the same principle as the network side's
    // shared search targets: a UUID the SIG allocated identifies a capability
    // that any vendor may implement, so it belongs in the report but not in the
    // promotion rule.
    let mut service_uuids: Vec<String> = Vec::new();
    let mut shared_service_uuids: Vec<String> = Vec::new();
    let mut infrastructure_service_uuids: Vec<String> = Vec::new();
    for spec_uuid in &identity.service_uuids {
        // Both sides normalised: a spec writes the 128-bit SIG-base form
        // ("0000fff0-0000-1000-8000-00805f9b34fb"), the scan path forwards
        // whatever the platform advertised, and the CONNECT path (Dart's
        // SpecMatchRequest.forServices) folds discovered UUIDs to the short
        // form ("fff0") before sending them. A raw case-insensitive compare
        // therefore never matched a base-form identification UUID after
        // connect, so any spec identified by service UUID alone fell back
        // to the raw GATT browser once connected.
        let spec_norm = normalize_uuid(spec_uuid);
        let matched = device
            .service_uuids
            .iter()
            .any(|adv| normalize_uuid(adv) == spec_norm);
        if !matched {
            continue;
        }
        let lowered = spec_uuid.to_ascii_lowercase();
        if crate::protocol::profiles::is_infrastructure_service(spec_uuid) {
            infrastructure_service_uuids.push(lowered);
        } else if is_sig_assigned_service(spec_uuid) {
            shared_service_uuids.push(lowered);
        } else {
            service_uuids.push(lowered);
        }
    }

    // Split as they are collected, like the UUIDs above: a company id a whole
    // platform advertises under says nothing about who made the device, so
    // it belongs in the report and nowhere near the verdict. Before the split
    // Nuki's declared 0x004C made every Apple device in the room a "Likely
    // Nuki Smart Lock".
    let mut company_ids: Vec<u16> = Vec::new();
    let mut shared_company_ids: Vec<u16> = Vec::new();
    for id in identity
        .company_ids
        .iter()
        .copied()
        .filter(|id| device.company_ids.contains(id))
    {
        if is_platform_company_id(id) {
            shared_company_ids.push(id);
        } else {
            company_ids.push(id);
        }
    }

    // A declared payload shape the device's record under that company id
    // starts with. Compared on the record's own company id rather than on
    // `device.company_ids`, so a caller that filled only the records still
    // gets the evidence — and one that filled only the ids gets none, which
    // is right: the ids are not the bytes.
    let manufacturer_prefixes: Vec<ManufacturerPrefixDto> = identity
        .manufacturer_data_prefixes
        .iter()
        .filter(|declared| {
            device.manufacturer_data.iter().any(|record| {
                record.company_id == declared.company_id
                    && record.data.starts_with(&declared.prefix)
            })
        })
        .cloned()
        .collect();

    let mac_prefix = best_mac_prefix(&identity.mac_prefixes, device_mac);

    MatchAxes {
        by_name_prefix,
        service_uuids,
        shared_service_uuids,
        infrastructure_service_uuids,
        manufacturer_prefixes,
        service_data: service_data_evidence(&identity.service_data, &device.service_data),
        company_ids,
        shared_company_ids,
        mac_prefix,
        ..MatchAxes::default()
    }
}

/// The Bluetooth SIG's GATT service registry, as vendored by the specs repo:
/// one `<short-uuid>\t<name>` line per assignment, sorted.
///
/// Compiled in rather than loaded, because this is consulted inside the match
/// loop and the answer can never depend on runtime state. Dart reads the same
/// file as an asset for its *naming* lookups; here only the key set matters.
const SIG_SERVICE_UUIDS: &str =
    include_str!("../../../vendor/protocol-specs/registries/bluetooth-service-uuids.tsv");

/// Whether `uuid` is a service the Bluetooth SIG defined, rather than one a
/// vendor allocated for its own product.
///
/// The BLE half of the rule [`is_shared_service_type`] states for the network.
/// A SIG service is a *capability*: 0x180F means the device reports a battery
/// level, 0x181A that it reports environmental readings, 0x1802 that it can be
/// told to beep. Every vendor implementing that capability advertises the same
/// UUID, so a spec declaring one is describing what its device does — useful to
/// report, worthless as proof of what it is. Left unsplit, three specs in the
/// catalogue turned it into a confident lie: any thermometer exposing 0x181A
/// was a Strong "Xiaomi LYWSD03MMC", any scale exposing 0x181D a Strong
/// "Xiaomi Mi Scale", any tag exposing 0x1802 a Strong "iTag BLE Key Finder".
///
/// Membership of the SIG registry is the test, not membership of the base UUID
/// range: 0xFFF0-0xFFFF sit in that range and are the unassigned values cheap
/// modules squat on, which are weak for a different reason (collision, not
/// standardisation) and are still the only identifier those devices have.
fn is_sig_assigned_service(uuid: &str) -> bool {
    let short = crate::protocol::profiles::normalize_uuid(uuid);
    // Only the 16-bit forms can be SIG assignments; anything else cannot
    // collide with a registry key, and skipping them keeps the scan short.
    if short.len() > 4 {
        return false;
    }
    let padded = format!("{:0>4}", short);
    SIG_SERVICE_UUIDS
        .lines()
        .any(|line| line.split('\t').next() == Some(padded.as_str()))
}

/// The best of a spec's `mac_prefixes` that `address` falls in.
///
/// Best-first rather than first-declared: a spec listing both a vetted block
/// and a shared one should be judged on the vetted one when the address is in
/// it, regardless of declaration order.
///
/// Shared by both matchers, because an OUI means the same thing over either
/// radio — it names the company that built the hardware. The network side had
/// no MAC axis at all, so twelve specs' `mac_prefixes` were spent on BLE and
/// ignored on Wi-Fi, where for several of them it is the only identifier that
/// does not move.
fn best_mac_prefix(prefixes: &[MacPrefixDto], address: Option<&str>) -> Option<MacPrefixDto> {
    let address = address?;
    prefixes
        .iter()
        .filter(|entry| {
            normalize_mac_prefix(&entry.prefix)
                .is_some_and(|normalized| address.starts_with(&normalized))
        })
        // `min_by_key` on the reversed key rather than `max_by_key`: both pick
        // the best, but only this one keeps the first of several equally-good
        // prefixes, so declaration order still breaks ties deterministically.
        .min_by_key(|entry| std::cmp::Reverse(entry.confidence))
        .cloned()
}

/// Compare one spec identity against one device seen on the local network.
///
/// Deliberately the same [`MatchAxes`] and therefore the same confidence rule
/// as the BLE path: an mDNS service type or an SSDP search target is a
/// vendor-specific identifier the device volunteered, which is the network
/// equivalent of a vendor service UUID. A declared `default_port` gates a spec
/// into this path but never becomes evidence within it -- port 80 tells you
/// nothing about who is listening on it.
/// `device_types` is `device.service_types` already through
/// [`normalize_service_type`], computed once by the caller for the same reason
/// [`match_axes`] takes the MAC pre-normalized: this runs per identity.
fn match_network_axes(
    identity: &SpecIdentityDto,
    device: &NetworkDeviceDto,
    device_types: &[String],
    narrowed_types: &[String],
) -> MatchAxes {
    // A spec that declares nothing about the network cannot match a host on it.
    // Without this, any BLE spec whose local_name_prefix happened to prefix an
    // mDNS instance name would surface on the Wi-Fi tab -- the network analogue
    // of treating an empty prefix as a wildcard. The name prefix is a
    // corroborating signal here, never an admitting one.
    let declares_mdns = identity.mdns_service_types.iter().any(|t| !t.is_empty());
    if !declares_mdns
        && identity.ssdp_search_targets.is_empty()
        && identity.lan_protocols.is_empty()
        && identity.default_port.is_none()
    {
        return MatchAxes::default();
    }

    let mut service_types: Vec<String> = Vec::new();
    let mut shared_service_types: Vec<String> = Vec::new();
    let mut narrowed_shared = false;
    let mut platform_fallback_match = false;
    let mut shared_ssdp_target = false;
    // Sorted into the bucket its genericness earns: a vendor's own type proves
    // a lot, one a whole category answers to proves nothing on its own.
    //
    // `narrowed` is the third state, and it is what keeps a shared type from
    // being evidence all by itself. A spec that says "`_http._tcp`, and the
    // TXT records must look like THIS" has earned the type — an ESPHome node
    // publishing `config_hash` really is one. A spec that just says
    // "`_http._tcp`" has said nothing: every router admin page, NAS and
    // printer web UI on the link answers to it.
    let mut record = |declared: &str, normalized: &str, narrowed: bool| {
        if is_shared_service_type(normalized) {
            shared_service_types.push(declared.to_string());
            narrowed_shared |= narrowed;
        } else {
            service_types.push(declared.to_string());
        }
    };

    // Every type the spec names, not just the identification block's. A spec
    // can legitimately be found under several — a Denon answers to AirPlay,
    // RAOP and Spotify Connect — and each is judged on its own rules below.
    for declared in identity.mdns_service_types.iter().filter(|t| !t.is_empty()) {
        // Specs write `_hue._tcp.local.`, `_hue._tcp.local` and `_hue._tcp`
        // interchangeably, and so do devices. Compare on the trimmed stem so a
        // trailing-dot difference is not a missed device.
        let wanted = normalize_service_type(declared);
        // A service type can be a PLATFORM's rather than a product's:
        // `_esphomelib._tcp` is every ESPHome node ever flashed, `_http._tcp`
        // every web server on the link. Two rules keep one board's spec from
        // claiming all of them — the spec's TXT conditions FOR THIS TYPE must
        // hold, and a spec that is this type's catch-all stands aside for any
        // narrowed spec whose conditions did.
        let narrowed_ok = txt_conditions_hold(&identity.txt_match_groups, &device.txt, &wanted);
        let fallback_ok = !identity.platform_fallback_types.contains(&wanted)
            || !narrowed_types.contains(&wanted);
        if device_types.contains(&wanted) && narrowed_ok && fallback_ok {
            record(
                declared,
                &wanted,
                is_narrowed(&identity.txt_match_groups, &wanted),
            );
            // A catch-all that matched a shared type nobody narrowed more
            // specifically (fallback_ok held because narrowed_types lacks it):
            // this is what lets an identify_only generic recognise a device with
            // no product spec, while `fallback_ok` still made it stand aside
            // wherever a product DID narrow the type.
            if is_shared_service_type(&wanted) && identity.platform_fallback_types.contains(&wanted)
            {
                platform_fallback_match = true;
            }
        }
    }
    for target in &identity.ssdp_search_targets {
        if device
            .ssdp_targets
            .iter()
            .any(|t| t.eq_ignore_ascii_case(target))
        {
            // SSDP search targets carry no TXT narrowing, so a shared one
            // (`upnp:rootdevice`, a DLNA `MediaRenderer:1`) can only ever
            // corroborate. The narrowing a spec like hisense-vidaa describes
            // — a manufacturer or model line in the descriptor at LOCATION
            // — is prose this matcher does not execute, so such a spec
            // matches nothing until it names a vendor-specific axis.
            let normalized = normalize_service_type(target);
            shared_ssdp_target |= is_shared_service_type(&normalized);
            record(target, &normalized, false);
        }
    }

    // A vendor LAN protocol the device actually ANSWERED is a strong,
    // never-shared identifier — only a Kasa plug replies to the
    // tplink-smarthome probe — so it rides the same Strong tier a vendor
    // service type does, rather than needing its own axis.
    //
    // Unless the token is shared and the reply says whose it is: a spec that
    // narrows its token by `response_match` (see [`lan_protocol_groups`])
    // claims only a reply whose fields satisfy it, and a spec that is the
    // token's catch-all stands aside for any spec that did — the mDNS rule
    // above, applied to a token.
    for protocol in &identity.lan_protocols {
        let answered = device
            .answered_lan_protocols
            .iter()
            .any(|p| p.eq_ignore_ascii_case(protocol));
        let narrowed_ok = txt_conditions_hold(&identity.txt_match_groups, &device.txt, protocol);
        let fallback_ok = !identity.platform_fallback_types.contains(protocol)
            || !narrowed_types.contains(&protocol.to_ascii_lowercase());
        if answered && narrowed_ok && fallback_ok {
            service_types.push(protocol.clone());
        }
    }

    // The spec's local name prefixes do double duty here: on the network side a
    // device's instance name or hostname is what carries the vendor's branding
    // (`Lutron-083e013d.local`), the same way a BLE local name does.
    let by_name_prefix = identity.local_name_prefixes.iter().any(|prefix| {
        name_has_prefix(&device.name, prefix)
            || device
                .hostname
                .as_deref()
                .is_some_and(|h| name_has_prefix(h, prefix))
    });

    // The OUI, judged exactly as it is on the BLE side. It never admits on its
    // own — `is_empty` does not count it, and the confidence rule reads its
    // tier — so a spec whose only claim is "somebody at this company made it"
    // still needs a second signal, which is the same rule that keeps a shared
    // service type from naming a device.
    let mac_prefix = best_mac_prefix(
        &identity.mac_prefixes,
        device.mac.as_deref().and_then(normalize_mac).as_deref(),
    )
    // The UPnP UUID's node field, for a host that showed no address any
    // other way — every host, on iOS. Asked only against the prefixes this
    // spec declared; see [`NetworkDeviceDto::ssdp_udn`].
    .or_else(|| {
        best_mac_prefix(
            &identity.mac_prefixes,
            device.ssdp_udn.as_deref().and_then(udn_node).as_deref(),
        )
    });
    // A generic UPnP announcement plus the maker's own address block. Either
    // alone names nothing: `upnp:rootdevice` is every router on the link and
    // an OUI is everything a company ever built. Together they say "a UPnP
    // root device Philips made", which for the two specs that describe
    // themselves this way (a Hue bridge, a D&M receiver) is the device —
    // and for a random router is nothing, so it stays a generic row. A block
    // the spec itself rates `low` (a chip vendor's, a subdivided one) does
    // not count, the same bar [`MatchAxes::agreeing`] sets.
    let oui_narrowed_shared = shared_ssdp_target
        && mac_prefix
            .as_ref()
            .is_some_and(|p| p.confidence >= MacPrefixConfidence::Medium);

    let mut axes = MatchAxes {
        by_name_prefix,
        service_types,
        shared_service_types,
        narrowed_shared,
        platform_fallback_match,
        oui_narrowed_shared,
        mac_prefix,
        ..MatchAxes::default()
    };
    // On this side an OUI CORROBORATES and never admits. It names the company
    // that built the hardware, not the hardware — Signify builds bridges and
    // also lamps and also monitors — so a spec whose only agreement with a
    // host is "somebody at this company made it" has not identified anything.
    // The same rule as a shared service type, and the same one the absent port
    // axis states.
    //
    // BLE differs deliberately: there the address IS most of what a scan
    // result has, while a host on the network also volunteers a service type,
    // a hostname and TXT records, so there is something for the OUI to
    // corroborate.
    if axes.mac_prefix.is_some() {
        let taken = axes.mac_prefix.take();
        // Put it back only if something else already stood on its own.
        if !axes.is_empty() {
            axes.mac_prefix = taken;
        }
    }
    axes
}

/// Whether a network identifier is answered by a whole category of hardware
/// rather than by one vendor's product.
///
/// The network counterpart of [`MacPrefixConfidence::Low`], and it exists for
/// the same reason: an identifier that many unrelated devices volunteer ranks a
/// device, it does not name one. Without this, a spec declaring
/// `upnp:rootdevice` matched every router, printer and NAS on the link at the
/// top confidence tier, and the Wi-Fi tab badged them with that spec's product
/// name.
///
/// A fixed list rather than a spec-declared flag, deliberately: these are
/// published, standard identifiers whose generic-ness is a property of the
/// protocol and not of any one device, so it should not be restated (or
/// forgotten) per spec. Compared on the [`normalize_service_type`] stem, so
/// `_hap._tcp.local.` and `_hap._tcp` are the same entry.
fn is_shared_service_type(normalized: &str) -> bool {
    matches!(
        normalized,
        // UPnP boilerplate: the root-device and basic-device announcements
        // every SSDP responder sends, plus the wildcard search target.
        "upnp:rootdevice"
            | "ssdp:all"
            | "urn:schemas-upnp-org:device:basic:1"
            // The UPnP AV device classes. `MediaRenderer:1` is what every
            // DLNA renderer answers — Sonos, Samsung and LG sets, Kodi, an
            // Xbox, a Denon receiver — and `MediaServer:1` every DLNA
            // server, from a NAS to Plex. bose-soundtouch and hisense-vidaa
            // declare the renderer, squeezebox-slimproto the server, and the
            // scan's `ssdp:all` M-SEARCH collects exactly these STs, so
            // before this entry every renderer on the link came back a
            // Strong "Bose SoundTouch" tied with a Strong "Hisense VIDAA
            // TV". Lower-case because the caller compares the
            // `normalize_service_type` stem, which folds case.
            | "urn:schemas-upnp-org:device:mediarenderer:1"
            | "urn:schemas-upnp-org:device:mediaserver:1"
            // DIAL, the second-screen launch protocol. Every smart TV and
            // streaming stick answers it — Roku, Fire TV, Chromecast, Sony,
            // Vizio, Samsung, LG — so it says "a TV-shaped thing" and never
            // which one. sony-bravia declares the service form and
            // vizio-smartcast the device form, and before this entry a TCL
            // Roku came back a Strong Roku tied with a Strong Sony and a
            // Strong Vizio (badged "Supported device"), while a Chromecast,
            // which matches nothing else, came back a confident "Sony
            // Bravia". Both specs keep a vendor axis of their own
            // (ScalarWebAPI, `_viziocast._tcp`).
            | "urn:dial-multiscreen-org:service:dial:1"
            | "urn:dial-multiscreen-org:device:dial:1"
            // Whole-ecosystem DNS-SD types. HomeKit and AirPlay in particular
            // cover hundreds of unrelated products.
            | "_hap._tcp"
            | "_airplay._tcp"
            | "_raop._tcp"
            | "_companion-link._tcp"
            | "_googlecast._tcp"
            // NOT `_miio._udp`, though it is a whole vendor's ecosystem and
            // reads like one. Listing it here makes a Xiaomi device match
            // NOTHING, because the spec that claims it — "Xiaomi miIO /
            // MiHome Devices (transport)" — is a transport spec with no other
            // axis, and it is RIGHT about a host on port 54321: the device
            // does speak miIO. The real defect is one layer up, and it is a
            // spec one: yeelight-cube-lamp also claims the type unnarrowed, so
            // a vacuum comes back badged as a lamp. The fix is for the product
            // spec to narrow the type by TXT (its own identity_mapping already
            // reads `txt:model`) or to stop claiming it, leaving the platform
            // spec as the honest answer. Filed upstream rather than papered
            // over here, because trading a wrong name for no name is not an
            // improvement.
            // "It speaks HTTP" and "it is a printer" are categories, not
            // products.
            | "_http._tcp"
            | "_https._tcp"
            | "_ipp._tcp"
            | "_ipps._tcp"
            | "_printer._tcp"
            | "_pdl-datastream._tcp"
            | "_workstation._tcp"
            | "_device-info._tcp"
            | "_services._dns-sd._udp"
    )
}

/// Whether a Bluetooth SIG company identifier is one a whole platform's
/// hardware advertises under, rather than one vendor's product line.
///
/// The manufacturer-data counterpart of [`is_shared_service_type`]. The
/// registries' own verdict on a company id already applies to every one of
/// them — it says which company REGISTERED an identifier, not which built the
/// thing in front of you; treat it as a way to rank and label, never as proof,
/// and never as grounds for telling someone which product they are looking at
/// (`registries/SOURCES.md`, "What a company ID is worth"). These four are
/// where that caution stops being a caution and becomes a certainty, because
/// the id is on the air from hardware the spec's vendor never made:
///
/// - 0x004C Apple: iBeacon and Continuity, in every advertisement from every
///   iPhone, iPad, Mac, Watch and AirPods — and from every iBeacon of any
///   brand, since the iBeacon format is Apple's and rides its id. Nuki declares
///   it because a paired lock IS an iBeacon, and on the id alone every Apple
///   device in the room was badged "Likely Nuki Smart Lock".
/// - 0x0006 Microsoft: Swift Pair, from every Windows machine.
/// - 0x00E0 Google: Fast Pair and Nearby, from every Android phone.
/// - 0x0075 Samsung: every Galaxy phone, tablet and watch.
///
/// A spec declaring one of these is describing an advertisement FORMAT its
/// device borrows, and the evidence is the payload shape that format carries:
/// the discovery block's manufacturer-data prefix, matched into
/// [`MatchAxes::manufacturer_prefixes`]. The id itself is matched into
/// [`MatchAxes::shared_company_ids`], where it is reported and neither admits
/// nor promotes.
///
/// A fixed list, for the reason [`is_shared_service_type`] gives: the
/// generic-ness is a property of the platform, not of any one spec, so it
/// should not be restated (or forgotten) per spec.
fn is_platform_company_id(id: u16) -> bool {
    matches!(id, 0x004C | 0x0006 | 0x00E0 | 0x0075)
}

/// Find every spec matching a device we are already talking to, with the
/// reasons it matched.
///
/// This is the post-connect path: `advertised_service_uuids` is expected to
/// carry the GATT services actually discovered on the device, which is a far
/// richer list than anything an advertisement fits in. For ranking devices
/// during a scan, use [`match_scanned_device`] instead — it takes the weaker
/// pre-connect signals too, and does not need the whole catalogue pushed across
/// the FFI boundary.
///
/// Returns `vec![]` when nothing matches. A spec matches when:
/// - its `local_name_prefix` is a prefix of `device_name`, **or**
/// - any of its `service_uuids` (case-insensitive) appears in `advertised_service_uuids`.
///
/// Both axes are reported separately so the caller can decide how to rank.
pub fn match_device_to_spec(
    specs: Vec<DeviceSpecDto>,
    device_name: String,
    advertised_service_uuids: Vec<String>,
) -> Vec<MatchResult> {
    let device = ScannedDeviceDto {
        name: device_name,
        service_uuids: advertised_service_uuids,
        // None of these is observable on this path — it runs against a
        // connected device, where the advertisement is long gone.
        company_ids: Vec::new(),
        manufacturer_data: Vec::new(),
        mac_address: None,
        service_data: vec![],
    };
    specs
        .into_iter()
        .filter_map(|spec| {
            let hit = match_connected_device(&SpecIdentityDto::from(&spec), &device)?;
            Some(MatchResult {
                spec,
                matched_by_name_prefix: hit.matched_by_name_prefix,
                confidence: hit.confidence,
                matched_service_uuids: hit.matched_service_uuids,
            })
        })
        .collect()
}

/// One catalogue entry's match against a device we are already connected to:
/// which axes hit, with no spec attached. `None` when nothing matched.
///
/// The axes rule for the post-connect path, in one place, so
/// [`match_device_to_spec`] (which ships whole specs both ways) and
/// [`super::spec_handle::CatalogueHandle::match_device`] (which ships two
/// strings and gets indices back) cannot drift apart.
#[frb(ignore)]
pub(crate) fn match_connected_device(
    identity: &SpecIdentityDto,
    device: &ScannedDeviceDto,
) -> Option<ConnectedMatch> {
    let mut axes = match_axes(identity, device, None);
    // A shared UUID still needs the name here. The name does not need the
    // UUID: an advertised one is often missing from the GATT table (iLEDColor's
    // af30), and the Dart side already drops a name whose declared services are
    // not on the device (`isContradictedNameOnlyMatch`).
    if identity.require_name_and_service && !axes.by_name_prefix {
        axes.forget_service_uuids();
    }
    // The VENDOR UUIDs only, not `all_service_uuids`. The post-connect ranker
    // (`rankSpecMatches` in Dart) reads a non-empty list as UUID evidence,
    // which outranks a name. With the SIG-assigned half included, any device
    // whose GATT table carries Immediate Alert (0x1802) had the iTag spec
    // picked over its own name-matched spec, and every FTMS treadmill raised a
    // Kingsmith-vs-Urevo chooser on 0x1826 alone. A shared UUID still admits
    // the match, at `Possible`, and the Dart side then weighs it by that
    // confidence and checks it against the spec's GATT services like any
    // other match with no vendor UUID behind it.
    let matched_service_uuids = axes.service_uuids.clone();
    (!axes.is_empty()).then(|| ConnectedMatch {
        matched_by_name_prefix: axes.by_name_prefix,
        confidence: axes.confidence(),
        matched_service_uuids,
    })
}

/// What [`match_connected_device`] found. Not an FFI type: the two callers
/// project it into their own result shape.
#[frb(ignore)]
pub(crate) struct ConnectedMatch {
    pub matched_by_name_prefix: bool,
    pub confidence: MatchConfidence,
    pub matched_service_uuids: Vec<String>,
}

/// Rank the catalogue against a single device found on the local network, best
/// match first.
///
/// The Wi-Fi counterpart of [`match_scanned_device`], sharing its confidence
/// rule so a "Likely supported" badge means the same thing on both tabs.
/// Returns `vec![]` when nothing matches.
///
/// The catalogue handle's [`super::spec_handle::CatalogueHandle::match_network`]
/// runs the same body over the identities it already holds; this by-value
/// door stays for tests and codec fakes.
pub fn match_network_device(
    identities: Vec<SpecIdentityDto>,
    device: NetworkDeviceDto,
) -> Vec<ScanMatch> {
    let refs: Vec<&SpecIdentityDto> = identities.iter().collect();
    match_network_over(&refs, device)
}

/// [`match_network_device`] over borrowed identities — the one body both the
/// by-value door and the catalogue handle run, so they agree by construction.
pub(crate) fn match_network_over(
    identities: &[&SpecIdentityDto],
    device: NetworkDeviceDto,
) -> Vec<ScanMatch> {
    // Normalized once here, not per identity — see match_network_axes.
    let device_types: Vec<String> = device
        .service_types
        .iter()
        .map(|t| normalize_service_type(t))
        .collect();
    // Which advertised service types a NARROWED spec claims for this device:
    // one that declares TXT conditions on that type and whose conditions hold.
    // The catch-all spec for such a type stands aside — that is what
    // `platform_fallback_types` buys, and it is a cross-spec question, so it is
    // answered here rather than inside the per-identity axes.
    //
    // Asked per type rather than per spec, because a spec can be the catch-all
    // for one of its types and a narrowed claimant of another (esphome-device
    // is exactly that). Judging the spec as a whole would either let its
    // catch-all role suppress a claim it had earned elsewhere, or let a
    // narrowing on one type displace catch-alls on a type it says nothing
    // about.
    //
    // LAN protocol tokens ride the same list, lowercased: a spec narrowing a
    // shared token by its reply's fields displaces that token's catch-all.
    let narrowed_types: Vec<String> = identities
        .iter()
        .flat_map(|identity| {
            let types = identity
                .mdns_service_types
                .iter()
                .map(|declared| normalize_service_type(declared))
                .filter(|wanted| {
                    !identity.platform_fallback_types.contains(wanted)
                        && device_types.contains(wanted)
                        && is_narrowed(&identity.txt_match_groups, wanted)
                        && txt_conditions_hold(&identity.txt_match_groups, &device.txt, wanted)
                });
            let tokens = identity
                .lan_protocols
                .iter()
                .filter(|token| {
                    !identity.platform_fallback_types.contains(token)
                        && device
                            .answered_lan_protocols
                            .iter()
                            .any(|p| p.eq_ignore_ascii_case(token))
                        && is_narrowed(&identity.txt_match_groups, token)
                        && txt_conditions_hold(&identity.txt_match_groups, &device.txt, token)
                })
                .map(|token| token.to_ascii_lowercase());
            types.chain(tokens).collect::<Vec<_>>()
        })
        .collect();
    rank_matches(identities, |_, identity| {
        match_network_axes(identity, &device, &device_types, &narrowed_types)
    })
}

/// The shared tail of both scan matchers: run the axes function over the
/// catalogue, keep what matched, and sort best-first — confidence, then service
/// data, then a name match, then how many volunteered identifiers (service UUIDs and declared payload prefixes
/// on BLE, service types on the network; each path only ever populates its
/// own) agreed, then spec order so
/// the result is stable for a given catalogue rather than depending on sort
/// implementation details.
fn rank_matches(
    identities: &[&SpecIdentityDto],
    axes_for: impl Fn(usize, &SpecIdentityDto) -> MatchAxes,
) -> Vec<ScanMatch> {
    let mut matches: Vec<ScanMatch> = identities
        .iter()
        .enumerate()
        .filter_map(|(index, identity)| {
            let axes = axes_for(index, identity);
            // Built before the struct moves the axes apart.
            let matched_service_types = axes.all_service_types();
            let matched_service_uuids = axes.all_service_uuids();
            let matched_company_ids = axes.all_company_ids();
            let promotion_evidence = axes.promotion_evidence();
            (!axes.is_empty()).then(|| ScanMatch {
                spec_index: index as u32,
                device_name: identity.device_name.clone(),
                manufacturer: identity.manufacturer.clone(),
                category: identity.category.clone(),
                pictogram: identity.pictogram.clone(),
                admin_url: identity.admin_url.clone(),
                integration: identity.integration.clone(),
                security_advisory: identity.security_advisory.clone(),
                bluez_raw_att: identity.bluez_raw_att,
                confidence: axes.confidence(),
                matched_by_name_prefix: axes.by_name_prefix,
                matched_service_uuids,
                matched_company_ids,
                matched_manufacturer_prefixes: axes.manufacturer_prefixes,
                service_data_evidence: axes.service_data,
                matched_mac_prefix: axes.mac_prefix,
                matched_service_types,
                promotion_evidence,
            })
        })
        .collect();

    matches.sort_by(|a, b| {
        let volunteered = |m: &ScanMatch| {
            m.matched_service_uuids.len()
                + m.matched_manufacturer_prefixes.len()
                + m.matched_service_types.len()
        };
        b.confidence
            .cmp(&a.confidence)
            .then(b.service_data_evidence.cmp(&a.service_data_evidence))
            .then(b.matched_by_name_prefix.cmp(&a.matched_by_name_prefix))
            .then(volunteered(b).cmp(&volunteered(a)))
            .then(a.spec_index.cmp(&b.spec_index))
    });
    matches
}

/// Rank the catalogue against a single device seen during a scan, best match
/// first.
///
/// Takes identities rather than whole specs because this runs per newly-seen
/// device during a scan: sending 70-odd fully parsed specs across the FFI
/// boundary each time would cost far more than the matching itself.
///
/// Returns `vec![]` when nothing matches. Read `confidence` before doing
/// anything with a result — a [`MatchConfidence::Possible`] match is one shared
/// OUI and says only that the device is worth a human's attention, not that the
/// spec describes it.
///
/// The catalogue handle's [`super::spec_handle::CatalogueHandle::match_scanned`]
/// is the door the app uses: it matches against the identities the handle
/// already holds, so a scan no longer SSE-encodes ~200 identities on the UI
/// isolate for every newly seen (or re-randomised) device. This by-value door
/// stays for tests and codec fakes.
pub fn match_scanned_device(
    identities: Vec<SpecIdentityDto>,
    device: ScannedDeviceDto,
) -> Vec<ScanMatch> {
    let refs: Vec<&SpecIdentityDto> = identities.iter().collect();
    match_scanned_over(&refs, device, &[])
}

/// [`match_scanned_device`] over borrowed identities — the one body both the
/// by-value door and the catalogue handle run.
///
/// `masks[i]` holds identity `i`'s `match: masked` manufacturer-data rules,
/// which the prefix-only [`SpecIdentityDto`] cannot carry. Only the catalogue
/// handle has them (it parsed the specs); the by-value door passes none, so
/// there a masked spec ranks on its other axes alone.
pub(crate) fn match_scanned_over(
    identities: &[&SpecIdentityDto],
    device: ScannedDeviceDto,
    masks: &[&[crate::spec::types::ManufacturerDataMatch]],
) -> Vec<ScanMatch> {
    // Normalized once here, not per identity — see match_axes.
    let device_mac = device.mac_address.as_deref().and_then(normalize_mac);
    rank_matches(identities, |index, identity| {
        let mut axes = match_axes(identity, &device, device_mac.as_deref());
        if identity.require_name_and_service {
            axes.require_name_and_service();
        }
        let rules = masks.get(index).copied().unwrap_or_default();
        if rules.is_empty() {
            return axes;
        }
        // The first declared mask the device's record under `id` passes.
        let passed = |id: u16| {
            rules.iter().find(|rule| {
                device
                    .manufacturer_data
                    .iter()
                    .any(|record| record.company_id == id && rule.matches(id, &record.data))
            })
        };
        // A declared mask is the product discriminator; the bare company id
        // is only the vendor. For an id a mask covers, a missing, short or
        // nonmatching payload vetoes the id evidence instead of leaving the
        // spec "Likely" on the weaker axis (a P&G toothbrush is not a Braun
        // IPL). Ids no mask covers keep their usual weight.
        axes.company_ids.retain(|&id| {
            !rules.iter().any(|rule| rule.company_ids().contains(&id)) || passed(id).is_some()
        });
        let masked_ids = rules.iter().flat_map(|rule| rule.company_ids());
        for id in masked_ids.collect::<std::collections::BTreeSet<_>>() {
            let Some(pattern) = passed(id).and_then(|rule| rule.pattern_bytes()) else {
                continue;
            };
            // The declaration is the evidence, not the advertisement's bytes,
            // and one company id counts once however many rules agree.
            if !axes
                .manufacturer_prefixes
                .iter()
                .any(|seen| seen.company_id == id)
            {
                axes.manufacturer_prefixes.push(ManufacturerPrefixDto {
                    company_id: id,
                    prefix: pattern,
                });
            }
        }
        axes
    })
}

/// Encode a named command into bytes for a BLE write.
///
/// Provide either `spec_yaml` (custom device) or `service_uuid` (standard
/// profile). When both are supplied,
/// the spec wins — see [`select_protocol`].
pub fn encode_command(
    spec_yaml: Option<String>,
    service_uuid: Option<String>,
    char_uuid: String,
    command_name: String,
    params: HashMap<String, f64>,
) -> anyhow::Result<Vec<u8>> {
    // With a spec AND a service, the lookup is confined to that service:
    // characteristic UUIDs repeat across services with different command
    // tables, and a caller naming both halves of the pair (the group runner)
    // must get the pair it named. Spec-only keeps the historical whole-spec
    // search; service-only still selects a standard profile.
    if let Some(yaml) = spec_yaml.as_deref() {
        let spec = crate::protocol::dispatch::parse_or_cached(yaml)?;
        return encode_command_with_spec(spec, service_uuid, char_uuid, command_name, params);
    }
    let proto = select_protocol(None, service_uuid.as_deref())?;
    Ok(proto.encode_command(&char_uuid, &command_name, &params)?)
}

/// [`encode_command`] against a spec that is already parsed — the body both
/// the by-YAML entry point and [`super::spec_handle::LoadedSpec`] run.
///
/// The scoping rule lives here so it cannot drift between the two: with a
/// service named, the lookup is confined to that service; without one it is
/// the historical whole-spec search.
pub(crate) fn encode_command_with_spec(
    spec: std::sync::Arc<DeviceSpec>,
    service_uuid: Option<String>,
    char_uuid: String,
    command_name: String,
    params: HashMap<String, f64>,
) -> anyhow::Result<Vec<u8>> {
    let proto = crate::protocol::generic::GenericProtocol::scoped(spec, service_uuid);
    Ok(proto.encode_command(&char_uuid, &command_name, &params)?)
}

/// Encode a named command into ordered BLE writes.
pub fn encode_command_writes(
    spec_yaml: Option<String>,
    service_uuid: Option<String>,
    char_uuid: String,
    command_name: String,
    params: HashMap<String, f64>,
) -> anyhow::Result<Vec<Vec<u8>>> {
    if let Some(yaml) = spec_yaml.as_deref() {
        let spec = crate::protocol::dispatch::parse_or_cached(yaml)?;
        return encode_command_writes_with_spec(
            spec,
            service_uuid,
            char_uuid,
            command_name,
            params,
        );
    }
    let proto = select_protocol(None, service_uuid.as_deref())?;
    Ok(proto.encode_command_writes(&char_uuid, &command_name, &params)?)
}

/// [`encode_command_writes`] for a command that carries stored credentials
/// (`source: credential:<name>` on a `bytes` parameter), by credential name.
/// One that is missing or of the wrong length fails the encode.
pub fn encode_command_writes_with_credentials(
    spec_yaml: String,
    service_uuid: Option<String>,
    char_uuid: String,
    command_name: String,
    params: HashMap<String, f64>,
    credentials: HashMap<String, Vec<u8>>,
) -> anyhow::Result<Vec<Vec<u8>>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let proto = crate::protocol::generic::GenericProtocol::scoped(spec, service_uuid);
    Ok(proto.encode_command_writes_with_credentials(
        &char_uuid,
        &command_name,
        &params,
        &credentials,
    )?)
}

pub(crate) fn encode_command_writes_with_spec(
    spec: std::sync::Arc<DeviceSpec>,
    service_uuid: Option<String>,
    char_uuid: String,
    command_name: String,
    params: HashMap<String, f64>,
) -> anyhow::Result<Vec<Vec<u8>>> {
    let proto = crate::protocol::generic::GenericProtocol::scoped(spec, service_uuid);
    Ok(proto.encode_command_writes(&char_uuid, &command_name, &params)?)
}

/// Encode one RGB888 frame into the ordered BLE writes that display it,
/// dispatched on the spec's `protocol_handler`.
///
/// `rgb` is row-major, length `width * height * 3`. `frame_index` sequences
/// consecutive frames of an animation (wire serials derive from it), and
/// `max_payload_per_write` is the usable bytes per BLE write (negotiated ATT
/// MTU - 3; pass 20 when the MTU is unknown). Errors are typed and
/// user-presentable: an unknown or missing handler says so instead of
/// producing bytes that were never going to work.
pub fn encode_image_frame(
    spec_yaml: String,
    width: u32,
    height: u32,
    rgb: Vec<u8>,
    frame_index: u32,
    max_payload_per_write: u32,
) -> anyhow::Result<ImageWritePlanDto> {
    // Streaming calls this once per frame with the same YAML, so parse
    // through the same bounded cache encode_command/decode_value use — a
    // cache hit instead of a full re-parse per frame.
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let handler = crate::protocol::require_image_upload_handler(&spec)?;
    let frame = (handler.encode)(
        &spec,
        &rgb,
        width,
        height,
        frame_index,
        max_payload_per_write as usize,
    )?;
    image_plan_dto(&spec, frame, frame_index)
}

/// [`encode_image_frame`] for one picture with settings of its own: `options`
/// holds values for any of [`ImageUploadDto::upload_options`], and the rest
/// keep their defaults.
pub fn encode_image_frame_with_options(
    spec_yaml: String,
    width: u32,
    height: u32,
    rgb: Vec<u8>,
    max_payload_per_write: u32,
    options: HashMap<String, i32>,
) -> anyhow::Result<ImageWritePlanDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let handler = crate::protocol::image_upload_handler_of(&spec).and_then(|h| h.options);
    let Some(handler) = handler else {
        return Err(crate::error::ProtocolError::ImageUploadUnsupported {
            reason: "this device's pictures take no settings".to_string(),
        }
        .into());
    };
    let known = (handler.list)(&spec);
    for (name, value) in &options {
        if !known
            .iter()
            .any(|o| o.name == name && o.allowed.contains(&i64::from(*value)))
        {
            return Err(crate::error::ProtocolError::ParameterValueInvalid {
                name: name.clone(),
                value: value.to_string(),
                reason: "not one of the choices".to_string(),
            }
            .into());
        }
    }
    let chosen = options
        .into_iter()
        .map(|(name, value)| (name, i64::from(value)))
        .collect();
    let frame = (handler.encode)(
        &spec,
        &rgb,
        width,
        height,
        max_payload_per_write as usize,
        &chosen,
    )?;
    image_plan_dto(&spec, frame, 0)
}

/// Encode a looping animation as ONE upload the device then plays by itself,
/// for a handler whose device holds whole animations
/// ([`ImageUploadDto::animated_upload`]). `frames` are row-major RGB888 of
/// `width * height * 3` bytes each, shown for `delay_ms` apiece.
///
/// Distinct from streaming [`encode_image_frame`] calls, which replace the
/// picture frame by frame and stop when the link does.
pub fn encode_image_animation(
    spec_yaml: String,
    width: u32,
    height: u32,
    frames: Vec<Vec<u8>>,
    delay_ms: u32,
    max_payload_per_write: u32,
) -> anyhow::Result<ImageWritePlanDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let Some(animate) = crate::protocol::image_upload_handler_of(&spec).and_then(|h| h.animate)
    else {
        return Err(crate::error::ProtocolError::ImageUploadUnsupported {
            reason: "this device does not hold uploaded animations".to_string(),
        }
        .into());
    };
    let slices: Vec<&[u8]> = frames.iter().map(Vec::as_slice).collect();
    let frame = animate(
        &spec,
        &slices,
        width,
        height,
        delay_ms,
        max_payload_per_write as usize,
    )?;
    image_plan_dto(&spec, frame, 0)
}

/// The one query that makes a `device_reported` panel state its size, for a
/// handler that has one: write [`Self::bytes`] to the write characteristic
/// with the notify characteristic subscribed, then hand what arrives to
/// [`panel_resolution_from_reply`].
#[derive(Debug, Clone)]
pub struct PanelProbeDto {
    pub service_uuid: String,
    pub write_characteristic_uuid: String,
    pub notify_characteristic_uuid: String,
    pub bytes: Vec<u8>,
}

/// [`PanelProbeDto`] for this spec. `None` when its handler has no such query
/// (including Daniao, whose DeviceInfo goes through [`device_info_resolution`]).
///
/// `local_seconds_of_day` is the phone's own time of day: an iPixel panel's
/// one size query is also the command that sets its clock.
pub fn panel_probe(
    spec_yaml: String,
    local_seconds_of_day: u32,
) -> anyhow::Result<Option<PanelProbeDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let Some(panel) = crate::protocol::image_upload_handler_of(&spec).and_then(|h| h.panel) else {
        return Ok(None);
    };
    let query = (panel.query)(&spec, local_seconds_of_day)?;
    let write = query.write.characteristic_uuid;
    let service_uuid =
        crate::protocol::service_for_characteristic(&spec, &write).ok_or_else(|| {
            crate::error::ProtocolError::ImageUploadUnsupported {
                reason: "the panel query targets no declared service".to_string(),
            }
        })?;
    Ok(Some(PanelProbeDto {
        service_uuid,
        write_characteristic_uuid: write,
        notify_characteristic_uuid: query.notify_characteristic_uuid,
        bytes: query.write.bytes,
    }))
}

/// A panel's size, out of the notifications that followed [`panel_probe`].
/// `None` when they state no usable one.
pub fn panel_resolution_from_reply(
    spec_yaml: String,
    notifications: Vec<Vec<u8>>,
) -> anyhow::Result<Option<PanelResolutionDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    // Each axis is held to its declared bound, and where the spec states none
    // to what is plausibly a screen: a reply is whatever answered on the
    // characteristic, and 65535x65535 is 12 GB of canvas. 576 is the app's
    // biggest initial canvas (the widest display in the catalogue).
    let feature = spec
        .features
        .iter()
        .find(|f| f.feature_type == "image_upload");
    let max_width = feature
        .and_then(|f| f.max_width)
        .unwrap_or(PANEL_REPLY_FALLBACK_MAX);
    let max_height = feature
        .and_then(|f| f.max_height)
        .unwrap_or(PANEL_REPLY_FALLBACK_MAX);
    Ok(crate::protocol::image_upload_handler_of(&spec)
        .and_then(|h| h.panel)
        .and_then(|panel| (panel.decode)(&notifications))
        .filter(|(width, height)| {
            (1..=max_width).contains(width) && (1..=max_height).contains(height)
        })
        .map(|(width, height)| PanelResolutionDto { width, height }))
}

/// The bound on a reported panel side where the spec states none.
const PANEL_REPLY_FALLBACK_MAX: u32 = 576;

/// A command that is a conversation rather than a write, as the plan that
/// holds it: writes on more than one characteristic, with the device's
/// answers in between. `None` for every command that is only a write, which
/// [`encode_command_writes`] encodes; that one refuses what this returns a
/// plan for, so a caller asks here first.
///
/// With no spec, `service_uuid` names a standard service, as for
/// [`encode_command_writes`]: its control points answer every command.
pub fn encode_command_exchange(
    spec_yaml: Option<String>,
    service_uuid: Option<String>,
    char_uuid: String,
    command_name: String,
    params: HashMap<String, f64>,
    max_payload_per_write: u32,
) -> anyhow::Result<Option<ImageWritePlanDto>> {
    let Some(spec_yaml) = spec_yaml else {
        let Some((service_uuid, profile)) =
            service_uuid.and_then(|uuid| profiles::lookup(&uuid).map(|p| (uuid, p)))
        else {
            return Ok(None);
        };
        let plan = profile.exchange(&char_uuid, &command_name, &params, None)?;
        return Ok(plan.map(|plan| image_plan_in(service_uuid, plan, 0)));
    };
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let Some(exchange) = crate::protocol::image_upload_handler_of(&spec).and_then(|h| h.exchange)
    else {
        return Ok(None);
    };
    let found = match service_uuid.as_deref() {
        Some(scope) => spec.find_writable_characteristic_in(scope, &char_uuid),
        None => spec.find_writable_characteristic(&char_uuid),
    };
    let Some(characteristic) = found.map(|(_, c)| c).filter(|c| {
        crate::codec::types::framing_scheme_name(c)
            .as_deref()
            .is_some_and(crate::codec::types::exchange_framing_scheme)
    }) else {
        return Ok(None);
    };
    let command = characteristic
        .commands
        .as_ref()
        .and_then(|commands| commands.get(&command_name))
        .ok_or_else(|| crate::error::ProtocolError::CommandNotFound {
            uuid: char_uuid.clone(),
            command: command_name.clone(),
        })?;
    let fields = crate::codec::types::encode_command(command, &params)?;
    let plan = exchange(
        &spec,
        &command_name,
        &fields,
        max_payload_per_write as usize,
    )?;
    Ok(Some(image_plan_dto(&spec, plan, 0)?))
}

pub(crate) fn image_plan_dto(
    spec: &DeviceSpec,
    frame: crate::protocol::EncodedFrame,
    frame_index: u32,
) -> anyhow::Result<ImageWritePlanDto> {
    // The GATT service is the spec's fact, not the handler's: resolve it from
    // the characteristic the first write targets (every write of a plan lives
    // in one custom service). A plan with no writes, or one targeting a
    // characteristic outside every declared service, is a bug worth a typed
    // error rather than a hardcoded guess.
    let service_uuid = frame
        .writes
        .first()
        .and_then(|w| crate::protocol::service_for_characteristic(spec, &w.characteristic_uuid))
        .ok_or_else(|| crate::error::ProtocolError::ImageUploadUnsupported {
            reason: "the encoded plan targets no characteristic any declared service carries"
                .to_string(),
        })?;
    Ok(image_plan_in(service_uuid, frame, frame_index))
}

/// The plan of `frame`, whose every write is in `service_uuid`.
fn image_plan_in(
    service_uuid: String,
    frame: crate::protocol::EncodedFrame,
    frame_index: u32,
) -> ImageWritePlanDto {
    ImageWritePlanDto {
        service_uuid,
        finished_reply: frame.finished_reply,
        inter_write_delay_ms: frame.inter_write_delay_ms,
        next_frame_index: frame_index.wrapping_add(frame.packets),
        writes: frame.writes.into_iter().map(Into::into).collect(),
        reply_waits: frame
            .reply_waits
            .into_iter()
            .map(|w| ReplyWaitDto {
                after_write: w.after_write as u32,
                characteristic_uuid: w.characteristic_uuid,
                expect_prefix: w.expect_prefix,
                error_prefixes: w.error_prefixes,
                timeout_ms: w.timeout_ms,
                must_carry_offset: w.must_carry.as_ref().map_or(0, |f| f.offset as u32),
                must_carry: w.must_carry.map(|f| f.bytes),
            })
            .collect(),
        completion_poll: frame.completion_poll.map(|p| CompletionPollDto {
            before_write: p.before_write as u32,
            request: p.request.into(),
            characteristic_uuid: p.characteristic_uuid,
            reply_prefix: p.reply_prefix,
            done_offset: p.done_offset as u32,
            done_bytes: p.done_bytes,
            interval_ms: p.interval_ms,
            timeout_ms: p.timeout_ms,
        }),
        stream: frame.stream.map(|s| WindowedStreamDto {
            before_write: s.before_write as u32,
            characteristic_uuid: s.characteristic_uuid,
            bytes: s.bytes,
            chunk: s.chunk as u32,
            window_query: s.window_query.into(),
            window_reply_prefix: s.window_reply_prefix,
            window_offset: s.window_offset as u32,
            resume_prefix: s.resume_prefix,
            resume_offset: s.resume_offset as u32,
            notify_characteristic_uuid: s.notify_characteristic_uuid,
            timeout_ms: s.timeout_ms,
        }),
    }
}

/// A decoded Brother QL 32-byte status reply, for the printer card.
#[derive(Debug, Clone)]
pub struct BrotherQlStatusDto {
    /// Loaded media width in mm, 0 when no media is loaded.
    pub media_width_mm: u8,
    /// "continuous", "die_cut", or None for no media / unknown.
    pub media_type: Option<String>,
    /// Loaded media length in mm (0 for continuous).
    pub media_length_mm: u8,
    /// Status kind (offset 18) and phase (offset 19), passed through for a
    /// caller polling job completion (status 0x01 = printing complete).
    pub status_type: u8,
    pub phase: u8,
    /// Human-readable errors decoded from the reply's error bytes; empty when
    /// the printer reports none.
    pub errors: Vec<String>,
    /// No error and media loaded — safe to send a job.
    pub ready_to_print: bool,
}

/// The bytes that ask a Brother QL printer for its 32-byte status reply
/// (`ESC i S`). Written to the same raw stream as a job.
pub fn brother_ql_status_request() -> Vec<u8> {
    crate::protocol::brother_ql::status_request().to_vec()
}

/// Decode a Brother QL 32-byte status reply into media and error information.
pub fn decode_brother_ql_status(reply: Vec<u8>) -> anyhow::Result<BrotherQlStatusDto> {
    use crate::protocol::brother_ql::MediaType;
    let s = crate::protocol::brother_ql::decode_status(&reply)?;
    Ok(BrotherQlStatusDto {
        media_width_mm: s.media_width_mm,
        media_type: s.media_type.map(|t| match t {
            MediaType::Continuous => "continuous".to_string(),
            MediaType::DieCut => "die_cut".to_string(),
        }),
        media_length_mm: s.media_length_mm,
        status_type: s.status_type,
        phase: s.phase,
        ready_to_print: s.ready_to_print(),
        errors: s.errors,
    })
}

/// The media a Brother QL job prints on, plus the cut choice. Bundled so the
/// job/test-label calls take one descriptor rather than a fistful of scalars;
/// a caller fills it from a decoded [`BrotherQlStatusDto`].
#[derive(Debug, Clone)]
pub struct BrotherQlJobParamsDto {
    pub media_width_mm: u8,
    /// 0 for continuous tape (the row count sets the length).
    pub media_length_mm: u8,
    pub media_die_cut: bool,
    pub auto_cut: bool,
}

fn brother_ql_media(params: &BrotherQlJobParamsDto) -> crate::protocol::brother_ql::Media {
    use crate::protocol::brother_ql::{Media, MediaType};
    Media {
        media_type: if params.media_die_cut {
            MediaType::DieCut
        } else {
            MediaType::Continuous
        },
        width_mm: params.media_width_mm,
        length_mm: params.media_length_mm,
    }
}

/// Render a self-contained test label — a bordered box with a diagonal cross —
/// sized to the loaded media, and encode it as a raster job. The "Print test
/// label" action: it proves the whole path (encode + transport + cut) without
/// the caller supplying an image.
pub fn render_brother_ql_test_label(
    spec_yaml: String,
    params: BrotherQlJobParamsDto,
) -> anyhow::Result<Vec<u8>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let head = crate::protocol::image_upload::image_feature(&spec)
        .and_then(|f| f.max_width)
        .unwrap_or(1296) as usize;
    // Media width in dots at 300 dpi, kept off the head's ~44-dot right dead
    // zone so the box's right edge actually prints, and off the head bound so a
    // narrow label is not overdrawn. `.max(8)` (not `.clamp`, which panics when
    // its bounds cross on a malformed tiny-head spec) — an oversized result is
    // then refused cleanly by validate_rgb_canvas rather than crashing.
    let printable_width = head.saturating_sub(44).max(8);
    let want_width = (params.media_width_mm as usize * 3000) / 254;
    let width = want_width.min(printable_width).max(8);
    // Height. Continuous tape has no label boundary, so a short fixed strip is
    // safe. A die-cut label DOES have one: the raw mm→dots length overshoots
    // the printable length by the inter-label gap, so undershoot ~1/8 to keep
    // the test box inside a single label rather than overrunning onto the next.
    let height = if params.media_die_cut {
        let label = (params.media_length_mm as usize * 3000) / 254;
        (label - label / 8).max(1)
    } else {
        400
    };
    let rgb = brother_ql_test_canvas(width, height);
    let options = crate::protocol::brother_ql::JobOptions {
        auto_cut: params.auto_cut,
        ..Default::default()
    };
    Ok(crate::protocol::brother_ql::encode_print_job(
        &spec,
        &rgb,
        width as u32,
        height as u32,
        brother_ql_media(&params),
        options,
    )?)
}

/// A device's camera feed(s) for the Dart viewer.
#[derive(Debug, Clone)]
pub struct CameraDto {
    pub streams: Vec<CameraStreamDto>,
    /// The session to hold open before frames flow (Snapmaker), if any.
    pub keepalive: Option<CameraKeepaliveDto>,
}

#[derive(Debug, Clone)]
pub struct CameraStreamDto {
    pub name: Option<String>,
    /// e.g. "mjpeg_snapshot_poll", "mjpeg", "rtsp".
    pub transport: String,
    /// URL with `{address}` (and `{port}`) placeholders the caller fills.
    pub url_template: String,
    pub default_port: Option<u16>,
    pub served_by: Option<String>,
    pub target_fps: Option<u32>,
}

#[derive(Debug, Clone)]
pub struct CameraKeepaliveDto {
    /// Only "websocket_jsonrpc" is executed by the client today.
    pub transport: Option<String>,
    pub url_template: Option<String>,
    pub start_method: Option<String>,
    /// The JSON-RPC params object, serialised to a JSON string (the caller adds
    /// a per-call id). None when the spec declared none.
    pub start_params_json: Option<String>,
    pub stop_method: Option<String>,
    pub stop_params_json: Option<String>,
    pub interval_seconds: Option<u32>,
}

/// The `camera:` block for a device, or None when it declares no camera. The
/// typed surface behind the MJPEG snapshot-poll viewer (and its WebSocket
/// keepalive); `camera{}` used to be parsed by nothing.
pub fn camera_for_device(spec_yaml: String) -> anyhow::Result<Option<CameraDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    // A keepalive parameter block that will not serialise is REPORTED, not
    // dropped. These params are the body of the JSON-RPC call that opens the
    // camera session (Snapmaker's `startCamera`), so a spec whose block
    // cannot be rendered — a non-string mapping key, which JSON has no
    // spelling for — describes a session that cannot be opened. Dropped
    // silently, the viewer sent `startCamera` with no params, the printer
    // answered nothing, and the screen showed a black frame with no reason
    // on it. The failure names the field and the spec's own error.
    let json = |field: &str, v: &Option<serde_yaml::Value>| -> anyhow::Result<Option<String>> {
        let Some(value) = v.as_ref() else {
            return Ok(None);
        };
        serde_json::to_string(value).map(Some).map_err(|e| {
            anyhow::anyhow!("camera keepalive {field} is not representable as JSON: {e}")
        })
    };
    let keepalive = match spec.camera.as_ref().and_then(|c| c.keepalive.as_ref()) {
        Some(k) => Some(CameraKeepaliveDto {
            transport: k.transport.clone(),
            url_template: k.url_template.clone(),
            start_method: k.start_method.clone(),
            start_params_json: json("start_params", &k.start_params)?,
            stop_method: k.stop_method.clone(),
            stop_params_json: json("stop_params", &k.stop_params)?,
            interval_seconds: k.interval_seconds,
        }),
        None => None,
    };
    Ok(spec.camera.as_ref().map(|c| CameraDto {
        streams: c
            .streams
            .iter()
            .map(|s| CameraStreamDto {
                name: s.name.clone(),
                transport: s.transport.clone(),
                url_template: s.url_template.clone(),
                default_port: s.default_port,
                served_by: s.served_by.clone(),
                target_fps: s.target_fps,
            })
            .collect(),
        keepalive,
    }))
}

/// A white RGB888 canvas with a black border and a diagonal cross — enough ink
/// on the page to confirm alignment and that every part of the head fires.
fn brother_ql_test_canvas(width: usize, height: usize) -> Vec<u8> {
    let mut rgb = vec![255u8; width * height * 3];
    let mut set = |x: usize, y: usize| {
        if x < width && y < height {
            let i = (y * width + x) * 3;
            rgb[i] = 0;
            rgb[i + 1] = 0;
            rgb[i + 2] = 0;
        }
    };
    let border = 4usize;
    for y in 0..height {
        for x in 0..width {
            let on_edge = x < border
                || x >= width.saturating_sub(border)
                || y < border
                || y >= height.saturating_sub(border);
            if on_edge {
                set(x, y);
            }
        }
    }
    // Two diagonals, a few dots thick, so a mirror/offset bug is obvious.
    let thick = 3usize;
    for x in 0..width {
        let y = x * height / width.max(1);
        for t in 0..thick {
            set(x, y.saturating_add(t));
            set(
                x,
                (height.saturating_sub(1))
                    .saturating_sub(y)
                    .saturating_add(t),
            );
        }
    }
    rgb
}

/// Refuse a stored-design canvas the "DN" container's layer header cannot
/// describe, before the spec is even parsed.
///
/// `daniao_store::package_text` and `package_image` write the layer's
/// height, width and (for text) `bytes_per_row` into ONE BYTE each,
/// narrowing with `as u8`, and nothing before this boundary bounded the
/// canvas: the UI rasterises a marquee at the text's full run, so a long
/// sentence went out with a wrapped stride or dimension byte, the upload
/// committed, the app reported "saved", and the panel played noise. The
/// limits are the container's — `daniao_store::MAX_TEXT_WIDTH` (the stride
/// byte; the device tolerates a wrapped width byte, the vendor app's own
/// marquees rely on it) and `daniao_store::MAX_LAYER_DIM` for every other
/// edge — restated here rather than duplicated as numbers, so the boundary
/// and the builder can never disagree about what fits. The builder checks
/// again, which is right: it is `pub` too. This gate exists so the FFI's
/// answer names the limit in the same breath as the layer, whatever spec
/// Dart hands over, and the UI can cap or split its rasteriser on it.
fn check_stored_layer_edges(
    layer: &str,
    width: u32,
    height: u32,
    max_width: u32,
    max_height: u32,
) -> Result<(), crate::error::ProtocolError> {
    if width > max_width || height > max_height {
        return Err(crate::error::ProtocolError::ImageDimensionsInvalid {
            reason: format!(
                "stored {layer} is {width}x{height} px; the device's stored-design \
                 container can describe a {layer} of at most {max_width}x{max_height}"
            ),
        });
    }
    Ok(())
}

// The flat argument list is the FFI surface flutter_rust_bridge exposes to
// Dart; grouping into a struct would churn the generated bindings.
/// Encode the BLE writes that PERSIST a picture on the device so it plays
/// standalone after disconnect, dispatched on the spec's `stored_upload`
/// feature.
///
/// `rgb` is the canvas, row-major `width * height * 3`, already reduced to at
/// most 16 distinct colours (the editor quantises before calling). `name` is
/// the label stored on the device, `cid` the id it is stored under (novel ids
/// are accepted), `time_secs` the run/scroll duration, `scroll` one of
/// `none`/`left`/`right`/`up`/`down`, and `speed` the scroll-speed byte.
///
/// Returns the ordered Uploader-characteristic writes plus, when the spec
/// declares a `play_command`, a fragment-framed write that plays the item
/// immediately. Errors are typed and user-presentable.
#[allow(clippy::too_many_arguments)]
pub fn encode_stored_image(
    spec_yaml: String,
    // Usable bytes per BLE write on the live link (MTU - 3), or None to size
    // frames from the spec alone; see stored_upload::assemble_plan.
    max_write: Option<u32>,
    width: u32,
    height: u32,
    rgb: Vec<u8>,
    name: String,
    cid: u32,
    time_secs: u32,
    scroll: String,
    speed: u32,
    sequence: u32,
) -> anyhow::Result<StoredUploadPlanDto> {
    use crate::protocol::daniao_store::{ImageLayer, StoredProgram, MAX_LAYER_DIM};
    check_stored_layer_edges("image", width, height, MAX_LAYER_DIM, MAX_LAYER_DIM)?;
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let program = StoredProgram {
        name: &name,
        cid,
        time_secs,
        scroll: scroll_from_str(&scroll),
        // The scroll-speed byte is a small slider value; clamp defensively so a
        // stray large value can't wrap when narrowed to the wire's u8.
        speed: speed.min(u8::MAX as u32) as u8,
        image: ImageLayer {
            width,
            height,
            rgb: &rgb,
        },
    };
    let plan = crate::protocol::stored_upload::encode_stored_image(
        &spec,
        max_write.map(|n| n as usize),
        &program,
        sequence as u16,
    )?;
    Ok(stored_plan_to_dto(plan))
}

/// Encode the BLE writes that PERSIST a scrolling-text marquee on the device.
///
/// `bits` is the rendered text bitmap — one byte per pixel (`0` off, non-zero
/// lit), row-major, `text_width * text_height` bytes. The width is usually
/// wider than the panel so the text scrolls, but never wider than
/// `daniao_store::MAX_TEXT_WIDTH` — a longer run is refused, not wrapped.
/// The caller (the UI) rasterises the string; everything else matches
/// [`encode_stored_image`].
#[allow(clippy::too_many_arguments)]
pub fn encode_stored_text(
    spec_yaml: String,
    // Usable bytes per BLE write on the live link (MTU - 3), or None to size
    // frames from the spec alone; see stored_upload::assemble_plan.
    max_write: Option<u32>,
    text_width: u32,
    text_height: u32,
    bits: Vec<u8>,
    name: String,
    cid: u32,
    time_secs: u32,
    scroll: String,
    speed: u32,
    sequence: u32,
) -> anyhow::Result<StoredUploadPlanDto> {
    use crate::protocol::daniao_store::{StoredText, TextContent, MAX_LAYER_DIM, MAX_TEXT_WIDTH};
    check_stored_layer_edges(
        "text",
        text_width,
        text_height,
        MAX_TEXT_WIDTH,
        MAX_LAYER_DIM,
    )?;
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let program = StoredText {
        name: &name,
        cid,
        time_secs,
        scroll: scroll_from_str(&scroll),
        speed: speed.min(u8::MAX as u32) as u8,
        text: TextContent {
            width: text_width,
            height: text_height,
            bits: &bits,
        },
    };
    let plan = crate::protocol::stored_upload::encode_stored_text(
        &spec,
        max_write.map(|n| n as usize),
        &program,
        sequence as u16,
    )?;
    Ok(stored_plan_to_dto(plan))
}

/// Encode the BLE writes that PERSIST a multi-frame animation as a single
/// `.eff` container.
///
/// UNTESTED / DORMANT on the JY25CUT curtain: hardware confirms a `.eff`
/// commits but never registers as a playable effect there (see
/// `daniao_store::build_animation_container`). Kept for the vendor's matrix
/// panels and a future dedicated capture; the curtain's animation path is the
/// cycling-stills loop (`encode_stored_image` per frame + `encode_set_playlist`
/// + `play_next`), NOT this.
///
/// `frames` are the screens in play order, each row-major RGB888
/// `width * height * 3` bytes.
// The flat argument list is the FFI surface flutter_rust_bridge exposes to
// Dart; grouping into a struct would churn the generated bindings.
#[allow(clippy::too_many_arguments)]
pub fn encode_stored_animation(
    spec_yaml: String,
    // Usable bytes per BLE write on the live link (MTU - 3), or None to size
    // frames from the spec alone; see stored_upload::assemble_plan.
    max_write: Option<u32>,
    width: u32,
    height: u32,
    frames: Vec<Vec<u8>>,
    name: String,
    cid: u32,
    frame_ms: u32,
    sequence: u32,
) -> anyhow::Result<StoredUploadPlanDto> {
    use crate::protocol::daniao_store::StoredAnimation;
    // The DNMX and DNX2 headers carry width and height in two bytes each,
    // and the frame length in four: a larger canvas would be narrowed into a
    // container the device reads as a different size.
    let max = u32::from(u16::MAX);
    check_stored_layer_edges("animation", width, height, max, max)?;
    let frame_bytes = u64::from(width) * u64::from(height) * 3;
    if frame_bytes > u64::from(u32::MAX) {
        return Err(crate::error::ProtocolError::ImageDimensionsInvalid {
            reason: format!(
                "stored animation frame is {frame_bytes} bytes; the container \
                 can describe at most {}",
                u32::MAX
            ),
        }
        .into());
    }
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let frame_refs: Vec<&[u8]> = frames.iter().map(Vec::as_slice).collect();
    // The container carries a fixed cadence constant (see `build_animation_container`),
    // so `frame_ms` no longer feeds the header. It is retained on the FFI so the
    // caller can drive a separate `set_play_speed` command without a signature
    // churn once that path is wired.
    let _ = frame_ms;
    // The DNMX header stamps wall-clock seconds; the device appears to key on a
    // non-zero value. Fall back to 0 only if the clock is somehow before the
    // epoch (it never is), which the builder tolerates.
    let timestamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as u32)
        .unwrap_or(0);
    let anim = StoredAnimation {
        name: &name,
        cid,
        width,
        height,
        frames: &frame_refs,
        timestamp,
    };
    let plan = crate::protocol::stored_upload::encode_stored_animation(
        &spec,
        max_write.map(|n| n as usize),
        &anim,
        sequence as u16,
    )?;
    Ok(stored_plan_to_dto(plan))
}

/// Decode one notification from the stored-upload response characteristic.
///
/// Returns `None` for anything that is not an upload event — other state
/// pushes share the channel, and a caller filters by just ignoring `None`.
/// The spec is taken so this dispatches like the encoders do; today the one
/// implemented response format is Daniao's.
pub fn decode_stored_upload_event(
    spec_yaml: String,
    bytes: Vec<u8>,
) -> anyhow::Result<Option<StoredUploadEventDto>> {
    use crate::protocol::daniao_upload::{parse_upload_event, UploadEvent};
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    if crate::protocol::stored_upload::stored_feature(&spec).is_none() {
        anyhow::bail!("spec declares no stored_upload feature");
    }
    Ok(parse_upload_event(&bytes).map(|event| match event {
        UploadEvent::StartAccepted { resume_offset } => StoredUploadEventDto {
            kind: StoredUploadEventKind::StartAccepted,
            code: 0,
            resume_offset,
            progress: 0,
        },
        UploadEvent::StartRejected { code } => StoredUploadEventDto {
            kind: StoredUploadEventKind::StartRejected,
            code,
            resume_offset: 0,
            progress: 0,
        },
        UploadEvent::Progress { value } => StoredUploadEventDto {
            kind: StoredUploadEventKind::Progress,
            code: 0,
            resume_offset: 0,
            progress: value,
        },
        UploadEvent::Complete => StoredUploadEventDto {
            kind: StoredUploadEventKind::Complete,
            code: 0,
            resume_offset: 0,
            progress: 0,
        },
        UploadEvent::Failed { code } => StoredUploadEventDto {
            kind: StoredUploadEventKind::Failed,
            code,
            resume_offset: 0,
            progress: 0,
        },
    }))
}

/// The same, over a WINDOW of notifications: fragments are reassembled by
/// serial first ([`reassemble_notifications`]), then every completed packet
/// is read. Events come back in SERIAL order (the reassembly groups by the
/// 8-bit serial), which is arrival order unless the serial wraps inside the
/// window.
///
/// [`decode_stored_upload_event`] reads ONE notification, and a packet a
/// 23-byte MTU splits in two never arrives in one: its first fragment stops
/// short of the SimpleMessage, the parser hands back `None` rather than a
/// verdict it invented, and nothing downstream reassembled — so on an
/// unnegotiated link the M_UPLOAD_COMPLETE the device did send was never
/// decoded, the completer never fired, and every save timed out as
/// "unconfirmed". The caller keeps the recent notifications and asks this.
pub fn decode_stored_upload_events(
    spec_yaml: String,
    notifications: Vec<Vec<u8>>,
) -> anyhow::Result<Vec<StoredUploadEventDto>> {
    use crate::protocol::daniao::FRAG_HEADER_LEN;
    use crate::protocol::daniao_upload::reassemble_notifications;
    let mut out = Vec::new();
    for frame in reassemble_notifications(&notifications) {
        // A reassembled frame is the DNX payload with every fragment header
        // stripped; the single-notification parser expects one in front, so
        // it is handed a synthetic single-fragment header (total 1,
        // remaining 0).
        let mut packet = vec![0u8; FRAG_HEADER_LEN];
        packet[1] = 1;
        packet.extend_from_slice(&frame);
        if let Some(event) = decode_stored_upload_event(spec_yaml.clone(), packet)? {
            out.push(event);
        }
    }
    Ok(out)
}

/// Encode the play-by-cid command for RE-triggering a previously stored item
/// — the replay path, no upload involved. `sequence` is a per-connection
/// rolling counter (Dart owns it); a distinct value each press keeps two
/// replays of the same cid from colliding on the wire and being de-duped.
pub fn encode_stored_play(
    spec_yaml: String,
    cid: u32,
    sequence: u32,
) -> anyhow::Result<StoredPlayDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(stored_play_dto(
        crate::protocol::stored_upload::encode_stored_play(&spec, cid, sequence as u16)?,
    ))
}

/// Encode the global play-speed command (M_SET_PLAY_SPEED, `{i1: speed}`) —
/// how fast the device advances the playlist. `speed` is the vendor's slider
/// value (default 100). Returns the framed write to send.
pub fn encode_play_speed(
    spec_yaml: String,
    speed: u32,
    sequence: u32,
) -> anyhow::Result<StoredPlayDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(stored_play_dto(
        crate::protocol::stored_upload::encode_play_speed(&spec, speed, sequence as u16)?,
    ))
}

/// Encode the play/loop-mode command (M_SET_AUTORUN_MODE). `mode` is
/// `fixed(0) | repeat(1) | random(2)`. Sending fixed after playing a design
/// pins the device to it across disconnect.
pub fn encode_autorun_mode(
    spec_yaml: String,
    mode: u32,
    sequence: u32,
) -> anyhow::Result<StoredPlayDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(stored_play_dto(
        crate::protocol::stored_upload::encode_autorun_mode(&spec, mode, sequence as u16)?,
    ))
}

/// Encode M_BOOKMARK_ENABLE — activate bookmark/playlist `list_id` so the device
/// plays only its items (without this, playback stays over the whole stored set).
pub fn encode_bookmark_enable(
    spec_yaml: String,
    list_id: u32,
    sequence: u32,
) -> anyhow::Result<StoredPlayDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(stored_play_dto(
        crate::protocol::stored_upload::encode_bookmark_enable(&spec, list_id, sequence as u16)?,
    ))
}

/// Encode M_BOOKMARK_CLEAR — empty bookmark/playlist `list_id` before a re-save.
pub fn encode_bookmark_clear(
    spec_yaml: String,
    list_id: u32,
    sequence: u32,
) -> anyhow::Result<StoredPlayDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(stored_play_dto(
        crate::protocol::stored_upload::encode_bookmark_clear(&spec, list_id, sequence as u16)?,
    ))
}

/// Encode the delete-one-stored-design command (M_REMOVE_APP) by cid.
pub fn encode_remove_app(
    spec_yaml: String,
    cid: u32,
    sequence: u32,
) -> anyhow::Result<StoredPlayDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(stored_play_dto(
        crate::protocol::stored_upload::encode_remove_app(&spec, cid, sequence as u16)?,
    ))
}

/// Encode the clear-all-stored-designs command (M_REMOVE_ALL_APPS).
pub fn encode_remove_all_apps(spec_yaml: String, sequence: u32) -> anyhow::Result<StoredPlayDto> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    Ok(stored_play_dto(
        crate::protocol::stored_upload::encode_remove_all_apps(&spec, sequence as u16)?,
    ))
}

/// Decode one M_EFFECT_LIST notification into its `{cid, slot}` entries.
///
/// The device answers a list request with several framed notifications; the
/// caller decodes each and merges them to map a stored frame's cid to the slot
/// a playlist must use. A notification that is not an effect list yields an
/// empty list.
pub fn decode_effect_list(
    spec_yaml: String,
    bytes: Vec<u8>,
) -> anyhow::Result<Vec<EffectEntryDto>> {
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    // Taken for symmetry with the other decoders and to fail loudly on a spec
    // that could never produce this notification.
    if crate::protocol::stored_upload::stored_feature(&spec).is_none() {
        anyhow::bail!("spec declares no stored_upload feature");
    }
    Ok(crate::protocol::daniao_upload::parse_effect_list(&bytes)
        .into_iter()
        .map(|e| EffectEntryDto {
            cid: e.cid,
            slot: e.slot,
            type_: e.type_,
            diy: e.diy,
        })
        .collect())
}

/// Encode the writes that loop a set of stored frames as an animation: the
/// set-playlist command then loop mode. `cids` and `slots` are the stored
/// frames in play order (paired by index); `slots` are the device-assigned
/// slots (pass 0 when unknown — play addresses customs by cid). `sequence` is
/// the rolling counter's next value.
pub fn encode_set_playlist(
    spec_yaml: String,
    cids: Vec<u32>,
    slots: Vec<u32>,
    sequence: u32,
) -> anyhow::Result<PlaylistWritesDto> {
    use crate::protocol::stored_upload::{encode_set_playlist, PlaylistItem};
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let items: Vec<PlaylistItem> = cids
        .iter()
        .enumerate()
        .map(|(i, &cid)| PlaylistItem {
            cid,
            slot: slots.get(i).copied().unwrap_or(0),
        })
        .collect();
    let (service_uuid, writes) = encode_set_playlist(&spec, &items, sequence as u16)?;
    Ok(PlaylistWritesDto {
        service_uuid,
        writes: writes.into_iter().map(Into::into).collect(),
    })
}

/// Parse the FFI `scroll` string into the codec's enum (unknown -> no scroll).
fn scroll_from_str(scroll: &str) -> crate::protocol::daniao_store::Scroll {
    use crate::protocol::daniao_store::Scroll;
    match scroll {
        "left" => Scroll::Left,
        "right" => Scroll::Right,
        "up" => Scroll::Up,
        "down" => Scroll::Down,
        _ => Scroll::None,
    }
}

/// Map a protocol-layer stored-upload plan onto its FFI DTO.
fn stored_plan_to_dto(
    plan: crate::protocol::stored_upload::StoredUploadPlan,
) -> StoredUploadPlanDto {
    StoredUploadPlanDto {
        service_uuid: plan.service_uuid,
        upload_writes: plan.upload_writes.into_iter().map(Into::into).collect(),
        play_write: plan.play_write.map(Into::into),
        response_characteristic_uuid: plan.response_characteristic_uuid,
        cid: plan.cid,
    }
}

/// Decode raw bytes from a BLE read/notify into named values.
///
/// Provide either `spec_yaml` (custom device) or `service_uuid` (standard
/// profile). When both are supplied, the spec wins — see [`select_protocol`].
pub fn decode_value(
    spec_yaml: Option<String>,
    service_uuid: Option<String>,
    char_uuid: String,
    bytes: Vec<u8>,
) -> anyhow::Result<Vec<DecodedValueDto>> {
    let proto = select_protocol(spec_yaml.as_deref(), service_uuid.as_deref())?;
    decode_with_protocol(proto.as_ref(), &char_uuid, &bytes)
}

/// [`decode_value`] once a protocol has been selected — the body both the
/// by-YAML entry point and [`super::spec_handle::LoadedSpec`] run, so a
/// decode means the same thing whichever one asked.
pub(crate) fn decode_with_protocol(
    proto: &dyn DeviceProtocol,
    char_uuid: &str,
    bytes: &[u8],
) -> anyhow::Result<Vec<DecodedValueDto>> {
    let decoded = proto.decode_value(char_uuid, bytes)?;
    Ok(present(proto, char_uuid, &decoded))
}

/// Decoded fields with everything their protocol says about showing them.
fn present(
    proto: &dyn DeviceProtocol,
    char_uuid: &str,
    decoded: &crate::codec::types::DecodedValues,
) -> Vec<DecodedValueDto> {
    // Presentation metadata is looked up by field name rather than by position:
    // `decode_all_fields` collapses a repeated field name into one entry, so the
    // two lists are not guaranteed to line up index for index.
    let meta = proto.field_meta_for_characteristic(char_uuid);
    decoded
        .iter()
        .map(|(name, value)| {
            let mut dto = DecodedValueDto::from((name.as_str(), value));
            if let Some(m) = meta.iter().find(|m| &m.name == name) {
                dto.scale = m.scale;
                dto.value_offset = m.value_offset;
                dto.unit = m.unit.clone();
                dto.unit_source = m.unit_source.clone();
                // Enumerated fields are looked up by the raw integer the
                // device sent, rendered decimal to match the normalized
                // table keys.
                dto.value_label = match value {
                    DecodedValue::Status(status) => Some(status.clone()),
                    _ => m.values.as_ref().and_then(|table| {
                        let raw = dto.int_value.or(dto.uint_value)?;
                        table.get(&raw.to_string()).cloned()
                    }),
                };
                // The field's number semantics, evaluated once, here. The
                // caller gets the answer rather than the ingredients — see
                // `crate::codec::number` for why the ingredients used to
                // produce three different answers.
                let semantics =
                    crate::codec::number::NumberSemantics::from_field(m.scale, m.value_offset);
                // From the value itself, not `dto.raw_number`: a non-finite
                // reading has no number there but still renders as text.
                if let Some(raw) = value.as_number() {
                    dto.decoded_number = finite(Some(semantics.transform(raw)));
                    // A float32 carries its own fraction, so its places do
                    // not come from the transform — an integral `scale: 64`
                    // used to send it down the integer path and render
                    // 9.257 as "9". See `NumberSemantics::float_decimals`.
                    if matches!(value, DecodedValue::Float(_)) {
                        dto.decoded_text = Some(semantics.render_float(raw));
                        dto.decimals = Some(semantics.float_decimals());
                    } else if let DecodedValue::Decimal { places, .. } = value {
                        let places = semantics.decimals().max(*places);
                        dto.decoded_text = Some(crate::codec::number::render(
                            semantics.transform(raw),
                            places,
                        ));
                        dto.decimals = Some(places);
                    } else {
                        dto.decoded_text = Some(semantics.render(raw));
                        dto.decimals = Some(semantics.decimals());
                    }
                }
            }
            dto
        })
        .collect()
}

// ── Standard profile types and API ─────────────────────────────────────────

/// The services among `service_uuids` that the Bluetooth SIG defines and this
/// core can read or drive with no device spec: Battery, Heart Rate, Fitness
/// Machine and the rest of [`profiles`].
///
/// In the shape a spec's own services come in, so one set of controls draws
/// both. Values are read with [`decode_standard_value`], and commands encoded
/// by passing no spec. Services with no built-in profile are left out.
pub fn identify_standard_profiles(service_uuids: Vec<String>) -> Vec<ServiceDto> {
    service_uuids
        .iter()
        .filter_map(|uuid| {
            let profile = profiles::lookup(uuid)?;
            let proto = profile.create_protocol();
            Some(ServiceDto {
                // Lowercased for the same reason `match_device_to_spec`
                // lowercases its matched UUIDs: Dart callers get one
                // predictable casing regardless of what the platform's
                // scanner reported.
                uuid: uuid.to_ascii_lowercase(),
                name: profile.name().to_string(),
                characteristics: profile
                    .characteristics()
                    .into_iter()
                    .map(|c| standard_characteristic(profile, proto.as_ref(), c))
                    .collect(),
            })
        })
        .collect()
}

fn standard_characteristic(
    profile: profiles::StandardProfile,
    proto: &dyn DeviceProtocol,
    c: profiles::ProfileCharacteristicInfo,
) -> CharacteristicDto {
    CharacteristicDto {
        commands: profile
            .commands(&c.uuid)
            .iter()
            .map(|command| CommandDto {
                name: command.name.to_string(),
                description: command.description.to_string(),
                parameters: command.params.iter().map(standard_parameter).collect(),
                is_fixed: command.params.iter().all(|p| p.wire.is_clock()),
                is_encodable: true,
                unsupported_encoding: None,
                locate: None,
                advanced: command.caution.is_some(),
                advanced_reason: command.caution.map(str::to_string),
                ask_first: None,
            })
            .collect(),
        // Where each field sits depends on the record's own flags, so there is
        // no offset or length to state.
        format_fields: proto
            .fields_for_characteristic(&c.uuid)
            .into_iter()
            .map(|name| FormatFieldDto {
                name,
                field_type: "standard".to_string(),
                offset: 0,
                length: 0,
            })
            .collect(),
        uuid: c.uuid,
        name: c.name,
        can_read: c.can_read,
        can_write: c.can_write,
        can_notify: c.can_notify,
    }
}

fn standard_parameter(p: &profiles::sig::ParamDef) -> ParameterDto {
    let clock = p.wire.is_clock();
    let choices = !p.labels.is_empty();
    ParameterDto {
        name: p.name.to_string(),
        value_type: p.wire.type_name().to_string(),
        min: Some(p.min as f64),
        max: Some(p.max as f64),
        allowed: choices.then(|| (p.min..=p.max).collect()),
        labels: choices.then(|| p.labels.iter().map(|l| l.to_string()).collect()),
        description: None,
        scale: (p.per_unit != 1).then(|| 1.0 / f64::from(p.per_unit)),
        value_offset: None,
        unit: p.unit.map(str::to_string),
        default: None,
        auto: None,
        source: clock.then(|| PHONE_CLOCK.to_string()),
        user_settable: !clock,
    }
}

/// The [`ParameterDto::source`] of a value the client reads off its own
/// clock: seconds since 1970 as the clock on the wall shows them, with no
/// time zone taken off.
const PHONE_CLOCK: &str = "phone_clock";

/// Decode a value of a standard service, whatever any spec says about it.
///
/// `recent` is the notifications of the same characteristic just before
/// `bytes`, oldest first: a cadence is the difference between two records and
/// a gym machine may split one set of readings over several. Empty is fine and
/// yields what the one record holds by itself.
pub fn decode_standard_value(
    service_uuid: String,
    char_uuid: String,
    recent: Vec<Vec<u8>>,
    bytes: Vec<u8>,
) -> anyhow::Result<Vec<DecodedValueDto>> {
    let proto = select_protocol(None, Some(&service_uuid))?;
    let decoded = proto.decode_after(&char_uuid, &recent, &bytes)?;
    Ok(present(proto.as_ref(), &char_uuid, &decoded))
}

/// The characteristic, in the same service, whose value a command to
/// `char_uuid` is completed with: read it just before and hand it to
/// [`encode_standard_command`]. `None` for nearly all of them, which
/// [`encode_command_exchange`] and [`encode_command_writes`] encode.
pub fn standard_command_needs(service_uuid: String, char_uuid: String) -> Option<String> {
    profiles::lookup(&service_uuid)?.needs(&char_uuid)
}

/// A command of a standard service that is completed with `state`, the value
/// just read of what [`standard_command_needs`] named: an audio device's
/// change counter, or whether a glucose sensor wants a checksum.
pub fn encode_standard_command(
    service_uuid: String,
    char_uuid: String,
    command_name: String,
    params: HashMap<String, f64>,
    state: Vec<u8>,
) -> anyhow::Result<ImageWritePlanDto> {
    let plan = profiles::lookup(&service_uuid)
        .ok_or(crate::error::ProtocolError::NoProtocolForRequest)?
        .exchange(&char_uuid, &command_name, &params, Some(&state))?
        .ok_or_else(|| crate::error::ProtocolError::NoCommands {
            uuid: char_uuid.clone(),
        })?;
    Ok(image_plan_in(service_uuid, plan, 0))
}

/// One signal of an Automation IO module's Digital characteristic.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DigitalStateDto {
    Off,
    On,
    /// Driven neither way.
    Floating,
    /// The module cannot say.
    Unknown,
}

/// The signals in a Digital characteristic's value, first to last. `count` is
/// its Number of Digitals descriptor (0x2909), when that could be read.
pub fn decode_digitals(bytes: Vec<u8>, count: Option<u8>) -> Vec<DigitalStateDto> {
    use profiles::automation_io::{decode_digitals, DigitalState};
    decode_digitals(&bytes, count)
        .into_iter()
        .map(|state| match state {
            DigitalState::Off => DigitalStateDto::Off,
            DigitalState::On => DigitalStateDto::On,
            DigitalState::Floating => DigitalStateDto::Floating,
            DigitalState::Unknown => DigitalStateDto::Unknown,
        })
        .collect()
}

/// The write that switches signal `index`, from 0, of a Digital
/// characteristic of `count`, and leaves its other signals alone.
pub fn encode_digital(count: u8, index: u8, on: bool) -> anyhow::Result<Vec<u8>> {
    Ok(profiles::automation_io::encode_digital(count, index, on)?)
}

/// What an Analog characteristic's descriptors say about it.
#[derive(Debug, Clone)]
pub struct AnalogFormatDto {
    pub unit: Option<String>,
    /// Digits after the point worth showing.
    pub places: u32,
    /// What it can be set to, in `unit`.
    pub min: f64,
    pub max: f64,
}

/// Read an Analog characteristic's Presentation Format (0x2904) and Valid
/// Range (0x2906) descriptors, either of which may be missing.
pub fn describe_analog(
    presentation: Option<Vec<u8>>,
    valid_range: Option<Vec<u8>>,
) -> AnalogFormatDto {
    let format = analog_format(&presentation, &valid_range);
    AnalogFormatDto {
        places: format.places(),
        unit: format.unit,
        min: format.min,
        max: format.max,
    }
}

/// An Analog characteristic's value in its unit, or `None` for no number.
pub fn decode_analog(bytes: Vec<u8>, presentation: Option<Vec<u8>>) -> Option<f64> {
    analog_format(&presentation, &None).decode(&bytes)
}

/// The write that sets an Analog characteristic to `value`, in its unit.
pub fn encode_analog(
    value: f64,
    presentation: Option<Vec<u8>>,
    valid_range: Option<Vec<u8>>,
) -> anyhow::Result<Vec<u8>> {
    Ok(analog_format(&presentation, &valid_range).encode(value)?)
}

fn analog_format(
    presentation: &Option<Vec<u8>>,
    valid_range: &Option<Vec<u8>>,
) -> profiles::automation_io::AnalogFormat {
    profiles::automation_io::AnalogFormat::new(presentation.as_deref(), valid_range.as_deref())
}

// ── Device adoption (WiFi SoftAP setup) ──────────────────────────────────────
//
// The algorithmic half of putting a reset device onto a network from its own
// setup AP. The conversations are I/O and belong to Dart; what crosses here is
// the same kind of thing the rest of the API moves — bytes and strings computed
// from the spec's rules, testable without a device. The LIFX SoftAP primitives
// live above (`build_lifx_get_access_points` and friends); these add the Wemo
// side (SOAP), and the softap-profile extraction both families share for the
// "a setup network is nearby" hint.

/// One spec's softap setup method — the catalogue's answer to "what setup
/// networks exist and where does the device answer on them".
#[derive(Debug, Clone)]
pub struct SoftApProfileDto {
    /// `device.name` — what the adopt UI calls the family.
    pub spec_name: String,
    /// `device.category`, for the icon.
    pub category: Option<String>,
    /// `softap_soap`, `softap_udp`, `softap_http` — what the flow dispatches on.
    pub method_type: String,
    /// Case-insensitive SSID prefix of the setup AP.
    pub ssid_prefix: String,
    pub ssid_examples: Vec<String>,
    /// True when the setup AP takes no passphrase; absent when the spec does
    /// not say.
    pub open_network: Option<bool>,
    /// Where the device answers on its own AP, when documented.
    pub gateway_ip: Option<String>,
    /// Documented port first, then the probe list, deduplicated in order.
    pub ports: Vec<u16>,
    /// Where the setup AP's own passphrase comes from, in the spec's words
    /// ("Compile-time default wled1234"). Absent when the spec does not say.
    pub passphrase_source: Option<String>,
    /// How the home network's passphrase is protected on its way to the
    /// device (`softap.credential_encryption.algorithm`). `none` means the
    /// spec says it crosses in the clear; absent means the spec is silent.
    pub credential_encryption: Option<String>,
    /// The spec's own account of that protection, or the lack of it.
    pub credential_encryption_notes: Option<String>,
}

/// Every softap setup method the given specs declare, catalogue order. Specs
/// that fail to parse are skipped — the watcher must not lose Wemo because a
/// different spec broke.
///
/// Another catalogue sweep, so it stays off the spec cache for the reason
/// [`load_device_spec`] gives: one pass over every spec would clear the cache
/// out from under whatever the app is actually polling.
///
/// The app asks [`super::spec_handle::CatalogueHandle::soft_ap_profiles`]
/// instead, which crosses indices rather than megabytes of YAML and re-parses
/// nothing; this by-YAML door stays for tests and codec fakes.
pub fn soft_ap_profiles(spec_yamls: Vec<String>) -> Vec<SoftApProfileDto> {
    let specs: Vec<DeviceSpec> = spec_yamls
        .iter()
        .filter_map(|yaml| parse_device_spec(yaml).ok())
        .collect();
    soft_ap_profiles_over(specs.iter())
}

/// [`soft_ap_profiles`] over specs already parsed — the one body both doors
/// run.
pub(crate) fn soft_ap_profiles_over<'a>(
    specs: impl Iterator<Item = &'a DeviceSpec>,
) -> Vec<SoftApProfileDto> {
    crate::spec::setup::soft_ap_profiles(specs)
        .into_iter()
        .map(|p| SoftApProfileDto {
            spec_name: p.spec_name,
            category: p.category,
            method_type: p.method_type,
            ssid_prefix: p.ssid_prefix,
            ssid_examples: p.ssid_examples,
            open_network: p.open_network,
            gateway_ip: p.gateway_ip,
            ports: p.ports,
            passphrase_source: p.passphrase_source,
            credential_encryption: p.credential_encryption,
            credential_encryption_notes: p.credential_encryption_notes,
        })
        .collect()
}

/// One spec's `ble_provisioning` setup method — the answer to "which devices
/// are set up over Bluetooth instead of from a setup network, and what does one
/// advertise as while it waits".
#[derive(Debug, Clone)]
pub struct BleProvisioningProfileDto {
    /// `device.name` — what the adopt UI calls the family.
    pub spec_name: String,
    /// `device.category`, for the icon.
    pub category: Option<String>,
    /// The name the device advertises while it is waiting to be set up.
    pub advertised_name: String,
    /// True when the advertised name is compared whole — the schema's
    /// default, and the fallback for a match rule this build does not
    /// recognize. False only when the spec explicitly says `prefix`.
    pub exact_name: bool,
    /// The setup service and characteristics, when the spec names them.
    pub service_uuid: Option<String>,
    pub write_characteristic: Option<String>,
    pub read_characteristic: Option<String>,
    /// The MTU the vendor app negotiates, when the spec's `timing` says.
    pub mtu: Option<u16>,
}

/// Every BLE-provisioning setup method the given specs declare, catalogue
/// order — the Bluetooth half of the adopt screen's device list, so a second
/// such family is a spec, not a hand-written card.
///
/// Same whole-catalogue sweep caveat as [`soft_ap_profiles`]: specs that fail
/// to parse are skipped, and the pass stays off the spec cache.
///
/// The app asks
/// [`super::spec_handle::CatalogueHandle::ble_provisioning_profiles`] instead.
pub fn ble_provisioning_profiles(spec_yamls: Vec<String>) -> Vec<BleProvisioningProfileDto> {
    let specs: Vec<DeviceSpec> = spec_yamls
        .iter()
        .filter_map(|yaml| parse_device_spec(yaml).ok())
        .collect();
    ble_provisioning_profiles_over(specs.iter())
}

/// [`ble_provisioning_profiles`] over specs already parsed — the one body
/// both doors run.
pub(crate) fn ble_provisioning_profiles_over<'a>(
    specs: impl Iterator<Item = &'a DeviceSpec>,
) -> Vec<BleProvisioningProfileDto> {
    crate::spec::setup::ble_provisioning_profiles(specs)
        .into_iter()
        .map(|p| BleProvisioningProfileDto {
            spec_name: p.spec_name,
            category: p.category,
            advertised_name: p.advertised_name,
            exact_name: p.name_match == crate::spec::setup::NameMatch::Exact,
            service_uuid: p.service_uuid,
            write_characteristic: p.write_characteristic,
            read_characteristic: p.read_characteristic,
            mtu: p.mtu,
        })
        .collect()
}

/// Whether an advertised BLE name is any profile's setup-mode peripheral; the
/// index of the first profile it matches, else null. The exact/prefix rule is
/// the spec's, applied case-insensitively.
pub fn match_ble_provisioning_name(
    profiles: Vec<BleProvisioningProfileDto>,
    advertised_name: String,
) -> Option<u32> {
    profiles
        .iter()
        .position(|p| {
            crate::spec::setup::advertised_name_matches(
                &p.advertised_name,
                if p.exact_name {
                    crate::spec::setup::NameMatch::Exact
                } else {
                    crate::spec::setup::NameMatch::Prefix
                },
                &advertised_name,
            )
        })
        .map(|i| i as u32)
}

/// Whether `ssid` looks like any profile's setup AP; the index of the first
/// profile it matches, else null. The prefix rule is the spec's:
/// case-insensitive, anchored at the start.
pub fn match_soft_ap_ssid(profiles: Vec<SoftApProfileDto>, ssid: String) -> Option<u32> {
    profiles
        .iter()
        .position(|p| crate::spec::setup::ssid_matches_prefix(&p.ssid_prefix, &ssid))
        .map(|i| i as u32)
}

// ── Setup / troubleshooting instructions ────────────────────────────────────
// The prose half of `device.setup`, shaped for the UI to render when a connect
// fails: how to pair, why it might not, how to factory reset, how to rejoin. The
// caller finds the right spec (the scan matcher's `spec_index` recovers it) and
// asks for that one spec's instructions — no whole-catalogue marshalling.

/// One `action`/`actor`/`expect` triple from a setup or reset step list.
#[derive(Debug, Clone)]
pub struct SetupStepDto {
    pub action: String,
    /// Who does it (`user` / `client`), when the spec says.
    pub actor: Option<String>,
    /// What confirms it worked, when the spec says.
    pub expect: Option<String>,
}

/// A `symptom` + its likely `causes` — the "it won't connect" list.
#[derive(Debug, Clone)]
pub struct TroubleshootingDto {
    pub symptom: String,
    pub causes: Vec<String>,
}

/// One phase of a multi-phase route — `setup.methods[].stages[]`. Not a
/// choice: every stage of its method happens, in order. Deliberately flat
/// (the schema forbids nesting), so the DTO cannot recurse.
#[derive(Debug, Clone)]
pub struct SetupStageDto {
    /// What the phase is called — "Get the bridge onto the LAN".
    pub name: Option<String>,
    /// `wired`, `button_pairing`, … — the phase's own mechanism.
    pub method_type: Option<String>,
    pub description: Option<String>,
    pub steps: Vec<SetupStepDto>,
    pub troubleshooting: Vec<TroubleshootingDto>,
}

/// One `setup.methods[]` entry as human-readable prose.
#[derive(Debug, Clone)]
pub struct SetupMethodDto {
    /// `ble_direct`, `button_pairing`, … — labels the method's mechanism.
    pub method_type: Option<String>,
    /// What a person chooses by ("HomeKit pairing with the app's 8-digit
    /// code"). Present whenever the spec lists more than one route.
    pub name: Option<String>,
    /// `primary` / `alternative` / `variant` / `historical`. Methods arrive
    /// already sorted into that reading order; the role is here so a UI can
    /// label a route that only applies to older hardware or a dead cloud.
    pub role: Option<String>,
    pub description: Option<String>,
    /// The single-phase body — empty when the route is staged.
    pub steps: Vec<SetupStepDto>,
    /// The multi-phase body — consecutive phases of this one route.
    pub stages: Vec<SetupStageDto>,
    pub troubleshooting: Vec<TroubleshootingDto>,
}

/// One named thing to do at the hardware — a factory reset, or the
/// pairing block's pairing-mode and unpair procedures, which share the shape.
#[derive(Debug, Clone)]
pub struct FactoryResetProcedureDto {
    pub name: String,
    pub hold_seconds: Option<u32>,
    /// How many presses, when the procedure counts them.
    pub press_count: Option<u32>,
    pub indicator: Option<String>,
    /// `Some(false)` when nobody has run it on real hardware yet.
    pub verified: Option<bool>,
    pub steps: Vec<SetupStepDto>,
}

/// `setup.factory_reset` — what a reset clears and how to trigger it.
#[derive(Debug, Clone)]
pub struct FactoryResetDto {
    pub effect: Option<String>,
    pub procedures: Vec<FactoryResetProcedureDto>,
}

/// `setup.rejoin` — whether a dropped device reconnects in place, and why it
/// usually dropped.
#[derive(Debug, Clone)]
pub struct RejoinDto {
    pub in_place_supported: Option<bool>,
    pub requires_factory_reset: Option<bool>,
    pub notes: Option<String>,
}

/// `device.pairing.pin` — the passkey or PIN, when one is involved.
#[derive(Debug, Clone)]
pub struct PairingPinDto {
    /// `fixed_default`, `printed_label`, `device_screen`, `vendor_app`,
    /// `derived`, `user_chosen` or `unknown`.
    pub source: Option<String>,
    /// The PIN itself — only for a product-wide `fixed_default`.
    pub value: Option<String>,
    pub length: Option<u32>,
    pub notes: Option<String>,
}

/// `device.pairing.exclusivity` — whether a second client is shut out.
#[derive(Debug, Clone)]
pub struct PairingExclusivityDto {
    pub single_connection: Option<bool>,
    pub single_bond: Option<bool>,
    pub recovery: Option<String>,
    pub notes: Option<String>,
}

/// `device.pairing.enter_pairing_mode` — what makes the device pairable.
#[derive(Debug, Clone)]
pub struct PairingModeDto {
    pub required: Option<bool>,
    pub window_seconds: Option<u32>,
    pub advertised_name: Option<String>,
    pub indicator: Option<String>,
    pub procedures: Vec<FactoryResetProcedureDto>,
    pub notes: Option<String>,
}

/// `device.pairing.unpair` — how a remembered client is forgotten.
#[derive(Debug, Clone)]
pub struct UnpairDto {
    pub supported: Option<bool>,
    pub requires_factory_reset: Option<bool>,
    pub clears: Option<String>,
    pub procedures: Vec<FactoryResetProcedureDto>,
    pub notes: Option<String>,
}

/// `device.pairing` — whether a client must pair or bond before the device
/// answers (on Wi-Fi: how a client gets authorised), and what a person does
/// at the hardware for that. `unknown` tri-states arrive as `None`.
#[derive(Debug, Clone)]
pub struct PairingDto {
    pub required: Option<bool>,
    pub confidence: Option<String>,
    pub security_mode: Option<String>,
    pub bonding: Option<String>,
    pub pin: Option<PairingPinDto>,
    pub exclusivity: Option<PairingExclusivityDto>,
    pub enter_pairing_mode: Option<PairingModeDto>,
    pub unpair: Option<UnpairDto>,
    pub notes: Option<String>,
}

/// One spec's `device.setup` block, rendered-ready, with the `device.pairing`
/// block beside it.
#[derive(Debug, Clone)]
pub struct SetupInstructionsDto {
    pub notes: Option<String>,
    pub methods: Vec<SetupMethodDto>,
    pub factory_reset: Option<FactoryResetDto>,
    pub rejoin: Option<RejoinDto>,
    pub pairing: Option<PairingDto>,
}

impl From<crate::spec::setup::SetupStep> for SetupStepDto {
    fn from(s: crate::spec::setup::SetupStep) -> Self {
        SetupStepDto {
            action: s.action,
            actor: s.actor,
            expect: s.expect,
        }
    }
}

impl From<crate::spec::setup::Troubleshooting> for TroubleshootingDto {
    fn from(t: crate::spec::setup::Troubleshooting) -> Self {
        TroubleshootingDto {
            symptom: t.symptom,
            causes: t.causes,
        }
    }
}

impl From<crate::spec::setup::FactoryResetProcedure> for FactoryResetProcedureDto {
    fn from(p: crate::spec::setup::FactoryResetProcedure) -> Self {
        FactoryResetProcedureDto {
            name: p.name,
            hold_seconds: p.hold_seconds,
            press_count: p.press_count,
            indicator: p.indicator,
            verified: p.verified,
            steps: p.steps.into_iter().map(Into::into).collect(),
        }
    }
}

impl From<crate::spec::setup::PairingBlock> for PairingDto {
    fn from(p: crate::spec::setup::PairingBlock) -> Self {
        PairingDto {
            required: p.required,
            confidence: p.confidence,
            security_mode: p.security_mode,
            bonding: p.bonding,
            pin: p.pin.map(|pin| PairingPinDto {
                source: pin.source,
                value: pin.value,
                length: pin.length,
                notes: pin.notes,
            }),
            exclusivity: p.exclusivity.map(|e| PairingExclusivityDto {
                single_connection: e.single_connection,
                single_bond: e.single_bond,
                recovery: e.recovery,
                notes: e.notes,
            }),
            enter_pairing_mode: p.enter_pairing_mode.map(|m| PairingModeDto {
                required: m.required,
                window_seconds: m.window_seconds,
                advertised_name: m.advertised_name,
                indicator: m.indicator,
                procedures: m.procedures.into_iter().map(Into::into).collect(),
                notes: m.notes,
            }),
            unpair: p.unpair.map(|u| UnpairDto {
                supported: u.supported,
                requires_factory_reset: u.requires_factory_reset,
                clears: u.clears,
                procedures: u.procedures.into_iter().map(Into::into).collect(),
                notes: u.notes,
            }),
            notes: p.notes,
        }
    }
}

impl From<crate::spec::setup::SetupInstructions> for SetupInstructionsDto {
    fn from(s: crate::spec::setup::SetupInstructions) -> Self {
        SetupInstructionsDto {
            notes: s.notes,
            methods: s
                .methods
                .into_iter()
                .map(|m| SetupMethodDto {
                    method_type: m.method_type,
                    name: m.name,
                    role: m.role,
                    description: m.description,
                    steps: m.steps.into_iter().map(Into::into).collect(),
                    stages: m
                        .stages
                        .into_iter()
                        .map(|stage| SetupStageDto {
                            name: stage.name,
                            method_type: stage.method_type,
                            description: stage.description,
                            steps: stage.steps.into_iter().map(Into::into).collect(),
                            troubleshooting: stage
                                .troubleshooting
                                .into_iter()
                                .map(Into::into)
                                .collect(),
                        })
                        .collect(),
                    troubleshooting: m.troubleshooting.into_iter().map(Into::into).collect(),
                })
                .collect(),
            factory_reset: s.factory_reset.map(|fr| FactoryResetDto {
                effect: fr.effect,
                procedures: fr.procedures.into_iter().map(Into::into).collect(),
            }),
            rejoin: s.rejoin.map(|r| RejoinDto {
                in_place_supported: r.in_place_supported,
                requires_factory_reset: r.requires_factory_reset,
                notes: r.notes,
            }),
            pairing: s.pairing.map(Into::into),
        }
    }
}

/// The renderable `device.setup` instructions for one spec, or null when the
/// spec carries none (or fails to parse). Fed the single YAML the caller
/// resolved for a device — on a connect failure, the scan matcher's best
/// `spec_index` — so it can show "how to connect / why it won't / how to reset"
/// without any device present.
pub fn setup_instructions(spec_yaml: String) -> Option<SetupInstructionsDto> {
    let spec = parse_device_spec(&spec_yaml).ok()?;
    setup_instructions_with_spec(&spec)
}

/// [`setup_instructions`] over a spec already parsed — the one body both it
/// and [`crate::api::spec_handle::CatalogueHandle::setup_instructions`] run,
/// so the two doors cannot disagree.
#[frb(ignore)]
pub(crate) fn setup_instructions_with_spec(spec: &DeviceSpec) -> Option<SetupInstructionsDto> {
    crate::spec::setup::setup_instructions(spec).map(SetupInstructionsDto::from)
}

/// One credential attempt: the request to POST, and which encryption variant
/// built it.
///
/// The label travels with the request because the device never says which
/// variant it liked — it simply fails to join — so the only way a log (or a
/// bug report) can name the one that finally worked is for the renderer to
/// say which one it is handing over. `method` is `None` for the open-network
/// attempt, which carries no encrypted passphrase at all.
#[derive(Debug, Clone)]
pub struct WemoConnectAttemptDto {
    /// The keydata layout that encrypted the passphrase: 1, 2 or 3. `None` on
    /// an open network, where the spec's rule is to send an empty password.
    pub method: Option<u8>,
    /// Whether the four-hex-digit length suffix was appended (the variant's
    /// other half — the same method with and without it are different sends).
    pub add_lengths: bool,
    /// The rendered `ConnectHomeNetwork`, ready to POST.
    pub request: SoapRequestDto,
}

/// Every `ConnectHomeNetwork` request worth sending to join `ssid`, rendered
/// and ready to POST — the Wemo counterpart of `render_lifx_set_access_point`.
///
/// This is where the Wemo credential-send is assembled in full: the passphrase
/// is encrypted (every variant of the spec's sweep, in order) and each attempt
/// is rendered into a SOAP request through the same `setup_connect_home_network`
/// command the catalogue publishes. The caller POSTs each in turn until one
/// joins — it owns only the socket and the poll, never the crypto or the XML,
/// exactly as control's `render_network_command` leaves it.
///
/// An open network (`encrypt` NONE / `auth` OPEN) yields a single request with
/// an empty password and no encryption; `meta_info` is then unused. For a
/// secured network `meta_info` is the raw `GetMetaInfo` reply. Fails when the
/// passphrase is outside the device's documented bounds (under 8 characters is
/// terminal), before any network I/O.
// One flat argument list per credential input, mirrored across the FFI boundary
// — a params struct would only move the same fields behind another type.
#[allow(clippy::too_many_arguments)]
pub fn render_wemo_connect_requests(
    spec_yaml: String,
    meta_info: String,
    ssid: String,
    auth: String,
    encrypt: String,
    channel: String,
    passphrase: String,
    // From the device's own setup.xml: `rtos=1` without `iot=1` selects the
    // method-2 password layout, so those units get it tried first instead of
    // burning a full join-poll on method 1. Absent (older firmware, an
    // unparsed description) leaves the ordinary method-1-first order.
    rtos: Option<i64>,
    iot: Option<i64>,
) -> anyhow::Result<Vec<WemoConnectAttemptDto>> {
    use std::collections::BTreeMap;
    let spec = crate::protocol::dispatch::parse_or_cached(&spec_yaml)?;
    let is_open = encrypt.eq_ignore_ascii_case("NONE") || auth.eq_ignore_ascii_case("OPEN");

    let render = |password: &str, auth: &str, encrypt: &str| -> anyhow::Result<SoapRequestDto> {
        let values: BTreeMap<String, String> = [
            ("ssid", ssid.as_str()),
            ("auth", auth),
            ("password", password),
            ("encrypt", encrypt),
            ("channel", channel.as_str()),
        ]
        .into_iter()
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect();
        Ok(SoapRequestDto::from(crate::protocol::soap::render_request(
            &spec,
            "setup_connect_home_network",
            &values,
        )?))
    };

    if is_open {
        // The spec's open-network rule: auth OPEN, encrypt NONE, empty password.
        return Ok(vec![WemoConnectAttemptDto {
            method: None,
            add_lengths: false,
            request: render("", "OPEN", "NONE")?,
        }]);
    }
    crate::protocol::wemo_setup::password_candidates(&meta_info, &passphrase, rtos, iot)?
        .into_iter()
        .map(|c| {
            Ok(WemoConnectAttemptDto {
                method: Some(c.method),
                add_lengths: c.add_lengths,
                request: render(&c.password, &auth, &encrypt)?,
            })
        })
        .collect()
}

/// The join state a Wemo `GetNetworkStatus` code names — the protocol's own
/// vocabulary, kept in Rust with the rest of the Wemo semantics rather than
/// re-spelled at each caller.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WemoJoinStatus {
    /// 0 — still trying. Keep polling.
    Connecting,
    /// 1 — connected. Terminal success.
    Connected,
    /// 2 — rejected because the passphrase is under 8 characters. Terminal.
    Rejected,
    /// 3 — handshaking. Usually becomes Connected within a few seconds.
    Handshaking,
    /// Anything else the device might answer.
    Unknown,
}

/// Interpret a `GetNetworkStatus` reply's `NetworkStatus` value.
pub fn wemo_network_status(code: String) -> WemoJoinStatus {
    match code.trim() {
        "0" => WemoJoinStatus::Connecting,
        "1" => WemoJoinStatus::Connected,
        "2" => WemoJoinStatus::Rejected,
        "3" => WemoJoinStatus::Handshaking,
        _ => WemoJoinStatus::Unknown,
    }
}

/// One network out of a Wemo `GetApList` reply.
#[derive(Debug, Clone)]
pub struct WemoAccessPointDto {
    pub ssid: String,
    /// Verbatim — it goes back verbatim as the `channel` argument.
    pub channel: String,
    /// `WPA2PSK`, `OPEN`, … or `Unknown`: the device saying it cannot express
    /// that network's security (WPA3 appears this way).
    pub auth: String,
    /// `AES`, `NONE`, `TKIPAES`; absent when the auth was `Unknown`.
    pub encrypt: Option<String>,
    /// False for the `Unknown` marker — the remedy is a WPA2 SSID, not a retry.
    pub joinable: bool,
    /// Open networks take `auth=OPEN, encrypt=NONE` and an empty password,
    /// skipping the encryption entirely.
    pub is_open: bool,
}

/// Parse a Wemo `GetApList` reply by the spec's rules: skip the header line,
/// split on `|`, the LAST column is `AUTHMODE/CIPHER`.
pub fn parse_wemo_ap_list(ap_list: String) -> Vec<WemoAccessPointDto> {
    crate::protocol::wemo_setup::parse_ap_list(&ap_list)
        .into_iter()
        .map(|ap| WemoAccessPointDto {
            is_open: ap.is_open(),
            ssid: ap.ssid,
            channel: ap.channel,
            auth: ap.auth,
            encrypt: ap.encrypt,
            joinable: ap.joinable,
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_fixtures::vendored_yaml;

    const TEST_YAML: &str = r#"
device:
  name: "Test Bulb"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
  identification:
    local_name_prefix: "TEST_"
    service_uuids:
      - "0000fff0-0000-1000-8000-00805f9b34fb"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write"]
        commands:
          power_on:
            description: "Turn on"
            value: [0x01, 0x01]
      - uuid: "0000fff2-0000-1000-8000-00805f9b34fb"
        name: "Status"
        properties: ["read", "notify"]
        format:
          - offset: 0
            length: 1
            name: "power_state"
            type: "bool"
          - offset: 1
            length: 1
            name: "brightness"
            type: "uint8"
"#;

    /// Spec commands/parameters are stored in IndexMaps that preserve YAML
    /// declaration order, and the DTO boundary must carry that order through
    /// to the UI untouched — the assertions below check declaration order,
    /// nothing sorted and nothing reconstructed from the template.
    /// Deliberately adversarial ordering, and deliberately wide.
    ///
    /// The six commands are declared in an order that is neither alphabetical
    /// nor reverse-alphabetical, and set_color's five parameters are declared
    /// blue, red, green, unused, gamma — NOT the order the template references
    /// them, and including two the template never mentions. Anything that
    /// sorts, or that reconstructs order from the template, gets a different
    /// answer than the spec author wrote.
    ///
    /// The width matters as much as the shuffle: with two or three entries a
    /// regression to `HashMap` would still land on the expected order often
    /// enough to flake rather than fail. Six commands is 720 permutations and
    /// five parameters is 120, so losing document order fails every run.
    const ORDERING_YAML: &str = r#"
device:
  name: "Ordering"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write"]
        commands:
          set_color:
            description: "Set RGB"
            template: [0x03, "{red}", "{green}", "{blue}"]
            parameters:
              blue: { type: "uint8", min: 0, max: 255 }
              red: { type: "uint8", min: 0, max: 255 }
              green: { type: "uint8", min: 0, max: 255 }
              unused: { type: "uint8", min: 0, max: 255 }
              gamma: { type: "uint8", min: 0, max: 255 }
          power_on:
            description: "On"
            value: [0x01, 0x01]
          power_off:
            description: "Off"
            value: [0x01, 0x00]
          zone_reset:
            description: "Reset zones"
            value: [0x04, 0x00]
          alarm_test:
            description: "Test the alarm"
            value: [0x05, 0x01]
          fade_stop:
            description: "Stop fading"
            value: [0x06, 0x00]
"#;

    #[test]
    fn commands_and_parameters_keep_declaration_order() {
        let dto = load_device_spec(ORDERING_YAML.into()).unwrap();
        let commands = &dto.services[0].characteristics[0].commands;

        let names: Vec<&str> = commands.iter().map(|c| c.name.as_str()).collect();
        assert_eq!(
            names,
            [
                "set_color",
                "power_on",
                "power_off",
                "zone_reset",
                "alarm_test",
                "fade_stop"
            ],
            "commands must come back in the order the YAML declares them"
        );

        let set_color = commands.iter().find(|c| c.name == "set_color").unwrap();
        let params: Vec<&str> = set_color
            .parameters
            .iter()
            .map(|p| p.name.as_str())
            .collect();
        assert_eq!(
            params,
            ["blue", "red", "green", "unused", "gamma"],
            "parameters must come back in declaration order — not sorted, and \
             not reconstructed from the template (which would say red, green, \
             blue and could not place `unused`/`gamma` at all)"
        );
    }

    /// Order has to be stable across processes too, not just within one: the
    /// bug this guards against was a hash seed leaking into the UI, which only
    /// shows up as a *different* order on the next launch.
    #[test]
    fn ordering_is_stable_across_repeated_parses() {
        let baseline = load_device_spec(ORDERING_YAML.into()).unwrap();
        let expected: Vec<String> = baseline.services[0].characteristics[0]
            .commands
            .iter()
            .map(|c| c.name.clone())
            .collect();

        for _ in 0..16 {
            let again = load_device_spec(ORDERING_YAML.into()).unwrap();
            let names: Vec<String> = again.services[0].characteristics[0]
                .commands
                .iter()
                .map(|c| c.name.clone())
                .collect();
            assert_eq!(names, expected);
        }
    }

    /// The bundled spec the mock devices match, read from the app's real asset
    /// directory. A synthetic YAML can drift from what actually ships; this
    /// pins the order a user sees on the device screen.
    #[test]
    fn bundled_example_bulb_keeps_declaration_order() {
        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .expect("rust crate should have a parent repo dir")
            .join("vendor/protocol-specs/device-specs/examples/example-bulb.yaml");
        let yaml = std::fs::read_to_string(&path)
            .unwrap_or_else(|e| panic!("reading {}: {e}", path.display()));

        let dto = load_device_spec(yaml).unwrap();
        let control = dto
            .services
            .iter()
            .find(|s| s.name == "Control Service")
            .expect("example-bulb declares a Control Service");
        let command_char = control
            .characteristics
            .iter()
            .find(|c| c.name == "Command")
            .expect("Control Service declares a Command characteristic");

        let names: Vec<&str> = command_char
            .commands
            .iter()
            .map(|c| c.name.as_str())
            .collect();
        assert_eq!(
            names,
            ["power_on", "power_off", "set_brightness", "set_color"],
            "must match the order example-bulb.yaml declares"
        );

        let set_color = command_char
            .commands
            .iter()
            .find(|c| c.name == "set_color")
            .unwrap();
        let params: Vec<&str> = set_color
            .parameters
            .iter()
            .map(|p| p.name.as_str())
            .collect();
        assert_eq!(params, ["red", "green", "blue"]);

        // Format fields are a Vec in the spec, so they were already ordered;
        // assert it so a future refactor cannot quietly reorder them either.
        let status = control
            .characteristics
            .iter()
            .find(|c| c.name == "Status")
            .expect("Control Service declares a Status characteristic");
        let fields: Vec<&str> = status
            .format_fields
            .iter()
            .map(|f| f.name.as_str())
            .collect();
        assert_eq!(
            fields,
            ["power_state", "brightness", "red", "green", "blue"]
        );
    }

    #[test]
    fn load_spec_dto() {
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        assert_eq!(dto.device_name, "Test Bulb");
        assert_eq!(dto.manufacturer_status, "abandoned");
        assert_eq!(dto.protocol, "ble");
        assert_eq!(dto.services.len(), 1);
        assert_eq!(dto.services[0].characteristics.len(), 2);

        let cmd_char = &dto.services[0].characteristics[0];
        assert!(cmd_char.can_write);
        assert!(!cmd_char.can_read);
        assert_eq!(cmd_char.commands.len(), 1);
        assert_eq!(cmd_char.commands[0].name, "power_on");
        assert!(cmd_char.commands[0].is_fixed);
        // A command that declares neither key is not advanced, and its
        // parameters carry no transform/auto metadata.
        assert!(!cmd_char.commands[0].advanced);
        assert_eq!(cmd_char.commands[0].advanced_reason, None);
    }

    #[test]
    fn local_access_software_and_client_hosted_services_cross_the_dto() {
        let yaml = r#"
device:
  name: "Hosted Test"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  integration: "identify_only"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Device Service"
    characteristics: []
local_access:
  status: "native"
  summary: "Driven by community software."
  software:
    - name: "smartthings-local"
      vendor: "Community"
      url: "https://github.com/QuiteYellow/SmartThings-Local"
      role: "controller"
      language: "Python"
      license: "MIT"
      covers: "OCF over DTLS"
      transcribed: false
      notes: "Protocol library."
client_hosted_services:
  - uuid: "00001805-0000-1000-8000-00805f9b34fb"
    name: "Current Time Service (on the phone)"
    requirement: "optional"
    link: "client_connects"
    advertised: true
    characteristics:
      - uuid: "00002a2b-0000-1000-8000-00805f9b34fb"
        name: "Current Time"
        properties: ["read"]
        notes: "Read by the device."
"#;
        let dto = load_device_spec(yaml.into()).unwrap();
        assert_eq!(dto.local_access_status.as_deref(), Some("native"));
        assert_eq!(dto.local_access_software.len(), 1);
        let software = &dto.local_access_software[0];
        assert_eq!(software.name, "smartthings-local");
        assert_eq!(software.role, "controller");
        assert_eq!(software.language.as_deref(), Some("Python"));
        assert_eq!(software.transcribed, Some(false));
        assert_eq!(software.notes.as_deref(), Some("Protocol library."));

        // The phone-hosted service is described for the setup surface but is
        // never one of the device's own GATT services.
        assert_eq!(dto.client_hosted_services.len(), 1);
        assert_eq!(
            dto.client_hosted_services[0].requirement.as_deref(),
            Some("optional")
        );
        assert_eq!(dto.client_hosted_services[0].characteristics.len(), 1);
        assert_eq!(dto.services.len(), 1);
        assert_eq!(dto.services[0].uuid, "0000fff0-0000-1000-8000-00805f9b34fb");
    }

    #[test]
    fn a_malformed_client_hosted_service_entry_does_not_lose_the_spec() {
        let yaml = r#"
device:
  name: "Hosted Partial"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
services: []
client_hosted_services:
  - {name: "missing a uuid"}
  - uuid: "00001805-0000-1000-8000-00805f9b34fb"
    name: "Current Time Service"
    requirement: "required"
    characteristics:
      - {uuid: "00002a2b-0000-1000-8000-00805f9b34fb", name: "Current Time", properties: ["read"]}
"#;
        let dto = load_device_spec(yaml.into()).expect("the spec still loads");
        assert_eq!(dto.client_hosted_services.len(), 1);
        assert_eq!(dto.client_hosted_services[0].name, "Current Time Service");
    }

    /// The new parameter/command semantics must cross the DTO boundary
    /// verbatim: the UI renders a speed slider in km/h and hides the
    /// checksum byte from the user entirely based on these fields.
    const TREADMILL_YAML: &str = r#"
device:
  name: "Test Treadmill"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write"]
        commands:
          set_speed:
            description: "Set belt speed"
            template: [0xF7, 0xA2, 0x01, "{speed}", "{checksum}", 0xFD]
            parameters:
              speed:
                type: "uint8"
                min: 0
                max: 60
                scale: 0.1
                unit: "km/h"
              checksum:
                type: "uint8"
                auto: "checksum"
          calibrate:
            description: "Calibrate the belt"
            value: [0xF7, 0xC1, 0x01]
            advanced: true
            advanced_reason: "Recalibrates the belt; step off first."
"#;

    #[test]
    fn parameter_semantics_and_auto_role_reach_the_dto() {
        let dto = load_device_spec(TREADMILL_YAML.into()).unwrap();
        let commands = &dto.services[0].characteristics[0].commands;
        let set_speed = commands.iter().find(|c| c.name == "set_speed").unwrap();

        let speed = set_speed
            .parameters
            .iter()
            .find(|p| p.name == "speed")
            .unwrap();
        assert_eq!(speed.value_type, "uint8");
        assert_eq!(speed.min, Some(0.0));
        assert_eq!(speed.max, Some(60.0));
        assert_eq!(speed.scale, Some(0.1));
        assert_eq!(speed.value_offset, None);
        assert_eq!(speed.unit.as_deref(), Some("km/h"));
        assert_eq!(speed.default, None);
        assert_eq!(speed.auto, None, "a caller-owned parameter has no role");

        let checksum = set_speed
            .parameters
            .iter()
            .find(|p| p.name == "checksum")
            .unwrap();
        assert_eq!(
            checksum.auto.as_deref(),
            Some("checksum"),
            "the UI hides the checksum byte based on this"
        );

        // The defaults applied on the Rust side must not leak phantom
        // metadata into the DTO.
        assert!(!set_speed.advanced);
        assert_eq!(set_speed.advanced_reason, None);
    }

    /// A `values` code table is nine catalogue parameters' way of saying
    /// "these are the only values that mean anything". Dropped, each drew a
    /// 0..255 slider over a two- or four-value switch; read, it is the same
    /// choice `allowed`/`labels` describes, so it crosses the FFI in the one
    /// pair the control surface already draws.
    #[test]
    fn a_values_code_table_reaches_the_dto_as_a_labelled_choice() {
        const CODED: &str = r#"
device:
  name: "Coded Strip"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff3-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write"]
        commands:
          set_light_on_off:
            description: "Power"
            template: [0x7E, 0x00, 0x04, "{state}"]
            parameters:
              state:
                type: uint8
                description: "0 off, 1 on."
                values:
                  0: "off"
                  1: "on"
"#;
        let dto = load_device_spec(CODED.into()).unwrap();
        let state = dto.services[0].characteristics[0].commands[0]
            .parameters
            .iter()
            .find(|p| p.name == "state")
            .expect("the parameter reaches the DTO");
        assert_eq!(state.allowed, Some(vec![0, 1]));
        assert_eq!(
            state.labels,
            Some(vec!["off".to_string(), "on".to_string()]),
            "a choice the user can read, not two raw numbers"
        );
        assert_eq!(
            state.description.as_deref(),
            Some("0 off, 1 on."),
            "the spec's own sentence about the parameter"
        );
    }

    #[test]
    fn advanced_command_flags_reach_the_dto() {
        let dto = load_device_spec(TREADMILL_YAML.into()).unwrap();
        let commands = &dto.services[0].characteristics[0].commands;
        let calibrate = commands.iter().find(|c| c.name == "calibrate").unwrap();
        assert!(calibrate.advanced);
        assert_eq!(
            calibrate.advanced_reason.as_deref(),
            Some("Recalibrates the belt; step off first.")
        );
    }

    #[test]
    fn match_by_name_prefix_only() {
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        let results = match_device_to_spec(vec![dto], "TEST_Living_Room".into(), vec![]);
        assert_eq!(results.len(), 1);
        assert!(results[0].matched_by_name_prefix);
        assert!(results[0].matched_service_uuids.is_empty());
    }

    #[test]
    fn match_by_exact_name_is_whole_string_not_prefix() {
        const EXACT: &str = r#"
device:
  name: "Bare serial module"
  manufacturer: "Unknown"
  manufacturer_status: "unsupported"
  protocol: "ble"
  identification:
    local_names: ["HC-05", "HC-06"]
"#;
        let dto = load_device_spec(EXACT.into()).unwrap();
        // The bare default name matches (case-insensitively, like the prefix path).
        assert!(
            match_device_to_spec(vec![dto.clone()], "HC-05".into(), vec![])
                .iter()
                .any(|m| m.matched_by_name_prefix)
        );
        assert!(
            match_device_to_spec(vec![dto.clone()], "hc-06".into(), vec![])
                .iter()
                .any(|m| m.matched_by_name_prefix)
        );
        // But a configured module that only SHARES the prefix does not — the
        // whole point of local_names over local_name_prefixes.
        assert!(match_device_to_spec(vec![dto], "HC-05Foo".into(), vec![])
            .iter()
            .all(|m| !m.matched_by_name_prefix));
    }

    #[test]
    fn match_by_service_uuid_accepts_the_short_form_the_connect_path_sends() {
        // Dart's SpecMatchRequest.forServices folds every discovered UUID to
        // the short form before sending it, while the spec writes the 128-bit
        // SIG-base form. A raw compare matched neither way after connect, so
        // a spec identified by service UUID alone fell back to the raw GATT
        // browser once connected.
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        let results =
            match_device_to_spec(vec![dto.clone()], "Unknown".into(), vec!["fff0".into()]);
        assert_eq!(
            results.len(),
            1,
            "short form must match the base-form spec UUID"
        );
        assert_eq!(
            results[0].matched_service_uuids,
            vec!["0000fff0-0000-1000-8000-00805f9b34fb".to_string()],
            "the report keeps the spec's own spelling"
        );
        // Leading zeros and case on the short form are folded too.
        let results = match_device_to_spec(vec![dto], "Unknown".into(), vec!["0000FFF0".into()]);
        assert_eq!(results.len(), 1);
    }

    #[test]
    fn match_by_service_uuid_only() {
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        // Advertised UUID uses uppercase to exercise the case-insensitive
        // intersection, then assert the returned form is lowercased.
        let results = match_device_to_spec(
            vec![dto],
            "Unknown".into(),
            vec!["0000FFF0-0000-1000-8000-00805F9B34FB".into()],
        );
        assert_eq!(results.len(), 1);
        assert!(!results[0].matched_by_name_prefix);
        assert_eq!(
            results[0].matched_service_uuids,
            vec!["0000fff0-0000-1000-8000-00805f9b34fb".to_string()]
        );
    }

    #[test]
    fn match_on_both_axes() {
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        let results = match_device_to_spec(
            vec![dto],
            "TEST_Living_Room".into(),
            vec!["0000fff0-0000-1000-8000-00805f9b34fb".into()],
        );
        assert_eq!(results.len(), 1);
        assert!(results[0].matched_by_name_prefix);
        assert_eq!(results[0].matched_service_uuids.len(), 1);
    }

    #[test]
    fn match_no_results() {
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        let results = match_device_to_spec(vec![dto], "OTHER_Device".into(), vec![]);
        assert!(results.is_empty());
    }

    /// Shared with the daniao handler's unit tests — one fixture, so an edit
    /// to the command templates or framing cannot leave one test module
    /// exercising a stale spec shape while the other passes.
    const IMAGE_SPEC_YAML: &str = include_str!("../protocol/test_specs/smartdawn_doodle.yaml");

    #[test]
    fn image_upload_feature_parses_into_dto() {
        let dto = load_device_spec(IMAGE_SPEC_YAML.into()).unwrap();
        let img = dto.image_upload.expect("image_upload feature must surface");
        assert_eq!(img.handler.as_deref(), Some("daniao_ddp"));
        assert!(img.encodable, "daniao_ddp is implemented");
        assert_eq!(img.format.as_deref(), Some("rgb888"));
        assert_eq!(img.max_width, Some(255));
        assert!(img.resolution_device_reported);
        assert!(img.animation);
        assert_eq!(img.default_frame_interval_ms, Some(200));
        assert_eq!(img.min_frame_interval_ms, None);
    }

    #[test]
    fn spec_without_image_feature_has_no_image_upload() {
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        assert!(dto.image_upload.is_none());
    }

    #[test]
    fn advertised_resolution_reads_the_declared_offsets() {
        // The JY25CUT curtain's real advertisement: company 0x61EA, width at
        // byte 4, height at byte 5 -> 0x14, 0x14 = 20x20.
        let mfd = vec![(
            0x61EAu16,
            vec![
                0x03, 0xe8, 0x00, 0x64, 0x14, 0x14, 0x00, 0x00, 0x72, 0x74, 0x00, 0x00,
            ],
        )];
        let r = advertised_resolution(IMAGE_SPEC_YAML.into(), mfd)
            .unwrap()
            .expect("resolution resolves from the advertised bytes");
        assert_eq!((r.width, r.height), (20, 20));
    }

    #[test]
    fn device_info_resolution_ffi_reads_the_captured_push() {
        // The real DeviceInfo notification DN0B88 pushes (with its 4-byte
        // fragment header), split into 20-byte notifications the way a 23-byte
        // MTU delivers it. The FFI reassembles and reads 20x20.
        let full = "dd010000f10100dd008908370000000000000d3c010000000a07302e302e302e\
                    30100418e807220536303030312a0c444e583a533130342d4a593a30bcfd0238\
                    0140144814a00142b001d3c88080f8ffffffff01b801df35d001c801e0011cea\
                    0106444e30423838f201069888e0520b888002e05da0029003a80204b80214c0\
                    0214c8029003d002c07ad8020f";
        let frame: Vec<u8> = (0..full.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&full[i..i + 2], 16).unwrap())
            .collect();
        // Re-fragment: serial 0x55, 16 frame bytes/notification behind a header.
        let payload = &frame[4..];
        let chunks: Vec<&[u8]> = payload.chunks(16).collect();
        let total = chunks.len() as u8;
        let notifications: Vec<Vec<u8>> = chunks
            .iter()
            .enumerate()
            .map(|(i, c)| {
                let mut f = vec![0x55, total, total - 1 - i as u8, 0x00];
                f.extend_from_slice(c);
                f
            })
            .collect();
        let r = device_info_resolution(notifications).expect("resolves 20x20");
        assert_eq!((r.width, r.height), (20, 20));
        // Nothing decodable -> None.
        assert!(device_info_resolution(vec![vec![0u8; 20]]).is_none());
    }

    #[test]
    fn advertised_resolution_is_none_when_signal_is_missing_or_bad() {
        let yaml = IMAGE_SPEC_YAML.to_string();
        // Wrong company id -> no match.
        assert!(
            advertised_resolution(yaml.clone(), vec![(0x1234, vec![0; 8])])
                .unwrap()
                .is_none()
        );
        // Right company, but a zero byte at the width offset is not a real size.
        assert!(advertised_resolution(
            yaml.clone(),
            vec![(0x61EA, vec![0, 0, 0, 0, 0x00, 0x14, 0, 0])]
        )
        .unwrap()
        .is_none());
        // Offset past the end of the record.
        assert!(
            advertised_resolution(yaml.clone(), vec![(0x61EA, vec![0, 0, 0])])
                .unwrap()
                .is_none()
        );
        // A spec with no resolution_advertisement never resolves one.
        let plain = yaml.replace("resolution_advertisement:", "unused_key:");
        assert!(
            advertised_resolution(plain, vec![(0x61EA, vec![0, 0, 0, 0, 20, 20])])
                .unwrap()
                .is_none()
        );
    }

    /// Each axis is held to its OWN declared bound. A shared ceiling (the
    /// larger of the two) let a wide, short panel advertise a height it
    /// cannot have, and the canvas opened that many rows tall.
    #[test]
    fn advertised_resolution_bounds_each_axis_separately() {
        let short = IMAGE_SPEC_YAML.replace("max_height: 255", "max_height: 20");
        // Height 20 is within the panel's own bound: still resolves.
        let ok = advertised_resolution(
            short.clone(),
            vec![(0x61EA, vec![0, 0, 0, 0, 200, 20, 0, 0])],
        )
        .unwrap()
        .expect("a 200x20 strip is what this spec now describes");
        assert_eq!((ok.width, ok.height), (200, 20));

        // Height 200 exceeds it — and must not be waved through on the
        // strength of the WIDTH bound being 255.
        assert!(
            advertised_resolution(short, vec![(0x61EA, vec![0, 0, 0, 0, 200, 200, 0, 0])])
                .unwrap()
                .is_none(),
            "a height above max_height is not a height"
        );
    }

    #[test]
    fn unimplemented_handler_is_declared_not_encodable() {
        let yaml = IMAGE_SPEC_YAML.replace("daniao_ddp", "no_such_handler");
        let dto = load_device_spec(yaml).unwrap();
        let img = dto.image_upload.unwrap();
        assert_eq!(img.handler.as_deref(), Some("no_such_handler"));
        assert!(!img.encodable);
    }

    #[test]
    fn encode_image_frame_routes_to_daniao() {
        // Frame 0 opens the session (ui_end_sync + doodle_start on the DDP
        // char) then streams one pixel chunk on the BIN char — 3 packets.
        let plan = encode_image_frame(IMAGE_SPEC_YAML.into(), 1, 1, vec![0x10, 0x20, 0x30], 0, 509)
            .unwrap();
        assert_eq!(plan.service_uuid, "00000074-1972-1925-3022-077119514e44");
        assert_eq!(plan.writes.len(), 3);
        assert_eq!(
            plan.writes[0].characteristic_uuid,
            "01020074-1972-1925-3022-077119514e44"
        );
        assert_eq!(
            plan.writes[2].characteristic_uuid,
            "02020074-1972-1925-3022-077119514e44"
        );
        // The BIN chunk carries the palette color for the single pixel.
        assert!(plan.writes[2].bytes.ends_with(&[0x10, 0x20, 0x30, 0x01]));
        assert_eq!(plan.next_frame_index, 3, "2 session packets + 1 chunk");
    }

    #[test]
    fn encode_image_frame_advances_index_by_packets_consumed() {
        // Frame 0 consumes 3 serials (2 session + 1 chunk); the next frame,
        // started at that index, sends only its chunk (1 serial) — advancing
        // by less would make its serial collide and corrupt reassembly.
        let img = vec![0xAB; 20 * 20 * 3];
        let first =
            encode_image_frame(IMAGE_SPEC_YAML.into(), 20, 20, img.clone(), 0, 509).unwrap();
        assert_eq!(first.next_frame_index, 3);
        let next = encode_image_frame(
            IMAGE_SPEC_YAML.into(),
            20,
            20,
            img,
            first.next_frame_index,
            509,
        )
        .unwrap();
        assert_eq!(next.writes.len(), 1, "later frames skip session open");
        assert_eq!(next.next_frame_index, 4);
    }

    #[test]
    fn encode_image_frame_unknown_handler_errors_helpfully() {
        let yaml = IMAGE_SPEC_YAML.replace("daniao_ddp", "someday_handler");
        let err = encode_image_frame(yaml, 1, 1, vec![0; 3], 0, 20).unwrap_err();
        assert!(err.to_string().contains("someday_handler"), "{err}");
    }

    #[test]
    fn encode_image_frame_without_handler_errors_helpfully() {
        let err = encode_image_frame(TEST_YAML.into(), 1, 1, vec![0; 3], 0, 20).unwrap_err();
        assert!(err.to_string().contains("no protocol_handler"), "{err}");
    }

    #[test]
    fn match_by_name_prefix_is_ascii_case_insensitive() {
        // Vendors are not consistent about advertised-name casing across
        // firmware revisions (e.g. SmartDawn "DN"/"dn" units), and the UUID
        // axis is already case-insensitive; the name axis must agree.
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        let results = match_device_to_spec(vec![dto], "test_Living_Room".into(), vec![]);
        assert_eq!(results.len(), 1);
        assert!(results[0].matched_by_name_prefix);
    }

    #[test]
    fn match_by_name_prefix_survives_multibyte_device_names() {
        // A name shorter than the prefix, or one whose bytes at the prefix
        // length fall mid-way through a multi-byte character, must be a
        // non-match — not a panic from slicing off a char boundary.
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        for name in ["TE", "T\u{00E9}st_Bulb", "\u{1F4A1}\u{1F4A1}"] {
            let results = match_device_to_spec(vec![dto.clone()], name.into(), vec![]);
            assert!(results.is_empty(), "{name:?} must not match TEST_");
        }
    }

    #[test]
    fn empty_local_name_prefix_matches_nothing() {
        // `"x".starts_with("")` is true, so an empty prefix would otherwise
        // claim every scanned device; it must behave like an absent prefix.
        let mut dto = load_device_spec(TEST_YAML.into()).unwrap();
        dto.local_name_prefixes = vec![String::new()];
        dto.service_uuids.clear(); // no UUID axis either
        let results = match_device_to_spec(vec![dto], "AnyDeviceAtAll".into(), vec![]);
        assert!(
            results.is_empty(),
            "an empty local_name_prefix must not match by name"
        );
    }

    #[test]
    fn match_returns_each_matching_spec() {
        let a = load_device_spec(TEST_YAML.into()).unwrap();
        let b = load_device_spec(TEST_YAML.into()).unwrap();
        let results = match_device_to_spec(vec![a, b], "TEST_xx".into(), vec![]);
        assert_eq!(results.len(), 2);
    }

    // ── Pre-connect (scan) matching ─────────────────────────────────────────

    /// A spec that declares all four identification axes, so each test can pick
    /// exactly the one it means to exercise.
    const SCAN_YAML: &str = r#"
device:
  name: "Test Scanner Bulb"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
  category: "light"
  identification:
    local_name_prefix: "TEST_"
    service_uuids:
      - "0000fff0-0000-1000-8000-00805f9b34fb"
    manufacturer_data:
      company_id: 961
      company_id_hex: "0x03C1"
      additional_company_ids: [89]
      description: "Descriptive keys here must not break the parse."
    mac_prefixes:
      - "C4:7C:8D"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write"]
"#;

    fn scan_identity() -> SpecIdentityDto {
        SpecIdentityDto::from(&load_device_spec(SCAN_YAML.into()).unwrap())
    }

    #[test]
    fn scan_identity_carries_the_spec_category() {
        assert_eq!(scan_identity().category.as_deref(), Some("light"));
    }

    #[test]
    fn a_scan_match_reports_the_matched_spec_category() {
        // The caller draws the device's icon from this. Reaching back through
        // `spec_index` would work too, right up until the catalogue the index
        // refers to is not the one the caller still has.
        let mut device = anonymous_device();
        device.name = "TEST_thing".into();
        let matches = match_scanned_device(vec![scan_identity()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].category.as_deref(), Some("light"));
    }

    #[test]
    fn a_security_advisory_reaches_the_dto_the_identity_and_the_scan_match() {
        const YAML: &str = r#"
device:
  name: "Sketchy Alarm"
  manufacturer: "Nobody"
  manufacturer_status: "active"
  protocol: "ble"
  category: "warning"
  integration: "identify_only"
  security_advisory:
    severity: "vulnerable"
    summary: "One shared key unlocks every unit."
    detail: "The longer story."
    advisory_url: "https://example.test/advisory"
    mitigation:
      summary: "Update the app."
      url: "https://example.test/patch"
  identification:
    local_name_prefix: "SKETCH_"
  discovery:
    methods:
      - type: "ble_scan"
        ble:
          local_name:
            match: "prefix"
            value: "SKETCH_"
  setup:
    required: false
    confidence: low
    notes: "none"
    methods:
      - type: "none"
        description: "passive"
        verified: false
    factory_reset: { applicable: false, confidence: low, effect: "n/a" }
    rejoin: { in_place_supported: true, requires_factory_reset: false }
    credentials:
      wifi_passphrase_protection: not_applicable
      stored_on_device: []
      issued_to_client: []
"#;
        // Parses onto the spec DTO...
        let dto = load_device_spec(YAML.into()).unwrap();
        let adv = dto.security_advisory.as_ref().expect("advisory parsed");
        assert_eq!(adv.severity, "vulnerable");
        assert_eq!(adv.summary, "One shared key unlocks every unit.");
        assert_eq!(adv.mitigation_summary.as_deref(), Some("Update the app."));
        assert_eq!(
            adv.mitigation_url.as_deref(),
            Some("https://example.test/patch")
        );

        // ...through the scan identity...
        let identity = SpecIdentityDto::from(&dto);
        assert!(identity.security_advisory.is_some());

        // ...and out to a scan match on a device that carries the name.
        let mut device = anonymous_device();
        device.name = "SKETCH_01".into();
        let matches = match_scanned_device(vec![identity], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(
            matches[0]
                .security_advisory
                .as_ref()
                .map(|a| a.severity.as_str()),
            Some("vulnerable")
        );
    }

    #[test]
    fn a_spec_with_no_security_advisory_carries_none() {
        assert!(scan_identity().security_advisory.is_none());
        assert!(load_device_spec(SCAN_YAML.into())
            .unwrap()
            .security_advisory
            .is_none());
    }

    #[test]
    fn a_safety_advisory_reaches_the_spec_dto_without_suppressing_control() {
        const YAML: &str = r#"
device:
  name: "Zappy IPL"
  manufacturer: "Nobody"
  manufacturer_status: "active"
  protocol: "ble"
  category: "personal_care"
  type: "ipl-hair-removal"
  safety_advisory:
    severity: "danger"
    summary: "Intense light pulses can permanently burn skin."
    detail: "Patch-test and match intensity to your skin tone."
    acknowledge_required: true
    advisory_url: "https://example.test/safety"
    advisory_archive_url: "https://web.archive.org/web/2/https://example.test/safety"
  identification:
    local_name_prefix: "ZAP_"
  discovery:
    methods:
      - type: "ble_scan"
        ble:
          local_name:
            match: "prefix"
            value: "ZAP_"
  setup:
    required: false
    confidence: low
    notes: "none"
    methods:
      - type: "none"
        description: "passive"
        verified: false
    factory_reset: { applicable: false, confidence: low, effect: "n/a" }
    rejoin: { in_place_supported: true, requires_factory_reset: false }
    credentials:
      wifi_passphrase_protection: not_applicable
      stored_on_device: []
      issued_to_client: []
"#;
        let dto = load_device_spec(YAML.into()).unwrap();
        let adv = dto
            .safety_advisory
            .as_ref()
            .expect("safety advisory parsed");
        assert_eq!(adv.severity, "danger");
        assert_eq!(
            adv.summary,
            "Intense light pulses can permanently burn skin."
        );
        assert!(adv.acknowledge_required);
        assert_eq!(
            adv.advisory_url.as_deref(),
            Some("https://example.test/safety")
        );
        assert_eq!(
            adv.advisory_archive_url.as_deref(),
            Some("https://web.archive.org/web/2/https://example.test/safety")
        );
        // A safety advisory does NOT convert the device to a warning-only,
        // identify-only device the way a security advisory does: it stays
        // controllable, and carries no security advisory of its own.
        assert!(dto.security_advisory.is_none());
    }

    #[test]
    fn a_spec_with_no_safety_advisory_carries_none() {
        assert!(load_device_spec(SCAN_YAML.into())
            .unwrap()
            .safety_advisory
            .is_none());
    }

    /// A BLE spec whose `device:` block ends in `host_compatibility:` with
    /// `entries` (already indented as list items under it).
    fn host_compat_yaml(entries: &str) -> String {
        format!(
            r#"
device:
  name: "Laser Distance Meter"
  manufacturer: "Johnson Level"
  manufacturer_status: "active"
  protocol: "ble"
  category: "sensor"
  identification:
    local_name_prefix: "Laser Distance Meter"
  host_compatibility:
{entries}
"#
        )
    }

    /// Load `entries` and follow the flag through all three hops the
    /// pre-connect route reads it from: spec DTO, scan identity, scan match.
    fn raw_att_hops(entries: &str) -> (Option<bool>, Option<bool>, Option<bool>) {
        let dto = load_device_spec(host_compat_yaml(entries)).unwrap();
        let identity = SpecIdentityDto::from(&dto);
        let mut device = anonymous_device();
        device.name = "Laser Distance Meter 60m".into();
        let matches = match_scanned_device(vec![identity.clone()], device);
        assert_eq!(matches.len(), 1, "the name prefix must still match");
        (
            dto.bluez_raw_att,
            identity.bluez_raw_att,
            matches[0].bluez_raw_att,
        )
    }

    #[test]
    fn a_bluez_raw_att_claim_reaches_the_dto_the_identity_and_the_scan_match() {
        // The LDM330's shape: every key the schema allows on an entry, so
        // this also pins that the closed entry accepts all of them — an
        // entry with a key this build does not know is dropped, and a name
        // drifting here would silently cost the device its pre-route.
        let entries = r#"    - stack: bluez
      status: incompatible
      symptom: stall_then_empty
      cause:
        att_opcode: read_by_type
        uuid: "00002b3a-0000-1000-8000-00805f9b34fb"
        response: none
      workaround: raw_att
      observed_versions: ["5.85"]
      verification: confirmed
      notes: "Never answers Server Supported Features."
    - stack: android
      status: compatible
      verification: confirmed
    - stack: bluez
      status: incompatible
      symptom: partial_services
      workaround: none_known
      variants: ["Some Other Model"]
      verification: reported
      basis: "https://example.test/issue""#;
        assert_eq!(raw_att_hops(entries), (Some(true), Some(true), Some(true)));
        // The whole entry survived, not just the fields the flag reads.
        let spec = parse_device_spec(&host_compat_yaml(entries)).unwrap();
        let ldm = &spec.device.host_compatibility[0];
        assert_eq!(spec.device.host_compatibility.len(), 3);
        assert_eq!(ldm.observed_versions, vec!["5.85".to_string()]);
        assert_eq!(
            ldm.cause.as_ref().and_then(|c| c.uuid.as_deref()),
            Some("00002b3a-0000-1000-8000-00805f9b34fb")
        );
    }

    #[test]
    fn a_spec_with_no_host_compatibility_carries_none() {
        // Absent means nobody has said — never "compatible", and never a
        // `Some(false)` a consumer might read as a verdict.
        let dto = load_device_spec(SCAN_YAML.into()).unwrap();
        assert!(dto.bluez_raw_att.is_none());
        assert!(scan_identity().bluez_raw_att.is_none());
        let mut device = anonymous_device();
        device.name = "TEST_thing".into();
        let matches = match_scanned_device(vec![scan_identity()], device);
        assert!(matches[0].bluez_raw_att.is_none());
    }

    #[test]
    fn a_variant_scoped_raw_att_claim_does_not_route_the_family() {
        // Which variant a device is cannot be known before connecting, so a
        // claim scoped to one must not take its siblings off BlueZ.
        let entries = r#"    - stack: bluez
      status: incompatible
      workaround: raw_att
      variants: ["Curtain 3"]
      verification: reported
      basis: "https://example.test/issue""#;
        assert_eq!(raw_att_hops(entries), (None, None, None));
    }

    #[test]
    fn only_an_incompatible_bluez_verdict_with_raw_att_routes() {
        for (why, entries) in [
            (
                "compatible",
                "    - {stack: bluez, status: compatible, workaround: raw_att}",
            ),
            (
                "degraded",
                "    - {stack: bluez, status: degraded, workaround: raw_att}",
            ),
            (
                "another workaround",
                "    - {stack: bluez, status: incompatible, workaround: none_known}",
            ),
            (
                "no workaround",
                "    - {stack: bluez, status: incompatible}",
            ),
            (
                "another stack",
                "    - {stack: corebluetooth, status: incompatible, workaround: raw_att}",
            ),
            (
                "case differs",
                "    - {stack: BlueZ, status: incompatible, workaround: raw_att}",
            ),
        ] {
            assert_eq!(raw_att_hops(entries), (None, None, None), "{why}");
        }
    }

    #[test]
    fn derive_credential_value_computes_base64_sha512() {
        // Known vector: python3 -c "import hashlib,base64;
        //   print(base64.b64encode(hashlib.sha512(b'sticker-wifi-pw').digest()))"
        assert_eq!(
            derive_credential_value("base64_sha512".into(), "sticker-wifi-pw".into()).unwrap(),
            "08P8i36NRiuuDL2rz4OlFke8SpjYarYQA+FDRKOwe0PQTFOsI2B3Jd4/s2baRuiwoMf1pitKRDV9jFtJliUrhA=="
        );
        // An unknown derivation errors rather than silently storing the raw
        // value under a credential the broker expects derived.
        assert!(derive_credential_value("rot13".into(), "x".into()).is_err());
    }

    #[test]
    fn a_multi_frame_command_parses_its_frames() {
        // milight's night_mode: two frames with a delay between them, declared
        // as data (`frames`) rather than prose. This pins that the sequence
        // survives parsing for the transport that plays it.
        const YAML: &str = r#"
device:
  name: "Frame Bridge"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "wifi"
commands:
  night_mode:
    description: "Two frames."
    transport: "udp"
    action: "legacy_command"
    frames:
      - command: "0x41"
        argument: 0
        delay_after_ms: 100
      - command: "0xC1"
        argument: 0
"#;
        let spec = parse_device_spec(YAML).expect("test spec should parse");
        let frames = &spec.commands["night_mode"].frames;
        assert_eq!(frames.len(), 2);
        assert_eq!(frames[0].command, "0x41");
        assert_eq!(frames[0].delay_after_ms, Some(100));
        assert_eq!(frames[1].command, "0xC1");
        assert_eq!(frames[1].delay_after_ms, None);
    }

    #[test]
    fn a_spec_with_no_category_still_matches() {
        // Categories arrived after the catalogue did. A spec pack cached by an
        // older build must still rank and still be usable — it just has no
        // icon to offer.
        let mut identity = scan_identity();
        identity.category = None;
        let mut device = anonymous_device();
        device.name = "TEST_thing".into();
        let matches = match_scanned_device(vec![identity], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].category, None);
    }

    /// The scan identity with its one OUI re-rated. Lets a test say which tier
    /// of block it is exercising without restating the whole spec.
    fn scan_identity_with_oui(confidence: MacPrefixConfidence) -> SpecIdentityDto {
        let mut identity = scan_identity();
        identity.mac_prefixes = vec![MacPrefixDto {
            prefix: "C4:7C:8D".into(),
            confidence,
        }];
        identity
    }

    /// A device that matches on no axis at all; tests opt into one field at a
    /// time from here.
    fn anonymous_device() -> ScannedDeviceDto {
        ScannedDeviceDto {
            name: "Anonymous".into(),
            service_uuids: vec![],
            company_ids: vec![],
            manufacturer_data: vec![],
            mac_address: None,
            service_data: vec![],
        }
    }

    /// The scan identity with its vendor UUID swapped for a SIG-assigned one.
    /// `181a` is Environmental Sensing — what xiaomi-lywsd03mmc really declares.
    fn scan_identity_with_sig_uuid() -> SpecIdentityDto {
        let mut identity = scan_identity();
        identity.service_uuids = vec!["0000181a-0000-1000-8000-00805f9b34fb".into()];
        identity
    }

    #[test]
    fn a_sig_assigned_service_uuid_alone_is_only_possible() {
        // Every thermometer on the market exposes Environmental Sensing; it
        // says the device reports a temperature, not who built it. While it
        // ranked as a vendor UUID, each of them came back Strong and was badged
        // "Xiaomi LYWSD03MMC".
        let device = ScannedDeviceDto {
            service_uuids: vec!["0000181A-0000-1000-8000-00805F9B34FB".into()],
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![scan_identity_with_sig_uuid()], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Possible);
        assert_eq!(
            matches[0].matched_service_uuids,
            vec!["0000181a-0000-1000-8000-00805f9b34fb"],
            "still reported — the user asked what matched, and it did"
        );
    }

    #[test]
    fn a_sig_assigned_service_uuid_does_not_promote_a_name_prefix() {
        // The other half of the rule: a shared identifier cannot be one of the
        // two agreeing axes either, or the promotion sneaks back in.
        let device = ScannedDeviceDto {
            name: "TEST_Kitchen".into(),
            service_uuids: vec!["0000181a-0000-1000-8000-00805f9b34fb".into()],
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![scan_identity_with_sig_uuid()], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
    }

    #[test]
    fn a_vendor_service_uuid_is_still_strong() {
        // The control. 0xfff0 sits inside the base UUID range but the SIG never
        // assigned it, so it is a squatted vendor value — weak against
        // collision, but still the only identifier such a device has, and the
        // strongest thing it volunteers.
        let device = ScannedDeviceDto {
            service_uuids: vec!["0000fff0-0000-1000-8000-00805f9b34fb".into()],
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![scan_identity()], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
    }

    #[test]
    fn the_sig_registry_answers_in_every_uuid_spelling() {
        // Specs write these three ways interchangeably; a miss in any spelling
        // silently restores the Strong verdict for that spec alone.
        for spelling in [
            "181a",
            "0000181A-0000-1000-8000-00805F9B34FB",
            "0000181a-0000-1000-8000-00805f9b34fb",
        ] {
            assert!(is_sig_assigned_service(spelling), "{spelling}");
        }
        // Padding matters: 0x1800 is Generic Access, and normalize_uuid hands
        // back "1800" — but a two-digit assignment would come back stripped.
        assert!(is_sig_assigned_service("1800"));
        // Not assignments: the squatted range, and a full vendor UUID.
        assert!(!is_sig_assigned_service("fff0"));
        assert!(!is_sig_assigned_service(
            "0000fff0-0000-1000-8000-00805f9b34fb"
        ));
        assert!(!is_sig_assigned_service(
            "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
        ));
    }

    #[test]
    fn identification_axes_reach_the_dto() {
        let dto = load_device_spec(SCAN_YAML.into()).unwrap();
        assert_eq!(dto.company_ids, vec![961, 89]);
        assert_eq!(
            dto.mac_prefixes,
            vec![MacPrefixDto {
                prefix: "C4:7C:8D".to_string(),
                // A bare string says nothing about the block, and a block
                // nobody has checked has to be assumed to be a shared one.
                confidence: MacPrefixConfidence::Low,
            }]
        );
    }

    #[test]
    fn every_declared_local_name_prefix_matches() {
        // The Inkbird case: one family, eight rebadged names, no shared prefix.
        // Each is an alternative, so a device carrying any one of them is a
        // match, and the singular and plural keys are read together.
        let yaml = SCAN_YAML.replace(
            "    local_name_prefix: \"TEST_\"",
            concat!(
                "    local_name_prefix: \"TEST_\"\n",
                "    local_name_prefixes: [\"IBT-\", \"IBBQ-\", \"TEST_\"]",
            ),
        );
        let identity = SpecIdentityDto::from(&load_device_spec(yaml).unwrap());
        assert_eq!(
            identity.local_name_prefixes,
            vec!["TEST_", "IBT-", "IBBQ-"],
            "singular first, then the plural entries, with the repeat dropped"
        );

        for name in ["TEST_Kitchen", "IBT-4XS", "IBBQ-4BW"] {
            let matches = match_scanned_device(
                vec![identity.clone()],
                ScannedDeviceDto {
                    name: name.into(),
                    ..anonymous_device()
                },
            );
            assert_eq!(
                matches.len(),
                1,
                "{name} should have matched on one of the declared prefixes"
            );
            assert!(matches[0].matched_by_name_prefix, "{name}");
        }

        assert!(
            match_scanned_device(
                vec![identity],
                ScannedDeviceDto {
                    name: "SomethingElse".into(),
                    ..anonymous_device()
                }
            )
            .is_empty(),
            "a name matching none of them is still not a match"
        );
    }

    #[test]
    fn a_detailed_mac_prefix_entry_carries_its_verdict() {
        // The other half of the schema's `oneOf`: a map with the spec author's
        // finding on it, plus the free-text `notes` that finding lives in.
        let yaml = SCAN_YAML.replace(
            "      - \"C4:7C:8D\"",
            concat!(
                "      - prefix: \"C4:7C:8D\"\n",
                "        confidence: \"high\"\n",
                "        notes: \"Unknown keys here must not break the parse.\"\n",
            ),
        );
        let dto = load_device_spec(yaml).unwrap();
        assert_eq!(
            dto.mac_prefixes,
            vec![MacPrefixDto {
                prefix: "C4:7C:8D".to_string(),
                confidence: MacPrefixConfidence::High,
            }]
        );
    }

    #[test]
    fn a_detailed_mac_prefix_entry_defaults_to_low() {
        // Writing the map form without a verdict is not a claim of confidence.
        let yaml = SCAN_YAML.replace(
            "      - \"C4:7C:8D\"",
            "      - prefix: \"C4:7C:8D\"\n        notes: \"Nobody has checked this block.\"\n",
        );
        let dto = load_device_spec(yaml).unwrap();
        assert_eq!(
            dto.mac_prefixes[0].confidence,
            MacPrefixConfidence::Low,
            "an unstated verdict is the pessimistic one"
        );
    }

    #[test]
    fn duplicate_company_ids_are_collapsed() {
        // A spec repeating its primary ID under additional_company_ids must not
        // make the device look like it agreed on two separate signals.
        let yaml = SCAN_YAML.replace(
            "additional_company_ids: [89]",
            "additional_company_ids: [961]",
        );
        let dto = load_device_spec(yaml).unwrap();
        assert_eq!(dto.company_ids, vec![961]);
    }

    #[test]
    fn service_uuid_alone_is_strong() {
        let device = ScannedDeviceDto {
            // Uppercase on purpose: advertised UUID casing varies by platform.
            service_uuids: vec!["0000FFF0-0000-1000-8000-00805F9B34FB".into()],
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![scan_identity()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        assert_eq!(
            matches[0].matched_service_uuids,
            vec!["0000fff0-0000-1000-8000-00805f9b34fb".to_string()]
        );
    }

    #[test]
    fn name_prefix_alone_is_likely() {
        let device = ScannedDeviceDto {
            name: "TEST_Kitchen".into(),
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![scan_identity()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
        assert!(matches[0].matched_by_name_prefix);
    }

    #[test]
    fn company_id_alone_is_likely() {
        let device = ScannedDeviceDto {
            company_ids: vec![89],
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![scan_identity()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
        assert_eq!(matches[0].matched_company_ids, vec![89]);
    }

    /// The vendored Nuki spec, verbatim: the one spec that declares Apple's
    /// company id, because a paired lock advertises as an iBeacon.
    const NUKI_YAML: &str =
        include_str!("../../../vendor/protocol-specs/device-specs/devices/nuki-smart-lock.yaml");

    fn nuki_identity() -> SpecIdentityDto {
        SpecIdentityDto::from(&load_device_spec(NUKI_YAML.into()).unwrap())
    }

    /// `02 15` + the Smart Lock command-service UUID: the payload prefix the
    /// spec's discovery block declares for a paired lock.
    const NUKI_LOCK_PREFIX: [u8; 18] = [
        0x02, 0x15, 0xa9, 0x2e, 0xe2, 0x00, 0x55, 0x01, 0x11, 0xe4, 0x91, 0x6c, 0x08, 0x00, 0x20,
        0x0c, 0x9a, 0x66,
    ];

    /// An iBeacon payload as it sits after Apple's company id: the 18-byte
    /// header + proximity UUID, then major, minor and calibrated TX power.
    fn ibeacon(prefix: &[u8]) -> Vec<u8> {
        let mut payload = prefix.to_vec();
        payload.extend_from_slice(&[0x00, 0x01, 0x00, 0x02, 0xc5]);
        payload
    }

    fn apple_record(payload: Vec<u8>) -> ScannedDeviceDto {
        ScannedDeviceDto {
            company_ids: vec![0x004C],
            manufacturer_data: vec![ManufacturerRecordDto {
                company_id: 0x004C,
                data: payload,
            }],
            ..anonymous_device()
        }
    }

    #[test]
    fn a_platform_company_id_alone_admits_nothing() {
        // The bug as seen on an iPhone: AirPods, iPads and Macs all badged
        // "Likely Nuki Smart Lock", because every Apple advertisement carries
        // 0x004C and the spec declares it. The id is in the report when
        // something else admits the match; on its own it is not a match.
        let device = ScannedDeviceDto {
            company_ids: vec![0x004C],
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![nuki_identity()], device);
        assert!(
            matches.is_empty(),
            "Apple's company id alone claimed {:?}",
            matches.iter().map(|m| &m.device_name).collect::<Vec<_>>()
        );

        // A Continuity payload — what an iPhone actually sends under 0x004C —
        // is still not an iBeacon, so the records change nothing.
        let continuity = apple_record(vec![0x10, 0x05, 0x01, 0x18, 0x6a, 0x3d, 0x8f]);
        assert!(match_scanned_device(vec![nuki_identity()], continuity).is_empty());
    }

    #[test]
    fn a_declared_manufacturer_prefix_is_strong() {
        // A paired Smart Lock: Apple's id, and a payload whose proximity UUID
        // is the Nuki command service. The prefix is the evidence; the id is
        // reported alongside it but is not what promoted the match.
        let device = apple_record(ibeacon(&NUKI_LOCK_PREFIX));
        let matches = match_scanned_device(vec![nuki_identity()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].device_name, "Nuki Smart Lock");
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        assert_eq!(
            matches[0].matched_manufacturer_prefixes,
            vec![ManufacturerPrefixDto {
                company_id: 0x004C,
                prefix: NUKI_LOCK_PREFIX.to_vec(),
            }]
        );
        assert_eq!(
            matches[0].matched_company_ids,
            vec![0x004C],
            "the platform id stays in the diagnostics"
        );
        assert!(!matches[0].matched_by_name_prefix);
        assert!(matches[0].matched_service_uuids.is_empty());
    }

    #[test]
    fn an_ibeacon_with_another_proximity_uuid_is_not_a_nuki() {
        // Same format, same company id, a different beacon: a shop's Estimote
        // or a museum guide. Only the proximity UUID makes it a Nuki.
        let mut other = NUKI_LOCK_PREFIX;
        other[10] ^= 0xff;
        let device = apple_record(ibeacon(&other));
        assert!(match_scanned_device(vec![nuki_identity()], device).is_empty());

        // And a payload that is shorter than the prefix is not a partial hit.
        let short = apple_record(NUKI_LOCK_PREFIX[..17].to_vec());
        assert!(match_scanned_device(vec![nuki_identity()], short).is_empty());
    }

    #[test]
    fn a_masked_shape_is_published_for_the_scan_list_to_keep() {
        // The list hands matching only the bytes some spec reads, so it has
        // to be told which bits a masked rule compares. Shapes no payload
        // could ever hold (an unreadable mask, one of another length, one
        // that compares nothing) are not worth keeping bytes for.
        const YAML: &str = r#"
device:
  name: "Masked Family"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  discovery:
    methods:
      - type: "ble_scan"
        ble:
          manufacturer_data: {company_id: 220, additional_company_ids: [221], match: "masked", pattern: "0061", mask: "00FF"}
      - type: "ble_scan"
        ble:
          manufacturer_data: {company_id: 300, match: "masked", pattern: "0061", mask: "oops"}
      - type: "ble_scan"
        ble:
          manufacturer_data: {company_id: 301, match: "masked", pattern: "0061", mask: "FF"}
      - type: "ble_scan"
        ble:
          manufacturer_data: {company_id: 302, match: "masked", pattern: "0061", mask: "0000"}
      - type: "ble_scan"
        ble:
          manufacturer_data: {company_id: 303, match: "prefix", pattern: "0061"}
"#;
        let identity = SpecIdentityDto::from(&load_device_spec(YAML.into()).unwrap());
        assert_eq!(
            identity.manufacturer_data_masks,
            [220, 221].map(|company_id| ManufacturerMaskDto {
                company_id,
                pattern: vec![0x00, 0x61],
                mask: vec![0x00, 0xff],
            })
        );
        assert_eq!(identity.manufacturer_data_prefixes.len(), 1);
    }

    #[test]
    fn a_platform_company_id_is_reported_but_never_promotes() {
        // A spec that declares Apple's id next to a name prefix: the name
        // alone is Likely, and the name plus the id is STILL Likely — two
        // axes did not agree, because the id is not an axis. Before this,
        // "TEST_" on an iPhone would have been a Strong match.
        let mut identity = scan_identity();
        identity.company_ids = vec![0x004C];
        let device = ScannedDeviceDto {
            name: "TEST_Kitchen".into(),
            company_ids: vec![0x004C],
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![identity], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
        assert!(matches[0].matched_by_name_prefix);
        assert_eq!(
            matches[0].matched_company_ids,
            vec![0x004C],
            "reported, so the diagnostics still say what was seen"
        );
    }

    #[test]
    fn the_platform_company_ids_are_the_four_platforms() {
        for id in [0x004C, 0x0006, 0x00E0, 0x0075] {
            assert!(is_platform_company_id(id), "{id:#06x}");
        }
        // Ember, and the id the scan fixture declares: product lines, whose
        // id is still Likely on its own (see `company_id_alone_is_likely`).
        for id in [89, 961, 0xFFFF, 21076] {
            assert!(!is_platform_company_id(id), "{id:#06x}");
        }
    }

    #[test]
    fn a_prefix_covers_every_company_id_its_matcher_names() {
        // emazinglights-spectra's shape: a vendor id with Apple's as an
        // additional, and one "HUB1" prefix under both. The exact and masked
        // matchers are not prefixes and must not be read as one; a pattern
        // that is not hex is dropped rather than matched on nothing.
        const YAML: &str = r#"
device:
  name: "Prefix Family"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  discovery:
    methods:
      - type: "ble_scan"
        ble:
          manufacturer_data:
            company_id: 17740
            additional_company_ids: [76, 17740]
            match: "prefix"
            pattern: "48:55:42:31"
      - type: "ble_scan"
        ble:
          manufacturer_data:
            company_id: 220
            match: "masked"
            pattern: "0061"
            mask: "00FF"
      - type: "ble_scan"
        ble:
          manufacturer_data:
            company_id: 300
            match: "exact"
            pattern: "0102"
      - type: "ble_scan"
        ble:
          manufacturer_data:
            company_id: 301
            pattern: "0x0102"
      - type: "ble_scan"
        ble:
          manufacturer_data:
            company_id: 302
            pattern: "abc"
      - type: "ble_scan"
        ble:
          manufacturer_data:
            company_id: 2234
            match: "prefix"
"#;
        let identity = SpecIdentityDto::from(&load_device_spec(YAML.into()).unwrap());
        let hub1 = b"HUB1".to_vec();
        assert_eq!(
            identity.manufacturer_data_prefixes,
            vec![
                ManufacturerPrefixDto {
                    company_id: 17740,
                    prefix: hub1.clone(),
                },
                ManufacturerPrefixDto {
                    company_id: 76,
                    prefix: hub1.clone(),
                },
            ]
        );

        // Under Apple's id the prefix promotes and the id does not: the
        // same bytes under an id the spec never named are nothing.
        let device = ScannedDeviceDto {
            company_ids: vec![76],
            manufacturer_data: vec![ManufacturerRecordDto {
                company_id: 76,
                data: b"HUB1\x01\x02".to_vec(),
            }],
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![identity.clone()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        let stranger = ScannedDeviceDto {
            company_ids: vec![961],
            manufacturer_data: vec![ManufacturerRecordDto {
                company_id: 961,
                data: b"HUB1\x01\x02".to_vec(),
            }],
            ..anonymous_device()
        };
        assert!(match_scanned_device(vec![identity], stranger).is_empty());
    }

    #[test]
    fn hex_patterns_parse_in_the_spellings_a_catalogue_reaches_for() {
        use crate::spec::types::parse_hex_bytes;
        let bytes = Some(vec![0x02, 0x15, 0xa9, 0x2e]);
        assert_eq!(parse_hex_bytes("0215a92e"), bytes);
        assert_eq!(parse_hex_bytes("0215A92E"), bytes);
        assert_eq!(parse_hex_bytes("02:15:a9:2e"), bytes);
        assert_eq!(parse_hex_bytes("02-15-A9-2E"), bytes);
        assert_eq!(parse_hex_bytes("02 15 a9 2e"), bytes);
        // Not whole bytes, not hex, or nothing at all — an empty prefix would
        // match every record under its company id.
        for bad in ["", "abc", "0x0215", "zz", ":"] {
            assert_eq!(parse_hex_bytes(bad), None, "{bad:?}");
        }
    }

    #[test]
    fn mac_prefix_alone_is_only_possible() {
        // The whole point of the weakest tier: an OUI is a vendor, not a
        // product, so this must never be promoted into a claim of support.
        let device = ScannedDeviceDto {
            mac_address: Some("c4:7c:8d:11:22:33".into()),
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![scan_identity()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].confidence, MatchConfidence::Possible);
        let matched = matches[0].matched_mac_prefix.as_ref().unwrap();
        assert_eq!(matched.prefix, "C4:7C:8D");
        assert_eq!(matched.confidence, MacPrefixConfidence::Low);
    }

    #[test]
    fn a_medium_confidence_oui_alone_is_still_only_possible() {
        // "Something Philips made" is not "a Philips bridge". A block being
        // genuinely the manufacturer's does not make it this product's.
        let device = ScannedDeviceDto {
            mac_address: Some("c4:7c:8d:11:22:33".into()),
            ..anonymous_device()
        };
        let matches = match_scanned_device(
            vec![scan_identity_with_oui(MacPrefixConfidence::Medium)],
            device,
        );
        assert_eq!(matches[0].confidence, MatchConfidence::Possible);
    }

    #[test]
    fn a_high_confidence_oui_alone_is_likely() {
        // A block a spec author checked and found to be this family's and
        // nothing else's is evidence in its own right — the same standing as a
        // local name, which users can rename anyway.
        let device = ScannedDeviceDto {
            mac_address: Some("c4:7c:8d:11:22:33".into()),
            ..anonymous_device()
        };
        let matches = match_scanned_device(
            vec![scan_identity_with_oui(MacPrefixConfidence::High)],
            device,
        );
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
    }

    #[test]
    fn a_low_confidence_oui_does_not_promote_a_name_prefix() {
        // The regression this whole flag exists for. C4:7C:8D is an IEEE
        // Registration Authority block subdivided among fifteen companies, so
        // a device sitting in it agreeing with a name prefix is one signal
        // plus a coincidence, not two signals agreeing.
        let device = ScannedDeviceDto {
            name: "TEST_Kitchen".into(),
            mac_address: Some("C4-7C-8D-11-22-33".into()),
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![scan_identity()], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
        assert!(
            matches[0].matched_mac_prefix.is_some(),
            "the prefix still matched and is still reported — it just does not vote"
        );
    }

    #[test]
    fn promotion_evidence_leaves_out_what_does_not_vote() {
        // ScanGuess.outranks compares two same-tier matches on this list. A
        // low OUI, a SIG service UUID and a platform company id are all
        // reported in `matched_*` and count for nothing in `agreeing`, so
        // none may appear here either, or a Battery Service or a shared
        // Telink block makes one of two honestly tied specs "better
        // evidenced" than the other.
        let mut identity = scan_identity();
        identity.service_uuids = vec![
            "0000fff0-0000-1000-8000-00805f9b34fb".into(),
            "0000180f-0000-1000-8000-00805f9b34fb".into(),
        ];
        identity.company_ids = vec![0x03C1, 0x004C];
        let device = ScannedDeviceDto {
            name: "TEST_Kitchen".into(),
            service_uuids: vec![
                "0000FFF0-0000-1000-8000-00805F9B34FB".into(),
                "0000180F-0000-1000-8000-00805F9B34FB".into(),
            ],
            company_ids: vec![0x03C1, 0x004C],
            mac_address: Some("C4-7C-8D-11-22-33".into()),
            ..anonymous_device()
        };
        let m = &match_scanned_device(vec![identity], device)[0];
        assert_eq!(m.matched_service_uuids.len(), 2, "both still reported");
        assert_eq!(m.matched_company_ids.len(), 2, "both still reported");
        assert!(m.matched_mac_prefix.is_some(), "still reported");
        assert_eq!(
            m.promotion_evidence,
            vec!["name", "service:fff0", "company:03c1"],
            "battery service, Apple's id and the low block do not vote"
        );
    }

    #[test]
    fn promotion_evidence_keeps_a_medium_oui() {
        let device = ScannedDeviceDto {
            name: "TEST_Kitchen".into(),
            mac_address: Some("C4-7C-8D-11-22-33".into()),
            ..anonymous_device()
        };
        let m = &match_scanned_device(
            vec![scan_identity_with_oui(MacPrefixConfidence::Medium)],
            device,
        )[0];
        assert_eq!(m.promotion_evidence, vec!["name", "mac:c4:7c:8d"]);
    }

    #[test]
    fn two_weak_axes_agreeing_are_strong() {
        // A block that really is the vendor's, on a device also carrying the
        // vendor's name prefix: two independent signals, so this is the pile
        // of weak evidence that the promotion rule exists for.
        let device = ScannedDeviceDto {
            name: "TEST_Kitchen".into(),
            mac_address: Some("C4-7C-8D-11-22-33".into()),
            ..anonymous_device()
        };
        let matches = match_scanned_device(
            vec![scan_identity_with_oui(MacPrefixConfidence::Medium)],
            device,
        );
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
    }

    #[test]
    fn the_best_matching_prefix_wins() {
        // A spec may list a shared block and a vetted one. Which entry the
        // address lands in decides the verdict, not which was written first.
        let mut identity = scan_identity();
        identity.mac_prefixes = vec![
            MacPrefixDto {
                prefix: "C4:7C:8D".into(),
                confidence: MacPrefixConfidence::Low,
            },
            MacPrefixDto {
                prefix: "C4:7C:8D:6".into(),
                confidence: MacPrefixConfidence::High,
            },
        ];
        let device = ScannedDeviceDto {
            mac_address: Some("c4:7c:8d:6a:22:33".into()),
            ..anonymous_device()
        };
        let matches = match_scanned_device(vec![identity], device);
        assert_eq!(
            matches[0].matched_mac_prefix.as_ref().unwrap().prefix,
            "C4:7C:8D:6"
        );
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
    }

    #[test]
    fn a_core_bluetooth_uuid_is_not_read_as_a_mac() {
        // Apple platforms hand out a per-host UUID in place of the address.
        // Its hex digits must never be prefix-compared against an OUI list.
        let device = ScannedDeviceDto {
            mac_address: Some("C47C8DAB-1234-5678-9ABC-DEF012345678".into()),
            ..anonymous_device()
        };
        assert!(match_scanned_device(vec![scan_identity()], device).is_empty());
    }

    #[test]
    fn a_one_octet_mac_prefix_is_ignored() {
        // A single octet matches a sixteenth of all hardware, so a spec that
        // somehow carries one must match nothing rather than everything. Rated
        // `high` on purpose: a confidence flag is the spec author's opinion of
        // a block, and no opinion makes one octet a block.
        let mut identity = scan_identity();
        identity.mac_prefixes = vec![MacPrefixDto {
            prefix: "C4".into(),
            confidence: MacPrefixConfidence::High,
        }];
        let device = ScannedDeviceDto {
            mac_address: Some("c4:7c:8d:11:22:33".into()),
            ..anonymous_device()
        };
        assert!(match_scanned_device(vec![identity], device).is_empty());
    }

    #[test]
    fn scan_matches_come_back_best_first() {
        let strong = scan_identity();
        let mut weak = scan_identity();
        weak.device_name = "Weak".into();
        weak.service_uuids.clear();
        weak.local_name_prefixes = vec![];
        weak.company_ids = vec![];

        let device = ScannedDeviceDto {
            name: "TEST_Kitchen".into(),
            service_uuids: vec!["0000fff0-0000-1000-8000-00805f9b34fb".into()],
            company_ids: vec![],
            manufacturer_data: vec![],
            mac_address: Some("c4:7c:8d:11:22:33".into()),
            service_data: vec![],
        };
        // Weak is passed FIRST, so ordering can only come from confidence.
        let matches = match_scanned_device(vec![weak, strong], device);
        assert_eq!(matches.len(), 2);
        assert_eq!(matches[0].device_name, "Test Scanner Bulb");
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        assert_eq!(matches[0].spec_index, 1, "spec_index must index the input");
        assert_eq!(matches[1].confidence, MatchConfidence::Possible);
    }

    #[test]
    fn scan_match_no_results() {
        assert!(match_scanned_device(vec![scan_identity()], anonymous_device()).is_empty());
    }

    // ── Local-network matching ──────────────────────────────────────────────

    const NETWORK_YAML: &str = r#"
device:
  name: "Test Bridge"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "wifi"
  identification:
    local_name_prefix: "TestBridge-"
    mdns_service_type: "_testbridge._tcp.local."
    ssdp_search_targets:
      - "urn:test:device:bridge:1"
    default_port: 8081
http_endpoints:
  - method: "GET"
    path: "/"
    name: "Root"
"#;

    impl SpecIdentityDto {
        /// Drop the name axis so a test can isolate the network identifiers.
        fn local_name_prefix_clear(&mut self) {
            self.local_name_prefixes.clear();
        }
    }

    fn network_identity() -> SpecIdentityDto {
        SpecIdentityDto::from(&load_device_spec(NETWORK_YAML.into()).unwrap())
    }

    fn anonymous_host() -> NetworkDeviceDto {
        NetworkDeviceDto {
            name: String::new(),
            hostname: None,
            service_types: vec![],
            ssdp_targets: vec![],
            answered_lan_protocols: vec![],
            port: None,
            txt: Default::default(),
            mac: None,
            ssdp_udn: None,
        }
    }

    /// A network identity carrying only a LAN-protocol signal — every passive
    /// signal cleared, so a match can only come from an answered protocol.
    fn lan_protocol_identity() -> SpecIdentityDto {
        let mut identity = network_identity();
        identity.local_name_prefix_clear();
        identity.mdns_service_types.clear();
        identity.ssdp_search_targets.clear();
        identity.lan_protocols = vec!["tplink-smarthome".into()];
        identity
    }

    #[test]
    fn a_lan_protocol_the_device_answered_is_strong() {
        // Only a Kasa plug answers the tplink-smarthome probe, so an answer is
        // as strong as a vendor service type — not the weak port it rode in on.
        let device = NetworkDeviceDto {
            answered_lan_protocols: vec!["TPLink-SmartHome".into()],
            port: Some(9999),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![lan_protocol_identity()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        assert_eq!(matches[0].matched_service_types, vec!["tplink-smarthome"]);
    }

    #[test]
    fn a_lan_protocol_not_answered_does_not_match_on_the_port_alone() {
        // A plain host listening on 9999 that never answered the probe must not
        // match — the port is not evidence, only the answer is.
        let device = NetworkDeviceDto {
            port: Some(9999),
            ..anonymous_host()
        };
        assert!(match_network_device(vec![lan_protocol_identity()], device).is_empty());
    }

    /// The BLE discovery matchers: comparisons the plain name lists cannot
    /// express, which is why they were worth implementing rather than
    /// leaving as catalogue documentation.
    #[test]
    fn discovery_name_matchers_catch_what_the_plain_lists_cannot() {
        const YAML: &str = r#"
device:
  name: "OBD Adapter"
  manufacturer: "Generic"
  manufacturer_status: "active"
  protocol: "ble"
  discovery:
    methods:
      - type: "ble_scan"
        ble:
          local_name:
            match: "contains"
            value: "OBD"
"#;
        let identity = SpecIdentityDto::from(&load_device_spec(YAML.into()).unwrap());
        assert_eq!(identity.name_matchers.len(), 1);
        // The whole point: "OBD" sits in the MIDDLE of the advertised name,
        // so neither a prefix nor a whole-string list would ever see it.
        let mut device = anonymous_device();
        device.name = "Vgate iCar OBD BLE".into();
        let matches = match_scanned_device(vec![identity.clone()], device.clone());
        assert_eq!(matches.len(), 1);
        assert!(matches[0].matched_by_name_prefix);

        device.name = "Some Other Dongle".into();
        assert!(match_scanned_device(vec![identity], device).is_empty());
    }

    #[test]
    fn a_regex_matcher_is_anchored_as_the_spec_wrote_it() {
        // The skimmer spec's shape: a bare factory name is the signal, a
        // configured one is not, and the anchors are what say so.
        const YAML: &str = r#"
device:
  name: "Suspicious Module"
  manufacturer: "Unknown"
  manufacturer_status: "active"
  protocol: "ble"
  category: "warning"
  discovery:
    methods:
      - type: "ble_scan"
        ble:
          local_name:
            match: "regex"
            value: "^HC-0[56]$"
"#;
        let identity = SpecIdentityDto::from(&load_device_spec(YAML.into()).unwrap());
        let matched = |name: &str| {
            let mut device = anonymous_device();
            device.name = name.into();
            !match_scanned_device(vec![identity.clone()], device).is_empty()
        };
        assert!(matched("HC-05"));
        assert!(matched("HC-06"));
        assert!(!matched("HC-05Foo"), "the spec anchored the end");
        assert!(!matched("MyHC-05"), "the spec anchored the start");
    }

    /// A state topic fills from stored values by exact placeholder name, one
    /// pass. A placeholder nothing fills is an error naming it, never a
    /// literal left in the topic, so a caller needs no `{` re-scan of the
    /// answer; a brace that arrives inside a VALUE lands verbatim.
    #[test]
    fn a_state_topic_fills_from_stored_values_and_refuses_what_it_cannot_fill() {
        let values: HashMap<String, String> = [
            ("serial".to_string(), "NN2-EU-ABC1234D".to_string()),
            ("productType".to_string(), "455".to_string()),
        ]
        .into();
        assert_eq!(
            fill_mqtt_state_topic(
                "{productType}/{serial}/status/current".into(),
                values.clone()
            )
            .unwrap(),
            "455/NN2-EU-ABC1234D/status/current"
        );
        // A placeholder the store cannot answer is a refusal, not a returned
        // literal: `{unknown}` is a topic level no broker publishes on, and
        // subscribing to it is how an entity looks live and reads Unknown
        // forever. The message names the value that is missing.
        let refused = fill_mqtt_state_topic("{productType}/{unknown}/x".into(), values)
            .expect_err("an unanswered placeholder must not reach a subscription");
        assert!(
            refused.to_string().contains("{unknown}"),
            "the refusal should name the placeholder: {refused}"
        );
        // A value is data: one containing braces lands verbatim and is never
        // re-scanned as template.
        let sneaky: HashMap<String, String> = [
            ("a".to_string(), "{b}".to_string()),
            ("b".to_string(), "2".to_string()),
        ]
        .into();
        assert_eq!(
            fill_mqtt_state_topic("{a}/{b}".into(), sneaky).unwrap(),
            "{b}/2"
        );
    }

    /// A discovery-supplied value carrying the topic language would not fill
    /// a level, it would rewrite the topic — `#` widens the subscription to
    /// every topic on the broker. Refused here exactly as the command-topic
    /// renderer refuses it.
    #[test]
    fn a_state_topic_value_carrying_the_topic_language_is_refused() {
        for hostile in ["#", "+", "a/b", "455/#"] {
            let values: HashMap<String, String> =
                [("serial".to_string(), hostile.to_string())].into();
            let refused = fill_mqtt_state_topic("455/{serial}/status".into(), values);
            assert!(
                refused.is_err(),
                "a serial of {hostile:?} must not reach a subscription"
            );
        }
        // …but a value only becomes this function's business when the topic
        // actually names it: an unrelated stored credential with a slash in
        // it does not block a topic that never uses it.
        let unrelated: HashMap<String, String> =
            [("password".to_string(), "a/b#c".to_string())].into();
        assert_eq!(
            fill_mqtt_state_topic("455/fixed/status".into(), unrelated).unwrap(),
            "455/fixed/status"
        );
    }

    /// The pattern vocabulary upstream validates with Python `re` must
    /// compile HERE too. The crate's default-features trim once dropped
    /// `unicode-perl`/`unicode-case`, so a schema-legal `^S\d` or `(?i)`
    /// pattern compiled to a cached `None` — a matcher that silently matched
    /// nothing, with fail-closed semantics standing in for a working matcher.
    #[test]
    fn regex_for_compiles_the_classes_and_flags_the_schema_allows() {
        for pattern in [r"^S\d", r"^\w+-\d{4}$", r"\bHC\b", r"\s", "(?i)^govee_h5"] {
            assert!(
                regex_for(pattern).is_some(),
                "schema-legal pattern {pattern:?} failed to compile — check the \
                 regex crate's feature list in Cargo.toml"
            );
        }
        assert!(
            regex_for("(?i)^govee")
                .unwrap()
                .is_match("GOVEE_H6001")
                .unwrap(),
            "(?i) must actually fold case"
        );
        assert!(
            regex_for(r"^S\d").unwrap().is_match("S3").unwrap(),
            r"\d must actually match a digit"
        );
    }

    #[test]
    fn a_values_list_matches_any_of_its_needles() {
        // Eight catalogue entries write `values:` for rebadged families —
        // Inkbird ships one thermometer under four names.
        const YAML: &str = r#"
device:
  name: "Rebadged Thermometer"
  manufacturer: "Inkbird"
  manufacturer_status: "active"
  protocol: "ble"
  discovery:
    methods:
      - type: "ble_scan"
        ble:
          local_name:
            match: "contains"
            values: ["IBT-", "Inkbird@"]
"#;
        let identity = SpecIdentityDto::from(&load_device_spec(YAML.into()).unwrap());
        assert_eq!(identity.name_matchers.len(), 2, "one matcher per needle");
        let matched = |name: &str| {
            let mut device = anonymous_device();
            device.name = name.into();
            !match_scanned_device(vec![identity.clone()], device).is_empty()
        };
        assert!(matched("IBT-4XS"));
        assert!(matched("Inkbird@1234"));
        assert!(!matched("ThermoPro TP357"));
    }

    #[test]
    fn a_comparison_this_build_does_not_know_matches_nothing() {
        // A matcher kind from a newer schema must not silently degrade to a
        // looser comparison: these matchers exist to EXCLUDE devices, and a
        // fallback would start including them.
        const YAML: &str = r#"
device:
  name: "Future Device"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  discovery:
    methods:
      - type: "ble_scan"
        ble:
          local_name:
            match: "fuzzy"
            value: "Thing"
"#;
        let identity = SpecIdentityDto::from(&load_device_spec(YAML.into()).unwrap());
        let mut device = anonymous_device();
        device.name = "Thing".into();
        assert!(match_scanned_device(vec![identity], device).is_empty());
    }

    #[test]
    fn network_identity_axes_reach_the_dto() {
        let dto = load_device_spec(NETWORK_YAML.into()).unwrap();
        assert_eq!(dto.mdns_service_types, vec!["_testbridge._tcp.local."]);
        assert_eq!(dto.ssdp_search_targets, vec!["urn:test:device:bridge:1"]);
        assert_eq!(dto.default_port, Some(8081));
    }

    #[test]
    fn an_mdns_service_type_alone_is_strong() {
        let device = NetworkDeviceDto {
            service_types: vec!["_testbridge._tcp.local".into()],
            ..anonymous_host()
        };
        let matches = match_network_device(vec![network_identity()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        assert_eq!(matches[0].matched_service_types.len(), 1);
    }

    #[test]
    fn a_trailing_dot_is_not_a_missed_device() {
        // Specs and devices both write `_x._tcp`, `_x._tcp.local` and
        // `_x._tcp.local.` interchangeably.
        for advertised in ["_testbridge._tcp", "_TestBridge._TCP.local."] {
            let device = NetworkDeviceDto {
                service_types: vec![advertised.into()],
                ..anonymous_host()
            };
            let matches = match_network_device(vec![network_identity()], device);
            assert_eq!(matches.len(), 1, "{advertised} should have matched");
        }
    }

    #[test]
    fn an_ssdp_search_target_alone_is_strong() {
        let device = NetworkDeviceDto {
            ssdp_targets: vec!["urn:test:device:bridge:1".into()],
            ..anonymous_host()
        };
        let matches = match_network_device(vec![network_identity()], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
    }

    #[test]
    fn a_hostname_prefix_alone_is_likely() {
        // Network devices carry their branding in the hostname rather than in
        // any advertised "name" field.
        let device = NetworkDeviceDto {
            hostname: Some("TestBridge-083e013d.local".into()),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![network_identity()], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
        assert!(matches[0].matched_by_name_prefix);
    }

    #[test]
    fn a_default_port_alone_matches_nothing() {
        // Port 8081 is not evidence of anything much, and port 80 is evidence
        // of nothing at all — so a port on its own does not admit a match. Two
        // specs in the catalogue declare a port and nothing else, and while the
        // port was admitting they claimed every host answering on it: any
        // router admin page came back "Possibly Rachio".
        let mut identity = network_identity();
        identity.mdns_service_types.clear();
        identity.ssdp_search_targets = vec![];
        identity.local_name_prefixes = vec![];

        let device = NetworkDeviceDto {
            port: Some(8081),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![identity], device);
        assert!(
            matches.is_empty(),
            "a matched port is not evidence of anything"
        );
    }

    #[test]
    fn a_network_match_reports_no_ble_axes() {
        let device = NetworkDeviceDto {
            service_types: vec!["_testbridge._tcp.local".into()],
            ..anonymous_host()
        };
        let matches = match_network_device(vec![network_identity()], device);
        assert!(matches[0].matched_service_uuids.is_empty());
        assert!(matches[0].matched_company_ids.is_empty());
        assert!(matches[0].matched_mac_prefix.is_none());
    }

    #[test]
    fn a_ble_only_spec_matches_no_network_device() {
        // scan_identity() has no mdns/ssdp/port, so it must never claim a host.
        let device = NetworkDeviceDto {
            name: "TEST_Kitchen".into(),
            service_types: vec!["_testbridge._tcp.local".into()],
            port: Some(8081),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![scan_identity()], device);
        assert!(
            matches.is_empty(),
            "a BLE spec's local_name_prefix must not be enough on its own here"
        );
    }

    #[test]
    fn a_shared_search_target_alone_is_not_evidence() {
        // The regression this whole split exists for. hue-bridge.yaml declares
        // `upnp:rootdevice`, and the Wi-Fi scan's M-SEARCH uses `ST: ssdp:all`,
        // which every UPnP responder answers with exactly that. Before the
        // split, the router, the printer and the NAS were each reported Strong
        // and badged "Philips Hue Bridge".
        //
        // Weakening it to Possible was not enough, and the port axis above says
        // why in the same words: an identifier a whole category volunteers
        // ranks a device, it does not name one. A list of twenty "possibly"
        // rows for one web server is not a weaker answer than a wrong one, it
        // is the same answer with a hedge on it.
        let mut identity = network_identity();
        identity.mdns_service_types.clear();
        identity.ssdp_search_targets = vec!["upnp:rootdevice".into()];
        identity.local_name_prefix_clear();

        let device = NetworkDeviceDto {
            ssdp_targets: vec!["upnp:rootdevice".into()],
            ..anonymous_host()
        };
        assert!(match_network_device(vec![identity], device).is_empty());
    }

    /// What the user asked for when the generic targets came back: a random
    /// router is a generic router, and the SAME announcement from a host in
    /// the maker's own address block is the maker's device.
    fn rootdevice_identity_with_oui(confidence: MacPrefixConfidence) -> SpecIdentityDto {
        let mut identity = network_identity();
        identity.mdns_service_types.clear();
        identity.ssdp_search_targets = vec!["upnp:rootdevice".into()];
        identity.local_name_prefix_clear();
        identity.mac_prefixes = vec![MacPrefixDto {
            prefix: "00:17:88".into(),
            confidence,
        }];
        identity
    }

    #[test]
    fn a_random_router_is_not_the_spec_that_declares_rootdevice() {
        let identity = rootdevice_identity_with_oui(MacPrefixConfidence::Medium);
        for (mac, udn) in [
            (None, None),
            // Somebody else's hardware, by address and by UUID node.
            (Some("A0:40:A0:11:22:33"), None),
            (None, Some("uuid:11111111-2222-1333-8444-a040a0112233")),
            // A UUID with no node at all.
            (None, Some("uuid:Upnp-BasicDevice-1_0-001788aabbcc")),
        ] {
            let device = NetworkDeviceDto {
                ssdp_targets: vec!["upnp:rootdevice".into()],
                mac: mac.map(str::to_string),
                ssdp_udn: udn.map(str::to_string),
                ..anonymous_host()
            };
            assert!(
                match_network_device(vec![identity.clone()], device).is_empty(),
                "mac {mac:?} udn {udn:?} must stay a generic UPnP device"
            );
        }
    }

    #[test]
    fn a_shared_target_from_the_makers_own_block_is_likely_that_spec() {
        let identity = rootdevice_identity_with_oui(MacPrefixConfidence::Medium);
        for (mac, udn) in [
            (Some("00:17:88:10:22:01"), None),
            // The route iOS has: no ARP, but the USN's UUID ends in the MAC.
            (None, Some("uuid:2f402f80-da50-11e1-9b23-001788102201")),
            (
                None,
                Some("UUID:2F402F80-DA50-11E1-9B23-001788102201::upnp:rootdevice"),
            ),
        ] {
            let device = NetworkDeviceDto {
                ssdp_targets: vec!["upnp:rootdevice".into()],
                mac: mac.map(str::to_string),
                ssdp_udn: udn.map(str::to_string),
                ..anonymous_host()
            };
            let matches = match_network_device(vec![identity.clone()], device);
            assert_eq!(matches.len(), 1, "mac {mac:?} udn {udn:?}");
            // The maker and the class, not proof of the model.
            assert_eq!(matches[0].confidence, MatchConfidence::Likely);
        }
    }

    #[test]
    fn a_low_confidence_block_does_not_narrow_a_shared_target() {
        // A chip vendor's block is on every product that carries the module.
        let identity = rootdevice_identity_with_oui(MacPrefixConfidence::Low);
        let device = NetworkDeviceDto {
            ssdp_targets: vec!["upnp:rootdevice".into()],
            mac: Some("00:17:88:10:22:01".into()),
            ..anonymous_host()
        };
        assert!(match_network_device(vec![identity], device).is_empty());
    }

    #[test]
    fn the_udn_node_never_admits_without_a_matched_target() {
        // The OUI corroborates; it is the announcement that admits.
        let identity = rootdevice_identity_with_oui(MacPrefixConfidence::Medium);
        let device = NetworkDeviceDto {
            ssdp_targets: vec!["urn:schemas-upnp-org:device:MediaServer:1".into()],
            ssdp_udn: Some("uuid:2f402f80-da50-11e1-9b23-001788102201".into()),
            ..anonymous_host()
        };
        assert!(match_network_device(vec![identity], device).is_empty());
    }

    #[test]
    fn discovery_method_ssdp_targets_reach_the_identity() {
        let spec = crate::spec::parser::parse_device_spec(
            r#"
schema_version: "1.0"
device:
  name: "Method Bridge"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "wifi"
  identification:
    ssdp_search_targets: ["urn:acme:device:bridge:1"]
    default_port: 80
  discovery:
    methods:
      - type: "ssdp"
        ssdp:
          search_targets:
            - "upnp:rootdevice"
            - "URN:ACME:device:bridge:1"
      - type: "ssdp"
        ssdp:
          multicast_port: 1982
          search_targets: ["wifi_bulb"]
"#,
        )
        .expect("parses");
        assert_eq!(
            DeviceSpecDto::from(&spec).ssdp_search_targets,
            vec!["urn:acme:device:bridge:1", "upnp:rootdevice"],
            "identification first, methods after, another port's target left out"
        );
    }

    /// The UPnP AV device classes are the same shape as `upnp:rootdevice`
    /// one level down: bose-soundtouch and hisense-vidaa both declare
    /// `MediaRenderer:1`, squeezebox declares `MediaServer:1`, and every
    /// Sonos, smart TV and NAS on the link answers one of them. A host whose
    /// only signal is such a class is a renderer or a server, not a product.
    #[test]
    fn a_generic_upnp_device_class_alone_is_not_evidence() {
        for shared in [
            "urn:schemas-upnp-org:device:MediaRenderer:1",
            "urn:schemas-upnp-org:device:MediaServer:1",
        ] {
            let mut identity = network_identity();
            identity.mdns_service_types.clear();
            identity.ssdp_search_targets = vec![shared.into()];
            identity.local_name_prefix_clear();

            let device = NetworkDeviceDto {
                ssdp_targets: vec![shared.into()],
                ..anonymous_host()
            };
            assert!(
                match_network_device(vec![identity], device).is_empty(),
                "{shared} is answered by a whole category of hardware"
            );
        }
    }

    /// The other half: a spec that also names a vendor type still matches,
    /// at Strong, and the shared class is reported beside it — it
    /// corroborates, it just never carries the match by itself.
    #[test]
    fn a_generic_upnp_device_class_still_corroborates_a_vendor_type() {
        let mut identity = network_identity();
        identity.ssdp_search_targets = vec!["urn:schemas-upnp-org:device:MediaRenderer:1".into()];

        let device = NetworkDeviceDto {
            service_types: vec!["_testbridge._tcp.local".into()],
            ssdp_targets: vec!["urn:schemas-upnp-org:device:MediaRenderer:1".into()],
            ..anonymous_host()
        };
        let matches = match_network_device(vec![identity], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        assert_eq!(matches[0].matched_service_types.len(), 2);
    }

    #[test]
    fn a_shared_mdns_type_alone_is_not_evidence() {
        // roku-ecp declares `_airplay._tcp`, lifx-z and rachio declare
        // `_hap._tcp`. An Apple TV is not a Roku; a HomeKit plug is not a
        // sprinkler controller, and saying "possibly a sprinkler controller"
        // about every HomeKit accessory in the house is not a smaller version
        // of that mistake.
        for shared in [
            "_airplay._tcp.local.",
            "_hap._tcp.local.",
            "_http._tcp.local.",
        ] {
            let mut identity = network_identity();
            identity.mdns_service_types = vec![shared.into()];
            identity.ssdp_search_targets = vec![];
            identity.local_name_prefix_clear();

            let device = NetworkDeviceDto {
                service_types: vec![shared.into()],
                ..anonymous_host()
            };
            assert!(
                match_network_device(vec![identity], device).is_empty(),
                "{shared} is answered by a whole ecosystem"
            );
        }
    }

    /// The other half, and the reason the rule is "narrowed" rather than
    /// "never": a spec that says WHICH `_http._tcp` it means has named a
    /// device. ESPHome's is `config_hash` in the TXT records — every node with
    /// a web API has one, every other web server on the link does not.
    #[test]
    fn a_narrowed_shared_mdns_type_is_evidence() {
        let mut identity = network_identity();
        identity.mdns_service_types = vec!["_http._tcp.local.".into()];
        identity.ssdp_search_targets = vec![];
        identity.local_name_prefix_clear();
        identity.txt_match_groups = vec![TxtMatchGroupDto {
            service_types: vec!["_http._tcp".into()],
            conditions: vec![TxtMatchDto {
                key: "config_hash".into(),
                kind: "present".into(),
                value: None,
            }],
        }];

        let bare_web_server = NetworkDeviceDto {
            service_types: vec!["_http._tcp.local.".into()],
            ..anonymous_host()
        };
        assert!(
            match_network_device(vec![identity.clone()], bare_web_server).is_empty(),
            "the narrowing has to HOLD, not merely be declared"
        );

        let node = NetworkDeviceDto {
            service_types: vec!["_http._tcp.local.".into()],
            txt: std::collections::HashMap::from([("config_hash".into(), "abc".into())]),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![identity], node);
        assert_eq!(matches.len(), 1, "a narrowed shared type names a device");
        // And it ranks. Admitting at Possible is not the same as identifying:
        // the scan treats Possible as too weak to name a product, so a match
        // that never reaches Strong leaves the device reading "Unknown" on
        // evidence this code deliberately collected. Asserting only the COUNT
        // is what let that ship.
        assert_eq!(
            matches[0].confidence,
            MatchConfidence::Strong,
            "a spec that named conditions and had them hold has earned the type"
        );
    }

    /// The printer catch-all rule, both directions:
    ///  - a generic `platform_fallback` printer spec (identify_only, no
    ///    `txt_match`) RECOGNISES a printer with no spec of its own — an
    ///    unnarrowed shared type now admits when the spec is its declared
    ///    fallback and nobody narrowed it (Likely, "a printer"); and
    ///  - it STANDS ASIDE for a product that narrows the same shared type: the
    ///    Brother QL, which earns `_ipp`/`_pdl-datastream` with a
    ///    `ty`-contains-model condition and is also known by its Bonjour
    ///    instance name, wins at Strong and the fallback drops out entirely.
    #[test]
    fn the_generic_printer_fallback_recognises_unknowns_but_yields_to_a_product() {
        fn printer_types() -> Vec<String> {
            vec![
                "_ipp._tcp.local.".into(),
                "_pdl-datastream._tcp.local.".into(),
            ]
        }

        // The generic printer: the declared platform_fallback for the shared
        // printer types, no narrowing of its own.
        let mut generic = network_identity();
        generic.device_name = "Network Printer".into();
        generic.manufacturer = "Generic".into();
        generic.integration = Some("identify_only".into());
        generic.local_name_prefix_clear();
        generic.ssdp_search_targets = vec![];
        generic.lan_protocols = vec![];
        generic.mac_prefixes = vec![];
        generic.mdns_service_types = printer_types();
        generic.txt_match_groups = vec![];
        generic.platform_fallback_types = vec!["_ipp._tcp".into(), "_pdl-datastream._tcp".into()];

        // The Brother QL: narrows the same types to its model, and is also known
        // by its Bonjour instance name.
        let mut brother = network_identity();
        brother.device_name = "Brother QL-1110NWB".into();
        brother.manufacturer = "Brother".into();
        brother.integration = None;
        brother.ssdp_search_targets = vec![];
        brother.lan_protocols = vec![];
        brother.mac_prefixes = vec![];
        brother.local_name_prefixes = vec!["Brother QL-1110NWB".into()];
        brother.mdns_service_types = printer_types();
        brother.txt_match_groups = vec![TxtMatchGroupDto {
            service_types: vec!["_ipp._tcp".into(), "_pdl-datastream._tcp".into()],
            conditions: vec![TxtMatchDto {
                key: "ty".into(),
                kind: "contains".into(),
                value: Some("QL-1110NWB".into()),
            }],
        }];
        brother.platform_fallback_types = vec![];

        // 1. A real Brother QL: the product wins Strong, the fallback drops out.
        let brother_device = NetworkDeviceDto {
            name: "Brother QL-1110NWB".into(),
            service_types: printer_types(),
            txt: std::collections::HashMap::from([
                ("rp".into(), "ipp/print".into()),
                ("ty".into(), "Brother QL-1110NWB".into()),
            ]),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![generic.clone(), brother.clone()], brother_device);
        assert_eq!(
            matches.first().map(|m| m.device_name.as_str()),
            Some("Brother QL-1110NWB"),
            "the narrowed label printer must win"
        );
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        assert!(
            matches.iter().all(|m| m.device_name != "Network Printer"),
            "the fallback must stand aside where the product narrowed the type"
        );

        // 2. An HP with no spec of its own: recognised via the fallback (Likely),
        //    not left an anonymous row. The Brother does not match it.
        let hp = NetworkDeviceDto {
            name: "HP Color LaserJet".into(),
            service_types: vec!["_ipp._tcp.local.".into()],
            txt: std::collections::HashMap::from([
                ("rp".into(), "ipp/print".into()),
                ("ty".into(), "HP Color LaserJet".into()),
            ]),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![generic.clone(), brother.clone()], hp);
        assert_eq!(
            matches.first().map(|m| m.device_name.as_str()),
            Some("Network Printer"),
            "a printer with no product spec is recognised via the fallback"
        );
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);

        // 3. A bare web server (also _ipp-less, no rp/ty) is NOT a printer: the
        //    fallback only admits where the device actually advertises the type.
        let not_a_printer = NetworkDeviceDto {
            name: "some-nas".into(),
            service_types: vec!["_smb._tcp.local.".into()],
            ..anonymous_host()
        };
        assert!(
            match_network_device(vec![generic, brother], not_a_printer).is_empty(),
            "the fallback must not claim a device that never advertised a printer type"
        );
    }

    // ── Brother QL test label ───────────────────────────────────────────────

    /// A QL-shaped spec with the real QL-1110NWB head (1296 dots / 162 bytes
    /// a row), so the geometry under test is the geometry that ships.
    fn brother_spec_yaml(head_dots: u32) -> String {
        format!(
            r#"
device:
  name: "Brother QL-1110NWB Label Printer"
  manufacturer: "Brother Industries"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "printer"
  transport: "tcp-raw"
  identification:
    default_port: 9100
  features:
    - type: "image_upload"
      max_width: {head_dots}
      max_height: 35434
      format: "1bit-bitmap"
  protocol_handler: "brother_ql_raster"
"#
        )
    }

    /// The job header a QL raster job opens with: 4 bytes of mode, 200 of
    /// invalidate, 2 of init, then `ESC i z` and its ten bytes. Everything
    /// this test reads is at a fixed offset, so the header is decoded rather
    /// than matched byte-for-byte — a change to the cut or margin commands
    /// after it should not rewrite these tests.
    fn brother_job_header(job: &[u8]) -> (u8, u8, u8, u32) {
        const MEDIA_AND_QUALITY: usize = 4 + 200 + 2;
        assert_eq!(
            &job[MEDIA_AND_QUALITY..MEDIA_AND_QUALITY + 3],
            &[0x1B, 0x69, 0x7A],
            "the media/quality command should open the job"
        );
        let b = &job[MEDIA_AND_QUALITY + 3..];
        let rows = u32::from_le_bytes([b[4], b[5], b[6], b[7]]);
        (b[1], b[2], b[3], rows) // media type, width mm, length mm, rows
    }

    /// The dots the first raster row lights, as (leftmost dot index from the
    /// head's left edge, count). The test label's first row is its top
    /// border, so every dot of the canvas is black there — which makes the
    /// row a direct readout of the canvas width and where it sits on the
    /// head.
    fn brother_first_row_span(job: &[u8], head_dots: usize) -> (usize, usize) {
        let start = job
            .windows(2)
            .position(|w| w == [0x67, 0x00])
            .expect("the job should carry at least one raster row");
        let row_bytes = head_dots / 8;
        // `g 0x00 n <data>`: the marker carries the length's high byte, so the
        // count is the ONE byte after it.
        assert_eq!(
            job[start + 2] as usize,
            row_bytes,
            "a raster row is one full head width"
        );
        let row = &job[start + 3..start + 3 + row_bytes];
        let lit: Vec<usize> = (0..head_dots)
            .filter(|i| row[i / 8] & (0x80 >> (i % 8)) != 0)
            .collect();
        let first = *lit.first().expect("the border row is not blank");
        // Contiguous by construction — a border row is solid — and asserting
        // it is what makes "count" mean "width".
        assert_eq!(
            lit,
            (first..first + lit.len()).collect::<Vec<_>>(),
            "the top border should be one solid run"
        );
        // The encoder mirrors the canvas, so canvas column 0 lands at the
        // head's LAST dot index. Reported from the left edge of the printed
        // run, which is what the geometry is stated in.
        (head_dots - first - lit.len(), lit.len())
    }

    /// Continuous tape: the canvas is the media width in dots at 300 dpi, and
    /// the strip is the fixed 400 rows a tape with no label boundary can
    /// safely take.
    #[test]
    fn a_continuous_test_label_is_the_media_width_in_dots_by_a_fixed_strip() {
        let job = render_brother_ql_test_label(
            brother_spec_yaml(1296),
            BrotherQlJobParamsDto {
                media_width_mm: 62,
                media_length_mm: 0,
                media_die_cut: false,
                auto_cut: true,
            },
        )
        .expect("a 62mm continuous test label should encode");
        let (media_type, width_mm, length_mm, rows) = brother_job_header(&job);
        assert_eq!(media_type, 0x0A, "continuous");
        assert_eq!((width_mm, length_mm), (62, 0));
        assert_eq!(rows, 400, "continuous tape takes the fixed strip");
        // 62 mm at 300 dpi is 732 dots, comfortably inside the 1296-dot head.
        let (_, width) = brother_first_row_span(&job, 1296);
        assert_eq!(width, 732);
    }

    /// The ~44-dot dead zone at the right of the head. A media width wider
    /// than the head can print is capped at what prints, or the box's right
    /// edge simply is not on the label.
    #[test]
    fn a_test_label_stays_off_the_heads_dead_zone() {
        let job = render_brother_ql_test_label(
            brother_spec_yaml(1296),
            BrotherQlJobParamsDto {
                // 111 mm is 1311 dots — wider than the whole head.
                media_width_mm: 111,
                media_length_mm: 0,
                media_die_cut: false,
                auto_cut: false,
            },
        )
        .expect("an over-wide media should still encode, capped");
        let (_, width) = brother_first_row_span(&job, 1296);
        assert_eq!(width, 1296 - 44, "capped at what the head actually prints");
    }

    /// A die-cut label HAS a boundary, and the raw mm→dots length overshoots
    /// it by the inter-label gap. The canvas undershoots by ~1/8 so the test
    /// box stays inside one label instead of running onto the next.
    #[test]
    fn a_die_cut_test_label_undershoots_the_label_length() {
        let job = render_brother_ql_test_label(
            brother_spec_yaml(1296),
            BrotherQlJobParamsDto {
                media_width_mm: 29,
                media_length_mm: 90,
                media_die_cut: true,
                auto_cut: true,
            },
        )
        .expect("a 29x90 die-cut test label should encode");
        let (media_type, width_mm, length_mm, rows) = brother_job_header(&job);
        assert_eq!(media_type, 0x0B, "die-cut");
        assert_eq!((width_mm, length_mm), (29, 90));
        // 90 mm at 300 dpi is 1062 dots; 1062 - 1062/8 = 930.
        assert_eq!(rows, 930);
        assert!(
            rows < 1062,
            "the box must end before the label does, not at the gap"
        );
    }

    /// The two `.max(8)` clamps, which are `max` and not `clamp` precisely
    /// because a malformed spec can cross their bounds. A head narrower than
    /// its own dead zone, and a zero media width, must both produce a small
    /// label rather than a panic or an empty canvas.
    #[test]
    fn a_degenerate_head_or_media_clamps_instead_of_panicking() {
        // A 16-dot head: `1296 - 44` has nothing to give, so the printable
        // width floors at 8 rather than at 0 (or underflowing).
        let job = render_brother_ql_test_label(
            brother_spec_yaml(16),
            BrotherQlJobParamsDto {
                media_width_mm: 12,
                media_length_mm: 0,
                media_die_cut: false,
                auto_cut: false,
            },
        )
        .expect("a tiny head should clamp, not crash");
        assert_eq!(brother_first_row_span(&job, 16).1, 8);

        // Zero media width (no media loaded, or a status reply that said so).
        let job = render_brother_ql_test_label(
            brother_spec_yaml(1296),
            BrotherQlJobParamsDto {
                media_width_mm: 0,
                media_length_mm: 0,
                media_die_cut: false,
                auto_cut: false,
            },
        )
        .expect("a zero media width should clamp, not crash");
        assert_eq!(brother_first_row_span(&job, 1296).1, 8);

        // A die-cut label of zero length: one row, not zero and not a panic.
        let job = render_brother_ql_test_label(
            brother_spec_yaml(1296),
            BrotherQlJobParamsDto {
                media_width_mm: 29,
                media_length_mm: 0,
                media_die_cut: true,
                auto_cut: false,
            },
        )
        .expect("a zero-length die-cut label should clamp, not crash");
        assert_eq!(brother_job_header(&job).3, 1);
    }

    /// `camera_for_device` parses the `camera:` block into the typed feed +
    /// keepalive the viewer consumes (it used to be parsed by nothing), and
    /// serialises the WebSocket keepalive params to JSON for the FFI.
    #[test]
    fn camera_for_device_parses_streams_and_keepalive() {
        let yaml = r#"
device:
  name: "Snapmaker-ish"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "printer"
camera:
  streams:
    - name: "built-in"
      transport: "mjpeg_snapshot_poll"
      url_template: "http://{address}/server/files/camera/monitor.jpg"
      served_by: "device"
      target_fps: 1
  keepalive:
    transport: "websocket_jsonrpc"
    url_template: "ws://{address}/websocket"
    start_method: "camera.start_monitor"
    start_params:
      domain: "lan"
      interval: 0
      expect_pw: false
    stop_method: "camera.stop_monitor"
    stop_params:
      domain: "lan"
    interval_seconds: 5
"#;
        let cam = camera_for_device(yaml.to_string())
            .unwrap()
            .expect("has a camera");
        assert_eq!(cam.streams.len(), 1);
        let s = &cam.streams[0];
        assert_eq!(s.transport, "mjpeg_snapshot_poll");
        assert_eq!(
            s.url_template,
            "http://{address}/server/files/camera/monitor.jpg"
        );
        assert_eq!(s.target_fps, Some(1));

        let k = cam.keepalive.expect("has keepalive");
        assert_eq!(k.transport.as_deref(), Some("websocket_jsonrpc"));
        assert_eq!(k.url_template.as_deref(), Some("ws://{address}/websocket"));
        assert_eq!(k.start_method.as_deref(), Some("camera.start_monitor"));
        assert_eq!(k.interval_seconds, Some(5));
        // Params serialise to a JSON object the caller sends verbatim.
        let params: serde_json::Value =
            serde_json::from_str(&k.start_params_json.unwrap()).unwrap();
        assert_eq!(params["domain"], "lan");
        assert_eq!(params["interval"], 0);
        assert_eq!(params["expect_pw"], false);
        let stop: serde_json::Value = serde_json::from_str(&k.stop_params_json.unwrap()).unwrap();
        assert_eq!(stop["domain"], "lan");
    }

    /// A keepalive block that cannot be rendered as JSON is REPORTED. These
    /// params are the body of the call that opens the camera session, so
    /// dropping them silently sent `camera.start_monitor` with no arguments
    /// and left a black frame with no reason on it.
    #[test]
    fn camera_keepalive_params_that_cannot_be_json_are_refused_by_name() {
        let yaml = r#"
device:
  name: "Snapmaker-ish"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "printer"
camera:
  streams:
    - transport: "mjpeg_snapshot_poll"
      url_template: "http://{address}/monitor.jpg"
  keepalive:
    transport: "websocket_jsonrpc"
    url_template: "ws://{address}/websocket"
    start_method: "camera.start_monitor"
    start_params:
      ? [lan, 0]
      : "a sequence key, which JSON has no spelling for"
"#;
        let err = camera_for_device(yaml.to_string())
            .expect_err("an unrenderable keepalive must not pass as a working one");
        assert!(
            err.to_string().contains("start_params"),
            "the failure should name the field: {err}"
        );
    }

    /// A spec with no camera block yields None (not an error).
    #[test]
    fn camera_for_device_is_none_without_a_camera_block() {
        let yaml = r#"
device:
  name: "No Camera"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "wifi"
  category: "light"
"#;
        assert!(camera_for_device(yaml.to_string()).unwrap().is_none());
    }

    /// The OUI is evidence on Wi-Fi, exactly as it is on BLE.
    ///
    /// Twelve specs declare `mac_prefixes` and the network matcher had no axis
    /// to spend them on, while the Ubiquiti and MikroTik transports were
    /// parsing a real address off the wire and leaving it in the TXT map where
    /// nothing looked. An IP is a DHCP lease and a hostname is whatever the
    /// owner typed; the OUI names the company that built the hardware.
    #[test]
    fn a_matching_oui_corroborates_a_network_match() {
        let mut identity = network_identity();
        identity.mac_prefixes = vec![MacPrefixDto {
            prefix: "AA:BB:CC".into(),
            confidence: MacPrefixConfidence::High,
        }];

        let device = NetworkDeviceDto {
            service_types: vec!["_testbridge._tcp.local".into()],
            mac: Some("aa:bb:cc:11:22:33".into()),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![identity.clone()], device);
        assert_eq!(matches.len(), 1);
        assert_eq!(
            matches[0]
                .matched_mac_prefix
                .as_ref()
                .map(|p| p.prefix.as_str()),
            Some("AA:BB:CC"),
            "the axis has to be reported, or the UI cannot say why it matched"
        );

        // A different manufacturer's address is not this spec's device — the
        // service type still carries the match, but the OUI does not.
        let other = NetworkDeviceDto {
            service_types: vec!["_testbridge._tcp.local".into()],
            mac: Some("11:22:33:44:55:66".into()),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![identity], other);
        assert!(matches[0].matched_mac_prefix.is_none());
    }

    /// And it never admits on its own: an OUI says who built the hardware, not
    /// what the hardware is, and one company builds many products.
    #[test]
    fn an_oui_alone_does_not_claim_a_host() {
        let mut identity = network_identity();
        identity.mdns_service_types.clear();
        identity.ssdp_search_targets = vec![];
        identity.lan_protocols = vec![];
        identity.local_name_prefix_clear();
        identity.mac_prefixes = vec![MacPrefixDto {
            prefix: "AA:BB:CC".into(),
            confidence: MacPrefixConfidence::High,
        }];

        let device = NetworkDeviceDto {
            mac: Some("aa:bb:cc:11:22:33".into()),
            ..anonymous_host()
        };
        assert!(match_network_device(vec![identity], device).is_empty());
    }

    #[test]
    fn a_vendor_specific_mdns_type_is_still_strong() {
        // The other half of the contract: splitting shared identifiers out must
        // not weaken a real one. `_testbridge._tcp` belongs to one product.
        let device = NetworkDeviceDto {
            service_types: vec!["_testbridge._tcp.local".into()],
            ..anonymous_host()
        };
        let matches = match_network_device(vec![network_identity()], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
    }

    #[test]
    fn a_shared_type_still_corroborates_a_real_signal() {
        // A shared identifier is not evidence on its own, but it does not
        // subtract either: the vendor-specific type still carries the match.
        let mut identity = network_identity();
        identity.ssdp_search_targets = vec!["upnp:rootdevice".into()];

        let device = NetworkDeviceDto {
            service_types: vec!["_testbridge._tcp.local".into()],
            ssdp_targets: vec!["upnp:rootdevice".into()],
            ..anonymous_host()
        };
        let matches = match_network_device(vec![identity], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
        assert_eq!(
            matches[0].matched_service_types.len(),
            2,
            "both are reported even though only one of them ranks"
        );
    }

    #[test]
    fn a_default_port_does_not_promote_a_name_prefix() {
        // Port 80 says nothing about who is listening, which the DTO's own doc
        // comment states — so it must not be half of a "two signals agree"
        // promotion, for the same reason a shared block is not.
        let mut identity = network_identity();
        identity.mdns_service_types.clear();
        identity.ssdp_search_targets = vec![];

        let device = NetworkDeviceDto {
            hostname: Some("TestBridge-1.local".into()),
            port: Some(8081),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![identity], device);
        assert_eq!(matches[0].confidence, MatchConfidence::Likely);
    }

    #[test]
    fn network_matches_come_back_best_first() {
        // Weak matches on its shared search target alone, which ranks but never
        // promotes; the full identity matches on its own mDNS type.
        let mut weak = network_identity();
        weak.device_name = "Weak".into();
        weak.mdns_service_types.clear();
        weak.ssdp_search_targets = vec!["upnp:rootdevice".into()];
        weak.local_name_prefixes = vec![];

        let device = NetworkDeviceDto {
            hostname: Some("TestBridge-1.local".into()),
            service_types: vec!["_testbridge._tcp.local".into()],
            ssdp_targets: vec!["upnp:rootdevice".into()],
            port: Some(8081),
            ..anonymous_host()
        };
        let matches = match_network_device(vec![weak, network_identity()], device);
        // The weak one does not appear at all any more: its only axis is a
        // search target every UPnP responder answers, and an identifier a
        // whole category volunteers is not evidence. Ordering is still what
        // this test is about — the survivor is the one that named the device.
        assert_eq!(matches.len(), 1);
        assert_eq!(matches[0].device_name, "Test Bridge");
        assert_eq!(matches[0].confidence, MatchConfidence::Strong);
    }

    #[test]
    fn network_match_no_results() {
        assert!(match_network_device(vec![network_identity()], anonymous_host()).is_empty());
    }

    #[test]
    fn post_connect_matches_carry_confidence() {
        // The two matchers share one core, so the post-connect path reports the
        // same confidence vocabulary as the scan path.
        let dto = load_device_spec(TEST_YAML.into()).unwrap();
        let results = match_device_to_spec(
            vec![dto],
            "Unknown".into(),
            vec!["0000fff0-0000-1000-8000-00805f9b34fb".into()],
        );
        assert_eq!(results[0].confidence, MatchConfidence::Strong);
    }

    #[test]
    fn encode_decode_roundtrip_via_spec() {
        let bytes = encode_command(
            Some(TEST_YAML.into()),
            None,
            "0000fff1-0000-1000-8000-00805f9b34fb".into(),
            "power_on".into(),
            HashMap::new(),
        )
        .unwrap();
        assert_eq!(bytes, vec![0x01, 0x01]);

        let values = decode_value(
            Some(TEST_YAML.into()),
            None,
            "0000fff2-0000-1000-8000-00805f9b34fb".into(),
            vec![1, 80],
        )
        .unwrap();
        assert_eq!(values.len(), 2);

        let power = values.iter().find(|v| v.name == "power_state").unwrap();
        assert_eq!(power.bool_value, Some(true));

        let brightness = values.iter().find(|v| v.name == "brightness").unwrap();
        assert_eq!(brightness.uint_value, Some(80));
    }

    #[test]
    fn identify_battery_and_device_info() {
        let uuids = vec![
            "0000180f-0000-1000-8000-00805f9b34fb".to_string(), // Battery
            "0000180a-0000-1000-8000-00805f9b34fb".to_string(), // Device Info
            "0000fff0-0000-1000-8000-00805f9b34fb".to_string(), // Custom (unknown)
        ];
        let profiles = identify_standard_profiles(uuids);
        assert_eq!(profiles.len(), 2);

        let battery = profiles
            .iter()
            .find(|p| p.name == "Battery Service")
            .unwrap();
        assert_eq!(battery.characteristics.len(), 2);
        assert_eq!(battery.characteristics[0].name, "Battery Level");
        assert!(battery.characteristics[0].can_read);
        assert!(battery.characteristics[0].can_notify);

        let device_info = profiles
            .iter()
            .find(|p| p.name == "Device Information")
            .unwrap();
        assert_eq!(device_info.characteristics.len(), 7);
    }

    #[test]
    fn identify_no_standard_profiles() {
        let uuids = vec!["0000fff0-0000-1000-8000-00805f9b34fb".to_string()];
        let profiles = identify_standard_profiles(uuids);
        assert!(profiles.is_empty());
    }

    #[test]
    fn identify_standard_profiles_lowercases_service_uuid() {
        // The scanner may report uppercase UUIDs; the DTO must come back
        // lowercased, matching match_device_to_spec's casing contract.
        let uuids = vec!["0000180F-0000-1000-8000-00805F9B34FB".to_string()];
        let profiles = identify_standard_profiles(uuids);
        assert_eq!(profiles.len(), 1);
        assert_eq!(profiles[0].uuid, "0000180f-0000-1000-8000-00805f9b34fb");
    }

    #[test]
    fn decode_via_standard_battery_profile() {
        let values =
            decode_value(None, Some("180f".to_string()), "2a19".to_string(), vec![85]).unwrap();
        assert_eq!(values.len(), 1);
        assert_eq!(values[0].name, "battery_percent");
        assert_eq!(values[0].uint_value, Some(85));
    }

    #[test]
    fn decode_via_standard_device_info_profile() {
        let values = decode_value(
            None,
            Some("180a".to_string()),
            "2a29".to_string(),
            b"TestCorp".to_vec(),
        )
        .unwrap();
        assert_eq!(values.len(), 1);
        assert_eq!(values[0].name, "value");
        assert_eq!(values[0].string_value, Some("TestCorp".to_string()));
    }

    #[test]
    fn decode_unknown_service_with_no_spec_fails() {
        let result = decode_value(None, Some("fff0".to_string()), "fff1".to_string(), vec![0]);
        assert!(result.is_err());
    }

    #[test]
    fn decode_with_no_spec_or_service_fails() {
        let result = decode_value(None, None, "anything".to_string(), vec![0]);
        assert!(result.is_err());
    }

    #[test]
    fn decode_carries_format_scale_and_unit_across_the_boundary() {
        // The SIG temperature characteristic reports hundredths of a degree, and
        // upstream specs declare that on the format field. If the multiplier
        // does not cross the FFI boundary the UI has no way to recover it, and
        // 23.5 °C renders as 2350.
        let yaml = r#"
device:
  name: "SIG Thermometer"
  manufacturer: "Someone"
  manufacturer_status: "unsupported"
  protocol: "ble"
services:
  - uuid: "0000181a-0000-1000-8000-00805f9b34fb"
    name: "Environmental Sensing"
    characteristics:
      - uuid: "00002a6e-0000-1000-8000-00805f9b34fb"
        name: "Temperature"
        properties: ["read"]
        format:
          - offset: 0
            length: 2
            name: "temperature"
            type: "int16"
            scale: 0.01
            unit: "C"
"#;
        let values = decode_value(
            Some(yaml.to_string()),
            None,
            "00002a6e-0000-1000-8000-00805f9b34fb".to_string(),
            2350i16.to_le_bytes().to_vec(),
        )
        .unwrap();

        assert_eq!(values.len(), 1);
        // The raw reading stays raw — decoding is lossless and the caller
        // applies the conversion.
        assert_eq!(values[0].int_value, Some(2350));
        assert_eq!(values[0].scale, Some(0.01));
        assert_eq!(values[0].unit.as_deref(), Some("C"));
    }

    #[test]
    fn decode_reports_no_scale_when_the_spec_declares_none() {
        // Absence must stay absent: a defaulted scale of 1.0 would be
        // indistinguishable from a declared one, and would let a later bug
        // multiply a raw count silently.
        let values = decode_value(
            Some(TEST_YAML.to_string()),
            None,
            "0000fff2-0000-1000-8000-00805f9b34fb".to_string(),
            vec![1, 80],
        )
        .unwrap();
        assert!(values.iter().all(|v| v.scale.is_none()));
    }

    #[test]
    fn decoded_uint_within_i64_range_does_not_set_string_value() {
        let dto = DecodedValueDto::from(("battery", &DecodedValue::Uint(85)));
        assert_eq!(dto.uint_value, Some(85));
        assert_eq!(dto.string_value, None);
    }

    #[test]
    fn decoded_uint_above_i64_max_surfaces_truthful_value_as_string() {
        // u64::MAX exceeds i64::MAX; the clamp would silently lie about
        // the value. Surface the original via string_value so the UI can
        // show "18446744073709551615" instead of just i64::MAX.
        let dto = DecodedValueDto::from(("counter", &DecodedValue::Uint(u64::MAX)));
        assert_eq!(dto.uint_value, Some(i64::MAX));
        assert_eq!(dto.string_value, Some(u64::MAX.to_string()));
    }

    #[test]
    fn a_decoded_reading_arrives_already_transformed() {
        // The DTO carries the answer, not the ingredients: the consumer that
        // derived `raw * scale + value_offset` for itself is the one that put
        // centidegrees into Home Assistant's long-term statistics.
        let yaml = r#"
device:
  name: "Thermo"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  identification:
    local_name_prefix: "T_"
services:
  - uuid: "0000181a-0000-1000-8000-00805f9b34fb"
    name: "Environmental Sensing"
    characteristics:
      - uuid: "00002a6e-0000-1000-8000-00805f9b34fb"
        name: "temperature"
        properties: ["read"]
        format:
          - name: "temperature"
            type: "int16"
            offset: 0
            length: 2
            scale: 0.01
            unit: "C"
"#;
        let values = decode_value(
            Some(yaml.to_string()),
            None,
            "00002a6e-0000-1000-8000-00805f9b34fb".to_string(),
            2350i16.to_le_bytes().to_vec(),
        )
        .unwrap();

        assert_eq!(values[0].raw_number, Some(2350.0));
        assert_eq!(values[0].decoded_number, Some(23.5));
        assert_eq!(values[0].decoded_text.as_deref(), Some("23.50"));
        assert_eq!(values[0].decimals, Some(2));
        // The raw reading is still there beside it: decoding stays lossless.
        assert_eq!(values[0].int_value, Some(2350));
    }

    #[test]
    fn an_untransformed_reading_renders_as_the_integer_it_is() {
        let values = decode_value(
            Some(TEST_YAML.to_string()),
            None,
            "0000fff2-0000-1000-8000-00805f9b34fb".to_string(),
            vec![1, 80],
        )
        .unwrap();
        // No scale declared, so no decimals invented — "80", not "80.00".
        assert!(values
            .iter()
            .all(|v| v.decimals == Some(0) && v.decoded_number == v.raw_number));
    }

    #[test]
    fn a_uint_above_i64_max_reports_the_truthful_number_not_the_clamp() {
        // uint_value is clamped because FRB has no u64; raw_number and the
        // rendered text are not, so what a person reads is what the device
        // sent.
        let dto = DecodedValueDto::from(("counter", &DecodedValue::Uint(u64::MAX)));
        assert_eq!(dto.raw_number, Some(u64::MAX as f64));
        assert_eq!(dto.decoded_text, Some(u64::MAX.to_string()));
        assert!(dto.raw_number.unwrap() > i64::MAX as f64);
    }

    #[test]
    fn the_on_off_verdict_crosses_with_the_reading() {
        let on = DecodedValueDto::from(("power", &DecodedValue::Bool(true)));
        assert_eq!(on.is_on, Some(true));
        let off = DecodedValueDto::from(("power", &DecodedValue::Bool(false)));
        assert_eq!(off.is_on, Some(false));
        // A number is on when it is nonzero; the entity layer can still name
        // a specific `on_value` and overrule that.
        assert_eq!(
            DecodedValueDto::from(("level", &DecodedValue::Uint(5))).is_on,
            Some(true)
        );
        assert_eq!(
            DecodedValueDto::from(("level", &DecodedValue::Uint(0))).is_on,
            Some(false)
        );
        // Neither a string nor a blob has an on/off verdict to give.
        assert_eq!(
            DecodedValueDto::from(("mode", &DecodedValue::String("eco".into()))).is_on,
            None
        );
        assert_eq!(
            DecodedValueDto::from(("blob", &DecodedValue::Bytes(vec![1, 2]))).is_on,
            None
        );
    }

    #[test]
    fn a_non_finite_float_is_not_a_number_but_keeps_its_text() {
        // A float32 is four bytes straight from the device, and NaN or
        // infinity is a bit pattern like any other. Dart clamps a decoded
        // number into a Slider, which asserts on NaN, so a non-finite reading
        // crosses as no number at all; the text still says what was sent.
        for (value, text) in [
            (f32::NAN, "NaN"),
            (f32::INFINITY, "Infinity"),
            (f32::NEG_INFINITY, "-Infinity"),
        ] {
            for scale in ["", "\n            scale: 0.5"] {
                let yaml = format!(
                    r#"
device:
  name: "Float Probe"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Probe"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "reading"
        properties: ["read"]
        format:
          - name: "reading"
            type: "float32"
            offset: 0
            length: 4{scale}
"#
                );
                let values = decode_value(
                    Some(yaml),
                    None,
                    "0000fff1-0000-1000-8000-00805f9b34fb".to_string(),
                    value.to_le_bytes().to_vec(),
                )
                .unwrap();
                assert_eq!(values[0].raw_number, None, "{text}{scale}");
                assert_eq!(values[0].decoded_number, None, "{text}{scale}");
                assert_eq!(values[0].decoded_text.as_deref(), Some(text));
            }
            // Without a spec's metadata, too.
            let dto = DecodedValueDto::from(("reading", &DecodedValue::Float(value as f64)));
            assert_eq!(dto.raw_number, None);
            assert_eq!(dto.decoded_number, None);
            assert!(dto.decoded_text.is_some());
        }
        // A finite float is untouched.
        let dto = DecodedValueDto::from(("reading", &DecodedValue::Float(1.5)));
        assert_eq!(dto.decoded_number, Some(1.5));
    }

    #[test]
    fn a_bool_is_not_a_number_and_renders_as_a_word() {
        let dto = DecodedValueDto::from(("power", &DecodedValue::Bool(true)));
        assert_eq!(dto.raw_number, None);
        assert_eq!(dto.decoded_number, None);
        assert_eq!(dto.decoded_text.as_deref(), Some("on"));
    }

    #[test]
    fn setup_instructions_dto_carries_the_block_across() {
        let yaml = r#"
device:
  name: "Help Mug"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  setup:
    notes: "Turn it on."
    methods:
      - type: "ble_direct"
        description: "Pair over BLE."
        steps:
          - action: "Hold the button."
            actor: "user"
            expect: "It blinks blue."
        troubleshooting:
          - symptom: "Won't connect."
            causes:
              - "Another phone holds the link."
    factory_reset:
      effect: "Wipes the claim."
      procedures:
        - name: "Factory reset"
          hold_seconds: 15
    rejoin:
      in_place_supported: true
      notes: "Close the other app."
"#;
        let dto = setup_instructions(yaml.to_string()).expect("has instructions");
        assert_eq!(dto.notes.as_deref(), Some("Turn it on."));
        assert_eq!(dto.methods.len(), 1);
        assert_eq!(
            dto.methods[0].steps[0].expect.as_deref(),
            Some("It blinks blue.")
        );
        assert_eq!(dto.methods[0].troubleshooting[0].causes.len(), 1);
        let fr = dto.factory_reset.expect("reset");
        assert_eq!(fr.procedures[0].hold_seconds, Some(15));
        assert_eq!(dto.rejoin.expect("rejoin").in_place_supported, Some(true));
    }

    #[test]
    fn setup_instructions_dto_is_none_without_a_block() {
        let yaml = r#"
device:
  name: "No Help"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
"#;
        assert!(setup_instructions(yaml.to_string()).is_none());
    }

    /// A number entity whose `set_value` command carries its value in a
    /// float32 parameter (the Mousr's `move` shape).
    const FLOAT_COMMAND_SETPOINT_YAML: &str = r#"
device:
  name: "Float Drive"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
    name: "UART"
    characteristics:
      - uuid: "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
        name: "Command"
        properties: ["write"]
        commands:
          move:
            description: "Drive"
            template: [0x30, "{speed}", "{hold}", 0x32]
            parameters:
              speed:
                type: "float32"
                endianness: "little"
              hold:
                type: "float32"
                default: 0.0
entities:
  - platform: number
    name: Drive
    min: -1
    max: 1
    step: 0.1
    commands:
      set_value: move
"#;

    /// A number entity that writes straight to a one-field float32
    /// characteristic, declaring no bounds of its own.
    const FLOAT_DIRECT_SETPOINT_YAML: &str = r#"
device:
  name: "Float Target"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: "Target"
        properties: ["read", "write"]
        format:
          - offset: 0
            length: 4
            name: "target"
            type: "float32"
entities:
  - platform: number
    name: Target
    command_characteristic: "0000fff1-0000-1000-8000-00805f9b34fb"
"#;

    /// A reading that has to be asked for carries its request across the
    /// FFI beside the entity and never among its actions — and only where
    /// the answer can be decoded: with no `format:` on the reply
    /// characteristic (Anova's replies are ASCII nothing here reads), asking
    /// would be traffic for its own sake.
    #[test]
    fn the_poll_crosses_the_ffi_only_where_its_reply_can_be_decoded() {
        let dto = load_device_spec(
            r#"
device:
  name: "Polled"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "0000aa00-0000-1000-8000-00805f9b34fb"
    name: "Dash"
    characteristics:
      - uuid: "0000aa01-0000-1000-8000-00805f9b34fb"
        name: "Request"
        properties: ["write"]
        commands:
          read_dash:
            description: "Ask for the dash data"
            value: [0x10, 0x01]
      - uuid: "0000aa02-0000-1000-8000-00805f9b34fb"
        name: "Reply"
        properties: ["notify"]
        format:
          - {offset: 0, length: 1, name: "battery_percent", type: "uint8"}
      - uuid: "0000aa03-0000-1000-8000-00805f9b34fb"
        name: "Text Reply"
        properties: ["notify"]
entities:
  - platform: "sensor"
    name: "Battery"
    state_characteristic: "0000aa02-0000-1000-8000-00805f9b34fb"
    state_command: "read_dash"
  - platform: "sensor"
    name: "Status"
    state_characteristic: "0000aa03-0000-1000-8000-00805f9b34fb"
    commands:
      poll: "read_dash"
"#
            .to_string(),
        )
        .unwrap();
        let entity = |name: &str| dto.entities.iter().find(|e| e.name == name).unwrap();

        let battery = entity("Battery");
        let poll = battery.poll.as_ref().expect("Battery carries its poll");
        assert_eq!(poll.role, "poll");
        assert_eq!(poll.command_name.as_deref(), Some("read_dash"));
        assert!(battery.actions.iter().all(|a| a.role != "poll"));

        assert!(entity("Status").poll.is_none());
    }

    /// One entity per shape a card reads off the DTO, so that what crosses
    /// the FFI is held on a spec no catalogue refresh can reword: a
    /// command-only switch, a switch that is on when its reading is nonzero
    /// and can only be turned off, a binary sensor with an on-value, a light
    /// whose colour command carries brightness, a keyed button, two
    /// direct-write percentages and a scaled setpoint with bounds of its own.
    const ENTITY_SURFACE_YAML: &str = r#"
device:
  name: "Surface"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "0000aa00-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000aa01-0000-1000-8000-00805f9b34fb"
        name: "Command"
        properties: ["write"]
        commands:
          outlet_on:
            description: "Outlet on"
            value: [0x01, 0x01]
          outlet_off:
            description: "Outlet off"
            value: [0x01, 0x00]
          start_belt:
            description: "Start the belt"
            value: [0x02]
          set_led:
            description: "Set the LED colour"
            template: [0x03, "{red}", "{green}", "{blue}", "{brightness}"]
            parameters:
              red: {type: "uint8"}
              green: {type: "uint8"}
              blue: {type: "uint8"}
              brightness: {type: "uint8"}
      - uuid: "0000aa02-0000-1000-8000-00805f9b34fb"
        name: "Target"
        properties: ["read", "write"]
        commands:
          set_target:
            description: "Set the target"
            template: ["{target_raw}"]
            parameters:
              target_raw:
                type: "uint16"
                endianness: "little"
                scale: 0.01
                min: 4900
                max: 6300
          target_off:
            description: "Stop heating"
            value: [0x00, 0x00]
        format:
          - offset: 0
            length: 2
            name: "target_raw"
            type: "uint16"
      - uuid: "0000aa03-0000-1000-8000-00805f9b34fb"
        name: "Status"
        properties: ["read", "notify"]
        format:
          - {offset: 0, length: 1, name: "docked", type: "uint8"}
          - {offset: 1, length: 1, name: "red", type: "uint8"}
          - {offset: 2, length: 1, name: "green", type: "uint8"}
          - {offset: 3, length: 1, name: "blue", type: "uint8"}
          - {offset: 4, length: 1, name: "level", type: "uint8"}
      - uuid: "0000aa04-0000-1000-8000-00805f9b34fb"
        name: "Heat Channel 1"
        properties: ["read", "write"]
        format:
          - {offset: 0, length: 1, name: "heat_percent", type: "uint8"}
      - uuid: "0000aa05-0000-1000-8000-00805f9b34fb"
        name: "Heat Channel 2"
        properties: ["read", "write"]
        format:
          - {offset: 0, length: 1, name: "heat_percent", type: "uint8"}
entities:
  - platform: "switch"
    name: "Outlet"
    commands:
      turn_on: "outlet_on"
      turn_off: "outlet_off"
  - platform: "switch"
    name: "Heater"
    state_characteristic: "0000aa02-0000-1000-8000-00805f9b34fb"
    state_mapping:
      value: "target_raw"
      on_when: "nonzero"
    commands:
      turn_off: "target_off"
  - platform: "binary_sensor"
    name: "Dock"
    state_characteristic: "0000aa03-0000-1000-8000-00805f9b34fb"
    state_mapping:
      value: "docked"
      on_value: 1
  - platform: "light"
    name: "LED"
    features: ["color"]
    state_characteristic: "0000aa03-0000-1000-8000-00805f9b34fb"
    state_mapping:
      color_rgb: {red: "red", green: "green", blue: "blue"}
      brightness: "level"
    commands:
      set_color: "set_led"
  - platform: "button"
    name: "Start"
    key: "start"
    commands:
      press: "start_belt"
  - platform: "number"
    name: "Heat Level 1"
    unit: "%"
    min: 0
    max: 100
    step: 1
    state_characteristic: "0000aa04-0000-1000-8000-00805f9b34fb"
    command_characteristic: "0000aa04-0000-1000-8000-00805f9b34fb"
  - platform: "number"
    name: "Heat Level 2"
    unit: "%"
    min: 0
    max: 100
    step: 1
    state_characteristic: "0000aa05-0000-1000-8000-00805f9b34fb"
    command_characteristic: "0000aa05-0000-1000-8000-00805f9b34fb"
  - platform: "number"
    name: "Target Temperature"
    unit: "C"
    min: 49
    max: 63
    state_characteristic: "0000aa02-0000-1000-8000-00805f9b34fb"
    state_mapping:
      value: "target_raw"
      scale: 0.01
    commands:
      set_value: "set_target"
"#;

    /// What a card keys off reaches the DTO: the roles in their order, the
    /// parameters a person supplies, and the state mapping's own words for
    /// which field is which.
    #[test]
    fn the_entity_surface_crosses_the_ffi() {
        let dto = load_device_spec(ENTITY_SURFACE_YAML.to_string()).unwrap();
        let entity = |name: &str| {
            dto.entities
                .iter()
                .find(|e| e.name == name)
                .unwrap_or_else(|| panic!("{name} should cross the FFI"))
        };
        let roles =
            |e: &EntityDto| -> Vec<String> { e.actions.iter().map(|a| a.role.clone()).collect() };

        // Command-only: no state characteristic at all, and still a card.
        let outlet = entity("Outlet");
        assert_eq!(outlet.state_characteristic, None);
        assert_eq!(roles(outlet), ["turn_on", "turn_off"]);
        assert_eq!(outlet.actions[0].command_name.as_deref(), Some("outlet_on"));

        // Off is a command; on would be the client remembering a setpoint,
        // which no spec declares. The reading still says which it is.
        let heater = entity("Heater");
        assert_eq!(roles(heater), ["turn_off"]);
        assert_eq!(
            heater.actions[0].command_name.as_deref(),
            Some("target_off")
        );
        assert!(heater.on_when_nonzero);
        assert!(heater.state_characteristic.is_some());

        assert_eq!(entity("Dock").on_value, Some(1));

        // Brightness rides in the colour command as a parameter of its own.
        let led = entity("LED");
        assert_eq!(roles(led), ["set_color"]);
        assert_eq!(
            led.actions[0].user_params,
            ["red", "green", "blue", "brightness"]
        );
        assert_eq!(
            [
                led.color_red_field.as_deref(),
                led.color_green_field.as_deref(),
                led.color_blue_field.as_deref(),
                led.brightness_field.as_deref(),
            ],
            [Some("red"), Some("green"), Some("blue"), Some("level")]
        );

        // A curated layout places a control by its key, not its name.
        let start = entity("Start");
        assert_eq!(start.key.as_deref(), Some("start"));
        assert_eq!(start.platform.as_deref(), Some("button"));
        assert_eq!(roles(start), ["press"]);
        assert_eq!(start.actions[0].command_name.as_deref(), Some("start_belt"));
    }

    /// A setpoint end to end through the encode path a card calls, in both
    /// shapes: an entity that nominates a one-field writable characteristic
    /// (no command at all), and a command whose one parameter is scaled.
    #[test]
    fn a_setpoint_encodes_in_decoded_units_and_refuses_what_is_out_of_range() {
        let yaml = || ENTITY_SURFACE_YAML.to_string();
        let dto = load_device_spec(yaml()).unwrap();
        let entity = |name: &str| dto.entities.iter().find(|e| e.name == name).unwrap();

        // Direct write, bounds in decoded units.
        let heat = entity("Heat Level 1");
        assert_eq!(
            heat.actions.len(),
            1,
            "the heat channel resolves exactly one setpoint action"
        );
        assert_eq!(heat.actions[0].role, "set_value");
        assert_eq!(
            heat.actions[0].command_name, None,
            "no command is bound; this is a direct write"
        );
        assert_eq!(
            (heat.setpoint_min, heat.setpoint_max, heat.setpoint_step),
            (Some(0.0), Some(100.0), Some(1.0))
        );
        let write = encode_entity_value(yaml(), "Heat Level 1".into(), None, 60.0)
            .expect("60% should encode");
        assert_eq!(write.bytes, vec![60], "raw byte IS the percentage here");
        assert_eq!(
            write.characteristic_uuid,
            "0000aa04-0000-1000-8000-00805f9b34fb"
        );
        // The two channels are distinct characteristics; a card must not send
        // channel 2's value to channel 1.
        let write2 = encode_entity_value(yaml(), "Heat Level 2".into(), None, 60.0)
            .expect("channel 2 should encode");
        assert_ne!(write.characteristic_uuid, write2.characteristic_uuid);
        // Out-of-range values fail loudly rather than wrapping to a byte.
        assert!(
            encode_entity_value(yaml(), "Heat Level 1".into(), None, 300.0).is_err(),
            "300% must not silently wrap into a u8"
        );

        // A centi-degree uint16: the entity's own bounds are what is shown,
        // and the device takes any value, so they are the app's to hold.
        let target = entity("Target Temperature");
        assert_eq!(target.actions.len(), 1);
        assert_eq!(
            (target.setpoint_min, target.setpoint_max),
            (Some(49.0), Some(63.0))
        );
        let set = |value| {
            encode_entity_value(yaml(), "Target Temperature".into(), None, value)
                .map(|write| write.bytes)
        };
        assert_eq!(set(56.5).expect("in range"), [0x12, 0x16]);
        for refused in [40.0, 70.0] {
            assert!(set(refused).is_err(), "{refused}");
        }
    }

    #[test]
    fn a_float32_setpoint_parameter_is_not_rounded_to_a_whole_number() {
        // The entity path used to invert the transform and ROUND, which is
        // right for an integer wire value and wrong for a float: 0.3 went out
        // as 0.0, -0.7 as -1.0 and 0.5 as 1.0, while the typed-command path
        // sent the same 0.5 as 0.5.
        for value in [0.3_f64, -0.7, 0.5] {
            let write = encode_entity_value(
                FLOAT_COMMAND_SETPOINT_YAML.to_string(),
                "Drive".to_string(),
                None,
                value,
            )
            .unwrap();
            let mut want = vec![0x30];
            want.extend_from_slice(&(value as f32).to_le_bytes());
            want.extend_from_slice(&0.0_f32.to_le_bytes());
            want.push(0x32);
            assert_eq!(write.bytes, want, "setpoint {value}");
        }
        // And the two doors now agree about the same value.
        let generic = encode_command(
            Some(FLOAT_COMMAND_SETPOINT_YAML.to_string()),
            None,
            "6e400002-b5a3-f393-e0a9-e50e24dcca9e".to_string(),
            "move".to_string(),
            HashMap::from([("speed".to_string(), 0.5)]),
        )
        .unwrap();
        let entity = encode_entity_value(
            FLOAT_COMMAND_SETPOINT_YAML.to_string(),
            "Drive".to_string(),
            None,
            0.5,
        )
        .unwrap();
        assert_eq!(entity.bytes, generic);
    }

    #[test]
    fn a_float32_direct_write_is_not_rounded_to_a_whole_number() {
        for value in [23.5_f64, 0.1446, -1.5, 0.25] {
            let write = encode_entity_value(
                FLOAT_DIRECT_SETPOINT_YAML.to_string(),
                "Target".to_string(),
                None,
                value,
            )
            .unwrap();
            assert_eq!(
                write.bytes,
                (value as f32).to_le_bytes().to_vec(),
                "setpoint {value}"
            );
        }
    }

    #[test]
    fn a_float32_direct_write_advertises_no_invented_bounds() {
        // `ValueType::integer_range` gives a float32 ±2^53 — the widest
        // integer every f64 holds exactly, a parse-time cap on the schema's
        // integer `min`/`max`, not anything the device accepts. Shown as a
        // setpoint range it put a slider from -9007199254740992 to
        // 9007199254740992 on screen. With no bounds of its own declared, the
        // entity has none to show.
        let dto = load_device_spec(FLOAT_DIRECT_SETPOINT_YAML.to_string()).unwrap();
        let entity = &dto.entities[0];
        let action = entity
            .actions
            .iter()
            .find(|a| a.role == "set_value")
            .expect("the direct write still resolves");
        assert_eq!(entity.setpoint_min, None);
        assert_eq!(entity.setpoint_max, None);
        assert_eq!(action.min, None);
        assert_eq!(action.max, None);
    }

    #[test]
    fn a_float32_with_an_integral_transform_keeps_its_decimals() {
        // The 6-place rendering a bare float32 gets used to need BOTH scale
        // and offset absent; an integral `scale: 64` sent the reading down
        // the integer path, whose transform implies no places, so the Hot
        // Wheels portal's 9.257 rendered "9" and `scale: 1.0` turned 0.1446
        // into "0". A float's fraction is on the wire, not in its scale.
        let yaml = |extra: &str| {
            format!(
                r#"
device:
  name: "Portal"
  manufacturer: "Test"
  manufacturer_status: "abandoned"
  protocol: "ble"
services:
  - uuid: "af0a6ec7-0001-000c-84a0-91559fc6f0de"
    name: "Portal"
    characteristics:
      - uuid: "af0a6ec7-0006-000c-84a0-91559fc6f0de"
        name: "Speed"
        properties: ["indicate"]
        format:
          - offset: 0
            length: 4
            name: "speed_raw"
            type: "float32"
            endianness: "little"{extra}
"#
            )
        };
        let bytes = vec![0xB0, 0x1C, 0x14, 0x3E]; // 0.14464068...
        for (extra, text) in [
            ("", "0.144641"),
            ("\n            scale: 64", "9.257004"),
            ("\n            scale: 1.0", "0.144641"),
            ("\n            value_offset: 2", "2.144641"),
            // A fractional transform's places are a floor, not a ceiling.
            ("\n            scale: 0.5", "0.072320"),
        ] {
            let values = decode_value(
                Some(yaml(extra)),
                None,
                "af0a6ec7-0006-000c-84a0-91559fc6f0de".to_string(),
                bytes.clone(),
            )
            .unwrap();
            assert_eq!(values[0].decoded_text.as_deref(), Some(text), "{extra}");
            assert_eq!(
                values[0].decimals,
                Some(crate::codec::number::MAX_DECIMALS),
                "{extra}"
            );
        }
    }

    /// An Orba-framed characteristic with entities and a locator bound to
    /// it. Its commands encode only as several ordered writes.
    const ORBA_ENTITY_YAML: &str = r#"
device:
  name: "Orba 2"
  manufacturer: "Artiphon"
  manufacturer_status: "shutdown"
  protocol: "ble"
services:
  - uuid: "03b80e5a-ede8-4b33-a751-6ce34ec4c700"
    name: "MIDI"
    characteristics:
      - uuid: "7772e5db-3868-4112-a1a9-f2669d106bf3"
        name: "MIDI I/O"
        properties: ["write", "notify"]
        framing:
          scheme: "orba_sysex_ble_midi"
          max_chunk_size: 20
        commands:
          transport_play:
            description: "Play"
            value: [0x03, 0x07, 0x00, 0x02, 0x05]
          transport_pause:
            description: "Pause"
            value: [0x03, 0x07, 0x00, 0x02, 0x06]
          chirp:
            description: "Make a sound"
            value: [0x03, 0x01, 0x00, 0x03, 0x02]
            locate: "sound"
          set_tempo:
            description: "Tempo"
            template: [0x03, 0x07, 0x00, 0x07, "{tempo}"]
            parameters:
              tempo:
                type: "uint16"
                endianness: "big"
                min: 1
                max: 65535
entities:
  - platform: switch
    name: Transport
    commands:
      turn_on: transport_play
      turn_off: transport_pause
  - platform: number
    name: Tempo
    min: 1
    max: 300
    commands:
      set_value: set_tempo
"#;

    #[test]
    fn a_multi_write_characteristic_offers_no_single_write_controls() {
        // An entity's press goes out through `encode_command_writes`, however
        // many writes that is. A setpoint (`encode_entity_value`) and a
        // locator are still ONE write, which refuses the Orba's framing:
        // offered, each was a control that could only fail.
        let dto = load_device_spec(ORBA_ENTITY_YAML.to_string()).unwrap();
        let roles = |name: &str| {
            let entity = dto.entities.iter().find(|e| e.name == name);
            entity
                .map(|e| e.actions.iter().map(|a| a.role.as_str()).collect())
                .unwrap_or_else(Vec::new)
        };
        assert_eq!(roles("Transport"), ["turn_on", "turn_off"]);
        assert!(roles("Tempo").is_empty());
        assert!(
            encode_entity_value(ORBA_ENTITY_YAML.to_string(), "Tempo".into(), None, 120.0)
                .unwrap_err()
                .to_string()
                .contains("no settable value"),
            "refused at the gate, not at the framer"
        );

        let commands = &dto.services[0].characteristics[0].commands;
        let chirp = commands.iter().find(|c| c.name == "chirp").unwrap();
        assert_eq!(chirp.locate, None, "a locator is a one-write button");
        assert!(commands.iter().all(|c| c.is_encodable));
        let writes = encode_command_writes(
            Some(ORBA_ENTITY_YAML.to_string()),
            None,
            "7772e5db-3868-4112-a1a9-f2669d106bf3".to_string(),
            "chirp".to_string(),
            HashMap::new(),
        )
        .unwrap();
        assert!(writes.len() >= 2, "{writes:?}");
    }

    /// A pill box named A170 came up as an iLEDColor panel in the scan (`af30`)
    /// and as an Inkbird thermometer once connected (`ff00`).
    #[test]
    fn a_shared_uuid_needs_the_name_and_the_name_needs_the_uuid() {
        const AF30: &str = "0000af30-0000-1000-8000-00805f9b34fb";
        let panel = SpecIdentityDto {
            local_name_prefixes: vec!["iledcolor-".into()],
            service_uuids: vec![AF30.into()],
            require_name_and_service: true,
            ..scan_identity_bare()
        };
        let pill_box = SpecIdentityDto {
            local_name_prefixes: vec!["A170".into()],
            ..scan_identity_bare()
        };
        let seen = |name: &str, uuids: &[&str]| ScannedDeviceDto {
            name: name.into(),
            service_uuids: uuids.iter().map(|u| u.to_string()).collect(),
            company_ids: vec![],
            manufacturer_data: vec![],
            mac_address: None,
            service_data: vec![],
        };
        let scan = |device| -> Vec<u32> {
            match_scanned_device(vec![panel.clone(), pill_box.clone()], device)
                .iter()
                .map(|m| m.spec_index)
                .collect()
        };
        assert_eq!(scan(seen("A170", &[AF30])), [1]);
        assert_eq!(scan(seen("iledcolor-EA44", &[AF30])), [0]);
        assert!(scan(seen("iledcolor-EA44", &[])).is_empty());
        assert!(scan(seen("Somebody", &[AF30])).is_empty());

        // Connected: the UUID alone still names nothing, but the name stands
        // without it, because af30 is never in the GATT table.
        assert!(match_connected_device(&panel, &seen("A170", &["af30"])).is_none());
        let hit = match_connected_device(&panel, &seen("iledcolor-EA44", &["a950"])).unwrap();
        assert!(hit.matched_by_name_prefix && hit.matched_service_uuids.is_empty());
    }

    /// A declared payload is enough on its own, name or no name.
    #[test]
    fn needing_both_leaves_the_payload_axis_alone() {
        let panel = SpecIdentityDto {
            local_name_prefixes: vec!["iledcolor-".into()],
            service_uuids: vec!["0000af30-0000-1000-8000-00805f9b34fb".into()],
            require_name_and_service: true,
            manufacturer_data_prefixes: vec![ManufacturerPrefixDto {
                company_id: 0x5401,
                prefix: vec![0x42, 0x44],
            }],
            ..scan_identity_bare()
        };
        let renamed = ScannedDeviceDto {
            name: "Living room".into(),
            service_uuids: vec![],
            company_ids: vec![0x5401],
            manufacturer_data: vec![ManufacturerRecordDto {
                company_id: 0x5401,
                data: vec![0x42, 0x44, 0x02, 0x00],
            }],
            mac_address: None,
            service_data: vec![],
        };
        let hits = match_scanned_device(vec![panel], renamed);
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].confidence, MatchConfidence::Strong);
    }

    fn scan_identity_bare() -> SpecIdentityDto {
        SpecIdentityDto {
            local_name_prefixes: vec![],
            service_uuids: vec![],
            company_ids: vec![],
            mac_prefixes: vec![],
            ..scan_identity()
        }
    }

    #[test]
    fn the_key_is_read_from_a_spec() {
        let yaml = r#"
device:
  name: "Panel"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  identification:
    local_name_prefix: "iledcolor-"
    service_uuids: ["0000af30-0000-1000-8000-00805f9b34fb"]
    require_name_and_service: true
services: []
"#;
        let read = |yaml: &str| {
            let spec = crate::spec::parser::parse_device_spec(yaml).unwrap();
            SpecIdentityDto::from(&DeviceSpecDto::from(&spec)).require_name_and_service
        };
        assert!(read(yaml));
        assert!(!read(
            &yaml.replace("    require_name_and_service: true\n", "")
        ));
    }

    const FE95: &str = "0000fe95-0000-1000-8000-00805f9b34fb";

    fn xiaomi(product: Option<[u8; 2]>) -> SpecIdentityDto {
        let (pattern, mask) = match product {
            Some([lo, hi]) => (vec![0, 0, lo, hi], vec![0, 0, 0xFF, 0xFF]),
            None => (vec![], vec![]),
        };
        SpecIdentityDto {
            service_uuids: vec![FE95.into()],
            service_data: vec![ServiceDataShapeDto {
                uuid: FE95.into(),
                pattern,
                mask,
            }],
            ..scan_identity_bare()
        }
    }

    fn heard(uuids: &[&str], data: &[u8]) -> ScannedDeviceDto {
        ScannedDeviceDto {
            name: String::new(),
            service_uuids: uuids.iter().map(|u| u.to_string()).collect(),
            company_ids: vec![],
            manufacturer_data: vec![],
            service_data: vec![ServiceDataRecordDto {
                uuid: "fe95".into(),
                data: data.to_vec(),
            }],
            mac_address: None,
        }
    }

    #[test]
    fn service_data_orders_specs_that_already_match() {
        let specs = vec![
            xiaomi(None),
            xiaomi(Some([0xD9, 0x30])),
            xiaomi(Some([0x98, 0x00])),
        ];
        let plant = heard(&[FE95], &[0x71, 0x20, 0x98, 0x00, 0x01]);
        let ranked = match_scanned_device(specs.clone(), plant);
        let seen: Vec<_> = ranked
            .iter()
            .map(|m| (m.spec_index, m.service_data_evidence))
            .collect();
        assert_eq!(
            seen,
            [
                (2, ServiceDataEvidence::Strict),
                (0, ServiceDataEvidence::Loose),
                (1, ServiceDataEvidence::None),
            ]
        );
        // It finds nothing by itself, and one cut short fits nothing.
        assert!(match_scanned_device(specs, heard(&[], &[0x71, 0x20, 0x98, 0x00])).is_empty());
        let short = match_scanned_device(vec![xiaomi(Some([0x98, 0]))], heard(&[FE95], &[0x71]));
        assert_eq!(short[0].service_data_evidence, ServiceDataEvidence::None);
    }

    #[test]
    fn a_name_breaks_a_tie_ahead_of_more_uuids() {
        let two = [
            "0000fff1-1111-1000-8000-00805f9b34fb",
            "0000fff2-1111-1000-8000-00805f9b34fb",
        ];
        let by_uuids = SpecIdentityDto {
            service_uuids: two.iter().map(|u| u.to_string()).collect(),
            ..scan_identity_bare()
        };
        let by_name = SpecIdentityDto {
            local_name_prefixes: vec!["Anova".into()],
            service_uuids: vec![two[0].into()],
            ..scan_identity_bare()
        };
        let mut device = heard(&two, &[]);
        device.name = "Anova".into();
        let ranked = match_scanned_device(vec![by_uuids, by_name], device);
        assert_eq!(ranked[0].spec_index, 1);
    }

    #[test]
    fn service_data_shapes_are_read_from_a_spec() {
        let yaml = r#"
device:
  name: "Sensor"
  manufacturer: "Test"
  manufacturer_status: "active"
  protocol: "ble"
  identification:
    local_name_prefix: "Flower"
    local_name_advisory: true
    service_data:
      - uuid: "0000fe95-0000-1000-8000-00805f9b34fb"
        offset: 2
        pattern: "9800"
      - uuid: "0000fd77-0000-1000-8000-00805f9b34fb"
        pattern: "0012"
        mask: "0fff"
      - uuid: "0000fcd2-0000-1000-8000-00805f9b34fb"
      - uuid: "0000fcd3-0000-1000-8000-00805f9b34fb"
        pattern: "0012"
        mask: "0f"
services: []
"#;
        let spec = crate::spec::parser::parse_device_spec(yaml).unwrap();
        let identity = SpecIdentityDto::from(&DeviceSpecDto::from(&spec));
        assert!(identity.local_name_advisory);
        let shapes: Vec<_> = identity
            .service_data
            .iter()
            .map(|s| (s.pattern.as_slice(), s.mask.as_slice()))
            .collect();
        // The last one's mask is the wrong length, so it can never be right.
        assert_eq!(
            shapes,
            [
                (&[0, 0, 0x98, 0][..], &[0, 0, 0xFF, 0xFF][..]),
                (&[0, 0x12], &[0x0F, 0xFF]),
                (&[], &[]),
            ]
        );
    }

    #[test]
    fn a_timer_told_in_digits_is_set_from_a_number() {
        let yaml = &vendored_yaml("anova-precision-cooker.yaml");
        let send = |value| encode_entity_value(yaml.into(), "Timer".into(), None, value);
        assert_eq!(send(90.0).unwrap().bytes, b"set timer 90\r");
        assert!(send(-1.0).is_err());
    }

    #[test]
    fn a_login_at_the_xled_path_is_a_signed_session() {
        let yaml = |path: &str| {
            format!(
                "device: {{name: T, manufacturer: T, manufacturer_status: active, protocol: wifi}}\ncommands:\n  login: {{description: d, transport: http, method: POST, path: {path}}}\n"
            )
        };
        let session = |path| network_capabilities(yaml(path)).unwrap().signed_session;
        assert_eq!(session("/xled/v1/login").as_deref(), Some("xled"));
        assert_eq!(session("/api/login"), None);
    }

    /// A family spec names one entity per model, and a reply says which model
    /// it came from. Every reading of a Philips purifier was refused as
    /// ambiguous, so its screen showed none.
    #[test]
    fn a_reply_settles_which_of_two_like_named_entities_is_read() {
        const FAMILY: &str = r#"
device:
  name: Family
  manufacturer: T
  manufacturer_status: active
  protocol: wifi
  variants:
    - {model: old, identification: {state_probe: {command: get, keys_present: [id]}}}
    - {model: new, identification: {state_probe: {command: get, keys_present: [D1]}}}
commands:
  get: {description: d, transport: http, method: GET, path: /s}
entities:
  - {name: Fan, platform: fan, variants: [old], state_command: get, state_mapping: {is_on: pwr, on_value: "1"}}
  - {name: Fan, platform: fan, variants: [new], state_command: get, state_mapping: {is_on: D2, on_value: "1"}}
  - {name: PM, platform: sensor, variants: [old], state_command: get, state_mapping: {value: pm}}
  - {name: PM, platform: sensor, variants: [new], state_command: get, state_mapping: {value: D3}}
"#;
        let reply = |pairs: &[(&str, &str)]| -> HashMap<String, String> {
            pairs
                .iter()
                .map(|(k, v)| (k.to_string(), v.to_string()))
                .collect()
        };
        for (state, pm) in [
            (reply(&[("id", "AC1"), ("pwr", "1"), ("pm", "7")]), 7.0),
            (reply(&[("D1", "AC2"), ("D2", "1"), ("D3", "9")]), 9.0),
        ] {
            let roles =
                read_network_entity_roles(FAMILY.into(), "Fan".into(), state.clone()).unwrap();
            assert_eq!(roles[0].reading.is_on, Some(true));
            let reading = read_network_entity(FAMILY.into(), "PM".into(), state).unwrap();
            assert_eq!(reading.unwrap().number, Some(pm));
        }
        // A reply that fills both mappings is still not a licence to guess.
        let both = reply(&[("pm", "7"), ("D3", "9")]);
        assert!(read_network_entity(FAMILY.into(), "PM".into(), both).is_err());
    }

    /// A spec pack can spell a bound `.nan` or `.inf`; YAML accepts both.
    /// They must not cross as numbers the UI clamps or feeds to a Slider.
    #[test]
    fn non_finite_spec_bounds_do_not_cross_the_dto() {
        let ble = load_device_spec(
            r#"
device: {name: Hostile, manufacturer: T, manufacturer_status: active, protocol: ble}
services:
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: State
        properties: [read, write]
        format:
          - {offset: 0, length: 2, name: temp, type: int16, scale: .nan, value_offset: .inf}
entities:
  - name: Thermostat
    platform: number
    state_characteristic: "0000fff1-0000-1000-8000-00805f9b34fb"
    command_characteristic: "0000fff1-0000-1000-8000-00805f9b34fb"
    min: .nan
    max: .inf
    step: .inf
    precision: .nan
    state_mapping: {value: temp, scale: .nan}
"#
            .into(),
        )
        .expect("the spec loads");
        let entity = &ble.entities[0];
        assert_eq!(entity.setpoint_min, None);
        assert_eq!(entity.setpoint_max, None);
        assert_eq!(entity.setpoint_step, None);
        assert_eq!(entity.precision, None);
        assert_eq!(entity.value_scale, None);
        for action in &entity.actions {
            assert!(action.min.is_none_or(f64::is_finite));
            assert!(action.max.is_none_or(f64::is_finite));
        }

        let network = network_entities_for_device(
            r#"
device: {name: Net, manufacturer: T, manufacturer_status: active, protocol: wifi, transport: http}
commands:
  get: {description: d, transport: http, method: GET, path: /state}
  set_level:
    description: d
    transport: http
    method: POST
    path: /level
    parameters:
      level: {type: number, min: .nan, max: .inf}
entities:
  - name: Level
    platform: number
    state_command: get
    state_mapping: {value: level, scale: .nan}
    commands: {set_value: set_level}
    min: .nan
    max: .inf
    step: .nan
"#
            .into(),
            vec![],
        )
        .expect("resolves");
        let level = &network.entities[0];
        assert_eq!(level.setpoint_min, None);
        assert_eq!(level.setpoint_max, None);
        assert_eq!(level.setpoint_step, None);
        let set = level
            .actions
            .iter()
            .find(|a| a.role == "set_value")
            .expect("set_value resolves");
        assert_eq!(set.min, None);
        assert_eq!(set.max, None);
    }
}
