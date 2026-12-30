// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The app's entrypoint, which nothing executed.
//
// It was not merely uncovered — it was INVISIBLE. `flutter test --coverage`
// instruments only the libraries a test actually imports, so a file no test
// reaches is absent from lcov entirely rather than reported as zero. It is
// therefore missing from the denominator too: main.dart contributed nothing to
// the percentage, and no `project` status could ever notice it. That is the
// failure mode scripts/ci-coverage-audit.sh now refuses, and this file is what
// stops main.dart being its first offender.
//
// What lives here is small and load-bearing. `main()` resolves SharedPreferences
// BEFORE `runApp` so the saved-device list is readable synchronously during
// build (widgets never await preferences mid-frame), and it initialises the
// Rust core inside a try/catch whose stated contract is that the app keeps
// working when the native library cannot be loaded. Both are exactly the sort
// of claim that quietly stops being true.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/app.dart';
import 'package:liberated_bread_mobile/core/constants.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/main.dart' as entrypoint;
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/screens/home_shell.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/services/keyring_fallback_settings_store.dart';
import 'package:liberated_bread_mobile/services/keyring_probe.dart';
import 'package:liberated_bread_mobile/services/secure_settings_store.dart';
import 'package:liberated_bread_mobile/services/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/emulated_ble.dart';

