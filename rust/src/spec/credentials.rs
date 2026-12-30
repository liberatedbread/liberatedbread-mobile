// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! What a spec says a client must HOLD before it can drive the device.
//!
//! A `credential:<name>` parameter is the schema's way of saying "this value
//! is not the user's choice and not the device's answer — it is something you
//! were given, and without it there is nowhere to send". The catalogue uses it
//! for four quite different things: a Hue whitelist username minted by the
//! link button, a Bambu printer's serial read off its touchscreen, a Hisense
//! set's client id that the CLIENT picks and the TV then authorises, and an
//! Electrolux appliance id that only the vendor's cloud knows.
//!
//! What they have in common is the only thing that matters here: the name.
//! `issues_credentials` keys its entries by the same spelling a `credential:`
//! parameter refers to — "the key spelling is the coupling", in the schema's
//! own words — so a consumer can run a pairing flow, store what it yields, and
//! fill the parameter later without a per-device credential table anywhere.
//! This module is the join of those two halves, done once.
//!
//! What deliberately does NOT live here is any judgement about whether a
//! credential is obtainable. A spec that names one the vendor never hands out
//! still declares it; saying so plainly is more useful than pretending the
//! device has no controls.

use std::collections::BTreeMap;

use crate::protocol::http::{parse_source, SourceScheme};
use crate::protocol::{android_tv, tuya_control};
use crate::spec::types::{DeviceSpec, SpecCommand};

/// The setup method that mints a credential, from `issues_credentials`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CredentialIssuance {
    /// The `setup.methods[]` entry's `type` — `button_pairing`, `device_ui`,
    /// … Labels which flow to run.
    pub method: String,
    /// The named command whose reply carries the value, when the method has
    /// more than one exchange and the spec says which.
    pub command: Option<String>,
    /// Dotted path with bracketed indices into that reply:
    /// `[0].success.username`.
    pub reply_path: String,
    /// A request argument that must be set for the field to appear at all.
    /// Hue's `clientkey` exists only when `generateclientkey: true` rode the
    /// create request, and only at create time — a re-pair without it never
    /// sees the key again, which is worth telling a client BEFORE it pairs.
    pub request_condition: Option<String>,
}

/// One value a client must hold, and everything the spec says about it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CredentialRequirement {
    /// The name — the key a `credential:<name>` parameter refers to, the key
    /// `issues_credentials` uses, and the key it is stored under.
    pub name: String,
    /// What the spec says this value is and where a person gets it, taken
    /// from the parameter's own `description`. This is what a client shows
    /// when it has to ask; a spec that describes its credential well needs no
    /// UI copy written for it.
    pub description: Option<String>,
    /// Commands that cannot be sent without it, in declaration order.
    ///
    /// Empty means nothing consumes it YET — Hue's `clientkey` is issued at
    /// pairing, stored because it can never be obtained again, and used by no
    /// command in the catalogue. A client should keep such a value when a
    /// pairing hands it over and must not prompt for it: nothing would be
    /// unblocked by an answer.
    pub needed_by: Vec<String>,
    /// The setup method that issues it, when the spec declares one. `None`
    /// means the value comes from outside any flow this spec describes — off
    /// a touchscreen, out of an account — and a client that needs it has to
    /// ask.
    pub issued_by: Option<CredentialIssuance>,
    /// A transformation the client applies to what the person types before
    /// storing it (`base64_sha512`). Only an `mqtt.auth` credential declares
    /// one today; everywhere else the typed value is the stored value.
    pub derivation: Option<String>,
}

impl CredentialRequirement {
    /// Whether a client should ask a person for this value.
    ///
    /// Something has to need it, and no declared flow can mint it. Both halves
    /// matter: prompting for a credential a pairing would issue trains people
    /// to paste secrets that the button press was about to hand over, and
    /// prompting for one nothing consumes asks a question no answer improves.
    pub fn must_be_asked_for(&self) -> bool {
        self.issued_by.is_none() && !self.needed_by.is_empty()
    }
}

