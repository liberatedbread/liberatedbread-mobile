// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A conversation with a device over a Bluetooth Classic serial stream, as its
// spec describes it. Rust says what to send and what came back
// (rust/src/protocol/rfcomm.rs); this holds the link and the timing.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/decoded_number.dart';
import '../core/error_text.dart';
import '../core/log.dart';
import '../core/value_format.dart';
import '../src/rust/api/classic_api.dart';
import '../src/rust/api/device_api.dart';
import 'byte_link.dart';
import 'classic_link_service.dart';
import 'traffic_log.dart';

class ClassicDeviceException implements UserFacingException {
  @override
  final String message;

  const ClassicDeviceException(this.message);

  @override
  String toString() => message;
}

/// A reading and its unit, as a person should read them.
String readingText(DecodedValueDto value, {String? unit}) {
  final text = labelledTextOf(value);
  final units = unitOf(value, entityUnit: unit);
  return units == null ? text : '$text $units';
}

const _clockFields = {'year', 'month', 'day', 'hour', 'minute', 'second'};

/// Whether [command] sets a clock by the calendar, and by nothing the user
/// would have to say.
bool _isClock(ClassicCommandDto command) {
  if (command.command.advanced || !command.command.isEncodable) return false;
  final asked = {
    for (final p in command.command.parameters)
      if (p.userSettable) p.name,
  };
  return _clockFields.containsAll(asked) &&
      asked.containsAll(_clockFields.difference(const {'second'}));
}

enum ClassicState { idle, connecting, connected }

/// The one command waiting for its answer.
class _Pending {
  final ClassicCommandDto command;
  final answer = Completer<ClassicFrameDto>();

  _Pending(this.command);
}

class ClassicDeviceClient extends ChangeNotifier {
  /// How long a silence ends a reply of no stated length.
  static const quiet = Duration(milliseconds: 600);

  final ClassicLinkService _links;
  final String address;
  final String _specYaml;
  final String _name;

  /// Fresh for each connection, so half a frame from the last is not taken
  /// for the start of the next.
  ClassicSession _session;
  final ClassicPlanDto plan;

  /// Readings by the frame they came in, then by field.
  final Map<String, Map<String, DecodedValueDto>> readings = {};
  final TrafficLog log = TrafficLog();

  ClassicState _state = ClassicState.idle;
  String? _error;
  ByteLink? _link;
  StreamSubscription<Uint8List>? _input;
  Timer? _quietTimer;
  _Pending? _pending;
  Future<void> _queue = Future.value();

  /// Ends when the device has had its breath since the last write.
  Future<void> _breath = Future.value();
  bool _disposed = false;

  /// Which attempt at a connection this is: one given up on must not finish.
  int _attempt = 0;

  ClassicDeviceClient._(
    this._links,
    this.address,
    this._specYaml,
    this._name,
    this._session,
  ) : plan = _session.plan();

  /// Throws when this build cannot drive the device its spec describes.
  factory ClassicDeviceClient({
    required ClassicLinkService links,
    required String address,
    required String name,
    required String specYaml,
  }) => ClassicDeviceClient._(
    links,
    address,
    specYaml,
    name,
    ClassicSession(specYaml: specYaml, deviceName: name),
  );

  ClassicState get state => _state;

  /// Why the link is not up, when something ended it.
  String? get error => _error;

