// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Widget tests for the Rabbit Air BLE setup screen: the staged flow from
// intro through scanning, network choice and credentials to done, driven by
// a scripted provisioning service so no radio is involved.

import 'dart:typed_data';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/app_settings_provider.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/rabbit_air_setup_screen.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_key_store.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_provision_service.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';

/// A scripted provisioning service: records what the screen asked, emits
/// canned states, and can be told to fail the next [begin].
class _FakeProvisionService extends RabbitAirProvisionService {
  _FakeProvisionService()
    : super(
        codec: FakeSpecCodec(),
        keyStore: RabbitAirKeyStore(InMemorySettingsStore()),
        linkFactory: () => throw UnimplementedError('no link in this fake'),
      );

  final begun = <String>[];
  ({String ssid, String passphrase, int security})? joined;
  bool failNextBegin = false;

  static const networks = [
    RabbitAirNetwork(ssid: 'Cottage', security: 3),
    RabbitAirNetwork(ssid: 'Garage', security: 0),
  ];

  @override
  Future<void> begin(String deviceId) async {
    begun.add(deviceId);
    emit(const RabbitAirProvisionState(RabbitAirProvisionStep.connecting));
    await Future<void>.delayed(Duration.zero);
    if (failNextBegin) {
      failNextBegin = false;
      emit(
        state.copyWith(
          step: RabbitAirProvisionStep.failed,
          message: 'the purifier did not answer',
        ),
      );
      return;
    }
    emit(
      const RabbitAirProvisionState(
        RabbitAirProvisionStep.awaitingNetworkChoice,
        networks: networks,
      ),
    );
  }

  @override
  Future<void> join({
    required String ssid,
    required String passphrase,
    required int security,
  }) async {
    joined = (ssid: ssid, passphrase: passphrase, security: security);
    emit(const RabbitAirProvisionState(RabbitAirProvisionStep.joining));
    await Future<void>.delayed(Duration.zero);
    emit(
      const RabbitAirProvisionState(
        RabbitAirProvisionStep.done,
        thingId: 'abcdef1234_000000000000000000',
        verified: true,
      ),
    );
  }
}

