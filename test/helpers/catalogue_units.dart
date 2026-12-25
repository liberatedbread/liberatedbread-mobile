// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Devices made up from the catalogue: a unit of each type, advertising and
// serving what its spec says such a device does. For sweeps that hold a rule
// over every type, whichever a spec refresh brings.
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

/// A name [spec] matches, or '' when it goes by no name (or by a pattern, for
/// which there is no making one up).
String nameOfUnit(SpecIdentityDto spec) {
  if (spec.localNamePrefixes.isNotEmpty) {
    return '${spec.localNamePrefixes.first}1234';
  }
  if (spec.localNames.isNotEmpty) return spec.localNames.first;
  return spec.nameMatchers
          .where((m) => m.kind != 'regex')
          .map((m) => m.value)
          .firstOrNull ??
      '';
}

/// A unit of [spec], advertising all its spec says such a device does. Where
/// the spec knows no address block it gets an iOS-style identifier, which has
/// none to know.
IoTDevice unitOf(CatalogueSpec spec, {required bool named}) {
  final id = spec.identity;
  final number = spec.index.toRadixString(16).padLeft(6, '0');
  final serial = [for (var i = 0; i < 6; i += 2) number.substring(i, i + 2)];
  final block = id.macPrefixes.firstOrNull?.prefix;
  final address = block == null
      ? 'unit-$number'
      : [...block.split(':'), '00', '00', ...serial].take(6).join(':');
  return IoTDevice(
    // A block longer than the usual three octets leaves room for less.
    id: block == null || block.length <= 8
        ? address
        : (block + '00:00:00:00:00:00'.substring(block.length)),
    name: named ? nameOfUnit(id) : '',
    rssi: -50,
    isConnectable: true,
    discoveredAt: DateTime(2026),
    serviceUuids: id.serviceUuids,
    companyIds: {
      ...id.companyIds,
      for (final p in id.manufacturerDataPrefixes) p.companyId,
      for (final m in id.manufacturerDataMasks) m.companyId,
    }.toList(),
    manufacturerData: {
      for (final p in id.manufacturerDataPrefixes) p.companyId: p.prefix,
      for (final m in id.manufacturerDataMasks) m.companyId: m.pattern,
    },
  );
}

/// What the unit's GATT table shows once connected: the services every
/// peripheral has, and its spec's own with all the spec says is in them.
///
/// Without [characteristics], the services alone.
List<BleDiscoveredService> gattTableOf(
  CatalogueSpec spec, {
  bool characteristics = true,
}) => [
  for (final uuid in {'1800', '1801', '180a', ...spec.gattServiceUuids})
    BleDiscoveredService(
      uuid: uuid,
      characteristics: [
        for (final c in spec.gattCharacteristics)
          if (characteristics && c.serviceUuid == uuid)
            BleDiscoveredCharacteristic(
              uuid: c.uuid,
              canRead: c.canRead,
              canWrite: c.canWrite,
              canNotify: c.canNotify,
            ),
      ],
    ),
];
