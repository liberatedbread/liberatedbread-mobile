// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
//! Resolve a control entity's roles (`turn_on`, `set_brightness`, ...) to
//! concrete, sendable commands.
//!
//! Specs bind entities to commands two ways, both in real catalogue use:
//! an explicit `commands:` role map on the entity (`turn_on: power_on`), or
//! nothing — in which case conventional command names are searched
//! (SwitchBot declares `bot_turn_on`/`bot_turn_off` and no map at all).
//! Resolution ends at a *sendable* command: one whose every template
//! parameter is either owned by the control (`brightness`, `red`...) or
//! defaulted by the spec. That gate is what keeps a card honest — elk-bledom's
//! `set_light_on_off` takes an un-defaulted `cmd` byte the spec itself calls
//! ambiguous, so the strip gets brightness and color controls but no power
//! toggle until the spec pins that byte down.

use super::types::{
    name_has_prefix, Characteristic, CharacteristicProperty, Command, DeviceSpec, Entity, Service,
    SpecCommand, SpecCommandParameter, TemplateElement, ValueType,
};
use crate::codec::types::{
    requires_ordered_writes, unsupported_single_write_transform, unsupported_write_kind,
};
use crate::protocol::{
    android_tv, bgh, http, kasa, limitlessled, mqtt, philips_air, plain_lan, popled, popled_udp,
    rabbit_air, soap, tradfri, tuya_control, websocket, yeelight,
};
use std::borrow::Cow;
use std::collections::HashMap;

/// Whether the characteristic accepts writes in either GATT mode.
///
/// Every resolved action ends as a write, so a command declared on a
/// characteristic without write permission would resolve into a control that
/// fails at the BLE layer on every tap. No bundled spec does this — the gate
/// is for remote spec packs, which are refreshable input.
fn is_writable(characteristic: &Characteristic) -> bool {
    characteristic
        .properties
        .contains(&CharacteristicProperty::Write)
        || characteristic
            .properties
            .contains(&CharacteristicProperty::WriteWithoutResponse)
}

/// One resolved control action: the command to send for a role, and which
/// parameters the UI supplies when sending it.
#[derive(Debug)]
pub struct ResolvedAction<'a> {
    /// Canonical role name: `turn_on` | `turn_off` | `press` |
    /// `set_brightness` | `set_color` | `set_value`.
    pub role: &'static str,
    pub service: &'a Service,
    pub characteristic: &'a Characteristic,
    /// The command this role sends, or `None` for a `set_value` action that
    /// writes the encoded value straight to [`Self::characteristic`] — see
    /// [`resolve_set_value`] for when that is allowed.
    pub command_name: Option<&'a str>,
    /// Template parameters the UI owns, in template order — the subset of the
    /// role's vocabulary this command actually references. Empty for fixed
    /// commands. Everything else in the template is spec-defaulted.
    pub user_params: Vec<&'a str>,
    /// Declared bounds of the role's primary numeric parameter (brightness),
    /// so a slider can match the device's real range instead of assuming
    /// 0..255. `None` for roles without one.
    pub min: Option<i64>,
    pub max: Option<i64>,
    /// Parameter values the spec binds the role to, sent with every press:
    /// the mapping form `{command, values}` of an entity's `commands:`.
    /// Empty for a plain binding.
    pub fixed_values: Vec<(String, f64)>,
    /// Whether the value goes out inside the characteristic's CURRENT frame,
    /// so it has to be read first; see [`qualify_read_back`].
    pub needs_current: bool,
}

/// How a role finds and qualifies its command — the one role vocabulary,
/// consumed by BOTH resolvers. The BLE path uses every field; the network
/// path (binding-only by design) reads `aliases` and `takes_value` and
/// ignores the rest. One table serving both is the point: two tables that
/// disagreed about what `switch` offers would give one device different
/// controls depending on how it happened to connect.
struct RoleSpec {
    role: &'static str,
    /// Keys in the entity's `commands:` map that bind this role. Multiple
    /// because specs vary: govee-h6001 writes `power_on:` where most write
    /// `turn_on:`.
    aliases: &'static [&'static str],
    /// Command names tried, in order, when the entity declares no binding.
    fallback_exact: &'static [&'static str],
    /// Name suffixes tried after the exact names — SwitchBot prefixes its
    /// commands (`bot_turn_on`).
    fallback_suffixes: &'static [&'static str],
    /// Template parameters the UI can fill for this role.
    user_params: &'static [&'static str],
    /// Parameters that must appear in the template for the command to serve
    /// the role at all: a `set_color` that never takes red/green/blue would
    /// render a color picker that changes nothing.
    required_user_params: &'static [&'static str],
    /// Whether the control supplies a value. On the network side a valued
    /// role needs exactly one blank in the command and a fixed one needs
    /// none; on the BLE side a valued role with an empty `user_params`
    /// vocabulary resolves structurally — the bound command's single
    /// un-defaulted parameter is the value slot, however the spec named it.
    takes_value: bool,
}

impl RoleSpec {
    /// Roles whose whole point is user input can't be served by a fixed
    /// byte sequence.
    fn needs_user_input(&self) -> bool {
        !self.required_user_params.is_empty()
    }
}

const TURN_ON: RoleSpec = RoleSpec {
    role: "turn_on",
    aliases: &["turn_on", "power_on"],
    fallback_exact: &["turn_on", "power_on", "screen_on"],
    fallback_suffixes: &["_turn_on", "_power_on"],
    user_params: &[],
    required_user_params: &[],
    takes_value: false,
};

const TURN_OFF: RoleSpec = RoleSpec {
    role: "turn_off",
    aliases: &["turn_off", "power_off"],
    fallback_exact: &["turn_off", "power_off", "screen_off"],
    fallback_suffixes: &["_turn_off", "_power_off"],
    user_params: &[],
    required_user_params: &[],
    takes_value: false,
};

/// The one role that FLIPS state instead of setting it (spec-evolution P13):
/// a TV whose only power channel is the remote's one power key. Binding-only
/// on purpose — no `fallback_exact`/`fallback_suffixes` — because a toggle
/// sent blind turns a sleeping device on, so it must never be inferred from
/// a command's name the way on/off safely are; a spec opts in by writing
/// `toggle:` in an entity's role map, nothing else resolves it. Callers gate
/// the send on a state read (see the group toggle policy on the Dart side).
const TOGGLE: RoleSpec = RoleSpec {
    role: "toggle",
    aliases: &["toggle", "power_toggle"],
    fallback_exact: &[],
    fallback_suffixes: &[],
    user_params: &[],
    required_user_params: &[],
    takes_value: false,
};

const PRESS: RoleSpec = RoleSpec {
    role: "press",
    aliases: &["press"],
    fallback_exact: &["press"],
    fallback_suffixes: &["_press"],
    user_params: &[],
    required_user_params: &[],
    takes_value: false,
};

const SET_BRIGHTNESS: RoleSpec = RoleSpec {
    role: "set_brightness",
    aliases: &["set_brightness"],
    fallback_exact: &["set_brightness"],
    fallback_suffixes: &[],
    // `level` is sp107e/sp110e's name for the same knob.
    user_params: &["brightness", "level"],
    required_user_params: &[],
    takes_value: true,
};

const SET_COLOR: RoleSpec = RoleSpec {
    role: "set_color",
    aliases: &["set_color"],
    fallback_exact: &["set_color", "set_rgb_color", "set_color_xy"],
    fallback_suffixes: &[],
    // Ember's `set_led_color` packs brightness into the same write, so the
    // color role may carry the brightness value along.
    user_params: &["red", "green", "blue", "brightness"],
    required_user_params: &["red", "green", "blue"],
    takes_value: true,
};

/// How a light that thinks in hues spells a colour, where most take three
/// channels. Hue and saturation must both be there; `value` is how bright.
const HUE_PARAMS: &[&str] = &["hue", "saturation", "value"];

/// And how one that thinks in CIE 1931 chromaticity does. Both must be there.
/// Neither says how bright, so brightness stays a command of its own.
const XY_PARAMS: &[&str] = &["x", "y"];

/// A role a spec must OPT INTO by binding it in an entity's `commands:` map —
/// no name inference. Every role below is this shape: they were added after
/// the fallback lists' lesson was learned (a guessed command on a garage
/// door or a text field is worse than a missing control), and the specs that
/// want them carry explicit bindings.
const fn bound_role(
    role: &'static str,
    aliases: &'static [&'static str],
    takes_value: bool,
) -> RoleSpec {
    RoleSpec {
        role,
        aliases,
        fallback_exact: &[],
        fallback_suffixes: &[],
        user_params: &[],
        required_user_params: &[],
        takes_value,
    }
}

/// A light's effect/animation picker — valued, the effect id.
const SET_EFFECT: RoleSpec = bound_role("set_effect", &["set_effect"], true);

/// A white light's colour temperature — valued, in whatever unit the bound
/// command's parameter declares (Kelvin for the Yeelight, mireds elsewhere).
///
/// The role name was already in use on both sides and resolved on neither: the
/// LIFX handler synthesises an action called `set_color_temperature` from the
/// entity's `features`, and the network light card looks that name up — so
/// LIFX got a white slider and every spec that BOUND the role got nothing,
/// because the shared table had no row for it. Same name, two answers.
const SET_COLOR_TEMPERATURE: RoleSpec =
    bound_role("set_color_temperature", &["set_color_temperature"], true);

/// A climate machine's mode pickers — valued, the mode id.
///
/// Bound-only, like every role added after the fallback lists' lesson: guessing
/// which command sets an air conditioner's mode from its name is the kind of
/// inference that turns the heat on.
const SET_HVAC_MODE: RoleSpec = bound_role("set_hvac_mode", &["set_hvac_mode"], true);
const SET_FAN_MODE: RoleSpec = bound_role("set_fan_mode", &["set_fan_mode"], true);

/// The role a heat-level picker needs, and the one nothing in the catalogue
/// could resolve before a Crock-Pot turned up: its modes are 0/50/51/52,
/// which is a choice from a list and not a number anybody can slide between.
const SELECT_OPTION: RoleSpec = bound_role("select_option", &["select_option", "set_option"], true);

/// Text entry into whatever field the device has focused: one valued send
/// per keystroke (Roku's Lit_ key form), because the wire carries no string
/// type.
const SUBMIT: RoleSpec = bound_role("submit", &["submit", "type"], true);

/// The key that finishes what was typed.
const ENTER: RoleSpec = bound_role("enter", &["enter"], false);

/// A fan's speed as a percentage. `set_value`/`set_speed` are accepted as
/// binding spellings; the emitted role is always `set_percentage`.
const SET_PERCENTAGE: RoleSpec = bound_role(
    "set_percentage",
    &["set_percentage", "set_speed", "set_value"],
    true,
);

/// A fan's oscillation — valued (0/1) because the specs that declare it
/// (Dyson) write it as a parameterized command, not an on/off pair.
const SET_OSCILLATING: RoleSpec = bound_role("set_oscillating", &["set_oscillating"], true);

/// The cover trio plus position. Fixed roles for the motions, a valued one
/// for the setpoint — a garage door is the flagship (ratgdo), which is
/// exactly why nothing here is ever name-inferred.
const OPEN_COVER: RoleSpec = bound_role("open_cover", &["open_cover"], false);
const CLOSE_COVER: RoleSpec = bound_role("close_cover", &["close_cover"], false);
const STOP_COVER: RoleSpec = bound_role("stop_cover", &["stop_cover"], false);
const SET_COVER_POSITION: RoleSpec = bound_role(
    "set_cover_position",
    &["set_cover_position", "set_position"],
    true,
);

/// The number/climate setpoint as a table entry, for the network resolver.
/// (The BLE path short-circuits those platforms into [`resolve_set_value`]
/// before consulting the table — its structural fallbacks predate the table
/// and stay exactly as they were.)
const SET_VALUE: RoleSpec = bound_role(SET_VALUE_ROLE, SETPOINT_ALIASES, true);

/// Roles each platform offers — the single table BOTH resolvers consume.
/// `sensor`/`binary_sensor` are readings and deliberately absent. Order is
/// presentation order for the resolved actions.
const PLATFORM_ROLES: &[(&str, &[&RoleSpec])] = &[
    ("switch", &[&TURN_ON, &TURN_OFF, &TOGGLE, &PRESS]),
    (
        "light",
        &[
            &TURN_ON,
            &TURN_OFF,
            &TOGGLE,
            &SET_BRIGHTNESS,
            &SET_COLOR,
            &SET_COLOR_TEMPERATURE,
            &SET_EFFECT,
        ],
    ),
    // A momentary action: one fixed role, nothing to fill in. The platform a
    // remote key is — Roku's whole control surface is twenty-odd of these.
    ("button", &[&PRESS]),
    ("select", &[&SELECT_OPTION]),
    // `submit` types one keystroke; the optional fixed `press` is the
    // deletion key beside the field — a text entity without it simply
    // cannot delete — and `enter` the key that finishes it.
    ("text", &[&SUBMIT, &PRESS, &ENTER]),
    ("number", &[&SET_VALUE]),
    // A climate entity is a setpoint AND a machine. Both Frigidaire units bind
    // power and two mode pickers beside their temperature, and this row held
    // only the setpoint — so an air conditioner rendered a thermostat dial and
    // no way to turn it on. Power carries its usual name fallbacks (this is the
    // same `turn_on` a switch offers, and it means the same thing); the mode
    // pickers are bound-only, because guessing which command sets a mode from
    // its name is the kind of inference that turns the heat on.
    (
        "climate",
        &[
            &SET_VALUE,
            &TURN_ON,
            &TURN_OFF,
            &TOGGLE,
            &SET_HVAC_MODE,
            &SET_FAN_MODE,
        ],
    ),
    (
        "fan",
        &[
            &TURN_ON,
            &TURN_OFF,
            &TOGGLE,
            &SET_PERCENTAGE,
            &SET_OSCILLATING,
        ],
    ),
    (
        "cover",
        &[&OPEN_COVER, &CLOSE_COVER, &STOP_COVER, &SET_COVER_POSITION],
    ),
];

/// Every role spelling a spec may bind on `platform`, as the resolver matches
/// them.
///
/// The vocabulary, readable from outside. `entities[].commands` is declared in
/// the schema as a bare `{"type": "object"}` — any key at all is legal YAML and
/// legal against the schema — while the resolver here matches a closed set of
/// aliases and passes over everything else in silence. That asymmetry is how
/// ten role names across seven specs came to bind nothing at all with no
/// error anywhere: the spec said `set_rgb`, the table says `set_color`, and
/// the control simply did not appear.
///
/// Exported so `scripts/spec_coverage.sh` can hold the catalogue against the
/// table and list what does not agree.
pub fn known_role_aliases(platform: &str) -> Vec<&'static str> {
    platform_roles(Some(platform))
        .map(|roles| {
            roles
                .iter()
                .flat_map(|r| r.aliases.iter().copied())
                .collect()
        })
        .unwrap_or_default()
}

/// The table row for one platform, or none for a reading platform.
fn platform_roles(platform: Option<&str>) -> Option<&'static [&'static RoleSpec]> {
    let platform = platform?;
    PLATFORM_ROLES
        .iter()
        .find(|(name, _)| *name == platform)
        .map(|(_, roles)| *roles)
}

/// Resolve every control action a spec supports for one entity.
///
/// Every platform in [`PLATFORM_ROLES`] resolves; reading platforms return
/// no actions and keep rendering as they already do. `set_brightness` is
/// special-cased to require a user parameter: a fixed "brightness" command
/// with no input is a button, not a slider, and pretending otherwise puts a
/// dead control on screen.
pub fn resolve_entity_actions<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
) -> Vec<ResolvedAction<'a>> {
    // A read-only handler's device gets no controls, whatever its spec binds.
    // AC Infinity's outlet switches are bound to a real command on a real
    // characteristic; only this keeps them off the screen on principle rather
    // than because of how a template happens to be shaped today.
    if crate::protocol::readonly::is_read_only(spec) {
        return Vec::new();
    }
    // `number` and `climate` resolve a single setpoint action, which is
    // structural rather than vocabulary-based — see `resolve_set_value`.
    if entity.platform.as_deref() == Some("number") {
        return resolve_set_value(spec, entity).into_iter().collect();
    }
    // A climate entity is the setpoint AND the machine around it. This path
    // returned the setpoint alone, so Anova's cooker — `turn_on:
    // start_cooking`, `turn_off: stop_cooking`, bound in so many words —
    // rendered a temperature dial and no way to start cooking. The other
    // roles resolve from EXPLICIT bindings only: on a heater, inferring which
    // command is "on" from its name is the guess this table exists to refuse.
    if entity.platform.as_deref() == Some("climate") {
        let mut actions: Vec<ResolvedAction<'a>> =
            resolve_set_value(spec, entity).into_iter().collect();
        for role in platform_roles(Some("climate")).unwrap_or_default() {
            if role.role == SET_VALUE_ROLE {
                continue;
            }
            let resolved = if role.takes_value && role.user_params.is_empty() {
                resolve_bound_value_role(spec, entity, role)
            } else {
                resolve_bound_role(spec, entity, role)
            };
            actions.extend(resolved);
        }
        return actions;
    }

    let Some(roles) = platform_roles(entity.platform.as_deref()) else {
        return Vec::new();
    };

    let mut actions: Vec<_> = roles
        .iter()
        .filter_map(|role| {
            // A valued role with no parameter vocabulary (select_option,
            // submit, set_percentage, set_cover_position…) resolves
            // structurally: its bound command's single un-defaulted
            // parameter is the value slot, however the spec named it —
            // exactly the setpoint rule, reporting the role's own name.
            if role.takes_value && role.user_params.is_empty() {
                resolve_bound_value_role(spec, entity, role)
            } else {
                resolve_role(spec, entity, role)
            }
        })
        .collect();
    merge_shared_power(
        &mut actions,
        |action| &mut action.role,
        |a, b| {
            std::ptr::eq(a.characteristic, b.characteristic)
                && a.command_name == b.command_name
                && a.fixed_values == b.fixed_values
        },
    );
    actions
}

/// Resolve a binding-only valued role ([`bound_role`] shape) through the
/// setpoint qualification: exactly one un-defaulted parameter, which
/// receives the value.
fn resolve_bound_value_role<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
    role: &RoleSpec,
) -> Option<ResolvedAction<'a>> {
    resolve_bound_value(spec, entity, role.role, role.aliases)?
}

/// Resolve the first of `aliases` the entity binds to a declared command, in
/// the plain form (`select_option: set_mode`) or the mapping form that fixes
/// some of the command's parameters and leaves one for the user
/// (`{command: assign_step_preset, values: {step: 0}}`).
///
/// The outer `None` is "nothing bound"; the inner one is "bound, and this
/// command cannot serve": a caller with fallbacks must not try them then, since
/// they could send a different command than the author bound.
fn resolve_bound_value<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
    role: &'static str,
    aliases: &[&str],
) -> Option<Option<ResolvedAction<'a>>> {
    aliases.iter().find_map(|alias| {
        let (bound, fixed) = match entity.command_for_role(alias) {
            Some(bound) => (bound, Vec::new()),
            None => entity.command_with_values_for_role(alias)?,
        };
        let (service, characteristic, name, command) = find_bound_command(spec, entity, bound)?;
        let action = qualify_valued(role, service, characteristic, name, command, &fixed)
            .or_else(|| qualify_defaulted(role, service, characteristic, name, command, &fixed))
            .or_else(|| {
                (role == SET_VALUE_ROLE
                    && fixed.is_empty()
                    && writes_whole_field(characteristic, command))
                .then(|| direct_write(service, characteristic))?
            })
            .or_else(|| {
                (role == SET_VALUE_ROLE && fixed.is_empty())
                    .then(|| qualify_read_back(entity, service, characteristic, name, command))?
            })
            .or_else(|| {
                (role == SET_EFFECT.role && fixed.is_empty())
                    .then(|| qualify_effect(service, characteristic, name, command))?
            });
        Some(action)
    })
}

/// [`qualify_valued`] for a BOUND command that has a default for everything it
/// takes: an Acaia scale's `set_unit` (`unit`, default grams), an Even G1's
/// `set_brightness` (`level`, default 42, beside an `auto` the binding fixes).
///
/// A default answers what to send when nobody says. Here the entity says: it
/// binds the command as the way its value is set, so the one parameter left
/// is that value. Two left is ambiguous, as it is there.
fn qualify_defaulted<'a>(
    role: &'static str,
    service: &'a Service,
    characteristic: &'a Characteristic,
    name: &'a str,
    command: &'a Command,
    fixed: &[(String, f64)],
) -> Option<ResolvedAction<'a>> {
    if command.advanced
        || unsupported_write_kind(characteristic, command).is_some()
        || (role == SET_VALUE_ROLE && requires_ordered_writes(characteristic, command))
        || !is_writable(characteristic)
    {
        return None;
    }
    let template = command.template.as_ref()?;
    if !all_referenced(template, fixed) {
        return None;
    }
    let params = &command.parameters.as_ref()?.params;
    let mut left: Vec<&str> = Vec::new();
    for element in template {
        let TemplateElement::Param(param) = element else {
            continue;
        };
        let declared = params.get(param.as_str())?;
        let filled = declared.auto.is_some() || declared.source.is_some();
        if !filled && !fixed.iter().any(|(n, _)| n == param) && !left.contains(&param.as_str()) {
            left.push(param);
        }
    }
    let [value_param] = left[..] else {
        return None;
    };
    let declared = params.get(value_param)?;
    declared.default?;
    Some(ResolvedAction {
        role,
        service,
        characteristic,
        command_name: Some(name),
        user_params: vec![value_param],
        min: declared.min,
        max: declared.max,
        fixed_values: fixed.to_vec(),
        needs_current: false,
    })
}

/// An effect that goes out with something else to choose: Happy Lighting's
/// `set_mode` (`mode`, `speed`), an SP6xxE's `mode` and `effect`.
///
/// Two values are ambiguous for a role with one control. An effect has a card
/// that draws a picker and a slider for each of the rest, so all that has to be
/// known is how far each goes: whole numbers, with bounds or a list, as sent.
fn qualify_effect<'a>(
    service: &'a Service,
    characteristic: &'a Characteristic,
    name: &'a str,
    command: &'a Command,
) -> Option<ResolvedAction<'a>> {
    if command.advanced
        || unsupported_write_kind(characteristic, command).is_some()
        || !is_writable(characteristic)
    {
        return None;
    }
    let params = &command.parameters.as_ref()?.params;
    let mut open: Vec<&str> = Vec::new();
    for element in command.template.as_ref()? {
        let TemplateElement::Param(param) = element else {
            continue;
        };
        let declared = params.get(param.as_str())?;
        if !declared.is_user_settable() || open.contains(&param.as_str()) {
            continue;
        }
        let bounded = matches!((declared.min, declared.max), (Some(min), Some(max)) if min < max)
            || declared.allowed.as_ref().is_some_and(|a| !a.is_empty());
        if !bounded
            || declared.value_type.integer_range().is_none()
            || declared.value_type == ValueType::Float32
            || declared.scale.is_some()
            || declared.value_offset.is_some()
        {
            return None;
        }
        open.push(param);
    }
    (open.len() > 1).then_some(ResolvedAction {
        role: SET_EFFECT.role,
        service,
        characteristic,
        command_name: Some(name),
        user_params: open,
        min: None,
        max: None,
        fixed_values: Vec::new(),
        needs_current: false,
    })
}

