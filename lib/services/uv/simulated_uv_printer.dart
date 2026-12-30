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
class SimulatedUvPrinter extends UvPrinterController {
  /// A print or task takes this many steps, each this long.
  static const steps = 20;
  static const step = Duration(milliseconds: 400);

  @override
  final List<UvPrinterTask> tasks;
  @override
  final List<double> jogSteps;

  /// Every command taken, for a test to look at.
  final List<UvCommand> taken = [];

  /// What it is doing, none of it when it is idle.
  UvPrinterStatus _doing = const UvPrinterStatus(phase: UvPhase.idle);
  Timer? _work;

  /// Takes that up again from a step of it, after a pause.
  void Function(int from)? _goOn;

  late UvBed _bed = profile.beds.first;

  List<UvSupply> _supplies;
  final List<UvFault> _faults;
  final Set<String> _due;
  final Map<String, List<double>> _calibrated = {};

  SimulatedUvPrinter({
    required super.id,
    required super.name,
    required super.profile,
    this.tasks = const [],
    this.jogSteps = const [],
    this._supplies = const [],
    this._faults = const [],
    Set<String> due = const {},
    this._light,
  }) : _due = {...due};

  /// Whether its light is on, for one that has a light.
  bool? _light;

  /// Everything the screens know how to draw.
  factory SimulatedUvPrinter.workshop() {
    const colours = ['Cyan', 'Magenta', 'Yellow', 'Black', _white, _gloss];
    return SimulatedUvPrinter(
      id: 'demo-workshop',
      name: 'Demo workshop printer',
      light: false,
      profile: const UvPrinterProfile(
        beds: [
          UvBed(id: 'full', name: 'Full bed', widthMm: 330, heightMm: 420),
          UvBed(id: 'small', name: 'Small bed', widthMm: 330, heightMm: 90),
        ],
        maxReliefMm: 5,
        layers: [
          UvLayers.whiteUnder,
          UvLayers.colour,
          UvLayers.whiteOver,
          UvLayers.whiteBetween,
        ],
        options: {UvOption.gloss, UvOption.bidirectional},
      ),
      jogSteps: const [1, 10, 50],
      supplies: [
        for (final (i, name) in colours.indexed)
          UvSupply(
            name,
            level: name == _white ? 0.08 : 0.92 - 0.11 * i,
            expires: name == _gloss ? DateTime(2025, 12) : null,
          ),
        const UvSupply(_fluid, level: 0.55),
        const UvSupply('Waste tank', level: 0.84, isWaste: true),
      ],
      faults: const [
        UvFault(
          'The air filter is worn',
          detail: 'Swap it within the next 40 hours of printing.',
        ),
      ],
      due: const {'bidirectional'},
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
          takes: Duration(minutes: 2),
          every: Duration(days: 1),
        ),
        UvPrinterTask(
          id: 'swap-bed',
          title: 'Swap the bed',
          detail: 'Moves the head aside to take one off and put the other on.',
          group: UvTaskGroup.prepare,
        ),
        UvPrinterTask(
          id: 'change-ink',
          title: 'Fit new ink',
          detail: 'For an ink that is low, or past its date.',
          group: UvTaskGroup.prepare,
          channels: colours,
        ),
        UvPrinterTask(
          id: 'clean',
          title: 'Quick clean',
          detail: 'For a few missing lines.',
          group: UvTaskGroup.clean,
          takes: Duration(minutes: 3),
          uses: '0.2 ml of each ink',
          channels: colours,
        ),
        UvPrinterTask(
          id: 'deep-clean',
          title: 'Deep clean',
          detail: 'For what a quick clean did not bring back.',
          group: UvTaskGroup.clean,
          takes: Duration(minutes: 9),
          uses: '1.5 ml of each ink',
          warning: 'It cannot be stopped once it starts.',
          channels: colours,
        ),
        UvPrinterTask(
          id: 'nozzles',
          title: 'Check the nozzles',
          detail: 'Gaps in the pattern are blocked nozzles.',
          group: UvTaskGroup.check,
          warning: _onTheBed,
          every: Duration(days: 1),
          pattern: UvNozzleCheck(),
        ),
        UvPrinterTask(
          id: 'bidirectional',
          title: 'Calibrate bidirectional printing',
          detail:
              'Do it again after changing the bed or the head, and on what '
              'you will print on: its height matters.',
          group: UvTaskGroup.check,
          warning: _onTheBed,
          pattern: UvCalibration(
            values: ['Left head', 'Right head'],
            min: -15,
            max: 15,
            step: 0.5,
            allows: UvOption.bidirectional,
          ),
        ),
        UvPrinterTask(
          id: 'wipe-lamp',
          title: 'Wipe the UV lamp',
          detail:
              'Turn the printer off and let the lamp cool. Wear gloves. Wipe '
              'the glass with a lint-free cloth and a little alcohol.',
          group: UvTaskGroup.care,
          every: Duration(days: 7),
          byHand: true,
        ),
        UvPrinterTask(
          id: 'store',
          title: 'Put it away for a while',
          detail: 'Fills the head with cleaning fluid so ink cannot dry in it.',
          group: UvTaskGroup.care,
          takes: Duration(minutes: 15),
          warning:
              'Do this before two weeks or more without printing. The ink in '
              'the head is lost, and it needs filling before the next print.',
        ),
      ],
    );
  }

  static const _white = 'White';
  static const _gloss = 'Gloss';
  static const _fluid = 'Cleaning fluid';

  static const _onTheBed =
      'It prints on whatever is on the bed. Put a test sheet down.';

  /// Prints, says when it is done, and that is all.
  factory SimulatedUvPrinter.compact() => SimulatedUvPrinter(
    id: 'demo-compact',
    name: 'Demo compact printer',
    profile: const UvPrinterProfile(
      beds: [UvBed(id: 'bed', name: 'Bed', widthMm: 120, heightMm: 170)],
      maxReliefMm: 1,
      resolutions: [300],
      asksHeightUpToMm: 60,
    ),
    tasks: const [
      UvPrinterTask(id: 'clean', title: 'Clean', group: UvTaskGroup.clean),
    ],
  );

  void _report([UvPrinterStatus? doing]) {
    _doing = doing ?? _doing;
    report(
      UvPrinterStatus(
        phase: _doing.phase,
        activity: _doing.activity,
        progress: _doing.progress,
        timeLeft: _doing.timeLeft,
        canPause: _doing.canPause,
        canStop: _doing.canStop,
        supplies: _supplies,
        faults: _faults,
        bedId: _bed.id,
        lightOn: _light,
        due: {..._due},
        calibrated: {..._calibrated},
      ),
    );
  }

  /// Walk through [phase] and back to idle, using up [ink] of each of
  /// [channels] on the way.
  void _act(
    UvPhase phase,
    String activity, {
    int from = 0,
    bool canStop = true,
    Set<String> channels = const {},
    double ink = 0,
    void Function()? then,
  }) {
    var done = from;
    _goOn = (from) => _act(
      phase,
      activity,
      from: from,
      canStop: canStop,
      channels: channels,
      ink: ink,
      then: then,
    );
    void show() => _report(
      UvPrinterStatus(
        phase: phase,
        activity: activity,
        progress: done / steps,
        timeLeft: step * (steps - done),
        canPause: phase == UvPhase.printing,
        canStop: canStop,
      ),
    );
    show();
    _work = Timer.periodic(step, (timer) {
      done++;
      _supplies = [
        for (final s in _supplies)
          if (s.level case final level? when channels.contains(s.name))
            UvSupply(
              s.name,
              level: (level - ink / steps).clamp(0, 1),
              expires: s.expires,
            )
          else
            s,
      ];
      if (done < steps) return show();
      timer.cancel();
      then?.call();
      _report(const UvPrinterStatus(phase: UvPhase.idle));
    });
  }

  /// The inks [job] is printed with.
  Set<String> _inksOf(UvPrintJob job) => {
    for (final s in _supplies)
      if (switch (s.name) {
        _white => job.layers != UvLayers.colour,
        _gloss => job.options.contains(UvOption.gloss),
        _fluid => false,
        _ => !s.isWaste,
      })
        s.name,
  };

  /// What [task] has changed, now that it is over.
  void _finish(UvPrinterTask task, Set<String> channels) {
    switch (task.id) {
      case 'swap-bed':
        _bed = profile.beds.firstWhere((bed) => bed.id != _bed.id);
      case 'change-ink':
        final expires = DateTime.now().add(const Duration(days: 365));
        _supplies = [
          for (final s in _supplies)
            channels.contains(s.name)
                ? UvSupply(s.name, level: 1, expires: expires)
                : s,
        ];
    }
    // A calibration is only done once its numbers are in.
    if (task.pattern == null) _due.remove(task.id);
  }

  @override
  Future<void> refresh() async => _report();

  @override
  Future<void> send(UvCommand command) async {
    taken.add(command);
    switch (command) {
      case UvPrint(:final job):
        _act(UvPhase.printing, job.name, channels: _inksOf(job), ink: 0.03);
      case UvRunTask(:final task, :final channels):
        _act(
          UvPhase.working,
          task.title,
          canStop: task.id != 'deep-clean',
          channels: channels,
          ink: 0.02,
          then: () => _finish(task, channels),
        );
      case UvCalibrate(:final task, :final values):
        _calibrated[task.id] = values;
        _due.remove(task.id);
        _report();
      case UvMove(:final axis):
        _act(
          UvPhase.working,
          'Moving ${axis.name.toUpperCase()}',
          from: steps - 1,
        );
      case UvPause():
        _work?.cancel();
        _report(
          UvPrinterStatus(
            phase: UvPhase.paused,
            activity: _doing.activity,
            progress: _doing.progress,
            canStop: true,
          ),
        );
      case UvResume():
        _goOn?.call(((_doing.progress ?? 0) * steps).round());
      case UvLight(:final on):
        _light = on;
        _report();
      case UvStop():
        _work?.cancel();
        _report(const UvPrinterStatus(phase: UvPhase.idle));
    }
  }

  @override
  Future<void> dispose() {
    _work?.cancel();
    return super.dispose();
  }
}
