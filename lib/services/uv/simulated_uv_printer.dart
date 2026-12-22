// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// UV printers that are not there, for demo mode and the tests.

import 'dart:async';

import '../../models/uv_printer.dart';
import 'uv_printer_controller.dart';

/// A printer that acts out what it is told.
///
/// Demo mode has two, deliberately unlike each other: one with everything
/// and one with little, so a screen that quietly assumes a feature shows it.
class SimulatedUvPrinter implements UvPrinterController {
  /// How long each step of a print or task takes.
  final Duration tick;

  /// How many steps a print or task has.
  static const _ticks = 20;

  final _changes = StreamController<UvPrinterStatus>.broadcast();
  Timer? _work;
  final Map<UvInk, double> _ink;

  /// Every job taken, for a test to look at.
  final List<UvPrintJob> jobs = [];

  @override
  final String id;
  @override
  final String name;
  @override
  final UvPrinterProfile profile;
  @override
  final List<UvPrinterTask> tasks;
  @override
  final UvJogSupport? jog;
  @override
  final bool canPrint;

  @override
  UvPrinterStatus status = const UvPrinterStatus();

  SimulatedUvPrinter({
    required this.id,
    required this.name,
    required this.profile,
    this.tasks = const [],
    this.jog,
    this.canPrint = true,
    this.tick = const Duration(milliseconds: 400),
  }) : _ink = {
         for (final (i, ink) in profile.inks.indexed) ink: 0.92 - 0.11 * i,
       };

  /// Everything the controls screen knows how to draw.
  factory SimulatedUvPrinter.workshop({
    Duration tick = const Duration(milliseconds: 400),
  }) => SimulatedUvPrinter(
    id: 'demo-workshop',
    name: 'Demo workshop printer',
    tick: tick,
    profile: const UvPrinterProfile(
      id: 'demo-workshop',
      name: 'Demo workshop printer',
      beds: [
        UvBed(id: 'full', name: 'Full bed', widthMm: 330, heightMm: 420),
        UvBed(id: 'small', name: 'Small bed', widthMm: 330, heightMm: 90),
      ],
      maxReliefMm: 5,
      inks: [
        UvInk.cyan,
        UvInk.magenta,
        UvInk.yellow,
        UvInk.black,
        UvInk.white,
        UvInk.gloss,
      ],
    ),
    jog: const UvJogSupport(
      axes: {UvAxis.x, UvAxis.y, UvAxis.z},
      steps: [1, 10, 50],
    ),
    tasks: const [
      UvPrinterTask(
        id: 'home',
        title: 'Home the head',
        group: UvTaskGroup.prepare,
        warning: 'The head crosses the whole bed. Take anything tall off it.',
      ),
      UvPrinterTask(
        id: 'stir-white',
        title: 'Stir the white ink',
        detail: 'White settles when the printer stands idle.',
        group: UvTaskGroup.prepare,
        usually: Duration(minutes: 2),
      ),
      UvPrinterTask(
        id: 'light-clean',
        title: 'Quick clean',
        group: UvTaskGroup.clean,
        usually: Duration(minutes: 3),
        inks: [
          UvInk.cyan,
          UvInk.magenta,
          UvInk.yellow,
          UvInk.black,
          UvInk.white,
          UvInk.gloss,
        ],
      ),
      UvPrinterTask(
        id: 'deep-clean',
        title: 'Deep clean',
        detail: 'For a channel a quick clean did not bring back.',
        group: UvTaskGroup.clean,
        usually: Duration(minutes: 12),
        warning: 'A deep clean uses a good deal of ink and cannot be stopped.',
      ),
      UvPrinterTask(
        id: 'nozzle-check',
        title: 'Print a nozzle check',
        detail: 'Gaps in the pattern are blocked nozzles.',
        group: UvTaskGroup.check,
        warning: 'It prints on whatever is on the bed. Put a test sheet down.',
      ),
    ],
  );