  DecodedValueDto? reading(ClassicEntityDto entity) =>
      readings[entity.frame]?[entity.field];

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Open the link and introduce ourselves. A failure is left in [error].
  Future<void> connect() async {
    if (_state != ClassicState.idle || _disposed) return;
    final attempt = ++_attempt;
    _state = ClassicState.connecting;
    _error = null;
    readings.clear();
    _changed();
    try {
      final link = await _links.connect(address, [
        for (final e in plan.endpoints)
          ClassicEndpoint(
            serviceUuid: e.serviceUuid,
            channel: e.channel,
            secure: e.secure,
          ),
      ], timeout: Duration(milliseconds: plan.connectTimeoutMs));
      if (attempt != _attempt) {
        await link.close();
        return;
      }
      _session = ClassicSession(specYaml: _specYaml, deviceName: _name);
      _link = link;
      _input = link.input.listen(
        _received,
        onError: (Object e) => _drop(link, e),
        onDone: () => _drop(link, null),
      );
      for (final step in plan.handshake) {
        await _enqueue(
          () => _exchange(
            _command(step.command),
            const {},
            wait: step.expectResponse,
          ),
        );
        await Future<void>.delayed(Duration(milliseconds: step.delayMs));
      }
      if (attempt != _attempt) return;
      await _setClockOnConnect(attempt);
      if (attempt != _attempt) return;
      _state = ClassicState.connected;
      _changed();
    } on Object catch (e) {
      final text = friendlyErrorText(
        e,
        context: 'Classic connect $address',
        fallback: 'Could not connect to the device.',
      );
      // Ended already, by the device or by the user, who know why.
      if (attempt != _attempt) return;
      await _end(text);
    }
  }

  /// A device that rings alarms by its own clock has that clock set on
  /// every connection, as its spec asks: one whose battery ran flat or that
  /// drifted rings at the wrong time until then. Nothing else is.
  Future<void> _setClockOnConnect(int attempt) async {
    if (plan.alarmSlots == 0 || clock == null) return;
    try {
      await setClock();
    } on Object catch (e) {
      // The link is still good for everything else, and the clock tile can
      // try again.
      if (attempt == _attempt) {
        Log.ble.info('could not set the clock', error: e);
      }
    }
  }

  Future<void> disconnect() => _end(null);

  void _drop(ByteLink link, Object? cause) {
    if (_link != link) return;
    Log.ble.info('Classic link to $address ended', error: cause);
    unawaited(_end('The device ended the connection.'));
  }

  Future<void> _end(String? error) async {
    _attempt++;
    final link = _link;
    _link = null;
    _state = ClassicState.idle;
    _error = error;
    _quietTimer?.cancel();
    final pending = _pending;
    _pending = null;
    pending?.answer.completeError(
      ClassicDeviceException(error ?? 'The connection was closed.'),
    );
    unawaited(_input?.cancel());
    _input = null;
    _changed();
    try {
      await link?.close();
    } on Object catch (e) {
      Log.ble.debug('closing the Classic link failed', error: e);
    }
  }

  /// Ask for everything the device's entities show. One it does not answer
  /// costs that reading alone.
  Future<void> refresh() async {
    final asks = {for (final e in plan.entities) ?e.stateCommand};
    for (final name in asks) {
      if (_link == null) return;
      try {
        await send(name);
      } on Object catch (e) {
        Log.ble.info('no answer to $name', error: e);
      }
    }
  }

  ClassicCommandDto _command(String name) =>
      plan.commands.firstWhere((c) => c.command.name == name);

  /// Send [name], after whatever is already being sent. Returns what the
  /// device answered, in words, when it is known to answer.
  Future<String?> send(
    String name, [
    Map<String, double> params = const {},
  ]) => _enqueue(() async {
    final command = _command(name);
    final values = {...params};
    for (final back in command.readBack) {
      // Asked now, not taken from an old reading: this goes back to the
      // device as its own setting.
      final frame = await _exchange(
        _command(back.command),
        const {},
        wait: true,
      );
      final value = frame == null
          ? null
          : _session
                .decode(name: back.command, bytes: frame.bytes)
                .where((v) => v.name == back.field)
                .firstOrNull
                ?.rawNumber;
      if (value == null) {
        throw ClassicDeviceException(
          'The device did not say what its ${humanizeName(back.parameter)} is now, and '
          'this would change it. Nothing was sent.',
        );
      }
      values[back.parameter] = value;
    }
    final answer = await _exchange(command, values, wait: true);
    return answer == null ? null : describe(name, answer);
  });

  /// What sets the device's clock, if it has one.
  late final ClassicCommandDto? clock = plan.commands
      .where(_isClock)
      .firstOrNull;

