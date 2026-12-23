// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/ble_advertisement.dart';
import 'saved_device_provider.dart';

/// What the device behind each open (or once open) screen was advertising
/// each time it was opened, by device id.
///
/// Beside the match request rather than in it: every screen of one device
/// must ask for the same match, and one that left this out would be answered
/// from a cache entry of its own, with a different device on it.
class BleAdvertisements {
  final _byId = <String, BleAdvertisement>{};

  /// Remember [advertised] for [deviceId]. An empty one is a device opened
  /// from somewhere nothing was heard. It says nothing against an earlier
  /// sighting, and neither does one that heard less ([BleAdvertisement.over]).
  void note(String deviceId, BleAdvertisement advertised) {
    if (advertised.isEmpty) return;
    _byId[deviceId] = advertised.over(_byId[deviceId]);
  }

  BleAdvertisement? operator [](String deviceId) => _byId[deviceId];
}

final bleAdvertisementsProvider = Provider<BleAdvertisements>(
  (ref) => BleAdvertisements(),
);

/// What [deviceId] is known to advertise: as it was opened in this run, and
/// for the rest as its saved record kept it. Null when it was only ever opened
/// by name.
BleAdvertisement? knownAdvertisement(Ref ref, String deviceId) {
  final saved = ref
      .read(savedDevicesProvider.notifier)
      .byId(deviceId)
      ?.advertised;
  return ref.read(bleAdvertisementsProvider)[deviceId]?.over(saved) ?? saved;
}
