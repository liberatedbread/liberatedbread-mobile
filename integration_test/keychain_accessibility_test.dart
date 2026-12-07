// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The one test that talks to a REAL keychain.
//
// Everything else about SecureSettingsStore is covered with a fake, and a fake
// can never see a `kSecAttrAccessible` predicate — which is exactly where the
// bug was. flutter_secure_storage puts the accessibility class into the
// keychain QUERY, so a store configured with one class silently matches
// nothing written under another: SecItemCopyMatching returns nothing and
// SecItemDelete deletes nothing, and both look like success.
//
// That is what made changing the write class destructive. On any device that
// had run an earlier build, readAll() went blind (so per-device credentials
// and TLS pins enumerated empty, and "forget" left items behind) while
// single-key read() kept working, and the fresh-install wipe could not delete
// the very items it exists to delete.
//
// So this writes under the OLD class and asserts the shipping store can still
// see and clear it. Runs on the simulator; needs no hardware, no network and
// no real device, which is why it is part of the CI aggregate rather than the
// e2e walkthrough.
//
// NOTE it clears this app's keychain items on whatever simulator it runs
// against — that is the behaviour under test. Simulator state is disposable;
// do not point it at a device you care about.

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:liberated_bread_mobile/core/constants.dart';
import 'package:liberated_bread_mobile/services/secure_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const legacyKey = 'legacy_accessibility_probe';
  const legacyValue = 'written-by-an-older-build';

  /// A store configured the way builds before the accessibility change were.
  ///
  /// iOS ONLY, and the suite is skipped elsewhere — see [notOnMacOs]. Writing
  /// the probe under `first_unlock` on macOS would invent a state macOS has
  /// never been in.
  const legacy = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  /// Why every test here is iOS-only.
  ///
  /// The whole suite rests on one premise: that the shipping store's queries
  /// are not scoped to an accessibility class, so an item written under the
  /// previous class is still visible and still deletable. On iOS that holds —
  /// baseQuery is `if (accessibility != nil) { … }`, and
  /// [SecureSettingsStore.iosOptionsAnyAccessibility] passes nil.
  ///
  /// On macOS it does not. flutter_secure_storage_macos builds its query with
  /// `kSecAttrAccessible: parseAccessibleAttr(accessibility:)`
  /// unconditionally, and nil maps to `whenUnlocked` — so there is no
  /// unconstrained query to test for, and a probe written under any other
  /// class is invisible to the store BY DESIGN rather than by the bug this
  /// suite guards. macOS gets the coherence property instead (writes and
  /// sweeps carry one pinned class, [SecureSettingsStore.macOsOptions]),
  /// which `test/services/secure_settings_store_test.dart` asserts on the
  /// host with no keychain at all.
  ///
  /// Nothing has ever written macOS items under another class either: this
  /// file set no `mOptions` until that constant existed, so every macOS build
  /// has used the plugin default. There is no legacy state here to migrate.
  final notOnMacOs = Platform.isMacOS
      ? 'iOS-only: macOS keychain queries always carry an accessibility '
            'class, so the unscoped-query premise this suite tests does not '
            'exist there.'
      : null;

  /// Why this suite refuses an operator's phone unless told otherwise.
  ///
  /// The fresh-install case below drives SecureSettingsStore.reconcileInstall,
  /// whose sweep is `deleteAll` with NO accessibility constraint: every
  /// secure-storage item under this app id. A Simulator's or emulator's store
  /// is disposable. A phone's is not: on the phone its operator has used the
  /// shipping app on, that is their credentials and TLS pins, and the Terms
  /// gate is re-raised on top.
  ///
  /// iPhone: the keychain outlives the app (F-008), and the Simulator is told
  /// apart at runtime by the executable's path — a simulator app lives under
  /// the host's `.../CoreSimulator/Devices/<udid>/...`. NOT by the
  /// `SIMULATOR_*` environment variables: an app launched by `flutter test`
  /// does not see them, so that check called every Simulator a phone and this
  /// suite had never once run on iOS. Android: the device runner
  /// installs its test APK over the operator's own debug install (one
  /// applicationId, one debug key), so the wipe reaches their data too; that
  /// runner defines LB_PHYSICAL_PHONE, which the CI emulator and Test Lab
  /// lanes do not. Both runners opt in with --allow-keychain-wipe, which sets
  /// LB_KEYCHAIN_WIPE_OK. `run-android-device-tests.sh --all` used to run
  /// this on the phone with no warning.
  final physicalIphone =
      Platform.isIOS &&
      !Platform.resolvedExecutable.contains('/CoreSimulator/');
  final physicalAndroid =
      Platform.isAndroid && const bool.fromEnvironment('LB_PHYSICAL_PHONE');
  final onAPhone =
      !(physicalIphone || physicalAndroid) ||
          const bool.fromEnvironment('LB_KEYCHAIN_WIPE_OK')
      ? null
      : 'refusing a physical phone: the fresh-install case wipes every '
            'secure-storage item under this app id — the installed app\'s '
            'credentials. Run the device runner with --allow-keychain-wipe on '
            'a phone whose credentials are disposable.';

  /// Why the desktop Linux (and Windows) targets skip it too.
  ///
  /// There is no accessibility class to be wrong about: the Linux plugin is
  /// libsecret, whose items carry no such attribute, so the unscoped-query
  /// premise is as absent here as on macOS. And the headless CI runner has
  /// no Secret Service on its session bus at all, so the probe write in setUp
  /// fails before any test body runs — which is how this suite first showed
  /// up in the Linux job: three failures, none of them about the keychain.
  /// Android keeps running it as the wipe's one on-device smoke.
  final noKeychainHere = Platform.isLinux || Platform.isWindows
      ? 'Apple-and-Android-only: the desktop secure-storage backends carry no '
            'accessibility class, and the headless Linux runner has no Secret '
            'Service to write the probe to.'
      : null;

  /// The reason this suite is skipped here, or null to run it. testWidgets'
  /// `skip:` is a bool, so the reason itself is printed once below.
  final skipReason = notOnMacOs ?? noKeychainHere ?? onAPhone;
  if (skipReason != null) {
    debugPrint('keychain_accessibility_test: $skipReason');
  }

  setUp(() async {
    if (skipReason != null) return;
    await legacy.delete(key: legacyKey);
    await legacy.write(key: legacyKey, value: legacyValue);
  });

  tearDown(() async {
    if (skipReason != null) return;
    await legacy.delete(key: legacyKey);
  });

  testWidgets(
    'readAll sees an item written under the previous class',
    (tester) async {
      final all = await SecureSettingsStore().readAll();
      expect(
        all[legacyKey],
        legacyValue,
        reason:
            'readAll() must not be scoped to the current write class. '
            'DeviceCredentialStore.credentials(), the Rabbit Air candidate keys '
            'and "forget this device" all enumerate it, so a scoped readAll '
            'makes every credential stored by an earlier build vanish while '
            'single-key reads still work.',
      );
    },
    skip: skipReason != null,
  );

  testWidgets('read sees it too', (tester) async {
    expect(await SecureSettingsStore().read(legacyKey), legacyValue);
  }, skip: skipReason != null);

  testWidgets('the fresh-install wipe actually clears it', (tester) async {
    // Reaches the wipe through reconcileInstall — the same call main() makes
    // — so the wiring is under test as well as the query. There used to be a
    // `wipeForTest()` hook here instead; a method whose entire job is
    // "delete every secret this app holds, no questions asked" had no
    // business shipping in the release binary just so one test could take a
    // shortcut, and @visibleForTesting is an analyzer note, not a lock.
    //
    // Driving the real entry point needs the two preferences it reads to look
    // like a fresh install: no marker, and no accepted-terms witness.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(SecureSettingsStore.freshInstallMarkerKey);
    await prefs.remove(AppConstants.termsAcceptedKey);

    final store = SecureSettingsStore();
    expect(await store.readAll(), contains(legacyKey));

    expect(
      await store.reconcileInstall(prefs),
      isTrue,
      reason: 'the wipe must report that it ran, not just that it decided',
    );

    expect(
      await store.readAll(),
      isNot(contains(legacyKey)),
      reason:
          'A class-scoped deleteAll matches nothing written under the '
          'previous class, returns errSecItemNotFound, and the plugin maps '
          'that to success — so the wipe reported that it had cleared '
          'credentials that were all still there.',
    );
    expect(await store.read(legacyKey), isNull);
    // And the decision is recorded, so the next launch does not re-examine —
    // and re-wipe — a store the user has since filled again.
    expect(
      prefs.containsKey(SecureSettingsStore.freshInstallMarkerKey),
      isTrue,
    );
  }, skip: skipReason != null);
}
