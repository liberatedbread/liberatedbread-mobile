// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/providers/eufy_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/services/eufy_cloud_service.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';

import '../fakes/in_memory_settings_store.dart';

ProviderContainer _container(InMemorySettingsStore store) {
  final container = ProviderContainer(
    overrides: [
      prefsSettingsStoreProvider.overrideWith((ref) async => store),
      settingsStoreProvider.overrideWithValue(store),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('there is no printer without a sign-in, and its E1s with one', () async {
    final store = InMemorySettingsStore();
    final container = _container(store);
    expect(container.read(uvPrintersProvider), isEmpty);
    expect(await container.read(eufyAccountProvider.future), isNull);
    expect(container.read(uvPrintersProvider), isEmpty);

    await container
        .read(eufyCredentialStoreProvider)
        .save(
          const EufyAccount(
            userId: '42',
            email: 'someone@example.com',
            broker: 'broker.example',
            devices: [
              EufyDevice(stationSn: 'ST-1', secretKey: 'k1', name: 'Garage E1'),
              EufyDevice(stationSn: 'ST-2', secretKey: 'k2', model: 'V8111'),
            ],
          ),
        );
    container.invalidate(eufyAccountProvider);
    await container.read(eufyAccountProvider.future);
    final printer = container.read(uvPrintersProvider).single;
    expect((printer.id, printer.name), ('ST-1', 'Garage E1'));
  });

  group('care', () {
    final workshop = SimulatedUvPrinter.workshop();
    final compact = SimulatedUvPrinter.compact();
    UvPrinterTask task(String id) =>
        workshop.tasks.firstWhere((t) => t.id == id);

    test('what was done is remembered, for that printer only', () async {
      final store = InMemorySettingsStore();
      await _container(
        store,
      ).read(uvCareLogProvider.notifier).done(workshop, task('clean'));

      final log = await _container(store).read(uvCareLogProvider.future);
      final last = log.last(workshop, task('clean'))!;
      expect(DateTime.now().difference(last), lessThan(_minute));
      expect(log.last(workshop, task('wipe-lamp')), isNull);
      expect(log.last(compact, compact.tasks.single), isNull);
    });

    test(
      'it is due once it has been too long, not before it ever was',
      () async {
        Future<bool> due(String id, Duration ago) async {
          final at = DateTime.now().subtract(ago).toIso8601String();
          final store = InMemorySettingsStore({
            UvCareLogNotifier.key: jsonEncode({'${workshop.id}/$id': at}),
          });
          final log = await _container(store).read(uvCareLogProvider.future);
          return log.isDue(workshop, task(id));
        }

        expect(await due('wipe-lamp', const Duration(days: 6)), isFalse);
        expect(await due('wipe-lamp', const Duration(days: 8)), isTrue);
        // Done as needed, so never overdue.
        expect(await due('clean', const Duration(days: 800)), isFalse);
        expect(const UvCareLog().isDue(workshop, task('wipe-lamp')), isFalse);
        // Whatever the app remembers, the printer's word counts.
        await workshop.refresh();
        expect(
          const UvCareLog().isDue(workshop, task('bidirectional')),
          isTrue,
        );
      },
    );

    test('a record that does not read is as good as none', () async {
      for (final stored in ['', 'nonsense', '[]', '{"a/b":7,"c/d":"x"}']) {
        final log = await _container(
          InMemorySettingsStore({UvCareLogNotifier.key: stored}),
        ).read(uvCareLogProvider.future);
        expect(log.last(workshop, task('clean')), isNull, reason: stored);
      }
    });
  });
}

const _minute = Duration(minutes: 1);
