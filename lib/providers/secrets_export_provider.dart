// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../services/secrets_export.dart';
import 'settings_store_provider.dart';

/// Builds a [SecretsExport] over the keychain-backed settings store.
///
/// The export file goes in the app's cache directory, inside a private
/// directory of its own: it holds passwords in clear text, so it belongs
/// where the OS treats it as disposable and where no other user can read it.
/// [SecretsExport.clearExports] removes it when the screen that made it
/// closes.
final secretsExportProvider = Provider<SecretsExport>(
  (ref) => SecretsExport(
    ref.watch(settingsStoreProvider),
    dirResolver: getApplicationCacheDirectory,
  ),
);
