// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Parsed specs that stay on this side of the FFI boundary.
//!
//! Every entry point in [`super::device_api`] takes its spec as YAML, which
//! was the right shape while a spec crossed once per screen. It is the wrong
//! shape for the two paths that ask repeatedly:
//!
//! * a BLE notification decodes a handful of bytes, and re-sent the whole
//!   spec (up to 123 KB) to do it, once per subscribed widget per packet;
//! * matching a connected device against the catalogue shipped all 203 parsed
//!   specs across the boundary per call, and the catalogue itself came back
//!   as 203 full DTOs to be decoded on the UI isolate;
//! * matching each newly seen scan result shipped every spec's identity, and
//!   the adopt surface's setup sweeps re-sent and re-parsed every spec's YAML
//!   — both now ask [`CatalogueHandle`] by index.
//!
//! So the spec stays here and Dart holds a handle to it. [`LoadedSpec`] is
//! one spec; [`CatalogueHandle`] is the whole catalogue, matched by index.
//! Both
//! are `#[frb(opaque)]`: what crosses is a pointer, and the Dart object owns
//! an `Arc` clone that its finalizer (or an explicit `dispose()`) releases.
//!
//! Neither type reimplements anything. Every method delegates to the same
//! `*_with_spec` helper its by-YAML twin in [`super::device_api`] calls, so
//! an answer cannot depend on which door the caller came through — the Dart
//! suite asserts exactly that against the vendored catalogue.

use std::collections::HashMap;
use std::sync::Arc;

use flutter_rust_bridge::frb;

use crate::spec::models;
use crate::spec::parser::parse_device_spec;
use crate::spec::types::DeviceSpec;

use super::classic_api::ClassicEntryDto;
use super::device_api::{
    ble_provisioning_profiles_over, decode_with_protocol, encode_command_with_spec,
    encode_command_writes_with_spec, encode_entity_value_with_spec,
    list_network_instances_with_spec, local_access_text, match_connected_device,
    match_network_over, match_scanned_over, read_network_entity_roles_with_spec,
    read_network_entity_with_spec, read_network_instance_with_spec,
    render_network_http_state_request_with_spec, render_network_state_request_with_spec,
    setup_instructions_with_spec, soft_ap_profiles_over, BleProvisioningProfileDto,
    DecodedValueDto, DeviceSpecDto, EntityWriteDto, HttpRequestDto, MatchConfidence,
    NetworkDeviceDto, NetworkInstanceDto, NetworkReadingDto, NetworkRoleReadingDto, ScanMatch,
    ScannedDeviceDto, SetupInstructionsDto, SoapRequestDto, SoftApProfileDto, SpecIdentityDto,
};

/// One parsed spec, held by Rust for as long as Dart holds the handle.
#[derive(Debug)]
#[frb(opaque)]
pub struct LoadedSpec {
    spec: Arc<DeviceSpec>,
    /// Partial notification frames, per (service, characteristic) — present
    /// only on a handle from [`load_stream_spec`]. A [`load_spec`] handle is
    /// stateless, so the shared spec cache (one handle serving every device
    /// that uses the YAML, plus group reads) can never carry one device's
    /// half frame into another's decode.
    streams: Option<std::sync::Mutex<HashMap<StreamKey, crate::protocol::ble_stream::FrameStream>>>,
}

/// A reassembly buffer's identity: the declaring service (normalized) and
/// the characteristic, so a UUID repeated under two services gets two.
type StreamKey = (String, String);

/// Parse a spec and keep it, returning the handle that addresses it.
///
/// The YAML crosses the boundary once, here. Every later call about this
/// spec sends a pointer. The handle keeps no per-device state: a framed
/// notification split across packets decodes only through a
/// [`load_stream_spec`] handle.
pub fn load_spec(yaml: String) -> anyhow::Result<LoadedSpec> {
    Ok(LoadedSpec {
        spec: Arc::new(parse_device_spec(&yaml)?),
        streams: None,
    })
}

/// [`load_spec`] for ONE connection's notification stream: the handle also
/// reassembles frames a spec's declared envelope splits across packets.
///
/// The caller owns the lifetime — one handle per connected device, fed in
/// arrival order, and dropped on disconnect so no partial frame outlives
/// the link it came from.
pub fn load_stream_spec(yaml: String) -> anyhow::Result<LoadedSpec> {
    Ok(LoadedSpec {
        spec: Arc::new(parse_device_spec(&yaml)?),
        streams: Some(Default::default()),
    })
}

impl LoadedSpec {
    /// The full DTO for this spec — services, entities, commands and all.
    ///
    /// Fetched for the specs a screen actually renders, not for the whole
    /// catalogue: decoding 203 of these was the UI-isolate stall this module
    /// exists to remove.
    pub fn dto(&self) -> DeviceSpecDto {
        DeviceSpecDto::from(self.spec.as_ref())
    }

    /// Decode raw bytes from a BLE read or notification into named values.
    ///
    /// The hot one: a notify-driven sensor tile lands here several times a
    /// second, and this is the call that used to carry the spec with it.
    pub fn decode_value(
        &self,
        service_uuid: Option<String>,
        char_uuid: String,
        bytes: Vec<u8>,
    ) -> anyhow::Result<Vec<DecodedValueDto>> {
        // The door-independence dispatch::select_protocol keeps for the
        // by-YAML path, kept here too: a standard service the spec does not
        // declare (Battery, Device Information) is answered by its SIG
        // profile. Without this the FIRST decode of a notify, which goes by
        // YAML, answered 55 %, and every later one, which goes by handle,
        // answered CharacteristicNotFound for the same bytes — the module
        // doc's "an answer cannot depend on which door the caller came
        // through", broken by the door added to make decoding cheap.
        if let Some(proto) = service_uuid
            .as_deref()
            .and_then(|uuid| crate::protocol::dispatch::standard_profile_for(&self.spec, uuid))
        {
            return decode_with_protocol(&*proto, &char_uuid, &bytes);
        }
        let proto = crate::protocol::generic::GenericProtocol::scoped(
            self.spec.clone(),
            service_uuid.clone(),
        );
        let Some(streams) = &self.streams else {
            return decode_with_protocol(&proto, &char_uuid, &bytes);
        };
        let Some(key) = crate::protocol::ble_stream::stream_key(
            &self.spec,
            service_uuid.as_deref(),
            &char_uuid,
        ) else {
            return decode_with_protocol(&proto, &char_uuid, &bytes);
        };
        let frames = streams
            .lock()
            .map_err(|_| anyhow::anyhow!("BLE stream lock poisoned"))?
            .entry(key)
            .or_default()
            .push(&bytes);
        // The bytes are consumed now, so a frame that fails to decode must
        // not take the frames before it down with it: keep every value
        // decoded, newest wins, and report an error only when nothing did.
        let mut values: Vec<DecodedValueDto> = Vec::new();
        let mut last_error = None;
        for frame in frames {
            match decode_with_protocol(&proto, &char_uuid, &frame) {
                Ok(decoded) => {
                    for value in decoded {
                        if let Some(slot) = values.iter_mut().find(|old| old.name == value.name) {
                            *slot = value;
                        } else {
                            values.push(value);
                        }
                    }
                }
                Err(error) => {
                    log::debug!("dropping undecodable frame on {char_uuid}: {error:#}");
                    last_error = Some(error);
                }
            }
        }
        match last_error {
            Some(error) if values.is_empty() => Err(error),
            _ => Ok(values),
        }
    }

