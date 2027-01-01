// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The eufyMake UV Printer E1, from `eufymake-e1.yaml` in the protocol specs.

import 'dart:async';

import '../../core/error_text.dart';
import '../../core/log.dart';
import '../../models/uv_printer.dart';
import 'e1_link.dart';
import 'uv_printer_controller.dart';

/// Drives an E1.
///
/// Its status is a stream of messages by number, each about one thing, so the
/// latest of each is kept and [UvPrinterStatus] is worked out from those.
///
/// It does not print yet. A job goes over P2P only, as a file sealed in a way
/// that is not known, so the studio saves files for it instead. Nor are there
/// arrows to move it by: it takes the jog command, but what a step of it
/// measures is not known. Homing it was tried on one, and works.
///
/// It is reached on its own network when it is there, and through its maker's
/// cloud when it is not ([openE1Link]); [UvPrinterStatus.route] says which.
///
/// The tasks were seen working over P2P. That the cloud passes them on too is
/// likely and not proven, so one counts as taken only when the printer says so.
class E1Printer extends UvPrinterController {
  /// How long the printer gets to answer.
  static const patience = Duration(seconds: 10);

  /// How often to ask how it is while someone is looking.
  static const askEvery = Duration(seconds: 40);

  /// How long what it said last still counts.
  static const _fresh = Duration(minutes: 2);

  /// In the order the printer lists them.
  static const _inks = ['Cyan', 'Magenta', 'Yellow', 'Black', 'White', 'Gloss'];

  final E1Connect _connect;

  /// Whether the printer is on this very network, asked without the cloud.
  final Future<bool> Function() _isNearby;

  @override
  final Future<void> Function()? forget;

  Future<E1Link>? _link;

  /// The way the open link goes, for as long as one is open.
  UvRoute? _route;
  Timer? _asking;

  /// The latest of each kind of message, by its `commandType`, for as long as
  /// it counts: its ink says nothing of what it is doing.
  final Map<int, E1Message> _said = {};

  /// What ends that for each.
  final Map<int, Timer> _until = {};
  final _heard = StreamController<E1Message>.broadcast();

  E1Printer({
    required super.id,
    required super.name,
    required this._connect,
    required this._isNearby,
    this.forget,
  }) : super(
         profile: const UvPrinterProfile(
           beds: [
             UvBed(
               id: 'standard',
               name: 'Standard flatbed',
               widthMm: 330,
               heightMm: 420,
             ),
             // One shop has it as 335 x 90. This is what fits either way.
             UvBed(
               id: 'mini',
               name: 'Mini flatbed',
               widthMm: 330,
               heightMm: 90,
             ),
           ],
           maxReliefMm: 5,
           // What its own software sends it.
           resolutions: [720, 300],
         ),
       );

  @override
  String get specKey =>
      'eufyMake E1 / AnkerMake M5 / M5C (cloud-auth, LAN/P2P control)|'
      'Anker (eufyMake / AnkerMake)';

  @override
  bool get canPrint => false;

  @override
  List<UvPrinterTask> get tasks => [for (final (task, _) in _tasks) task];

  /// What it can be told to do, and the message that does. `area` is filled in
  /// with the channels it is for.
  static const List<(UvPrinterTask, E1Message)> _tasks = [
    (
      UvPrinterTask(
        id: 'home',
        title: 'Home the head',
        detail: 'Sends the head and the bed back to where they start from.',
        group: UvTaskGroup.prepare,
        warning: 'The head and the bed move. Take anything tall off the bed.',
      ),
      {'commandType': 1143, 'value': 0},
    ),
    (
      UvPrinterTask(
        id: 'regular-clean',
        title: 'Regular clean',
        detail: 'For a few missing lines.',
        group: UvTaskGroup.clean,
        channels: _inks,
      ),
      {'commandType': 1102, 'value': 1, 'area': null},
    ),
    (
      UvPrinterTask(
        id: 'enhanced-clean',
        title: 'Enhanced clean',
        detail: 'For what a regular clean did not bring back.',
        group: UvTaskGroup.clean,
        takes: Duration(minutes: 3),
        warning: _uninterrupted,
      ),
      {'commandType': 1201, 'value': 1, 'count': 2},
    ),
    (
      UvPrinterTask(
        id: 'long-clean',
        title: 'Long clean',
        group: UvTaskGroup.clean,
        takes: Duration(minutes: 9),
        warning: _uninterrupted,
        channels: _inks,
      ),
      {'commandType': 1116, 'value': 1, 'area': null},
    ),
    (
      UvPrinterTask(
        id: 'deep-clean',
        title: 'Deep clean',
        detail: 'The last resort before asking eufyMake.',
        group: UvTaskGroup.clean,
        takes: Duration(minutes: 45),
        warning: _uninterrupted,
      ),
      {'commandType': 1207, 'value': 1},
    ),
    (
      UvPrinterTask(
        id: 'test-print',
        title: 'Print its test pattern',
        detail: 'Gaps in the pattern are blocked nozzles.',
        group: UvTaskGroup.check,
        warning: 'It prints on whatever is on the bed. Put a test sheet down.',
        pattern: UvNozzleCheck(),
      ),
      {'commandType': 1064, 'mode': 4, 'value': 0},
    ),
    (
      UvPrinterTask(
        id: 'white-recovery',
        title: 'Recover the white ink',
        detail: 'For white that has settled or prints weakly.',
        group: UvTaskGroup.care,
        warning: _uninterrupted,
      ),
      {'commandType': 1188, 'value': 1},
    ),
  ];

