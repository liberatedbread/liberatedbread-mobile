// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/classic_link_service.dart';
import '../services/spec_codec.dart';
import '../src/rust/api/classic_api.dart' show classicDeviceFit;
import 'classic_printer_provider.dart';
import 'device_spec_match_provider.dart';

final classicLinkServiceProvider = Provider<ClassicLinkService>(
  (ref) => ClassicLinkService.system(),
);

/// A device driven over a Bluetooth Classic serial stream from its spec.
@immutable
class ClassicStreamProfile {
  final String specYaml;
  final String specKey;
  final String? category;

  const ClassicStreamProfile({
    required this.specYaml,
    required this.specKey,
    this.category,
  });
}

/// How [entry] is driven, when this build can drive its serial stream.
ClassicStreamProfile? classicStreamOf(CatalogueSpec entry) =>
    entry.classic?.drivable ?? false
    ? ClassicStreamProfile(
        specYaml: entry.yaml,
        specKey: specKeyOf(entry.deviceName, entry.manufacturer),
        category: entry.identity.category,
      )
    : null;

/// [classicStreamOf], for a device found over BLE: only when the spec says
/// its advertisement leads to the stream rather than to GATT.
ClassicStreamProfile? classicStreamFoundOverBle(CatalogueSpec entry) =>
    entry.classic?.foundOverBle ?? false ? classicStreamOf(entry) : null;

/// The stream profile of a device in the scan list, known before anything
/// connects to it. See [classicPrinterProfileProvider].
final classicStreamProfileProvider = Provider.autoDispose
    .family<ClassicStreamProfile?, ClassicPrinterRequest>((ref, request) {
      final entry = ref.watch(entryBeforeConnectProvider(request));
      return entry == null ? null : classicStreamFoundOverBle(entry);
    });

/// The type of [device], one the system is paired with: the spec whose
/// Classic name and services fit it best. Null for none, and for two that
/// fit equally well.
CatalogueSpec? specForPairedDevice(
  ClassicDevice device,
  List<CatalogueSpec> specs,
) {
  CatalogueSpec? best;
  var bestFit = 0;
  for (final entry in specEntriesByKey(specs).values) {
    final classic = entry.classic;
    if (classic == null) continue;
    if (!classic.drivable && classicProfileOf(entry) == null) continue;
    final fit = classicDeviceFit(
      matchers: classic.matchers,
      name: device.name,
      serviceUuids: device.serviceUuids,
    );
    if (fit > bestFit) {
      best = entry;
      bestFit = fit;
    } else if (fit > 0 && fit == bestFit) {
      best = null;
    }
  }
  return best;
}
