// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The demo printers act out what they are told the way a real one would.
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

import '../../helpers/uv_fixtures.dart';

void main() {
  /// Run [body] against [printer] once it has said how it is.
  void withPrinter(
    SimulatedUvPrinter Function() make,
    void Function(FakeAsync time, SimulatedUvPrinter printer) body,
  ) => fakeAsync((time) {
    final printer = make();
    printer.refresh();
    body(time, printer);
    printer.dispose();
    time.flushMicrotasks();
  });

  UvPrint job(UvPrinterController printer) =>
      UvPrint(testUvJob(printer.profile.beds.first));

  for (final (name, make) in [
    ('workshop', SimulatedUvPrinter.workshop),
    ('compact', SimulatedUvPrinter.compact),
  ]) {
    test('the $name printer prints from start to finish, saying so', () {
      withPrinter(make, (time, printer) {
        final seen = <UvPrinterStatus>[];
        printer.statusChanges.listen(seen.add);
        printer.run(job(printer));
        time.flushMicrotasks();
        expect(printer.status.phase, UvPhase.printing);
        time.elapse(const Duration(minutes: 1));
        expect(printer.status.phase, UvPhase.idle);
        final progress = [for (final s in seen) ?s.progress];
        expect(progress.length, greaterThan(5));
        expect(progress, [...progress]..sort());
      });
    });

    test('the $name printer runs every task it offers', () {
      withPrinter(make, (time, printer) {
        for (final task in printer.tasks) {
          printer.run(UvRunTask(task));
          time.flushMicrotasks();
          expect(printer.status.busy, isTrue, reason: task.title);
          time.elapse(const Duration(minutes: 1));
          expect(printer.status.phase, UvPhase.idle, reason: task.title);
        }
      });
    });
  }

  test('a print pauses, picks up where it was, and stops for good', () {
    withPrinter(SimulatedUvPrinter.compact, (time, printer) {
      printer.run(job(printer));
      time.elapse(SimulatedUvPrinter.step * 5);
      printer.run(const UvPause());
      final paused = printer.status;
      expect(paused.phase, UvPhase.paused);
      time.elapse(const Duration(minutes: 1));
      expect(printer.status, paused);

      printer.run(const UvResume());
      time.flushMicrotasks();
      expect(printer.status.phase, UvPhase.printing);
      expect(printer.status.progress, paused.progress);
      printer.run(const UvStop());
      time.elapse(const Duration(minutes: 1));
      expect(printer.status.phase, UvPhase.idle);
    });
  });

  test('cleaning uses up the channels cleaned and no others', () {
    withPrinter(SimulatedUvPrinter.workshop, (time, printer) {
      double level(String name) =>
          printer.status.supplies.firstWhere((s) => s.name == name).level!;
      final (white, cyan) = (level('White'), level('Cyan'));
      final clean = printer.tasks.firstWhere((t) => t.id == 'clean');
      printer.run(UvRunTask(clean, channels: {'White'}));
      time.elapse(const Duration(minutes: 1));
      expect(level('White'), closeTo(white - 0.02, 1e-9));
      expect(level('Cyan'), cyan);
    });
  });

  test('a calibration is due until its numbers are in', () {
    withPrinter(SimulatedUvPrinter.workshop, (time, printer) {
      final task = printer.calibrationFor(UvOption.bidirectional)!;
      printer.run(UvRunTask(task));
      time.elapse(const Duration(minutes: 1));
      expect(printer.calibrationFor(UvOption.bidirectional), task);
      printer.run(UvCalibrate(task, const [-2.5, 1]));
      time.flushMicrotasks();
      expect(printer.calibrationFor(UvOption.bidirectional), isNull);
      expect(printer.status.calibrated[task.id], [-2.5, 1]);
    });
  });

  test('a print that runs an ink out blocks the next, by name', () {
    withPrinter(SimulatedUvPrinter.workshop, (time, printer) {
      while (printer.printBlocker(printer.profile.beds.first) == null) {
        printer.run(job(printer));
        time.elapse(const Duration(minutes: 1));
      }
      expect(printer.status.printBlocker, 'White has run out.');
      expect(printer.status.phase, UvPhase.idle);
    });
  });
}
