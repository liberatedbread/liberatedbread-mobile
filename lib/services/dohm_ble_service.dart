// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import '../core/hex.dart';
import '../core/log.dart';
import '../src/rust/api/dohm_api.dart' as rust;
import 'ble_reply_queue.dart';
import 'ble_service.dart';
import 'ble_service_layer.dart';

/// What the Dohm Connect's lines of text mean, which is decided in Rust
/// (`protocol::dohm`). An interface so the layer can be tested without it.
abstract interface class DohmCodec {
  List<int> askId();
  String? deviceId(List<int> reply);
  List<int> addressed(List<int> command, String deviceId);
  bool? answers(List<int> sent, List<int> reply);
  bool isOff(List<int> command);
}

class RustDohmCodec implements DohmCodec {
  const RustDohmCodec();

  @override
  List<int> askId() => rust.dohmAskId();

  @override
  String? deviceId(List<int> reply) => rust.dohmDeviceId(reply: reply);

  @override
  List<int> addressed(List<int> command, String deviceId) =>
      rust.dohmAddressed(command: command, deviceId: deviceId);

  @override
  bool? answers(List<int> sent, List<int> reply) =>
      rust.dohmAnswers(sent: sent, reply: reply);

  @override
  bool isOff(List<int> command) => rust.dohmIsOff(command: command);
}

/// The [BleService] every screen uses, with a Dohm Connect's conversation
/// underneath its command characteristic.
///
/// Every command names the unit by an ID only the unit can tell, and every
/// reply names nothing. So a write here is: learn the ID if this link has not
/// yet, put it in, send, and wait for the reply before the next one goes. A
/// write that fails says the machine refused it or did not answer, which a
/// plain write could not know. Turning the machine off goes ahead of the rest.
///
/// Every other service passes straight through to [inner].
class DohmBleService extends BleServiceLayer {
  final DohmCodec codec;
  final Duration replyTimeout;

  /// For each of three tries at the ID, which is slow to come on a new link.
  final Duration idTimeout;

  final _links = <String, _DohmLink>{};

  DohmBleService(
    super.inner, {
    this.codec = const RustDohmCodec(),
    this.replyTimeout = const Duration(seconds: 15),
    this.idTimeout = const Duration(seconds: 10),
  });

  static const serviceUuid = '00005600-d102-11e1-9b23-00025b005aa5';
  static const channelUuid = '00005601-d102-11e1-9b23-00025b005aa5';

  bool _isChannel(String service, String characteristic) =>
      normalizeUuid(service) == serviceUuid &&
      normalizeUuid(characteristic) == channelUuid;

  _DohmLink _link(String deviceId) =>
      _links.putIfAbsent(deviceId, () => _DohmLink(this, deviceId));

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) => _isChannel(serviceUuid, charUuid)
      ? _link(deviceId).send(value)
      : inner.writeCharacteristic(deviceId, serviceUuid, charUuid, value);

  @override
  Future<List<int>> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) async => _isChannel(serviceUuid, charUuid)
      // The last reply to who knows what: no reading of anything.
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
    if (!(_isChannel(serviceUuid, charUuid))) {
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
  ) => _isChannel(serviceUuid, charUuid)
      ? _link(deviceId).lines()
      : inner.subscribeCharacteristic(deviceId, serviceUuid, charUuid);

  @override
  List<List<int>> recentNotifications(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => _isChannel(serviceUuid, charUuid)
      ? [...?_links[deviceId]?._latest.values]
      : inner.recentNotifications(deviceId, serviceUuid, charUuid);
}

class _DohmLink {
  final DohmBleService layer;
  final String deviceId;

  _DohmLink(this.layer, this.deviceId);

  final _queue = BleReplyQueue();
  final _out = StreamController<List<int>>.broadcast();

  /// The last report of each kind, by its letter, for a card that opens after
  /// its question was answered.
  final _latest = <int, List<int>>{};

  StreamSubscription<List<int>>? _raw;
  StreamSubscription<BleConnectionState>? _state;
  final _partial = <int>[];
  String? _id;

  static const _end = 0x24; // $
  static const _comma = 0x2c;

  /// Far past the longest line, so a stream with no end in it cannot grow.
  static const _maxLine = 256;

  Stream<List<int>> lines() => Stream.multi((listener) {
    _latest.values.forEach(listener.add);
    final forward = _out.stream.listen(listener.add);
    listener.onCancel = forward.cancel;
  });

  Future<void> send(List<int> command) => _queue.run(
    (turn) async {
      await _listen();
      final id = _id ??= await _askId(turn);
      final line = layer.codec.addressed(command, id);
      await turn.exchange(
        () => _write(line),
        judge: (reply) => layer.codec.answers(line, reply),
        timeout: layer.replyTimeout,
        refused: 'The machine did not accept that.',
        unanswered:
            'The machine did not answer. Check what it is doing before trying '
            'again.',
      );
    },
    urgent: layer.codec.isOff(command),
    // A question is a lower-case letter.
    question: command.isNotEmpty && command.first >= 0x61,
  );

  Future<String> _askId(ReplyTurn turn) async {
    final ask = layer.codec.askId();
    for (var tries = 3; ; tries--) {
      String? id;
      try {
        await turn.exchange(
          () => _write(ask),
          judge: (reply) =>
              (id = layer.codec.deviceId(reply)) == null ? null : true,
          timeout: layer.idTimeout,
          refused: '',
          unanswered: _noId,
          preparing: true,
        );
        return id!;
      } on DeviceReplyException {
        if (tries <= 1) rethrow;
      }
    }
  }

  static const _noId =
      'The machine did not say which one it is. It answers one controller at '
      'a time: close its own app, and hold its top button for five seconds if '
      'it has never been paired with this phone.';

  Future<void> _write(List<int> line) => layer.inner.writeCharacteristic(
    deviceId,
    DohmBleService.serviceUuid,
    DohmBleService.channelUuid,
    line,
  );

  Future<void> _listen() async {
    if (_raw != null) return;
    final notifications = layer.inner.subscribeCharacteristic(
      deviceId,
      DohmBleService.serviceUuid,
      DohmBleService.channelUuid,
    );
    _raw = notifications.listen(
      _onBytes,
      onError: (Object e) =>
          Log.ble.debug('Dohm notifications on $deviceId failed: $e'),
    );
    _state ??= layer.inner.connectionState(deviceId).listen((state) {
      if (state == BleConnectionState.disconnected) _reset();
    });
    if (notifications is BleReadyNotificationStream) {
      try {
        await notifications.ready;
      } catch (_) {
        unawaited(_raw?.cancel());
        _raw = null;
        rethrow;
      }
    }
  }

  void _onBytes(List<int> bytes) {
    for (final byte in bytes) {
      _partial.add(byte);
      if (byte != _end && _partial.length < _maxLine) continue;
      final line = List<int>.unmodifiable(_partial);
      _partial.clear();
      if (byte != _end) continue;
      if (line.length > 1 && line[1] == _comma) _latest[line.first] = line;
      _out.add(line);
      _queue.add(line);
    }
  }

  /// The ID is asked for again on the next link: a unit can be swapped for
  /// another under one saved name.
  void _reset() {
    _id = null;
    _partial.clear();
    _latest.clear();
    unawaited(_raw?.cancel());
    _raw = null;
    unawaited(_state?.cancel());
    _state = null;
    _queue.fail(const BleLinkDroppedException());
  }
}