    /// Encode a named command into the bytes for a BLE write.
    pub fn encode_command(
        &self,
        service_uuid: Option<String>,
        char_uuid: String,
        command_name: String,
        params: HashMap<String, f64>,
    ) -> anyhow::Result<Vec<u8>> {
        encode_command_with_spec(
            self.spec.clone(),
            service_uuid,
            char_uuid,
            command_name,
            params,
        )
    }

    /// Encode a named command into ordered BLE writes.
    pub fn encode_command_writes(
        &self,
        service_uuid: Option<String>,
        char_uuid: String,
        command_name: String,
        params: HashMap<String, f64>,
    ) -> anyhow::Result<Vec<Vec<u8>>> {
        encode_command_writes_with_spec(
            self.spec.clone(),
            service_uuid,
            char_uuid,
            command_name,
            params,
        )
    }

    /// Encode a setpoint the user picked, in decoded units, into the write
    /// that applies it.
    /// `entity_index` is [`crate::api::device_api::EntityDto::entity_index`];
    /// see [`crate::api::device_api::encode_entity_value`].
    pub fn encode_entity_value(
        &self,
        entity_name: String,
        entity_index: Option<u32>,
        value: f64,
    ) -> anyhow::Result<EntityWriteDto> {
        encode_entity_value_with_spec(&self.spec, entity_name, entity_index, value, None)
    }

    /// Render the HTTP request that reads a state command's values — the
    /// other repeated caller, on a 4-second poll per network device.
    pub fn render_network_http_state_request(
        &self,
        state_command: String,
        values: HashMap<String, String>,
    ) -> anyhow::Result<HttpRequestDto> {
        render_network_http_state_request_with_spec(&self.spec, state_command, values)
    }

    /// Render the argument-less SOAP request that reads a state command's
    /// values.
    pub fn render_network_state_request(
        &self,
        state_command: String,
    ) -> anyhow::Result<SoapRequestDto> {
        render_network_state_request_with_spec(&self.spec, state_command)
    }

    /// Decode one entity's state from the name→value pairs a state call
    /// returned.
    pub fn read_network_entity(
        &self,
        entity_name: String,
        returned: HashMap<String, String>,
    ) -> anyhow::Result<Option<NetworkReadingDto>> {
        read_network_entity_with_spec(&self.spec, entity_name, returned)
    }

    /// Decode every role besides `value` — a light's `is_on`, `brightness`
    /// and `color_temperature` — from the name→value pairs a state call
    /// returned.
    pub fn read_network_entity_roles(
        &self,
        entity_name: String,
        returned: HashMap<String, String>,
    ) -> anyhow::Result<Vec<NetworkRoleReadingDto>> {
        read_network_entity_roles_with_spec(&self.spec, entity_name, returned)
    }

    /// Enumerate the children an instanced entity's state reply carries.
    pub fn list_network_instances(
        &self,
        entity_name: String,
        state_reply: String,
    ) -> anyhow::Result<Vec<NetworkInstanceDto>> {
        list_network_instances_with_spec(&self.spec, entity_name, state_reply)
    }

    /// Read one child's roles out of an instanced entity's state reply.
    pub fn read_network_instance(
        &self,
        entity_name: String,
        state_reply: String,
        instance_id: String,
    ) -> anyhow::Result<Vec<NetworkRoleReadingDto>> {
        read_network_instance_with_spec(&self.spec, entity_name, state_reply, instance_id)
    }
}

/// The spec catalogue, parsed once and held here.
///
/// Built incrementally by [`CatalogueHandle::add_specs`] rather than in one
/// call: Dart hands it a chunk of the catalogue per event-loop turn, so
/// neither the YAML it encodes nor the entries it decodes land as one long
/// synchronous burst on the UI isolate.
#[frb(opaque)]
pub struct CatalogueHandle {
    entries: Vec<CatalogueSpec>,
}

/// One catalogue member: the key Dart filed it under, and the parsed spec.
///
/// The YAML is deliberately NOT kept. Dart already holds every spec's text
/// (the by-YAML entry points still take it), and a second copy here would
/// double a 4.4 MB resident cost to buy nothing.
#[frb(ignore)]
struct CatalogueSpec {
    key: String,
    spec: Arc<DeviceSpec>,
    identity: SpecIdentityDto,
    manufacturer_masks: Vec<crate::spec::types::ManufacturerDataMatch>,
    protocol_handler: Option<String>,
    gatt_service_uuids: Vec<String>,
    gatt_characteristics: Vec<GattCharacteristicDto>,
    classic: Option<ClassicEntryDto>,
}

/// An empty catalogue, ready for [`CatalogueHandle::add_specs`].
pub fn new_catalogue() -> CatalogueHandle {
    CatalogueHandle {
        entries: Vec::new(),
    }
}

type ParsedSpec = (DeviceSpec, Option<ClassicEntryDto>);

/// Parse a chunk of the catalogue across every core the device has, keeping
/// the caller's order.
///
/// Dart hands the catalogue over a chunk per event-loop turn so the UI
/// isolate never blocks, which means the chunks arrive one at a time and a
/// serial parse inside each one would make the catalogue READY later than the
/// old 200-way `Future.wait` did — trading a stall for a wait. Splitting each
/// chunk across the cores gets both: nothing blocks the isolate, and the
/// parse still uses the whole machine.
///
/// A panicking worker takes the chunk down rather than one spec, which is the
/// right trade: `parse_device_spec` returns its failures as errors, so a panic
/// there is a bug in this crate and not a spec's fault.
#[frb(ignore)]
fn parse_chunk(
    keys: Vec<String>,
    yamls: Vec<String>,
) -> Vec<(String, Result<ParsedSpec, crate::error::SpecError>)> {
    // The Classic side is read here because it needs the text, which is
    // dropped with the chunk.
    let parse = |yaml: &str| {
        parse_device_spec(yaml).map(|spec| {
            let classic = ClassicEntryDto::of(&spec, yaml);
            (spec, classic)
        })
    };
    let items: Vec<(String, String)> = keys.into_iter().zip(yamls).collect();
    let workers = std::thread::available_parallelism()
        .map(|n| n.get())
        .unwrap_or(1)
        .min(items.len());
    if workers <= 1 {
        return items
            .into_iter()
            .map(|(key, yaml)| {
                let parsed = parse(&yaml);
                (key, parsed)
            })
            .collect();
    }
    let per_worker = items.len().div_ceil(workers);
    std::thread::scope(|scope| {
        let workers: Vec<_> = items
            .chunks(per_worker)
            .map(|slice| {
                scope.spawn(move || {
                    slice
                        .iter()
                        .map(|(key, yaml)| (key.clone(), parse(yaml)))
                        .collect::<Vec<_>>()
                })
            })
            .collect();
        workers
            .into_iter()
            .flat_map(|worker| worker.join().expect("spec parse worker panicked"))
            .collect()
    })
}

/// A spec the catalogue could not parse, named so the load can report it
/// rather than silently shrinking.
#[derive(Debug, Clone)]
pub struct SpecLoadFailureDto {
    /// The key the caller filed the spec under (an asset path, or
    /// `pack:<slug>/<file>` for a spec pack's).
    pub key: String,
    /// What the parser said.
    pub message: String,
}

