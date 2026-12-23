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
}