void main() {
  // `main()` does not override bleServiceProvider, so the tree it builds
  // constructs the REAL service — which is the point, since that is what ships.
  // The emulated adapter stands in at the flutter_blue_plus platform interface,
  // the same seam test/app_real_ble_path_test.dart uses, so no platform channel
  // is reached and nothing here depends on a radio.
  late EmulatedBleAdapter ble;
  late List<LogRecord> logs;
  late List<String> secureStorageCalls;

  setUpAll(() {
    ble = EmulatedBleAdapter.install();
  });

  setUp(() async {
    await ble.reset();
    // Seed the disclaimer as accepted so main() boots straight to the home
    // shell; the first-launch gate is covered by app_test.dart. The install
    // marker is seeded too, so the fresh-install keychain wipe is a no-op
    // here — its own behaviour is covered by
    // secure_settings_store_test.dart.
    SharedPreferences.setMockInitialValues({
      AppConstants.termsAcceptedKey: AppConstants.termsVersion,
      SecureSettingsStore.freshInstallMarkerKey: true,
    });
    // main() now touches the keychain on startup, and this test boots the
    // real main(), so it has to stand in for that plugin exactly as it does
    // for SharedPreferences above. Without a handler the channel does not
    // fail — it never answers, and a Timer-based timeout cannot rescue it
    // because widget-test timers only advance when the test pumps. The
    // symptom is the whole suite hanging for ten minutes on this one test.
    secureStorageCalls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async {
            secureStorageCalls.add(call.method);
            return call.method == 'readAll' ? <String, String>{} : null;
          },
        );
    logs = Log.captureRecords();
    // The launch-time wipe, which every platform but Linux runs; Linux's
    // deferred one has its own group below.
    entrypoint.debugDeferKeyringWipe = false;
  });

  tearDown(() {
    entrypoint.debugDeferKeyringWipe = null;
    entrypoint.debugKeyringProbe = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          null,
        );
  });

  tearDown(Log.reset);

  /// Boot the real entrypoint — inside [WidgetTester.runAsync], not in the
  /// test body directly.
  ///
  /// main() awaits RustLib.init(), and since the core gained a `#[frb(init)]`
  /// initializer that call awaits a reply from Rust, delivered on a receive
  /// port. A testWidgets body runs in a fake-async zone: the reply arrives —
  /// as a real event — but its continuation is queued on the zone's
  /// microtask queue, which only pump() drains, and nothing is pumping while
  /// main() is awaited. The test hung for the full ten minutes on every host
  /// where a release library was present for init() to load, and passed on
  /// any host where it was not (init() then fails fast, and main() catches
  /// it). runAsync is the escape hatch for exactly this: real asynchronous
  /// work inside a widget test. Each caller still pumps the frame runApp
  /// scheduled.
  Future<void> boot(WidgetTester tester) => tester.runAsync(entrypoint.main);

  testWidgets('main() boots the app all the way to the home shell', (
    tester,
  ) async {
    await boot(tester);
    await tester.pump();

    expect(find.byType(LiberatedBreadApp), findsOneWidget);
    expect(
      find.byType(HomeShell),
      findsOneWidget,
      reason: 'runApp mounted the real widget tree, not just a MaterialApp',
    );
  });

  testWidgets('the SharedPreferences instance is resolved before runApp', (
    tester,
  ) async {
    // The reason main() awaits it rather than letting a provider do so: the
    // saved-device list reads preferences DURING build. Overriding the provider
    // with an unresolved value throws "sharedPreferencesProvider has not been
    // overridden" at the first widget that reads it, which is a crash on
    // launch — so this asserts the override is in place and usable
    // synchronously, from inside the mounted tree.
    SharedPreferences.setMockInitialValues({
      'saved_devices': '[]',
      AppConstants.termsAcceptedKey: AppConstants.termsVersion,
    });

    await boot(tester);
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeShell)),
    );
    expect(
      container.read(sharedPreferencesProvider).getString('saved_devices'),
      '[]',
      reason: 'the resolved instance, not a placeholder, reaches the tree',
    );
  });

  testWidgets('a failed RustLib.init is logged and does not stop the app', (
    tester,
  ) async {
    // The documented contract: "the app keeps working — MockBleService falls
    // back to a Dart implementation". Provoked here by initialising twice,
    // since flutter_rust_bridge refuses a second init in one isolate. That is
    // a real shape of the failure and the only one reachable in a host test:
    // the alternative (no native library on disk) is not something a test can
    // arrange for a process that may already have loaded one.
    await boot(tester);
    await tester.pump();

    logs.clear();
    await boot(tester);
    await tester.pump();

    expect(
      find.byType(HomeShell),
      findsOneWidget,
      reason: 'the app still builds when the native core is unavailable',
    );
    final failures = logs.where(
      (r) => r.category == 'app' && r.level == LogLevel.error,
    );
    expect(
      failures,
      isNotEmpty,
      reason:
          'and it is LOUD about it — on desktop this is the first thing '
          'to check when spec parsing does nothing',
    );
    expect(failures.first.message, contains('RustLib.init failed'));
  });

  group('the fresh-install keychain wipe is wired correctly', () {
    // These boot the REAL main(), which is the only place the marker key and
    // the fresh-install predicate are joined up. secure_settings_store_test
    // proves the predicate; nothing proved the wiring, and a mistyped marker
    // key there would wipe the keychain on every single launch while every
    // unit test stayed green.

    testWidgets('an install that has accepted the terms is never wiped', (
      tester,
    ) async {
      // The upgrade case, and the one that caused real data loss: the marker
      // did not exist before the build that introduced it, so it is absent
      // for every existing install on that build's first launch. Preferences
      // survive an in-place update, so absence of the marker alone must not
      // mean "fresh".
      SharedPreferences.setMockInitialValues({
        AppConstants.termsAcceptedKey: AppConstants.termsVersion,
      });
      await boot(tester);
      await tester.pump();

      expect(
        secureStorageCalls,
        isNot(contains('deleteAll')),
        reason:
            'main() wiped the keychain on an install that had already '
            'accepted the terms. That is an app update, not a fresh install, '
            'and the wipe destroys the HA token, Hue credentials, Roomba '
            'password and every TLS pin with no way back.',
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(SecureSettingsStore.freshInstallMarkerKey),
        isTrue,
        reason:
            'The marker must still be adopted, or this decision is '
            're-made from scratch on every launch.',
      );
    });

    testWidgets('a genuinely fresh install is wiped exactly once', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await boot(tester);
      await tester.pump();
      expect(
        secureStorageCalls.where((c) => c == 'deleteAll'),
        hasLength(1),
        reason:
            'Empty preferences with a non-empty keychain is exactly the '
            'reinstall case: iOS keeps keychain items when the app is '
            'deleted, so they would otherwise be silently inherited.',
      );

      // Second boot, same preferences the first one left behind.
      secureStorageCalls.clear();
      await boot(tester);
      await tester.pump();
      expect(
        secureStorageCalls,
        isNot(contains('deleteAll')),
        reason:
            'The marker written by the first boot must stop it '
            'happening again, or every launch deletes what the user just '
            'entered.',
      );
    });
  });

  group('Linux defers the wipe to the keyring\'s first use', () {
    // A locked GNOME keyring answers any access with an unlock dialog, which
    // stopped first run in front of the Terms screen. Booted as on Linux.
    setUp(() => entrypoint.debugDeferKeyringWipe = true);

    Future<SettingsStore> bootedStore(WidgetTester tester) async {
      await boot(tester);
      await tester.pump();
      return ProviderScope.containerOf(
        tester.element(find.byType(HomeShell)),
      ).read(settingsStoreProvider);
    }

    testWidgets('booting does not touch the keyring at all', (tester) async {
      SharedPreferences.setMockInitialValues({
        AppConstants.termsAcceptedKey: AppConstants.termsVersion,
      });
      entrypoint.debugKeyringProbe = () async => KeyringState.locked;
      final store = await bootedStore(tester);
      expect(store, isA<KeyringFallbackSettingsStore>());
      expect(secureStorageCalls, isEmpty, reason: 'that is what prompts');
    });

    testWidgets('the wipe runs on first use, once the keyring is open', (
      tester,
    ) async {
      // Fresh as main() saw it; the gate is then accepted before anything
      // reads a secret, which must not turn this into an update.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      entrypoint.debugKeyringProbe = () async => KeyringState.unlocked;
      await tester.runAsync(entrypoint.main);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        AppConstants.termsAcceptedKey,
        AppConstants.termsVersion,
      );
      await tester.pump();
      final store = ProviderScope.containerOf(
        tester.element(find.byType(LiberatedBreadApp)),
      ).read(settingsStoreProvider);
      expect(secureStorageCalls, isEmpty);
      await tester.runAsync(() => store.read('ha_token'));
      expect(secureStorageCalls.first, 'deleteAll');
      expect(secureStorageCalls.where((c) => c == 'deleteAll'), hasLength(1));
      expect(prefs.getBool(SecureSettingsStore.freshInstallMarkerKey), isTrue);
    });

    testWidgets(
      'a locked first launch still wipes, on the first unlocked one',
      (tester) async {
        // The keyring this install inherited, as the channel sees it.
        final keyring = <String, String>{'ha_token': 'from the last install'};
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel(
                'plugins.it_nomads.com/flutter_secure_storage',
              ),
              (call) async {
                secureStorageCalls.add(call.method);
                final args = (call.arguments as Map?) ?? const {};
                final key = args['key'] as String?;
                switch (call.method) {
                  case 'deleteAll':
                    keyring.clear();
                  case 'read':
                    return keyring[key];
                  case 'containsKey':
                    return keyring.containsKey(key);
                  case 'write':
                    keyring[key!] = args['value'] as String;
                  case 'delete':
                    keyring.remove(key);
                  case 'readAll':
                    return Map.of(keyring);
                }
                return null;
              },
            );
        SettingsStore store() => ProviderScope.containerOf(
          tester.element(find.byType(LiberatedBreadApp)),
        ).read(settingsStoreProvider);

        // First launch: fresh, keyring locked. The user accepts the Terms and
        // enters a login, which stays in memory.
        SharedPreferences.setMockInitialValues(<String, Object>{});
        entrypoint.debugKeyringProbe = () async => KeyringState.locked;
        await tester.runAsync(entrypoint.main);
        await tester.pump();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(
          AppConstants.termsAcceptedKey,
          AppConstants.termsVersion,
        );
        await tester.runAsync(() => store().write('ha_url', 'http://ha:8123'));
        expect(secureStorageCalls, isEmpty);

        // Restart, keyring unlocked: a new process reads the same preferences
        // from disk (the backing store survives; the cache does not).
        SharedPreferences.resetStatic();
        entrypoint.debugKeyringProbe = () async => KeyringState.unlocked;
        await tester.runAsync(entrypoint.main);
        await tester.pump();
        expect(
          secureStorageCalls,
          isEmpty,
          reason: 'boot still touches nothing',
        );

        expect(
          await tester.runAsync(() => store().read('ha_token')),
          isNull,
          reason: 'the previous install\'s credential was adopted, unwiped',
        );
        expect(
          secureStorageCalls.first,
          'deleteAll',
          reason: 'before any read',
        );
        expect(secureStorageCalls.where((c) => c == 'deleteAll'), hasLength(1));
        final restarted = await SharedPreferences.getInstance();
        expect(
          restarted.getBool(SecureSettingsStore.freshInstallMarkerKey),
          isTrue,
        );
        expect(
          restarted.containsKey(SecureSettingsStore.wipePendingKey),
          isFalse,
        );

        // And never again.
        secureStorageCalls.clear();
        SharedPreferences.resetStatic();
        await tester.runAsync(entrypoint.main);
        await tester.pump();
        await tester.runAsync(() => store().read('ha_token'));
        expect(secureStorageCalls, isNot(contains('deleteAll')));
      },
    );

    testWidgets('a locked keyring is never opened, nor wiped', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      entrypoint.debugKeyringProbe = () async => KeyringState.locked;
      await tester.runAsync(entrypoint.main);
      await tester.pump();
      final store = ProviderScope.containerOf(
        tester.element(find.byType(LiberatedBreadApp)),
      ).read(settingsStoreProvider);
      await tester.runAsync(() => store.write('ha_token', 't'));
      expect(await tester.runAsync(() => store.read('ha_token')), 't');
      expect(secureStorageCalls, isEmpty);
      expect((store as KeyringFallbackSettingsStore).sessionOnly.value, isTrue);
    });
  });
}
