// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Re-linking a saved BLE device moves the ROW, not just its line in the
// list: everything filed under the old identifier has to arrive under the
// new one, and nothing may be left behind to resurrect later.
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_advertisement.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_choice_provider.dart';
import 'package:liberated_bread_mobile/services/ble_credentials.dart';
import 'package:liberated_bread_mobile/services/device_credential_store.dart';
import 'package:liberated_bread_mobile/services/device_group_store.dart';
import 'package:liberated_bread_mobile/services/health_history_store.dart';
import 'package:liberated_bread_mobile/services/reading_history_store.dart';
import 'package:liberated_bread_mobile/services/panel_resolution_cache.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_key_store.dart';
import 'package:liberated_bread_mobile/services/saved_designs_store.dart';
import 'package:liberated_bread_mobile/services/saved_device_store.dart';
import 'package:liberated_bread_mobile/services/spec_choice_store.dart';
import 'package:liberated_bread_mobile/src/rust/api/health_api.dart'
    show BloodPressureReadingDto;
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/in_memory_settings_store.dart';

const _old = 'OLD-UUID-FROM-ANOTHER-PHONE';
const _new = 'NEW-UUID-ON-THIS-PHONE';

const _reading = BloodPressureReadingDto(
  systolicMmhg: 120,
  diastolicMmhg: 80,
  meanArterialMmhg: 93,
  pulseBpm: 72,
  measuredAt: '2026-11-08T14:30:00',
  userSlot: 1,
  irregularHeartbeat: false,
  sufficientRest: true,
  convertedFromKpa: false,
);

SavedDesign _design(String hash) => SavedDesign(
  name: 'Heart $hash',
  cid: 7,
  kind: 'picture',
  contentHash: hash,
  savedAt: DateTime(2026, 11, 1),
);

