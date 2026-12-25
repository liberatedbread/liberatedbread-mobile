// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_target.dart';
import 'package:liberated_bread_mobile/providers/classic_link_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_programmer_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/serial_port_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/screens/radio_device_screen.dart';
import 'package:liberated_bread_mobile/screens/serial_terminal_screen.dart';
import 'package:liberated_bread_mobile/screens/usb_scan_screen.dart';
import 'package:liberated_bread_mobile/services/classic_link_service.dart';
import 'package:liberated_bread_mobile/services/serial_port_service.dart';
import 'package:liberated_bread_mobile/services/unsupported_serial_port_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_classic_links.dart';
import '../fakes/fake_codeplug_backup_store.dart';
import '../fakes/fake_radio_programmer.dart';
import '../fakes/fake_serial_ports.dart';
import '../fakes/in_memory_settings_store.dart';

late SharedPreferences _prefs;

const _ch340 = SerialPortInfo(
  id: '/dev/ttyUSB0',
  name: '/dev/ttyUSB0',
  vendorId: 0x1A86,
  productId: 0x7523,
  manufacturer: 'QinHeng',
);

const _pl2303 = SerialPortInfo(
  id: '/dev/ttyUSB1',
  name: '/dev/ttyUSB1',
  vendorId: 0x067B,
  productId: 0x2303,
);

