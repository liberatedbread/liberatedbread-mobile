// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import '../core/log.dart';
import 'keyring_probe.dart';
import 'settings_store.dart';

/// Which store a [KeyringFallbackSettingsStore] uses for a given probe
/// result. Only an unlocked keyring is used: a locked one prompts, and a
/// missing one prompts to create a keyring.
bool keyringUsable(KeyringState state) => state == KeyringState.unlocked;

/// [SettingsStore] for desktops where the system keyring may be locked or
/// missing (Linux).
///
/// Nothing touches the keyring until the first read or write, so first run
/// (the Terms screen, a Wi-Fi scan) is never stopped by an unlock dialog.
/// Then, ONCE per session, [probe] asks whether the keyring can be used
/// without prompting:
///
///   * usable — every call goes to the store [openSecure] returns. Values seen
///     are mirrored in memory, so if the keyring later fails (it was locked
///     mid-session, the daemon went away) or [opTimeout] passes, the session
///     carries on from memory instead of failing.
///   * not usable — an in-memory map for the rest of the session. Nothing
///     entered then is written in plaintext anywhere; asking to unlock the
///     keyring is what this avoids.
///
/// The switch to memory is one-way for the life of this store: a keyring
/// that is merely SLOW (the probe past its 2 s bound, or one call or the
/// first-use step past [opTimeout]) is treated as unusable until the app is
/// restarted. There is no retry, because a retry is a second chance to
/// prompt.
///
/// What the switch cannot do is cancel a keyring call already in flight.
/// The plugin offers no cancellation, so a write that timed out may still
/// land in the keyring later, and a credential entered before the switch can
/// outlive the session. Late answers are never allowed to change what this
/// session reads back (see [_mirror]), but the user-facing notice must not
/// promise that nothing was saved.
///
/// [sessionOnly] turns true when the session is running from memory, which
/// is what the app's one-line notice listens to.
///
/// [onSecureReady] runs once, against the secure store, before the first
/// call reaches it. It exists for the first-run wipe that [main] does at
/// startup everywhere else (see SecureSettingsStore.reconcileInstall). It is
/// a GATE, not a best-effort step with a deadline: no call reaches the secure
/// store until it has finished, however long that takes. If it outlasts
/// [opTimeout] the session falls back to memory instead — the secure store is
/// never handed out while a wipe it started could still be running, because
/// that wipe would erase whatever was written in the meantime.
class KeyringFallbackSettingsStore implements SettingsStore {
  final Future<KeyringState> Function() probe;
  final SettingsStore Function() openSecure;
  final Future<void> Function(SettingsStore secure)? onSecureReady;
  final Duration opTimeout;

  final Map<String, String> _memory = {};
  final ValueNotifier<bool> _sessionOnly = ValueNotifier(false);
  Future<SettingsStore?>? _backend;

  /// A logical clock over this session's writes and deletes, and the tick at
  /// which each key last changed. A keyring answer is mirrored into memory
  /// only for keys nothing has changed since the call that produced it was
  /// issued; see [_mirror].
  int _clock = 0;
  final Map<String, int> _changedAt = {};

  KeyringFallbackSettingsStore({
    required this.probe,
    required this.openSecure,
    this.onSecureReady,
    this.opTimeout = const Duration(seconds: 3),
  });

  /// The production wiring: the Secret Service probe in front of [secure].
  factory KeyringFallbackSettingsStore.linux({
    required SettingsStore Function() secure,
    Future<void> Function(SettingsStore secure)? onSecureReady,
  }) => KeyringFallbackSettingsStore(
    probe: probeSecretServiceKeyring,
    openSecure: secure,
    onSecureReady: onSecureReady,
  );

  /// True once this session's secrets live in memory only.
  ValueListenable<bool> get sessionOnly => _sessionOnly;

  Future<SettingsStore?> _select() => _backend ??= _open();

  Future<SettingsStore?> _open() async {
    final state = await probe();
    if (!keyringUsable(state)) {
      _fallBack('system keyring is ${state.name}');
      return null;
    }
    final secure = openSecure();
    final ready = onSecureReady;
    if (ready != null) {
      // ONE future, the step itself, which keeps running to its end whatever
      // happens here. The deadline decides only whether this session waits
      // for it; it never releases the secure store early. (An earlier version
      // timed the step out and then used the store anyway, so a wipe that
      // outlasted the deadline erased writes made after it.)
      final finished = Future.sync(() => ready(secure)).then<bool>(
        (_) => true,
        onError: (Object error, StackTrace stackTrace) {
          // It has stopped, so nothing it started is still running.
          Log.app.warning(
            'keyring first-use step failed; continuing',
            error: error,
            stackTrace: stackTrace,
          );
          return true;
        },
      );
      if (!await finished.timeout(opTimeout, onTimeout: () => false)) {
        _fallBack('keyring first-use step did not finish');
        return null;
      }
    }
    // A call that gave up waiting for this may have switched to memory
    // already; memory it is, then.
    return _sessionOnly.value ? null : secure;
  }

  void _fallBack(String why) {
    if (_sessionOnly.value) return;
    _backend = Future.value();
    _sessionOnly.value = true;
    Log.app.warning(
      '$why; credentials entered from now on are kept in memory until the '
      'app exits (a keyring write already in flight may still land)',
    );
  }

  /// [op] against the secure store when there is one, degrading to memory —
  /// once, for the rest of the session — when it fails the way a keyring
  /// does: a libsecret PlatformException, or no answer within [opTimeout].
  ///
  /// A timed-out [op] is not cancelled (it cannot be). Whatever it does when
  /// it finally finishes must go through [_mirror], which ignores it.
  Future<T> _run<T>(
    Future<T> Function(SettingsStore secure) op,
    T Function() fromMemory,
  ) async {
    final secure = await _select();
    if (secure == null || _sessionOnly.value) return fromMemory();
    try {
      return await op(secure).timeout(opTimeout);
    } on PlatformException catch (e) {
      _fallBack('system keyring failed (${e.message ?? e.code})');
    } on TimeoutException {
      _fallBack('system keyring did not answer');
    }
    return fromMemory();
  }

  void _changed(String key) => _changedAt[key] = ++_clock;

  /// Copy a keyring answer for [key], from a call issued at tick [since],
  /// into memory — unless it is stale. Stale means the session has switched
  /// to memory (memory is the truth now, and this answer may have arrived
  /// long after the call timed out), or [key] was written or deleted after
  /// the call was issued (memory holds the newer value).
  void _mirror(String key, String? value, int since) {
    if (_sessionOnly.value || (_changedAt[key] ?? 0) > since) return;
    value == null ? _memory.remove(key) : _memory[key] = value;
  }

  @override
  Future<String?> read(String key) {
    final since = _clock;
    return _run((secure) async {
      final value = await secure.read(key);
      _mirror(key, value, since);
      return value;
    }, () => _memory[key]);
  }

  @override
  Future<void> write(String key, String value) {
    _changed(key);
    _memory[key] = value;
    return _run((secure) => secure.write(key, value), () {});
  }

  @override
  Future<void> delete(String key) {
    _changed(key);
    _memory.remove(key);
    return _run((secure) => secure.delete(key), () {});
  }

  @override
  Future<Map<String, String>> readAll() {
    final since = _clock;
    return _run((secure) async {
      final all = await secure.readAll();
      for (final key in {..._memory.keys, ...all.keys}) {
        _mirror(key, all[key], since);
      }
      return all;
    }, () => Map.of(_memory));
  }
}