/// A command that rewrites a characteristic whole to change one field of it:
/// a Sleepbud's `set_volume`, whose frame also carries the sound now playing.
///
/// Every parameter it leaves open has to be a field the characteristic's own
/// `format` reads back at the same place, and one of them the entity's value.
/// Then the frame to write is the frame that is there with that field changed
///, and nothing else in it needs asking for.
fn qualify_read_back<'a>(
    entity: &'a Entity,
    service: &'a Service,
    characteristic: &'a Characteristic,
    name: &'a str,
    command: &'a Command,
) -> Option<ResolvedAction<'a>> {
    if command.advanced
        || unsupported_write_kind(characteristic, command).is_some()
        || requires_ordered_writes(characteristic, command)
        || characteristic.framing.is_some()
        || characteristic.encryption.is_some()
        || characteristic.format_match.is_some()
        || !is_writable(characteristic)
        || !characteristic
            .properties
            .contains(&CharacteristicProperty::Read)
    {
        return None;
    }
    // The value has to be read from where it is written.
    let state = entity.state_characteristic.as_deref()?;
    if !characteristic.uuid.eq_ignore_ascii_case(state) {
        return None;
    }
    let wanted = entity.value_field()?;
    let format = characteristic.format.as_ref()?;
    let params = &command.parameters.as_ref()?.params;
    let mut offset = 0;
    let mut value: Option<(&str, &crate::spec::types::Parameter)> = None;
    for element in command.template.as_ref()? {
        let TemplateElement::Param(param) = element else {
            offset += 1;
            continue;
        };
        let declared = params.get(param.as_str())?;
        let width = declared.value_type.fixed_byte_size()?;
        if declared.is_user_settable() {
            let field = format.iter().find(|f| f.name == *param)?;
            if field.offset != offset
                || field.field_type != declared.value_type
                || field.mask.is_some()
            {
                return None;
            }
            if param == wanted {
                value = Some((param, declared));
            }
        }
        offset += width;
    }
    let (value_param, declared) = value?;
    Some(ResolvedAction {
        role: SET_VALUE_ROLE,
        service,
        characteristic,
        command_name: Some(name),
        user_params: vec![value_param],
        min: declared.min,
        max: declared.max,
        fixed_values: Vec::new(),
        needs_current: true,
    })
}

/// Whether a command writes the characteristic's one field a byte at a time:
/// an Ember mug's `[{temp_low}, {temp_high}]` on a characteristic whose
/// `format` is a single uint16.
///
/// Which byte is which is prose in the command, and stated in the format: the
/// value is written the way it is read.
fn writes_whole_field(characteristic: &Characteristic, command: &Command) -> bool {
    let (Some([field]), Some(template), Some(params)) = (
        characteristic.format.as_deref(),
        command.template.as_deref(),
        command.parameters.as_ref(),
    ) else {
        return false;
    };
    let mut seen: Vec<&str> = Vec::new();
    let bytes = template.iter().all(|element| {
        let TemplateElement::Param(name) = element else {
            return false;
        };
        let blank = params
            .params
            .get(name.as_str())
            .is_some_and(|p| p.value_type == ValueType::Uint8 && p.is_user_settable());
        let first = !seen.contains(&name.as_str());
        seen.push(name);
        blank && first
    });
    !command.advanced
        && bytes
        && template.len() > 1
        && field.field_type.fixed_byte_size() == Some(template.len())
}

/// Command names a setpoint entity's `commands:` map may bind, and the
/// conventional names tried when it binds nothing.
const SET_VALUE_ALIASES: &[&str] = &["set_value", "set_temperature", "set_target"];
const SET_VALUE_FALLBACKS: &[&str] = &[
    "set_value",
    "set_target_temp",
    "set_temperature",
    "set_level",
];

/// Resolve the one action a `number`/`climate` entity supports: writing a
/// value the user chose.
///
/// Two shapes qualify, in order:
///
/// 1. **A command taking exactly one value.** The entity binds a command (or
///    one of the conventional names resolves) whose template references
///    exactly one parameter the spec does not default. That parameter carries
///    the setpoint; everything else is protocol filler the encoder fills in.
///    A command needing *two* un-defaulted parameters does not qualify,
///    unless they are the bytes of the characteristic's one field — see
///    [`writes_whole_field`].
///
/// 2. **A direct write.** No command qualifies, but the entity explicitly
///    declares a `command_characteristic` that is writable and carries a
///    `format:` of exactly one field. The explicit declaration is the gate:
///    it is the spec author saying "this entity's writes go here", and with a
///    single field the byte layout is unambiguous. Gerbing's heat channels
///    are this shape — one `uint8` percentage, written and read through the
///    same characteristic.
fn resolve_set_value<'a>(spec: &'a DeviceSpec, entity: &'a Entity) -> Option<ResolvedAction<'a>> {
    // An explicit binding that names a real command settles it, exactly as in
    // `resolve_role`: falling past it could send a different command than the
    // author bound.
    if let Some(bound) = resolve_bound_value(spec, entity, SET_VALUE_ROLE, SET_VALUE_ALIASES) {
        return bound;
    }

    for fallback in SET_VALUE_FALLBACKS {
        if let Some((service, characteristic, name, command)) =
            find_command(spec, entity, |n| n == *fallback)
        {
            if let Some(action) =
                qualify_valued(SET_VALUE_ROLE, service, characteristic, name, command, &[])
            {
                return Some(action);
            }
        }
    }

    resolve_direct_write(spec, entity)
}

/// Qualify a command for a valued role: it must reference exactly one
/// un-defaulted parameter, which then receives the value. `set_value` is the
/// original tenant; every [`bound_role`]-shaped valued role shares the rule.
fn qualify_valued<'a>(
    role: &'static str,
    service: &'a Service,
    characteristic: &'a Characteristic,
    name: &'a str,
    command: &'a Command,
    fixed: &[(String, f64)],
) -> Option<ResolvedAction<'a>> {
    // An `advanced` command is one its spec says to confirm before each send
    // (`advanced_reason`). An entity control sends on a tap with no such
    // step, so the command stays where that confirmation is: the typed
    // command path.
    if command.advanced {
        return None;
    }
    // The encoder's own predicate, not a copy of it: a hand-rolled triple
    // here missed `unsupported_parameter_kind`, so the BIO-key lock's Unlock
    // (a `bytes` credential parameter the f64 FFI cannot carry) resolved into
    // a card whose every press the encoder refused, while the command browser
    // marked the same command unencodable. A setpoint goes out through
    // `encode_entity_value`, which is one write; a pick goes out as however
    // many the command takes.
    if unsupported_write_kind(characteristic, command).is_some()
        || (role == SET_VALUE_ROLE && requires_ordered_writes(characteristic, command))
        || !is_writable(characteristic)
    {
        return None;
    }
    // A fixed byte sequence cannot carry a value the user picked.
    let template = command.template.as_ref()?;
    if !all_referenced(template, fixed) {
        return None;
    }

    let mut value_param: Option<&str> = None;
    for element in template {
        let TemplateElement::Param(param_name) = element else {
            continue;
        };
        if fixed.iter().any(|(name, _)| name == param_name) {
            continue;
        }
        let declared = command
            .parameters
            .as_ref()
            .and_then(|set| set.params.get(param_name.as_str()));
        // Anything the spec fills is not a blank the user must own: the
        // encoder computes an `auto`, substitutes a `default`, and fetches a
        // `source`. One predicate for all three, shared with the raw command
        // surface, so the two cannot answer differently again.
        if declared.is_some_and(|p| !p.is_user_settable()) {
            continue;
        }
        match value_param {
            // A second un-defaulted parameter makes the mapping ambiguous.
            Some(first) if first != param_name => return None,
            Some(_) => {}
            None => value_param = Some(param_name),
        }
    }
    let value_param = value_param?;

    let declared = command
        .parameters
        .as_ref()
        .and_then(|set| set.params.get(value_param));
    Some(ResolvedAction {
        role,
        service,
        characteristic,
        command_name: Some(name),
        user_params: vec![value_param],
        min: declared.and_then(|p| p.min),
        max: declared.and_then(|p| p.max),
        fixed_values: fixed.to_vec(),
        needs_current: false,
    })
}

/// Whether the template uses every parameter a binding fixes. A value for one
/// it does not would be dropped by the encoder, and the press would send
/// something other than what the binding says.
fn all_referenced(template: &[TemplateElement], fixed: &[(String, f64)]) -> bool {
    fixed.iter().all(|(name, _)| {
        template
            .iter()
            .any(|e| matches!(e, TemplateElement::Param(p) if p == name))
    })
}

/// Resolve the direct-write shape described in [`resolve_set_value`].
fn resolve_direct_write<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
) -> Option<ResolvedAction<'a>> {
    let uuid = entity.command_characteristic.as_deref()?;
    let (service, characteristic) =
        spec.find_characteristic_where(uuid, |c| c.format.as_ref().is_some_and(|f| f.len() == 1))?;
    direct_write(service, characteristic)
}

/// The value as the whole of a one-field characteristic.
fn direct_write<'a>(
    service: &'a Service,
    characteristic: &'a Characteristic,
) -> Option<ResolvedAction<'a>> {
    // Same gate as the command path: a raw value written to a characteristic
    // that encrypts or frames its payloads lands as the wrong bytes, and one
    // whose framing needs several ordered writes cannot take a single one.
    if unsupported_single_write_transform(characteristic).is_some() || !is_writable(characteristic)
    {
        return None;
    }
    let field = characteristic.format.as_ref()?;
    // Exactly one field: with two, which one the value belongs to is a guess.
    let [field] = field.as_slice() else {
        return None;
    };
    // The value alone must be the characteristic's whole frame: a field
    // somewhere inside another, or one bit of it, is not a value the device
    // accepts on its own.
    if field.offset != 0
        || field.mask.is_some()
        || characteristic.format_match.is_some()
        || field
            .field_type
            .fixed_byte_size()
            .is_some_and(|width| field.length != width)
    {
        return None;
    }
    // The value has to be a number of known width. For an integer type the
    // width's range is a real bound — a uint8 holds 0..=255 and nothing else.
    // A float32's `integer_range` is not: ±2^53 is the parser's cap on the
    // schema's integer `min`/`max`, and advertised as a setpoint range it put
    // a slider across ±9007199254740992 on screen. A float states no bound of
    // its own; the entity's declarations are the only honest ones.
    let (min, max) = match field.field_type {
        ValueType::Float32 => (None, None),
        ref integer => {
            let (type_min, type_max) = integer.integer_range()?;
            (Some(type_min), Some(type_max))
        }
    };

    Some(ResolvedAction {
        role: SET_VALUE_ROLE,
        service,
        characteristic,
        command_name: None,
        user_params: Vec::new(),
        min,
        max,
        fixed_values: Vec::new(),
        needs_current: false,
    })
}

const SET_VALUE_ROLE: &str = "set_value";

/// The linear map between raw wire values and the decoded values a user sees:
/// `value = raw * scale + value_offset`.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ValueTransform {
    pub scale: f64,
    pub value_offset: f64,
}

impl ValueTransform {
    pub const IDENTITY: Self = Self {
        scale: 1.0,
        value_offset: 0.0,
    };

    /// Raw → decoded.
    pub fn decode(&self, raw: f64) -> f64 {
        // Delegated, not restated: a fourth copy of the formula is how the
        // readers drifted before `codec::number` existed.
        crate::codec::number::apply_transform(raw, Some(self.scale), Some(self.value_offset))
    }

    /// Decoded → raw, rounded to the nearest whole wire value. `None` when
    /// `scale` is zero: that map is not invertible, and quietly substituting
    /// 1.0 would write a number the user never asked for.
    pub fn encode(&self, value: f64) -> Option<f64> {
        crate::codec::number::invert_transform(value, Some(self.scale), Some(self.value_offset))
    }

    /// Decoded → raw for a value written as `value_type`: [`Self::encode`]
    /// for an integer type, and the same inversion UNROUNDED for a float32,
    /// which carries its own fraction. Rounding there sent a 0.3 setpoint as
    /// 0.0 while the typed-command path sent the same command's 0.3 intact.
    pub fn encode_for(&self, value: f64, value_type: &ValueType) -> Option<f64> {
        match value_type {
            ValueType::Float32 => crate::codec::number::invert_transform_unrounded(
                value,
                Some(self.scale),
                Some(self.value_offset),
            ),
            _ => self.encode(value),
        }
    }
}

/// Resolve the raw↔decoded transform for a setpoint action.
///
/// Most specific wins, because each source describes a narrower thing than
/// the last:
/// 1. the command parameter's own number semantics — it describes this exact
///    write;
/// 2. the entity's `state_mapping.scale` — the entity layer's statement about
///    its own value (Ember declares `scale: 0.01` here);
/// 3. the bound state field's `scale`/`value_offset` — how the device encodes
///    the quantity generally (Gerbing's `raw * 0.5 + 85`);
/// 4. identity.
pub fn setpoint_transform(
    spec: &DeviceSpec,
    entity: &Entity,
    action: &ResolvedAction<'_>,
) -> ValueTransform {
    if let (Some(command_name), Some(param_name)) =
        (action.command_name, action.user_params.first())
    {
        let param = action
            .characteristic
            .commands
            .as_ref()
            .and_then(|cmds| cmds.get(command_name))
            .and_then(|cmd| cmd.parameters.as_ref())
            .and_then(|set| set.params.get(*param_name));
        if let Some(param) = param.filter(|p| p.has_number_semantics()) {
            return ValueTransform {
                scale: param.scale.unwrap_or(1.0),
                value_offset: param.value_offset.unwrap_or(0.0),
            };
        }
    }

    if let Some(scale) = entity.value_scale() {
        return ValueTransform {
            scale,
            value_offset: 0.0,
        };
    }

    // The field the value is written to — for a direct write that is the
    // action's own single field, otherwise the entity's state field.
    let field = if action.command_name.is_none() {
        action
            .characteristic
            .format
            .as_ref()
            .and_then(|fields| fields.first())
    } else {
        entity
            .state_characteristic
            .as_deref()
            .and_then(|uuid| spec.find_decodable_characteristic(uuid))
            .and_then(|(_, c)| c.format.as_ref())
            .and_then(|fields| {
                let wanted = entity.value_field();
                match wanted {
                    Some(name) => fields.iter().find(|f| f.name == name),
                    None => fields.first(),
                }
            })
    };

    field.map_or(ValueTransform::IDENTITY, |f| ValueTransform {
        scale: f.scale.unwrap_or(1.0),
        value_offset: f.value_offset.unwrap_or(0.0),
    })
}

/// The wire type a setpoint action's value is encoded as: the bound
/// parameter's declared type, or the single format field's for a direct
/// write.
pub fn setpoint_value_type(action: &ResolvedAction<'_>) -> Option<ValueType> {
    match (action.command_name, action.user_params.first()) {
        (Some(command_name), Some(param_name)) => action
            .characteristic
            .commands
            .as_ref()
            .and_then(|cmds| cmds.get(command_name))
            .and_then(|cmd| cmd.parameters.as_ref())
            .and_then(|set| set.params.get(*param_name))
            .map(|p| p.carried_type()),
        _ => action
            .characteristic
            .format
            .as_ref()
            .and_then(|fields| fields.first())
            .map(|f| f.field_type.clone()),
    }
}

fn resolve_role<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
    role: &RoleSpec,
) -> Option<ResolvedAction<'a>> {
    // An explicit binding that names a real command settles the question:
    // qualify that command or resolve nothing. Falling back past it could
    // pick a *different* command than the one the spec author bound, and a
    // wrong write is worse than a missing control. A binding that names no
    // declared command (ember's switch carries prose here) proves nothing,
    // so the conventional-name search still runs.
    for alias in role.aliases {
        let Some(bound_name) = entity.command_for_role(alias) else {
            continue;
        };
        if let Some((service, characteristic, name, command)) =
            find_bound_command(spec, entity, bound_name)
        {
            return qualify(role, service, characteristic, name, command, &[]);
        }
    }
    // The mapping form settles it the same way, with the values it binds.
    for alias in role.aliases {
        let Some((bound_name, values)) = entity.command_with_values_for_role(alias) else {
            continue;
        };
        if let Some((service, characteristic, name, command)) =
            find_bound_command(spec, entity, bound_name)
        {
            return qualify(role, service, characteristic, name, command, &values);
        }
    }

    for exact in role.fallback_exact {
        if let Some(found) = find_command(spec, entity, |n| n == *exact) {
            let (service, characteristic, name, command) = found;
            if let Some(action) = qualify(role, service, characteristic, name, command, &[]) {
                return Some(action);
            }
        }
    }
    for suffix in role.fallback_suffixes {
        if let Some(found) = find_command(spec, entity, |n| n.ends_with(suffix)) {
            let (service, characteristic, name, command) = found;
            if let Some(action) = qualify(role, service, characteristic, name, command, &[]) {
                return Some(action);
            }
        }
    }
    None
}

/// The role a reading's request travels under. Not in [`PLATFORM_ROLES`]: it
/// is not a control, and nothing may offer it as one.
pub const POLL_ROLE: &str = "poll";

const POLL: RoleSpec = bound_role(POLL_ROLE, &["poll"], false);

/// The request a request/response device needs before it reports a reading.
///
/// Two spellings in the catalogue say the same thing: `commands: {poll:
/// read_x}` on a sensor (Anova, the InMotion legacy wheels, Blue Connect) and
/// a BLE entity's `state_command: read_x` (Gocycle). Either names a command
/// whose reply arrives on the entity's `state_characteristic`. Neither was
/// read on this path, so those tiles subscribed, heard nothing and stayed
/// blank: the device was never asked.
///
/// Resolves only what is safe to send unattended and repeatedly, which is
/// stricter than a control a person presses:
///
/// - the entity must NAME the command; nothing is inferred from a name;
/// - the command must be a FIXED byte sequence. A template is refused even
///   when every parameter has a default, because an `auto` counter or a
///   `source` credential is exactly the frame that needs a handler;
/// - it must pass the encoder's own gate (encryption, framing, encoding), on
///   a writable characteristic;
/// - it must not be flagged `advanced`;
/// - the spec must not be under a read-only handler, whose own module is the
///   only thing that writes to its device.
pub fn resolve_state_poll<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
) -> Option<ResolvedAction<'a>> {
    if crate::protocol::readonly::is_read_only(spec) {
        return None;
    }
    let bound = entity
        .command_for_role("poll")
        .or(entity.state_command.as_deref())?;
    let (service, characteristic, name, command) = find_bound_command(spec, entity, bound)?;
    if command.value.is_none() && command.payload_bytes().is_none() {
        return None;
    }
    // The poll loop sends one write per request.
    if requires_ordered_writes(characteristic, command) {
        return None;
    }
    // `qualify` refuses an `advanced` command too.
    qualify(&POLL, service, characteristic, name, command, &[])
}

/// [`resolve_role`] without its name inference: the role resolves when the
/// entity binds it to a declared command, and not otherwise.
fn resolve_bound_role<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
    role: &RoleSpec,
) -> Option<ResolvedAction<'a>> {
    for alias in role.aliases {
        if let Some(bound_name) = entity.command_for_role(alias) {
            if let Some((service, characteristic, name, command)) =
                find_bound_command(spec, entity, bound_name)
            {
                return qualify(role, service, characteristic, name, command, &[]);
            }
        }
        if let Some((bound_name, values)) = entity.command_with_values_for_role(alias) {
            if let Some((service, characteristic, name, command)) =
                find_bound_command(spec, entity, bound_name)
            {
                return qualify(role, service, characteristic, name, command, &values);
            }
        }
    }
    None
}

/// First command matching `pred`, searching the entity's declared
/// `command_characteristic` when it has one and the whole spec otherwise, in
/// declaration order.
fn find_command<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
    pred: impl Fn(&str) -> bool,
) -> Option<(&'a Service, &'a Characteristic, &'a str, &'a Command)> {
    let restrict = entity.command_characteristic.as_deref();
    for service in &spec.services {
        for characteristic in &service.characteristics {
            if let Some(uuid) = restrict {
                if !characteristic.uuid.eq_ignore_ascii_case(uuid) {
                    continue;
                }
            }
            let Some(commands) = &characteristic.commands else {
                continue;
            };
            for (name, command) in commands {
                if pred(name) {
                    return Some((service, characteristic, name, command));
                }
            }
        }
    }
    None
}

/// A command the entity names by binding. Its `command_characteristic` is
/// looked in first, not only: an Ooler bed's is its setpoint, and the `turn_on`
/// it binds is on the power characteristic beside it. Past that one, the same
/// service answers, then the whole spec, and only when the name is on a single
/// characteristic there: picking among several is a guess about a write.
fn find_bound_command<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
    bound: &str,
) -> Option<(&'a Service, &'a Characteristic, &'a str, &'a Command)> {
    if let Some(found) = find_command(spec, entity, |n| n == bound) {
        return Some(found);
    }
    let uuid = entity.command_characteristic.as_deref()?;
    let declaring: Vec<_> = spec
        .services
        .iter()
        .flat_map(|s| s.characteristics.iter().map(move |c| (s, c)))
        .filter_map(|(s, c)| {
            let (name, command) = c.commands.as_ref()?.get_key_value(bound)?;
            Some((s, c, name.as_str(), command))
        })
        .collect();
    let beside: Vec<_> = declaring
        .iter()
        .filter(|(s, ..)| {
            s.characteristics
                .iter()
                .any(|c| c.uuid.eq_ignore_ascii_case(uuid))
        })
        .collect();
    match (beside.as_slice(), declaring.as_slice()) {
        ([only], _) => Some(**only),
        ([], [only]) => Some(*only),
        _ => None,
    }
}

/// Decide whether `command` can actually serve `role`, and with which UI
/// parameters.
fn qualify<'a>(
    role: &RoleSpec,
    service: &'a Service,
    characteristic: &'a Characteristic,
    name: &'a str,
    command: &'a Command,
    fixed: &[(String, f64)],
) -> Option<ResolvedAction<'a>> {
    // An `advanced` command must be confirmed before each send, which an
    // entity control (a one-tap switch or button) does not do: it stays on
    // the typed command path, which shows its `advanced_reason` first.
    if command.advanced {
        return None;
    }
    // JSON/protobuf/TLV commands can't be encoded at all yet, and neither can
    // any command on a characteristic whose bytes must be transformed on the
    // way out, a template naming a `bytes`/`string` parameter the f64 FFI
    // cannot carry, or a characteristic that takes no writes at all. One
    // predicate with the encoder and `CommandDto`, so the card and the
    // command browser cannot disagree about the same command.
    if unsupported_write_kind(characteristic, command).is_some() || !is_writable(characteristic) {
        return None;
    }

    // Fixed byte sequences (either envelope) take no input, so values bound
    // to one name parameters it does not have.
    if command.value.is_some() || command.payload_bytes().is_some() {
        if !fixed.is_empty() || role.needs_user_input() || role.role == SET_BRIGHTNESS.role {
            return None;
        }
        return Some(ResolvedAction {
            role: role.role,
            service,
            characteristic,
            command_name: Some(name),
            user_params: Vec::new(),
            min: None,
            max: None,
            fixed_values: Vec::new(),
            needs_current: false,
        });
    }

    let template = command.template.as_ref()?;

    if !all_referenced(template, fixed) {
        return None;
    }

    // Every referenced parameter must be either UI-owned, bound by the
    // entity, or spec-defaulted; one un-defaulted protocol byte disqualifies
    // the command for automatic sending.
    let mut user_params: Vec<&str> = Vec::new();
    let takes = |wanted: &str| {
        template
            .iter()
            .any(|e| matches!(e, TemplateElement::Param(name) if name == wanted))
    };
    // The colour's other spellings, each whole or not at all.
    let spelled: &[&str] = if role.role != SET_COLOR.role {
        &[]
    } else if takes("hue") && takes("saturation") {
        HUE_PARAMS
    } else if XY_PARAMS.iter().all(|p| takes(p)) {
        XY_PARAMS
    } else {
        &[]
    };
    for element in template {
        let TemplateElement::Param(param_name) = element else {
            continue;
        };
        if user_params.contains(&param_name.as_str()) {
            continue;
        }
        if fixed.iter().any(|(name, _)| name == param_name) {
            continue;
        }
        if role.user_params.contains(&param_name.as_str()) || spelled.contains(&param_name.as_str())
        {
            user_params.push(param_name);
            continue;
        }
        // Spec-supplied one way or another: a stated `default`, a value the
        // encoder computes (`auto`), or one the client fetches (`source`).
        let supplied = command
            .parameters
            .as_ref()
            .and_then(|set| set.params.get(param_name.as_str()))
            .is_some_and(|p| !p.is_user_settable());
        // What a button that asks first leaves open is part of its question.
        let asked = role.role == PRESS.role && command.ask_first.is_some();
        if !supplied && !asked {
            return None;
        }
    }

    for required in role.required_user_params {
        if spelled.is_empty() && !user_params.contains(required) {
            return None;
        }
    }
    // A brightness command that takes no brightness input is a button
    // pretending to be a slider.
    if role.role == SET_BRIGHTNESS.role && user_params.is_empty() {
        return None;
    }

    // Slider bounds come from the primary numeric parameter's declaration,
    // falling back to its type's own range.
    let (min, max) = if role.role == SET_BRIGHTNESS.role {
        let primary = command
            .parameters
            .as_ref()
            .and_then(|set| set.params.get(user_params[0]));
        match primary {
            Some(p) => {
                let type_range = p.value_type.integer_range();
                (
                    p.min.or(type_range.map(|(lo, _)| lo)),
                    p.max.or(type_range.map(|(_, hi)| hi)),
                )
            }
            None => (None, None),
        }
    } else {
        (None, None)
    };

    Some(ResolvedAction {
        role: role.role,
        service,
        characteristic,
        command_name: Some(name),
        user_params,
        min,
        max,
        fixed_values: fixed.to_vec(),
        needs_current: false,
    })
}

