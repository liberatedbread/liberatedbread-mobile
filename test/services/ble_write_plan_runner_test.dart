// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// runImageWritePlan: the write-only path every image upload has always
// taken, and the reply-gated path a request/response printer (NIIMBOT) needs.
import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/stop_signal.dart';
import 'package:liberated_bread_mobile/services/ble_write_plan_runner.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

const _char = 'print-char';

Uint8List _b(List<int> v) => Uint8List.fromList(v);

/// A printer that answers each write whose third byte is a command it knows,
/// on the notify stream — split across two notifications, as a small MTU
/// would deliver it.
class _ScriptedPrinter extends FakeBleService {
  final Map<int, List<List<int>>> replies;
  _ScriptedPrinter(this.replies) : super(notifyStream: _notify.stream);

  static late StreamController<List<int>> _notify;
  final written = <List<int>>[];
  final writeTimes = <DateTime>[];

  static _ScriptedPrinter create(Map<int, List<List<int>>> replies) {
    _notify = StreamController<List<int>>.broadcast();
    return _ScriptedPrinter(replies);
  }

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    written.add(value);
    writeTimes.add(clock.now());
    if (value.length < 3) return;
    final queue = replies[value[2]];
    if (queue == null || queue.isEmpty) return;
    final reply = queue.length == 1 ? queue.first : queue.removeAt(0);
    if (reply.isEmpty) return;
    scheduleMicrotask(() {
      _notify.add(reply.sublist(0, 2));
      _notify.add(reply.sublist(2));
    });
  }
}

ReplyWaitDto _wait(int after, int reply, {int timeoutMs = 500}) => ReplyWaitDto(
  afterWrite: after,
  characteristicUuid: _char,
  expectPrefix: _b([0x55, 0x55, reply]),
  errorPrefixes: [
    _b([0x55, 0x55, 0xDB]),
  ],
  timeoutMs: timeoutMs,
);

ImageWriteDto _w(int cmd) =>
    ImageWriteDto(characteristicUuid: _char, bytes: _b([0x55, 0x55, cmd, 1]));

/// A panel that takes [window] bytes on [_data] and then names an offset to go
/// on from: the next of [resumes], or where it really is when none is left.
class _WindowedPanel extends FakeBleService {
  final int window;
  final List<int> resumes;
  _WindowedPanel(this.window, {List<int>? resumes})
    : resumes = resumes ?? [],
      super(notifyStream: _notify.stream);

  static late StreamController<List<int>> _notify;
  static _WindowedPanel create(int window, {List<int>? resumes}) {
    _notify = StreamController<List<int>>.broadcast();
    return _WindowedPanel(window, resumes: resumes);
  }

  final order = <String>[];
  final data = <List<int>>[];
  var _held = 0;
  var _total = 0;

  static List<int> _be(int v) => [
    v >> 24,
    v >> 16 & 255,
    v >> 8 & 255,
    v & 255,
  ];

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    List<int>? reply;
    if (charUuid == _data) {
      data.add(value);
      _held += value.length;
      _total += value.length;
      if (_held == window) {
        _held = 0;
        final at = resumes.isEmpty ? _total : resumes.removeAt(0);
        _total = at;
        reply = [0x0A, 0xFF, ..._be(at)];
      }
    } else {
      order.add('${value.first}@${data.length}');
      if (value.first == 0x14) reply = [0x09, 0x15, ..._be(window)];
    }
    if (reply != null) scheduleMicrotask(() => _notify.add(reply!));
  }
}

const _data = 'data-char';

ImageWritePlanDto _streamPlan(int length, {int chunk = 4}) => ImageWritePlanDto(
  serviceUuid: 'srv',
  writes: [
    ImageWriteDto(characteristicUuid: _char, bytes: _b([0x01])),
    ImageWriteDto(characteristicUuid: _char, bytes: _b([0x03])),
  ],
  nextFrameIndex: 0,
  replyWaits: const [],
  stream: WindowedStreamDto(
    beforeWrite: 1,
    characteristicUuid: _data,
    bytes: _b([for (var i = 0; i < length; i++) i]),
    chunk: chunk,
    windowQuery: ImageWriteDto(characteristicUuid: _char, bytes: _b([0x14])),
    windowReplyPrefix: _b([0x09, 0x15]),
    windowOffset: 2,
    resumePrefix: _b([0x0A, 0xFF]),
    resumeOffset: 2,
    notifyCharacteristicUuid: _char,
    timeoutMs: 200,
  ),
);

