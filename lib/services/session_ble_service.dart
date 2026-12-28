// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import '../core/error_text.dart';
import '../core/hex.dart';
import '../core/log.dart';
import '../src/rust/api/ble_session_api.dart' as rust;
import 'ble_service.dart';
import 'ble_service_layer.dart';

/// Why a device that needs a session could not be talked to, or did not do
/// what it was asked.
class BleSessionException implements UserFacingException {
  @override
  final String message;

  const BleSessionException(this.message);

  @override
  String toString() => message;
}

/// Where a device's session stands, for its screen to show.
enum BleSessionPhase { closed, opening, open, failed }

typedef BleSessionStatus = ({BleSessionPhase phase, String? error});

/// What a session is opened with. [handler] says which protocol; [held] is
/// everything the device's owner gave.
typedef BleSessionConfig = ({int handler, Map<String, String> held});

/// Makes the Rust half of a session. A test makes its own.
typedef BleSessionOpener =
    rust.BleSession Function(String deviceId, BleSessionConfig config);

rust.BleSession openRustBleSession(String deviceId, BleSessionConfig config) =>
    rust.BleSession.open(
      protocol: config.handler,
      held: config.held,
      deviceId: deviceId,
      utcOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
    );

/// The [BleService] the app uses, with a session underneath the devices that
/// need one: Easee chargers, B-hyve hose timers and Cync lights.
///
/// Rust gives those specs commands whose bytes are marked as a body for the
/// session (`protocol::ble_session`), and no radio may be given one. So a
/// marked write is taken here, and finishes when the device has said that it
/// did it, or fails with the reason in words. A state characteristic is
/// answered with the state the session worked out, once the device has
/// credentials. Everything else passes straight through.
///
/// The protocol, its keys and its counters are all in Rust. This does the
/// steps Rust asks for, one at a time, and says what came of them.
class SessionBleService extends BleServiceLayer {
  /// What the owner gave for a device, or null when they have not yet.
  final Future<BleSessionConfig?> Function(String deviceId) configOf;
  final BleSessionOpener open;

  /// Told where each device's session stands as that changes.
  final void Function(String deviceId, BleSessionStatus status)? onStatus;

  /// How long one read, write or subscription may take. Longer than most: the
  /// first write to a charger can bring up the system's pairing prompt.
  final Duration stepTimeout;

  final _links = <String, _Link>{};

  SessionBleService(
    super.inner, {
    required this.configOf,
    this.open = openRustBleSession,
    this.onStatus,
    this.stepTimeout = const Duration(seconds: 40),
  });

  /// The state characteristics, by service. Held here as well as in Rust so
  /// that no other device's traffic needs a call across; a test holds the two
  /// together.
  static const stateChannels = {
    'be312306-9797-2ebc-c947-08eff95544bc':
        '992166b7-8cb3-fba7-9f4b-166fb352c50d',
    '0000fe32-0000-1000-8000-00805f9b34fb':
        '00006c73-fe32-4f58-8b78-98e42b2c047f',
    '00010203-0405-0607-0809-0a0b0c0d1910':
        '00010203-0405-0607-0809-0a0b0c0d1911',
  };

  static final _states = {
    for (final entry in stateChannels.entries)
      '${normalizeUuid(entry.key)}|${normalizeUuid(entry.value)}',
  };

  static bool _isState(String service, String char) =>
      _states.contains('${normalizeUuid(service)}|${normalizeUuid(char)}');

  /// The first bytes of a session body: `LBS1`. As above, held to Rust's by a
  /// test.
  static bool isBody(List<int> bytes) =>
      bytes.length > 4 &&
      bytes[0] == 0x4C &&
      bytes[1] == 0x42 &&
      bytes[2] == 0x53 &&
      bytes[3] == 0x31;

  /// [configOf] for a reading. More than one maker's devices have these
  /// characteristics, so a keychain that will not answer leaves the reading
  /// to the radio, which never makes a session's state out of it.
  Future<BleSessionConfig?> _heldFor(String deviceId) async {
    try {
      return await configOf(deviceId);
    } catch (e) {
      Log.ble.warning('no session details for $deviceId', error: e);
      return null;
    }
  }

  _Link _link(String deviceId) =>
      _links.putIfAbsent(deviceId, () => _Link(this, deviceId));

  /// Drop a device's session, so that the next command opens one with what is
  /// held now. For when the credentials changed.
  void reset(String deviceId) => _links[deviceId]?.close(
    const BleSessionException('The device\'s details were changed. Try again.'),
  );

