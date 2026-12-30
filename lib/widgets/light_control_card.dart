// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/light_color_params.dart';
import '../core/error_text.dart';
import '../core/group_actions.dart';
import '../core/log.dart';
import '../core/unit_display.dart';
import '../core/value_format.dart';
import '../providers/device_spec_match_provider.dart';
import '../services/spec_codec.dart';
import 'decoded_value_widget.dart';
import 'entity_value.dart';
import 'light_swatches.dart';
import 'unclaimed_actions.dart';
import '../core/entity_action_params.dart';

/// A spec-declared `light` entity as working controls: power, brightness,
/// color — whichever subset of roles actually resolved to sendable commands.
///
/// The subset varies by device and that variance is the honest state of the
/// catalogue: elk-bledom resolves brightness and color but no power (its
/// on/off command keeps an un-defaulted, ambiguous protocol byte), ember's
/// LED resolves only `set_color` (which carries brightness in the same
/// write), and the example bulb resolves everything. Rendering only what
/// resolved means every visible control genuinely works.
class LightControlCard extends ConsumerStatefulWidget {
  final String deviceId;

  /// Discovered service owning the entity's state characteristic; null when
  /// the entity has no state binding (or the characteristic was not
  /// discovered on this device).
  final String? stateServiceUuid;
  final EntityDto entity;
  final String specYaml;

  /// The parsed spec, read only for the brightness parameter's declared
  /// unit; null shows the bare number, as the typed card does for a
  /// parameter that declares none.
  final DeviceSpecDto? spec;

  const LightControlCard({
    super.key,
    required this.deviceId,
    required this.stateServiceUuid,
    required this.entity,
    required this.specYaml,
    this.spec,
  });

  @override
  ConsumerState<LightControlCard> createState() => _LightControlCardState();
}

class _LightControlCardState extends ConsumerState<LightControlCard> {
  bool _sending = false;

  /// Which role is in flight. `_sending` says that something is, which is all
  /// the status line needs; a button that has to show its own wait needs to
  /// know the send was ITS send.
  String? _sendingRole;
  String? _errorText;

  /// Assumed power position after a send, until a newer decode reports truth.
  bool? _assumedOn;
  List<DecodedValueDto>? _assumedBaseline;

  /// Local control positions. Seeded once from device state when it arrives;
  /// after the user touches a control their position wins.
  double? _brightness;
  Color? _color;
  bool _touchedBrightness = false;
  bool _touchedColor = false;
  bool _seeded = false;

  /// The effect last picked here, as the value the command takes. Null until
  /// the user picks one: no spec reports which effect is running, so the
  /// picker opens on its hint rather than on a first entry nobody chose.
  double? _effectValue;

  /// Positions of the effect command's other knobs (a speed, say), by
  /// parameter name. Each starts at its declared minimum, shown beside it.
  final Map<String, double> _effectExtras = {};

  EntityActionDto? get _turnOn => _action('turn_on');
  EntityActionDto? get _turnOff => _action('turn_off');
  EntityActionDto? get _setBrightness => _action('set_brightness');
  EntityActionDto? get _setColor => _action('set_color');

  EntityActionDto? _action(String role) =>
      widget.entity.actions.where((a) => a.role == role).firstOrNull;

  /// The roles above: the ones this card is responsible for presenting,
  /// whether or not a given device resolved them. A light also resolves
  /// `toggle`, which no lookup here asks for — so before
  /// [UnclaimedActions] a spec could bind it, have Rust resolve it, and
  /// have it reach no pixel and no report.
  static const _claimedRoles = <String>{
    'turn_on',
    'turn_off',
    'set_brightness',
    'set_color',
    'set_effect',
  };

  /// [_claimedRoles] less what this build could not draw. `set_effect` is
  /// claimed only when [_effect] found a picker for it: an effect command
  /// whose value has no declared choices or bounds stays with
  /// [UnclaimedActions], which names it instead of guessing a control.
  Set<String> get _drawnRoles => _effect != null
      ? _claimedRoles
      : _claimedRoles.difference({'set_effect'});

  /// Parameters this card already supplies from its own controls.
  static const _cardParams = {
    'brightness',
    'level',
    'red',
    'green',
    'blue',
    'hue',
    'saturation',
    'value',
  };

