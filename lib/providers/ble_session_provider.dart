// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/hex.dart';
import '../services/device_credential_store.dart';
import '../services/session_ble_service.dart';
import '../services/spec_codec.dart';
import '../services/tls_trust.dart' show identityFor;
import '../src/rust/api/ble_session_api.dart' as rust;
import 'network_control_provider.dart' show deviceCredentialStoreProvider;

/// Kept beside a device's credentials once they are all there: which protocol
/// they are for, and which of the spec's variants the device is. A command
/// needs both, and has no spec to ask.
const _handlerName = 'session_handler';
const _variantName = 'session_variant';

/// Where a Bluetooth device's credentials are filed.
String bleCredentialIdentity(String deviceId) => identityFor(mac: deviceId);

/// Where a device's session stands. Written by the session layer.
final bleSessionStatusProvider = StateProvider.family<BleSessionStatus, String>(
  (ref, deviceId) => (phase: BleSessionPhase.closed, error: null),
);

/// Whether [spec] could be for a device that needs a session, going by its
/// services. Rust has the last word; this saves asking it about the rest.
bool mayNeedBleSession(DeviceSpecDto spec) => spec.services.any(
  (s) => SessionBleService.stateChannels.keys.any(
    (uuid) => normalizeUuid(uuid) == normalizeUuid(s.uuid),
  ),
);

/// What a device's spec wants before its session can open. A test makes its
/// own.
typedef BleSessionSetupReader =
    Future<rust.BleSessionSetupDto?> Function(
      String specYaml,
      Map<String, String> held,
      String deviceId,
    );

final bleSessionSetupReaderProvider = Provider<BleSessionSetupReader>(
  (ref) =>
      (specYaml, held, deviceId) => rust.bleSessionSetup(
        specYaml: specYaml,
        held: held,
        deviceId: deviceId,
      ),
);

typedef BleSessionSetupKey = ({String deviceId, String specYaml});

/// How far a device is from being controlled, or null for one that needs no
/// session. [started] is whether anything has been given yet.
typedef BleSessionSetup = ({rust.BleSessionSetupDto setup, bool started});

/// Reads the credentials held for a device against its spec, and, when they
/// are all there, files what the session layer goes by.
final bleSessionSetupProvider = FutureProvider.autoDispose
    .family<BleSessionSetup?, BleSessionSetupKey>((ref, key) async {
      final store = ref.watch(deviceCredentialStoreProvider);
      final read = ref.watch(bleSessionSetupReaderProvider);
      final identity = bleCredentialIdentity(key.deviceId);
      final held = await store.credentials(identity);
      final setup = await read(key.specYaml, held, key.deviceId);
      if (setup == null) return null;
      final ready = setup.missing.isEmpty && setup.problem == null;
      for (final (name, value) in [
        (_variantName, ready ? setup.variant : null),
        (_handlerName, ready ? '${setup.handler}' : null),
      ]) {
        if (held[name] == value) continue;
        value == null
            ? await store.forgetOne(identity, name)
            : await store.save(identity, name, value);
      }
      final started = held.keys.any(
        (name) => name != _handlerName && name != _variantName,
      );
      return (setup: setup, started: started);
    });

/// What the session layer opens [deviceId]'s session with, or null until its
/// owner has given everything.
Future<BleSessionConfig?> bleSessionConfigOf(
  DeviceCredentialStore store,
  String deviceId,
) async {
  final held = await store.credentials(bleCredentialIdentity(deviceId));
  final handler = int.tryParse(held[_handlerName] ?? '');
  return handler == null ? null : (handler: handler, held: held);
}

/// The variants a device set up for a session is, or null when nothing says.
/// Its owner's word, so it goes before what the advertisement suggests.
Future<List<String>?> bleSessionVariants(
  DeviceCredentialStore store,
  String deviceId,
) async {
  final held = await store.credentials(bleCredentialIdentity(deviceId));
  final variant = held[_variantName];
  return variant == null ? null : [variant];
}
