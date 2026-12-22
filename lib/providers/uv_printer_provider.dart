// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/log.dart';
import '../models/uv_printer.dart';
import '../services/uv/simulated_uv_printer.dart';
import '../services/uv/uv_art_engine.dart';
import '../services/uv/uv_export_service.dart';
import '../services/uv/uv_printer_controller.dart';
import 'ble_provider.dart' show isMockMode;
import 'file_share_provider.dart';
import 'json_setting.dart';

/// The relief engine. Overridden in screen tests, which cannot make native
/// calls from inside their fake-async zone.
final uvArtEngineProvider = Provider<UvArtEngine>(
  (ref) => const RustUvArtEngine(),
);

/// The UV printers this app can drive right now.
///
/// Empty outside demo mode: no make has a driver yet, and until one does the
/// studio lays out and saves files. A driver's printers are added here, and
/// every screen that takes a [UvPrinterController] works with them.
final uvPrintersProvider = Provider<List<UvPrinterController>>((ref) {
  if (!isMockMode) return const [];
  final printers = [
    SimulatedUvPrinter.workshop(),
    SimulatedUvPrinter.compact(),
  ];
  ref.onDispose(() {
    for (final printer in printers) {
      unawaited(printer.dispose());
    }
  });
  return printers;
});

/// Where finished prints are written. Overridden in tests.
final uvExportServiceProvider = Provider<UvExportService>((ref) {
  // With no share sheet the file stays where it is written, so it goes where
  // its owner will look.
  final shares = ref.watch(hasShareSheetProvider);
  return UvExportService(
    temporary: shares,
    dirResolver: shares
        ? getTemporaryDirectory
        : () async =>
              await getDownloadsDirectory() ??
              await getApplicationDocumentsDirectory(),
  );
});

/// The printer and bed last laid out for.
class UvPrinterChoice {
  /// Null until one has been picked.
  final String? printerId;
  final String? bedId;
  final UvCustomPrinter other;

  const UvPrinterChoice({
    this.printerId,
    this.bedId,
    this.other = const UvCustomPrinter(),
  });
}

class UvPrinterChoiceNotifier extends AsyncNotifier<UvPrinterChoice> {
  static const key = 'uv_printer_choice_v1';

  @override
  Future<UvPrinterChoice> build() async {
    final json = await readJsonSetting(ref, key, log: Log.ui);
    final printer = json?['printer'];
    final bed = json?['bed'];
    return UvPrinterChoice(
      printerId: printer is String ? printer : null,
      bedId: bed is String ? bed : null,
      other:
          UvCustomPrinter.fromJson(json?['other']) ?? const UvCustomPrinter(),
    );
  }

  Future<void> choose(UvPrinterProfile printer, UvBed bed) async => _set(
    UvPrinterChoice(
      printerId: printer.id,
      bedId: bed.id,
      other: (await future).other,
    ),
  );

  /// Set the size of the printer the app does not know, and pick it.
  Future<void> setOther(UvCustomPrinter other) =>
      _set(UvPrinterChoice(printerId: otherUvPrinterId, other: other));

  Future<void> _set(UvPrinterChoice choice) async {
    // A choice made while the stored one is still being read would otherwise
    // be replaced by it.
    await future;
    state = AsyncData(choice);
    await writeJsonSetting(ref, key, {
      'printer': choice.printerId,
      'bed': choice.bedId,
      'other': choice.other.toJson(),
    });
  }
}

final uvPrinterChoiceProvider =
    AsyncNotifierProvider<UvPrinterChoiceNotifier, UvPrinterChoice>(
      UvPrinterChoiceNotifier.new,
    );

/// Every printer that can be laid out for: the ones the app can drive, the
/// ones it knows the size of, and the one its owner described.
List<UvPrinterProfile> uvPrinterProfiles(
  List<UvPrinterController> printers,
  UvCustomPrinter other,
) {
  final byId = {
    for (final printer in printers) printer.profile.id: printer.profile,
  };
  for (final profile in builtInUvPrinters) {
    byId.putIfAbsent(profile.id, () => profile);
  }
  return [...byId.values, other.profile];
}
