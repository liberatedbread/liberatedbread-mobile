// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/entity_icon.dart';
import '../../core/error_text.dart';
import '../../core/value_format.dart';
import '../../services/spec_codec.dart';
import '../announce.dart';
import '../ask_first.dart';
import '../confirm_dialog.dart';
import '../decoded_value_widget.dart';
import '../entity_value.dart';
import '../unclaimed_actions.dart';
import '../../core/entity_action_params.dart';
import 'entity_card_chrome.dart';

final _countsClosed = RegExp(
  r'(percent|%)[ _]closed|position_closed',
  caseSensitive: false,
);

/// The BLE control card for the platforms the unified role table added:
/// `button`, `select`, `fan` and `cover`.
///
/// One widget rather than four because they share everything but the row of
/// controls: resolved spec actions sent through the codec, live state through
/// [EntityValueBuilder] when the entity binds a discovered characteristic,
/// and the same honest degradations as [SwitchControlCard] — a control only
/// renders when its role resolved, and state is only claimed when it can be
/// read.
class BleEntityActionCard extends ConsumerStatefulWidget {
  final String deviceId;

  /// Discovered service owning the entity's state characteristic; null when
  /// the entity has no state binding (or this device does not carry it).
  final String? stateServiceUuid;
  final EntityDto entity;
  final String specYaml;

  /// Whether the device is a lock. On a lock every momentary action — a
  /// `button` press, a cover's open, a role nobody draws — asks first, as
  /// [SwitchControlCard]'s unlock does: BioKey's 'Unlock' is a `button`, and
  /// it fired `open_lock` on one tap under a generic 'Press'. Not guessed
  /// from the entity's name or icon — a missed 'Release' opens a door, an
  /// extra confirm on a harmless button costs one tap.
  final bool isLock;

  /// The parsed spec, read only for which way a cover's position counts.
  final DeviceSpecDto? spec;

  const BleEntityActionCard({
    super.key,
    required this.deviceId,
    required this.stateServiceUuid,
    required this.entity,
    required this.specYaml,
    this.isLock = false,
    this.spec,
  });

  @override
  ConsumerState<BleEntityActionCard> createState() =>
      _BleEntityActionCardState();
}

class _BleEntityActionCardState extends ConsumerState<BleEntityActionCard> {
  String? _sendingRole;
  String? _status;
  bool _failed = false;

  /// Counts presses, so a motion still being asked about when Stop is pressed
  /// is not sent after it.
  int _sendTicket = 0;

  /// The press whose write owns [_sendingRole] and the status line: one that
  /// Stop overlapped must not hide what the Stop did when it ends.
  int _writing = 0;

  /// A cover Stop may run beside an in-flight motion write; only a second
  /// Stop is held back.
  bool _stopInFlight = false;

  /// The value the user last commanded (a picked option, a held slider),
  /// shown until a fresh decode supersedes it.
  double? _assumed;
  List<DecodedValueDto>? _assumedBaseline;

  /// The fan or cover slider's position while a drag is in progress, cleared
  /// when the
  /// gesture ends and the value is sent. Kept apart from [_assumed] because
  /// [_buildCard] clears that whenever the live value's decode is not the
  /// one it was set against — and during a drag it never is: the baseline is
  /// only recorded at release. Routing the drag through [_assumed] meant
  /// every `onChanged` was undone by the rebuild it triggered, so the thumb
  /// sat pinned at the device's reported speed for the whole gesture and
  /// only the release value went out. A live value never supersedes a drag
  /// the user's finger is still on.
  double? _dragging;

  EntityActionDto? _action(String role) =>
      widget.entity.actions.where((a) => a.role == role).firstOrNull;

  /// Every resolved action in the shape [UnclaimedActions] compares against.
  /// A role with no user parameter is a fixed command, which is drawable as a
  /// button without knowing anything else about the role.
  List<UnclaimedAction> get _resolvedActions =>
      widget.entity.actions.map(UnclaimedAction.ble).toList(growable: false);

