// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:math' as math;
import '../core/unit_display.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/entity_keys.dart';
import '../core/error_text.dart';
import '../core/hex.dart';
import '../core/value_format.dart';
import '../models/ble_discovered_service.dart';
import '../providers/device_spec_match_provider.dart';
import '../services/spec_codec.dart';
import 'confirm_dialog.dart';
import 'decoded_value_widget.dart';
import 'snack.dart';

/// Step of the speed steppers and slider, in DISPLAY units (km/h where the
/// spec declares one). Walking pads move in half-km/h clicks in their stock
/// apps even where the wire protocol resolves finer (KingSmith's WiLink takes
/// arbitrary 0.1 km/h), so the control commits the coarser, familiar step.
const double _speedStep = 0.5;

/// A resolved treadmill verb: where to write, which command to encode, and
/// the parameters to send. [params] carries fixed arguments discovered at
/// resolution time — KingSmith's FTMS `stop_or_pause` splits into Stop and
/// Pause only through its `action` byte (1 = stop, 2 = pause).
class _ResolvedVerb {
  final String serviceUuid;
  final String charUuid;
  final CommandDto command;
  final Map<String, double> params;

  const _ResolvedVerb(
    this.serviceUuid,
    this.charUuid,
    this.command,
    this.params,
  );
}

/// The speed parameter's `scale`, with a malformed `scale: 0` read as the
/// identity.
///
/// The ONE place this card states the parameter's presentation transform.
/// The arithmetic itself is [displayValueFor]/[rawValueFor]; this only
/// answers "what scale", because a zero scale has no inverse (every raw
/// value collapses to one display value) and dividing by it would send
/// Infinity to the encoder. It was written out inline three times — once to
/// map the range, once to map a dialled speed back, once to count decimals —
/// and a fix to one of the three was a fix to one of the three.
///
/// BELONGS IN RUST. A `format:` field's number semantics already arrive
/// decoded (`rust/src/codec/number.rs`, read through `core/decoded_number.
/// dart`); a command PARAMETER's are still resolved on this side, so the
/// write direction re-derives what the read direction is handed. The real
/// fix is the parameter-level twin of that contract — a display range and a
/// display→raw coercion computed where `bindings::setpoint_transform`
/// already lives — after which this function and both call sites go away.
@visibleForTesting
double speedScaleOf(ParameterDto parameter) {
  final scale = parameter.scale;
  return (scale == null || scale == 0) ? 1.0 : scale;
}

/// A resolved speed command with the parameter that carries the speed and
/// its range mapped to display units (km/h). `min`/`max` on the DTO are RAW;
/// the card lives on the decoded side of the transform because that is what
/// the user dials in, and converts back when sending.
class _ResolvedSpeed {
  final String serviceUuid;
  final String charUuid;
  final CommandDto command;
  final ParameterDto parameter;
  final double minDisplay;
  final double maxDisplay;

  const _ResolvedSpeed(
    this.serviceUuid,
    this.charUuid,
    this.command,
    this.parameter,
    this.minDisplay,
    this.maxDisplay,
  );
}

/// A range of speeds, in the units the card shows.
typedef SpeedLimits = ({double min, double max});

/// Every encodable command of the matched spec, but only on characteristics
/// the connected device actually carries — the same ground-truth check the
/// panel applies to entity actions, because the spec may describe a variant
/// with more hardware (or a second protocol generation, as KingSmith's
/// WiLink-plus-FTMS spec does) than the unit in front of us.
List<({String serviceUuid, String charUuid, CommandDto command})>
_encodableCommands(
  List<ServiceDto> specServices,
  List<BleDiscoveredService> services,
) {
  final found = <({String serviceUuid, String charUuid, CommandDto command})>[];
  for (final service in services) {
    final specService = serviceForUuid(specServices, service.uuid);
    if (specService == null) continue;
    for (final char in service.characteristics) {
      final specChar = findCharForUuid(specService, char.uuid);
      if (specChar == null) continue;
      for (final command in specChar.commands) {
        if (!command.isEncodable) continue;
        found.add((
          serviceUuid: service.uuid,
          charUuid: specChar.uuid,
          command: command,
        ));
      }
    }
  }
  return found;
}

