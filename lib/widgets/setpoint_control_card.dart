// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import '../core/unit_display.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/temperature_display.dart';
import '../core/value_format.dart';
import '../providers/ble_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../core/decimal_input.dart';
import '../providers/temperature_unit_provider.dart';
import '../core/entity_icon.dart';
import '../services/ble_service.dart';
import '../services/spec_codec.dart';
import 'ask_first.dart';
import 'decoded_value_widget.dart';
import 'entity_cards/entity_card_chrome.dart';
import 'entity_value.dart';
import 'unclaimed_actions.dart';
import '../core/entity_action_params.dart';

/// The role this card draws itself, in the vocabulary the resolver emits.
const _setpointRole = 'set_value';

/// What this card is responsible for presenting. A spec that resolves only
/// the setpoint leaves nothing over, and [UnclaimedActions] draws nothing.
const _claimedRoles = {_setpointRole};

/// A spec-declared `number` or `climate` entity as a working setpoint: what
/// the device reads now, and a control to change it.
///
/// Everything here is in DECODED units — degrees, percent — because that is
/// what the user picks and what the spec's `min`/`max`/`step` describe.
/// Turning a chosen value into bytes is the codec's job
/// ([SpecCodec.encodeEntityValue]), so this widget never learns whether a
/// device speaks centidegrees, `raw * 0.5 + 85`, or plain percent.
///
/// Degrades honestly in both directions. An entity whose write never resolved
/// (Ember's target temperature splits its value across two bytes in a way
/// only prose explains) still shows its live reading and declared range, with
/// no control that would send the wrong thing. An entity that can be written
/// but not read (no `format:` block) gets the control and says the current
/// value is unknown.
///
/// The setpoint is the only role this card knows how to shape a control for.
/// Anything else the entity resolved — a `climate` that also binds power, as
/// frigidaire's does — goes to [UnclaimedActions], so a role this card was
/// never taught still reaches the screen instead of vanishing.
class SetpointControlCard extends ConsumerStatefulWidget {
  final String deviceId;

  /// Discovered service owning the entity's state characteristic; null when
  /// there is no readable state on this device.
  final String? stateServiceUuid;
  final EntityDto entity;
  final String specYaml;

  const SetpointControlCard({
    super.key,
    required this.deviceId,
    required this.stateServiceUuid,
    required this.entity,
    required this.specYaml,
  });

  @override
  ConsumerState<SetpointControlCard> createState() =>
      _SetpointControlCardState();
}

class _SetpointControlCardState extends ConsumerState<SetpointControlCard> {
  /// The role in flight, which holds every control on the card inert until
  /// the write lands — one BLE write at a time, whichever control began it.
  String? _sendingRole;
  bool get _sending => _sendingRole != null;

  String? _errorText;

  /// The value the user is dialling in, in decoded units. Null until they
  /// touch the control or a reading seeds it.
  double? _pending;
  bool _touched = false;

  /// The last value successfully sent, shown until the device reports back.
  double? _sent;

  EntityActionDto? _action(String role) =>
      widget.entity.actions.where((a) => a.role == role).firstOrNull;

  bool get _writable => _action(_setpointRole) != null;

  /// Every action the entity resolved, in the shape [UnclaimedActions] reads.
  List<UnclaimedAction> get _resolvedActions =>
      widget.entity.actions.map(UnclaimedAction.ble).toList(growable: false);

  /// Whether anything is left over for [UnclaimedActions]. The spacing above
  /// it is gated on this, so an entity whose only action is its setpoint lays
  /// out exactly as it did before that widget existed.
  bool get _hasUnclaimed =>
      widget.entity.actions.any((a) => !_claimedRoles.contains(a.role));

  double? get _min => widget.entity.setpointMin;
  double? get _max => widget.entity.setpointMax;

  /// Granularity the spec declares, falling back to something sane for the
  /// range: a 0-100 percentage steps by 1, a 49-63 °C range by 0.5.
  double get _step {
    final declared = widget.entity.setpointStep;
    if (declared != null && declared > 0) return declared;
    final span = (_max ?? 100) - (_min ?? 0);
    return span > 50 ? 1 : 0.5;
  }

  /// How many decimals the step implies, so 0.5 shows "56.5" and 1 shows
  /// "60" rather than "60.0".
  int get _decimals => decimalsForStep(_step);

