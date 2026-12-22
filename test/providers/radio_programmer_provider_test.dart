// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/models/radio_target.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/file_share_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_programmer_provider.dart';
import 'package:liberated_bread_mobile/providers/serial_port_provider.dart';
import 'package:liberated_bread_mobile/services/baofeng_ble_programmer.dart';
import 'package:liberated_bread_mobile/services/codeplug_backup_store.dart';
import 'package:liberated_bread_mobile/services/plan_export_service.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';
import 'package:liberated_bread_mobile/services/mock_serial_port_service.dart';
import 'package:liberated_bread_mobile/services/radio_codec.dart';
import 'package:liberated_bread_mobile/services/serial_radio_programmer.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_radio_programmer.dart';

void main() {
  test('provides a real programmer over the app\'s BLE service', () {
    final container = ProviderContainer(
      overrides: [bleServiceProvider.overrideWithValue(FakeBleService())],
    );
    addTearDown(container.dispose);

    final programmer = container.read(radioProgrammerProvider);
    // Demo mode is a compile-time define, so under test this is the real
    // driver -- which is the arrangement worth pinning: the mock must not
    // reach a shipping build by accident.
    expect(isMockMode, isFalse);
    expect(programmer, isA<BaofengBleProgrammer>());
  });

  group('shareCodeplugBackupProvider', () {
    late Directory dir;
    late List<({ExportedFile file, Rect? origin})> shared;
    late ProviderContainer container;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('backup_share_test');
      shared = [];
      container = ProviderContainer(
        overrides: [
          fileShareProvider.overrideWithValue((files, {origin}) async {
            shared.add((file: files.single, origin: origin));
          }),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await dir.delete(recursive: true);
    });

    test('shares the stored image under the store\'s own name, with the '
        'anchor it was given', () async {
      final store = CodeplugBackupStore(dirResolver: () async => dir);
      final backup = await store.save(
        RadioCodeplug(
          modelId: 'uv-5r-mini',
          image: Uint8List.fromList([1, 2, 3, 4]),
          readAt: DateTime.utc(2026, 11, 30, 12),
        ),
      );
      const anchor = Rect.fromLTWH(10, 20, 48, 48);

      await container.read(shareCodeplugBackupProvider)(backup, origin: anchor);

      expect(shared.single.file.file.path, backup.file.path);
      expect(shared.single.file.displayName, backup.displayName);
      expect(shared.single.file.displayName, startsWith('uv-5r-mini_'));
      expect(shared.single.file.displayName, endsWith('.bin'));
      expect(shared.single.origin, anchor);
      expect(await shared.single.file.file.readAsBytes(), [1, 2, 3, 4]);
    });

    test('a backup that has since been pruned says so instead of sharing '
        'nothing', () async {
      final gone = CodeplugBackup(
        file: File('${dir.path}/uv-5r-mini_1.bin'),
        modelId: 'uv-5r-mini',
        takenAt: DateTime.utc(2026),
      );
      await expectLater(
        container.read(shareCodeplugBackupProvider)(gone),
        throwsA(
          isA<CodeplugBackupMissingException>().having(
            (e) => e.message,
            'message',
            contains('no longer saved'),
          ),
        ),
      );
      expect(shared, isEmpty);
    });
  });

  group('radioProgrammerForTransportProvider', () {
    test('Bluetooth is the Bluetooth programmer, overrides included', () {
      final fake = FakeRadioProgrammer();
      final container = ProviderContainer(
        overrides: [radioProgrammerProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(radioProgrammerForTransportProvider(RadioTransport.ble)),
        same(fake),
      );
    });

    test('a cable gets the cable driver, never the Bluetooth one', () {
      final container = ProviderContainer(
        overrides: [
          radioProgrammerProvider.overrideWithValue(FakeRadioProgrammer()),
          serialPortServiceProvider.overrideWithValue(MockSerialPortService()),
        ],
      );
      addTearDown(container.dispose);
      final cable = container.read(
        radioProgrammerForTransportProvider(RadioTransport.usb),
      );

      expect(
        cable,
        isA<SerialRadioProgrammer>(),
        reason: 'a port name must never reach the Bluetooth driver',
      );
      expect(cable.supports(uv5rProfile), isTrue);
      expect(cable.supports(uv5rMiniProfile), isFalse);
    });

    test('the cable driver is overridable on its own', () {
      final fake = FakeRadioProgrammer();
      final container = ProviderContainer(
        overrides: [serialRadioProgrammerProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(radioProgrammerForTransportProvider(RadioTransport.usb)),
        same(fake),
      );
    });
  });

  test('the decoder is the native one unless a test says otherwise', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(codeplugDecoderProvider), isA<CodeplugDecoder>());
  });
}
