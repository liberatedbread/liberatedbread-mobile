// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Saying what a device is, from its own screen: what the answer does to the
// link that is already open, to the panels some types have to themselves, and
// to what is remembered.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/adopt_provider.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/device_screen.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_choice_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

const _id = 'AA:BB:CC:DD:EE:FF';
const _shared = '0000fff0-0000-1000-8000-00805f9b34fb';
const _bellOnly = '0000ee00-0000-1000-8000-00805f9b34fb';
const _panelOnly = '0000dd00-0000-1000-8000-00805f9b34fb';

DeviceSpecDto _spec(
  String name, {
  String service = _shared,
  String? handler,
  SafetyAdvisoryDto? safety,
}) => DeviceSpecDto(
  nameMatchers: const [],
  platformFallbackTypes: const [],
  txtMatchGroups: const [],
  hiddenEntityNames: const [],
  deviceName: name,
  manufacturer: 'Acme',
  manufacturerStatus: 'active',
  protocol: 'ble',
  protocolHandler: handler,
  safetyAdvisory: safety,
  category: name.toLowerCase(),
  localNamePrefixes: const [],
  localNames: const [],
  serviceUuids: const [],
  companyIds: Uint16List(0),
  macPrefixes: const [],
  mdnsServiceTypes: const [],
  ssdpSearchTargets: const [],
  lanProtocols: const [],
  services: [
    ServiceDto(uuid: service, name: '$name service', characteristics: const []),
  ],
  entities: const [],
);

/// Type by YAML. The panel's type is one the read-only handlers drive: they
/// open their own link, and the generic client must never have it.
final _specs = {
  'lamp': _spec('Lamp'),
  'strip': _spec('Strip'),
  'bell': _spec('Bell', service: _bellOnly),
  'probe': _spec('Probe', service: _panelOnly, handler: 'yummly_xw2_tlv'),
  'laser': _spec(
    'Laser',
    safety: const SafetyAdvisoryDto(
      severity: 'danger',
      summary: 'It can burn.',
      acknowledgeRequired: true,
    ),
  ),
};

/// The byte each type's handshake writes, so a write says whose it is.
const _handshakeByte = {
  'lamp': 0xA1,
  'strip': 0xB2,
  'laser': 0xC3,
  'probe': 0xD4,
};

class _Codec extends FakeSpecCodec {
  _Codec({List<String> matches = const [], super.scanMatches, this.matching})
    : super(
        specByYaml: _specs,
        matches: [
          for (final yaml in matches)
            MatchResult(
              spec: _specs[yaml]!,
              matchedByNamePrefix: false,
              matchedServiceUuids: [_specs[yaml]!.services.single.uuid],
              confidence: MatchConfidence.strong,
            ),
        ],
      );

  /// Holds the match up until it completes.
  final Future<void>? matching;

  @override
  Future<List<MatchResult>> matchDeviceToSpec({
    required List<DeviceSpecDto> specs,
    required String deviceName,
    required List<String> advertisedServiceUuids,
  }) async {
    await matching;
    return this.matches;
  }

  @override
  Future<BleHandshakeDto> specBleHandshake({required String specYaml}) async {
    await super.specBleHandshake(specYaml: specYaml);
    final byte = _handshakeByte[specYaml];
    return BleHandshakeDto(
      steps: [
        if (byte != null)
          BleHandshakeStepDto(
            serviceUuid: _shared,
            characteristicUuid: '0000fff1-0000-1000-8000-00805f9b34fb',
            write: Uint8List.fromList([byte]),
            read: false,
            subscribe: true,
            delayMs: 0,
          ),
      ],
      described: const [],
    );
  }
}

