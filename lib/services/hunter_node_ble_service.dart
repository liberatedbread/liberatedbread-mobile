// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';

import '../core/hex.dart';
import '../core/log.dart';
import '../models/ble_discovered_service.dart';
import '../src/rust/api/hunter_api.dart' as rust;
import 'ble_reply_queue.dart';
import 'ble_service.dart';
import 'ble_service_layer.dart';

export '../src/rust/api/hunter_api.dart' show HunterRequestKind;

/// A Hunter NODE-BT's login packets and JSON, which are made and judged in
/// Rust (`protocol::hunter_node`). An interface so the layer can be tested
/// without it.
abstract interface class HunterCodec {
  /// What [body] asks for, or null when it is no request this app sends.
  rust.HunterRequestKind? requestKind(List<int> body);

  /// Whether [reply] answers a request of [kind]; null for another's. Throws
  /// for what is no reply at all.
  bool? replyAccepts(rust.HunterRequestKind kind, List<int> reply);

  bool pinIsValid(String pin);
  List<int> loginRequest();

  /// The answer to [challenge], or null to ask for another.
  List<int>? loginResponse(String pin, List<int> challenge);
  bool loginAccepted(List<int> result);
}

class RustHunterCodec implements HunterCodec {
  const RustHunterCodec();

  @override
  rust.HunterRequestKind? requestKind(List<int> body) =>
      rust.hunterRequestKind(body: body);

  @override
  bool? replyAccepts(rust.HunterRequestKind kind, List<int> reply) =>
      rust.hunterReplyAccepts(kind: kind, reply: reply);

  @override
  bool pinIsValid(String pin) => rust.hunterPinIsValid(pin: pin);

  @override
  List<int> loginRequest() => rust.hunterLoginRequest();

  @override
  List<int>? loginResponse(String pin, List<int> challenge) =>
      rust.hunterLoginResponse(pin: pin, challenge: challenge);

  @override
  bool loginAccepted(List<int> result) =>
      rust.hunterLoginAccepted(result: result);
}

/// The [BleService] every screen uses, with a Hunter NODE-BT's login and
/// message framing underneath its request characteristic.
///
/// The controller speaks on the Nordic UART service, which any number of
/// unrelated devices carry, so what makes a device a controller here is the
/// PIN service beside it. On one that has it, a write of a request is:
/// subscribe, prove the owner's PIN once per connection, send the request in
/// acknowledged 20-byte pieces, and wait for the whole reply before the next.
/// Subscribers to the response characteristic get whole replies.
///
/// A start is never sent twice: a lost reply may belong to a valve that is
/// already open. Stopping goes ahead of everything.
///
/// The same request to a device without the PIN service is refused, so that
/// picking the wrong type for a UART gadget sends it nothing. All other
/// traffic passes straight through to [inner].
class HunterNodeBleService extends BleServiceLayer {
  final HunterCodec codec;

  /// The controller's PIN as the owner entered it, or null when they have not.
  final Future<String?> Function(String deviceId) pinOf;
  final Duration replyTimeout;

  final _links = <String, _HunterLink>{};

  HunterNodeBleService(
    super.inner, {
    required this.pinOf,
    this.codec = const RustHunterCodec(),
    this.replyTimeout = const Duration(seconds: 15),
  });

  static const messageService = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const requestUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const responseUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';
  static const pinService = '0ed3e3d3-8cd8-4f29-8fec-a7d3a2c5443e';
  static const pinUuid = '4c9dbe52-3566-4dfc-a299-4ea1353970e2';

  /// Devices whose services were seen, and whether each is a controller.
  final _isController = <String, bool>{};

  static bool _on(String service, String char, String s, String c) =>
      normalizeUuid(service) == s && normalizeUuid(char) == c;

  @override
  Future<List<BleDiscoveredService>> discoverServices(String deviceId) async {
    final services = await inner.discoverServices(deviceId);
    bool has(String service, String char) => services.any(
      (s) => s.characteristics.any((c) => _on(s.uuid, c.uuid, service, char)),
    );
    _isController[deviceId] =
        has(pinService, pinUuid) &&
        has(messageService, requestUuid) &&
        has(messageService, responseUuid);
    return services;
  }

  bool _isResponse(String deviceId, String service, String char) =>
      _isController[deviceId] == true &&
      _on(service, char, messageService, responseUuid);