  /// Set the clock to the time here, after whatever the spec sends first.
  Future<void> setClock() async {
    for (final first in plan.clockFirst) {
      await send(first);
    }
    final command = clock!.command;
    final now = DateTime.now();
    final values = {
      'year': now.year,
      'month': now.month,
      'day': now.day,
      'hour': now.hour,
      'minute': now.minute,
      'second': now.second,
    };
    await send(command.name, {
      for (final p in command.parameters)
        if (p.userSettable)
          // The parameter holds the raw number, and the year is commonly
          // counted from an epoch of the spec's own.
          p.name: (values[p.name]! - (p.valueOffset ?? 0)) / (p.scale ?? 1),
    });
  }

  /// Have the device keep exactly [alarms]. Its clock is set first, being
  /// what they ring by.
  Future<void> setAlarms(List<ClassicAlarmDto> alarms) async {
    final writes = _session.alarmWrites(alarms: alarms);
    if (clock != null) await setClock();
    for (final write in writes) {
      await send(write.command, write.values);
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() run) {
    final result = _queue.then((_) => run());
    _queue = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<ClassicFrameDto?> _exchange(
    ClassicCommandDto command,
    Map<String, double> params, {
    required bool wait,
  }) async {
    final link = _link;
    if (link == null) {
      throw const ClassicDeviceException('The device is not connected.');
    }
    final name = command.command.name;
    final bytes = _session.encode(command: name, params: params);
    await _breath;
    if (_link != link) {
      throw const ClassicDeviceException('The device is not connected.');
    }
    final answers = switch (command.reply) {
      ClassicReplyKind.frame || ClassicReplyKind.text => wait,
      ClassicReplyKind.silent || ClassicReplyKind.unknown => false,
    };
    final pending = answers ? _Pending(command) : null;
    // A write that fails leaves nobody waiting on this.
    pending?.answer.future.ignore();
    _pending = pending;
    try {
      log.add(TrafficDirection.sent, bytes);
      _changed();
      try {
        await link.write(bytes);
      } on Object {
        // Part of it may have gone out, and the device would take the next
        // command for the rest of this one.
        if (_link == link) {
          await _end('The device stopped taking commands. Connect again.');
        }
        rethrow;
      }
      if (plan.writeDelayMs > 0) {
        _breath = Future.delayed(Duration(milliseconds: plan.writeDelayMs));
      }
      return await pending?.answer.future.timeout(
        Duration(milliseconds: command.timeoutMs),
      );
    } on TimeoutException {
      throw const ClassicDeviceException(
        'The device did not answer. If it has gone to sleep, wake it and '
        'try again.',
      );
    } finally {
      if (_pending == pending) _pending = null;
    }
  }

  void _received(Uint8List bytes) {
    log.add(TrafficDirection.received, bytes);
    _quietTimer?.cancel();
    _quietTimer = Timer(quiet, () => _take(_session.idle()));
    _take(_session.receive(bytes: bytes));
    _changed();
  }

  void _take(List<ClassicFrameDto> frames) {
    for (final frame in frames) {
      final pending = _pending;
      final asked = pending?.command.command.name;
      final answers =
          pending != null &&
          (frame.names.contains(asked) ||
              (frame.text && pending.command.reply == ClassicReplyKind.text));
      // Two kinds of frame can share a prefix. The one asked for is it; with
      // neither asked for, there is no telling.
      final name = answers
          ? asked
          : frame.names.length == 1
          ? frame.names.single
          : null;
      if (name == null) continue;
      final values = _session.decode(name: name, bytes: frame.bytes);
      if (values.isNotEmpty) {
        readings[name] = {for (final v in values) v.name: v};
      }
      if (answers) {
        _pending = null;
        pending.answer.complete(frame);
      }
    }
    if (frames.isNotEmpty) _changed();
  }

  /// [frame] in words: its readings, its text, or its bytes.
  String describe(String name, ClassicFrameDto frame) {
    if (frame.text) {
      return const LineSplitter()
          .convert(utf8.decode(frame.bytes, allowMalformed: true))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .join('\n');
    }
    final values = _session.decode(name: name, bytes: frame.bytes);
    return values.isEmpty
        ? 'Answered'
        : values
              .map((v) => '${humanizeName(v.name)}: ${readingText(v)}')
              .join(', ');
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(disconnect());
    log.dispose();
    super.dispose();
  }
}
