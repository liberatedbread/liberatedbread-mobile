// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clock/clock.dart';

import '../core/hex.dart';
import '../core/stop_signal.dart';
import 'ble_service.dart';
import 'spec_codec.dart';

/// Usable bytes per BLE write for a given ATT MTU.
///
/// Payload is MTU minus the 3-byte ATT write header, floored at the BLE 4.0
/// minimum of 20 and capped at 512 (the largest attribute value BLE permits,
/// and what vendors' own apps request).
///
/// The reported MTU is trusted as-is. The one platform where the report lies
/// (flutter_blue_plus_linux never updates `mtuNow` from what BlueZ actually
/// negotiates) is corrected inside `RealBleService.mtu()`, next to the
/// `requestMtu` call that owns that platform knowledge — so a genuine 23 from
/// Android sizes to the 20-byte floor here and the image encoder rejects it
/// with an actionable "raise the ATT MTU" message, instead of this helper
/// assuming 512 and firing oversized writes at a link that cannot carry them.
/// Pure so the sizing is unit-testable.
int writePayloadForMtu(int mtu) => (mtu - 3).clamp(20, 512);

/// Usable bytes per write on [deviceId]'s link. An MTU that cannot be read
/// (or is not read within [timeout], when one is given) sizes for the
/// 23-byte floor, which is always safe, just slower.
Future<int> writePayloadFor(
  BleService ble,
  String deviceId, {
  Duration? timeout,
}) async {
  var mtu = 23;
  try {
    final asked = ble.mtu(deviceId);
    mtu = await (timeout == null ? asked : asked.timeout(timeout));
  } on Object {
    // The floor it is.
  }
  return writePayloadForMtu(mtu);
}

/// The device answered a write with a reply the plan names as a refusal
/// (NIIMBOT's print-error or "not supported"). Its bytes are kept for the log.
class DeviceRefusedException implements Exception {
  final List<int> reply;
  const DeviceRefusedException(this.reply);

  @override
  String toString() => 'DeviceRefusedException(${bytesToHex(reply)})';
}

/// The completion poll's deadline passed with the device answering every ask
/// that it was not done: a status, not silence. [reply] is the last status it
/// gave, which may say why (an MXW01 out of paper sets an error flag rather
/// than sending a refusal). A [TimeoutException], so a caller that only knows
/// "it took too long" still catches it.
class PollNotDoneException extends TimeoutException {
  final List<int> reply;
  PollNotDoneException(this.reply, Duration duration)
    : super('the device kept reporting it was not done', duration);
}

/// A plan's [StopSignal] tripped before its last write went out.
class ImagePlanStoppedException implements Exception {
  const ImagePlanStoppedException();

  @override
  String toString() => 'ImagePlanStoppedException';
}

/// Send an image-upload write plan to a connected device: every write, in
/// order, each to the characteristic it names. Ordering is part of the
/// protocol (row streams, fragment reassembly), so the writes are awaited one
/// at a time. Throws what the BLE service throws; the caller owns the message.
///
/// A plan with reply waits (a request/response printer) is run against the
/// notifications on the characteristics it names, subscribed before the
/// first write so no reply can arrive unheard: after each such write the
/// runner waits for its reply, and before the plan's completion-poll write
/// it asks for status until the device says it is done. A reply that does
/// not come is a [TimeoutException]; one the plan names as an error is a
/// [DeviceRefusedException]. The plan's inter-write delay, when nonzero, also
/// applies to rows, retries, and completion polls; zero preserves back-to-back
/// writes for protocols that need no pacing.
///
/// A plan with a stream hands the device a payload one receive window at a
/// time (see [_sendStream]); how it is cut into writes depends on the window
/// the device reports.
///
/// [stop], when given, is checked before every write: a stopped plan throws
/// [ImagePlanStoppedException] rather than sending the rest, because a plan
/// abandoned by its caller and left running would go on to overwrite whatever
/// was sent next. A stop also ends a wait for a reply, which on a printer can
/// last as long as the label. [writeTimeout] puts a deadline on each write,
/// since a stalled one would otherwise never reach that check.
Future<void> runImageWritePlan(
  BleService ble,
  String deviceId,
  ImageWritePlanDto plan, {
  Duration subscribeSettle = const Duration(milliseconds: 250),
  Duration pollReplyTimeout = const Duration(seconds: 5),
  StopSignal? stop,
  Duration? writeTimeout,
}) async {
  _running.update(deviceId, (n) => n + 1, ifAbsent: () => 1);
  try {
    await _runPlan(
      ble,
      deviceId,
      plan,
      subscribeSettle: subscribeSettle,
      pollReplyTimeout: pollReplyTimeout,
      stop: stop,
      writeTimeout: writeTimeout,
    );
  } finally {
    final left = _running[deviceId]! - 1;
    left == 0 ? _running.remove(deviceId) : _running[deviceId] = left;
  }
}

