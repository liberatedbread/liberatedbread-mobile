// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Driving a UV printer, whoever made it.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/error_text.dart';
import '../../core/log.dart';
import '../../models/uv_printer.dart';

/// A UV printer refused, or could not be asked.
class UvPrinterException implements UserFacingException {
  @override
  final String message;

  const UvPrinterException(this.message);

  @override
  String toString() => message;
}

/// Everything a printer can be told.
sealed class UvCommand {
  const UvCommand();
}

class UvPrint extends UvCommand {
  final UvPrintJob job;
  const UvPrint(this.job);
}

/// Start [task], on [channels] only when it is done per channel.
class UvRunTask extends UvCommand {
  final UvPrinterTask task;
  final Set<String> channels;
  const UvRunTask(this.task, {this.channels = const {}});
}

/// Keep the [values] read off the pattern of [task], one for each of its
/// [UvCalibration.values].
class UvCalibrate extends UvCommand {
  final UvPrinterTask task;
  final List<double> values;
  const UvCalibrate(this.task, this.values);
}

enum UvAxis { x, y, z }

/// Move by [mm], negative being left, away and down.
class UvMove extends UvCommand {
  final UvAxis axis;
  final double mm;
  const UvMove(this.axis, this.mm);
}

/// Turn the light inside it on or off. For printers whose
/// [UvPrinterStatus.lightOn] is not null.
class UvLight extends UvCommand {
  final bool on;
  const UvLight({required this.on});
}

class UvPause extends UvCommand {
  const UvPause();
}

class UvResume extends UvCommand {
  const UvResume();
}

class UvStop extends UvCommand {
  const UvStop();
}

/// One printer, and everything the app can have it do.
///
/// The seam between the screens and the makes of printer. A driver says what
/// its printer has ([profile], [tasks], [jogSteps], [canPrint]), [report]s
/// how it is, and [send]s commands. The screens offer what it has and no
/// more, and [run] holds back whatever makes no sense yet, so neither is a
/// driver's to work out.
abstract class UvPrinterController {
  /// This one machine: its serial number, where it has one. What the app
  /// remembers of a printer is kept under it.
  final String id;

  /// What its owner calls it.
  final String name;

  final UvPrinterProfile profile;

  /// The `specKeyFor` of the spec it is driven from, where it has one. Ads for
  /// this kind of printer are found by it.
  String? get specKey => null;

  UvPrinterController({
    required this.id,
    required this.name,
    required this.profile,
  });

  /// What can be done to it besides printing, cleanings mildest first.
  List<UvPrinterTask> get tasks => const [];

  /// The distances it can be moved by hand, in mm, smallest first. Empty when
  /// it cannot be.
  List<double> get jogSteps => const [];

  /// Whether jobs can be sent to it. One that cannot be still has its
  /// controls, and the studio saves files for it.
  bool get canPrint => true;

  /// Drops the keys the app holds for this one printer, where it holds any.
  /// Null for a printer that needs none, which has nothing to forget.
  Future<void> Function()? get forget => null;

  /// Ask the printer how it is, and [report] the answer.
  Future<void> refresh();

  /// Pass [command] on. Completes once the printer has taken it, a job's
  /// files included: what it goes on to do is for [report]. Only what [run]
  /// let through comes here.
  @protected
  Future<void> send(UvCommand command);

  /// The latest word from the printer.
  UvPrinterStatus get status => _status;
  UvPrinterStatus _status = const UvPrinterStatus();

  /// Every change to [status]. It does not replay. The printer is asked how
  /// it is when someone starts to listen.
  Stream<UvPrinterStatus> get statusChanges => _changes.stream;
  late final _changes = StreamController<UvPrinterStatus>.broadcast(
    onListen: () => unawaited(_askQuietly()),
    onCancel: rest,
  );

  /// Nobody is watching any more. Lets go of whatever was only held to hear
  /// from the printer; [refresh] takes it up again.
  @protected
  void rest() {}

  Future<void> _askQuietly() async {
    try {
      await refresh();
    } on Object catch (e) {
      // Nobody asked for this one, so it only shows as a status not known.
      Log.ui.info('a UV printer did not say how it is', error: e);
    }
  }

  /// Why a print on [bed] cannot start now, or null when it can.
  String? printBlocker(UvBed bed) {
    final fitted = profile.beds.where((b) => b.id == status.bedId).firstOrNull;
    return status.printBlocker ??
        (fitted == null || fitted.id == bed.id
            ? null
            : 'The printer has its “${fitted.name}” on.');
  }

  /// The calibration that is due before [option] can be used, if one is.
  UvPrinterTask? calibrationFor(UvOption option) => tasks.where((task) {
    final pattern = task.pattern;
    return pattern is UvCalibration &&
        pattern.allows == option &&
        status.due.contains(task.id);
  }).firstOrNull;

  @protected
  void report(UvPrinterStatus status) {
    if (_changes.isClosed) return;
    _status = status;
    _changes.add(status);
  }

  bool _sending = false;

  /// Have the printer do [command], or throw why it cannot.
  @nonVirtual
  Future<void> run(UvCommand command) async {
    final now = status;
    final refusal = switch (command) {
      // Not held back while another command is on its way: this is what
      // someone reaches for when that one was a mistake.
      UvStop() => now.canStop ? null : 'This cannot be stopped.',
      // Nor is the light: it is no part of what the printer is doing.
      UvLight() =>
        now.lightOn == null ? 'This printer has no light to switch.' : null,
      _ when _sending => 'The printer is busy.',
      UvPause() => now.canPause ? null : 'This cannot be paused.',
      UvResume() => now.canResume ? null : 'There is nothing to resume.',
      UvPrint(:final job) => printBlocker(job.bed),
      UvRunTask() || UvCalibrate() || UvMove() => now.blocker,
    };
    if (refusal != null) throw UvPrinterException(refusal);
    if (command is UvStop || command is UvLight) return send(command);
    _sending = true;
    try {
      await send(command);
    } finally {
      _sending = false;
    }
  }

  @mustCallSuper
  Future<void> dispose() => _changes.close();
}
