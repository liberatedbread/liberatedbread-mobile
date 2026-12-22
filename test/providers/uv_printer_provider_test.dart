// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';

import '../fakes/in_memory_settings_store.dart';

ProviderContainer _container(InMemorySettingsStore store) {
  final container = ProviderContainer(
    overrides: [prefsSettingsStoreProvider.overrideWith((ref) async => store)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('the printer and bed picked are there next time', () async {
    final store = InMemorySettingsStore();
    final printer = builtInUvPrinters.first;
    final first = _container(store);
    await first
        .read(uvPrinterChoiceProvider.notifier)
        .choose(printer, printer.bed('mini'));

    final choice = await _container(store).read(uvPrinterChoiceProvider.future);
    expect(choice.printerId, printer.id);
    expect(choice.bedId, 'mini');
  });

  test('a described printer is kept while another is picked', () async {
    final store = InMemorySettingsStore();
    final notifier = _container(store).read(uvPrinterChoiceProvider.notifier);
    await notifier.setOther(const UvCustomPrinter(widthMm: 555));
    await notifier.choose(
      builtInUvPrinters.first,
      builtInUvPrinters.first.beds.first,
    );

    final choice = await _container(store).read(uvPrinterChoiceProvider.future);
    expect(choice.printerId, builtInUvPrinters.first.id);
    expect(choice.other.widthMm, 555);
  });

  test('a setting that does not read is as good as none', () async {
    for (final stored in ['', 'nonsense', '[]', '{"printer":7,"other":"x"}']) {
      final choice = await _container(
        InMemorySettingsStore({UvPrinterChoiceNotifier.key: stored}),
      ).read(uvPrinterChoiceProvider.future);
      expect(choice.printerId, isNull, reason: stored);
      expect(choice.other.widthMm, const UvCustomPrinter().widthMm);
    }
  });

  test('no printer is claimed outside demo mode', () {
    expect(
      _container(InMemorySettingsStore()).read(uvPrintersProvider),
      isEmpty,
    );
  });

  test('printers the app can drive come first, and each comes once', () {
    final e1 = SimulatedUvPrinter(
      id: 'mine',
      name: 'Mine',
      profile: builtInUvPrinters.first,
    );
    final compact = SimulatedUvPrinter.compact();
    final profiles = uvPrinterProfiles([compact, e1], const UvCustomPrinter());
    expect(profiles.first, compact.profile);
    expect(profiles.last.id, otherUvPrinterId);
    expect({for (final p in profiles) p.id}, hasLength(profiles.length));
  });
}
