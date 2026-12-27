// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import '../core/unit_display.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/value_format.dart';
import '../providers/ble_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/ble_write_plan_runner.dart';
import '../services/spec_codec.dart';
import '../core/error_text.dart';
import '../core/decimal_input.dart';
import 'decoded_value_widget.dart';

class _PartialWriteException implements UserFacingException {
  final int completed;
  final int total;
  final Object cause;

  /// [cause] in words fit for the screen, or empty. Through
  /// [friendlyErrorText] like any other error: this class is user-facing, so
  /// its message passes straight to the snackbar, and interpolating the raw
  /// cause put "Bad state: ..." or "PlatformException(...)" there. A BLE
  /// exception written for the user still says why the rest did not go;
  /// anything else is logged instead.
  final String _why;

  _PartialWriteException(this.completed, this.total, this.cause)
    : _why = friendlyErrorText(
        cause,
        context: 'packet $completed of $total',
        fallback: '',
      );

  @override
  String get message =>
      'Only $completed of $total packets were sent. '
      'Check the device before retrying.${_why.isEmpty ? '' : ' $_why'}';

  /// The raw cause, for the log line [friendlyErrorText] writes about this.
  @override
  String toString() =>
      'Only $completed of $total packets were sent; cause: $cause';
}

typedef CommandSender =
    Future<String?> Function(String command, Map<String, double> params);

/// Renders the commands of a spec-described writable characteristic as typed
/// controls: fixed commands as buttons, parameterized commands as labeled
/// sliders/switches with a Send button.
class TypedCommandWidget extends StatelessWidget {
  final String deviceId;
  final String serviceUuid;
  final String? specYaml;
  final CharacteristicDto specChar;
  final Set<String> excludedCommands;

  /// Sends a command some other way than as a GATT write, and answers what
  /// the device said to it, if anything.
  final CommandSender? sender;

  const TypedCommandWidget({
    super.key,
    required this.deviceId,
    required this.serviceUuid,
    required this.specYaml,
    required this.specChar,
    this.excludedCommands = const {},
    this.sender,
  });

  @override
  Widget build(BuildContext context) {
    final encodable = specChar.commands
        .where(
          (command) =>
              command.isEncodable && !excludedCommands.contains(command.name),
        )
        .toList(growable: false);
    // Advanced commands (a treadmill's calibration, a raised speed ceiling)
    // are a signpost, not a gate: they stay sendable, but out of the ordinary
    // flow — collected under a collapsed, warning-marked section instead of
    // sitting between the everyday commands, and each asks for confirmation
    // the first time it is sent (see _CommandControl).
    final ordinary = [
      for (final c in encodable)
        if (!c.advanced) c,
    ];
    final advanced = [
      for (final c in encodable)
        if (c.advanced) c,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              humanizeName(specChar.name),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 8),
          for (final command in ordinary)
            _CommandControl(
              deviceId: deviceId,
              serviceUuid: serviceUuid,
              specYaml: specYaml,
              charUuid: specChar.uuid,
              command: command,
              sender: sender,
            ),
          if (advanced.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: Icon(
                Icons.warning_amber_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
              title: const Text('Advanced commands'),
              subtitle: Text(
                '${advanced.length} command${advanced.length == 1 ? '' : 's'} '
                'that can change how the device behaves',
                style: const TextStyle(fontSize: 12),
              ),
              children: [
                for (final command in advanced)
                  _CommandControl(
                    deviceId: deviceId,
                    serviceUuid: serviceUuid,
                    specYaml: specYaml,
                    charUuid: specChar.uuid,
                    command: command,
                    sender: sender,
                  ),
              ],
            ),
          ..._unsupportedNotice(context),
        ],
      ),
    );
  }

  /// Commands the spec documents but this build cannot send. Shown as a muted
  /// line rather than dropped silently, so a spec author can tell "not
  /// implemented" apart from "my YAML didn't load".
  List<Widget> _unsupportedNotice(BuildContext context) {
    final blocked = specChar.commands
        .where(
          (command) =>
              !command.isEncodable && !excludedCommands.contains(command.name),
        )
        .toList(growable: false);
    if (blocked.isEmpty) return const [];
    final kinds = {
      for (final c in blocked)
        if (c.unsupportedEncoding != null) c.unsupportedEncoding!,
    };
    final detail = kinds.isEmpty ? '' : ' (${kinds.join(', ')})';
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          '${blocked.length} more command${blocked.length == 1 ? '' : 's'} '
          'for this device use${blocked.length == 1 ? 's' : ''} a format '
          'this app cannot send yet$detail.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ];
  }
}