/// The verbs and speed command this spec/device pair offers, or null when
/// none of them resolve — the card renders nothing then and the generic
/// per-characteristic command widgets remain the control surface.
({
  _ResolvedVerb? start,
  _ResolvedVerb? pause,
  _ResolvedVerb? stop,
  _ResolvedSpeed? speed,
  Set<String> claimed,
})?
_resolve(
  List<ServiceDto> specServices,
  List<BleDiscoveredService> services,
  List<EntityDto> entities,
) {
  final commands = _encodableCommands(specServices, services);

  // The spec's entity layer wins when it declares the card's verbs: a
  // `button` keyed (or historically named) start/pause/stop whose press
  // action resolved on discovered hardware, and a `number` keyed speed whose
  // set_value action did. The command-name lists below stay as the fallback
  // for specs that predate the entity bindings.
  final entityIndex = EntityKeyIndex<EntityDto>(
    entities,
    keyOf: (e) => e.key,
    nameOf: (e) => e.name,
  );

  ({String serviceUuid, String charUuid, CommandDto command})? discovered(
    EntityActionDto? action,
  ) {
    final commandName = action?.commandName;
    if (action == null || commandName == null) return null;
    for (final c in commands) {
      if (normalizeUuid(c.charUuid) ==
              normalizeUuid(action.characteristicUuid) &&
          c.command.name == commandName) {
        return c;
      }
    }
    return null;
  }

  // The entities this card ends up drawing, so the panel's generic list can
  // leave them out: only one resolved through the entity layer, since a verb
  // found by command name draws no entity.
  final claimed = <String>{};

  _ResolvedVerb? verbFromEntity(String key) {
    final entity = entityIndex.take(key);
    final press = entity?.actions.where((a) => a.role == 'press').firstOrNull;
    final c = discovered(press);
    if (c == null) return null;
    claimed.add(entity!.name);
    return _ResolvedVerb(c.serviceUuid, c.charUuid, c.command, const {});
  }

  final speedEntity = entityIndex.take(EntityKeyIndex.speedSlot);
  final speedAction = speedEntity?.actions
      .where((a) => a.role == 'set_value')
      .firstOrNull;
  final entitySpeedEntry = discovered(speedAction);
  final entitySpeedParam = speedAction?.userParams.firstOrNull;

  // Command names are a convention, not a schema field: the walking-pad specs
  // that exist today (and the FTMS standard they borrow) use these spellings,
  // so the card resolves by name, most specific first.
  _ResolvedVerb? byName(
    List<String> names, [
    Map<String, double> params = const {},
  ]) {
    for (final name in names) {
      for (final c in commands) {
        if (c.command.name == name) {
          return _ResolvedVerb(c.serviceUuid, c.charUuid, c.command, params);
        }
      }
    }
    return null;
  }

  final start =
      verbFromEntity(EntityKeyIndex.startSlot) ??
      byName(const [
        'start_belt',
        'start_or_resume',
        'start_prepared',
        'start',
        // UREVO's proprietary FT/UR classes: prepare/ready is the belt's start,
        // and continue resumes from a pause the same button would.
        'ur_training_prepared',
        'ur_training_continue',
        'ft_prepared',
      ]);
  var pause =
      verbFromEntity(EntityKeyIndex.pauseSlot) ??
      byName(const ['pause', 'training_pause', 'ur_training_pause']);
  var stop =
      verbFromEntity(EntityKeyIndex.stopSlot) ??
      byName(const [
        'stop',
        'training_stop',
        // KingSmith's WiLink belt has no stop opcode of its own; stop_belt is the
        // speed-0 frame the spec names for exactly this button. UREVO's classes
        // each carry their own stop.
        'stop_belt',
        'ur_training_stop',
        'ft_stop',
      ]);
  // FTMS's Treadmill Control Point has one Stop-or-Pause opcode whose action
  // byte picks the verb; it stands in for whichever dedicated verb the spec
  // does not name.
  if (pause == null || stop == null) {
    final shared = byName(const ['stop_or_pause']);
    if (shared != null) {
      pause ??= _ResolvedVerb(
        shared.serviceUuid,
        shared.charUuid,
        shared.command,
        const {'action': 2},
      );
      stop ??= _ResolvedVerb(
        shared.serviceUuid,
        shared.charUuid,
        shared.command,
        const {'action': 1},
      );
    }
  }

  _ResolvedSpeed? speed;
  final speedEntry = entitySpeedEntry != null
      ? _ResolvedVerb(
          entitySpeedEntry.serviceUuid,
          entitySpeedEntry.charUuid,
          entitySpeedEntry.command,
          const {},
        )
      : byName(const [
          'set_speed',
          'set_target_speed',
          'set_speed_and_slope',
          // UREVO's combined speed+slope write; its slope param defaults to 0
          // in the spec, so the card can drive speed alone without owning an
          // incline.
          'ur_set_speed_and_slope',
        ]);
  if (speedEntry != null) {
    // The speed parameter is the entity action's own (when the entity layer
    // resolved this command), else the caller-owned one that reads as a
    // speed — unit km/h when the spec says so, else the first caller-owned
    // numeric parameter. Encoder-filled parameters (auto: checksum, ...) are
    // never candidates: they carry no user intent.
    // `userSettable`, not `auto == null`: the spec fills an `auto`, a
    // `default` AND a `source`, and the whole reason that predicate lives in
    // one place is that it was written at each call site and they disagreed.
    // This was the site that got left behind. urevo's
    // `ur_set_speed_and_slope` declares speed, a defaulted slope and an auto
    // checksum, so the old test left slope in the running for "which parameter
    // is the speed" — right only because `firstOrNull` happens to pick the
    // first-declared one, and wrong the moment a spec declares its filler
    // first.
    final candidates = speedEntry.command.parameters.where(
      (p) => p.userSettable && isNumericValueType(p.valueType),
    );
    final parameter =
        (entitySpeedEntry != null
            ? candidates.where((p) => p.name == entitySpeedParam).firstOrNull
            : null) ??
        candidates.where((p) => p.unit == 'km/h').firstOrNull ??
        candidates.firstOrNull;
    if (parameter != null) {
      final scale = speedScaleOf(parameter);
      final offset = parameter.valueOffset;
      final rawRange = rangeFor(
        parameter.valueType,
        parameter.min,
        parameter.max,
      );
      var minDisplay = displayValueFor(rawRange.min, scale, offset);
      var maxDisplay = displayValueFor(rawRange.max, scale, offset);
      // A negative scale flips the range; the slider needs it well-ordered.
      if (minDisplay > maxDisplay) {
        (minDisplay, maxDisplay) = (maxDisplay, minDisplay);
      }
      // The entity's own declared range wins over the parameter's byte
      // range. An FTMS pad's speed parameter is a u16 in 0.01 km/h (0-655),
      // capped by the parameter's max to 25 km/h; the spec's entity clamps
      // it at 12, which is what the belt can do. The card offered the 25 and
      // sent it — the encoder only checks the parameter's bound.
      //
      // The bounds are the entity's DECODED setpoint range, never the
      // action's `min`/`max`: those are the parameter's RAW counts (2500 on
      // FTMS), and comparing 2500 against 25 km/h let the full 25 through.
      // Only when the slider drives the entity's own parameter — a fallback
      // command's range is not what the entity describes.
      final drivesEntity =
          entitySpeedEntry != null && parameter.name == entitySpeedParam;
      final entityMin = drivesEntity ? speedEntity?.setpointMin : null;
      final entityMax = drivesEntity ? speedEntity?.setpointMax : null;
      if (entityMin != null && entityMin > minDisplay) minDisplay = entityMin;
      if (entityMax != null && entityMax < maxDisplay) maxDisplay = entityMax;
      if (minDisplay > maxDisplay) minDisplay = maxDisplay;
      speed = _ResolvedSpeed(
        speedEntry.serviceUuid,
        speedEntry.charUuid,
        speedEntry.command,
        parameter,
        minDisplay,
        maxDisplay,
      );
      if (entitySpeedEntry != null) claimed.add(speedEntity!.name);
    }
  }

  if (start == null && pause == null && stop == null && speed == null) {
    return null;
  }
  return (
    start: start,
    pause: pause,
    stop: stop,
    speed: speed,
    claimed: claimed,
  );
}

