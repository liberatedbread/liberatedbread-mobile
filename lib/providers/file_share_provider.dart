// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Handing a file to the system share sheet.

import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../services/plan_export_service.dart' show ExportedFile;

/// Shares [file] through the system share sheet.
///
/// [origin] is the on-screen rectangle of the control that asked, in global
/// coordinates. An iPad presents the sheet as a popover and REQUIRES that
/// anchor: without one share_plus throws and nothing is shared, which is
/// how every export failed on iPad ("Could not export this plan."). An
/// iPhone and Android ignore it. Callers get it from [shareOriginOf].
typedef FileShare = Future<void> Function(ExportedFile file, {Rect? origin});

/// [FileShare] for files that belong together and go to one place.
typedef FilesShare =
    Future<void> Function(List<ExportedFile> files, {Rect? origin});

/// Shares an exported file. Injected so widget tests never reach the
/// share_plus platform channel, the same way `urlOpenerProvider` is.
final fileShareProvider = Provider<FileShare>((ref) {
  final share = ref.watch(filesShareProvider);
  return (exported, {origin}) => share([exported], origin: origin);
});

/// Shares several exported files as one. Injected as [fileShareProvider] is.
final filesShareProvider = Provider<FilesShare>(
  (ref) => (exported, {origin}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final e in exported) XFile(e.file.path)],
        fileNameOverrides: [for (final e in exported) e.displayName],
        sharePositionOrigin: origin,
      ),
    );
  },
);

/// Whether this platform has a share sheet to hand a file to. Android and
/// iOS do; the desktops do not, and a screen there shows the saved path
/// instead. A provider so a widget test can take the mobile branch on a
/// desktop host.
final hasShareSheetProvider = Provider<bool>(
  (ref) => Platform.isAndroid || Platform.isIOS,
);

/// The global rectangle of the widget [context] belongs to, as the anchor
/// for a share sheet — or a small rectangle in the middle of the screen
/// when the widget is gone or was never laid out.
///
/// Never null and never empty, because the iPad's popover rejects both: a
/// menu item that has already closed, or a button scrolled away mid-await,
/// must still leave the sheet somewhere to point.
Rect shareOriginOf(BuildContext? context) {
  if (context != null && context.mounted) {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize && !box.size.isEmpty) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    final screen = MediaQuery.maybeSizeOf(context);
    if (screen != null && !screen.isEmpty) {
      return Rect.fromCenter(
        center: screen.center(Offset.zero),
        width: 1,
        height: 1,
      );
    }
  }
  return const Rect.fromLTWH(0, 0, 1, 1);
}