/// A pairing where the device shows a PIN and a person types it here: one
/// command has it shown, and another trades it for the credential, along with
/// what the first one answered.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PinPairing {
    pub credential: String,
    pub start_command: String,
    pub confirm_command: String,
    /// Takes the PIN off the screen again. It needs [`Self::echoes`] too.
    pub cancel_command: Option<String>,
    /// Where the credential is in the confirming command's reply.
    pub reply_path: String,
    /// The confirming command's parameter the PIN goes in.
    pub pin_param: String,
    /// (parameter, path into the start command's reply).
    pub echoes: Vec<(String, String)>,
}

/// The PIN pairing this spec describes whole, over HTTP. A flow with anything
/// missing or left over (a button to press, a password, a second blank) is
/// none.
pub fn pin_pairing(spec: &DeviceSpec) -> Option<PinPairing> {
    let http = |name: &str| {
        let command = spec.commands.get(name)?;
        (command.transport.as_deref() == Some(crate::protocol::http::TRANSPORT)).then_some(command)
    };
    // The one command everything it reads comes from, and what it reads.
    let echoes = |command: &SpecCommand| {
        let mut from: Option<String> = None;
        let mut echoes = Vec::new();
        for (param, source) in command.read_back_params() {
            let Some(SourceScheme::State { command, field }) = parse_source(source) else {
                return None;
            };
            if from.get_or_insert_with(|| command.to_string()) != command {
                return None;
            }
            echoes.push((param.to_string(), field.to_string()));
        }
        Some((from?, echoes))
    };
    required_credentials(spec).into_iter().find_map(|wanted| {
        let issued = wanted.issued_by?;
        let confirm_command = issued.command?;
        let confirm = http(&confirm_command)?;
        let [pin_param] = confirm.user_params()[..] else {
            return None;
        };
        let (start_command, read) = echoes(confirm)?;
        let start = http(&start_command)?;
        if issued.reply_path.is_empty()
            || !start.user_params().is_empty()
            || !start.read_back_params().is_empty()
        {
            return None;
        }
        let cancel_command = spec.commands.keys().find(|name| {
            name.contains("cancel")
                && http(name).is_some_and(|command| {
                    command.user_params().is_empty()
                        && echoes(command) == Some((start_command.clone(), read.clone()))
                })
        });
        Some(PinPairing {
            credential: wanted.name,
            cancel_command: cancel_command.cloned(),
            reply_path: issued.reply_path,
            pin_param: pin_param.to_string(),
            echoes: read,
            start_command,
            confirm_command,
        })
    })
}

