// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/color_names.dart';
import '../core/error_text.dart';
import '../core/group_actions.dart';
import '../core/pride_flags.dart' show Rgb;
import '../providers/network_control_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/spec_codec.dart';
import 'announce.dart';
import 'entity_cards/entity_card_chrome.dart';
import 'light_swatches.dart';
import 'unclaimed_actions.dart';

/// A LIFX `light` entity as working controls: power, colour, brightness,
/// colour temperature and — on a multizone strip — per-zone colour.
///
/// The Wi-Fi counterpart of [LightControlCard], one transport over: it renders
/// each action's bytes through the Rust codec and sends them over UDP with
/// [LifxControlClient], and reads the strip's live state the same way (a
/// request whose reply the codec decodes). Only the roles that actually
/// resolved are drawn, so a bulb without multizone shows no zone row.
///
/// A LIFX light acknowledges a set but does not report the result, so the card
/// shows the position it was told and lets a later live read correct it. One
/// that never answers a read keeps those positions; one that does not
/// acknowledge a set is not shown obeying it.
class NetworkLightCard extends ConsumerStatefulWidget {
  final NetworkEntityDto entity;
  final String specYaml;

  /// The device's IP, from discovery.
  final String host;

  /// The device MAC in `d0:73:d5:…` form, or empty when discovery has not
  /// supplied one — an empty target still addresses the single host we unicast
  /// to, which is what LIFX firmware accepts.
  final String targetMac;

  /// The generic-path sender, for a `light` entity whose transport is NOT
  /// `lifx`: the screen's own send pipeline, routing by the action's declared
  /// transport. On the LIFX path this is unused — and a non-LIFX light with
  /// no sender simply renders its controls disabled, which is safer than the
  /// old behavior of firing LIFX datagrams at whatever the entity was.
  ///
  /// Answers whether the device took the command. The screen reports a failure
  /// itself and does not rethrow, so without this the card would record what it
  /// sent as though it had landed.
  final Future<bool> Function(
    NetworkActionDto action,
    Map<String, String> values,
  )?
  sendAction;

  /// The generic path's live state, from the screen's ordinary poll: the
  /// entity's decoded on/off, brightness and colour temperature readings
  /// (the last in the set_color_temperature action's own unit — an
  /// Elgato's mireds). A LIFX light reads its own state and ignores these.
  /// Null means the poll has not said.
  final bool? initialOn;
  final double? initialBrightness;
  final double? initialColorTemperature;

  /// The effects the device lists for itself, by the number it takes, and the
  /// one it is on. Empty when the spec names them, or nothing does.
  final List<({double value, String label})> effects;
  final double? initialEffect;

  /// Whether discovery heard this unit list per-row colour among the methods it
  /// answers. A plain Yeelight bulb reaches this card through the same spec as
  /// a cube, because the token that identifies both cannot tell them apart;
  /// its `support` header can, and this is that answer.
  final bool supportsSegments;

  const NetworkLightCard({
    super.key,
    required this.entity,
    required this.specYaml,
    required this.host,
    required this.targetMac,
    this.sendAction,
    this.initialOn,
    this.initialBrightness,
    this.initialColorTemperature,
    this.effects = const [],
    this.initialEffect,
    this.supportsSegments = false,
  });

  /// Whether this entity rides the dedicated LIFX binary-UDP handler.
  bool get isLifx => entity.transport == 'lifx';

  /// Whether this entity is a legacy LimitlessLED bridge's: write-only, with
  /// four zones the protocol addresses and nothing reports.
  bool get isLimitlessled => entity.transport == kLimitlessledTransport;

  @override
  ConsumerState<NetworkLightCard> createState() => _NetworkLightCardState();
}

class _NetworkLightCardState extends ConsumerState<NetworkLightCard> {
  bool _sending = false;
  String? _errorText;

  /// Which role is in flight. `_sending` says a send is running but not which
  /// one, and the unclaimed row needs the difference: it spins the button that
  /// was pressed instead of every button at once.
  String? _sendingRole;

  /// Assumed power position after a send, until a live read reports truth.
  bool? _assumedOn;

  /// Local control positions, seeded from the first live read; after the user
  /// touches a control their position wins.
  Color _color = lightSwatches.first;

  /// Whether [_color] is the light's colour — read from it, or picked here —
  /// rather than the white the field starts at. Until then no swatch is
  /// marked: a light of unknown colour is not "white, selected".
  bool _colorKnown = false;
  double _brightness = 255;

  /// The position before the current drag, put back if the write is refused.
  bool _brightnessEditing = false;
  double? _brightnessBeforeEdit;

