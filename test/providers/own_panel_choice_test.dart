// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Some types have a panel to themselves, whose client opens its own link:
// Classic printers, the Enphase battery, the read-only handlers. Which one a
// device gets is settled before anything connects, and over the real catalogue
// the user's own answer must settle it, both ways.
//
// Needs the host-target Rust library; skipped without it.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/classic_printer_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/enphase_provider.dart';
import 'package:liberated_bread_mobile/providers/read_only_ble_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_choice_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/catalogue_units.dart';
import '../helpers/host_rust_lib.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late final bool rustReady;
  setUpAll(() async => rustReady = await initHostRustLib());

  bool hasOwnPanel(CatalogueSpec spec) =>
      enphaseKeyOf(spec) != null ||
      readOnlyProfileOf(spec) != null ||
      classicProfileOf(spec) != null;

  test('what the user says a device is decides whose panel it gets', () async {
    if (!rustReady) {
      markTestSkipped('Rust lib not loaded');
      return;
    }
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    await c.read(specIdentitiesProvider.future);
    final specs = specEntriesByKey(
      (await c.read(specCatalogueProvider.future)).specs,
    );
    final special = specs.entries.where((e) => hasOwnPanel(e.value)).toList();
    final ordinary = specs.entries.firstWhere((e) => !hasOwnPanel(e.value));
    expect(special, isNotEmpty);

    var byAdvertisement = 0;
    for (final MapEntry(:key, value: spec) in special) {
      final unit = unitOf(spec, named: true);
      final request = ClassicPrinterRequest(
        deviceId: unit.id,
        identity: c.read(scanIdentityOfProvider)(unit),
      );
      final held = c.listen(scanGuessProvider(request.identity), (_, _) {});
      await c.read(scanGuessProvider(request.identity).future);
      String? panel() =>
          c.read(enphaseProfileProvider(request)) ??
          c.read(readOnlyBleProfileProvider(request))?.specKey ??
          c.read(classicPrinterProfileProvider(request))?.specKey;
      final choices = c.read(specChoicesProvider.notifier);

      final heardAs = panel();
      if (heardAs == key) byAdvertisement++;
      await choices.choose(unit.id, ordinary.key);
      expect(panel(), isNull, reason: '$key, called ${ordinary.key}');
      await choices.choose(unit.id, key);
      expect(panel(), key, reason: 'called what it is');
      await choices.clear(unit.id);
      expect(panel(), heardAs, reason: '$key, with the answer taken back');
      held.close();
    }
    expect(byAdvertisement, greaterThan(0), reason: 'else nothing was undone');
  });
}
