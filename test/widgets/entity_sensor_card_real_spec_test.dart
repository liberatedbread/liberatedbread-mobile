// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// End-to-end check of spec-driven rendering: a vendored upstream spec, the real
// Rust codec over FFI, and the widget that turns the result into a reading. No
// fakes and no device-specific code anywhere in the chain — the only thing that
// says "Airthings" is the YAML.
//
// Requires the host-target Rust library (cargo build + DYLD_FALLBACK_LIBRARY_PATH,
// same as CI); tests are skipped if it isn't loaded.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/entity_sensor_card.dart';

import '../fakes/fake_ble_service.dart';
import '../helpers/host_rust_lib.dart';

const _envSensing = '0000181a-0000-1000-8000-00805f9b34fb';
const _tempChar = '00002a6e-0000-1000-8000-00805f9b34fb';

/// Pump [widget] and give the real clock back until [target] is on screen.
///
/// The decode crosses into Rust on a background isolate, which the widget
/// binding's fake clock never advances — so some of the waiting here has to be
/// real, and [WidgetTester.runAsync] is what hands the real clock over.
///
/// The waiting used to be a flat `Future.delayed(500 ms)` and a single pump,
/// which is two guesses in one. Too long on every green run (three of them,
/// every suite), and too short on a loaded CI box or a cold FFI load — where
/// the failure is not "the decode is slow" but `find.text('23.50')` finding
/// nothing, an assertion that looks exactly like a decoder that returned the
/// wrong number. Polling ends the moment the reading lands and, when it never
/// does, says so as a timeout rather than as a wrong value.
Future<void> _pumpUntilFound(
  WidgetTester tester,
  Widget widget,
  Finder target, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(widget);
  });
  final deadline = DateTime.now().add(timeout);
  while (target.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      fail(
        '$target did not appear within ${timeout.inSeconds}s. The card is '
        'showing: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).toList()}',
      );
    }
    // Real time for the isolate, then a frame for whatever it completed.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final codec = RealSpecCodec();
  late final bool rustReady;
  late final String yaml;
  late final DeviceSpecDto spec;
  late final String gerbingYaml;
  late final DeviceSpecDto gerbing;

  // Every spec is parsed here, never inside a test body. `loadDeviceSpec`
  // crosses into Rust on a background isolate, and the widget-test binding's
  // fake clock does not advance for it — an await on one inside a test hangs
  // until the ten-minute timeout rather than resolving.
  setUpAll(() async {
    rustReady = await initHostRustLib();
    yaml = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/airthings-wave-family.yaml',
    );
    gerbingYaml = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/gerbing-thermogauge.yaml',
    );
    if (rustReady) {
      spec = await codec.loadDeviceSpec(yaml);
      gerbing = await codec.loadDeviceSpec(gerbingYaml);
    }
  });

  testWidgets('renders a vendored spec\'s temperature in degrees, not counts', (
    tester,
  ) async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }

    // The SIG-characteristic binding specifically: upstream now lists the
    // combined-packet temperature bindings first (they are the
    // capture-verified source), so "the Temperature entity" is no longer
    // unique — this test is about the 2A6E declaration.
    final entity = spec.entities.firstWhere(
      (e) => e.name == 'Temperature' && e.stateCharacteristic == _tempChar,
    );
    // The reading only works because the spec resolves to the declaration that
    // carries the byte layout: this UUID is declared twice in the spec, and the
    // first occurrence is a bare stub.
    expect(entity.hasFormat, isTrue);

    final widget = ProviderScope(
      overrides: [
        bleServiceProvider.overrideWithValue(
          FakeBleService(
            readValues: const {
              // 2350 as little-endian int16: 23.5 °C in the hundredths the
              // Bluetooth SIG characteristic reports.
              _tempChar: [0x2E, 0x09],
            },
          ),
        ),
        specCodecProvider.overrideWithValue(codec),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: EntitySensorCard(
            deviceId: 'd',
            serviceUuid: _envSensing,
            entity: entity,
            specYaml: yaml,
          ),
        ),
      ),
    );

    // One place, the resolution a room temperature is read at (LOW-10): the
    // characteristic's hundredths are the wire's, not the sensor's.
    await _pumpUntilFound(tester, widget, find.text('23.5'));

    expect(find.text('23.5'), findsOneWidget);
    expect(find.text('23.50'), findsNothing);
    expect(find.text('2350'), findsNothing);
    expect(find.text('°C'), findsOneWidget);
  });

  // LOW-10: the demo Airthings read "1013.250 hPa", "23.50 °C" and
  // "55.00 %", three precisions for one room. Through the real spec and the
  // real codec, the three SIG characteristics now read the way a weather
  // station shows them.
  for (final (name, uuid, bytes, shown, unit) in [
    (
      'Pressure',
      '00002a6d-0000-1000-8000-00805f9b34fb',
      // 1013250 tenths of a pascal, uint32 LE.
      const [0x02, 0x76, 0x0F, 0x00],
      '1013',
      'hPa',
    ),
    (
      'Humidity',
      '00002a6f-0000-1000-8000-00805f9b34fb',
      // 5512 hundredths of a percent, uint16 LE.
      const [0x88, 0x15],
      '55',
      '%',
    ),
  ]) {
    testWidgets('the SIG $name reads at a person\'s resolution', (
      tester,
    ) async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final entity = spec.entities.firstWhere(
        (e) => e.name == name && e.stateCharacteristic == uuid,
      );
      final widget = ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(
            FakeBleService(readValues: {uuid: bytes}),
          ),
          specCodecProvider.overrideWithValue(codec),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: EntitySensorCard(
              deviceId: 'd',
              serviceUuid: _envSensing,
              entity: entity,
              specYaml: yaml,
            ),
          ),
        ),
      );

      await _pumpUntilFound(tester, widget, find.text(shown));

      expect(find.text(shown), findsOneWidget);
      expect(find.text(unit), findsOneWidget);
    });
  }

  testWidgets('every entity the spec declares resolves to a decodable reading', (
    tester,
  ) async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }

    // The full per-variant catalogue: radon bound four ways (Gen 1's three
    // dedicated characteristics, Gen 2's and Plus's combined packets),
    // CO₂/VOC/dew point on Wave Plus, VOC/pressure on Wave Mini,
    // temperature and humidity bound per combined packet with the SIG
    // characteristics as the Gen 1/fallback binding, ambient light on all
    // three combined packets, and the standard pressure/battery set.
    expect(spec.entities, hasLength(25));
    // An entity that crosses the FFI boundary without a format block renders as
    // "cannot be decoded", which is honest but useless. For this device the
    // whole set should be live.
    expect(spec.entities.every((e) => e.hasFormat), isTrue);
  });

  testWidgets('a combined-packet entity picks its own field out of the record '
      'and gets a verdict', (tester) async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }

    // Wave Plus CO₂ lives at offset 12 of the 20-byte combined record —
    // there is no dedicated CO₂ characteristic. The entity's
    // `state_mapping.value: co2` has to select that field; rendering the
    // record's first field (a reserved byte) was the failure mode this
    // binding style exists to prevent.
    const wavePlusService = 'b42e1c08-ade7-11e4-89d3-123b93f75cba';
    const combinedChar = 'b42e2a68-ade7-11e4-89d3-123b93f75cba';
    final entity = spec.entities.firstWhere((e) => e.name == 'CO₂');
    expect(entity.stateCharacteristic, combinedChar);
    expect(entity.hasFormat, isTrue);

    // A plausible Wave Plus record: humidity 53.5 %RH, radon 13/11 Bq/m³,
    // 24.16 °C, pressure 96000 Pa, CO₂ 650 ppm, VOC 120 ppb.
    const record = [
      0x01, 107, 16, 0x21, //
      13, 0, 11, 0, //
      0x70, 0x09, //
      0x80, 0xBB, //
      0x8A, 0x02, //
      0x78, 0x00, //
      0x01, 0x00, 0xFF, 0xFF,
    ];

    final widget = ProviderScope(
      overrides: [
        bleServiceProvider.overrideWithValue(
          FakeBleService(readValues: const {combinedChar: record}),
        ),
        specCodecProvider.overrideWithValue(codec),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: EntitySensorCard(
            deviceId: 'd',
            serviceUuid: wavePlusService,
            entity: entity,
            specYaml: yaml,
          ),
        ),
      ),
    );

    await _pumpUntilFound(tester, widget, find.text('650'));

    expect(find.text('650'), findsOneWidget);
    expect(find.text('ppm'), findsOneWidget);
    // 650 ppm sits under Airthings' own 800 ppm yellow line.
    expect(find.text('Good'), findsOneWidget);
  });

  testWidgets(
    'renders an OFFSET scaling from a vendored spec, not raw counts',
    (tester) async {
      // The Airthings case above is a pure multiplier, which is the half of the
      // transform the card always applied. This one is the half it dropped:
      // gerbing-thermogauge declares `scale: 0.5, value_offset: 85` on its
      // temperature field, and the offset went missing between the codec and
      // the screen. A raw 100 rendered as "50.0" — wrong by the entire offset,
      // and wrong in the direction that still looks like a temperature, so
      // nothing about the reading said it was broken.
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }

      const service = 'ab06bd90-cc16-11e4-8830-0800200c9a66';
      const tempChar = 'ab06bd91-cc16-11e4-8830-0800200c9a66';
      final entity = gerbing.entities.firstWhere(
        (e) => e.name == 'Temperature 1',
      );
      expect(entity.stateCharacteristic, tempChar);

      final widget = ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(
            FakeBleService(
              readValues: const {
                tempChar: [100],
              },
            ),
          ),
          specCodecProvider.overrideWithValue(codec),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: EntitySensorCard(
              deviceId: 'd',
              serviceUuid: service,
              entity: entity,
              specYaml: gerbingYaml,
            ),
          ),
        ),
      );

      await _pumpUntilFound(tester, widget, find.text('135.0'));

      // 100 * 0.5 + 85 = 135.
      expect(find.text('135.0'), findsOneWidget);
      expect(find.text('50.0'), findsNothing, reason: 'the offset was dropped');
      expect(find.text('100'), findsNothing, reason: 'the raw count leaked');
      expect(find.text('°F'), findsOneWidget);
    },
  );
}