  /// Null until a reading or a drag says what it is. It used to start at an
  /// invented 3500 K, clamped into the action's range: an Elgato (143..344
  /// mired) opened at "344 mired" and the screen reader announced that as
  /// the light's setting. Unset, the thumb rests at the bottom and nothing
  /// names that resting place as a temperature.
  double? _colorTemperature;
  bool _colorTemperatureEditing = false;
  double? _colorTemperatureBeforeEdit;
  bool _seeded = false;

  /// The strip's zones, once a live read reports them. Empty until then; drives
  /// the per-zone row. `_selectedZone` null means "the whole strip".
  List<Color> _zoneColors = const [];
  int? _selectedZone;

  /// A bridge's zone to address, 1-4; null means all of them.
  int? _bridgeZone;

  /// What was last sent to each of a bridge's zones, null where nothing has
  /// been. One value would not do: nothing reads a bridge back, so a position
  /// recorded for one zone would stand in for the other three until the screen
  /// closed.
  final List<bool?> _bridgeZonesOn = List.filled(_bridgeZones, null);

  static const _bridgeZones = 4;

  /// A cube's row colours as last taken, by a row edit or a whole-lamp colour:
  /// `set_segment_rgb` carries every row, so a row edit restates the others from
  /// here. The protocol cannot read them back, so they start unlit, which is
  /// also what the wire calls a row left at 0.
  final List<Color> _rowColors = List.filled(_rowsPerModule, Colors.black);

  /// The row the swatches paint; null means the whole lamp.
  int? _selectedRow;

  /// Rows on one 5x5 module. A stack has more, and nothing in the protocol says
  /// how many are attached, so what this paints is the first module.
  static const _rowsPerModule = 5;

  NetworkActionDto? _action(String role) {
    for (final action in widget.entity.actions) {
      if (action.role == role) return action;
    }
    return null;
  }

  NetworkActionDto? get _turnOn => _action('turn_on');
  NetworkActionDto? get _turnOff => _action('turn_off');
  NetworkActionDto? get _setColor => _action('set_color');
  NetworkActionDto? get _setBrightness => _action('set_brightness');
  NetworkActionDto? get _setColorTemperature =>
      _action('set_color_temperature');
  NetworkActionDto? get _setZoneColor => _action('set_zone_color');
  NetworkActionDto? get _setSegments => _action('set_segments');

  /// The roles the getters above look up — what this card answers for, even
  /// where it draws nothing: a strip that never reported its zones shows no
  /// zone row, and `set_zone_color` is still this card's to handle. Everything
  /// else the entity resolved goes to [UnclaimedActions], so a role added to
  /// the table cannot land on a light card and be drawn by nobody.
  static const _claimedRoles = <String>{
    'turn_on',
    'turn_off',
    'set_color',
    'set_brightness',
    'set_color_temperature',
    'set_zone_color',
    'set_segments',
  };

  /// The part of [_claimedRoles] this build actually draws, which is what
  /// [UnclaimedActions] must be told. Claiming the whole table hid a role
  /// the card then drew nowhere, with nothing on screen saying so: Yeelight
  /// colour in an encoding nothing here knows gets no swatches (see
  /// [_carriesColor]), and a lone turn_on or turn_off gets no switch. Handed
  /// on, the first is named in the "no control here yet" note and a lone
  /// power role becomes a button. [_claimedRoles] stays the full list,
  /// the lexical contract claimed_roles_consistency_test checks.
  ///
  /// set_color counts only when it carries rgb itself: a swatch with no
  /// zone selected sends set_color, so a zone action carrying rgb drew no
  /// set_color control — and on the generic path no zone can be selected
  /// at all (see [_zonesReachable]).
  Set<String> _drawnRoles({required bool hasToggle}) {
    return {
      for (final role in _claimedRoles)
        if (switch (role) {
          'turn_on' || 'turn_off' => hasToggle,
          'set_color' => _carriesColor(_setColor),
          'set_zone_color' => _zonesReachable,
          _ => true,
        })
          role,
    };
  }

  /// Whether set_zone_color has a control: the zone row, whose colours only
  /// the LIFX zone read supplies. On the generic path the row never draws,
  /// so the swatches sent set_color there whatever the zone action carried
  /// — a set_color that, if it existed, did not take rgb.
  bool get _zonesReachable => widget.isLifx && _carriesRgb(_setZoneColor);

  /// Whether a colour action can carry what the swatches send. LIFX renders
  /// its own bytes. On the generic path the card sends red/green/blue (and
  /// brightness, and a zone), so the action must own exactly those names: a
  /// spec that packs colour into ONE parameter (Yeelight's `rgb`, an HSV
  /// hue, a hex string) needs an encoding the spec has not declared and the
  /// card must not guess — drawing swatches there was a control that failed
  /// on every tap with the parameter missing.
  bool _carriesRgb(NetworkActionDto? action) {
    if (action == null) return false;
    if (widget.isLifx) return true;
    const sendable = {'red', 'green', 'blue', 'brightness', 'zone'};
    final owned = action.userParams;
    return owned.contains('red') &&
        owned.contains('green') &&
        owned.contains('blue') &&
        owned.every(sendable.contains);
  }