// ── The same job for a device with no GATT ──────────────────────────────────
//
// A Wemo plug has no characteristic to bind to, so its entities bind an
// endpoint and a command name, and the roles resolve against the spec's
// top-level `commands` instead of a characteristic's. Everything above this
// line — which role a platform offers, what makes a command sendable, that a
// valued control needs exactly one blank to fill — is the same on both sides,
// and is deliberately spelled the same way here so the two cannot drift into
// different ideas of what `turn_on` means.

/// One resolved control action on a network device.
///
/// The network sibling of [`ResolvedAction`], and a separate type on purpose:
/// that one borrows the service and characteristic a caller needs to talk to
/// the radio, and there is no honest value to put in either field here.
#[derive(Debug)]
pub struct NetworkAction<'a> {
    /// Canonical role name, from the same vocabulary the BLE path uses.
    pub role: &'static str,
    pub command_name: &'a str,
    pub command: &'a SpecCommand,
    /// The transport this action was ADMITTED on — [`effective_transport`],
    /// already resolved, not `command.transport` raw.
    ///
    /// Carried rather than re-derived because the two answers differ whenever a
    /// spec states its transport once on the device and omits it on every
    /// command, which is exactly how both WebSocket TV specs are written. The
    /// DTO builders used to recompute it from `command.transport` alone and
    /// fell through to SOAP, so seventy commands across those two sets were
    /// labelled `soap`, routed to the SOAP sender, and blocked the whole screen
    /// on fetching a UPnP description neither TV serves. Admission and dispatch
    /// now read the same string by construction; they cannot disagree.
    pub transport: &'a str,
    /// The one value this control supplies, when it has one. Empty for a
    /// fixed action like `turn_off`.
    pub user_params: Vec<&'a str>,
    /// Parameters the command defaults but whose real value the client should
    /// read from the device first, as (parameter, `source`).
    ///
    /// Surfaced rather than left inside the command because it changes what a
    /// caller must DO: send this action without reading these back and the
    /// write silently overwrites settings the user never touched.
    pub read_back: Vec<(&'a str, &'a str)>,
    /// Values sent with every press: the mapping form `{command, values}` of
    /// an entity's binding, and the white emitters a colour leaves dark.
    pub fixed_values: Vec<(String, String)>,
    pub min: Option<f64>,
    pub max: Option<f64>,
    /// Display unit of the primary value, in the same decoded scale as the
    /// bounds. A colour temperature is not necessarily Kelvin.
    pub unit: Option<String>,
    /// What to ask a person before every send, and the values that makes it
    /// necessary for (none listed: all of them). Set where a tap could light
    /// a fire or start something heating; a caller that cannot ask must not
    /// send.
    pub confirm: Option<(&'static str, Vec<String>)>,
}

/// The setpoint role's aliases, shared by every platform that has one so a
/// `number` and a `climate` cannot drift into different vocabularies.
const SETPOINT_ALIASES: &[&str] = &["set_value", "set_temperature", "set_target"];

/// Resolve every control action a spec supports for one network entity.
///
/// Returns nothing for an entity that binds no `state_command` — that is a
/// BLE entity, or an entity that reaches nothing at all, and either way this
/// is not its path.
///
/// A `toggle` is withheld from an entity with no state binding, which is the
/// same rule [`is_assumed_state_control`] applies when deciding whether such
/// an entity belongs on the surface at all. Admission and resolution have to
/// agree: a spec writing `{turn_on: a, toggle: b}` with no `state_command`
/// is admitted on `turn_on` alone, and without this filter it then listed
/// the toggle too — a control the client must refuse to operate, because the
/// toggle contract is "read the state, send the opposite" and there is no
/// state to read. A dead button on screen is exactly what the assumed-state
/// carve-out was narrowed to avoid.
///
/// `set_cover_position` — the other role admission holds back — is NOT
/// filtered here, and the difference is whether the control can be sent at
/// all without a reading. A position slider missing its thumb is still
/// operable: the user picks an absolute value and it goes out. A toggle with
/// no reading has nothing to send, because what it sends is defined as the
/// opposite of a state nobody has.
pub fn resolve_network_actions<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
) -> Vec<NetworkAction<'a>> {
    if crate::protocol::readonly::is_read_only(spec) || !on_network_surface(spec, entity) {
        return Vec::new();
    }
    let Some(roles) = platform_roles(entity.platform.as_deref()) else {
        return Vec::new();
    };

    let mut actions = resolve_network_roles(spec, roles, entity);
    if !has_state_binding(spec, entity) {
        actions.retain(|action| action.role != TOGGLE.role);
    }
    if let Some(segments) = yeelight_segment_action(spec, entity) {
        actions.push(segments);
    }
    if entity.platform.as_deref() == Some("light") && lights(spec).count() == 1 {
        actions.extend(
            LIGHT_EXTRAS
                .iter()
                .filter_map(|name| unbound_action(spec, name)),
        );
    }
    actions
}

/// Commands that belong on a light's card whether or not its spec binds them,
/// by the names specs give them.
const LIGHT_EXTRAS: &[&str] = &[
    "set_scene",
    "set_speed",
    "set_auto_cycle",
    "set_white_brightness",
    "night_mode",
];

/// Commands a person may want that no entity binds, beside every `press_*`
/// key. A list of what to show and not of what to hide, because spec packs
/// change without the app: an unbound command can as easily reset a device,
/// unpair it or light a grill.
const EXTRAS: &[&str] = &[
    "pause",
    "resume",
    "play",
    "stop",
    "next_track",
    "previous_track",
    "cp_play",
    "cp_pause",
    "cp_stop",
    "set_mute_on",
    "set_mute_off",
    "set_volume",
    "select_preset",
];

/// What a `press_*` command may not mention and still be an ordinary key.
/// Power has a control of its own.
const NOT_A_KEY: &[&str] = &[
    "power", "reset", "restart", "reboot", "factory", "pair", "update", "format", "delete",
    "erase", "unlock", "wifi",
];

fn lights(spec: &DeviceSpec) -> impl Iterator<Item = &Entity> {
    spec.entities
        .iter()
        .filter(|e| e.platform.as_deref() == Some("light"))
}

/// Whether any entity names a command, on whichever model: one it leaves out
/// on this model is not this model's.
fn is_bound(spec: &DeviceSpec, command_name: &str) -> bool {
    spec.entities.iter().any(|entity| {
        entity.commands.keys().any(|role| {
            entity.command_for_role(role) == Some(command_name)
                || entity
                    .command_with_values_for_role(role)
                    .is_some_and(|(name, _)| name == command_name)
        })
    })
}

/// Whether a SOAP command is on a service something else here is sent to, or
/// says where its own is. A Viera's mute is on its media renderer, which has a
/// description of its own that the app does not fetch.
fn service_is_reached(spec: &DeviceSpec, command: &SpecCommand) -> bool {
    effective_transport(spec, command) != soap::TRANSPORT
        || command.path.is_some()
        || spec
            .commands
            .iter()
            .any(|(name, other)| other.service == command.service && is_bound(spec, name))
}

/// A command no entity binds, as an action whose role is `name`: a button, or
/// one value the spec bounds.
fn unbound_action<'a>(spec: &'a DeviceSpec, name: &'static str) -> Option<NetworkAction<'a>> {
    let (command_name, command) = spec.commands.get_key_value(name)?;
    unbound_command_action(spec, name, command_name, command)
}

fn unbound_command_action<'a>(
    spec: &'a DeviceSpec,
    role: &'static str,
    command_name: &'a str,
    command: &'a SpecCommand,
) -> Option<NetworkAction<'a>> {
    if is_bound(spec, command_name) || !service_is_reached(spec, command) {
        return None;
    }
    let takes_value = !command.user_params().is_empty();
    let action = qualify_network(spec, role, command_name, command, takes_value, Vec::new())?;
    let bounded = matches!((action.min, action.max), (Some(min), Some(max)) if min < max);
    (!takes_value || bounded).then_some(action)
}

/// The commands worth offering that no entity binds, for the foot of the
/// device's screen. Their role says what each does: the command's own name,
/// less the words a person has no use for.
pub fn extra_network_actions(spec: &DeviceSpec) -> Vec<(String, NetworkAction<'_>)> {
    if crate::protocol::readonly::is_read_only(spec) {
        return Vec::new();
    }
    let media = matches!(spec.device.category.as_deref(), Some("tv" | "speaker"));
    spec.commands
        .iter()
        .filter_map(|(name, command)| {
            let key = name
                .strip_prefix("press_")
                .filter(|key| !NOT_A_KEY.iter().any(|word| key.contains(word)));
            if key.is_none() && !EXTRAS.contains(&name.as_str()) {
                return None;
            }
            // A preset list that has to be opened before a pick means anything.
            if spec.commands.contains_key("enable_navigation") && name == "select_preset" {
                return None;
            }
            let mut action = unbound_command_action(spec, "press", name, command)?;
            if name == "resume" && !media && action.confirm.is_none() {
                action.confirm = Some((
                    match spec.device.category.as_deref() {
                        Some("energy") => "This can start charging now. Continue?",
                        _ => "This can start the device again now. Continue?",
                    },
                    Vec::new(),
                ));
            }
            let role = match (key, name.strip_prefix("cp_")) {
                (Some(key), _) => key.to_string(),
                // The content-provider half of a Samsung speaker's surface:
                // what a music service is playing.
                (_, Some(verb)) => format!("streaming_{verb}"),
                _ => name.clone(),
            };
            Some((role, action))
        })
        .collect()
}

/// The command that opens an app a person names, on a television that cannot
/// list its own. Only where that name is all it needs, and nothing else here
/// launches apps already.
pub fn app_launcher(spec: &DeviceSpec) -> Option<NetworkAction<'_>> {
    const ROLE: &str = "launch_app";
    let (name, command) = spec.commands.get_key_value(ROLE)?;
    if is_bound(spec, name) {
        return None;
    }
    let action = qualify_network(spec, ROLE, name, command, true, Vec::new())?;
    matches!(action.user_params[..], ["app_link" | "app_id"]).then_some(action)
}

/// What a hub can do to a light it is given the address of: on, off and,
/// where it dims, a level as two hex digits.
///
/// An Insteon hub names nothing it is linked to in a form the app can read,
/// but each device has its address on its label. Empty where an entity lists
/// the children already.
pub fn addressed_light_actions(spec: &DeviceSpec) -> Vec<NetworkAction<'_>> {
    let action = |role, name: &str, takes_value| {
        let (name, command) = spec.commands.get_key_value(name)?;
        qualify_network(spec, role, name, command, takes_value, Vec::new()).filter(|action| {
            action
                .read_back
                .iter()
                .any(|(_, source)| *source == "instance:address")
        })
    };
    let (Some(on), Some(off)) = (
        action(TURN_ON.role, "light_on_full", false),
        action(TURN_OFF.role, "light_off", false),
    ) else {
        return Vec::new();
    };
    if spec.entities.iter().any(|e| e.instances.is_some()) {
        return Vec::new();
    }
    [on, off]
        .into_iter()
        .chain(action(SET_BRIGHTNESS.role, "light_on", true))
        .collect()
}

/// The role a Yeelight cube's per-row colour resolves to.
const SET_SEGMENTS: &str = "set_segments";

/// A cube's `set_segment_rgb`, as an action on its light.
///
/// By the handler and not by a binding: the spec keeps the command off its
/// entity because per-pixel streaming is no entity's business, and this one
/// command is not streaming — it is one request, like a colour. The rest of
/// that surface (`update_leds`, `activate_fx_mode`, music mode) stays unbound.
fn yeelight_segment_action<'a>(
    spec: &'a DeviceSpec,
    entity: &'a Entity,
) -> Option<NetworkAction<'a>> {
    if spec.protocol_handler.as_deref() != Some(yeelight::HANDLER_NAME)
        || entity.platform.as_deref() != Some("light")
    {
        return None;
    }
    let (name, command) = spec.commands.get_key_value(yeelight::SEGMENT_COMMAND)?;
    qualify_network(spec, SET_SEGMENTS, name, command, true, Vec::new())
}

/// The choices one entity's picker offers, as (raw, label) pairs.
///
/// An entity states its own option list in `state_mapping.options`, and that
/// is the first answer because it is the richest: the same table labels a
/// READING, so what the picker offers and what the card displays are the same
/// words. When it states none, the bound command's own parameter is asked —
/// the values it accepts are, after all, the values the device accepts.
///
/// This is where the command parameter's `values`/`enum` tables stopped being
/// dead. The catalogue's `select` entities all happen to carry
/// `state_mapping.options` today, so nothing on screen changes; what changes
/// is that a spec stating the set ONCE, on the command that sends it, now
/// draws a picker instead of a blank one — which is how every spec author who
/// read the schema's `enum` key would reasonably write it.
///
/// Only a picker's role is consulted (`select_option` and the mode pickers a
/// climate card draws). A numeric setpoint's parameter can carry an `enum`
/// too, and a slider is not the control for it — that judgement belongs to
/// the platform's roles, which is exactly what this reads.
pub fn entity_options(entity: &Entity, actions: &[NetworkAction<'_>]) -> Vec<(String, String)> {
    let declared = entity.options();
    if !declared.is_empty() {
        return declared;
    }
    const PICKERS: &[&str] = &[
        SELECT_OPTION.role,
        SET_HVAC_MODE.role,
        SET_FAN_MODE.role,
        SET_EFFECT.role,
    ];
    actions
        .iter()
        .filter(|action| PICKERS.contains(&action.role))
        .find_map(|action| {
            let parameter = action
                .command
                .parameters
                .get(*action.user_params.first()?)?;
            let table = parameter.code_table();
            (!table.is_empty()).then_some(table)
        })
        .unwrap_or_default()
}

/// The values one action's own parameter lists, as (raw, label) pairs.
///
/// Beside [`entity_options`], which answers for the entity's one picker: an
/// air conditioner has a mode and a fan speed to pick, and they are not the
/// same list.
pub fn action_choices(action: &NetworkAction<'_>) -> Vec<(String, String)> {
    let [name] = action.user_params[..] else {
        return Vec::new();
    };
    let parameter = action.command.parameters.get(name);
    parameter
        .map(SpecCommandParameter::code_table)
        .unwrap_or_default()
}

/// Whether an entity says where a reading of its own comes from.
///
/// Asked of [`state_binding`], which is the one place that decides it — and
/// that is the fix rather than a tidy-up. This used to read the raw
/// `state_command`/`state_topic` fields, so once the resolver started refusing
/// a location with no `state_mapping` (an address with no statement of which
/// field is the reading) the two gave OPPOSITE answers for the same entity.
/// The toggle contract requires establishing state before sending, so the
/// entities in that gap kept a toggle that is unsendable by policy: a Hisense
/// set's Power binds `toggle` and nothing else, so its whole surface was an
/// action the rule meant to strip, drawn as a live button.
fn has_state_binding(spec: &DeviceSpec, entity: &Entity) -> bool {
    state_binding(spec, entity).is_some()
}

/// The role-map half of [`resolve_network_actions`], with no admission
/// check. Factored out because [`on_network_surface`] itself needs it — a
/// stateless `switch` is admitted on the strength of what resolves — and
/// calling the public function from the gate would recurse.
///
/// Consumes the same [`PLATFORM_ROLES`] rows the BLE resolver does, reading
/// only `aliases` and `takes_value`: network resolution is binding-only by
/// design, so the fallback and vocabulary fields simply have no meaning
/// here.
fn resolve_network_roles<'a>(
    spec: &'a DeviceSpec,
    roles: &[&RoleSpec],
    entity: &'a Entity,
) -> Vec<NetworkAction<'a>> {
    let mut actions: Vec<_> = roles
        .iter()
        .filter_map(|role| {
            // The BLE resolver's rule, spelled the same way: the first alias
            // whose binding names a DECLARED command settles the role, and a
            // binding that names nothing (prose, a typo) is skipped rather
            // than ending the search. Stopping at the first alias present
            // dropped a role whose later alias named a real command. A real
            // binding that fails to qualify still resolves nothing — falling
            // through to another alias could send a command the author did
            // not bind.
            let (bound, command, fixed) = role
                .aliases
                .iter()
                .find_map(|alias| {
                    let (bound, fixed) = match entity.command_for_role(alias) {
                        Some(bound) => (bound, Vec::new()),
                        None => entity.command_with_values_for_role(alias)?,
                    };
                    Some((bound, spec.commands.get(bound)?, fixed))
                })
                .or_else(|| unbound_light_command(spec, entity, role))?;
            // Whole numbers without a trailing `.0`: these go out as text.
            let fixed = fixed.into_iter().map(|(name, v)| (name, v.to_string()));
            let fixed = fixed.collect();
            qualify_network(spec, role.role, bound, command, role.takes_value, fixed)
        })
        .collect();
    merge_shared_power(
        &mut actions,
        |action| &mut action.role,
        |a, b| std::ptr::eq(a.command, b.command) && a.fixed_values == b.fixed_values,
    );
    actions
}

/// Turn an On and an Off that are the same command into the one toggle they
/// are.
///
/// An SP108E and an SP105E have a single power key and their specs bind both
/// roles to it. Resolved as written, "On" sent to a strip that is already on
/// turns it off.
fn merge_shared_power<A>(
    actions: &mut Vec<A>,
    role: impl Fn(&mut A) -> &mut &'static str,
    same: impl Fn(&A, &A) -> bool,
) {
    let mut find = |wanted: &str| actions.iter_mut().position(|a| *role(a) == wanted);
    let (on, off, toggle) = (find(TURN_ON.role), find(TURN_OFF.role), find(TOGGLE.role));
    let (Some(on), Some(off)) = (on, off) else {
        return;
    };
    if !same(&actions[on], &actions[off]) {
        return;
    }
    if toggle.is_none() {
        *role(&mut actions[on]) = TOGGLE.role;
        actions.remove(off);
    } else {
        actions.retain_mut(|a| ![TURN_ON.role, TURN_OFF.role].contains(&*role(a)));
    }
}

/// A command by name, with the values its binding fixes.
type BoundCommand<'a> = (&'a str, &'a SpecCommand, Vec<(String, f64)>);

/// The command for a role a light's `features` promise and its bindings leave
/// out: Magic Home declares `features: ["rgb"]` and a `set_color` command, and
/// binds only power.
///
/// Three things have to agree before a network command is taken by name: the
/// entity claims the feature, the command has the role's own name, and it is
/// the spec's only light, so there is no second one the command might belong
/// to. The rest of this path stays binding-only.
fn unbound_light_command<'a>(
    spec: &'a DeviceSpec,
    entity: &Entity,
    role: &RoleSpec,
) -> Option<BoundCommand<'a>> {
    let features: &[&str] = match role.role {
        "set_color" => &["rgb", "rgbw", "rgbww", "color"],
        "set_brightness" => &["brightness"],
        _ => return None,
    };
    if entity.platform.as_deref() != Some("light")
        || entity.commands.is_empty()
        || role
            .aliases
            .iter()
            .any(|a| entity.commands.contains_key(*a))
        || !features.iter().any(|f| entity.has_feature(f))
        || lights(spec).count() != 1
    {
        return None;
    }
    let (name, command) = spec.commands.get_key_value(role.role)?;
    Some((name, command, Vec::new()))
}

/// Which transport a command rides.
///
/// Its own `transport:` when it declares one; otherwise the spec's
/// `device.transport`, which is how the TV specs are written — every command
/// omits the field deliberately and the device names the one they all share;
/// otherwise SOAP, the default from when SOAP was the only network transport
/// and still what a Wemo spec means by saying nothing.
fn effective_transport<'a>(spec: &'a DeviceSpec, command: &'a SpecCommand) -> &'a str {
    declared_transport(spec, command).unwrap_or(soap::TRANSPORT)
}

/// The same chain without the SOAP default: what the spec actually SAYS this
/// command rides, or nothing.
///
/// Separate from [`effective_transport`] because two callers want two different
/// answers to "and if nobody said?". Admitting a control has to pick something,
/// and SOAP is the historical answer. Reporting a pure reading's transport must
/// not: the consumer reads `null` there as "the SOAP path" already, and
/// inventing the string would only move the same assumption one layer up while
/// making it look like the spec's own words.
///
/// Both callers get the inheritance, which is the half that was missing.
pub fn declared_transport<'a>(spec: &'a DeviceSpec, command: &'a SpecCommand) -> Option<&'a str> {
    command.transport.as_deref().or_else(|| {
        spec.device
            .extensions
            .get("transport")
            .and_then(|t| t.as_str())
    })
}

/// The transport a named top-level command rides, inheritance included.
///
/// For the callers that hold a command NAME rather than the command — an
/// entity's `state_command`, which is resolved through the spec's `commands`
/// map. Exists so the fallback chain has exactly one definition: the DTO
/// builder used to re-spell `command.transport` itself and dropped the
/// device-level half every time.
pub fn transport_of_command<'a>(spec: &'a DeviceSpec, command_name: &str) -> Option<&'a str> {
    declared_transport(spec, spec.commands.get(command_name)?)
}

