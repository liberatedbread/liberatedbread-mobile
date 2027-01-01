// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Asking before a command that starts heat, water or motion.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/decoded_number.dart';
import '../core/error_text.dart';
import '../core/unit_display.dart';
import '../core/value_format.dart';
import '../providers/ble_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/spec_codec.dart';
import 'announce.dart';

/// The device is not in a state to be sent this.
class NotSentException extends MessageException {
  const NotSentException(super.message);
}

/// How long the device gets to say what it is doing before the question.
const _readTimeout = Duration(seconds: 8);

/// Puts [ask]'s question and answers with the values to send, or null for no.
/// A command without one is answered with [chosen] at once, and so is a send
/// [ask] declares a stop (its `stopWhen`): a stop never waits. A value of 0
/// is not a stop by itself — a cooker started with its fields untouched sends
/// zeros, and still heats.
///
/// [fixed] is what the command sends besides, which nobody is asked for.
/// What the command needs besides [chosen] is asked for in the same dialog.
/// Where the action names a reading, it is read first and shown, and read
/// again after the yes: a temperature means nothing without the unit the
/// device is in now. Throws [NotSentException] when that rules the command
/// out.
Future<Map<String, double>?> askFirst(
  BuildContext context, {
  required String title,
  required String deviceId,
  required String? specYaml,
  required AskFirstDto? ask,
  Map<String, double> fixed = const {},
  Map<String, double> chosen = const {},
}) async {
  if (ask == null) return chosen;
  final given = {...fixed, ...chosen};
  if (isDeclaredStop(ask, given)) return chosen;
  final container = ProviderScope.containerOf(context, listen: false);
  final before = await _read(container, deviceId, specYaml, ask);
  if (!context.mounted) return null;
  final answer = await showDialog<Map<String, double>>(
    context: context,
    builder: (_) => _AskFirstDialog(
      title: title,
      ask: ask,
      params: [
        for (final p in ask.params)
          if (!given.containsKey(p.name)) p,
      ],
      readings: before,
    ),
  );
  if (answer == null) return null;
  final after = await _read(container, deviceId, specYaml, ask);
  if (_field(before, ask.unitField) != _field(after, ask.unitField)) {
    throw const NotSentException(
      'The device changed its unit in the meantime, so nothing was sent.',
    );
  }
  return {...chosen, ...answer};
}

/// Whether [given] is a send [ask]'s handler declares a stop: every value it
/// names, at the value it names.
bool isDeclaredStop(AskFirstDto ask, Map<String, double> given) {
  final stop = ask.stopWhen;
  if (stop == null || stop.isEmpty) return false;
  return stop.entries.every((e) => given[e.key] == e.value);
}

String? _field(List<DecodedValueDto> values, String? name) {
  final value = values.where((v) => v.name == name).firstOrNull;
  return value == null ? null : labelledTextOf(value);
}

/// What [ask] wants read, after checking that it allows the command.
Future<List<DecodedValueDto>> _read(
  ProviderContainer container,
  String deviceId,
  String? specYaml,
  AskFirstDto ask,
) async {
  final (service, char) = (ask.readServiceUuid, ask.readCharacteristicUuid);
  if (service == null || char == null || specYaml == null) return const [];
  final List<DecodedValueDto> values;
  try {
    final bytes = await container
        .read(bleServiceProvider)
        .readCharacteristic(deviceId, service, char)
        .timeout(_readTimeout);
    values = await container
        .read(specCodecProvider)
        .decodeValue(
          specYaml: specYaml,
          serviceUuid: service,
          charUuid: char,
          bytes: bytes,
        );
  } catch (e) {
    if (e is UserFacingException) rethrow;
    throw const NotSentException(
      'The device did not say what it is doing, so nothing was sent.',
    );
  }
  if (ask.unitField != null && _field(values, ask.unitField) == null) {
    throw const NotSentException(
      'The device did not say which unit it uses, so nothing was sent.',
    );
  }
  if (ask.requireField case final field?) {
    if (_field(values, field) != ask.requireValue) {
      throw NotSentException(ask.refusal ?? 'The device is busy.');
    }
  }
  return values;
}

class _AskFirstDialog extends StatefulWidget {
  final String title;
  final AskFirstDto ask;
  final List<ParameterDto> params;
  final List<DecodedValueDto> readings;

  const _AskFirstDialog({
    required this.title,
    required this.ask,
    required this.params,
    required this.readings,
  });

  @override
  State<_AskFirstDialog> createState() => _AskFirstDialogState();
}

class _AskFirstDialogState extends State<_AskFirstDialog> {
  late final _fields = {
    for (final p in widget.params)
      p.name: TextEditingController(
        text: p.default_ == null ? '' : _number(p.default_!),
      ),
  };
  final _errors = <String, String>{};

  static String _number(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  bool _isWhole(ParameterDto p) => !p.valueType.startsWith('float');

  /// The unit a number is typed in: its own, or the one the device is set to.
  String? _unitOf(ParameterDto p) => p.unit == null
      ? (_isWhole(p) ? null : _field(widget.readings, widget.ask.unitField))
      : displayUnit(p.unit);

  String? _problemWith(ParameterDto p, double? value) {
    if (value == null || !value.isFinite) return 'Enter a number.';
    if (_isWhole(p) && value != value.roundToDouble()) {
      return 'Enter a whole number.';
    }
    final (min, max) = (p.min, p.max);
    if (min != null && max != null && (value < min || value > max)) {
      return 'From ${_number(min)} to ${_number(max)}.';
    }
    if (min != null && value < min) return 'At least ${_number(min)}.';
    if (max != null && value > max) return 'At most ${_number(max)}.';
    return null;
  }

  void _confirm() {
    final values = <String, double>{};
    final errors = <String, String>{};
    for (final p in widget.params) {
      // A comma is the decimal key on half the world's keyboards.
      final text = _fields[p.name]!.text.trim().replaceAll(',', '.');
      final value = double.tryParse(text);
      final problem = _problemWith(p, value);
      if (problem != null) {
        errors[p.name] = problem;
      } else {
        values[p.name] = value!;
      }
    }
    if (errors.isEmpty) {
      Navigator.of(context).pop(values);
      return;
    }
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
    });
    // Focus stays on the button, so nothing else would say what is wrong.
    final first = widget.params.firstWhere((p) => errors.containsKey(p.name));
    announce(
      context,
      '${humanizeName(first.name)}: ${errors[first.name]}',
      assertive: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      scrollable: true,
      icon: Icon(
        Icons.warning_amber_rounded,
        color: Theme.of(context).colorScheme.error,
      ),
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.ask.message),
          for (final reading in widget.readings)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${humanizeName(reading.name)}: ${labelledTextOf(reading)}',
                style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          for (final p in widget.params)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: TextField(
                key: ValueKey('ask-${p.name}'),
                controller: _fields[p.name],
                keyboardType: TextInputType.numberWithOptions(
                  decimal: !_isWhole(p),
                ),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: humanizeName(p.name),
                  suffixText: _unitOf(p),
                  helperText: p.description,
                  helperMaxLines: 3,
                  errorText: _errors[p.name],
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _confirm, child: Text(widget.ask.confirmLabel)),
      ],
    );
  }
}
