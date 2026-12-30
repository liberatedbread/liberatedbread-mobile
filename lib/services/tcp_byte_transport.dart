// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// One TCP connection's bytes, for the clients whose frames are built and
/// parsed in Rust (AirPort ACP, BiSecur, the HT-W01 camera). An interface so
/// a fake can answer in tests.
abstract interface class TcpByteTransport {
  Future<void> open(String host, int port, Duration timeout);
  Future<void> write(List<int> bytes);

  /// The next bytes to arrive. Throws [TimeoutException] when none do, and
  /// [SocketException] when the far end has closed the connection.
  Future<List<int>> read(Duration timeout);
  Future<void> close();
}

/// [TcpByteTransport] over a real socket.
class SocketByteTransport implements TcpByteTransport {
  /// The [SocketException] text when the far end hangs up. Each client names
  /// its own device here, because the text reaches the logs.
  final String closedMessage;

  Socket? _socket;
  StreamIterator<Uint8List>? _incoming;
  Future<bool>? _pending;

  SocketByteTransport(this.closedMessage);

  @override
  Future<void> open(String host, int port, Duration timeout) async {
    // ignore: close_sinks — held in _socket and destroyed by close().
    final socket = await Socket.connect(host, port, timeout: timeout);
    // Held before anything can throw, so close() always has it to destroy.
    _socket = socket;
    socket.setOption(SocketOption.tcpNoDelay, true);
    _incoming = StreamIterator(socket);
  }

  @override
  Future<void> write(List<int> bytes) async {
    final socket = _socket;
    if (socket == null) throw StateError('not open');
    socket.add(bytes);
    await socket.flush();
  }

  @override
  Future<List<int>> read(Duration timeout) async {
    final incoming = _incoming;
    if (incoming == null) throw StateError('not open');
    // A read that timed out is still waiting on the iterator, which allows
    // only one moveNext at a time, so the next read picks that one up.
    final pending = _pending ??= incoming.moveNext();
    final more = await pending.timeout(timeout);
    _pending = null;
    if (!more) throw SocketException(closedMessage);
    return incoming.current;
  }

  @override
  Future<void> close() async {
    _socket?.destroy();
    _socket = null;
    _incoming = null;
    _pending = null;
  }
}