/// Decide whether a command can serve a network role.
///
/// The gate is the one the BLE path applies, for the same reason: a control
/// may only offer what it can actually send. A fixed role cannot fill in a
/// blank, and a valued role with two blanks does not know which one its value
/// belongs in — Wemo's `SetCrockpotState` would be exactly that if the spec
/// did not default the argument the control is not changing.
fn qualify_network<'a>(
    spec: &'a DeviceSpec,
    role: &'static str,
    command_name: &'a str,
    command: &'a SpecCommand,
    takes_value: bool,
    mut fixed_values: Vec<(String, String)>,
) -> Option<NetworkAction<'a>> {
    // An `advanced` command is one its spec says to confirm before each send.
    // An entity control sends on a tap (a slider on release) with no such
    // step, so the command resolves no control — the BLE rule in
    // `qualify`/`qualify_valued`, which the network path lacked.
    if command.advanced {
        return None;
    }
    let protocol_handler = spec.protocol_handler.as_deref();
    // Resolved once and carried on the action, so the string a command is
    // ADMITTED on is the string a caller later dispatches on. A handler that
    // shares its declared transport with another vendor's framing replaces it
    // with its own name below: `tcp-json` and `udp` already mean Kasa and
    // Rabbit Air to everything downstream of this function.
    let mut transport = effective_transport(spec, command);
    // Renderable at all: a command missing its transport's address, or one for
    // a transport this crate does not speak, resolves to nothing rather than
    // to a control that errors when pressed. Each transport is whole on its
    // own terms — SOAP needs the service URN and action its envelope is built
    // from, plain HTTP needs the method and path that ARE the request.
    match transport {
        soap::TRANSPORT => {
            if command.service.is_none() || command.action.is_none() {
                return None;
            }
        }
        http::TRANSPORT => {
            // The method must be one a client of this transport can actually
            // send, not merely present: the schema allows PUT/DELETE/PATCH,
            // and resolving a control for one would put a button on screen
            // whose every press fails inside the client.
            match command.method.as_deref() {
                Some(method) if http::is_sendable_method(method) => {}
                _ => return None,
            }
            command.path.as_ref()?;
            // Every `source` this command leans on must be a scheme the
            // client can fill — `state:`, `credential:` or `instance:`.
            // An http command has no `default` behind a `source`, so a
            // scheme this crate cannot resolve is a control that fails on
            // send; decline it rather than offer it.
            if command
                .read_back_params()
                .iter()
                .any(|(_, source)| http::parse_source(source).is_none())
            {
                return None;
            }
        }
        // `tcp-json` names a shape — JSON down a raw socket — that several
        // vendors share and none of them frame alike. TP-Link wraps it in a
        // length prefix and an XOR autokey, Yeelight terminates it with CRLF in
        // plaintext, Tuya wraps it in 0x55aa and AES. So the transport alone
        // cannot say what to put on the wire, and admitting on it alone drew
        // live controls on four non-Kasa specs whose every press shipped
        // Kasa-ciphered bytes at a device speaking something else — a control
        // that lies, which is worse than one that is missing.
        //
        // The handler is what names the framing, exactly as it does for the
        // `udp` arm below and for every BLE image handler. Until a spec's
        // handler is registered here its entity is hidden and counted, which
        // is the honest answer the surface DTO was built to give.
        t if t == kasa::TRANSPORT && protocol_handler == Some(kasa::HANDLER_NAME) => {
            // The invocation IS the JSON body; a Kasa command without one has
            // nothing to send, exactly as a SOAP command without its service
            // or an HTTP command without its path does.
            command.body.as_ref()?;
        }
        // Yeelight's CRLF plaintext, under the rule the arm above states.
        t if t == yeelight::TRANSPORT && protocol_handler == Some(yeelight::HANDLER_NAME) => {
            command.body.as_ref()?;
            transport = yeelight::HANDLER_NAME;
        }
        // Tuya's encrypted data-point writes, under the rule the arm above
        // states.
        t if t == kasa::TRANSPORT && protocol_handler == Some(tuya_control::HANDLER_NAME) => {
            if !tuya_control::is_control_command(command) {
                return None;
            }
            transport = tuya_control::HANDLER_NAME;
        }
        websocket::TRANSPORT => {
            // The action IS the instruction — a wire method, an SSAP URI, a
            // button name — so a command without one has nothing to send.
            command.action.as_ref()?;
            // And it must have a socket to send it on. A command naming a
            // channel the spec does not declare stays off the surface rather
            // than becoming a button that reaches the wrong socket: on a set
            // with two, that is the difference between working and silently
            // ignored.
            websocket::surface(spec)?.channel_for(command)?;
        }
        mqtt::TRANSPORT => {
            // The topic IS the address, exactly as `path` is for HTTP and the
            // service/action pair is for SOAP. A payload is optional — several
            // real commands are a bare poke at a topic — so only the topic is
            // required here.
            command.path.as_ref()?;
            // Two payloads is not a merge, it is a spec bug; declining keeps
            // it off the surface rather than publishing half of it.
            if !command.arguments.is_empty() && command.body.is_some() {
                return None;
            }
        }
        // Rabbit Air's envelope bodies ride bare `udp` — a name any spec could
        // claim, so admission keys on the spec's `protocol_handler` too (the
        // LIFX precedent: the dedicated handler owns its transport). The body
        // rule is Kasa's: the invocation IS the JSON.
        t if t == rabbit_air::TRANSPORT && protocol_handler == Some(rabbit_air::HANDLER_NAME) => {
            command.body.as_ref()?;
        }
        // A legacy bridge's bare datagrams, keyed on the handler for the same
        // reason. A command's byte table is what it says to send: with neither
        // that nor a frame list there is nothing to render.
        t if t == limitlessled::TRANSPORT
            && protocol_handler == Some(limitlessled::HANDLER_NAME) =>
        {
            if !command.arguments.contains_key("command") && command.frames.is_empty() {
                return None;
            }
            transport = limitlessled::HANDLER_NAME;
        }
        // A Philips purifier's enveloped CoAP writes. `coap` is also the IKEA
        // gateway's DTLS surface, so the handler admits it, and only the
        // control writes: `sync` and `get_status` are the session's own
        // plumbing, which no control sends.
        t if t == philips_air::TRANSPORT && protocol_handler == Some(philips_air::HANDLER_NAME) => {
            if !philips_air::is_control_command(command) {
                return None;
            }
            transport = philips_air::HANDLER_NAME;
        }
        // A Wi-Fi LOY SPACE panel's frames over UDP 9090, under the same rule.
        // Its network commands exist only as twins of the bound BLE ones
        // (`popled_udp::bind_network_surface`), so the renderer has nothing
        // further to require of them here.
        t if t == popled_udp::TRANSPORT && protocol_handler == Some(popled::HANDLER_NAME) => {
            transport = popled::HANDLER_NAME;
        }
        // A TRÅDFRI gateway's writes to one of its devices or groups, inside
        // its DTLS session.
        t if t == philips_air::TRANSPORT && protocol_handler == Some(tradfri::HANDLER_NAME) => {
            if !tradfri::is_control_command(command) {
                return None;
            }
            transport = tradfri::HANDLER_NAME;
        }
        // An Android TV's keys inside its paired TLS session. The spec's
        // commands name no bytes, so the handler's key table says which of
        // them can be sent.
        _ if protocol_handler == Some(android_tv::HANDLER_NAME) => {
            if !(takes_value && command_name == android_tv::LAUNCH_COMMAND) {
                android_tv::key_code(command_name)?;
            }
            transport = android_tv::HANDLER_NAME;
        }
        // No handler, and none needed: the body IS the datagram (a WiZ
        // bulb's JSON) or the line (a TiVo's `IRCODE UP\r`). This is not the
        // handler rule above relaxed — `plain_lan::kind_of` admits only the
        // two shapes with no framing to get wrong, on a spec that says it is
        // unpaired and unencrypted, and everything else still falls to the
        // refusal below. The token replaces the transport for the reason the
        // handler names do: `udp` means Rabbit Air downstream of here.
        _ => transport = plain_lan::kind_of(spec, command)?.transport(),
    }

    // The encoder computes an `auto` parameter on two transports only.
    if !matches!(transport, plain_lan::TCP_HEX | plain_lan::UDP_FRAME)
        && command
            .parameters
            .values()
            .any(|p| p.extensions.contains_key("auto"))
    {
        return None;
    }
    // A value bound to a parameter the command does not have would be dropped,
    // and the press would send something other than what the binding says.
    if fixed_values
        .iter()
        .any(|(name, _)| !command.parameters.contains_key(name))
    {
        return None;
    }
    let mut user_params = command.user_params();
    user_params.retain(|name| !fixed_values.iter().any(|(fixed, _)| fixed == name));
    if role == SET_COLOR.role && carries_rgb(&user_params) {
        // One picker fills all three. A white emitter beside them is dark
        // when a colour is asked for; anything else is a second blank.
        let (white, rest): (Vec<&str>, Vec<&str>) = user_params
            .into_iter()
            .partition(|p| WHITE_PARAMS.contains(p));
        fixed_values.extend(white.iter().map(|p| (p.to_string(), "0".to_string())));
        user_params = rest;
        if user_params
            .iter()
            .any(|p| !SET_COLOR.user_params.contains(p))
        {
            return None;
        }
    } else {
        match (takes_value, user_params.len()) {
            (false, 0) => {}
            (true, 1) => {}
            _ => return None,
        }
    }

    // A colour's bounds are its brightness's: the channels are always bytes.
    let bounded = if carries_rgb(&user_params) {
        user_params.iter().find(|p| **p == "brightness")
    } else {
        user_params.first()
    };
    let bounds = bounded.and_then(|name| command.parameters.get(*name));
    // A template states its bounds as raw numbers and its unit beside them.
    let shown = |p: &SpecCommandParameter, bound: f64| match transport {
        plain_lan::UDP_FRAME => bgh::shown(p, bound),
        _ => bound,
    };
    Some(NetworkAction {
        role,
        command_name,
        command,
        transport,
        min: bounds.and_then(|p| Some(shown(p, p.min?))),
        max: bounds.and_then(|p| Some(shown(p, p.max?))),
        unit: bounds.and_then(|p| p.unit.clone()),
        confirm: match transport {
            plain_lan::UDP_TEXT | plain_lan::UDP_FRAME => plain_lan::confirmation(command),
            _ => None,
        },
        user_params,
        // These are completed on their own socket, by their sender.
        read_back: if matches!(transport, plain_lan::TCP_TAGGED | plain_lan::UDP_FRAME) {
            Vec::new()
        } else {
            command.read_back_params()
        },
        fixed_values,
    })
}

/// Names the catalogue gives the white emitters of an RGBW fixture.
const WHITE_PARAMS: &[&str] = &["white", "warm_white", "cool_white", "cold_white"];

fn carries_rgb(params: &[&str]) -> bool {
    SET_COLOR
        .required_user_params
        .iter()
        .all(|channel| params.contains(channel))
}

/// Whether an entity belongs on the network control surface at all.
///
/// The honesty rule with its four carve-outs: an entity is listed when it
/// says where its reading comes from (`state_command`, or `state_topic` on a
/// transport that pushes rather than polls), because a control
/// that can never update is worse than an absent one — except a `button`,
/// which is momentary and has no resulting state to read, a `text`, whose
/// surface is the input field itself (the device never reports what its
/// focused field holds), a `select` carrying an `options_source`, whose
/// device-fetched options ARE its surface (the schema says so in the same
/// words), and a `switch` whose discrete on/off resolve, below. Requiring
/// state of any of them would just push spec authors to invent fake
/// bindings.
///
/// The options-source carve-out demands the source actually resolve — the
/// named endpoint present and not sunset — because a select admitted on the
/// strength of a list that can never load is exactly the dead control the
/// rule exists to keep off screen.
///
/// The switch carve-out is P13's assumed-state case: a TV's Power switch on
/// a set that honestly reports no power state (Roku over ECP). Its discrete
/// sends work; the reading does not exist to bind, and demanding one is the
/// fake-binding trap again. Two deliberate narrowings keep it honest.
/// First, admission is by what RESOLVES, not what is written — a switch
/// whose commands ride a transport this crate cannot send (Samsung's
/// WebSocket) stays off the surface entirely, because a card of dead
/// buttons is what this rule exists to prevent. Second, a resolving
/// `toggle` does not count: the toggle contract requires establishing state
/// before sending, so on an entity with no state binding it is unsendable
/// by policy — admitting a switch on its strength alone would list a
/// control the client must then refuse to operate.
fn on_network_surface(spec: &DeviceSpec, entity: &Entity) -> bool {
    // "Says where its reading comes from" is asked of [`state_binding`], which
    // is the one place that reads a `state_topic` and decides what kind of
    // location it is. Both spellings are the same promise: a Hisense set's
    // Power switch reads its state off a subscribed topic and a WLED
    // controller's light reads it out of `/json/state`, and neither names a
    // command because neither has one to name.
    //
    // What the resolver refuses is the whole point of routing through it. A
    // `udp://`/`homekit://` location names a transport this crate cannot read,
    // and the Hue bridge's `/api/{username}/sensors/{id}` needs a credential
    // nothing stores — both stay off the surface and are counted as hidden,
    // rather than drawing a card that can never update.
    state_binding(spec, entity).is_some()
        || matches!(entity.platform.as_deref(), Some("button") | Some("text"))
        || entity.options_source.as_ref().is_some_and(|source| {
            source.socket_uri.is_some() || http::endpoint_request(spec, &source.command).is_some()
        })
        || is_assumed_state_control(spec, entity)
}

/// Where one entity's reading comes from, resolved once from the spec.
///
/// The schema gives an entity two ways to say it: `state_command`, which NAMES
/// something (an `http_endpoints` entry, a command), and `state_topic`, which
/// is a LOCATION — "MQTT topic or HTTP endpoint", in the schema's own words.
/// A location has to be read to know which, and that reading is here rather
/// than in each transport, so the surface rule, the DTO's transport and the
/// renderer all answer the same way.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StateBinding<'a> {
    /// `state_command`: a name in the spec's own endpoint/command vocabulary.
    Command(&'a str),
    /// `state_topic` holding a path on this device's own HTTP API —
    /// `/json/state`, `/query/active-app`. Read with a GET of it.
    HttpPath(&'a str),
    /// `state_topic` holding a topic on this device's broker. Read by
    /// subscribing; there is no request whose reply is the value.
    MqttTopic(&'a str),
}

impl StateBinding<'_> {
    /// The location itself — the command name, path or topic. This is what
    /// rides the DTO's `state_command` field, whichever kind it is.
    pub fn location(&self) -> &str {
        match self {
            StateBinding::Command(name) => name,
            StateBinding::HttpPath(path) => path,
            StateBinding::MqttTopic(topic) => topic,
        }
    }
}

/// Resolve where `entity`'s reading comes from, or `None` when the spec
/// declares none this crate can act on.
///
/// The order matters and each step is a fact the spec states, not a guess:
///
/// 1. `state_command` names something in the spec's own vocabulary — a
///    top-level `commands` entry or a live `http_endpoints` one. That
///    vocabulary is closed and the renderer owns it, so a name outside it is
///    not a binding: `render_state_request` answers `CommandNotFound`, and
///    every poll built on it fails. Divoom's panels and a Sony set are the
///    cases — `Channel/GetOnOff`, `getPowerStatus` — where the spec names a
///    WIRE command, in the vendor's own protocol, that this spec describes
///    nowhere. Admitting them drew sensors that could never fill.
/// 2. Otherwise `state_topic` is a location, and the DEVICE decides what kind:
///    on a device that speaks MQTT it is a topic, whatever it looks like. A
///    Hisense set's `/remoteapp/mobile/broadcast/ui_service/state` opens with a
///    slash and is a topic all the same, so shape must not be asked first.
/// 3. A location carrying a URI scheme names a transport rather than a place
///    on this device — `udp://{host}:56700`, `homekit://{hap_id}`,
///    `ssap://audio/getVolume`. None of those is a read this crate can issue,
///    so the entity is left off the surface and counted as hidden, which is
///    the honest state rather than an invisible one.
/// 4. What is left that opens with `/` is a path on the device's HTTP API —
///    the only other thing the schema says the field can be.
///
/// A path whose placeholders the spec cannot fill on its own is not a binding:
/// see [`crate::protocol::http::path_renderable_from_spec`].
///
/// Nor is a location with no `state_mapping`. A `state_command` names
/// something the spec describes elsewhere, and the reply may simply BE the
/// value; a location describes nothing — it is an address, and without a
/// mapping there is no statement of which field at that address is the
/// reading. A Roku's `/query/active-app` is the case: the path is right, the
/// reply is real, and the spec never says what to take out of it. Admitting
/// that draws a sensor whose value is permanently blank, which is what the
/// surface rule exists to prevent.
pub fn state_binding<'a>(spec: &'a DeviceSpec, entity: &'a Entity) -> Option<StateBinding<'a>> {
    if let Some(command) = entity.state_command.as_deref() {
        return state_command_resolves(spec, command).then_some(StateBinding::Command(command));
    }
    let topic = entity.state_topic.as_deref()?;
    if entity.state_mapping.is_empty() {
        return None;
    }
    if speaks_mqtt(spec) {
        return Some(StateBinding::MqttTopic(topic));
    }
    if has_uri_scheme(topic) || !topic.starts_with('/') {
        return None;
    }
    crate::protocol::http::path_renderable_from_spec(spec, topic)
        .then_some(StateBinding::HttpPath(topic))
}

/// Whether a `state_command` names something this spec describes.
///
/// The same two lookups [`crate::protocol::http::render_state_request`] makes,
/// in the same order, so admission and rendering cannot disagree: a top-level
/// command, or an `http_endpoints` entry that is present and not `sunset`
/// (`endpoint_request` enforces both). A sunset endpoint is deliberately not a
/// binding — a poll at a removed address is a reading that can never arrive.
///
/// The renderer's third arm — a bare path — is NOT accepted here. That arm
/// exists for a `state_topic`, which is a location and reaches the resolver
/// further down this function; a `state_command` is a NAME by the schema's own
/// words, and a name shaped like a path is still a name nothing answers to.
///
/// A top-level command also has to be one this crate can READ, which for the
/// two transports that name a shape rather than a framing means the spec's
/// handler has to be one the app implements — the same gate
/// [`qualify_network`] puts on an action. `tcp-json` is Kasa's XOR autokey on
/// a Kasa and something else entirely on a Tuya gas sensor (0x55aa + AES) or
/// a Yeelight cube (CRLF plaintext); `udp` is Rabbit Air's envelope only under
/// its handler. Without this a gas sensor opened on seven cards whose
/// readings could never arrive — three of them controls with no action at
/// all — because its readings named a command that exists but cannot be sent.
fn state_command_resolves(spec: &DeviceSpec, command: &str) -> bool {
    match spec.commands.get(command) {
        Some(declared) => state_transport_readable(spec, declared),
        None => http::endpoint_request(spec, command).is_some(),
    }
}

/// Whether this crate can send `command` as a state read — see
/// [`state_command_resolves`].
fn state_transport_readable(spec: &DeviceSpec, command: &SpecCommand) -> bool {
    let handler = spec.protocol_handler.as_deref();
    match declared_transport(spec, command) {
        Some(t) if t == kasa::TRANSPORT => {
            handler == Some(kasa::HANDLER_NAME)
                || handler == Some(yeelight::HANDLER_NAME)
                || (handler == Some(tuya_control::HANDLER_NAME)
                    && spec
                        .commands
                        .get(tuya_control::STATE_COMMAND)
                        .is_some_and(|query| std::ptr::eq(query, command)))
                || plain_lan::reads_binary_state(spec, command)
        }
        Some(t) if t == rabbit_air::TRANSPORT => {
            handler == Some(rabbit_air::HANDLER_NAME)
                // ...or a JSON datagram that needs no envelope at all.
                || plain_lan::kind_of(spec, command) == Some(plain_lan::PlainKind::UdpJson)
                || plain_lan::reads_binary_state(spec, command)
        }
        Some(t) if t == philips_air::TRANSPORT => {
            handler == Some(tradfri::HANDLER_NAME)
                || (handler == Some(philips_air::HANDLER_NAME)
                    && command.path.as_deref() == Some(philips_air::STATUS_PATH))
        }
        _ => true,
    }
}

/// Whether a location opens with a `scheme://` — the RFC 3986 shape, so a
/// path carrying a colon later on (`/printer/objects/query?a:b`) is not
/// mistaken for one.
fn has_uri_scheme(location: &str) -> bool {
    let Some(scheme) = location
        .split("://")
        .next()
        .filter(|s| s.len() < location.len())
    else {
        return false;
    };
    let mut chars = scheme.chars();
    chars.next().is_some_and(|c| c.is_ascii_alphabetic())
        && chars.all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.'))
}

/// Whether this device's readings arrive over MQTT — the spec's declared
/// `device.transport`, or failing that any command riding the transport.
///
/// The device-level answer matters on its own: a purifier whose spec records
/// that its command keys were never recovered has sensors and no commands at
/// all, and its readings still arrive on a subscribed topic.
fn speaks_mqtt(spec: &DeviceSpec) -> bool {
    let declared = spec
        .device
        .extensions
        .get("transport")
        .and_then(|t| t.as_str())
        == Some(mqtt::TRANSPORT);
    declared
        || spec
            .commands
            .values()
            .any(|command| command.transport.as_deref() == Some(mqtt::TRANSPORT))
}

/// The assumed-state carve-out of [`on_network_surface`], separated so the
/// P13 group path can ask the same question the screen's admission does.
///
/// Five platforms, each admitted on its own case:
///
/// - `switch`: P13's case. A TV's Power switch on a set that honestly
///   reports no power state (Roku over ECP). Its discrete sends work; the
///   reading does not exist to bind.
/// - `cover`: a garage door whose spec binds open/close/stop but no state
///   yet (ratgdo before its `state_mapping` landed).
/// - `light`: the same entity wearing a third name. A Divoom panel's
///   `screen_on`/`screen_off` are ordinary HTTP commands that work, and its
///   `state_command` names a wire call (`Channel/GetOnOff`) the spec
///   describes nowhere — so once an unresolvable name stopped counting as a
///   binding, a closed list would have deleted three working controls to
///   punish one unreadable reading.
/// - `number` and `select`: a TiVo's channel, a Viera's apps, a Nabaztag's
///   ears. What is sent is the value the user picked, whole, so it means the
///   same whatever the device was set to; the card says the current value is
///   unknown. A `select` needs something to pick from as well: webOS's App
///   has no list the app can fetch, and an empty menu is a dead control. A
///   `climate` stays out: a heater nobody can read is not one to set blind.
///
/// The narrowings that keep it honest are in
/// [`assumed_state_actions_resolve`], not here: admission is by what
/// RESOLVES, never by what is written, and the two state-REQUIRING roles
/// (`toggle`, `set_cover_position`) do not admit on their own.
fn is_assumed_state_control(spec: &DeviceSpec, entity: &Entity) -> bool {
    match entity.platform.as_deref() {
        Some(platform @ ("switch" | "cover" | "light" | "number")) => {
            assumed_state_actions_resolve(spec, platform, entity)
        }
        Some("select") => {
            let actions =
                resolve_network_roles(spec, platform_roles(Some("select")).unwrap_or(&[]), entity);
            !actions.is_empty() && !entity_options(entity, &actions).is_empty()
        }
        _ => false,
    }
}

/// Whether any qualifying action beyond the state-requiring ones (`toggle`,
/// `set_cover_position`) resolves for `entity` under `platform`'s roles.
fn assumed_state_actions_resolve(spec: &DeviceSpec, platform: &str, entity: &Entity) -> bool {
    let Some(roles) = platform_roles(Some(platform)) else {
        return false;
    };
    resolve_network_roles(spec, roles, entity)
        .iter()
        .any(|action| action.role != TOGGLE.role && action.role != SET_COVER_POSITION.role)
}

/// Entities a spec drives over the network — see [`on_network_surface`] for
/// the admission rule. The network counterpart of
/// [`DeviceSpec::resolved_entities`].
pub fn network_entities(spec: &DeviceSpec) -> Vec<&Entity> {
    spec.entities
        .iter()
        .filter(|e| on_network_surface(spec, e))
        .collect()
}

/// [`network_entities`], further narrowed to the variants a device's own SSDP
/// answers say it is.
///
/// One spec covers a whole family — wemo-devices spans plugs, dimmers, a
/// bridge and a slow cooker — and its entities carry `variants` lists saying
/// which models each control applies to. A device announces its model in the
/// search targets it answers (`urn:Belkin:device:crockpot:1`), so the two can
/// be joined: a variant matches when any target equals its
/// `identification.device_type` (or an alternate), and an entity survives
/// when it is unscoped or names a matched variant.
///
/// The failure this exists to prevent is concrete: without it, every Wemo
/// plug gets a Cook Mode picker whose writes the plug answers with a SOAP
/// fault — or worse, doesn't. When no variant matches at all, scoped entities
/// are dropped rather than shown: an unidentified model gets no controls
/// instead of a stranger's.
pub fn network_entities_for_targets<'a>(
    spec: &'a DeviceSpec,
    ssdp_targets: &[String],
    known_variants: &[String],
) -> Vec<&'a Entity> {
    entities_for_targets(spec, ssdp_targets, known_variants)
        .into_iter()
        .filter(|e| on_network_surface(spec, e))
        .collect()
}

