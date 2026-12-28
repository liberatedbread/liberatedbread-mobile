// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../core/log.dart';

import 'settings_store.dart';

/// [SettingsStore] backed by the platform keychain/keystore. The Home
/// Assistant long-lived token and webhook id are secrets, so everything HA
/// lives here rather than in plain preferences.
class SecureSettingsStore implements SettingsStore {
  final FlutterSecureStorage _storage;

  /// Used for the operations that must match EVERY item regardless of the
  /// accessibility class it was written under. See [iosOptionsAnyAccessibility].
  final FlutterSecureStorage _sweeping;

  // Android: we intentionally keep `encryptedSharedPreferences`
  // rather than flipping backends. flutter_secure_storage 9.x does
  // not auto-migrate between the EncryptedSharedPreferences backend
  // and the default keystore backend, so switching would silently
  // strand every already-stored value (the token/webhook id would
  // read back as null). That backend is a known read-failure source
  // (a rotated/invalidated key throws on read), so we pair it with
  // `resetOnError: true`, so a store that can no longer be decrypted
  // self-heals into "not configured" and lets the user re-register.
  //
  // What "reset" means in the plugin (9.2.4, FlutterSecureStoragePlugin
  // MethodRunner.run) is broader than the name: ANY exception in ANY call
  // runs deleteAll() — every secret this app holds, not the one entry that
  // failed — and then answers the call with the literal string
  // [androidResetSentinel] as its result. The wipe is the self-heal: with
  // the keystore key gone nothing in the file is readable anyway, and
  // without it every later call would throw too, including the write that
  // re-registers. But the RESULT must never be taken for data: read() hands
  // the sentinel back as the stored value (a TLS pin, a credential), and
  // readAll() fails its own cast. [read] and [readAll] translate it.
  static const AndroidOptions androidOptions = AndroidOptions(
    encryptedSharedPreferences: true,
    resetOnError: true,
  );