  /// Whether a colour action takes what a swatch says: three channels, or the
  /// single encoded value [networkColorValues] knows how to fill.
  bool _carriesColor(NetworkActionDto? action) =>
      _carriesRgb(action) ||
      (action != null &&
          networkColorValues(action, const (r: 255, g: 0, b: 0)) != null);

  /// The rows are drawn for a unit that said it takes them.
  bool get _rowsReachable => _setSegments != null && widget.supportsSegments;

  /// The swatches this light can show. A hue wheel has no white, so offering
  /// one would be a press that sends nothing.
  List<Color> get _swatches {
    final action = _setColor;
    if (action == null || _carriesRgb(action)) return lightSwatches;
    return [
      for (final swatch in lightSwatches)
        if (networkColorValues(action, _rgbOf(swatch)) != null) swatch,
    ];
  }

  /// What a command [role] does to a light's power beyond what it says.
  ///
  /// On a legacy bridge a colour or brightness byte addresses nothing, so the
  /// codec sends the zone's ON ahead of it (`limitlessled::render_request`), and
  /// there is no poll to report the light came on: true of the zones that send
  /// addressed, and of no others. Null everywhere else: on any other light a
  /// colour says nothing about power that this card could know.
  bool? _impliedPower(String role) =>
      widget.isLimitlessled && (role == 'set_color' || role == 'set_brightness')
      ? true
      : null;

  /// Record [on] for the zone a send addressed, or for all of them.
  void _recordBridgePower(int? zone, bool on) {
    if (zone == null) {
      _bridgeZonesOn.fillRange(0, _bridgeZones, on);
    } else {
      _bridgeZonesOn[zone - 1] = on;
    }
  }

  /// Whether "All" is selected over zones that were not all last told the same
  /// thing, including zones told nothing. No position of a switch is true of
  /// that, so the card offers both commands instead of drawing one.
  bool get _bridgeZonesDiffer =>
      widget.isLimitlessled &&
      _bridgeZone == null &&
      _bridgeZonesOn.toSet().length > 1;

  /// The power position to show. On a bridge it is the selection's: the zone's
  /// last command, or under "All" the one they share, and null when there is
  /// none to state.
  bool? get _shownOn {
    if (!widget.isLimitlessled) return _assumedOn;
    final zone = _bridgeZone;
    if (zone != null) return _bridgeZonesOn[zone - 1];
    return _bridgeZonesDiffer ? null : _bridgeZonesOn.first;
  }

  static Rgb _rgbOf(Color color) => (
    r: (color.r * 255).round(),
    g: (color.g * 255).round(),
    b: (color.b * 255).round(),
  );

  /// The one value a single-parameter action takes, by role: what the card
  /// calls it, before it is renamed to the spec's own parameter name. The
  /// historical `kelvin` key is only an internal slot; the action's declared
  /// unit decides what the slider displays and what the value means.
  static const _primaryValueOf = {
    'set_brightness': 'brightness',
    'set_color_temperature': 'kelvin',
  };

  bool get _hasBrightness =>
      _setBrightness != null ||
      (_setColor?.userParams.contains('brightness') ?? false);

  /// The brightness slider's range: LIFX's 0..255 on its own path; on the
  /// generic path whatever the resolved action declares (Kasa's 1..100),
  /// falling back to the shared undeclared range (group_actions.dart's, so
  /// a group percentage and this slider agree) when the spec states none.
  ///
  /// A spec may state only one bound, which can lie past the assumed other
  /// one: put in order, or `clamp` throws.
  ({double min, double max}) get _brightnessRange {
    if (widget.isLifx) return (min: 0, max: 255);
    var min = _setBrightness?.min?.toDouble() ?? kUndeclaredBrightnessMin;
    var max = _setBrightness?.max?.toDouble() ?? kUndeclaredBrightnessMax;
    if (min > max) (min, max) = (max, min);
    return (min: min, max: max);
  }

  double get _brightnessMin => _brightnessRange.min;
  double get _brightnessMax => _brightnessRange.max;

  ({double min, double max}) get _colorTemperatureRange {
    var min = (_setColorTemperature?.min ?? 1500).toDouble();
    var max = (_setColorTemperature?.max ?? 9000).toDouble();
    if (min > max) (min, max) = (max, min);
    return (min: min, max: max);
  }

  double get _colorTemperatureMin => _colorTemperatureRange.min;
  double get _colorTemperatureMax => _colorTemperatureRange.max;
  double get _colorTemperatureValue =>
      (_colorTemperature ?? _colorTemperatureMin).clamp(
        _colorTemperatureMin,
        _colorTemperatureMax,
      );

