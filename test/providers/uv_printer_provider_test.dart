// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../fakes/in_memory_settings_store.dart';

class _Paths extends PathProviderPlatform {
  final String root;
  bool hasDownloads = true;

  _Paths(this.root);

  @override
  Future<String?> getDownloadsPath() async =>
      hasDownloads ? '$root/down' : null;

  @override
  Future<String?> getApplicationDocumentsPath() async => '$root/documents';

  @override
  Future<String?> getTemporaryPath() async => '$root/tmp';
}

ProviderContainer _container(InMemorySettingsStore store) {
  final container = ProviderContainer(
    overrides: [prefsSettingsStoreProvider.overrideWith((ref) async => store)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('no printer is claimed outside demo mode', () {
    expect(
      _container(InMemorySettingsStore()).read(uvPrintersProvider),
      isEmpty,
    );
  });

  test('the demo printers can be told apart, and go when it does', () async {
    final container = _container(InMemorySettingsStore());
    final printers = container.read(simulatedUvPrintersProvider);
    expect({for (final p in printers) p.id}, hasLength(2));

    final watched = printers.first.statusChanges.drain<void>();
    container.dispose();
    await expectLater(watched, completes);
  });

  test(
    'files to keep go to downloads, the rest where they are cleared',
    () async {
      final root = Directory.systemTemp.createTempSync('uv_folder');
      addTearDown(() => root.deleteSync(recursive: true));
      final paths = _Paths(root.path);
      final real = PathProviderPlatform.instance;
      PathProviderPlatform.instance = paths;
      addTearDown(() => PathProviderPlatform.instance = real);

      final folder = _container(InMemorySettingsStore()).read(uvFolderProvider);
      expect((await folder('cat', keep: true)).path, '${root.path}/down/cat');
      expect((await folder('cat', keep: true)).path, '${root.path}/down/cat-2');
      paths.hasDownloads = false;
      expect(
        (await folder('cat', keep: true)).path,
        '${root.path}/documents/cat',
      );
      final passing = await folder('cat', keep: false);
      expect(passing.path, startsWith('${root.path}/tmp/'));
      expect(passing.existsSync(), isTrue);
    },
  );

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