/// Every credential this spec's own declarations refer to, by name.
///
/// Sorted by name so the order is the spec's meaning rather than its file
/// layout — two specs that declare the same credentials produce the same list.
pub fn required_credentials(spec: &DeviceSpec) -> Vec<CredentialRequirement> {
    let mut found: BTreeMap<String, CredentialRequirement> = BTreeMap::new();

    for (command_name, command) in &spec.commands {
        for parameter in command.parameters.values() {
            let Some(SourceScheme::Credential(name)) =
                parameter.source.as_deref().and_then(parse_source)
            else {
                continue;
            };
            let entry = found
                .entry(name.to_string())
                .or_insert_with(|| CredentialRequirement {
                    name: name.to_string(),
                    description: None,
                    needed_by: Vec::new(),
                    issued_by: None,
                    derivation: None,
                });
            // The first description wins, and the rest are the same sentence:
            // Frigidaire repeats its applianceId prose on all thirteen
            // commands. Taking the first keeps a client from concatenating a
            // paragraph out of one fact stated many times.
            if entry.description.is_none() {
                entry.description = parameter.description.clone();
            }
            entry.needed_by.push(command_name.clone());
        }
    }

    // The BLE half of the same join. A `source: credential:<name>` on a BLE
    // command parameter says exactly what it says on a network one — the
    // value is held, not chosen — and the two are parsed from the same
    // scheme; scanning only `spec.commands` meant a BLE control naming a
    // stored password resolved fine, prompted for nothing, and then failed
    // every send with ParameterMissing, which reads as a broken device
    // rather than an unpaired one. The BIO-key TouchLock's unlock password
    // is one.
    //
    // `needed_by` names the command as the spec spells it. A name repeated
    // across characteristics is recorded once — the list exists to tell a
    // person what an answer unblocks, and the same word twice tells them
    // nothing — which the shared sort/dedup below would do anyway; doing it
    // here too keeps the list right for a reader of this loop alone.
    for service in &spec.services {
        for characteristic in &service.characteristics {
            let Some(commands) = &characteristic.commands else {
                continue;
            };
            for (command_name, command) in commands {
                let Some(parameters) = &command.parameters else {
                    continue;
                };
                for parameter in parameters.params.values() {
                    let Some(SourceScheme::Credential(name)) =
                        parameter.source.as_deref().and_then(parse_source)
                    else {
                        continue;
                    };
                    let entry =
                        found
                            .entry(name.to_string())
                            .or_insert_with(|| CredentialRequirement {
                                name: name.to_string(),
                                description: None,
                                needed_by: Vec::new(),
                                issued_by: None,
                                derivation: None,
                            });
                    if entry.description.is_none() {
                        entry.description = parameter.description.clone();
                    }
                    if !entry.needed_by.iter().any(|n| n == command_name) {
                        entry.needed_by.push(command_name.clone());
                    }
                }
            }
        }
    }

    // What a command's `auth:` needs. A scheme's `{name}` that is not one of
    // the command's own parameters is a stored credential by that name —
    // Sony's `{psk}`, Livisi's `{access_token}`, Insteon's label user name
    // and password. They are named on no parameter, so before this arm the
    // list came back without them, no card asked, and the request went out
    // unauthenticated. Only HTTP and SOAP commands count: those are the
    // transports whose renderers apply a scheme, and listing a credential
    // nothing here would send asks a question no answer improves.
    let schemes = super::auth::auth_schemes(spec);
    if !schemes.is_empty() {
        for (command_name, command) in &spec.commands {
            if !matches!(
                command.transport.as_deref(),
                Some(crate::protocol::http::TRANSPORT | crate::protocol::soap::TRANSPORT)
            ) {
                continue;
            }
            // A command listing several schemes wants ONE of them ("sends
            // whichever one it holds a credential for"), so only the first it
            // can use is reported: the spec's preferred route. Reporting them
            // all had the card ask for Sony's pre-shared key AND for the
            // cookie a PIN pairing mints, as though both were needed and as
            // though a person could type the second. A later scheme whose
            // credential is already stored still authenticates the request —
            // the renderer tries each in order.
            let Some(scheme) = super::auth::command_auth(command)
                .iter()
                .find_map(|scheme_name| schemes.get(scheme_name))
            else {
                continue;
            };
            for name in scheme.placeholders() {
                if command.parameters.contains_key(&name) {
                    continue;
                }
                let entry = found
                    .entry(name.clone())
                    .or_insert_with(|| CredentialRequirement {
                        name: name.clone(),
                        description: None,
                        needed_by: Vec::new(),
                        issued_by: None,
                        derivation: None,
                    });
                if entry.description.is_none() {
                    entry.description = scheme.description().map(str::to_string);
                }
                entry.needed_by.push(command_name.clone());
            }
        }
    }

    // A Tuya device's local key. The handler encrypts every frame under it,
    // reads included, so no command's parameters name it.
    if spec.protocol_handler.as_deref() == Some(tuya_control::HANDLER_NAME) {
        let entry = found
            .entry(tuya_control::LOCAL_KEY.to_string())
            .or_insert_with(|| CredentialRequirement {
                name: tuya_control::LOCAL_KEY.to_string(),
                description: None,
                needed_by: Vec::new(),
                issued_by: None,
                derivation: None,
            });
        entry.description.get_or_insert_with(|| {
            "The 16-character local key of this device. Tuya makes one when the \
             device is paired with its app, and its owner can read it from a \
             Tuya developer account or with a tool such as tinytuya. Pairing \
             the device again changes it."
                .to_string()
        });
        entry
            .needed_by
            .push(tuya_control::STATE_COMMAND.to_string());
    }

    // What pairing with an Android TV leaves behind. The spec tells of it in
    // prose; reporting it is what has a client look in its store for it.
    if spec.protocol_handler.as_deref() == Some(android_tv::HANDLER_NAME) {
        for name in android_tv::PAIRING_CREDENTIALS {
            found.insert(
                name.to_string(),
                CredentialRequirement {
                    name: name.to_string(),
                    description: None,
                    needed_by: vec![android_tv::STATE_COMMAND.to_string()],
                    issued_by: Some(CredentialIssuance {
                        method: "androidtv_pairing".to_string(),
                        command: None,
                        reply_path: String::new(),
                        request_condition: None,
                    }),
                    derivation: None,
                },
            );
        }
    }

    for (name, issuance) in issued_credentials(spec) {
        found
            .entry(name.clone())
            .or_insert_with(|| CredentialRequirement {
                name,
                description: None,
                needed_by: Vec::new(),
                issued_by: None,
                derivation: None,
            })
            .issued_by = Some(issuance);
    }

    // The websocket surface's pairing mints a credential of its own — the
    // token the connect path or register frame fills. No command consumes it
    // (the CONNECT is what needs it), so no `credential:` parameter ever
    // names it, and before this arm a paired TV's declared list came back
    // EMPTY: nothing wired the credential stores, and a group run re-paired
    // a television whose token was already saved, raising its consent prompt
    // mid-run while the same set worked from its own screen.
    if let Some(pairing) =
        crate::protocol::websocket::surface(spec).and_then(|surface| surface.pairing)
    {
        if let Some(name) = pairing.credential_name {
            let entry = found
                .entry(name.clone())
                .or_insert_with(|| CredentialRequirement {
                    name,
                    description: None,
                    needed_by: Vec::new(),
                    issued_by: None,
                    derivation: None,
                });
            if entry.description.is_none() {
                entry.description = pairing.prompt_notes.clone();
            }
            // A setup-method issuance for the same name is the richer
            // declaration (a command to run, a reply to read); the surface's
            // own facts only fill in where the methods said nothing.
            if entry.issued_by.is_none() {
                entry.issued_by = Some(CredentialIssuance {
                    method: "websocket_pairing".to_string(),
                    command: None,
                    reply_path: pairing.issued_at.clone().unwrap_or_default(),
                    request_condition: None,
                });
            }
        }
    }

    // A device whose readings ride MQTT but which declares no commands names its
    // broker login nowhere a `credential:` parameter could reach — so before
    // this arm a readings-only Dyson came back EMPTY, the screen never wired the
    // credential store, and the readings stayed Unknown with no card to fix
    // them. The spec's `mqtt.auth` declares the login explicitly; report each as
    // must-be-asked (needed_by non-empty, no issuing flow — the user types it).
    if let Some(auth) = spec.mqtt.as_ref().and_then(|m| m.auth.as_ref()) {
        // What cannot be read without it: the device's MQTT-borne readings.
        let needed_by: Vec<String> = if spec.entities.is_empty() {
            vec!["MQTT state".to_string()]
        } else {
            spec.entities.iter().map(|e| e.name.clone()).collect()
        };
        for cred in &auth.credentials {
            let entry = found
                .entry(cred.name.clone())
                .or_insert_with(|| CredentialRequirement {
                    name: cred.name.clone(),
                    description: None,
                    needed_by: Vec::new(),
                    issued_by: None,
                    derivation: None,
                });
            if entry.description.is_none() {
                entry.description = cred.description.clone();
            }
            if entry.derivation.is_none() {
                entry.derivation = cred.derivation.clone();
            }
            if entry.needed_by.is_empty() {
                entry.needed_by = needed_by.clone();
            }
        }
    }

    for requirement in found.values_mut() {
        requirement.needed_by.sort();
        requirement.needed_by.dedup();
    }
    found.into_values().collect()
}