/// The names of the entities [TreadmillControlCard] draws for this device.
///
/// The panel lists every control entity under "Controls", and on a walking
/// pad that meant Start, Stop and Target Speed twice — once as the card's
/// big buttons and slider, once again as generic cards right beneath them.
/// The panel leaves these out of its list; an entity the card did NOT resolve
/// (its command absent on this unit) is not in the set and still renders.
Set<String> treadmillCardEntityNames(
  List<ServiceDto> specServices,
  List<BleDiscoveredService> services,
  List<EntityDto> entities,
) => _resolve(specServices, services, entities)?.claimed ?? const {};

/// The prominent control surface for a treadmill: target speed with steppers
/// and a slider on top, and the transport verbs (Start / Pause / Stop) as
/// large buttons below.
///
/// This is a convenience layer over the spec's ordinary commands, resolved by
/// name (see [_resolve]) — the per-characteristic command widgets below it
/// stay in place and remain the fallback for everything the card does not
/// cover. When none of the verbs resolve for the matched spec, the card
/// renders nothing at all.
///
/// A treadmill is motorised equipment under a person, so the card sends
/// deliberately: steppers and verb buttons send on tap, the slider only on
/// release — a dragged slider would otherwise flood the belt with a write per
/// pixel.
class TreadmillControlCard extends ConsumerStatefulWidget {
  final String deviceId;

