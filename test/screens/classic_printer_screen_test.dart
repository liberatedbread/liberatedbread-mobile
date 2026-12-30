// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/classic_link_provider.dart';
import 'package:liberated_bread_mobile/providers/classic_printer_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/device_screen.dart';
import 'package:liberated_bread_mobile/screens/print_label_screen.dart';
import 'package:liberated_bread_mobile/services/classic_link_service.dart';
import 'package:liberated_bread_mobile/services/classic_spp_service.dart';
import 'package:liberated_bread_mobile/services/external_accessory_spp_service.dart';
import 'package:liberated_bread_mobile/services/print/print_target.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_classic_links.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/container.dart';
import '../helpers/spec_dtos.dart';

const _ready = BrotherQlStatusDto(
  mediaWidthMm: 62,
  mediaType: 'continuous',
  mediaLengthMm: 0,
  statusType: 0,
  phase: 0,
  errors: [],
  readyToPrint: true,
);

class _Codec extends FakeSpecCodec {
  _Codec({bool matches = true})
    : super(
        specByYaml: {
          'ql': testDeviceSpec(
            deviceName: 'Brother QL-1110NWB Label Printer',
            manufacturer: 'Brother Industries',
            manufacturerStatus: 'active',
            protocol: 'wifi',
            category: 'printer',
            localNamePrefixes: const ['QL-1110NWB'],
            defaultPort: 9100,
            protocolHandler: 'brother_ql_raster',
          ),
        },
        scanMatches: (_) => !matches
            ? const []
            : [
                ScanMatch(
                  specIndex: 0,
                  deviceName: 'Brother QL-1110NWB Label Printer',
                  manufacturer: 'Brother Industries',
                  confidence: MatchConfidence.strong,
                  matchedByNamePrefix: true,
                  matchedServiceUuids: const [],
                  matchedCompanyIds: Uint16List(0),
                  matchedMacPrefix: null,
                  matchedServiceTypes: const [],
                ),
              ],
      );

  @override
  Future<Uint8List> brotherQlStatusRequest() async =>
      Uint8List.fromList(const [0x1b, 0x69, 0x53]);

  @override
  Future<BrotherQlStatusDto> decodeBrotherQlStatus({
    required List<int> reply,
  }) async => _ready;

  @override
  Future<LabelCanvasDto> brotherQlLabelCanvas({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  }) async => LabelCanvasDto(
    widthDots: 696,
    dpi: 300,
    mediaName: '${params.mediaWidthMm} mm roll',
  );
}

class _Spp implements ClassicSppService {
  int pairCalls = 0;
  int requestCalls = 0;

  @override
  Future<void> pair(String address) async => pairCalls++;

  @override
  Future<Uint8List> request(
    String address,
    List<int> payload, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    requestCalls++;
    return Uint8List(32);
  }

  @override
  Future<List<Uint8List>> sendJob(
    String address,
    List<int> job, {
    required int stopOffset,
    required Set<int> stopValues,
    Duration settle = Duration.zero,
    Duration timeout = const Duration(seconds: 60),
  }) async => const [];
}

