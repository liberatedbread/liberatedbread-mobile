// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import '../core/error_text.dart';

/// A device that answers commands one at a time did not take this one, or
/// did not say.
class DeviceReplyException implements UserFacingException {
  @override
  final String message;

  const DeviceReplyException(this.message);

  @override
  String toString() => message;
}

/// Whether a reply answers the request in flight: true for yes, false for a
/// refusal, null when it belongs to something else.
typedef ReplyJudge = bool? Function(List<int> reply);

/// Requests to a device whose replies do not say what they answer, so that
/// only one may be out at a time.
///
/// An urgent request (stop the water, turn it off) is the exception: it goes
/// ahead of everything waiting, and what is in flight stops waiting for its
/// reply so that the urgent one can be written at once. Commands still in the
/// queue are dropped, or a start would follow the stop that was meant to end
/// it; questions keep their place.
class BleReplyQueue {
  final _waiting = <ReplyTurn>[];
  ReplyTurn? _current;

  /// Verdicts still to come for requests that stopped waiting for them. The
  /// next ones to arrive are those, not the answer to whatever asked since.
  int _owed = 0;

  /// Runs [work] in its turn. A [question] is answered with what it asked
  /// for; anything else with a bare yes or no, which could be the answer to
  /// any other command.
  Future<void> run(
    Future<void> Function(ReplyTurn turn) work, {
    bool urgent = false,
    bool question = false,
  }) {
    final turn = ReplyTurn._(this, work, urgent: urgent, question: question);
    if (urgent) {
      final dropped = _waiting.where((t) => !t._urgent && !t._question);
      for (final turn in dropped.toList()) {
        _waiting.remove(turn);
        turn._done.completeError(_interrupted);
      }
      final at = _waiting.indexWhere((t) => !t._urgent);
      _waiting.insert(at < 0 ? _waiting.length : at, turn);
      final current = _current;
      if (current != null && !current._urgent) current._overtake();
    } else {
      _waiting.add(turn);
    }
    unawaited(_pump());
    return turn._done.future;
  }

  Future<void> _pump() async {
    if (_current != null || _waiting.isEmpty) return;
    final turn = _current = _waiting.removeAt(0);
    try {
      await turn._work(turn);
      if (!turn._done.isCompleted) turn._done.complete();
    } catch (e, st) {
      if (!turn._done.isCompleted) turn._done.completeError(e, st);
    } finally {
      if (identical(_current, turn)) _current = null;
      unawaited(_pump());
    }
  }

  /// Hands [reply] to whoever is waiting for one.
  void add(List<int> reply) => _current?._judge(reply);

  /// Fails everything, in flight and waiting: the link is gone.
  void fail(Object error) {
    _owed = 0;
    final waiting = [..._waiting];
    _waiting.clear();
    for (final turn in waiting) {
      turn._done.completeError(error);
    }
    _current?._fail(error);
  }
}

/// One request's time on the link.
class ReplyTurn {
  final BleReplyQueue _queue;
  final Future<void> Function(ReplyTurn turn) _work;
  final bool _urgent;
  final bool _question;
  final _done = Completer<void>();

  ReplyTurn._(
    this._queue,
    this._work, {
    required this._urgent,
    required this._question,
  });

  Completer<void>? _answer;
  ReplyJudge? _judgeOf;
  bool _overtaken = false;

  bool _preparing = false;

  /// Whether the request in [exchange] is out. Half of one is never left on
  /// the wire, so only then can it be overtaken.
  bool _written = false;
  Object? _failure;

  /// Writes with [write], then waits for a reply [judge] takes for an answer.
  /// The waiting is set up first: a quick device answers before the write is
  /// reported done.
  ///
  /// [preparing] marks a step every request needs, the urgent one included,
  /// so it is finished rather than overtaken.
  Future<void> exchange(
    Future<void> Function() write, {
    required ReplyJudge judge,
    required Duration timeout,
    required String refused,
    required String unanswered,
    bool preparing = false,
  }) async {
    final answer = _answer = Completer<void>();
    answer.future.ignore();
    _judgeOf = judge;
    _preparing = preparing;
    try {
      if (_failure case final failure?) throw failure;
      if (_overtaken && !preparing) throw _interrupted;
      await write();
      _written = !preparing;
      // What was written whole is owed an answer whether or not anyone is
      // still waiting for it.
      if (_overtaken && _written && !answer.isCompleted) {
        answer.completeError(const _Overtaken());
      }
      await answer.future.timeout(timeout);
    } on _Overtaken {
      if (!_question) _queue._owed++;
      throw _interrupted;
    } on _Refused {
      throw DeviceReplyException(refused);
    } on TimeoutException {
      _queue._owed = 0;
      throw DeviceReplyException(unanswered);
    } finally {
      _written = false;
      _answer = null;
      _judgeOf = null;
    }
  }

  void _judge(List<int> reply) {
    final answer = _answer;
    final judge = _judgeOf;
    if (answer == null || judge == null || answer.isCompleted) return;
    final verdict = judge(reply);
    if (verdict == null) return;
    if (!_question && !_preparing && _queue._owed > 0) {
      _queue._owed--;
      return;
    }
    verdict ? answer.complete() : answer.completeError(const _Refused());
  }

  void _overtake() {
    _overtaken = true;
    final answer = _answer;
    if (_written && answer != null && !answer.isCompleted) {
      answer.completeError(const _Overtaken());
    }
  }

  void _fail(Object error) {
    _failure = error;
    final answer = _answer;
    if (answer != null && !answer.isCompleted) answer.completeError(error);
  }
}

const _interrupted = DeviceReplyException(
  'Interrupted: the device was told to stop.',
);

class _Overtaken implements Exception {
  const _Overtaken();
}

class _Refused implements Exception {
  const _Refused();
}
