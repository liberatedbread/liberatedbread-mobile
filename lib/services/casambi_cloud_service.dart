// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/error_text.dart';
import '../core/log.dart';
import 'casambi_network_store.dart';

/// Reads a Casambi network's key and its list of lights from Casambi's own
/// API, using the network's password, and then gets out of the way.
///
/// There is no local way to get a first key: the lights only accept one, and
/// Casambi hands it out (the specs' `protocol_details.cloud_provisioning`).
/// Once it is in the keychain every command goes straight to the lights.
///
/// The password is passed in, used for one request, and never written
/// anywhere.
///
/// The routes are the specs'. Where the reply keeps each field is not in
/// them; it is read from the two public clients they pin (casambi-bt and
/// casambi-classic-ble). None of this has been tried on a real network.
class CasambiCloudService {
  final http.Client _client;

  CasambiCloudService({http.Client? client})
    : _client = client ?? http.Client();

  static const String host = 'api.casambi.com';
  static const timeout = Duration(seconds: 20);

  /// What the network's owner sees this app listed as.
  static const deviceName = 'Liberated Bread';

  /// The network advertised as [networkId]: 12 hex digits, however they are
  /// written.
  Future<CasambiNetwork> fetchNetwork({
    required String networkId,
    required String password,
  }) async {
    final uuid = casambiAddress(networkId.trim());
    if (uuid == null) {
      throw const CasambiAccountException(
        'A network ID is 12 letters and digits, 0-9 and a-f.',
      );
    }
    final found = await _ask(
      () => _client.get(Uri.https(host, '/network/uuid/$uuid')),
      refused: 'Casambi does not know a network with that ID.',
    );
    final id = found['id'];
    // It goes into the next two paths.
    if (id is! String || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw const CasambiAccountException(_unexpected);
    }

    final signedIn = await _ask(
      () => _client.post(
        Uri.https(host, '/network/$id/session'),
        headers: _json,
        body: jsonEncode({'password': password, 'deviceName': deviceName}),
      ),
      refused: 'Casambi did not accept that password for this network.',
    );
    final session = signedIn['session'];
    if (session is! String || session.isEmpty) {
      throw const CasambiAccountException(_unexpected);
    }
    Log.registerSecret(session);

    final document = await _ask(
      () => _client.put(
        Uri.https(host, '/network/$id/'),
        headers: {..._json, 'X-Casambi-Session': session},
        body: jsonEncode({
          'formatVersion': 1,
          'deviceName': deviceName,
          // Nothing is cached, so ask for everything.
          'revision': 0,
        }),
      ),
      refused: 'Casambi would not hand over this network.',
    );
    return parseNetwork(uuid, document['network']);
  }

  static const _json = {'Content-Type': 'application/json'};
  static const _unexpected =
      'Casambi answered in a way this app does not understand.';

  /// The parts of a network document this app uses.
  static CasambiNetwork parseNetwork(String networkId, Object? network) {
    if (network is! Map) throw const CasambiAccountException(_unexpected);
    final (key, keyId) =
        _evolutionKey(network['keyStore']) ??
        _classicKey(network) ??
        (throw const CasambiAccountException(
          'Casambi did not hand over a key for this network. Its owner may '
          'have turned sharing off.',
        ));
    Log.registerSecret(key);

    List<Map<Object?, Object?>> list(Object? value) => [
      if (value is List) ...value.whereType<Map<Object?, Object?>>(),
    ];
    CasambiTarget? target(CasambiTargetKind kind, Object? id, Object? name) {
      if (id is! int || id < 1 || id > 255) return null;
      final label = name is String ? name.trim() : '';
      return CasambiTarget(
        kind,
        id,
        label.isEmpty ? '${_kindName(kind)} $id' : label,
      );
    }

    final units = list(network['units']);
    final grid = network['grid'];
    final name = network['name'];
    return CasambiNetwork(
      id: networkId,
      key: key,
      keyId: keyId,
      name: name is String && name.trim().isNotEmpty ? name.trim() : null,
      targets: [
        for (final cell in list(grid is Map ? grid['cells'] : null))
          if (cell['type'] == 2)
            ?target(CasambiTargetKind.group, cell['groupID'], cell['name']),
        for (final unit in units)
          ?target(CasambiTargetKind.unit, unit['deviceID'], unit['name']),
        for (final scene in list(network['scenes']))
          ?target(CasambiTargetKind.scene, scene['sceneID'], scene['name']),
      ],
      members: [
        for (final unit in units)
          if (unit['address'] case final String address)
            ?casambiAddress(address),
      ],
    );
  }

  static String _kindName(CasambiTargetKind kind) => switch (kind) {
    CasambiTargetKind.network => 'Network',
    CasambiTargetKind.unit => 'Light',
    CasambiTargetKind.group => 'Group',
    CasambiTargetKind.scene => 'Scene',
  };

  /// The key with the most rights, and the first of those that tie.
  static (String, int)? _evolutionKey(Object? keyStore) {
    final keys = keyStore is Map ? keyStore['keys'] : null;
    if (keys is! List) return null;
    (String, int)? best;
    var bestRole = -1;
    for (final entry in keys.whereType<Map<Object?, Object?>>()) {
      final (key, id, role) = (entry['key'], entry['id'], entry['role']);
      if (key is! String || !CasambiNetwork.isValidKey(key)) continue;
      if (id is! int || id < 0 || id > 255 || role is! int) continue;
      if (role > bestRole) {
        bestRole = role;
        best = (key, id);
      }
    }
    return best;
  }

  /// A Classic network's visitor key. The manager's signs differently and is
  /// for running the network, which this app does not do.
  static (String, int)? _classicKey(Map<Object?, Object?> network) {
    final key = network['visitorKey'];
    return key is String && CasambiNetwork.isValidKey(key) ? (key, 0) : null;
  }

  Future<Map<String, Object?>> _ask(
    Future<http.Response> Function() request, {
    required String refused,
  }) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on UserFacingException {
      // It has its own words for why.
      rethrow;
    } catch (e) {
      Log.net.debug('Casambi request failed: ${e.runtimeType}');
      throw const CasambiAccountException(
        'Could not reach Casambi. Check the phone\'s internet connection.',
      );
    }
    if (response.statusCode >= 500) {
      throw const CasambiAccountException(
        'Casambi is having trouble. Try again later.',
      );
    }
    if (response.statusCode != 200) throw CasambiAccountException(refused);
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map<String, Object?>) return body;
    } on FormatException {
      // Said below.
    }
    throw const CasambiAccountException(_unexpected);
  }

  void close() => _client.close();
}

/// Signing in to a Casambi network did not work.
class CasambiAccountException implements UserFacingException {
  @override
  final String message;

  const CasambiAccountException(this.message);

  @override
  String toString() => message;
}
