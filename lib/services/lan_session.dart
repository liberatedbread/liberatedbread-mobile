// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart'
    show AnyhowException;

import '../core/error_text.dart';
import '../core/local_network.dart';

/// Everything a session is opened from.
class LanSessionTarget {
  final String host;

  /// What the device said of itself when it was found.
  final Map<String, String> txt;
  final String specYaml;

  /// The stored credentials, by name.
  final Map<String, String> credentials;

  const LanSessionTarget({
    required this.host,
    required this.txt,
    required this.specYaml,
    required this.credentials,
  });
}

/// One encrypted conversation with one device, kept open between a screen's
/// polls and presses. The sender opens it, and opens another when this one
/// is over.
abstract class LanSession {
  bool get isOpen;

  /// The readings, under the names the spec's entities bind.
  Future<Map<String, String>> state();

  Future<void> send(String commandName, Map<String, String> values);

  Future<void> close();
}

typedef LanSessionOpener = Future<LanSession> Function(LanSessionTarget target);

class LanSessionException implements UserFacingException {
  @override
  final String message;

  const LanSessionException(this.message);

  @override
  String toString() => message;
}

/// The device holds a different key from this app, or none.
class LanSessionKeyException extends LanSessionException {
  const LanSessionKeyException(super.message);
}

class LanSessionUnreachable extends LanSessionException
    implements DeviceUnreachable {
  const LanSessionUnreachable(super.message);
}

class LanSessionDenied extends LanSessionUnreachable
    implements LocalNetworkDenial {
  const LanSessionDenied() : super(localNetworkDeniedMessage);
}

/// What a failed connect or send to [host] is, in words.
LanSessionException lanSessionFailure(Object error, String host) {
  if (error is LanSessionException) return error;
  if (localNetworkDeniedText(error, host: host) != null) {
    return const LanSessionDenied();
  }
  if (error is AnyhowException) {
    return LanSessionException('Not sent: ${error.message}');
  }
  return const LanSessionUnreachable(deviceUnreachableMessage);
}

/// A [LanSession] over a TCP or TLS stream. A subclass says what the bytes
/// mean in [onData] and calls [changed] when something waited for may have
/// happened.
abstract class SocketLanSession implements LanSession {
  final Socket _socket;
  final String host;
  final Duration timeout;
  late final StreamSubscription<Uint8List> _events;
  Completer<void>? _change;
  LanSessionException? _failure;
  bool _over = false;
  Future<void> _turn = Future<void>.value();
  DateTime _heard = DateTime.now();

  SocketLanSession(this._socket, this.host, this.timeout) {
    // A write to a reset connection fails here as well as on the stream.
    unawaited(_socket.done.then((_) {}, onError: (Object _) => finish()));
    _events = _socket.listen(
      (data) {
        if (_over) return;
        _heard = DateTime.now();
        try {
          onData(data);
        } on AnyhowException {
          finish(
            const LanSessionException(
              'The device answered with something this app cannot read.',
            ),
          );
        }
        changed();
      },
      onError: (Object _) => finish(),
      onDone: finish,
    );
  }

  void onData(Uint8List data);

  /// What to say when the device ended the conversation without a reason.
  LanSessionException get closedEarly =>
      const LanSessionException('The device closed the connection. Try again.');

  Duration get sinceHeard => DateTime.now().difference(_heard);

  @override
  bool get isOpen => !_over;

  void write(List<int> bytes) {
    if (bytes.isNotEmpty && !_over) _socket.add(bytes);
  }

  void changed() {
    final waiting = _change;
    _change = null;
    waiting?.complete();
  }

  void finish([LanSessionException? why]) {
    if (_over) return;
    _over = true;
    _failure = why;
    unawaited(_events.cancel());
    _socket.destroy();
    released();
    changed();
  }

  /// Let go of what the session holds. Called once.
  void released() {}

  /// Wait until [happened]. False when [timeout] went by first.
  Future<bool> waitFor(bool Function() happened) async {
    final deadline = DateTime.now().add(timeout);
    while (!happened()) {
      if (_over) throw _failure ?? closedEarly;
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) return false;
      try {
        await (_change ??= Completer<void>()).future.timeout(left);
      } on TimeoutException {
        return false;
      }
    }
    return true;
  }

  /// Run [act] once everything asked before it is done, so that an answer
  /// belongs to the question before it.
  Future<T> inTurn<T>(Future<T> Function() act) {
    final result = _turn.then((_) => act());
    _turn = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<void> close() async => finish();
}
