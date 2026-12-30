// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:liberated_bread_mobile/services/mqtt_session.dart';

/// A scripted broker (or robot) on the far end of the [MqttSocket] seam.
///
/// The ONE fake for every suite that drives an MQTT session, including the
/// Roomba ones (`RoombaTlsSocket` is a typedef of the same seam). Seven test
/// files each carried their own copy and they had already drifted — only one
/// had the [close] that survives a session which never listened — which is
/// the failure `ScriptedWsSocket` was written to stop on the WebSocket seam.
///
/// Single-subscription, like a real socket: it BUFFERS what the far end
/// sends until the session listens, so a CONNACK scripted before the
/// session subscribes is still delivered. A broadcast controller would drop
/// it.
class ScriptedMqttSocket implements MqttSocket {
  final _out = StreamController<Uint8List>();

  /// Every packet the session wrote, in order (each one a copy).
  final List<List<int>> written = [];

  var closed = false;

  /// How many times the session asked for [incoming]: one per connection
  /// attempt that got as far as attaching to this socket.
  var incomingReads = 0;

  /// Called synchronously for each packet the session writes, after it is
  /// recorded — the hook for a far end that answers what it is sent.
  void Function(List<int> bytes)? onAdd;

  @override
  Stream<Uint8List> get incoming {
    incomingReads++;
    return _out.stream;
  }

  @override
  void add(List<int> bytes) {
    written.add(List.of(bytes));
    onAdd?.call(bytes);
  }

  @override
  Future<void> close() async {
    closed = true;
    if (_out.isClosed) return;
    // A real socket's close() completes on its own; a StreamController's only
    // once its done event reaches a listener, and a session closed before it
    // ever subscribed has none. Do not wait on a listener that never comes.
    final done = _out.close();
    if (_out.hasListener) await done;
  }

  /// The FAR END speaks: deliver bytes to the session.
  void send(List<int> bytes) => _out.add(Uint8List.fromList(bytes));

  /// Push bytes one at a time — the worst case a TLS stream can produce, and
  /// the reason the parser reports how much it consumed.
  Future<void> sendByteByByte(List<int> bytes) async {
    for (final byte in bytes) {
      _out.add(Uint8List.fromList([byte]));
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Script an accepting CONNACK for the next microtask — after the connect
  /// seam has returned this socket, before the session's handshake times out.
  void connack() => scheduleMicrotask(() => send([0x20, 0x02, 0x00, 0x00]));

  /// The FAR END hangs up: the stream ends without the session closing it.
  Future<void> hangUp() async {
    if (!_out.isClosed) await _out.close();
  }

  /// Whether the far end's stream has ended, by either side's doing.
  bool get streamEnded => _out.isClosed;
}
