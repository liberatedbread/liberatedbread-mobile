// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The shell's two platform-shaped decisions: whether there is a USB tab at
// all, and whether the tabs sit in a bottom bar or a rail.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/classic_link_provider.dart';
import 'package:liberated_bread_mobile/services/classic_link_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/serial_port_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/screens/groups_screen.dart';
import 'package:liberated_bread_mobile/screens/home_shell.dart';
import 'package:liberated_bread_mobile/screens/radio_screen.dart';
import 'package:liberated_bread_mobile/screens/saved_devices_screen.dart';
import 'package:liberated_bread_mobile/screens/scan_screen.dart';
import 'package:liberated_bread_mobile/screens/usb_scan_screen.dart';
import 'package:liberated_bread_mobile/services/serial_port_service.dart';
import 'package:liberated_bread_mobile/services/unsupported_serial_port_service.dart';
import 'package:liberated_bread_mobile/widgets/app_settings_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_serial_ports.dart';
import '../fakes/in_memory_settings_store.dart';

late SharedPreferences _prefs;

const _noSerial = UnsupportedSerialPortService(
  UnsupportedSerialPortService.iosReason,
);

Widget _shell(SerialPortService serial) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(FakeBleService()),
    sharedPreferencesProvider.overrideWithValue(_prefs),
    serialPortServiceProvider.overrideWithValue(serial),
    // The host's own paired devices are no business of a test.
    classicLinkServiceProvider.overrideWithValue(
      const ClassicLinkService.unavailable('no'),
    ),
    prefsSettingsStoreProvider.overrideWith(
      (ref) async => InMemorySettingsStore(),
    ),
    settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
  ],
  child: const MaterialApp(home: HomeShell()),
);

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// The tab whose screen is showing: the IndexedStack keeps the rest
/// offstage.
Finder _onstage(Type screen) => find.byType(screen);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  group('the USB tab', () {
    testWidgets('is there where a cable can be used', (tester) async {
      await tester.pumpWidget(_shell(FakeSerialPorts()));
      await tester.pump();

      expect(find.byType(NavigationDestination), findsNWidgets(6));
      expect(find.text('USB'), findsOneWidget);
    });

    testWidgets('is left out where no cable can be used (iPhone)', (
      tester,
    ) async {
      // It could only ever say "no programming cables here": a sixth of the
      // bar for a screen with nothing to do.
      await tester.pumpWidget(_shell(_noSerial));
      await tester.pump();

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('USB'), findsNothing);
      expect(find.byType(UsbScanScreen, skipOffstage: false), findsNothing);
      for (final label in ['Nearby', 'Saved', 'Groups', 'Wi-Fi', 'Radio']) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('leaving it out does not shift which screen a tab opens', (
      tester,
    ) async {
      // The tabs used to be addressed by position, and Radio was position 5.
      await tester.pumpWidget(_shell(_noSerial));
      await tester.pump();

      await tester.tap(find.text('Radio'));
      await tester.pumpAndSettle();
      expect(_onstage(RadioScreen), findsOneWidget);
      expect(_onstage(ScanScreen), findsNothing);

      await tester.tap(find.text('Groups'));
      await tester.pumpAndSettle();
      expect(_onstage(GroupsScreen), findsOneWidget);

      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      expect(_onstage(SavedDevicesScreen), findsOneWidget);
    });

    testWidgets('the Radio tab says what to use instead of a cable', (
      tester,
    ) async {
      await tester.pumpWidget(_shell(_noSerial));
      await tester.pump();
      await tester.tap(find.text('Radio'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('USB programming cables aren\'t available'),
        findsOneWidget,
      );
      expect(find.textContaining('own Bluetooth'), findsOneWidget);
    });

    testWidgets('…and says nothing of the kind where the USB tab exists', (
      tester,
    ) async {
      await tester.pumpWidget(_shell(FakeSerialPorts()));
      await tester.pump();
      await tester.tap(find.text('Radio'));
      await tester.pumpAndSettle();

      expect(find.textContaining('USB programming cables'), findsNothing);
    });
  });

  testWidgets('the app-wide menu is on tabs other than Nearby', (tester) async {
    // Spec packs, diagnostics, Home Assistant and About used to hang off the
    // Nearby tab alone.
    await tester.pumpWidget(_shell(FakeSerialPorts()));
    await tester.pump();

    for (final tab in ['Saved', 'USB', 'Radio']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(
        find.byType(AppSettingsMenuButton),
        findsOneWidget,
        reason: 'the $tab tab has no way to the app-wide screens',
      );
    }

    await tester.tap(find.byType(AppSettingsMenuButton));
    await tester.pumpAndSettle();
    for (final entry in AppSettingsDestination.values) {
      expect(
        find.text(entry.label),
        // Hidden until the app can drive a UV printer.
        entry == AppSettingsDestination.uvStudio
            ? findsNothing
            : findsOneWidget,
      );
    }
  });

  group('on a wide window', () {
    testWidgets('a phone keeps the bottom bar', (tester) async {
      _size(tester, const Size(390, 844));
      await tester.pumpWidget(_shell(FakeSerialPorts()));
      await tester.pump();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      // Unconstrained: the content is the phone's full width.
      expect(tester.getSize(find.byType(ScanScreen)).width, 390);
    });

    testWidgets('a tablet gets a rail and a readable column', (tester) async {
      // An 11-inch iPad in landscape.
      _size(tester, const Size(1194, 834));
      await tester.pumpWidget(_shell(FakeSerialPorts()));
      await tester.pump();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(
        tester.getSize(find.byType(ScanScreen)).width,
        HomeShell.maxContentWidth,
      );
      // Centred in what the rail leaves.
      final rail = tester.getRect(find.byType(NavigationRail));
      final content = tester.getRect(find.byType(ScanScreen));
      expect(
        content.left - rail.right,
        closeTo(1194 - content.right, 2),
        reason: 'equal margins either side of the column',
      );
    });

    testWidgets('the rail switches tabs', (tester) async {
      _size(tester, const Size(1194, 834));
      await tester.pumpWidget(_shell(FakeSerialPorts()));
      await tester.pump();

      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      expect(_onstage(SavedDevicesScreen), findsOneWidget);
      expect(find.text('No saved devices yet'), findsOneWidget);
    });

    testWidgets('the rail leaves USB out where the bar would', (tester) async {
      _size(tester, const Size(1194, 834));
      await tester.pumpWidget(_shell(_noSerial));
      await tester.pump();

      expect(
        tester.widget<NavigationRail>(find.byType(NavigationRail)).destinations,
        hasLength(5),
      );
      expect(find.text('USB'), findsNothing);
    });

    testWidgets('turning the tablet keeps the tab and its state', (
      tester,
    ) async {
      _size(tester, const Size(1194, 834));
      await tester.pumpWidget(_shell(FakeSerialPorts()));
      await tester.pump();
      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      final before = tester.state(find.byType(ScanScreen, skipOffstage: false));

      // Narrower than the rail's threshold: back to the bottom bar.
      tester.view.physicalSize = const Size(800, 1194);
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(_onstage(SavedDevicesScreen), findsOneWidget);
      expect(
        tester.state(find.byType(ScanScreen, skipOffstage: false)),
        same(before),
        reason: 'a rotation must not restart the scan tab from scratch',
      );
    });
  });
}
