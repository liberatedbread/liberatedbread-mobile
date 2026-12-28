// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/ble_credentials.dart';
import '../services/ble_service.dart';
import '../services/casambi_ble_service.dart';
import '../services/direct_att/direct_att_router.dart';
import '../services/dohm_ble_service.dart';
import '../services/hunter_node_ble_service.dart';
import '../services/mattel_mpid_ble_service.dart';
import '../services/mock_ble_service.dart';
import '../services/prefs_settings_store.dart';
import '../services/real_ble_service.dart';
import '../services/session_ble_service.dart';
import '../services/unsupported_ble_service.dart';
import 'ble_session_provider.dart';
import 'casambi_provider.dart';
import 'direct_att_hint_provider.dart';
import 'network_control_provider.dart' show deviceCredentialStoreProvider;

/// Whether the app is running in mock mode (no real BLE hardware).
const isMockMode = bool.fromEnvironment('LIBERATED_BREAD_MOCK');

/// The Linux direct-ATT router under flutter_blue_plus
/// (lib/services/direct_att/), or null: anywhere but Linux, in mock mode, and
/// with `LB_DIRECT_ATT=off`.
///
/// Installing it is what lets peripherals BlueZ cannot enumerate work at all,
/// while every line above the platform layer stays the code iOS and Android
/// run. Its remembered-device list lives in plain preferences: it is a
/// routing hint, not a secret, and the secure store's keychain round trip
/// would be paid for nothing. It is also handed the spec catalogue's say
/// (specDeclaresDirectAttProvider), so a device a spec marks as BlueZ-
/// incompatible goes direct from its first connection.
final directAttRouterProvider = Provider<DirectAttRouter?>((ref) {
  if (isMockMode) return null;
  final router = installDirectAttRouter(
    SharedPreferences.getInstance().then(PrefsSettingsStore.new),
  );
  if (router == null) return null;
  // Read, not watched, and only when the router asks: see the provider.
  late final DirectAttRouteHint hint;
  hint = (deviceId, seen) =>
      ref.read(specDeclaresDirectAttProvider)(deviceId, seen);
  router.routeHint = hint;
  ref.onDispose(() {
    // The router outlives any one container (it is process-wide); leave a
    // hint a newer container installed.
    if (identical(router.routeHint, hint)) router.routeHint = null;
  });
  return router;
});

/// Why this build has no Bluetooth stack on an operating system, by its
/// [Platform.operatingSystem] name — or null where it has one.
///
/// A function of the name for the reason serialPortServiceFor is: every
/// answer can be tested from whichever machine runs the tests. Windows is
/// the only one today; see [UnsupportedBleService] for why.
String? bleUnsupportedReasonFor(String operatingSystem) =>
    switch (operatingSystem) {
      'windows' => UnsupportedBleService.windowsReason,
      _ => null,
    };

/// Provides the BLE service implementation (real or mock).
final bleServiceProvider = Provider<BleService>((ref) {
  if (!isMockMode) {
    // Ahead of anything that touches flutter_blue_plus: where it has no
    // backend, the first call into it is a MissingPluginException.
    final unsupported = bleUnsupportedReasonFor(Platform.operatingSystem);
    if (unsupported != null) return UnsupportedBleService(unsupported);
    // Before RealBleService exists — flutter_blue_plus binds to whatever
    // platform it first meets, and RealBleService is the only code that
    // talks to it. A no-op off Linux.
    ref.watch(directAttRouterProvider);
    // Under the Mattel MPID session layer: a Lumalou's commands are bodies
    // that must be sealed per connection, and every other device passes
    // straight through. See MattelMpidBleService.
    //
    // And under the Casambi one, which is the same idea for a lighting
    // network: see CasambiBleService.
    //
    // And two whose commands are a conversation: the Dohm Connect, and the
    // Hunter NODE-BT, which must be shown its owner's PIN first.
    //
    // And under the one for devices that open to their owner's own details:
    // see SessionBleService.
    var alive = true;
    ref.onDispose(() => alive = false);
    return SessionBleService(
      CasambiBleService(
        HunterNodeBleService(
          DohmBleService(MattelMpidBleService(RealBleService())),
          pinOf: (deviceId) => ref
              .read(deviceCredentialStoreProvider)
              .read(bleCredentialIdentity(deviceId), 'pin'),
        ),
        networkOf: (deviceId) => casambiNetworkOf(ref, deviceId),
        targetOf: (deviceId) => ref.read(casambiTargetProvider(deviceId)),
      ),
      configOf: (deviceId) =>
          bleSessionConfigOf(ref.read(deviceCredentialStoreProvider), deviceId),
      onStatus: (deviceId, status) {
        if (!alive) return;
        ref.read(bleSessionStatusProvider(deviceId).notifier).state = status;
      },
    );
  }
  final mock = MockBleService();
  // The mock keeps a broadcast StreamController per device for its
  // connection-state stream. Close them when the provider is torn down so they
  // don't outlive the container, mirroring how haApiClientProvider disposes its
  // http.Client. Without this, MockBleService.dispose() is never called outside
  // tests.
  ref.onDispose(mock.dispose);
  return mock;
});