/// One catalogue entry as Dart sees it: everything the scan, adopt, group and
/// network paths ask of a spec they are not rendering, and nothing else.
///
/// This is the projection that replaced 203 full [`DeviceSpecDto`]s on the
/// startup path. A screen that actually renders a spec asks for its handle
/// (and its DTO) by index.
#[derive(Debug, Clone)]
pub struct CatalogueEntryDto {
    /// Position in the catalogue — the index every other call here takes.
    pub index: u32,
    /// The key the caller filed this spec under.
    pub key: String,
    /// The identifying projection the scan matchers already take by value.
    pub identity: SpecIdentityDto,
    /// `device.protocol_handler`, which the adopt and Rabbit Air paths select
    /// specs by.
    pub protocol_handler: Option<String>,
    /// UUIDs of the GATT services the spec declares, as declared. The
    /// post-connect ranking drops a name-only match that none of these
    /// corroborates, and it must be able to ask that without the whole spec.
    pub gatt_service_uuids: Vec<String>,
    /// Every characteristic those services declare. Services are shared far
    /// more often than what is in them is.
    pub gatt_characteristics: Vec<GattCharacteristicDto>,
    /// Its Bluetooth Classic side, for a spec that has one.
    pub classic: Option<ClassicEntryDto>,
}

/// One declared characteristic, as much of it as says which device it is on.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GattCharacteristicDto {
    pub service_uuid: String,
    pub uuid: String,
    pub can_read: bool,
    pub can_write: bool,
    /// Notify or indicate.
    pub can_notify: bool,
}

/// One catalogue entry's match against a connected device.
///
/// Indices, not specs: this is what [`CatalogueHandle::match_device`] returns
/// instead of the 203 `DeviceSpecDto`s that went in and the matched ones that
/// came back.
#[derive(Debug, Clone)]
pub struct CatalogueMatchDto {
    /// Index into the catalogue.
    pub index: u32,
    pub matched_by_name_prefix: bool,
    pub confidence: MatchConfidence,
    /// The matched VENDOR service UUIDs, as [`MatchResult::matched_service_uuids`]
    /// defines them: a SIG-assigned UUID admits a match but is never listed
    /// here, because the Dart ranker reads this list as identity evidence.
    ///
    /// [`MatchResult::matched_service_uuids`]: crate::api::device_api::MatchResult::matched_service_uuids
    pub matched_service_uuids: Vec<String>,
}

/// What the catalogue says about one model of a family, as
/// [`CatalogueHandle::find_model`] found it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpecModelDto {
    /// What the model is called, such as `Roomba 505 Combo`.
    pub name: String,
    /// Whether the model speaks the protocol of the spec that was asked. False
    /// when another spec covers it, when it is controlled over another
    /// protocol, and when no local way is known. The asked spec's controls
    /// can't work on it then.
    pub spec_applies: bool,
    /// [`DeviceSpecDto::local_access_status`], for this model.
    pub local_access_status: Option<String>,
    /// [`DeviceSpecDto::local_access_summary`], for this model.
    pub local_access_summary: Option<String>,
}

/// The name that other specs call a spec by: its file's, without the folders
/// and the extension. In a pack's key the folders are part of the file name,
/// joined by `_`, which no spec's name contains.
#[frb(ignore)]
fn spec_name(key: &str) -> &str {
    let file = key.rsplit(['/', '_']).next().unwrap_or(key);
    file.split('.').next().unwrap_or(file)
}

impl CatalogueHandle {
    /// Parse and append a chunk of the catalogue, in the order given.
    ///
    /// Returns the specs in this chunk that did not parse; the rest are
    /// appended. A spec that fails is skipped rather than failing the whole
    /// catalogue, which is what the Dart loader did before and why one bad
    /// vendored spec cannot take matching out.
    ///
    /// `keys` and `yamls` are parallel lists. A length mismatch is a caller
    /// bug, so it is an error rather than a silent truncation.
    pub fn add_specs(
        &mut self,
        keys: Vec<String>,
        yamls: Vec<String>,
    ) -> anyhow::Result<Vec<SpecLoadFailureDto>> {
        if keys.len() != yamls.len() {
            anyhow::bail!(
                "add_specs got {} key(s) for {} spec(s)",
                keys.len(),
                yamls.len()
            );
        }
        let mut failures = Vec::new();
        for (key, parsed) in parse_chunk(keys, yamls) {
            match parsed {
                Ok((spec, classic)) => {
                    // The identity projection and the GATT service list are
                    // built here, once, off the UI isolate. They come from
                    // the same `DeviceSpecDto` the by-value path would have
                    // produced, so the catalogue's answers are that path's
                    // answers; the DTO is then dropped rather than crossing.
                    let dto = DeviceSpecDto::from(&spec);
                    self.entries.push(CatalogueSpec {
                        key,
                        identity: SpecIdentityDto::from(&dto),
                        manufacturer_masks: spec
                            .device
                            .discovery_manufacturer_matchers()
                            .into_iter()
                            .filter(|matcher| matcher.kind.as_deref() == Some("masked"))
                            .collect(),
                        protocol_handler: dto.protocol_handler.clone(),
                        gatt_service_uuids: dto
                            .services
                            .iter()
                            .map(|service| service.uuid.clone())
                            .collect(),
                        gatt_characteristics: dto
                            .services
                            .iter()
                            .flat_map(|service| {
                                service
                                    .characteristics
                                    .iter()
                                    .map(|c| GattCharacteristicDto {
                                        service_uuid: service.uuid.clone(),
                                        uuid: c.uuid.clone(),
                                        can_read: c.can_read,
                                        can_write: c.can_write,
                                        can_notify: c.can_notify,
                                    })
                            })
                            .collect(),
                        classic,
                        spec: Arc::new(spec),
                    });
                }
                Err(e) => failures.push(SpecLoadFailureDto {
                    key,
                    message: e.to_string(),
                }),
            }
        }
        Ok(failures)
    }

    /// Every entry's light projection, in catalogue order.
    pub fn entries(&self) -> Vec<CatalogueEntryDto> {
        self.entries
            .iter()
            .enumerate()
            .map(|(index, entry)| CatalogueEntryDto {
                index: index as u32,
                key: entry.key.clone(),
                identity: entry.identity.clone(),
                protocol_handler: entry.protocol_handler.clone(),
                gatt_service_uuids: entry.gatt_service_uuids.clone(),
                gatt_characteristics: entry.gatt_characteristics.clone(),
                classic: entry.classic.clone(),
            })
            .collect()
    }

    /// Match every spec in the catalogue against a device we are already
    /// connected to, by advertised name and discovered GATT services.
    ///
    /// Two strings in, matched indices out. The by-value twin
    /// (`match_device_to_spec`) shares the axes rule through
    /// [`match_connected_device`], so the two agree by construction.
    pub fn match_device(
        &self,
        device_name: String,
        service_uuids: Vec<String>,
    ) -> Vec<CatalogueMatchDto> {
        let device = ScannedDeviceDto {
            name: device_name,
            service_uuids,
            // None of these is observable here: this runs against a
            // connected device, where the advertisement is long gone.
            company_ids: Vec::new(),
            manufacturer_data: Vec::new(),
            mac_address: None,
            service_data: vec![],
        };
        self.entries
            .iter()
            .enumerate()
            .filter_map(|(index, entry)| {
                let hit = match_connected_device(&entry.identity, &device)?;
                Some(CatalogueMatchDto {
                    index: index as u32,
                    matched_by_name_prefix: hit.matched_by_name_prefix,
                    confidence: hit.confidence,
                    matched_service_uuids: hit.matched_service_uuids,
                })
            })
            .collect()
    }

    /// Rank the catalogue against one device seen during a BLE scan — the
    /// same body as [`crate::api::device_api::match_scanned_device`], over the
    /// identities this handle already holds. `spec_index` is the catalogue
    /// index.
    ///
    /// The by-value door made every newly seen device (and every rotated
    /// private address) SSE-encode ~200 identities on the UI isolate and
    /// decode them again here; only the device crosses now.
    pub fn match_scanned(&self, device: ScannedDeviceDto) -> Vec<ScanMatch> {
        let masks: Vec<_> = self
            .entries
            .iter()
            .map(|entry| entry.manufacturer_masks.as_slice())
            .collect();
        match_scanned_over(&self.identities(), device, &masks)
    }