  /// One write, with the busy flag, error line and snackbar this card already
  /// shows. Everything it sends comes through here — the setpoint and any
  /// action it does not draw a control for — so a role the card was never
  /// taught cannot acquire error handling that drifts from the slider's.
  ///
  /// [send] encodes as well as writes, inside the guarded section, because a
  /// spec that cannot build the bytes fails the send just as surely as a
  /// refused write, and the user is owed the same message either way.
  Future<void> _write({
    required String role,
    required String attempt,
    required String fallback,
    required Future<void> Function(ProviderContainer container) send,
    double? applied,
  }) async {
    setState(() {
      _sendingRole = role;
      _errorText = null;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await send(container);
      if (!mounted) return;
      setState(() {
        _sendingRole = null;
        if (applied != null) _sent = applied;
      });
    } catch (e) {
      if (!mounted) return;
      final text = friendlyErrorText(e, context: attempt, fallback: fallback);
      setState(() {
        _sendingRole = null;
        _errorText = text;
        // A refused setpoint goes back to what the device last reported:
        // held, the slider sat at the refused value with only the error line
        // saying otherwise. Untouched again, the reading re-seeds it in
        // [_buildTile]; a write-only setpoint returns to the last value it
        // took. Only this send's own value (a failed action that carried
        // none says nothing about it), and not when the device never
        // answered — a timed-out write, or one whose link dropped before the
        // reply, may have been taken after all. The network screen's
        // sliders keep the same rule.
        if (applied != null && !_outcomeUnknown(e)) {
          _touched = false;
          _pending = _sent;
        }
      });
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  /// Whether [error] leaves it open that the device took the write: it never
  /// answered, rather than answering no.
  static bool _outcomeUnknown(Object error) =>
      error is BleCharacteristicSilentException ||
      error is BleLinkDroppedException;

  /// Sends [value] once its question, if it has one, is answered.
  Future<void> _send(double value) async {
    final action = _action(_setpointRole);
    final param = action?.userParams.firstOrNull;
    if (action != null && param != null && action.askFirst != null) {
      final sent = await _answered(action, {param: value});
      if (!mounted) return;
      if (sent == null) {
        // Back to where the device is: the slider moved with the finger.
        setState(() {
          _touched = false;
          _pending = _sent;
        });
        return;
      }
    }
    await _writeValue(value);
  }

  /// The values [action] may go with, or null when it must not go.
  Future<Map<String, double>?> _answered(
    EntityActionDto action,
    Map<String, double> chosen,
  ) async {
    try {
      return await askFirst(
        context,
        title: widget.entity.name,
        deviceId: widget.deviceId,
        specYaml: widget.specYaml,
        ask: action.askFirst,
        fixed: action.fixedParams,
        chosen: chosen,
      );
    } catch (e) {
      if (!mounted) return null;
      setState(
        () => _errorText = friendlyErrorText(
          e,
          context: 'ask about ${widget.entity.name}',
          fallback: 'Nothing was sent.',
        ),
      );
      return null;
    }
  }

  Future<void> _writeValue(double value) => _write(
    role: _setpointRole,
    attempt: 'set ${widget.entity.name}',
    fallback: 'The device did not accept that value.',
    applied: value,
    send: (container) async {
      // For a value that lives inside a larger frame: the frame as it is at
      // this moment, so that nothing else in it changes.
      final from = _action(_setpointRole)?.currentFrom;
      final current = from == null
          ? null
          : await container
                .read(bleServiceProvider)
                .readCharacteristic(
                  widget.deviceId,
                  _action(_setpointRole)!.serviceUuid,
                  from,
                );
      final write = await container
          .read(specCodecProvider)
          .encodeEntityValue(
            specYaml: widget.specYaml,
            entityName: widget.entity.name,
            // The entity's identity, not just its name: a walking pad's FTMS
            // "Target Speed" card used to encode against the WiLink entity of
            // the same name, refusing 8 km/h and writing the wrong dialect.
            entityIndex: widget.entity.entityIndex,
            value: value,
            current: current,
          );
      // Through the shared writer, so the readings in this service re-read.
      await writeServiceCommand(
        container,
        deviceId: widget.deviceId,
        serviceUuid: write.serviceUuid,
        charUuid: write.characteristicUuid,
        bytes: write.bytes.toList(),
        // And this card's own reading, which listens under its state
        // service: without it the headline kept its pre-write value.
        stateServiceUuid: widget.stateServiceUuid,
      );
    },
  );

  /// Asks for a setpoint the spec will not have sent on a slip of the thumb,
  /// and sends what was entered.
  Future<void> _askAndSend(EntityActionDto action) async {
    final value = (await _answered(
      action,
      const {},
    ))?[action.userParams.single];
    if (value == null || !mounted) return;
    await _writeValue(value);
  }

  /// Send an action this card draws no control for, exactly as a spec-driven
  /// command goes out anywhere else in the app.
  Future<void> _sendRole(String role, {double? value}) async {
    final action = _action(role);
    final commandName = action?.commandName;
    // Only a setpoint action can be a bare value write with no command behind
    // it, and a value is the one thing an unclaimed fixed action has no way
    // to supply. Guarding rather than asserting keeps a malformed remote spec
    // from crashing the panel.
    if (action == null || commandName == null) return;
    var params = value == null
        ? const <String, double>{}
        : {action.userParams.single: value};
    if (action.askFirst != null) {
      final answered = await _answered(action, params);
      if (answered == null || !mounted) return;
      params = answered;
    }
    await _write(
      role: role,
      attempt: 'send $commandName',
      fallback: 'The device did not accept that command.',
      send: (container) => sendServiceCommand(
        container,
        deviceId: widget.deviceId,
        specYaml: widget.specYaml,
        serviceUuid: action.serviceUuid,
        charUuid: action.characteristicUuid,
        commandName: commandName,
        params: action.withFixed(params),
        stateServiceUuid: widget.stateServiceUuid,
      ),
    );
  }

  /// The entity's unit, spelled for a reader (see [displayUnit]) — the
  /// catalogue's `C` is a comparison key, not something to print.
  String? get _unit => displayUnit(widget.entity.unit);

  /// Whether the device's own setting decides what [_unit] is, as its last
  /// reading said.
  bool _unitIsDeviceSetting = false;

  /// The unit the user reads temperatures in.
  TemperatureUnit _show = TemperatureUnit.asReported;

  /// [value] in the unit the user reads, or null when that is this one.
  ({String text, String unit})? _converted(double value) => _unitIsDeviceSetting
      ? null
      : convertedTemperature(
          value,
          _unit,
          _show,
          decimals: _decimals,
          name: widget.entity.name,
          deviceClass: widget.entity.deviceClass,
        );

  /// [value] in the user's unit, to go after the device's own. The control
  /// itself stays in the device's: half a degree Celsius is no whole step in
  /// Fahrenheit, and what is chosen is what is sent.
  String _also(double value) => switch (_converted(value)) {
    (:final text, :final unit) => ' ($text $unit)',
    null => '',
  };

  String _withUnit(double value) =>
      '${_fmt(value)}${_unit == null ? '' : ' $_unit'}${_also(value)}';

  @override
  Widget build(BuildContext context) {
    _show = ref.watch(temperatureUnitProvider);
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

    // The device's own reading seeds the control until the user takes over,
    // so the slider opens where the device actually is.
    if (value != null) _unitIsDeviceSetting = value.unitIsDeviceSetting;
    final reading = _readingOf(value);
    if (!_touched && reading != null) _pending = reading;

    // A control that says nothing about itself gets a knob rather than the
    // sensor card's dial; everything above that last step is shared, so an
    // entity declaring `icon: mdi:heat-wave` gets it here too — which is
    // where Gerbing's heat levels actually live.
    final icon = entityIcon(widget.entity, fallback: Icons.tune);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: entityCardDecoration(scheme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EntityIconTile(icon: icon),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: EntityCardTitle(widget.entity.name)),
                        if (widget.entity.canNotify)
                          Tooltip(
                            message: 'Updates live',
                            child: Icon(
                              Icons.bolt,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _currentValue(value, scheme, text),
                  ],
                ),
              ),
            ],
          ),
          if (_writable) ...[
            const SizedBox(height: 6),
            _control(scheme, text),
          ] else if (setpointRange(_min, _max) case final range?)
            // Read-only: the range is still worth stating — it is what the
            // device accepts, even though this build cannot send it. Same
            // guard as the control, so a spec whose bounds do not make a
            // range says nothing rather than "Accepts 100–2.55".
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Accepts ${_fmt(range.min)}–${_fmt(range.max)}'
                '${_unit == null ? '' : ' $_unit'}, '
                "but the app can't set it yet.",
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          // Whatever else the entity resolved. A climate that binds power
          // beside its target temperature resolved those actions all along;
          // nothing here asked for them, so nothing put them on screen.
          if (_hasUnclaimed) const SizedBox(height: 10),
          UnclaimedActions(
            actions: _resolvedActions,
            claimed: _claimedRoles,
            onSend: _sendRole,
            onSendValue: (role, value) => _sendRole(role, value: value),
            // The only thing this card blocks on is its own write, and
            // `sendingRole` already disables the row for that.
            sendingRole: _sendingRole,
          ),
        ],
      ),
    );
  }

  /// The live reading in decoded units, when there is one to show.
  ///
  /// Goes through the same shared transform every other surface uses, which
  /// is also the one `encodeEntityValue` inverts when sending — so what the
  /// slider reads back and what a chosen value writes cannot drift apart.
  double? _readingOf(EntityLiveValue? value) {
    if (value == null || value.status != EntityValueStatus.live) return null;
    return value.decodedNumber;
  }

  Widget _currentValue(
    EntityLiveValue? value,
    ColorScheme scheme,
    TextTheme text,
  ) {
    final style = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    if (_errorText != null) {
      return Text(
        _errorText!,
        style: text.bodySmall?.copyWith(color: scheme.error),
      );
    }
    if (value == null || value.status == EntityValueStatus.unavailable) {
      // Write-only setpoint: honest about not knowing where the device is.
      return Text(
        _sent == null
            ? 'Current value unknown'
            : 'Set to ${_fmt(_sent!)}${_also(_sent!)}',
        style: style,
      );
    }
    return switch (value.status) {
      EntityValueStatus.loading => Text('Reading...', style: style),
      EntityValueStatus.error => Text(
        value.error ?? 'Could not read this value.',
        style: style,
      ),
      EntityValueStatus.unavailable => Text(
        'Current value unknown',
        style: style,
      ),
      EntityValueStatus.live => _reading(value, scheme, text),
    };
  }

  Widget _reading(EntityLiveValue value, ColorScheme scheme, TextTheme text) {
    final reading = _readingOf(value);
    if (reading == null) {
      return Text(
        value.primaryError ?? 'The decoded value is not a number.',
        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      );
    }
    final converted = _converted(reading);
    final unit = converted?.unit ?? value.unit;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          converted?.text ?? _fmt(reading),
          style: text.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (unit != null) ...[
          const SizedBox(width: 4),
          Text(
            unit,
            style: text.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        // A unit that follows a device setting is not a fact about the
        // protocol — the same raw number means °C or °F depending on how the
        // device is configured, so the reading must not imply otherwise.
        if (value.unitIsDeviceSetting) ...[
          const SizedBox(width: 6),
          Tooltip(
            message:
                'The device decides this unit; it is not fixed by the '
                'protocol.',
            child: Icon(
              Icons.help_outline,
              size: 15,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _control(ColorScheme scheme, TextTheme text) {
    final action = _action(_setpointRole);
    // A number that means nothing until the device has said what it is in is
    // asked for in that dialog. Any other keeps its slider, which asks on
    // release.
    if (action != null && action.askFirst?.readServiceUuid != null) {
      // No slider: one that asks on every release is a question a thumb
      // learns to dismiss.
      return Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.tonal(
          onPressed: _sending ? null : () => unawaited(_askAndSend(action)),
          child: Text(_sending ? 'Sending...' : 'Set...'),
        ),
      );
    }
    // Not `(_min, _max)` directly: an absent, inverted or zero-width pair
    // cannot drive a Slider (whose `min <= max` is an assert) or `clamp`
    // (which throws on an inverted range), and specs load from arbitrary
    // remote packs. `setpointRange` folds all three cases into "no usable
    // range", which the stepper branch below already handles honestly.
    final range = setpointRange(_min, _max);
    final target = _pending ?? range?.min ?? _min ?? 0;

    // Without a usable range a slider would be inventing bounds, so offer
    // steppers around the current value instead.
    if (range == null) {
      return Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                hint: 'Enter ${widget.entity.name}',
                child: TextButton.icon(
                  onPressed: _sending ? null : () => _enter(target),
                  icon: const Icon(Icons.edit, size: 16),
                  label: Text('Set to ${_fmt(target)}${_also(target)}'),
                ),
              ),
            ),
          ),
          _StepButton(
            icon: Icons.remove,
            // Named, because "button" is all a screen reader can say about a
            // bare minus sign — and this one moves a thermostat.
            label: 'Decrease ${widget.entity.name}',
            onTap: _sending ? null : () => _nudge(-_step),
          ),
          const SizedBox(width: 8),
          _StepButton(
            icon: Icons.add,
            label: 'Increase ${widget.entity.name}',
            onTap: _sending ? null : () => _nudge(_step),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _sending ? null : () => _send(target),
            child: Text(_sending ? 'Sending...' : 'Set'),
          ),
        ],
      );
    }

    final (min, max) = (range.min, range.max);
    final clamped = target.clamp(min, max).toDouble();
    // Discrete stops so the slider can only land on values the device can
    // actually hold — `step` is the device's real resolution, not cosmetic.
    // Null past the division cap: a uint32 setpoint stepped by 1 asks for 4.3
    // billion stops, and a continuous slider is the honest rendering when the
    // steps are finer than the screen.
    final divisions = divisionsForStep(min, max, _step);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Set to', style: text.bodySmall),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _withUnit(clamped),
                style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (_sending)
              Text(
                'Sending...',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
        Slider(
          // With the unit: "Thermostat 21.5" leaves a listener to guess
          // whether that is Celsius, Fahrenheit or a percentage.
          semanticFormatterCallback: (v) =>
              '${widget.entity.name} ${_withUnit(v)}',
          label: _withUnit(clamped),
          min: min,
          max: max,
          divisions: divisions,
          value: clamped,
          onChanged: _sending
              ? null
              : (v) => setState(() {
                  _touched = true;
                  // Snap to the device's declared step even when the range
                  // is too wide for divisions and the slider runs
                  // continuous — otherwise the label shows a value the
                  // write path rounds away, and display and device
                  // disagree.
                  _pending = snapToStep(v, min, max, _step);
                }),
          // Sent on release rather than per-frame: each change is a BLE
          // write, and a dragged slider would flood the device. Snapped the
          // same way onChanged snaps the label — the Slider hands back its
          // own unsnapped value here, and the write must match the display.
          onChangeEnd: _sending
              ? null
              : (v) => _send(snapToStep(v, min, max, _step)),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _fmt(min),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            Text(
              _fmt(max),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ],
    );
  }

  /// Type the number: two hours is a long way from zero a minute at a time.
  /// Only chosen here; the Set button still sends it.
  Future<void> _enter(double from) async {
    final value = await showDialog<double>(
      context: context,
      builder: (context) => _NumberDialog(
        title: widget.entity.name,
        initial: _fmt(from),
        unit: _unit,
        problem: _problemWith,
      ),
    );
    if (value == null || !mounted) return;
    setState(() {
      _touched = true;
      _pending = value;
    });
  }

  /// What is wrong with [value], by whichever bound the spec states. Two that
  /// make no range ([setpointRange]) say nothing.
  String? _problemWith(double value) {
    final (min, max) = (_min, _max);
    if (min != null && max == null && value < min) {
      return 'At least ${_fmt(min)}.';
    }
    if (max != null && min == null && value > max) {
      return 'At most ${_fmt(max)}.';
    }
    final steps = (value - (min ?? 0)) / _step;
    if ((steps - steps.roundToDouble()).abs() > 1e-6) {
      return 'In steps of ${_fmt(_step)}.';
    }
    return null;
  }

  void _nudge(double delta) {
    final base = _pending ?? _min ?? 0;
    var next = base + delta;
    if (_min != null) next = next < _min! ? _min! : next;
    if (_max != null) next = next > _max! ? _max! : next;
    setState(() {
      _touched = true;
      _pending = next;
    });
  }

  String _fmt(double v) => v.toStringAsFixed(_decimals);
}

class _NumberDialog extends StatefulWidget {
  final String title;
  final String initial;
  final String? unit;
  final String? Function(double value) problem;

  const _NumberDialog({
    required this.title,
    required this.initial,
    required this.unit,
    required this.problem,
  });

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _field = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _done() {
    final value = double.tryParse(normalizeDecimalInput(_field.text));
    final problem = value == null || !value.isFinite
        ? 'Enter a number.'
        : widget.problem(value);
    if (problem == null) return Navigator.of(context).pop(value);
    setState(() => _error = problem);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: TextField(
      controller: _field,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(
        signed: true,
        decimal: true,
      ),
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: 'Value',
        suffixText: widget.unit,
        errorText: _error,
      ),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _done, child: const Text('OK')),
    ],
  );
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _StepButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => IconButton.outlined(
    tooltip: label,
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
  );
}
