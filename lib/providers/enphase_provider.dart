// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/enphase_ble_client.dart';
import '../services/spec_codec.dart';
import 'ble_provider.dart';
import 'device_spec_match_provider.dart';

/// The spec key of [entry] when it is the battery the Enphase panel reads.
String? enphaseKeyOf(CatalogueSpec entry) =>
    entry.key.endsWith('enphase-iqbattery-ble.yaml')
    ? specKeyOf(entry.deviceName, entry.manufacturer)
    : null;

final enphaseClientProvider = Provider<EnphaseClient Function(String)>(
  (ref) =>
      (deviceId) => EnphaseBleClient(
        ble: ref.read(bleServiceProvider),
        deviceId: deviceId,
      ),
);