/// Every declared entity present on the model the SSDP targets identify —
/// the variant narrowing of [`network_entities_for_targets`] WITHOUT the
/// surface admission. This is the honest denominator for the hide rule: an
/// entity scoped to a model the device is not simply does not exist here,
/// while one that is present but resolves nothing is *hidden* and worth
/// counting on screen.
///
/// `known_variants` is what [`probe_matched_variant_names`] answered for this
/// device on some earlier poll, or empty when none has.
pub fn entities_for_targets<'a>(
    spec: &'a DeviceSpec,
    ssdp_targets: &[String],
    known_variants: &[String],
) -> Vec<&'a Entity> {
    // Before the first state poll a probe-identified variant is UNDECIDED,
    // so every probe variant counts as matched — probe-scoped entities draw
    // optimistically (the Kasa spec's own consumer contract) and settle when
    // the reply arrives through [`entities_for_state_keys`]. A name the spec
    // no longer declares decides nothing.
    let mut probed = probe_variant_names(spec);
    if probed.iter().any(|name| known_variants.contains(name)) {
        probed.retain(|name| known_variants.contains(name));
    }
    let mut matched = matched_variant_names(spec, ssdp_targets);
    matched.extend(probed);
    entities_for_variants(spec, &matched)
}

/// [`entities_for_targets`] with the state replies in hand: probe-identified
/// variants resolve STRICTLY against the flattened reply keys, so a bulb's
/// dead relay switch leaves the surface the moment get_sysinfo answers.
/// `state_keys` maps a state command's name to the flattened key→value map
/// of its reply (dotted keys for nested members, exactly as the entity
/// `state_mapping` paths are written — the same map the reply decoder
/// reads).
pub fn entities_for_state_keys<'a>(
    spec: &'a DeviceSpec,
    ssdp_targets: &[String],
    state_keys: &HashMap<String, HashMap<String, String>>,
) -> Vec<&'a Entity> {
    let mut matched = matched_variant_names(spec, ssdp_targets);
    matched.extend(probe_matched_variant_names(spec, state_keys));
    entities_for_variants(spec, &matched)
}

/// The network surface for a device whose state replies are in hand — the
/// post-poll sibling of [`network_entities_for_targets`].
pub fn network_entities_for_state_keys<'a>(
    spec: &'a DeviceSpec,
    ssdp_targets: &[String],
    state_keys: &HashMap<String, HashMap<String, String>>,
) -> Vec<&'a Entity> {
    entities_for_state_keys(spec, ssdp_targets, state_keys)
        .into_iter()
        .filter(|e| on_network_surface(spec, e))
        .collect()
}

fn entities_for_variants<'a>(spec: &'a DeviceSpec, matched: &[String]) -> Vec<&'a Entity> {
    spec.entities
        .iter()
        .filter(|entity| match entity_variants(entity) {
            None => true,
            Some(scoped) => scoped.iter().any(|name| matched.contains(name)),
        })
        .collect()
}

/// Names of the `device.variants` entries carrying a `state_probe` — the
/// variants a consumer cannot decide before its first state poll.
fn probe_variant_names(spec: &DeviceSpec) -> Vec<String> {
    variant_entries(spec)
        .filter(|variant| {
            variant
                .get("identification")
                .and_then(|i| i.get("state_probe"))
                .is_some()
        })
        .filter_map(variant_name)
        .collect()
}

/// The distinct commands the spec's `state_probe`s read, in declaration
/// order — what a consumer must poll before [`entities_for_state_keys`] can
/// decide a probe variant.
///
/// A probe need not read an entity's own state command. The Elgato family
/// tells a white-only light from a Light Strip by `get_light_settings` and
/// `get_accessory_info`, which no entity polls, because the strip's
/// white-mode `get_lights` reply is a Key Light's exact shape. A consumer
/// that polled only the entities' state commands handed the resolver no
/// reply for either probe, so neither light variant matched and both lights
/// left the screen after the first poll.
pub fn probe_commands(spec: &DeviceSpec) -> Vec<&str> {
    let mut commands: Vec<&str> = Vec::new();
    for command in variant_entries(spec).filter_map(|variant| {
        variant
            .get("identification")?
            .get("state_probe")?
            .get("command")?
            .as_str()
    }) {
        if !commands.contains(&command) {
            commands.push(command);
        }
    }
    commands
}

/// Names of the probe variants whose declared conditions hold against the
/// reply: every `keys_present` path present, every `keys_absent` path
/// absent, and every `value_contains` entry's value carrying its substring —
/// evaluated against the named command's flattened reply. A probe whose
/// command has no reply yet matches nothing: absence of evidence keeps the
/// variant undecided, and the caller falls back to the optimistic pre-poll
/// surface until evidence arrives.
pub fn probe_matched_variant_names(
    spec: &DeviceSpec,
    state_keys: &HashMap<String, HashMap<String, String>>,
) -> Vec<String> {
    // A path is present as a key, as the dotted prefix of one (an object's
    // members flatten to `light_state.on_off`), or inside an array the
    // flatteners kept whole as its JSON text (R-043). That last is the
    // Elgato family's every probe — `lights[0].temperature` tells a Key
    // Light from a Light Strip — and as a key alone it was never present,
    // so after the first poll no light variant matched and the light left
    // the screen. A null there is absent, as the flatteners drop nulls.
    let path_present = |reply: &HashMap<String, String>, path: &str| {
        reply
            .keys()
            .any(|k| k == path || k.strip_prefix(path).is_some_and(|r| r.starts_with('.')))
            || soap::array_path_node(|key| reply.get(key).map(String::as_str), path)
                .is_some_and(|node| !node.is_null())
    };
    variant_entries(spec)
        .filter_map(|variant| {
            let probe = variant.get("identification")?.get("state_probe")?;
            let command = probe.get("command")?.as_str()?;
            let reply = state_keys.get(command)?;
            let listed = |field: &str| -> Vec<String> {
                probe
                    .get(field)
                    .and_then(|v| v.as_sequence())
                    .into_iter()
                    .flatten()
                    .filter_map(|v| v.as_str().map(str::to_string))
                    .collect()
            };
            let present_ok = listed("keys_present")
                .iter()
                .all(|p| path_present(reply, p));
            let absent_ok = listed("keys_absent")
                .iter()
                .all(|p| !path_present(reply, p));
            let contains_ok = probe
                .get("value_contains")
                .and_then(|v| v.as_mapping())
                .into_iter()
                .flatten()
                .all(|(path, needle)| {
                    match (path.as_str(), needle.as_str()) {
                        (Some(path), Some(needle)) => {
                            reply.get(path).is_some_and(|value| value.contains(needle))
                        }
                        // A malformed entry can never be satisfied — the
                        // honest reading of a condition nobody can evaluate.
                        _ => false,
                    }
                });
            (present_ok && absent_ok && contains_ok)
                .then(|| variant_name(variant))
                .flatten()
        })
        .collect()
}

fn variant_entries(spec: &DeviceSpec) -> impl Iterator<Item = &serde_yaml::Value> {
    spec.device
        .variants
        .as_ref()
        .and_then(|v| v.as_sequence())
        .into_iter()
        .flatten()
}

fn variant_name(variant: &serde_yaml::Value) -> Option<String> {
    variant
        .get("name")
        .or_else(|| variant.get("model"))
        .and_then(|n| n.as_str())
        .map(str::to_string)
}

/// Names of the `device.variants` entries whose declared device type (or an
/// alternate) appears among the SSDP targets a device answered to.
fn matched_variant_names(spec: &DeviceSpec, ssdp_targets: &[String]) -> Vec<String> {
    let Some(variants) = spec.device.variants.as_ref().and_then(|v| v.as_sequence()) else {
        return Vec::new();
    };
    variants
        .iter()
        .filter_map(|variant| {
            let identification = variant.get("identification")?;
            let mut types: Vec<&str> = identification
                .get("device_type")
                .and_then(|t| t.as_str())
                .into_iter()
                .collect();
            if let Some(alternates) = identification
                .get("alternate_device_types")
                .and_then(|a| a.as_sequence())
            {
                types.extend(alternates.iter().filter_map(|t| t.as_str()));
            }
            let hit = types
                .iter()
                .any(|t| ssdp_targets.iter().any(|s| s.eq_ignore_ascii_case(t)));
            if !hit {
                return None;
            }
            // Display name first: that is what entity `variants` lists cite
            // (the spec's own tests hold it to that), with `model` accepted
            // for a spec that scopes by model number instead.
            variant
                .get("name")
                .or_else(|| variant.get("model"))
                .and_then(|n| n.as_str())
                .map(str::to_string)
        })
        .collect()
}

/// Which of a spec's variants a BLE device in front of us could be.
///
/// `device.variants[]` lets a family spec say which model an entity belongs to,
/// and variant selection had exactly two axes: an SSDP `device_type`, and a
/// `state_probe` against a reply. A BLE device has neither, so a BLE family
/// spec narrowed to nothing and every model's entities were handed over at
/// once. That is not a cosmetic problem: seeblue-motorcycle-led and
/// leds2rave4-lunchbox-led each declare TWO lights with the SAME NAME speaking
/// DIFFERENT COMMAND DIALECTS, and the panel's name dedupe keeps whichever the
/// spec declared first — so a LEDGlowV2 was being driven with the Direct
/// dialect's frames, silently.
///
/// # The rule
///
/// A variant is a CANDIDATE when it declares at least one axis this function
/// can judge and EVERY axis it declares matches. Conjunction, not disjunction:
/// a variant that names both a name prefix and a service is claiming both, and
/// honouring only one of them would let it claim hardware it has never seen.
///
/// Then the most specific candidates win — the ones that matched the most
/// axes. This is the half that the obvious implementation gets wrong.
/// leds2rave4's SP110E declares ONLY service `ffe0`, which its SP107E sibling
/// also carries alongside a name prefix; under plain conjunction an SP107E
/// device matches both, and the two dialects are back. Counting matched axes
/// separates them, and a genuine tie keeps every tied variant, because a spec
/// that cannot tell two models apart should not have this function pretend
/// otherwise.
///
/// # When nothing matches
///
/// Empty. NOT "no variants", which would drop every scoped entity and blank a
/// device whose scan simply did not carry a name or a service list. The caller
/// treats empty as "do not narrow" and shows what it always showed, so the
/// worst case here is the behaviour that shipped before it existed.
pub fn matched_ble_variant_names(
    spec: &DeviceSpec,
    device_name: &str,
    service_uuids: &[String],
) -> Vec<String> {
    let Some(variants) = spec.device.variants.as_ref().and_then(|v| v.as_sequence()) else {
        return Vec::new();
    };

    // Both sides normalized, because the two sides spell the same UUID
    // differently and comparing the raw strings silently never matched.
    //
    // A spec writes the full 128-bit form (`0000ffe0-0000-1000-8000-
    // 00805f9b34fb`); the Dart caller folds every discovered service through
    // `normalizeUuid` before it crosses the FFI, so what arrives is `ffe0`.
    // `eq_ignore_ascii_case` between those is false, so the service axis
    // matched nothing, every variant was rejected for having a declared axis
    // it could not satisfy, and the empty result read as "do not narrow" —
    // which is the behaviour that shipped before any of this existed. Both
    // features built on this were therefore inert in the app while their
    // tests, which hand-fed the long form, stayed green.
    let found: Vec<Cow<'_, str>> = service_uuids
        .iter()
        .map(|u| crate::protocol::profiles::normalize_uuid(u))
        .collect();
    let has_service = |declared: &str| {
        let wanted = crate::protocol::profiles::normalize_uuid(declared);
        found.iter().any(|f| f.eq_ignore_ascii_case(&wanted))
    };

    let mut scored: Vec<(usize, String)> = Vec::new();
    for variant in variants {
        let Some(identification) = variant.get("identification") else {
            continue;
        };
        let mut declared = 0usize;
        let mut matched = 0usize;

        // The advertised name. `local_name_prefix` is the spelling every
        // variant in the catalogue uses; the plural is accepted because the
        // identification block one level up allows it and a spec author
        // reasonably expects the same word to mean the same thing.
        let mut prefixes: Vec<&str> = identification
            .get("local_name_prefix")
            .and_then(|p| p.as_str())
            .into_iter()
            .collect();
        if let Some(list) = identification
            .get("local_name_prefixes")
            .and_then(|p| p.as_sequence())
        {
            prefixes.extend(list.iter().filter_map(|p| p.as_str()));
        }
        if !prefixes.is_empty() {
            declared += 1;
            if prefixes.iter().any(|p| name_has_prefix(device_name, p)) {
                matched += 1;
            }
        }

        // The services the device actually carries. Discovered rather than
        // advertised, because that is what the caller has after connecting
        // and it is the richer list.
        if let Some(uuids) = identification
            .get("service_uuids")
            .and_then(|u| u.as_sequence())
        {
            let declared_uuids: Vec<&str> = uuids.iter().filter_map(|u| u.as_str()).collect();
            if !declared_uuids.is_empty() {
                declared += 1;
                if declared_uuids.iter().any(|u| has_service(u)) {
                    matched += 1;
                }
            }
        }

        if declared == 0 || matched != declared {
            continue;
        }
        // Display name first, `model` second — the same order
        // [`matched_variant_names`] uses, because entity `variants` lists cite
        // whichever the spec wrote.
        if let Some(name) = variant
            .get("name")
            .or_else(|| variant.get("model"))
            .and_then(|n| n.as_str())
        {
            scored.push((matched, name.to_string()));
        }
    }

    let Some(best) = scored.iter().map(|(score, _)| *score).max() else {
        return Vec::new();
    };
    scored
        .into_iter()
        .filter(|(score, _)| *score == best)
        .map(|(_, name)| name)
        .collect()
}

