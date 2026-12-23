// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A radio setting stored as one JSON object under one key.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import 'spec_pack_provider.dart';

/// The JSON object stored under [key], or null when there is none.
///
/// For a notifier's `build`, which it makes depend on the store. Something
/// stored that does not read as an object counts as nothing stored: a
/// setting nobody can read is not worth failing a screen over. It is logged
/// as a warning all the same, since for some settings — the limits a radio
/// came with — the stored copy is the only one.
Future<Map<String, dynamic>?> readJsonSetting(
  Ref<Object?> ref,
  String key,
) async {
  final store = await ref.watch(prefsSettingsStoreProvider.future);
  final raw = await store.read(key);
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
  } on FormatException {
    // Unreadable, and reported below with the wrong-shape case.
  }
  Log.radio.warning('setting $key is unreadable; treating it as unset');
  return null;
}

/// Store [value] under [key] as JSON. See [writeSetting].
Future<void> writeJsonSetting(
  Ref<Object?> ref,
  String key,
  Object value, {
  bool mustSave = false,
}) => writeSetting(ref, key, jsonEncode(value), mustSave: mustSave);

/// Store [value] under [key].
///
/// A save that fails is logged and let go. The setting still holds until the
/// app closes, and what was being done when it changed is worth finishing: a
/// radio just written, a search under way. Where the save is the point, as
/// for the limits a radio held before they change, [mustSave] makes it throw.
Future<void> writeSetting(
  Ref<Object?> ref,
  String key,
  String value, {
  bool mustSave = false,
}) async {
  try {
    final store = await ref.read(prefsSettingsStoreProvider.future);
    await store.write(key, value);
  } on Exception catch (error) {
    if (mustSave) rethrow;
    Log.radio.warning('could not save setting $key', error: error);
  }
}
