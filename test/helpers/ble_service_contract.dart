// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What every BleService does, whichever is behind it.
//
// Demo mode's simulated service used to be tested on its own terms only, and
// it had drifted from the real one: it went on scanning after stopScan, let
// anything be read without a connection, and made up a value for whatever it
// was asked that it did not have. A screen that worked in the demo could fail
// on a device, and a fault the demo should have shown was hidden by it. So the
// two are held to one set of tests: this one.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';

/// A [BleService] and what is in range of it.
abstract interface class BleRig {
  BleService get service;

  /// Have the bulb send its status to whoever subscribed, if it does not do
  /// so of its own accord.
  void notifyStatus();

  Future<void> tearDown();
}

/// The example bulb, in range of every rig: a command to write, a status to
/// read and be told of, and a battery level.
const contractBulb = 'AA:BB:CC:DD:EE:01';

/// A device no rig can reach.
const contractAbsent = 'AA:BB:CC:DD:EE:99';

const _control = '0000fff0-0000-1000-8000-00805f9b34fb';
const _command = '0000fff1-0000-1000-8000-00805f9b34fb';
const _status = '0000fff2-0000-1000-8000-00805f9b34fb';
const _battery = '0000180f-0000-1000-8000-00805f9b34fb';
const _level = '00002a19-0000-1000-8000-00805f9b34fb';
const _none = '00009999-0000-1000-8000-00805f9b34fb';

/// Long enough for either service to get round to it, however loaded the
/// machine; nothing here waits this long unless it is broken.
const _soon = Duration(seconds: 5);