/// One command — fixed (a single button) or parameterized (controls + Send).
class _CommandControl extends ConsumerStatefulWidget {
  final String deviceId;
  final String serviceUuid;
  final String? specYaml;
  final String charUuid;
  final CommandDto command;
  final CommandSender? sender;

  const _CommandControl({
    required this.deviceId,
    required this.serviceUuid,
    required this.specYaml,
    required this.charUuid,
    required this.command,
    this.sender,
  });

  @override
  ConsumerState<_CommandControl> createState() => _CommandControlState();
}

class _CommandControlState extends ConsumerState<_CommandControl> {
  final Map<String, double> _values = {};
  final Map<String, TextEditingController> _floatControllers = {};
  final Set<String> _invalidFloats = {};
  bool _sending = false;

  /// Set on entry to [_send], before its first await, and cleared when it
  /// returns. [_sending] cannot do this job: it disables the button only
  /// from the next frame, while a tap fires during pointer dispatch, so two
  /// taps in one frame both encoded and wrote. And it is set only once an
  /// advanced command's confirmation is answered, which left the whole time
  /// the dialog was up unguarded — two activations stacked two dialogs.
  bool _inFlight = false;
  String? _status;
  bool _failed = false;

  /// Whether the user has confirmed this advanced command's warning. The flag
  /// lives in the control's state rather than anywhere longer-lived, so a
  /// remount asks again — re-asking is the safe direction for a command the
  /// spec flags as able to change how the hardware behaves.
  bool _advancedConfirmed = false;

  /// Whether the defaulted parameters are on screen. See [_defaulted].
  bool _showDefaulted = false;

  /// User-owned parameters still sitting at the placeholder [_seed] gave
  /// them — the bottom of the range — rather than a value anyone chose.
  ///
  /// This card cannot know the device's current setting: the value lives in
  /// another characteristic's decode, and pairing a parameter to a status
  /// field by name is a guess. So the card says so instead. "Red: 0" above
  /// a Status reading "Red: 255" otherwise read as the device's own value.
  final Set<String> _placeholder = {};

  @override
  void initState() {
    super.initState();
    for (final p in widget.command.parameters) {
      // A parameter the SPEC fills gets no control and no seed value. Which
      // ones those are is the spec's answer, not this widget's: `userSettable`
      // is the schema's own rule ("none of auto, default, source") applied in
      // Rust, where the entity resolver reads the same predicate. This loop
      // used to test `auto` alone, so 150 defaulted parameters across eight
      // specs drew knobs the user could write over — SmartDawn's `power_on`,
      // which is a fixed "turn on", offered four sliders for DDP filler, one
      // of them a 0..4294967295 range over a connection id.
      //
      // Omitting the value is safe on the wire: the encoder resolves supplied
      // value, then the spec's `default`, then a visible failure, so a
      // defaulted parameter still encodes to its default. A `source` one has
      // no default and fails visibly, which is the contract.
      if (!p.userSettable) continue;
      _seed(p);
    }
  }

