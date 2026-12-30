// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/device_description_provider.dart';
import 'package:liberated_bread_mobile/services/number_registry.dart';

String _table(Map<String, String> rows) {
  final keys = rows.keys.toList()..sort();
  return keys.map((k) => '$k\t${rows[k]}\n').join();
}

final _registry = NumberRegistry(
  addressBlocks: [
    RegistryTable.parse(
      _table({'C47C8D6': 'HHCC Plant Technology'}),
      keyWidth: 7,
    ),
    RegistryTable.parse(
      _table({
        'A4CF12': 'Espressif Inc.',
        'B894D9': 'Texas Instruments',
        '001788': 'Philips Lighting BV',
      }),
      keyWidth: 6,
    ),
  ],
  companyIds: RegistryTable.parse(
    _table({
      '00961': 'Ember Technologies',
      '00089': 'Nordic Semiconductor ASA',
      '00076': 'Apple, Inc.',
    }),
    keyWidth: 5,
  ),
  serviceUuids: RegistryTable.parse(
    _table({'180f': 'Battery Service', '181a': 'Environmental Sensing'}),
    keyWidth: 4,
  ),
);

IoTDevice _device({
  String id = 'A4:CF:12:11:22:33',
  String name = '',
  List<String> serviceUuids = const [],
  List<int> companyIds = const [],
  Map<int, List<int>> manufacturerData = const {},
}) => IoTDevice(
  id: id,
  name: name,
  rssi: -50,
  isConnectable: true,
  discoveredAt: DateTime(2026),
  serviceUuids: serviceUuids,
  companyIds: companyIds,
  manufacturerData: manufacturerData,
);

/// An iBeacon frame body: type 0x02, length 0x15, then UUID/major/minor/power.
const _iBeacon = [0x02, 0x15, 0x49, 0x4e, 0x54, 0x45, 0x4c, 0x4c, 0x49];