    /// [`Self::match_scanned`]'s Wi-Fi twin: the body of
    /// [`crate::api::device_api::match_network_device`] over the held
    /// identities.
    pub fn match_network(&self, device: NetworkDeviceDto) -> Vec<ScanMatch> {
        match_network_over(&self.identities(), device)
    }

    /// Look up a model number: in the spec at `index`, and then in the specs
    /// that its `device.variants` name for the models it doesn't cover. `None`
    /// when nobody lists the number, which makes it a model we don't know.
    ///
    /// For a device whose scan matched `index`. The match says how the device
    /// answers, and models that answer alike need not speak alike.
    pub fn find_model(&self, index: u32, number: String) -> anyhow::Result<Option<SpecModelDto>> {
        let asked = self.entry_at(index)?;
        // Packs load after the bundle, and theirs is the copy in force.
        let others = models::other_specs(&asked.spec)
            .filter_map(|name| self.entries.iter().rfind(|e| spec_name(&e.key) == name));
        Ok(std::iter::once(asked).chain(others).find_map(|entry| {
            let model = models::model_entry(&entry.spec, &number)?;
            let access = models::local_access(&entry.spec, model);
            let status = local_access_text(access, "status");
            Some(SpecModelDto {
                name: model.get("model")?.as_str()?.to_string(),
                spec_applies: std::ptr::eq(entry, asked)
                    && local_access_text(access, "spec").is_none()
                    && status.as_deref() != Some("none_known"),
                local_access_status: status,
                local_access_summary: local_access_text(access, "summary"),
            })
        }))
    }

    /// The soft-AP setup methods of the specs at `indices`, in the order
    /// given — [`crate::api::device_api::soft_ap_profiles`] over the held
    /// parses. The by-YAML door re-sent and re-parsed the whole catalogue
    /// (megabytes, serially) each time the adopt surface loaded.
    pub fn soft_ap_profiles(&self, indices: Vec<u32>) -> anyhow::Result<Vec<SoftApProfileDto>> {
        let specs = self.specs_at(&indices)?;
        Ok(soft_ap_profiles_over(specs.into_iter()))
    }

    /// The BLE-provisioning setup methods of the specs at `indices`, as
    /// [`Self::soft_ap_profiles`] does for soft-AP.
    pub fn ble_provisioning_profiles(
        &self,
        indices: Vec<u32>,
    ) -> anyhow::Result<Vec<BleProvisioningProfileDto>> {
        let specs = self.specs_at(&indices)?;
        Ok(ble_provisioning_profiles_over(specs.into_iter()))
    }

    /// The renderable `device.setup` instructions of the specs at `indices`,
    /// in that order, `None` where a spec carries none —
    /// [`crate::api::device_api::setup_instructions`] over the held parses.
    /// The Bluetooth pairing guide asks this for every BLE spec at once; the
    /// by-YAML door re-sent and re-parsed each one (megabytes) on every open.
    pub fn setup_instructions(
        &self,
        indices: Vec<u32>,
    ) -> anyhow::Result<Vec<Option<SetupInstructionsDto>>> {
        let specs = self.specs_at(&indices)?;
        Ok(specs
            .into_iter()
            .map(setup_instructions_with_spec)
            .collect())
    }

    #[frb(ignore)]
    fn identities(&self) -> Vec<&SpecIdentityDto> {
        self.entries.iter().map(|entry| &entry.identity).collect()
    }

    #[frb(ignore)]
    fn specs_at(&self, indices: &[u32]) -> anyhow::Result<Vec<&DeviceSpec>> {
        indices
            .iter()
            .map(|&index| Ok(self.entry_at(index)?.spec.as_ref()))
            .collect()
    }

    /// A handle to the spec at `index`, sharing the catalogue's parse.
    ///
    /// This is how a screen goes from "spec 41 matched" to driving the
    /// device: no re-parse, and no YAML crossing in either direction.
    pub fn spec_at(&self, index: u32) -> anyhow::Result<LoadedSpec> {
        Ok(LoadedSpec {
            spec: self.entry_at(index)?.spec.clone(),
            streams: Default::default(),
        })
    }

    /// The full DTO of the spec at `index`.
    pub fn dto_at(&self, index: u32) -> anyhow::Result<DeviceSpecDto> {
        Ok(DeviceSpecDto::from(self.entry_at(index)?.spec.as_ref()))
    }

