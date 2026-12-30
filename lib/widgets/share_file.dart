// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../providers/file_share_provider.dart' show FileShare;
import '../services/plan_export_service.dart' show ExportedFile;
import 'snack.dart';

/// Hands [file] to the share sheet, or on a desktop, which has none, copies
/// its path and says where it is.
Future<void> shareOrCopyPath(
  ExportedFile file, {
  required bool hasSheet,
  required FileShare share,
  required Rect origin,
  required ScaffoldMessengerState messenger,
}) async {
  if (hasSheet) return share([file], origin: origin);
  await Clipboard.setData(ClipboardData(text: file.file.path));
  messenger.say('Saved to ${file.file.path} (path copied)');
}