void main() {
  group('describeDevice', () {
    test('names the maker of a device that advertises nothing at all', () {
      // The case the scan list handled worst: no name, no services, no
      // manufacturer data. The address block is the only thing left.
      // Espressif made the radio, not the device, so it is not the maker:
      // it is said as the radio's, in its display form.
      final d = describeDevice(_device(), _registry);
      expect(d.addressVendor, 'Espressif');
      expect(d.maker, isNull);
      expect(d.radioVendor, 'Espressif');
      expect(d.summary, 'Espressif radio');
    });

    test('a block registered to a product vendor names the maker', () {
      final d = describeDevice(_device(id: '00:17:88:11:22:33'), _registry);
      expect(d.addressVendor, 'Philips Lighting');
      expect(d.maker, 'Philips Lighting');
      expect(d.radioVendor, isNull);
      expect(d.summary, 'Philips Lighting');
    });

    test('a radio vendor company id yields to a product vendor block', () {
      // Nordic's company ID is the SDK default a firmware never changed; the
      // address block is the better answer to whose device this is.
      final d = describeDevice(
        _device(id: '00:17:88:11:22:33', companyIds: [0x0059]),
        _registry,
      );
      expect(d.companies, ['Nordic']);
      expect(d.maker, 'Philips Lighting');
      expect(d.radioVendor, isNull);
    });

    test('names standard services when capabilities are advertised', () {
      final d = describeDevice(
        _device(
          serviceUuids: const [
            '0000180f-0000-1000-8000-00805f9b34fb',
            '0000181a-0000-1000-8000-00805f9b34fb',
          ],
        ),
        _registry,
      );
      expect(d.standardServices, ['Battery Service', 'Environmental Sensing']);
      expect(d.vendorServiceCount, 0);
      expect(
        d.summary,
        'Espressif radio · Battery Service, Environmental Sensing',
      );
    });

    test('counts vendor services rather than printing raw UUIDs', () {
      final d = describeDevice(
        _device(
          serviceUuids: const [
            'fc543622-236c-4c94-8fa9-944a3e5353fa',
            'fc543621-236c-4c94-8fa9-944a3e5353fa',
          ],
        ),
        _registry,
      );
      expect(d.standardServices, isEmpty);
      expect(d.vendorServiceCount, 2);
      expect(d.summary, 'Espressif radio · 2 custom services');
    });

    test('a single custom service is singular', () {
      final d = describeDevice(
        _device(serviceUuids: const ['fc543622-236c-4c94-8fa9-944a3e5353fa']),
        _registry,
      );
      expect(d.summary, 'Espressif radio · 1 custom service');
    });

    test('the advertised company id outranks the address block', () {
      // A Texas Instruments block under an Ember company ID is an Ember mug,
      // not a TI product: the firmware author picked the company ID, whoever
      // assembled the radio picked the address.
      final d = describeDevice(
        _device(id: 'B8:94:D9:11:22:33', companyIds: const [961]),
        _registry,
      );
      expect(d.addressVendor, 'Texas Instruments');
      expect(d.maker, 'Ember Technologies');
    });

    group('a device that also speaks iBeacon', () {
      // Regression: a Govee H5075 sends an Apple iBeacon in its scan
      // response and leads its advert with Govee's own (SIG-unassigned)
      // 0xEC88. The row read "Apple · 1 custom service".
      final h5075 = _device(
        id: 'A4:C1:38:11:22:33',
        name: 'GVH5075_1A2B',
        companyIds: const [0x004C, 0xEC88],
        manufacturerData: const {
          0x004C: _iBeacon,
          0xEC88: [0x00, 0x03, 0x6d, 0x1c, 0x64, 0x00],
        },
        serviceUuids: const ['0000ec88-0000-1000-8000-00805f9b34fb'],
      );

      test('names the maker by its own company id', () {
        final d = describeDevice(
          h5075,
          _registry,
          specCompanies: const {0xEC88: 'Govee'},
        );
        expect(d.maker, 'Govee');
        expect(d.companies, ['Govee', 'Apple']);
        expect(d.summary, 'Govee · 1 custom service');
      });

      test('ranks the iBeacon last even when its own id is unnamed', () {
        // Nobody can name 0xEC88 here, so Apple is all there is, and it
        // is said: falling back is fine, outranking the device is not.
        final d = describeDevice(h5075, _registry);
        expect(d.companies, ['Apple']);
      });

      test('an Apple record that is not an iBeacon keeps its place', () {
        // A real Apple device's continuity record, ahead of a vendor ID.
        final d = describeDevice(
          _device(
            companyIds: const [0x004C, 961],
            manufacturerData: const {
              0x004C: [0x10, 0x05, 0x01],
              961: [0x01],
            },
          ),
          _registry,
        );
        expect(d.companies, ['Apple', 'Ember Technologies']);
      });

      test('the registry name wins over a spec\'s', () {
        final d = describeDevice(
          _device(companyIds: const [961]),
          _registry,
          specCompanies: const {961: 'Someone Else'},
        );
        expect(d.maker, 'Ember Technologies');
      });
    });

    test('unknown company ids and unassigned blocks contribute nothing', () {
      final d = describeDevice(
        _device(id: '02:00:00:11:22:33', companyIds: const [4242]),
        _registry,
      );
      expect(d.isEmpty, isTrue);
      expect(d.summary, isNull);
    });

    test('duplicate services and companies are reported once', () {
      final d = describeDevice(
        _device(
          serviceUuids: const ['180f', '0000180f-0000-1000-8000-00805f9b34fb'],
          companyIds: const [961, 961],
        ),
        _registry,
      );
      expect(d.standardServices, ['Battery Service']);
      expect(d.companies, ['Ember Technologies']);
    });

    test('resolves through the longest matching address block', () {
      final d = describeDevice(_device(id: 'C4:7C:8D:6A:1B:2C'), _registry);
      expect(d.addressVendor, 'HHCC Plant Technology');
    });
  });

  group('deviceTitle', () {
    test('an advertised name always wins', () {
      final device = _device(name: 'Kitchen Bulb');
      expect(
        deviceTitle(device, describeDevice(device, _registry)),
        'Kitchen Bulb',
      );
    });

    test('a nameless device is titled by its radio, not as its brand', () {
      final device = _device();
      expect(
        deviceTitle(device, describeDevice(device, _registry)),
        'Device with an Espressif radio',
      );
    });

    test('a nameless device from nobody known falls back to a plain label', () {
      final device = _device(id: '02:00:00:11:22:33');
      expect(
        deviceTitle(device, describeDevice(device, _registry)),
        'Unknown device',
      );
    });
  });

  group('deviceSubtitle', () {
    test('carries the address when the title came from the registry', () {
      // Two devices from the same maker would otherwise be indistinguishable.
      final device = _device();
      expect(
        deviceSubtitle(device, describeDevice(device, _registry)),
        'A4:CF:12:11:22:33',
      );
    });

    test('does not repeat the maker it already used as the title', () {
      final device = _device(serviceUuids: const ['180f']);
      expect(
        deviceSubtitle(device, describeDevice(device, _registry)),
        'A4:CF:12:11:22:33 · Battery Service',
      );
    });

    test('a named device gets the full summary, maker included', () {
      final device = _device(
        name: 'Kitchen Bulb',
        serviceUuids: const ['180f'],
      );
      expect(
        deviceSubtitle(device, describeDevice(device, _registry)),
        'Espressif radio · Battery Service',
      );
    });

    test('a named device we know nothing about gets no subtitle', () {
      final device = _device(id: '02:00:00:11:22:33', name: 'Some Gadget');
      expect(deviceSubtitle(device, describeDevice(device, _registry)), isNull);
    });
  });

  group('companyNamesFromSpecs', () {
    test('specs that agree on a maker name its id', () {
      expect(
        companyNamesFromSpecs([
          (
            ids: const [0xEC88],
            manufacturer: 'Govee (Shenzhen Intellirocks Tech Co., Ltd.)',
          ),
          (
            ids: const [0xEC88],
            manufacturer: 'Govee (Shenzhen Intellirocks Tech / iHoment)',
          ),
        ]),
        {0xEC88: 'Govee'},
      );
    });

    test('specs that disagree name nobody', () {
      expect(
        companyNamesFromSpecs([
          (ids: const [0x0001, 0x0002], manufacturer: 'Acme'),
          (ids: const [0x0001], manufacturer: 'Globex'),
        ]),
        {0x0002: 'Acme'},
      );
    });

    test('a spec with no manufacturer names nothing', () {
      expect(
        companyNamesFromSpecs([
          (ids: const [5], manufacturer: '  '),
        ]),
        isEmpty,
      );
    });
  });
}