  static const _uninterrupted =
      'It uses ink, and cannot be stopped from here once it starts.';

  @override
  Future<void> refresh() async {
    _asking ??= Timer.periodic(askEvery, (_) => refresh().ignore());
    try {
      await _ask(
        {'commandType': e1StatusQuery, 'value': 0},
        (_) => true,
        orElse:
            'The printer did not answer. Check that it is on, and on your '
            'network or connected to the internet.',
      );
    } on Object catch (e) {
      Log.hub.info('e1: no answer to how it is: $e');
      final watched = _asking != null;
      if (watched && _said.isEmpty) unawaited(_reportLost(e));
      rethrow;
    }
  }

  @override
  Future<void> send(UvCommand command) {
    final message = switch (command) {
      UvRunTask(:final task, :final channels) => {
        for (final MapEntry(:key, :value)
            in _tasks.firstWhere((t) => t.$1.id == task.id).$2.entries)
          key: key == 'area'
              ? [for (final ink in _inks) channels.contains(ink) ? 1 : 0]
              : value,
      },
      // Only offered while the test pattern prints.
      UvStop() => {'commandType': 1064, 'mode': 4, 'value': 1},
      UvLight() ||
      UvPrint() ||
      UvCalibrate() ||
      UvMove() ||
      UvPause() ||
      UvResume() => throw const UvPrinterException(
        'This app cannot have an E1 do that yet.',
      ),
    };
    final before = _doing(_said[1000]);
    Log.hub.info(
      'e1: asking for ${command.runtimeType} (${message['commandType']})',
    );
    return _ask(
      message,
      // It echoes a command it takes. Doing something else than before is as
      // good an answer.
      (said) => switch (said['commandType']) {
        1000 => _doing(said) != before,
        // To some it adds a `reply`, and to others only a `value`.
        final kind =>
          kind == message['commandType'] &&
              (said['reply'] != null || said['value'] != null),
      },
      orElse:
          'The printer did not say whether it took that. See what it is doing '
          'before you try again.',
    );
  }

  /// Send [message] and wait for something the printer says that [answers] it,
  /// or fail with [orElse].
  Future<void> _ask(
    E1Message message,
    bool Function(E1Message said) answers, {
    required String orElse,
  }) async {
    final link = await _linked();
    final answered = Completer<void>();
    final heard = <int>{};
    final listening = _heard.stream.listen((said) {
      heard.add(said['commandType'] as int);
      if (!answered.isCompleted && answers(said)) answered.complete();
    });
    try {
      await link.send(message);
      await answered.future.timeout(
        patience,
        onTimeout: () {
          Log.hub.warning(
            'e1: no answer to ${message['commandType']} in '
            '${formatElapsed(patience)} (${link.route.name}); it said '
            '${heard.isEmpty ? 'nothing' : heard.join(', ')}',
          );
          throw UvPrinterException(orElse);
        },
      );
    } finally {
      unawaited(listening.cancel());
    }
  }

