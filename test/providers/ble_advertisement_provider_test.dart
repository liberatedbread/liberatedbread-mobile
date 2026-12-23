// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a device is known to advertise, put together from every time it was
// opened.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_advertisement.dart';
import 'package:liberated_bread_mobile/providers/ble_advertisement_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _id = 'AA:BB';
const _service = BleAdvertisement(serviceUuids: ['fee7']);
const _payload = BleAdvertisement(
  companyIds: [961],
  manufacturerData: {
    961: [1, 0],
  },
);

final _known = Provider.autoDispose((ref) => knownAdvertisement(ref, _id));

void main() {
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
  });

  BleAdvertisement? known() {
    container.invalidate(_known);
    return container.read(_known);
  }

  test('is nothing until it is opened from a scan', () {
    expect(known(), isNull);
    container.read(bleAdvertisementsProvider).note(_id, _service);
    expect(known(), _service);
  });

  test('is what every sighting in this run said', () {
    container.read(bleAdvertisementsProvider)
      ..note(_id, _payload)
      ..note(_id, _service)
      ..note(_id, const BleAdvertisement());
    expect(known(), _service.over(_payload));
  });

  test('and what its saved record has kept', () async {
    await container
        .read(savedDevicesProvider.notifier)
        .touch(
          id: _id,
          name: 'Lamp',
          seenAt: DateTime(2026),
          advertised: _payload,
        );
    expect(known(), _payload);
    container.read(bleAdvertisementsProvider).note(_id, _service);
    expect(known(), _service.over(_payload));
  });
}
