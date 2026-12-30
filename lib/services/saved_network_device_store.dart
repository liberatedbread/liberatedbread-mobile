// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:shared_preferences/shared_preferences.dart';

import '../models/linked_light.dart';
import '../models/network_device.dart';
import '../models/saved_record.dart';
import 'prefs_json_list.dart';

/// A network device the user has opened controls for and wants to keep — the
/// Wi-Fi counterpart of [SavedDevice], and the thing that lets a TV take
/// part in a group while its screen is off.
///
/// The BLE record's one hard question — what survives the scan — is harder
/// here, because a network device's address is a DHCP lease, not an
/// identity. So the record splits in two:
///
///  * [id] is the STABLE identity, chosen once at save time by
///    [stableIdFor]: the advertised MAC when the device published one, else
///    the hostname (which usually embeds a serial), else the advertised
///    name, else — last resort, and honestly weak — the address itself.
///  * [host] and everything the device answered discovery with — the ports,
///    the SSDP targets and description path, the mDNS service types, the LAN
///    protocols, the TXT map, the sources — are a CACHE of the last sighting,
///    refreshed every time the device is seen.
///    They are what a group run connects to when the device has not been
///    scanned this session, and a lease change makes them stale, not wrong:
///    the run fails honestly ("could not reach") and the next scan heals
///    them.
class SavedNetworkDevice with SavedRecord {
  final String id;
  @override
  final String name;
  @override
  final String? label;
  final DateTime lastSeen;

  /// The matched spec's `device.category` wire string ("tv", "light", …),
  /// recorded when the user opened controls through a spec match. Same
  /// tolerance rule as [SavedDevice.category]: raw string, because a spec
  /// pack newer than this build may say things the enum has not heard of.
  final String? category;

  /// Identity of the matched spec, as `deviceName|manufacturer` — the two
  /// fields network spec matching keys on. What lets a group run re-resolve
  /// the spec (and its entities) for a device that is out of sight.
  final String? specKey;

  /// The models this device's own replies proved it to be, by the names
  /// [specKey]'s spec gives them (`NetworkEntitySurfaceDto.probeVariants`).
  /// Some family specs tell their models apart no other way, so without this
  /// a plug nobody has open is offered its family's bulb controls. Empty
  /// until it has answered once.
  final List<String> variants;

  /// The MAC address a person typed for turning this device on over the
  /// network ([macToWake]).
  final String? wakeMac;

  /// What was typed and opened under "Open an app", newest first.
  final List<String> recentApps;

  /// The lights entered for a hub that cannot list its own.
  final List<LinkedLight> linkedLights;

  /// Last-known address and discovery answers — the cache half. See the
  /// class doc: refreshed on sight, trusted until then.
  final String host;
  final String? hostname;
  final int? port;
  final int? ssdpPort;
  final String? ssdpDescriptionPath;
  final List<String> ssdpTargets;
  final List<String> serviceTypes;
  final List<String> answeredLanProtocols;
  final String? server;
  final String? pictogram;

  /// How the device was found. Recorded rather than inferred: this record
  /// used to synthesise it from which fields happened to be cached, which
  /// told a lanProbe-discovered robot it had answered mDNS — a source it
  /// never answered on, and one the matcher weighs.
  final Set<NetworkDiscoverySource> sources;

  /// The discovery TXT answers, cached with the rest of the sighting. Kept
  /// because some devices carry their IDENTITY here rather than in the
  /// address: a Roomba's `blid` is what its stored password is filed under,
  /// and a Home-Assistant-driven one is reached by `ha_entity_id`. Dropping
  /// the map on the way to storage left an adopted robot unopenable from
  /// Saved Devices — it would ask to be scanned again while its credential
  /// sat in the store.
  final Map<String, String> txt;

  /// The credential-store identity the LIVE device carried when this record
  /// was written — `mac:…` or `host:…`, exactly as [identityFor] spells it.
  ///
  /// Recorded because forgetting must clear what saving pinned: the forget
  /// path used to re-derive the identity from this record's own view of the
  /// mac, which can lag the live device's (a record saved from an SSDP-only
  /// sighting, controlled from a mac-bearing scan) — leaving a `mac:`-keyed
  /// pin nothing could erase. Null on records written before this field
  /// existed; the forget path then falls back to clearing both derived
  /// forms, as it always has.
  final String? credentialIdentity;

  /// EVERY identity this device's pins/credentials have been written under, not
  /// just the current [credentialIdentity]. A host-only device that moves to a
  /// new DHCP host is re-keyed (its primary becomes `host:newHost`), which used
  /// to orphan the material written under `host:oldHost` — Remove cleared only
  /// the current key. This accumulates the old keys so forget clears them too.
  /// Empty on records written before this field existed.
  final Set<String> credentialIdentities;

