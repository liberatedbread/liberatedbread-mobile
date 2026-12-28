// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A B-hyve timer from the vendored catalogue to the radio: its owner's details
// are asked for, its controls follow, starting water asks and stopping does
// not, and what goes on the air is sealed.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/ble_session_provider.dart';
import 'package:liberated_bread_mobile/providers/device_description_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart'
    show deviceCredentialStoreProvider;
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/number_registry.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/session_ble_service.dart';
import 'package:liberated_bread_mobile/widgets/ble_session_panel.dart';
import 'package:liberated_bread_mobile/widgets/device_control_panel.dart';
import 'package:liberated_bread_mobile/widgets/switch_control_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/in_memory_settings_store.dart';
import '../helpers/host_rust_lib.dart';

const _timer = '01:02:03:04:05:06';
const _services = [
  BleDiscoveredService(
    uuid: '0000fe32-0000-1000-8000-00805f9b34fb',
    characteristics: [
      BleDiscoveredCharacteristic(
        uuid: '00006c71-fe32-4f58-8b78-98e42b2c047f',
        canRead: true,
        canWrite: true,
        canNotify: true,
      ),
      BleDiscoveredCharacteristic(
        uuid: '00006c72-fe32-4f58-8b78-98e42b2c047f',
        canRead: false,
        canWrite: true,
        canNotify: false,
      ),
      BleDiscoveredCharacteristic(
        uuid: '00006c73-fe32-4f58-8b78-98e42b2c047f',
        canRead: false,
        canWrite: false,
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
      'vendor/protocol-specs/device-specs/devices/orbit-bhyve-ble.yaml',
    );
  });

  testWidgets('a B-hyve timer is set up, then opened and shut', (tester) async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final radio = FakeBleService(servicesToReturn: _services);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = InMemorySettingsStore();
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(settings),
        sharedPreferencesProvider.overrideWithValue(prefs),
        bleServiceProvider.overrideWith(
          (ref) => SessionBleService(
            radio,
            configOf: (id) =>
                bleSessionConfigOf(ref.read(deviceCredentialStoreProvider), id),
            onStatus: (id, status) =>
                ref.read(bleSessionStatusProvider(id).notifier).state = status,
          ),
        ),
        specCodecProvider.overrideWithValue(RealSpecCodec()),
        deviceSpecsProvider.overrideWith((ref) => {'timer.yaml': yaml}),
        numberRegistryProvider.overrideWith(
          (ref) => const NumberRegistry(
            addressBlocks: [],
            companyIds: RegistryTable.empty,
            serviceUuids: RegistryTable.empty,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: DeviceControlPanel(
              deviceId: _timer,
              deviceName: 'Garden',
              services: _services,
            ),
          ),
        ),
      ),
    );
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done(), isTrue);
    }

    bool shows(Finder finder) => finder.evaluate().isNotEmpty;
    Future<void> enter(String name, String value) async {
      final button = find.text('Enter $name');
      await settle(() => shows(button));
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField).last, value);
      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 300));
      await settle(() => !shows(button));
    }

    // Asked for its details, and nothing it would not answer is offered.
    await settle(() => shows(find.byType(BleSessionPanel)));
    expect(find.byType(SwitchControlCard), findsNothing);
    await enter('network_key', 'not a key');
    await enter('model', 'HT34A-0001');
    final again = find.text('Enter the details again');
    await settle(() => shows(again));
    expect(find.byType(SwitchControlCard), findsNothing);
    await tester.tap(again);
    await enter('network_key', '00112233445566778899aabbccddeeff');
    await enter('model', 'HT34A-0001');

    final cards = find.byType(SwitchControlCard);
    await settle(() => shows(cards));
    final card = cards.first;
    Finder button(String text) =>
        find.descendant(of: card, matching: find.text(text));

    // Water asks; saying no sends nothing.
    await tester.tap(button('On'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('water'), findsWidgets);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(button('Sending...'), findsNothing);

    // Stopping does not.
    await tester.tap(button('Off'));
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(button('Sending...'), findsOneWidget);
    expect(
      radio.writes.any((write) => SessionBleService.isBody(write.value)),
      isFalse,
    );

    // Ended by the app going away: no timer is left behind.
    (container.read(bleServiceProvider) as SessionBleService).reset(_timer);
    await settle(() => !shows(button('Sending...')));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