  /// Null for a treadmill of the Bluetooth standard, with no spec of its own.
  final String? specYaml;

  /// The services the commands come from: the spec's, or the standard's.
  final List<ServiceDto> specServices;
  final List<BleDiscoveredService> services;

  /// The spec's entities NARROWED to the model in front of us.
  ///
  /// Separate from `spec.entities`, and that is the whole point. A walking-pad
  /// spec covers two protocol generations — KingSmith's `WiLink` (private
  /// 0xFE00 service) and `FTMS` (the standard Fitness Machine Service) — and
  /// declares a Start, a Stop and a Target Speed for EACH, under the same
  /// names. Indexing all of them takes whichever the spec listed first, so an
  /// FTMS belt was driven from WiLink's entity: its characteristic is not on
  /// the device, the verb resolved to nothing, and the card fell back to
  /// matching command names out of a hardcoded list. Where that list happened
  /// to be wrong the button simply was not drawn — a treadmill with no
  /// controller, on a spec that fully describes one.
  ///
  /// The caller narrows because it is the one that knows what the device is;
  /// `bleVariantNamesProvider` judges the advertised service UUIDs, which is
  /// exactly the axis these two generations differ on.
  final List<EntityDto> entities;

  /// How fast the treadmill says it goes, which narrows what the slider
  /// offers. A treadmill with no [specYaml] gets no slider until it has said.
  final SpeedLimits? speedLimits;

  const TreadmillControlCard({
    super.key,
    required this.deviceId,
    required this.specYaml,
    required this.specServices,
    required this.services,
    required this.entities,
    this.speedLimits,
  });

  @override
  ConsumerState<TreadmillControlCard> createState() =>
      _TreadmillControlCardState();
}

/// How far a [_TreadmillControlCardState._send] got. Split from a bool
/// because a failed BLE write and a write never attempted leave the belt in
/// different states: only the first may have changed its speed.
enum _SendOutcome {
  /// The write completed.
  sent,

  /// Nothing reached the pad: a declined prompt or an encode failure.
  notSent,

  /// The write was handed to the BLE stack and failed; it may have landed.
  uncertain,
}

