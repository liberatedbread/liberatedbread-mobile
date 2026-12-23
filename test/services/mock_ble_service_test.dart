// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/mock_ble_service.dart';

/// How long a scan here pretends to listen on after its last device.
const _window = Duration(milliseconds: 30);

void main() {
  late MockBleService service;

  setUp(() {
    service = MockBleService(pace: 0.01);
  });
  tearDown(() => service.dispose());

  group('permissions', () {
    test('requestPermissions always returns true', () async {
      expect(await service.requestPermissions(), isTrue);
    });
  });

  group('scan', () {
    test('emits exactly 4 mock devices', () async {
      final devices = await service.scan(timeout: _window).toList();
      expect(devices.length, 4);
    });

    test('emits devices with expected names', () async {
      final devices = await service.scan(timeout: _window).toList();
      final names = devices.map((d) => d.name).toList();
      expect(names, contains('ACME_Living_Room'));
      expect(names, contains('ACME_Bedroom'));
      // A device backed by a different vendored spec, so demo mode exercises
      // more than one shape of catalogue entry.
      expect(names, contains('Airthings Wave Plus'));
    });

    test('emitted devices are connectable', () async {
      final devices = await service.scan(timeout: _window).toList();
      expect(devices.every((d) => d.isConnectable), isTrue);
    });

    // Demo mode has to produce every rung of the scan-time confidence ladder,
    // otherwise the ranked device list can only ever be seen against real
    // hardware.
    test('mock advertisements cover every identification signal', () async {
      final devices = await service.scan(timeout: _window).toList();
      final byId = {for (final d in devices) d.id: d};

      expect(
        byId['AA:BB:CC:DD:EE:01']!.serviceUuids,
        contains('0000fff0-0000-1000-8000-00805f9b34fb'),
        reason: 'one device must advertise a service UUID',
      );
      expect(
        byId['AA:BB:CC:DD:EE:02']!.serviceUuids,
        isEmpty,
        reason: 'one device must be recognisable by name alone',
      );
      expect(
        byId['AA:BB:CC:DD:EE:03']!.companyIds,
        contains(820),
        reason: 'one device must be recognisable by company ID alone',
      );

      // C4:7C:8D is subdivided among fifteen companies and the trailing 6 is
      // what picks out HHCC Plant Technology's 28-bit block — the Mi Flora's
      // OEM. An address elsewhere in the octet resolves to someone unrelated,
      // which titled the demo row with one company and badged it with another.
      final anonymous = byId['C4:7C:8D:61:22:04']!;
      expect(anonymous.name, isEmpty);
      expect(anonymous.serviceUuids, isEmpty);
      expect(anonymous.companyIds, isEmpty);
      expect(
        anonymous.macAddress,
        'C4:7C:8D:61:22:04',
        reason: 'one device must be identifiable only by its OUI',
      );
    });
  });

  group('dispose', () {
    test('closes connection-state streams so they do not leak', () async {
      var done = false;
      // Listening to a connection stream lazily creates its controller.
      final subscription = service
          .connectionState('AA:BB:CC:DD:EE:01')
          .listen((_) {}, onDone: () => done = true);
      await service.connect('AA:BB:CC:DD:EE:01');
      await Future<void>.delayed(Duration.zero);

      await service.dispose();
      await Future<void>.delayed(Duration.zero);

      // A closed broadcast controller completes its listeners with onDone.
      expect(done, isTrue);
      await subscription.cancel();
    });

    test('is safe to call twice', () async {
      service.connectionState('AA:BB:CC:DD:EE:01').listen((_) {});
      await service.connect('AA:BB:CC:DD:EE:01');
      await service.dispose();
      // Second call must not throw even though controllers are already closed.
      await service.dispose();
    });

    // Fake time, not real. The mock notify is a `Timer.periodic(2s)`, so the
    // two waits this needs — one period to see the machinery live, another
    // after dispose to see that it stayed quiet — used to be 2.1 s and 2.5 s
    // of WALL CLOCK: 4.6 seconds of a unit suite spent asleep, and a second
    // wait that is only as convincing as the margin someone guessed. Elapsing
    // a fake clock proves the same two things exactly, in microseconds, and
    // the "no further emissions" half becomes a real statement about the
    // timer rather than about how long the test was willing to wait.
    //
    // The service is made at its real pace, inside the fake zone, so the fake
    // clock owns every timer it starts.
    test('stops an active notify subscription from emitting', () {
      fakeAsync((async) {
        final service = MockBleService();
        var connected = false;
        unawaited(
          service.connect('AA:BB:CC:DD:EE:01').then((_) => connected = true),
        );
        // The mock connect is a 500 ms pretend latency.
        async.elapse(const Duration(seconds: 1));
        expect(connected, isTrue, reason: 'the notify timer checks _connected');

        final emitted = <List<int>>[];
        var done = false;
        final subscription = service
            .subscribeCharacteristic(
              'AA:BB:CC:DD:EE:01',
              '0000180f-0000-1000-8000-00805f9b34fb',
              '00002a19-0000-1000-8000-00805f9b34fb',
            )
            .listen(emitted.add, onDone: () => done = true);

        // One period (plus the read's own 50 ms) so the machinery is live.
        async.elapse(const Duration(milliseconds: 2100));
        expect(emitted, isNotEmpty);

        unawaited(service.dispose());
        async.flushMicrotasks();
        expect(done, isTrue);

        // No further emissions after dispose, across another timer period.
        final countAtDispose = emitted.length;
        async.elapse(const Duration(milliseconds: 2500));
        expect(emitted.length, countAtDispose);
        // And nothing is left ticking: a periodic timer that survived dispose
        // is the leak this test is about, and it is invisible to the count
        // above once its controller is closed.
        expect(
          async.periodicTimerCount,
          0,
          reason: 'the notify Timer.periodic outlived dispose()',
        );

        unawaited(subscription.cancel());
        async.flushMicrotasks();
      });
    });
  });

  // What the bulb does where the Rust core is not there to simulate it: in a
  // plain unit test, or an app that shipped without its library. What every
  // service does, connected or not, is in ble_service_contract_test.dart.
  group('without the Rust core', () {
    const device = 'AA:BB:CC:DD:EE:01';
    const control = '0000fff0-0000-1000-8000-00805f9b34fb';
    const command = '0000fff1-0000-1000-8000-00805f9b34fb';
    const status = '0000fff2-0000-1000-8000-00805f9b34fb';

    setUp(() => expect(MockBleService.rustAvailable, isFalse));

    Future<List<int>> statusOf(String id) =>
        service.readCharacteristic(id, control, status);

    test('the bulb has its usual values', () async {
      await service.connect(device);
      expect(
        await service.readCharacteristic(
          device,
          '0000180f-0000-1000-8000-00805f9b34fb',
          '00002a19-0000-1000-8000-00805f9b34fb',
        ),
        [85],
      );
      expect(await statusOf(device), [1, 80, 255, 180, 50]);
    });

    test('its status follows its commands', () async {
      // Demo mode's Off used to be undone by the next status poll, which
      // kept serving the on/80/amber defaults.
      await service.connect(device);
      Future<void> send(List<int> value) =>
          service.writeCharacteristic(device, control, command, value);

      await send([0, 0]);
      expect(await statusOf(device), [
        1,
        80,
        255,
        180,
        50,
      ], reason: 'an unknown opcode changes nothing');

      await send([1, 0]);
      expect(await statusOf(device), [0, 80, 255, 180, 50]);

      await send([2, 30]);
      await send([3, 1, 2, 3]);
      await send([1, 1]);
      expect(await statusOf(device), [1, 30, 1, 2, 3]);
    });

    test(
      'a later scan does not undo what demo mode was told (R-018)',
      () async {
        // The scan screen starts scans routinely — the burst downshift, resume,
        // coming back from a device screen — and each one used to wipe the
        // simulator. A demo user turned a light on, went back, and found it
        // off, which reads as the app failing to send rather than as the
        // simulator being reset underneath them.
        await service.scan(timeout: _window).toList();
        await service.connect(device);
        await service.writeCharacteristic(device, control, command, [1, 0]);

        await service.scan(timeout: _window).toList();

        expect((await statusOf(device)).first, 0);
      },
    );

    test('one bulb is not told what another was', () async {
      const other = 'AA:BB:CC:DD:EE:02';
      await service.connect(device);
      await service.connect(other);
      await service.writeCharacteristic(device, control, command, [1, 0]);
      expect((await statusOf(device)).first, 0);
      expect((await statusOf(other)).first, 1);
    });
  });
}
