// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/hex.dart';
import '../core/log.dart';
import '../providers/network_control_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/ble_credentials.dart';
import '../services/spec_codec.dart';
import 'confirm_dialog.dart';
import 'decoded_value_widget.dart' show serviceWriteKey, serviceWritesProvider;
import 'device_credentials_card.dart';

/// Asks for the values a Bluetooth device's commands carry and the app has
/// not been given, such as a padlock's password. Draws nothing for a device
/// whose spec names none, and never opens the keychain for one.
class BleCredentialsSection extends ConsumerStatefulWidget {
  final String deviceId;
  final String specYaml;

  /// Whether the values are the bytes a command carries, typed as hex. One a
  /// session logs in with, such as a sprinkler's PIN, is kept as typed.
  final bool typedAsBytes;

  /// The device's services, whose readings are asked for again once there is
  /// something to log in with.
  final List<String> serviceUuids;

  const BleCredentialsSection({
    super.key,
    required this.deviceId,
    required this.specYaml,
    this.typedAsBytes = true,
    this.serviceUuids = const [],
  });

  @override
  ConsumerState<BleCredentialsSection> createState() =>
      _BleCredentialsSectionState();
}

class _BleCredentialsSectionState extends ConsumerState<BleCredentialsSection> {
  List<NetworkCredentialDto> _missing = const [];
  bool _anyHeld = false;

  String get _identity => bleCredentialIdentity(widget.deviceId);

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(BleCredentialsSection old) {
    super.didUpdateWidget(old);
    if (old.specYaml != widget.specYaml || old.deviceId != widget.deviceId) {
      unawaited(_refresh());
    }
  }

  Future<void> _refresh() async {
    final (yaml, identity) = (widget.specYaml, _identity);
    var missing = const <NetworkCredentialDto>[];
    var anyHeld = false;
    try {
      final asked = [
        for (final c
            in await ref.read(specCodecProvider).credentialsForDevice(yaml))
          if (c.mustBeAskedFor) c,
      ];
      if (!mounted) return;
      if (asked.isNotEmpty) {
        final held = await ref
            .read(deviceCredentialStoreProvider)
            .credentials(identity);
        missing = [
          for (final c in asked)
            if ((held[c.name] ?? '').isEmpty) c,
        ];
        anyHeld = missing.length < asked.length;
      }
    } catch (e) {
      // Not an error page: a send that needs one still says so by itself.
      Log.ble.debug('credential requirements unreadable', error: e);
    }
    if (!mounted || yaml != widget.specYaml || identity != _identity) return;
    setState(() {
      _missing = missing;
      _anyHeld = anyHeld;
    });
  }

  Future<void> _save(String name, String value) async {
    var kept = value;
    if (widget.typedAsBytes) {
      final bytes = tryParseHex(value);
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('enter it as hex bytes, like 01 aa 2f');
      }
      kept = bytesToHex(bytes);
    }
    final container = ProviderScope.containerOf(context, listen: false);
    await ref.read(deviceCredentialStoreProvider).save(_identity, name, kept);
    for (final service in widget.serviceUuids) {
      container
          .read(
            serviceWritesProvider(
              serviceWriteKey(widget.deviceId, service),
            ).notifier,
          )
          .wrote();
    }
    if (mounted) await _refresh();
  }

  Future<void> _forget() async {
    final confirmed = await confirmAction(
      context,
      title: 'Forget the saved keys?',
      message:
          'This phone forgets them. The device does not change, and you '
          'will need to type them again to control it.',
      confirmLabel: 'Forget',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(deviceCredentialStoreProvider).forget(_identity);
    } catch (e) {
      Log.ble.warning('could not forget saved keys', error: e);
      messenger?.showSnackBar(
        const SnackBar(content: Text('Could not forget the saved keys.')),
      );
    }
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (_missing.isEmpty && !_anyHeld) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_missing.isNotEmpty) ...[
            DeviceCredentialsCard(missing: _missing, onSave: _save),
            if (widget.typedAsBytes)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(
                  'Type them as hex bytes, like 01 aa 2f.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
          if (_anyHeld)
            TextButton.icon(
              onPressed: () => unawaited(_forget()),
              icon: const Icon(Icons.key_off_outlined),
              label: const Text('Forget saved keys'),
            ),
        ],
      ),
    );
  }
}
