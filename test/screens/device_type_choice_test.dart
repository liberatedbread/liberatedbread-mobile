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
import 'package:liberated_bread_mobile/providers/ble_advertisement_provider.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/classic_link_provider.dart';
import 'package:liberated_bread_mobile/providers/classic_printer_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_choice_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/device_screen.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/classic_link_service.dart';
import 'package:liberated_bread_mobile/services/classic_spp_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_choice_store.dart';
import 'package:liberated_bread_mobile/widgets/rabbit_air_controls_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';

const _id = 'AA:BB:CC:DD:EE:FF';
const _shared = '0000fff0-0000-1000-8000-00805f9b34fb';
const _bellOnly = '0000ee00-0000-1000-8000-00805f9b34fb';
const _panelOnly = '0000dd00-0000-1000-8000-00805f9b34fb';

DeviceSpecDto _spec(
  String name, {
  String? service = _shared,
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
    if (service != null)
      ServiceDto(
        uuid: service,
        name: '$name service',
        characteristics: const [],
      ),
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
  'labels': _spec('Labels', service: null, handler: 'brother_pt_raster'),
  'purifier': _spec('Purifier'),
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

  /// The purifier is a Rabbit Air: over Bluetooth it takes the commands its
  /// Wi-Fi does, and has a panel for them.
  @override
  Future<NetworkEntitySurfaceDto> networkEntitiesForDevice({
    required String specYaml,
    required List<String> ssdpTargets,
    List<String> knownVariants = const [],
  }) async => NetworkEntitySurfaceDto(
    entities: [
      if (specYaml == 'purifier')
        const NetworkEntityDto(
          name: 'Power',
          platform: 'switch',
          stateCommand: 'get_state',
          transport: 'udp',
          isInstanced: false,
          options: [],
          actions: [],
        ),
    ],
    hiddenNames: const [],
    stateProbes: const [],
    probeVariants: const [],
  );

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
      replies: const [],
    );
  }
}

/// Hangs up on whoever writes [hangsUpOn] to it.
class _TouchyDevice extends FakeBleService {
  _TouchyDevice({
    required this.hangsUpOn,
    required StreamController<BleConnectionState> link,
    super.notifyStream,
    super.servicesToReturn,
  }) : _link = link,
       super(connectionStateStream: link.stream);

  final int hangsUpOn;
  final StreamController<BleConnectionState> _link;

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    await super.writeCharacteristic(deviceId, serviceUuid, charUuid, value);
    if (value.single == hangsUpOn) _link.add(BleConnectionState.disconnected);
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

