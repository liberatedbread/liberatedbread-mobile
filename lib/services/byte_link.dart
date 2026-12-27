// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// An open stream of bytes, whichever way it was opened.

import 'dart:async';
import 'dart:typed_data';

import 'serial_port_service.dart';

/// A two-way stream with no message boundaries: a Bluetooth Classic serial
/// connection, or a serial port.
abstract interface class ByteLink {
  /// What arrives, in whatever pieces it arrives in. For one listener. Ends,
  /// with an error where there is one, when the link does.
  Stream<Uint8List> get input;

  /// Fails when the other end has not taken [bytes] within [timeout]. How much
  /// of them it did take is then unknown, so the link is fit only to close.
  Future<void> write(List<int> bytes, {Duration timeout = writeTimeout});

  static const writeTimeout = Duration(seconds: 15);

  Future<void> close();
}

/// A serial port as a [ByteLink].
class SerialByteLink implements ByteLink {
  /// How long one read waits. Also how long [close] can take.
  static const _wait = Duration(milliseconds: 100);

  final SerialLink _port;
  late final StreamController<Uint8List> _input = StreamController(
    onListen: () => _reading = _read(),
  );
  Future<void> _reading = Future.value();
  bool _closed = false;

  SerialByteLink(this._port);

  @override
  Stream<Uint8List> get input => _input.stream;

  Future<void> _read() async {
    try {
      while (!_closed) {
        final bytes = await _port.readAvailable(timeout: _wait);
        if (!_closed && bytes.isNotEmpty) _input.add(bytes);
      }
    } on Object catch (e, s) {
      if (!_closed) _input.addError(e, s);
    }
    unawaited(_input.close());
  }

  @override
  Future<void> write(
    List<int> bytes, {
    Duration timeout = ByteLink.writeTimeout,
  }) => _port.write(bytes).timeout(timeout);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _reading;
    await _port.close();
  }
}
