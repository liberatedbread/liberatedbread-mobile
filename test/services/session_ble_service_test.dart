// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The layer that carries out a Rust session's steps. The protocols and their
// crypto are tested in Rust against simulated devices; here a scripted session
// stands in, and the tests check what the layer does with its steps, and what
// becomes of a command when the link does not hold. The last group runs the
// real Rust.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/session_ble_service.dart';
import 'package:liberated_bread_mobile/src/rust/api/ble_session_api.dart'
    as rust;

import '../fakes/fake_ble_service.dart';
import '../helpers/host_rust_lib.dart';

final _service = SessionBleService.stateChannels.keys.first;
final _state = SessionBleService.stateChannels.values.first;
const _start = [0x4C, 0x42, 0x53, 0x31, 1, 0xAA];
const _stop = [0x4C, 0x42, 0x53, 0x31, 1, 0x00];

rust.BleSessionStepDto _step(
  rust.BleSessionStepKind kind, {
  String char = 'c',
  List<int> bytes = const [],
  int id = 0,
  int ms = 0,
  String message = '',
}) => rust.BleSessionStepDto(
  kind: kind,
  characteristic: char,
  bytes: Uint8List.fromList(bytes),
  id: id,
  ms: ms,
  message: message,
);

/// Subscribes, reads a greeting, then writes the last byte of each command and
/// finishes it when the device repeats that byte.
class _Script implements rust.BleSession {
  final submitted = <List<int>>[];
  final _todo = <(int, int)>[];
  final _outcomes = <rust.BleSessionOutcomeDto>[];
  final _states = <rust.BleSessionStateDto>[];
  (int, int)? _doing;
  bool _asked = false;
  bool _subscribed = false;
  bool _greeted = false;
  bool _disposed = false;
  String? failedWith;
  int timeouts = 0;

  @override
  String serviceUuid() => _service;
  @override
  bool isReady() => _greeted;

  @override
  int submit({required List<int> body}) {
    if (body.last == 0xEE) throw StateError('no such command');
    submitted.add(body);
    _todo.add((submitted.length, body.last));
    return submitted.length;
  }

  @override
  rust.BleSessionStepDto nextStep() {
    if (!_subscribed) {
      _subscribed = true;
      return _step(rust.BleSessionStepKind.subscribe, char: _state);
    }
    if (!_greeted) return _step(rust.BleSessionStepKind.read);
    if (_doing != null) {
      return _step(rust.BleSessionStepKind.wait, id: _doing!.$1, ms: 40);
    }
    if (_todo.isEmpty) return _step(rust.BleSessionStepKind.idle);
    final next = _todo.removeAt(0);
    if (next.$2 == 0xFF) {
      return _step(rust.BleSessionStepKind.failed, message: 'Wrong PIN.');
    }
    _doing = next;
    return _step(rust.BleSessionStepKind.write, bytes: [next.$2]);
  }

  @override
  void onRead({required String characteristic, required List<int> bytes}) =>
      _greeted = true;

  @override
  void onNotify({required String characteristic, required List<int> bytes}) {
    if (bytes.single != _doing?.$2) return;
    _outcomes.add(rust.BleSessionOutcomeDto(job: _doing!.$1));
    _states.add(
      rust.BleSessionStateDto(
        characteristicUuid: _state,
        value: Uint8List.fromList([0x55, bytes.single]),
      ),
    );
    _doing = null;
  }

  @override
  void onTimeout({required int id}) {
    timeouts++;
    if (_asked) {
      _outcomes.add(
        rust.BleSessionOutcomeDto(job: id, error: 'It did not answer.'),
      );
      _doing = null;
    }
    _asked = true;
  }

  @override
  void fail({required String message}) => failedWith = message;
  @override
  List<rust.BleSessionOutcomeDto> takeOutcomes() {
    final out = [..._outcomes];
    _outcomes.clear();
    return out;
  }

  @override
  List<rust.BleSessionStateDto> takeStates() {
    final out = [..._states];
    _states.clear();
    return out;
  }

