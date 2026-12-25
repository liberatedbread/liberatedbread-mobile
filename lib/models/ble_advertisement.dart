// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';

import 'iot_device.dart';

/// What a Bluetooth device says about itself before anything connects to it,
/// its name aside.
///
/// Often all that names it. Connected, a device stops advertising, and its
/// GATT table need not hold the company id, the payload or even the service
/// the scan list recognised it by. So this is kept from the sighting a device
/// is opened from, and with its saved record.
@immutable
class BleAdvertisement {
  final List<String> serviceUuids;
  final List<int> companyIds;

  /// Manufacturer-specific payloads by company id.
  final Map<int, List<int>> manufacturerData;

  /// Service data by UUID. Not saved with the device's record: it can carry
  /// health readings, and all it does here is break a tie, which a saved
  /// device has already settled.
  final Map<String, List<int>> serviceData;

  const BleAdvertisement({
    this.serviceUuids = const [],
    this.companyIds = const [],
    this.manufacturerData = const {},
    this.serviceData = const {},
  });

  /// All that [device] was heard advertising.
  BleAdvertisement.of(IoTDevice device)
    : this(
        serviceUuids: device.serviceUuids,
        companyIds: device.companyIds,
        manufacturerData: device.manufacturerData,
        serviceData: device.serviceData,
      );

  /// Whether there is nothing here to know a device by.
  bool get isEmpty =>
      serviceUuids.isEmpty && companyIds.isEmpty && manufacturerData.isEmpty;

  /// This, and [earlier]'s word on whatever it leaves out.
  ///
  /// One packet need not say everything. On Apple platforms they arrive one
  /// at a time, so a device opened as a scan starts may have sent only its
  /// services.
  BleAdvertisement over(BleAdvertisement? earlier) => earlier == null
      ? this
      : BleAdvertisement(
          serviceUuids: serviceUuids.isEmpty
              ? earlier.serviceUuids
              : serviceUuids,
          companyIds: companyIds.isEmpty ? earlier.companyIds : companyIds,
          manufacturerData: manufacturerData.isEmpty
              ? earlier.manufacturerData
              : manufacturerData,
          serviceData: serviceData.isEmpty ? earlier.serviceData : serviceData,
        );

  Map<String, dynamic> toJson() => {
    if (serviceUuids.isNotEmpty) 'serviceUuids': serviceUuids,
    if (companyIds.isNotEmpty) 'companyIds': companyIds,
    if (manufacturerData.isNotEmpty)
      'manufacturerData': {
        for (final record in manufacturerData.entries)
          '${record.key}': record.value,
      },
  };

  /// Null for anything that does not read as one: a device with no record of
  /// what it advertised is matched as it always was, and a saved list must
  /// not be lost to one bad field.
  static BleAdvertisement? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    try {
      final heard = BleAdvertisement(
        serviceUuids: [...?(json['serviceUuids'] as List?)?.cast<String>()],
        companyIds: [...?(json['companyIds'] as List?)?.cast<int>()],
        manufacturerData: {
          for (final record
              in (json['manufacturerData'] as Map<String, dynamic>? ?? const {})
                  .entries)
            int.parse(record.key): [...(record.value as List).cast<int>()],
        },
      );
      return heard.isEmpty ? null : heard;
    } on Object {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is BleAdvertisement &&
      listEquals(other.serviceUuids, serviceUuids) &&
      listEquals(other.companyIds, companyIds) &&
      sameManufacturerData(other.manufacturerData, manufacturerData) &&
      sameAdvertisedData(other.serviceData, serviceData);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(serviceUuids), Object.hashAll(companyIds));
}
