// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'settings_store.dart';

/// A [SettingsStore] that forgets everything when the app closes: demo mode's,
/// and the tests'. Neither has any business in the platform's keychain.
class InMemorySettingsStore implements SettingsStore {
  final Map<String, String> values;

  InMemorySettingsStore([Map<String, String>? initial])
    : values = {...?initial};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<Map<String, String>> readAll() async => Map.of(values);
}