  /// The link that is open, or a new one.
  Future<E1Link> _linked() async {
    final last = _link;
    if (last != null) {
      try {
        final link = await last;
        if (link.isOpen) return link;
      } on Object {
        // Whoever opened that one was told.
      }
      _letGo(last);
    }
    _link ??= _connect(_hear);
    final next = _link!;
    try {
      final link = await next;
      if (next == _link && _route != link.route) {
        _route = link.route;
        if (_said.isNotEmpty) report(_status());
      }
      return link;
    } on Object {
      _letGo(next);
      rethrow;
    }
  }

  /// Close [link], unless another has taken its place.
  void _letGo(Future<E1Link>? link) {
    if (link == null || link != _link) return;
    _link = null;
    _route = null;
    link.then((link) => link.close()).ignore();
  }

  void _hear(E1Message message) {
    if (_heard.isClosed) return;
    final kind = message['commandType'] as int;
    if (kind == 1000 && _doing(message) != _doing(_said[1000])) {
      final (state, step) = _doing(message);
      Log.hub.info('e1: now in state $state/$step');
      // How far along the last thing was says nothing about this one.
      _forget(_progress.values);
    }
    // The long cleans also say what they will use under the number they say
    // how far along they are, and the one is not to wipe out the other.
    _said[kind] = _progress.containsValue(kind)
        ? {...?_said[kind], ...message}
        : message;
    _until[kind]?.cancel();
    _until[kind] = Timer(_fresh, () {
      _forget([kind]);
      _said.isEmpty ? unawaited(_reportLost()) : report(_status());
    });
    _heard.add(message);
    report(_status());
  }

  void _forget(Iterable<int> kinds) {
    for (final kind in kinds.toList()) {
      _said.remove(kind);
      _until.remove(kind)?.cancel();
    }
  }

  /// It is not to be reached the usual way, for the reason [why]. Say so, and
  /// whether it is there at all.
  Future<void> _reportLost([Object? why]) async {
    _forget(_said.keys);
    UvPrinterStatus lost([List<UvFault> faults = const []]) => UvPrinterStatus(
      phase: UvPhase.offline,
      route: _route,
      activity: why is UserFacingException ? why.message : null,
      faults: faults,
    );
    if (status.phase != UvPhase.offline) report(lost());
    final nearby = await _isNearby();
    Log.hub.info(
      'e1: lost (${why ?? 'it went quiet'}); '
      '${nearby ? 'it still answers a search' : 'no answer to a search'} '
      'on this network',
    );
    // Heard from after all, or nobody is looking any more.
    if (_said.isNotEmpty || _asking == null) return;
    report(
      lost([
        if (nearby)
          const UvFault(
            'It is on this network, but does not answer there or through '
            "eufyMake's cloud",
            detail: 'Turning it off and on again may bring it back.',
          ),
      ]),
    );
  }

  @override
  void rest() {
    _asking?.cancel();
    _asking = null;
    _forget(_said.keys);
    // Not to be taken for how it is when someone looks again.
    report(const UvPrinterStatus());
    _letGo(_link);
  }

  @override
  Future<void> dispose() async {
    rest();
    await _heard.close();
    await super.dispose();
  }

  // ── What it says ──────────────────────────────────────────────────────────

  /// Its `state` and `step`. Asked how it is, it puts them under `status`;
  /// saying so unasked, it has been recorded without.
  static (int, int) _doing(E1Message? state) {
    final inner = _object(state?['status']);
    final from = inner.isEmpty ? state : inner;
    return (_int(from?['state']) ?? -1, _int(from?['step']) ?? -1);
  }

  /// What each pair of `state` and `step` is. A pair that is not here is not
  /// guessed at.
  static const _states = <(int, int), (UvPhase, String?)>{
    (0, 0): (UvPhase.idle, null),
    (2, 1): (UvPhase.printing, 'Receiving the print'),
    (2, 2): (UvPhase.printing, 'Waiting for Start to be pressed on it'),
    (2, 3): (UvPhase.paused, 'It can only go on from the printer itself.'),
    (2, 4): (UvPhase.printing, null),
    (2, 6): (UvPhase.printing, 'Priming the head'),
    (4, 1): (UvPhase.printing, 'Its test pattern'),
    (4, 7): (UvPhase.working, 'Photographing the bed'),
    (5, 1): (UvPhase.working, 'Regular clean'),
    (5, 2): (UvPhase.working, 'Long clean'),
    (5, 3): (UvPhase.working, 'Drawing in ink'),
    (5, 7): (UvPhase.working, 'Flash clean'),
    (5, 9): (UvPhase.working, 'Moisturizing the head'),
    (5, 10): (UvPhase.working, 'Automatic deep clean'),
    (5, 17): (UvPhase.working, 'Recovering the white ink'),
    (5, 23): (UvPhase.working, 'Enhanced clean'),
    (5, 24): (UvPhase.working, 'Deep clean'),
    (6, 1): (UvPhase.working, 'Updating its firmware'),
    (7, 0): (UvPhase.working, 'Homing'),
    (7, 1): (UvPhase.working, 'Moving'),
    (8, 0): (UvPhase.working, 'Photographing the bed'),
    (9, 0): (UvPhase.working, 'Checking itself'),
    (10, 0): (UvPhase.working, 'Checking the cartridges'),
    (13, 0): (
      UvPhase.working,
      'It needs to draw in ink first. See its screen.',
    ),
    (13, 1): (
      UvPhase.working,
      'It needs to draw in ink first. See its screen.',
    ),
  };