/// The `issues_credentials` blocks across every setup method, flattened to
/// name → issuance.
///
/// Flattened because the name is the coupling and a name issued by two methods
/// would be one value with two routes to it, not two values. First method
/// wins, which is declaration order — the spec lists the flow it expects a
/// client to run first.
fn issued_credentials(spec: &DeviceSpec) -> Vec<(String, CredentialIssuance)> {
    let Some(methods) = spec
        .device
        .extensions
        .get("setup")
        .and_then(|setup| setup.get("methods"))
        .and_then(|methods| methods.as_sequence())
    else {
        return Vec::new();
    };
    let mut out: Vec<(String, CredentialIssuance)> = Vec::new();
    for method in methods {
        let method_type = method
            .get("type")
            .and_then(|t| t.as_str())
            .unwrap_or_default()
            .to_string();
        // One definition of "a method and its stages" — setup.rs's walk. A
        // multi-phase route files its issuance on the stage that performs
        // it — hue-bridge's username is minted by the button_pairing stage,
        // not by the route as a whole — and missing those would turn a
        // button-issued credential into one the client asks a person to
        // type. A stage without its own type inherits the method's, so the
        // issuance still names a flow.
        for block in crate::spec::setup::method_and_stages(method) {
            let block_type = block
                .get("type")
                .and_then(|t| t.as_str())
                .map_or_else(|| method_type.clone(), str::to_string);
            collect_issuances(block, &block_type, &mut out);
        }
    }
    out
}

