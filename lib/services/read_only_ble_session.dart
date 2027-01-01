// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/error_text.dart';
import '../core/hex.dart';
import '../core/log.dart';
import '../models/ble_discovered_service.dart';
import 'ble_service.dart';
import 'ble_write_plan_runner.dart';

/// A read-only BLE device could not be read.
class ReadOnlyBleException extends MessageException {
  const ReadOnlyBleException(super.message);
}

/// The GATT half of a read-only handler: connect, confirm the service, hold
/// one subscription, write what Rust built, and let go.
///
/// It has no idea what a frame means, and no way to invent one. The clients
/// using it pass it bytes from the handler's own encoders, which build reads
/// only.
class ReadOnlyBleSession {
  final BleService ble;
  final String deviceId;
  final String serviceUuid;
  final String writeUuid;
  final String notifyUuid;

  StreamSubscription<List<int>>? _subscription;
  bool _connecting = false;
  bool _connected = false;
  bool _closed = false;

  ReadOnlyBleSession({
    required this.ble,
    required this.deviceId,
    required this.serviceUuid,
    required this.writeUuid,
    required this.notifyUuid,
  });

  bool get isClosed => _closed;

  /// Connect, confirm the service, and subscribe. [missingService] is what to
  /// tell the user when the device does not carry it.
  Future<void> open({
    required void Function(List<int> bytes) onBytes,
    required void Function(Object error) onError,
    required String missingService,

    /// Asked with the discovered services before anything is subscribed or
    /// written; a non-null answer ends the session with that message. How a
    /// handler refuses a model it can tell only once connected.
    Future<String?> Function(List<BleDiscoveredService> services)? vet,
  }) async {
    if (_closed) return;
    _connecting = true;
    try {
      await ble.connect(deviceId);
    } finally {
      _connecting = false;
    }
    if (_closed) {
      // Closed while the connect was pending, and the connect won the race. It
      // took a claim nobody else will release, and a peripheral left holding a
      // connection stops advertising.
      await _release();
      return;
    }
    _connected = true;
    final services = await ble.discoverServices(deviceId);
    final wanted = normalizeUuid(serviceUuid);
    if (!services.any((s) => normalizeUuid(s.uuid) == wanted)) {
      throw ReadOnlyBleException(missingService);
    }
    if (vet != null) {
      final refusal = await vet(services);
      if (refusal != null) throw ReadOnlyBleException(refusal);
    }
    if (_closed) return;
    final notifications = ble.subscribeCharacteristic(
      deviceId,
      serviceUuid,
      notifyUuid,
    );
    _subscription = notifications.listen(
      onBytes,
      onError: onError,
      // A link that drops closes the stream without an error. Left unheard,
      // the panel kept "reading" a device that had gone, holding its
      // connection claim until the user noticed.
      onDone: () {
        if (!_closed) {
          onError(const ReadOnlyBleException('The device disconnected.'));
        }
      },
    );
    if (notifications case final BleReadyNotificationStream ready) {
      await ready.ready;
    }
  }

  /// Write one frame, split to the link's MTU where it does not fit.
  Future<void> write(List<int> frame) async {
    if (_closed) return;
    final payload = writePayloadForMtu(await ble.mtu(deviceId));
    final packets = [
      for (var offset = 0; offset < frame.length; offset += payload)
        frame.sublist(
          offset,
          offset + payload < frame.length ? offset + payload : frame.length,
        ),
    ];
    if (ble case BlePacketWriter writer) {
      await writer.writeCharacteristicPackets(
        deviceId,
        serviceUuid,
        writeUuid,
        packets,
      );
      return;
    }
    for (final packet in packets) {
      await ble.writeCharacteristic(deviceId, serviceUuid, writeUuid, packet);
    }
  }

  Future<void> close() async {
    _closed = true;
    await _subscription?.cancel();
    _subscription = null;
    if (_connecting) {
      // No claim yet, so disconnect here could release someone else's. Ask for
      // the pending connect to be dropped; if it lands anyway, open() releases
      // what it took.
      if (ble case BleConnectCanceller canceller) {
        try {
          await canceller.cancelConnect(deviceId);
        } on Object catch (e) {
          Log.ble.debug('read-only session cancel failed', error: e);
        }
      }
      return;
    }
    if (!_connected) return;
    _connected = false;
    await _release();
  }

  Future<void> _release() async {
    try {
      await ble.disconnect(deviceId);
    } on Object catch (e) {
      Log.ble.debug('read-only session disconnect failed', error: e);
    }
  }
}

/// What every read-only handler's client is around its own protocol: one
/// [ReadOnlyBleSession], a stream of readings that starts the session when
/// first asked for, one way to fail, and one way to let go.
///
/// A client supplies [run] and its frame handling and keeps its own timers.
/// Shared here so the four clients cannot come to disagree on the parts that
/// are not protocol: that a failure after close is silence, that
/// notifications are handled one at a time in the order they came, and that
/// the output closes last.
abstract class ReadOnlyBleClient<R> {
  @protected
  final ReadOnlyBleSession session;

  /// The device family, for the log line a failed session leaves.
  final String _label;

  final _output = StreamController<R>.broadcast();
  Future<void> _queue = Future<void>.value();
  bool _started = false;

  ReadOnlyBleClient(this.session, this._label);

  /// Readings as they arrive, with a [ReadOnlyBleException] on the stream when
  /// the session cannot go on. Listening starts the session; closing ends it.
  Stream<R> watch() {
    if (!_started) {
      _started = true;
      unawaited(run());
    }
    return _output.stream;
  }

  /// Open the session and do the handler's connect sequence. Called once.
  @protected
  Future<void> run();

  /// Cancel this client's timers and anything else it has waiting. Called by
  /// [close] before the session is let go, so nothing fires into a closed one.
  @protected
  void cancelPending();

  @protected
  void emit(R reading) {
    if (!_output.isClosed) _output.add(reading);
  }

  /// End the session with [error] on the stream. Says nothing once closed:
  /// what a closing link throws on its way down is not news.
  @protected
  void fail(Object error) {
    if (session.isClosed) return;
    Log.ble.warning('$_label session failed', error: error);
    if (!_output.isClosed) _output.addError(error);
    unawaited(close());
  }

  /// Run [task] after every task queued before it, so two notifications are
  /// never half-handled at once. A task that throws ends the session.
  @protected
  void enqueue(Future<void> Function() task) {
    _queue = _queue.then((_) => task()).catchError(fail);
  }

  @mustCallSuper
  Future<void> close() async {
    cancelPending();
    await session.close();
    if (!_output.isClosed) await _output.close();
  }
}
