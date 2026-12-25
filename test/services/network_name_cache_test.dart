// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/network_name_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<NetworkNameCache> cache([
    Map<String, Object> stored = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(stored);
    return NetworkNameCache(await SharedPreferences.getInstance());
  }

  test('a device is keyed by its USN, not by what it was asked', () {
    expect(
      NetworkNameCache.keyForUsn('uuid:roku:ecp:X00100000001'),
      'uuid:roku:ecp:x00100000001',
    );
    expect(
      NetworkNameCache.keyForUsn('uuid:abc::upnp:rootdevice'),
      NetworkNameCache.keyForUsn('uuid:ABC::urn:x:device:tv:1'),
    );
    for (final usn in [null, '', 'uuid:', 'upnp:rootdevice']) {
      expect(NetworkNameCache.keyForUsn(usn), isNull, reason: '$usn');
    }
  });

  test('a renamed device is remembered by its new name', () async {
    final names = await cache();
    await names.remember('uuid:tv', 'Den TV');
    await names.remember('uuid:tv', 'Office TV');
    expect(names.nameFor('uuid:tv'), 'Office TV');
    expect(names.nameFor('uuid:other'), isNull);
  });

  test('the oldest names go when it is full', () async {
    final names = await cache();
    for (var i = 0; i <= NetworkNameCache.maxEntries; i++) {
      await names.remember('uuid:$i', 'TV $i');
    }
    expect(names.nameFor('uuid:0'), isNull);
    expect(names.nameFor('uuid:1'), 'TV 1');
  });

  test('an unreadable store is an empty one', () async {
    final names = await cache({'network_device_names_v1': '[{"key":1},'});
    expect(names.nameFor('uuid:tv'), isNull);
    await names.remember('uuid:tv', 'Den TV');
    expect(names.nameFor('uuid:tv'), 'Den TV');
  });
}