    fn entry_at(&self, index: u32) -> anyhow::Result<&CatalogueSpec> {
        self.entries.get(index as usize).ok_or_else(|| {
            anyhow::anyhow!(
                "spec index {index} is past the end of a {}-spec catalogue",
                self.entries.len()
            )
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::device_api::{decode_value, encode_command, match_device_to_spec};

    const BULB_YAML: &str = r#"
device:
  name: "Test Bulb"
  manufacturer: "Acme"
  manufacturer_status: "abandoned"
  protocol: "ble"
  identification:
    local_name_prefix: "ACME-"
    service_uuids: ["0000ffe0-0000-1000-8000-00805f9b34fb"]
services:
  - uuid: "0000ffe0-0000-1000-8000-00805f9b34fb"
    name: "Control"
    characteristics:
      - uuid: "0000ffe1-0000-1000-8000-00805f9b34fb"
        name: "State"
        properties: ["read", "notify", "write"]
        format:
          - offset: 0
            length: 1
            name: "level"
            type: "uint8"
        commands:
          set_level:
            description: "set the level"
            template: ["{level}"]
            parameters:
              level: { type: "uint8" }
"#;

    const OTHER_YAML: &str = r#"
device:
  name: "Other Thing"
  manufacturer: "Beta"
  manufacturer_status: "abandoned"
  protocol: "ble"
  identification:
    local_name_prefix: "BETA-"
"#;

    fn catalogue() -> CatalogueHandle {
        let mut catalogue = new_catalogue();
        let failures = catalogue
            .add_specs(
                vec!["bulb.yaml".into(), "other.yaml".into()],
                vec![BULB_YAML.into(), OTHER_YAML.into()],
            )
            .unwrap();
        assert!(failures.is_empty(), "{failures:?}");
        catalogue
    }

    /// A family whose newer models can answer like the older ones and are in a
    /// spec of their own, as iRobot's are.
    const OLDER_YAML: &str = r#"
device:
  name: "Older robots"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "wifi"
  variants:
    - {model: "Seven", identification: {model_prefix: "i7"}}
    - {model: "Seven Plus", name: "With a dock", identification: {model_prefix: "i755"}}
    - {model: "The new ones", spec: "newer-robots"}
    - {model: "Ones nobody wrote up", spec: "no-such-spec"}
local_access:
  status: native
"#;

    const NEWER_YAML: &str = r#"
device:
  name: "Newer robots"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "wifi"
  variants:
    - model: "Four"
      identification: {model_prefix: "G1"}
    - model: "Five"
      identification: {model_prefix: "N1"}
      local_access:
        status: native
        spec: other-protocol
        summary: >
          Pair it with something else.
    - model: "Six"
      identification: {model_prefix: "P1"}
      local_access:
        status: native
local_access:
  status: none_known
  summary: "Only the maker's cloud can control it."
"#;

    fn robots(keys: [&str; 2]) -> CatalogueHandle {
        let mut catalogue = new_catalogue();
        let failures = catalogue
            .add_specs(
                keys.map(String::from).to_vec(),
                vec![OLDER_YAML.into(), NEWER_YAML.into()],
            )
            .unwrap();
        assert!(failures.is_empty(), "{failures:?}");
        catalogue
    }

    fn model(name: &str, spec_applies: bool, status: &str, summary: Option<&str>) -> SpecModelDto {
        SpecModelDto {
            name: name.into(),
            spec_applies,
            local_access_status: Some(status.into()),
            local_access_summary: summary.map(String::from),
        }
    }

    #[test]
    fn a_model_is_found_by_its_number_here_or_in_the_spec_that_has_it() {
        let catalogue = robots(["devices/older-robots.yaml", "devices/newer-robots.yaml"]);
        let find = |number: &str| catalogue.find_model(0, number.into()).unwrap();

        assert_eq!(find("i715040"), Some(model("Seven", true, "native", None)));
        // The longest prefix is the most exact, and case says nothing.
        assert_eq!(
            find("I755840"),
            Some(model("Seven Plus", true, "native", None))
        );

        // In the other spec: one without an answer of its own, one that is
        // controlled over another protocol, and one that speaks the other
        // spec's own. None of them speaks this one's.
        let cloud = Some("Only the maker's cloud can control it.");
        assert_eq!(
            find("G185020"),
            Some(model("Four", false, "none_known", cloud))
        );
        let elsewhere = Some("Pair it with something else.");
        assert_eq!(
            find("N185040"),
            Some(model("Five", false, "native", elsewhere))
        );
        assert_eq!(find("P100000"), Some(model("Six", false, "native", None)));

        for unknown in ["Z999", "N", ""] {
            assert_eq!(find(unknown), None, "{unknown:?}");
        }
        assert!(catalogue.find_model(9, "i7".into()).is_err());
    }

    #[test]
    fn a_model_of_the_asked_spec_can_still_be_out_of_reach() {
        let catalogue = robots(["older-robots.yaml", "newer-robots.yaml"]);
        let applies = |number: &str| {
            let found = catalogue.find_model(1, number.into()).unwrap();
            found.expect(number).spec_applies
        };
        assert!(!applies("G185020"), "no local way is known");
        assert!(!applies("N185040"), "another protocol");
        assert!(applies("P100000"), "this one's");
    }

    #[test]
    fn a_pack_s_copy_of_the_other_spec_is_the_one_in_force() {
        let mut catalogue = robots(["devices/older-robots.yaml", "devices/newer-robots.yaml"]);
        let corrected = NEWER_YAML.replace(
            "Only the maker's cloud can",
            "An update opened it, so you can",
        );
        catalogue
            .add_specs(
                vec!["pack:mine/device-specs_devices_newer-robots.yaml".into()],
                vec![corrected],
            )
            .unwrap();
        let found = catalogue.find_model(0, "G185020".into()).unwrap().unwrap();
        assert_eq!(
            found.local_access_summary.as_deref(),
            Some("An update opened it, so you can control it.")
        );
    }

    /// The handle answers the way the by-YAML door does for a standard
    /// service the spec omits — dispatch's
    /// `a_standard_service_the_spec_omits_falls_through_to_its_profile`, from
    /// the other door. BULB_YAML declares only ffe0; 180f is the SIG Battery
    /// service, and 2a19 its level.
    #[test]
    fn a_standard_service_the_spec_omits_falls_through_by_handle_too() {
        let handle = load_spec(BULB_YAML.to_string()).unwrap();
        let decoded = handle
            .decode_value(Some("180f".into()), "2a19".into(), vec![55])
            .expect("battery decodes through the SIG profile, as by YAML");
        assert_eq!(decoded.len(), 1);
        assert_eq!(decoded[0].uint_value, Some(55));
    }

    /// One-spec catalogue whose single `udp_broadcast` method is `body`.
    fn probes_for(body: &str) -> Vec<UdpProbeDto> {
        probes_for_spec("", "", body)
    }

    /// [`probes_for`], for a spec that says more about itself than its
    /// probe: `device_keys` are further lines of the `device:` block (two
    /// spaces in) and `top_level` further top-level ones.
    fn probes_for_spec(device_keys: &str, top_level: &str, body: &str) -> Vec<UdpProbeDto> {
        let yaml = format!(
            r#"
device:
  name: "Probe Thing"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "wifi"
{device_keys}
  discovery:
    methods:
      - type: udp_broadcast
        udp_broadcast:
{body}
{top_level}
"#
        );
        let mut catalogue = new_catalogue();
        let failures = catalogue
            .add_specs(vec!["probe.yaml".into()], vec![yaml])
            .unwrap();
        assert!(failures.is_empty(), "{failures:?}");
        catalogue.udp_broadcast_probes()
    }

    /// One-spec catalogue identified by `acme:tv` whose single `ssdp` method
    /// is asked with `target` and names the device at `path` / `source`.
    fn name_queries_for(target: &str, path: &str, source: &str) -> Vec<SsdpNameQueryDto> {
        let yaml = format!(
            r#"
device:
  name: "Named Thing"
  manufacturer: "Acme"
  manufacturer_status: "active"
  protocol: "wifi"
  identification:
    ssdp_search_targets: ["acme:tv"]
    default_port: 8060
    advertised_port_unreliable: true
  discovery:
    methods:
      - type: ssdp
        ssdp:
          search_targets: ["{target}"]
          query_path: "{path}"
          response_mapping:
            location:
              action: "fetch_xml"
              parse:
                device_identity:
                  stable_keys: [{{source: "xml://info/serial"}}]
                  display: {{source: "{source}"}}
"#
        );
        let mut catalogue = new_catalogue();
        let failures = catalogue
            .add_specs(vec!["named.yaml".into()], vec![yaml])
            .unwrap();
        assert!(failures.is_empty(), "{failures:?}");
        catalogue.ssdp_name_queries()
    }

    #[test]
    fn a_spec_that_says_where_the_name_is_yields_the_request_for_it() {
        assert_eq!(
            name_queries_for("acme:tv", "/query/info", "xml://info/name"),
            vec![SsdpNameQueryDto {
                search_targets: vec!["acme:tv".into()],
                path: "/query/info".into(),
                default_port: Some(8060),
                advertised_port_unreliable: true,
                name_path: vec!["info".into(), "name".into()],
            }]
        );
    }

    #[test]
    fn a_name_query_that_should_not_be_sent_is_left_out() {
        let shared = "urn:schemas-upnp-org:device:MediaRenderer:1";
        for (target, path, source, why) in [
            (
                shared,
                "/info",
                "xml://info/name",
                "not an identifying target",
            ),
            (
                "acme:tv",
                "//evil.example/x",
                "xml://info/name",
                "another host",
            ),
            (
                "acme:tv",
                "http://evil.example/",
                "xml://info/name",
                "a URL",
            ),
            (
                "acme:tv",
                "/info",
                "jsonrpc://system/name",
                "not in the document",
            ),
            ("acme:tv", "/info", "xml://info//name", "a path with a hole"),
        ] {
            assert!(name_queries_for(target, path, source).is_empty(), "{why}");
        }
    }

    /// A pack's `broadcast_address` is a free string: a public unicast
    /// literal used to make every scan send pack-chosen bytes to that host.
    /// Only LAN-scoped destinations survive, and they come back canonical.
    #[test]
    fn a_probe_destination_off_the_local_network_is_dropped() {
        let dest = |address: &str| -> Option<String> {
            probes_for(&format!(
                "          port: 9999\n          probe_hex: \"01\"\n          broadcast_address: \"{address}\""
            ))
            .first()
            .map(|p| p.broadcast_address.clone())
        };
        assert_eq!(dest("203.0.113.7"), None, "public unicast");
        assert_eq!(dest("8.8.8.8"), None, "public unicast");
        assert_eq!(dest("evil.example"), None, "a hostname");
        assert_eq!(dest("127.0.0.1"), None, "loopback");
        assert_eq!(dest("::1"), None, "IPv6");
        assert_eq!(dest("192.168.1.127").as_deref(), Some("192.168.1.127"));
        assert_eq!(dest("10.0.0.255").as_deref(), Some("10.0.0.255"));
        assert_eq!(dest(" 230.0.0.1 ").as_deref(), Some("230.0.0.1"));
        assert_eq!(dest("169.254.255.255").as_deref(), Some("169.254.255.255"));
        assert_eq!(dest("255.255.255.255").as_deref(), Some("255.255.255.255"));
        let default = probes_for("          port: 9999\n          probe_hex: \"01\"");
        assert_eq!(default[0].broadcast_address, "255.255.255.255");
    }

    /// The schema's `multicast_group` REPLACES `broadcast_address`. Serde
    /// dropped it, so a Yeelight-shaped probe went to 255.255.255.255, where
    /// a device that only answers the group never hears it.
    #[test]
    fn a_multicast_group_is_the_probe_destination() {
        let probes = probes_for(
            "          port: 1982\n          probe_hex: \"01\"\n          broadcast_address: \"255.255.255.255\"\n          multicast_group: \"239.255.255.250\"",
        );
        assert_eq!(probes.len(), 1);
        assert_eq!(probes[0].broadcast_address, "239.255.255.250");
    }

    /// A reply that arrives on another port (BiSecur: probed on 4001, answers
    /// to 4002) is emitted with the port the caller must bind before sending.
    /// A listen port equal to the probe port changes nothing.
    #[test]
    fn a_probe_whose_replies_arrive_elsewhere_carries_its_listen_port() {
        let with_listen = |listen: u16| {
            probes_for(&format!(
                "          port: 4001\n          probe_hex: \"01\"\n          multicast_group: \"239.255.255.250\"\n          listen_port: {listen}"
            ))
        };
        assert_eq!(with_listen(4002).len(), 1);
        assert_eq!(with_listen(4002)[0].listen_port, Some(4002));
        assert_eq!(with_listen(4001).len(), 1);
        assert_eq!(with_listen(4001)[0].listen_port, Some(4001));
    }

    /// A Wi-Fi popled panel may state its probe in prose, because the bytes
    /// are a frame builder's output; the builder is this crate's, so it is
    /// asked, and the reply is read in the handler's own dialect when the
    /// spec maps no identity. Only that handler: the same block on any other
    /// spec has nothing to send, and is heard at most.
    #[test]
    fn only_a_wifi_popled_panel_gets_its_prose_probe_built() {
        use crate::protocol::popled_udp;

        let prose = "          port: 9090";
        let panel = probes_for_spec(
            "  transport: \"udp\"",
            "protocol_handler: \"popled_json\"",
            prose,
        );
        assert_eq!(panel.len(), 1);
        assert_eq!(panel[0].probe, popled_udp::discovery_probe());
        assert_eq!(panel[0].stable_keys, [popled_field(popled_udp::FIELD_ID)]);
        assert_eq!(
            panel[0].display_field,
            Some(popled_field(popled_udp::FIELD_NAME))
        );

        // The handler without the Wi-Fi transport is the BLE backpack.
        for (device_keys, top_level) in [
            ("", ""),
            ("  transport: \"udp\"", ""),
            ("", "protocol_handler: \"popled_json\""),
        ] {
            assert!(
                probes_for_spec(device_keys, top_level, prose).is_empty(),
                "nothing to send and nobody speaking first is not a probe"
            );
            let heard = probes_for_spec(
                device_keys,
                top_level,
                &format!("{prose}\n          passive_ok: true"),
            );
            assert_eq!(heard.len(), 1);
            assert!(heard[0].probe.is_empty(), "a prose probe stays unsent");
            assert!(heard[0].stable_keys.is_empty());
        }
    }

    /// A reply read in SenseME's `field:` dialect may come back broadcast,
    /// so a probe that names no `listen_port` listens on its own port. Any
    /// other dialect leaves the port to whoever sends, and a stated port
    /// wins.
    #[test]
    fn a_senseme_probe_listens_on_its_own_port() {
        let probe = |source: &str, extra: &str| {
            probes_for(&format!(
                "          port: 31415\n          probe_hex: \"01\"{extra}\n          \
                 identity_mapping:\n            stable_keys:\n              \
                 - source: \"{source}\"\n                key: \"mac\""
            ))
        };
        let fielded = probe("field:3", "");
        assert_eq!(fielded.len(), 1);
        assert_eq!(fielded[0].listen_port, Some(31415));
        assert_eq!(probe("json:mac", "")[0].listen_port, None);
        assert_eq!(
            probe("field:3", "\n          listen_port: 31416")[0].listen_port,
            Some(31416)
        );
    }

    /// A `probe_hex` carrying a multi-byte character used to abort the whole
    /// catalogue walk, not the one spec: `decode_hex` sliced `&str[i..i + 2]`
    /// by BYTE index, and "6\u{e9}9" puts a char boundary in the middle of the
    /// first slice. The even-length guard does not catch it — the string is
    /// four bytes. Spec packs install from arbitrary URLs, so one of them
    /// could silently cost every catalogue UDP probe for as long as it stayed
    /// installed, which is the opposite of what this function documents.
    #[test]
    fn decode_hex_refuses_non_ascii_instead_of_panicking() {
        assert_eq!(decode_hex("6\u{e9}9"), None, "a char boundary mid-slice");
        assert_eq!(decode_hex("69\u{a0}6f"), None, "a non-breaking space");
        // Not U+2028 or any other whitespace: `str::trim` strips those, so
        // such a case exits at the is_empty guard and never reaches the
        // ASCII check this test exists for. U+00FF is two bytes and is not
        // whitespace, so "\u{ff}\u{ff}" is four bytes of genuine non-ASCII.
        assert_eq!(
            decode_hex("\u{ff}\u{ff}"),
            None,
            "even byte count, not ASCII"
        );
    }

    #[test]
    fn decode_hex_still_decodes_what_a_spec_really_writes() {
        assert_eq!(
            decode_hex("69726f626f746d6373"),
            Some(b"irobotmcs".to_vec()),
            "the iRobot discovery probe, lower case"
        );
        assert_eq!(decode_hex("D0F2"), Some(vec![0xd0, 0xf2]), "upper case");
        assert_eq!(decode_hex("  a1b2  "), Some(vec![0xa1, 0xb2]), "trimmed");
        assert_eq!(decode_hex("abc"), None, "odd length");
        assert_eq!(decode_hex(""), None, "empty");
        assert_eq!(decode_hex("zz"), None, "not hex digits");
        assert_eq!(decode_hex("+1+2"), None, "a sign is not a hex digit");
    }

    #[test]
    fn load_spec_decodes_the_same_bytes_as_the_by_yaml_path() {
        let handle = load_spec(BULB_YAML.to_string()).unwrap();
        let through_handle = handle
            .decode_value(
                Some("0000ffe0-0000-1000-8000-00805f9b34fb".into()),
                "0000ffe1-0000-1000-8000-00805f9b34fb".into(),
                vec![42],
            )
            .unwrap();
        let through_yaml = decode_value(
            Some(BULB_YAML.to_string()),
            Some("0000ffe0-0000-1000-8000-00805f9b34fb".into()),
            "0000ffe1-0000-1000-8000-00805f9b34fb".into(),
            vec![42],
        )
        .unwrap();
        assert_eq!(through_handle.len(), 1);
        assert_eq!(through_handle[0].name, through_yaml[0].name);
        assert_eq!(through_handle[0].uint_value, through_yaml[0].uint_value);
        assert_eq!(through_handle[0].uint_value, Some(42));
    }

    #[test]
    fn load_spec_encodes_the_same_bytes_as_the_by_yaml_path() {
        let handle = load_spec(BULB_YAML.to_string()).unwrap();
        let params = HashMap::from([("level".to_string(), 7.0)]);
        let through_handle = handle
            .encode_command(
                Some("0000ffe0-0000-1000-8000-00805f9b34fb".into()),
                "0000ffe1-0000-1000-8000-00805f9b34fb".into(),
                "set_level".into(),
                params.clone(),
            )
            .unwrap();
        let through_yaml = encode_command(
            Some(BULB_YAML.to_string()),
            Some("0000ffe0-0000-1000-8000-00805f9b34fb".into()),
            "0000ffe1-0000-1000-8000-00805f9b34fb".into(),
            "set_level".into(),
            params,
        )
        .unwrap();
        assert_eq!(through_handle, through_yaml);
        assert_eq!(through_handle, vec![7]);
    }

    #[test]
    fn a_spec_that_does_not_parse_is_reported_not_silently_dropped() {
        let mut catalogue = new_catalogue();
        let failures = catalogue
            .add_specs(
                vec!["good.yaml".into(), "bad.yaml".into()],
                vec![BULB_YAML.into(), "this: is: not: a spec".into()],
            )
            .unwrap();
        assert_eq!(catalogue.entries().len(), 1);
        assert_eq!(failures.len(), 1);
        assert_eq!(failures[0].key, "bad.yaml");
        assert!(!failures[0].message.is_empty());
    }

    #[test]
    fn mismatched_key_and_spec_counts_are_an_error() {
        let mut catalogue = new_catalogue();
        assert!(catalogue
            .add_specs(vec!["a".into()], vec![BULB_YAML.into(), OTHER_YAML.into()])
            .is_err());
    }

    #[test]
    fn entries_carry_the_identity_projection_and_the_gatt_services() {
        let entries = catalogue().entries();
        assert_eq!(entries.len(), 2);
        assert_eq!(entries[0].index, 0);
        assert_eq!(entries[0].key, "bulb.yaml");
        assert_eq!(entries[0].identity.device_name, "Test Bulb");
        assert_eq!(entries[0].identity.manufacturer, "Acme");
        assert_eq!(entries[0].identity.local_name_prefixes, vec!["ACME-"]);
        assert_eq!(
            entries[0].gatt_service_uuids,
            vec!["0000ffe0-0000-1000-8000-00805f9b34fb"]
        );
        assert_eq!(entries[1].index, 1);
        assert!(entries[1].gatt_service_uuids.is_empty());
    }

    #[test]
    fn match_device_agrees_with_the_by_value_matcher() {
        let catalogue = catalogue();
        let name = "ACME-1234".to_string();
        let uuids = vec!["0000ffe0-0000-1000-8000-00805f9b34fb".to_string()];

        let by_index = catalogue.match_device(name.clone(), uuids.clone());
        let by_value = match_device_to_spec(
            vec![
                load_spec(BULB_YAML.to_string()).unwrap().dto(),
                load_spec(OTHER_YAML.to_string()).unwrap().dto(),
            ],
            name,
            uuids,
        );

        assert_eq!(by_index.len(), by_value.len());
        assert_eq!(by_index.len(), 1);
        assert_eq!(by_index[0].index, 0);
        assert_eq!(
            by_index[0].matched_by_name_prefix,
            by_value[0].matched_by_name_prefix
        );
        assert_eq!(by_index[0].confidence, by_value[0].confidence);
        assert_eq!(
            by_index[0].matched_service_uuids,
            by_value[0].matched_service_uuids
        );
    }

    #[test]
    fn match_device_returns_nothing_for_a_device_no_spec_claims() {
        assert!(catalogue()
            .match_device("Nothing In Particular".into(), vec![])
            .is_empty());
    }

    #[test]
    fn spec_at_hands_back_a_working_handle_and_refuses_a_bad_index() {
        let catalogue = catalogue();
        let handle = catalogue.spec_at(0).unwrap();
        assert_eq!(handle.dto().device_name, "Test Bulb");
        assert_eq!(catalogue.dto_at(1).unwrap().device_name, "Other Thing");
        let err = catalogue.spec_at(9).unwrap_err().to_string();
        assert!(err.contains("past the end"), "{err}");
        assert!(catalogue.dto_at(9).is_err());
    }

    #[test]
    fn a_handle_from_the_catalogue_shares_the_catalogue_parse() {
        let catalogue = catalogue();
        let first = catalogue.spec_at(0).unwrap();
        let second = catalogue.spec_at(0).unwrap();
        assert!(Arc::ptr_eq(&first.spec, &second.spec));
    }

    #[test]
    fn an_empty_catalogue_says_so() {
        let catalogue = new_catalogue();
        assert!(catalogue.entries().is_empty());
        assert!(catalogue.match_device("anything".into(), vec![]).is_empty());
    }
}

/// One UDP discovery probe a spec declares, ready for a caller to send.
///
/// Thirteen bundled specs mention `udp_broadcast` and ten declare a usable
/// block; the app executed none of them, carrying four of the payloads as Dart
/// constants beside a hand-written transport each and simply not finding the
/// devices the other specs describe (SPECS_TO_FIX.md S-10). The hex is decoded
/// here rather than in Dart so a malformed `probe_hex` is one spec that drops
/// out of discovery instead of an exception in the middle of a scan.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UdpProbeDto {
    /// The catalogue key of the spec that declared this probe, so a reply can
    /// be attributed to the device it belongs to.
    pub spec_key: String,
    /// Index into the catalogue, for callers that then want the whole spec.
    pub index: u32,
    /// What the spec calls this device, for the row a reply becomes.
    pub display_name: String,
    /// The port to send to, and for a passive probe the port to listen on.
    pub port: u16,
    /// The reply port to bind before sending, when the device answers
    /// somewhere other than `port` (BiSecur: 4001 -> 4002).
    pub listen_port: Option<u16>,
    /// Where to send it, as a canonical dotted quad: the v4 broadcast address
    /// by default, a spec's `multicast_group` when it names one (the schema
    /// says the group REPLACES `broadcast_address`), or its own
    /// `broadcast_address`. Only a broadcast, multicast, private or
    /// link-local destination ever reaches this field — see
    /// [`permitted_probe_destination`].
    pub broadcast_address: String,
    /// The bytes to send, decoded from `probe_hex`. Empty when the spec
    /// declares none, which is only meaningful together with [`Self::passive_ok`].
    pub probe: Vec<u8>,
    /// The device announces itself unprompted, so a caller that only listens
    /// still finds it. Tuya and Synology are found this way.
    pub passive_ok: bool,
    /// The vendor LAN-protocol tokens the spec declares, so a device that
    /// answers this probe can be matched back to the spec that sent it. Empty
    /// where the spec declares none, and then the answering device is found but
    /// not named (SPECS_TO_FIX.md S-21).
    pub lan_protocols: Vec<String>,
    /// How to read a reply, as the spec names it (`json`, `tlv`, …). Advisory:
    /// the app's own parsers are keyed off the spec, not off this string.
    pub response_format: Option<String>,
    /// Fields that identify the answering device across scans.
    pub stable_keys: Vec<UdpIdentityFieldDto>,
    /// The field to show the user, when the spec names one.
    pub display_field: Option<UdpIdentityFieldDto>,
}

/// One field a UDP reply is read for, with its dialect split out.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UdpIdentityFieldDto {
    /// `json`, `tlv`, `csv`, `field`, `payload` or `xml` — how to read
    /// [`Self::path`].
    pub dialect: String,
    /// What to read, in that dialect: a dotted JSON path, a TLV field name, a
    /// CSV column or delimited field index, or empty for the payload itself.
    pub path: String,
    /// What to call the value once read.
    pub name: String,
}

impl CatalogueHandle {
    /// Every UDP discovery probe the catalogue declares.
    ///
    /// The scan service asks this once and sends what comes back, instead of
    /// holding a constant and a transport per vendor. A spec whose probe is
    /// unusable — no port, `probe_hex` that is not hex, or a destination off
    /// the local network — is left out rather than reported: discovery is
    /// best-effort by nature, and one bad block should cost that device, not
    /// the scan. `listen_port` is carried so the sender can bind it first.
    pub fn udp_broadcast_probes(&self) -> Vec<UdpProbeDto> {
        let mut out = Vec::new();
        for (index, entry) in self.entries.iter().enumerate() {
            for probe in entry.spec.device.udp_broadcast_probes() {
                let Some(port) = probe.port else { continue };
                let Some(destination) = permitted_probe_destination(
                    probe
                        .multicast_group
                        .as_deref()
                        .or(probe.broadcast_address.as_deref()),
                ) else {
                    continue;
                };
                // The Wi-Fi LOY SPACE panel states its probe in prose, as
                // the frame of a query, because the bytes are a builder's
                // output; the builder is this crate's, so it is asked. Only
                // that handler: every other prose-only probe stays unsent.
                let popled = crate::protocol::popled_udp::is_wifi_panel(&entry.spec);
                let bytes = match probe.probe_hex.as_deref() {
                    Some(hex) => match decode_hex(hex) {
                        Some(bytes) => bytes,
                        None => continue,
                    },
                    None if popled => crate::protocol::popled_udp::discovery_probe(),
                    None => Vec::new(),
                };
                let passive_ok = probe.passive_ok.unwrap_or(false);
                // Nothing to send and nobody speaking first is not a probe.
                if bytes.is_empty() && !passive_ok {
                    continue;
                }
                let field = |f: &crate::spec::types::UdpIdentityField| {
                    let (dialect, path) = f.dialect();
                    UdpIdentityFieldDto {
                        dialect: dialect.to_string(),
                        path: path.to_string(),
                        name: f.name(),
                    }
                };
                let mapping = probe.identity_mapping.unwrap_or_default();
                out.push(UdpProbeDto {
                    spec_key: entry.key.clone(),
                    index: index as u32,
                    display_name: entry.identity.device_name.clone(),
                    port,
                    listen_port: probe.listen_port.or_else(|| {
                        // The spec says this in prose rather than as a
                        // `listen_port`: bind the probe's own port, since
                        // nothing establishes that replies come back unicast.
                        mapping
                            .stable_keys
                            .iter()
                            .any(|k| k.dialect().0 == crate::protocol::senseme::FIELD_DIALECT)
                            .then_some(port)
                    }),
                    broadcast_address: destination.to_string(),
                    probe: bytes,
                    passive_ok,
                    lan_protocols: entry.identity.lan_protocols.clone(),
                    response_format: probe.response_format.clone(),
                    stable_keys: if popled && mapping.stable_keys.is_empty() {
                        vec![popled_field(crate::protocol::popled_udp::FIELD_ID)]
                    } else {
                        mapping.stable_keys.iter().map(field).collect()
                    },
                    display_field: if popled && mapping.display.is_none() {
                        Some(popled_field(crate::protocol::popled_udp::FIELD_NAME))
                    } else {
                        mapping.display.as_ref().map(field)
                    },
                });
            }
        }
        out
    }
}

/// One request that turns an SSDP reply into the name a device's owner gave
/// it, ready for a caller to send.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SsdpNameQueryDto {
    /// Send it to a device that answered one of these, compared without case.
    pub search_targets: Vec<String>,
    /// The path to GET over plain HTTP.
    pub path: String,
    /// The spec's port for the device's API, when it states one.
    pub default_port: Option<u16>,
    /// Use [`Self::default_port`] whatever the reply's LOCATION says: a Roku
    /// has been seen advertising 7250 and serves ECP only on 8060.
    pub advertised_port_unreliable: bool,
    /// Element names from the XML reply's root down to the name.
    pub name_path: Vec<String>,
}

