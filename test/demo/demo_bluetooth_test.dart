// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The demo's Bluetooth devices, met as the app meets real ones: heard by the
// scan, named by the catalogue, connected to, and read through the Rust core.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/hex.dart';
import 'package:liberated_bread_mobile/models/ble_advertisement.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/ble_advertisement_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/services/mock_ble_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/host_rust_lib.dart';

const _bulb = 'AA:BB:CC:DD:EE:01';
const _wavePlus = 'AA:BB:CC:DD:EE:03';
const _plant = 'C4:7C:8D:61:22:04';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late bool rustReady;
  late MockBleService ble;
  late ProviderContainer app;

  setUpAll(() async => rustReady = await initHostRustLib());

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ble = MockBleService(pace: 0.01);
    app = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(app.dispose);
    addTearDown(ble.dispose);
  });

  void testDevice(String description, Future<void> Function() body) =>
      test(description, () async {
        if (!rustReady) {
          markTestSkipped('Rust lib not loaded');
          return;
        }
        await body();
      });

  /// Hold an autoDispose entry just long enough to have its answer.
  Future<T> ask<T>(AutoDisposeFutureProvider<T> provider) async {
    final held = app.listen(provider, (_, _) {});
    try {
      return await app.read(provider.future);
    } finally {
      held.close();
    }
  }

  Future<List<IoTDevice>> onAir() =>
      ble.scan(timeout: const Duration(milliseconds: 30)).toList();

  /// What the device screen asks about [device], once connected to it.
  SpecMatchRequest opened(
    IoTDevice device,
    List<BleDiscoveredService> services,
  ) {
    app
        .read(bleAdvertisementsProvider)
        .note(device.id, BleAdvertisement.of(device));
    return SpecMatchRequest.forServices(
      deviceId: device.id,
      deviceName: device.displayName,
      services: services,
    );
  }

  Future<MatchedSpec?> openedAs(SpecMatchRequest request) async =>
      (await ask(matchedDeviceSpecProvider(request))).chosen;

  testDevice('each is listed as what it is, and opens as that', () async {
    await app.read(specIdentitiesProvider.future);
    final devices = await onAir();
    final listed = <String, String?>{};
    for (final device in devices) {
      final identity = app.read(scanIdentityOfProvider)(device);
      final guess = await ask(scanGuessProvider(identity));
      expect(guess?.namesAProduct, isTrue, reason: device.id);
      listed[device.id] = guess?.deviceName;

      await ble.connect(device.id);
      final match = await openedAs(
        opened(device, await ble.discoverServices(device.id)),
      );
      expect(match?.spec.deviceName, guess?.deviceName, reason: device.id);
    }
    expect(listed.keys, containsAll([_bulb, _wavePlus, _plant]));
    // Four devices and three kinds of thing: the bulbs are two of a kind.
    expect(listed.values.toSet(), hasLength(3));
  });

  testDevice('one of a family has the readings of its own model', () async {
    final device = (await onAir()).firstWhere((d) => d.id == _wavePlus);
    await ble.connect(_wavePlus);
    final services = await ble.discoverServices(_wavePlus);
    final request = opened(device, services);
    final match = (await openedAs(request))!;
    final models = await ask(
      bleVariantNamesProvider((request: request, yaml: match.yaml)),
    );
    expect(models, {'Wave Plus'});

    // And nothing on it is another model's: the panel would show whatever
    // reading it found a characteristic for.
    final has = {
      for (final service in services)
        for (final char in service.characteristics) normalizeUuid(char.uuid),
    };
    final readings = {
      for (final entity in match.spec.entities)
        if (entity.stateCharacteristic case final uuid?)
          if (has.contains(normalizeUuid(uuid))) entity.name,
    };
    expect(readings, contains('CO₂'));
    // The first Wave's, which measured by the hour.
    expect(readings, isNot(contains('Radon 1h Average')));
  });

  testDevice('a reading moves while it is watched', () async {
    await ble.connect(_wavePlus);
    final seen = await ble
        .subscribeCharacteristic(_wavePlus, '181a', '2a6e')
        .take(5)
        .toList();
    int centidegrees(List<int> value) => value[0] | value[1] << 8;
    expect(seen.map(centidegrees).toSet(), hasLength(greaterThan(1)));
    expect(seen.map(centidegrees), everyElement(inInclusiveRange(2150, 2250)));
  });

  testDevice('the plant is not kept in the dark', () async {
    await ble.connect(_plant);
    final value = await ble.readCharacteristic(_plant, '1204', '1a01');
    final lux = value[3] | value[4] << 8 | value[5] << 16 | value[6] << 24;
    expect(lux, 500);
  });

  testDevice('a device says who made it', () async {
    await ble.connect(_wavePlus);
    final maker = await ble.readCharacteristic(_wavePlus, '180a', '2a29');
    expect(String.fromCharCodes(maker), 'Airthings ASA');
  });
}