  @override
  void dispose() {
    for (final controller in _floatControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// The starting value for one parameter's control.
  void _seed(ParameterDto p) {
    if (p.valueType == 'float32' && (p.min == null || p.max == null)) {
      _values[p.name] = (p.default_ ?? 0).toDouble();
      if (p.default_ == null) _placeholder.add(p.name);
      return;
    }
    {
      final allowed = choicesFor(p);
      final isDropdown =
          allowed != null &&
          allowed.isNotEmpty &&
          isNumericValueType(p.valueType);
      // Enumerated parameters start at the first allowed value and everything
      // else at the bottom of its range. The condition mirrors _buildParam:
      // only numeric non-bool parameters get the dropdown treatment.
      // A defaulted parameter starts where the spec put it, so revealing one
      // and sending without touching it puts the same bytes on the wire as
      // leaving it hidden. A user-owned one starts at the bottom of its range,
      // which is what it has always done.
      final declared = p.default_;
      if (declared != null &&
          (!isDropdown ||
              allowed.any((v) => v.toDouble() == declared.toDouble()))) {
        final range = rangeFor(p.valueType, p.min, p.max);
        _values[p.name] = isDropdown
            ? declared.toDouble()
            : declared.toDouble().clamp(range.min, range.max).toDouble();
        return;
      }
      _values[p.name] = isDropdown
          ? allowed.first.toDouble()
          : rangeFor(p.valueType, p.min, p.max).min;
      if (!isDropdown && p.userSettable && isNumericValueType(p.valueType)) {
        _placeholder.add(p.name);
      }
    }
  }

  /// Whether [name]'s value crosses the FFI on a send.
  ///
  /// A user-owned parameter always does. A defaulted one does only while its
  /// section is open: the encoder resolves supplied value, then the spec's
  /// `default`, so omitting it puts exactly the bytes on the wire that the
  /// collapsed label promises.
  bool _isSendable(String name) {
    if (_showDefaulted) return true;
    return widget.command.parameters
        .where((p) => p.name == name)
        .every((p) => p.userSettable);
  }

  /// Parameters the spec DEFAULTS but does not compute — a value the device
  /// will accept from the caller, with an answer already supplied.
  ///
  /// These are the awkward middle of the schema's rule. Most are protocol
  /// filler that no user should be handed (SmartDawn's `power_on` defaults
  /// four DDP header fields), and drawing them was the bug. But some are real
  /// knobs whose command needs a value for a second axis the caller usually
  /// does not care about: the Urevo's `slope` beside its speed, the LIFX
  /// strip's `kelvin` beside its colour, the Govee thermometer's history
  /// window — and hiding those outright takes away the only place they can be
  /// set at all.
  ///
  /// Nothing in the spec distinguishes the two, and guessing from the shape of
  /// a range is the kind of inference this codebase does not do. So neither is
  /// on the default surface and both are one tap away, seeded at the value the
  /// spec chose.
  ///
  /// `auto` and `source` are NOT here: the encoder computes the first and the
  /// client fetches the second, so there is nothing for a user to set.
  List<ParameterDto> get _defaulted => [
    for (final p in widget.command.parameters)
      if (!p.userSettable && p.auto == null && p.source == null) p,
  ];

  /// One send at a time per command — see [_inFlight].
  Future<void> _send() async {
    if (_inFlight) return;
    _inFlight = true;
    try {
      await _sendOnce();
    } finally {
      _inFlight = false;
    }
  }

  /// Write the command to its characteristic, however many writes that takes.
  Future<void> _writeGatt(Map<String, double> params) async {
    final codec = ref.read(specCodecProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final exchanged = await runCommandExchange(
      ref.read(bleServiceProvider),
      codec,
      deviceId: widget.deviceId,
      specYaml: widget.specYaml,
      serviceUuid: widget.serviceUuid,
      charUuid: widget.charUuid,
      commandName: widget.command.name,
      params: params,
    );
    final writes = exchanged
        ? const <Uint8List>[]
        : await codec.encodeCommandWrites(
            specYaml: widget.specYaml,
            serviceUuid: widget.serviceUuid,
            charUuid: widget.charUuid,
            commandName: widget.command.name,
            params: params,
          );
    if (writes.isEmpty && !exchanged) {
      throw StateError('The command produced no BLE writes.');
    }
    var completed = 0;
    try {
      // As one run, not a loop of single writes: a fragmented command
      // (an Orba's BLE-MIDI SysEx) only means something if no other write
      // to the device lands between its packets.
      if (!exchanged) {
        await writeServiceCommandPackets(
          container,
          deviceId: widget.deviceId,
          serviceUuid: widget.serviceUuid,
          charUuid: widget.charUuid,
          packets: [for (final bytes in writes) bytes.toList()],
          onPacketWritten: () => completed++,
        );
      }
    } catch (e) {
      if (completed > 0) {
        throw _PartialWriteException(completed, writes.length, e);
      }
      rethrow;
    }
  }

  Future<void> _sendOnce() async {
    // Only a field whose value would be sent can block the send. A defaulted
    // one left blank and then folded away is filled in by the encoder, as the
    // folded label promises, and refusing over it named a field that was not
    // on screen.
    final invalid = _invalidFloats.where(_isSendable).firstOrNull;
    if (invalid != null) {
      final text = 'Enter a number for ${humanizeName(invalid)}.';
      setState(() {
        _status = text;
        _failed = true;
      });
      _showSnack(text);
      _announce(text);
      return;
    }
    // Advanced commands ask once before their first send, showing the spec's
    // own reason — "calibration changes how command values map to belt speed"
    // says something a generic warning cannot. The command stays available
    // afterwards: the flag is a signpost, not a gate.
    if (widget.command.advanced && !_advancedConfirmed) {
      final confirmed = await _confirmAdvanced();
      if (!confirmed || !mounted) return;
      setState(() => _advancedConfirmed = true);
    }
    setState(() {
      _sending = true;
      _status = null;
      _failed = false;
    });
    try {
      final types = {
        for (final p in widget.command.parameters) p.name: p.valueType,
      };
      final params = {
        for (final e in _values.entries)
          if (_isSendable(e.key))
            e.key: types[e.key] == 'float32'
                ? e.value
                : e.value.roundToDouble(),
      };
      final sender = widget.sender;
      final String? answer;
      if (sender != null) {
        answer = await sender(widget.command.name, params);
      } else {
        await _writeGatt(params);
        answer = null;
      }
      if (mounted) {
        setState(() {
          _sending = false;
          _status = answer ?? 'Sent';
          _failed = false;
          _placeholder.clear();
        });
        final sent = 'Sent ${humanizeName(widget.command.name)}';
        _showSnack(sent);
        _announce(sent);
      }
    } catch (e) {
      if (mounted) {
        final text = friendlyErrorText(
          e,
          context: 'send ${widget.command.name}',
          fallback: 'The device did not accept that command.',
        );
        setState(() {
          _sending = false;
          _status = text;
          _failed = true;
        });
        _showSnack(text);
        _announce(text, assertive: true);
      }
    }
  }

  /// Say a send's outcome to a screen reader. The status line beside the
  /// button changes silently, and focus is on the button that was pressed,
  /// so without this a failed command sounded exactly like a sent one.
  void _announce(String message, {bool assertive = false}) {
    if (!mounted) return;
    final view = View.maybeOf(context);
    if (view == null) return;
    unawaited(
      SemanticsService.sendAnnouncement(
        view,
        message,
        Directionality.of(context),
        assertiveness: assertive
            ? Assertiveness.assertive
            : Assertiveness.polite,
      ),
    );
  }

  /// Parameters the user has to set before this command can be sent: ones
  /// still at the placeholder [_seed] gave them, whose value would go out on
  /// a send. Send stays disabled while any remain — the bottom of a range is
  /// a real instruction to a volume or a speed, not a neutral default.
  List<ParameterDto> get _untouched => [
    for (final p in widget.command.parameters)
      if (_placeholder.contains(p.name) && _isSendable(p.name)) p,
  ];

  void _showSnack(String msg) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(msg)));
  }

