// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/print/printer_choices_store.dart';
import 'saved_device_provider.dart' show sharedPreferencesProvider;

/// How each label printer was last set, for the composer to start from.
final printerChoicesStoreProvider = Provider<PrinterChoicesStore>(
  (ref) => PrinterChoicesStore(ref.watch(sharedPreferencesProvider)),
);