/// Read one method-shaped block's `issues_credentials` into `out`, first
/// declaration of a name winning — the spec lists the flow it expects a
/// client to run first, and a stage inherits that ordering.
fn collect_issuances(
    block: &serde_yaml::Value,
    method_type: &str,
    out: &mut Vec<(String, CredentialIssuance)>,
) {
    let Some(issues) = block
        .get("issues_credentials")
        .and_then(|issues| issues.as_mapping())
    else {
        return;
    };
    for (name, body) in issues {
        let Some(name) = name.as_str() else { continue };
        // `reply_path` is the schema's one required field: without it the
        // block says a credential exists and not how to read it, which is
        // an issuance a client cannot run.
        let Some(reply_path) = body.get("reply_path").and_then(|p| p.as_str()) else {
            continue;
        };
        if out.iter().any(|(seen, _)| seen == name) {
            continue;
        }
        out.push((
            name.to_string(),
            CredentialIssuance {
                method: method_type.to_string(),
                command: body
                    .get("command")
                    .and_then(|c| c.as_str())
                    .map(str::to_string),
                reply_path: reply_path.to_string(),
                request_condition: body
                    .get("request_condition")
                    .and_then(|c| c.as_str())
                    .map(str::to_string),
            },
        ));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    /// A bridge shaped like Hue's: a pairing flow that issues two values, one
    /// of which every later request embeds and one of which nothing consumes.
    const BRIDGE: &str = r#"
device:
  name: Test Bridge
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
  setup:
    required: true
    methods:
      - type: button_pairing
        description: Press the link button, then create a user.
        issues_credentials:
          username:
            command: create_user
            reply_path: "[0].success.username"
          clientkey:
            command: create_user
            reply_path: "[0].success.clientkey"
            request_condition: "generateclientkey: true"
commands:
  create_user:
    description: Mint a whitelist entry.
    transport: http
    method: POST
    path: /api
  set_light:
    description: Write light state.
    transport: http
    method: PUT
    path: /api/{username}/lights/{id}/state
    parameters:
      username:
        type: string
        source: credential:username
        description: The whitelist username the link-button flow issued.
      id:
        type: string
        source: instance:id
  get_lights:
    description: Read light state.
    transport: http
    method: GET
    path: /api/{username}/lights
    parameters:
      username:
        type: string
        source: credential:username
        description: The whitelist username the link-button flow issued.
"#;

    fn bridge() -> DeviceSpec {
        parse_device_spec(BRIDGE).expect("test spec should parse")
    }

    #[test]
    fn a_credential_joins_its_consumers_to_the_flow_that_issues_it() {
        let found = required_credentials(&bridge());
        let names: Vec<&str> = found.iter().map(|c| c.name.as_str()).collect();
        assert_eq!(names, vec!["clientkey", "username"]);

        let username = &found[1];
        assert_eq!(username.needed_by, vec!["get_lights", "set_light"]);
        assert_eq!(
            username.description.as_deref(),
            Some("The whitelist username the link-button flow issued.")
        );
        let issued = username.issued_by.as_ref().expect("the flow issues it");
        assert_eq!(issued.method, "button_pairing");
        assert_eq!(issued.command.as_deref(), Some("create_user"));
        assert_eq!(issued.reply_path, "[0].success.username");
    }

    /// A television shaped like the vendored sets: the websocket surface's
    /// pairing block names the token the connect path fills, and no command
    /// carries a `credential:` parameter for it. The declared list must
    /// still report it — an empty list is what left group runs re-pairing
    /// TVs whose token was already stored.
    #[test]
    fn a_websocket_pairing_token_is_declared_and_never_asked_for() {
        let yaml = r#"
device:
  name: Test TV
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
  transport: websocket
websocket:
  connect:
    port: 8002
    scheme: wss
    path: "/api/v2/channels?token={tv_token}"
  pairing:
    mode: token_query
    credential_name: tv_token
    issued_at: "data.token"
    prompt_notes: "Allow the connection on the TV screen."
  channels:
    - name: main
      default: true
      encoding: json
      frame:
        method: "{action}"
commands:
  power_off:
    description: Power off.
    action: "POWER"
"#;
        let spec = parse_device_spec(yaml).expect("test spec should parse");
        let found = required_credentials(&spec);
        assert_eq!(found.len(), 1, "the pairing token is the one credential");
        let token = &found[0];
        assert_eq!(token.name, "tv_token");
        assert_eq!(
            token.description.as_deref(),
            Some("Allow the connection on the TV screen."),
            "the pairing's own prompt notes are the description"
        );
        let issued = token.issued_by.as_ref().expect("the pairing issues it");
        assert_eq!(issued.method, "websocket_pairing");
        assert_eq!(issued.reply_path, "data.token");
        assert!(
            !token.must_be_asked_for(),
            "a pairing-minted token is never typed by a person"
        );
    }

    #[test]
    fn an_mqtt_auth_login_is_declared_and_asked_for() {
        // A readings-only MQTT device (a Dyson purifier): entities, no commands,
        // so nothing names its broker login via a `credential:` parameter. The
        // `mqtt.auth` block declares it, and unlike a websocket pairing token it
        // IS asked for — the user types it (no flow mints it).
        let yaml = r#"
device:
  name: Test Purifier
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
  transport: mqtt
mqtt:
  auth:
    client_id: generated
    credentials:
      - name: username
        description: The device serial, from its sticker.
      - name: password
        description: Derived from the sticker Wi-Fi password.
        derivation: base64_sha512
entities:
  - name: Air Quality
    platform: sensor
    state_topic: "{serial}/status/current"
"#;
        let spec = parse_device_spec(yaml).expect("test spec should parse");
        let found = required_credentials(&spec);
        let names: Vec<&str> = found.iter().map(|c| c.name.as_str()).collect();
        assert_eq!(names, vec!["password", "username"], "both are reported");
        for cred in &found {
            assert!(
                cred.must_be_asked_for(),
                "{} rides no issuing flow, so it is asked for",
                cred.name
            );
            assert!(!cred.needed_by.is_empty(), "the MQTT readings need it");
        }
        assert_eq!(
            found
                .iter()
                .find(|c| c.name == "username")
                .unwrap()
                .description
                .as_deref(),
            Some("The device serial, from its sticker.")
        );
        // The password declares a derivation (the person types the sticker
        // password, the client hashes it); the username declares none.
        assert_eq!(
            found
                .iter()
                .find(|c| c.name == "password")
                .unwrap()
                .derivation
                .as_deref(),
            Some("base64_sha512")
        );
        assert!(found
            .iter()
            .find(|c| c.name == "username")
            .unwrap()
            .derivation
            .is_none());
    }

    #[test]
    fn a_credential_nothing_consumes_is_still_reported_and_never_asked_for() {
        // Hue's clientkey: obtainable only at creation time, so it is stored
        // when a pairing hands it over — but no command in the catalogue uses
        // it, and asking a person for it would be a question no answer helps.
        let found = required_credentials(&bridge());
        let clientkey = &found[0];
        assert_eq!(clientkey.name, "clientkey");
        assert!(clientkey.needed_by.is_empty());
        assert_eq!(
            clientkey
                .issued_by
                .as_ref()
                .unwrap()
                .request_condition
                .as_deref(),
            Some("generateclientkey: true")
        );
        assert!(!clientkey.must_be_asked_for());
        assert!(
            !found[1].must_be_asked_for(),
            "a pairing mints the username"
        );
    }

    #[test]
    fn a_credential_issued_by_a_stage_is_still_issued() {
        // The hue-bridge shape after the catalogue's setup restructure: the
        // route is one method, and `issues_credentials` lives on the
        // button_pairing STAGE. A client that misses it would prompt a person
        // to type the very value the button press was about to hand over.
        const STAGED_BRIDGE: &str = r#"
device:
  name: Test Bridge
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
  setup:
    required: true
    methods:
      - type: wired
        name: "Ethernet, then the link button"
        role: primary
        description: Two phases, both required.
        stages:
          - type: wired
            name: "Get the bridge onto the LAN"
            steps:
              - action: Plug the bridge into the router.
          - type: button_pairing
            name: "Authorize this client at the link button"
            issues_credentials:
              username:
                command: create_user
                reply_path: "[0].success.username"
commands:
  create_user:
    description: Mint a whitelist entry.
    transport: http
    method: POST
    path: /api
  get_lights:
    description: Read light state.
    transport: http
    method: GET
    path: /api/{username}/lights
    parameters:
      username:
        type: string
        source: credential:username
        description: The whitelist username the link-button flow issued.
"#;
        let spec = parse_device_spec(STAGED_BRIDGE).expect("test spec should parse");
        let found = required_credentials(&spec);
        assert_eq!(found.len(), 1);
        let username = &found[0];
        let issued = username.issued_by.as_ref().expect("the stage issues it");
        assert_eq!(issued.method, "button_pairing", "the stage's own type");
        assert_eq!(issued.command.as_deref(), Some("create_user"));
        assert!(!username.must_be_asked_for());
    }

    #[test]
    fn a_credential_no_flow_issues_is_the_one_to_ask_for() {
        // The Bambu shape: the serial is read off the printer's touchscreen,
        // and no setup method in the spec can mint it.
        const PRINTER: &str = r#"
device:
  name: Test Printer
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
  transport: mqtt
commands:
  pause:
    description: Pause the print.
    transport: mqtt
    path: device/{serial}/request
    parameters:
      serial:
        type: string
        source: credential:serial
        description: The printer serial, read off the touchscreen during setup.
    body: '{"print":{"command":"pause"}}'
"#;
        let spec = parse_device_spec(PRINTER).expect("test spec should parse");
        let found = required_credentials(&spec);
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].name, "serial");
        assert_eq!(found[0].needed_by, vec!["pause"]);
        assert!(found[0].issued_by.is_none());
        assert!(found[0].must_be_asked_for());
    }

    /// A BLE panel shaped like idotmatrix's: the password it was set up with
    /// rides a GATT command's parameter, not a top-level one. Scanning only
    /// `spec.commands` reported no credential at all, so nothing prompted,
    /// nothing was stored, and the control failed every press with
    /// ParameterMissing — which reads as a broken device rather than an
    /// unpaired one.
    #[test]
    fn a_ble_parameters_credential_joins_the_command_that_needs_it() {
        const PANEL: &str = r#"
device:
  name: Test Panel
  manufacturer: Test
  manufacturer_status: active
  protocol: ble
services:
  - uuid: "0000fa00-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fa02-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: ["write"]
        commands:
          verify_password:
            description: Unlock the panel.
            template: [0x08, "{password}"]
            parameters:
              password:
                type: uint8
                source: "credential:device_password"
                description: The six-digit code shown at setup.
          set_brightness:
            description: Brightness.
            template: [0x09, "{level}", "{password}"]
            parameters:
              level:
                type: uint8
              password:
                type: uint8
                source: "credential:device_password"
"#;
        let spec = parse_device_spec(PANEL).expect("test spec should parse");
        let found = required_credentials(&spec);
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].name, "device_password");
        // Each command once, however many of its parameters name the same
        // value; sorted with every other requirement's list.
        assert_eq!(
            found[0].needed_by,
            vec!["set_brightness", "verify_password"]
        );
        assert_eq!(
            found[0].description.as_deref(),
            Some("The six-digit code shown at setup."),
            "the parameter's own words are what a client shows when it asks"
        );
        assert!(
            found[0].must_be_asked_for(),
            "no declared flow mints it, and a command needs it"
        );
    }

    const PIN_TV: &str = r#"