  /// Names a spec gives the parameter that picks the effect. Only a
  /// tie-break: a parameter with declared choices wins over any name.
  static const _effectParamNames = {
    'effect',
    'effect_id',
    'effect_index',
    'mode',
    'mode_id',
    'pattern',
    'animation',
    'scene',
    'program',
    'index',
  };

  /// The most numbered entries a picker lists. A byte-wide effect id is the
  /// catalogue's widest; past that a list is no longer a choice.
  static const _maxNumberedEffects = 256;

  /// The spec's parameter table for [action]'s command, or null when the
  /// spec is not to hand or does not name it.
  List<ParameterDto>? _parametersOf(EntityActionDto action) {
    final spec = widget.spec;
    final commandName = action.commandName;
    if (spec == null || commandName == null) return null;
    final service = findServiceForUuid(spec, action.serviceUuid);
    final char = service == null
        ? null
        : findCharForUuid(service, action.characteristicUuid);
    return char?.commands
        .where((c) => c.name == commandName)
        .firstOrNull
        ?.parameters;
  }

  /// The `set_effect` action as something that can be drawn: which
  /// parameter picks the effect, the choices it offers, and the command's
  /// other knobs. Null when there is no such action or no honest picker for
  /// it — every remaining parameter must be bounded, since a control
  /// invented without knowing the value's shape is a dead control.
  ///
  /// The choices are the spec's own `allowed` values under its `labels`
  /// where it declares them, and otherwise the declared range, numbered.
  ({
    EntityActionDto action,
    String param,
    List<({double value, String label})> choices,
    List<ParameterDto> extras,
  })?
  get _effect {
    final action = _action('set_effect');
    if (action == null) return null;
    final parameters = _parametersOf(action);
    if (parameters == null) return null;
    // The knobs the user owns and nothing else fills: not the card's own
    // (colour, brightness), not a transport role, not one with a default.
    final open = [
      for (final name in action.userParams)
        if (!_cardParams.contains(name))
          ...parameters.where(
            (p) => p.name == name && p.userSettable && p.default_ == null,
          ),
    ];
    if (open.isEmpty) return null;
    final picker =
        open.where((p) => p.allowed?.isNotEmpty ?? false).firstOrNull ??
        open.where((p) => _effectParamNames.contains(p.name)).firstOrNull ??
        open.first;
    final choices = _effectChoices(picker);
    if (choices == null) return null;
    final extras = [
      for (final p in open)
        if (!identical(p, picker)) p,
    ];
    for (final p in extras) {
      final (min, max) = (p.min, p.max);
      if (min == null || max == null || max <= min) return null;
      if (p.scale != null || p.valueOffset != null) return null;
    }
    return (
      action: action,
      param: picker.name,
      choices: choices,
      extras: extras,
    );
  }

  static List<({double value, String label})>? _effectChoices(ParameterDto p) {
    // The picker sends the raw value; a scaled parameter's choices would be
    // numbers the wire never sees.
    if (p.scale != null || p.valueOffset != null) return null;
    final allowed = p.allowed;
    if (allowed != null && allowed.isNotEmpty) {
      final labels = p.labels;
      return [
        for (var i = 0; i < allowed.length; i++)
          (
            value: allowed[i].toDouble(),
            label: labels != null && i < labels.length
                ? humanizeName(labels[i])
                : 'Effect ${allowed[i]}',
          ),
      ];
    }
    final (min, max) = (p.min, p.max);
    final integer =
        p.valueType.startsWith('uint') || p.valueType.startsWith('int');
    if (!integer || min == null || max == null || max < min) return null;
    if (max - min >= _maxNumberedEffects) return null;
    return [
      for (var v = min.round(); v <= max.round(); v++)
        (value: v.toDouble(), label: 'Effect $v'),
    ];
  }

  /// Every resolved action in the shape [UnclaimedActions] reads. A role that
  /// takes a user parameter gets named there rather than drawn, since a
  /// control invented without knowing the value's shape is a dead control.
  List<UnclaimedAction> get _resolvedActions =>
      widget.entity.actions.map(UnclaimedAction.ble).toList(growable: false);