impl CatalogueHandle {
    /// Every "ask the device its name" request the catalogue declares.
    ///
    /// Plain HTTP only. A spec whose API is behind TLS has a certificate
    /// policy to honour first, which a scan is no place for.
    pub fn ssdp_name_queries(&self) -> Vec<SsdpNameQueryDto> {
        let mut out = Vec::new();
        for entry in &self.entries {
            let device = &entry.spec.device;
            let Some(ident) = device.identification.as_ref() else {
                continue;
            };
            if ident.default_scheme.as_deref().is_some_and(|s| s != "http") {
                continue;
            }
            for query in device.ssdp_name_queries() {
                out.push(SsdpNameQueryDto {
                    search_targets: query.search_targets,
                    path: query.path,
                    default_port: ident.default_port,
                    advertised_port_unreliable: ident.advertised_port_unreliable,
                    name_path: query.name_path,
                });
            }
        }
        out
    }
}

/// A field of the Wi-Fi LOY SPACE panel's binary dev_info reply, read in the
/// `popled` dialect. The spec names these keys in `discovery.identity`
/// (`id_dev`, `name`) rather than in its probe's `identity_mapping`, which it
/// leaves out because no generic dialect could read a framed reply.
#[frb(ignore)]
fn popled_field(name: &str) -> UdpIdentityFieldDto {
    UdpIdentityFieldDto {
        dialect: crate::protocol::popled_udp::IDENTITY_DIALECT.to_string(),
        path: name.to_string(),
        name: name.to_string(),
    }
}

