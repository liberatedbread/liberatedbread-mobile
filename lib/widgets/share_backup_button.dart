// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/file_share_provider.dart';
import '../providers/radio_programmer_provider.dart';
import '../services/codeplug_backup_store.dart';
import 'snack.dart';

/// Hands [backup] to the share sheet, where there is one
/// ([hasShareSheetProvider]).
class ShareBackupButton extends ConsumerWidget {
  final CodeplugBackup backup;

  const ShareBackupButton(this.backup, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'Share backup',
    icon: const Icon(Icons.ios_share),
    onPressed: () async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await ref.read(shareCodeplugBackupProvider)(
          backup,
          origin: shareOriginOf(context),
        );
      } on Object catch (e) {
        messenger.sayError(
          e,
          fallback: 'Could not share that backup.',
          context: 'radio backup share',
        );
      }
    },
  );
}
