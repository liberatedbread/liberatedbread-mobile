// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A Casambi light from the vendored catalogue to the bytes on the air, with
// nothing standing in but the radio: the spec is the shipped one, Rust adopts
// it, the generic light card draws it, and the session layer seals what the
// card sends.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/services/number_registry.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/casambi_provider.dart';
import 'package:liberated_bread_mobile/providers/device_description_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/services/casambi_ble_service.dart';
import 'package:liberated_bread_mobile/services/casambi_network_store.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/casambi_network_panel.dart';
import 'package:liberated_bread_mobile/widgets/device_control_panel.dart';
import 'package:liberated_bread_mobile/widgets/light_control_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/in_memory_settings_store.dart';
import '../helpers/host_rust_lib.dart';

const _light = '01:02:03:04:05:06';
const _services = [
  BleDiscoveredService(
    uuid: CasambiBleService.serviceUuid,
    characteristics: [
      BleDiscoveredCharacteristic(
        uuid: CasambiBleService.sessionUuid,
        canRead: true,
        canWrite: true,
        canNotify: true,
      ),
    ],
  ),
];

void main() {
  var rustReady = false;
  late String yaml;
  setUpAll(() async {
    rustReady = await initHostRustLib();
    yaml = await rootBundle.loadString(
      'vendor/protocol-specs/device-specs/devices/casambi-classic-ble.yaml',
    );
  });

  testWidgets('a Classic light is switched from its card', (tester) async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final radio = FakeBleService(
      readValues: const {
        CasambiBleService.sessionUuid: [
          0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6, 0x07, 0x18, //
        ],
      },
      servicesToReturn: _services,
    );
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = InMemorySettingsStore();
    final networks = CasambiNetworkStore(store);
    await networks.save(
      const CasambiNetwork(
        id: '0a1b2c3d4e5f',
        key: '0102030405060708090a0b0c0d0e0f10',
        name: 'Office',
      ),
    );
    await networks.join(_light, '0a1b2c3d4e5f');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          sharedPreferencesProvider.overrideWithValue(prefs),
          bleServiceProvider.overrideWith(
            (ref) => CasambiBleService(
              radio,
              networkOf: (id) => ref.read(casambiNetworkProvider(id).future),
              targetOf: (id) => ref.read(casambiTargetProvider(id)),
              gap: Duration.zero,
            ),
          ),
          specCodecProvider.overrideWithValue(RealSpecCodec()),
          deviceSpecsProvider.overrideWith((ref) => {'light.yaml': yaml}),
          numberRegistryProvider.overrideWith(
            (ref) => const NumberRegistry(
              addressBlocks: [],
              companyIds: RegistryTable.empty,
              serviceUuids: RegistryTable.empty,
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: DeviceControlPanel(
              deviceId: _light,
              deviceName: 'Desk lamp',
              services: _services,
            ),
          ),
        ),
      ),
    );
    // The codec answers from a real isolate, which the fake clock never waits
    // for.
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    final card = find.byType(LightControlCard);
    final office = find.text('Office');
    await settle(
      () => card.evaluate().isNotEmpty && office.evaluate().isNotEmpty,
    );
    expect(find.byType(CasambiNetworkPanel), findsOneWidget);
    expect(office, findsOneWidget);
    expect(card, findsOneWidget);

    await tester.tap(
      find.descendant(of: card, matching: find.text('Off')).first,
    );
    await settle(() => radio.writes.length >= 2);

    // The sign-in, then a signed "every light, level 0".
    final frames = [for (final write in radio.writes) write.value];
    expect(frames, hasLength(2));
    expect(frames[0].sublist(5), [0, 1, 0, 1, 0x0B]);
    expect(frames[1].first, 2);
    expect(frames[1].last, 0);
  });
}
