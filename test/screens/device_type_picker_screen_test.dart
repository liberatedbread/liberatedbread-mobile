// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The list a user says what a device is from: which types are on it, in what
// order, and what the answer comes back as. What the answer then does is
// device_type_choice_test.dart's.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/device_type_options_provider.dart';
import 'package:liberated_bread_mobile/screens/device_type_picker_screen.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_spec_codec.dart';

DeviceSpecDto _spec(
  String name,
  List<String> services, {
  String maker = 'Acme',
  String? handler,
  String? integration,
  SecurityAdvisoryDto? advisory,
}) => DeviceSpecDto(
  nameMatchers: const [],
  platformFallbackTypes: const [],
  txtMatchGroups: const [],
  hiddenEntityNames: const [],
  deviceName: name,
  manufacturer: maker,
  manufacturerStatus: 'active',
  protocol: 'ble',
  protocolHandler: handler,
  integration: integration,
  securityAdvisory: advisory,
  localNamePrefixes: const [],
  localNames: const [],
  serviceUuids: const [],
  companyIds: Uint16List(0),
  macPrefixes: const [],
  mdnsServiceTypes: const [],
  ssdpSearchTargets: const [],
  lanProtocols: const [],
  services: [
    for (final uuid in services)
      ServiceDto(uuid: uuid, name: uuid, characteristics: const []),
  ],
  entities: const [],
);

SpecCatalogue _catalogue(List<DeviceSpecDto> specs) =>
    FallbackSpecCatalogue.fromParsed(FakeSpecCodec(), [
      for (final spec in specs) (spec: spec, yaml: spec.deviceName),
    ]);