  String _formatColorTemperature(double value, {bool spoken = false}) {
    final unit = _setColorTemperature?.unit ?? 'K';
    final suffix = switch (unit.toLowerCase()) {
      'k' || 'kelvin' => spoken ? 'kelvin' : 'K',
      '%' || 'percent' => spoken ? 'percent' : '%',
      _ => unit,
    };
    return switch (suffix) {
      'K' || 'kelvin' || '%' || 'percent' => '${value.round()}$suffix',
      _ => '${value.round()} $suffix',
    };
  }

  @override
  void initState() {
    super.initState();
    // The live-read path is LIFX's own protocol; a generic light's state
    // arrives through the screen's ordinary poll instead.
    if (widget.isLifx) {
      // Read live state without blocking the first frame: the controls render
      // immediately and correct themselves if the device answers.
      unawaited(_readState());
      if (_setZoneColor != null) unawaited(_readZones());
    } else {
      _assumedOn = widget.initialOn;
      _brightness = widget.initialBrightness ?? _brightnessMax;
      _colorTemperature = widget.initialColorTemperature;
    }
  }

  @override
  void didUpdateWidget(covariant NetworkLightCard old) {
    super.didUpdateWidget(old);
    // A fresh poll reading supersedes the assumed position on the generic
    // path, exactly as a LIFX live read does.
    if (widget.isLifx || _sending) return;
    if (widget.initialOn != old.initialOn) _assumedOn = widget.initialOn;
    if (widget.initialBrightness != null &&
        widget.initialBrightness != old.initialBrightness) {
      _brightness = widget.initialBrightness!;
    }
    if (widget.initialColorTemperature != null &&
        widget.initialColorTemperature != old.initialColorTemperature) {
      _colorTemperature = widget.initialColorTemperature;
    }
  }

  /// After a generic send, take the screen's reading over the card's own
  /// assumption — whether or not the reading CHANGED.
  ///
  /// The screen's sender catches every failure itself (its banner says
  /// what went wrong) and never rethrows, so on this path the card cannot
  /// tell a refused command from an accepted one. It used to assume the
  /// position it sent regardless, and [didUpdateWidget] only takes a
  /// reading that moved: a refused Off left the poll saying On, unchanged,
  /// so the card read Off — and the slider kept its dragged value — for as
  /// long as the screen stayed open. The sender awaits its own read-back,
  /// so by here the reading is as fresh as the screen has; if the rebuild
  /// carrying it is still to come, [didUpdateWidget] takes it then,
  /// because that one did change. With no reading at all the assumption is
  /// the best there is.
  void _reseedFromPoll(bool? assumeOn) {
    _assumedOn = widget.initialOn ?? assumeOn ?? _assumedOn;
    final brightness = widget.initialBrightness;
    if (brightness != null) _brightness = brightness;
    final colorTemperature = widget.initialColorTemperature;
    if (colorTemperature != null) _colorTemperature = colorTemperature;
  }

  Map<String, double> _colorParams({double? brightnessOverride}) {
    final params = <String, double>{
      'red': _color.r * 255.0,
      'green': _color.g * 255.0,
      'blue': _color.b * 255.0,
    };
    if (_hasBrightness) {
      params['brightness'] = (brightnessOverride ?? _brightness)
          .roundToDouble();
    }
    return params;
  }