void main() {
  late SharedPreferences prefs;
  late SavedDevicesNotifier saved;
  late DeviceGroupsNotifier groups;
  late SpecChoicesNotifier choices;
  late SavedDesignsStore designs;
  late PanelResolutionCache panels;
  late HealthHistoryStore health;
  late InMemorySettingsStore secrets;
  late RabbitAirKeyStore rabbitAir;
  late DeviceCredentialStore credentials;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    saved = SavedDevicesNotifier(SavedDeviceStore(prefs));
    groups = DeviceGroupsNotifier(DeviceGroupStore(prefs));
    choices = SpecChoicesNotifier(SpecChoiceStore(prefs));
    designs = SavedDesignsStore(prefs);
    panels = PanelResolutionCache(prefs);
    health = HealthHistoryStore(prefs);
    secrets = InMemorySettingsStore();
    rabbitAir = RabbitAirKeyStore(secrets);
    credentials = DeviceCredentialStore(secrets);

    await saved.save(
      SavedDevice(
        id: _old,
        name: 'Desk lamp',
        lastSeen: DateTime(2026, 10, 1),
        category: 'light',
        specKey: 'Lamp|Acme',
      ),
    );
    await saved.save(
      SavedDevice(id: 'OTHER', name: 'Kettle', lastSeen: DateTime(2026, 9, 1)),
    );
  });

  Future<({bool secretMoved})> relink({String? name}) => relinkDevice(
    savedDevices: saved,
    groups: groups,
    oldId: _old,
    newId: _new,
    newName: name,
    now: DateTime(2026, 12, 1),
    specChoices: choices,
    specChoiceMap: SpecChoiceStore(prefs).load(),
    savedDesigns: designs,
    panelResolutions: panels,
    healthHistory: health,
    readingHistory: ReadingHistoryStore(prefs),
    rabbitAir: rabbitAir,
    credentials: credentials,
  );

  test('the row moves with its name, category and matched spec', () async {
    await relink(name: 'Desk lamp');

    expect(saved.byId(_old), isNull);
    final moved = saved.byId(_new)!;
    expect(moved.name, 'Desk lamp');
    expect(moved.category, 'light');
    expect(moved.specKey, 'Lamp|Acme');
    expect(moved.lastSeen, DateTime(2026, 12, 1));
    // The neighbour is untouched.
    expect(saved.byId('OTHER')!.name, 'Kettle');
    // And it is what a relaunch reads, not just what is in memory.
    expect(SavedDeviceStore(prefs).load().map((d) => d.id), [_new, 'OTHER']);
  });

  test('and with what it was known to advertise', () async {
    const heard = BleAdvertisement(companyIds: [961]);
    await saved.save(saved.byId(_old)!.copyWith(advertised: heard));
    await relink();
    expect(saved.byId(_new)!.advertised, heard);
  });

  test('group memberships keep their groups and their positions', () async {
    final first = await groups.create(
      name: 'Office',
      deviceIds: ['OTHER', _old, 'net:1.2.3.4'],
    );
    final second = await groups.create(name: 'Lights', deviceIds: [_old]);
    final third = await groups.create(name: 'Kitchen', deviceIds: ['OTHER']);

    await relink();

    final after = {
      for (final g in DeviceGroupStore(prefs).load()) g.id: g.deviceIds,
    };
    expect(after[first.id], ['OTHER', _new, 'net:1.2.3.4']);
    expect(after[second.id], [_new]);
    expect(after[third.id], ['OTHER']);
    expect(
      DeviceGroupStore(prefs).load().expand((g) => g.deviceIds),
      isNot(contains(_old)),
    );
  });

  test(
    'a group that already holds the new id does not list it twice',
    () async {
      final group = await groups.create(
        name: 'Office',
        deviceIds: [_new, 'OTHER', _old],
      );
      await relink();
      expect(
        DeviceGroupStore(
          prefs,
        ).load().firstWhere((g) => g.id == group.id).deviceIds,
        [_new, 'OTHER'],
      );
    },
  );

  test(
    'every per-device preference arrives and nothing stays behind',
    () async {
      await choices.choose(_old, 'Lamp v2|Acme');
      await designs.replaceAll(_old, [_design('a'), _design('b')]);
      await panels.set(_old, 32, 16);
      await health.save(
        _old,
        const HealthHistory(bloodPressureReadings: [_reading]),
      );
      await rabbitAir.saveUserKey(
        'ble-$_old',
        '00112233445566778899aabbccddeeff',
      );

      final readings = ReadingHistoryStore(prefs);
      SavedReading reading(String text, int day) =>
          SavedReading(text: text, unit: 'm', at: DateTime(2026, 10, day));
      await readings.save(_old, [reading('3', 3), reading('1', 1)]);
      await readings.save(_new, [reading('2', 2)]);

      final result = await relink();

      expect(readings.load(_new).map((r) => r.text), ['3', '2', '1']);
      expect(readings.load(_old), isEmpty);
      expect(SpecChoiceStore(prefs).load(), {_new: 'Lamp v2|Acme'});
      expect(designs.load(_new).map((d) => d.contentHash), ['a', 'b']);
      expect(designs.load(_old), isEmpty);
      expect(panels.get(_new), (width: 32, height: 16));
      expect(panels.get(_old), isNull);
      expect(health.load(_new).bloodPressureReadings, hasLength(1));
      expect(health.load(_old).isEmpty, isTrue);
      expect(result.secretMoved, isTrue);
      expect(await rabbitAir.userKey('ble-$_new'), isNotNull);
      expect(await rabbitAir.userKey('ble-$_old'), isNull);

      // The assertion that catches a store nobody listed: no preference key
      // and no stored value still names the old identifier.
      for (final key in prefs.getKeys()) {
        expect(key, isNot(contains(_old)), reason: 'key $key');
        expect(
          '${prefs.get(key)}',
          isNot(contains(_old)),
          reason: 'value under $key',
        );
      }
      expect(secrets.values.keys.where((k) => k.contains(_old)), isEmpty);
    },
  );

  test(
    'a key already held for the new identifier is not overwritten',
    () async {
      await rabbitAir.saveUserKey(
        'ble-$_old',
        '00112233445566778899aabbccddeeff',
      );
      await rabbitAir.saveUserKey(
        'ble-$_new',
        'ffeeddccbbaa99887766554433221100',
      );

      final result = await relink();

      expect(result.secretMoved, isFalse);
      expect(
        await rabbitAir.userKey('ble-$_new'),
        'ffeeddccbbaa99887766554433221100',
      );
      expect(await rabbitAir.userKey('ble-$_old'), isNull);
    },
  );

  test('its owner\'s details move, and go when it is forgotten', () async {
    final store = DeviceCredentialStore(secrets);
    await store.save(bleCredentialIdentity(_old), 'pin', '1234');
    expect((await relink()).secretMoved, isTrue);
    expect(await store.credentials(bleCredentialIdentity(_old)), isEmpty);
    expect(await store.credentials(bleCredentialIdentity(_new)), {
      'pin': '1234',
    });

    await forgetDevice(
      savedDevices: saved,
      groups: groups,
      deviceId: _new,
      credentials: store,
    );
    expect(await store.credentials(bleCredentialIdentity(_new)), isEmpty);
  });

  test('a restored phone has no key to carry, and says so', () async {
    final result = await relink();
    expect(result.secretMoved, isFalse);
    expect(await rabbitAir.userKey('ble-$_new'), isNull);
  });

  test(
    'a row the new id already has keeps its own match and designs',
    () async {
      await saved.save(
        SavedDevice(
          id: _new,
          name: 'Desk lamp',
          lastSeen: DateTime(2026, 11, 30),
          category: 'light',
          specKey: 'Lamp v3|Acme',
        ),
      );
      await choices.choose(_new, 'Lamp v3|Acme');
      await choices.choose(_old, 'Lamp v2|Acme');
      await designs.replaceAll(_new, [_design('b')]);
      await designs.replaceAll(_old, [_design('a'), _design('b')]);

      await relink();

      expect(saved.byId(_new)!.specKey, 'Lamp v3|Acme');
      expect(SpecChoiceStore(prefs).load(), {_new: 'Lamp v3|Acme'});
      // Merged, and the design both had is there once.
      expect(designs.load(_new).map((d) => d.contentHash).toSet(), {'a', 'b'});
      expect(designs.load(_new), hasLength(2));
      expect(saved.byId(_old), isNull);
    },
  );

  test('a padlock keeps its password, and a newer one wins', () async {
    await credentials.save(bleCredentialIdentity(_old), 'unlock', '0102');
    await credentials.save(bleCredentialIdentity(_old), 'admin', '0304');
    await credentials.save(bleCredentialIdentity(_new), 'admin', 'ffff');
    expect((await relink()).secretMoved, isTrue);
    expect(await credentials.credentials(bleCredentialIdentity(_new)), {
      'unlock': '0102',
      'admin': 'ffff',
    });
    expect(await credentials.credentials(bleCredentialIdentity(_old)), isEmpty);
  });

  test('re-linking a device to itself changes nothing', () async {
    await groups.create(name: 'Office', deviceIds: [_old]);
    await relinkDevice(
      savedDevices: saved,
      groups: groups,
      oldId: _old,
      newId: _old,
    );
    expect(saved.byId(_old)!.name, 'Desk lamp');
    expect(DeviceGroupStore(prefs).load().single.deviceIds, [_old]);
  });
}
