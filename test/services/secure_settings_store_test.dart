// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/constants.dart';
import 'package:liberated_bread_mobile/services/secure_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // These options are load-bearing (see the comments on the constants):
  // changing the Android backend strands stored tokens, dropping resetOnError
  // re-introduces read crashes after key invalidation, and a stricter iOS
  // accessibility breaks background forwarding. Asserted via `params` because
  // flutter_secure_storage keeps the option fields private.
  test(
    'Android keeps the EncryptedSharedPreferences backend + resetOnError',
    () {
      final params = SecureSettingsStore.androidOptions.params;
      expect(params['encryptedSharedPreferences'], 'true');
      expect(params['resetOnError'], 'true');
    },
  );

  test('iOS keychain items are readable after the first post-boot unlock, '
      'and never leave this device', () {
    final params = SecureSettingsStore.iosOptions.params;
    expect(
      params['accessibility'],
      KeychainAccessibility.first_unlock_this_device.name,
      reason:
          'first_unlock (not `unlocked`) because the sensor forwarder '
          'reads the HA token in the background on a locked phone. '
          '_this_device because the plain class is included in encrypted '
          'iTunes/iCloud backups and restored onto ANOTHER device — and every '
          'secret here (HA token, Hue client key, Roomba local password, '
          'Rabbit Air AES key, TLS pins) is scoped to hardware on one LAN.',
    );
  });

  group('macOS is pinned, because it cannot be unscoped', () {
    // The premise the iOS constants rest on — a null accessibility widens the
    // query to every class — is an iOS implementation detail, and this file
    // used to state it as if it held on every Apple platform. It does not.
    // flutter_secure_storage_macos builds its query with
    // `kSecAttrAccessible: parseAccessibleAttr(accessibility:)`
    // UNCONDITIONALLY and maps nil to `whenUnlocked`, where the iOS plugin
    // writes `if (accessibility != nil) { … }`.
    test('the macOS options carry an explicit class', () {
      expect(
        SecureSettingsStore.macOsOptions.params['accessibility'],
        KeychainAccessibility.first_unlock_this_device.name,
        reason:
            'Until this constant existed the store set no mOptions at all, '
            'so macOS silently ran on MacOsOptions.defaultOptions — '
            '`unlocked`, not the class this file documents writing under — '
            'and a plugin bump that moved that default would have stranded '
            'every stored secret with no change here to blame.',
      );
    });

    test('one macOS class, so the sweep can see the writes', () {
      // There is no "any accessibility" macOS variant to pair with
      // [iosOptionsAnyAccessibility], and there cannot be: a nil class on
      // macOS resolves to `whenUnlocked`, not to "match everything". So the
      // property worth pinning is the other one — the sweep and the writes
      // carry the SAME class, which is the only thing that lets
      // readAll/delete/deleteAll see what write() stored. A second macOS
      // constant appearing beside this one is how that breaks, and a
      // mismatched pair fails silently in both directions:
      // SecItemCopyMatching returns nothing, SecItemDelete matches nothing,
      // and the plugin maps both to success.
      expect(
        SecureSettingsStore.macOsOptions.params['accessibility'],
        SecureSettingsStore.iosOptions.params['accessibility'],
        reason:
            'The macOS store is one constant used for both roles, and it '
            'should be the class this app says it writes under — the same '
            'one iOS uses, for the same two reasons (background reads on a '
            'locked machine; a LAN-scoped secret must not ride a backup onto '
            'another one).',
      );
    });
  });

  group('read and delete are not scoped to one accessibility class', () {
    test('the sweeping options set no accessibility at all', () {
      expect(
        SecureSettingsStore.iosOptionsAnyAccessibility.params.containsKey(
          'accessibility',
        ),
        isFalse,
        reason:
            'flutter_secure_storage puts the accessibility class into the '
            'keychain QUERY, so readAll/delete/deleteAll issued with one class '
            'silently match nothing written under another. AppleOptions.toMap '
            'omits the key when accessibility is null, which is what makes the '
            'query unconstrained. If this regains a class, every item written '
            'by an older build becomes invisible and undeletable again.',
      );
      expect(
        SecureSettingsStore.iosOptions.params['accessibility'],
        KeychainAccessibility.first_unlock_this_device.name,
        reason: 'Writes still take the stronger, backup-excluded class.',
      );
    });

    // flutter_secure_storage's Android reset (resetOnError, which the test
    // above pins) wipes the store and then answers the FAILED call with a
    // literal string. Taken as data it became a TLS pin that refused every
    // later handshake, or a credential sent to a device.
    test('a read answered by the reset sentinel is "nothing stored"', () async {
      final storage = _ResetOnReadStorage({'tls_pin:mac:aa'})
        ..values['ha_token'] = 'secret';
      final store = SecureSettingsStore(storage);
      expect(await store.read('ha_token'), 'secret');
      expect(await store.read('tls_pin:mac:aa'), isNull);
      // The reset took everything with it, as the plugin's deleteAll does.
      expect(await store.read('ha_token'), isNull);
    });

    // The sentinel's text is only a signal while the store is empty: a value
    // genuinely stored as that text is still held after the read.
    test(
      'a stored value that happens to read as the sentinel is kept',
      () async {
        final storage = _RecordingStorage()
          ..values['device_cred:x'] = SecureSettingsStore.androidResetSentinel;
        expect(
          await SecureSettingsStore(storage).read('device_cred:x'),
          SecureSettingsStore.androidResetSentinel,
        );
      },
    );

    // The Android plugin runs calls in order on one thread: a write queued
    // behind the failing read lands after the wipe and before the check, so
    // the key is held again -- by the new value, not by the sentinel.
    test('a write racing the reset is read back, not the sentinel', () async {
      final storage = _ResetOnReadStorage({'tls_pin:mac:aa'}, once: true);
      final store = SecureSettingsStore(storage);
      final read = store.read('tls_pin:mac:aa');
      await store.write('tls_pin:mac:aa', 'real-pin');
      expect(await read, 'real-pin');
    });

    test(
      'a readAll answered by the reset sentinel is an empty store',
      () async {
        final store = SecureSettingsStore(_ResetReadAllStorage());
        expect(await store.readAll(), isEmpty);
      },
    );

    test('readAll goes through the unscoped store', () async {
      final scoped = _RecordingStorage();
      final sweeping = _RecordingStorage();
      await SecureSettingsStore(scoped, sweeping).readAll();
      expect(sweeping.readAllCalls, 1);
      expect(
        scoped.readAllCalls,
        0,
        reason:
            'A class-scoped readAll is what made per-device credentials '
            'and TLS pins vanish after the write class changed.',
      );
    });

    test('delete(key) goes through the unscoped store', () async {
      final scoped = _RecordingStorage();
      final sweeping = _RecordingStorage();
      await SecureSettingsStore(scoped, sweeping).delete('ha_token');
      expect(sweeping.deleteCalls, ['ha_token']);
      expect(
        scoped.deleteCalls,
        isEmpty,
        reason:
            'The plugin puts the accessibility class into the delete '
            'query too, so a class-scoped delete cannot remove an item an '
            'earlier build wrote: "forget this device" would report '
            'success and leave the credential in the keychain.',
      );
    });

    test('the wipe deletes through the unscoped store', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final scoped = _RecordingStorage();
      final sweeping = _RecordingStorage();
      await SecureSettingsStore(
        scoped,
        sweeping,
      ).reconcileInstall(await SharedPreferences.getInstance());
      expect(sweeping.deleteAllCalls, 1);
      expect(
        scoped.deleteAllCalls,
        0,
        reason:
            'A class-scoped deleteAll cannot touch the items left by a '
            'previous install, which are the only items this wipe exists '
            'for. It would return errSecItemNotFound, which the plugin maps '
            'to success, and the marker would be written regardless.',
      );
    });
  });

  // The split above is only half a contract: reads and deletes sweep, and
  // WRITES must not. Nothing here asserted that half, so a store that sent
  // everything through the sweeping instance — the obvious "simplify this"
  // edit — passed the whole file while writing every secret under the
  // unconstrained class on iOS (backed up off the device, which
  // [iosOptions]'s `_this_device` exists to prevent) and under whatever
  // default the plugin picks on macOS.
  //
  // These are routing assertions, and routing is the only part of the
  // platform story a host test can reach: which FlutterSecureStorage instance
  // each method uses. WHICH OPTIONS THOSE INSTANCES CARRY is not visible from
  // here — the store's two instances are private, and the constants above are
  // asserted as values rather than as the options the default constructor
  // hands the plugin. That gap needs an accessor on the production class; the
  // constants and this routing are what pin it in the meantime.
  group('writes take the write class, not the sweeping one', () {
    test('write(key) goes through the scoped store', () async {
      final scoped = _RecordingStorage();
      final sweeping = _RecordingStorage();

      await SecureSettingsStore(scoped, sweeping).write('ha_token', 'secret');

      expect(scoped.writeCalls, ['ha_token']);
      expect(
        sweeping.writeCalls,
        isEmpty,
        reason:
            'The sweeping store exists to QUERY across accessibility classes '
            '(iOS) and is deliberately not a stronger write class. Writing '
            'through it stores the item unconstrained on iOS — included in '
            'encrypted backups and restored onto another device — and under '
            'the plugin default on macOS.',
      );
    });

    test('read(key) goes through the scoped store', () async {
      final scoped = _RecordingStorage();
      final sweeping = _RecordingStorage();
      final store = SecureSettingsStore(scoped, sweeping);

      await store.write('ha_token', 'secret');

      expect(
        await store.read('ha_token'),
        'secret',
        reason:
            'read(key:) is the one plugin call that already ignores the '
            'instance class (it hardcodes a nil kSecAttrAccessible), so it '
            'belongs with the writes it reads back — and routing it through '
            'the sweeping store would hide a write that went to the wrong '
            'instance, which is what the assertion above is for.',
      );
      expect(sweeping.values, isEmpty);
    });

    test('one injected store serves both roles', () async {
      // The documented single-argument fallback: `_sweeping = sweeping ??
      // storage ?? default`. Every other test in this file, and every test
      // elsewhere that fakes this store, depends on one fake seeing every
      // call — including the sweeping ones.
      final only = _RecordingStorage();
      final store = SecureSettingsStore(only);

      await store.write('ha_token', 'secret');
      await store.delete('ha_token');
      await store.readAll();

      expect(only.writeCalls, ['ha_token']);
      expect(only.deleteCalls, ['ha_token']);
      expect(
        only.readAllCalls,
        1,
        reason:
            'a single injected store must serve the sweeping role too, or a '
            'test that supplies one fake silently talks to the real keychain',
      );
    });
  });

  group('an update in place is not a fresh install', () {
    test('empty preferences are a fresh install', () async {
      SharedPreferences.setMockInitialValues({});
      expect(
        SecureSettingsStore.isFreshInstall(
          await SharedPreferences.getInstance(),
        ),
        isTrue,
      );
    });

    test('accepted terms mean the app has run here before', () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.termsAcceptedKey: AppConstants.termsVersion,
      });
      expect(
        SecureSettingsStore.isFreshInstall(
          await SharedPreferences.getInstance(),
        ),
        isFalse,
        reason:
            'The marker was introduced after the app had users, so it is '
            'absent on the first launch of the build that added it — for '
            'EVERY existing install, since preferences survive an in-place '
            'update. Without a second witness that first launch wipes every '
            'credential the user has, unrecoverably. The terms gate is '
            'unskippable, so its key is the witness.',
      );
    });

    test('the marker alone is enough once it has been written', () async {
      SharedPreferences.setMockInitialValues({
        SecureSettingsStore.freshInstallMarkerKey: true,
      });
      expect(
        SecureSettingsStore.isFreshInstall(
          await SharedPreferences.getInstance(),
        ),
        isFalse,
      );
    });
  });

  group('a fresh install does not inherit the last one\'s credentials', () {
    test(
      'wipes, and records the decision, when nothing has run here before',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final storage = _RecordingStorage();

        final wiped = await SecureSettingsStore(
          storage,
        ).reconcileInstall(prefs);

        expect(wiped, isTrue);
        expect(
          storage.deleteAllCalls,
          1,
          reason:
              'The iOS keychain survives app deletion, so a reinstall '
              'starts with the previous install\'s secrets while the Terms '
              'gate has reset. Clearing it is the whole point.',
        );
        expect(
          prefs.getBool(SecureSettingsStore.freshInstallMarkerKey),
          isTrue,
          reason:
              'Without the marker this is re-decided on every launch, and '
              'the app could never keep a credential at all.',
        );
      },
    );

    test(
      'adopts an install that has run before, without touching the store',
      () async {
        SharedPreferences.setMockInitialValues({
          AppConstants.termsAcceptedKey: AppConstants.termsVersion,
        });
        final prefs = await SharedPreferences.getInstance();
        final storage = _RecordingStorage();

        final wiped = await SecureSettingsStore(
          storage,
        ).reconcileInstall(prefs);

        expect(wiped, isFalse);
        expect(
          storage.deleteAllCalls,
          0,
          reason:
              'This is the upgrade case. The marker did not exist before '
              'the build that added it, so it is absent for every existing '
              'install on that build\'s first launch — and preferences '
              'survive an in-place update. Wiping here destroys every '
              'credential the user has.',
        );
        expect(
          prefs.getBool(SecureSettingsStore.freshInstallMarkerKey),
          isTrue,
          reason:
              'The decision must still be recorded, or it is re-made from '
              'scratch every launch.',
        );
      },
    );

    test('a deferred wipe (Linux) trusts freshness taken at launch', () async {
      // By the keyring's first use the Terms gate has been accepted, which
      // on its own reads as "has run here before" and would skip the wipe.
      SharedPreferences.setMockInitialValues({
        AppConstants.termsAcceptedKey: AppConstants.termsVersion,
      });
      final prefs = await SharedPreferences.getInstance();
      final storage = _RecordingStorage();

      final wiped = await SecureSettingsStore(
        storage,
      ).reconcileInstall(prefs, fresh: true);

      expect(wiped, isTrue);
      expect(storage.deleteAllCalls, 1);
      expect(prefs.getBool(SecureSettingsStore.freshInstallMarkerKey), isTrue);
    });

    test('does nothing once the decision has been recorded', () async {
      SharedPreferences.setMockInitialValues({
        SecureSettingsStore.freshInstallMarkerKey: true,
      });
      final storage = _RecordingStorage();

      final wiped = await SecureSettingsStore(
        storage,
      ).reconcileInstall(await SharedPreferences.getInstance());

      expect(wiped, isFalse);
      expect(storage.deleteAllCalls, 0);
    });

    test(
      'a keychain that will not clear does not stop the app launching',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        await expectLater(
          SecureSettingsStore(_ThrowingStorage()).reconcileInstall(prefs),
          completion(isFalse),
          reason:
              'This runs before runApp. Throwing here would turn a keychain '
              'problem into an app that does not start.',
        );
        expect(
          prefs.getBool(SecureSettingsStore.freshInstallMarkerKey),
          isTrue,
          reason:
              'A failed wipe must still record the decision. Retrying it '
              'next launch would let a transient keychain error delete '
              'whatever the user entered in between, over and over.',
        );
      },
    );

    test('nothing but reconcileInstall can clear the whole store', () async {
      // A `wipeForTest()` hook used to ship here — one line, no guard, and it
      // deletes every secret the app holds: the Home Assistant token, the Hue
      // client key, the Roomba local password, the Rabbit Air AES key and
      // every TLS pin. @visibleForTesting is an analyzer note, not a lock, so
      // it was reachable from anything in the release binary that could get a
      // store, and a mistaken call was unrecoverable and silent.
      //
      // It is gone, and this pins the property its absence buys: the only
      // path to deleteAll is the once-per-install gate, which has already
      // decided here.
      SharedPreferences.setMockInitialValues({
        SecureSettingsStore.freshInstallMarkerKey: true,
      });
      final storage = _RecordingStorage();
      final store = SecureSettingsStore(storage);

      await store.write('ha_token', 'secret');
      await store.read('ha_token');
      await store.readAll();
      await store.delete('ha_token');
      await store.reconcileInstall(await SharedPreferences.getInstance());

      expect(
        storage.deleteAllCalls,
        0,
        reason:
            'Every method the store exposes, exercised end to end, and none '
            'of them may reach deleteAll on an install that has already been '
            'decided. Re-adding an ungated wipe fails here.',
      );
      expect(storage.writeCalls, ['ha_token']);
    });

    test(
      'a keychain that hangs is bounded by wipeTimeout',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        await expectLater(
          SecureSettingsStore(_HangingStorage()).reconcileInstall(prefs),
          completion(isFalse),
          reason:
              'deleteAll crosses a platform channel, and a channel with no '
              'handler never answers rather than failing — so the bound is the '
              'only thing that returns control to main().',
        );
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );
  });

  group('a fresh-install verdict outlives the session that took it', () {
    // Linux takes the verdict at launch and wipes at the keyring's first use.
    // Held only in memory, it was lost by any session that never opened the
    // keyring (locked, or no secret ever needed); the next launch had Terms
    // accepted and adopted the last install's credentials with no wipe.

    test(
      'a fresh launch persists it; an update or a decided one does not',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        var prefs = await SharedPreferences.getInstance();
        expect(await SecureSettingsStore.notePendingWipe(prefs), isTrue);
        expect(prefs.getBool(SecureSettingsStore.wipePendingKey), isTrue);

        for (final seeded in <Map<String, Object>>[
          {AppConstants.termsAcceptedKey: AppConstants.termsVersion},
          {SecureSettingsStore.freshInstallMarkerKey: true},
        ]) {
          SharedPreferences.setMockInitialValues(seeded);
          prefs = await SharedPreferences.getInstance();
          expect(await SecureSettingsStore.notePendingWipe(prefs), isFalse);
          expect(
            prefs.containsKey(SecureSettingsStore.wipePendingKey),
            isFalse,
            reason: '$seeded',
          );
        }
      },
    );

    test(
      'a pending verdict is carried out after the Terms are accepted',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        await SecureSettingsStore.notePendingWipe(prefs);
        // The session ends without the keyring; a later one accepts the gate.
        await prefs.setInt(
          AppConstants.termsAcceptedKey,
          AppConstants.termsVersion,
        );
        final storage = _WipingStorage({'ha_token': 'from the last install'});

        // No `fresh:` — a later launch has nothing in memory to pass.
        final wiped = await SecureSettingsStore(
          storage,
        ).reconcileInstall(prefs, timeout: null);

        expect(wiped, isTrue);
        expect(storage.deleteAllCalls, 1);
        expect(storage.values, isEmpty);
        expect(
          prefs.getBool(SecureSettingsStore.freshInstallMarkerKey),
          isTrue,
        );
        expect(prefs.containsKey(SecureSettingsStore.wipePendingKey), isFalse);
      },
    );

    test('a wipe that never finishes leaves the verdict pending', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      await SecureSettingsStore.notePendingWipe(prefs);
      unawaited(
        SecureSettingsStore(
          _HangingStorage(),
        ).reconcileInstall(prefs, fresh: true, timeout: null),
      );
      await pumpEventQueue();
      expect(
        prefs.containsKey(SecureSettingsStore.freshInstallMarkerKey),
        isFalse,
        reason:
            'Unbounded (the Linux gate) means nothing reached the keyring '
            'meanwhile, so retrying next launch cannot delete anything the '
            'user entered.',
      );
      expect(prefs.getBool(SecureSettingsStore.wipePendingKey), isTrue);
    });

    test('a marker left with a pending verdict wins, and tidies it', () async {
      SharedPreferences.setMockInitialValues({
        SecureSettingsStore.freshInstallMarkerKey: true,
        SecureSettingsStore.wipePendingKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final storage = _RecordingStorage();
      expect(
        await SecureSettingsStore(storage).reconcileInstall(prefs),
        isFalse,
      );
      expect(storage.deleteAllCalls, 0);
      expect(prefs.containsKey(SecureSettingsStore.wipePendingKey), isFalse);
    });

    test('a second process\'s launch snapshot does not wipe the first\'s '
        'credentials', () async {
      // Two instances started together on empty preferences (the Linux runner
      // now refuses a second instance, but this must hold without that). Each
      // holds its own cached SharedPreferences taken at launch: the shared
      // backing store, two caches.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefsA = await SharedPreferences.getInstance();
      final freshA = await SecureSettingsStore.notePendingWipe(prefsA);
      SharedPreferences.resetStatic();
      final prefsB = await SharedPreferences.getInstance();
      final freshB = await SecureSettingsStore.notePendingWipe(prefsB);
      expect(identical(prefsA, prefsB), isFalse);
      expect((freshA, freshB), (true, true));

      final keyring = _WipingStorage({'ha_token': 'from the last install'});
      // A reaches the keyring first: wipes, records, saves a credential.
      expect(
        await SecureSettingsStore(
          keyring,
        ).reconcileInstall(prefsA, fresh: freshA, timeout: null),
        isTrue,
      );
      await SecureSettingsStore(keyring).write('ha_token', 'new');

      // B, later, still holding its launch-time snapshot.
      expect(
        await SecureSettingsStore(
          keyring,
        ).reconcileInstall(prefsB, fresh: freshB, timeout: null),
        isFalse,
      );
      expect(keyring.deleteAllCalls, 1, reason: 'one wipe, not two');
      expect(keyring.values, {'ha_token': 'new'});
    });
  });
}

