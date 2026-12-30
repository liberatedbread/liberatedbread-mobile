// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../providers/file_share_provider.dart';
import '../services/readings_export_service.dart';
import 'share_file.dart';
import 'snack.dart';

/// A copy made for the share sheet goes in the temporary directory, which no
/// backup takes. On a desktop the file itself is what was asked for.
final readingsExportServiceProvider = Provider<ReadingsExportService>(
  (ref) => ReadingsExportService(
    dirResolver: ref.watch(hasShareSheetProvider)
        ? getTemporaryDirectory
        : getApplicationDocumentsDirectory,
  ),
);

/// Hands saved readings on as a CSV file: to the share sheet, or on a desktop,
/// which has none, to a folder whose path is copied.
class ShareReadingsButton extends ConsumerWidget {
  /// The start of the file's name.
  final String name;

  /// Asked for on the tap.
  final CsvTable Function() table;

  const ShareReadingsButton({
    super.key,
    required this.name,
    required this.table,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSheet = ref.watch(hasShareSheetProvider);
    return TextButton(
      onPressed: () async {
        final messenger = ScaffoldMessenger.of(context);
        final share = ref.read(fileShareProvider);
        final exporter = ref.read(readingsExportServiceProvider);
        final origin = shareOriginOf(context);
        try {
          final file = await exporter.exportCsv(
            name,
            table(),
            replaceEarlier: hasSheet,
          );
          await shareOrCopyPath(
            file,
            hasSheet: hasSheet,
            share: share,
            origin: origin,
            messenger: messenger,
          );
        } on Object catch (e) {
          messenger.sayError(
            e,
            fallback: 'Could not share these readings.',
            context: 'readings export',
          );
        }
      },
      child: Text(hasSheet ? 'Share' : 'Export'),
    );
  }
}