  /// Whatever the platform's own builder below did not draw. Each of the four
  /// builders knows one role set, and the table resolves roles none of them
  /// ask for — a fan's `toggle` is drawn by nobody — which otherwise reaches
  /// the user as a card with a title, a state line and an empty control area.
  ///
  /// Padded only when something is unclaimed, so a card that draws every role
  /// it resolved keeps the layout it had.
  Widget _unclaimed(Set<String> claimed) {
    final actions = _resolvedActions;
    if (actions.every((a) => claimed.contains(a.role))) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: UnclaimedActions(
        actions: actions,
        claimed: claimed,
        onSend: (role) async {
          await _sendRole(role);
        },
        onSendValue: (role, value) => _sendRole(role, value: value),
        sendingRole: _sendingRole,
      ),
    );
  }

  /// An unclaimed action goes out through the same codec write as a drawn
  /// one, so a role this card never learned about cannot acquire a second
  /// send path with its own encoding and its own error handling.
  Future<bool> _sendRole(String role, {double? value}) async {
    final action = _action(role);
    if (action == null) return false;
    return _sendConfirmedOnLock(action, value: value);
  }

  /// [_send] for a momentary action, asking first on a lock; see [isLock].
  /// Only a cover's `open_cover` is known to open, so only it gets the
  /// 'Unlock X?' wording; a press or an unclaimed role is named as what it
  /// is, so a 'Lock' button is not confirmed as an unlock.
  Future<bool> _sendConfirmedOnLock(
    EntityActionDto action, {
    double? value,
  }) async {
    if (widget.isLock) {
      final role = action.role;
      final confirmed = role == 'open_cover'
          ? await confirmUnlock(context, widget.entity.name)
          : await confirmLockAction(
              context,
              role == 'press'
                  ? widget.entity.name
                  : UnclaimedActions.labelFor(role),
            );
      if (!confirmed || !mounted) return false;
    }
    return _send(
      action,
      params: value == null ? const {} : {action.userParams.single: value},
    );
  }

  /// False when it is known not to have been taken.
  Future<bool> _send(
    EntityActionDto action, {
    Map<String, double> params = const {},
    double? assume,
  }) async {
    final commandName = action.commandName;
    if (commandName == null) return false;
    final isStop = action.role == 'stop_cover';
    if (isStop && _stopInFlight) return false;
    final ticket = ++_sendTicket;
    if (isStop) {
      _stopInFlight = true;
      if (mounted) setState(() {});
    }
    try {
      // Before anything is marked as sending: nothing is, and a Stop on this
      // card must not wait for a question.
      final Map<String, double>? answered;
      try {
        answered = await askFirst(
          context,
          title: widget.entity.name,
          deviceId: widget.deviceId,
          specYaml: widget.specYaml,
          ask: action.askFirst,
          fixed: action.fixedParams,
          chosen: params,
        );
      } catch (e) {
        if (mounted) {
          _showFailure(e, commandName);
        }
        return false;
      }
      if (answered == null || !mounted) return false;
      if (!isStop && ticket != _sendTicket) return false;
      final toSend = answered;
      // [assume] is applied HERE, not on success, and rolled back to this
      // snapshot if the write is refused. This setState is what rebuilds the
      // card for the "sending" state, and it lands long before the write
      // resolves: applying the value afterwards left every control that has no
      // readable state characteristic drawing its fallback for the length of a
      // BLE write — a fan slider at `min`, a select with no chip lit — and then
      // jumping. The caller records the baseline this is measured against
      // (`_assumedBaseline`) right before calling.
      final priorAssumed = _assumed;
      setState(() {
        _writing = ticket;
        _sendingRole = action.role;
        _status = null;
        _failed = false;
        if (assume != null) _assumed = assume;
      });
      try {
        await sendServiceCommand(
          ProviderScope.containerOf(context, listen: false),
          deviceId: widget.deviceId,
          specYaml: widget.specYaml,
          serviceUuid: action.serviceUuid,
          charUuid: action.characteristicUuid,
          commandName: commandName,
          params: action.withFixed(toSend),
          stateServiceUuid: widget.stateServiceUuid,
          onEncoded: () {
            // Encodes run side by side: a motion whose bytes are ready only
            // after Stop was pressed must not follow it to the motor.
            if (!isStop && ticket != _sendTicket) {
              throw StateError('superseded by a newer command');
            }
          },
        );
        if (!mounted) return true;
        if (_writing == ticket) {
          setState(() {
            _sendingRole = null;
            _status = 'Sent';
            _failed = false;
          });
        }
        return true;
      } catch (e) {
        if (!mounted) return false;
        setState(() {
          // Rolled back to what was on screen before this send. The optimistic
          // value goes in above, BEFORE the write, so the control does not fall
          // through to `min` (or to no chip at all) for the length of a BLE
          // write; a device that refused the command is not at that value, and
          // an entity whose spec declares no readable state characteristic has
          // nothing that would ever correct it — the thumb would sit at a speed
          // the fan is not running at for the life of the screen, under a red
          // "did not accept that command". Only when this send is the one that
          // put a value there: a send with no `assume` may have had [_assumed]
          // cleared under it by a live value arriving mid-write, and restoring
          // the snapshot would put that stale assumption back.
          if (assume != null) _assumed = priorAssumed;
        });
        if (_writing == ticket) {
          setState(() => _sendingRole = null);
          _showFailure(e, commandName);
        }
        return writeOutcomeUnknown(e);
      }
    } finally {
      if (isStop) {
        if (mounted) {
          setState(() => _stopInFlight = false);
        } else {
          _stopInFlight = false;
        }
      }
    }
  }

  void _showFailure(Object error, String commandName) {
    final text = friendlyErrorText(
      error,
      context: 'send $commandName',
      fallback: 'The device did not accept that command.',
    );
    setState(() {
      _status = text;
      _failed = true;
    });
    sayFailure(context, text);
  }

  /// A fan speed or cover position as the user reads it: "40%" on the usual
  /// 0..100 scale, and "3 of 6" on a device that counts steps instead — a
  /// percent sign there would state a quantity the device never deals in.
  static String _levelText(double value, double max) =>
      max == 100 ? '${value.round()}%' : '${value.round()} of ${max.round()}';

  /// Stops for a fan or cover slider. Only a short scale gets them (a fan
  /// with six speeds lands on a speed, never between two). A 0..100 scale
  /// stays continuous: with a hundred stops a screen reader's one-swipe
  /// adjustment moves a single percent, and every swipe is a write to the
  /// device — a continuous slider steps a tenth of the range instead. The
  /// value is rounded on release either way.
  static int? _levelDivisions(double min, double max) {
    final stops = divisionsFor(min, max);
    return stops != null && stops <= 20 ? stops : null;
  }

  @override
  Widget build(BuildContext context) {
    final stateService = widget.stateServiceUuid;
    if (stateService == null) return _buildCard(context, null);
    return EntityValueBuilder(
      deviceId: widget.deviceId,
      serviceUuid: stateService,
      entity: widget.entity,
      specYaml: widget.specYaml,
      builder: _buildCard,
    );
  }

  Widget _buildCard(BuildContext context, EntityLiveValue? value) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (value != null && !identical(value.decoded, _assumedBaseline)) {
      _assumed = null;
    }

    final body = switch (widget.entity.platform) {
      'button' => _buttonRow(),
      'select' => _selectBody(value),
      'fan' => _fanBody(value, text),
      'cover' => _coverBody(value, text),
      // A platform routed here without a builder claims nothing, so every
      // action it resolved is drawn below rather than nowhere.
      _ => _unclaimed(const {}),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: entityCardDecoration(scheme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              EntityIconTile(icon: entityIcon(widget.entity)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EntityCardTitle(widget.entity.name),
                    const SizedBox(height: 2),
                    _stateLine(value, scheme, text),
                  ],
                ),
              ),
            ],
          ),
          Padding(padding: const EdgeInsets.only(top: 10), child: body),
        ],
      ),
    );
  }

  /// A momentary action: the whole card is one press.
  Widget _buttonRow() {
    final press = _action('press');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          // On a lock the button says what it does ('Unlock'), not 'Press'.
          child: FilledButton.tonalIcon(
            onPressed: (press == null || _sendingRole != null)
                ? null
                : () => unawaited(_sendConfirmedOnLock(press)),
            icon: Icon(
              widget.isLock ? entityIcon(widget.entity) : Icons.touch_app,
              size: 18,
            ),
            label: Text(widget.isLock ? widget.entity.name : 'Press'),
          ),
        ),
        _unclaimed(const {'press'}),
      ],
    );
  }

  /// The spec's option table as chips; the current one is the decoded state
  /// when readable, else the last option sent.
  Widget _selectBody(EntityLiveValue? value) {
    final action = _action('select_option');
    final current = _assumed ?? value?.decodedNumber;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in widget.entity.options)
              ChoiceChip(
                label: Text(option.label),
                selected:
                    current != null && double.tryParse(option.raw) == current,
                onSelected: (action == null || _sendingRole != null)
                    ? null
                    : (_) {
                        final raw = double.tryParse(option.raw);
                        if (raw == null) return;
                        _assumedBaseline = value?.decoded;
                        final param = action.userParams.firstOrNull;
                        unawaited(
                          _send(
                            action,
                            params: param == null ? const {} : {param: raw},
                            assume: raw,
                          ),
                        );
                      },
              ),
          ],
        ),
        _unclaimed(const {'select_option'}),
      ],
    );
  }

  Widget _fanBody(EntityLiveValue? value, TextTheme text) {
    final turnOn = _action('turn_on');
    final turnOff = _action('turn_off');
    final percentage = _action('set_percentage');
    final oscillating = _action('set_oscillating');
    final busy = _sendingRole != null;
    final min = percentage?.min ?? 0;
    final max = percentage?.max ?? 100;
    final speed = _dragging ?? _assumed ?? value?.decodedNumber;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (turnOn != null || turnOff != null)
          Wrap(
            spacing: 8,
            children: [
              if (turnOn != null)
                OutlinedButton(
                  onPressed: busy ? null : () => unawaited(_send(turnOn)),
                  child: const Text('On'),
                ),
              if (turnOff != null)
                OutlinedButton(
                  onPressed: busy ? null : () => unawaited(_send(turnOff)),
                  child: const Text('Off'),
                ),
            ],
          ),
        // The number the thumb stands for, in words: the bare slider gave
        // no value, no unit and no scale, so "about a third" was the most
        // anyone could read off it. No figure until a speed is known —
        // the thumb's resting place at the low end is not a reading.
        if (percentage != null && max > min)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              speed == null
                  ? 'Speed'
                  : 'Speed: ${_levelText(speed.clamp(min, max), max)}',
              style: text.bodyMedium,
            ),
          ),
        if (percentage != null && max > min)
          Slider(
            semanticFormatterCallback: (v) => speed == null
                ? '${widget.entity.name}, speed not set'
                : '${widget.entity.name}, speed ${_levelText(v, max)}',
            value: (speed ?? min).clamp(min, max),
            min: min,
            max: max,
            divisions: _levelDivisions(min, max),
            label: _levelText((speed ?? min).clamp(min, max), max),
            onChanged: busy ? null : (v) => setState(() => _dragging = v),
            onChangeEnd: busy
                ? null
                : (v) {
                    final param = percentage.userParams.firstOrNull;
                    _dragging = null;
                    // The baseline the released position is measured against,
                    // recorded in the same breath as the `assume:` below that
                    // _send applies before the write — with _dragging already
                    // cleared and nothing assumed, a fan whose spec declares
                    // no readable state characteristic (value == null) fell
                    // through to `speed ?? min` and the thumb slammed to the
                    // minimum for the length of the BLE write before jumping
                    // back to where the finger left it.
                    _assumedBaseline = value?.decoded;
                    unawaited(
                      _send(
                        percentage,
                        params: param == null
                            ? const {}
                            : {param: v.roundToDouble()},
                        assume: v,
                      ),
                    );
                  },
          ),
        if (oscillating != null)
          Row(
            children: [
              Text('Oscillate', style: text.bodyMedium),
              const Spacer(),
              for (final (label, raw) in const [('On', 1.0), ('Off', 0.0)])
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: OutlinedButton(
                    onPressed: busy
                        ? null
                        : () {
                            final param = oscillating.userParams.firstOrNull;
                            unawaited(
                              _send(
                                oscillating,
                                params: param == null ? const {} : {param: raw},
                              ),
                            );
                          },
                    child: Text(label),
                  ),
                ),
            ],
          ),
        _unclaimed(const {
          'turn_on',
          'turn_off',
          'set_percentage',
          'set_oscillating',
        }),
      ],
    );
  }

  Widget _coverBody(EntityLiveValue? value, TextTheme text) {
    final open = _action('open_cover');
    final close = _action('close_cover');
    final stop = _action('stop_cover');
    final position = _action('set_cover_position');
    final busy = _sendingRole != null;
    final positionValue = value?.decodedNumber;
    final min = position?.min ?? 0;
    final max = position?.max ?? 100;
    final liveSlider = position != null && positionValue != null && max > min;
    // Half the makers count how far open a blind is and half how far closed.
    // Only the words that say so: "0 = closed" is the other way round.
    final countsClosed =
        position != null &&
        [
          widget.entity.valueField,
          for (final p
              in commandOfAction(widget.spec, position)?.parameters ??
                  const <ParameterDto>[])
            if (position.userParams.contains(p.name)) p.description,
        ].any((said) => _countsClosed.hasMatch(said ?? ''));

    Widget motion(
      EntityActionDto? action,
      IconData icon,
      String label, {
      bool opens = false,
    }) {
      // Stop stays live while a motion write is stalled in the stack; only a
      // second Stop waits. The other verbs stay disabled while busy.
      final isStop = action?.role == 'stop_cover';
      final disabled = action == null || (isStop ? _stopInFlight : busy);
      return Expanded(
        child: OutlinedButton.icon(
          onPressed: disabled
              ? null
              : () => unawaited(
                  opens ? _sendConfirmedOnLock(action) : _send(action),
                ),
          icon: Icon(icon, size: 18),
          label: Text(label),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            motion(open, Icons.arrow_upward, 'Open', opens: true),
            const SizedBox(width: 8),
            motion(stop, Icons.stop, 'Stop'),
            const SizedBox(width: 8),
            motion(close, Icons.arrow_downward, 'Close'),
          ],
        ),
        // The slider claims to show where the cover is, so it is earned only
        // by a live position; the motions above promise nothing. Without one
        // the position is still there to set, by a slider that starts empty.
        if (liveSlider)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Position: '
              '${_levelText((_dragging ?? positionValue).clamp(min, max), max)}',
              style: text.bodyMedium,
            ),
          ),
        if (liveSlider)
          Slider(
            semanticFormatterCallback: (v) =>
                '${widget.entity.name}, position ${_levelText(v, max)}',
            divisions: _levelDivisions(min, max),
            label: _levelText(
              (_dragging ?? positionValue).clamp(min, max),
              max,
            ),
            // The thumb follows the finger while it is down — `(_) {}` kept
            // it pinned at the reported position, so the user could not see
            // which position a release would drive the motor to. Once
            // released it follows the live position as the cover moves;
            // nothing is assumed, because showing the target would claim the
            // cover is already there.
            value: (_dragging ?? positionValue).clamp(min, max),
            min: min,
            max: max,
            onChanged: busy ? null : (v) => setState(() => _dragging = v),
            onChangeEnd: busy
                ? null
                : (v) {
                    final param = position.userParams.firstOrNull;
                    setState(() => _dragging = null);
                    unawaited(
                      _send(
                        position,
                        params: param == null
                            ? const {}
                            : {param: v.roundToDouble()},
                      ),
                    );
                  },
          ),
        _unclaimed({
          'open_cover',
          'close_cover',
          'stop_cover',
          if (liveSlider) 'set_cover_position',
        }),
        if (countsClosed && min == 0 && max > min)
          Text(
            '0 is open, ${max.round()} is closed.',
            style: text.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _stateLine(
    EntityLiveValue? value,
    ColorScheme scheme,
    TextTheme text,
  ) {
    final style = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    if (_sendingRole != null) return Text('Sending...', style: style);
    if (_status != null && _failed) {
      return Text(
        _status!,
        style: text.bodySmall?.copyWith(color: scheme.error),
      );
    }
    if (_status != null) return Text(_status!, style: style);
    if (value == null) {
      // A button is momentary and never claimed state; anything else without
      // a binding says so instead of implying its controls reflect anything.
      return Text(
        widget.entity.platform == 'button'
            ? 'Momentary'
            : 'State unknown — commands send blind',
        style: style,
      );
    }
    return switch (value.status) {
      EntityValueStatus.unavailable => Text(
        "This state can't be shown yet.",
        style: style,
      ),
      EntityValueStatus.loading => Text('Reading...', style: style),
      EntityValueStatus.error => Text(
        value.error ?? 'Could not read state.',
        style: style,
      ),
      EntityValueStatus.live => Text(
        value.display ?? 'State unreadable',
        style: style,
      ),
    };
  }
}