class _TreadmillControlCardState extends ConsumerState<TreadmillControlCard> {
  /// The speed the slider thumb and headline show, in display units: the
  /// drag preview while dragging, the pending target while a send is in
  /// flight, and otherwise [_speedTarget]. Null (headline '—') when there is
  /// no target to show.
  double? _speedDisplay;

  /// The last speed a write actually carried: the steppers' baseline. The
  /// card has no live speed reading, and it used to open at the bottom of
  /// the range and nudge from there — so on a belt already running at 5 km/h
  /// (resumed, started from the remote) 'Speed up' sent 0.5 km/h. Null until
  /// the slider sends an absolute target, and again after Stop, Pause or
  /// Start (the pad may resume at its previous speed or at the minimum), so
  /// a stepper never adds 0.5 to a speed the belt is not running at. While
  /// null the relative steppers are disabled; only the slider can send.
  double? _speedTarget;

  /// Bumped whenever the baseline is invalidated (Stop, Pause, Start), so a
  /// speed write that completes afterwards — Stop overlaps in-flight writes —
  /// does not reinstate the stale target it carried.
  int _speedEpoch = 0;

  /// Label of the send currently in flight; the speed and Start/Pause
  /// controls disable while one is, so a double-tap cannot interleave two
  /// writes to a moving belt. Stop is deliberately NOT gated on this — see
  /// [_stopInFlight].
  String? _sending;

  /// Monotonic id of the newest send; see the ticket check in [_send].
  int _sendTicket = 0;
  String? _status;
  bool _failed = false;

  /// Stop must never wait behind another write: a speed write can stall for
  /// many seconds behind the BLE stack's mutex, and that is exactly the
  /// moment the belt is moving under someone. Stop therefore overlaps any
  /// in-flight send; only a second Stop is held back. (The find screen makes
  /// the same call for its ring-stop button, for the same reason.)
  bool _stopInFlight = false;

  /// Commands whose advanced-command warning has been acknowledged this
  /// session. As in TypedCommandWidget, the flag is a signpost, not a
  /// gate, so each command asks once.
  final Set<String> _advancedAcked = {};

  @override
  void didUpdateWidget(TreadmillControlCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new device or a spec chosen underneath is a different belt with a
    // different range: the old speed target must not become its stepper
    // baseline, and a completion from the old session must not touch it.
    if (oldWidget.deviceId == widget.deviceId &&
        oldWidget.specYaml == widget.specYaml) {
      return;
    }
    _speedEpoch++;
    _sendTicket++;
    _speedDisplay = null;
    _speedTarget = null;
    _sending = null;
    _status = null;
    _failed = false;
    _stopInFlight = false;
    _advancedAcked.clear();
  }

  /// Returns how far the write got; failures are reported on the status
  /// line and in a snackbar, never thrown.
  Future<_SendOutcome> _send({
    required String serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
    required String label,
    bool isStop = false,
  }) async {
    // A Stop overlapping a stalled ordinary write makes two sends share
    // [_sending]; only the newest owns it. Without the ticket, the stalled
    // write's completion cleared the flag while Stop was still queued
    // behind it — unlocking Start exactly when a confirmed Start would
    // queue AFTER the emergency stop and restart the belt.
    final ticket = ++_sendTicket;
    setState(() {
      _sending = label;
      _status = null;
      _failed = false;
    });
    // Set once the bytes are handed to the BLE stack: from then on a failure
    // (a write-with-response timeout) may still have reached the pad.
    var attempted = false;
    try {
      await sendServiceCommand(
        ProviderScope.containerOf(context, listen: false),
        deviceId: widget.deviceId,
        specYaml: widget.specYaml,
        serviceUuid: serviceUuid,
        charUuid: charUuid,
        commandName: commandName,
        params: params,
        onEncoded: () {
          // Encodes run side by side: a speed whose bytes are ready only
          // after Stop was pressed must not follow it to the belt.
          if (!isStop && ticket != _sendTicket) {
            throw StateError('superseded by a newer command');
          }
          attempted = true;
        },
      );
      if (mounted) {
        // A Stop overlapping a stalled write is the newest send and owns the
        // status line: the older write finishing later must not replace the
        // stop's result with its own.
        if (_sendTicket == ticket) {
          setState(() {
            _sending = null;
            _status = 'Sent $label';
            _failed = false;
          });
          showSnack(context, 'Sent $label');
        }
      }
      return _SendOutcome.sent;
    } catch (e) {
      // Encoding failures land here too — e.g. a speed command with a second
      // caller-owned parameter this card cannot know (a slope byte) fails with
      // ParameterMissing rather than a fabricated value. The status line says
      // so; the raw command widgets below remain the way to send it.
      if (mounted) {
        final text = friendlyErrorText(
          e,
          context: 'send $commandName',
          fallback: 'The treadmill did not accept that command.',
        );
        if (_sendTicket == ticket) {
          setState(() {
            _sending = null;
            _status = text;
            _failed = true;
          });
          showSnack(context, text);
        }
      }
      return attempted ? _SendOutcome.uncertain : _SendOutcome.notSent;
    }
  }