  const SavedNetworkDevice({
    required this.id,
    required this.name,
    required this.lastSeen,
    required this.host,
    this.label,
    this.hostname,
    this.port,
    this.ssdpPort,
    this.ssdpDescriptionPath,
    this.ssdpTargets = const [],
    this.serviceTypes = const [],
    this.answeredLanProtocols = const [],
    this.server,
    this.pictogram,
    this.sources = const {},
    this.txt = const {},
    this.category,
    this.specKey,
    this.variants = const [],
    this.wakeMac,
    this.recentApps = const [],
    this.linkedLights = const [],
    this.credentialIdentity,
    this.credentialIdentities = const {},
  });

  /// The address a wake signal goes to: the typed one, else what the device
  /// published about itself.
  String? get macToWake => wakeMac ?? toNetworkDevice().advertisedMac;

  /// This record as the user calls it, or under its own name when null.
  SavedNetworkDevice withLabel(String? label) =>
      copyWith(label: () => deviceLabel(label));

  /// This record with what is given in place of what it had. [label] is a
  /// function because null is a value it can be given.
  SavedNetworkDevice copyWith({
    List<String>? variants,
    String? wakeMac,
    List<String>? recentApps,
    List<LinkedLight>? linkedLights,
    String? Function()? label,
  }) => SavedNetworkDevice(
    id: id,
    name: name,
    lastSeen: lastSeen,
    host: host,
    label: label == null ? this.label : label(),
    hostname: hostname,
    port: port,
    ssdpPort: ssdpPort,
    ssdpDescriptionPath: ssdpDescriptionPath,
    ssdpTargets: ssdpTargets,
    serviceTypes: serviceTypes,
    answeredLanProtocols: answeredLanProtocols,
    server: server,
    pictogram: pictogram,
    sources: sources,
    txt: txt,
    category: category,
    specKey: specKey,
    variants: variants ?? this.variants,
    wakeMac: wakeMac ?? this.wakeMac,
    recentApps: recentApps ?? this.recentApps,
    linkedLights: linkedLights ?? this.linkedLights,
    credentialIdentity: credentialIdentity,
    credentialIdentities: credentialIdentities,
  );

  /// The stable identity for [device] — see the class doc for the ladder.
  static String stableIdFor(NetworkDevice device) {
    final mac = device.advertisedMac;
    if (mac != null) return 'mac:$mac';
    final hostname = device.hostname;
    if (hostname != null && hostname.isNotEmpty) return 'hn:$hostname';
    if (device.name.isNotEmpty) return 'name:${device.name}';
    return 'host:${device.host}';
  }

  /// Rebuild a [NetworkDevice] from the cached sighting, so screens built
  /// for live discoveries (the control screen) can open from a saved row.
  /// The synthesized sighting is as honest as the cache: every field it
  /// carries is one the device actually answered with, and the timestamp is
  /// the save's own.
  NetworkDevice toNetworkDevice() => NetworkDevice(
    host: host,
    name: name,
    hostname: hostname,
    port: port,
    ssdpPort: ssdpPort,
    ssdpDescriptionPath: ssdpDescriptionPath,
    ssdpTargets: ssdpTargets,
    serviceTypes: serviceTypes,
    answeredLanProtocols: answeredLanProtocols,
    server: server,
    pictogram: pictogram,
    txt: txt,
    sources: sources.isNotEmpty ? sources : _derivedSources(),
    discoveredAt: lastSeen,
  );

  /// What a record written before [sources] was persisted must fall back to:
  /// the old derivation, kept for those records alone.
  Set<NetworkDiscoverySource> _derivedSources() => {
    if (ssdpPort != null || ssdpTargets.isNotEmpty)
      NetworkDiscoverySource.ssdp
    else
      NetworkDiscoverySource.mdns,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lastSeen': lastSeen.toIso8601String(),
    'host': host,
    if (label != null) 'label': label,
    if (hostname != null) 'hostname': hostname,
    if (port != null) 'port': port,
    if (ssdpPort != null) 'ssdpPort': ssdpPort,
    if (ssdpDescriptionPath != null) 'ssdpDescriptionPath': ssdpDescriptionPath,
    if (ssdpTargets.isNotEmpty) 'ssdpTargets': ssdpTargets,
    if (serviceTypes.isNotEmpty) 'serviceTypes': serviceTypes,
    if (answeredLanProtocols.isNotEmpty)
      'answeredLanProtocols': answeredLanProtocols,
    if (server != null) 'server': server,
    if (pictogram != null) 'pictogram': pictogram,
    if (sources.isNotEmpty)
      'sources': [for (final source in sources) source.name],
    if (txt.isNotEmpty) 'txt': txt,
    if (category != null) 'category': category,
    if (specKey != null) 'specKey': specKey,
    if (variants.isNotEmpty) 'variants': variants,
    if (wakeMac != null) 'wakeMac': wakeMac,
    if (recentApps.isNotEmpty) 'recentApps': recentApps,
    if (linkedLights.isNotEmpty)
      'linkedLights': [for (final light in linkedLights) light.toJson()],
    if (credentialIdentity != null) 'credentialIdentity': credentialIdentity,
    if (credentialIdentities.isNotEmpty)
      'credentialIdentities': [...credentialIdentities],
  };

