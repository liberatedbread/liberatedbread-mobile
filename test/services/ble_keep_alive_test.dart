// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/services/ble_keep_alive.dart';
import 'package:liberated_bread_mobile/services/ble_write_plan_runner.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_ble_service.dart';

const _services = [
  BleDiscoveredService(
    uuid: 'ff20',
    characteristics: [
      BleDiscoveredCharacteristic(
        uuid: 'ff21',
        canRead: false,
        canWrite: true,
        canNotify: false,
      ),
    ],
  ),
];

BleKeepAliveDto _keepAlive(List<int> frames, {String char = 'ff21'}) =>
    BleKeepAliveDto(
      serviceUuid: '0000ff20-0000-1000-8000-00805f9b34fb',
      characteristicUuid: '0000$char-0000-1000-8000-00805f9b34fb',
      everyMs: 1000,
      writes: [
        for (final frame in frames) Uint8List.fromList([frame]),
      ],
    );

/// A link that fails its first [failures] writes.
class _Flaky extends FakeBleService {
  int failures;
  _Flaky(this.failures);

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    if (failures-- > 0) throw StateError('busy');
    await super.writeCharacteristic(deviceId, serviceUuid, charUuid, value);
  }
}

void main() {
  /// Runs [timers] for [seconds] and answers what was written.
  List<int> sent(
    FakeAsync time,
    FakeBleService ble,
    List<BleKeepAliveDto> timers, {
    int seconds = 4,
  }) {
    final running = startKeepAlives(
      ble: ble,
      deviceId: 'd',
      timers: timers,
      services: _services,
    );
    time.elapse(Duration(seconds: seconds, milliseconds: 1));
    for (final timer in running) {
      timer.cancel();
    }
    time.elapse(const Duration(seconds: 10));
    return [for (final w in ble.writes) w.value.single];
  }

  test('frames go round in order, and stop when cancelled', () {
    fakeAsync((time) {
      expect(
        sent(time, FakeBleService(), [
          _keepAlive([1, 2, 0]),
        ]),
        [1, 2, 0, 1],
      );
    });
  });

  test('a characteristic this device lacks is left alone', () {
    fakeAsync((time) {
      expect(
        sent(time, FakeBleService(), [
          _keepAlive([1], char: 'ff29'),
        ]),
        isEmpty,
      );
    });
  });

  test('a failed write is tried again, with the same frame', () {
    fakeAsync((time) {
      expect(
        sent(time, _Flaky(2), [
          _keepAlive([1, 2]),
        ]),
        [1, 2],
      );
    });
  });

  test('a stalled write is not joined by another', () {
    fakeAsync((time) {
      final gate = Completer<void>();
      final ble = FakeBleService(writeGate: gate.future);
      final running = startKeepAlives(
        ble: ble,
        deviceId: 'd',
        timers: [
          _keepAlive([1]),
        ],
        services: _services,
      );
      time.elapse(const Duration(seconds: 5));
      gate.complete();
      time.flushMicrotasks();
      expect(ble.writes, hasLength(1));
      running.single.cancel();
    });
  });

  test('nothing is dropped into the middle of a picture', () {
    fakeAsync((time) {
      final ble = FakeBleService();
      final running = startKeepAlives(
        ble: ble,
        deviceId: 'd',
        timers: [
          _keepAlive([1]),
        ],
        services: _services,
      );
      unawaited(
        runImageWritePlan(
          ble,
          'd',
          ImageWritePlanDto(
            serviceUuid: 'ff20',
            interWriteDelayMs: 3000,
            nextFrameIndex: 0,
            replyWaits: const [],
            writes: [
              for (final b in [7, 8])
                ImageWriteDto(
                  characteristicUuid: 'ff21',
                  bytes: Uint8List.fromList([b]),
                ),
            ],
          ),
        ),
      );
      time.elapse(const Duration(milliseconds: 4500));
      expect([for (final w in ble.writes) w.value.single], [7, 8, 1]);
      running.single.cancel();
    });
  });
}
