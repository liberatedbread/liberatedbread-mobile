// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The guided Wi-Fi setup page, and its section on the adopt screen. What is
// pinned: the facts a spec states as data land beside the route they belong
// to; the setup-page button opens exactly the address the spec declares and
// nothing else; the "unencrypted" sentence appears only when the spec says
// so; and nothing on the page asks for, or sends, a Wi-Fi password.

import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/adopt_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart'
    show urlOpenerProvider;
import 'package:liberated_bread_mobile/providers/wifi_setup_guide_provider.dart';
import 'package:liberated_bread_mobile/screens/adopt_device_screen.dart';
import 'package:liberated_bread_mobile/screens/wifi_setup_guide_screen.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/wifi_network_scanner.dart';

SoftApProfileDto _profile({
  String type = 'softap_http',
  String prefix = 'WLED-AP',
  String? gateway = '4.3.2.1',
  List<int> ports = const [80],
  bool? open = false,
  String? passphrase = 'Compile-time default "wled1234".',
  String? encryption = 'none',
  String? encryptionNotes,
}) => SoftApProfileDto(
  specName: 'WLED',
  methodType: type,
  ssidPrefix: prefix,
  ssidExamples: const ['WLED-AP'],
  openNetwork: open,
  gatewayIp: gateway,
  ports: Uint16List.fromList(ports),
  passphraseSource: passphrase,
  credentialEncryption: encryption,
  credentialEncryptionNotes: encryptionNotes,
);

const _steps = [
  SetupStepDto(
    action: 'Join WLED-AP using the documented passphrase',
    actor: 'user',
  ),
  SetupStepDto(
    action: 'Submit the home network SSID and passphrase.',
    actor: 'client',
    expect: 'WLED-AP disappears',
  ),
];

WifiSetupGuideEntry _entry({
  String name = 'WLED',
  List<WifiSetupRoute>? routes,
}) => WifiSetupGuideEntry(
  deviceName: name,
  manufacturer: 'Aircoookie',
  category: 'light',
  pictogram: null,
  routes:
      routes ??
      [
        WifiSetupRoute(
          methodType: 'softap_http',
          name: 'WLED-AP captive portal',
          role: 'primary',
          description: 'The board hosts its own access point.',
          steps: _steps,
          profile: _profile(),
        ),
      ],
  instructions: const SetupInstructionsDto(methods: []),
);

