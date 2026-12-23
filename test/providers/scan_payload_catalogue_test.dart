// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What the scan list keeps of an advertisement's payload, held against every
// payload shape in the vendored catalogue.
//
// The list keys a device on the bytes some spec reads and hands matching only
// those (see ScanIdentity.of), so a shape it does not know about is a device
// matched on less than it said. That happened to every masked shape: a Braun
// IPL handset was listed as an Oral-B toothbrush. This asks the real matcher
// both ways, over the real catalogue, so a new kind of shape cannot repeat it.
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/host_rust_lib.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a device matches on what the list keeps as it does on all it said, '
      'for every payload shape a spec declares', () async {
    if (!await initHostRustLib()) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    final catalogue = await c.read(specCatalogueProvider.future);
    await c.read(specIdentitiesProvider.future);
    final identityOf = c.read(scanIdentityOfProvider);

    Future<Set<String>> matched(ScanIdentity identity) async => {
      for (final m in await catalogue.matchScanned(
        ScannedDeviceDto(
          name: identity.name,
          serviceUuids: identity.serviceUuids,
          companyIds: Uint16List.fromList(identity.companyIds),
          manufacturerData: manufacturerRecordsOf(identity.manufacturerData),
          macAddress: identity.macAddress,
        ),
      ))
        '${m.specIndex} ${m.confidence.name}',
    };

    // Each shape with every bit it does not compare set, then with none: a
    // unit's own bytes land somewhere between the two.
    final said = <({String spec, int companyId, List<int> payload})>[];
    for (final spec in catalogue.specs) {
      final id = spec.identity;
      for (final p in id.manufacturerDataPrefixes) {
        said.add((
          spec: spec.deviceName,
          companyId: p.companyId,
          payload: [...p.prefix, 0xff, 0x01],
        ));
      }
      for (final m in id.manufacturerDataMasks) {
        for (final filler in const [0xff, 0x00]) {
          said.add((
            spec: spec.deviceName,
            companyId: m.companyId,
            payload: [
              for (var i = 0; i < m.pattern.length; i++)
                (m.pattern[i] & m.mask[i]) | (filler & ~m.mask[i] & 0xff),
              0xff,
              0x01,
            ],
          ));
        }
      }
    }
    expect(said, isNotEmpty);

    for (final device in said) {
      final whole = ScanIdentity(
        name: '',
        serviceUuids: const [],
        companyIds: [device.companyId],
        manufacturerData: {device.companyId: device.payload},
        macAddress: null,
      );
      final kept = identityOf(
        IoTDevice(
          id: 'no-address',
          name: '',
          rssi: -50,
          isConnectable: true,
          discoveredAt: DateTime(2026),
          companyIds: [device.companyId],
          manufacturerData: {device.companyId: device.payload},
        ),
      );
      expect(
        await matched(kept),
        await matched(whole),
        reason:
            '${device.spec}: company ${device.companyId}, '
            'payload ${device.payload}',
      );
    }
  });
}
