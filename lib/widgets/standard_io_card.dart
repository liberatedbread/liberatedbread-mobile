// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The switches, contacts, dials and meters of an I/O module that follows the
// Bluetooth standard's Automation IO service.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/decimal_input.dart';
import '../core/error_text.dart';
import '../core/hex.dart';
import '../core/log.dart';
import '../models/ble_discovered_service.dart';
import '../providers/ble_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/ble_service.dart';
import '../services/spec_codec.dart';
import 'confirm_dialog.dart';
import 'raw_characteristic_widget.dart';

const _digital = '2a56';
const _analog = '2a58';
const _aggregate = '2a5a';

const _description = '2901';
const _presentation = '2904';
const _validRange = '2906';
const _digitalCount = '2909';

/// Every input and output of [service], each drawn by its own descriptors:
/// they all have one of two UUIDs.
class StandardIoSignals extends ConsumerStatefulWidget {
  final String deviceId;
  final BleDiscoveredService service;

  const StandardIoSignals({
    super.key,
    required this.deviceId,
    required this.service,
  });

  @override
  ConsumerState<StandardIoSignals> createState() => _StandardIoSignalsState();
}

class _StandardIoSignalsState extends ConsumerState<StandardIoSignals> {
  StreamSubscription<List<int>>? _changes;

  /// Counts the times the module said that something changed.
  final _changed = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    // A module with an Aggregate announces changes through it alone. Its
    // layout follows from descriptors that may not be readable, so it is only
    // the sign to read the inputs again.
    for (final char in widget.service.characteristics) {
      if (normalizeUuid(char.uuid) != _aggregate || !char.canNotify) continue;
      _changes = ref
          .read(bleServiceProvider)
          .subscribeCharacteristic(
            widget.deviceId,
            widget.service.uuid,
            char.address,
          )
          .listen(
            (_) => _changed.value++,
            onError: (Object e) =>
                Log.ble.debug('no I/O change reports: ${e.runtimeType}'),
          );
      break;
    }
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    _changed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final char in widget.service.characteristics)
        switch (normalizeUuid(char.uuid)) {
          _digital || _analog => _IoSignal(
            key: ValueKey(char.address),
            deviceId: widget.deviceId,
            serviceUuid: widget.service.uuid,
            char: char,
            changed: _changed,
          ),
          _aggregate => const SizedBox.shrink(),
          _ => RawCharacteristicWidget(
            deviceId: widget.deviceId,
            serviceUuid: widget.service.uuid,
            characteristic: char,
          ),
        },
    ],
  );
}

/// One Digital characteristic, which may pack several signals, or one Analog.
class _IoSignal extends ConsumerStatefulWidget {
  final String deviceId;
  final String serviceUuid;
  final BleDiscoveredCharacteristic char;
  final ValueNotifier<int> changed;

  const _IoSignal({
    super.key,
    required this.deviceId,
    required this.serviceUuid,
    required this.char,
    required this.changed,
  });

  @override
  ConsumerState<_IoSignal> createState() => _IoSignalState();
}

class _IoSignalState extends ConsumerState<_IoSignal> {
  final _setpoint = TextEditingController();
  StreamSubscription<List<int>>? _values;

  String? _name;

  /// How many signals the module says a Digital packs, if it says.
  int? _count;
  List<int>? _format;
  List<int>? _range;
  AnalogFormatDto? _analogFormat;

  List<DigitalStateDto> _states = const [];
  double? _level;
  bool _heard = false;
  String? _error;
  bool _sending = false;

  /// Which arriving value is the newest: they are decoded off this thread, and
  /// an older one may finish later.
  int _arrived = 0;

