// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/keyring_fallback_settings_store.dart';
import '../services/secure_settings_store.dart';
import '../services/settings_store.dart';

/// Key/value store for settings and secrets, backed by the platform
/// keychain/keystore. Tests override with an in-memory fake so nothing
/// touches the platform channels.
///
/// On Linux the keyring may be locked or absent, and the secure-storage
/// plugin answers that with an unlock dialog on every first access — so there
/// it sits behind [KeyringFallbackSettingsStore], which checks without
/// prompting and keeps the session in memory when the keyring is not open.
/// `main` overrides this on Linux with the same store plus the deferred
/// first-run wipe, which needs SharedPreferences.
///
/// Lives in its own file because two features now share it: the Home
/// Assistant configuration and the hub pairing credentials — and a secret
/// store owned by one feature's provider file reads as that feature's
/// private property, which is exactly how a second user ends up minting a
/// second store.
final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => (debugUseKeyringFallback ?? Platform.isLinux)
      ? KeyringFallbackSettingsStore.linux(secure: SecureSettingsStore.new)
      : SecureSettingsStore(),
);

/// Test hook: whether [settingsStoreProvider] puts the store behind the
/// keyring check; null means "on Linux", the shipped behaviour.
///
/// `test/flutter_test_config.dart` sets it false. The check is a real D-Bus
/// call with a timeout, and a widget test that never overrides this provider
/// (most of them: they only reach it through a provider they do not care
/// about) would otherwise leave that timer pending on a Linux host, CI's
/// included, and fail on it. The store's own tests drive the check directly.
@visibleForTesting
bool? debugUseKeyringFallback;