void main() {
  group('a windowed stream', () {
    Future<void> run(_WindowedPanel ble, ImageWritePlanDto plan) =>
        runImageWritePlan(ble, 'dev', plan, subscribeSettle: Duration.zero);

    test('fills each window exactly and waits before the next', () async {
      final ble = _WindowedPanel.create(10);
      await run(ble, _streamPlan(23));
      // Cut at the window as well as at the chunk, and nothing asked after
      // the last byte.
      expect(ble.data.map((d) => d.length), [4, 4, 2, 4, 4, 2, 3]);
      expect(ble.data.expand((d) => d), [for (var i = 0; i < 23; i++) i]);
      // Start, then the query, then the payload, then the finish.
      expect(ble.order, ['1@0', '20@0', '3@7']);
    });

    test('goes back to where the device says it got to', () async {
      final ble = _WindowedPanel.create(8, resumes: [4]);
      await run(ble, _streamPlan(14));
      expect(ble.data.map((d) => d.first), [0, 4, 4, 8, 12]);
    });

    test('a device that never gets further is given up on', () async {
      final ble = _WindowedPanel.create(
        8,
        resumes: List.filled(20, 0, growable: true),
      );
      await expectLater(
        run(ble, _streamPlan(14)),
        throwsA(isA<TimeoutException>()),
      );
      expect(ble.order, isNot(contains(startsWith('3@'))));
    });

    test('an offset past what was sent is not believed', () async {
      final ble = _WindowedPanel.create(8, resumes: [99]);
      await expectLater(
        run(ble, _streamPlan(14)),
        throwsA(isA<DeviceRefusedException>()),
      );
    });
  });

  test('a command that is only a write is left to the write path', () async {
    final ble = FakeBleService();
    Future<bool> send(FakeSpecCodec codec) => runCommandExchange(
      ble,
      codec,
      deviceId: 'dev',
      specYaml: 'y',
      serviceUuid: 's',
      charUuid: 'c',
      commandName: 'set_brightness',
      params: const {},
    );
    expect(await send(FakeSpecCodec()), isFalse);
    expect(ble.writes, isEmpty);

    final plan = ImageWritePlanDto(
      serviceUuid: 'srv',
      writes: [_w(0x01), _w(0x02)],
      nextFrameIndex: 0,
      replyWaits: const [],
    );
    expect(await send(FakeSpecCodec()..exchangePlan = plan), isTrue);
    expect(ble.writes, hasLength(2));
  });

  test(
    'a write-only plan writes back to back and subscribes to nothing',
    () async {
      final ble = FakeBleService();
      await runImageWritePlan(
        ble,
        'dev',
        ImageWritePlanDto(
          serviceUuid: 'srv',
          writes: [_w(0x01), _w(0x02)],
          nextFrameIndex: 0,
          replyWaits: const [],
        ),
      );
      expect(ble.writes, hasLength(2));
      expect(ble.subscriptions, isEmpty);
    },
  );

  test('a paced plan leaves 10 ms between control and row writes', () {
    fakeAsync((async) {
      final ble = _ScriptedPrinter.create({
        0x21: [
          [0x55, 0x55, 0x31, 0x01, 0x01, 0x31, 0xAA, 0xAA],
        ],
        0x23: [
          [0x55, 0x55, 0x33, 0x01, 0x01, 0x33, 0xAA, 0xAA],
        ],
      });
      unawaited(
        runImageWritePlan(
          subscribeSettle: Duration.zero,
          ble,
          'dev',
          ImageWritePlanDto(
            serviceUuid: 'srv',
            writes: [_w(0x21), _w(0x85), _w(0x23)],
            nextFrameIndex: 0,
            replyWaits: [_wait(0, 0x31), _wait(2, 0x33)],
            interWriteDelayMs: 10,
          ),
        ),
      );

      async.elapse(Duration.zero);
      async.flushMicrotasks();
      expect(ble.written.map((w) => w[2]), [0x21]);
      async.elapse(const Duration(milliseconds: 9));
      expect(ble.written, hasLength(1));
      async.elapse(const Duration(milliseconds: 1));
      expect(ble.written.map((w) => w[2]), [0x21, 0x85]);
      async.elapse(const Duration(milliseconds: 10));
      async.flushMicrotasks();
      expect(ble.written.map((w) => w[2]), [0x21, 0x85, 0x23]);
      for (var i = 1; i < ble.writeTimes.length; i++) {
        expect(
          ble.writeTimes[i].difference(ble.writeTimes[i - 1]),
          const Duration(milliseconds: 10),
        );
      }
    });
  });

  test('a stop during the pacing delay prevents the next write', () {
    fakeAsync((async) {
      final ble = FakeBleService();
      final stop = StopSignal();
      Object? failure;
      unawaited(
        runImageWritePlan(
          ble,
          'dev',
          ImageWritePlanDto(
            serviceUuid: 'srv',
            writes: [_w(0x01), _w(0x02)],
            nextFrameIndex: 0,
            replyWaits: const [],
            interWriteDelayMs: 10,
          ),
          stop: stop,
        ).catchError((Object e) => failure = e),
      );
      async.flushMicrotasks();
      expect(ble.writes, hasLength(1));

      stop.stop();
      async.elapse(const Duration(milliseconds: 10));
      async.flushMicrotasks();

      expect(failure, isA<ImagePlanStoppedException>());
      expect(ble.writes, hasLength(1));
    });
  });

  group('a plan that names the reply meaning "nothing more to send"', () {
    Future<void> run(_ScriptedPrinter ble, {required bool carries}) =>
        runImageWritePlan(
          subscribeSettle: Duration.zero,
          ble,
          'dev',
          ImageWritePlanDto(
            serviceUuid: 'srv',
            writes: [_w(0x21), _w(0x06), _w(0x23)],
            nextFrameIndex: 0,
            finishedReply: _b([0x55, 0x55, 0x06, 0x03]),
            replyWaits: [
              ReplyWaitDto(
                afterWrite: 1,
                characteristicUuid: _char,
                // Either the same reply with another status, or its own.
                expectPrefix: _b([0x55, 0x55, 0x06, if (!carries) 0x01]),
                errorPrefixes: const [],
                timeoutMs: 500,
                mustCarryOffset: carries ? 3 : 0,
                mustCarry: carries ? _b([0x01]) : null,
              ),
            ],
          ),
        );

    for (final carries in [true, false]) {
      final how = carries ? 'by status' : 'by prefix';
      test('stops there, successfully ($how)', () async {
        final ble = _ScriptedPrinter.create({
          0x06: [
            [0x55, 0x55, 0x06, 0x03],
          ],
        });
        await run(ble, carries: carries);
        expect(ble.written.map((w) => w[2]), [0x21, 0x06]);
      });

      test('sends the rest on any other answer ($how)', () async {
        final ble = _ScriptedPrinter.create({
          0x06: [
            [0x55, 0x55, 0x06, 0x01],
          ],
        });
        await run(ble, carries: carries);
        expect(ble.written.map((w) => w[2]), [0x21, 0x06, 0x23]);
      });
    }
  });

  group('a reply wait that names what the reply must carry', () {
    // After the second write, as in the MXW01's plan: the first write of a plan
    // is resent on a timeout, which is a different path from this one.
    ReplyWaitDto carrying(int reply) => ReplyWaitDto(
      afterWrite: 1,
      characteristicUuid: _char,
      expectPrefix: _b([0x55, 0x55, reply]),
      errorPrefixes: const [],
      timeoutMs: 500,
      mustCarryOffset: 6,
      mustCarry: _b([0x00]),
    );

    Future<void> run(_ScriptedPrinter ble) => runImageWritePlan(
      subscribeSettle: Duration.zero,
      ble,
      'dev',
      ImageWritePlanDto(
        serviceUuid: 'srv',
        writes: [_w(0xA2), _w(0xA9), _w(0x85)],
        nextFrameIndex: 0,
        replyWaits: [carrying(0xA9)],
      ),
    );

    // The byte after the command id varies, which is why a prefix cannot pin
    // the verdict: the MXW01 sends 0x03 there in some replies.
    test('goes on when it does', () async {
      final ble = _ScriptedPrinter.create({
        0xA9: [
          [0x55, 0x55, 0xA9, 0x03, 0x01, 0x00, 0x00],
        ],
      });
      await run(ble);
      expect(ble.written.map((w) => w[2]), [0xA2, 0xA9, 0x85]);
    });

    test('is refused and sends nothing more when it does not', () async {
      final ble = _ScriptedPrinter.create({
        0xA9: [
          [0x55, 0x55, 0xA9, 0x00, 0x01, 0x00, 0x01],
        ],
      });
      await expectLater(run(ble), throwsA(isA<DeviceRefusedException>()));
      expect(ble.written.map((w) => w[2]), [0xA2, 0xA9]);
    });

    test('waits for the field when the reply arrives short', () async {
      final ble = _ScriptedPrinter.create({
        0xA9: [
          [0x55, 0x55, 0xA9, 0x00],
        ],
      });
      await expectLater(run(ble), throwsA(isA<TimeoutException>()));
      expect(ble.written.map((w) => w[2]), [0xA2, 0xA9]);
    });
  });

  test('each wait holds the next write until its reply arrives', () async {
    final ble = _ScriptedPrinter.create({
      0x21: [
        [0x55, 0x55, 0x31, 0x01, 0x01, 0x31, 0xAA, 0xAA],
      ],
      0xE3: [
        [0x55, 0x55, 0xE4, 0x01, 0x01, 0xE4, 0xAA, 0xAA],
      ],
      // Status: page 0 twice, then page 1 — done.
      0xA3: [
        [0x55, 0x55, 0xB3, 0x04, 0x00, 0x00, 0x10, 0x00, 0x00, 0xAA, 0xAA],
        [0x55, 0x55, 0xB3, 0x04, 0x00, 0x00, 0x60, 0x00, 0x00, 0xAA, 0xAA],
        [0x55, 0x55, 0xB3, 0x04, 0x00, 0x01, 0x64, 0x64, 0x00, 0xAA, 0xAA],
      ],
      0xF3: [
        [0x55, 0x55, 0xF4, 0x01, 0x01, 0xF4, 0xAA, 0xAA],
      ],
    });
    await runImageWritePlan(
      subscribeSettle: Duration.zero,
      ble,
      'dev',
      ImageWritePlanDto(
        serviceUuid: 'srv',
        writes: [_w(0x21), _w(0x85), _w(0xE3), _w(0xF3)],
        nextFrameIndex: 0,
        replyWaits: [_wait(0, 0x31), _wait(2, 0xE4), _wait(3, 0xF4)],
        completionPoll: CompletionPollDto(
          beforeWrite: 3,
          request: _w(0xA3),
          characteristicUuid: _char,
          replyPrefix: _b([0x55, 0x55, 0xB3]),
          doneOffset: 4,
          doneBytes: _b([0x00, 0x01]),
          intervalMs: 1,
          timeoutMs: 2000,
        ),
      ),
    );
    final commands = ble.written.map((w) => w[2]).toList();
    // PrintEnd only after the third status, the one reporting the page.
    expect(commands, [0x21, 0x85, 0xE3, 0xA3, 0xA3, 0xA3, 0xF3]);
    expect(ble.subscriptions, [_char]);
  });

  test(
    'a reply that never comes is a timeout, and nothing more is sent',
    () async {
      final ble = _ScriptedPrinter.create({});
      await expectLater(
        runImageWritePlan(
          ble,
          'dev',
          ImageWritePlanDto(
            serviceUuid: 'srv',
            writes: [_w(0xC1), _w(0x21)],
            nextFrameIndex: 0,
            replyWaits: [_wait(0, 0xC2, timeoutMs: 50)],
          ),
        ),
        throwsA(isA<TimeoutException>()),
      );
      // The first packet is asked for once more (its reply may have raced
      // the notification enable), and then nothing further is sent.
      expect(ble.written.map((w) => w[2]), [0xC1, 0xC1]);
    },
  );

  test('an error reply is the device refusing', () async {
    final ble = _ScriptedPrinter.create({
      0x21: [
        [0x55, 0x55, 0xDB, 0x01, 0x06, 0xDC, 0xAA, 0xAA],
      ],
    });
    await expectLater(
      runImageWritePlan(
        subscribeSettle: Duration.zero,
        ble,
        'dev',
        ImageWritePlanDto(
          serviceUuid: 'srv',
          writes: [_w(0x21), _w(0x23)],
          nextFrameIndex: 0,
          replyWaits: [_wait(0, 0x31)],
        ),
      ),
      throwsA(isA<DeviceRefusedException>()),
    );
    expect(ble.written, hasLength(1));
  });

  test('an error pattern later in the stream is not a refusal', () async {
    // The expected reply arrives, and its own data happens to contain the
    // bytes of an error prefix further on.
    final ble = _ScriptedPrinter.create({
      0x21: [
        [0x55, 0x55, 0x31, 0x03, 0x55, 0x55, 0xDB, 0x00, 0xAA, 0xAA],
      ],
    });
    await runImageWritePlan(
      subscribeSettle: Duration.zero,
      ble,
      'dev',
      ImageWritePlanDto(
        serviceUuid: 'srv',
        writes: [_w(0x21), _w(0x23)],
        nextFrameIndex: 0,
        replyWaits: [_wait(0, 0x31)],
      ),
    );
    expect(ble.written, hasLength(2));
  });

  test('a status reply split mid-field is read whole', () async {
    // The poll's page counter sits at bytes 4-5; the scripted printer splits
    // every reply after byte 2, so the verdict field arrives in the second
    // notification and must not be judged from the first.
    final ble = _ScriptedPrinter.create({
      0xA3: [
        [0x55, 0x55, 0xB3, 0x04, 0x00, 0x01, 0x64, 0x64, 0x00, 0xAA, 0xAA],
      ],
    });
    await runImageWritePlan(
      subscribeSettle: Duration.zero,
      ble,
      'dev',
      ImageWritePlanDto(
        serviceUuid: 'srv',
        writes: [_w(0xF3)],
        nextFrameIndex: 0,
        replyWaits: const [],
        completionPoll: CompletionPollDto(
          beforeWrite: 0,
          request: _w(0xA3),
          characteristicUuid: _char,
          replyPrefix: _b([0x55, 0x55, 0xB3]),
          doneOffset: 4,
          doneBytes: _b([0x00, 0x01]),
          intervalMs: 1,
          timeoutMs: 1000,
        ),
      ),
    );
    expect(ble.written.map((w) => w[2]), [0xA3, 0xF3]);
  });

  test(
    'a first reply lost to a late subscription is asked for again',
    () async {
      // The printer ignores the first connect (notifications were not on yet)
      // and answers the resend.
      final ble = _ScriptedPrinter.create({
        0xC1: [
          [],
          [0x55, 0x55, 0xC2, 0x01, 0x01, 0xC2, 0xAA, 0xAA],
        ],
      });
      await runImageWritePlan(
        subscribeSettle: Duration.zero,
        ble,
        'dev',
        ImageWritePlanDto(
          serviceUuid: 'srv',
          writes: [_w(0xC1), _w(0x21)],
          nextFrameIndex: 0,
          replyWaits: [_wait(0, 0xC2, timeoutMs: 100)],
        ),
      );
      expect(ble.written.map((w) => w[2]), [0xC1, 0xC1, 0x21]);
    },
  );

  CompletionPollDto statusPoll() => CompletionPollDto(
    beforeWrite: 1,
    request: _w(0xA3),
    characteristicUuid: _char,
    replyPrefix: _b([0x55, 0x55, 0xB3]),
    doneOffset: 4,
    doneBytes: _b([0x00, 0x01]),
    intervalMs: 1,
    timeoutMs: 2000,
  );

  // Before the fix one lost status reply held the poll for its whole budget
  // and then failed the job.
  test('a lost status reply is asked for again, not waited out', () async {
    final ble = _ScriptedPrinter.create({
      0xE3: [
        [0x55, 0x55, 0xE4, 0x01, 0x01, 0xE4, 0xAA, 0xAA],
      ],
      0xA3: [
        [],
        [0x55, 0x55, 0xB3, 0x04, 0x00, 0x01, 0x64, 0x64, 0x00, 0xAA, 0xAA],
      ],
    });
    final watch = Stopwatch()..start();
    await runImageWritePlan(
      subscribeSettle: Duration.zero,
      pollReplyTimeout: const Duration(milliseconds: 50),
      ble,
      'dev',
      ImageWritePlanDto(
        serviceUuid: 'srv',
        writes: [_w(0xE3), _w(0xF3)],
        nextFrameIndex: 0,
        replyWaits: [_wait(0, 0xE4)],
        completionPoll: statusPoll(),
      ),
    );
    expect(ble.written.map((w) => w[2]), [0xE3, 0xA3, 0xA3, 0xF3]);
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  // Before the fix the poll ignored the plan's error replies, so a printer
  // that stopped mid-page (lid open) was waited on until the deadline.
  test('an error reply during the status poll is the device refusing', () {
    final ble = _ScriptedPrinter.create({
      0xE3: [
        [0x55, 0x55, 0xE4, 0x01, 0x01, 0xE4, 0xAA, 0xAA],
      ],
      0xA3: [
        [0x55, 0x55, 0xDB, 0x01, 0x01, 0xDB, 0xAA, 0xAA],
      ],
    });
    expect(
      runImageWritePlan(
        subscribeSettle: Duration.zero,
        ble,
        'dev',
        ImageWritePlanDto(
          serviceUuid: 'srv',
          writes: [_w(0xE3), _w(0xF3)],
          nextFrameIndex: 0,
          replyWaits: [_wait(0, 0xE4)],
          completionPoll: statusPoll(),
        ),
      ),
      throwsA(isA<DeviceRefusedException>()),
    );
  });
}
