// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:shared_preferences/shared_preferences.dart';

import 'prefs_json_list.dart';

/// Remembers what devices on the network were called, so a scan can label one
/// before (or without) hearing its name again: a TV whose AirPlay
/// announcement was lost still reads "Living Room TV".
///
/// Loose on purpose. A remembered name ranks below any the device gives this
/// time (`NetworkNameSource.cached`), nothing expires, and an entry that is
/// lost costs one lookup.
class NetworkNameCache {
  static const _key = 'network_device_names_v1';

  /// Enough for a household and a few places visited; the oldest go first.
  static const maxEntries = 200;

  final SharedPreferences _prefs;

  const NetworkNameCache(this._prefs);

  /// What a device answering SSDP is remembered by: the part of its `USN`
  /// before `::`, which UPnP makes unique per device and a Roku writes its
  /// serial into (`uuid:roku:ecp:<serial>`).
  ///
  /// Null without one. An address would do for a day, but it is a lease, and
  /// it would put one device's name on the next device to hold it.
  static String? keyForUsn(String? usn) {
    final device = usn?.split('::').first.trim().toLowerCase();
    if (device == null || !device.startsWith('uuid:')) return null;
    return device.length > 'uuid:'.length ? device : null;
  }

  String? nameFor(String key) =>
      _load().where((e) => e.key == key).firstOrNull?.name;

  /// Remember that [key] is called [name]. Writes only on a change.
  Future<void> remember(String key, String name) async {
    final entries = _load();
    if (entries.any((e) => e.key == key && e.name == name)) return;
    entries
      ..removeWhere((e) => e.key == key)
      ..insert(0, (key: key, name: name));
    await savePrefsJsonList(
      _prefs,
      _key,
      entries.take(maxEntries).toList(),
      (e) => {'key': e.key, 'name': e.name},
    );
  }

  List<({String key, String name})> _load() => loadPrefsJsonList(
    _prefs,
    _key,
    (json) => switch (json) {
      {'key': final String key, 'name': final String name}
          when key.isNotEmpty && name.isNotEmpty =>
        (key: key, name: name),
      _ => null,
    },
  );
}
