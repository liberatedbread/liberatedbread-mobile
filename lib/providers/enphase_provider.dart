// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/enphase_ble_client.dart';
import '../services/spec_codec.dart';
import 'ble_provider.dart';
import 'classic_printer_provider.dart';
import 'device_spec_match_provider.dart';
import 'saved_device_provider.dart';
import 'scan_match_provider.dart';
import 'spec_choice_provider.dart';

/// The spec key of [entry] when it is the battery the Enphase panel reads.
String? enphaseKeyOf(CatalogueSpec entry) =>
    entry.key.endsWith('enphase-iqbattery-ble.yaml')
    ? specKeyOf(entry.deviceName, entry.manufacturer)
    : null;

final enphaseProfileProvider = Provider.autoDispose
    .family<String?, ClassicPrinterRequest>((ref, request) {
      final catalogue = ref.watch(specCatalogueProvider).valueOrNull;
      if (catalogue == null) return null;
      final byKey = specEntriesByKey(catalogue.specs);
      // What the user says it is settles it, whatever it advertises.
      final picked = byKey[ref.watch(specChoicesProvider)[request.deviceId]];
      if (picked != null) return enphaseKeyOf(picked);
      final saved = ref
          .watch(savedDevicesProvider)
          .where((d) => d.id == request.deviceId)
          .firstOrNull;
      final recorded = byKey[saved?.specKey];
      if (recorded != null) {
        final key = enphaseKeyOf(recorded);
        if (key != null) return key;
      }
      final guess = ref.watch(scanGuessProvider(request.identity)).valueOrNull;
      final index = guess?.specIndex;
      if (guess == null || !guess.namesAProduct) return null;
      if (index == null || index < 0 || index >= catalogue.specs.length) {
        return null;
      }
      return enphaseKeyOf(catalogue.specs[index]);
    });

final enphaseClientProvider = Provider<EnphaseClient Function(String)>(
  (ref) =>
      (deviceId) => EnphaseBleClient(
        ble: ref.read(bleServiceProvider),
        deviceId: deviceId,
      ),
);
