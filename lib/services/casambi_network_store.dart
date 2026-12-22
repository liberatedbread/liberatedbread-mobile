// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import '../core/log.dart';
import '../src/rust/api/casambi_api.dart' show CasambiTargetKind;
import 'settings_store.dart';

export '../src/rust/api/casambi_api.dart' show CasambiTargetKind;

/// What an operation on a Casambi network is for: everything, one light, a
/// group or a scene.
class CasambiTarget {
  final CasambiTargetKind kind;

  /// 1..255 within its kind; 0 for the whole network.
  final int id;
  final String name;

  const CasambiTarget(this.kind, this.id, this.name);

  static const network = CasambiTarget(
    CasambiTargetKind.network,
    0,
    'All lights',
  );

  Map<String, Object> toJson() => {'kind': kind.name, 'id': id, 'name': name};

  static CasambiTarget? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = CasambiTargetKind.values.asNameMap()[json['kind']];
    final id = json['id'];
    if (kind == null || id is! int || id < 1 || id > 255) return null;
    final name = json['name'];
    return CasambiTarget(kind, id, name is String ? name : '');
  }

  @override
  bool operator ==(Object other) =>
      other is CasambiTarget && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// One Casambi network: the key every light in it accepts, and what the
/// network calls its lights, groups and scenes.
class CasambiNetwork {
  /// The 12 hex digits the network advertises, or the light it was set up
  /// through when that is not known.
  final String id;

  /// 16 bytes as 32 hex digits.
  final String key;

  /// Which of the network's keys this is. Only an Evolution network asks.
  final int keyId;
  final String? name;
  final List<CasambiTarget> targets;

  /// The lights known to be in the network, as [casambiMember] writes them.
  /// Any one of them is a way in, so signing in through one light does for
  /// the others.
  final List<String> members;

  const CasambiNetwork({
    required this.id,
    required this.key,
    this.keyId = 0,
    this.name,
    this.targets = const [],
    this.members = const [],
  });

  static bool isValidKey(String key) =>
      RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(key);

  /// The key itself.
  List<int> get keyBytes => [
    for (var i = 0; i < 32; i += 2)
      int.parse(key.substring(i, i + 2), radix: 16),
  ];

  /// This network with [deviceId] among its lights.
  CasambiNetwork withMember(String deviceId) => CasambiNetwork(
    id: id,
    key: key,
    keyId: keyId,
    name: name,
    targets: targets,
    members: {...members, casambiMember(deviceId)}.toList(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'key': key,
    'key_id': keyId,
    'name': name,
    'targets': [for (final t in targets) t.toJson()],
    'members': members,
  };

  static CasambiNetwork? decode(String stored) {
    final Object? json;
    try {
      json = jsonDecode(stored);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final (id, key) = (json['id'], json['key']);
    if (id is! String || key is! String || !isValidKey(key)) return null;
    final keyId = json['key_id'];
    final name = json['name'];
    final targets = json['targets'];
    final members = json['members'];
    return CasambiNetwork(
      id: id,
      key: key,
      keyId: keyId is int && keyId >= 0 && keyId <= 255 ? keyId : 0,
      name: name is String ? name : null,
      targets: [
        if (targets is List)
          for (final t in targets) ?CasambiTarget.fromJson(t),
      ],
      members: [if (members is List) ...members.whereType<String>()],
    );
  }
}

/// The networks this phone holds a key for, in the platform keychain: the key
/// drives every light in the building for as long as the network keeps it.
class CasambiNetworkStore {
  final SettingsStore _store;

  const CasambiNetworkStore(this._store);

  static const _prefix = 'casambi.';

  static String _key(String id) => '$_prefix$id.network';

  Future<List<CasambiNetwork>> _all() async => [
    for (final entry in (await _store.readAll()).entries)
      if (entry.key.startsWith(_prefix)) ?CasambiNetwork.decode(entry.value),
  ];

  /// The network [deviceId] is a light in.
  Future<CasambiNetwork?> networkOf(String deviceId) async {
    final member = casambiMember(deviceId);
    final network = (await _all())
        .where((network) => network.members.contains(member))
        .firstOrNull;
    // So that nothing logged later carries the key to the exportable log.
    if (network != null) Log.registerSecret(network.key);
    return network;
  }

  /// Note that [deviceId] is a light in the network it advertises, when that
  /// is one we have. True when this told the store something new.
  Future<bool> join(String deviceId, String advertisedId) async {
    final network = (await _all())
        .where((network) => network.id == advertisedId)
        .firstOrNull;
    if (network == null || network.members.contains(casambiMember(deviceId))) {
      return false;
    }
    await save(network.withMember(deviceId));
    return true;
  }

  Future<void> save(CasambiNetwork network) async {
    Log.registerSecret(network.key);
    await _store.write(_key(network.id), jsonEncode(network.toJson()));
  }

  Future<void> forget(CasambiNetwork network) =>
      _store.delete(_key(network.id));
}

/// How a light is written in [CasambiNetwork.members]: its Bluetooth address
/// where the platform gives one, and whatever it gives where it does not (a
/// UUID of its own on iOS and macOS).
String casambiMember(String deviceId) =>
    casambiAddress(deviceId) ?? deviceId.toLowerCase();

/// A Bluetooth address or a network ID as 12 lower-case hex digits, or null
/// for anything else.
String? casambiAddress(String address) {
  final hex = address.replaceAll(RegExp('[:-]'), '').toLowerCase();
  return RegExp(r'^[0-9a-f]{12}$').hasMatch(hex) ? hex : null;
}
