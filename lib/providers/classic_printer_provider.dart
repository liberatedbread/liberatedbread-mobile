// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/classic_spp_service.dart';
import '../services/external_accessory_spp_service.dart';
import '../services/spec_codec.dart';
import 'classic_link_provider.dart';
import 'device_spec_match_provider.dart';
import 'saved_device_provider.dart';
import 'scan_match_provider.dart';
import 'spec_choice_provider.dart';

/// The Classic SPP printer handlers this build drives.
const brotherQlHandler = 'brother_ql_raster';
const brotherPtHandler = 'brother_pt_raster';
const _classicHandlers = {brotherQlHandler, brotherPtHandler};

@immutable
class ClassicPrinterProfile {
  final String specYaml;
  final String specKey;

  /// The spec's handler: which printer language the setup panel speaks.
  final String protocolHandler;

  const ClassicPrinterProfile({
    required this.specYaml,
    required this.specKey,
    this.protocolHandler = brotherQlHandler,
  });
}

@immutable
class ClassicPrinterRequest {
  final String deviceId;
  final ScanIdentity identity;

  const ClassicPrinterRequest({required this.deviceId, required this.identity});

  @override
  bool operator ==(Object other) =>
      other is ClassicPrinterRequest &&
      other.deviceId == deviceId &&
      other.identity == identity;

  @override
  int get hashCode => Object.hash(deviceId, identity);
}

/// How [entry] is driven, when it is a printer reached over Bluetooth Classic:
/// one with no GATT surface for the generic client to connect to.
ClassicPrinterProfile? classicProfileOf(CatalogueSpec entry) {
  final handler = entry.protocolHandler;
  if (handler == null ||
      !_classicHandlers.contains(handler) ||
      entry.gattServiceUuids.isNotEmpty) {
    return null;
  }
  return ClassicPrinterProfile(
    specYaml: entry.yaml,
    specKey: specKeyOf(entry.deviceName, entry.manufacturer),
    protocolHandler: handler,
  );
}

/// The catalogue's entry for a device, by all that is known of it before
/// anything calls connect(). A stored spec identity wins, as it does for
/// direct ATT; otherwise the scan's own match decides.
final entryBeforeConnectProvider = Provider.autoDispose
    .family<CatalogueSpec?, ClassicPrinterRequest>((ref, request) {
      // The scan row has already resolved these by the time it is tappable.
      // Do not hold every other device's connect behind a fresh catalogue
      // load: an unresolved cache means "keep the old GATT path", not "wait".
      final catalogue = ref.watch(specCatalogueProvider).valueOrNull;
      if (catalogue == null) return null;
      final saved = ref
          .watch(savedDevicesProvider)
          .where((d) => d.id == request.deviceId)
          .firstOrNull;
      final savedKey =
          ref.watch(specChoicesProvider)[request.deviceId] ?? saved?.specKey;
      if (savedKey != null) {
        final entry = specEntriesByKey(catalogue.specs)[savedKey];
        if (entry != null) return entry;
      }
      final guess = ref.watch(scanGuessProvider(request.identity)).valueOrNull;
      final index = guess?.specIndex;
      if (guess == null || !guess.namesAProduct) return null;
      if (index == null || index < 0 || index >= catalogue.specs.length) {
        return null;
      }
      return catalogue.specs[index];
    });

/// Whether the matched spec describes a network/Classic printer and no BLE
/// GATT surface.
final classicPrinterProfileProvider = Provider.autoDispose
    .family<ClassicPrinterProfile?, ClassicPrinterRequest>((ref, request) {
      final entry = ref.watch(entryBeforeConnectProvider(request));
      return entry == null ? null : classicProfileOf(entry);
    });

final classicSppServiceProvider = Provider<ClassicSppService>(
  (ref) => ClassicSppService.system(ref.watch(classicLinkServiceProvider)),
);

/// Apple-certified accessories the phone is connected to that this build can
/// drive — the only Bluetooth Classic an iPhone app is given. Empty off iOS.
///
/// Not cached: an accessory connects and drops with its power button, and
/// the list is asked for when a screen that shows it is opened or refreshed.
final externalAccessoriesProvider =
    FutureProvider.autoDispose<List<ExternalAccessory>>((ref) async {
      final service = ref.watch(classicSppServiceProvider);
      if (service is! ExternalAccessorySppService) return const [];
      return service.accessories();
    });

/// The Classic printer spec for an accessory the catalogue's own matching
/// could not name: its handler read off the model family in its name
/// (`PT-…` a P-touch, `QL-…` a QL), which is how Brother names every unit.
///
/// Only a fallback, and only for an accessory iOS has already said speaks
/// Brother's protocol string — the catalogue's match, or a spec the user
/// saved, always comes first.
ClassicPrinterProfile? classicProfileForAccessoryName(
  String name,
  List<CatalogueSpec> specs,
) {
  final upper = name.trim().toUpperCase();
  final handler = upper.startsWith('PT-')
      ? brotherPtHandler
      : upper.startsWith('QL-')
      ? brotherQlHandler
      : null;
  if (handler == null) return null;
  for (final entry in specEntriesByKey(specs).values) {
    if (entry.protocolHandler == handler && entry.gattServiceUuids.isEmpty) {
      return ClassicPrinterProfile(
        specYaml: entry.yaml,
        specKey: specKeyOf(entry.deviceName, entry.manufacturer),
        protocolHandler: handler,
      );
    }
  }
  return null;
}