/// The address a catalogue probe may be sent to, or `None` to drop it.
///
/// `broadcast_address` is a free string in the schema and spec packs install
/// from arbitrary URLs, so without this a pack declaring
/// `broadcast_address: "203.0.113.7"` made every Wi-Fi scan send pack-chosen
/// bytes from the phone to a public host — leaking the user's address and
/// scan times, and aiming traffic at a third party. A probe is discovery on
/// the LAN: the limited broadcast, a multicast group, or an address in
/// private (RFC 1918) or link-local space, which covers any directed subnet
/// broadcast on a home network (a /25's `.127` as much as a /24's `.255`)
/// and at worst reaches a LAN host, never the internet. A hostname or IPv6
/// literal fails the parse and is refused with the rest. The parsed address
/// is returned so the Dart grouping key is canonical.
#[frb(ignore)]
fn permitted_probe_destination(declared: Option<&str>) -> Option<std::net::Ipv4Addr> {
    let address = match declared {
        None => std::net::Ipv4Addr::BROADCAST,
        Some(text) => text.trim().parse::<std::net::Ipv4Addr>().ok()?,
    };
    (address.is_broadcast()
        || address.is_multicast()
        || address.is_private()
        || address.is_link_local())
    .then_some(address)
}

/// Decode an even-length ASCII hex string, or None if it is not one.
#[frb(ignore)]
fn decode_hex(hex: &str) -> Option<Vec<u8>> {
    let trimmed = hex.trim();
    if trimmed.is_empty() {
        return None;
    }
    // The shared decoder works over bytes, so a `probe_hex` carrying a
    // multi-byte character or a sign is refused — dropping the one spec, as
    // this function's doc promises — rather than aborting the whole
    // `udp_broadcast_probes` walk on a char-boundary panic.
    crate::codec::types::hex_to_bytes(trimmed)
}
