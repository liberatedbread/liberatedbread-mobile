// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ble_advertisement.dart';
import '../models/iot_device.dart' show heardNameOf;
import '../services/saved_device_store.dart';

/// Overridden in `main()` (and in tests) with an already-resolved instance so
/// widgets never have to await preferences mid-build.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(
    'sharedPreferencesProvider must be overridden before use',
  ),
);

final savedDeviceStoreProvider = Provider<SavedDeviceStore>(
  (ref) => SavedDeviceStore(ref.watch(sharedPreferencesProvider)),
);

/// The user's paired devices, newest-first.
///
/// Holds the list in memory after the initial read so the History section can
/// rebuild without touching disk on every scan tick.
class SavedDevicesNotifier extends StateNotifier<List<SavedDevice>> {
  final SavedDeviceStore _store;

  SavedDevicesNotifier(this._store) : super(_store.load());

  Future<void> save(SavedDevice device) async {
    state = await _store.save(device);
  }

  Future<void> remove(String id) async {
    state = await _store.remove(id);
  }

  /// Call the device saved as [id] what the user calls it. A null or blank
  /// [label] goes back to its own name.
  Future<void> rename(String id, String? label) async {
    final existing = byId(id);
    if (existing == null) return;
    state = await _store.replace(existing.withLabel(label));
  }

  /// Records a successful connection, refreshing the name and last-seen stamp
  /// so the History list orders by genuine recency. Merges into any existing
  /// record rather than replacing it — a plain replace would silently drop
  /// the category/specKey a previous connection recorded.
  ///
  /// A connection that heard less than an earlier one takes nothing away: a
  /// device opened before its name arrived keeps the name it gave last time,
  /// and one opened from Saved, where nothing was heard, keeps [advertised].
  Future<void> touch({
    required String id,
    required String name,
    required DateTime seenAt,
    BleAdvertisement? advertised,
  }) {
    final existing = byId(id);
    if (existing == null) {
      return save(
        SavedDevice(
          id: id,
          name: name,
          lastSeen: seenAt,
          advertised: advertised,
        ),
      );
    }
    final unnamed = heardNameOf(name, id: id).isEmpty;
    return save(
      existing.copyWith(
        name: unnamed && existing.name.isNotEmpty ? existing.name : name,
        lastSeen: seenAt,
        advertised: advertised,
      ),
    );
  }

  /// Records which spec a connected device matched, so grouping can classify
  /// the device later while it is out of range. Both fields are replaced
  /// together (not merged field-by-field): they describe one match, and
  /// keeping a stale category next to a fresh specKey would mislabel the
  /// device. No-op for devices that were never saved.
  Future<void> recordMatch({
    required String id,
    required String? category,
    required String specKey,
  }) async {
    final existing = byId(id);
    if (existing == null) return;
    if (existing.category == category && existing.specKey == specKey) return;
    await save(existing.withMatch(category: category, specKey: specKey));
  }

  /// Takes [specKey] off [id]'s record, if that is what it matched.
  Future<void> forgetMatch({
    required String id,
    required String specKey,
  }) async {
    final existing = byId(id);
    if (existing == null || existing.specKey != specKey) return;
    await save(existing.withMatch(category: null, specKey: null));
  }

  bool contains(String id) => state.any((d) => d.id == id);

  /// The saved record for [id], or null.
  SavedDevice? byId(String id) => state.where((d) => d.id == id).firstOrNull;
}

final savedDevicesProvider =
    StateNotifierProvider<SavedDevicesNotifier, List<SavedDevice>>(
      (ref) => SavedDevicesNotifier(ref.watch(savedDeviceStoreProvider)),
    );
