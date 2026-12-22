// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What every UvPrinterController has to do, run against both demo printers.
// A real driver's tests belong in the same table.
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

final _job = UvPrintJob(
  name: 'cat',
  bedId: 'bed',
  xMm: 0,
  yMm: 0,
  widthMm: 10,
  heightMm: 10,
  dpi: 300,
  artworkPng: Uint8List(1),
);

void main() {
  for (final (name, make) in [
    ('workshop', SimulatedUvPrinter.workshop),
    ('compact', SimulatedUvPrinter.compact),
  ]) {
    group('the $name printer', () {
      /// Run [body] against a printer that has been asked how it is.
      void withPrinter(
        void Function(FakeAsync time, SimulatedUvPrinter printer) body,
      ) => fakeAsync((time) {
        final printer = make();
        printer.refresh();
        time.flushMicrotasks();
        body(time, printer);
        printer.dispose();
        time.flushMicrotasks();
      });

      /// The exception [command] ends in, if any.
      Object? refusal(FakeAsync time, Future<void> Function() command) {
        Object? thrown;
        command().catchError((Object e) => thrown = e);
        time.flushMicrotasks();
        return thrown;
      }

      test('does not claim to know how it is before asking', () {
        expect(make().status.phase, UvPhase.unknown);
        withPrinter((_, p) => expect(p.status.phase, UvPhase.idle));
      });

      test('prints from start to finish, and says so all the way', () {
        withPrinter((time, printer) {
          final seen = <UvPrinterStatus>[];
          printer.statusChanges.listen(seen.add);
          expect(refusal(time, () => printer.print(_job)), isNull);
          expect(printer.jobs.single, _job);
          expect(printer.status.phase, UvPhase.printing);
          expect(printer.status.canStop, isTrue);

          time.elapse(const Duration(minutes: 1));
          expect(printer.status.phase, UvPhase.idle);
          final progress = [for (final s in seen) ?s.progress];
          expect(progress.length, greaterThan(5));
          expect(progress, [...progress]..sort());
          expect(seen.last, printer.status);
        });
      });

      test('takes one thing at a time', () {
        withPrinter((time, printer) {
          refusal(time, () => printer.print(_job));
          for (final again in [
            () => printer.print(_job),
            () => printer.runTask(printer.tasks.first),
          ]) {
            expect(refusal(time, again), isA<UvPrinterException>());
          }
          expect(printer.jobs, hasLength(1));
        });
      });

      test('stops when told to, and stays stopped', () {
        withPrinter((time, printer) {
          refusal(time, () => printer.print(_job));
          time.elapse(const Duration(seconds: 2));
          expect(refusal(time, printer.stop), isNull);
          expect(printer.status.phase, UvPhase.idle);
          time.elapse(const Duration(minutes: 1));
          expect(printer.status.phase, UvPhase.idle);
        });
      });

      test('runs every task it offers', () {
        withPrinter((time, printer) {
          for (final task in printer.tasks) {
            expect(refusal(time, () => printer.runTask(task)), isNull);
            expect(printer.status.phase.busy, isTrue, reason: task.title);
            time.elapse(const Duration(minutes: 1));
            expect(printer.status.phase, UvPhase.idle, reason: task.title);
          }
        });
      });

      test('moves on the axes it offers and refuses the others', () {
        withPrinter((time, printer) {
          for (final axis in UvAxis.values) {
            final offered = printer.jog?.axes.contains(axis) ?? false;
            expect(
              refusal(time, () => printer.move(axis, 1)),
              offered ? isNull : isA<UvPrinterException>(),
              reason: axis.name,
            );
            time.elapse(const Duration(seconds: 5));
          }
        });
      });
    });
  }

  test('a print that runs an ink out blocks the next, by name', () {
    fakeAsync((time) {
      final printer = SimulatedUvPrinter.workshop();
      printer.refresh();
      time.flushMicrotasks();
      while (printer.status.printBlocker == null) {
        printer.print(_job);
        time.elapse(const Duration(minutes: 1));
      }
      expect(printer.status.printBlocker, 'Gloss has run out');
      expect(printer.status.phase, UvPhase.idle);
      printer.dispose();
      time.flushMicrotasks();
    });
  });
}