/// How many plans are going out to each device.
final _running = <String, int>{};

/// Whether a plan is on its way to [deviceId], which a write that can wait
/// should stay out of.
bool writePlanRunning(String deviceId) => _running.containsKey(deviceId);

Future<void> _runPlan(
  BleService ble,
  String deviceId,
  ImageWritePlanDto plan, {
  required Duration subscribeSettle,
  required Duration pollReplyTimeout,
  required StopSignal? stop,
  required Duration? writeTimeout,
}) async {
  final poll = plan.completionPoll;
  final interval = Duration(milliseconds: plan.interWriteDelayMs);
  DateTime? lastWrite;
  Future<void> send(ImageWriteDto write) async {
    if (stop?.stopped ?? false) throw const ImagePlanStoppedException();
    final previous = lastWrite;
    if (previous != null && interval > Duration.zero) {
      final remaining = interval - clock.now().difference(previous);
      if (remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
    }
    // The stop may have arrived while the pacing delay was asleep.
    if (stop?.stopped ?? false) throw const ImagePlanStoppedException();
    final writing = ble.writeCharacteristic(
      deviceId,
      plan.serviceUuid,
      write.characteristicUuid,
      write.bytes,
    );
    await (writeTimeout == null ? writing : writing.timeout(writeTimeout));
    lastWrite = clock.now();
  }

  final stream = plan.stream;
  if (plan.replyWaits.isEmpty && poll == null && stream == null) {
    for (final write in plan.writes) {
      await send(write);
    }
    return;
  }

  final replies = _ReplyBuffer(stop);
  final listened = {
    for (final w in plan.replyWaits) w.characteristicUuid,
    if (poll != null) poll.characteristicUuid,
    if (stream != null) stream.notifyCharacteristicUuid,
  };
  final subscriptions = [
    for (final char in listened)
      ble
          .subscribeCharacteristic(deviceId, plan.serviceUuid, char)
          .listen(replies.add, onError: (Object _) {}),
  ];
  try {
    // Subscribing returns before the platform has written the CCCD, so a
    // reply to the very first write could arrive with notifications still
    // off. Give the enable a moment, and (below) resend the first write
    // once if its reply still does not come.
    await Future<void>.delayed(subscribeSettle);
    final waitsAfter = <int, List<ReplyWaitDto>>{};
    for (final w in plan.replyWaits) {
      (waitsAfter[w.afterWrite] ??= []).add(w);
    }
    for (var i = 0; i < plan.writes.length; i++) {
      if (poll != null && poll.beforeWrite == i) {
        await _pollUntilDone(
          send,
          poll,
          replies,
          // A refusal mid-page (lid open, out of labels) comes as the same
          // error replies the plan's waits name; stop on it, not on the
          // poll's overall deadline.
          errors: {
            for (final w in plan.replyWaits)
              for (final e in w.errorPrefixes) e.join(','): e,
          }.values.toList(),
          replyTimeout: pollReplyTimeout,
        );
      }
      if (stream != null && stream.beforeWrite == i) {
        await _sendStream(send, stream, replies);
      }
      final write = plan.writes[i];
      await send(write);
      for (final wait in waitsAfter[i] ?? const <ReplyWaitDto>[]) {
        bool finished;
        try {
          finished = await _takeReply(replies, wait, plan.finishedReply);
        } on TimeoutException {
          if (i != 0) rethrow;
          await send(write);
          finished = await _takeReply(replies, wait, plan.finishedReply);
        }
        if (finished) return;
      }
    }
  } finally {
    for (final s in subscriptions) {
      await s.cancel();
    }
    replies.wake();
  }
}

/// Wait for [wait]'s reply and hold it to what the plan says it must carry:
/// a reply without that is the device answering no. True when the device
/// answered [finished] instead: it needs nothing more of the plan.
Future<bool> _takeReply(
  _ReplyBuffer replies,
  ReplyWaitDto wait,
  List<int>? finished,
) async {
  final mustCarry = wait.mustCarry;
  final reply = await replies.take(
    wait.expectPrefix,
    errors: wait.errorPrefixes,
    finished: finished,
    minLength: mustCarry == null ? 0 : wait.mustCarryOffset + mustCarry.length,
    timeout: Duration(milliseconds: wait.timeoutMs),
  );
  if (finished != null && _carries(reply, 0, finished)) return true;
  if (mustCarry != null && !_carries(reply, wait.mustCarryOffset, mustCarry)) {
    throw DeviceRefusedException(reply);
  }
  return false;
}

/// How often a stream may be told to resume without getting any further
/// before it is given up: a device asking for the same bytes forever would
/// otherwise be sent them forever.
const _maxResumesWithoutProgress = 5;

/// Send [stream]'s payload, a window at a time. The device says how much it
/// takes before it must answer, and each answer says where to go on from: that
/// offset is the device's, and is honoured even when it is behind what was
/// sent, because the bytes in between did not arrive.
Future<void> _sendStream(
  Future<void> Function(ImageWriteDto) send,
  WindowedStreamDto stream,
  _ReplyBuffer replies,
) async {
  final timeout = Duration(milliseconds: stream.timeoutMs);
  await send(stream.windowQuery);
  final window = _uint32At(
    await replies.take(
      stream.windowReplyPrefix,
      minLength: stream.windowOffset + 4,
      timeout: timeout,
    ),
    stream.windowOffset,
  );
  // A window too small to hold anything would never let the payload finish.
  if (window < 1) throw const DeviceRefusedException([]);

  final total = stream.bytes.length;
  var offset = 0;
  var furthest = 0;
  var stalls = 0;
  while (true) {
    final end = math.min(offset + window, total);
    for (var at = offset; at < end; at += stream.chunk) {
      await send(
        ImageWriteDto(
          characteristicUuid: stream.characteristicUuid,
          bytes: Uint8List.sublistView(
            stream.bytes,
            at,
            math.min(at + stream.chunk, end),
          ),
        ),
      );
    }
    if (end >= total) return;
    final reply = await replies.take(
      stream.resumePrefix,
      minLength: stream.resumeOffset + 4,
      timeout: timeout,
    );
    offset = _uint32At(reply, stream.resumeOffset);
    if (offset > end) throw DeviceRefusedException(reply);
    if (offset > furthest) {
      furthest = offset;
      stalls = 0;
    } else if (++stalls >= _maxResumesWithoutProgress) {
      throw TimeoutException('the device stopped taking data', timeout);
    }
  }
}

/// The big-endian u32 at [offset], which the caller has checked is there.
int _uint32At(List<int> bytes, int offset) =>
    ByteData.sublistView(Uint8List.fromList(bytes)).getUint32(offset);

/// Run [commandName] as the conversation it is, for a command that is one
/// (see [SpecCodec.encodeCommandExchange]). False, with nothing sent, for
/// every command that is only a write. With no [specYaml], [serviceUuid] is a
/// service of the Bluetooth standard. [writeTimeout] is
/// [runImageWritePlan]'s.
Future<bool> runCommandExchange(
  BleService ble,
  SpecCodec codec, {
  required String deviceId,
  required String? specYaml,
  required String serviceUuid,
  required String charUuid,
  required String commandName,
  required Map<String, double> params,
  void Function()? onEncoded,
  Duration? writeTimeout,
}) async {
  // Sized for the smallest link: a setting is a few dozen bytes, and asking
  // the MTU would put a round trip in front of every ordinary command too.
  // Some standard commands are completed with what the device says right now.
  final needed = specYaml == null
      ? await codec.standardCommandNeeds(
          serviceUuid: serviceUuid,
          charUuid: charUuid,
        )
      : null;
  final plan = needed == null
      ? await codec.encodeCommandExchange(
          specYaml: specYaml,
          serviceUuid: serviceUuid,
          charUuid: charUuid,
          commandName: commandName,
          params: params,
          maxPayloadPerWrite: writePayloadForMtu(0),
        )
      : await codec.encodeStandardCommand(
          serviceUuid: serviceUuid,
          charUuid: charUuid,
          commandName: commandName,
          params: params,
          state: await ble.readCharacteristic(deviceId, serviceUuid, needed),
        );
  if (plan == null) return false;
  onEncoded?.call();
  await runImageWritePlan(ble, deviceId, plan, writeTimeout: writeTimeout);
  return true;
}

Future<void> _pollUntilDone(
  Future<void> Function(ImageWriteDto) send,
  CompletionPollDto poll,
  _ReplyBuffer replies, {
  required List<List<int>> errors,
  required Duration replyTimeout,
}) async {
  final budget = Duration(milliseconds: poll.timeoutMs);
  final deadline = DateTime.now().add(budget);
  // The last status that said "not done", so a deadline passed while the
  // device kept answering is reported as what it said, not as silence.
  List<int>? notDone;
  Never expired() {
    final last = notDone;
    if (last != null) throw PollNotDoneException(last, budget);
    throw TimeoutException('the device never reported done', budget);
  }

  while (true) {
    await send(poll.request);
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) expired();
    final List<int> reply;
    try {
      reply = await replies.take(
        poll.replyPrefix,
        errors: errors,
        // The whole field the verdict is read from, not just the prefix: a
        // reply split across notifications must not be judged half-arrived.
        minLength: poll.doneOffset + poll.doneBytes.length,
        // One lost notification costs one re-ask, not the whole budget.
        timeout: remaining < replyTimeout ? remaining : replyTimeout,
      );
    } on TimeoutException {
      if (!DateTime.now().isBefore(deadline)) expired();
      continue;
    }
    if (_carries(reply, poll.doneOffset, poll.doneBytes)) return;
    notDone = reply;
    await Future<void>.delayed(Duration(milliseconds: poll.intervalMs));
  }
}

