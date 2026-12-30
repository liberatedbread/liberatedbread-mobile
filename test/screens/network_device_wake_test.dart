// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Turning a sleeping TV on from its screen: who is offered it, where the MAC
// address comes from, and that nothing claims the TV is on.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_network_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/network_device_screen.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/wake_on_lan_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';
import '../fakes/fake_wake_on_lan_client.dart';

NetworkEntityDto _button(
  String name,
  String key, {
  String platform = 'button',
  String role = 'press',
}) => NetworkEntityDto(
  name: name,
  key: key,
  platform: platform,
  transport: 'http',
  isInstanced: false,
  stateCommand: '',
  options: const [],
  actions: [
    NetworkActionDto(
      role: role,
      commandName: 'press_$key',
      transport: 'http',
      userParams: const [],
      readBack: const [],
      credentials: const [],
      instanceParams: const [],
    ),
  ],
);

void main() {
  late FakeWakeOnLanClient wake;
  late ProviderContainer container;

  NetworkDevice tv({Map<String, String> txt = const {}, int? port = 8080}) =>
      NetworkDevice(
        host: '192.0.2.9',
        ssdpPort: port,
        name: 'Living Room TV',
        txt: txt,
        sources: const {NetworkDiscoverySource.mdns},
        discoveredAt: DateTime(2026),
      );

  Future<void> pump(
    WidgetTester tester, {
    NetworkDevice? device,
    String category = 'tv',
    String spec = 'Power-on is Wake-on-LAN',
    List<String> keys = const ['power_off', 'home'],
    String? onSwitch,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    wake = FakeWakeOnLanClient();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        specCodecProvider.overrideWithValue(FakeSpecCodec()),
        wakeOnLanClientProvider.overrideWithValue(wake),
        httpControlClientProvider.overrideWithValue(
          HttpControlClient(
            httpClient: MockClient((_) async => http.Response('', 200)),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(savedNetworkDevicesProvider.notifier)
        .touch(device ?? tv(), category: category);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: NetworkDeviceScreen(
            device: device ?? tv(),
            category: category,
            controls: NetworkControls(
              specYaml: spec,
              entities: [
                for (final key in keys) _button('Key $key', key),
                if (onSwitch != null)
                  _button(
                    'Switch',
                    onSwitch,
                    platform: 'switch',
                    role: 'turn_on',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final turnOn = find.widgetWithText(FilledButton, 'Turn on');

  testWidgets('the address is asked for once, checked and kept', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(turnOn);
    await tester.pumpAndSettle();
    final go = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
    );
    await tester.enterText(find.byType(TextField), '192.0.2.9');
    await tester.tap(go);
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter 12'), findsOneWidget);
    expect(wake.sent, isEmpty);

    await tester.enterText(find.byType(TextField), 'a1:b2:c3:d4:e5:f6');
    await tester.tap(go);
    await tester.pumpAndSettle();
    expect(wake.sent, [('A1B2C3D4E5F6', '192.0.2.9')]);
    expect(find.textContaining('Wake signal sent.'), findsOneWidget);
    expect(
      container.read(savedNetworkDevicesProvider).single.wakeMac,
      'A1B2C3D4E5F6',
    );

    await tester.tap(turnOn);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(wake.sent, hasLength(2));
  });

  testWidgets('a published address is used without asking', (tester) async {
    await pump(tester, device: tv(txt: const {'mac': '001122334455'}));
    await tester.tap(turnOn);
    await tester.pumpAndSettle();
    expect(wake.sent, [('00:11:22:33:44:55', '192.0.2.9')]);
  });

  testWidgets('it is not offered where the device has its own way on', (
    tester,
  ) async {
    await pump(tester, keys: const ['power_on', 'power_off']);
    expect(turnOn, findsNothing);
  });

  testWidgets('a Power switch that turns on is a way on, a Mute is not', (
    tester,
  ) async {
    await pump(tester, onSwitch: 'mute');
    expect(turnOn, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, onSwitch: 'power');
    expect(turnOn, findsNothing);
  });

  testWidgets('it is offered once the device cannot be reached', (
    tester,
  ) async {
    await pump(
      tester,
      device: tv(port: null),
      keys: const ['power_on', 'power_off'],
    );
    expect(find.textContaining('Could not reach'), findsOneWidget);
    expect(turnOn, findsOneWidget);
  });

  testWidgets('it is not offered where the spec names no wake', (tester) async {
    await pump(tester, spec: 'keypress/PowerOn');
    expect(turnOn, findsNothing);
  });
}