void main() {
  final setupDevice = IoTDevice(
    id: '01',
    name: 'RabbitAirSetup-789A',
    rssi: -40,
    isConnectable: true,
    discoveredAt: DateTime(2026),
  );
  final someOtherDevice = IoTDevice(
    id: '02',
    name: 'SomeOtherGadget',
    rssi: -50,
    isConnectable: true,
    discoveredAt: DateTime(2026),
  );

  late _FakeProvisionService service;
  late FakeBleService ble;
  late FakeSpecCodec codec;

  // The catalogue the screen reads its own product facts from: which name a
  // unit awaiting setup advertises, and that the name is matched whole. The
  // screen holds only the handler key, so without this the scan matches
  // nothing — which is the behaviour under test as much as the happy path is.
  final specDto = DeviceSpecDto(
    nameMatchers: const [],
    platformFallbackTypes: const [],
    txtMatchGroups: const [],
    hiddenEntityNames: const [],
    deviceName: 'Rabbit Air Purifier',
    manufacturer: 'Rabbit Air',
    manufacturerStatus: 'active',
    protocol: 'wifi',
    category: 'fan',
    protocolHandler: RabbitAirSetupScreen.protocolHandler,
    localNamePrefixes: const [],
    localNames: const [],
    serviceUuids: const [],
    companyIds: Uint16List(0),
    macPrefixes: const [],
    mdnsServiceTypes: const [],
    ssdpSearchTargets: const [],
    lanProtocols: const [],
    defaultPort: null,
    entities: const <EntityDto>[],
    services: const [],
  );

  Widget wrap({IoTDevice? preselected, List<Override> extra = const []}) =>
      ProviderScope(
        overrides: [
          ...extra,
          bleServiceProvider.overrideWithValue(ble),
          rabbitAirProvisionServiceProvider.overrideWithValue(service),
          specCodecProvider.overrideWithValue(codec),
          deviceSpecsProvider.overrideWith((ref) => {'rabbit.yaml': 'r-yaml'}),
        ],
        child: MaterialApp(home: RabbitAirSetupScreen(device: preselected)),
      );

  setUp(() {
    service = _FakeProvisionService();
    ble = FakeBleService(devicesToEmit: [setupDevice, someOtherDevice]);
    codec = FakeSpecCodec(spec: specDto)
      ..bleProvisioningProfilesResult = const [
        BleProvisioningProfileDto(
          specName: 'Rabbit Air Purifier',
          category: 'fan',
          advertisedName: 'RabbitAirSetup',
          exactName: false,
          serviceUuid: '366048ae-9f36-43cf-8004-010c0c9fa52e',
          writeCharacteristic: '53ef7d7d-c244-42bd-9064-a1569a521ca9',
          readCharacteristic: '53ef7d7d-c244-42bd-9064-a1569a521ca9',
          mtu: 515,
        ),
      ];
  });

  testWidgets('intro explains setup mode, then the scan lists only '
      'RabbitAirSetup devices', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.text('Put the purifier in setup mode'), findsOneWidget);
    expect(find.textContaining('Speed and Wireless'), findsOneWidget);

    await tester.tap(find.text('Find the purifier'));
    await tester.pumpAndSettle();

    expect(find.text('RabbitAirSetup-789A'), findsOneWidget);
    expect(find.text('SomeOtherGadget'), findsNothing);
  });

  testWidgets('a refused Bluetooth permission is worded for the platform, '
      'offers Settings, and scans again on return', (tester) async {
    ble.scanError = const BlePermissionDeniedException.apple();
    var opened = 0;
    await tester.pumpWidget(
      wrap(
        extra: [
          appSettingsOpenerProvider.overrideWithValue(() async => opened++),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find the purifier'));
    await tester.pumpAndSettle();

    expect(find.text('Bluetooth access is needed'), findsOneWidget);
    expect(find.textContaining('in Settings'), findsOneWidget);
    // Not the Android permission names, on a phone that has neither.
    expect(find.textContaining('Android'), findsNothing);
    expect(find.textContaining('nearby-devices'), findsNothing);
    await tester.tap(find.text('Open Settings'));
    await tester.pump();
    expect(opened, 1);

    // Allowed in Settings; back to the app.
    ble.scanError = null;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Open Settings'), findsNothing);
    expect(find.text('RabbitAirSetup-789A'), findsOneWidget);
  });

  testWidgets('the scan stops when the app leaves the foreground and '
      'resumes with it', (tester) async {
    // A scan still in flight when the app is backgrounded.
    ble = FakeBleService(
      devicesToEmit: [setupDevice],
      scanStepDelay: const Duration(seconds: 5),
    );
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find the purifier'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final stopsBefore = ble.stopScanCount;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(ble.stopScanCount, stopsBefore, reason: 'an alert is not a pause');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(ble.stopScanCount, stopsBefore + 1);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('RabbitAirSetup-789A'), findsOneWidget);
  });

  testWidgets('the full flow: pick a device, pick a network, password, done', (
    tester,
  ) async {
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find the purifier'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('RabbitAirSetup-789A'));
    await tester.pumpAndSettle();

    expect(service.begun, ['01']);
    expect(find.text('Choose your home Wi-Fi'), findsOneWidget);
    expect(find.text('Cottage'), findsOneWidget);

    await tester.tap(find.text('Cottage'));
    await tester.pumpAndSettle();
    expect(find.text('Password for Cottage'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'hunter2');
    await tester.tap(find.text('Join this network'));
    await tester.pumpAndSettle();

    expect(service.joined, (
      ssid: 'Cottage',
      passphrase: 'hunter2',
      security: 3,
    ));
    expect(find.text('The purifier is on your Wi-Fi.'), findsOneWidget);
    expect(
      find.textContaining('abcdef1234_000000000000000000'),
      findsOneWidget,
    );
  });

  testWidgets('an open network provisions without a password prompt', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(preselected: setupDevice));
    await tester.pumpAndSettle();

    expect(service.begun, ['01'], reason: 'a preselected device skips intro');
    await tester.tap(find.text('Garage'));
    await tester.pumpAndSettle();

    expect(service.joined, (ssid: 'Garage', passphrase: '', security: 0));
    expect(find.text('The purifier is on your Wi-Fi.'), findsOneWidget);
  });

  testWidgets('a failed begin before the picker offers to try again', (
    tester,
  ) async {
    service.failNextBegin = true;
    await tester.pumpWidget(wrap(preselected: setupDevice));
    await tester.pumpAndSettle();

    expect(find.textContaining('did not answer'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(service.begun, ['01', '01']);
    expect(find.text('Choose your home Wi-Fi'), findsOneWidget);
  });

  // A found row tapped mid-scan stops the scan, and its cancelled
  // subscription never fires onDone. A failed begin then returned to the
  // scanning view with the spinner up for a scan that was no longer running
  // and Scan again hidden, so a purifier that had dropped out of setup mode
  // could only be looked for again by leaving the screen.
  testWidgets('a failed begin mid-scan comes back able to scan again', (
    tester,
  ) async {
    final hold = Completer<void>();
    addTearDown(() {
      if (!hold.isCompleted) hold.complete();
    });
    ble = FakeBleService(devicesToEmit: [setupDevice], scanHold: hold);
    service.failNextBegin = true;
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find the purifier'));
    // Pumps, not a settle: the scan is held open, so its spinner never stops.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.text('RabbitAirSetup-789A'));
    await tester.pumpAndSettle();

    expect(find.textContaining('did not answer'), findsOneWidget);
    expect(find.text('Scan again'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