/// Whether [reply] holds [bytes] starting at [offset].
bool _carries(List<int> reply, int offset, List<int> bytes) {
  if (reply.length < offset + bytes.length) return false;
  for (var k = 0; k < bytes.length; k++) {
    if (reply[offset + k] != bytes[k]) return false;
  }
  return true;
}

/// Notification bytes as one rolling stream: a reply can arrive split across
/// notifications at a small MTU, or two in one, so replies are found by
/// prefix in the concatenation rather than per notification.
class _ReplyBuffer {
  final StopSignal? _stop;
  final List<int> _bytes = [];
  Completer<void>? _arrived;

  _ReplyBuffer(this._stop) {
    unawaited(_stop?.whenStopped.then((_) => wake()));
  }

  void add(List<int> chunk) {
    _bytes.addAll(chunk);
    wake();
  }

  /// Wake whoever is waiting, to look again.
  void wake() {
    final waiting = _arrived;
    _arrived = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
  }

  /// Wait for [prefix] to appear with at least [minLength] bytes from its
  /// start; return those bytes on, and drop everything — each request has
  /// one reply, so what came before it is stale and what came with it is
  /// spent. Whichever of [prefix] and [errors] appears FIRST decides: an
  /// error pattern that happens to occur later, inside other data, is not
  /// a refusal. [finished] is a second thing to wait for, whole as it stands.
  Future<List<int>> take(
    List<int> prefix, {
    List<int>? finished,
    List<List<int>> errors = const [],
    int minLength = 0,
    required Duration timeout,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      var at = _find(prefix);
      var needed = minLength;
      final finishedAt = finished == null ? -1 : _find(finished);
      if (finishedAt >= 0 && (at < 0 || finishedAt <= at)) {
        at = finishedAt;
        needed = 0;
      }
      var errorAt = -1;
      for (final error in errors) {
        final e = _find(error);
        if (e >= 0 && (errorAt < 0 || e < errorAt)) errorAt = e;
      }
      if (errorAt >= 0 && (at < 0 || errorAt < at)) {
        final reply = _bytes.sublist(errorAt);
        _bytes.clear();
        throw DeviceRefusedException(reply);
      }
      if (at >= 0 && _bytes.length - at >= needed) {
        final reply = _bytes.sublist(at);
        _bytes.clear();
        return reply;
      }
      if (_stop?.stopped ?? false) throw const ImagePlanStoppedException();
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('no reply from the device', timeout);
      }
      final arrived = _arrived ??= Completer<void>();
      await arrived.future.timeout(remaining, onTimeout: () {});
    }
  }

  int _find(List<int> pattern) {
    if (pattern.isEmpty) return -1;
    outer:
    for (var i = 0; i + pattern.length <= _bytes.length; i++) {
      for (var k = 0; k < pattern.length; k++) {
        if (_bytes[i + k] != pattern[k]) continue outer;
      }
      return i;
    }
    return -1;
  }
}
