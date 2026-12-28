// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Devices with no spec, only the services the Bluetooth SIG defines, from the
// real catalogue and the real Rust core to the screen.
import 'dart:async';

import 'package:clock/clock.dart';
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

/// A gym machine, or a sensor, that answers its control point the way the
/// standard has it, and refuses to be told anything before it was asked.
class _Machine extends FakeBleService {
  final int code;
  final StreamController<List<int>> answers;

  /// What it says to a command: 1 is done.
  int result = 1;

  _Machine(this.code, this.answers, {super.readValues})
    : super(notifyStream: answers.stream);

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    await super.writeCharacteristic(deviceId, serviceUuid, charUuid, value);
    scheduleMicrotask(
      () => answers.add([code, value.first, value.first == 0 ? 1 : result]),
    );
  }
}

BleDiscoveredCharacteristic _char(
  String short, {
  bool read = false,
  bool write = false,
  bool notify = false,
}) => BleDiscoveredCharacteristic(
  uuid: _uuid(short),
  canRead: read,
  canWrite: write,
  canNotify: notify,
);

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

    /// Let the core and the machine finish what a tap began.
    Future<void> work(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 150 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(done(), isTrue);
    }

    List<List<int>> written(FakeBleService ble) => [
      for (final w in ble.writes) w.value,
    ];

    final treadmill = BleDiscoveredService(
      uuid: _uuid('1826'),
      characteristics: [
        _char('2acd', notify: true),
        _char('2ad4', read: true),
        _char('2ad9', write: true, notify: true),
      ],
    );

    testWidgets('a treadmill is started, sped up and stopped', (tester) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final answers = StreamController<List<int>>.broadcast();
      addTearDown(answers.close);
      final ble = _Machine(
        0x80,
        answers,
        // 1.0 to 12.0 km/h in tenths.
        readValues: {
          _uuid('2ad4'): [0x64, 0, 0xB0, 0x04, 0x0A, 0],
        },
      );
      await show(tester, ble, [treadmill]);
      await until(tester, find.byTooltip('Speed up'));

      // Starting a belt asks, and Cancel means no.
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(ble.writes, isEmpty);

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start').last);
      await work(
        tester,
        () => find.text('Sent Start or resume').evaluate().isNotEmpty,
      );
      expect(written(ble), [
        [0x00],
        [0x07],
      ]);

      // No faster than the treadmill says it goes.
      ble.writes.clear();
      final slider = find.byType(Slider).first;
      expect(tester.widget<Slider>(slider).max, 12);
      expect(tester.widget<Slider>(slider).min, 1);
      await tester.drag(slider, const Offset(2000, 0));
      await work(tester, () => ble.writes.length == 2);
      expect(ble.writes.last.value, [0x02, 0xB0, 0x04]);

      ble.writes.clear();
      await tester.tap(find.text('Stop'));
      await work(tester, () => ble.writes.length == 2);
      expect(ble.writes.last.value, [0x08, 0x01]);
      await settle(tester);
      await tester.pumpAndSettle();
    });

    testWidgets('a treadmill that gives no speed range gets no speed slider', (
      tester,
    ) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      await show(tester, FakeBleService(), [
        BleDiscoveredService(
          uuid: _uuid('1826'),
          characteristics: [
            _char('2acd', notify: true),
            _char('2ad9', write: true, notify: true),
          ],
        ),
      ]);
      await until(tester, find.text('Start'));
      expect(find.byTooltip('Speed up'), findsNothing);
      // The list below offers no second way to start the belt.
      await until(tester, find.text('Set target speed'));
      expect(find.text('Start or resume'), findsNothing);
    });

    testWidgets('a bike is started from the list, and says no out loud', (
      tester,
    ) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final answers = StreamController<List<int>>.broadcast();
      addTearDown(answers.close);
      final ble = _Machine(0x80, answers)..result = 2;
      await show(tester, ble, [
        BleDiscoveredService(
          uuid: _uuid('1826'),
          characteristics: [
            _char('2ad2', notify: true),
            _char('2ad9', write: true, notify: true),
          ],
        ),
      ]);
      final start = find.widgetWithText(ElevatedButton, 'Start or resume');
      await until(tester, start);
      expect(find.byTooltip('Speed up'), findsNothing);
      await tester.ensureVisible(start);
      await tester.tap(start);
      await work(
        tester,
        () => find.text('Machine answer: not supported').evaluate().isNotEmpty,
      );
      expect(written(ble), [
        [0x00],
        [0x07],
      ]);
      await work(
        tester,
        () => find
            .text('The device did not accept that command.')
            .evaluate()
            .isNotEmpty,
      );
      await settle(tester);
      await tester.pumpAndSettle();
    });

    testWidgets('a power meter is zeroed', (tester) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final answers = StreamController<List<int>>.broadcast();
      addTearDown(answers.close);
      final ble = _Machine(0x20, answers);
      await show(tester, ble, [
        BleDiscoveredService(
          uuid: _uuid('1818'),
          characteristics: [_char('2a66', write: true, notify: true)],
        ),
      ]);
      final zero = find.widgetWithText(ElevatedButton, 'Zero offset');
      await until(tester, zero);
      await tester.tap(zero);
      await work(tester, () => ble.writes.isNotEmpty);
      expect(written(ble), [
        [0x0C],
      ]);
      await work(tester, () => find.text('Sent').evaluate().isNotEmpty);
      await settle(tester);
      await tester.pumpAndSettle();
    });

    testWidgets('a clock is set to the time on the phone', (tester) async {
      if (!rustReady) return markTestSkipped('Rust lib not loaded');
      final ble = FakeBleService();
      await withClock(Clock.fixed(DateTime(2026, 12, 27, 21, 5, 9)), () async {
        await show(tester, ble, [
          BleDiscoveredService(
            uuid: _uuid('1805'),
            characteristics: [_char('2a2b', write: true)],
          ),
        ]);
        final set = find.widgetWithText(ElevatedButton, 'Set to phone time');
        await until(tester, set);
        await tester.tap(set);
        await work(tester, () => ble.writes.isNotEmpty);
      });
      expect(written(ble), [
        [0xEA, 0x07, 12, 27, 21, 5, 9, 7, 0, 1],
      ]);
      await tester.pumpAndSettle();
    });
  });
}