  /// Open a device's session now rather than at the first command.
  Future<void> start(String deviceId) => _link(deviceId).start();

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) => isBody(value)
      ? _link(deviceId).send(value)
      : super.writeCharacteristic(deviceId, serviceUuid, charUuid, value);

  @override
  Future<void> writeCharacteristicPackets(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<List<int>> packets, {
    void Function()? onPacketWritten,
  }) async {
    if (!packets.any(isBody)) {
      return super.writeCharacteristicPackets(
        deviceId,
        serviceUuid,
        charUuid,
        packets,
        onPacketWritten: onPacketWritten,
      );
    }
    for (final packet in packets) {
      await writeCharacteristic(deviceId, serviceUuid, charUuid, packet);
      onPacketWritten?.call();
    }
  }

  @override
  Future<List<int>> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) async => _isState(serviceUuid, charUuid) && await _heldFor(deviceId) != null
      ? _link(deviceId).lastState ?? const []
      : await super.readCharacteristic(deviceId, serviceUuid, charUuid);

  @override
  Future<List<int>> readCharacteristicWithin(
    String deviceId,
    String serviceUuid,
    String charUuid,
    Duration timeout,
  ) async => _isState(serviceUuid, charUuid) && await _heldFor(deviceId) != null
      ? _link(deviceId).lastState ?? const []
      : await super.readCharacteristicWithin(
          deviceId,
          serviceUuid,
          charUuid,
          timeout,
        );

  @override
  Stream<List<int>> subscribeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) {
    if (!_isState(serviceUuid, charUuid)) {
      return super.subscribeCharacteristic(deviceId, serviceUuid, charUuid);
    }
    // Whose characteristic it is takes a look in the keychain, and more than
    // one maker's devices use the same one.
    final ready = Completer<void>();
    void settle() {
      if (!ready.isCompleted) ready.complete();
    }

    late final StreamController<List<int>> out;
    StreamSubscription<List<int>>? source;
    var cancelled = false;
    out = StreamController<List<int>>(
      onListen: () async {
        final config = await _heldFor(deviceId);
        if (cancelled) return settle();
        final Stream<List<int>> stream;
        if (config == null) {
          stream = inner.subscribeCharacteristic(
            deviceId,
            serviceUuid,
            charUuid,
          );
        } else {
          final link = _link(deviceId);
          stream = link.states;
          // Its failure is the status's to tell, not each reading's.
          unawaited(link.start().catchError((Object _) {}));
        }
        source = stream.listen(
          out.add,
          onError: out.addError,
          onDone: () => unawaited(out.close()),
        );
        if (stream is BleReadyNotificationStream) await stream.ready;
        settle();
      },
      onCancel: () {
        cancelled = true;
        settle();
        return source?.cancel();
      },
    );
    return BleReadyNotificationStream(out.stream, ready.future);
  }
}

/// One device's session and the pump that drives it.
class _Link {
  final SessionBleService layer;
  final String deviceId;

  _Link(this.layer, this.deviceId);

  rust.BleSession? _session;
  Future<rust.BleSession>? _opening;
  String _service = '';

  /// Whoever is waiting for a command, by the number Rust gave it.
  final _jobs = <int, Completer<void>>{};
  final _subscriptions = <String, StreamSubscription<List<int>>>{};
  StreamSubscription<BleConnectionState>? _connection;

  final _states = StreamController<List<int>>.broadcast();
  List<int>? lastState;

  /// The state now, for whoever comes late, and then each one after it.
  Stream<List<int>> get states => Stream.multi((out) {
    if (lastState case final last?) out.add(last);
    final sub = _states.stream.listen(out.add);
    out.onCancel = sub.cancel;
  });

  Completer<void>? _wake;
  BleSessionPhase _phase = BleSessionPhase.closed;

  void _say(BleSessionPhase phase, [String? error]) {
    if (_phase == phase && error == null) return;
    _phase = phase;
    layer.onStatus?.call(deviceId, (phase: phase, error: error));
  }

  Future<void> start() async => await _ensure();

  Future<void> send(List<int> body) async {
    // No wait at all while the session is up, so that a stop pressed after a
    // start can never reach Rust before it.
    final session = _session ?? await _ensure();
    final int job;
    try {
      job = session.submit(body: body);
    } catch (e) {
      throw BleSessionException(_textOf(e));
    }
    final done = _jobs[job] = Completer<void>();
    _nudge();
    return done.future;
  }

  /// The session, opened if there is none. Everyone who asks while it opens
  /// gets the same one, in the order they asked.
  Future<rust.BleSession> _ensure() {
    if (_session case final session?) return Future.value(session);
    return _opening ??= _open().whenComplete(() => _opening = null);
  }

  Future<rust.BleSession> _open() async {
    final config = await layer.configOf(deviceId);
    if (config == null) {
      throw const BleSessionException(
        'This device only listens to its owner. Enter its details on its '
        'screen first.',
      );
    }
    _say(BleSessionPhase.opening);
    final rust.BleSession session;
    try {
      session = layer.open(deviceId, config);
      _service = session.serviceUuid();
    } catch (e) {
      final text = _textOf(e);
      _say(BleSessionPhase.failed, text);
      throw BleSessionException(text);
    }
    _session = session;
    _connection = layer.inner.connectionState(deviceId).listen((state) {
      if (state == BleConnectionState.disconnected) {
        close(const BleSessionException('The device disconnected.'));
      }
    });
    unawaited(_pump(session));
    return session;
  }