  /// The first-send gate for an advanced command: the spec's `advancedReason`
  /// when it gave one, a generic warning otherwise. True means send.
  Future<bool> _confirmAdvanced() async {
    final command = widget.command;
    final reason = command.advancedReason;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: Theme.of(context).colorScheme.error,
        ),
        title: Text(humanizeName(command.name)),
        content: Text(
          reason != null && reason.trim().isNotEmpty
              ? reason
              : 'This command can change how the device behaves in ways that '
                    'outlast this app. Send it only if you know what it does.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    // Theme roles, not Colors.* literals: grey and green fail contrast on the
    // light surface and none of them adapt to dark mode.
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final command = widget.command;
    final label = humanizeName(command.name);
    final untouched = _untouched;
    final onSend = _sending || untouched.isNotEmpty ? null : _send;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (command.description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  command.description,
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            // Spec-filled parameters are excluded here exactly as in
            // initState, and by the same one-word question, so the controls on
            // screen and the values in `_values` cannot disagree.
            if (untouched.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Choose ${_nameList(untouched)} before sending. The app '
                  'cannot read the device\'s current setting here.',
                  key: const ValueKey('set-values-first'),
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final p in command.parameters)
              if (p.userSettable) _buildParam(p),
            if (_defaulted.isNotEmpty) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: () => setState(() {
                    _showDefaulted = !_showDefaulted;
                    if (_showDefaulted) {
                      // Seeded on reveal rather than at mount, so a command
                      // nobody expands sends exactly what it sent before: the
                      // encoder fills each default itself.
                      for (final p in _defaulted) {
                        if (!_values.containsKey(p.name)) _seed(p);
                      }
                    }
                  }),
                  child: Text(
                    _showDefaulted
                        ? 'Hide extra settings'
                        : '${_defaulted.length} more '
                              'setting${_defaulted.length == 1 ? '' : 's'}, '
                              'filled in for you',
                  ),
                ),
              ),
              if (_showDefaulted)
                for (final p in _defaulted) _buildParam(p),
            ],
            Row(
              children: [
                Expanded(
                  child: _status == null
                      ? const SizedBox.shrink()
                      : Text(
                          _status!,
                          style: text.bodySmall?.copyWith(
                            color: _failed ? scheme.error : scheme.tertiary,
                          ),
                        ),
                ),
                command.isFixed
                    ? ElevatedButton(
                        onPressed: onSend,
                        child: Text(_sending ? 'Sending...' : label),
                      )
                    : ElevatedButton.icon(
                        onPressed: onSend,
                        icon: const Icon(Icons.send, size: 16),
                        label: Text(_sending ? 'Sending...' : 'Send'),
                      ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildParam(ParameterDto p) {
    final range = rangeFor(p.valueType, p.min, p.max);
    final value = (_values[p.name] ?? range.min).clamp(range.min, range.max);
    if (p.valueType == 'bool') {
      // A bool's two states already enumerate its whole domain, so the switch
      // wins even if a spec (oddly) declares `allowed` on a bool parameter.
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(humanizeName(p.name)),
        value: value >= 0.5,
        onChanged: (on) => setState(() {
          _placeholder.remove(p.name);
          _values[p.name] = on ? 1.0 : 0.0;
        }),
      );
    }
    if (p.valueType == 'float32' && (p.min == null || p.max == null)) {
      final controller = _floatControllers.putIfAbsent(
        p.name,
        () => TextEditingController(text: '${_values[p.name] ?? 0}'),
      );
      return TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(
          signed: true,
          decimal: true,
        ),
        decoration: InputDecoration(
          labelText: humanizeName(p.name),
          helperText: 'Any number. The device gives no limits for this.',
          errorText: _invalidFloats.contains(p.name) ? 'Enter a number' : null,
        ),
        onChanged: (text) => setState(() {
          // A decimal comma read as the point: on an iOS decimal pad in
          // many locales it is the only separator there is.
          final parsed = double.tryParse(normalizeDecimalInput(text));
          // Typed in at all, it is no longer the app's placeholder — even
          // when what was typed is not a number yet. That case is the
          // field's own error to report, not a second "choose a value".
          _placeholder.remove(p.name);
          if (parsed == null || !parsed.isFinite) {
            _invalidFloats.add(p.name);
          } else {
            _invalidFloats.remove(p.name);
            _values[p.name] = parsed;
          }
        }),
      );
    }
    if (!isNumericValueType(p.valueType)) {
      // A slider for a string/bytes parameter would send bytes the spec never
      // meant; say so instead of pretending 0..255 is valid input.
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          '${humanizeName(p.name)}: this app cannot set this kind of value '
          'yet.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final allowed = choicesFor(p);
    if (allowed != null && allowed.isNotEmpty) {
      return _buildAllowedParam(p, allowed);
    }
    if (p.valueType == 'float32') return _buildFloatSlider(p, range, value);
    // Presentation transform. `min`/`max` (and `range`) are RAW — what the
    // encoder validates against — while scale/valueOffset/unit describe what
    // the number means: display = raw * scale + valueOffset. A parameter
    // declaring any of the three gets its slider in decoded units, so a
    // treadmill speed reads "3.0 km/h" while the value stored in _values (and
    // sent) stays the raw 30. A zero scale is a malformed spec — every raw
    // value would collapse to one display value — so it falls back to the raw
    // rendering below rather than dividing by it.
    if ((p.scale != null || p.valueOffset != null || p.unit != null) &&
        (p.scale ?? 1) != 0) {
      var displayMin = displayValueFor(range.min, p.scale, p.valueOffset);
      var displayMax = displayValueFor(range.max, p.scale, p.valueOffset);
      // A negative scale flips the range; the slider needs it well-ordered.
      if (displayMin > displayMax) {
        (displayMin, displayMax) = (displayMax, displayMin);
      }
      // The encoder holds integers, so one raw step is |scale| in display
      // space — that is the finest stop the control can honestly offer.
      final step = (p.scale ?? 1).abs();
      final decimals = decimalsForStep(step);
      final unit = displayUnit(p.unit);
      final unitSuffix = unit == null ? '' : ' $unit';
      final displayValue = displayValueFor(
        value,
        p.scale,
        p.valueOffset,
      ).clamp(displayMin, displayMax).toDouble();
      String fmt(double d) => d.toStringAsFixed(decimals);
      return _sliderParam(
        p,
        valueText: '${fmt(displayValue)}$unitSuffix',
        minText: '${fmt(displayMin)}$unitSuffix',
        maxText: '${fmt(displayMax)}$unitSuffix',
        slider: Slider(
          min: displayMin,
          max: displayMax,
          // Null past the division cap (a uint16 speed in 0.01 km/h counts
          // asks for thousands of stops); the drag still snaps through
          // snapToStep, so a continuous slider stays honest.
          divisions: divisionsForStep(displayMin, displayMax, step),
          value: displayValue,
          label: '${fmt(displayValue)}$unitSuffix',
          semanticFormatterCallback: (v) =>
              '${humanizeName(p.name)} ${fmt(v)}$unitSuffix',
          onChangeStart: (_) => _touched(p),
          onChanged: (v) => setState(() {
            _placeholder.remove(p.name);
            final snapped = snapToStep(v, displayMin, displayMax, step);
            _values[p.name] = rawValueFor(
              snapped,
              p.scale,
              p.valueOffset,
            ).roundToDouble();
          }),
        ),
      );
    }
    return _sliderParam(
      p,
      valueText: '${value.round()}',
      minText: '${range.min.round()}',
      maxText: '${range.max.round()}',
      slider: Slider(
        min: range.min,
        max: range.max,
        divisions: divisionsFor(range.min, range.max),
        value: value.toDouble(),
        label: '${value.round()}',
        semanticFormatterCallback: (v) =>
            '${humanizeName(p.name)} ${v.round()}',
        onChangeStart: (_) => _touched(p),
        onChanged: (v) => setState(() {
          _placeholder.remove(p.name);
          _values[p.name] = v.roundToDouble();
        }),
      ),
    );
  }

  /// A touch on [p]'s slider counts as setting it, wherever it lands.
  /// `onChanged` alone could not say so: it only fires when the value moves,
  /// and someone who really does want the lowest value presses a thumb that
  /// is already there.
  void _touched(ParameterDto p) {
    if (_placeholder.contains(p.name)) {
      setState(() => _placeholder.remove(p.name));
    }
  }

  /// "Red", "Red and Green", "Red, Green and Blue".
  String _nameList(List<ParameterDto> params) {
    final names = [for (final p in params) humanizeName(p.name)];
    if (names.length == 1) return names.single;
    return '${names.sublist(0, names.length - 1).join(', ')} and '
        '${names.last}';
  }

  /// One slider with its name and value above it and the ends of its range
  /// beneath, so "40" has a scale to be read against.
  ///
  /// The visible caption is hidden from screen readers: the slider's own
  /// formatter already says the name, the value and the unit, and both in
  /// a row read every parameter twice.
  Widget _sliderParam(
    ParameterDto p, {
    required String valueText,
    required String minText,
    required String maxText,
    required Slider slider,
  }) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final unset = _placeholder.contains(p.name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Text(
            // No number until one is chosen: "Brightness: 0 %" under a card
            // showing 10 % read as the device's own setting.
            unset
                ? '${humanizeName(p.name)}: not set'
                : '${humanizeName(p.name)}: $valueText',
            style: const TextStyle(fontSize: 13),
          ),
        ),
        slider,
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(minText, style: muted),
                Text(maxText, style: muted),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// A float32 parameter with both bounds declared: a continuous slider.
  ///
  /// The integer sliders below round every drag and step in whole numbers,
  /// which is the encoder's resolution for an integer type and none of a
  /// float's — a -1..1 bend could otherwise send only -1, 0 or 1, though
  /// [_send] deliberately leaves float32 values unrounded. So: no divisions,
  /// no rounding, and a drag snapped only to the precision the label prints
  /// (about a hundredth of the span), so the value shown is the value sent.
  /// A presentation transform still applies, as for the integer slider; a
  /// zero scale (malformed) falls back to raw units.
  Widget _buildFloatSlider(
    ParameterDto p,
    ({double min, double max}) range,
    double value,
  ) {
    final scale = (p.scale ?? 1) == 0 ? null : p.scale;
    var displayMin = displayValueFor(range.min, scale, p.valueOffset);
    var displayMax = displayValueFor(range.max, scale, p.valueOffset);
    if (displayMin > displayMax) {
      (displayMin, displayMax) = (displayMax, displayMin);
    }
    final decimals = floatDecimalsForSpan(displayMax - displayMin);
    final resolution = 1 / math.pow(10, decimals);
    final unit = displayUnit(p.unit);
    final unitSuffix = unit == null ? '' : ' $unit';
    final displayValue = displayValueFor(
      value,
      scale,
      p.valueOffset,
    ).clamp(displayMin, displayMax).toDouble();
    String fmt(double d) => d.toStringAsFixed(decimals);
    return _sliderParam(
      p,
      valueText: '${fmt(displayValue)}$unitSuffix',
      minText: '${fmt(displayMin)}$unitSuffix',
      maxText: '${fmt(displayMax)}$unitSuffix',
      slider: Slider(
        min: displayMin,
        max: displayMax,
        value: displayValue,
        label: '${fmt(displayValue)}$unitSuffix',
        semanticFormatterCallback: (v) =>
            '${humanizeName(p.name)} ${fmt(v)}$unitSuffix',
        onChangeStart: (_) => _touched(p),
        onChanged: (v) => setState(() {
          _placeholder.remove(p.name);
          final snapped = snapToStep(v, displayMin, displayMax, resolution);
          _values[p.name] = rawValueFor(snapped, scale, p.valueOffset);
        }),
      ),
    );
  }

  /// Enumerated parameter: the spec says the device accepts only these
  /// values, so offer exactly those in a dropdown instead of a free slider.
  /// Entries read "Label (value)" when the spec pairs labels with the values
  /// and just the raw value otherwise; either way the chosen *allowed value*
  /// (never a label or an index) is what gets encoded and sent.
  ///
  /// The Rust DTO boundary already drops labels whose length doesn't match
  /// `allowed`, but a hand-built DTO (fakes, remote packs gone weird) could
  /// still mispair them — so the pairing is re-checked here and unusable
  /// labels are ignored in favor of raw values.
  Widget _buildAllowedParam(ParameterDto p, List<BigInt> allowed) {
    final labels = p.labels;
    final paired = labels != null && labels.length == allowed.length;
    // The dropdown is keyed by index rather than value: indexes are plain
    // ints (allowed values are BigInt) and stay unique even if a malformed
    // spec repeats a value.
    final current = _values[p.name];
    var selected = allowed.indexWhere((v) => v.toDouble() == current);
    if (selected < 0) selected = 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: DropdownButtonFormField<int>(
        initialValue: selected,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: humanizeName(p.name),
          border: const OutlineInputBorder(),
        ),
        items: [
          for (var i = 0; i < allowed.length; i++)
            DropdownMenuItem(
              value: i,
              child: Text(
                allowedEntryLabel(paired ? labels[i] : null, allowed[i]),
              ),
            ),
        ],
        onChanged: (i) {
          if (i == null) return;
          setState(() => _values[p.name] = allowed[i].toDouble());
        },
      ),
    );
  }
}

