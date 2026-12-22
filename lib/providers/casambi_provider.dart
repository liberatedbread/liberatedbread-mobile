// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/casambi_cloud_service.dart';
import '../services/casambi_network_store.dart';
import 'settings_store_provider.dart';

final casambiNetworkStoreProvider = Provider<CasambiNetworkStore>(
  (ref) => CasambiNetworkStore(ref.watch(settingsStoreProvider)),
);

/// The network a light is in, or null when this phone holds no key for it.
/// Kept once read, because every command to the light needs it; whoever
/// changes the store invalidates it.
final casambiNetworkProvider = FutureProvider.family<CasambiNetwork?, String>(
  (ref, deviceId) => ref.watch(casambiNetworkStoreProvider).networkOf(deviceId),
);

/// What the controls on a light's screen are for: the whole network until the
/// user picks something in it.
final casambiTargetProvider = StateProvider.family<CasambiTarget, String>(
  (ref, deviceId) => CasambiTarget.network,
);

/// The Casambi sign-in, `autoDispose` so its HTTP client lives as long as the
/// panel that watches it.
final casambiCloudServiceProvider = Provider.autoDispose<CasambiCloudService>((
  ref,
) {
  final service = CasambiCloudService();
  ref.onDispose(service.close);
  return service;
});

/// [casambiNetworkProvider] for the session layer. A failed read (a locked
/// keychain) is not kept: the next command asks again.
Future<CasambiNetwork?> casambiNetworkOf(Ref ref, String deviceId) async {
  try {
    return await ref.read(casambiNetworkProvider(deviceId).future);
  } catch (_) {
    ref.invalidate(casambiNetworkProvider(deviceId));
    rethrow;
  }
}