void main() {
  group('the types offered', () {
    List<DeviceTypeOption> options(
      List<DeviceSpecDto> specs,
      List<String> discovered,
    ) =>
        deviceTypeOptions(_catalogue(specs).specs, discoveredUuids: discovered);
    List<String> names(List<DeviceTypeOption> of) => [
      for (final option in of) option.spec.deviceName,
    ];

    test('lead with what the device shows most of', () {
      expect(
        names(
          options(
            [
              _spec('Zebra lamp', ['aaaa']),
              _spec('Alarm', ['dddd']),
              _spec('Three, one missing', ['aaaa', 'bbbb', 'cccc']),
              _spec('Both', ['aaaa', 'bbbb']),
              _spec('aquarium pump', ['eeee']),
              _spec('Bulb', ['aaaa']),
            ],
            ['aaaa', 'bbbb'],
          ),
        ),
        [
          'Both',
          'Three, one missing',
          'Bulb',
          'Zebra lamp',
          // None of theirs is here, so by name.
          'Alarm',
          'aquarium pump',
        ],
      );
    });

    test('do not fit by a service every peripheral has', () {
      final all = options(
        [
          _spec('Scale', ['180F', '1111']),
        ],
        ['180f', '1800'],
      );
      expect(all.single.fits, isFalse);
      expect(all.single.declared, 1);
    });

    test('compare long and short spellings of a UUID alike', () {
      final all = options(
        [
          _spec('Lamp', ['0000FFF0-0000-1000-8000-00805F9B34FB']),
        ],
        ['fff0'],
      );
      expect(all.single.fits, isTrue);
    });

    test('are those the app can drive over Bluetooth', () {
      expect(
        names(
          options([
            _spec('Lamp', ['aaaa']),
            _spec('Label printer', [], handler: 'brother_ql_raster'),
            _spec('Wi-Fi plug', []),
            _spec('Tracker tag', ['aaaa'], integration: 'identify_only'),
            _spec(
              'Card skimmer',
              ['aaaa'],
              advisory: const SecurityAdvisoryDto(
                severity: 'malicious',
                summary: 'Steals cards.',
              ),
            ),
          ], const []),
        ),
        ['Label printer', 'Lamp'],
      );
    });

    test('list a corrected copy once, by what it now says', () {
      final all = options(
        [
          _spec('Lamp', ['aaaa']),
          _spec('Lamp', ['aaaa', 'bbbb']),
        ],
        ['aaaa'],
      );
      expect(all.single.declared, 2);
      expect(all.single.key, 'Lamp|Acme');
    });
  });

  final specs = [
    _spec('Strip', ['aaaa'], maker: 'Glow'),
    _spec('Lamp', ['aaaa', 'bbbb']),
    _spec('Panel', ['aaaa', 'bbbb', 'cccc']),
    _spec('Kettle', ['dddd']),
    _spec('Label printer', [], handler: 'brother_ql_raster'),
  ];

  late DeviceTypeAnswer? answer;
  late bool closed;

  Future<void> open(
    WidgetTester tester, {
    List<String> services = const ['aaaa', 'bbbb'],
    String? current,
    bool picked = false,
    Future<SpecCatalogue> Function()? catalogue,
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    answer = null;
    closed = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          specCatalogueProvider.overrideWith(
            (ref) async =>
                catalogue == null ? _catalogue(specs) : await catalogue(),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                answer = await Navigator.of(context).push(
                  MaterialPageRoute<DeviceTypeAnswer>(
                    builder: (_) => DeviceTypePickerScreen(
                      services: [
                        for (final uuid in services)
                          BleDiscoveredService(
                            uuid: uuid,
                            characteristics: const [],
                          ),
                      ],
                      current: current,
                      picked: picked,
                    ),
                  ),
                );
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('opens on the types that fit, saying how well', (tester) async {
    await open(tester, current: 'Lamp|Acme');
    expect(find.text('Fits this device'), findsOneWidget);
    expect(
      find.text('Acme\nAll 2 of its Bluetooth services are on this device'),
      findsOneWidget,
    );
    expect(
      find.text('Acme\n2 of its 3 Bluetooth services are on this device'),
      findsOneWidget,
    );
    expect(
      find.text('Glow\nIts Bluetooth service is on this device'),
      findsOneWidget,
    );
    expect(find.text('Kettle'), findsNothing, reason: 'it has to be searched');
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Lamp'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.tap(find.text('Strip'));
    await tester.pumpAndSettle();
    expect(answer, (specKey: 'Strip|Glow'));
  });

  testWidgets('finds the rest by name or maker, saying they do not fit', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'acme kettle');
    await tester.pumpAndSettle();
    expect(find.text('Found'), findsOneWidget);
    expect(
      find.text('Acme\nNone of its Bluetooth services are on this device'),
      findsOneWidget,
    );
    expect(find.text('Lamp'), findsNothing);

    // Reached over Bluetooth Classic: it has no such services to compare.
    await tester.enterText(find.byType(TextField), 'label');
    await tester.pumpAndSettle();
    expect(find.text('Acme'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'toaster');
    await tester.pumpAndSettle();
    expect(
      find.text('No device type the app can drive matches "toaster".'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Fits this device'), findsOneWidget);
  });

  testWidgets('says so when nothing fits', (tester) async {
    await open(tester, services: ['9999']);
    expect(find.text('Fits this device'), findsNothing);
    expect(find.textContaining('has a Bluetooth service in common'), findsOne);
  });

  testWidgets('makes no claim about services nobody has read', (tester) async {
    // From a panel of a type's own, which never read the table.
    await open(tester, services: const []);
    expect(
      find.textContaining('has not read what this device offers'),
      findsOne,
    );
    await tester.enterText(find.byType(TextField), 'lamp');
    await tester.pumpAndSettle();
    expect(find.text('Acme'), findsOneWidget);
    expect(find.textContaining('on this device'), findsNothing);
  });

  testWidgets('lets the app decide again only where the user had', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Let the app decide'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(answer, isNull, reason: 'going back is no answer');

    await open(tester, picked: true);
    await tester.tap(find.text('Let the app decide'));
    await tester.pumpAndSettle();
    expect(answer, (specKey: null));
  });

  testWidgets('says when there is no catalogue to choose from', (tester) async {
    await open(tester, catalogue: () async => _catalogue([]));
    expect(find.text('The catalogue has no Bluetooth device types.'), findsOne);
  });

  testWidgets('says when the catalogue cannot be read', (tester) async {
    await open(tester, catalogue: () async => throw StateError('no assets'));
    expect(find.text('Could not read the device catalogue.'), findsOne);
  });
}
