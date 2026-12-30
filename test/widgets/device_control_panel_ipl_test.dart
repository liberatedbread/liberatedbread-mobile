// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The generic control panel beside the IPL setup panel: commands the setup
// panel owns stay out of the generic card, and an ordinary one is still sent
// on the service the device actually exposes it under.
//
// The specs are built here rather than read from the vendored FOREO and Braun
// files. What the panel keys on is the handler name and the command names,
// and reading the live files made an upstream `advanced` flag a test failure.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_description_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/ipl_codec_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/number_registry.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/device_control_panel.dart';
import 'package:liberated_bread_mobile/widgets/ipl_setup_panel.dart';
import 'package:liberated_bread_mobile/widgets/typed_characteristic_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_ipl_codec.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/ipl_fixture.dart';
import '../helpers/surface.dart';

const _specService = '0000fff0-0000-1000-8000-00805f9b34fb';
const _actualService = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _command = '0000fff1-0000-1000-8000-00805f9b34fb';
const _activation = '00000a20-0000-1000-8000-00805f9b34fb';
const _wakeup = '00000a30-0000-1000-8000-00805f9b34fb';
const _braunCommand = 'a0f03c00-5047-4d53-8208-4f72616c2d42';

/// An IPL spec whose one characteristic carries [commands], every one an
/// ordinary fixed command.
///
/// Ordinary on purpose: a command flagged advanced is hidden by default
/// whoever owns it, so only an unflagged one shows that the setup panel's
/// claim is what keeps it out of the generic card.
DeviceSpecDto _iplSpec(
  String handler, {
  required String serviceUuid,
  required String charUuid,
  required List<String> commands,
}) => iplSpec(
  handler,
  services: [
    ServiceDto(
      uuid: serviceUuid,
      name: 'Command',
      characteristics: [
        CharacteristicDto(
          uuid: charUuid,
          name: 'Command channel',
          canRead: true,
          canWrite: true,
          canNotify: false,
          commands: [
            for (final name in commands)
              CommandDto(
                name: name,
                description: name,
                parameters: const [],
                isFixed: true,
                isEncodable: true,
                advanced: false,
              ),
          ],
          formatFields: const [],
        ),
      ],
    ),
  ],
);

/// Mounts the panel for a device matched to [spec] and lets it load.
Future<FakeSpecCodec> _pumpPanel(
  WidgetTester tester, {
  required DeviceSpecDto spec,
  required String deviceName,
  required List<BleDiscoveredService> services,
  required Size size,
  Map<String, List<int>> readValues = const {},
}) async {
  useSurface(tester, size);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final ble = FakeBleService(
    readValues: readValues,
    servicesToReturn: services,
  );
  final specCodec = FakeSpecCodec(
    spec: spec,
    matches: [
      MatchResult(
        spec: spec,
        matchedByNamePrefix: true,
        matchedServiceUuids: const [],
        confidence: MatchConfidence.likely,
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        bleServiceProvider.overrideWithValue(ble),
        specCodecProvider.overrideWithValue(specCodec),
        iplCodecProvider.overrideWithValue(FakeIplCodec()),
        // The fake codec answers with [spec] whatever text it is handed.
        deviceSpecsProvider.overrideWith((ref) => {'ipl.yaml': 'yaml'}),
        numberRegistryProvider.overrideWith(
          (ref) => const NumberRegistry(
            addressBlocks: [],
            companyIds: RegistryTable.empty,
            serviceUuids: RegistryTable.empty,
          ),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: DeviceControlPanel(
            deviceId: 'AA:BB:CC:DD:EE:FF',
            deviceName: deviceName,
            services: services,
          ),
        ),
      ),
    ),
  );
  for (var index = 0; index < 10; index++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  return specCodec;
}

/// Open what holds the plain commands and what holds the raw services.
Future<void> _open(WidgetTester tester, List<String> rows) async {
  for (final row in rows) {
    await tester.ensureVisible(find.text(row));
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('unknown service keeps typed IPL commands usable', (
    tester,
  ) async {
    final specCodec = await _pumpPanel(
      tester,
      spec: _iplSpec(
        'ipl_foreo',
        serviceUuid: _specService,
        charUuid: _command,
        commands: const [
          'set_auto_fan',
          'set_removal_mode_pro',
          'set_removal_mode_basic',
          'get_removal_mode',
        ],
      ),
      deviceName: 'PEACH2',
      size: const Size(800, 2000),
      readValues: const {
        _activation: [1],
        _wakeup: [1],
      },
      services: const [
        BleDiscoveredService(uuid: _specService, characteristics: []),
        BleDiscoveredService(
          uuid: _actualService,
          characteristics: [
            BleDiscoveredCharacteristic(
              uuid: _command,
              canRead: true,
              canWrite: true,
              canNotify: false,
            ),
          ],
        ),
      ],
    );

    await _open(tester, const ['More commands', 'Advanced']);
    final visibleText = find
        .byType(Text)
        .evaluate()
        .map((element) => (element.widget as Text).data)
        .toList();
    expect(find.byType(IplSetupPanel), findsOneWidget, reason: '$visibleText');
    expect(find.byType(TypedCharacteristicWidget), findsOneWidget);
    // Basic/Pro belongs to the setup panel, which reads the mode back and
    // labels it Unlock / Disable; the generic card points there rather than
    // offering the raw opcodes under a second spelling.
    expect(find.textContaining('unlock or disable Pro mode'), findsOneWidget);
    for (final raw in [
      'Set removal mode pro',
      'Set removal mode basic',
      'Get removal mode',
    ]) {
      expect(find.widgetWithText(ElevatedButton, raw), findsNothing);
    }
    final autoFan = find.widgetWithText(ElevatedButton, 'Set auto fan');
    expect(autoFan, findsOneWidget);
    await tester.ensureVisible(autoFan);
    await tester.tap(autoFan);
    await tester.pump();
    expect(specCodec.encodeCalls.single.commandName, 'set_auto_fan');
    expect(specCodec.encodeCalls.single.serviceUuid, _actualService);
  });

  testWidgets('Braun setup actions do not leak into generic commands', (
    tester,
  ) async {
    final specCodec = await _pumpPanel(
      tester,
      spec: _iplSpec(
        'ipl_braun',
        serviceUuid: _braunCommand,
        charUuid: _braunCommand,
        commands: const ['measure_skin_tone', 'start_patch_test'],
      ),
      deviceName: 'Silk-expert Pro 5',
      size: const Size(900, 2400),
      services: const [
        BleDiscoveredService(uuid: _braunCommand, characteristics: []),
        BleDiscoveredService(
          uuid: _actualService,
          characteristics: [
            BleDiscoveredCharacteristic(
              uuid: _braunCommand,
              canRead: false,
              canWrite: true,
              canNotify: false,
            ),
          ],
        ),
      ],
    );

    expect(find.byType(IplSetupPanel), findsOneWidget);
    expect(find.text('More commands'), findsNothing);
    await _open(tester, const ['Advanced']);
    expect(find.text('IPL setup commands'), findsOneWidget);
    expect(find.text('Measure skin tone'), findsOneWidget);
    expect(find.text('Start patch test'), findsOneWidget);
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'Start patch test'),
    );
    await tester.tap(find.widgetWithText(OutlinedButton, 'Start patch test'));
    await tester.pumpAndSettle();
    expect(find.text('Start a patch test?'), findsOneWidget);
    expect(specCodec.encodeCalls, isEmpty);
  });
}