  _HunterLink _link(String deviceId) =>
      _links.putIfAbsent(deviceId, () => _HunterLink(this, deviceId));

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    final toPin = _on(serviceUuid, charUuid, pinService, pinUuid);
    final toRequest = _on(serviceUuid, charUuid, messageService, requestUuid);
    if (toPin) {
      throw const DeviceReplyException(
        'The app logs in to this controller itself; nothing else is written '
        'there.',
      );
    }
    // '{': the cheap test, on every write to every UART device.
    if (toRequest &&
        (_isController[deviceId] == true || value.firstOrNull == 0x7b)) {
      final kind = codec.requestKind(value);
      if (_isController[deviceId] == null && kind != null) {
        await discoverServices(deviceId);
      }
      final isController = _isController[deviceId] == true;
      if (kind != null && !isController) {
        throw const DeviceReplyException(
          'This is not a Hunter NODE-BT: it has no PIN service. Nothing was '
          'sent.',
        );
      }
      if (isController) {
        if (kind == null) {
          throw const DeviceReplyException(
            'That is not a request this app sends to a controller.',
          );
        }
        return _link(deviceId).send(kind, value);
      }
    }
    return inner.writeCharacteristic(deviceId, serviceUuid, charUuid, value);
  }

  @override
  Future<List<int>> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) async =>
      _isResponse(deviceId, serviceUuid, charUuid) ||
          _on(serviceUuid, charUuid, pinService, pinUuid)
      // A piece of some reply, or of a login, is what they would give.
      ? const []
      : await inner.readCharacteristic(deviceId, serviceUuid, charUuid);

  @override
  Future<void> writeCharacteristicPackets(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<List<int>> packets, {
    void Function()? onPacketWritten,
  }) async {
    if (!(_isController[deviceId] == true &&
        _on(serviceUuid, charUuid, messageService, requestUuid))) {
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
  Stream<List<int>> subscribeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => _on(serviceUuid, charUuid, pinService, pinUuid)
      // The login is nobody else's to watch.
      ? const Stream.empty()
      : _isResponse(deviceId, serviceUuid, charUuid)
      ? _link(deviceId).readings()
      : inner.subscribeCharacteristic(deviceId, serviceUuid, charUuid);

  @override
  List<List<int>> recentNotifications(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => _isResponse(deviceId, serviceUuid, charUuid)
      ? [...?_links[deviceId]?._latest.values]
      : inner.recentNotifications(deviceId, serviceUuid, charUuid);
}

class _HunterLink {
  final HunterNodeBleService layer;
  final String deviceId;

  _HunterLink(this.layer, this.deviceId);

  final _queue = BleReplyQueue();
  final _out = StreamController<List<int>>.broadcast();

  /// The last answer to each read, by its request, for a card that opens
  /// after the read was made.
  final _latest = <String, List<int>>{};

  final _subscriptions = <StreamSubscription<Object?>>[];
  final _partial = <int>[];
  bool _overlong = false;
  bool _loggedIn = false;

  /// Who is waiting for a login packet, if anybody.
  Completer<List<int>>? _pinPacket;

  /// A PIN the controller turned down. What it does after several is not
  /// known, so it is not offered again until the owner changes it.
  String? _refusedPin;

  static const _piece = 20;
  static const _maxReply = 65536;

  /// Challenges are random and roughly one in thirty cannot be answered.
  static const _loginTries = 5;

  Stream<List<int>> readings() => Stream.multi((listener) {
    _latest.values.forEach(listener.add);
    final forward = _out.stream.listen(listener.add);
    listener.onCancel = forward.cancel;
  });

  Future<void> send(rust.HunterRequestKind kind, List<int> body) {
    const start = rust.HunterRequestKind.start;
    final reading = kind == rust.HunterRequestKind.read;
    return _queue.run(
      (turn) async {
        await _logIn();
        List<int>? answer;
        await turn.exchange(
          () async {
            for (var at = 0; at < body.length; at += _piece) {
              final end = at + _piece;
              await _write(
                HunterNodeBleService.messageService,
                HunterNodeBleService.requestUuid,
                body.sublist(at, end < body.length ? end : body.length),
              );
            }
          },
          judge: (reply) {
            final bool? accepted;
            try {
              accepted = layer.codec.replyAccepts(kind, reply);
            } catch (_) {
              return reading ? false : null;
            }
            if (accepted == true) answer = reply;
            return accepted;
          },
          timeout: layer.replyTimeout,
          refused: 'The controller did not accept that.',
          unanswered: switch (kind) {
            start =>
              'The controller did not confirm. It may be watering: look '
                  'before you start it again.',
            rust.HunterRequestKind.stop =>
              'The stop was sent, but the controller did not confirm it. '
                  'Check that the water is off.',
            _ => 'The controller did not answer.',
          },
        );
        final reply = answer;
        if (reading && reply != null) {
          _latest[utf8.decode(body, allowMalformed: true)] = reply;
          _out.add(reply);
        }
      },
      urgent: kind == rust.HunterRequestKind.stop,
      question: reading,
    );
  }

  Future<void> _write(String service, String char, List<int> value) => layer
      .inner
      .writeCharacteristic(deviceId, service, char, value)
      .timeout(layer.replyTimeout);

  Future<void> _logIn() async {
    if (_loggedIn) return;
    final pin = await layer.pinOf(deviceId);
    if (pin == null) {
      throw const DeviceReplyException(
        "Enter the controller's PIN first, above.",
      );
    }
    if (!layer.codec.pinIsValid(pin)) {
      throw const DeviceReplyException('A controller PIN is four digits.');
    }
    if (pin == _refusedPin) throw _wrongPin;
    try {
      await _listen();
      for (var tries = _loginTries; tries > 0; tries--) {
        final challenge = await _exchangePin(layer.codec.loginRequest());
        final response = layer.codec.loginResponse(pin, challenge);
        if (response == null) continue;
        if (!layer.codec.loginAccepted(await _exchangePin(response))) {
          _refusedPin = pin;
          throw _wrongPin;
        }
        _refusedPin = null;
        _loggedIn = true;
        Log.ble.info('logged in to the controller $deviceId');
        return;
      }
      throw const DeviceReplyException(
        'The controller could not be logged in to. Try again.',
      );
    } on TimeoutException {
      throw const DeviceReplyException(
        'The controller did not answer. Its own app, or another phone, may '
        'be connected to it.',
      );
    } on DeviceReplyException {
      rethrow;
    } on BleLinkDroppedException {
      rethrow;
    } catch (e) {
      // Never the packet, which gives the PIN away. The type is enough.
      Log.ble.warning('controller login failed: ${e.runtimeType}');
      throw const DeviceReplyException(
        'The controller did not answer the login the way this app expects.',
      );
    }
  }

  static const _wrongPin = DeviceReplyException(
    'The controller did not accept the PIN. Change it above.',
  );

  Future<List<int>> _exchangePin(List<int> packet) async {
    final next = _pinPacket = Completer<List<int>>();
    next.future.ignore();
    try {
      await _write(
        HunterNodeBleService.pinService,
        HunterNodeBleService.pinUuid,
        packet,
      );
      return await next.future.timeout(layer.replyTimeout);
    } finally {
      _pinPacket = null;
    }
  }

  Future<void> _listen() async {
    if (_subscriptions.isNotEmpty) return;
    final inner = layer.inner;
    _subscriptions.add(
      inner.connectionState(deviceId).listen((state) {
        if (state == BleConnectionState.disconnected) _reset();
      }),
    );
    for (final (service, char, onBytes) in [
      (
        HunterNodeBleService.messageService,
        HunterNodeBleService.responseUuid,
        _onReply,
      ),
      (
        HunterNodeBleService.pinService,
        HunterNodeBleService.pinUuid,
        _onPinPacket,
      ),
    ]) {
      final stream = inner.subscribeCharacteristic(deviceId, service, char);
      _subscriptions.add(
        stream.listen(
          onBytes,
          onError: (Object e) => Log.ble.debug(
            'controller notifications failed: ${e.runtimeType}',
          ),
        ),
      );
      if (stream is BleReadyNotificationStream) {
        try {
          await stream.ready.timeout(layer.replyTimeout);
        } catch (_) {
          _unsubscribe();
          rethrow;
        }
      }
    }
  }

  void _onPinPacket(List<int> packet) {
    final waiting = _pinPacket;
    if (waiting != null && !waiting.isCompleted) waiting.complete(packet);
  }

  /// Replies end at a NUL. A reply with more after it in the same piece is not
  /// one the spec describes, so the rest is dropped.
  void _onReply(List<int> piece) {
    final end = piece.indexOf(0);
    final bytes = end < 0 ? piece : piece.sublist(0, end);
    if (_partial.length + bytes.length < _maxReply) {
      _partial.addAll(bytes);
    } else {
      _overlong = true;
    }
    if (end < 0) return;
    final reply = List<int>.unmodifiable(_partial);
    final whole = !_overlong && reply.isNotEmpty;
    _partial.clear();
    _overlong = false;
    if (whole) _queue.add(reply);
  }

  void _unsubscribe() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  void _reset() {
    _loggedIn = false;
    _partial.clear();
    _overlong = false;
    _latest.clear();
    _unsubscribe();
    const gone = BleLinkDroppedException();
    final waiting = _pinPacket;
    if (waiting != null && !waiting.isCompleted) waiting.completeError(gone);
    _queue.fail(gone);
  }
}
