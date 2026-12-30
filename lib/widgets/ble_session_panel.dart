// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/log.dart';
import '../providers/ble_provider.dart';
import '../providers/ble_session_provider.dart';
import '../providers/network_control_provider.dart'
    show deviceCredentialStoreProvider;
import '../services/ble_credentials.dart';
import '../services/session_ble_service.dart';
import '../services/spec_codec.dart';
import 'confirm_dialog.dart';
import 'device_credentials_card.dart';

/// What stands between a device that only listens to its owner and the
/// controls under this: its details, once, and then how the connection those
/// open is doing.
class BleSessionPanel extends ConsumerWidget {
  final String deviceId;
  final String specYaml;
  final BleSessionSetup setup;

  const BleSessionPanel({
    super.key,
    required this.deviceId,
    required this.specYaml,
    required this.setup,
  });

  /// Read what is held again, and open the next session with it.
  void _changed(ProviderContainer container) {
    final ble = container.read(bleServiceProvider);
    if (ble is SessionBleService) ble.reset(deviceId);
    container.invalidate(
      bleSessionSetupProvider((deviceId: deviceId, specYaml: specYaml)),
    );
  }

  Future<void> _forget(BuildContext context, {required bool ask}) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (ask &&
        !await confirmAction(
          context,
          title: 'Forget these details?',
          message:
              'The controls go away until you enter them again. The device '
              'itself is not changed.',
          confirmLabel: 'Forget',
        )) {
      return;
    }
    try {
      await container
          .read(deviceCredentialStoreProvider)
          .forget(bleCredentialIdentity(deviceId));
      _changed(container);
    } catch (e) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorText(
              e,
              context: 'forget session details',
              fallback: 'Could not forget these details. Try again.',
              log: Log.ble,
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (setup: dto, :started) = setup;
    if (dto.problem case final problem?) {
      return _Notice(
        icon: Icons.key_off_outlined,
        text: problem,
        isError: true,
        action: 'Enter the details again',
        onAction: () => unawaited(_forget(context, ask: false)),
      );
    }
    if (dto.missing.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DeviceCredentialsCard(
              missing: [
                for (final credential in dto.missing)
                  NetworkCredentialDto(
                    name: credential.name,
                    description: credential.description,
                    neededBy: const [],
                    mustBeAskedFor: true,
                  ),
              ],
              onSave: (name, value) async {
                final container = ProviderScope.containerOf(
                  context,
                  listen: false,
                );
                await container
                    .read(deviceCredentialStoreProvider)
                    .save(bleCredentialIdentity(deviceId), name, value);
                _changed(container);
              },
            ),
            if (started)
              TextButton(
                onPressed: () => unawaited(_forget(context, ask: false)),
                child: const Text('Start over'),
              ),
          ],
        ),
      );
    }
    final status = ref.watch(bleSessionStatusProvider(deviceId));
    final failed = status.phase == BleSessionPhase.failed;
    return _Notice(
      icon: switch (status.phase) {
        BleSessionPhase.open => Icons.lock_outline,
        BleSessionPhase.failed => Icons.error_outline,
        _ => Icons.key_outlined,
      },
      text: switch (status.phase) {
        BleSessionPhase.open => 'Connected securely with your details.',
        BleSessionPhase.opening => 'Signing in to the device...',
        BleSessionPhase.failed =>
          status.error ?? 'Could not sign in to the device.',
        BleSessionPhase.closed => 'Your details are saved on this phone.',
      },
      isError: failed,
      action: failed ? 'Try again' : null,
      onAction: () {
        final ble = ref.read(bleServiceProvider);
        if (ble is! SessionBleService) return;
        // A failure is the status's to show.
        unawaited(ble.start(deviceId).catchError((Object _) {}));
      },
      secondary: 'Change details',
      onSecondary: () => unawaited(_forget(context, ask: true)),
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool isError;
  final String? action;
  final VoidCallback onAction;
  final String? secondary;
  final VoidCallback? onSecondary;

  const _Notice({
    required this.icon,
    required this.text,
    required this.isError,
    required this.action,
    required this.onAction,
    this.secondary,
    this.onSecondary,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isError
        ? theme.colorScheme.error
        : theme.colorScheme.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      text,
                      style: theme.textTheme.bodyMedium?.copyWith(color: color),
                    ),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                if (action case final action?)
                  FilledButton.tonal(onPressed: onAction, child: Text(action)),
                if (secondary case final secondary?)
                  TextButton(onPressed: onSecondary, child: Text(secondary)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
