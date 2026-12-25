// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';

import '../core/hex.dart';
import '../services/spec_codec.dart';
import 'ble_pairing_guide_provider.dart' show isOffered;
import 'classic_link_provider.dart' show classicStreamFoundOverBle;
import 'classic_printer_provider.dart' show classicProfileOf;
import 'device_spec_match_provider.dart';

/// A type the user can say a device is.
@immutable
class DeviceTypeOption {
  final CatalogueSpec spec;

  /// How many Bluetooth services mark a device as this type, and how many of
  /// them the one in front of us has.
  final int declared;
  final int present;

  const DeviceTypeOption({
    required this.spec,
    required this.declared,
    required this.present,
  });

  /// What a pick of this type is stored as.
  String get key => specKeyOf(spec.deviceName, spec.manufacturer);

  bool get fits => present > 0;
}

/// Every type this app can drive over Bluetooth: first those sharing a service
/// with a device that shows [discoveredUuids], the most shared leading, then
/// the rest by name.
///
/// A type with neither a GATT service nor a Classic link is left out: there
/// would be nothing to send. So is what the pairing guide leaves out
/// ([isOffered]). A pack's copy stands for the bundled one it replaces.
List<DeviceTypeOption> deviceTypeOptions(
  List<CatalogueSpec> specs, {
  required Iterable<String> discoveredUuids,
}) {
  final discovered = {for (final uuid in discoveredUuids) normalizeUuid(uuid)};
  final options = [
    for (final spec in specEntriesByKey(specs).values)
      if (isOffered(spec) &&
          (spec.gattServiceUuids.isNotEmpty ||
              classicProfileOf(spec) != null ||
              classicStreamFoundOverBle(spec) != null))
        DeviceTypeOption(
          spec: spec,
          declared: tellingServicesOf(spec).length,
          present: tellingServicesOf(spec).intersection(discovered).length,
        ),
  ];
  return options..sort((a, b) {
    final shared = b.present.compareTo(a.present);
    if (shared != 0) return shared;
    // Of two sharing as much, the one with the less missing. With nothing
    // shared there is nothing to tell them apart by but the name.
    final missing = a.fits ? a.declared.compareTo(b.declared) : 0;
    if (missing != 0) return missing;
    return a.spec.deviceName.toLowerCase().compareTo(
      b.spec.deviceName.toLowerCase(),
    );
  });
}
