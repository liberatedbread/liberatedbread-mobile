// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The vendored specs that need a name and a service together, against the real
// matcher.
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/host_rust_lib.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<SpecCatalogue?> catalogue() async {
    if (!await initHostRustLib()) return null;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    return c.read(specCatalogueProvider.future);
  }

  Future<(List<String>, List<String>)> taken(
    SpecCatalogue catalogue,
    String name,
    String service,
  ) async {
    final scanned = await catalogue.matchScanned(
      ScannedDeviceDto(
        name: name,
        serviceUuids: [service],
        companyIds: Uint16List(0),
        manufacturerData: const [],
      ),
    );
    final opened = await catalogue.matchDevice(
      deviceName: name,
      serviceUuids: [service],
    );
    return (
      [for (final m in scanned) catalogue.specs[m.specIndex].deviceName],
      [for (final m in opened) m.entry.deviceName],
    );
  }

  // Regression: listed as an iLEDColor panel, opened as an Inkbird thermometer.
  test('an A170 is a pill box and nothing else', () async {
    final specs = await catalogue();
    if (specs == null) return markTestSkipped('Rust lib not loaded');
    for (final service in const [
      '0000af30-0000-1000-8000-00805f9b34fb',
      '0000ff00-0000-1000-8000-00805f9b34fb',
    ]) {
      final (scanned, opened) = await taken(specs, 'A170', service);
      expect(scanned, [contains('Pill Box')], reason: service);
      expect(opened, [contains('Pill Box')], reason: service);
    }
  });

  test('a name given as a pattern counts as the name', () async {
    final specs = await catalogue();
    if (specs == null) return markTestSkipped('Rust lib not loaded');
    const service = '00000100-e984-11e7-b78e-ffd6fcc3450f';
    final (scanned, opened) = await taken(specs, 'pix 00005e005301', service);
    expect(scanned, [contains('Pix')]);
    expect(opened, [contains('Pix')]);
  });
}