  Future<_SendOutcome> _sendVerb(_ResolvedVerb verb, {bool isStop = false}) =>
      _send(
        isStop: isStop,
        serviceUuid: verb.serviceUuid,
        charUuid: verb.charUuid,
        commandName: verb.command.name,
        params: verb.params,
        label: humanizeName(
          verb.params.isEmpty ? verb.command.name : _verbLabel(verb),
        ),
      );

  /// Show the spec's advanced-command warning once per command, mirroring
  /// TypedCommandWidget. Returns whether to proceed. Stop never routes
  /// through here: an emergency halt must not wait on a dialog.
  Future<bool> _ackAdvanced(CommandDto command) async {
    if (!command.advanced || _advancedAcked.contains(command.name)) {
      return true;
    }
    final confirmed = await confirmAdvancedCommand(
      context,
      command,
      confirmLabel: 'Continue',
    );
    if (confirmed) _advancedAcked.add(command.name);
    return confirmed;
  }

  /// Start asks every time, not once: it sets motorised equipment moving
  /// under a person, and FTMS start_or_resume on some pads resumes at the
  /// previous speed rather than the minimum.
  Future<void> _startBelt(_ResolvedVerb verb) async {
    if (!await _ackAdvanced(verb.command) || !mounted) return;
    final resumes = verb.command.name == 'start_or_resume';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start the belt?'),
        content: Text(
          resumes
              ? 'The belt will start moving, possibly at its previous '
                    'speed rather than the minimum.'
              : 'The belt will start moving.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Start'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _dropSpeedBaseline();
    await _sendVerb(verb);
  }

  Future<void> _pauseBelt(_ResolvedVerb verb) async {
    if (!await _ackAdvanced(verb.command) || !mounted) return;
    _dropSpeedBaseline();
    await _sendVerb(verb);
  }

  /// Forget the speed target once a transport verb is on its way: after
  /// Stop, Pause or Start the belt's speed is not the one last sent, and a
  /// stepper tap would otherwise jump a freshly started belt to old + 0.5.
  /// Dropped before the write, not after it succeeds: a write that times
  /// out may still have reached the pad.
  void _dropSpeedBaseline() {
    setState(() {
      _speedEpoch++;
      _speedTarget = null;
      _speedDisplay = null;
    });
  }

  /// See [_stopInFlight] for why this ignores [_sending].
  Future<void> _stopBelt(_ResolvedVerb verb) async {
    _dropSpeedBaseline();
    setState(() => _stopInFlight = true);
    try {
      await _sendVerb(verb, isStop: true);
    } finally {
      if (mounted) setState(() => _stopInFlight = false);
    }
  }

  /// What to call a verb that shares its command with another (stop_or_pause
  /// sends Stop and Pause through one opcode): the button's word, not the
  /// command's name, so the status line says what the user tapped.
  String _verbLabel(_ResolvedVerb verb) => switch (verb.params['action']) {
    1 => 'stop',
    2 => 'pause',
    _ => verb.command.name,
  };

  /// How far the speed write got: [_SendOutcome.notSent] when the advanced
  /// prompt was declined or encoding failed, [_SendOutcome.uncertain] when
  /// the BLE write itself failed.
  Future<_SendOutcome> _sendSpeed(_ResolvedSpeed speed, double display) async {
    if (!await _ackAdvanced(speed.command) || !mounted) {
      return _SendOutcome.notSent;
    }
    // Back across the presentation transform: the card displays km/h, the
    // encoder validates and coerces the RAW value (raw min/max, integer
    // counts). Only the speed parameter is supplied; encoder-filled (auto)
    // parameters need nothing, and a spec whose speed command carries further
    // caller-owned parameters without defaults fails honestly in _send.
    final parameter = speed.parameter;
    final raw = rawValueFor(
      display,
      speedScaleOf(parameter),
      parameter.valueOffset,
    ).roundToDouble();
    return _send(
      serviceUuid: speed.serviceUuid,
      charUuid: speed.charUuid,
      commandName: speed.command.name,
      params: {parameter.name: raw},
      label: 'Speed ${_fmtSpeed(speed, display)}',
    );
  }

  /// Send [target] and, only if the write went out, make it the steppers'
  /// baseline. When nothing reached the pad (a declined advanced prompt, an
  /// encode failure) the headline and thumb snap back to the last target
  /// actually sent, so neither shows — nor a stepper steps from — a speed
  /// the belt never got. When the BLE write itself failed it may still have
  /// landed (see [_dropSpeedBaseline]), so the baseline is dropped: snapping
  /// back would show 3.0 over a belt running at 5.0, and 'Speed up' would
  /// then send 3.5 and slow it down.
  Future<void> _commitSpeed(_ResolvedSpeed speed, double target) async {
    final epoch = _speedEpoch;
    setState(() => _speedDisplay = target);
    final outcome = await _sendSpeed(speed, target);
    // A Stop/Pause/Start since then owns the baseline; see [_speedEpoch].
    if (!mounted || epoch != _speedEpoch) return;
    switch (outcome) {
      case _SendOutcome.sent:
        setState(() => _speedTarget = _speedDisplay = target);
      case _SendOutcome.notSent:
        setState(() => _speedDisplay = _speedTarget);
      case _SendOutcome.uncertain:
        _dropSpeedBaseline();
    }
  }

  void _nudgeSpeed(_ResolvedSpeed speed, double delta) {
    // Never nudge from an invented baseline; see [_speedTarget].
    final current = _speedTarget;
    if (current == null) return;
    final next = (current + delta)
        .clamp(speed.minDisplay, speed.maxDisplay)
        .toDouble();
    // A stepper tap is a deliberate choice, not a drag tick: it commits.
    unawaited(_commitSpeed(speed, next));
  }

  /// [speed] narrowed to what the treadmill says it does.
  _ResolvedSpeed? _speedToOffer(_ResolvedSpeed? speed) {
    final limits = widget.speedLimits;
    if (speed == null || limits == null) {
      return widget.specYaml == null ? null : speed;
    }
    final min = math.max(limits.min, speed.minDisplay);
    final max = math.min(limits.max, speed.maxDisplay);
    if (min >= max) return null;
    return _ResolvedSpeed(
      speed.serviceUuid,
      speed.charUuid,
      speed.command,
      speed.parameter,
      min,
      max,
    );
  }

  int _speedDecimals(_ResolvedSpeed speed) {
    final scaleDecimals = decimalsForStep(speedScaleOf(speed.parameter));
    final stepDecimals = decimalsForStep(_speedStep);
    return scaleDecimals > stepDecimals ? scaleDecimals : stepDecimals;
  }

  String _fmtSpeed(_ResolvedSpeed speed, double value) {
    final unit = displayUnit(speed.parameter.unit);
    final suffix = unit == null ? '' : ' $unit';
    return '${value.toStringAsFixed(_speedDecimals(speed))}$suffix';
  }

  @override
  Widget build(BuildContext context) {
    final resolved = _resolve(
      widget.specServices,
      widget.services,
      widget.entities,
    );
    if (resolved == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final speed = _speedToOffer(resolved.speed);
    final shownSpeed = _speedDisplay;
    // Steppers are relative, so they need a real baseline to step from.
    final canNudge = _sending == null && _speedTarget != null;

    return Card(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (speed != null) ...[
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          humanizeName(speed.parameter.name),
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          shownSpeed == null
                              ? '—'
                              : _fmtSpeed(speed, shownSpeed),
                          style: text.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: 'Slow down',
                    onPressed: canNudge
                        ? () => _nudgeSpeed(speed, -_speedStep)
                        : null,
                    icon: const Icon(Icons.remove),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: 'Speed up',
                    onPressed: canNudge
                        ? () => _nudgeSpeed(speed, _speedStep)
                        : null,
                    icon: const Icon(Icons.add),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                  ),
                ],
              ),
              Slider(
                // The spec's unit and precision, as the visible label shows
                // them — not a hardcoded one-decimal 'km/h' that announced an
                // mph pad in the wrong unit. With no target the thumb's
                // resting place is not a speed, so it is not announced as one
                // (the headline's '—', said aloud).
                semanticFormatterCallback: (v) => shownSpeed == null
                    ? 'Speed not set'
                    : 'Speed ${_fmtSpeed(speed, v)}',
                min: speed.minDisplay,
                max: speed.maxDisplay,
                // Discrete [_speedStep] stops where the range allows; null past
                // the division cap, with snapToStep keeping a continuous drag
                // on the same stops.
                divisions: divisionsForStep(
                  speed.minDisplay,
                  speed.maxDisplay,
                  _speedStep,
                ),
                // With no target yet the thumb rests at the bottom; the
                // headline's '—' says that is not a reading.
                value: (shownSpeed ?? speed.minDisplay)
                    .clamp(speed.minDisplay, speed.maxDisplay)
                    .toDouble(),
                label: _fmtSpeed(speed, shownSpeed ?? speed.minDisplay),
                onChanged: _sending != null
                    ? null
                    : (v) => setState(
                        () => _speedDisplay = snapToStep(
                          v,
                          speed.minDisplay,
                          speed.maxDisplay,
                          _speedStep,
                        ),
                      ),
                // Commit on release, not per drag tick: each commit is a BLE
                // write to a moving belt.
                onChangeEnd: _sending != null
                    ? null
                    : (v) {
                        final target = snapToStep(
                          v,
                          speed.minDisplay,
                          speed.maxDisplay,
                          _speedStep,
                        );
                        // Becomes the steppers' baseline once it is sent.
                        unawaited(_commitSpeed(speed, target));
                      },
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                if (resolved.start != null) ...[
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _sending == null
                          ? () => unawaited(_startBelt(resolved.start!))
                          : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                      ),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Start'),
                    ),
                  ),
                ],
                if (resolved.pause != null) ...[
                  if (resolved.start != null) const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _sending == null
                          ? () => unawaited(_pauseBelt(resolved.pause!))
                          : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                      ),
                      icon: const Icon(Icons.pause),
                      label: const Text('Pause'),
                    ),
                  ),
                ],
                if (resolved.stop != null) ...[
                  if (resolved.start != null || resolved.pause != null)
                    const SizedBox(width: 8),
                  Expanded(
                    // Stop is the verb that must read as urgent at a glance,
                    // on equipment that can throw a walker off balance. It
                    // stays live while other writes are in flight — a
                    // stalled speed write must not grey out the one control
                    // that halts the belt.
                    child: FilledButton.icon(
                      onPressed: _stopInFlight
                          ? null
                          : () => unawaited(_stopBelt(resolved.stop!)),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop'),
                    ),
                  ),
                ],
              ],
            ),
            if (_sending != null || _status != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _sending != null ? 'Sending ${_sending!}...' : _status!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _sending != null
                        ? scheme.onSurfaceVariant
                        : _failed
                        ? scheme.error
                        : scheme.tertiary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
