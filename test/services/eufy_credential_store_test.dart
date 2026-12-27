// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/eufy_cloud_service.dart';
import 'package:liberated_bread_mobile/services/eufy_credential_store.dart';

import '../fakes/in_memory_settings_store.dart';

EufyAccount _account({List<EufyDevice>? devices}) => EufyAccount(
  userId: '42',
  email: 'someone@example.com',
  broker: 'broker.example',
  devices:
      devices ??
      const [
        EufyDevice(
          stationSn: 'ST-001',
          secretKey: 'aabbccddeeff',
          dskKey: 'DSK-ABC',
          dskExpiration: '1798761600',
          p2pDid: 'P2P-XYZ',
          p2pConn: 'INIT-STRING',
          address: '192.0.2.7',
          name: 'Garage E1',
          model: 'E1',
          sku: 'A5400',
        ),
      ],
);

void main() {
  group('EufyCredentialStore', () {
    test('saves the account and a printer under their own keys', () async {
      final backing = InMemorySettingsStore();
      await EufyCredentialStore(backing).save(_account());

      expect(backing.values['eufy.account.user_id'], '42');
      expect(backing.values['eufy.account.email'], 'someone@example.com');
      expect(backing.values['eufy.ST-001.secret_key'], 'aabbccddeeff');
      expect(backing.values['eufy.ST-001.dsk_key'], 'DSK-ABC');
      expect(backing.values['eufy.ST-001.p2p_did'], 'P2P-XYZ');
      expect(backing.values['eufy.ST-001.name'], 'Garage E1');
      expect(backing.values['eufy.ST-001.model'], 'E1');
    });

    test('reads a printer back, and null when its key is absent', () async {
      final store = EufyCredentialStore(InMemorySettingsStore());
      await store.save(_account());

      final found = await store.credentials('ST-001');
      expect(found, isNotNull);
      expect(found!.secretKey, 'aabbccddeeff');
      expect(found.dskKey, 'DSK-ABC');
      expect(found.dskExpiration, '1798761600');
      expect(found.model, 'E1');
      expect(found.p2pConn, 'INIT-STRING');
      expect(found.address, '192.0.2.7');
      expect(found.p2pLicense, isNull);

      expect(await store.credentials('ST-UNKNOWN'), isNull);
    });

    test('reads the account secrets back, null when none stored', () async {
      final store = EufyCredentialStore(InMemorySettingsStore());
      expect(await store.account(), isNull);

      await store.save(_account());
      final account = await store.account();
      expect(account!.userId, '42');
      expect(account.email, 'someone@example.com');
      expect(account.broker, 'broker.example');
      expect(account.devices.single.stationSn, 'ST-001');
    });

    test('a sign-in from before brokers were kept has the usual one', () async {
      final backing = InMemorySettingsStore({
        'eufy.account.user_id': '42',
        'eufy.account.email': 'someone@example.com',
      });
      final account = await EufyCredentialStore(backing).account();
      expect(account!.broker, 'make-mqtt.ankermake.com');
      expect(account.devices, isEmpty);
    });

    test('lists stored serials and leaves the account scope out', () async {
      final store = EufyCredentialStore(InMemorySettingsStore());
      await store.save(
        _account(
          devices: const [
            EufyDevice(stationSn: 'ST-001', secretKey: 'k1'),
            EufyDevice(stationSn: 'ST-002', secretKey: 'k2'),
          ],
        ),
      );
      expect(await store.stationSerials(), ['ST-001', 'ST-002']);
    });

    test('does not write an absent DSK as an empty key', () async {
      final backing = InMemorySettingsStore();
      await EufyCredentialStore(
        backing,
      ).saveDevice(const EufyDevice(stationSn: 'ST-001', secretKey: 'k1'));
      expect(backing.values.containsKey('eufy.ST-001.dsk_key'), isFalse);
      expect(backing.values['eufy.ST-001.secret_key'], 'k1');
    });

    test(
      'a printer with only its P2P half is kept, and is on the list',
      () async {
        final store = EufyCredentialStore(InMemorySettingsStore());
        await store.save(
          _account(
            devices: const [
              EufyDevice(stationSn: 'ST-001', p2pDid: 'P2P', dskKey: 'DSK'),
            ],
          ),
        );
        final printer = (await store.account())!.devices.single;
        expect((printer.p2pDid, printer.dskKey), ('P2P', 'DSK'));
        expect(printer.secretKey, isNull);
      },
    );

    test('a sign-in that brings less takes nothing away', () async {
      final store = EufyCredentialStore(InMemorySettingsStore());
      await store.save(_account());
      await store.save(
        _account(
          devices: const [EufyDevice(stationSn: 'ST-001', secretKey: 'new')],
        ),
      );
      final printer = await store.credentials('ST-001');
      expect((printer!.secretKey, printer.dskKey), ('new', 'DSK-ABC'));
      expect((printer.p2pDid, printer.address), ('P2P-XYZ', '192.0.2.7'));
    });

    test(
      'where a printer was found does not bring a forgotten one back',
      () async {
        final backing = InMemorySettingsStore();
        final store = EufyCredentialStore(backing);
        await store.save(_account());
        await store.foundAt('ST-001', '192.168.1.99');
        expect((await store.credentials('ST-001'))!.address, '192.168.1.99');

        await store.forgetAll();
        await store.foundAt('ST-001', '192.168.1.99');
        expect(backing.values, isEmpty);
      },
    );

    test(
      'another account takes the place of the last, printers and all',
      () async {
        final backing = InMemorySettingsStore();
        final store = EufyCredentialStore(backing);
        await store.save(_account());
        await store.save(
          const EufyAccount(
            userId: '43',
            email: 'other@example.com',
            broker: 'broker.example',
            devices: [EufyDevice(stationSn: 'ST-002', secretKey: '001122')],
          ),
        );
        expect(await store.stationSerials(), ['ST-002']);
        expect((await store.account())!.userId, '43');
      },
    );

    test('forgetDevice clears one printer only', () async {
      final store = EufyCredentialStore(InMemorySettingsStore());
      await store.save(
        _account(
          devices: const [
            EufyDevice(stationSn: 'ST-001', secretKey: 'k1'),
            EufyDevice(stationSn: 'ST-002', secretKey: 'k2'),
          ],
        ),
      );
      await store.forgetDevice('ST-001');
      expect(await store.credentials('ST-001'), isNull);
      expect(await store.credentials('ST-002'), isNotNull);
      expect(await store.account(), isNotNull);
    });

    test('forgetAll wipes every printer and the account', () async {
      final backing = InMemorySettingsStore();
      final store = EufyCredentialStore(backing);
      await store.save(_account());

      await store.forgetAll();
      expect(await store.stationSerials(), isEmpty);
      expect(await store.account(), isNull);
      expect(backing.values.keys.where((k) => k.startsWith('eufy.')), isEmpty);
    });
  });
}