  /// Gates the spacer as well as the widget: a light whose every resolved
  /// role is claimed must keep the exact layout it had, and a leading
  /// `SizedBox` in front of an empty widget is still 8 pixels.
  bool get _hasUnclaimed =>
      widget.entity.actions.any((a) => !_drawnRoles.contains(a.role));

  /// Whether a brightness slider makes sense: either a dedicated brightness
  /// command resolved, or the color command carries a brightness parameter
  /// (ember's LED packs both into one write).
  bool get _hasBrightnessControl =>
      _setBrightness != null ||
      (_setColor?.userParams.contains('brightness') ?? false) ||
      _colorValue != null;

  /// How bright the colour is, on a light whose colour command takes hue,
  /// saturation and value: its only brightness control.
  ParameterDto? get _colorValue {
    final action = _setColor;
    if (action == null || !action.userParams.contains('hue')) return null;
    return _parametersOf(
      action,
    )?.where((p) => p.name == 'value' && (p.max ?? 0) > 0).firstOrNull;
  }

  double get _brightnessMin =>
      _setBrightness?.min ??
      (_colorValue == null ? null : 0) ??
      kUndeclaredBrightnessMin;
  double get _brightnessMax =>
      _setBrightness?.max ??
      (_colorValue == null ? null : 100) ??
      kUndeclaredBrightnessMax;

  /// The unit the spec declares on the parameter the slider sends, spelled
  /// the way the typed command card spells it — so the two cards for one
  /// parameter say the same thing. This used to be guessed from the bounds
  /// (0 or 1 to 100 read as "%"), which put "40%" beside elk-bledom's
  /// unitless brightness while its typed card said a bare 40, and left
  /// idotmatrix's 5..100 without one.
  String? get _brightnessUnit {
    if (_setBrightness == null && _colorValue != null) return '%';
    final action = _setBrightness ?? _setColor;
    if (action == null) return null;
    final parameters = _parametersOf(action);
    final param = parameters
        ?.where((p) => p.name == 'brightness' || p.name == 'level')
        .where((p) => action.userParams.contains(p.name))
        .firstOrNull;
    // The unit describes the DISPLAY value (raw * scale + offset), and the
    // slider shows the raw one it sends. A scaled parameter's unit beside
    // the raw number would state a quantity that is not there — the typed
    // card converts before it labels; this card does not.
    if (param == null || param.scale != null || param.valueOffset != null) {
      return null;
    }
    return displayUnit(param.unit);
  }

  String _brightnessLabel(double v) {
    final unit = _brightnessUnit;
    if (unit == null) return '${v.round()}';
    // "80%", not "80 %": a percent sign sits against its number. Other
    // units keep their space.
    return unit == '%' ? '${v.round()}%' : '${v.round()} $unit';
  }

  /// The swatch to mark as current: the colour the device reported or the
  /// user last picked, matched to the nearest preset. A strip rarely reports
  /// exactly a preset's RGB, and with exact equality the row showed no
  /// selection at all for a light that was plainly red. Null when no colour
  /// is known, or when none of the presets is close enough to be called it.
  Color? get _selectedSwatch {
    final color = _color;
    if (color == null) return null;
    return nearestLightSwatch(color);
  }

  double get _effectiveBrightness =>
      (_brightness ?? _brightnessMax).clamp(_brightnessMin, _brightnessMax);

  /// Parameter values for one action, drawn from the card's current state.
  /// Only the parameters the action declares as UI-owned are sent; the
  /// encoder fills the rest from spec defaults.
  ///
  /// A parameter this card has no value for is OMITTED, not zeroed. It used
  /// to send 0.0, which is a real value: a spec naming its knob `warmth`
  /// got a zero written to the hardware, silently, and the card looked like
  /// it had worked. Omitting hands the decision back to the encoder, which
  /// either fills the spec's own default or fails the send visibly with
  /// ParameterMissing — both honest answers, unlike a zero nobody chose.
  Map<String, double> _paramsFor(EntityActionDto action) {
    final color = _color ?? lightSwatches.first;
    final spelled = lightColorParams(
      color,
      _parametersOf(action)?.where((p) => action.userParams.contains(p.name)) ??
          const [],
      level: _colorValue == null || _setBrightness != null
          ? null
          : _effectiveBrightness / _brightnessMax,
    );
    final values = <String, double>{};
    for (final p in action.userParams) {
      // The effect picker supplies its own; see [_sendEffect].
      if (action.role == 'set_effect' && !_cardParams.contains(p)) continue;
      final value = switch (p) {
        'brightness' || 'level' => _effectiveBrightness.roundToDouble(),
        'red' => color.r * 255.0,
        'green' => color.g * 255.0,
        'blue' => color.b * 255.0,
        _ => spelled[p],
      };
      if (value == null) {
        Log.ui.debug(
          'light card: no value for "$p" on ${action.role} '
          '(${action.commandName}) — leaving it to the spec default',
        );
        continue;
      }
      values[p] = value;
    }
    return values;
  }

