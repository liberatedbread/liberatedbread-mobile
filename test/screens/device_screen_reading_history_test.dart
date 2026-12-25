// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The laser meter from the connection up: its real spec and the real decoder,
// with only the radio faked. A reading that arrives as a notification is
// listed on the screen and is still there on the next connection.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/device_screen.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../helpers/host_rust_lib.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final codec = RealSpecCodec();
  late final bool rustReady;
  late final String yaml;
  late final DeviceSpecDto spec;
  setUpAll(() async {
    rustReady = await initHostRustLib();
    yaml = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/'
      'jlx-laser-distance-meter.yaml',
    );
    if (rustReady) spec = await codec.loadDeviceSpec(yaml);
  });

  testWidgets('a reading is listed, and listed again next time', (
    tester,
  ) async {
    if (!rustReady) return markTestSkipped('host Rust library not loaded');
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);

    Future<void> settleUntil(bool Function() done) async {
      for (var i = 0; i < 500 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(
        done(),
        isTrue,
        reason:
            '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList()}',
      );
    }

    Future<FakeBleService> connect() async {
      final ble = FakeBleService(
        notifyStream: notify.stream,
        servicesToReturn: const [
          BleDiscoveredService(
            uuid: '0000f150-0000-1000-8000-00805f9b34fb',
            characteristics: [
              BleDiscoveredCharacteristic(
                uuid: '0000f154-0000-1000-8000-00805f9b34fb',
                canRead: false,
                canWrite: false,
                canNotify: true,
              ),
              BleDiscoveredCharacteristic(
                uuid: '0000f151-0000-1000-8000-00805f9b34fb',
                canRead: false,
                canWrite: true,
                canNotify: false,
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            bleServiceProvider.overrideWithValue(ble),
            specCodecProvider.overrideWithValue(codec),
            sharedPreferencesProvider.overrideWithValue(prefs),
            matchedDeviceSpecProvider.overrideWith(
              (ref, request) async =>
                  SpecMatchOutcome.auto(MatchedSpec(spec: spec, yaml: yaml)),
            ),
          ],
          child: MaterialApp(
            home: DeviceScreen(
              device: IoTDevice(
                id: '01',
                name: 'Laser Distance Meter',
                rssi: -40,
                isConnectable: true,
                discoveredAt: DateTime(2026),
              ),
            ),
          ),
        ),
      );
      await settleUntil(() => find.text('Distance').evaluate().isNotEmpty);
      return ble;
    }

    final ble = await connect();
    expect(find.text('Saved readings'), findsNothing);
    final before = ble.writes.length;
    notify
      ..add([...'Ztest02'.codeUnits, 0, 0, 0])
      ..add([...'A02.509b'.codeUnits, 0, 0]);
    await settleUntil(() => find.text('2.509 m').evaluate().isNotEmpty);
    expect(find.text('Saved readings'), findsOneWidget);
    expect(ble.writes, hasLength(before + 1), reason: 'the keep-alive');

    await tester.pumpWidget(const SizedBox());
    await connect();
    expect(find.text('2.509 m'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