  /// End the session, telling everyone who is waiting [error].
  void close(Object error, {bool failed = false}) {
    final session = _session;
    _session = null;
    lastState = null;
    if (session != null) {
      final text = _textOf(error);
      if (!session.isDisposed) session.fail(message: text);
      _say(
        failed ? BleSessionPhase.failed : BleSessionPhase.closed,
        failed ? text : null,
      );
    }
    unawaited(_connection?.cancel());
    _connection = null;
    for (final sub in _subscriptions.values) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    final waiting = _jobs.values.toList();
    _jobs.clear();
    for (final job in waiting) {
      job.completeError(error);
    }
    _nudge();
  }

  void _nudge() {
    final wake = _wake;
    _wake = null;
    wake?.complete();
  }

  /// Do what [session] asks until it is over or replaced.
  Future<void> _pump(rust.BleSession session) async {
    int? waitingFor;
    var deadline = DateTime.now();
    bool current() => identical(_session, session);
    try {
      while (current()) {
        _collect(session);
        // What it learned may have ended it.
        if (!current()) break;
        final step = session.nextStep();
        // Asking can settle a command, too.
        _collect(session);
        switch (step.kind) {
          case rust.BleSessionStepKind.subscribe:
            await _subscribe(session, step.characteristic);
          case rust.BleSessionStepKind.read:
            final bytes = await layer.inner
                .readCharacteristic(deviceId, _service, step.characteristic)
                .timeout(layer.stepTimeout);
            if (!current()) break;
            session.onRead(characteristic: step.characteristic, bytes: bytes);
          case rust.BleSessionStepKind.write:
            await layer.inner
                .writeCharacteristic(
                  deviceId,
                  _service,
                  step.characteristic,
                  step.bytes,
                )
                .timeout(layer.stepTimeout);
          case rust.BleSessionStepKind.sleep:
            await Future<void>.delayed(Duration(milliseconds: step.ms));
          case rust.BleSessionStepKind.wait:
            if (waitingFor != step.id) {
              waitingFor = step.id;
              deadline = DateTime.now().add(Duration(milliseconds: step.ms));
            }
            final left = deadline.difference(DateTime.now());
            if (left > Duration.zero) await _sleepUntilNudged(left);
            if (current() && !DateTime.now().isBefore(deadline)) {
              session.onTimeout(id: step.id);
            }
          case rust.BleSessionStepKind.idle:
            await _sleepUntilNudged();
          case rust.BleSessionStepKind.failed:
            close(BleSessionException(step.message), failed: true);
        }
      }
    } catch (e) {
      Log.ble.warning('the session on $deviceId ended: $e');
      if (current()) {
        close(
          // One that knows what to say, such as a pairing refusal, is said as
          // it is.
          e is UserFacingException
              ? e
              : const BleSessionException(
                  'The device stopped answering part way through. Move '
                  'closer, then try again.',
                ),
          failed: true,
        );
      }
    } finally {
      if (!session.isDisposed) session.dispose();
    }
  }

  Future<void> _sleepUntilNudged([Duration? limit]) async {
    final wake = _wake = Completer<void>();
    if (limit == null) return wake.future;
    final timer = Timer(limit, _nudge);
    await wake.future;
    timer.cancel();
  }

  Future<void> _subscribe(rust.BleSession session, String char) async {
    final stream = layer.inner.subscribeCharacteristic(
      deviceId,
      _service,
      char,
    );
    // An error here comes with the disconnect, or before a write that fails
    // for the same reason; either says it better.
    unawaited(_subscriptions.remove(char)?.cancel());
    _subscriptions[char] = stream.listen((bytes) {
      if (!identical(_session, session)) return;
      session.onNotify(characteristic: char, bytes: bytes);
      _nudge();
    }, onError: (Object e) => Log.ble.debug('notifications on $char: $e'));
    if (stream is BleReadyNotificationStream) {
      await stream.ready.timeout(layer.stepTimeout);
    }
  }

  /// Hand out what [session] has learned and finished.
  void _collect(rust.BleSession session) {
    for (final state in session.takeStates()) {
      lastState = state.value;
      _states.add(state.value);
    }
    for (final outcome in session.takeOutcomes()) {
      final job = _jobs.remove(outcome.job);
      if (job == null) continue;
      if (outcome.error case final error?) {
        job.completeError(BleSessionException(error));
      } else {
        job.complete();
      }
    }
    if (session.isReady()) _say(BleSessionPhase.open);
  }

  /// An error's own words. Rust's come wrapped in the bridge's exception.
  static String _textOf(Object error) => switch (error) {
    UserFacingException(:final message) => message,
    _ => rustErrorText(error),
  };
}

/// What a Rust `anyhow` error said, without the bridge's wrapping or the
/// backtrace it may carry.
String rustErrorText(Object error) {
  final text = '$error';
  final inside = RegExp(
    r'^AnyhowException\((.*)\)$',
    dotAll: true,
  ).firstMatch(text)?.group(1);
  return (inside ?? text).split('\n').first.trim();
}
