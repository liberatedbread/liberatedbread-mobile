// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../core/log.dart';
import 'eufy_cloud_service.dart';
import 'settings_store.dart';

/// Everything the app remembers from a eufyMake sign-in, keyed by station
/// serial — never by address, for the reason the Roomba store is keyed by
/// BLID: the IP is a DHCP lease, the serial is the printer.
///
/// Backed by [SettingsStore], so production writes land in the platform
/// keychain/keystore and tests inject an in-memory fake.
class EufyCredentialStore {
  final SettingsStore _store;

  EufyCredentialStore(this._store);

  /// `eufy.account.<field>` for the account, `eufy.<serial>.<field>` for a
  /// printer. No real serial is [_accountScope].
  static const _accountScope = 'account';

  static String _key(String scope, String field) => 'eufy.$scope.$field';

  /// Save a whole sign-in: the account secrets and every printer on it. A
  /// different account replaces the last one, printers and all: they only
  /// answer to the account they belong to.
  Future<void> save(EufyAccount account) async {
    Log.registerSecret(account.email);
    final before = await _store.read(_key(_accountScope, 'user_id'));
    if (before != null && before != account.userId) await forgetAll();
    await _write(_accountScope, {
      'user_id': account.userId,
      'email': account.email,
      'broker': account.broker,
    });
    for (final device in account.devices) {
      await saveDevice(device);
    }
  }

  Future<void> saveDevice(EufyDevice device) async {
    _registerSecrets(device);
    await _write(device.stationSn, {
      'secret_key': device.secretKey,
      'dsk_key': device.dskKey,
      'dsk_expiration': device.dskExpiration,
      'p2p_did': device.p2pDid,
      'p2p_license': device.p2pLicense,
      'p2p_conn': device.p2pConn,
      'app_conn': device.appConn,
      'address': device.address,
      'name': device.name,
      'model': device.model,
      'sku': device.sku,
    });
  }

  /// Remember where the printer [stationSn] was found, for a network that does
  /// not pass a broadcast on. One that was forgotten stays so.
  Future<void> foundAt(String stationSn, String address) async {
    if (await credentials(stationSn) == null) return;
    await _write(stationSn, {'address': address});
  }

  /// Only what there is: a printer already stored keeps anything this sign-in
  /// did not mention.
  Future<void> _write(String scope, Map<String, String?> fields) async {
    for (final MapEntry(key: field, :value) in fields.entries) {
      if (value == null || value.isEmpty) continue;
      await _store.write(_key(scope, field), value);
    }
  }

  static void _registerSecrets(EufyDevice device) => [
    device.secretKey,
    device.dskKey,
    device.p2pLicense,
    device.p2pConn,
    device.appConn,
  ].forEach(Log.registerSecret);

  /// The sign-in as it was saved, or null when there is none.
  Future<EufyAccount?> account() async {
    Future<String?> read(String field) =>
        _store.read(_key(_accountScope, field));
    final userId = await read('user_id');
    if (userId == null || userId.isEmpty) return null;
    final email = await read('email') ?? '';
    Log.registerSecret(email);
    return EufyAccount(
      userId: userId,
      email: email,
      // Not in a sign-in saved before the app talked to a broker.
      broker: await read('broker') ?? EufyCloudService.brokerFor(''),
      devices: [
        for (final sn in await stationSerials()) ?await credentials(sn),
      ],
    );
  }

  /// One printer's stored keys, or null when it has neither an MQTT key nor a
  /// P2P id: without one of them there is no way to it. None of this asks the
  /// cloud anything, so it is as good on a day the cloud is away.
  Future<EufyDevice?> credentials(String stationSn) async {
    Future<String?> read(String field) => _store.read(_key(stationSn, field));
    final secretKey = await read('secret_key');
    final p2pDid = await read('p2p_did');
    if (secretKey == null && p2pDid == null) return null;
    final device = EufyDevice(
      stationSn: stationSn,
      secretKey: secretKey,
      dskKey: await read('dsk_key'),
      dskExpiration: await read('dsk_expiration'),
      p2pDid: p2pDid,
      p2pLicense: await read('p2p_license'),
      p2pConn: await read('p2p_conn'),
      appConn: await read('app_conn'),
      address: await read('address'),
      name: await read('name'),
      model: await read('model'),
      sku: await read('sku'),
    );
    _registerSecrets(device);
    return device;
  }

  /// The serials of every stored printer, read out of the store's own keys so
  /// a later session can list them without the account.
  Future<List<String>> stationSerials() async => {
    for (final key in (await _store.readAll()).keys)
      if (key.split('.') case [
        'eufy',
        final serial,
        _,
      ] when serial != _accountScope)
        serial,
  }.toList()..sort();

  /// Forget one printer's keys.
  Future<void> forgetDevice(String stationSn) => _forget('eufy.$stationSn.');

  /// Forget everything from the sign-in: every printer and the account secrets.
  ///
  /// Nothing changes on eufyMake's side — the keys keep working for anyone who
  /// still holds them until the account rolls them — so this is a local wipe,
  /// worth saying out loud to anyone passing a printer on.
  Future<void> forgetAll() => _forget('eufy.');

  Future<void> _forget(String prefix) async {
    for (final key in (await _store.readAll()).keys.toList()) {
      if (key.startsWith(prefix)) await _store.delete(key);
    }
  }
}
