// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/iot_device.dart';
import '../services/acinfinity_ble_client.dart';
import '../services/inmotion_ble_client.dart';
import '../services/pax_ble_client.dart';
import '../services/spec_codec.dart';
import '../services/yummly_ble_client.dart';
import 'ble_provider.dart';
import 'device_spec_match_provider.dart';

const yummlyHandler = 'yummly_xw2_tlv';
const acInfinityHandler = 'acinfinity_a5';
const paxHandler = 'pax_ofb';
const inMotionHandler = 'inmotion_euc';

/// A BLE device this app reads through a read-only handler, which opens its
/// own panel and never reaches the generic GATT client.
@immutable
class ReadOnlyBleProfile {
  final String handler;
  final String specKey;
  final String specYaml;
  final String category;

  const ReadOnlyBleProfile({
    required this.handler,
    required this.specKey,
    required this.specYaml,
    required this.category,
  });
}

/// How [entry] is read, when it is by one of the read-only handlers.
ReadOnlyBleProfile? readOnlyProfileOf(CatalogueSpec entry) {
  final category = switch (entry.protocolHandler) {
    yummlyHandler => 'sensor',
    acInfinityHandler => 'climate',
    paxHandler => 'appliance',
    inMotionHandler => 'vehicle',
    _ => null,
  };
  if (category == null) return null;
  return ReadOnlyBleProfile(
    handler: entry.protocolHandler!,
    specKey: specKeyOf(entry.deviceName, entry.manufacturer),
    specYaml: entry.yaml,
    category: category,
  );
}

final yummlyClientProvider = Provider<YummlyClient Function(String)>(
  (ref) =>
      (deviceId) => YummlyBleClient(
        ble: ref.read(bleServiceProvider),
        deviceId: deviceId,
      ),
);

/// AC Infinity's company id. Its manufacturer payload carries the device type
/// and protocol revision that pick the status layout.
const acInfinityCompanyId = 0x0902;

final acInfinityClientProvider = Provider<AcInfinityClient Function(IoTDevice)>(
  (ref) =>
      (device) => AcInfinityBleClient(
        ble: ref.read(bleServiceProvider),
        deviceId: device.id,
        advertisement: device.manufacturerData[acInfinityCompanyId],
      ),
);

final paxClientProvider = Provider<PaxClient Function(String)>(
  (ref) =>
      (deviceId) =>
          PaxBleClient(ble: ref.read(bleServiceProvider), deviceId: deviceId),
);

final inMotionClientProvider = Provider<InMotionClient Function(String)>(
  (ref) =>
      (deviceId) => InMotionBleClient(
        ble: ref.read(bleServiceProvider),
        deviceId: deviceId,
      ),
);
