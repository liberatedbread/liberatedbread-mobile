// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What an E1's messages are read as, and what it is sent. The numbers are the
// ones `eufymake-e1.yaml` has from an owner's own printer.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/e1_link.dart';
import 'package:liberated_bread_mobile/services/uv/e1_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

import '../../helpers/uv_fixtures.dart';

/// A line to an E1 that answers the status query with [state], and every
/// command the way the printer does unless it is [mute].
class _FakeLink implements E1Link {
  final void Function(E1Message) hear;
  E1Message state;
  bool mute = false;
  final List<E1Message> sent = [];

  @override
  bool isOpen = true;

  @override
  UvRoute route = UvRoute.cloud;

  _FakeLink(this.hear, this.state);

  @override
  Future<void> send(E1Message message) async {
    sent.add(message);
    if (mute) return;
    scheduleMicrotask(
      () => hear(
        message['commandType'] == e1StatusQuery
            ? state
            : {'commandType': message['commandType'], 'reply': 0},
      ),
    );
  }

  @override
  Future<void> close() async => isOpen = false;
}

E1Message _state(int state, int step) => {
  'commandType': 1000,
  'state': state,
  'step': step,
};

/// An E1 being looked at, and every line opened to it.
class _Bench {
  final FakeAsync time;
  final links = <_FakeLink>[];

  /// What opening a line fails with, if it does.
  Exception? down;
  bool nearby = false;
  UvRoute route = UvRoute.cloud;
  late final E1Printer printer;
  late final StreamSubscription<void> _looking;

  _Bench(this.time) {
    printer = E1Printer(
      id: 'ST-001',
      name: 'Garage E1',
      connect: (hear) async {
        if (down case final down?) throw down;
        final link = _FakeLink(hear, _state(0, 0))..route = route;
        links.add(link);
        return link;
      },
      isNearby: () async => nearby,
    );
    _looking = printer.statusChanges.listen((_) {});
    time.flushMicrotasks();
  }

  Future<void> stopLooking() => _looking.cancel();

  UvPrinterStatus get status => printer.status;

  void say(E1Message message) {
    links.last.hear(message);
    time.flushMicrotasks();
  }

  UvPrinterTask task(String id) => printer.tasks.firstWhere((t) => t.id == id);

  /// What [command] came to: null once taken, or why not.
  String? run(UvCommand command) {
    String? outcome = 'nothing yet';
    Future<void> go() async {
      try {
        await printer.run(command);
        outcome = null;
      } on UvPrinterException catch (e) {
        outcome = e.message;
      }
    }

    unawaited(go());
    time
      ..flushMicrotasks()
      ..elapse(E1Printer.patience);
    return outcome;
  }
}