/// An entity's `variants` scoping list, or `None` when it is unscoped.
///
/// `Some(vec![])` and `None` are different on purpose, mirroring the schema:
/// an empty list would claim "applies to no model at all", and the schema
/// forbids writing one (`minItems: 1`) precisely because it always means a
/// half-deleted edit rather than an intention.
pub fn entity_variants(entity: &Entity) -> Option<Vec<String>> {
    let value = entity.extensions.get("variants")?;
    let list = value.as_sequence()?;
    Some(
        list.iter()
            .filter_map(|v| v.as_str().map(str::to_string))
            .collect(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::spec::parser::parse_device_spec;

    fn spec_with(entities: &str, services: &str) -> DeviceSpec {
        let yaml = format!(
            r#"
device:
  name: Test Device
  manufacturer: Test
  manufacturer_status: abandoned
  protocol: ble
services:
{services}
entities:
{entities}
"#
        );
        parse_device_spec(&yaml).expect("test spec should parse")
    }

    fn actions_for<'a>(spec: &'a DeviceSpec) -> Vec<ResolvedAction<'a>> {
        resolve_entity_actions(spec, &spec.entities[0])
    }

    fn roles(actions: &[ResolvedAction<'_>]) -> Vec<&'static str> {
        actions.iter().map(|a| a.role).collect()
    }

    /// An effect picked together with something else, which the light's card
    /// draws, and the two shapes no card could.
    #[test]
    fn an_effect_may_bring_its_other_settings() {
        let resolved = |template: &str, parameters: &str| {
            let spec = spec_with(
                r#"
  - name: Strip
    platform: light
    commands:
      set_effect: set_mode
"#,
                &format!(
                    r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: [write]
        commands:
          set_mode:
            description: An effect
            template: [187, {template}]
            parameters:
{parameters}
"#
                ),
            );
            actions_for(&spec)
                .iter()
                .map(|a| (a.role, a.user_params.join(","), a.min, a.max))
                .collect::<Vec<_>>()
        };
        assert_eq!(
            resolved(
                r#""{mode}", "{pad}", "{speed}""#,
                "              mode: {type: uint8, min: 0, max: 255}
              pad: {type: uint8, default: 0}
              speed: {type: uint8, min: 0, max: 255}"
            ),
            [("set_effect", "mode,speed".to_string(), None, None)]
        );
        for rest in [
            "{type: uint8}",
            "{type: bytes, max_length: 4}",
            "{type: float32, min: 0, max: 1}",
            "{type: uint8, min: 0, max: 100, scale: 0.1}",
        ] {
            assert_eq!(
                resolved(
                    r#""{mode}", "{rest}""#,
                    &format!(
                        "              mode: {{type: uint8, min: 0, max: 255}}
              rest: {rest}"
                    )
                ),
                [],
                "{rest}"
            );
        }
    }

    /// example-bulb's shape: explicit role map, fixed on/off, parameterized
    /// brightness and color.
    #[test]
    fn explicit_role_map_resolves_all_roles() {
        let spec = spec_with(
            r#"
  - name: Bulb
    platform: light
    state_characteristic: "0000fff2-0000-1000-8000-00805f9b34fb"
    commands:
      turn_on: power_on
      turn_off: power_off
      set_brightness: set_brightness
      set_color: set_color
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: [write]
        commands:
          power_on:
            description: On
            value: [204, 35, 51]
          power_off:
            description: Off
            value: [204, 36, 51]
          set_brightness:
            description: Brightness
            template: [86, "{brightness}", 170]
            parameters:
              brightness:
                type: uint8
                min: 0
                max: 100
          set_color:
            description: Color
            template: [86, "{red}", "{green}", "{blue}", 170]
            parameters:
              red: {type: uint8}
              green: {type: uint8}
              blue: {type: uint8}
"#,
        );
        let actions = actions_for(&spec);
        assert_eq!(
            roles(&actions),
            vec!["turn_on", "turn_off", "set_brightness", "set_color"]
        );

        let brightness = &actions[2];
        assert_eq!(brightness.command_name, Some("set_brightness"));
        assert_eq!(brightness.user_params, vec!["brightness"]);
        assert_eq!((brightness.min, brightness.max), (Some(0), Some(100)));

        let color = &actions[3];
        assert_eq!(color.user_params, vec!["red", "green", "blue"]);
    }

    /// A command its spec flags `advanced` must be confirmed before each send;
    /// an entity control sends on a tap. Bound to a role it resolves nothing,
    /// on every path (fixed, valued, climate), while the plain commands beside
    /// it still resolve.
    #[test]
    fn an_advanced_command_resolves_no_entity_control() {
        let services = r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: [write]
        commands:
          power_on:
            description: On
            value: [1]
          power_off:
            description: Off
            value: [0]
            advanced: true
            advanced_reason: Cuts the output.
          set_target:
            description: Target
            template: [2, "{target}"]
            advanced: true
            advanced_reason: Heats the bath.
            parameters:
              target: {type: uint8, min: 0, max: 90}
          set_mode:
            description: Mode
            template: [3, "{mode}"]
            parameters:
              mode: {type: uint8, min: 0, max: 3}
          standby:
            description: Standby
            value: [9]
"#;
        let switch = spec_with(
            r#"
  - name: Output
    platform: switch
    commands:
      turn_on: power_on
      turn_off: power_off
"#,
            services,
        );
        assert_eq!(roles(&actions_for(&switch)), vec!["turn_on"]);

        let number = spec_with(
            r#"
  - name: Target
    platform: number
    commands:
      set_value: set_target
"#,
            services,
        );
        assert!(actions_for(&number).is_empty());

        let plain_number = spec_with(
            r#"
  - name: Mode
    platform: number
    commands:
      set_value: set_mode
"#,
            services,
        );
        assert_eq!(roles(&actions_for(&plain_number)), vec!["set_value"]);

        let climate = spec_with(
            r#"
  - name: Bath
    platform: climate
    commands:
      set_temperature: set_target
      turn_on: power_on
      turn_off: power_off
"#,
            services,
        );
        assert_eq!(roles(&actions_for(&climate)), vec!["turn_on"]);

        // With nothing flagged, a climate entity gets what it binds and no
        // more: heated gear that binds a level and an off has no "on",
        // because setting a level is not turning it on.
        let level_and_off = spec_with(
            r#"
  - name: Heat Level
    platform: climate
    commands:
      set_temperature: set_mode
      turn_off: standby
"#,
            services,
        );
        assert_eq!(
            roles(&actions_for(&level_and_off)),
            vec!["set_value", "turn_off"]
        );
    }

    // ── poll (readings that have to be asked for) ──────────────────────────

    /// A request/response device's reading, in each way an entity can ask
    /// for it. `handler` is appended as a top-level key.
    fn polled_spec(binding: &str, handler: &str) -> DeviceSpec {
        spec_with(
            &format!(
                r#"
  - name: Battery
    platform: sensor
    state_characteristic: "0000fff2-0000-1000-8000-00805f9b34fb"
{binding}
{handler}
"#
            ),
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Dash
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Request
        properties: [write]
        commands:
          read_dash:
            description: Ask for the dash data
            value: [0x10, 0x01]
          read_page:
            description: Ask for one page
            template: [0x11, "{page}"]
            parameters:
              page: {type: uint8, default: 0}
          read_keys:
            description: Ask for the keys
            value: [0x12]
            advanced: true
            advanced_reason: Unlocks the dash.
      - uuid: "0000fff3-0000-1000-8000-00805f9b34fb"
        name: Sealed Request
        properties: [write]
        encryption: {algorithm: "aes-128-ccm", key_source: "session"}
        commands:
          read_sealed:
            description: Ask inside the session
            value: [0x13]
      - uuid: "0000fff2-0000-1000-8000-00805f9b34fb"
        name: Reply
        properties: [notify]
        format:
          - {offset: 0, length: 1, name: battery_percent, type: uint8}
"#,
        )
    }

    /// Either spelling names the request: `state_command: read_x` on a BLE
    /// entity (Gocycle's) or `commands: {poll: read_x}` (Anova's, the BMS's).
    /// It travels under its own role with nothing for a person to supply, and
    /// is never among the controls — nothing may offer a poll as a button.
    #[test]
    fn a_named_poll_resolves_in_either_spelling_and_is_never_a_control() {
        for binding in [
            "    state_command: read_dash",
            "    commands:\n      poll: read_dash",
        ] {
            let spec = polled_spec(binding, "");
            let poll = resolve_state_poll(&spec, &spec.entities[0])
                .unwrap_or_else(|| panic!("{binding}: the reading is polled"));
            assert_eq!(poll.role, POLL_ROLE);
            assert_eq!(poll.command_name, Some("read_dash"));
            assert!(poll.user_params.is_empty(), "a poll takes no input");
            assert!(
                actions_for(&spec).iter().all(|a| a.role != POLL_ROLE),
                "{binding}: the poll is offered as an action"
            );
        }
        // Nothing is inferred: an entity that names no request has none.
        let silent = polled_spec("", "");
        assert!(resolve_state_poll(&silent, &silent.entities[0]).is_none());
    }

    /// A poll goes out unattended and repeatedly, so it resolves only when
    /// it is safe that way: fixed bytes (a template is exactly the frame
    /// that needs a handler, defaults or not), not flagged `advanced`, on a
    /// characteristic whose transform this crate can run (Tuya BLE's session
    /// and bhyve's envelope bind polls that may not be written bare), and
    /// never under a read-only handler, whose own module is the only thing
    /// that writes to its device (InMotion binds twenty-odd).
    #[test]
    fn a_poll_that_is_not_safe_to_send_unattended_stays_unsent() {
        for (why, binding, handler) in [
            ("a template", "    commands:\n      poll: read_page", ""),
            ("advanced", "    commands:\n      poll: read_keys", ""),
            (
                "an unimplemented transform",
                "    commands:\n      poll: read_sealed",
                "",
            ),
            (
                "a read-only handler",
                "    commands:\n      poll: read_dash",
                "protocol_handler: inmotion_euc",
            ),
        ] {
            let spec = polled_spec(binding, handler);
            assert!(
                resolve_state_poll(&spec, &spec.entities[0]).is_none(),
                "{why}: resolved a poll"
            );
        }
    }

    /// A switch that declares `toggle:` resolves it as a role — and only by
    /// declaration: an undeclared command named `power_toggle` must NOT be
    /// picked up by name, because a toggle sent blind turns a sleeping
    /// device on, so the role has no fallback resolution on purpose.
    #[test]
    fn toggle_resolves_by_binding_and_never_by_name() {
        let bound = spec_with(
            r#"
  - name: Power
    platform: switch
    state_characteristic: "0000fff2-0000-1000-8000-00805f9b34fb"
    commands:
      toggle: flip
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: [write]
        commands:
          flip:
            description: Toggle power
            value: [204, 40, 51]
"#,
        );
        let actions = actions_for(&bound);
        assert_eq!(roles(&actions), vec!["toggle"]);
        assert_eq!(actions[0].command_name, Some("flip"));

        let unbound = spec_with(
            r#"
  - name: Power
    platform: switch
    state_characteristic: "0000fff2-0000-1000-8000-00805f9b34fb"
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: [write]
        commands:
          power_toggle:
            description: Toggle power
            value: [204, 40, 51]
"#,
        );
        assert!(
            roles(&actions_for(&unbound)).is_empty(),
            "an unbound power_toggle must not resolve by name"
        );
    }

    /// A role mapped onto a characteristic that takes no writes must not
    /// resolve: the control would fail at the BLE layer on every tap. No
    /// bundled spec does this — remote packs are the input being guarded.
    #[test]
    fn commands_on_an_unwritable_characteristic_resolve_nothing() {
        let spec = spec_with(
            r#"
  - name: Bulb
    platform: light
    commands:
      turn_on: power_on
      turn_off: power_off
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Notify Only
        properties: [read, notify]
        commands:
          power_on:
            description: On
            value: [1]
          power_off:
            description: Off
            value: [0]
"#,
        );
        assert!(actions_for(&spec).is_empty());
    }

    /// SwitchBot's shape: no role map; prefixed command names resolve through
    /// the suffix fallback, and `press` resolves alongside on/off.
    #[test]
    fn suffix_fallback_resolves_prefixed_commands() {
        let spec = spec_with(
            r#"
  - name: Bot Press
    platform: switch
    state_characteristic: "cba20003-224d-11e6-9fb8-0002a5d5c51b"
"#,
            r#"
  - uuid: "cba20d00-224d-11e6-9fb8-0002a5d5c51b"
    name: Bot
    characteristics:
      - uuid: "cba20002-224d-11e6-9fb8-0002a5d5c51b"
        name: Command
        properties: [write]
        commands:
          bot_press:
            description: Press
            value: [87, 1, 0]
          bot_turn_on:
            description: On
            value: [87, 1, 1]
          bot_turn_off:
            description: Off
            value: [87, 1, 2]
"#,
        );
        let actions = actions_for(&spec);
        assert_eq!(roles(&actions), vec!["turn_on", "turn_off", "press"]);
        assert_eq!(actions[0].command_name, Some("bot_turn_on"));
        assert_eq!(actions[2].command_name, Some("bot_press"));
    }

    /// elk-bledom's shape: brightness/color commands are fully defaulted
    /// besides the UI-owned params, but the on/off command has an un-defaulted
    /// `cmd` byte — so power must NOT resolve.
    #[test]
    fn undefaulted_protocol_param_disqualifies_command() {
        let spec = spec_with(
            r#"
  - name: LED Strip
    platform: light
    state_characteristic: "0000fff4-0000-1000-8000-00805f9b34fb"
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff3-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: [write]
        commands:
          set_rgb_color:
            description: Color
            template: [126, "{seq}", 5, 3, "{red}", "{green}", "{blue}", "{flag}", 239]
            parameters:
              seq: {type: uint8, default: 0}
              red: {type: uint8}
              green: {type: uint8}
              blue: {type: uint8}
              flag: {type: uint8, default: 0}
          set_brightness:
            description: Brightness
            template: [126, "{seq}", 1, "{brightness}", "{light_mode}", 0, 0, "{flag}", 239]
            parameters:
              seq: {type: uint8, default: 0}
              brightness: {type: uint8, min: 0, max: 100}
              light_mode: {type: uint8, default: 255}
              flag: {type: uint8, default: 0}
          set_light_on_off:
            description: Power, but the command byte varies by app version.
            template: [126, "{seq}", "{cmd}", "{state}", 255, 255, 255, "{flag}", 239]
            parameters:
              seq: {type: uint8, default: 0}
              cmd: {type: uint8}
              state: {type: uint8}
              flag: {type: uint8, default: 0}
"#,
        );
        let actions = actions_for(&spec);
        // No power: set_light_on_off's `cmd`/`state` have no defaults and are
        // not part of any role vocabulary.
        assert_eq!(roles(&actions), vec!["set_brightness", "set_color"]);
        assert_eq!((actions[0].min, actions[0].max), (Some(0), Some(100)));
    }

    /// govee-h5080's shape: a stateless switch whose on/off commands are
    /// `encoding: bytes` + `payload.bytes`.
    #[test]
    fn payload_bytes_commands_resolve_for_switch() {
        let spec = spec_with(
            r#"
  - name: Plug Outlet
    platform: switch
    commands:
      turn_on: turn_on
      turn_off: turn_off
"#,
            r#"
  - uuid: "00010203-0405-0607-0809-0a0b0c0d1910"
    name: Control
    characteristics:
      - uuid: "00010203-0405-0607-0809-0a0b0c0d2b11"
        name: Control Write
        properties: [write_without_response]
        commands:
          turn_on:
            description: On
            encoding: bytes
            payload:
              bytes: [51, 1, 1, 205]
          turn_off:
            description: Off
            encoding: bytes
            payload:
              bytes: [51, 1, 0, 204]
"#,
        );
        let actions = actions_for(&spec);
        assert_eq!(roles(&actions), vec!["turn_on", "turn_off"]);
    }

    /// ember's switch shape: the role map carries prose, not command names.
    /// Prose proves nothing, and with no conventionally-named commands either,
    /// no action resolves.
    #[test]
    fn prose_role_binding_resolves_nothing() {
        let spec = spec_with(
            r#"
  - name: Temperature Control
    platform: switch
    state_characteristic: "fc540003-236c-4c94-8fa9-944a3e5353fa"
    commands:
      turn_off: set target temp raw to 0x0000
      turn_on: restore previous nonzero target temperature
"#,
            r#"
  - uuid: "fc543622-236c-4c94-8fa9-944a3e5353fa"
    name: Ember
    characteristics:
      - uuid: "fc540003-236c-4c94-8fa9-944a3e5353fa"
        name: Target Temperature
        properties: [read, write]
        commands:
          set_target_temp:
            description: Set target
            template: ["{temp_low}", "{temp_high}"]
            parameters:
              temp_low: {type: uint8}
              temp_high: {type: uint8}
"#,
        );
        assert!(actions_for(&spec).is_empty());
    }

    /// An explicit binding to a command that exists but is not sendable
    /// (protobuf) must not fall back to some other command — the author said
    /// which command serves the role.
    #[test]
    fn explicit_binding_to_unsendable_command_does_not_fall_back() {
        let spec = spec_with(
            r#"
  - name: Tip Over Flash
    platform: switch
    commands:
      turn_on: set_tipover
      turn_off: set_tipover
"#,
            r#"
  - uuid: "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
    name: NUS
    characteristics:
      - uuid: "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
        name: RX
        properties: [write]
        commands:
          set_tipover:
            description: Tip-over flash (protobuf)
            setting_id: SETTING_TIPOVER
          turn_on:
            description: A decoy that must not be picked.
            value: [1]
"#,
        );
        assert!(actions_for(&spec).is_empty());
    }

    /// A fixed command can serve on/off but never a color role: user input
    /// cannot flow into fixed bytes (xkglow's `set_rgb_color` declares both
    /// `value` and parameters; the parser drops `value` when a `template` is
    /// also declared, so the template wins — see `prefer_template_over_value`).
    #[test]
    fn fixed_command_serves_power_but_not_color() {
        let spec = spec_with(
            r#"
  - name: LEDs
    platform: light
    commands:
      turn_on: set_rgb_color
      set_color: set_rgb_color
"#,
            r#"
  - uuid: "458a7133-0001-4e37-a4a4-5d8492586977"
    name: Control
    characteristics:
      - uuid: "458a7133-0002-4e37-a4a4-5d8492586977"
        name: Write
        properties: [write]
        commands:
          set_rgb_color:
            description: Fixed white
            value: [1, 255, 255, 255]
"#,
        );
        let actions = actions_for(&spec);
        assert_eq!(roles(&actions), vec!["turn_on"]);
    }

    /// A `command_characteristic` restricts the search: a same-named command
    /// on another characteristic must not resolve.
    #[test]
    fn command_characteristic_restricts_search() {
        let spec = spec_with(
            r#"
  - name: Grow Light
    platform: light
    state_characteristic: "0000ff01-0000-1000-8000-00805f9b34fb"
    command_characteristic: "0000ff02-0000-1000-8000-00805f9b34fb"
"#,
            r#"
  - uuid: "0000ff00-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000ff01-0000-1000-8000-00805f9b34fb"
        name: Status
        properties: [read, notify]
        commands:
          turn_on:
            description: Wrong characteristic
            value: [1]
      - uuid: "0000ff02-0000-1000-8000-00805f9b34fb"
        name: Command
        properties: [write]
"#,
        );
        assert!(actions_for(&spec).is_empty());
    }

    /// A bound role is honoured even when its command sits on another
    /// characteristic: a climate entity's `command_characteristic` is its
    /// setpoint, while its on/off bindings name commands on the Power
    /// characteristic beside it.
    #[test]
    fn an_explicit_binding_finds_a_command_on_another_characteristic() {
        let spec = spec_with(
            r#"
  - name: Heater
    platform: climate
    state_characteristic: "0000ff02-0000-1000-8000-00805f9b34fb"
    command_characteristic: "0000ff02-0000-1000-8000-00805f9b34fb"
    commands:
      set_temperature: set_temperature
      turn_on: turn_on
      turn_off: turn_off
"#,
            r#"
  - uuid: "0000ff00-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000ff01-0000-1000-8000-00805f9b34fb"
        name: Power
        properties: [write]
        commands:
          turn_on:
            description: On
            value: [1]
          turn_off:
            description: Off
            value: [0]
      - uuid: "0000ff02-0000-1000-8000-00805f9b34fb"
        name: Setpoint
        properties: [read, write]
        commands:
          set_temperature:
            description: Set
            template: ["{temperature}"]
            parameters:
              temperature: {type: uint8, min: 0, max: 100}
        format:
          - offset: 0
            length: 1
            name: temperature
            type: uint8
"#,
        );
        let actions = actions_for(&spec);
        let on = actions
            .iter()
            .find(|a| a.role == "turn_on")
            .expect("turn_on resolves");
        assert_eq!(
            on.characteristic.uuid,
            "0000ff01-0000-1000-8000-00805f9b34fb"
        );
        assert!(actions.iter().any(|a| a.role == "turn_off"));
        assert!(actions.iter().any(|a| a.role == "set_value"));
    }

    /// With the bound name on two other characteristics, the one in the
    /// entity's own service is meant; with both elsewhere, neither is picked.
    #[test]
    fn a_bound_command_is_never_picked_from_several() {
        let power = |id: &str| {
            format!(
                r#"      - uuid: "0000{id}-0000-1000-8000-00805f9b34fb"
        name: Power
        properties: [write]
        commands: {{turn_on: {{description: On, value: [1]}}}}
"#
            )
        };
        let service = |id: &str, characteristics: &str| {
            format!(
                "  - uuid: \"0000{id}-0000-1000-8000-00805f9b34fb\"\n    name: S\n    characteristics:\n{characteristics}"
            )
        };
        let setpoint = "      - {uuid: \"0000ff02-0000-1000-8000-00805f9b34fb\", name: Set, properties: [write]}\n";
        let found = |services: String| {
            let spec = spec_with(
                r#"
  - name: Heater
    platform: climate
    command_characteristic: "0000ff02-0000-1000-8000-00805f9b34fb"
    commands: {turn_on: turn_on}
"#,
                &services,
            );
            actions_for(&spec)
                .first()
                .map(|a| a.characteristic.uuid[4..8].to_string())
        };
        let other = service("aa00", &power("aa01"));
        let own = service("ff00", &(power("ff01") + setpoint));
        assert_eq!(found(other.clone() + &own).as_deref(), Some("ff01"));
        let third = service("bb00", &power("bb01"));
        let bare = service("ff00", setpoint);
        assert_eq!(found(other.clone() + &bare).as_deref(), Some("aa01"));
        assert_eq!(found(other + &third + &bare), None);
    }

    /// ember's LED shape: the color command packs brightness into the same
    /// write; `brightness` rides along as a user param without its own
    /// `set_brightness` action.
    #[test]
    fn color_command_may_carry_brightness() {
        let spec = spec_with(
            r#"
  - name: LED
    platform: light
    commands:
      set_color: set_led_color
"#,
            r#"
  - uuid: "fc543622-236c-4c94-8fa9-944a3e5353fa"
    name: Ember
    characteristics:
      - uuid: "fc540014-236c-4c94-8fa9-944a3e5353fa"
        name: LED Color
        properties: [read, write]
        commands:
          set_led_color:
            description: Set LED color
            template: ["{red}", "{green}", "{blue}", "{brightness}"]
            parameters:
              red: {type: uint8}
              green: {type: uint8}
              blue: {type: uint8}
              brightness: {type: uint8}
"#,
        );
        let actions = actions_for(&spec);
        assert_eq!(roles(&actions), vec!["set_color"]);
        assert_eq!(
            actions[0].user_params,
            vec!["red", "green", "blue", "brightness"]
        );
    }

    /// A colour said as hue, saturation and value is a colour too; a hue on
    /// its own is not enough of one to draw a colour picker for.
    #[test]
    fn color_command_may_take_hue_and_saturation() {
        let resolved = |template: &str| {
            let spec = spec_with(
                r#"
  - name: Light
    platform: light
    commands:
      set_color: set_hsv
"#,
                &format!(
                    r#"
  - uuid: "0000ff01-0000-1000-8000-00805f9b34fb"
    name: Light
    characteristics:
      - uuid: "0000ff02-0000-1000-8000-00805f9b34fb"
        name: Command
        properties: [write]
        commands:
          set_hsv:
            description: Set the colour
            template: {template}
            parameters:
              hue: {{type: uint8, min: 0, max: 120}}
              saturation: {{type: uint8, min: 0, max: 100}}
              value: {{type: uint8, min: 0, max: 100}}
"#
                ),
            );
            actions_for(&spec)
                .iter()
                .flat_map(|a| a.user_params.iter().map(|p| p.to_string()))
                .collect::<Vec<_>>()
        };
        assert_eq!(
            resolved(r#"[1, "{hue}", "{saturation}", "{value}"]"#),
            ["hue", "saturation", "value"]
        );
        assert!(resolved(r#"[1, "{hue}"]"#).is_empty());
    }

    /// A Hue bulb takes CIE x and y, under a name nothing binds. Half a colour
    /// is still none.
    #[test]
    fn color_command_may_take_xy_without_a_binding() {
        let resolved = |template: &str| {
            let spec = spec_with(
                r#"
  - name: Light
    platform: light
"#,
                &format!(
                    r#"
  - uuid: "0000ff01-0000-1000-8000-00805f9b34fb"
    name: Light
    characteristics:
      - uuid: "0000ff02-0000-1000-8000-00805f9b34fb"
        name: Colour
        properties: [write]
        commands:
          set_color_xy:
            description: Set the colour
            template: {template}
            parameters:
              x: {{type: uint16, min: 0, max: 65535}}
              y: {{type: uint16, min: 0, max: 65535}}
"#
                ),
            );
            actions_for(&spec)
                .iter()
                .map(|a| (a.role, a.user_params.join(",")))
                .collect::<Vec<_>>()
        };
        assert_eq!(
            resolved(r#"["{x}", "{y}"]"#),
            [("set_color", "x,y".to_string())]
        );
        assert!(resolved(r#"["{x}"]"#).is_empty());
    }

    // ── set_value (number / climate setpoints) ─────────────────────────────

    /// Gerbing's shape: no commands anywhere, but the entity nominates a
    /// writable characteristic whose format is a single field.
    #[test]
    fn direct_write_resolves_when_the_entity_nominates_a_writable_field() {
        let spec = spec_with(
            r#"
  - name: Heat Level 1
    platform: number
    unit: "%"
    min: 0
    max: 100
    step: 1
    state_characteristic: "90759319-1668-44da-9ef3-492d593bd1e5"
    command_characteristic: "90759319-1668-44da-9ef3-492d593bd1e5"
"#,
            r#"
  - uuid: "0313fb4e-198b-4f64-a883-52b218c10ccc"
    name: Heat Service
    characteristics:
      - uuid: "90759319-1668-44da-9ef3-492d593bd1e5"
        name: Heat Channel 1
        properties: [read, write]
        format:
          - offset: 0
            length: 1
            name: heat_percent
            type: uint8
            unit: "%"
"#,
        );
        let actions = actions_for(&spec);
        assert_eq!(roles(&actions), vec!["set_value"]);
        let action = &actions[0];
        assert_eq!(
            action.command_name, None,
            "a direct write has no command to name"
        );
        assert_eq!(
            action.characteristic.uuid,
            "90759319-1668-44da-9ef3-492d593bd1e5"
        );
        // Identity transform: the raw byte already is the percentage.
        let transform = setpoint_transform(&spec, &spec.entities[0], action);
        assert_eq!(transform, ValueTransform::IDENTITY);
    }

    /// A nominated characteristic that is read-only must not resolve: the
    /// entity would render a control that cannot possibly land.
    #[test]
    fn direct_write_requires_a_writable_characteristic() {
        let spec = spec_with(
            r#"
  - name: Heat Level
    platform: number
    command_characteristic: "90759319-1668-44da-9ef3-492d593bd1e5"
"#,
            r#"
  - uuid: "0313fb4e-198b-4f64-a883-52b218c10ccc"
    name: Heat Service
    characteristics:
      - uuid: "90759319-1668-44da-9ef3-492d593bd1e5"
        name: Heat Channel 1
        properties: [read]
        format:
          - offset: 0
            length: 1
            name: heat_percent
            type: uint8
"#,
        );
        assert!(actions_for(&spec).is_empty());
    }

    /// Two format fields make the byte layout ambiguous — which one the
    /// setpoint belongs to would be a guess.
    #[test]
    fn direct_write_requires_a_single_format_field() {
        let spec = spec_with(
            r#"
  - name: Heat Level
    platform: number
    command_characteristic: "90759319-1668-44da-9ef3-492d593bd1e5"
"#,
            r#"
  - uuid: "0313fb4e-198b-4f64-a883-52b218c10ccc"
    name: Heat Service
    characteristics:
      - uuid: "90759319-1668-44da-9ef3-492d593bd1e5"
        name: Heat Channel 1
        properties: [read, write]
        format:
          - offset: 0
            length: 1
            name: channel
            type: uint8
          - offset: 1
            length: 1
            name: heat_percent
            type: uint8
"#,
        );
        assert!(actions_for(&spec).is_empty());
    }

    /// A field that is only part of the value: the number alone would be a
    /// frame the device does not know.
    #[test]
    fn direct_write_requires_the_field_to_be_the_whole_value() {
        let resolves = |field: &str, more: &str| {
            let spec = spec_with(
                r#"
  - name: Heat Level
    platform: number
    command_characteristic: "0000fff7-0000-1000-8000-00805f9b34fb"
"#,
                &format!(
                    r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Heat Service
    characteristics:
      - uuid: "0000fff7-0000-1000-8000-00805f9b34fb"
        name: Heat
        properties: [read, write]
        format: [{{length: 1, name: heat, type: uint8, {field}}}]
        {more}
"#
                ),
            );
            !actions_for(&spec).is_empty()
        };
        assert!(resolves("offset: 0", ""));
        assert!(!resolves("offset: 2", ""));
        assert!(!resolves("offset: 0, mask: 15", ""));
        assert!(!resolves(
            "offset: 0",
            "format_match: {offset: 1, value: 65}"
        ));
    }

    /// Without an explicit `command_characteristic` nothing resolves: writing
    /// to a characteristic the author never nominated is not ours to infer.
    #[test]
    fn direct_write_requires_an_explicit_command_characteristic() {
        let spec = spec_with(
            r#"
  - name: Heat Level
    platform: number
    state_characteristic: "90759319-1668-44da-9ef3-492d593bd1e5"
"#,
            r#"
  - uuid: "0313fb4e-198b-4f64-a883-52b218c10ccc"
    name: Heat Service
    characteristics:
      - uuid: "90759319-1668-44da-9ef3-492d593bd1e5"
        name: Heat Channel 1
        properties: [read, write]
        format:
          - offset: 0
            length: 1
            name: heat_percent
            type: uint8
"#,
        );
        assert!(actions_for(&spec).is_empty());
    }

    /// A command whose template has exactly one un-defaulted parameter is
    /// unambiguous: that parameter takes the setpoint.
    #[test]
    fn command_with_one_undefaulted_param_resolves_as_setpoint() {
        let spec = spec_with(
            r#"
  - name: Target Temperature
    platform: number
    unit: C
    state_characteristic: "0000fff2-0000-1000-8000-00805f9b34fb"
    commands:
      set_value: set_target
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: [write]
        commands:
          set_target:
            description: Set target temperature
            template: [170, "{seq}", "{target}", 85]
            parameters:
              seq: {type: uint8, default: 0}
              target:
                type: uint8
                min: 0
                max: 60
                scale: 0.5
                value_offset: 10
      - uuid: "0000fff2-0000-1000-8000-00805f9b34fb"
        name: Status
        properties: [read, notify]
        format:
          - offset: 0
            length: 1
            name: target_raw
            type: uint8
"#,
        );
        let actions = actions_for(&spec);
        assert_eq!(roles(&actions), vec!["set_value"]);
        let action = &actions[0];
        assert_eq!(action.command_name, Some("set_target"));
        assert_eq!(action.user_params, vec!["target"]);

        // The parameter's own semantics win over the state field's.
        let transform = setpoint_transform(&spec, &spec.entities[0], action);
        assert_eq!(transform.scale, 0.5);
        assert_eq!(transform.value_offset, 10.0);
        // 25 °C -> raw 30, and back again.
        assert_eq!(transform.encode(25.0), Some(30.0));
        assert_eq!(transform.decode(30.0), 25.0);
    }

    /// Ember's shape: the target is split across two un-defaulted byte
    /// parameters, and the characteristic's format says they are one
    /// little-endian uint16. With no such format the order is a guess, and it
    /// must not resolve.
    #[test]
    fn a_value_split_into_bytes_resolves_only_when_the_format_joins_them() {
        let with = |format: &str| {
            spec_with(
                r#"
  - name: Target Temperature
    platform: number
    unit: C
    min: 49
    max: 63
    state_characteristic: "fc540003-236c-4c94-8fa9-944a3e5353fa"
    state_mapping:
      value: target_temp_raw
      scale: 0.01
    commands:
      set_value: set_target_temp
"#,
                &format!(
                    r#"
  - uuid: "fc543622-236c-4c94-8fa9-944a3e5353fa"
    name: Ember
    characteristics:
      - uuid: "fc540003-236c-4c94-8fa9-944a3e5353fa"
        name: Target Temperature
        properties: [read, write]
        commands:
          set_target_temp:
            description: Set target temperature
            template: ["{{temp_low}}", "{{temp_high}}"]
            parameters:
              temp_low: {{type: uint8, min: 0, max: 255}}
              temp_high: {{type: uint8, min: 0, max: 255}}
{format}"#
                ),
            )
        };
        let field = |name: &str, offset: u8, kind: &str| {
            let length = if kind == "uint16" { 2 } else { 1 };
            format!(
                "          - {{offset: {offset}, length: {length}, name: {name}, type: {kind}, \
                 scale: 0.01}}\n"
            )
        };

        let whole = with(&format!(
            "        format:\n{}",
            field("target_temp_raw", 0, "uint16")
        ));
        let actions = actions_for(&whole);
        assert_eq!(actions.len(), 1);
        assert_eq!(actions[0].command_name, None, "written as the field");
        let transform = setpoint_transform(&whole, &whole.entities[0], &actions[0]);
        assert_eq!(transform.encode(56.5), Some(5650.0), "scaled once");

        for unstated in [
            String::new(),
            format!("        format:\n{}", field("low", 0, "uint8")),
            format!(
                "        format:\n{}{}",
                field("low", 0, "uint8"),
                field("high", 1, "uint8")
            ),
        ] {
            assert!(actions_for(&with(&unstated)).is_empty(), "{unstated}");
        }
    }

    /// A default says what to send when nobody says; a binding is somebody
    /// saying. Two of them is still a guess.
    #[test]
    fn a_bound_command_takes_the_value_its_one_default_stands_in_for() {
        let with = |binding: &str, auto: &str| {
            spec_with(
                &format!(
                    "\n  - {{name: Level, platform: number, command_characteristic: \"fff1\", \
                     commands: {{set_value: {binding}}}}}\n"
                ),
                &format!(
                    r#"
  - uuid: "fff0"
    name: S
    characteristics:
      - uuid: "fff1"
        name: C
        properties: [write]
        commands:
          put:
            description: Set the level
            template: [1, "{{level}}", "{{auto}}"]
            parameters:
              level: {{type: uint8, min: 0, max: 42, default: 42}}
              auto: {{type: uint8, {auto}}}
"#
                ),
            )
        };
        let fixed = with("{command: put, values: {auto: 0}}", "default: 1");
        let actions = actions_for(&fixed);
        assert_eq!(actions[0].user_params, ["level"]);
        assert_eq!(actions[0].fixed_values, [("auto".to_string(), 0.0)]);
        assert_eq!((actions[0].min, actions[0].max), (Some(0), Some(42)));

        assert!(actions_for(&with("put", "default: 1")).is_empty());
        // The encoder fills a checksum itself, so it is not a second one.
        assert_eq!(actions_for(&with("put", "auto: checksum")).len(), 1);
    }

    /// With no parameter-level semantics, the entity's own `state_mapping`
    /// scale describes the value — it is the entity layer's statement about
    /// what its number means.
    #[test]
    fn entity_scale_supplies_the_transform_when_the_parameter_is_bare() {
        let spec = spec_with(
            r#"
  - name: Target Temperature
    platform: number
    unit: C
    state_characteristic: "0000fff2-0000-1000-8000-00805f9b34fb"
    state_mapping:
      value: target_raw
      scale: 0.01
    commands:
      set_value: set_target
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Write
        properties: [write]
        commands:
          set_target:
            description: Set target
            template: ["{target}"]
            parameters:
              target: {type: uint16, min: 0, max: 10000}
      - uuid: "0000fff2-0000-1000-8000-00805f9b34fb"
        name: Status
        properties: [read]
        format:
          - offset: 0
            length: 2
            name: target_raw
            type: uint16
            scale: 0.01
"#,
        );
        let actions = actions_for(&spec);
        let transform = setpoint_transform(&spec, &spec.entities[0], &actions[0]);
        assert_eq!(transform.scale, 0.01);
        assert_eq!(transform.encode(55.0), Some(5500.0));
    }

    /// A `scale: 0` cannot be inverted, so encoding refuses rather than
    /// substituting 1.0 and writing a number nobody chose.
    #[test]
    fn zero_scale_is_not_invertible() {
        let transform = ValueTransform {
            scale: 0.0,
            value_offset: 5.0,
        };
        assert_eq!(transform.encode(10.0), None);
    }

    /// A characteristic-level transform disqualifies every command on it,
    /// even one whose own bytes are perfectly encodable. The obstacle lives a
    /// level above the command, which is exactly the case the command-level
    /// encoding gate cannot see.
    #[test]
    fn characteristic_transforms_disqualify_otherwise_sendable_commands() {
        for transform in [
            "encryption:\n          algorithm: aes-128-ecb",
            "framing:\n          length_prefix: true",
        ] {
            let spec = spec_with(
                r#"
  - name: Mask Display
    platform: light
    commands:
      set_brightness: set_brightness
"#,
                &format!(
                    r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Command
        properties: [write]
        {transform}
        commands:
          set_brightness:
            description: Brightness
            template: [6, "{{brightness}}"]
            parameters:
              brightness: {{type: uint8, min: 0, max: 255}}
"#
                ),
            );
            assert!(
                actions_for(&spec).is_empty(),
                "a command on a {transform:?} characteristic must not resolve"
            );
        }
    }

    /// A complete static block and a stated padding are the case the gate lets
    /// through, for a command. The test above covers the incomplete block.
    #[test]
    fn a_complete_static_key_lets_a_command_resolve() {
        let mut spec = spec_with(
            r#"
  - name: Mask Display
    platform: light
    commands:
      set_brightness: set_brightness
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Command
        properties: [write]
        encryption:
          algorithm: "aes-128-ecb"
          key_derivation: "static"
          static_key: "34522a5b7a6e492c08090a9d8d2a23f8"
          padding: "zero"
        commands:
          set_brightness:
            description: Brightness
            template: [6, "{brightness}"]
            parameters:
              brightness: {type: uint8, min: 0, max: 255}
"#,
        );
        assert_eq!(actions_for(&spec).len(), 1);

        // Derived keys do not.
        let block = spec.services[0].characteristics[0]
            .encryption
            .as_mut()
            .unwrap();
        block["key_derivation"] = "device-specific".into();
        assert!(actions_for(&spec).is_empty());
    }

    /// The same gate applies to a direct write: the value would land as the
    /// wrong bytes just as surely as a command would.
    #[test]
    fn characteristic_transforms_disqualify_direct_writes() {
        let spec = spec_with(
            r#"
  - name: Heat Level
    platform: number
    command_characteristic: "0000fff1-0000-1000-8000-00805f9b34fb"
"#,
            r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Control
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Command
        properties: [read, write]
        encryption:
          algorithm: "aes-128-ecb"
          key_derivation: "static"
          static_key: "34522a5b7a6e492c08090a9d8d2a23f8"
          padding: "zero"
        format:
          - offset: 0
            length: 1
            name: heat_percent
            type: uint8
"#,
        );
        assert!(
            actions_for(&spec).is_empty(),
            "even a key this build can run: a bare value is not a command block"
        );
    }

    /// A SEEBlue envelope carries the protocol id a command states, so a command
    /// without one, and a direct write, have nothing to put there.
    #[test]
    fn the_seeblue_envelope_needs_a_commands_protocol_id() {
        let services = |protocol_id: &str| {
            format!(
                r#"
  - uuid: "0000ffe5-0000-1000-8000-00805f9b34fb"
    name: Data
    characteristics:
      - uuid: "0000ffe9-0000-1000-8000-00805f9b34fb"
        name: TX
        properties: [write]
        framing:
          scheme: "seeblue_envelope"
        format:
          - offset: 0
            length: 1
            name: level
            type: uint8
        commands:
          set_brightness:
            description: Brightness
            {protocol_id}
            template: [2, "{{brightness}}"]
            parameters:
              brightness: {{type: uint8, min: 0, max: 255}}
"#
            )
        };
        let light = r#"
  - name: Light
    platform: light
    commands:
      set_brightness: set_brightness
"#;
        assert_eq!(
            actions_for(&spec_with(light, &services("protocol_id: 1"))).len(),
            1
        );
        assert!(actions_for(&spec_with(light, &services(""))).is_empty());
        assert!(actions_for(&spec_with(light, &services("protocol_id: 300"))).is_empty());

        let direct = r#"
  - name: Level
    platform: number
    command_characteristic: "0000ffe9-0000-1000-8000-00805f9b34fb"
"#;
        assert!(actions_for(&spec_with(direct, &services("protocol_id: 1"))).is_empty());
    }

    /// The Orba's BLE-MIDI framing is executed, but only as SEVERAL ordered
    /// writes. A press goes out through `encode_command_writes`, so a switch
    /// resolves; a setpoint goes out through the single-write encoder, which
    /// refuses the scheme, and a direct write has no command to frame. Those
    /// two would be controls that can only fail.
    #[test]
    fn a_multi_write_framing_scheme_disqualifies_setpoints() {
        let services = r#"
  - uuid: "03b80e5a-ede8-4b33-a751-6ce34ec4c700"
    name: MIDI
    characteristics:
      - uuid: "7772e5db-3868-4112-a1a9-f2669d106bf3"
        name: MIDI I/O
        properties: [write, notify]
        framing:
          scheme: "orba_sysex_ble_midi"
          max_chunk_size: 20
        commands:
          transport_play:
            description: Play
            value: [0x03, 0x07, 0x00, 0x02, 0x05]
          transport_pause:
            description: Pause
            value: [0x03, 0x07, 0x00, 0x02, 0x06]
          set_tempo:
            description: Tempo
            template: [0x03, 0x07, 0x00, 0x07, "{tempo}"]
            parameters:
              tempo: {type: uint16, endianness: big, min: 1, max: 65535}
        format:
          - offset: 0
            length: 1
            name: level
            type: uint8
"#;
        let transport = r#"
  - name: Transport
    platform: switch
    commands:
      turn_on: transport_play
      turn_off: transport_pause
"#;
        let spec = spec_with(transport, services);
        assert_eq!(roles(&actions_for(&spec)), vec!["turn_on", "turn_off"]);
        for entity in [
            r#"
  - name: Tempo
    platform: number
    commands:
      set_value: set_tempo
"#,
            r#"
  - name: Level
    platform: number
    command_characteristic: "7772e5db-3868-4112-a1a9-f2669d106bf3"
"#,
        ] {
            let spec = spec_with(entity, services);
            assert!(
                roles(&actions_for(&spec)).is_empty(),
                "a setpoint on a multi-write characteristic must not resolve: {entity}"
            );
        }

        // A scheme that frames a packet into ONE write is no obstacle: the
        // gate is about the write count, not about framing as such.
        let single = services.replace("orba_sysex_ble_midi", "daniao_fragment");
        let spec = spec_with(transport, &single);
        assert_eq!(roles(&actions_for(&spec)), vec!["turn_on", "turn_off"]);
    }

    /// The mapping form on a valued role: the binding fixes some parameters
    /// and the one left over is the user's.
    #[test]
    fn a_valued_role_takes_the_values_its_binding_fixes() {
        let services = r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Mood
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Command
        properties: [write]
        commands:
          set_mood:
            description: Mood
            template: [0x23, "{mode}", "{kind}", "{value}"]
            parameters:
              mode: {type: uint8}
              kind: {type: uint8}
              value: {type: uint8, min: 0, max: 100}
"#;
        let entity = |values: &str| {
            format!(
                r#"
  - name: Fullness
    platform: number
    commands:
      set_value: {{command: set_mood, values: {values}}}
"#
            )
        };
        let spec = spec_with(&entity("{mode: 1, kind: 3}"), services);
        let actions = actions_for(&spec);
        assert_eq!(roles(&actions), vec!["set_value"]);
        assert_eq!(actions[0].user_params, vec!["value"]);
        assert_eq!(actions[0].max, Some(100));
        assert_eq!(
            actions[0].fixed_values,
            vec![("mode".to_string(), 1.0), ("kind".to_string(), 3.0)]
        );

        // Two blanks left, or a value for a parameter the command has not got.
        for unusable in ["{mode: 1}", "{mode: 1, kind: 3, colour: 4}"] {
            let spec = spec_with(&entity(unusable), services);
            assert!(actions_for(&spec).is_empty(), "{unusable}");
        }
    }

    /// One power key bound to both On and Off is a toggle, not a switch.
    #[test]
    fn a_power_pair_that_is_one_command_resolves_a_toggle() {
        let services = r#"
  - uuid: "0000fff0-0000-1000-8000-00805f9b34fb"
    name: Strip
    characteristics:
      - uuid: "0000fff1-0000-1000-8000-00805f9b34fb"
        name: Command
        properties: [write]
        commands:
          power_key: {description: Power, value: [0x38, 0xAA, 0x83]}
"#;
        let entity = r#"
  - name: Strip
    platform: light
    commands: {turn_on: power_key, turn_off: power_key}
"#;
        let spec = spec_with(entity, services);
        assert_eq!(roles(&actions_for(&spec)), vec!["toggle"]);
    }

    /// Sensors and unknown platforms resolve nothing — their rendering is
    /// unchanged by this module.
    #[test]
    fn non_control_platforms_resolve_nothing() {
        let spec = spec_with(
            r#"
  - name: Battery
    platform: sensor
    state_characteristic: "00002a19-0000-1000-8000-00805f9b34fb"
"#,
            r#"
  - uuid: "0000180f-0000-1000-8000-00805f9b34fb"
    name: Battery
    characteristics:
      - uuid: "00002a19-0000-1000-8000-00805f9b34fb"
        name: Battery Level
        properties: [read]
        commands:
          turn_on:
            description: Nonsense on a battery, but present to prove the
              platform gate.
            value: [1]
"#,
        );
        assert!(actions_for(&spec).is_empty());
    }

    // ── The network path's transport gates ───────────────────────────────

    /// A miniature network spec: one stateless button per command shape.
    fn network_spec(commands: &str) -> DeviceSpec {
        let yaml = format!(
            r#"
device:
  name: Test Remote
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
{commands}
entities:
  - name: Press Me
    platform: button
    commands:
      press: press_me
"#
        );
        parse_device_spec(&yaml).expect("test spec should parse")
    }

    /// A stateless `button` is on the network surface — the one platform the
    /// where-is-your-state rule excuses — and resolves its press over HTTP.
    #[test]
    fn a_button_resolves_a_press_with_no_state() {
        let spec = network_spec(
            r#"
  press_me:
    description: Fixed HTTP invocation.
    transport: http
    method: POST
    path: /keypress/Select
"#,
        );
        let entities = network_entities(&spec);
        assert_eq!(entities.len(), 1, "the button must be on the surface");
        let actions = resolve_network_actions(&spec, entities[0]);
        assert_eq!(actions.len(), 1);
        assert_eq!(actions[0].role, "press");
    }

    /// A role binding that names no declared command (prose, a typo) proves
    /// nothing, on the network side as on BLE: the next alias still gets its
    /// turn. The old `find_map(command_for_role)?` stopped at `turn_on: see
    /// notes` and dropped the role although `power_on` named a real command.
    #[test]
    fn a_prose_binding_does_not_hide_a_later_alias_on_the_network_path() {
        let yaml = r#"
device:
  name: Test Plug
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  relay_on:
    description: Fixed HTTP invocation.
    transport: http
    method: POST
    path: /relay/on
entities:
  - name: Power
    platform: switch
    state_topic: /json/state
    commands:
      turn_on: see the vendor notes
      power_on: relay_on
"#;
        let spec = parse_device_spec(yaml).expect("test spec should parse");
        let actions = resolve_network_actions(&spec, &spec.entities[0]);
        let on: Vec<_> = actions.iter().filter(|a| a.role == "turn_on").collect();
        assert_eq!(on.len(), 1, "power_on names a real command: {actions:?}");
        assert_eq!(on[0].command_name, "relay_on");
    }

    /// A network command its spec flags `advanced` resolves no entity
    /// control, as on BLE: the spec asks for a confirmation each send, and a
    /// switch or slider sends on a tap. The plain command beside it resolves.
    #[test]
    fn an_advanced_network_command_resolves_no_entity_control() {
        let yaml = r#"
device:
  name: Test Charger
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  start:
    description: Starts charging.
    transport: http
    method: POST
    path: /override
    body: '{"state":"active"}'
    advanced: true
    advanced_reason: Starts mains charging.
  stop:
    description: Stops charging.
    transport: http
    method: POST
    path: /override
    body: '{"state":"disabled"}'
    advanced: false
  set_current:
    description: Sets the current.
    transport: http
    method: POST
    path: /override
    body: '{"charge_current":{amps}}'
    parameters:
      amps: {type: integer, min: 6, max: 48}
    advanced: true
    advanced_reason: Changes the mains current limit.
entities:
  - name: Charging
    platform: switch
    state_topic: /status
    commands:
      turn_on: start
      turn_off: stop
  - name: Current Limit
    platform: number
    state_topic: /status
    commands:
      set_value: set_current
"#;
        let spec = parse_device_spec(yaml).expect("test spec should parse");
        assert!(spec.commands["start"].advanced);
        assert_eq!(
            spec.commands["start"].advanced_reason.as_deref(),
            Some("Starts mains charging.")
        );
        let switch: Vec<_> = resolve_network_actions(&spec, &spec.entities[0])
            .iter()
            .map(|a| a.role)
            .collect();
        assert_eq!(switch, vec!["turn_off"]);
        assert!(resolve_network_actions(&spec, &spec.entities[1]).is_empty());
    }

    /// An HTTP command without its address is not sendable, so the control
    /// must not be offered — the same gate SOAP applies to a missing service.
    #[test]
    fn an_http_command_missing_its_method_resolves_nothing() {
        let spec = network_spec(
            r#"
  press_me:
    description: No method — half a request.
    transport: http
    path: /keypress/Select
"#,
        );
        let entities = network_entities(&spec);
        assert!(resolve_network_actions(&spec, entities[0]).is_empty());
    }

    /// A method the schema allows but no client of this transport sends is
    /// the same dead control as a missing one, and must be gated the same.
    #[test]
    fn an_http_command_using_an_unsendable_method_resolves_nothing() {
        for method in ["DELETE", "PATCH"] {
            let spec = network_spec(&format!(
                r#"
  press_me:
    description: A method no client here implements.
    transport: http
    method: {method}
    path: /keypress/Select
"#
            ));
            let entities = network_entities(&spec);
            assert!(
                resolve_network_actions(&spec, entities[0]).is_empty(),
                "{method} must not resolve a control"
            );
        }
        // And the sendable ones still do, case-insensitively — PUT joined the
        // set for the Hue bridge's light-state writes.
        for method in ["POST", "get", "PUT"] {
            let spec = network_spec(&format!(
                r#"
  press_me:
    description: A method the client implements.
    transport: http
    method: {method}
    path: /keypress/Select
"#
            ));
            let entities = network_entities(&spec);
            assert_eq!(
                resolve_network_actions(&spec, entities[0]).len(),
                1,
                "{method} must resolve"
            );
        }
    }

    /// P13's assumed-state carve-out: a stateless `switch` is admitted when
    /// its discrete on/off resolve — a Roku TV's Power over ECP, which
    /// honestly has no power reading to bind — and the roles it resolves are
    /// the sendable ones.
    #[test]
    fn a_stateless_switch_with_a_resolving_discrete_role_is_admitted() {
        let spec = parse_device_spec(ROKUISH_SWITCH).expect("test spec should parse");
        let entities = network_entities(&spec);
        assert_eq!(entities.len(), 1, "the assumed-state switch is admitted");
        let actions = resolve_network_actions(&spec, entities[0]);
        assert_eq!(actions.len(), 1);
        assert_eq!(actions[0].role, "turn_on");
    }

    /// The carve-out is by what RESOLVES, not what is written: the same
    /// switch whose one command rides a transport this crate cannot send
    /// (Samsung's WebSocket) stays off the surface — a card of dead buttons
    /// is what the admission rule exists to prevent.
    #[test]
    fn a_stateless_switch_on_an_unsendable_transport_stays_off_the_surface() {
        let yaml = ROKUISH_SWITCH.replace("transport: http", "transport: websocket");
        let spec = parse_device_spec(&yaml).expect("test spec should parse");
        assert!(network_entities(&spec).is_empty());
    }

    /// A resolving `toggle` alone does not admit a stateless switch: the
    /// toggle contract demands a state read before sending, and with no
    /// state binding there is nothing to read — the control would be listed
    /// and then refused on every touch.
    #[test]
    fn a_toggle_alone_does_not_admit_a_stateless_switch() {
        let yaml = ROKUISH_SWITCH.replace("turn_on: press_me", "toggle: press_me");
        let spec = parse_device_spec(&yaml).expect("test spec should parse");
        assert!(network_entities(&spec).is_empty());
        // With a state binding the same entity is admitted, and the toggle
        // resolves for the consumer that can now read before sending.
        let stateful = ROKUISH_SWITCH.replace(
            "    commands:\n      turn_on: press_me",
            "    state_command: press_me\n    commands:\n      toggle: press_me",
        );
        let spec = parse_device_spec(&stateful).expect("test spec should parse");
        let entities = network_entities(&spec);
        assert_eq!(entities.len(), 1);
        let actions = resolve_network_actions(&spec, entities[0]);
        assert_eq!(actions.len(), 1);
        assert_eq!(actions[0].role, "toggle");
    }

    /// Admission and resolution have to agree about the toggle. A switch
    /// binding BOTH a discrete role and a toggle, with no state binding, is
    /// admitted on the discrete role — and must then list only that one. The
    /// toggle it also binds is unsendable by policy (there is no reading to
    /// take the opposite of), so listing it hands the client a control it can
    /// only refuse.
    #[test]
    fn a_stateless_switch_does_not_list_the_toggle_it_also_binds() {
        let yaml = ROKUISH_SWITCH.replace(
            "      turn_on: press_me",
            "      turn_on: press_me\n      toggle: press_me",
        );
        let spec = parse_device_spec(&yaml).expect("test spec should parse");
        let entities = network_entities(&spec);
        assert_eq!(entities.len(), 1, "the discrete role still admits it");
        let roles: Vec<&str> = resolve_network_actions(&spec, entities[0])
            .iter()
            .map(|a| a.role)
            .collect();
        assert_eq!(
            roles,
            vec!["turn_on"],
            "a toggle with no state to read must not be offered"
        );

        // The same spec with a state binding lists both: the client can now
        // read before sending, which is the whole toggle contract.
        let stateful = yaml.replace(
            "    platform: switch\n",
            "    platform: switch\n    state_command: press_me\n",
        );
        let spec = parse_device_spec(&stateful).expect("test spec should parse");
        let roles: Vec<&str> = resolve_network_actions(&spec, &spec.entities[0])
            .iter()
            .map(|a| a.role)
            .collect();
        assert_eq!(roles, vec!["turn_on", "toggle"]);
    }

    /// Statelessness still excuses nothing else: a sensor-shaped entity with
    /// no state source stays off the surface exactly as before.
    #[test]
    fn statelessness_still_excludes_other_platforms() {
        let yaml = ROKUISH_SWITCH.replace("platform: switch", "platform: sensor");
        let spec = parse_device_spec(&yaml).expect("test spec should parse");
        assert!(network_entities(&spec).is_empty());
    }

    const ROKUISH_SWITCH: &str = r#"
device:
  name: Test Remote
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  press_me:
    description: Fixed HTTP invocation.
    transport: http
    method: POST
    path: /keypress/Select
entities:
  - name: Press Me
    platform: switch
    commands:
      turn_on: press_me
"#;

    // ── The platforms the unified table added ───────────────────────────────

    /// A ratgdo-shaped garage door: cover trio over plain HTTP POST, plus a
    /// position setpoint, with no state binding yet.
    const GARAGEISH_COVER: &str = r#"
device:
  name: Test Garage
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  door_open:
    description: Open the door.
    transport: http
    method: POST
    path: /cover/door/open
  door_close:
    description: Close the door.
    transport: http
    method: POST
    path: /cover/door/close
  door_stop:
    description: Stop the door.
    transport: http
    method: POST
    path: /cover/door/stop
  door_set_position:
    description: Drive the door to a position.
    transport: http
    method: POST
    path: /cover/door/set?position={position}
    parameters:
      position:
        type: float
        min: 0
        max: 1
entities:
  - name: Garage Door
    platform: cover
    commands:
      open_cover: door_open
      close_cover: door_close
      stop_cover: door_stop
      set_cover_position: door_set_position
"#;

    #[test]
    fn a_stateless_cover_is_admitted_on_its_fixed_motions_and_resolves_all_four_roles() {
        let spec = parse_device_spec(GARAGEISH_COVER).expect("test spec should parse");
        let entity = &spec.entities[0];
        assert!(
            network_entities(&spec)
                .iter()
                .any(|e| e.name == "Garage Door"),
            "open/close/stop resolving must admit the stateless cover"
        );
        let actions = resolve_network_actions(&spec, entity);
        let roles: Vec<&str> = actions.iter().map(|a| a.role).collect();
        assert_eq!(
            roles,
            vec![
                "open_cover",
                "close_cover",
                "stop_cover",
                "set_cover_position"
            ]
        );
        let position = actions.last().unwrap();
        assert_eq!(position.user_params, vec!["position"]);
        assert_eq!((position.min, position.max), (Some(0.0), Some(1.0)));
    }

    #[test]
    fn a_position_only_cover_is_not_admitted() {
        // A stateless position slider is the toggle problem wearing a track:
        // with no reading there is no honest thumb to draw, so position alone
        // must not put the entity on the surface.
        let yaml = GARAGEISH_COVER.replace("      open_cover: door_open\n", "");
        let yaml = yaml.replace("      close_cover: door_close\n", "");
        let yaml = yaml.replace("      stop_cover: door_stop\n", "");
        let spec = parse_device_spec(&yaml).expect("test spec should parse");
        assert!(network_entities(&spec).is_empty());
    }

    #[test]
    fn a_fan_resolves_power_percentage_and_oscillation() {
        const FAN: &str = r#"
device:
  name: Test Fan
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  fan_on:
    description: On.
    transport: http
    method: POST
    path: /fan/on
  fan_off:
    description: Off.
    transport: http
    method: POST
    path: /fan/off
  fan_speed:
    description: Speed percent.
    transport: http
    method: POST
    path: /fan/speed?value={value}
    parameters:
      value:
        type: int
        min: 0
        max: 100
  fan_swing:
    description: Oscillation on/off.
    transport: http
    method: POST
    path: /fan/swing?value={value}
    parameters:
      value:
        type: int
        min: 0
        max: 1
  fan_state:
    description: Read state.
    transport: http
    method: GET
    path: /fan/state
entities:
  - name: Fan
    platform: fan
    state_command: fan_state
    commands:
      turn_on: fan_on
      turn_off: fan_off
      set_percentage: fan_speed
      set_oscillating: fan_swing
"#;
        let spec = parse_device_spec(FAN).expect("test spec should parse");
        let actions = resolve_network_actions(&spec, &spec.entities[0]);
        let roles: Vec<&str> = actions.iter().map(|a| a.role).collect();
        assert_eq!(
            roles,
            vec!["turn_on", "turn_off", "set_percentage", "set_oscillating"]
        );
        let speed = actions.iter().find(|a| a.role == "set_percentage").unwrap();
        assert_eq!((speed.min, speed.max), (Some(0.0), Some(100.0)));
    }

    /// The BLE side of the new platforms: a select and a text entity resolve
    /// through the structural valued path (single un-defaulted parameter),
    /// and a button through `press` — none of which resolved at all before
    /// the unified table.
    #[test]
    fn ble_select_text_and_button_resolve_through_the_table() {
        const BLEISH: &str = r#"
device:
  name: Test Panel
  manufacturer: Test
  manufacturer_status: active
  protocol: ble
services:
  - uuid: 0000fff0-0000-1000-8000-00805f9b34fb
    name: Control
    characteristics:
      - uuid: 0000fff1-0000-1000-8000-00805f9b34fb
        name: Command
        properties: [write]
        commands:
          set_mode:
            description: Pick a mode.
            template: [0xA1, "{mode}"]
            parameters:
              mode:
                type: uint8
                allowed: [0, 1, 2]
          type_char:
            description: Type one keystroke.
            template: [0xA2, "{char_code}"]
            parameters:
              char_code:
                type: uint8
          beep:
            description: Beep once.
            value: [0xA3, 0x01]
entities:
  - name: Screen Mode
    platform: select
    state_mapping:
      options:
        0: "Off"
        1: "Clock"
        2: "Art"
    commands:
      select_option: set_mode
  - name: Keyboard
    platform: text
    commands:
      submit: type_char
  - name: Beep
    platform: button
    commands:
      press: beep
"#;
        let spec = parse_device_spec(BLEISH).expect("test spec should parse");

        let select = resolve_entity_actions(&spec, &spec.entities[0]);
        assert_eq!(select.len(), 1);
        assert_eq!(select[0].role, "select_option");
        assert_eq!(select[0].user_params, vec!["mode"]);

        let text = resolve_entity_actions(&spec, &spec.entities[1]);
        assert_eq!(text.len(), 1);
        assert_eq!(text[0].role, "submit");
        assert_eq!(text[0].user_params, vec!["char_code"]);

        let button = resolve_entity_actions(&spec, &spec.entities[2]);
        assert_eq!(button.len(), 1);
        assert_eq!(button[0].role, "press");
        assert!(button[0].user_params.is_empty());
    }

    /// The new roles are binding-only: a spec that merely NAMES its commands
    /// suggestively (open_cover as a command name, not a binding) resolves
    /// nothing — a guessed write on a garage door is worse than a missing
    /// control.
    #[test]
    fn cover_roles_are_never_name_inferred() {
        const NAMED_ONLY: &str = r#"
device:
  name: Test Garage
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  open_cover:
    description: Open.
    transport: http
    method: POST
    path: /open
entities:
  - name: Garage Door
    platform: cover
"#;
        let spec = parse_device_spec(NAMED_ONLY).expect("test spec should parse");
        assert!(resolve_network_actions(&spec, &spec.entities[0]).is_empty());
        assert!(network_entities(&spec).is_empty());
    }

    /// The `state_topic` resolver, whose whole job is that a LOCATION is not
    /// self-describing: the same string means different things on different
    /// devices, and only the spec can say which.
    #[test]
    fn a_state_topic_resolves_by_what_the_device_speaks_then_by_shape() {
        const TEMPLATE: &str = r#"
device:
  name: Test Device
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
TRANSPORT
commands:
  ping:
    description: Something to make the device speak a transport.
    transport: TRANSPORT_NAME
    method: GET
    path: /ping
entities:
  - name: Reading
    platform: sensor
    state_topic: "TOPIC"
    state_mapping:
      value: field
"#;
        let resolve = |transport: &str, topic: &str| -> Option<String> {
            let yaml = TEMPLATE
                .replace("TRANSPORT_NAME", transport)
                .replace(
                    "TRANSPORT",
                    if transport == "mqtt" {
                        "transport: mqtt"
                    } else {
                        ""
                    },
                )
                .replace("TOPIC", topic);
            let spec = parse_device_spec(&yaml).expect("test spec should parse");
            state_binding(&spec, &spec.entities[0]).map(|b| format!("{b:?}"))
        };

        // The device decides first. A Hisense set's topic opens with a slash
        // and is a topic all the same, so shape must not be asked first.
        assert_eq!(
            resolve("mqtt", "/remoteapp/mobile/broadcast/ui_service/state").as_deref(),
            Some("MqttTopic(\"/remoteapp/mobile/broadcast/ui_service/state\")")
        );
        // Only then shape: a path on the device's own HTTP API.
        assert_eq!(
            resolve("http", "/json/state").as_deref(),
            Some("HttpPath(\"/json/state\")")
        );
        // A scheme names a transport rather than a place on this device.
        for elsewhere in [
            "udp://{host}:56700",
            "homekit://{hap_id}",
            "ssap://audio/getVolume",
        ] {
            assert_eq!(
                resolve("http", elsewhere),
                None,
                "{elsewhere} is not a path here"
            );
        }
        // Neither a topic nor a path: nothing to resolve, and nothing guessed.
        assert_eq!(resolve("http", "appliance/{device_id}/state"), None);
        // A path whose placeholder the spec cannot fill can never be issued.
        assert_eq!(resolve("http", "/api/{username}/sensors"), None);
    }

    /// A `state_command` NAMES something, and the vocabulary it names into is
    /// the spec's own. Divoom's panels and a Sony set write a wire call the
    /// spec describes nowhere (`Channel/GetOnOff`, `getPowerStatus`), and
    /// `render_state_request` answers CommandNotFound for every poll built on
    /// one — so admitting it drew sensors that could never fill.
    #[test]
    fn a_state_command_binds_only_when_the_spec_describes_it() {
        const TEMPLATE: &str = r#"
device:
  name: Test Panel
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
http_endpoints:
  - name: live_endpoint
    method: POST
    path: /api
  - name: removed_endpoint
    method: POST
    path: /old
    status: sunset
commands:
  get_state:
    description: Read state.
    transport: http
    method: GET
    path: /state
entities:
  - name: Reading
    platform: sensor
    state_command: "NAME"
    state_mapping:
      value: field
"#;
        let resolve = |name: &str| -> Option<String> {
            let yaml = TEMPLATE.replace("NAME", name);
            let spec = parse_device_spec(&yaml).expect("test spec should parse");
            state_binding(&spec, &spec.entities[0]).map(|b| b.location().to_string())
        };

        // The two vocabularies the renderer looks in, in the same order.
        assert_eq!(resolve("get_state").as_deref(), Some("get_state"));
        assert_eq!(resolve("live_endpoint").as_deref(), Some("live_endpoint"));
        // A removed endpoint is a reading that can never arrive.
        assert_eq!(resolve("removed_endpoint"), None);
        // A wire call in the vendor's protocol, which this spec describes
        // nowhere.
        assert_eq!(resolve("Channel/GetOnOff"), None);
        // A name shaped like a path is still a name. The bare-path arm of the
        // renderer is for a `state_topic`, which is a LOCATION.
        assert_eq!(resolve("/query/active-app"), None);
    }

    /// The other half of the same change: an entity whose SENDS resolve keeps
    /// its controls when its reading does not. A Divoom panel's light is the
    /// case — `screen_on`/`screen_off` are ordinary HTTP commands that work,
    /// and only the state call is fictional.
    #[test]
    fn a_light_whose_sends_resolve_survives_an_unreadable_state_command() {
        const PANEL: &str = r#"
device:
  name: Test Panel
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  screen_on:
    description: Wake the panel.
    transport: http
    method: POST
    path: /post
    body: '{"Command": "Channel/OnOffScreen", "OnOff": 1}'
  screen_off:
    description: Blank the panel.
    transport: http
    method: POST
    path: /post
    body: '{"Command": "Channel/OnOffScreen", "OnOff": 0}'
entities:
  - name: Pixel Display
    platform: light
    state_command: "Channel/GetOnOff"
    commands:
      turn_on: screen_on
      turn_off: screen_off
"#;
        let spec = parse_device_spec(PANEL).expect("test spec should parse");
        let entity = &spec.entities[0];
        assert_eq!(
            state_binding(&spec, entity),
            None,
            "the state call is not a binding"
        );
        assert_eq!(
            network_entities(&spec).len(),
            1,
            "and the working controls are not deleted to punish it"
        );
        let roles: Vec<&str> = resolve_network_actions(&spec, entity)
            .iter()
            .map(|a| a.role)
            .collect();
        assert_eq!(roles, vec!["turn_on", "turn_off"]);
    }

    /// A picker whose options live on the command that sends them. Every
    /// vendored `select` states them on the entity as well, so this is the
    /// spelling a spec author reading the schema's `enum` key would use —
    /// and it used to draw an empty picker.
    #[test]
    fn a_pickers_options_fall_back_to_the_commands_own_table() {
        const TEMPLATE: &str = r#"
device:
  name: Test Cooker
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  set_cook_mode:
    description: Set the mode.
    transport: http
    method: GET
    path: /set?mode={mode}
    parameters:
      mode:
        type: integer
        required: true
        TABLE
entities:
  - name: Cook Mode
    platform: select
    state_command: set_cook_mode
    state_mapping:
      value: mode
    commands:
      select_option: set_cook_mode
"#;
        let options = |table: &str| -> Vec<(String, String)> {
            let yaml = TEMPLATE.replace("TABLE", table);
            let spec = parse_device_spec(&yaml).expect("test spec should parse");
            let entity = &spec.entities[0];
            let actions = resolve_network_actions(&spec, entity);
            entity_options(entity, &actions)
        };

        // A code table: the values AND what each one means.
        assert_eq!(
            options("values:\n          0: \"off\"\n          50: \"warm\""),
            vec![
                ("0".to_string(), "off".to_string()),
                ("50".to_string(), "warm".to_string())
            ]
        );
        // A bare `enum`: the entries are the words the device speaks, so each
        // labels itself.
        assert_eq!(
            options("enum: [\"AUTO\", \"HIGH\"]"),
            vec![
                ("AUTO".to_string(), "AUTO".to_string()),
                ("HIGH".to_string(), "HIGH".to_string())
            ]
        );
        // Neither: a picker with nothing to pick, reported as nothing rather
        // than as a guess.
        assert_eq!(options("min: 0"), Vec::new());
    }

    /// The entity's own table still wins: it labels the READING too, so the
    /// picker and the card say the same words.
    #[test]
    fn an_entitys_own_options_win_over_the_commands_table() {
        const COOKER: &str = r#"
device:
  name: Test Cooker
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  set_cook_mode:
    description: Set the mode.
    transport: http
    method: GET
    path: /set?mode={mode}
    parameters:
      mode:
        type: integer
        required: true
        values:
          0: "off"
          50: "warm"
entities:
  - name: Cook Mode
    platform: select
    state_command: set_cook_mode
    state_mapping:
      value: mode
      options:
        0: "Off"
        50: "Warm"
    commands:
      select_option: set_cook_mode
"#;
        let spec = parse_device_spec(COOKER).expect("test spec should parse");
        let entity = &spec.entities[0];
        let actions = resolve_network_actions(&spec, entity);
        assert_eq!(
            entity_options(entity, &actions),
            vec![
                ("0".to_string(), "Off".to_string()),
                ("50".to_string(), "Warm".to_string())
            ]
        );
    }

    /// A colon inside a path is not a scheme. `://` is the whole test, and the
    /// scheme before it has to look like one.
    #[test]
    fn only_an_rfc_shaped_scheme_counts_as_one() {
        assert!(has_uri_scheme("udp://host"));
        assert!(has_uri_scheme("smartthings://hub"));
        assert!(!has_uri_scheme("/printer/objects/query?a:b"));
        assert!(!has_uri_scheme("/goform/formMainZone_MainZoneXml.xml"));
        assert!(!has_uri_scheme("appliance/{id}/state"));
        // A digit cannot start a scheme, so a path that happens to contain
        // "://" after a numeric segment is still a path.
        assert!(!has_uri_scheme("8080://nope"));
    }

    /// A location with no `state_mapping` says where the reading lives and not
    /// what it is. The Dyson purifier is the case: its spec records that the
    /// state keys were never recovered, and a card admitted on the topic alone
    /// would be permanently blank.
    #[test]
    fn a_location_with_nothing_to_read_out_of_it_is_not_a_binding() {
        const UNMAPPED: &str = r#"
device:
  name: Test Purifier
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
  transport: mqtt
entities:
  - name: Air Quality
    platform: sensor
    state_topic: "{productType}/{serial}/status/current"
"#;
        let spec = parse_device_spec(UNMAPPED).expect("test spec should parse");
        assert_eq!(state_binding(&spec, &spec.entities[0]), None);
        assert!(network_entities(&spec).is_empty());
    }

    #[test]
    fn a_network_action_carries_its_primary_parameters_unit() {
        const CCT_LIGHT: &str = r#"
device:
  name: Test Light
  manufacturer: Test
  manufacturer_status: active
  protocol: wifi
commands:
  get_white:
    description: Read the light.
    transport: http
    method: GET
    path: /lights
  set_white:
    description: Set the white point.
    transport: http
    method: PUT
    path: /lights
    body: '{"lights":[{"temperature":{mireds}}]}'
    parameters:
      mireds:
        type: integer
        min: 143
        max: 344
        unit: mired
entities:
  - name: Light
    platform: light
    state_command: get_white
    state_mapping:
      brightness: "lights[0].brightness"
    commands:
      set_color_temperature: set_white
"#;
        let spec = parse_device_spec(CCT_LIGHT).expect("test spec should parse");
        let actions = resolve_network_actions(&spec, &spec.entities[0]);
        assert_eq!(actions.len(), 1);
        assert_eq!(actions[0].unit.as_deref(), Some("mired"));
        assert_eq!((actions[0].min, actions[0].max), (Some(143.0), Some(344.0)));
    }

    /// One device of a category, with commands no entity binds.
    fn unbound_spec(category: &str, commands: &str, entities: &str) -> DeviceSpec {
        let yaml = format!(
            r#"
device:
  name: Test Device
  manufacturer: Test
  manufacturer_status: active
  category: {category}
  protocol: wifi
commands:
{commands}
entities:
{entities}
"#
        );
        parse_device_spec(&yaml).expect("test spec should parse")
    }

    fn post(name: &str, more: &str) -> String {
        format!(
            "  {name}: {{description: d, transport: http, method: POST, path: /{name}, body: '{{}}'{more}}}\n"
        )
    }

    fn extra_roles(spec: &DeviceSpec) -> Vec<String> {
        extra_network_actions(spec)
            .into_iter()
            .map(|(role, _)| role)
            .collect()
    }

    const POWER: &str = "  - {name: Power, platform: button, commands: {press: press_home}}";

    #[test]
    fn unbound_commands_are_offered_only_by_name_and_only_when_sendable() {
        let level = |bounds: &str| format!(", parameters: {{level: {{type: integer{bounds}}}}}");
        let commands = [
            post("press_digit_1", ""),
            post("next_track", ""),
            post("cp_play", ""),
            post("select_preset", &level(", min: 1, max: 6")),
            // Bound already.
            post("press_home", ""),
            // Nothing to draw: the spec bounds no value.
            post("set_volume", &level("")),
            // Its own spec says to confirm it first.
            post("pause", ", advanced: true, advanced_reason: r"),
            // Not for a tap, or not named as something a person wants.
            post("press_power", ""),
            post("press_factory_reset", ""),
            post("restart_board", ""),
            post("pair_start", ""),
            post("power_on_cold_smoke", ""),
            // A light's, and this is none.
            post("set_scene", &level(", min: 1, max: 6")),
        ]
        .concat();
        let spec = unbound_spec("speaker", &commands, POWER);
        assert_eq!(
            extra_roles(&spec),
            ["digit_1", "next_track", "streaming_play", "select_preset"]
        );
        let actions = extra_network_actions(&spec);
        assert!(actions.iter().all(|(_, a)| a.confirm.is_none()));
        assert_eq!(actions[3].1.max, Some(6.0));
    }

    #[test]
    fn an_unbound_soap_command_needs_a_service_the_app_reaches() {
        let soap = |name: &str, service: &str| {
            format!(
                "  {name}: {{description: d, transport: soap, service: '{service}', action: A}}\n"
            )
        };
        let commands = [
            soap("press_home", "keys"),
            soap("press_skip", "keys"),
            soap("set_mute_on", "renderer"),
        ]
        .concat();
        assert_eq!(extra_roles(&unbound_spec("tv", &commands, POWER)), ["skip"]);
    }

    #[test]
    fn resuming_anything_but_music_asks_first() {
        let commands = [post("pause", ""), post("resume", "")].concat();
        for (category, asks) in [("energy", true), ("appliance", true), ("speaker", false)] {
            let spec = unbound_spec(category, &commands, "  []");
            let actions = extra_network_actions(&spec);
            assert_eq!(actions.len(), 2, "{category}");
            assert!(actions[0].1.confirm.is_none(), "{category}");
            assert_eq!(actions[1].1.confirm.is_some(), asks, "{category}");
        }
    }

    #[test]
    fn a_lone_light_takes_its_scenes_and_speed_itself() {
        let commands = [
            post(
                "set_speed",
                ", parameters: {speed: {type: integer, min: 0, max: 255}}",
            ),
            post("night_mode", ""),
            post("set_ic_model", ""),
            post("turn_on", ""),
        ]
        .concat();
        let light =
            "  - {name: Strip, platform: light, state_topic: /s, state_mapping: {is_on: on}, commands: {turn_on: turn_on}}";
        let spec = unbound_spec("light", &commands, light);
        let roles = |spec: &DeviceSpec| -> Vec<&str> {
            resolve_network_actions(spec, &spec.entities[0])
                .iter()
                .map(|a| a.role)
                .collect()
        };
        assert_eq!(roles(&spec), ["turn_on", "set_speed", "night_mode"]);
        assert!(extra_roles(&spec).is_empty());

        // With two, nothing says whose they are.
        let two = format!("{light}\n{}", light.replace("Strip", "Other"));
        let spec = unbound_spec("light", &commands, &two);
        assert_eq!(roles(&spec), ["turn_on"]);
    }

    #[test]
    fn a_wiz_light_s_scenes_have_names() {
        let command = r#"
  set_scene:
    description: d
    transport: udp
    body: '{"method":"setPilot","params":{"sceneId":{scene}}}'
    parameters: {scene: {type: integer, min: 1, max: 3}}
"#;
        let spec = unbound_spec("light", command, "  []");
        let table = spec.commands["set_scene"].parameters["scene"].code_table();
        let pair = |raw: &str, label: &str| (raw.to_string(), label.to_string());
        assert_eq!(
            table,
            [
                pair("1", "Ocean"),
                pair("2", "Romance"),
                pair("3", "Sunset")
            ]
        );
    }

    #[test]
    fn an_app_is_opened_by_name_only_where_that_is_all_it_takes() {
        let launch = |params: &str| {
            format!(
                "  launch_app: {{description: d, transport: http, method: POST, path: '/apps/{{app_id}}', parameters: {{{params}}}}}"
            )
        };
        let app_id = "app_id: {type: string, required: true}";
        let spec = unbound_spec("tv", &launch(app_id), "  []");
        assert_eq!(
            app_launcher(&spec).expect("opens apps").user_params,
            ["app_id"]
        );
        // A second blank, and one a picker has already.
        let two = format!("{app_id}, name_space: {{type: integer, required: true}}");
        assert!(app_launcher(&unbound_spec("tv", &launch(&two), "  []")).is_none());
        let picker = "  - {name: App, platform: select, commands: {select_option: launch_app}}";
        assert!(app_launcher(&unbound_spec("tv", &launch(app_id), picker)).is_none());
    }

    #[test]
    fn a_hub_switches_a_light_by_its_address() {
        let light = |name: &str, level: &str, more: &str| {
            format!(
                "  {name}: {{description: d, transport: http, method: GET, path: '/3?0262{{address}}{level}=I=3', parameters: {{address: {{type: string, source: 'instance:address'}}{more}}}}}\n"
            )
        };
        let on_off = light("light_on_full", "0F11FF", "") + &light("light_off", "0F1300", "");
        let dim = light(
            "light_on",
            "0F11{level}",
            ", level: {type: string, required: true}",
        );
        let roles = |commands: &str| -> Vec<&str> {
            addressed_light_actions(&unbound_spec("hub", commands, "  []"))
                .iter()
                .map(|a| a.role)
                .collect()
        };
        assert_eq!(roles(&on_off), ["turn_on", "turn_off"]);
        assert_eq!(
            roles(&(on_off.clone() + &dim)),
            ["turn_on", "turn_off", "set_brightness"]
        );
        assert!(roles(&dim).is_empty());
        // An address from anywhere else is not one a person can type.
        assert!(roles(&on_off.replace("instance:address", "credential:address")).is_empty());
    }

    #[test]
    fn a_soundtouch_volume_is_set_and_read() {
        let command = "  set_volume: {description: d, transport: http, method: POST, path: /volume, body: '<volume>{level}</volume>', parameters: {level: {type: integer, min: 0, max: 100}}}";
        let volume = "  - {name: Volume, platform: number, state_endpoint: /volume}";
        let spec = unbound_spec("speaker", command, volume);
        let entities = network_entities(&spec);
        assert_eq!(entities.len(), 1);
        assert_eq!(entities[0].value_field(), Some("actualvolume"));
        let actions = resolve_network_actions(&spec, entities[0]);
        assert_eq!(
            (actions[0].role, actions[0].max),
            ("set_value", Some(100.0))
        );
        assert!(extra_roles(&spec).is_empty());
    }

    /// Whatever the catalogue holds, what is offered can be drawn, and no
    /// entity has it already.
    #[test]
    fn the_catalogue_s_unbound_commands_are_drawable() {
        for entry in std::fs::read_dir(crate::test_fixtures::vendored_devices_dir()).unwrap() {
            let path = entry.unwrap().path();
            let yaml = std::fs::read_to_string(&path).unwrap_or_default();
            let Ok(spec) = parse_device_spec(&yaml) else {
                continue;
            };
            for (role, action) in extra_network_actions(&spec) {
                assert!(!is_bound(&spec, action.command_name), "{role}");
                assert!(!action.command.advanced, "{role}");
                assert!(action.user_params.is_empty() || action.min < action.max);
            }
        }
    }
}