  /// Prints, says when it is done, and that is all.
  factory SimulatedUvPrinter.compact({
    Duration tick = const Duration(milliseconds: 400),
  }) => SimulatedUvPrinter(
    id: 'demo-compact',
    name: 'Demo compact printer',
    tick: tick,
    profile: const UvPrinterProfile(
      id: 'demo-compact',
      name: 'Demo compact printer',
      beds: [UvBed(id: 'bed', name: 'Bed', widthMm: 120, heightMm: 170)],
      maxReliefMm: 1,
    ),
    tasks: const [
      UvPrinterTask(id: 'clean', title: 'Clean', group: UvTaskGroup.clean),
    ],
  );

  @override
  Stream<UvPrinterStatus> get statusChanges => _changes.stream;

  void _set(
    UvPhase phase, {
    String? activity,
    double? progress,
    Duration? timeLeft,
    bool canStop = false,
  }) {
    if (_changes.isClosed) return;
    status = UvPrinterStatus(
      phase: phase,
      activity: activity,
      progress: progress,
      timeLeft: timeLeft,
      canStop: canStop,
      inks: [for (final e in _ink.entries) UvInkLevel(e.key, left: e.value)],
      faults: [
        for (final e in _ink.entries)
          if (e.value <= 0)
            UvFault('${e.key.label} has run out', blocksPrinting: true),
      ],
      bedId: profile.beds.first.id,
    );
    _changes.add(status);
  }

  void _requireFree() {
    if (status.phase.busy) {
      throw const UvPrinterException('The printer is busy.');
    }
  }

  /// Walk through [phase] and back to idle, spending [ink] of each of [inks].
  void _act(
    UvPhase phase,
    String activity, {
    required bool canStop,
    Iterable<UvInk> inks = const [],
    double ink = 0,
  }) {
    var done = 0;
    void show() => _set(
      phase,
      activity: activity,
      progress: done / _ticks,
      timeLeft: tick * (_ticks - done),
      canStop: canStop,
    );
    show();
    _work = Timer.periodic(tick, (timer) {
      done++;
      for (final i in inks) {
        final left = (_ink[i] ?? 0) - ink / _ticks;
        _ink[i] = left < 0 ? 0 : left;
      }
      if (done < _ticks) return show();
      timer.cancel();
      _set(UvPhase.idle);
    });
  }

  @override
  Future<void> refresh() async {
    if (!status.phase.busy) _set(UvPhase.idle);
  }

  @override
  Future<void> runTask(UvPrinterTask task, {Set<UvInk> inks = const {}}) async {
    _requireFree();
    final cleans = task.group == UvTaskGroup.clean;
    _act(
      UvPhase.maintenance,
      task.title,
      canStop: task.id != 'deep-clean',
      inks: !cleans
          ? const []
          : inks.isEmpty
          ? profile.inks
          : inks,
      ink: 0.02,
    );
  }

  @override
  Future<void> move(UvAxis axis, double amount) async {
    final support = jog;
    if (support == null || !support.axes.contains(axis)) {
      throw const UvPrinterException('This printer cannot be moved by hand.');
    }
    _requireFree();
    _set(UvPhase.moving, activity: 'Moving ${axis.name.toUpperCase()}');
    _work = Timer(tick, () => _set(UvPhase.idle));
  }

  @override
  Future<void> print(UvPrintJob job) async {
    if (!canPrint) {
      throw const UvPrinterException('This printer cannot be sent jobs.');
    }
    final blocker = status.printBlocker;
    if (blocker != null) throw UvPrinterException(blocker);
    jobs.add(job);
    _act(
      UvPhase.printing,
      job.name,
      canStop: true,
      inks: profile.inks,
      ink: 0.03,
    );
  }

  @override
  Future<void> stop() async {
    if (!status.phase.busy) return;
    if (!status.canStop) {
      throw const UvPrinterException('This cannot be stopped part way.');
    }
    _work?.cancel();
    _set(UvPhase.idle);
  }

  @override
  Future<void> dispose() async {
    _work?.cancel();
    await _changes.close();
  }
}