  /// Send the effect command with the picked effect and the positions of
  /// its other knobs. Nothing goes out before an effect has been picked: a
  /// speed slider moved first has no effect to apply to.
  void _sendEffect() {
    final effect = _effect;
    final value = _effectValue;
    if (effect == null || value == null) return;
    _send(
      effect.action,
      extra: {
        effect.param: value,
        for (final p in effect.extras) p.name: _effectExtras[p.name] ?? p.min!,
      },
    );
  }

  Future<void> _send(
    EntityActionDto action, {
    bool? assumeOn,
    Map<String, double> extra = const {},
  }) async {
    // Only a setpoint action can be a direct write with no command behind it;
    // a light role always names one. Guarding rather than asserting keeps a
    // malformed remote spec from crashing the panel.
    final commandName = action.commandName;
    if (commandName == null) return;
    setState(() {
      _sending = true;
      _sendingRole = action.role;
      _errorText = null;
    });
    try {
      await sendServiceCommand(
        ProviderScope.containerOf(context, listen: false),
        deviceId: widget.deviceId,
        specYaml: widget.specYaml,
        serviceUuid: action.serviceUuid,
        charUuid: action.characteristicUuid,
        commandName: commandName,
        params: action.withFixed({..._paramsFor(action), ...extra}),
        stateServiceUuid: widget.stateServiceUuid,
      );
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sendingRole = null;
        if (assumeOn != null) _assumedOn = assumeOn;
      });
    } catch (e) {
      if (!mounted) return;
      final text = friendlyErrorText(
        e,
        context: 'send ${action.commandName}',
        fallback: 'The device did not accept that command.',
      );
      setState(() {
        _sending = false;
        _sendingRole = null;
        _errorText = text;
        // A power command that failed leaves the position unknown again.
        if (assumeOn != null) _assumedOn = null;
      });
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(text)));
      // Said aloud as well: the status line swaps silently and a snackbar
      // is a live region only on Android, so with VoiceOver a refused
      // command sounded exactly like one that worked.
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          text,
          Directionality.of(context),
          assertiveness: Assertiveness.assertive,
        ),
      );
    }
  }

  /// Send the user's brightness: through the dedicated command when one
  /// resolved, else by re-sending the color command that carries it — but
  /// only once a color is known, since sending a made-up color to change
  /// brightness would visibly repaint the device.
  void _onBrightnessCommitted() {
    final dedicated = _setBrightness;
    if (dedicated != null) {
      _send(dedicated);
      return;
    }
    final color = _setColor;
    if (color != null &&
        (color.userParams.contains('brightness') || _colorValue != null) &&
        _color != null) {
      _send(color);
    }
  }

  /// Send a role this card draws no control for, down the same path as every
  /// control above: same encoder, same busy state, same error text. A second
  /// sender here would be a second way for a write to go wrong quietly.
  ///
  /// No power assumption is passed. A `toggle` names no destination — its new
  /// position is only knowable from the next decode, and assuming one would
  /// paint a state the device may never have reached.
  Future<void> _sendRole(String role) async {
    final action = _action(role);
    if (action == null) return;
    // An unclaimed role promises nothing about the resulting position —
    // `toggle` inverts whatever the device holds — so an assumption left by an
    // earlier On/Off tap would keep the card reading "On (sent)" for a light
    // this send may have just turned off. A write-only light never produces
    // the live decode that would clear it. Same clearing the switch card does.
    setState(() => _assumedOn = null);
    await _send(action);
  }

  /// Seed control positions from the first live decode, and let a newer
  /// decode supersede an assumed power state. Untouched controls follow the
  /// device; touched ones belong to the user.
  void _absorb(EntityLiveValue? value) {
    if (value == null || value.status != EntityValueStatus.live) return;
    if (!identical(value.decoded, _assumedBaseline)) _assumedOn = null;
    if (_seeded && (_touchedBrightness || _touchedColor)) return;

    final entity = widget.entity;
    if (!_touchedBrightness) {
      final raw = value.rawOf(entity.brightnessField);
      if (raw != null) {
        _brightness = raw.toDouble().clamp(_brightnessMin, _brightnessMax);
      }
    }
    if (!_touchedColor) {
      final r = value.rawOf(entity.colorRedField);
      final g = value.rawOf(entity.colorGreenField);
      final b = value.rawOf(entity.colorBlueField);
      if (r != null && g != null && b != null) {
        _color = Color.fromARGB(
          255,
          r.clamp(0, 255),
          g.clamp(0, 255),
          b.clamp(0, 255),
        );
      }
    }
    _seeded = true;
  }

  @override
  Widget build(BuildContext context) {
    final stateService = widget.stateServiceUuid;
    if (stateService == null) {
      return _buildTile(context, null);
    }
    return EntityValueBuilder(
      deviceId: widget.deviceId,
      serviceUuid: stateService,
      entity: widget.entity,
      specYaml: widget.specYaml,
      builder: _buildTile,
    );
  }

  Widget _buildTile(BuildContext context, EntityLiveValue? value) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    _absorb(value);
    final shownOn = _assumedOn ?? value?.isOn;

    final turnOn = _turnOn;
    final turnOff = _turnOff;
    final hasToggle = turnOn != null && turnOff != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: shownOn == true && _color != null
                      ? _color!.withValues(alpha: 0.25)
                      : scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  shownOn == true ? Icons.lightbulb : Icons.lightbulb_outline,
                  color: shownOn == true
                      ? scheme.primary
                      : scheme.onSecondaryContainer,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Containers, both this and the switch: bare annotations
                    // are merged into whatever node encloses the card, and
                    // inside one (a list item, a scroll view's node) the card
                    // became a single "Bulb, switch" with every swatch as a
                    // child. NetworkLightCard and HubChildLightCard do the
                    // same.
                    Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        widget.entity.name,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(height: 2),
                    _statusLine(value, shownOn, scheme, text),
                  ],
                ),
              ),
              if (hasToggle && shownOn != null)
                // Named: a bare Switch is announced as "On, switch button"
                // with nothing to say which light it belongs to.
                Semantics(
                  container: true,
                  label: widget.entity.name,
                  child: Switch(
                    value: shownOn,
                    onChanged: _sending
                        ? null
                        : (on) {
                            _assumedBaseline = value?.decoded;
                            _send(on ? turnOn : turnOff, assumeOn: on);
                          },
                  ),
                ),
            ],
          ),
          if ((turnOn != null || turnOff != null) &&
              (!hasToggle || shownOn == null))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 8,
                children: [
                  if (turnOn != null)
                    OutlinedButton(
                      onPressed: _sending
                          ? null
                          : () {
                              _assumedBaseline = value?.decoded;
                              _send(turnOn, assumeOn: true);
                            },
                      child: const Text('On'),
                    ),
                  if (turnOff != null)
                    OutlinedButton(
                      onPressed: _sending
                          ? null
                          : () {
                              _assumedBaseline = value?.decoded;
                              _send(turnOff, assumeOn: false);
                            },
                      child: const Text('Off'),
                    ),
                ],
              ),
            ),
          if (_hasBrightnessControl) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  // A sun, which is what brightness looks like everywhere
                  // else on the phone; the half-shaded disc read as
                  // "contrast" or "dark mode".
                  Icons.wb_sunny_outlined,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                Expanded(
                  child: Slider(
                    // Without this a screen reader announces the bare number
                    // — "40" — and which of a light card's several numbers it
                    // is has to be guessed from focus order.
                    semanticFormatterCallback: (v) =>
                        'Brightness ${_brightnessLabel(v)}',
                    min: _brightnessMin,
                    max: _brightnessMax,
                    value: _effectiveBrightness,
                    label: _brightnessLabel(_effectiveBrightness),
                    onChanged: _sending
                        ? null
                        : (v) => setState(() {
                            _touchedBrightness = true;
                            _brightness = v;
                          }),
                    onChangeEnd: _sending
                        ? null
                        : (_) => _onBrightnessCommitted(),
                  ),
                ),
                Text(
                  _brightnessLabel(_effectiveBrightness),
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
          if (_setColor != null) ...[
            const SizedBox(height: 8),
            LightSwatchGrid(
              selected: _selectedSwatch,
              enabled: !_sending,
              onPick: (swatch) {
                setState(() {
                  _touchedColor = true;
                  _color = swatch;
                });
                _send(_setColor!);
              },
            ),
            CustomColorButton(
              current: _color,
              enabled: !_sending,
              onPick: (picked) {
                if (!mounted) return;
                setState(() {
                  _touchedColor = true;
                  _color = picked;
                });
                _send(_setColor!);
              },
            ),
          ],
          if (_effect case final effect?) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButton<double>(
                    key: const ValueKey('light-effect-picker'),
                    isExpanded: true,
                    hint: const Text('Choose an effect'),
                    value: effect.choices.any((c) => c.value == _effectValue)
                        ? _effectValue
                        : null,
                    items: [
                      for (final choice in effect.choices)
                        DropdownMenuItem(
                          value: choice.value,
                          child: Text(
                            choice.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _sending
                        ? null
                        : (picked) {
                            if (picked == null) return;
                            setState(() => _effectValue = picked);
                            _sendEffect();
                          },
                  ),
                ),
              ],
            ),
            for (final p in effect.extras)
              Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Icon(
                      Icons.tune,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      key: ValueKey('light-effect-param:${p.name}'),
                      semanticFormatterCallback: (v) =>
                          '${humanizeName(p.name)} ${v.round()}',
                      min: p.min!,
                      max: p.max!,
                      value: (_effectExtras[p.name] ?? p.min!).clamp(
                        p.min!,
                        p.max!,
                      ),
                      onChanged: _sending
                          ? null
                          : (v) => setState(
                              () => _effectExtras[p.name] = v.roundToDouble(),
                            ),
                      onChangeEnd: _sending ? null : (_) => _sendEffect(),
                    ),
                  ),
                  Text(
                    '${humanizeName(p.name)} '
                    '${(_effectExtras[p.name] ?? p.min!).round()}',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
          ],
          if (_hasUnclaimed) ...[
            const SizedBox(height: 8),
            UnclaimedActions(
              actions: _resolvedActions,
              claimed: _drawnRoles,
              onSend: _sendRole,
              onSendValue: (role, value) async {
                final action = _action(role);
                if (action != null) {
                  await _send(action, extra: {action.userParams.single: value});
                }
                return null;
              },
              sendingRole: _sendingRole,
              enabled: !_sending,
            ),
          ],
        ],
      ),
    );
  }

  Widget _statusLine(
    EntityLiveValue? value,
    bool? shownOn,
    ColorScheme scheme,
    TextTheme text,
  ) {
    final style = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    if (_sending) return Text('Sending...', style: style);
    if (_errorText != null) {
      return Text(
        _errorText!,
        style: text.bodySmall?.copyWith(color: scheme.error),
      );
    }
    // Nothing read and nothing sent yet: say the state is unknown (the
    // toggle is hidden for the same reason) rather than "Ready".
    if (shownOn == null) return Text('State unknown', style: style);
    // Lights commonly have no readable state at all (most strips are
    // write-only); a working blind control is normal, so only a live decode
    // earns a state line.
    // The exception is a position this card sent itself: the switch now
    // shows it, so the line says whose word that is.
    if (value == null || value.status != EntityValueStatus.live) {
      return Text(switch (_assumedOn) {
        true => 'On (sent)',
        false => 'Off (sent)',
        null => 'Ready',
      }, style: style);
    }
    return Text(switch (shownOn) {
      true => _assumedOn != null ? 'On (sent)' : 'On',
      false => _assumedOn != null ? 'Off (sent)' : 'Off',
    }, style: style);
  }
}