  bool get _isDigital => normalizeUuid(widget.char.uuid) == _digital;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    widget.changed.removeListener(_read);
    unawaited(_values?.cancel());
    _setpoint.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final name = await _descriptor(_description);
    if (_isDigital) {
      final count = await _descriptor(_digitalCount);
      _count = count == null || count.isEmpty ? null : count.first;
    } else {
      _format = await _descriptor(_presentation);
      _range = await _descriptor(_validRange);
      if (!mounted) return;
      _analogFormat = await ref
          .read(specCodecProvider)
          .describeAnalog(presentation: _format, validRange: _range);
    }
    if (!mounted) return;
    setState(() {
      final text = utf8
          .decode(name ?? const [], allowMalformed: true)
          .replaceAll('\u0000', '')
          .trim();
      _name = text.isEmpty ? null : text;
    });
    // Not before: without the format a value would show in the wrong unit.
    widget.changed.addListener(_read);
    await _read();
    if (!mounted || !widget.char.canNotify) return;
    _values = ref
        .read(bleServiceProvider)
        .subscribeCharacteristic(
          widget.deviceId,
          widget.serviceUuid,
          widget.char.address,
        )
        .listen(
          _show,
          onError: (Object e) => _fail(e, 'Live updates stopped.'),
        );
  }

  /// Null for a descriptor that is missing or cannot be read: the signal is
  /// then drawn with less said about it.
  Future<List<int>?> _descriptor(String uuid) async {
    if (!mounted) return null;
    final ble = ref.read(bleServiceProvider);
    if (ble is! BleDescriptorReader) return null;
    try {
      return await ble.readDescriptor(
        widget.deviceId,
        widget.serviceUuid,
        widget.char.address,
        uuid,
      );
    } catch (e) {
      Log.ble.debug('descriptor $uuid not read: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> _read() async {
    if (!mounted || !widget.char.canRead) return;
    try {
      final bytes = await ref
          .read(bleServiceProvider)
          .readCharacteristic(
            widget.deviceId,
            widget.serviceUuid,
            widget.char.address,
          );
      await _show(bytes);
    } catch (e) {
      _fail(e, 'Could not read this value.');
    }
  }

  Future<void> _show(List<int> bytes) async {
    if (!mounted) return;
    final arrived = ++_arrived;
    final codec = ref.read(specCodecProvider);
    final states = _isDigital
        ? await codec.decodeDigitals(bytes, count: _count)
        : const <DigitalStateDto>[];
    final level = _isDigital
        ? null
        : await codec.decodeAnalog(bytes, presentation: _format);
    if (!mounted || arrived != _arrived) return;
    setState(() {
      _states = states;
      _level = level;
      _heard = true;
      _error = null;
    });
  }

  void _fail(Object error, String fallback) {
    if (!mounted) return;
    setState(
      () => _error = friendlyErrorText(
        error,
        context: 'I/O ${widget.char.address}',
        fallback: fallback,
      ),
    );
  }

  Future<void> _write(Future<List<int>> Function(SpecCodec) encode) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final bytes = await encode(ref.read(specCodecProvider));
      if (!mounted) return;
      await ref
          .read(bleServiceProvider)
          .writeCharacteristic(
            widget.deviceId,
            widget.serviceUuid,
            widget.char.address,
            bytes,
          );
      await _read();
    } catch (e) {
      _fail(e, 'Could not send this.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Nobody but the person who wired it knows what an output drives.
  Future<bool> _ask(String title, String action) => confirmAction(
    context,
    title: title,
    message:
        'This output may start a motor, a heater, a lock or whatever else is '
        'wired to it. Make sure that is safe.',
    confirmLabel: action,
    warning: Theme.of(context).colorScheme.error,
  );

  Future<void> _switch(int index, bool on, String name) async {
    // Off never asks.
    if (on && !await _ask('Turn on $name?', 'Turn on')) return;
    if (!mounted) return;
    final count = _count ?? _states.length;
    await _write((c) => c.encodeDigital(count: count, index: index, on: on));
  }

  Future<void> _set(String name) async {
    final format = _analogFormat;
    final value = double.tryParse(
      normalizeDecimalInput(
        _setpoint.text.trim(),
        locale: Localizations.localeOf(context),
      ),
    );
    if (format == null) return;
    if (value == null || value < format.min || value > format.max) {
      setState(
        () => _error =
            'Enter a number from ${_number(format.min)} to '
            '${_number(format.max)}.',
      );
      return;
    }
    if (!await _ask('Set $name to ${_quantity(value)}?', 'Set')) return;
    if (!mounted) return;
    await _write(
      (c) => c.encodeAnalog(value, presentation: _format, validRange: _range),
    );
  }

  String _number(double value) =>
      value.toStringAsFixed(_analogFormat?.places ?? 0);

  String _quantity(double value) {
    final unit = _analogFormat?.unit;
    return unit == null ? _number(value) : '${_number(value)} $unit';
  }

  @override
  Widget build(BuildContext context) {
    final writes = widget.char.canWrite;
    final kind = _isDigital ? 'Digital' : 'Analog';
    final name =
        _name ??
        '$kind ${writes ? 'output' : 'input'} ${widget.char.instance + 1}';
    final error = _error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (_isDigital) ..._digitals(name) else ..._analogRows(name),
          if (error != null)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }

  List<Widget> _digitals(String name) {
    final writes = widget.char.canWrite;
    final count = _count ?? _states.length;
    if (count == 0) {
      return [
        Text(
          writes
              ? 'The module does not say how many outputs this is, so they '
                    'cannot be switched safely.'
              : 'Waiting for a reading...',
        ),
      ];
    }
    return [
      if (_count == null)
        const Text(
          'The module does not say how many signals it has, so some of these '
          'may not exist.',
        ),
      for (var i = 0; i < count; i++)
        _digitalRow(i, count == 1 ? name : '$name, ${i + 1}', count == 1),
    ];
  }

  Widget _digitalRow(int index, String name, bool alone) {
    final state = index < _states.length
        ? switch (_states[index]) {
            DigitalStateDto.off => 'off',
            DigitalStateDto.on_ => 'on',
            DigitalStateDto.floating => 'not driven',
            DigitalStateDto.unknown => 'unknown',
          }
        : 'not known';
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(alone ? 'Now: $state' : '${index + 1}: $state'),
        if (widget.char.canWrite) ...[
          OutlinedButton(
            onPressed: _sending ? null : () => _switch(index, true, name),
            child: Text('On', semanticsLabel: 'Turn on $name'),
          ),
          OutlinedButton(
            onPressed: _sending ? null : () => _switch(index, false, name),
            child: Text('Off', semanticsLabel: 'Turn off $name'),
          ),
        ],
      ],
    );
  }

  List<Widget> _analogRows(String name) {
    final level = _level;
    final format = _analogFormat;
    return [
      if (widget.char.canRead || widget.char.canNotify)
        Text(
          level != null
              ? 'Now: ${_quantity(level)}'
              : _heard
              ? 'No valid reading'
              : 'Waiting for a reading...',
        ),
      if (widget.char.canWrite && format != null)
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _setpoint,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  labelText: 'New value',
                  helperText:
                      '${_number(format.min)} to ${_number(format.max)}',
                  suffixText: format.unit,
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _sending ? null : () => _set(name),
              child: const Text('Set'),
            ),
          ],
        ),
    ];
  }
}