/// The tests of the contract, over the rig [start] makes afresh for each.
/// [skip] is asked as each test starts, for a rig that needs something the
/// machine may not have; it gives the reason, or null.
void bleServiceContract(
  String name,
  Future<BleRig> Function() start, {
  String? Function()? skip,
}) {
  group('$name, as every BleService', () {
    late BleRig rig;
    late BleService ble;

    void check(String what, Future<void> Function() body) {
      test(what, () async {
        final why = skip?.call();
        if (why != null) {
          markTestSkipped(why);
          return;
        }
        rig = await start();
        ble = rig.service;
        try {
          await body();
        } finally {
          await rig.tearDown();
        }
      });
    }

    /// Start a scan and wait until it has heard the bulb.
    Future<({Future<void> ended, StreamSubscription<IoTDevice> listening})>
    scanUntilHeard(Duration? timeout) async {
      final heard = Completer<void>();
      final ended = Completer<void>();
      // For the test that asked to cancel, or to let end by itself.
      // ignore: cancel_subscriptions
      final listening = ble
          .scan(timeout: timeout)
          .listen(
            (device) {
              if (device.id == contractBulb && !heard.isCompleted) {
                heard.complete();
              }
            },
            onError: ended.completeError,
            onDone: () {
              if (!ended.isCompleted) ended.complete();
            },
          );
      await heard.future.timeout(_soon);
      return (ended: ended.future, listening: listening);
    }

    group('a scan', () {
      check('with no end of its own ends when it is stopped', () async {
        final scan = await scanUntilHeard(null);
        await ble.stopScan();
        await scan.ended.timeout(_soon);
      });

      check('with an end of its own can be stopped before it', () async {
        final scan = await scanUntilHeard(const Duration(minutes: 5));
        await ble.stopScan();
        await scan.ended.timeout(_soon);
      });

      check('can follow one that was stopped', () async {
        final first = await scanUntilHeard(null);
        await ble.stopScan();
        await first.ended.timeout(_soon);

        final second = await scanUntilHeard(null);
        await second.listening.cancel();
      });
    });

    group('a connection', () {
      check('to a device that is not there fails', () async {
        await expectLater(
          ble.connect(contractAbsent).timeout(_soon),
          throwsA(isNot(isA<TimeoutException>())),
        );
      });

      check('is told of as it stands, and then as it changes', () async {
        final states = <BleConnectionState>[];
        final watching = ble.connectionState(contractBulb).listen(states.add);
        await pumpEventQueue();
        expect(states, [BleConnectionState.disconnected]);

        await ble.connect(contractBulb);
        await pumpEventQueue();
        expect(states.last, BleConnectionState.connected);
        expect(
          await ble.connectionState(contractBulb).first,
          BleConnectionState.connected,
          reason: 'whoever asks later is told how it stands now',
        );

        await ble.disconnect(contractBulb);
        await pumpEventQueue();
        expect(states.last, BleConnectionState.disconnected);
        await watching.cancel();
      });

      check('lasts until everyone who asked for it is done', () async {
        await ble.connect(contractBulb);
        await ble.connect(contractBulb);

        await ble.disconnect(contractBulb);
        await ble.readCharacteristic(contractBulb, _battery, _level);

        await ble.disconnect(contractBulb);
        await expectLater(
          ble.readCharacteristic(contractBulb, _battery, _level),
          throwsA(isA<BleLinkDroppedException>()),
        );
      });

      check('can be called off while it is being made', () async {
        final service = ble;
        if (service is! BleConnectCanceller) return;
        final connecting = expectLater(
          service.connect(contractBulb),
          throwsA(anything),
        );
        await service.cancelConnect(contractBulb);
        await connecting.timeout(_soon);
        expect(
          await service.connectionState(contractBulb).first,
          BleConnectionState.disconnected,
        );
      });

      check('that two are waiting for is not called off by one', () async {
        final service = ble;
        if (service is! BleConnectCanceller) return;
        final both = Future.wait([
          service.connect(contractBulb),
          service.connect(contractBulb),
        ]);
        await service.cancelConnect(contractBulb);
        await both.timeout(_soon);
      });

      check('that somebody has is not ended by calling off another', () async {
        final service = ble;
        if (service is! BleConnectCanceller) return;
        await service.connect(contractBulb);
        final another = service.connect(contractBulb);
        await service.cancelConnect(contractBulb);
        await another.timeout(_soon);
        await service.readCharacteristic(contractBulb, _battery, _level);
      });
    });

    /// Everything a device answers only over a connection.
    Future<void> expectNothingAnswers() async {
      final dropped = throwsA(isA<BleLinkDroppedException>());
      await expectLater(ble.discoverServices(contractBulb), dropped);
      await expectLater(
        ble.readCharacteristic(contractBulb, _battery, _level),
        dropped,
      );
      await expectLater(
        ble.writeCharacteristic(contractBulb, _control, _command, [1, 0]),
        dropped,
      );
      await expectLater(ble.readRssi(contractBulb), throwsA(anything));
      final told = ble.subscribeCharacteristic(contractBulb, _control, _status);
      await expectLater(
        told.timeout(_soon),
        emitsInOrder([emitsError(isNot(isA<TimeoutException>())), emitsDone]),
      );
      expect(await ble.mtu(contractBulb), 23, reason: 'none was negotiated');
    }

    group('a device', () {
      check('answers nothing before it is connected', expectNothingAnswers);

      check('answers nothing after it is disconnected', () async {
        await ble.connect(contractBulb);
        await ble.discoverServices(contractBulb);
        await ble.disconnect(contractBulb);
        await pumpEventQueue();
        await expectNothingAnswers();
      });

      check('shows its services, spelled out in full', () async {
        await ble.connect(contractBulb);
        final services = await ble.discoverServices(contractBulb);
        expect(services.map((s) => s.uuid), containsAll([_control, _battery]));
        final control = services.firstWhere((s) => s.uuid == _control);
        final command = control.characteristics.firstWhere(
          (c) => c.uuid == _command,
        );
        final status = control.characteristics.firstWhere(
          (c) => c.uuid == _status,
        );
        expect((command.canWrite, command.canRead), (true, false));
        expect((status.canRead, status.canNotify), (true, true));
      });

      check('is asked by either spelling of a UUID', () async {
        await ble.connect(contractBulb);
        final level = await ble.readCharacteristic(
          contractBulb,
          _battery,
          _level,
        );
        expect(level, hasLength(1));
        expect(await ble.readCharacteristic(contractBulb, '180F', '2A19'), [
          ...level,
        ]);
      });

      check('has no value for what it does not have', () async {
        await ble.connect(contractBulb);
        final missing = throwsA(isA<StateError>());
        await expectLater(
          ble.readCharacteristic(contractBulb, _control, _none),
          missing,
        );
        await expectLater(
          ble.readCharacteristic(contractBulb, _none, _level),
          missing,
          reason: 'the right characteristic of the wrong service',
        );
        await expectLater(
          ble.writeCharacteristic(contractBulb, _control, _none, [1]),
          missing,
        );
        await expectLater(
          ble
              .subscribeCharacteristic(contractBulb, _control, _none)
              .timeout(_soon),
          emitsInOrder([emitsError(isA<StateError>()), emitsDone]),
        );
      });

      check('refuses what a characteristic is not for', () async {
        await ble.connect(contractBulb);
        final refused = throwsA(
          isNot(anyOf(isA<TimeoutException>(), isA<BleLinkDroppedException>())),
        );
        await expectLater(
          ble.readCharacteristic(contractBulb, _control, _command),
          refused,
        );
        await expectLater(
          ble.writeCharacteristic(contractBulb, _control, _status, [1]),
          refused,
        );
        await expectLater(
          ble
              .subscribeCharacteristic(contractBulb, _control, _command)
              .timeout(_soon),
          emitsInOrder([emitsError(isNot(isA<TimeoutException>())), emitsDone]),
        );
      });

      check('gives a signal strength and a packet size once '
          'connected', () async {
        await ble.connect(contractBulb);
        expect(await ble.readRssi(contractBulb), inInclusiveRange(-110, -1));
        expect(await ble.mtu(contractBulb), greaterThan(23));
      });
    });

    group('a subscription', () {
      check('says when it is set up, and then what the device sends', () async {
        await ble.connect(contractBulb);
        final told = ble.subscribeCharacteristic(
          contractBulb,
          _control,
          _status,
        );
        expect(told, isA<BleReadyNotificationStream>());
        final first = Completer<List<int>>();
        final listening = told.listen((value) {
          if (!first.isCompleted) first.complete(value);
        });
        await (told as BleReadyNotificationStream).ready.timeout(_soon);
        rig.notifyStatus();
        expect(await first.future.timeout(_soon), hasLength(5));
        await listening.cancel();
      });

      check('is shared: everyone is given the very same bytes', () async {
        await ble.connect(contractBulb);
        final gotA = <List<int>>[];
        final gotB = <List<int>>[];
        final both = Completer<void>();
        void take(List<List<int>> into, List<int> value) {
          into.add(value);
          if (gotA.isNotEmpty && gotB.isNotEmpty && !both.isCompleted) {
            both.complete();
          }
        }

        final a = ble.subscribeCharacteristic(contractBulb, _control, _status);
        final b = ble.subscribeCharacteristic(contractBulb, 'FFF0', 'FFF2');
        final listening = [
          a.listen((value) => take(gotA, value)),
          b.listen((value) => take(gotB, value)),
        ];
        for (final stream in [a, b]) {
          await (stream as BleReadyNotificationStream).ready.timeout(_soon);
        }
        rig.notifyStatus();
        await both.future.timeout(_soon);
        // By identity: the stream codec puts a value that several tiles were
        // given into its buffer once, and knows it by that.
        expect(gotB.first, same(gotA.first));
        for (final one in listening) {
          await one.cancel();
        }
      });

      check('is remembered for whoever comes late, until the '
          'connection ends', () async {
        List<List<int>> recent() =>
            ble.recentNotifications(contractBulb, _control, _status);
        await ble.connect(contractBulb);
        expect(recent(), isEmpty);
        final got = Completer<List<int>>();
        final told = ble.subscribeCharacteristic(
          contractBulb,
          _control,
          _status,
        );
        final listening = told.listen((value) {
          if (!got.isCompleted) got.complete(value);
        });
        await (told as BleReadyNotificationStream).ready.timeout(_soon);
        rig.notifyStatus();
        final value = await got.future.timeout(_soon);
        await pumpEventQueue();
        expect(recent(), contains(equals(value)));
        expect(
          ble.recentNotifications(contractBulb, _battery, _level),
          isEmpty,
          reason: 'of what was subscribed to only',
        );

        await listening.cancel();
        await ble.disconnect(contractBulb);
        await pumpEventQueue();
        expect(recent(), isEmpty);
      });

      check('goes quiet with the connection', () async {
        await ble.connect(contractBulb);
        var heard = 0;
        final first = Completer<void>();
        final told = ble.subscribeCharacteristic(
          contractBulb,
          _control,
          _status,
        );
        var ended = false;
        final listening = told.listen((_) {
          heard++;
          if (!first.isCompleted) first.complete();
        }, onDone: () => ended = true);
        await (told as BleReadyNotificationStream).ready.timeout(_soon);
        rig.notifyStatus();
        await first.future.timeout(_soon);

        await ble.disconnect(contractBulb);
        await pumpEventQueue();
        final before = heard;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(heard, before);
        expect(ended, isFalse, reason: 'it goes quiet; nothing ends it');
        await listening.cancel();
      });
    });
  });
}