ScanMatch _heardAs(String yaml) => ScanMatch(
  specIndex: _specs.keys.toList().indexOf(yaml),
  deviceName: _specs[yaml]!.deviceName,
  manufacturer: 'Acme',
  confidence: MatchConfidence.strong,
  matchedByNamePrefix: true,
  matchedServiceUuids: const [],
  matchedCompanyIds: Uint16List(0),
  matchedMacPrefix: null,
  matchedServiceTypes: const [],
);

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  String? picked() => SpecChoiceStore(prefs).load()[_id];

  /// Open the screen of a device showing [service].
  Future<({FakeBleService ble, ProviderContainer container})> open(
    WidgetTester tester,
    _Codec codec, {
    String service = _shared,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      notifyStream: notify.stream,
      servicesToReturn: [
        BleDiscoveredService(uuid: service, characteristics: const []),
      ],
    );
    final device = IoTDevice(
      id: _id,
      name: 'Mystery',
      rssi: -40,
      isConnectable: true,
      discoveredAt: DateTime(2026),
    );
    final container = ProviderContainer(
      overrides: [
        bleServiceProvider.overrideWithValue(ble),
        sharedPreferencesProvider.overrideWithValue(prefs),
        specCodecProvider.overrideWithValue(codec),
        // Holds a timer for minutes; none of these is waiting to be set up.
        bleSetupModeMatchProvider.overrideWith((ref, name) async => null),
        deviceSpecsProvider.overrideWith(
          (ref) => {for (final yaml in _specs.keys) 'devices/$yaml.yaml': yaml},
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(scanGuessProvider(ScanIdentity.of(device)).future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: DeviceScreen(device: device)),
      ),
    );
    if (settle) await tester.pumpAndSettle();
    return (ble: ble, container: container);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Answer the open picker with the type called [name].
  Future<void> pick(WidgetTester tester, String name) async {
    expect(find.text('Choose device type'), findsOneWidget);
    await tester.enterText(find.byType(TextField), name);
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(ListTile, name));
  }

  List<int> handshakes(FakeBleService ble) => [
    for (final write in ble.writes) write.value.single,
  ];

  final changeInAppBar = find.byTooltip('Change device type');

  group('the handshake of a type settled after the controls opened', () {
    testWidgets('runs when the chooser is answered', (tester) async {
      final (:ble, container: _) = await open(
        tester,
        _Codec(matches: ['lamp', 'strip']),
      );
      expect(find.text('Which device is this?'), findsOneWidget);
      expect(ble.writes, isEmpty, reason: 'nobody has said which it is');

      await tap(tester, find.text('Strip'));
      expect(handshakes(ble), [0xB2]);
      expect(find.text('Connected'), findsOneWidget);
      expect(ble.connectedIds, [_id], reason: 'over the link already open');
    });

    testWidgets('runs when the match was slower than the connect waits', (
      tester,
    ) async {
      final matching = Completer<void>();
      final (:ble, container: _) = await open(
        tester,
        _Codec(matches: ['lamp'], matching: matching.future),
        settle: false,
      );
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Connected'), findsOneWidget);
      expect(ble.writes, isEmpty);

      matching.complete();
      await tester.pumpAndSettle();
      expect(handshakes(ble), [0xA1]);
    });

    testWidgets('takes the place of the last type\'s, and runs once', (
      tester,
    ) async {
      final (:ble, container: _) = await open(
        tester,
        _Codec(matches: ['lamp']),
      );
      expect(handshakes(ble), [0xA1]);

      await tap(tester, find.text('Change'));
      await pick(tester, 'Strip');
      expect(handshakes(ble), [0xA1, 0xB2]);
      expect(ble.subscriptions, hasLength(2));
      expect(ble.cancelledSubscriptions, hasLength(1));
      expect(find.text('Connected'), findsOneWidget);
    });
  });

  testWidgets('a device nothing matches can be given a type, and lose it', (
    tester,
  ) async {
    final (:ble, :container) = await open(tester, _Codec());
    final saved = container.read(savedDevicesProvider.notifier);
    expect(find.byKey(const ValueKey('unmatched-device-header')), findsOne);

    await tap(tester, find.text('Choose device type'));
    await pick(tester, 'Lamp');
    expect(find.text('Device type you picked'), findsOneWidget);
    expect(find.textContaining('Nothing this device says'), findsOneWidget);
    expect(handshakes(ble), [0xA1]);
    expect(picked(), 'Lamp|Acme');
    // A group run goes by the saved record.
    expect(saved.byId(_id)!.specKey, 'Lamp|Acme');

    await tap(tester, find.text('Change'));
    expect(find.byKey(const ValueKey('unmatched-device-header')), findsOne);
    expect(picked(), isNull);
    expect(saved.byId(_id)!.specKey, isNull);
    expect(saved.byId(_id)!.category, isNull);
  });

  testWidgets('"None of these" leads from the chooser to every type', (
    tester,
  ) async {
    await open(tester, _Codec(matches: ['lamp', 'strip']));
    await tap(tester, find.text('None of these'));
    await pick(tester, 'Bell');
    expect(picked(), 'Bell|Acme');
    expect(find.text('Which device is this?'), findsNothing);
  });

  testWidgets('going back from the picker changes nothing', (tester) async {
    final (:ble, container: _) = await open(tester, _Codec(matches: ['lamp']));
    await tap(tester, find.text('Change'));
    await tap(tester, find.byType(BackButton));
    expect(find.byKey(const ValueKey('matched-spec-header')), findsOneWidget);
    expect(picked(), isNull);
    expect(ble.connectedIds, [_id]);
  });

  group('a type with a panel of its own', () {
    testWidgets('gets the device when it is picked, and gives it back', (
      tester,
    ) async {
      final (:ble, container: _) = await open(tester, _Codec());
      await tap(tester, find.text('Choose device type'));
      await pick(tester, 'Probe');
      expect(find.text('Start reading'), findsOneWidget);
      expect(find.text('Read-only'), findsWidgets);
      expect(ble.disconnectedIds, [_id], reason: 'its client opens its own');

      await tap(tester, changeInAppBar);
      await tap(tester, find.text('Let the app decide'));
      expect(find.text('Start reading'), findsNothing);
      expect(find.byKey(const ValueKey('unmatched-device-header')), findsOne);
      expect(ble.connectedIds, [_id, _id]);
      expect(picked(), isNull);
    });

    testWidgets('can be left for the type the user says it is', (tester) async {
      // The advertisement says Probe, so its panel opens, and there was no
      // way out of it: a pick was asked for only over the generic controls.
      final (:ble, container: _) = await open(
        tester,
        _Codec(matches: ['lamp'], scanMatches: (_) => [_heardAs('probe')]),
      );
      expect(find.text('Start reading'), findsOneWidget);
      expect(ble.connectedIds, isEmpty);

      await tap(tester, changeInAppBar);
      await pick(tester, 'Lamp');
      expect(find.text('Device type you picked'), findsOneWidget);
      expect(find.text('Start reading'), findsNothing);
      expect(ble.connectedIds, [_id]);
      expect(handshakes(ble), [0xA1]);
    });

    testWidgets('takes over a device only its services gave away', (
      tester,
    ) async {
      final (:ble, :container) = await open(
        tester,
        _Codec(matches: ['probe']),
        service: _panelOnly,
      );
      expect(find.text('Start reading'), findsOneWidget);
      expect(ble.connectedIds, [_id]);
      expect(ble.disconnectedIds, [_id]);
      expect(ble.writes, isEmpty, reason: 'its handshake is its client\'s');
      // Known from now on without connecting first.
      final saved = container.read(savedDevicesProvider.notifier).byId(_id)!;
      expect(saved.specKey, 'Probe|Acme');
    });

    testWidgets('takes it over even after the controls have opened', (
      tester,
    ) async {
      final matching = Completer<void>();
      final (:ble, container: _) = await open(
        tester,
        _Codec(matches: ['probe'], matching: matching.future),
        service: _panelOnly,
        settle: false,
      );
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Connected'), findsOneWidget);

      matching.complete();
      await tester.pumpAndSettle();
      expect(find.text('Start reading'), findsOneWidget);
      expect(ble.disconnectedIds, [_id]);
      expect(ble.writes, isEmpty);
    });
  });

  group('a type held behind its warning', () {
    testWidgets('can be changed without accepting it', (tester) async {
      final (ble: _, container: _) = await open(
        tester,
        _Codec(matches: ['laser']),
      );
      expect(find.text('It can burn.'), findsOneWidget);
      await tap(tester, changeInAppBar);
      await pick(tester, 'Lamp');
      expect(find.text('It can burn.'), findsNothing);
      expect(find.text('Device type you picked'), findsOneWidget);
      expect(changeInAppBar, findsNothing, reason: 'the banner has it now');
    });
  });
}
