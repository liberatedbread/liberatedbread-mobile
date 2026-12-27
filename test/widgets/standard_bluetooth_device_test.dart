// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Devices with no spec, only the services the Bluetooth SIG defines, from the
// real catalogue and the real Rust core to the screen.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/widgets/device_control_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../helpers/host_rust_lib.dart';

String _uuid(String short) => '0000$short-0000-1000-8000-00805f9b34fb';

BleDiscoveredService _service(
  String service,
  List<String> characteristics, {
  bool write = false,
}) => BleDiscoveredService(
  uuid: _uuid(service),
  characteristics: [
    for (final c in characteristics)
      BleDiscoveredCharacteristic(
        uuid: _uuid(c),
        canRead: false,
        canWrite: write,
        canNotify: !write,
      ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late bool rustReady;
  late SharedPreferences prefs;

  setUpAll(() async => rustReady = await initHostRustLib());
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('matching', () {
    Future<SpecMatchOutcome> opened(
      String name,
      List<BleDiscoveredService> services,
    ) async {
      final app = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(app.dispose);
      final provider = matchedDeviceSpecProvider(
        SpecMatchRequest.forServices(
          deviceId: 'device',
          deviceName: name,
          services: services,
        ),
      );
      final held = app.listen(provider, (_, _) {});
      addTearDown(held.close);
      return app.read(provider.future);
    }

    test('a standard device is not taken for a product that shares its '
        'service', () async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      for (final services in [
        // Was a Xiaomi thermometer.
        [
          _service('181a', ['2a6e', '2a6f']),
        ],
        // Was an iTag.
        [
          _service('1802', ['2a06'], write: true),
        ],
        [
          _service('180d', ['2a37']),
        ],
        [
          _service('1826', ['2ad2']),
        ],
      ]) {
        final outcome = await opened('Generic 123', services);
        expect(outcome.source, SpecChoiceSource.none);
      }
    });

    test('a product named by its advertisement or its own service still '
        'is', () async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final thermometer = await opened('ATC_123456', [
        _service('181a', ['2a6e', '2a6f']),
      ]);
      expect(thermometer.chosen?.spec.deviceName, contains('LYWSD03MMC'));
      final tag = await opened('', [
        _service('1802', ['2a06'], write: true),
        _service('ffe0', ['ffe1']),
      ]);
      expect(tag.source, isNot(SpecChoiceSource.none));
    });
  });

  group('on screen', () {
    Future<void> show(
      WidgetTester tester,
      FakeBleService ble,
      List<BleDiscoveredService> services,
    ) async {
      await tester.binding.setSurfaceSize(const Size(600, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            bleServiceProvider.overrideWithValue(ble),
            deviceSpecsProvider.overrideWith((ref) => const {}),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: DeviceControlPanel(
                deviceId: 'device',
                deviceName: 'Generic 123',
                services: services,
              ),
            ),
          ),
        ),
      );
    }

    /// Let the core, which answers on real threads, catch up until [finder]
    /// has something.
    Future<void> until(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(finder, findsOneWidget);
    }

    /// Run out the wait between two sends to Home Assistant.
    Future<void> settle(WidgetTester tester) =>
        tester.pump(const Duration(seconds: 2));

    testWidgets('a heart rate strap shows its heart rate, first', (
      tester,
    ) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final notify = StreamController<List<int>>.broadcast();
      addTearDown(notify.close);
      await show(tester, FakeBleService(notifyStream: notify.stream), [
        _service('180a', ['2a29']),
        _service('180d', ['2a37']),
      ]);
      await until(tester, find.text('Heart Rate Measurement'));
      await until(
        tester,
        find.textContaining('uses standard Bluetooth: Heart Rate.'),
      );
      expect(
        tester.getTopLeft(find.text('Heart Rate Measurement')).dy,
        lessThan(tester.getTopLeft(find.text('Manufacturer Name')).dy),
      );
      notify.add([0x06, 72]);
      await until(tester, find.text('Heart rate: 72 bpm'));
      expect(find.text('Skin contact: yes'), findsOneWidget);
      await settle(tester);
    });

    testWidgets('a cadence sensor turns its totals into a cadence', (
      tester,
    ) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final notify = StreamController<List<int>>.broadcast();
      addTearDown(notify.close);
      await show(tester, FakeBleService(notifyStream: notify.stream), [
        _service('1816', ['2a5b']),
      ]);
      await until(tester, find.text('Waiting for a reading...'));
      notify.add([0x02, 10, 0, 0x00, 0x04]);
      await until(tester, find.text('Crank revolutions: 10'));
      expect(find.textContaining('Cadence:'), findsNothing);
      notify.add([0x02, 13, 0, 0x00, 0x0C]);
      await until(tester, find.text('Cadence: 90 rpm'));
      await settle(tester);
    });

    testWidgets('a glucose meter is listened to before it is asked', (
      tester,
    ) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final notify = StreamController<List<int>>.broadcast();
      addTearDown(notify.close);
      final ble = FakeBleService(notifyStream: notify.stream);
      await show(tester, ble, [
        BleDiscoveredService(
          uuid: _uuid('1808'),
          characteristics: [
            BleDiscoveredCharacteristic(
              uuid: _uuid('2a18'),
              canRead: false,
              canWrite: false,
              canNotify: true,
            ),
            BleDiscoveredCharacteristic(
              uuid: _uuid('2a52'),
              canRead: false,
              canWrite: true,
              canNotify: true,
            ),
          ],
        ),
      ]);
      await until(
        tester,
        find.widgetWithText(ElevatedButton, 'Send latest record'),
      );
      expect(ble.subscriptions, containsAll([_uuid('2a18'), _uuid('2a52')]));
    });

    testWidgets('a key finder can be made to alert', (tester) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final ble = FakeBleService();
      await show(tester, ble, [
        _service('1802', ['2a06'], write: true),
      ]);
      final alert = find.widgetWithText(ElevatedButton, 'High alert');
      await until(tester, alert);
      await tester.tap(alert);
      for (var i = 0; i < 100 && ble.writes.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(ble.writes.single.value, [2]);
      await tester.pumpAndSettle();
    });
  });
}
