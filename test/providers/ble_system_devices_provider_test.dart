// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Devices the phone is already connected to: which services the system is
// asked about, how the answer joins a scan, and the provider degrading to
// nothing on a stack that cannot answer.
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/ble_system_devices_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/mattel_mpid_ble_service.dart';
import 'package:liberated_bread_mobile/services/mock_ble_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

CatalogueSpec _entry(String name, int index, List<String> gatt) =>
    CatalogueSpec(
      index: index,
      key: '$name.yaml',
      yaml: '',
      identity: SpecIdentityDto(
        deviceName: name,
        manufacturer: 'Test',
        localNamePrefixes: const [],
        localNames: const [],
        serviceUuids: const [],
        companyIds: Uint16List(0),
        macPrefixes: const [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: const [],
        lanProtocols: const [],
        nameMatchers: const [],
        txtMatchGroups: const [],
        platformFallbackTypes: const [],
      ),
      protocolHandler: null,
      gattServiceUuids: gatt,
    );

class _Catalogue implements SpecCatalogue {
  @override
  final List<CatalogueSpec> specs;
  _Catalogue(this.specs);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A BLE stack that can name system-connected devices, recording the ask.
class _ListingBle extends MockBleService implements BleSystemDevices {
  final List<IoTDevice> answer;
  final asked = <List<String>>[];
  _ListingBle(this.answer);

  @override
  Future<List<IoTDevice>> systemDevices(List<String> serviceUuids) async {
    asked.add(serviceUuids);
    return answer;
  }
}

/// A stack that answers the way CoreBluetooth does: the devices exposing
/// ANY of the services asked about.
class _ServiceBle extends MockBleService implements BleSystemDevices {
  final Map<String, Set<String>> exposes;
  _ServiceBle(this.exposes);

  @override
  Future<List<IoTDevice>> systemDevices(List<String> serviceUuids) async => [
    for (final entry in exposes.entries)
      if (serviceUuids.any(entry.value.contains)) _device(entry.key),
  ];
}

IoTDevice _device(String id, {int rssi = rssiUnavailable}) => IoTDevice(
  id: id,
  name: 'Pad $id',
  rssi: rssi,
  isConnectable: true,
  discoveredAt: DateTime(2026, 11, 30),
);

void main() {
  const walkingPad = '0000fe00-0000-1000-8000-00805f9b34fb';
  const vendor = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';

  group('systemDeviceServiceFilter', () {
    test('every declared service once, without the ones everything has', () {
      final filter = systemDeviceServiceFilter([
        _entry('pad', 0, [
          walkingPad,
          '180A',
          '0000180f-0000-1000-8000-'
              '00805f9b34fb',
        ]),
        _entry('uart', 1, [vendor, 'FE00', ' 1800 ', '1801']),
        _entry('none', 2, const []),
      ]);
      // FE00 and its 128-bit spelling are one service; the first spelling
      // seen is the one asked with.
      expect(filter, [vendor, walkingPad]);
    });

    test('nothing to ask about is an empty filter', () {
      expect(systemDeviceServiceFilter(const []), isEmpty);
      expect(
        systemDeviceServiceFilter([
          _entry('generic', 0, ['1800', '180f']),
        ]),
        isEmpty,
      );
    });
  });

  group('mergeSystemDevices', () {
    test('adds the ones the scan did not hear, after the ones it did', () {
      final heard = _device('A', rssi: -60);
      final merged = mergeSystemDevices(
        [heard],
        [_device('A'), _device('B'), _device('B')],
      );
      expect(merged.map((d) => d.id), ['A', 'B']);
      // The scanned row wins: it has a measured signal.
      expect(merged.first.rssi, -60);
      expect(isSystemConnectedSighting(merged.first), isFalse);
      expect(isSystemConnectedSighting(merged.last), isTrue);
    });

    test('nothing connected leaves the scan list as it was', () {
      final scanned = [_device('A', rssi: -50)];
      expect(identical(mergeSystemDevices(scanned, const []), scanned), isTrue);
    });
  });

  group('systemDeviceSpecName', () {
    IoTDevice found(List<String> services) => IoTDevice(
      id: 'X',
      name: '',
      rssi: rssiUnavailable,
      isConnectable: true,
      discoveredAt: DateTime(2026, 11, 30),
      serviceUuids: services,
    );

    test('names the one spec that declares the service', () {
      final specs = [
        _entry('Pad', 0, ['FE00']),
        _entry('Lock', 1, [vendor]),
      ];
      expect(systemDeviceSpecName(found([walkingPad]), specs), 'Pad');
    });

    test('a service two products share names neither, and no service '
        'names nothing', () {
      final specs = [
        _entry('Lock', 0, [vendor]),
        _entry('Opener', 1, [vendor]),
      ];
      expect(systemDeviceSpecName(found([vendor]), specs), isNull);
      expect(systemDeviceSpecName(found(const []), specs), isNull);
      expect(systemDeviceSpecName(found([walkingPad]), specs), isNull);
    });
  });

  group('bleSystemDevicesProvider', () {
    ProviderContainer container(BleService ble, List<CatalogueSpec> specs) {
      final c = ProviderContainer(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          specCatalogueProvider.overrideWith((ref) async => _Catalogue(specs)),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('asks the stack about the catalogue\'s services', () async {
      final ble = _ListingBle([_device('PAD-1')]);
      addTearDown(ble.dispose);
      final c = container(ble, [
        _entry('pad', 0, [walkingPad, '180a']),
      ]);

      final found = await c.read(bleSystemDevicesProvider.future);

      expect(found.single.id, 'PAD-1');
      expect(ble.asked, [
        [walkingPad],
      ]);
    });

    test('says which service each device was found by', () async {
      // PAD exposes the WalkingPad service, LOCK the vendor one; the stack
      // answers "any of these", so the provider has to narrow it down.
      final ble = _ServiceBle({
        'PAD': {walkingPad},
        'LOCK': {vendor},
      });
      addTearDown(ble.dispose);
      const other = '0000aaaa-0000-1000-8000-00805f9b34fb';
      final specs = [
        _entry('pad', 0, [walkingPad]),
        _entry('lock', 1, [vendor]),
        _entry('lamp', 2, [other]),
      ];
      final c = container(ble, specs);

      final found = await c.read(bleSystemDevicesProvider.future);
      final byId = {for (final d in found) d.id: d};

      expect(byId.keys, unorderedEquals(['PAD', 'LOCK']));
      expect(byId['PAD']!.serviceUuids, [walkingPad]);
      expect(byId['LOCK']!.serviceUuids, [vendor]);
      expect(isSystemConnectedSighting(byId['PAD']!), isTrue);
      expect(systemDeviceSpecName(byId['PAD']!, specs), 'pad');
      expect(systemDeviceSpecName(byId['LOCK']!, specs), 'lock');
    });

    test('the narrowing is bounded on a stack that answers everything '
        'with everything', () async {
      final ble = _ListingBle([_device('PAD-9')]);
      addTearDown(ble.dispose);
      final specs = [
        for (var i = 0; i < 400; i++)
          _entry('s$i', i, [
            '0000${(0x2000 + i).toRadixString(16)}-0000-1000-8000-00805f9b34fb',
          ]),
      ];
      final found = await container(
        ble,
        specs,
      ).read(bleSystemDevicesProvider.future);
      expect(found.single.id, 'PAD-9');
      // The one whole-filter question, then at most the budget.
      expect(ble.asked.length, lessThanOrEqualTo(65));
    });

    test('reaches the real stack through the Mattel session wrapper', () async {
      final inner = _ListingBle([_device('PAD-2')]);
      addTearDown(inner.dispose);
      final c = container(MattelMpidBleService(inner), [
        _entry('pad', 0, [walkingPad]),
      ]);

      final found = await c.read(bleSystemDevicesProvider.future);
      expect(found.single.id, 'PAD-2');
    });

    test('a stack that cannot answer yields nothing, and so does a '
        'catalogue with nothing to ask about', () async {
      final plain = MockBleService();
      addTearDown(plain.dispose);
      expect(
        await container(plain, [
          _entry('pad', 0, [walkingPad]),
        ]).read(bleSystemDevicesProvider.future),
        isEmpty,
      );

      final ble = _ListingBle([_device('PAD-3')]);
      addTearDown(ble.dispose);
      expect(
        await container(ble, const []).read(bleSystemDevicesProvider.future),
        isEmpty,
      );
      expect(ble.asked, isEmpty);
    });
  });
}
