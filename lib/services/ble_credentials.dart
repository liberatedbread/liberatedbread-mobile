// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import '../core/error_text.dart';
import '../core/hex.dart';
import 'device_credential_store.dart';
import 'spec_codec.dart';
import 'tls_trust.dart' show identityFor;

/// A Bluetooth device's identity in the [DeviceCredentialStore]. Its hardware
/// address, or on Apple platforms the id this phone knows it by.
String bleCredentialIdentity(String deviceId) => identityFor(mac: deviceId);

/// Whether a session layer under the Bluetooth service logs in to [spec]'s
/// device with what the user entered, as text, where any other device's
/// credentials are bytes its commands carry.
bool bleSessionTakesCredentials(DeviceSpecDto spec) =>
    spec.protocolHandler == 'hunter_node_bt_json_nus';

/// The stored credentials [commandName] is filled from, by credential name,
/// or null for a command that needs none: most of them, and those must not
/// open the keychain.
///
/// The store holds text and a frame holds bytes, so they are kept as hex.
/// Throws [BleCredentialMissing] when one was never entered, rather than
/// letting the device answer a wrong password.
Future<Map<String, List<int>>?> bleCredentialsFor({
  required SpecCodec codec,
  required DeviceCredentialStore Function() store,
  required String deviceId,
  required String? specYaml,
  required String commandName,
}) async {
  if (specYaml == null) return null;
  final needed = [
    for (final c in await codec.credentialsForDevice(specYaml))
      if (c.neededBy.contains(commandName)) c.name,
  ];
  if (needed.isEmpty) return null;
  final held = await store().credentials(bleCredentialIdentity(deviceId));
  return {
    for (final name in needed)
      name: switch (tryParseHex(held[name] ?? '')) {
        final bytes? when bytes.isNotEmpty => bytes,
        _ => throw BleCredentialMissing(name),
      },
  };
}

/// A command needs a value this device has not been given yet.
class BleCredentialMissing implements UserFacingException {
  final String name;
  const BleCredentialMissing(this.name);

  @override
  String get message =>
      'Enter ${name.replaceAll('_', ' ')} for this device '
      'first.';

  @override
  String toString() => 'BleCredentialMissing($name)';
}
