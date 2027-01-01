// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/light_modes.dart';
import '../core/phone_clock_params.dart';
import '../core/value_format.dart';
import '../services/spec_codec.dart';
import 'announce.dart';
import 'decoded_value_widget.dart';
import 'filter_menu.dart';
import 'light_swatches.dart';

/// The parts of an LED app past power, colour and brightness: its scenes and
/// effects, music modes, white light, clock and timers.
class LightModesCard extends ConsumerStatefulWidget {
  final String deviceId;
  final String specYaml;
  final List<LightMode> modes;

  const LightModesCard({
    super.key,
    required this.deviceId,
    required this.specYaml,
    required this.modes,
  });

  @override
  ConsumerState<LightModesCard> createState() => _LightModesCardState();
}

class _LightModesCardState extends ConsumerState<LightModesCard> {
  /// What has been picked, by [LightMode.key] and parameter. No device says
  /// which mode it is in, so this is the last thing sent and starts empty.
  final Map<String, Map<String, double>> _picked = {};
  final Map<String, _TimerDraft> _timers = {};
  final Map<String, double> _warmth = {};
  final Map<String, Color> _colors = {};
  bool _sending = false;
  String? _error;

  static const _warmest = 2700.0;
  static const _coldest = 6500.0;

  @override
  void didUpdateWidget(LightModesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deviceId == widget.deviceId &&
        oldWidget.specYaml == widget.specYaml) {
      return;
    }
    // What was picked of one spec's modes means nothing to another's, even
    // where a command's name repeats.
    _picked.clear();
    _timers.clear();
    _warmth.clear();
    _colors.clear();
    _error = null;
  }

  Future<bool> _write(LightMode mode, Map<String, double> params) async {
    await sendServiceCommand(
      ProviderScope.containerOf(context, listen: false),
      deviceId: widget.deviceId,
      specYaml: widget.specYaml,
      serviceUuid: mode.serviceUuid,
      charUuid: mode.charUuid,
      commandName: mode.command.name,
      params: params,
    );
    return true;
  }

  /// Send [mode], and [first] ahead of it.
  Future<void> _send(
    LightMode mode,
    Map<String, double> params, {
    LightMode? first,
    String? done,
  }) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      if (first != null) {
        await _write(first, phoneClockParams(first.command, clock.now()));
        if (!mounted) return;
      }
      await _write(mode, params);
      if (mounted && done != null) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (!mounted) return;
      final message = friendlyErrorText(
        e,
        context: 'send ${mode.command.name}',
        fallback: 'The device did not accept that command.',
      );
      setState(() => _error = message);
      announce(context, message, assertive: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// The device's own clock, which a timer has to be right by.
  LightMode? get _clockMode => widget.modes
      .where((m) => m.shape == LightModeShape.clock && m.sliders.isEmpty)
      .firstOrNull;

  Map<String, double> _values(LightMode mode) => {
    for (final p in mode.sliders) p.name: p.min!,
    ...?_picked[mode.key],
  };

  void _pick(LightMode mode, String name, double value, {bool send = true}) {
    setState(() => (_picked[mode.key] ??= {})[name] = value);
    if (send) _sendPicked(mode);
  }

  void _sendPicked(LightMode mode) {
    final values = _values(mode);
    // A speed moved before an effect is chosen has nothing to apply to.
    if (mode.picker != null && !values.containsKey(mode.picker)) return;
    unawaited(
      _send(mode, {
        if (values.containsKey('scene_lo')) 'scene_hi': 0,
        if (mode.shape == LightModeShape.clock)
          ...phoneClockParams(mode.command, clock.now()),
        ...values,
      }),
    );
  }

  Widget _slider({
    required String name,
    required String label,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
    required VoidCallback onEnd,
    String Function(double)? say,
  }) {
    String text(double v) => say?.call(v) ?? '${v.round()}';
    return Row(
      children: [
        SizedBox(width: 96, child: Text(label)),
        Expanded(
          child: Slider(
            key: ValueKey(name),
            value: value.clamp(min, max),
            min: min,
            max: max,
            semanticFormatterCallback: (v) => '$label ${text(v)}',
            onChanged: _sending ? null : onChanged,
            onChangeEnd: _sending ? null : (_) => onEnd(),
          ),
        ),
        SizedBox(width: 56, child: Text(text(value), textAlign: TextAlign.end)),
      ],
    );
  }

  List<Widget> _sliders(LightMode mode) => [
    for (final p in mode.sliders)
      if (p.min == 0 && p.max == 1)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(_sliderName(p)),
          value: _values(mode)[p.name] == 1,
          onChanged: _sending ? null : (on) => _pick(mode, p.name, on ? 1 : 0),
        )
      else
        _slider(
          name: 'light-mode:${mode.command.name}:${p.name}',
          label: _sliderName(p),
          value: _values(mode)[p.name]!,
          min: p.min!,
          max: p.max!,
          onChanged: (v) => _pick(mode, p.name, v.roundToDouble(), send: false),
          onEnd: () => _sendPicked(mode),
        ),
  ];

  static String _sliderName(ParameterDto p) => switch (p.name) {
    'format_24' => '24-hour time',
    _ => humanizeName(p.name),
  };

  /// Side by side, so that Brighter sits next to Dimmer.
  List<LightMode> _buttons(LightModeGroup group) => [
    for (final mode in widget.modes)
      if (mode.group == group && mode.shape == LightModeShape.button) mode,
  ];

  Widget _control(LightMode mode) {
    switch (mode.shape) {
      case LightModeShape.button:
        return OutlinedButton(
          onPressed: _sending ? null : () => _send(mode, const {}),
          child: Text(mode.label),
        );
      case LightModeShape.choice:
        final value = _picked[mode.key]?[mode.picker];
        if (mode.choices.length == 2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(width: 96, child: Text(mode.label)),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final c in mode.choices)
                          ChoiceChip(
                            label: Text(c.label),
                            selected: value == c.value,
                            onSelected: _sending
                                ? null
                                : (_) => _pick(mode, mode.picker!, c.value),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              ..._sliders(mode),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilterMenu(
              key: ValueKey('light-mode:${mode.command.name}'),
              label: mode.label,
              value: value,
              choices: mode.choices,
              onPick: _sending ? null : (v) => _pick(mode, mode.picker!, v),
            ),
            ..._sliders(mode),
          ],
        );
      case LightModeShape.sliders:
        final sliders = _sliders(mode);
        // One slider is named by its command, not by its parameter.
        if (mode.sliders.length > 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(mode.label), ...sliders],
          );
        }
        final p = mode.sliders.single;
        return _slider(
          name: 'light-mode:${mode.command.name}:${p.name}',
          label: mode.label,
          value: _values(mode)[p.name]!,
          min: p.min!,
          max: p.max!,
          onChanged: (v) => _pick(mode, p.name, v.roundToDouble(), send: false),
          onEnd: () => _sendPicked(mode),
        );
      case LightModeShape.balance:
        final warmth = _warmth[mode.key] ?? 0.5;
        return _slider(
          name: 'light-mode:${mode.command.name}',
          label: 'Warmth',
          value: warmth,
          min: 0,
          max: 1,
          say: (v) => '${(v * 100).round()}%',
          onChanged: (v) => setState(() => _warmth[mode.key] = v),
          onEnd: () => _send(
            mode,
            balanceParams(mode.command, _warmth[mode.key] ?? warmth),
          ),
        );
      case LightModeShape.kelvin:
        final kelvin = _warmth[mode.key] ?? _warmest;
        return _slider(
          name: 'light-mode:${mode.command.name}',
          label: 'White',
          value: kelvin,
          min: _warmest,
          max: _coldest,
          say: (v) => '${(v / 100).round() * 100} K',
          onChanged: (v) => setState(() => _warmth[mode.key] = v),
          onEnd: () => _send(
            mode,
            kelvinParams(mode.command, _warmth[mode.key] ?? kelvin),
          ),
        );
      case LightModeShape.color:
        final color = _colors[mode.key];
        void pick(Color picked) {
          setState(() => _colors[mode.key] = picked);
          unawaited(_send(mode, colorModeParams(mode.command, picked)));
        }
        return Column(
          key: ValueKey('light-mode:${mode.command.name}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // A heading, or a screen reader has only a second "Red" to go by.
            Semantics(header: true, child: Text(mode.label)),
            const SizedBox(height: 8),
            LightColorPicker(current: color, enabled: !_sending, onPick: pick),
          ],
        );
      case LightModeShape.clock:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ..._sliders(mode),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule, size: 18),
              label: Text(
                mode.sliders.isEmpty ? 'Set the clock from this phone' : 'Show',
              ),
              onPressed: _sending
                  ? null
                  : () => _send(mode, {
                      ..._values(mode),
                      ...phoneClockParams(mode.command, clock.now()),
                    }, done: 'Sent the time.'),
            ),
          ],
        );
      case LightModeShape.timer:
        return _timer(mode);
      case LightModeShape.countdown:
        return Row(
          children: [
            SizedBox(width: 96, child: Text(mode.label)),
            Expanded(
              child: Wrap(
                spacing: 8,
                children: [
                  for (final minutes in const [15, 30, 60, 120])
                    ActionChip(
                      label: Text(
                        minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h',
                      ),
                      onPressed: _sending
                          ? null
                          : () => _send(
                              mode,
                              {'seconds': minutes * 60, 'on': 1},
                              first: _clockMode,
                              done: 'It will turn off in $minutes minutes.',
                            ),
                    ),
                  ActionChip(
                    label: const Text('Cancel'),
                    onPressed: _sending
                        ? null
                        : () => _send(mode, {
                            'seconds': 0,
                            'on': 0,
                          }, done: 'Cancelled.'),
                  ),
                ],
              ),
            ),
          ],
        );
    }
  }

  Widget _timer(LightMode mode) {
    final draft = _timers[mode.key] ??= _TimerDraft();
    Future<void> send({required bool enabled}) => _send(
      mode,
      timerParams(
        mode.command,
        hour: draft.time.hour,
        minute: draft.time.minute,
        turnsOn: draft.turnsOn,
        weekdays: draft.days,
        enabled: enabled,
      ),
      first: _clockMode,
      done: enabled ? 'Timer sent.' : 'Timer off.',
    );
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final on in const [true, false])
              ChoiceChip(
                label: Text(on ? 'Turn on' : 'Turn off'),
                selected: draft.turnsOn == on,
                onSelected: (_) => setState(() => draft.turnsOn = on),
              ),
            TextButton.icon(
              icon: const Icon(Icons.access_time, size: 18),
              label: Text('at ${draft.time.format(context)}'),
              onPressed: () async {
                final picked = await showTimePicker(
                  context: context,
                  initialTime: draft.time,
                );
                if (picked != null && mounted) {
                  setState(() => draft.time = picked);
                }
              },
            ),
          ],
        ),
        Wrap(
          spacing: 4,
          children: [
            for (final (i, name) in days.indexed)
              FilterChip(
                label: Text(name),
                showCheckmark: false,
                selected: draft.days.contains(i + 1),
                onSelected: (on) => setState(
                  () => on ? draft.days.add(i + 1) : draft.days.remove(i + 1),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: _sending || draft.days.isEmpty
                  ? null
                  : () => send(enabled: true),
              child: const Text('Set timer'),
            ),
            TextButton(
              onPressed: _sending ? null : () => send(enabled: false),
              child: Text(
                draft.turnsOn
                    ? 'Remove turn-on timer'
                    : 'Remove turn-off timer',
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final group in LightModeGroup.values)
            if (widget.modes.any((m) => m.group == group))
              ExpansionTile(
                key: PageStorageKey('light-modes-${group.name}'),
                title: Text(group.title),
                initiallyExpanded: group == LightModeGroup.modes,
                shape: const Border(),
                childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_buttons(group) case final buttons
                      when buttons.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        spacing: 8,
                        children: [for (final mode in buttons) _control(mode)],
                      ),
                    ),
                  for (final mode in widget.modes)
                    if (mode.group == group &&
                        mode.shape != LightModeShape.button)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _control(mode),
                      ),
                ],
              ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                _error!,
                style: text.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
        ],
      ),
    );
  }
}

class _TimerDraft {
  TimeOfDay time = const TimeOfDay(hour: 22, minute: 0);
  bool turnsOn = false;
  final Set<int> days = {1, 2, 3, 4, 5, 6, 7};
}