void main() {
  for (final named in [true, false]) {
    testWidgets(
      'an Apple-certified accessory opens as the Classic printer it '
      'is, never over GATT (${named ? 'named by the catalogue' : 'by its model family'})',
      (tester) async {
        // What the iPhone path hands the screen: an `ea:` id, no scan behind
        // it, and a catalogue nobody has warmed. With `named` false the
        // catalogue's matcher places nothing, and the QL- in the name does.
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final ble = FakeBleService();
        final spp = _Spp();
        final device = IoTDevice(
          id: 'ea:SERIAL1',
          name: 'QL-1110NWB0000',
          rssi: 0,
          isConnectable: true,
          discoveredAt: DateTime(2026),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bleServiceProvider.overrideWithValue(ble),
              classicSppServiceProvider.overrideWithValue(spp),
              classicLinkServiceProvider.overrideWithValue(FakeClassicLinks()),
              sharedPreferencesProvider.overrideWithValue(prefs),
              specCodecProvider.overrideWithValue(_Codec(matches: named)),
              deviceSpecsProvider.overrideWith((ref) => {'ql.yaml': 'ql'}),
            ],
            child: MaterialApp(home: DeviceScreen(device: device)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Bluetooth Classic printer'), findsOneWidget);
        expect(ble.events.where((e) => e.startsWith('connect')), isEmpty);

        await tester.tap(find.text('Pair & verify'));
        await tester.pumpAndSettle();
        expect(spp.pairCalls, 1);
        expect(spp.requestCalls, 1);
      },
    );
  }

  testWidgets('with no accessory protocol declared, a Classic printer\'s page '
      'says it is not available on iPhone and offers no pairing', (
    tester,
  ) async {
    // A printer saved by a build that declared Brother's protocol, opened
    // in one that does not (no PPID yet): ClassicSppService.system's answer
    // on iOS is the service that can only say why.
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final ble = FakeBleService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          classicSppServiceProvider.overrideWithValue(
            ClassicSppService.ios(declared: false),
          ),
          classicLinkServiceProvider.overrideWithValue(FakeClassicLinks()),
          sharedPreferencesProvider.overrideWithValue(prefs),
          specCodecProvider.overrideWithValue(_Codec(matches: true)),
          deviceSpecsProvider.overrideWith((ref) => {'ql.yaml': 'ql'}),
        ],
        child: MaterialApp(
          home: DeviceScreen(
            device: IoTDevice(
              id: 'ea:SERIAL3',
              name: 'QL-1110NWB0000',
              rssi: 0,
              isConnectable: true,
              discoveredAt: DateTime(2026),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bluetooth Classic printer'), findsOneWidget);
    expect(find.text(brotherClassicNotOnIos), findsOneWidget);
    expect(find.text('Pair & verify'), findsNothing);
    expect(find.text('Connect & check'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(ble.events.where((e) => e.startsWith('connect')), isEmpty);
  });

  testWidgets('an accessory that is no printer this app knows says so, and '
      'Retry does not try GATT', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final ble = FakeBleService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          classicSppServiceProvider.overrideWithValue(_Spp()),
          classicLinkServiceProvider.overrideWithValue(FakeClassicLinks()),
          sharedPreferencesProvider.overrideWithValue(prefs),
          specCodecProvider.overrideWithValue(_Codec(matches: false)),
          deviceSpecsProvider.overrideWith((ref) => {'ql.yaml': 'ql'}),
        ],
        child: MaterialApp(
          home: DeviceScreen(
            device: IoTDevice(
              id: 'ea:SERIAL2',
              name: 'Some Dongle',
              rssi: 0,
              isConnectable: true,
              discoveredAt: DateTime(2026),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('not a printer this app knows how to drive'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(ble.events.where((e) => e.startsWith('connect')), isEmpty);
  });

  for (final paired in [true, false]) {
    testWidgets(
      'a known Classic QL skips GATT and verifies over SPP '
      '(${paired ? 'paired already, as it opens' : 'not paired, when asked'})',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final ble = FakeBleService();
        final spp = _Spp();
        final device = IoTDevice(
          id: '60:98:66:AA:BB:CC',
          name: 'QL-1110NWB0000',
          rssi: -40,
          isConnectable: true,
          discoveredAt: DateTime(2026),
          serviceUuids: const ['00001101-0000-1000-8000-00805f9b34fb'],
        );

        final container = testContainer([
          bleServiceProvider.overrideWithValue(ble),
          classicSppServiceProvider.overrideWithValue(spp),
          classicLinkServiceProvider.overrideWithValue(
            FakeClassicLinks(
              paired: [
                if (paired)
                  // As the system spells it, which need not be as the scan
                  // did.
                  const ClassicDevice(
                    address: '60:98:66:aa:bb:cc',
                    name: 'QL-1110NWB0000',
                  ),
              ],
            ),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
          specCodecProvider.overrideWithValue(_Codec()),
          deviceSpecsProvider.overrideWith((ref) => {'ql.yaml': 'ql'}),
        ]);
        await container.read(scanGuessProvider(ScanIdentity.of(device)).future);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(home: DeviceScreen(device: device)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Bluetooth Classic printer'), findsOneWidget);
        expect(ble.connectedIds, isEmpty);

        if (!paired) {
          expect(find.text('Print a label'), findsNothing);
          // Pairing is the system's, and leaves a bond: opening the screen
          // does not do it.
          expect(spp.pairCalls, 0);
          expect(spp.requestCalls, 0);
          await tester.tap(find.text('Pair & verify'));
          await tester.pumpAndSettle();
        }
        expect(spp.pairCalls, 1);
        expect(spp.requestCalls, 1);
        expect(find.text('Ready over Bluetooth SPP'), findsOneWidget);
        expect(find.text('62 mm continuous media'), findsOneWidget);
        expect(ble.connectedIds, isEmpty);

        // The composer, on the roll the printer has in it.
        await tester.ensureVisible(find.text('Print a label'));
        await tester.tap(find.text('Print a label'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final composer = tester.widget<PrintLabelScreen>(
          find.byType(PrintLabelScreen),
        );
        expect(composer.target, isA<BrotherQlSppTarget>());
        expect(composer.target.geometry.mediaName, '62 mm roll');
        expect(composer.target.geometry.hardwareTested, isFalse);
      },
    );
  }
}
