// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/services/keyring_fallback_settings_store.dart';
import 'package:liberated_bread_mobile/services/secure_settings_store.dart';
import 'package:liberated_bread_mobile/services/keyring_probe.dart';
import 'package:liberated_bread_mobile/services/settings_store.dart';

import '../fakes/in_memory_settings_store.dart';

/// A keyring that fails the way libsecret does once it cannot be unlocked.
class _LockedOnUse extends InMemorySettingsStore {
  bool locked = false;
  int calls = 0;

  _LockedOnUse([super.initial]);

  Future<void> _check() async {
    calls++;
    if (locked) {
      throw PlatformException(
        code: 'Libsecret error',
        message: 'Failed to unlock the keyring',
      );
    }
  }

  @override
  Future<String?> read(String key) async {
    await _check();
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    await _check();
    return super.write(key, value);
  }

  @override
  Future<Map<String, String>> readAll() async {
    await _check();
    return super.readAll();
  }
}

void main() {
  group('settingsStoreProvider', () {
    // flutter_test_config.dart turns the keyring check off for every test;
    // these put the shipped default back to prove what the app gets.
    tearDown(() => debugUseKeyringFallback = false);

    test('on Linux, the store sits behind the keyring check', () {
      debugUseKeyringFallback = null;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(settingsStoreProvider),
        Platform.isLinux
            ? isA<KeyringFallbackSettingsStore>()
            : isA<SecureSettingsStore>(),
      );
    });

    test('the test hook can take either path', () {
      for (final (fallback, matcher) in [
        (true, isA<KeyringFallbackSettingsStore>()),
        (false, isA<SecureSettingsStore>()),
      ]) {
        debugUseKeyringFallback = fallback;
        final container = ProviderContainer();
        expect(container.read(settingsStoreProvider), matcher);
        container.dispose();
      }
    });
  });

  group('keyringUsable', () {
    test('only an unlocked keyring is used', () {
      expect(keyringUsable(KeyringState.unlocked), isTrue);
      expect(keyringUsable(KeyringState.locked), isFalse);
      expect(keyringUsable(KeyringState.unavailable), isFalse);
    });
  });

  group('KeyringFallbackSettingsStore', () {
    test('touches nothing until the first call', () async {
      var probes = 0;
      var opened = 0;
      KeyringFallbackSettingsStore(
        probe: () async {
          probes++;
          return KeyringState.unlocked;
        },
        openSecure: () {
          opened++;
          return InMemorySettingsStore();
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect((probes, opened), (0, 0));
    });

    test('an unlocked keyring is the store, probed once', () async {
      var probes = 0;
      final secure = InMemorySettingsStore({'ha_token': 't'});
      final store = KeyringFallbackSettingsStore(
        probe: () async {
          probes++;
          return KeyringState.unlocked;
        },
        openSecure: () => secure,
      );
      expect(await store.read('ha_token'), 't');
      await store.write('ha_url', 'http://ha.local:8123');
      expect(secure.values['ha_url'], 'http://ha.local:8123');
      expect(await store.readAll(), hasLength(2));
      expect(probes, 1);
      expect(store.sessionOnly.value, isFalse);
    });

    for (final state in [KeyringState.locked, KeyringState.unavailable]) {
      test('a ${state.name} keyring is never opened; memory instead', () async {
        var opened = false;
        final store = KeyringFallbackSettingsStore(
          probe: () async => state,
          openSecure: () {
            opened = true;
            return InMemorySettingsStore();
          },
        );
        expect(await store.read('ha_token'), isNull);
        expect(store.sessionOnly.value, isTrue);
        await store.write('ha_token', 'secret');
        expect(await store.read('ha_token'), 'secret');
        expect(await store.readAll(), {'ha_token': 'secret'});
        await store.delete('ha_token');
        expect(await store.read('ha_token'), isNull);
        expect(opened, isFalse, reason: 'opening it is what prompts');
      });
    }

    test('a keyring failing mid-session degrades to memory, once', () async {
      final secure = _LockedOnUse({'ha_token': 't'});
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.unlocked,
        openSecure: () => secure,
      );
      expect(await store.read('ha_token'), 't');
      secure.locked = true;
      // Still answers, from what this session has already seen.
      expect(await store.read('ha_token'), 't');
      expect(store.sessionOnly.value, isTrue);
      final callsAtFallback = secure.calls;
      await store.write('ha_url', 'http://ha.local:8123');
      expect(await store.readAll(), {
        'ha_token': 't',
        'ha_url': 'http://ha.local:8123',
      });
      expect(secure.calls, callsAtFallback, reason: 'no retry, no prompt');
    });

    test('a keyring that never answers is given up on', () async {
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.unlocked,
        openSecure: () => _HangingStore(),
        opTimeout: const Duration(milliseconds: 20),
      );
      expect(await store.read('k'), isNull);
      expect(store.sessionOnly.value, isTrue);
    });

    test('the first-use step runs once, before the first read', () async {
      final secure = InMemorySettingsStore({'stale': 'from a past install'});
      var ran = 0;
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.unlocked,
        openSecure: () => secure,
        onSecureReady: (s) async {
          ran++;
          await s.delete('stale');
        },
      );
      expect(await store.read('stale'), isNull);
      await store.readAll();
      expect(ran, 1);
    });

    test('the first-use step is skipped with a locked keyring', () async {
      var ran = false;
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.locked,
        openSecure: InMemorySettingsStore.new,
        onSecureReady: (_) async => ran = true,
      );
      await store.read('k');
      expect(ran, isFalse);
    });
  });

  group('late keyring answers never change what the session reads', () {
    // A timed-out call cannot be cancelled: the plugin has no way to, so it
    // carries on and finishes whenever the keyring gets round to it. Before
    // this, a read that finished late rewrote memory with whatever the
    // keyring held when it was issued, so the credential the user had just
    // entered was replaced by the old one on the next read.
    test('a read that timed out cannot overwrite a newer write', () async {
      final secure = _HeldStore({'ha_token': 'old'})..holding.add('read');
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.unlocked,
        openSecure: () => secure,
        opTimeout: const Duration(milliseconds: 20),
      );
      expect(await store.read('ha_token'), isNull);
      expect(store.sessionOnly.value, isTrue);
      await store.write('ha_token', 'new');

      await secure.release();
      expect(await store.read('ha_token'), 'new');
      expect(await store.readAll(), {'ha_token': 'new'});
    });

    test('a readAll that timed out cannot replace the map', () async {
      final secure = _HeldStore({'ha_token': 'old'})..holding.add('readAll');
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.unlocked,
        openSecure: () => secure,
        opTimeout: const Duration(milliseconds: 20),
      );
      expect(await store.readAll(), isEmpty);
      await store.write('ha_url', 'http://ha.local:8123');

      await secure.release();
      expect(await store.readAll(), {'ha_url': 'http://ha.local:8123'});
      expect(await store.read('ha_token'), isNull);
    });

    test('a read in flight does not undo a write made meanwhile', () async {
      // Before any switch to memory: the mirror must not take the older
      // answer either, or a later fallback serves it.
      final secure = _HeldStore({'ha_token': 'old'})..holding.add('read');
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.unlocked,
        openSecure: () => secure,
      );
      final inFlight = store.read('ha_token');
      await pumpEventQueue();
      await store.write('ha_token', 'new');
      await secure.release();
      expect(await inFlight, 'old', reason: 'what the keyring said then');

      secure.locked = true;
      expect(await store.read('ha_token'), 'new');
      expect(store.sessionOnly.value, isTrue);
    });

    test('a write that timed out may still land; the session keeps its '
        'own value', () async {
      final secure = _HeldStore()..holding.add('write');
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.unlocked,
        openSecure: () => secure,
        opTimeout: const Duration(milliseconds: 20),
      );
      await store.write('ha_token', 'a');
      expect(store.sessionOnly.value, isTrue);
      await store.write('ha_token', 'b');

      await secure.release();
      expect(
        secure.values['ha_token'],
        'a',
        reason:
            'Nothing can stop a write already sent. That is why the notice '
            'says logins "may not be remembered" rather than promising they '
            'last only until the app closes.',
      );
      expect(await store.read('ha_token'), 'b');
      expect(secure.events, ['write ha_token'], reason: 'b went to memory');
    });
  });

  group('the first-use step gates the keyring for as long as it runs', () {
    // The step is the first-run wipe. It used to be given 3 s and then the
    // store was handed out regardless, while the wipe itself was allowed 5 s:
    // deleteAll started -> read -> write -> deleteAll finished, and the write
    // was gone. Whether the native side would serialise those is beside the
    // point; this contract must not depend on it.
    Future<void> Function(SettingsStore) wipeHeldBy(
      _HeldStore secure,
      Completer<void> gate,
    ) => (_) async {
      secure.events.add('wipe started');
      await gate.future;
      secure.values.clear();
      secure.events.add('wipe finished');
    };

    test(
      'a step that outlasts the deadline never releases the store',
      () async {
        final secure = _HeldStore({'ha_token': 'stale'});
        final gate = Completer<void>();
        final store = KeyringFallbackSettingsStore(
          probe: () async => KeyringState.unlocked,
          openSecure: () => secure,
          onSecureReady: wipeHeldBy(secure, gate),
          opTimeout: const Duration(milliseconds: 20),
        );
        final early = store.read('ha_token');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        final later = store.write('ha_token', 'new');
        // From memory, which by now holds the later write; never the
        // keyring's pre-wipe value.
        expect(await early, isNot('stale'));
        await later;
        expect(store.sessionOnly.value, isTrue);
        await store.write('ha_url', 'http://ha.local:8123');

        gate.complete();
        await pumpEventQueue();
        expect(
          secure.events,
          ['wipe started', 'wipe finished'],
          reason: 'no call may reach the keyring while its wipe can still run',
        );
        expect(await store.read('ha_token'), 'new');
        expect(secure.events, hasLength(2), reason: 'and none after, either');
      },
    );

    test('a step that finishes in time comes before every call', () async {
      final secure = _HeldStore({'ha_token': 'stale'});
      final gate = Completer<void>();
      final store = KeyringFallbackSettingsStore(
        probe: () async => KeyringState.unlocked,
        openSecure: () => secure,
        onSecureReady: wipeHeldBy(secure, gate),
        opTimeout: const Duration(seconds: 5),
      );
      final read = store.read('ha_token');
      final write = store.write('ha_url', 'http://ha.local:8123');
      await pumpEventQueue();
      gate.complete();
      expect(await read, isNull, reason: 'wiped first');
      await write;
      expect(secure.events, [
        'wipe started',
        'wipe finished',
        'read ha_token',
        'write ha_url',
      ]);
      expect(secure.values, {'ha_url': 'http://ha.local:8123'});
      expect(store.sessionOnly.value, isFalse);
    });
  });

  group('probeSecretServiceKeyring', () {
    late DBusServer server;
    late DBusAddress address;
    final clients = <DBusClient>[];

    setUp(() async {
      server = DBusServer();
      address = await server.listenAddress(
        DBusAddress.unix(dir: Directory.systemTemp),
      );
    });

    tearDown(() async {
      for (final c in clients) {
        await c.close();
      }
      clients.clear();
      await server.close();
    });

    DBusClient client() {
      final c = DBusClient(address);
      clients.add(c);
      return c;
    }

    Future<void> serve({required String alias, bool locked = false}) async {
      final service = client();
      await service.requestName('org.freedesktop.secrets');
      await service.registerObject(_FakeSecretService(alias));
      await service.registerObject(
        _FakeCollection(
          DBusObjectPath('/org/freedesktop/secrets/collection/login'),
          locked,
        ),
      );
    }

    test('an unlocked default collection', () async {
      await serve(alias: '/org/freedesktop/secrets/collection/login');
      expect(
        await probeSecretServiceKeyring(client: client()),
        KeyringState.unlocked,
      );
    });

    test('a locked default collection', () async {
      await serve(
        alias: '/org/freedesktop/secrets/collection/login',
        locked: true,
      );
      expect(
        await probeSecretServiceKeyring(client: client()),
        KeyringState.locked,
      );
    });

    test('no default collection', () async {
      await serve(alias: '/');
      expect(
        await probeSecretServiceKeyring(client: client()),
        KeyringState.unavailable,
      );
    });

    test('no secret service on the bus', () async {
      expect(
        await probeSecretServiceKeyring(
          client: client(),
          timeout: const Duration(seconds: 1),
        ),
        KeyringState.unavailable,
      );
    });

    test('no bus at all', () async {
      final nowhere = DBusClient(
        DBusAddress.unix(path: '${Directory.systemTemp.path}/no-such-bus'),
      );
      clients.add(nowhere);
      expect(
        await probeSecretServiceKeyring(client: nowhere),
        KeyringState.unavailable,
      );
    });
  });
}

