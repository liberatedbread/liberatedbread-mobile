// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/eufy_cloud_service.dart';
import '../services/eufy_credential_store.dart';
import 'settings_store_provider.dart';

/// A eufyMake sign-in's printers and keys, on the same secure settings store
/// everything else is kept on. A test overriding [settingsStoreProvider] gets
/// an in-memory store here for free.
final eufyCredentialStoreProvider = Provider<EufyCredentialStore>(
  (ref) => EufyCredentialStore(ref.watch(settingsStoreProvider)),
);

/// The eufyMake cloud sign-in, `autoDispose` so its HTTP client lives exactly
/// as long as the screen that watches it — the sibling of
/// `iRobotCloudServiceProvider`, and `autoDispose` for the same reason: closing
/// the screen closes the client.
final eufyCloudServiceProvider = Provider.autoDispose<EufyCloudService>((ref) {
  final service = EufyCloudService();
  ref.onDispose(service.close);
  return service;
});
