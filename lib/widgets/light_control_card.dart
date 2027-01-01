// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/light_color_params.dart';
import '../core/error_text.dart';
import '../core/group_actions.dart';
import '../core/hex.dart';
import '../core/log.dart';
import '../core/unit_display.dart';
import '../core/value_format.dart';
import '../services/spec_codec.dart';
import 'announce.dart';
import 'decoded_value_widget.dart';
import 'entity_cards/entity_card_chrome.dart';
import 'entity_value.dart';
import 'filter_menu.dart';
import 'light_swatches.dart';
import 'unclaimed_actions.dart';
import '../core/entity_action_params.dart';

typedef _Whites = ({
  EntityActionDto action,
  double min,
  double max,
  bool lowIsWarm,
  int Function(double raw)? kelvin,
});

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

  /// The characteristics this device turned out to have, or null when that is
  /// not to hand. A lamp of a family may have no white to warm, or no colour.
  final Set<String>? discovered;

  const LightControlCard({
    super.key,
    required this.deviceId,
    required this.stateServiceUuid,
    required this.entity,
    required this.specYaml,
    this.spec,
    this.discovered,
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

  /// The values before the current drag or tap, to put back when the write
  /// is refused.
  bool _brightnessEditing = false;
  double? _brightnessBeforeEdit;
  bool _touchedBrightnessBeforeEdit = false;
  bool _whiteEditing = false;
  double? _whiteBeforeEdit;

  /// The effect last picked here, as the value the command takes. Null until
  /// the user picks one: no spec reports which effect is running, so the
  /// picker opens on its hint rather than on a first entry nobody chose.
  double? _effectValue;

  /// Positions of the effect command's other knobs (a speed, say) and what
  /// was picked of its modes, by parameter name; see [_extraValue].
  final Map<String, double> _effectExtras = {};

  /// Where one of those knobs stands, shown beside it: at its minimum until
  /// moved, but for a speed, whose minimum may be an effect standing still.
  double _extraValue(ParameterDto p) =>
      _effectExtras[p.name] ??
      (p.name == 'speed' ? ((p.min! + p.max!) / 2).roundToDouble() : p.min!);

  /// The white last picked here, as the command takes it.
  double? _white;

  EntityActionDto? get _turnOn => _action('turn_on');
  EntityActionDto? get _turnOff => _action('turn_off');
  EntityActionDto? get _setBrightness => _action('set_brightness');
  EntityActionDto? get _setColor => _action('set_color');

  /// What this lamp has somewhere to send.
  Iterable<EntityActionDto> get _actions => widget.entity.actions.where(
    (a) =>
        widget.discovered?.contains(normalizeUuid(a.characteristicUuid)) ??
        true,
  );

  EntityActionDto? _action(String role) =>
      _actions.where((a) => a.role == role).firstOrNull;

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
    'set_color_temperature',
  };

  /// [_claimedRoles] less what this build could not draw. `set_effect` is
  /// claimed only when [_effect] found a picker for it: an effect command
  /// whose value has no declared choices or bounds stays with
  /// [UnclaimedActions], which names it instead of guessing a control. A
  /// white whose warm end the spec does not say goes the same way.
  Set<String> get _drawnRoles => _claimedRoles.difference({
    if (_effect == null) 'set_effect',
    if (_whites == null) 'set_color_temperature',
  });

  /// The range of whites as something to slide along from warm to cool: which
  /// end of the raw numbers is warm, and what one is in kelvin where the spec
  /// says. Null when it leaves either open.
  _Whites? get _whites {
    final action = _action('set_color_temperature');
    if (action == null || action.userParams.length != 1) return null;
    final (min, max) = (action.min?.toDouble(), action.max?.toDouble());
    if (min == null || max == null || min >= max) return null;
    final p = _parametersOf(
      action,
    )?.where((p) => p.name == action.userParams.single).firstOrNull;
    if (p == null) return null;
    double shown(double raw) => displayValueFor(raw, p.scale, p.valueOffset);
    final kelvin = switch (p.unit?.toLowerCase()) {
      'k' || 'kelvin' => (double raw) => shown(raw).round(),
      'mired' || 'mireds' when shown(min) > 0 && shown(max) > 0 =>
        (double raw) => (1e6 / shown(raw)).round(),
      _ => null,
    };
    final bool lowIsWarm;
    if (kelvin != null) {
      lowIsWarm = kelvin(min) < kelvin(max);
    } else {
      // Only where it is written beside the number: "1 (warm) to 100 (cool)".
      bool lowIs(String word) => RegExp(
        '\\b${min.round()}\\b[^0-9]*$word',
        caseSensitive: false,
      ).hasMatch(p.description ?? '');
      if (lowIs('warm') == lowIs('cool')) return null;
      lowIsWarm = lowIs('warm');
    }
    return (
      action: action,
      min: min,
      max: max,
      lowIsWarm: lowIsWarm,
      kelvin: kelvin,
    );
  }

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
    'x',
    'y',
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

  List<ParameterDto>? _parametersOf(EntityActionDto action) =>
      commandOfAction(widget.spec, action)?.parameters;

  /// The `set_effect` action as something that can be drawn: which
  /// parameter picks the effect, the choices it offers, and the command's
  /// other knobs: a [modes] entry is one more thing to pick, which nothing
  /// may be sent without. Null when there is no such action or no honest
  /// picker for it — every remaining parameter must be bounded, since a control
  /// invented without knowing the value's shape is a dead control.
  ///
  /// The choices are the spec's own `allowed` values under its `labels`
  /// where it declares them, and otherwise the declared range, numbered.
  ({
    EntityActionDto action,
    String param,
    List<({double value, String label})> choices,
    List<({String param, List<({double value, String label})> choices})> modes,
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
        // Beside a `mode` it is the effect that is picked by number.
        open.where((p) => p.name.startsWith('effect')).firstOrNull ??
        open.where((p) => _effectParamNames.contains(p.name)).firstOrNull ??
        open.first;
    final choices = _effectChoices(picker, 'Effect');
    if (choices == null) return null;
    final modes =
        <({String param, List<({double value, String label})> choices})>[];
    final extras = <ParameterDto>[];
    for (final p in open) {
      if (identical(p, picker)) continue;
      if (_effectParamNames.contains(p.name)) {
        if (_effectChoices(p, humanizeName(p.name)) case final choices?) {
          modes.add((param: p.name, choices: choices));
          continue;
        }
      }
      final (min, max) = (p.min, p.max);
      if (min == null || max == null || max <= min) return null;
      if (p.scale != null || p.valueOffset != null) return null;
      extras.add(p);
    }
    return (
      action: action,
      param: picker.name,
      choices: choices,
      modes: modes,
      extras: extras,
    );
  }

  static List<({double value, String label})>? _effectChoices(
    ParameterDto p,
    String noun,
  ) {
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
                : '$noun ${allowed[i]}',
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
        (value: v.toDouble(), label: '$noun $v'),
    ];
  }

  /// Every resolved action in the shape [UnclaimedActions] reads. A role that
  /// takes a user parameter gets named there rather than drawn, since a
  /// control invented without knowing the value's shape is a dead control.
  List<UnclaimedAction> get _resolvedActions =>
      _actions.map(UnclaimedAction.ble).toList(growable: false);

  /// Gates the spacer as well as the widget: a light whose every resolved
  /// role is claimed must keep the exact layout it had, and a leading
  /// `SizedBox` in front of an empty widget is still 8 pixels.
  bool get _hasUnclaimed => _actions.any((a) => !_drawnRoles.contains(a.role));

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

  /// The brightness a colour command carries, where that is the only one.
  ParameterDto? get _colorBrightness {
    final action = _setColor;
    if (_setBrightness != null || action == null) return null;
    return _parametersOf(
      action,
    )?.where((p) => p.name == 'brightness' || p.name == 'level').firstOrNull;
  }

  /// The slider's position as [action] takes it in [name]: the same share of
  /// its own range, for a range need not be the slider's.
  double _brightnessFor(EntityActionDto action, String name) {
    final value = _effectiveBrightness;
    if (identical(action, _setBrightness)) return value.roundToDouble();
    final p = _parametersOf(action)?.where((p) => p.name == name).firstOrNull;
    final max = p?.max;
    if (max == null) return value.roundToDouble();
    return (value / _brightnessMax * max)
        .clamp(p?.min ?? 0, max)
        .roundToDouble();
  }

  /// A spec may state only one bound, which can lie past the assumed other
  /// one: put in order, or `clamp` throws.
  ({double min, double max}) get _brightnessRange {
    var min =
        _setBrightness?.min ??
        (_colorValue == null ? _colorBrightness?.min : 0) ??
        kUndeclaredBrightnessMin;
    var max =
        _setBrightness?.max ??
        (_colorValue == null ? _colorBrightness?.max : 100) ??
        kUndeclaredBrightnessMax;
    if (min > max) (min, max) = (max, min);
    return (min: min, max: max);
  }

  double get _brightnessMin => _brightnessRange.min;
  double get _brightnessMax => _brightnessRange.max;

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
        'brightness' || 'level' => _brightnessFor(action, p),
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
  /// its other knobs. Nothing goes out before an effect has been picked, and
  /// a mode where it asks for one: a speed slider moved first has no effect to
  /// apply to, and which effect a number is can depend on the mode.
  Future<bool> _sendEffect() async {
    final effect = _effect;
    final value = _effectValue;
    if (effect == null ||
        value == null ||
        effect.modes.any((m) => _effectExtras[m.param] == null)) {
      // Nothing was sent yet: keep the pick waiting for the other knob.
      return true;
    }
    return _send(
      effect.action,
      extra: {
        effect.param: value,
        for (final m in effect.modes) m.param: _effectExtras[m.param]!,
        for (final p in effect.extras) p.name: _extraValue(p),
      },
    );
  }

  /// False when it is known not to have been taken.
  Future<bool> _send(
    EntityActionDto action, {
    bool? assumeOn,
    Map<String, double> extra = const {},
  }) async {
    // Only a setpoint action can be a direct write with no command behind it;
    // a light role always names one. Guarding rather than asserting keeps a
    // malformed remote spec from crashing the panel.
    final commandName = action.commandName;
    if (commandName == null) return false;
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
      if (!mounted) return true;
      setState(() {
        _sending = false;
        _sendingRole = null;
        if (assumeOn != null) _assumedOn = assumeOn;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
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
      sayFailure(context, text);
      return writeOutcomeUnknown(e);
    }
  }

  /// Send the user's brightness: through the dedicated command when one
  /// resolved, else by re-sending the color command that carries it — but
  /// only once a color is known, since sending a made-up color to change
  /// brightness would visibly repaint the device.
  Future<void> _onBrightnessCommitted() async {
    final before = _brightnessBeforeEdit;
    final beforeTouched = _touchedBrightnessBeforeEdit;
    final edited = _brightnessEditing;
    _brightnessEditing = false;
    _brightnessBeforeEdit = null;
    final dedicated = _setBrightness;
    final bool sent;
    if (dedicated != null) {
      sent = await _send(dedicated);
    } else {
      final color = _setColor;
      // With no colour known it waits, as chosen, to go out with the first.
      if (color == null ||
          _color == null ||
          !(color.userParams.contains('brightness') || _colorValue != null)) {
        return;
      }
      sent = await _send(color);
    }
    if (!sent && mounted && edited) {
      setState(() {
        _brightness = before;
        _touchedBrightness = beforeTouched;
      });
    }
  }

  /// Send a role this card draws no control for, down the same path as every
  /// control above: same encoder, same busy state, same error text. A second
  /// sender here would be a second way for a write to go wrong quietly.
  ///
  /// No power assumption is passed. A `toggle` names no destination — its new
  /// position is only knowable from the next decode, and assuming one would
  /// paint a state the device may never have reached.
  Future<bool> _sendRole(String role) async {
    final action = _action(role);
    if (action == null) return false;
    // An unclaimed role promises nothing about the resulting position —
    // `toggle` inverts whatever the device holds — so an assumption left by an
    // earlier On/Off tap would keep the card reading "On (sent)" for a light
    // this send may have just turned off. A write-only light never produces
    // the live decode that would clear it. Same clearing the switch card does.
    setState(() => _assumedOn = null);
    return _send(action);
  }

  /// Seed control positions from the first live decode, and let a newer
  /// decode supersede an assumed power state. Untouched controls follow the
  /// device; touched ones belong to the user.
  void _absorb(EntityLiveValue? value) {
    if (value == null || value.status != EntityValueStatus.live) return;
    if (!identical(value.decoded, _assumedBaseline)) _assumedOn = null;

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

  /// Warm on the left whichever way the device counts.
  Widget _whiteRow(_Whites whites, TextTheme text, ColorScheme scheme) {
    final (:action, :min, :max, :lowIsWarm, :kelvin) = whites;
    double flip(double v) => lowIsWarm ? v : min + max - v;
    String said(double raw) => kelvin == null
        ? '${((flip(raw) - min) / (max - min) * 100).round()}% cool'
        : '${kelvin(raw)} K';
    final white = _white;
    final ends = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return Column(
      children: [
        LightSliderRow(
          icon: Icons.thermostat,
          valueLabel: white == null
              ? '—'
              : kelvin == null
              ? ''
              : said(white),
          slider: Slider(
            key: const ValueKey('light-white'),
            min: min,
            max: max,
            value: flip((white ?? flip(min)).clamp(min, max)),
            semanticFormatterCallback: (v) => _white == null
                ? 'Colour temperature not set'
                : 'Colour temperature ${said(flip(v))}',
            onChanged: _sending
                ? null
                : (v) {
                    final raw = flip(v).roundToDouble();
                    setState(() {
                      if (!_whiteEditing) {
                        _whiteEditing = true;
                        _whiteBeforeEdit = _white;
                      }
                      _white = raw;
                    });
                  },
            onChangeEnd: _sending
                ? null
                : (v) async {
                    final raw = flip(v).roundToDouble();
                    final before = _whiteBeforeEdit;
                    final edited = _whiteEditing;
                    _whiteEditing = false;
                    _whiteBeforeEdit = null;
                    setState(() => _white = raw);
                    final sent = await _send(
                      action,
                      extra: {action.userParams.single: raw},
                    );
                    if (!sent && mounted && edited) {
                      setState(() => _white = before);
                    }
                  },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Warm', style: ends),
              Text('Cool', style: ends),
            ],
          ),
        ),
      ],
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
      decoration: entityCardDecoration(scheme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              EntityIconTile(
                icon: shownOn == true
                    ? Icons.lightbulb
                    : Icons.lightbulb_outline,
                background: shownOn == true && _color != null
                    ? _color!.withValues(alpha: 0.25)
                    : scheme.secondaryContainer,
                foreground: shownOn == true
                    ? scheme.primary
                    : scheme.onSecondaryContainer,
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
                    EntityCardTitle(widget.entity.name, container: true),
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
            LightSliderRow(
              // A sun, which is what brightness looks like everywhere else
              // on the phone; the half-shaded disc read as "contrast" or
              // "dark mode".
              icon: Icons.wb_sunny_outlined,
              valueLabel: _brightnessLabel(_effectiveBrightness),
              slider: Slider(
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
                        if (!_brightnessEditing) {
                          _brightnessEditing = true;
                          _brightnessBeforeEdit = _brightness;
                          _touchedBrightnessBeforeEdit = _touchedBrightness;
                        }
                        _touchedBrightness = true;
                        _brightness = v;
                      }),
                onChangeEnd: _sending ? null : (_) => _onBrightnessCommitted(),
              ),
            ),
          ],
          if (_whites case final whites?) ...[
            const SizedBox(height: 8),
            _whiteRow(whites, text, scheme),
          ],
          if (_setColor != null) ...[
            const SizedBox(height: 8),
            LightColorPicker(
              current: _color,
              enabled: !_sending,
              onPick: (picked) async {
                final beforeColor = _color;
                final beforeTouched = _touchedColor;
                setState(() {
                  _touchedColor = true;
                  _color = picked;
                });
                final sent = await _send(_setColor!);
                if (!sent && mounted) {
                  setState(() {
                    _color = beforeColor;
                    _touchedColor = beforeTouched;
                  });
                }
              },
            ),
          ],
          if (_effect case final effect?) ...[
            const SizedBox(height: 8),
            FilterMenu(
              key: const ValueKey('light-effect-picker'),
              label: 'Effect',
              value: _effectValue,
              choices: effect.choices,
              onPick: _sending
                  ? null
                  : (picked) async {
                      final before = _effectValue;
                      setState(() => _effectValue = picked);
                      if (!await _sendEffect() && mounted) {
                        setState(() => _effectValue = before);
                      }
                    },
            ),
            for (final (:param, :choices) in effect.modes) ...[
              const SizedBox(height: 12),
              FilterMenu(
                key: ValueKey('light-effect-param:$param'),
                label: humanizeName(param),
                value: _effectExtras[param],
                choices: choices,
                onPick: _sending
                    ? null
                    : (picked) async {
                        final before = _effectExtras[param];
                        final hadBefore = _effectExtras.containsKey(param);
                        setState(() => _effectExtras[param] = picked);
                        if (!await _sendEffect() && mounted) {
                          setState(() {
                            if (hadBefore) {
                              _effectExtras[param] = before!;
                            } else {
                              _effectExtras.remove(param);
                            }
                          });
                        }
                      },
              ),
            ],
            if (_effectValue != null &&
                effect.modes.any((m) => _effectExtras[m.param] == null))
              const Text('Pick a mode too, to start the effect.'),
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
                      value: _extraValue(p),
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
                    '${_extraValue(p).round()}',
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
              onSend: (role) async {
                await _sendRole(role);
              },
              onSendValue: (role, value) async {
                final action = _action(role);
                if (action == null) return false;
                return _send(action, extra: {action.userParams.single: value});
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
