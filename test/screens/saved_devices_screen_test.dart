// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/value_format.dart'
    show relativeTime;
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_radio_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_choice_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/printer_provider.dart';
import 'package:liberated_bread_mobile/screens/print_label_screen.dart';
import 'package:liberated_bread_mobile/services/device_credential_store.dart';
import 'package:liberated_bread_mobile/services/ble_credentials.dart';
import 'package:liberated_bread_mobile/services/saved_device_store.dart';
import 'package:liberated_bread_mobile/screens/roomba_transport_screen.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/screens/radio_device_screen.dart';
import 'package:liberated_bread_mobile/screens/saved_devices_screen.dart';
import 'package:liberated_bread_mobile/services/hub_credential_store.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_key_store.dart';
import 'package:liberated_bread_mobile/services/roomba_credential_store.dart';
import 'package:liberated_bread_mobile/services/panel_resolution_cache.dart';
import 'package:liberated_bread_mobile/services/settings_store.dart';
import 'package:liberated_bread_mobile/services/spec_choice_store.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';
import '../helpers/surface.dart';
import '../helpers/spec_dtos.dart';

late SharedPreferences _prefs;

Widget _wrap({List<SavedPrinter>? printers}) => ProviderScope(
  overrides: [
    if (printers != null)
      savedPrintersProvider.overrideWith((ref) async => printers),
    bleServiceProvider.overrideWithValue(FakeBleService()),
    sharedPreferencesProvider.overrideWithValue(_prefs),
    // Forget now clears the Roomba and Rabbit Air secrets too, and the
    // real store behind them is the keychain plugin, whose platform
    // channel never answers in a widget test — the forget would hang.
    settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
    // The radio screen a saved radio opens reads the Radio tab's model.
    prefsSettingsStoreProvider.overrideWith(
      (ref) async => InMemorySettingsStore(),
    ),
  ],
  child: const MaterialApp(home: SavedDevicesScreen()),
);

