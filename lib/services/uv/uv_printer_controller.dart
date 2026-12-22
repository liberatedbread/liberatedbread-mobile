// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Driving a UV printer, whoever made it.

import '../../core/error_text.dart';
import '../../models/uv_printer.dart';

/// A UV printer refused, or could not be asked.
class UvPrinterException implements UserFacingException {
  @override
  final String message;

  const UvPrinterException(this.message);

  @override
  String toString() => message;
}

/// One printer, and everything the app can have it do.
///
/// The seam between the screens and the makes of printer. A driver says what
/// its printer has ([tasks], [jog], [canPrint]) and the screens offer that
/// and no more, so a printer that cannot be jogged shows no jog buttons
/// rather than ones that fail.
abstract class UvPrinterController {
  /// Names this printer among the ones the app knows.
  String get id;

  /// What its owner calls it.
  String get name;

  UvPrinterProfile get profile;

  /// The latest word from the printer.
  UvPrinterStatus get status;

  /// Every change to [status]. A broadcast stream; it does not replay.
  Stream<UvPrinterStatus> get statusChanges;

  /// Empty when the printer takes no commands of this kind.
  List<UvPrinterTask> get tasks;

  /// Null when the printer cannot be moved by hand.
  UvJogSupport? get jog;

  /// Whether this driver can send a job at all. Whether one can start right
  /// now is [UvPrinterStatus.printBlocker].
  bool get canPrint;

  /// Ask the printer how it is.
  Future<void> refresh();

  /// Start one of [tasks], for [inks] only when the task is done per ink.
  /// Completes once the printer has taken it; [statusChanges] follows it.
  Future<void> runTask(UvPrinterTask task, {Set<UvInk> inks = const {}});

  /// Move by [amount] of [UvJogSupport.unit], negative being left, away and
  /// down.
  Future<void> move(UvAxis axis, double amount);

  /// Send [job] and start it. Completes once the printer has taken it.
  Future<void> print(UvPrintJob job);

  /// Stop what it is doing.
  Future<void> stop();

  Future<void> dispose();
}