/// The values to offer [p] as a choice rather than a slider, or null.
///
/// `allowed` when the spec lists its values (a set with gaps, or a labelled
/// range the Rust layer expanded), and otherwise a small integer range: the
/// catalogue writes a contiguous set as `min`/`max` rather than a list that
/// restates it, and a 0..3 orientation or a 0..1 flag is four or two things
/// to pick, not a slider to aim along. Ranges with a unit or a scale are
/// quantities, not options, and stay sliders whatever their size.
@visibleForTesting
List<BigInt>? choicesFor(ParameterDto p) {
  final allowed = p.allowed;
  if (allowed != null && allowed.isNotEmpty) return allowed;
  final min = p.min;
  final max = p.max;
  if (min == null || max == null) return null;
  // A float's range is a continuum, not the whole numbers inside it.
  if (p.valueType == 'float32') return null;
  if (p.scale != null || p.valueOffset != null || p.unit != null) return null;
  if (min != min.roundToDouble() || max != max.roundToDouble()) return null;
  final count = max - min + 1;
  if (count < 2 || count > maxRangeChoices) return null;
  return [for (var v = min.toInt(); v <= max.toInt(); v++) BigInt.from(v)];
}

/// Fraction digits for a continuous float slider spanning [span]: about a
/// hundredth of the range, so -1..1 reads "0.37" and 0..300 reads "137".
/// Capped at six, and whole numbers for a non-finite or non-positive span.
@visibleForTesting
int floatDecimalsForSpan(double span) {
  if (!span.isFinite || span <= 0) return 0;
  final magnitude = (math.log(span) / math.ln10).floor();
  return (2 - magnitude).clamp(0, 6);
}

/// The widest unlabelled range [choicesFor] offers as a picker. Eight covers
/// every small mode/direction table in the catalogue; a wider range reads
/// better as a slider.
const int maxRangeChoices = 8;
