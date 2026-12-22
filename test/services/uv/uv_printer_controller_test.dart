// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What every UV printer gets from the base class, so that no driver has to
// work it out.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

import '../../helpers/uv_fixtures.dart';

const _clean = UvPrinterTask(
  id: 'clean',
  title: 'Clean',
  group: UvTaskGroup.clean,
);
const _bidirectional = UvPrinterTask(
  id: 'bidirectional',
  title: 'Calibrate',
  group: UvTaskGroup.check,
  pattern: UvCalibration(
    min: -5,
    max: 5,
    step: 1,
    allows: UvOption.bidirectional,
  ),
);

/// The least a driver can be.
class _Driver extends UvPrinterController {
  final List<UvCommand> sent = [];
  UvPrinterStatus answer = const UvPrinterStatus(phase: UvPhase.idle);
  Object? failure;
  Completer<void>? gate;

  _Driver() : super(id: 'd', name: 'Driver', profile: testUvProfile);

  @override
  List<UvPrinterTask> get tasks => const [_clean, _bidirectional];

  @override
  Future<void> refresh() async {
    if (failure case final failure?) throw failure;
    report(answer);
  }

  @override
  Future<void> send(UvCommand command) async {
    sent.add(command);
    await gate?.future;
    if (failure case final failure?) throw failure;
  }
}

/// One that says nothing of itself beyond what it must.
class _Silent extends UvPrinterController {
  _Silent() : super(id: 's', name: 'Silent', profile: testUvProfile);

  @override
  Future<void> refresh() async {}

  @override
  Future<void> send(UvCommand command) async {}
}

void main() {
  final print = UvPrint(testUvJob(testUvProfile.beds.first));
  late _Driver printer;
  setUp(() => printer = _Driver());
  tearDown(() => printer.dispose());

  Future<void> be(UvPrinterStatus status) {
    printer.answer = status;
    return printer.refresh();
  }

  Matcher refuses(String why) =>
      throwsA(isA<UvPrinterException>().having((e) => e.message, 'why', why));

  test('a driver that names no extras is taken to have none', () {
    final silent = _Silent();
    addTearDown(silent.dispose);
    expect(silent.tasks, isEmpty);
    expect(silent.jogSteps, isEmpty);
    expect(silent.canPrint, isTrue);
  });

  test('it is asked how it is when someone looks', () async {
    expect(printer.status.phase, UvPhase.unknown);
    final seen = <UvPhase>[];
    final looking = printer.statusChanges.listen((s) => seen.add(s.phase));
    await pumpEventQueue();
    expect(seen, [UvPhase.idle]);
    await looking.cancel();
  });

  test('one that does not answer is not known, which nobody is told', () async {
    printer.failure = StateError('no route');
    final looking = printer.statusChanges.listen((_) {});
    await pumpEventQueue();
    expect(printer.status.phase, UvPhase.unknown);
    await looking.cancel();
  });

  test('only what makes sense now reaches the driver', () async {
    const task = UvRunTask(_clean);
    const move = UvMove(UvAxis.x, 1);
    const calibrate = UvCalibrate(_bidirectional, [1]);
    final all = [
      print,
      task,
      move,
      calibrate,
      const UvPause(),
      const UvResume(),
      const UvStop(),
    ];
    for (final (status, allowed) in [
      (const UvPrinterStatus(), <UvCommand>[]),
      (const UvPrinterStatus(phase: UvPhase.offline), <UvCommand>[]),
      (
        const UvPrinterStatus(phase: UvPhase.idle),
        [print, task, move, calibrate],
      ),
      (const UvPrinterStatus(phase: UvPhase.working), <UvCommand>[]),
      (
        const UvPrinterStatus(
          phase: UvPhase.printing,
          canPause: true,
          canStop: true,
        ),
        [const UvPause(), const UvStop()],
      ),
      (
        const UvPrinterStatus(phase: UvPhase.paused, canStop: true),
        [const UvResume(), const UvStop()],
      ),
      // Nothing to print with, but cleaning and care go on.
      (
        const UvPrinterStatus(
          phase: UvPhase.idle,
          supplies: [UvSupply('White', level: 0)],
        ),
        [task, move, calibrate],
      ),
    ]) {
      await be(status);
      printer.sent.clear();
      for (final command in all) {
        try {
          await printer.run(command);
        } on UvPrinterException {
          // Held back, as the list below says.
        }
      }
      expect(printer.sent, allowed, reason: '${status.phase}');
    }
  });

  test('a refusal says why', () async {
    await expectLater(
      printer.run(print),
      refuses('The printer has not said how it is.'),
    );
    await be(const UvPrinterStatus(phase: UvPhase.working));
    await expectLater(printer.run(print), refuses('The printer is busy.'));
    await expectLater(
      printer.run(const UvStop()),
      refuses('This cannot be stopped.'),
    );
    // And in a log too.
    expect(
      '${const UvPrinterException('The lid is open.')}',
      'The lid is open.',
    );
  });

  test('one command at a time, but stopping never waits', () async {
    await be(const UvPrinterStatus(phase: UvPhase.idle, canStop: true));
    final gate = printer.gate = Completer<void>();
    final first = printer.run(const UvRunTask(_clean));
    await expectLater(printer.run(print), refuses('The printer is busy.'));
    final stop = printer.run(const UvStop());
    expect(printer.sent, [isA<UvRunTask>(), isA<UvStop>()]);
    gate.complete();
    await (first, stop).wait;

    // A command that failed does not hold up the next.
    printer.failure = StateError('no');
    await expectLater(printer.run(print), throwsStateError);
    printer.failure = null;
    await printer.run(print);
  });

  test('a job is for the bed that is on', () async {
    final [big, small] = testUvProfile.beds;
    await be(const UvPrinterStatus(phase: UvPhase.idle, bedId: 'small'));
    expect(printer.printBlocker(small), isNull);
    expect(printer.printBlocker(big), 'The printer has its “Small” on.');
    await expectLater(printer.run(print), throwsA(isA<UvPrinterException>()));
    // One nobody has heard of is no reason to refuse.
    await be(const UvPrinterStatus(phase: UvPhase.idle, bedId: 'rotary'));
    expect(printer.printBlocker(big), isNull);
  });

  test('an option waits for its calibration while that is due', () async {
    await be(
      const UvPrinterStatus(phase: UvPhase.idle, due: {'bidirectional'}),
    );
    expect(printer.calibrationFor(UvOption.bidirectional), _bidirectional);
    expect(printer.calibrationFor(UvOption.gloss), isNull);
    await be(const UvPrinterStatus(phase: UvPhase.idle));
    expect(printer.calibrationFor(UvOption.bidirectional), isNull);
  });

  test('news after it is disposed of goes nowhere', () async {
    await printer.dispose();
    await be(const UvPrinterStatus(phase: UvPhase.idle));
    expect(printer.status.phase, UvPhase.unknown);
  });
}
