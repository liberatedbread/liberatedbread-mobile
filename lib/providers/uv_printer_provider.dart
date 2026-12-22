// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../models/uv_printer.dart';
import '../services/uv/simulated_uv_printer.dart';
import '../services/uv/uv_art_engine.dart';
import '../services/uv/uv_job.dart';
import '../services/uv/uv_printer_controller.dart';
import 'ble_provider.dart' show isMockMode;
import 'json_setting.dart';

/// The UV printers this app can drive right now.
///
/// Empty outside demo mode, since no make has a driver yet, and while it is
/// empty the app does not show that it can print on one at all. A driver's
/// printers are added here, and that is all it takes: every screen works with
/// any [UvPrinterController].
final uvPrintersProvider = Provider<List<UvPrinterController>>(
  (ref) => isMockMode ? ref.watch(simulatedUvPrintersProvider) : const [],
);

/// The printers of demo mode, which are only pretending.
final simulatedUvPrintersProvider = Provider<List<UvPrinterController>>((ref) {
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

/// The relief engine. Overridden in screen tests, which cannot make native
/// calls from inside their fake-async zone.
final uvArtEngineProvider = Provider<UvArtEngine>(
  (ref) => const RustUvArtEngine(),
);

/// Makes the folder for the files of the print called [name]: with its
/// owner's downloads if they are to [keep] them, or one that is only passed
/// through. Overridden in tests.
final uvFolderProvider =
    Provider<Future<Directory> Function(String name, {required bool keep})>(
      (ref) =>
          (name, {required keep}) async => keep
          ? keptUvFolder(
              await getDownloadsDirectory() ??
                  await getApplicationDocumentsDirectory(),
              name,
            )
          : passingUvFolder(await getTemporaryDirectory()),
    );

/// When each printer's tasks were last done from here.
class UvCareLog {
  final Map<String, DateTime> _done;

  const UvCareLog([this._done = const {}]);

  static String _key(UvPrinterController printer, UvPrinterTask task) =>
      '${printer.id}/${task.id}';

  DateTime? last(UvPrinterController printer, UvPrinterTask task) =>
      _done[_key(printer, task)];

  /// Whether [task] wants doing: the printer says so, or it has been longer
  /// than it should be. One never done from here is not called overdue, since
  /// it may well have been done at the printer.
  bool isDue(UvPrinterController printer, UvPrinterTask task) {
    if (printer.status.due.contains(task.id)) return true;
    final (last, every) = (this.last(printer, task), task.every);
    return last != null &&
        every != null &&
        DateTime.now().difference(last) > every;
  }
}

class UvCareLogNotifier extends AsyncNotifier<UvCareLog> {
  static const key = 'uv_care_log_v1';

  @override
  Future<UvCareLog> build() async {
    final stored = await readJsonSetting(ref, key) ?? const {};
    return UvCareLog({
      for (final MapEntry(key: task, value: at) in stored.entries)
        if (at is String) task: ?DateTime.tryParse(at),
    });
  }

  /// [task] was done, or at least begun, just now.
  Future<void> done(UvPrinterController printer, UvPrinterTask task) async {
    final log = {
      ...(await future)._done,
      UvCareLog._key(printer, task): DateTime.now(),
    };
    state = AsyncData(UvCareLog(log));
    await writeJsonSetting(ref, key, {
      for (final MapEntry(key: task, value: at) in log.entries)
        task: at.toIso8601String(),
    });
  }
}

final uvCareLogProvider = AsyncNotifierProvider<UvCareLogNotifier, UvCareLog>(
  UvCareLogNotifier.new,
);
