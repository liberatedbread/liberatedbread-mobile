// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../core/hex.dart';

class IoTDevice {
  final String id;
  final String name;
  final int rssi;
  final bool isConnectable;
  final DateTime discoveredAt;

  /// When this device was last heard advertising.
  ///
  /// Distinct from [discoveredAt], which is pinned to the FIRST sighting: the
  /// scan keeps devices listed across the whole session, so without a separate
  /// last-heard stamp a row that stopped advertising ten minutes ago looks
  /// exactly like one broadcasting right now. Every sighting refreshes it —
  /// see `ScanResultCoalescer`, which re-emits a device on a heartbeat even
  /// when nothing about the advertisement changed, precisely so this stays
  /// honest. Defaults to [discoveredAt]: a device only just seen was, by
  /// definition, last seen then.
  final DateTime lastSeen;

  /// Service UUIDs carried in the advertisement. NOT the GATT services
  /// discovered after connecting — advertisements are 31 bytes, so this is
  /// usually a subset and often empty.
  final List<String> serviceUuids;

  /// Bluetooth SIG company IDs from the advertisement's manufacturer-specific
  /// data. Often the only pre-connect signal a sensor gives off: plenty of
  /// devices broadcast their readings under a company ID and advertise neither
  /// a useful name nor a service UUID.
  final List<int> companyIds;

  /// Full manufacturer-specific data payloads, keyed by company id (the value
  /// bytes AFTER the 2-byte company id). Kept alongside [companyIds] because a
  /// few specs read a real signal out of these bytes pre-connect — e.g. a
  /// pixel panel that advertises its true width/height, so the editor can size
  /// the canvas to it instead of guessing. Empty when the platform did not
  /// surface the payload or the device carries none.
  final Map<int, List<int>> manufacturerData;

  /// Service data: the bytes a device advertises under a service UUID, by that
  /// UUID in its full lowercase form. Not the advertised service list; a UUID
  /// may be in either or both.
  final Map<String, List<int>> serviceData;

  const IoTDevice({
    required this.id,
    required this.name,
    required this.rssi,
    required this.isConnectable,
    required this.discoveredAt,
    DateTime? lastSeen,
    this.serviceUuids = const [],
    this.companyIds = const [],
    this.manufacturerData = const {},
    this.serviceData = const {},
  }) : lastSeen = lastSeen ?? discoveredAt;

  bool get isNearby => rssi > AppConstants.nearbyRssiThreshold;

  /// How long ago this device was last heard from, as of [now].
  Duration ageAt(DateTime now) => now.difference(lastSeen);
  String get displayName => name.isNotEmpty ? name : unnamedDeviceLabel(id);

  /// The device's hardware address, when [id] is one — see
  /// [macAddressOrNull] for the discriminator and why it is shared.
  String? get macAddress => macAddressOrNull(id);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is IoTDevice && id == other.id;

  @override
  int get hashCode => id.hashCode;

  /// Whether two sightings say the same thing about *what* the device is.
  ///
  /// Deliberately excludes rssi, [discoveredAt] and [lastSeen]: signal strength
  /// and freshness change on every advertisement, and re-running spec matching
  /// on each of those would be pure waste. Identity is what matching actually
  /// reads.
  ///
  /// [manufacturerData] IS part of that, despite being the noisiest field
  /// here: matching passes the payload bytes to the spec codec, and the LED
  /// editor sizes its canvas from a panel that advertises its real dimensions
  /// in them. Leaving them out made "same identity" true for a sighting that
  /// says the panel is now 32x8 rather than 16x16 — the one case the bytes are
  /// kept for. Same company id with different bytes is a different sighting.
  bool hasSameIdentity(IoTDevice other) =>
      other.id == id &&
      other.name == name &&
      listEquals(other.serviceUuids, serviceUuids) &&
      listEquals(other.companyIds, companyIds) &&
      _sameManufacturerData(other.manufacturerData) &&
      sameAdvertisedData(serviceData, other.serviceData);

  bool _sameManufacturerData(Map<int, List<int>> other) =>
      sameManufacturerData(manufacturerData, other);
}

/// What a device is called on screen while it has told nobody its name.
String unnamedDeviceLabel(String id) => 'Unknown ($id)';

/// The name in [label], or an empty string when it is only
/// [unnamedDeviceLabel].
///
/// A saved record and a match request hold the label a device is shown under.
/// Read as something the device said, "Unknown (AA:BB:…)" contradicts the name
/// of every product there is.
String heardNameOf(String label, {required String id}) =>
    label == unnamedDeviceLabel(id) ? '' : label;

/// Whether two advertisements carry the same manufacturer payloads: the same
/// company ids, each with the same bytes. Shared by [IoTDevice.hasSameIdentity]
/// and the scan coalescer in RealBleService, which must not drift apart — the
/// model learned to see a panel re-advertise its dimensions (32x8 where it
/// said 16x16) while the coalescer, which is what actually decides whether a
/// sighting is emitted, still compared everything but the bytes.
bool sameManufacturerData(Map<int, List<int>> a, Map<int, List<int>> b) =>
    sameAdvertisedData(a, b);

/// [sameManufacturerData] for records under any kind of key.
bool sameAdvertisedData<K>(Map<K, List<int>> a, Map<K, List<int>> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    final theirs = b[entry.key];
    if (theirs == null && !b.containsKey(entry.key)) return false;
    if (!listEquals(theirs, entry.value)) return false;
  }
  return true;
}
