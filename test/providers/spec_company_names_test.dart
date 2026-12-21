// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// specCompanyNamesProvider on the production codec: a company ID the SIG
// registry cannot name is named by the spec that declares it. Requires the
// host-target Rust library; skipped without it.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/device_description_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';

import '../helpers/host_rust_lib.dart';

const _spec = '''
device:
  name: "Tie Sensor"
  manufacturer: "Tie Co"
  manufacturer_status: "active"
  protocol: "ble"
  category: "sensor"
  identification:
    manufacturer_data:
      company_id: 60552
services: []
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a spec names the company ID it declares', () async {
    if (!await initHostRustLib()) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    final c = ProviderContainer(
      overrides: [
        specCodecProvider.overrideWithValue(RealSpecCodec()),
        deviceSpecsProvider.overrideWith((ref) => {'a.yaml': _spec}),
      ],
    );
    addTearDown(c.dispose);

    final names = await c.read(specCompanyNamesProvider.future);
    expect(names[0xEC88], 'Tie');
  });
}