  /// Returns null for records that can't be read, so one corrupt entry can't
  /// take the whole list down with it — the same tolerance every store in
  /// this app applies.
  static SavedNetworkDevice? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final host = json['host'];
    if (id is! String || id.isEmpty || name is! String) return null;
    if (host is! String || host.isEmpty) return null;
    final port = json['port'];
    final ssdpPort = json['ssdpPort'];
    final rawTxt = json['txt'];
    final txt = rawTxt is Map
        ? {
            for (final e in rawTxt.entries)
              if (e.key is String && e.value is String)
                e.key as String: e.value as String,
          }
        : const <String, String>{};
    return SavedNetworkDevice(
      id: id,
      name: name,
      lastSeen:
          jsonDateTime(json['lastSeen']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      host: host,
      label: deviceLabel(json['label']),
      hostname: jsonNonEmptyString(json['hostname']),
      port: port is int ? port : null,
      ssdpPort: ssdpPort is int ? ssdpPort : null,
      ssdpDescriptionPath: jsonNonEmptyString(json['ssdpDescriptionPath']),
      ssdpTargets: jsonStringList(json['ssdpTargets']),
      serviceTypes: jsonStringList(json['serviceTypes']),
      answeredLanProtocols: jsonStringList(json['answeredLanProtocols']),
      server: jsonNonEmptyString(json['server']),
      pictogram: jsonNonEmptyString(json['pictogram']),
      // Unknown names are dropped rather than failing the record: a build
      // that has heard of a source this one has not must not make the device
      // unreadable here.
      sources: {
        for (final name in jsonStringList(json['sources']))
          for (final source in NetworkDiscoverySource.values)
            if (source.name == name) source,
      },
      txt: txt,
      category: jsonNonEmptyString(json['category']),
      specKey: jsonNonEmptyString(json['specKey']),
      variants: jsonStringList(json['variants']),
      wakeMac: jsonNonEmptyString(json['wakeMac']),
      recentApps: jsonStringList(json['recentApps']),
      linkedLights: [
        if (json['linkedLights'] case final List<dynamic> lights)
          for (final light in lights) ?LinkedLight.fromJson(light),
      ],
      credentialIdentity: jsonNonEmptyString(json['credentialIdentity']),
      credentialIdentities: jsonStringList(
        json['credentialIdentities'],
      ).toSet(),
    );
  }

  /// Identity equality, like every saved record: two snapshots of the same
  /// device are the same device.
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SavedNetworkDevice && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

/// Persists saved network devices across launches. Same shape and same
/// reasoning as [SavedDeviceStore]: a JSON array under one key, defensively
/// decoded, ordered by recency.
class SavedNetworkDeviceStore {
  static const _key = 'saved_network_devices_v1';

  final SharedPreferences _prefs;

  SavedNetworkDeviceStore(this._prefs);

  /// Saved devices, most recently seen first.
  List<SavedNetworkDevice> load() =>
      loadPrefsJsonList(_prefs, _key, SavedNetworkDevice.fromJson)
        ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));

  /// Insert or update [device] (matched by id), keeping the list
  /// newest-first.
  Future<List<SavedNetworkDevice>> save(SavedNetworkDevice device) async {
    final devices = load().where((d) => d.id != device.id).toList()
      ..insert(0, device);
    await _write(devices);
    return devices;
  }

  /// Update [device] where it stands in the list. For something learned about
  /// it rather than a sighting of it, which is what [save] brings to the top.
  Future<List<SavedNetworkDevice>> replace(SavedNetworkDevice device) async {
    final devices = [for (final d in load()) d.id == device.id ? device : d];
    await _write(devices);
    return devices;
  }

  Future<List<SavedNetworkDevice>> remove(String id) async {
    final devices = load().where((d) => d.id != id).toList();
    await _write(devices);
    return devices;
  }

  Future<void> _write(List<SavedNetworkDevice> devices) =>
      savePrefsJsonList(_prefs, _key, devices, (d) => d.toJson());
}