class _HangingStore extends InMemorySettingsStore {
  @override
  Future<String?> read(String key) => Completer<String?>().future;
}

class _FakeSecretService extends DBusObject {
  final String alias;

  _FakeSecretService(this.alias)
    : super(DBusObjectPath('/org/freedesktop/secrets'));

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface == 'org.freedesktop.Secret.Service' &&
        call.name == 'ReadAlias') {
      return DBusMethodSuccessResponse([DBusObjectPath(alias)]);
    }
    return DBusMethodErrorResponse.unknownMethod();
  }
}

class _FakeCollection extends DBusObject {
  final bool locked;

  _FakeCollection(super.path, this.locked);

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    if (interface == 'org.freedesktop.Secret.Collection' && name == 'Locked') {
      return DBusGetPropertyResponse(DBusBoolean(locked));
    }
    return DBusMethodErrorResponse.unknownProperty();
  }
}

/// A keyring whose answers arrive when the test says so. A held call sees
/// the store as it was when the call was issued (a read answers with the
/// value then) and takes effect when released (a write lands then) — the
/// shape of a D-Bus round trip that is slow, not lost.
class _HeldStore extends InMemorySettingsStore {
  _HeldStore([super.initial]);

  /// Which operations ('read', 'readAll', 'write', 'delete') are held.
  final Set<String> holding = {};
  final List<String> events = [];
  bool locked = false;
  final List<Completer<void>> _held = [];

  Future<void> _enter(String op, String event) async {
    if (locked) {
      throw PlatformException(code: 'Libsecret error', message: 'locked');
    }
    events.add(event);
    if (!holding.contains(op)) return;
    final c = Completer<void>();
    _held.add(c);
    await c.future;
  }

  /// Let every held call finish, and wait for what they set off.
  Future<void> release() async {
    holding.clear();
    for (final c in _held) {
      c.complete();
    }
    _held.clear();
    await pumpEventQueue();
  }

  @override
  Future<String?> read(String key) async {
    final value = values[key];
    await _enter('read', 'read $key');
    return value;
  }

  @override
  Future<Map<String, String>> readAll() async {
    final snapshot = Map.of(values);
    await _enter('readAll', 'readAll');
    return snapshot;
  }

  @override
  Future<void> write(String key, String value) async {
    await _enter('write', 'write $key');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    await _enter('delete', 'delete $key');
    values.remove(key);
  }
}
