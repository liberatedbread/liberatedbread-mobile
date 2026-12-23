// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../core/error_text.dart';

/// Minimal key/value persistence for app settings and secrets.
///
/// The production implementation ([SecureSettingsStore]) uses the platform
/// keychain/keystore via flutter_secure_storage. Wrapping it behind this
/// interface keeps unit and widget tests off the platform channels - tests
/// inject an in-memory fake through the Riverpod provider instead.
abstract class SettingsStore {
  Future<String?> read(String key);

  /// Throws when [value] could not be saved.
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  /// Every key/value pair in the store. Exists for callers that must offer
  /// a stored secret without knowing the scope it was saved under — the
  /// Rabbit Air BLE control path, which meets a purifier before learning the
  /// Thing ID its key is filed under and must try the stored keys until one
  /// decrypts. Callers filter by key prefix; the store stays dumb.
  Future<Map<String, String>> readAll();
}

/// A setting this device would not save.
class SettingNotSavedException implements UserFacingException {
  final String key;

  const SettingNotSavedException(this.key);

  @override
  String get message =>
      'This device could not save that. Check it has space left, then try '
      'again.';

  @override
  String toString() => 'SettingNotSavedException($key)';
}
