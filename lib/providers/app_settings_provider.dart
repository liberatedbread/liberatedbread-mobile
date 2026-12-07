// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The way out of a permission the system will not ask about again.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;

/// Opens this app's page in the system Settings — where Location, Local
/// Network and Bluetooth access are switched back on once the system has
/// stopped prompting for them.
///
/// Never throws: a platform with no such page (or a plugin that is not
/// registered) leaves the button doing nothing rather than raising an
/// unhandled error from a tap. A provider so a widget test can see the
/// button was pressed without reaching the permission_handler channel.
final appSettingsOpenerProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      await openAppSettings();
    } on Object {
      // Nothing to open; nothing useful to say about it either.
    }
  },
);
