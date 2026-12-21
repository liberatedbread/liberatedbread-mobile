// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// specCompanyNamesProvider over the real vendored catalogue on the
// production codec: the company IDs the SIG registry cannot name are named
// by the specs that declare them. Requires the host-target Rust library;
// skipped without it.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/device_description_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';

import '../helpers/host_rust_lib.dart';
import '../services/spec_catalogue_golden_test.dart' show bundledSpecs;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the catalogue names Govee\'s unassigned 0xEC88', () async {
    // The Govee H5075's own company ID. Without this the row was described
    // by the Apple iBeacon it also broadcasts.
    if (!await initHostRustLib()) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    final specs = await bundledSpecs();
    final c = ProviderContainer(
      overrides: [
        specCodecProvider.overrideWithValue(RealSpecCodec()),
        deviceSpecsProvider.overrideWith((ref) => specs),
      ],
    );
    addTearDown(c.dispose);

    final names = await c.read(specCompanyNamesProvider.future);
    expect(names[0xEC88], 'Govee');
  });
}