/// Records deleteAll(), readAll() and delete(); everything else is unused by
/// these tests.
class _RecordingStorage extends FlutterSecureStorage {
  _RecordingStorage() : super();
  int deleteAllCalls = 0;
  int readAllCalls = 0;
  final List<String> deleteCalls = [];
  final List<String> writeCalls = [];
  final Map<String, String> values = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    writeCalls.add(key);
    if (value != null) values[key] = value;
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => deleteCalls.add(key);

  @override
  Future<bool> containsKey({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values.containsKey(key);

  @override
  Future<Map<String, String>> readAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    readAllCalls++;
    return <String, String>{};
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => deleteAllCalls++;
}

/// The Android plugin's reset, as a read of one of [failing] sees it: the
/// call fails, the store is wiped, and the sentinel comes back as the value.
class _ResetOnReadStorage extends _RecordingStorage {
  _ResetOnReadStorage(this.failing, {this.once = false});
  final Set<String> failing;

  /// Fail each key's first read only, as one corrupted entry would.
  final bool once;

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (!failing.contains(key)) return values[key];
    if (once) failing.remove(key);
    values.clear();
    return SecureSettingsStore.androidResetSentinel;
  }
}

/// readAll as the Android plugin answers it after a reset: the method
/// channel returns the sentinel String and the plugin's own
/// `invokeMethod<Map>` cast throws.
class _ResetReadAllStorage extends FlutterSecureStorage {
  _ResetReadAllStorage() : super();

  @override
  Future<Map<String, String>> readAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => (_channelAnswer() as Map?)?.cast<String, String>() ?? {};

  /// What the method channel hands back for readAll after a reset.
  Object? _channelAnswer() => SecureSettingsStore.androidResetSentinel;
}

/// Never answers, like an unregistered platform channel.
class _HangingStorage extends FlutterSecureStorage {
  _HangingStorage() : super();

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) => Completer<void>().future;
}

class _ThrowingStorage extends FlutterSecureStorage {
  _ThrowingStorage() : super();

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw StateError('keychain unavailable');
}

/// A [_RecordingStorage] whose deleteAll really empties it.
class _WipingStorage extends _RecordingStorage {
  _WipingStorage([Map<String, String> initial = const {}]) {
    values.addAll(initial);
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    deleteAllCalls++;
    values.clear();
  }
}