  /// Send one role, and say whether the light took it. On the LIFX path this
  /// renders the action's bytes through the codec and sends them over UDP until
  /// they are acknowledged; the light says no more than that, so [assumeOn]
  /// records the position to show. On the generic path the screen's sender
  /// routes by the action's own transport; a non-LIFX light must never see a
  /// LIFX datagram.
  Future<bool> _send(
    String action,
    Map<String, double> params, {
    bool? assumeOn,
  }) async {
    final sentColor = _color;
    final sentZone = _bridgeZone;
    var delivered = true;
    setState(() {
      _sending = true;
      _sendingRole = action;
      _errorText = null;
    });
    try {
      if (widget.isLifx) {
        final codec = ref.read(specCodecProvider);
        final client = ref.read(lifxControlClientProvider);
        final sequence = client.nextSequence();
        final bytes = await codec.renderLifxCommand(
          action: action,
          params: params,
          targetMac: widget.targetMac,
          sequence: sequence,
        );
        await client.command(widget.host, bytes, sequence: sequence);
      } else {
        final resolved = _action(action);
        final send = widget.sendAction;
        if (resolved == null || send == null) {
          throw StateError('no generic path for $action');
        }
        // The card names its values by role vocabulary ('brightness',
        // 'kelvin'); a one-value action takes the role's value under
        // whatever the spec called its parameter (Yeelight's `ct`). Chosen
        // by role, not by how many values the card had: the temperature
        // slider also sends brightness, and that extra key used to defeat
        // the rename, so `ct` was missing on every send. A multi-value
        // action gets only the names it owns.
        final owned = resolved.userParams;
        final primary =
            params[_primaryValueOf[action]] ??
            (params.length == 1 ? params.values.first : null);
        final chosen = owned.length == 1 && primary != null
            ? {owned.first: primary}
            : {
                for (final entry in params.entries)
                  if (owned.contains(entry.key)) entry.key: entry.value,
              };
        final values = <String, String>{
          for (final entry in chosen.entries)
            entry.key: entry.value.round().toString(),
          if (action == 'set_color' && !_carriesRgb(resolved))
            ...?networkColorValues(resolved, _rgbOf(_color)),
          if (widget.isLimitlessled && sentZone != null) 'zone': '$sentZone',
        };
        delivered = await send(resolved, values);
      }
      if (!mounted) return delivered;
      setState(() {
        _sending = false;
        _sendingRole = null;
        if (widget.isLifx) {
          if (assumeOn != null) _assumedOn = assumeOn;
        } else if (widget.isLimitlessled) {
          final power = delivered ? assumeOn ?? _impliedPower(action) : null;
          if (power != null) _recordBridgePower(sentZone, power);
        } else {
          _reseedFromPoll(delivered ? assumeOn : null);
          // A power command that was not delivered, on a light with no
          // reading to fall back on: the position is unknown again, not
          // whatever an earlier send had left assumed.
          if (!delivered && assumeOn != null && widget.initialOn == null) {
            _assumedOn = null;
          }
        }
        if (delivered && action == 'set_color') {
          _rowColors.fillRange(0, _rowColors.length, sentColor);
        }
      });
      return delivered;
    } catch (e) {
      if (!mounted) return false;
      final text = friendlyErrorText(
        e,
        context: 'send $action',
        fallback: 'The light did not accept that command.',
      );
      setState(() {
        _sending = false;
        _sendingRole = null;
        _errorText = text;
        // A LIFX light that did not answer a power command is neither on nor
        // off as far as this card can say, whatever was assumed before.
        if (widget.isLifx && assumeOn != null) _assumedOn = null;
      });
      announce(context, text);
      return false;
    }
  }

  /// Apply the current colour: to the whole strip, or to the selected zone,
  /// whose chip takes it once the strip has. Answers whether the light took
  /// it, so a caller can put back what it showed before a refusal.
  Future<bool> _applyColor() async {
    final row = _selectedRow;
    final segments = _setSegments;
    if (row != null && segments != null && _rowsReachable) {
      return _sendRows(segments, row, _color);
    }
    final zone = _selectedZone;
    if (zone != null && _carriesRgb(_setZoneColor)) {
      final params = _colorParams()..['zone'] = zone.toDouble();
      final color = _color;
      final taken = await _send('set_zone_color', params);
      if (!taken || !mounted || zone >= _zoneColors.length) return taken;
      setState(
        () => _zoneColors = [
          for (var i = 0; i < _zoneColors.length; i++)
            i == zone ? color : _zoneColors[i],
        ],
      );
      return true;
    }
    return _send('set_color', _colorParams());
  }

  /// Paint the rows: one request carrying all of them, packed the way a whole
  /// lamp's `rgb` is, since `set_segment_rgb` has no way to name just one.
  ///
  /// [row] joins the cached rows only once the lamp has taken it: a refused
  /// colour held there would be restated by the next row edit.
  Future<bool> _sendRows(NetworkActionDto action, int row, Color color) async {
    final send = widget.sendAction;
    if (send == null) return false;
    final proposed = List<Color>.of(_rowColors)..[row] = color;
    setState(() {
      _sending = true;
      _sendingRole = action.role;
      _errorText = null;
    });
    try {
      final colours = [
        for (final colour in proposed)
          () {
            final rgb = _rgbOf(colour);
            return (rgb.r << 16) | (rgb.g << 8) | rgb.b;
          }(),
      ];
      final delivered = await send(action, {
        action.userParams.first: '$colours',
      });
      if (!mounted) return delivered;
      setState(() {
        _sending = false;
        _sendingRole = null;
        if (delivered) _rowColors.setAll(0, proposed);
      });
      return delivered;
    } catch (e) {
      if (!mounted) return false;
      final text = friendlyErrorText(
        e,
        context: 'send ${action.role}',
        fallback: 'The light did not accept that command.',
      );
      setState(() {
        _sending = false;
        _sendingRole = null;
        _errorText = text;
      });
      announce(context, text);
      return false;
    }
  }

