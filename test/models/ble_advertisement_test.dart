// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_advertisement.dart';

void main() {
  const heard = BleAdvertisement(
    serviceUuids: ['fee7'],
    companyIds: [961],
    manufacturerData: {
      961: [1, 0, 255],
    },
  );

  test('comes back from storage as it went in', () {
    final stored = jsonDecode(jsonEncode(heard.toJson()));
    expect(BleAdvertisement.fromJson(stored), heard);
  });

  test('a payload alone is worth keeping', () {
    const only = BleAdvertisement(
      manufacturerData: {
        961: [1],
      },
    );
    expect(only.isEmpty, isFalse);
    expect(const BleAdvertisement().isEmpty, isTrue);
  });

  // On Apple platforms a device's packets come one at a time, and opening it
  // right after a scan starts can be on the strength of only one.
  test('a sighting that heard less takes nothing from an earlier one', () {
    expect(const BleAdvertisement().over(heard), heard);
    expect(heard.over(null), heard);
    expect(
      const BleAdvertisement(companyIds: [961]).over(heard),
      heard,
      reason: 'the payload is left out until the catalogue has loaded',
    );
    expect(
      const BleAdvertisement(serviceUuids: ['fee8']).over(heard),
      const BleAdvertisement(
        serviceUuids: ['fee8'],
        companyIds: [961],
        manufacturerData: {
          961: [1, 0, 255],
        },
      ),
      reason: 'the newest word on each thing',
    );
  });

  test('anything unreadable reads as nothing heard', () {
    // One bad field must not cost the user their saved list.
    for (final stored in <Object?>[
      null,
      'text',
      <String, dynamic>{},
      <String, dynamic>{'serviceUuids': 'fee7'},
      <String, dynamic>{
        'companyIds': ['961'],
      },
      <String, dynamic>{
        'manufacturerData': <String, dynamic>{'not a number': <int>[]},
      },
    ]) {
      expect(BleAdvertisement.fromJson(stored), isNull, reason: '$stored');
    }
  });

  test('service data is kept from a sighting and never saved', () {
    const uuid = '0000181b-0000-1000-8000-00805f9b34fb';
    const heard = BleAdvertisement(
      companyIds: [1],
      serviceData: {
        uuid: [1, 2],
      },
    );
    expect(heard.toJson().keys, ['companyIds']);
    const later = BleAdvertisement(companyIds: [2]);
    expect(later.over(heard).serviceData, heard.serviceData);
  });
}