Future<void> _seed(String json) async {
  SharedPreferences.setMockInitialValues({'saved_devices_v1': json});
  _prefs = await SharedPreferences.getInstance();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  testWidgets('an empty pane explains how devices get here', (tester) async {
    // The pane is reachable from the bottom bar before anything is paired, so
    // it has to say something more useful than being blank.
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(find.text('No saved devices yet'), findsOneWidget);
    expect(find.textContaining('Nearby tab'), findsOneWidget);
  });

  testWidgets('lists a previously paired device', (tester) async {
    await _seed(
      '[{"id":"aa","name":"Probe One","lastSeen":"2026-07-30T12:00:00.000"}]',
    );

    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    // "Saved" under a "Bluetooth" header, never "Paired": most were only
    // ever connected to, and an iPhone never pairs anything.
    expect(find.text('Bluetooth'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Paired'), findsNothing);
    expect(find.text('Probe One'), findsOneWidget);
  });

  group('a saved id on its row', () {
    test('a MAC is shown whole, a CoreBluetooth UUID by its last four', () {
      expect(savedIdLabel('AA:BB:CC:DD:EE:01'), 'AA:BB:CC:DD:EE:01');
      expect(savedIdLabel('6f1c2d3e-4a5b-4c6d-8e9f-0a1b2c3d4e5f'), 'ID …4E5F');
      // Not UUID-shaped: left alone.
      expect(savedIdLabel('aa'), 'aa');
    });

    testWidgets('the 36-character UUID never reaches the screen', (
      tester,
    ) async {
      const uuid = '6F1C2D3E-4A5B-4C6D-8E9F-0A1B2C3D4E5F';
      await _seed(
        '[{"id":"$uuid","name":"Probe One",'
        '"lastSeen":"2026-07-30T12:00:00.000"}]',
      );
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      expect(find.textContaining(uuid), findsNothing);
      expect(find.text('ID …4E5F'), findsOneWidget);
    });
  });

  group('undo', () {
    testWidgets('puts a forgotten Bluetooth device back, groups and all', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'saved_devices_v1':
            '[{"id":"aa","name":"Probe One",'
            '"lastSeen":"2026-07-30T12:00:00.000"}]',
        'device_groups_v1':
            '[{"id":"g1","name":"Room","deviceIds":["aa","bb"]}]',
      });
      _prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SavedDevicesScreen)),
        listen: false,
      );
      await container.read(specChoicesProvider.notifier).choose('aa', 'A|B');

      await tester.tap(find.byTooltip('Forget Probe One'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();
      expect(find.text('Probe One'), findsNothing);
      expect(container.read(deviceGroupsProvider).single.deviceIds, ['bb']);
      expect(container.read(specChoicesProvider), isEmpty);

      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();

      expect(find.text('Probe One'), findsOneWidget);
      expect(
        container.read(deviceGroupsProvider).single.deviceIds,
        ['aa', 'bb'],
        reason: 'back in its group, in its old place',
      );
      expect(container.read(specChoicesProvider), {'aa': 'A|B'});
    });

    testWidgets('the snack bar still goes away by itself', (tester) async {
      await _seed(
        '[{"id":"aa","name":"Probe One","lastSeen":"2026-07-30T12:00:00.000"}]',
      );
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Forget Probe One'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();
      expect(find.text('Removed Probe One'), findsOneWidget);

      // A snack bar with an action otherwise stays until dismissed, and
      // this one sits over the tab bar.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Removed Probe One'), findsNothing);
    });

    testWidgets('is not offered for a Bluetooth device that held a key', (
      tester,
    ) async {
      // A Rabbit Air driven over BLE files its key under the BLE id, and
      // forgetting the device deletes it. A row that came back without the
      // key would look restored and not work.
      await _seed(
        '[{"id":"aa","name":"Purifier","lastSeen":"2026-07-30T12:00:00.000"}]',
      );
      final store = InMemorySettingsStore();
      await RabbitAirKeyStore(
        store,
      ).saveUserKey('ble-aa', '00112233445566778899aabbccddeeff');
      final padlock = DeviceCredentialStore(store);
      await padlock.save(bleCredentialIdentity('aa'), 'password', '0102');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(FakeBleService()),
            sharedPreferencesProvider.overrideWithValue(_prefs),
            settingsStoreProvider.overrideWithValue(store),
          ],
          child: const MaterialApp(home: SavedDevicesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Forget Purifier'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();

      expect(find.text('Removed Purifier'), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
      expect(await RabbitAirKeyStore(store).userKey('ble-aa'), isNull);
      expect(await padlock.credentials(bleCredentialIdentity('aa')), isEmpty);
    });

    /// A saved Hue bridge with a pairing on file, mounted.
    Future<InMemorySettingsStore> pumpBridge(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'saved_network_devices_v1':
            '[{"id":"h1","name":"Hue Bridge",'
            '"lastSeen":"2026-07-30T12:00:00.000","host":"192.168.1.32",'
            '"txt":{"bridgeid":"001788fffe123456"}}]',
        'device_groups_v1':
            '[{"id":"g1","name":"Lounge","deviceIds":["x","net:h1","y"]}]',
      });
      _prefs = await SharedPreferences.getInstance();
      final store = InMemorySettingsStore();
      await tester.runAsync(
        () => HubCredentialStore(store).saveCredentials(
          '001788FFFE123456',
          const HubCredentials(username: 'whitelist-user', clientKey: 'ab12'),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(FakeBleService()),
            sharedPreferencesProvider.overrideWithValue(_prefs),
            settingsStoreProvider.overrideWithValue(store),
          ],
          child: const MaterialApp(home: SavedDevicesScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Forget Hue Bridge'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();
      return store;
    }

    Iterable<String> hubKeys(InMemorySettingsStore store) =>
        store.values.keys.where((k) => k.startsWith('hub.'));

    testWidgets('brings a Wi-Fi device back with its pairing, because the '
        'secrets wait for the bar to go', (tester) async {
      // A forgotten Wi-Fi device loses its stored password and certificate
      // pin, and nothing can put those back once deleted. So they are not
      // deleted until the chance to undo has passed.
      final store = await pumpBridge(tester);

      expect(find.text('Removed Hue Bridge'), findsOneWidget);
      // Gone from the list at once…
      expect(find.byTooltip('Forget Hue Bridge'), findsNothing);
      // …with the pairing still on file while Undo is on offer.
      expect(hubKeys(store), isNotEmpty);

      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Forget Hue Bridge'), findsOneWidget);
      expect(hubKeys(store), isNotEmpty);
      // Back in its group, where it was.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SavedDevicesScreen)),
      );
      expect(container.read(deviceGroupsProvider).single.deviceIds, [
        'x',
        'net:h1',
        'y',
      ]);
      // And the bar closing after an Undo forgets nothing.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(hubKeys(store), isNotEmpty);
    });

    testWidgets('left alone, the secrets go when the bar does', (tester) async {
      final store = await pumpBridge(tester);
      expect(hubKeys(store), isNotEmpty);

      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();

      expect(find.text('Removed Hue Bridge'), findsNothing);
      expect(hubKeys(store), isEmpty);
      expect(find.byTooltip('Forget Hue Bridge'), findsNothing);
    });

    testWidgets('leaving the app finishes the forget at once', (tester) async {
      // A backgrounded app may never run again; the delay must not become
      // a way for a forgotten device's password to stay on the phone.
      final store = await pumpBridge(tester);
      expect(hubKeys(store), isNotEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump();
      expect(hubKeys(store), isEmpty);

      // Undo, pressed on the way back, is too late and says nothing false:
      // the row stays gone.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      if (find.byType(SnackBarAction).evaluate().isNotEmpty) {
        await tester.tap(find.byType(SnackBarAction));
        await tester.pumpAndSettle();
      }
      expect(find.byTooltip('Forget Hue Bridge'), findsNothing);
      expect(hubKeys(store), isEmpty);
    });
  });

  group('rename', () {
    Future<void> seedAll() async {
      SharedPreferences.setMockInitialValues({
        'saved_devices_v1':
            '[{"id":"aa","name":"LED-1","lastSeen":"2026-07-30T12:00:00.000"}]',
        'saved_network_devices_v1':
            '[{"id":"n1","name":"Smart Plug","host":"10.0.0.5",'
            '"lastSeen":"2026-07-30T12:00:00.000"}]',
        'saved_radios_v1':
            '[{"transport":"ble","id":"bb","name":"UV-5R Mini",'
            '"lastSeen":"2026-07-30T12:00:00.000"}]',
      });
      _prefs = await SharedPreferences.getInstance();
    }

    for (final own in ['LED-1', 'Smart Plug', 'UV-5R Mini']) {
      testWidgets('names "$own", and gives its own name back', (tester) async {
        useSurface(tester, const Size(800, 1600));
        await seedAll();
        await tester.pumpWidget(_wrap());
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Rename $own'));
        await tester.pumpAndSettle();
        expect(find.text("Use the device's own name"), findsNothing);
        await tester.enterText(find.byType(TextField), ' Kitchen ');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(find.text('Kitchen'), findsOneWidget);
        expect(find.text(own), findsOneWidget, reason: 'kept underneath');
        expect(find.byTooltip('Forget Kitchen'), findsOneWidget);

        await tester.tap(find.byTooltip('Rename Kitchen'));
        await tester.pumpAndSettle();
        await tester.tap(find.text("Use the device's own name"));
        await tester.pumpAndSettle();
        expect(find.text('Kitchen'), findsNothing);
        expect(find.byTooltip('Rename $own'), findsOneWidget);
      });
    }

    testWidgets('a cancelled rename changes nothing', (tester) async {
      await seedAll();
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Rename LED-1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Kitchen');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('LED-1'), findsOneWidget);
      expect(find.text('Kitchen'), findsNothing);
    });

    testWidgets('Undo brings a forgotten device back under its new name', (
      tester,
    ) async {
      await _seed(
        '[{"id":"aa","name":"LED-1","label":"Kitchen",'
        '"lastSeen":"2026-07-30T12:00:00.000"}]',
      );
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Forget Kitchen'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();
      expect(find.text('Removed Kitchen'), findsOneWidget);
      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Forget Kitchen'), findsOneWidget);
    });
  });

  testWidgets('a saved Wi-Fi device that cannot be opened says why', (
    tester,
  ) async {
    // No spec key resolves to controls here, which is what a removed
    // definition pack leaves behind. The row used to sit greyed and inert.
    SharedPreferences.setMockInitialValues({
      'saved_network_devices_v1':
          '[{"id":"n1","name":"Old Plug",'
          '"lastSeen":"2026-07-30T12:00:00.000","host":"192.168.1.40"}]',
    });
    _prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(find.textContaining(noControlsLabel), findsOneWidget);

    await tester.tap(find.text('Old Plug'));
    await tester.pump();
    expect(find.text(noControlsReason), findsOneWidget);
  });

  testWidgets('forgetting a device removes it and says so', (tester) async {
    await _seed(
      '[{"id":"aa","name":"Probe One","lastSeen":"2026-07-30T12:00:00.000"}]',
    );

    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Forget Probe One'));
    await tester.pumpAndSettle();
    // Nothing happens until the dialog is answered.
    expect(find.text('Forget Probe One?'), findsOneWidget);
    expect(find.text('Removed Probe One'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
    await tester.pumpAndSettle();

    expect(find.text('Probe One'), findsNothing);
    expect(find.text('Removed Probe One'), findsOneWidget);
    expect(find.text('No saved devices yet'), findsOneWidget);
  });

  testWidgets('a forget that is cancelled leaves the device and its groups', (
    tester,
  ) async {
    // Regression. The close icon used to act on the first tap: it sits on the
    // trailing edge of a row whose whole surface is the reconnect target, and
    // what it does (for a Wi-Fi device: the stored password, the certificate
    // pin, the group memberships) has no undo. Every other destructive flow
    // in the app confirms first; this one must too.
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1':
          '[{"id":"aa","name":"Probe One","lastSeen":"2026-07-30T12:00:00.000"}]',
      'device_groups_v1': '[{"id":"g1","name":"Room","deviceIds":["aa","bb"]}]',
    });
    _prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SavedDevicesScreen)),
      listen: false,
    );

    await tester.tap(find.byTooltip('Forget Probe One'));
    await tester.pumpAndSettle();
    expect(find.text('Forget Probe One?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Probe One'), findsOneWidget);
    expect(find.text('Removed Probe One'), findsNothing);
    expect(container.read(deviceGroupsProvider).single.deviceIds, ['aa', 'bb']);
    expect(container.read(savedDevicesProvider).map((d) => d.id), ['aa']);
  });

  testWidgets('a device saved without a name still has a title', (
    tester,
  ) async {
    await _seed('[{"id":"aa","name":"","lastSeen":"2026-07-30T12:00:00.000"}]');

    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    expect(find.text('Unknown device'), findsOneWidget);
  });

  testWidgets('forgetting a device prunes it from stored groups', (
    tester,
  ) async {
    // Without the prune, the membership lies dormant and silently restores
    // itself the moment the same device is saved again.
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1':
          '[{"id":"aa","name":"Probe One","lastSeen":"2026-07-30T12:00:00.000"}]',
      'device_groups_v1': '[{"id":"g1","name":"Room","deviceIds":["aa","bb"]}]',
    });
    _prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SavedDevicesScreen)),
      listen: false,
    );

    await tester.tap(find.byTooltip('Forget Probe One'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
    await tester.pumpAndSettle();

    expect(container.read(deviceGroupsProvider).single.deviceIds, ['bb']);
  });

  testWidgets('forgetting a device drops the preferences kept under its id', (
    tester,
  ) async {
    // R-063: these are keyed by the device id, and a re-saved device gets the
    // same id, so a spec choice the user removed the device BECAUSE of came
    // straight back — along with its LED designs and remembered panel size —
    // with nothing on screen to explain it.
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1':
          '[{"id":"aa","name":"Probe One","lastSeen":"2026-07-30T12:00:00.000"}]',
      'spec_choices_v1': '{"aa":"Wrong Bulb|Acme","bb":"Right Bulb|Acme"}',
      'saved_designs_v1:aa': '[{"cid":1,"name":"Heart"}]',
      'panel_res_aa': '16x16',
    });
    _prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SavedDevicesScreen)),
      listen: false,
    );
    // Read before the forget, so the notifier holds the choice in memory —
    // as it does in a session that has matched the device.
    expect(container.read(specChoicesProvider), contains('aa'));

    await tester.tap(find.byTooltip('Forget Probe One'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
    await tester.pumpAndSettle();

    expect(SpecChoiceStore(_prefs).load(), {'bb': 'Right Bulb|Acme'});
    // And the copy the matcher actually reads: clearing only the stored one
    // let the device, re-added in the same session, come back on the spec
    // it was removed over.
    expect(container.read(specChoicesProvider), {'bb': 'Right Bulb|Acme'});
    expect(_prefs.getString('saved_designs_v1:aa'), isNull);
    expect(PanelResolutionCache(_prefs).get('aa'), isNull);
  });

  // forgetNetworkDevice took the hub store and bridgeid, but this screen
  // passed neither, so Remove left a Hue bridge's whitelist username, client
  // key, TLS pin and scheme behind while saying "Removed".
  testWidgets('removing a saved Hue bridge clears its pairing', (tester) async {
    SharedPreferences.setMockInitialValues({
      'saved_network_devices_v1':
          '[{"id":"h1","name":"Hue Bridge","lastSeen":"2026-07-30T12:00:00.000",'
          '"host":"192.168.1.32","txt":{"bridgeid":"001788fffe123456"}}]',
    });
    _prefs = await SharedPreferences.getInstance();
    final store = InMemorySettingsStore();
    final hub = HubCredentialStore(store);
    await tester.runAsync(() async {
      await hub.saveCredentials(
        '001788FFFE123456',
        const HubCredentials(username: 'whitelist-user', clientKey: 'ab12'),
      );
      await hub.saveCertPin('001788FFFE123456', 'AABB');
      await hub.saveScheme('001788FFFE123456', 'https');
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(FakeBleService()),
          sharedPreferencesProvider.overrideWithValue(_prefs),
          settingsStoreProvider.overrideWithValue(store),
        ],
        child: const MaterialApp(home: SavedDevicesScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Forget Hue Bridge'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
    await tester.pumpAndSettle();

    expect(find.text('Removed Hue Bridge'), findsOneWidget);
    // The pairing goes when the bar (and its Undo) does.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(
      store.values.keys.where((k) => k.startsWith('hub.')),
      isEmpty,
      reason: 'username, client key, pin and scheme all go with the bridge',
    );
  });

  group('relativeTime', () {
    test('reads as a relative time until that stops being useful', () {
      final now = DateTime.now();
      expect(relativeTime(now), 'Just now');
      expect(relativeTime(now.subtract(const Duration(minutes: 5))), '5m ago');
      expect(relativeTime(now.subtract(const Duration(hours: 3))), '3h ago');
      expect(relativeTime(now.subtract(const Duration(days: 2))), '2d ago');
      // Past a week "42d ago" tells you less than a date does.
      expect(relativeTime(DateTime(2026, 1, 2)), '2026-01-02');
    });
  });

  // R-093: the transport chooser was unreachable — its only caller passed no
  // credentials, so the direct and rest980 sections could never draw, and the
  // rest980 client's "clear the server address in this robot's settings"
  // pointed at a setting with no UI. A saved robot now carries the entry.
  group('a saved Roomba can be re-pointed', () {
    const blid = 'ABC123';
    const roombaSpec = 'Roomba|iRobot';

    Widget wrapRoomba({
      required SettingsStore store,
      String manufacturer = 'iRobot',
    }) => ProviderScope(
      overrides: [
        bleServiceProvider.overrideWithValue(FakeBleService()),
        sharedPreferencesProvider.overrideWithValue(_prefs),
        settingsStoreProvider.overrideWithValue(store),
        specCodecProvider.overrideWithValue(
          FakeSpecCodec(
            networkEntities: (_) => const [
              NetworkEntityDto(
                isInstanced: false,
                name: 'Vacuum',
                platform: 'vacuum',
                stateCommand: 'state',
                options: [],
                actions: [],
              ),
            ],
            networkCapabilitiesResult: const NetworkCapabilitiesDto(
              protocolHandler: 'roomba_mqtt',
              tlsSelfSigned: true,
              advertisedPortUnreliable: false,
              mqttClientIdGenerated: true,
            ),
          ),
        ),
        specCatalogueProvider.overrideWith(
          (ref) async =>
              FallbackSpecCatalogue.fromParsed(ref.watch(specCodecProvider), [
                (
                  spec: testDeviceSpec(
                    deviceName: 'Roomba',
                    manufacturer: manufacturer,
                    manufacturerStatus: 'active',
                    protocol: 'wifi',
                    defaultPort: null,
                  ),
                  yaml: 'roomba-yaml',
                ),
              ]),
        ),
      ],
      child: const MaterialApp(home: SavedDevicesScreen()),
    );

    Future<void> seedRobot({String specKey = roombaSpec}) async {
      SharedPreferences.setMockInitialValues({
        'saved_network_devices_v1':
            '[{"id":"r1","name":"Dusty","lastSeen":"2026-07-30T12:00:00.000",'
            '"host":"192.168.1.40","txt":{"blid":"$blid"},'
            '"specKey":"$specKey"}]',
      });
      _prefs = await SharedPreferences.getInstance();
    }

    testWidgets('opens the transport chooser with the stored password', (
      tester,
    ) async {
      await seedRobot();
      final store = InMemorySettingsStore();
      await RoombaCredentialStore(
        store,
      ).save(const RoombaCredentials(blid: blid, password: ':1:9:secret'));

      await tester.pumpWidget(wrapRoomba(store: store));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More for Dusty'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('How to reach this robot'));
      await tester.pumpAndSettle();

      expect(find.byType(RoombaTransportScreen), findsOneWidget);
      // With credentials in hand all three paths are offered — the two that
      // need the local password included.
      expect(find.text('Straight at the robot'), findsOneWidget);
    });

    testWidgets('says so when the robot has no password on this phone', (
      tester,
    ) async {
      // Nothing usable stored: a chooser whose every path needs a password
      // would not say that.
      await seedRobot();

      await tester.pumpWidget(wrapRoomba(store: InMemorySettingsStore()));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More for Dusty'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('How to reach this robot'));
      await tester.pumpAndSettle();

      expect(find.byType(RoombaTransportScreen), findsNothing);
      // It used to say "can only be reached through Home Assistant" — the
      // one path a robot with no HA entity stored does not have.
      expect(find.textContaining('Home Assistant'), findsOneWidget);
      expect(find.textContaining('only be reached through'), findsNothing);
      expect(find.textContaining('Tap it to set it up'), findsOneWidget);
    });

    // A robot adopted through Home Assistant is stored with an entity and no
    // password. It reaches the chooser, but before the fix the chooser drew
    // the direct card for it, and tapping it cleared the entity and left the
    // robot un-adopted.
    testWidgets('an HA-adopted robot reaches the chooser with only HA', (
      tester,
    ) async {
      await seedRobot();
      final store = InMemorySettingsStore();
      await RoombaCredentialStore(store).save(
        const RoombaCredentials(
          blid: blid,
          password: '',
          haEntityId: 'vacuum.dusty',
        ),
      );

      await tester.pumpWidget(wrapRoomba(store: store));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More for Dusty'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('How to reach this robot'));
      await tester.pumpAndSettle();

      expect(find.byType(RoombaTransportScreen), findsOneWidget);
      expect(find.text('Straight at the robot'), findsNothing);
      expect(find.text('A rest980 server'), findsNothing);
    });

    // The row split its spec key by hand and demanded exactly two parts, so
    // a manufacturer containing `|` resolved no controls: the row was
    // disabled and the robot lost its transport action, with no error.
    testWidgets('a manufacturer with a bar in it still resolves controls', (
      tester,
    ) async {
      await seedRobot(specKey: 'Roomba|iRobot|Labs');

      await tester.pumpWidget(
        wrapRoomba(store: InMemorySettingsStore(), manufacturer: 'iRobot|Labs'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More for Dusty'));
      await tester.pumpAndSettle();
      expect(find.text('How to reach this robot'), findsOneWidget);
    });

    testWidgets('a device that is not a robot has no such action', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'saved_network_devices_v1':
            '[{"id":"p1","name":"Desk Lamp","lastSeen":"2026-07-30T12:00:00.000",'
            '"host":"192.168.1.41"}]',
      });
      _prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(wrapRoomba(store: InMemorySettingsStore()));
      await tester.pumpAndSettle();

      // Rename alone, so no menu for it to be hiding in.
      expect(find.byTooltip('Rename Desk Lamp'), findsOneWidget);
      expect(find.byTooltip('How to reach this robot'), findsNothing);
    });
  });

  group('radios', () {
    Future<void> seedRadios(String json) async {
      SharedPreferences.setMockInitialValues({'saved_radios_v1': json});
      _prefs = await SharedPreferences.getInstance();
    }

    const oneRadio =
        '[{"transport":"ble","id":"AA:BB","name":"Base radio",'
        '"lastSeen":"2026-09-01T12:00:00.000","radioProfileId":"uv-5r-mini"}]';

    testWidgets('a saved radio is listed with its model and its link', (
      tester,
    ) async {
      await seedRadios(oneRadio);
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      expect(find.text('Radios'), findsOneWidget);
      expect(find.text('Base radio'), findsOneWidget);
      expect(find.text('Baofeng UV-5R Mini'), findsOneWidget);
      expect(find.text('Bluetooth · AA:BB'), findsOneWidget);
      expect(find.text('No saved devices yet'), findsNothing);
    });

    testWidgets('opening one goes to the radio screen, on its model', (
      tester,
    ) async {
      await seedRadios(oneRadio);
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Base radio'));
      await tester.pumpAndSettle();

      final screen = tester.widget<RadioDeviceScreen>(
        find.byType(RadioDeviceScreen),
      );
      expect(screen.target.id, 'AA:BB');
      expect(screen.initialProfile?.id, 'uv-5r-mini');
    });

    testWidgets('forgetting one removes it and says so', (tester) async {
      await seedRadios(oneRadio);
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Forget Base radio'));
      await tester.pumpAndSettle();
      // Regression: the radio row was the one forget that acted on the
      // first tap of its close icon.
      expect(find.text('Forget Base radio?'), findsOneWidget);
      expect(find.text('Removed Base radio'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();

      expect(find.text('Base radio'), findsNothing);
      expect(find.text('Removed Base radio'), findsOneWidget);
      expect(find.text('No saved devices yet'), findsOneWidget);

      // The record is all a forgotten radio loses, so Undo is exact.
      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Base radio'), findsOneWidget);
      expect(find.text('Baofeng UV-5R Mini'), findsOneWidget);
    });

    testWidgets('a cancelled forget leaves it saved', (tester) async {
      await seedRadios(oneRadio);
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Forget Base radio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Base radio'), findsOneWidget);
      expect(find.text('Removed Base radio'), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SavedDevicesScreen)),
        listen: false,
      );
      expect(container.read(savedRadiosProvider), hasLength(1));
    });
  });

  group('asset labels', () {
    final printer = SavedPrinter(
      name: 'Label Cat',
      specYaml: 'cat-yaml',
      raster: const RasterPrintDto(
        handler: 'cat_printer',
        transport: 'ble_write_plan',
        encodable: true,
        dpi: 203,
        dpiAssumed: false,
        printableDots: 384,
        media: [],
        variants: [],
        hardwareTested: true,
      ),
      ble: SavedDevice(
        id: 'cc',
        name: 'Label Cat',
        lastSeen: DateTime(2026, 7, 30),
      ),
    );

    testWidgets('no label action until there is a printer to use', (
      tester,
    ) async {
      await _seed(
        '[{"id":"aa","name":"Probe One","lastSeen":"2026-07-30T12:00:00.000"}]',
      );
      await tester.pumpWidget(_wrap(printers: const []));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Print a label for Probe One'), findsNothing);
    });

    testWidgets('a saved printer puts the device on a label', (tester) async {
      useSurface(tester, const Size(800, 2400));
      await _seed(
        '[{"id":"aa:bb","name":"Probe One","lastSeen":"2026-07-30T12:00:00.000"}]',
      );
      await tester.pumpWidget(_wrap(printers: [printer]));
      await tester.pumpAndSettle();

      // Beside Rename, so the two share a menu.
      await tester.tap(find.byTooltip('More for Probe One'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Print a label for Probe One'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // One printer: no picker, straight to the composer, prefilled.
      expect(find.byType(PrintLabelScreen), findsOneWidget);
      expect(find.text('Label Cat'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Probe One'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'aa:bb'), findsWidgets);
    });
  });
}
