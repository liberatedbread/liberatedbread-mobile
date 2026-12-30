// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/log.dart';

/// What the desktop secret service (GNOME Keyring, KWallet's Secret Service
/// bridge, KeePassXC…) can offer this session, asked WITHOUT prompting.
enum KeyringState {
  /// The default collection exists and is unlocked: flutter_secure_storage
  /// can read and write it without any dialog.
  unlocked,

  /// The default collection exists but is locked. Touching it through
  /// flutter_secure_storage pops the desktop's unlock dialog.
  locked,

  /// No secret service answered, there is no default collection, or the probe
  /// did not finish in time.
  unavailable,
}

const _secretsBus = 'org.freedesktop.secrets';
const _serviceInterface = 'org.freedesktop.Secret.Service';
const _collectionInterface = 'org.freedesktop.Secret.Collection';

/// Ask the Secret Service whether its default collection is unlocked.
///
/// flutter_secure_storage_linux (1.2.x) takes no options at all, and before
/// every read it writes a dummy "FlutterSecureStorage Control" item into the
/// default collection to force it open (its `warmupKeyring`). On a locked
/// keyring that write raises the desktop's unlock dialog and blocks the
/// platform thread until someone answers it — the prompt that interrupted
/// first run twice. The plugin cannot be told not to, so the app asks first:
/// resolving an alias and reading a property never prompt.
///
/// One attempt, bounded by [timeout]. A missing or slow session bus, or a
/// keyring daemon being auto-started that cannot answer in time, all read as
/// [KeyringState.unavailable]; the caller carries on either way.
///
/// [client] is for tests; by default the session bus is opened and closed
/// here.
Future<KeyringState> probeSecretServiceKeyring({
  DBusClient? client,
  Duration timeout = const Duration(seconds: 2),
}) async {
  final bus = client ?? DBusClient.session(introspectable: false);
  try {
    return await _probe(bus).timeout(timeout);
  } catch (error) {
    Log.app.info('secret service probe: unavailable ($error)');
    return KeyringState.unavailable;
  } finally {
    if (client == null) unawaited(bus.close().catchError((Object _) {}));
  }
}

Future<KeyringState> _probe(DBusClient bus) async {
  final service = DBusRemoteObject(
    bus,
    name: _secretsBus,
    path: DBusObjectPath('/org/freedesktop/secrets'),
  );
  final alias = await service.callMethod(_serviceInterface, 'ReadAlias', [
    const DBusString('default'),
  ], replySignature: DBusSignature('o'));
  final path = alias.returnValues.single.asObjectPath();
  // The spec's "no such alias": there is no default keyring yet, and writing
  // to one would have the desktop prompt for a new keyring password.
  if (path.value == '/') return KeyringState.unavailable;
  final collection = DBusRemoteObject(bus, name: _secretsBus, path: path);
  final locked = await collection.getProperty(
    _collectionInterface,
    'Locked',
    signature: DBusSignature('b'),
  );
  return locked.asBoolean() ? KeyringState.locked : KeyringState.unlocked;
}