void main() {
  void onBench(void Function(_Bench bench) body) => fakeAsync((time) {
    final bench = _Bench(time);
    body(bench);
    unawaited(bench.stopLooking());
    unawaited(bench.printer.dispose());
    time.flushMicrotasks();
    expect(time.pendingTimers, isEmpty);
  });

  test('it is asked how it is when someone looks, and again later', () {
    onBench((bench) {
      expect(bench.status.phase, UvPhase.idle);
      expect(bench.links.single.sent, [
        {'commandType': 1027, 'value': 0},
      ]);
      bench.time.elapse(E1Printer.askEvery * 2);
      expect(bench.links.single.sent, hasLength(3));
    });
  });

  test('what it is doing, as far as that is known', () {
    onBench((bench) {
      for (final (state, step, phase, activity) in [
        (2, 2, UvPhase.printing, contains('Start')),
        (2, 4, UvPhase.printing, isNull),
        (5, 24, UvPhase.working, 'Deep clean'),
        (13, 1, UvPhase.working, contains('ink')),
        // Seen, and never explained.
        (2, 5, UvPhase.unknown, contains('2/5')),
        (0, 0, UvPhase.idle, isNull),
      ]) {
        bench.say(_state(state, step));
        expect(bench.status.phase, phase, reason: '$state/$step');
        expect(bench.status.activity, activity, reason: '$state/$step');
      }
    });
  });

  test('how far along it is belongs to what it is doing', () {
    onBench((bench) {
      bench
        ..say(_state(2, 4))
        ..say({'commandType': 1001, 'progress': 4250, 'time': 600});
      expect(bench.status.progress, 0.425);
      expect(bench.status.timeLeft, const Duration(minutes: 10));

      // A clean counts whole percents, and starts with none.
      bench.say(_state(5, 7));
      expect(bench.status.progress, isNull);
      bench.say({'commandType': 1148, 'progress': 42});
      expect(bench.status.progress, 0.42);
      expect(bench.status.timeLeft, isNull);

      // The last print's do not come back with the next one.
      bench.say(_state(2, 4));
      expect(bench.status.progress, isNull);
    });
  });

  test('its ink, its waste tank and its bed', () {
    onBench((bench) {
      bench
        ..say({
          'commandType': 1100,
          'ink': {
            'leftInk': [10000, 7500, 5000, 0, 800, 6200],
            'status': [1, 1, 1, 1, 1, 0],
            'expirationTimestamp': [1798761600, 0, 0, 0, 0, 0],
          },
          'wasteInk': {'leftInk': 9000},
        })
        ..say({'commandType': 1118, 'plateType': 2});
      final status = bench.status;
      expect(
        {for (final s in status.supplies) s.name: s.level},
        {
          'Cyan': 1.0,
          'Magenta': 0.75,
          'Yellow': 0.5,
          'Black': 0.0,
          'White': 0.08,
          'Waste ink': closeTo(0.1, 1e-9),
        },
      );
      expect(status.supplies.first.expires?.toUtc(), DateTime.utc(2027));
      expect(status.supplies[1].expires, isNull);
      expect(status.faults.single.title, 'The gloss cartridge is not in');
      expect(status.bedId, 'mini');
    });
  });

  test('a message of the wrong shape is no answer and no crash', () {
    onBench((bench) {
      for (final message in <E1Message>[
        {'commandType': 1000},
        {'commandType': 1000, 'state': 'x', 'step': []},
        {'commandType': 1100, 'ink': 7, 'wasteInk': []},
        {
          'commandType': 1100,
          'ink': {'leftInk': 3, 'status': <int>[]},
        },
        {'commandType': 1118, 'plateType': 'x'},
      ]) {
        bench.say(message);
      }
      expect(bench.status.phase, UvPhase.unknown);
      expect(bench.status.bedId, isNull);
    });
  });

  test('a huge number is neither a date nor a countdown', () {
    onBench((bench) {
      bench
        ..say(_state(2, 4))
        ..say({
          'commandType': 1100,
          'ink': {
            'leftInk': [5000],
            'expirationTimestamp': [9000000000000000],
          },
        })
        ..say({
          'commandType': 1001,
          'progress': 4250,
          'time': 9000000000000000,
        });
      expect(bench.status.supplies.first.expires, isNull);
      expect(bench.status.timeLeft, isNull);
      expect(bench.status.progress, closeTo(0.425, 1e-9));
    });
  });

  test('a clean is sent for the channels it is for, and taken', () {
    onBench((bench) {
      final clean = bench.task('regular-clean');
      expect(
        bench.run(UvRunTask(clean, channels: const {'Magenta', 'White'})),
        isNull,
      );
      expect(bench.links.single.sent.last, {
        'commandType': 1102,
        'value': 1,
        'area': [0, 1, 0, 0, 1, 0],
      });
    });
  });

  test('every task it offers is one it can be sent', () {
    onBench((bench) {
      for (final task in bench.printer.tasks) {
        expect(
          bench.run(UvRunTask(task, channels: {...task.channels})),
          isNull,
          reason: task.title,
        );
      }
      expect(bench.links.single.sent.map((m) => m['commandType']).toSet(), {
        1027,
        1143,
        1102,
        1201,
        1116,
        1207,
        1064,
        1188,
      });
    });
  });

  test('a command it does not take is not called done', () {
    onBench((bench) {
      final clean = UvRunTask(bench.task('enhanced-clean'));
      bench.links.single.mute = true;
      expect(bench.run(clean), contains('before you try again'));

      // It said nothing of the command, but it is at work now.
      Timer(const Duration(seconds: 1), () => bench.say(_state(5, 23)));
      expect(bench.run(clean), isNull);
    });
  });

  test('a state push while connecting does not answer the command', () {
    fakeAsync((time) {
      final links = <_FakeLink>[];
      var pushOnConnect = false;
      final printer = E1Printer(
        id: 'ST-001',
        name: 'Garage E1',
        connect: (hear) async {
          final link = _FakeLink(hear, _state(0, 0));
          links.add(link);
          if (pushOnConnect) {
            link.mute = true;
            hear(_state(2, 4));
          }
          return link;
        },
        isNearby: () async => false,
      );
      final looking = printer.statusChanges.listen((_) {});
      time.flushMicrotasks();
      expect(printer.status.phase, UvPhase.idle);

      links.single.isOpen = false;
      pushOnConnect = true;
      String? outcome = 'nothing yet';
      unawaited(() async {
        try {
          await printer.run(UvRunTask(printer.tasks.first));
          outcome = null;
        } on UvPrinterException catch (e) {
          outcome = e.message;
        }
      }());
      time
        ..flushMicrotasks()
        ..elapse(E1Printer.patience);
      expect(outcome, contains('before you try again'));

      unawaited(looking.cancel());
      unawaited(printer.dispose());
      time.flushMicrotasks();
    });
  });

  test('only its test print can be stopped from here', () {
    onBench((bench) {
      bench.say(_state(2, 4));
      expect(bench.status.canStop, isFalse);
      bench.say(_state(4, 1));
      expect(bench.run(const UvStop()), isNull);
      expect(
        bench.links.single.sent.lastWhere((m) => m['commandType'] == 1064),
        {'commandType': 1064, 'mode': 4, 'value': 1},
      );
      // Paused at the printer, where it has to be resumed too.
      bench.say(_state(2, 3));
      expect(bench.status.phase, UvPhase.paused);
      expect(bench.status.canResume, isFalse);
    });
  });

  test('it takes no jobs yet, so the studio saves files for it', () {
    onBench((bench) {
      expect(bench.printer.canPrint, isFalse);
      expect(
        bench.run(UvPrint(testUvJob(bench.printer.profile.beds.first))),
        contains('cannot'),
      );
    });
  });

  test('a line that is lost is opened again', () {
    onBench((bench) {
      bench.links.single.isOpen = false;
      bench.time.elapse(E1Printer.askEvery);
      expect(bench.links, hasLength(2));
      expect(bench.status.phase, UvPhase.idle);
    });
  });

  test('once it goes silent it is not said to be idle still', () {
    onBench((bench) {
      bench.links.single.mute = true;
      bench.time.elapse(const Duration(minutes: 1));
      expect(bench.status.phase, UvPhase.idle);
      bench.time.elapse(const Duration(minutes: 2));
      expect(bench.status.phase, UvPhase.offline);
      expect(bench.status.activity, contains('did not answer'));
      expect(bench.status.faults, isEmpty);
    });
  });

  test('its ink is no word on what it is doing, nor the other way about', () {
    const ink = <E1Message>[
      {
        'commandType': 1100,
        'ink': {
          'leftInk': [5000],
        },
      },
    ];
    for (final (kept, phase, supplies) in [
      (ink.single, UvPhase.unknown, isNotEmpty),
      (_state(0, 0), UvPhase.idle, isEmpty),
    ]) {
      onBench((bench) {
        bench.say(ink.single);
        bench.links.single.mute = true;
        for (var i = 0; i < 5; i++) {
          bench.time.elapse(const Duration(seconds: 30));
          bench.say(kept);
        }
        expect(bench.status.phase, phase);
        expect(bench.status.supplies, supplies);
      });
    }
  });

  test('how it was when last looked at is not how it is', () {
    onBench((bench) {
      expect(bench.status.phase, UvPhase.idle);
      unawaited(bench.stopLooking());
      bench.time.elapse(const Duration(days: 1));
      expect(bench.status.phase, UvPhase.unknown);
      bench.say({'commandType': 1118, 'plateType': 1});
      expect(bench.status.phase, UvPhase.unknown);
    });
  });

  test('without the cloud, it is looked for on this network', () {
    onBench((bench) {
      bench
        ..down = const UvPrinterException('The cloud is having a hard day.')
        ..nearby = true
        ..links.single.isOpen = false;
      bench.time.elapse(const Duration(minutes: 3));
      expect(bench.status.phase, UvPhase.offline);
      expect(bench.status.activity, 'The cloud is having a hard day.');
      expect(bench.status.faults.single.title, contains('on this network'));

      // And when the cloud is back, so is the printer.
      bench.down = null;
      bench.time.elapse(E1Printer.askEvery);
      expect(bench.status.phase, UvPhase.idle);
      expect(bench.status.faults, isEmpty);
    });
  });

  test('it is searched for only once no way to it has worked', () {
    fakeAsync((time) {
      var searches = 0;
      final printer = E1Printer(
        id: 'ST-001',
        name: 'Garage E1',
        connect: (_) => Future.delayed(
          const Duration(seconds: 10),
          () => throw const UvPrinterException('No answer.'),
        ),
        isNearby: () async => ++searches > 0,
      );
      final looking = printer.statusChanges.listen((_) {});
      // A search of its own would get in the way of the link being opened.
      time.elapse(const Duration(seconds: 1));
      expect(searches, 0);
      time.elapse(const Duration(seconds: 10));
      expect(printer.status.faults, hasLength(1));
      expect(searches, 1);
      unawaited(looking.cancel());
      unawaited(printer.dispose());
      time.flushMicrotasks();
    });
  });

  test('it says which way it is reached, and when that changes', () {
    onBench((bench) {
      expect(bench.status.route, UvRoute.cloud);
      bench
        ..route = UvRoute.local
        ..links.single.isOpen = false;
      bench.time.elapse(E1Printer.askEvery);
      expect(bench.links, hasLength(2));
      expect(bench.status.route, UvRoute.local);
      expect(bench.status.phase, UvPhase.idle);
    });
  });

  test('it is homed, and an answer with only a value is one', () {
    onBench((bench) {
      bench.links.single.mute = true;
      Timer(
        const Duration(seconds: 1),
        () => bench.say({'commandType': 1143, 'value': 1}),
      );
      expect(bench.run(UvRunTask(bench.task('home'))), isNull);
      expect(bench.links.single.sent.last, {'commandType': 1143, 'value': 0});
    });
  });

  test('homing crosses the bed, so it is agreed to first', () {
    onBench((bench) {
      expect(bench.task('home').warning, contains('off the bed'));
    });
  });

  test('its light is not offered: what switches it is not known', () {
    onBench((bench) {
      bench.say({'commandType': 1133, 'light': 0});
      expect(bench.status.lightOn, isNull);
      expect(bench.run(const UvLight(on: true)), contains('no light'));
    });
  });

  test('asked how it is, it says so one level down', () {
    onBench((bench) {
      bench.say({
        'commandType': 1000,
        'status': {
          'state': 5,
          'step': 24,
          'ext': {'maintainable': 1},
        },
      });
      expect(bench.status.phase, UvPhase.working);
      expect(bench.status.activity, 'Deep clean');
      bench.say({'commandType': 1207, 'value': 1, 'progress': 29});
      expect(bench.status.progress, closeTo(0.29, 1e-9));

      // A step of its care for the head that has no name here is still that.
      bench.say({
        'commandType': 1000,
        'status': {'state': 5, 'step': 4},
      });
      expect(bench.status.phase, UvPhase.working);
      expect(bench.status.activity, 'Maintenance');
      expect(bench.status.progress, isNull);
    });
  });

  test('nobody looking, nothing held open', () {
    onBench((bench) {
      unawaited(bench.stopLooking());
      bench.time.flushMicrotasks();
      expect(bench.links.single.isOpen, isFalse);
      expect(bench.time.pendingTimers, isEmpty);

      final again = bench.printer.statusChanges.listen((_) {});
      bench.time.flushMicrotasks();
      expect(bench.links, hasLength(2));
      unawaited(again.cancel());
    });
  });
}
