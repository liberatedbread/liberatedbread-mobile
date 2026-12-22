// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../core/log.dart';
import 'eufy_cloud_service.dart' show EufyAccount, EufyDevice;
import 'settings_store.dart';

/// One eufyMake printer's local keys, as a sign-in handed them over.
///
/// These are what let the app drive the printer without the cloud ever again:
/// [secretKey] decrypts the local MQTT channel and [dskKey] logs in the P2P
/// tunnel. Unlike a Roomba password they are not forever — [dskKey] carries an
/// expiry and the account can roll them — but while valid they are full local
/// control, so they are passwords, not ids.
class EufyCredentials {
  /// The printer's station serial: its stable identity and store key.
  final String stationSn;

  /// The MQTT payload key (AES-CBC under eufyMake's fixed IV). Hex.
  final String secretKey;

  /// The ThroughTek P2P login key (DSK), when the account had one to give.
  final String? dskKey;

  /// The ThroughTek P2P device id.
  final String? p2pDid;

  final String? name;
  final String? model;
  final String? sku;

  const EufyCredentials({
    required this.stationSn,
    required this.secretKey,
    this.dskKey,
    this.p2pDid,
    this.name,
    this.model,
    this.sku,
  });
}

/// What a eufyMake sign-in yields at the account level: the id the local MQTT
/// channel logs in with, and the email it uses as the MQTT password.
class EufyAccountSecrets {
  /// MQTT username is `eufy_` + this.
  final String userId;

  /// MQTT password is the account email.
  final String email;

  const EufyAccountSecrets({required this.userId, required this.email});
}

/// Everything the app remembers from a eufyMake sign-in, keyed by station
/// serial — never by address, for the reason the Roomba store is keyed by
/// BLID: the IP is a DHCP lease, the serial is the printer.
///
/// Backed by [SettingsStore], so production writes land in the platform
/// keychain/keystore and tests inject an in-memory fake.
class EufyCredentialStore {
  final SettingsStore _store;

  EufyCredentialStore(this._store);

  /// `eufy.<field>` for the account, `eufy.<serial>.<field>` for a printer.
  /// The one reserved serial is [_accountScope], which no real serial is.
  static const _accountScope = 'account';

  static String _accountKey(String field) => 'eufy.$_accountScope.$field';
  static String _deviceKey(String sn, String field) => 'eufy.$sn.$field';

  static const _deviceFields = [
    'secret_key',
    'dsk_key',
    'p2p_did',
    'name',
    'model',
    'sku',
  ];
  static const _accountFields = ['user_id', 'email'];

  /// Save a whole sign-in: the account secrets and every printer on it.
  ///
  /// A printer already stored keeps anything the sign-in did not mention,
  /// because [_writeIfPresent] writes only non-empty fields — the same reason
  /// the Roomba store can re-run an account fetch without losing a robot's
  /// local address.
  Future<void> save(EufyAccount account) async {
    Log.registerSecret(account.email);
    await _store.write(_accountKey('user_id'), account.userId);
    await _writeIfPresent(_accountKey('email'), account.email);
    for (final device in account.devices) {
      await saveDevice(device);
    }
  }

  Future<void> saveDevice(EufyDevice device) async {
    Log.registerSecret(device.secretKey);
    Log.registerSecret(device.dskKey);
    final sn = device.stationSn;
    await _writeIfPresent(_deviceKey(sn, 'secret_key'), device.secretKey);
    await _writeIfPresent(_deviceKey(sn, 'dsk_key'), device.dskKey);
    await _writeIfPresent(_deviceKey(sn, 'p2p_did'), device.p2pDid);
    await _writeIfPresent(_deviceKey(sn, 'name'), device.name);
    await _writeIfPresent(_deviceKey(sn, 'model'), device.model);
    await _writeIfPresent(_deviceKey(sn, 'sku'), device.sku);
  }

  /// The account secrets, or null when none are stored.
  Future<EufyAccountSecrets?> account() async {
    final userId = await _store.read(_accountKey('user_id'));
    if (userId == null || userId.isEmpty) return null;
    final email = await _store.read(_accountKey('email'));
    Log.registerSecret(email);
    return EufyAccountSecrets(userId: userId, email: email ?? '');
  }

  /// One printer's stored keys, or null when its MQTT key is absent — without
  /// that key there is nothing to drive it with.
  Future<EufyCredentials?> credentials(String stationSn) async {
    final secret = await _store.read(_deviceKey(stationSn, 'secret_key'));
    Log.registerSecret(secret);
    if (secret == null || secret.isEmpty) return null;
    final dsk = await _store.read(_deviceKey(stationSn, 'dsk_key'));
    Log.registerSecret(dsk);
    return EufyCredentials(
      stationSn: stationSn,
      secretKey: secret,
      dskKey: dsk,
      p2pDid: await _store.read(_deviceKey(stationSn, 'p2p_did')),
      name: await _store.read(_deviceKey(stationSn, 'name')),
      model: await _store.read(_deviceKey(stationSn, 'model')),
      sku: await _store.read(_deviceKey(stationSn, 'sku')),
    );
  }

  /// The serials of every stored printer, read out of the store's own keys so
  /// a later session can list them without the account.
  Future<List<String>> stationSerials() async {
    final all = await _store.readAll();
    final serials = <String>{};
    for (final key in all.keys) {
      final parts = key.split('.');
      // eufy.<serial>.<field>, with <serial> not the account scope.
      if (parts.length == 3 &&
          parts[0] == 'eufy' &&
          parts[1] != _accountScope) {
        serials.add(parts[1]);
      }
    }
    final sorted = serials.toList()..sort();
    return sorted;
  }

  Future<void> _writeIfPresent(String key, String? value) async {
    if (value == null || value.isEmpty) return;
    await _store.write(key, value);
  }

  /// Forget one printer's keys.
  Future<void> forgetDevice(String stationSn) async {
    for (final field in _deviceFields) {
      await _store.delete(_deviceKey(stationSn, field));
    }
  }

  /// Forget everything from the sign-in: every printer and the account secrets.
  ///
  /// Nothing changes on eufyMake's side — the keys keep working for anyone who
  /// still holds them until the account rolls them — so this is a local wipe,
  /// worth saying out loud to anyone passing a printer on.
  Future<void> forgetAll() async {
    for (final sn in await stationSerials()) {
      await forgetDevice(sn);
    }
    for (final field in _accountFields) {
      await _store.delete(_accountKey(field));
    }
  }
}
