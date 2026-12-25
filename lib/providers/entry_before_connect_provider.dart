// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/spec_codec.dart';
import 'device_spec_match_provider.dart';
import 'enphase_provider.dart';
import 'read_only_ble_provider.dart';
import 'saved_device_provider.dart';
import 'scan_match_provider.dart';
import 'spec_choice_provider.dart';

/// What is known of a device before anything connects to it.
@immutable
class BeforeConnect {
  final String deviceId;
  final ScanIdentity identity;

  const BeforeConnect({required this.deviceId, required this.identity});

  @override
  bool operator ==(Object other) =>
      other is BeforeConnect &&
      other.deviceId == deviceId &&
      other.identity == identity;

  @override
  int get hashCode => Object.hash(deviceId, identity);
}

/// The catalogue's entry for a device, by all that is known of it before
/// anything calls connect(): what the user says it is, then the recorded
/// match, then the scan's own.
///
/// One exception: a scan that names a type only its own handler may talk to
/// beats an ordinary recorded match, which would hand it to the generic
/// client.
final entryBeforeConnectProvider = Provider.autoDispose
    .family<CatalogueSpec?, BeforeConnect>((ref, request) {
      // The scan row has already resolved these by the time it is tappable.
      // Do not hold every other device's connect behind a fresh catalogue
      // load: an unresolved cache means "keep the old GATT path", not "wait".
      final catalogue = ref.watch(specCatalogueProvider).valueOrNull;
      if (catalogue == null) return null;
      final byKey = specEntriesByKey(catalogue.specs);
      final picked = byKey[ref.watch(specChoicesProvider)[request.deviceId]];
      if (picked != null) return picked;
      final saved = ref
          .watch(savedDevicesProvider)
          .where((d) => d.id == request.deviceId)
          .firstOrNull;
      final recorded = byKey[saved?.specKey];
      if (recorded != null && _handlerOnly(recorded)) return recorded;
      final guess = ref.watch(scanGuessProvider(request.identity)).valueOrNull;
      final index = guess?.specIndex;
      final heard =
          guess != null &&
              guess.namesAProduct &&
              index != null &&
              index >= 0 &&
              index < catalogue.specs.length
          ? catalogue.specs[index]
          : null;
      if (heard != null && _handlerOnly(heard)) return heard;
      return recorded ?? heard;
    });

bool _handlerOnly(CatalogueSpec entry) =>
    enphaseKeyOf(entry) != null || readOnlyProfileOf(entry) != null;
