// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../services/spec_choice_store.dart';
import 'saved_device_provider.dart'
    show SavedDevicesNotifier, sharedPreferencesProvider;

final specChoiceStoreProvider = Provider<SpecChoiceStore>(
  (ref) => SpecChoiceStore(ref.watch(sharedPreferencesProvider)),
);

/// The user's per-device spec choices, held in memory after the initial read.
///
/// Watched by the match provider, so saving a choice recomputes the match and
/// swaps the chooser prompt for typed controls in place.
class SpecChoicesNotifier extends StateNotifier<Map<String, String>> {
  final SpecChoiceStore _store;

  SpecChoicesNotifier(this._store) : super(_store.load());

  /// The spec the user picked for [deviceId], or null.
  String? operator [](String deviceId) => state[deviceId];

  /// In force before it is stored: a pick that cannot be written still holds
  /// for this run, instead of a tap that does nothing.
  Future<void> choose(String deviceId, String specKey) async {
    state = {...state, deviceId: specKey};
    await _store.save(deviceId, specKey);
  }

  Future<void> clear(String deviceId) async {
    state = {...state}..remove(deviceId);
    await _store.remove(deviceId);
  }
}

final specChoicesProvider =
    StateNotifierProvider<SpecChoicesNotifier, Map<String, String>>(
      (ref) => SpecChoicesNotifier(ref.watch(specChoiceStoreProvider)),
    );

/// Record what the user says [deviceId] is: [specKey], or with null that the
/// app should work it out again.
///
/// Taking a pick back takes it off the saved record as well. Left there, a
/// group went on sending the wrong type's commands, and a type with a panel
/// of its own went on opening it.
///
/// Never throws. A pick is a convenience and holds for this run whether or
/// not it could be stored, so a failed write is logged. The notifiers are
/// passed in because the screen the pick was made on may be gone by the time
/// this runs, and its ref with it.
Future<void> rememberSpecChoice({
  required SpecChoicesNotifier choices,
  required SavedDevicesNotifier savedDevices,
  required String deviceId,
  required String? specKey,
}) async {
  Future<void> stored(Future<void> Function() write) async {
    try {
      await write();
    } on Object catch (e) {
      Log.spec.warning('could not save the type of $deviceId', error: e);
    }
  }

  if (specKey != null) return stored(() => choices.choose(deviceId, specKey));
  final old = choices[deviceId];
  // The record first: whatever the cleared pick sets off reads it.
  if (old != null) {
    await stored(() => savedDevices.forgetMatch(id: deviceId, specKey: old));
  }
  await stored(() => choices.clear(deviceId));
}