  @override
  void dispose() => _disposed = true;
  @override
  bool get isDisposed => _disposed;
}

/// A radio whose device repeats what it is told, while it [answers].
class _Radio extends FakeBleService {
  final StreamController<List<int>> notify;
  final StreamController<BleConnectionState> link;
  bool answers = true;

  _Radio._(this.notify, this.link)
    : super(
        notifyStream: notify.stream,
        connectionStateStream: link.stream,
        readValues: {
          'c': const [1],
        },
      );

  factory _Radio() =>
      _Radio._(StreamController.broadcast(), StreamController.broadcast());

  List<List<int>> get sent => [for (final write in writes) write.value];

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    // A refused write ([writeError]) throws here, before any answer.
    await super.writeCharacteristic(deviceId, serviceUuid, charUuid, value);
    if (answers) notify.add(value);
  }
}

void main() {
  late _Radio radio;
  late List<_Script> sessions;
  late BleSessionConfig? config;
  late List<BleSessionStatus> statuses;
  late SessionBleService ble;

  setUp(() {
    radio = _Radio();
    sessions = [];
    statuses = [];
    config = (handler: 1, held: const {'pin': '1234'});
    ble = SessionBleService(
      radio,
      configOf: (_) async => config,
      open: (_, _) {
        final session = _Script();
        sessions.add(session);
        return session;
      },
      onStatus: (_, status) => statuses.add(status),
      stepTimeout: const Duration(milliseconds: 200),
    );
  });

  Future<void> send(List<int> body) =>
      ble.writeCharacteristic('d', _service, 'c', body);
  Matcher says(String text) => throwsA(
    isA<BleSessionException>().having((e) => e.message, 'message', text),
  );

  test('a command opens the session and ends when the device agrees', () async {
    await send(_start);
    await send(_stop);
    expect(sessions, hasLength(1));
    expect(radio.sent, [
      [0xAA],
      [0x00],
    ]);
    expect(
      [for (final s in statuses) s.phase],
      [BleSessionPhase.opening, BleSessionPhase.open],
    );
  });

  test('commands pressed while it opens keep their order', () async {
    await Future.wait([send(_start), send(_stop)]);
    expect(sessions.single.submitted, [_start, _stop]);
  });

  test('a stop reaches an open session before anything else can', () async {
    await send(_start);
    final first = send(_start);
    final stop = send(_stop);
    expect(sessions.single.submitted, [_start, _start, _stop]);
    await Future.wait([first, stop]);
  });

  test('without the owner\'s details nothing goes on the air', () async {
    config = null;
    await expectLater(send(_start), throwsA(isA<BleSessionException>()));
    expect(radio.writes, isEmpty);
    expect(sessions, isEmpty);
  });

  test('a command it has not got is refused, and the session lives', () async {
    await expectLater(
      send([0x4C, 0x42, 0x53, 0x31, 1, 0xEE]),
      throwsA(isA<BleSessionException>()),
    );
    await send(_stop);
    expect(sessions, hasLength(1));
  });

  test('silence is timed once per wait, then told in words', () async {
    await send(_stop);
    radio.answers = false;
    await expectLater(send(_start), says('It did not answer.'));
    expect(sessions.single.timeouts, 2);
  });

  test('a refusal fails the command, and the next one tries afresh', () async {
    await expectLater(
      send([0x4C, 0x42, 0x53, 0x31, 1, 0xFF]),
      says('Wrong PIN.'),
    );
    expect(statuses.last, (phase: BleSessionPhase.failed, error: 'Wrong PIN.'));
    await send(_stop);
    expect(sessions, hasLength(2));
    expect(sessions.first.isDisposed, isTrue);
  });

  test('a lost link fails what was waiting, and is not called ours', () async {
    radio.answers = false;
    final command = send(_start);
    final failed = expectLater(command, says('The device disconnected.'));
    while (radio.writes.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    radio.link.add(BleConnectionState.disconnected);
    await failed;
    expect(statuses.last.phase, BleSessionPhase.closed);
    radio.answers = true;
    await send(_stop);
    expect(sessions, hasLength(2));
  });

  test('a pairing refusal keeps its own words', () async {
    const refusal = BleSessionException('Accept the pairing request.');
    radio.writeError = refusal;
    await expectLater(send(_start), says(refusal.message));
    expect(sessions.single.failedWith, refusal.message);
  });

  test('state comes from the session, to late listeners too', () async {
    final early = <List<int>>[];
    final stream = ble.subscribeCharacteristic('d', _service, _state);
    expect(stream, isA<BleReadyNotificationStream>());
    final sub = stream.listen(early.add);
    await (stream as BleReadyNotificationStream).ready;
    expect(await ble.readCharacteristic('d', _service, _state), isEmpty);
    await send(_start);
    await pumpEventQueue();
    expect(early, [
      [0x55, 0xAA],
    ]);
    expect(await ble.subscribeCharacteristic('d', _service, _state).first, [
      0x55,
      0xAA,
    ]);
    expect(await ble.readCharacteristic('d', _service, _state), [0x55, 0xAA]);
    await sub.cancel();
  });

  test('another maker\'s device keeps its own characteristic', () async {
    config = null;
    final heard = <List<int>>[];
    final stream = ble.subscribeCharacteristic('d', _service, _state);
    final sub = stream.listen(heard.add);
    await (stream as BleReadyNotificationStream).ready;
    radio.notify.add([7]);
    await pumpEventQueue();
    expect(heard, [
      [7],
    ]);
    await ble.writeCharacteristic('d', _service, _state, [1, 2]);
    expect(radio.sent, [
      [1, 2],
    ]);
    expect(sessions, isEmpty);
    await sub.cancel();
  });

  test('changed details end the session that used the old ones', () async {
    await send(_start);
    ble.reset('d');
    await send(_stop);
    expect(sessions, hasLength(2));
  });

  test(
    'reset while the details are being read does not open with them',
    () async {
      final gate = Completer<void>();
      ble = SessionBleService(
        radio,
        configOf: (_) async {
          await gate.future;
          return config;
        },
        open: (_, _) {
          final session = _Script();
          sessions.add(session);
          return session;
        },
      );
      final starting = ble.start('d');
      await Future<void>.delayed(Duration.zero);
      ble.reset('d');
      gate.complete();
      await expectLater(starting, throwsA(isA<BleSessionException>()));
      expect(sessions, isEmpty);

      await ble.start('d');
      expect(sessions, hasLength(1));
    },
  );

  group('the real Rust', () {
    useHostRustLib();

    test('agrees on what is a body and where state is', () {
      if (skipUnlessRust()) return;
      expect({
        for (final c in rust.bleSessionStateChannels())
          c.serviceUuid: c.characteristicUuid,
      }, SessionBleService.stateChannels);
      expect(rust.bleSessionIsBody(bytes: _start), isTrue);
      expect(rust.bleSessionIsBody(bytes: const [1, 2, 3, 4, 5, 6]), isFalse);
    });

    test('an Easee charger is greeted, and its silence is told', () async {
      if (skipUnlessRust()) return;
      radio.answers = false;
      config = (handler: 1, held: const {'pin': '1234', 'serial': 'EMX00000'});
      ble = SessionBleService(
        radio,
        configOf: (_) async => config,
        onStatus: (_, status) => statuses.add(status),
      );
      final command = send([0x4C, 0x42, 0x53, 0x31, 1, 29, 1]);
      final failed = expectLater(command, throwsA(isA<BleSessionException>()));
      for (var i = 0; i < 100 && radio.writes.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(radio.writes, isNotEmpty);
      expect(radio.sent.any(SessionBleService.isBody), isFalse);
      radio.link.add(BleConnectionState.disconnected);
      await failed;
      expect(statuses.first.phase, BleSessionPhase.opening);
    });
  });
}
