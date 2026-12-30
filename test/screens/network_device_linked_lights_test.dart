// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The lights behind a hub that cannot list its own: entered by address, kept
// with the hub, and driven by the spec's commands.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/models/linked_light.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_network_device_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/screens/network_device_screen.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';
import '../helpers/host_rust_lib.dart';
import '../helpers/surface.dart';

/// Its own control is for one model, which nothing it answers can confirm.
const _hub = r'''
device:
  {name: Hub, manufacturer: T, manufacturer_status: active, category: hub,
   protocol: wifi, variants: [{model: One}, {model: Two}]}
commands:
  link: {description: d, transport: http, method: GET, path: /3?0264=I=3}
  light_on_full:
    {description: d, transport: http, method: GET,
     path: "/3?0262{address}0F11FF=I=3",
     parameters: {address: {type: string, source: "instance:address"}}}
  light_off:
    {description: d, transport: http, method: GET,
     path: "/3?0262{address}0F1300=I=3",
     parameters: {address: {type: string, source: "instance:address"}}}
  light_on:
    {description: d, transport: http, method: GET,
     path: "/3?0262{address}0F11{level}=I=3",
     parameters: {address: {type: string, source: "instance:address"},
                  level: {type: string, required: true}}}
entities:
  - {name: Start linking, platform: button, variants: [One],
     commands: {press: link}}
''';

final _device = NetworkDevice(
  host: '10.0.0.8',
  name: 'Hub',
  port: 25105,
  sources: const {NetworkDiscoverySource.mdns},
  discoveredAt: DateTime.utc(2026),
);

Future<void> main() async {
  final skip = !await initHostRustLib();

  test('an address is read however it is printed, or not at all', () {
    for (final typed in ['1A.2B.3C', '1a2b3c', ' 1A 2B 3C ', '1a:2b:3c']) {
      expect(LinkedLight.parseAddress(typed), '1A2B3C', reason: typed);
    }
    for (final typed in ['', '1A.2B', '1A.2B.3C.4D', '1A.2B.3G']) {
      expect(LinkedLight.parseAddress(typed), isNull, reason: typed);
    }
    const light = LinkedLight(name: 'Hall', address: '1A2B3C');
    expect(light.printedAddress, '1A.2B.3C');
  });

  test('they are kept with the hub and go with it', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SavedNetworkDeviceStore(
      await SharedPreferences.getInstance(),
    );
    final saved = SavedNetworkDevicesNotifier(store);
    final id = (await saved.touch(_device)).id;
    await saved.recordLinkedLights(id, const [
      LinkedLight(name: 'Hall', address: '1A2B3C'),
    ]);
    await saved.touch(_device);
    expect(store.load().single.linkedLights.single.address, '1A2B3C');
    await saved.remove(id);
    await saved.touch(_device);
    expect(store.load().single.linkedLights, isEmpty);
  });

  testWidgets('one is added, driven, edited and removed', (tester) async {
    useSurface(tester, const Size(800, 2400));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SavedNetworkDeviceStore(prefs);
    await SavedNetworkDevicesNotifier(store).touch(_device);
    final asked = <String>[];

    // What the core makes of the spec, worked out where its futures finish;
    // the screen then renders through the same core.
    final codec = RealSpecCodec();
    late NetworkControls controls;
    final rendered = <String, HttpRequestDto>{};
    String key(String name, Map<String, String> values) =>
        '$name ${values['address']} ${values['level']}';
    await tester.runAsync(() async {
      final surface = await codec.networkEntitiesForDevice(
        specYaml: _hub,
        ssdpTargets: const [],
      );
      controls = NetworkControls(
        specYaml: _hub,
        entities: surface.entities,
        addressedLightActions: surface.addressedLightActions,
      );
      for (final (name, values) in [
        ('light_on_full', {'address': '1A2B3C'}),
        ('light_off', {'address': '1A2B3C'}),
        ('light_on', {'address': '1A2B3C', 'level': '80'}),
      ]) {
        rendered[key(name, values)] = await codec.renderNetworkHttpCommand(
          specYaml: _hub,
          commandName: name,
          values: values,
        );
      }
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          specCodecProvider.overrideWithValue(
            FakeSpecCodec()
              ..networkHttpRequest = (name, values) =>
                  rendered[key(name, values)]!,
          ),
          settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
          sharedPreferencesProvider.overrideWithValue(prefs),
          httpControlClientProvider.overrideWithValue(
            HttpControlClient(
              httpClient: MockClient((request) async {
                asked.add('${request.url}'.split('25105').last);
                return http.Response('', 200);
              }),
            ),
          ),
        ],
        child: MaterialApp(
          home: NetworkDeviceScreen(device: _device, controls: controls),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.widgetWithText(TextField, label);

    await tap(find.text('Add a device'));
    await tester.enterText(field('Name'), 'Hall');
    await tester.enterText(field('Address'), '1A.2B');
    await tap(find.text('Add'));
    expect(find.textContaining('six digits'), findsOneWidget);
    await tester.enterText(field('Address'), '1a.2b.3c');
    await tap(find.text('Add'));

    await tap(find.text('On'));
    await tap(find.text('Off'));
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(50);
    await tester.pumpAndSettle();
    expect(asked, [
      '/3?02621A2B3C0F11FF=I=3',
      '/3?02621A2B3C0F1300=I=3',
      '/3?02621A2B3C0F1180=I=3',
    ]);
    expect(find.text('State unknown'), findsOneWidget);

    // The same address again is a slip.
    await tap(find.text('Add a device'));
    await tester.enterText(field('Address'), '1A2B3C');
    await tap(find.text('Add'));
    expect(find.textContaining('already'), findsOneWidget);
    await tap(find.text('Cancel'));

    await tap(find.text('Edit'));
    await tester.enterText(field('Name'), 'Landing');
    await tap(find.text('Save'));
    expect(find.text('Landing'), findsOneWidget);
    expect(store.load().single.linkedLights.single.name, 'Landing');

    await tap(find.text('Edit'));
    await tap(find.text('Remove'));
    expect(find.text('Landing'), findsNothing);
    expect(store.load().single.linkedLights, isEmpty);
  }, skip: skip);
}