  /// The message that has the progress of what it is doing. A print's counts
  /// hundredths of a percent, and the others whole ones.
  static const _progress = <(int, int), int>{
    (2, 4): 1001,
    (4, 1): 1001,
    (5, 3): 1136,
    (5, 7): 1148,
    (5, 9): 1155,
    (5, 10): 1155,
    (5, 23): 1201,
    (5, 24): 1207,
  };

  UvPrinterStatus _status() {
    final doing = _doing(_said[1000]);
    final (phase, activity) =
        _states[doing] ??
        // Every step of this state is some kind of care for the head.
        (doing.$1 == 5 ? (UvPhase.working, 'Maintenance') : null) ??
        (
          UvPhase.unknown,
          _said.containsKey(1000)
              ? 'It is in a state this app does not know '
                    '(${doing.$1}/${doing.$2}).'
              : null,
        );
    final kind = _progress[doing];
    final said = _said[kind];
    final progress = _number(said?['progress']);
    final seconds = _int(said?['time']);
    final ink = _object(_said[1100]?['ink']);
    final waste = _number(_object(_said[1100]?['wasteInk'])['leftInk']);
    final missing = [
      for (final (i, name) in _inks.indexed)
        if (_int(_at(ink['status'], i)) == 0) name,
    ];
    return UvPrinterStatus(
      phase: phase,
      activity: activity,
      progress: progress == null
          ? null
          : (progress / (kind == 1001 ? 10000 : 100)).clamp(0, 1).toDouble(),
      timeLeft: seconds == null || seconds < 0 || seconds > _maxSeconds
          ? null
          : Duration(seconds: seconds),
      canResume: false,
      canStop: doing == (4, 1),
      supplies: [
        if (ink.isNotEmpty)
          for (final (i, name) in _inks.indexed)
            if (!missing.contains(name))
              UvSupply(
                name,
                level: _share(_at(ink['leftInk'], i)),
                expires: _date(_at(ink['expirationTimestamp'], i)),
              ),
        // It says how much room is left.
        if (_share(waste) case final room?)
          UvSupply('Waste ink', level: 1 - room, isWaste: true),
      ],
      faults: [
        for (final name in missing)
          UvFault(
            'The ${name.toLowerCase()} cartridge is not in',
            blocksPrinting: true,
          ),
      ],
      bedId: const {1: 'standard', 2: 'mini'}[_int(_said[1118]?['plateType'])],
      route: _route,
      // It says whether its light is on (1133), but what switches it is not
      // known: the same message back does nothing. So no switch is offered.
    );
  }

  static num? _number(Object? value) => value is num ? value : null;
  static int? _int(Object? value) => _number(value)?.toInt();
  static E1Message _object(Object? value) =>
      value is E1Message ? value : const {};
  static Object? _at(Object? list, int i) =>
      list is List ? list.elementAtOrNull(i) : null;

  /// Hundredths of a percent, as 0..1.
  static double? _share(Object? value) => switch (_number(value)) {
    final value? => (value / 10000).clamp(0, 1).toDouble(),
    null => null,
  };

  /// The most seconds DateTime and Duration take without overflowing.
  static const _maxSeconds = 8640000000000;

  static DateTime? _date(Object? seconds) => switch (_int(seconds)) {
    final at? when at > 0 && at <= _maxSeconds =>
      DateTime.fromMillisecondsSinceEpoch(at * 1000),
    _ => null,
  };
}
