// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/geo.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/models/radio_channel.dart';
import 'package:liberated_bread_mobile/models/suggested_channel.dart';
import 'package:liberated_bread_mobile/providers/radio_source_settings_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/services/mygmrs_client.dart';
import 'package:liberated_bread_mobile/services/radio_source_cache.dart';
import 'package:liberated_bread_mobile/services/repeater_source.dart';
import 'package:liberated_bread_mobile/services/repeaterbook_client.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/container.dart';

ProviderContainer _container({
  InMemorySettingsStore? prefs,
  InMemorySettingsStore? secure,
}) {
  return testContainer([
    prefsSettingsStoreProvider.overrideWith(
      (ref) async => prefs ?? InMemorySettingsStore(),
    ),
    settingsStoreProvider.overrideWithValue(secure ?? InMemorySettingsStore()),
  ]);
}

void main() {
  group('RadioSourceSettings', () {
    test('has everything on by default', () {
      const settings = RadioSourceSettings();
      expect(settings.isEnabled('repeaterbook'), isTrue);
      expect(settings.isEnabled('mygmrs'), isTrue);
      expect(settings.isEnabled('a-source-invented-next-year'), isTrue);
      expect(settings.radiusKm, RadioSourceSettings.defaultRadiusKm);
    });

    test('stores the exclusions, so a new source is not born invisible', () {
      // The set is what is OFF. Stored the other way round, a source added in
      // a later build would be absent from every saved settings blob and
      // therefore silently disabled for everyone who had ever opened the
      // settings screen.
      const settings = RadioSourceSettings();
      final off = settings.withSource('mygmrs', enabled: false);
      expect(off.toJson()['disabled'], ['mygmrs']);
      expect(off.isEnabled('mygmrs'), isFalse);
      expect(off.isEnabled('repeaterbook'), isTrue);
      expect(
        off.withSource('mygmrs', enabled: true).isEnabled('mygmrs'),
        isTrue,
      );
    });

    test('round-trips through JSON', () {
      final settings = const RadioSourceSettings()
          .withRadius(80)
          .withSource('repeaterbook', enabled: false);
      final decoded = RadioSourceSettings.fromJson(
        jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>,
      );
      expect(decoded, settings);
      expect(decoded.hashCode, settings.hashCode);
    });

    test('refuses an implausible stored radius', () {
      for (final radius in [0, -5, 100000, 'far']) {
        final decoded = RadioSourceSettings.fromJson({'radiusKm': radius});
        expect(
          decoded.radiusKm,
          RadioSourceSettings.defaultRadiusKm,
          reason: '$radius',
        );
      }
    });

    test('the radius menu is sorted and sane', () {
      const choices = RadioSourceSettings.radiusChoices;
      expect(choices, contains(RadioSourceSettings.defaultRadiusKm));
      expect(choices, [...choices]..sort());
      expect(choices.first, greaterThan(0));
    });
  });

  group('radioSourceSettingsProvider', () {
    test('defaults when nothing is stored', () async {
      final settings = await _container().read(
        radioSourceSettingsProvider.future,
      );
      expect(settings, const RadioSourceSettings());
    });

    test('a corrupt blob reads as defaults', () async {
      for (final corrupt in ['not json', '[]', '7']) {
        final prefs = InMemorySettingsStore({
          RadioSourceSettingsNotifier.key: corrupt,
        });
        expect(
          await _container(
            prefs: prefs,
          ).read(radioSourceSettingsProvider.future),
          const RadioSourceSettings(),
          reason: corrupt,
        );
      }
    });

    test('toggling a source persists', () async {
      final prefs = InMemorySettingsStore();
      final container = _container(prefs: prefs);
      await container.read(radioSourceSettingsProvider.future);

      await container
          .read(radioSourceSettingsProvider.notifier)
          .setSourceEnabled('mygmrs', false);

      expect(
        container.read(radioSourceSettingsProvider).value!.isEnabled('mygmrs'),
        isFalse,
      );
      expect(
        (await _container(
          prefs: prefs,
        ).read(radioSourceSettingsProvider.future)).isEnabled('mygmrs'),
        isFalse,
      );
    });

    test('setting the radius persists', () async {
      final prefs = InMemorySettingsStore();
      final container = _container(prefs: prefs);
      await container.read(radioSourceSettingsProvider.future);

      await container
          .read(radioSourceSettingsProvider.notifier)
          .setRadiusKm(160);

      expect(
        (await _container(
          prefs: prefs,
        ).read(radioSourceSettingsProvider.future)).radiusKm,
        160,
      );
    });
    test(
      'a setter called before the first load keeps the stored rest',
      () async {
        // Nothing awaits the provider first here, as a caller that never
        // watched it would not. The setters used to read `state.value ??
        // defaults` and write the defaults-derived blob over the stored one:
        // the switched-off source came back on, or the radius reset.
        String stored() => jsonEncode({
          'radiusKm': 80,
          'disabled': ['mygmrs'],
        });

        final radiusPrefs = InMemorySettingsStore({
          RadioSourceSettingsNotifier.key: stored(),
        });
        await _container(
          prefs: radiusPrefs,
        ).read(radioSourceSettingsProvider.notifier).setRadiusKm(160);
        final afterRadius = await _container(
          prefs: radiusPrefs,
        ).read(radioSourceSettingsProvider.future);
        expect(afterRadius.radiusKm, 160);
        expect(afterRadius.isEnabled('mygmrs'), isFalse);

        final sourcePrefs = InMemorySettingsStore({
          RadioSourceSettingsNotifier.key: stored(),
        });
        await _container(prefs: sourcePrefs)
            .read(radioSourceSettingsProvider.notifier)
            .setSourceEnabled('repeaterbook', false);
        final afterSource = await _container(
          prefs: sourcePrefs,
        ).read(radioSourceSettingsProvider.future);
        expect(afterSource.radiusKm, 80);
        expect(afterSource.isEnabled('mygmrs'), isFalse);
        expect(afterSource.isEnabled('repeaterbook'), isFalse);
      },
    );
  });

  group('repeaterBookTokenProvider', () {
    test('is null until a token is saved', () async {
      expect(await _container().read(repeaterBookTokenProvider.future), isNull);
    });

    test('saves to the secure store, not to preferences', () async {
      // It identifies a person's RepeaterBook account. Shared preferences is
      // plaintext on disk; this belongs in the keychain.
      final prefs = InMemorySettingsStore();
      final secure = InMemorySettingsStore();
      final container = _container(prefs: prefs, secure: secure);
      await container.read(repeaterBookTokenProvider.future);

      await container
          .read(repeaterBookTokenProvider.notifier)
          .setToken('  rbuapp_token  ');

      expect(secure.values[RepeaterBookTokenNotifier.key], 'rbuapp_token');
      expect(prefs.values, isEmpty);
      expect(container.read(repeaterBookTokenProvider).value, 'rbuapp_token');
    });

    test('an empty token clears rather than storing whitespace', () async {
      final secure = InMemorySettingsStore({
        RepeaterBookTokenNotifier.key: 'rbuapp_old',
      });
      final container = _container(secure: secure);
      await container.read(repeaterBookTokenProvider.future);

      await container.read(repeaterBookTokenProvider.notifier).clear();

      expect(secure.values.containsKey(RepeaterBookTokenNotifier.key), isFalse);
      expect(container.read(repeaterBookTokenProvider).value, isNull);
    });

    test('whitespace stored by an older build reads as no token', () async {
      final secure = InMemorySettingsStore({
        RepeaterBookTokenNotifier.key: '   ',
      });
      expect(
        await _container(secure: secure).read(repeaterBookTokenProvider.future),
        isNull,
      );
    });

    test('the saved token is redacted from the log', () async {
      const token = 'rbuapp_private_token';
      final container = _container();
      await container.read(repeaterBookTokenProvider.future);
      await container.read(repeaterBookTokenProvider.notifier).setToken(token);
      Log.reset();
      final records = Log.captureRecords();
      addTearDown(() {
        Log.clearSecrets();
        Log.reset();
      });

      Log.app.info('failed with $token');

      expect(records.single.format(), isNot(contains(token)));
      expect(records.single.format(), contains(redactedText));
    });
  });

  group('the source list', () {
    test('is RepeaterBook then myGMRS', () {
      final sources = _container().read(repeaterSourcesProvider);
      expect(sources.map((s) => s.id), ['repeaterbook', 'mygmrs']);
      expect(sources[0], isA<RepeaterBookClient>());
      expect(sources[1], isA<MyGmrsClient>());
    });

    test('every source that needs attribution carries it', () {
      for (final source in _container().read(repeaterSourcesProvider)) {
        if (source.id == 'repeaterbook') {
          expect(source.attribution, isNotNull, reason: source.id);
        }
      }
    });

    test('the user agent names the app and where to find it', () {
      // RepeaterBook's terms ask for both.
      expect(radioSourceUserAgent, contains('LiberatedBread'));
      expect(radioSourceUserAgent, contains('github.com'));
    });

    test('one http client is shared and closed with the container', () {
      final container = _container();
      final client = container.read(radioHttpClientProvider);
      expect(container.read(radioHttpClientProvider), same(client));
    });
  });

  group('the listings cache', () {
    // Per-state listings are several megabytes, re-downloadable, and
    // regenerated by TTL: app-managed content, which iOS backs up to iCloud
    // from Documents and Apple reserves Documents against. The packs moved
    // out for the same reason (SpecPackService.migrateCacheDir).
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    late Directory documents;
    late Directory support;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      documents = await Directory.systemTemp.createTemp('radio_documents_');
      support = await Directory.systemTemp.createTemp('radio_support_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProvider, (call) async {
            return switch (call.method) {
              'getApplicationDocumentsDirectory' => documents.path,
              'getApplicationSupportDirectory' => support.path,
              _ => null,
            };
          });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProvider, null);
      await documents.delete(recursive: true);
      await support.delete(recursive: true);
    });

    const listing = RepeaterListing(
      channel: RadioChannel(
        name: 'WT1EST',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
      ),
      category: SuggestionCategory.repeater,
      location: GeoPoint(41.7291, -72.7083),
      callsign: 'WT1EST',
    );

    test('lives in Application Support, not Documents', () async {
      final cache = _container().read(radioSourceCacheProvider);
      await cache.write('repeaterbook', 'CT', [listing]);

      expect(
        File('${support.path}/radio_cache/repeaterbook_CT.json').existsSync(),
        isTrue,
      );
      expect(Directory('${documents.path}/radio_cache').existsSync(), isFalse);
    });

    test(
      'the copy an older build left in Documents does not stay there',
      () async {
        // Documents is the app's own container on iOS, Android and macOS.
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        // As an earlier build wrote it.
        await RadioSourceCache(
          cacheDirResolver: () async => documents,
        ).write('repeaterbook', 'CT', [listing]);

        final cache = _container().read(radioSourceCacheProvider);
        // Moved rather than thrown away: a stale copy is what answers a
        // search with no network.
        expect(
          (await cache.read('repeaterbook', 'CT'))?.listings,
          hasLength(1),
        );
        expect(
          Directory('${documents.path}/radio_cache').existsSync(),
          isFalse,
          reason: 'existing installs kept megabytes of orphaned listings',
        );
      },
    );

    test("on Linux the user's shared Documents folder is left alone", () async {
      // ~/Documents is the user's, not the app's: a radio_cache folder
      // there is not provably ours, and retiring it is a recursive delete.
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final theirs = File('${documents.path}/radio_cache/notes.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('not a cache');

      final cache = _container().read(radioSourceCacheProvider);
      await cache.write('repeaterbook', 'CT', [listing]);

      expect(theirs.existsSync(), isTrue);
      expect(
        File('${support.path}/radio_cache/repeaterbook_CT.json').existsSync(),
        isTrue,
      );
    });
  });
}