Future<List<Uri>> _pump(
  WidgetTester tester,
  WifiSetupGuideEntry entry, {
  bool opens = true,
}) async {
  final opened = <Uri>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        urlOpenerProvider.overrideWithValue((url) async {
          opened.add(url);
          return opens;
        }),
        wifiNetworkScannerProvider.overrideWithValue(
          WifiNetworkScanner(isSupported: false),
        ),
      ],
      child: MaterialApp(home: WifiSetupGuideScreen(entry: entry)),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the setup network as the spec states it', (tester) async {
    await _pump(tester, _entry());

    expect(find.text('WLED'), findsOneWidget);
    expect(find.text('WLED-AP captive portal'), findsOneWidget);
    expect(
      find.text('Starts with “WLED-AP” (for example WLED-AP)'),
      findsOneWidget,
    );
    expect(find.text('Compile-time default "wled1234".'), findsOneWidget);
    expect(find.text('4.3.2.1'), findsOneWidget);
  });

  testWidgets('never asks for the Wi-Fi password', (tester) async {
    await _pump(tester, _entry());
    expect(find.byType(TextField), findsNothing);
    // The facts are selectable (read-only EditableText); nothing takes input.
    expect(
      tester
          .widgetList<EditableText>(find.byType(EditableText))
          .where((e) => !e.readOnly),
      isEmpty,
    );
    expect(
      find.textContaining('does not send your Wi-Fi password'),
      findsOneWidget,
    );
  });

  testWidgets('the steps are numbered, each with what shows it worked', (
    tester,
  ) async {
    await _pump(tester, _entry());
    await _reveal(tester, find.textContaining('Submit the home network'));
    expect(
      find.text('Join WLED-AP using the documented passphrase'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Submit the home network SSID and passphrase. You should see: '
        'WLED-AP disappears',
      ),
      findsOneWidget,
    );
  });

  testWidgets('says the hand-over is unencrypted when the spec says so', (
    tester,
  ) async {
    await _pump(tester, _entry());
    expect(
      find.byKey(const ValueKey('wifi-setup-unencrypted')),
      findsOneWidget,
    );
    expect(
      find.text('Your Wi-Fi password is sent to this device unencrypted'),
      findsOneWidget,
    );
  });

  testWidgets('uses the spec\'s own account of the exposure when it has one', (
    tester,
  ) async {
    await _pump(
      tester,
      _entry(
        routes: [
          WifiSetupRoute(
            methodType: 'softap_http',
            profile: _profile(
              encryptionNotes: 'Sent as a plain HTTP form field to 4.3.2.1.',
            ),
          ),
        ],
      ),
    );
    expect(
      find.text('Sent as a plain HTTP form field to 4.3.2.1.'),
      findsOneWidget,
    );
  });

  testWidgets('says nothing about encryption when the spec is silent or '
      'names a cipher', (tester) async {
    for (final stated in [null, 'AES/CTR/NoPadding']) {
      await _pump(
        tester,
        _entry(
          routes: [
            WifiSetupRoute(
              methodType: 'softap_http',
              profile: _profile(encryption: stated),
            ),
          ],
        ),
      );
      expect(
        find.byKey(const ValueKey('wifi-setup-unencrypted')),
        findsNothing,
        reason: '$stated',
      );
    }
  });

  testWidgets('the page button opens the declared address, and only that', (
    tester,
  ) async {
    final opened = await _pump(tester, _entry());
    final button = find.byKey(const ValueKey('wifi-setup-open-page'));
    await _reveal(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('http://4.3.2.1/')]);
  });

  testWidgets('a browser that will not open says where to go by hand', (
    tester,
  ) async {
    await _pump(tester, _entry(), opens: false);
    final button = find.byKey(const ValueKey('wifi-setup-open-page'));
    await _reveal(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      find.text('Could not open a browser. Go to http://4.3.2.1/ yourself.'),
      findsOneWidget,
    );
  });

  testWidgets('no page button for a conversation that is not a web page', (
    tester,
  ) async {
    await _pump(
      tester,
      _entry(
        name: 'Kasa plug',
        routes: [
          WifiSetupRoute(
            methodType: 'softap_http',
            steps: _steps,
            profile: _profile(
              prefix: 'TP-LINK_Smart Plug',
              gateway: null,
              ports: const [9999],
              open: true,
              passphrase: null,
              encryption: null,
            ),
          ),
        ],
      ),
    );
    expect(find.byKey(const ValueKey('wifi-setup-open-page')), findsNothing);
    expect(find.text('None — it is an open network'), findsOneWidget);
  });

  testWidgets('a secured network with no stated passphrase says to look on '
      'the device', (tester) async {
    await _pump(
      tester,
      _entry(
        routes: [
          WifiSetupRoute(
            methodType: 'softap_mqtt',
            profile: _profile(
              type: 'softap_mqtt',
              prefix: 'DYSON-',
              gateway: null,
              ports: const [],
              passphrase: null,
              encryption: null,
            ),
          ),
        ],
      ),
    );
    expect(find.textContaining('Check the device’s label'), findsOneWidget);
    expect(find.byKey(const ValueKey('wifi-setup-open-page')), findsNothing);
  });

  testWidgets('a route with no setup network shows its steps and no facts', (
    tester,
  ) async {
    await _pump(
      tester,
      _entry(
        name: 'Rabbit Air',
        routes: const [
          WifiSetupRoute(
            methodType: 'wps',
            name: 'Router WPS push-button',
            steps: [
              SetupStepDto(action: 'Press WPS on the router', actor: 'user'),
            ],
          ),
        ],
      ),
    );
    expect(find.text('Router WPS push-button'), findsOneWidget);
    expect(find.text('The WPS button on your router'), findsOneWidget);
    expect(find.text('Press WPS on the router'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('wifi-setup-network-facts')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('wifi-setup-open-page')), findsNothing);
  });

  testWidgets('several ways are numbered so the choice is visible', (
    tester,
  ) async {
    await _pump(
      tester,
      _entry(
        routes: const [
          WifiSetupRoute(methodType: 'smartconfig', description: 'App route'),
          WifiSetupRoute(methodType: 'wps', description: 'Router route'),
        ],
      ),
    );
    expect(find.text('Way 1 of 2'), findsOneWidget);
    expect(find.text('Way 2 of 2'), findsOneWidget);
    expect(find.text('Set up from the maker’s app'), findsOneWidget);
  });

  testWidgets('Android gets a Wi-Fi settings button; iOS gets the words', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _pump(tester, _entry());
    expect(
      find.byKey(const ValueKey('wifi-setup-open-wifi-settings')),
      findsOneWidget,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _pump(tester, _entry());
    expect(
      find.byKey(const ValueKey('wifi-setup-open-wifi-settings')),
      findsNothing,
    );
    expect(
      find.textContaining('open the Settings app, tap Wi-Fi'),
      findsOneWidget,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('holds together at the largest text size', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          urlOpenerProvider.overrideWithValue((url) async => true),
          wifiNetworkScannerProvider.overrideWithValue(
            WifiNetworkScanner(isSupported: false),
          ),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(3.1),
            ),
            child: WifiSetupGuideScreen(entry: _entry()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('on the adopt screen', () {
    Widget wrap(
      List<WifiSetupGuideEntry> guided, {
      WifiSetupGuideEntry? near,
    }) => ProviderScope(
      overrides: [
        adoptableDevicesProvider.overrideWith((ref) async => const []),
        nearbySetupNetworkProvider.overrideWith((ref) => Stream.value(null)),
        bleAdoptableDevicesProvider.overrideWith((ref) async => const []),
        wifiSetupGuideProvider.overrideWith((ref) async => guided),
        nearbyGuidedSetupProvider.overrideWith((ref) async => near),
      ],
      child: const MaterialApp(home: AdoptDeviceScreen()),
    );

    testWidgets('lists guided devices and opens the guide', (tester) async {
      await tester.pumpWidget(wrap([_entry(), _entry(name: 'ZZ Other')]));
      await tester.pumpAndSettle();

      await _reveal(tester, find.text('WLED'));
      expect(find.text('Follow a guide'), findsOneWidget);
      expect(
        find.text('Aircoookie · Its own setup network, then a setup page'),
        findsWidgets,
      );

      await tester.tap(find.text('WLED'));
      await tester.pumpAndSettle();
      expect(find.byType(WifiSetupGuideScreen), findsOneWidget);
      expect(find.text('WLED-AP captive portal'), findsOneWidget);
    });

    testWidgets('the one whose setup network is in range goes first', (
      tester,
    ) async {
      final other = _entry(name: 'AAA First by name');
      final wled = _entry();
      await tester.pumpWidget(wrap([other, wled], near: wled));
      await tester.pumpAndSettle();

      await _reveal(tester, find.text('Its setup network is in range now'));
      final nearY = tester.getTopLeft(find.text('WLED')).dy;
      await _reveal(tester, find.text('AAA First by name'));
      // Same list, so compare within one frame.
      expect(
        tester.getTopLeft(find.text('AAA First by name')).dy,
        greaterThan(tester.getTopLeft(find.text('WLED')).dy),
      );
      expect(nearY, isNotNull);
    });

    testWidgets('no section at all when the catalogue has none', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(const []));
      await tester.pumpAndSettle();
      expect(find.text('Follow a guide'), findsNothing);
    });
  });
}