  /// Open the screen of a device showing [service], and hanging up on a write
  /// of [hangsUpOn]. [connecting] and [writing] hold it up until they complete.
  Future<({FakeBleService ble, ProviderContainer container})> open(
    WidgetTester tester,
    _Codec codec, {
    String service = _shared,
    int? hangsUpOn,
    IoTDevice? device,
    Completer<void>? connecting,
    Completer<void>? writing,
    Object? connectError,
    bool canReadPicks = true,
    bool settle = true,
    Size size = const Size(800, 2000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final services = [
      BleDiscoveredService(uuid: service, characteristics: const []),
    ];
    final FakeBleService ble;
    if (hangsUpOn == null) {
      ble = FakeBleService(
        notifyStream: notify.stream,
        servicesToReturn: services,
        connectGate: connecting,
        connectError: connectError,
        writeGate: writing?.future,
      );
    } else {
      final link = StreamController<BleConnectionState>.broadcast();
      addTearDown(link.close);
      ble = _TouchyDevice(
        hangsUpOn: hangsUpOn,
        link: link,
        notifyStream: notify.stream,
        servicesToReturn: services,
      );
    }
    device ??= IoTDevice(
      id: _id,
      name: 'Mystery',
      rssi: -40,
      isConnectable: true,
      discoveredAt: DateTime(2026),
    );
    final container = ProviderContainer(
      overrides: [
        bleServiceProvider.overrideWithValue(ble),
        // A printer's panel asks what is paired as it opens, and must not
        // find this machine's own Bluetooth.
        classicSppServiceProvider.overrideWithValue(
          const ClassicSppService.unavailable('not here'),
        ),
        classicLinkServiceProvider.overrideWithValue(
          const ClassicLinkService.unavailable('not here'),
        ),
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
        if (!canReadPicks)
          specChoiceStoreProvider.overrideWith(
            (ref) => throw StateError('unreadable'),
          ),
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

    // Regression: "Some devices take up to a minute to answer. 10 s" from its
    // first moment, and still 10 s however long it took.
    testWidgets('counts its own seconds, not the connect\'s', (tester) async {
      final connecting = Completer<void>();
      final writing = Completer<void>();
      await open(
        tester,
        _Codec(matches: ['lamp', 'strip']),
        connecting: connecting,
        writing: writing,
        settle: false,
      );
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('10 s'), findsOneWidget);
      connecting.complete();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Strip'));
      // Not pumpAndSettle: the radar turns for as long as this is held up.
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(find.text('Setting up'), findsOneWidget);
      expect(find.text('10 s'), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('6 s'), findsOneWidget);

      writing.complete();
      await tester.pumpAndSettle();
      expect(find.text('Connected'), findsOneWidget);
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

  // Regression: its controls were the only way to change it, and the wrong
  // type's handshake can be what keeps a device from ever reaching them. Only
  // forgetting the device got rid of the pick.
  testWidgets('a type that makes the device hang up can be changed', (
    tester,
  ) async {
    final (:ble, container: _) = await open(
      tester,
      _Codec(),
      hangsUpOn: _handshakeByte['strip'],
    );
    await tap(tester, find.text('Choose device type'));
    await pick(tester, 'Strip');
    expect(find.text('Device disconnected'), findsOneWidget);
    await tap(tester, find.text('Reconnect'));
    expect(find.text('Device disconnected'), findsOneWidget);

    await tap(tester, changeInAppBar);
    await pick(tester, 'Lamp');
    await tap(tester, find.text('Reconnect'));
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Device type you picked'), findsOneWidget);
    expect(handshakes(ble), [0xB2, 0xB2, 0xA1]);
  });

  testWidgets('so can a type picked for a device that will not connect', (
    tester,
  ) async {
    await SpecChoiceStore(prefs).save(_id, 'Strip|Acme');
    await open(
      tester,
      _Codec(),
      connectError: const BlePairingRequiredException(),
    );
    expect(find.text('Connection failed'), findsWidgets);
    await tap(tester, changeInAppBar);
    await pick(tester, 'Lamp');
    expect(picked(), 'Lamp|Acme');
  });

  testWidgets('with no type to change there is nothing to press', (
    tester,
  ) async {
    await open(
      tester,
      _Codec(),
      connectError: const BlePairingRequiredException(),
    );
    expect(find.text('Connection failed'), findsWidgets);
    expect(changeInAppBar, findsNothing);
  });

  testWidgets('so can one the app chose itself', (tester) async {
    await open(
      tester,
      _Codec(matches: ['strip']),
      hangsUpOn: _handshakeByte['strip'],
    );
    expect(find.text('Device disconnected'), findsOneWidget);
    await tap(tester, changeInAppBar);
    await pick(tester, 'Lamp');
    await tap(tester, find.text('Reconnect'));
    expect(find.text('Connected'), findsOneWidget);
  });

  // To offer the change it has to look the pick up, and what went wrong with
  // the device must not go unsaid for that.
  testWidgets('a failed connect is reported without the picks as well', (
    tester,
  ) async {
    await open(
      tester,
      _Codec(),
      connectError: const BlePairingRequiredException(),
      canReadPicks: false,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Connection failed'), findsWidgets);
  });

  // Regression: iOS lists a device another app holds by the services in its
  // table. They were kept as what it advertises, and from then on it opened as
  // whichever type says it advertises them.
  testWidgets('services the system knows are not taken for advertised', (
    tester,
  ) async {
    final (ble: _, :container) = await open(
      tester,
      _Codec(matches: ['lamp']),
      device: IoTDevice(
        id: _id,
        name: 'Mystery',
        rssi: rssiUnavailable,
        isConnectable: true,
        discoveredAt: DateTime(2026),
        serviceUuids: const [_shared],
      ),
    );
    expect(find.text('Connected'), findsOneWidget);
    expect(container.read(bleAdvertisementsProvider)[_id], isNull);
    final saved = container.read(savedDevicesProvider.notifier).byId(_id)!;
    expect(saved.advertised, isNull);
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
      final (:ble, :container) = await open(tester, _Codec());
      await tap(tester, find.text('Choose device type'));
      await pick(tester, 'Probe');
      expect(find.text('Start reading'), findsOneWidget);
      expect(find.text('Read-only'), findsWidgets);
      expect(ble.disconnectedIds, [_id], reason: 'its client opens its own');
      // A group goes by the record, and must not wait for the first reading.
      final saved = container.read(savedDevicesProvider.notifier);
      expect(saved.byId(_id)!.specKey, 'Probe|Acme');
      expect(saved.byId(_id)!.category, 'sensor');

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

    // iOS says it is a printer, and nothing else can reach it.
    testWidgets('is not up for changing on an accessory iOS vouches for', (
      tester,
    ) async {
      for (final (id, changeable) in [
        ('ea:SN1', findsNothing),
        (_id, findsOneWidget),
      ]) {
        await open(
          tester,
          _Codec(scanMatches: (_) => [_heardAs('labels')]),
          device: IoTDevice(
            id: id,
            name: 'PT-P710BT1234',
            rssi: -40,
            isConnectable: true,
            discoveredAt: DateTime(2026),
          ),
        );
        expect(find.text('Bluetooth Classic'), findsWidgets, reason: id);
        expect(changeInAppBar, changeable, reason: id);
        await tester.pumpWidget(const SizedBox());
      }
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

  // Its panel takes the place of the controls and nothing else, so what leads
  // back is the banner. Pinned over the panel, that left it 21 of a small
  // phone's pixels, and none at large text.
  testWidgets('a type picked for the panel of a purifier can be changed', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (size, text) in const [
      (Size(800, 2000), 1.0),
      (Size(320, 568), 1.0),
      (Size(320, 568), 2.0),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      await SpecChoiceStore(prefs).save(_id, 'Purifier|Acme');
      await open(tester, _Codec(), size: size);
      final panel = find.byKey(const ValueKey('rabbit-air-ble-controls'));
      final list = find.descendant(
        of: panel,
        matching: find.byType(Scrollable),
      );
      final controls = find.text('Enter user key');
      await tester.scrollUntilVisible(controls, 80, scrollable: list.first);
      await tester.pumpAndSettle();
      expect(controls.hitTestable(), findsOneWidget, reason: '$size, $text');

      final change = find.text('Change');
      await tester.scrollUntilVisible(change, -80, scrollable: list.first);
      await tester.pumpAndSettle();
      await tap(tester, change);
      expect(panel, findsNothing);
      expect(picked(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the controls of a purifier outlast its banner', (tester) async {
    // The app takes it for one too, so only the banner goes with the pick.
    await SpecChoiceStore(prefs).save(_id, 'Purifier|Acme');
    await open(tester, _Codec(matches: ['purifier']));
    final controls = find.byType(RabbitAirControlsPanel);
    final before = tester.state(controls);

    await tap(tester, find.text('Change'));
    expect(find.text('Device type you picked'), findsNothing);
    expect(tester.state(controls), same(before), reason: 'loaded twice');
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
