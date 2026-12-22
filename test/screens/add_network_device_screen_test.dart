// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The way in for a Wi-Fi device no scan can find: an address and what it is,
// then the same control screen a scanned device gets.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_network_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/add_network_device_screen.dart';
import 'package:liberated_bread_mobile/screens/network_device_screen.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';

SpecIdentityDto _spec(String name, String maker, {int? port}) =>
    SpecIdentityDto(
      deviceName: name,
      manufacturer: maker,
      category: 'light',
      localNamePrefixes: const [],
      localNames: const [],
      serviceUuids: const [],
      companyIds: Uint16List(0),
      manufacturerDataPrefixes: const [],
      macPrefixes: const [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: const [],
      lanProtocols: const [],
      defaultPort: port,
      nameMatchers: const [],
      txtMatchGroups: const [],
      platformFallbackTypes: const [],
    );

const _light = NetworkEntityDto(
  isInstanced: false,
  name: 'LED Controller',
  platform: 'switch',
  transport: 'plain_tcp_hex',
  stateCommand: '',
  options: [],
  actions: [
    NetworkActionDto(
      role: 'turn_on',
      commandName: 'turn_on',
      transport: 'plain_tcp_hex',
      userParams: [],
      readBack: [],
      credentials: [],
      instanceParams: [],
    ),
  ],
);

void main() {
  late ProviderContainer container;

  Future<void> pump(WidgetTester tester, {NetworkControls? controls}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        specCodecProvider.overrideWithValue(FakeSpecCodec()),
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
        specIdentitiesProvider.overrideWith(
          (ref) async => [
            _spec('Magic Home Controller', 'Zengge', port: 5577),
            _spec('SP108E', 'LED Shop', port: 8189),
            _spec('Smart Bulb', 'Bluetooth Only'),
          ],
        ),
        networkControlsProvider.overrideWith((ref, request) async => controls),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AddNetworkDeviceScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  final host = find.byKey(const ValueKey('add-device-host'));
  final search = find.byKey(const ValueKey('add-device-search'));

  testWidgets('lists what has an address, narrowed by brand or model', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Magic Home Controller'), findsOneWidget);
    expect(find.text('SP108E'), findsOneWidget);
    expect(find.text('Smart Bulb'), findsNothing);

    await tester.enterText(search, 'zengge magic');
    await tester.pump();
    expect(find.text('Magic Home Controller'), findsOneWidget);
    expect(find.text('SP108E'), findsNothing);
  });

  testWidgets('asks for the address before opening anything', (tester) async {
    await pump(tester);
    await tester.tap(find.text('SP108E'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the address of the device first.'), findsOneWidget);
  });

  testWidgets('says so when the app has no controls for the pick', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(host, '192.0.2.7');
    await tester.tap(find.text('SP108E'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('no controls for it over Wi-Fi'),
      findsOneWidget,
    );
    expect(container.read(savedNetworkDevicesProvider), isEmpty);
  });

  testWidgets('opens the controls and remembers the device', (tester) async {
    await pump(
      tester,
      controls: const NetworkControls(specYaml: 'yaml', entities: [_light]),
    );
    await tester.enterText(host, ' http://192.0.2.7/ ');
    await tester.tap(find.text('Magic Home Controller'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final screen = tester.widget<NetworkDeviceScreen>(
      find.byType(NetworkDeviceScreen),
    );
    expect(screen.device.host, '192.0.2.7');
    // None was given, so the spec's is the one to use.
    expect(screen.device.port, isNull);
    final saved = container.read(savedNetworkDevicesProvider);
    expect(saved.single.specKey, 'Magic Home Controller|Zengge');
  });

  for (final (typed, port) in [
    ('http://192.0.2.7:8080/setup', 8080),
    ('192.0.2.7:8080', 8080),
    // The scheme's own port is still one the user gave.
    ('http://192.0.2.7:80', 80),
  ]) {
    testWidgets('keeps the port in $typed', (tester) async {
      await pump(
        tester,
        controls: const NetworkControls(specYaml: 'yaml', entities: [_light]),
      );
      await tester.enterText(host, typed);
      await tester.tap(find.text('Magic Home Controller'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final screen = tester.widget<NetworkDeviceScreen>(
        find.byType(NetworkDeviceScreen),
      );
      expect(screen.device.host, '192.0.2.7');
      expect(screen.device.controlPort, port);
      final saved = container.read(savedNetworkDevicesProvider);
      expect(saved.single.port, port);
    });
  }

  testWidgets('a port that cannot be one is refused', (tester) async {
    await pump(tester);
    await tester.enterText(host, '192.0.2.7:80800');
    await tester.tap(find.text('SP108E'));
    await tester.pumpAndSettle();
    expect(find.text('A port is between 1 and 65535.'), findsOneWidget);
    expect(container.read(savedNetworkDevicesProvider), isEmpty);
  });
}