device:
  name: Test TV
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
  setup:
    methods:
      - type: device_ui
        issues_credentials:
          token: {command: finish, reply_path: ITEM.TOKEN}
commands:
  show:
    {description: d, transport: http, method: PUT, path: /start, body: '{"ID": "{id}"}',
     parameters: {id: {type: string, default: me}}}
  finish:
    {description: d, transport: http, method: PUT, path: /pair, body: '{"PIN": "{code}", "R": {req}}',
     parameters: {code: {type: string, required: true}, req: {type: integer, source: "state:show.ITEM.REQ"}}}
  cancel_it:
    {description: d, transport: http, method: PUT, path: /cancel, body: '{"R": {req}}',
     parameters: {req: {type: integer, source: "state:show.ITEM.REQ"}}}
  press:
    {description: d, transport: http, method: PUT, path: /key, headers: {AUTH: "{t}"},
     parameters: {t: {type: string, source: "credential:token"}}}
"#;

    #[test]
    fn a_pairing_by_pin_is_read_whole_or_not_at_all() {
        let read = |yaml: &str| pin_pairing(&parse_device_spec(yaml).expect("parses"));
        assert_eq!(
            read(PIN_TV),
            Some(PinPairing {
                credential: "token".into(),
                start_command: "show".into(),
                confirm_command: "finish".into(),
                cancel_command: Some("cancel_it".into()),
                reply_path: "ITEM.TOKEN".into(),
                pin_param: "code".into(),
                echoes: vec![("req".into(), "ITEM.REQ".into())],
            })
        );
        for (from, to) in [
            // Nothing says where the token is, or which command yields it.
            ("ITEM.TOKEN", ""),
            ("command: finish", "command: absent"),
            // A button to press, as on a Hue bridge: no PIN to type.
            ("required: true", "default: x"),
            // A login, whose answer to nothing is echoed.
            ("source: \"state:show.ITEM.REQ\"", "default: 1"),
            // Something to ask for before anything is shown.
            ("default: me", "required: true"),
        ] {
            let yaml = PIN_TV.replace(from, to);
            assert_ne!(yaml, PIN_TV);
            assert_eq!(read(&yaml), None, "{from} -> {to}");
        }
    }

    /// Whichever specs qualify, the app can send both halves.
    #[test]
    fn the_catalogue_s_pin_pairings_render() {
        use crate::error::ProtocolError;
        use crate::protocol::http::render_request;
        for entry in std::fs::read_dir(crate::test_fixtures::vendored_devices_dir()).unwrap() {
            let yaml = std::fs::read_to_string(entry.unwrap().path()).unwrap_or_default();
            let Ok(spec) = parse_device_spec(&yaml) else {
                continue;
            };
            let Some(pairing) = pin_pairing(&spec) else {
                continue;
            };
            render_request(&spec, &pairing.start_command, &BTreeMap::new()).expect("starts");
            let mut values: BTreeMap<_, _> = pairing
                .echoes
                .iter()
                .map(|(param, _)| (param.clone(), "1".to_string()))
                .collect();
            if let Some(cancel) = &pairing.cancel_command {
                render_request(&spec, cancel, &values).expect("cancels");
            }
            values.insert(pairing.pin_param, "1234".into());
            // Not a PIN every TV would show.
            let confirm = render_request(&spec, &pairing.confirm_command, &values);
            assert!(
                matches!(
                    confirm,
                    Ok(_) | Err(ProtocolError::ParameterValueInvalid { .. })
                ),
                "{}: {confirm:?}",
                spec.device.name
            );
        }
    }

    #[test]
    fn a_spec_that_names_no_credential_needs_none() {
        const PLAIN: &str = r#"
device:
  name: Test Remote
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  press_home:
    description: Home.
    transport: http
    method: POST
    path: /keypress/Home
"#;
        let spec = parse_device_spec(PLAIN).expect("test spec should parse");
        assert!(required_credentials(&spec).is_empty());
    }
}