Widget _wrap(
  SerialPortService ports, {
  bool active = true,
  double textScale = 1,
  ClassicLinkService links = const ClassicLinkService.unavailable('no'),
}) => ProviderScope(
  overrides: [
    serialPortServiceProvider.overrideWithValue(ports),
    // The host's own paired devices are no business of a test.
    classicLinkServiceProvider.overrideWithValue(links),
    specCatalogueProvider.overrideWith((ref) => throw StateError('none')),
    serialRadioProgrammerProvider.overrideWithValue(FakeRadioProgrammer()),
    codeplugBackupStoreProvider.overrideWithValue(FakeCodeplugBackupStore()),
    sharedPreferencesProvider.overrideWithValue(_prefs),
    prefsSettingsStoreProvider.overrideWith(
      (ref) async => InMemorySettingsStore(),
    ),
  ],
  child: MaterialApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: UsbScanScreen(active: active),
      ),
    ),
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  testWidgets('a cable with something else on it opens a terminal', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(FakeSerialPorts([_ch340])));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open as serial terminal'));
    await tester.pumpAndSettle();
    expect(find.byType(SerialTerminalScreen), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('nothing opens here'), findsOneWidget);
  });

  testWidgets('paired serial modules are listed once allowed, and open a '
      'terminal', (tester) async {
    final links = FakeClassicLinks(
      paired: const [
        ClassicDevice(
          address: '00:00:5E:00:53:01',
          name: 'HC-05',
          serviceUuids: [sppServiceUuid],
        ),
        ClassicDevice(
          address: '00:00:5E:00:53:02',
          name: 'Headphones',
          serviceUuids: ['0000110b-0000-1000-8000-00805f9b34fb'],
        ),
      ],
    )..allowed = false;
    await tester.pumpWidget(_wrap(FakeSerialPorts(), links: links));
    await tester.pumpAndSettle();
    expect(find.text('HC-05'), findsNothing);
    await tester.tap(find.text('Show paired Bluetooth devices'));
    await tester.pumpAndSettle();
    expect(find.text('Headphones'), findsNothing);
    await tester.ensureVisible(find.text('HC-05'));
    await tester.tap(find.text('HC-05'));
    await tester.pumpAndSettle();
    expect(find.byType(SerialTerminalScreen), findsOneWidget);
    expect(find.textContaining('baud'), findsNothing);
  });

  testWidgets('the ad bar is there', (tester) async {
    await tester.pumpWidget(_wrap(FakeSerialPorts([_ch340])));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Dismiss ad'), findsOneWidget);
  });

  testWidgets('lists each cable with the chip it is built on', (tester) async {
    await tester.pumpWidget(_wrap(FakeSerialPorts([_ch340])));
    await tester.pumpAndSettle();

    expect(find.text('1 cable plugged in'), findsOneWidget);
    expect(find.textContaining('/dev/ttyUSB0'), findsOneWidget);
    // A cable that gives no product name is called by its chip — once, not
    // as its title and again beneath it.
    expect(find.text('WCH CH340'), findsOneWidget);
    expect(find.text('USB serial'), findsOneWidget);
    expect(find.textContaining('1a86:7523'), findsOneWidget);
  });

  testWidgets('a cable that names itself keeps its chip beneath the name', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        FakeSerialPorts([
          const SerialPortInfo(
            id: '/dev/ttyUSB0',
            name: '/dev/ttyUSB0',
            vendorId: 0x1A86,
            productId: 0x7523,
            product: 'USB Serial',
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('USB Serial'), findsOneWidget);
    expect(find.text('WCH CH340'), findsOneWidget);
  });

  testWidgets('warns about a cable built on a chip often counterfeited', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(FakeSerialPorts([_pl2303])));
    await tester.pumpAndSettle();
    expect(find.textContaining('Counterfeit PL2303'), findsOneWidget);
  });

  testWidgets('the full cable compatibility caution stays visible', (
    tester,
  ) async {
    for (final (width, scale) in [(390.0, 1.0), (320.0, 1.3)]) {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _wrap(FakeSerialPorts([_pl2303]), textScale: scale),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final caution = tester.renderObject<RenderParagraph>(
        find.textContaining('Counterfeit PL2303'),
      );
      expect(caution.maxLines, isNull);
      expect(
        caution.didExceedMaxLines,
        isFalse,
        reason: '$width pt at ${scale}x',
      );
    }
  });

  testWidgets('with nothing plugged in, says how to plug a cable in', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(FakeSerialPorts([])));
    await tester.pumpAndSettle();

    expect(find.text('No cable plugged in'), findsOneWidget);
    expect(find.textContaining('USB-OTG adapter'), findsOneWidget);
    // And that the Bluetooth radios need no cable at all.
    expect(find.textContaining('Nearby tab'), findsOneWidget);
  });

  testWidgets('a listing that fails says so, and can be tried again', (
    tester,
  ) async {
    final ports = FakeSerialPorts([_ch340])
      ..error = StateError('usb stack went away');
    await tester.pumpWidget(_wrap(ports));
    await tester.pumpAndSettle();

    expect(find.text('Could not look for cables'), findsOneWidget);
    ports.error = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('1 cable plugged in'), findsOneWidget);
  });

  testWidgets('looks only while it is the tab on screen, and again on return', (
    tester,
  ) async {
    final ports = FakeSerialPorts([]);
    await tester.pumpWidget(_wrap(ports, active: false));
    await tester.pumpAndSettle();
    expect(ports.listings, 0);

    // The shell switches to it; a cable was plugged in meanwhile.
    ports.ports = [_ch340];
    await tester.pumpWidget(_wrap(ports));
    await tester.pumpAndSettle();
    expect(ports.listings, 1);
    expect(find.text('1 cable plugged in'), findsOneWidget);
  });

  testWidgets('tapping a cable opens the radio on the other end', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(FakeSerialPorts([_ch340])));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('/dev/ttyUSB0'));
    await tester.pumpAndSettle();

    final screen = tester.widget<RadioDeviceScreen>(
      find.byType(RadioDeviceScreen),
    );
    expect(screen.target.transport, RadioTransport.usb);
    expect(screen.target.id, '/dev/ttyUSB0');
  });

  testWidgets('on iPhone, explains why and what works instead', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _wrap(
        const UnsupportedSerialPortService(
          UnsupportedSerialPortService.iosReason,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No programming cables here'), findsOneWidget);
    expect(find.textContaining('iPhone and iPad'), findsOneWidget);
    expect(find.textContaining('Nearby tab'), findsOneWidget);
    expect(find.textContaining('BT-A1D'), findsOneWidget);
    expect(find.textContaining('does not support them yet'), findsOneWidget);
    expect(find.textContaining('CHIRP'), findsOneWidget);
    expect(
      find.byTooltip('Look again'),
      findsNothing,
      reason: 'there is nothing to look for',
    );
  });
}
