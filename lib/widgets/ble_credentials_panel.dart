// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/network_control_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/device_credential_store.dart';
import '../services/spec_codec.dart';
import 'decoded_value_widget.dart' show serviceWriteKey, serviceWritesProvider;
import 'device_credentials_card.dart';

/// Whether a session layer under the Bluetooth service logs in to [spec]'s
/// device with what the user entered. Only then is there a point in asking.
bool bleSessionTakesCredentials(DeviceSpecDto spec) =>
    spec.protocolHandler == 'hunter_node_bt_json_nus';

/// What the spec says the user must supply, and which of it is stored.
final _bleCredentialsProvider = FutureProvider.autoDispose
    .family<
      ({List<NetworkCredentialDto> needed, Set<String> held}),
      ({String deviceId, String specYaml})
    >((ref, key) async {
      final needed = await ref
          .watch(specCodecProvider)
          .credentialsForDevice(key.specYaml);
      final held = await ref
          .watch(deviceCredentialStoreProvider)
          .credentials(DeviceCredentialStore.bleIdentity(key.deviceId));
      return (
        needed: [
          for (final credential in needed)
            if (credential.mustBeAskedFor) credential,
        ],
        held: held.keys.toSet(),
      );
    });

/// Asks for what a Bluetooth device needs before it obeys, a sprinkler
/// controller's PIN for one, and lets it be changed once it is stored.
class BleCredentialsPanel extends ConsumerWidget {
  final String deviceId;
  final String specYaml;

  /// The device's services, whose readings are asked for again once there is
  /// something to log in with.
  final List<String> serviceUuids;

  const BleCredentialsPanel({
    super.key,
    required this.deviceId,
    required this.specYaml,
    required this.serviceUuids,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _bleCredentialsProvider((
      deviceId: deviceId,
      specYaml: specYaml,
    ));
    final state = ref.watch(provider);
    final value = state.valueOrNull;
    if (value == null) {
      return state.hasError
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                "This phone's saved keys could not be read. Unlock it and "
                'open this screen again.',
              ),
            )
          : const SizedBox.shrink();
    }
    final container = ProviderScope.containerOf(context, listen: false);
    Future<void> save(String name, String entered) async {
      await container
          .read(deviceCredentialStoreProvider)
          .save(DeviceCredentialStore.bleIdentity(deviceId), name, entered);
      container.invalidate(provider);
      for (final service in serviceUuids) {
        container
            .read(
              serviceWritesProvider(
                serviceWriteKey(deviceId, service),
              ).notifier,
            )
            .wrote();
      }
    }

    final missing = [
      for (final credential in value.needed)
        if (!value.held.contains(credential.name)) credential,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      child: Column(
        children: [
          DeviceCredentialsCard(missing: missing, onSave: save),
          for (final credential in value.needed)
            if (value.held.contains(credential.name))
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: Text('${credential.name}: saved on this phone'),
                trailing: TextButton(
                  onPressed: () => promptForCredential(
                    context,
                    credential: credential,
                    onSave: (entered) => save(credential.name, entered),
                  ),
                  child: const Text('Change'),
                ),
              ),
        ],
      ),
    );
  }
}
