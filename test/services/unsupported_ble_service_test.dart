// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/unsupported_ble_service.dart';

void main() {
  group('bleUnsupportedReasonFor', () {
    test('Windows has no Bluetooth backend, and says which build', () {
      expect(
        bleUnsupportedReasonFor('windows'),
        UnsupportedBleService.windowsReason,
      );
      expect(UnsupportedBleService.windowsReason, contains('Windows'));
    });

    test('every platform flutter_blue_plus federates keeps the real stack', () {
      for (final os in ['android', 'ios', 'linux', 'macos']) {
        expect(bleUnsupportedReasonFor(os), isNull, reason: os);
      }
    });
  });

  group('UnsupportedBleService', () {
    const ble = UnsupportedBleService('no Bluetooth here');

    Matcher refusal() => isA<BleNoRadioException>().having(
      (e) => e.message,
      'message',
      'no Bluetooth here',
    );

    test('a scan ends as "no radio", not as a denied permission', () async {
      // False would be drawn as "Bluetooth permission needed".
      expect(await ble.requestPermissions(), isTrue);
      await expectLater(ble.scan(), emitsError(refusal()));
      await expectLater(ble.scan(timeout: null), emitsError(refusal()));
    });

    test('the adapter never reports ready, so nothing restarts a scan', () {
      expect(ble.adapterReady(), emitsInOrder([false, emitsDone]));
    });

    test('everything that needs a link refuses with the reason', () async {
      await expectLater(ble.connect('d'), throwsA(refusal()));
      await expectLater(ble.discoverServices('d'), throwsA(refusal()));
      await expectLater(
        ble.readCharacteristic('d', 's', 'c'),
        throwsA(refusal()),
      );
      await expectLater(
        ble.writeCharacteristic('d', 's', 'c', const [1]),
        throwsA(refusal()),
      );
      await expectLater(
        ble.subscribeCharacteristic('d', 's', 'c'),
        emitsError(refusal()),
      );
      await expectLater(ble.mtu('d'), throwsA(refusal()));
      await expectLater(ble.readRssi('d'), throwsA(refusal()));
    });

    test('teardown is harmless: nothing was ever connected', () async {
      await ble.stopScan();
      await ble.disconnect('d');
      expect(ble.recentNotifications('d', 's', 'c'), isEmpty);
      expect(ble.connectionState('d'), emits(BleConnectionState.disconnected));
    });
  });
}