  Future<void> _readState() async {
    try {
      final codec = ref.read(specCodecProvider);
      final client = ref.read(lifxControlClientProvider);
      final seq = client.nextSequence();
      final req = await codec.buildLifxStateRequest(
        targetMac: widget.targetMac,
        sequence: seq,
      );
      final reply = await client.request(widget.host, req, sequence: seq);
      if (reply == null || !mounted) return;
      final state = await codec.decodeLifxState(bytes: reply);
      if (!mounted || _seeded) return;
      setState(() {
        _assumedOn = state.powerOn;
        _color = Color.fromARGB(255, state.red, state.green, state.blue);
        _colorKnown = true;
        _brightness = state.brightness.toDouble();
        if (state.kelvin > 0) _colorTemperature = state.kelvin.toDouble();
        _seeded = true;
      });
    } catch (_) {
      // A read that fails leaves the assumed positions in place; the controls
      // still work. Nothing to surface — the user did not ask for a read.
    }
  }

  Future<void> _readZones() async {
    try {
      final codec = ref.read(specCodecProvider);
      final client = ref.read(lifxControlClientProvider);
      final seq = client.nextSequence();
      final req = await codec.buildLifxZonesRequest(
        targetMac: widget.targetMac,
        start: 0,
        end: 255,
        sequence: seq,
      );
      final reply = await client.request(widget.host, req, sequence: seq);
      if (reply == null || !mounted) return;
      final zones = await codec.decodeLifxZones(bytes: reply);
      if (!mounted || zones.colors.isEmpty) return;
      setState(() {
        _zoneColors = [
          for (final c in zones.colors)
            Color.fromARGB(255, c.red, c.green, c.blue),
        ];
      });
    } catch (_) {
      // As with state: a strip that will not report its zones still takes
      // per-zone writes; the row just launches without live colours.
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final turnOn = _turnOn;
    final turnOff = _turnOff;
    final hasToggle = turnOn != null && turnOff != null;
    final shownOn = _shownOn;
    final resolved = [
      for (final action in widget.entity.actions)
        UnclaimedAction.network(
          action,
          options: widget.entity.options,
          effects: widget.effects,
          effect: widget.initialEffect,
        ),
    ];
    // Asked here rather than left to the widget so the gap above it appears
    // only when there is something to separate: a light that draws every role
    // it resolved must be the same height it always was.
    final claimed = _drawnRoles(hasToggle: hasToggle);
    final hasUnclaimed = resolved.any((a) => !claimed.contains(a.role));

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                EntityIconTile(
                  icon: shownOn == true
                      ? Icons.lightbulb
                      : Icons.lightbulb_outline,
                  background: shownOn == true
                      ? _color.withValues(alpha: 0.25)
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
                      // A heading, so a screen reader can jump from one
                      // control card to the next.
                      EntityCardTitle(
                        widget.entity.name,
                        maxLines: 3,
                        container: true,
                      ),
                      const SizedBox(height: 2),
                      _statusLine(shownOn, scheme, text, hasToggle: hasToggle),
                    ],
                  ),
                ),
                if (hasToggle && _bridgeZonesDiffer) ...[
                  TextButton(
                    key: const Key('bridge-all-on'),
                    onPressed: _sending
                        ? null
                        : () => _send('turn_on', const {}, assumeOn: true),
                    child: const Text('All on'),
                  ),
                  TextButton(
                    key: const Key('bridge-all-off'),
                    onPressed: _sending
                        ? null
                        : () => _send('turn_off', const {}, assumeOn: false),
                    child: const Text('All off'),
                  ),
                ] else if (hasToggle && shownOn != null)
                  // Named, or a screen reader says only "switch, on".
                  Semantics(
                    container: true,
                    label: widget.entity.name,
                    child: Switch(
                      value: shownOn,
                      onChanged: _sending
                          ? null
                          : (on) => _send(
                              on ? 'turn_on' : 'turn_off',
                              const {},
                              assumeOn: on,
                            ),
                    ),
                  ),
              ],
            ),
            // Nothing has said whether the light is on, and a Switch has to
            // show a position: the only one it could show is Off, on a lamp
            // that may be lit. Two buttons say what they send and claim
            // nothing. On first, as elsewhere. On their own row: beside the
            // name they left it a few characters' width on a small phone.
            if (hasToggle && !_bridgeZonesDiffer && shownOn == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FilledButton.tonal(
                      onPressed: _sending
                          ? null
                          : () => _send('turn_on', const {}, assumeOn: true),
                      child: Text(
                        'On',
                        semanticsLabel: 'Turn on ${widget.entity.name}',
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _sending
                          ? null
                          : () => _send('turn_off', const {}, assumeOn: false),
                      child: Text(
                        'Off',
                        semanticsLabel: 'Turn off ${widget.entity.name}',
                      ),
                    ),
                  ],
                ),
              ),
            if (_hasBrightness) ...[
              const SizedBox(height: 8),
              LightSliderRow(
                icon: Icons.brightness_6,
                valueLabel: '${_brightness.round()}',
                slider: Slider(
                  semanticFormatterCallback: (v) => 'Brightness ${v.round()}',
                  min: _brightnessMin,
                  max: _brightnessMax,
                  value: _brightness.clamp(_brightnessMin, _brightnessMax),
                  label: '${_brightness.round()}',
                  onChanged: _sending
                      ? null
                      : (v) => setState(() {
                          if (!_brightnessEditing) {
                            _brightnessEditing = true;
                            _brightnessBeforeEdit = _brightness;
                          }
                          _brightness = v;
                        }),
                  onChangeEnd: _sending ? null : (_) => _commitBrightness(),
                ),
              ),
            ],
            if (_setColorTemperature != null) ...[
              const SizedBox(height: 4),
              LightSliderRow(
                icon: Icons.thermostat,
                // The '—' a treadmill with no target shows; the slider says
                // it aloud as "not set".
                valueLabel: _colorTemperature == null
                    ? '—'
                    : _formatColorTemperature(_colorTemperatureValue),
                slider: Slider(
                  min: _colorTemperatureMin,
                  max: _colorTemperatureMax,
                  value: _colorTemperatureValue,
                  semanticFormatterCallback: (v) => _colorTemperature == null
                      ? 'Colour temperature not set'
                      : 'Colour temperature ${_formatColorTemperature(v, spoken: true)}',
                  label: _colorTemperature == null
                      ? null
                      : _formatColorTemperature(_colorTemperatureValue),
                  onChanged: _sending
                      ? null
                      : (v) => setState(() {
                          if (!_colorTemperatureEditing) {
                            _colorTemperatureEditing = true;
                            _colorTemperatureBeforeEdit = _colorTemperature;
                          }
                          _colorTemperature = v;
                        }),
                  // The released value itself, which is never null and
                  // is what the drag's last onChanged already set.
                  onChangeEnd: _sending
                      ? null
                      : (v) async {
                          final before = _colorTemperatureBeforeEdit;
                          final edited = _colorTemperatureEditing;
                          _colorTemperatureEditing = false;
                          _colorTemperatureBeforeEdit = null;
                          setState(() => _colorTemperature = v);
                          final sent = await _send('set_color_temperature', {
                            'kelvin': v.roundToDouble(),
                            if (_hasBrightness)
                              'brightness': _brightness.roundToDouble(),
                          });
                          if (!sent &&
                              mounted &&
                              edited &&
                              (widget.isLifx ||
                                  widget.initialColorTemperature == null)) {
                            setState(() => _colorTemperature = before);
                          }
                        },
                ),
              ),
            ],
            if (_carriesRgb(_setZoneColor) && _zoneColors.length > 1) ...[
              const SizedBox(height: 10),
              _zoneRow(scheme, text),
            ],
            if (widget.isLimitlessled) ...[
              const SizedBox(height: 10),
              _chipRow(
                text,
                scheme,
                label: 'Zones',
                count: 4,
                keyPrefix: 'bridge-zone',
                itemLabel: (i) => 'Zone ${i + 1}',
                selected: _bridgeZone == null ? null : _bridgeZone! - 1,
                onSelected: (i) =>
                    setState(() => _bridgeZone = i == null ? null : i + 1),
              ),
            ],
            if (_rowsReachable) ...[
              const SizedBox(height: 10),
              _chipRow(
                text,
                scheme,
                label: 'Rows',
                count: _rowsPerModule,
                keyPrefix: 'lamp-row',
                itemLabel: (i) => 'Row ${i + 1}',
                selected: _selectedRow,
                onSelected: (i) => setState(() => _selectedRow = i),
              ),
            ],
            if (_carriesColor(_setColor) || _zonesReachable) ...[
              const SizedBox(height: 10),
              LightColorPicker(
                swatches: _swatches,
                current: _colorKnown ? _color : null,
                enabled: !_sending,
                onPick: (picked) async {
                  final beforeColor = _color;
                  final beforeKnown = _colorKnown;
                  setState(() {
                    _color = picked;
                    _colorKnown = true;
                  });
                  final sent = await _applyColor();
                  if (!sent && mounted) {
                    setState(() {
                      _color = beforeColor;
                      _colorKnown = beforeKnown;
                    });
                  }
                },
              ),
            ],
            if (hasUnclaimed) ...[
              const SizedBox(height: 10),
              UnclaimedActions(
                actions: resolved,
                claimed: claimed,
                // The card's own sender, so an unclaimed role rides the same
                // codec, the same error text and the same busy state as a
                // swatch or a slider does — but NOT the same assumed position.
                // An unclaimed role says nothing about where it leaves the
                // light: `toggle` inverts whatever the device holds, and an
                // assumption left by an earlier On tap would keep the card
                // reading "On (sent)" for a light this send just turned off.
                onSend: (role) {
                  // A lone On or Off (the other side did not resolve, so
                  // there is no switch) does say where it leaves the light.
                  if (role == 'turn_on' || role == 'turn_off') {
                    return _send(role, const {}, assumeOn: role == 'turn_on');
                  }
                  setState(() => _assumedOn = null);
                  return _send(role, const {});
                },
                // The one value goes under the spec's own parameter name.
                onSendValue: (role, value) =>
                    _send(role, {_action(role)!.userParams.single: value}),
                sendingRole: _sendingRole,
                enabled: !_sending,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _commitBrightness() async {
    final before = _brightnessBeforeEdit;
    final edited = _brightnessEditing;
    _brightnessEditing = false;
    _brightnessBeforeEdit = null;
    final dedicated = _setBrightness;
    final bool sent;
    if (dedicated != null) {
      sent = await _send('set_brightness', {
        'brightness': _brightness.roundToDouble(),
      });
    } else {
      // Brightness rides on the colour command: re-send the current colour
      // with the new brightness. Scoped to the selected zone when one is
      // chosen.
      sent = await _applyColor();
    }
    // A reading, where there is one, has already put it back.
    if (!sent &&
        mounted &&
        edited &&
        (widget.isLifx || widget.initialBrightness == null)) {
      setState(() => _brightness = before ?? _brightness);
    }
  }

  /// An "All" chip and one numbered chip each, for a selection the swatches and
  /// sliders then apply to.
  Widget _chipRow(
    TextTheme text,
    ColorScheme scheme, {
    required String label,
    required int count,
    required String keyPrefix,
    required String Function(int) itemLabel,
    required int? selected,
    required void Function(int?) onSelected,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              key: Key('$keyPrefix-all'),
              label: const Text('All'),
              selected: selected == null,
              onSelected: _sending ? null : (_) => onSelected(null),
            ),
            for (var i = 0; i < count; i++)
              ChoiceChip(
                key: Key('$keyPrefix-$i'),
                label: Text('${i + 1}', semanticsLabel: itemLabel(i)),
                selected: selected == i,
                onSelected: _sending ? null : (_) => onSelected(i),
              ),
          ],
        ),
      ],
    );
  }

  /// The per-zone selector: an "All" chip plus one tappable chip per zone,
  /// tinted by its live colour. Selecting a zone scopes the colour swatches to
  /// it; "All" writes the whole strip.
  Widget _zoneRow(ColorScheme scheme, TextTheme text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Zones',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: const Text('All'),
              selected: _selectedZone == null,
              onSelected: _sending
                  ? null
                  : (_) => setState(() => _selectedZone = null),
            ),
            // Named and stateful for a screen reader — a bare InkWell was an
            // unnamed tappable per zone, so a blind user could not tell
            // which zone the next swatch would write. 48 dp target around
            // the 30 px chip; MergeSemantics so the InkWell adds no second,
            // unlabelled node.
            for (var i = 0; i < _zoneColors.length; i++)
              MergeSemantics(
                child: Semantics(
                  label: 'Zone ${i + 1}, ${colorSwatchName(_zoneColors[i])}',
                  button: true,
                  selected: _selectedZone == i,
                  enabled: !_sending,
                  child: InkWell(
                    key: Key('zone-chip-$i'),
                    onTap: _sending
                        ? null
                        : () => setState(() => _selectedZone = i),
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: _zoneColors[i],
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _selectedZone == i
                                  ? scheme.primary
                                  : scheme.outlineVariant,
                              width: _selectedZone == i ? 3 : 1,
                            ),
                          ),
                          child: _selectedZone == i
                              ? Icon(
                                  Icons.check,
                                  size: 14,
                                  color: _zoneColors[i].computeLuminance() > 0.5
                                      ? Colors.black87
                                      : Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _statusLine(
    bool? shownOn,
    ColorScheme scheme,
    TextTheme text, {
    required bool hasToggle,
  }) {
    final style = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    if (_sending) return Text('Sending...', style: style);
    if (_errorText != null) {
      return Text(
        _errorText!,
        style: text.bodySmall?.copyWith(color: scheme.error),
      );
    }
    if (_bridgeZonesDiffer) return Text('Zones differ', style: style);
    // Write-only: what the switch shows is what was sent, and a bridge cannot
    // say whether a bulb took it.
    // The same for any light the screen has no reading for: the position
    // is this card's own last command, and "On" alone would pass it off as
    // something the light said.
    final unread = !widget.isLifx && widget.initialOn == null;
    if ((widget.isLimitlessled || unread) && shownOn != null) {
      return Text(shownOn ? 'On (sent)' : 'Off (sent)', style: style);
    }
    return Text(switch (shownOn) {
      true => 'On',
      false => 'Off',
      // With a power control, "Ready" beside it read as a state; it is the
      // absence of one.
      null => hasToggle ? 'State unknown' : 'Ready',
    }, style: style);
  }
}