  // iOS: WRITE with first_unlock_THIS_DEVICE.
  //
  // `first_unlock` (not `unlocked`) because the items must stay readable
  // while the app runs in the background after the first post-boot unlock —
  // the sensor forwarder reads the token and webhook id then, and `unlocked`
  // would fail every one of those reads on a locked phone.
  //
  // `_this_device` because the plain class is included in encrypted
  // iTunes/Finder and iCloud backups and RESTORED ONTO A DIFFERENT DEVICE. A
  // Home Assistant long-lived token, a Hue username and client key, a Roomba
  // local password, a Rabbit Air AES key and the TLS trust-on-first-use pins
  // are all device-scoped secrets for hardware on one particular LAN, and
  // none of them should ride a backup onto a second phone.
  static const IOSOptions iosOptions = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );

  // iOS: READ AND DELETE with no accessibility constraint at all.
  //
  // This is not a nicety, and getting it wrong is what made the first version
  // of this change destructive. On Apple platforms flutter_secure_storage puts
  // the accessibility class INTO THE KEYCHAIN QUERY
  // (ios/Classes/FlutterSecureStorage.swift, baseQuery: `if accessibility !=
  // nil { keychainQuery[kSecAttrAccessible] = ... }`), and readAll(), delete()
  // and deleteAll() all pass the instance's class while read(key:) hardcodes
  // nil. So a store configured with one class simply CANNOT SEE items written
  // under another: SecItemCopyMatching returns nothing and SecItemDelete
  // matches nothing, both of which look like success.
  //
  // Two consequences, both of which bit:
  //   * readAll() went blind the moment the write class changed. Every
  //     enumerating caller — DeviceCredentialStore.credentials(), the Rabbit
  //     Air candidate keys, "forget this device" — saw an empty map on any
  //     phone that had run an earlier build, so requests went out
  //     unauthenticated and forget left the item behind. Single-key read()
  //     kept working, which is exactly what made it look random.
  //   * wipeIfFreshInstall's deleteAll() could not delete the items it exists
  //     to delete, returned errSecItemNotFound (which the plugin maps to
  //     success), and wrote the marker anyway — logging that it had cleared
  //     credentials that were all still there.
  //
  // Dart's AppleOptions.toMap() omits the key entirely when accessibility is
  // null, so this really does produce an unconstrained query rather than a
  // defaulted one. Writes keep the stronger class above; anything already
  // stored under the old one stays readable and deletable, and migrates on its
  // next write (the plugin's write() deletes across classes before re-adding).
  // That means no migration pass is needed.
  static const IOSOptions iosOptionsAnyAccessibility = IOSOptions(
    accessibility: null,
  );

  // macOS: THE TRICK ABOVE DOES NOT WORK HERE, so macOS does not use it.
  //
  // The two Apple implementations are not the same code. iOS's baseQuery is
  // `if (accessibility != nil) { keychainQuery[kSecAttrAccessible] = … }`;
  // the macOS one (flutter_secure_storage_macos,
  // macos/Classes/FlutterSecureStorage.swift) builds the dictionary with
  // `kSecAttrAccessible: parseAccessibleAttr(accessibility:)` UNCONDITIONALLY,
  // and parseAccessibleAttr maps nil to kSecAttrAccessibleWhenUnlocked. So on
  // macOS a null class does not widen the query, it silently picks
  // `whenUnlocked` — and [iosOptionsAnyAccessibility]'s whole premise, that a
  // null class means "match every class", is false there.
  //
  // There is therefore no unconstrained sweep on macOS with this plugin. The
  // only property still worth having is the one that actually keeps the store
  // coherent: THE SWEEP MUST CARRY THE SAME CLASS THE WRITES DO, so that
  // readAll/delete/deleteAll can see what write() stored. Hence one constant
  // used for both, not a pair.
  //
  // Pinning it also stops the class from being whatever the plugin's default
  // happens to be. Until now this file set no `mOptions` at all, so macOS ran
  // on `MacOsOptions.defaultOptions` — `unlocked`, not the
  // first_unlock_this_device the comment above says this app writes under —
  // and a plugin bump that changed that default would have stranded every
  // stored secret on macOS with no code change here to blame.
  //
  // The class is the iOS one for the iOS reasons: `first_unlock` so a read
  // still works while the screen is locked, `_this_device` so a secret scoped
  // to hardware on one LAN does not ride a backup onto another machine.
  static const MacOsOptions macOsOptions = MacOsOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );

  /// Marker key proving this install has run before.
  ///
  /// Lives in SharedPreferences ON PURPOSE: on iOS prefs are removed with the
  /// app and the keychain is not, and the difference between them is exactly
  /// the signal "these credentials outlived their install".
  ///
  /// Absence of this key is NOT on its own proof of a fresh install — see
  /// [isFreshInstall].
  static const String freshInstallMarkerKey = 'secure_store_install_marker';

  /// Whether this looks like a genuinely fresh install rather than an update.
  ///
  /// The marker was introduced after the app already had users, so on the
  /// first launch of the build that added it the key is absent for EVERY
  /// existing install — SharedPreferences survives an in-place update on every
  /// platform. Treating that as a fresh install wiped every credential the
  /// user had, unrecoverably, on upgrade. So absence of the marker only counts
  /// when there is no other evidence the app has run here before.
  ///
  /// [AppConstants.termsAcceptedKey] is the witness: the terms gate is
  /// unskippable, so anyone who has ever reached the app past first launch has
  /// it, and a real fresh install has neither key.
  static bool isFreshInstall(SharedPreferences prefs) =>
      !prefs.containsKey(freshInstallMarkerKey) &&
      !prefs.containsKey(AppConstants.termsAcceptedKey);

  /// A fresh-install verdict taken at launch and not yet acted on.
  ///
  /// Plain preferences, like [freshInstallMarkerKey] and for the same reason,
  /// and NOT the keyring: the whole point is to hold the verdict while the
  /// keyring is not being touched. Present only between [notePendingWipe] and
  /// the [reconcileInstall] that carries it out.
  static const String wipePendingKey = 'secure_store_wipe_pending';

  /// Take the fresh-install verdict now and PERSIST it, for a caller that
  /// will reconcile later (Linux, at the keyring's first use).
  ///
  /// The evidence [isFreshInstall] reads does not keep: accepting the Terms
  /// gate writes [AppConstants.termsAcceptedKey], after which the same
  /// install reads as an update. Holding the verdict in memory was not
  /// enough — a first session whose keyring was locked, or that simply never
  /// reached a secret, ended with no wipe and no marker, and the next launch
  /// (Terms accepted, keyring open) adopted the previous install's
  /// credentials outright. Written here, before `runApp` and so before the
  /// gate can be accepted, the verdict survives until a session actually
  /// opens the keyring, however many launches later that is.
  ///
  /// Returns the verdict, which the caller should also hand to
  /// [reconcileInstall] as `fresh:` in case persisting it failed.
  static Future<bool> notePendingWipe(SharedPreferences prefs) async {
    if (prefs.containsKey(freshInstallMarkerKey)) return false;
    if (prefs.getBool(wipePendingKey) ?? false) return true;
    if (!isFreshInstall(prefs)) return false;
    try {
      await prefs.setBool(wipePendingKey, true);
    } catch (error, stackTrace) {
      Log.app.warning(
        'could not record the pending first-run wipe; it now depends on this '
        'session reaching the keyring',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return true;
  }

  SecureSettingsStore([
    FlutterSecureStorage? storage,
    FlutterSecureStorage? sweeping,
  ]) : _storage =
           storage ??
           const FlutterSecureStorage(
             aOptions: androidOptions,
             iOptions: iosOptions,
             mOptions: macOsOptions,
           ),
       // Falls back to the injected [storage] before the default, so a test
       // that supplies one fake still sees every call through it.
       _sweeping =
           sweeping ??
           storage ??
           const FlutterSecureStorage(
             aOptions: androidOptions,
             iOptions: iosOptionsAnyAccessibility,
             // Not an "any accessibility" variant: macOS cannot express one
             // (see [macOsOptions]). Same class as the writes, which is what
             // makes the sweep able to see them at all.
             mOptions: macOsOptions,
           );

  /// What flutter_secure_storage's Android plugin returns, as the RESULT of
  /// whatever call failed, after `resetOnError` has wiped the store. See
  /// [androidOptions].
  static const String androidResetSentinel = 'Data has been reset';

  @override
  Future<String?> read(String key) async {
    final value = await _storage.read(key: key);
    if (value != androidResetSentinel) return value;
    // The text alone is ambiguous — a stored secret could read exactly so
    // (and on every other platform nothing else produces it). A reset leaves
    // the store empty, so a key still held is a real value -- read again
    // rather than return this answer: a write that landed between the reset
    // and the check holds the key too, and its value is the one to return.
    if (await _stillHeld(key)) return _storage.read(key: key);
    // Not this key's value: the store was just wiped, so the truth is that
    // nothing is stored under it. Read as a pin it refused every later
    // handshake; read as a credential it was sent to the device.
    Log.app.warning(
      'secure storage failed reading "$key" and was reset; '
      'every stored secret has to be entered again',
    );
    return null;
  }

  Future<bool> _stillHeld(String key) async {
    try {
      return await _storage.containsKey(key: key);
    } catch (_) {
      // Any failure here is the plugin failing again — another reset, whose
      // sentinel also fails containsKey's bool cast. Nothing is held.
      return false;
    }
  }

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  // Through the sweeping store, like readAll and the wipe: the plugin's
  // delete(key) carries the instance's accessibility class in its query too,
  // so a class-scoped delete cannot remove an item an earlier build wrote —
  // "forget this device" would report success and leave the credential.
  @override
  Future<void> delete(String key) => _sweeping.delete(key: key);

  @override
  Future<Map<String, String>> readAll() async {
    try {
      return await _sweeping.readAll();
    } on TypeError {
      // The plugin's reset answers readAll with [androidResetSentinel], a
      // String where its own `invokeMethod<Map>` expects a map, and the cast
      // fails here rather than in the plugin. The store is empty now.
      Log.app.warning(
        'secure storage failed listing its entries and was reset; '
        'every stored secret has to be entered again',
      );
      return <String, String>{};
    }
  }

  /// A hung keychain must not become an app that never launches, so the wipe
  /// is bounded as well as caught. deleteAll() goes over a platform channel,
  /// and a channel with no handler registered — a widget test that boots
  /// main(), a plugin that failed to register — does not fail. It simply never
  /// answers, which a try/catch cannot see.
  static const Duration wipeTimeout = Duration(seconds: 5);

  /// Settle, once per install, whether the keychain this app can see belongs
  /// to this install — and clear it if it does not.
  ///
  /// The iOS keychain survives app deletion while SharedPreferences does not,
  /// so without this a user who deletes the app and installs it again gets the
  /// first-run Terms gate sitting on top of a store that still holds their
  /// Home Assistant token, Hue credentials, Roomba password and TLS pins. The
  /// app presents itself as new while remembering secrets the user believed
  /// they had removed, and re-adopting a device silently reuses a stale pin.
  ///
  /// [freshInstallMarkerKey] records that this decision has been MADE, not
  /// that a wipe happened. Once it is present nothing here runs again, which
  /// is what stops a store that is briefly unavailable from being re-examined
  /// — and re-wiped — on every launch.
  ///
  /// Returns true when a wipe actually happened.
  ///
  /// Deliberately best-effort throughout: this runs before `runApp`, and a
  /// keychain that cannot be read or cleared must not become an app that will
  /// not start.
  ///
  /// A caller that runs this later than launch must have called
  /// [notePendingWipe] AT launch: Linux defers it to the keyring's first use
  /// (so first run is never stopped by an unlock prompt), by which point the
  /// Terms gate has usually been accepted and [isFreshInstall] would read
  /// false. A pending verdict ([wipePendingKey]) is honoured whenever this
  /// runs. [fresh] is the same verdict held in memory, which only matters if
  /// persisting it failed.
  ///
  /// [timeout] bounds the wipe; null waits for it. Linux passes null: its
  /// caller gates every keyring call on this future, so a bound here would
  /// only let the gate open while the delete is still running. A wipe that
  /// never finishes then records nothing, and the next launch tries again —
  /// sound there, because nothing can have been written to the keyring in
  /// between.
  Future<bool> reconcileInstall(
    SharedPreferences prefs, {
    bool? fresh,
    Duration? timeout = wipeTimeout,
  }) async {
    // Another process may have decided since this one read its preferences.
    // The Linux runner is single-instance for exactly this reason (see
    // linux/my_application.cc); this is the cheap second line for a launch
    // that slips past it, so a later session never re-wipes what an earlier
    // one has already reconciled and started to fill.
    await _reload(prefs);
    if (prefs.containsKey(freshInstallMarkerKey)) {
      // Recorded, but killed before the pending verdict was cleared.
      if (prefs.containsKey(wipePendingKey)) await _clearPending(prefs);
      return false;
    }

    // Absent marker, but the app has run here before (an update in place, or
    // the first launch of the build that introduced the marker). Adopt the
    // install: record the decision, touch nothing.
    final pending = prefs.getBool(wipePendingKey) ?? false;
    if (!(pending || (fresh ?? isFreshInstall(prefs)))) {
      await _record(prefs);
      return false;
    }

    var wiped = false;
    try {
      // Through [_sweeping], NOT [_storage]: on Apple platforms a
      // class-scoped deleteAll silently matches nothing written under a
      // different class, which is precisely the case this exists for.
      final wipe = _sweeping.deleteAll();
      await (timeout == null ? wipe : wipe.timeout(timeout));
      wiped = true;
    } catch (error, stackTrace) {
      Log.app.warning(
        'could not clear the secure store on first run; continuing',
        error: error,
        stackTrace: stackTrace,
      );
    }
    // Recorded even when the delete failed. The marker means the decision was
    // made; retrying it next launch would let a transient keychain error
    // delete whatever the user has entered in between, over and over. Stale
    // credentials left behind are the smaller harm.
    await _record(prefs);
    return wiped;
  }

  /// The marker first, then the pending verdict cleared: killed between the
  /// two, the marker wins on the next launch and nothing is wiped twice.
  Future<void> _record(SharedPreferences prefs) async {
    try {
      await prefs.setBool(freshInstallMarkerKey, true);
    } catch (error, stackTrace) {
      Log.app.warning(
        'could not record the install marker; this will be re-decided on the '
        'next launch',
        error: error,
        stackTrace: stackTrace,
      );
      return;
    }
    if (prefs.containsKey(wipePendingKey)) await _clearPending(prefs);
  }

  Future<void> _clearPending(SharedPreferences prefs) async {
    try {
      await prefs.remove(wipePendingKey);
    } catch (error, stackTrace) {
      // Harmless: the marker, already written, outranks it.
      Log.app.warning(
        'could not clear the pending first-run wipe',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static Future<void> _reload(SharedPreferences prefs) async {
    try {
      await prefs.reload();
    } catch (error, stackTrace) {
      Log.app.warning(
        'could not reload preferences before reconciling; using this '
        'session\'s copy',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
