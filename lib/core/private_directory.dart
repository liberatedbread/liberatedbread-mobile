// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'log.dart';

/// Tighten [dir] to owner-only on POSIX desktops.
///
/// `Directory.createTemp` creates with the process umask (0777 minus umask),
/// which is 0775 on a typical Linux desktop — readable and listable by other
/// local accounts. The mobile sandboxes are already per-app, and Windows has
/// per-user ACLs, so only the POSIX desktops need the explicit mode.
Future<void> restrictDirectory(Directory dir) async {
  if (!Platform.isLinux && !Platform.isMacOS) return;
  try {
    final result = await Process.run('chmod', ['700', dir.path]);
    if (result.exitCode != 0) {
      Log.app.warning(
        'could not restrict a private directory to its owner '
        '(chmod exited ${result.exitCode})',
      );
    }
  } catch (error) {
    Log.app.warning(
      'could not restrict a private directory to its owner',
      error: error,
    );
  }
}

/// [restrictDirectory], for a synchronous caller.
void restrictDirectorySync(Directory dir) {
  if (!Platform.isLinux && !Platform.isMacOS) return;
  try {
    final result = Process.runSync('chmod', ['700', dir.path]);
    if (result.exitCode != 0) {
      Log.app.warning(
        'could not restrict a private directory to its owner '
        '(chmod exited ${result.exitCode})',
      );
    }
  } catch (error) {
    Log.app.warning(
      'could not restrict a private directory to its owner',
      error: error,
    );
  }
}
