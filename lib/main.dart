// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/log.dart';
import 'core/rust_licenses.dart';
import 'demo/demo.dart';
import 'providers/ble_provider.dart' show isMockMode;
import 'providers/saved_device_provider.dart';
import 'providers/settings_store_provider.dart';
import 'screens/channel_plan_screen.dart' show planExportServiceProvider;
import 'services/keyring_fallback_settings_store.dart';
import 'services/keyring_probe.dart';
import 'services/plan_export_service.dart';
import 'services/secure_settings_store.dart';
import 'services/settings_store.dart';
import 'src/rust/frb_generated.dart';

/// Whether the first-run keychain wipe waits for the keyring's first use
/// rather than running before `runApp`. Null means "on Linux"; tests set it
/// to exercise either path on any host.
@visibleForTesting
bool? debugDeferKeyringWipe;

/// Stands in for the Secret Service probe on the deferred path, in tests.
@visibleForTesting
Future<KeyringState> Function()? debugKeyringProbe;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The native core's crates, beside the Dart packages on the licence page.
  registerRustLicenses();
  // Uncaught errors into the diagnostics log buffer. Without these two hooks
  // a framework error or an unhandled async error went to the console only,
  // which on a phone is nowhere — the Diagnostics screen (the one place a
  // user can copy a report from) never saw them.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    Log.app.error(
      'uncaught Flutter error',
      error: details.exception,
      stackTrace: details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    Log.app.error('uncaught error', error: error, stackTrace: stack);
    return true;
  };
  // Initialize the Rust core. The native library is built and bundled per
  // platform by the rust_builder (cargokit) plugin. If it still can't be loaded
  // (e.g. a host unit-test run without the host library on the library path),
  // the app keeps working — MockBleService has a Dart table that stands in for
  // the demo's bulbs.
  try {
    await RustLib.init();
    Log.app.info('RustLib.init succeeded; native core is available');
  } catch (e, st) {
    // Loud on purpose: on desktop this is the first thing to check when spec
    // parsing/matching does nothing — the app still runs, on the Dart mock.
    Log.app.error(
      'RustLib.init failed; falling back to the Dart-side mock',
      error: e,
      stackTrace: st,
    );
  }
  // Before anything is read, so that nothing it reads is the ordinary app's.
  final demo = isMockMode ? startDemo() : const <Override>[];
  // Resolved once here so the saved-device list is readable synchronously
  // during build; widgets never await preferences mid-frame.
  final prefs = await SharedPreferences.getInstance();

  // The keychain outlives the app on iOS: deleting the app removes
  // SharedPreferences but leaves every secret behind, so a reinstall showed
  // the first-run Terms gate on top of a store that still held the user's
  // Home Assistant token, Hue credentials, Roomba password and TLS pins.
  // Clear it the first time a given install runs.
  //
  // "Fresh" is NOT just the absence of
  // SecureSettingsStore.freshInstallMarkerKey. The marker was added after the
  // app had users, so on the first launch of the build that introduced it the
  // key is absent for every existing install — and prefs survive an in-place
  // update on every platform. Reading absence as "fresh install" therefore
  // wiped every credential of every existing user, once, on upgrade.
  // SecureSettingsStore.isFreshInstall also requires that the terms gate has
  // never been accepted here, which no real update can satisfy.
  //
  // Runs before the gate, so nothing has read a stale credential yet, and
  // best-effort: a keychain that will not clear must not stop the app
  // launching.
  //
  // Except on Linux, where touching a locked GNOME keyring pops its unlock
  // dialog (and a 5 s timeout) in front of the Terms screen. There the
  // decision is taken now, from prefs alone, and PERSISTED before runApp —
  // accepting the Terms gate changes the evidence, and the session that
  // finally opens the keyring may be several launches away. The wipe itself
  // waits for the keyring's first use, still before anything reads from it;
  // a session whose keyring is not open skips it and leaves the verdict for
  // the next (see KeyringFallbackSettingsStore and
  // SecureSettingsStore.notePendingWipe).
  //
  // And not in demo mode, which keeps its secrets in memory, and whose first
  // run has empty preferences on a machine that may hold the ordinary app's
  // credentials.
  final SettingsStore? deferredStore;
  if (isMockMode) {
    deferredStore = null;
  } else if (debugDeferKeyringWipe ?? Platform.isLinux) {
    final fresh = await SecureSettingsStore.notePendingWipe(prefs);
    deferredStore = KeyringFallbackSettingsStore(
      probe: debugKeyringProbe ?? probeSecretServiceKeyring,
      openSecure: SecureSettingsStore.new,
      // Unbounded: the store gates every keyring call on this future, and
      // bounds the wait itself (see onSecureReady there).
      onSecureReady: (_) => _logWipe(
        SecureSettingsStore().reconcileInstall(
          prefs,
          fresh: fresh,
          timeout: null,
        ),
      ),
    );
  } else {
    deferredStore = null;
    await _logWipe(SecureSettingsStore().reconcileInstall(prefs));
  }

  runApp(
    ProviderScope(
      overrides: [
        ...demo,
        sharedPreferencesProvider.overrideWithValue(prefs),
        if (deferredStore != null)
          settingsStoreProvider.overrideWithValue(deferredStore),
        // The CHIRP exporter writes into the documents directory. Overridden
        // here rather than defaulted in the provider so widget tests get a
        // temp directory without touching path_provider's platform channel.
        planExportServiceProvider.overrideWithValue(
          PlanExportService(dirResolver: getApplicationDocumentsDirectory),
        ),
      ],
      child: const LiberatedBreadApp(),
    ),
  );
}

Future<void> _logWipe(Future<bool> reconciled) async {
  if (await reconciled) {
    Log.app.info('fresh install: cleared credentials left by a previous one');
  }
}
