// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../core/error_text.dart';
import '../core/log.dart';
import '../src/rust/api/readonly_api.dart';
import '../src/rust/protocol/juicenet.dart';
import 'datagram_bind.dart';

/// The listener could not start, in words for the person holding the phone.
class JuiceNetException implements UserFacingException {
  @override
  final String message;
  const JuiceNetException(this.message);
  @override
  String toString() => message;
}

/// One datagram as heard: who sent it and what it said.
class JuiceNetHeard {
  final InternetAddress from;
  final JuiceNetFrameDto frame;
  final DateTime at;
  const JuiceNetHeard(this.from, this.frame, this.at);
}

/// Whether a [JuiceNetListener] can hear anything right now.
enum JuiceNetListenerStatus {
  /// Never started, or stopped on purpose.
  stopped,

  /// A socket is bound and being read.
  listening,

  /// It was listening and the socket went away underneath it — iOS took it
  /// back while the app was suspended, or a receive failed. Nothing is
  /// being heard, and nobody asked for that. [JuiceNetListener.rebind]
  /// (which a return to the foreground calls) puts it back.
  lost,
}

/// Listens for a JuiceBox's status lines (`juicenet_udp`), READ-ONLY.
///
/// The charger is the UDP client and this phone is where one of the spec's
/// setup routes pointed it. This binds a port and reads what arrives; it
/// never sends a byte, so it never answers with the CMD line that sets the
/// charging current. The socket has no code path to `send`.
///
/// Datagrams from any address other than [chargerHost] are dropped, when it
/// is given, so a stray sender on the LAN cannot fill the card.
///
/// The socket can die without anyone closing it. iOS reclaims a suspended
/// app's sockets, and dart:io reports a failed datagram operation by putting
/// the error on the socket's stream and closing it. Both used to leave
/// [listening] true over a socket that would never deliver again, and the
/// screen saying "Listening" to nobody. So the stream's error, done and
/// `closed` events all move [status] to [JuiceNetListenerStatus.lost], and
/// coming back to the foreground binds the same port again.
class JuiceNetListener {
  final int port;
  final String? chargerHost;

  /// Where the socket comes from; tests may bind loopback.
  final Future<RawDatagramSocket> Function(int port) _bind;

  /// Whether to bind again when the app returns to the foreground. Off in
  /// tests that drive [rebind] themselves.
  final bool rebindOnResume;

  /// How many times [rebind] asks for the port before giving up.
  static const int rebindAttempts = 4;

  /// The pause before [rebind]'s second try; each later one waits a
  /// multiple of it.
  @visibleForTesting
  Duration rebindRetryDelay = const Duration(milliseconds: 150);

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _events;
  AppLifecycleListener? _lifecycle;
  final _heard = StreamController<JuiceNetHeard>.broadcast();
  final _status = _StatusNotifier();
  String? _lostReason;

  /// The port the last socket actually had, so a rebind asks for the same
  /// one the charger was pointed at even when [port] was 0.
  int? _lastBoundPort;
  bool _disposed = false;

  /// Serializes start/stop/rebind: a resume landing mid-start must not bind
  /// a second socket beside the first.
  Future<void> _tail = Future<void>.value();

  JuiceNetListener({
    required this.port,
    this.chargerHost,
    this.rebindOnResume = true,
    Future<RawDatagramSocket> Function(int port)? bind,
  }) : _bind =
           bind ??
           ((port) => bindDatagramSocket(InternetAddress.anyIPv4, port));

  Stream<JuiceNetHeard> get heard => _heard.stream;

  /// Whether a live socket is being read — false once it has closed or
  /// failed, not merely once [stop] was called.
  bool get listening => _status.value == JuiceNetListenerStatus.listening;

  /// [listening] and why not, as something a screen can rebuild on.
  ValueListenable<JuiceNetListenerStatus> get status => _status;

  /// Why [status] is [JuiceNetListenerStatus.lost], in words for the
  /// screen; null otherwise.
  String? get lostReason => _lostReason;

  /// The port actually bound, which differs from [port] only when that was 0.
  int? get boundPort => _socket?.port;

  Future<void> start() => _serialized(() async {
    if (_socket != null) return;
    await _open(port);
    _watchLifecycle();
  });

  /// Bind [onPort] and start reading it. Throws [JuiceNetException] when
  /// the port cannot be had.
  Future<void> _open(int onPort) async {
    final RawDatagramSocket socket;
    try {
      socket = await _bind(onPort);
    } on SocketException catch (e) {
      throw JuiceNetException(
        'Could not listen on UDP port $onPort '
        '(${e.osError?.message ?? e.message}). '
        'Another app may be using it; pick another and point the charger '
        'there.',
      );
    }
    if (_disposed) {
      socket.close();
      return;
    }
    _socket = socket;
    _lastBoundPort = socket.port;
    _lostReason = null;
    final expected = chargerHost == null
        ? null
        : InternetAddress.tryParse(chargerHost!);
    _events = socket.listen(
      (event) {
        if (event == RawSocketEvent.closed) {
          _lost(socket, 'The connection was closed.');
          return;
        }
        if (event != RawSocketEvent.read) return;
        for (var d = socket.receive(); d != null; d = socket.receive()) {
          if (expected != null && d.address != expected) {
            Log.net.debug(
              'juicenet: dropped a datagram from ${d.address.address}',
            );
            continue;
          }
          _heard.add(
            JuiceNetHeard(
              d.address,
              juicenetParseDatagram(datagram: d.data),
              DateTime.now(),
            ),
          );
        }
      },
      // dart:io closes the socket after putting an error here, so there is
      // nothing to keep reading; unhandled, it was also an uncaught zone
      // error.
      onError: (Object error) {
        Log.net.warning('juicenet: the listening socket failed', error: error);
        _lost(socket, 'The connection stopped working.');
      },
      onDone: () => _lost(socket, 'The connection was closed.'),
    );
    _status.value = JuiceNetListenerStatus.listening;
  }

  /// [socket] went away without [stop] asking. Ignored for a socket that is
  /// no longer the current one — a stop or a rebind already replaced it,
  /// and its closing is the expected end, not a loss.
  void _lost(RawDatagramSocket socket, String reason) {
    if (!identical(_socket, socket)) return;
    Log.net.info('juicenet: no longer listening on $_lastBoundPort ($reason)');
    _socket = null;
    unawaited(_events?.cancel());
    _events = null;
    socket.close();
    _lostReason = reason;
    if (!_disposed) _status.value = JuiceNetListenerStatus.lost;
  }

  /// Bind the same port again, replacing the socket whether or not it
  /// looked alive.
  ///
  /// Called when the app returns to the foreground. A socket iOS reclaimed
  /// during suspension does not always say so — it can sit there open and
  /// deaf — so "it still looks fine" is not evidence, and a fresh bind is
  /// cheap. Does nothing unless the listener was started and not stopped.
  /// Returns whether it is listening afterwards; a failed bind leaves
  /// [status] at [JuiceNetListenerStatus.lost] with the reason.
  Future<bool> rebind() => _serialized(() async {
    if (_disposed || _status.value == JuiceNetListenerStatus.stopped) {
      return false;
    }
    final onPort = _lastBoundPort ?? port;
    // Waited for, because close() only asks: dart:io lets go of the
    // descriptor a moment later, and until it has, the port is still "in
    // use" to the bind below that wants it back.
    await _closeCurrentAndWait();
    // And more than one try all the same, for a close that did not report
    // in time and for whatever else briefly holds the port.
    for (var attempt = 1; ; attempt++) {
      try {
        await _open(onPort);
        return listening;
      } on JuiceNetException catch (e) {
        if (attempt < rebindAttempts && !_disposed) {
          await Future<void>.delayed(rebindRetryDelay * attempt);
          continue;
        }
        Log.net.warning(
          'juicenet: could not listen again on $onPort',
          error: e,
        );
        _lostReason = e.message;
        // Assigned even when already lost, so a listener sees the new
        // reason.
        _status.value = JuiceNetListenerStatus.lost;
        _status.changed();
        return false;
      }
    }
  });

  void _watchLifecycle() {
    if (!rebindOnResume || _lifecycle != null) return;
    try {
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(rebind()));
    } catch (_) {
      // No widget binding (a plain Dart test): nothing to resume from.
    }
  }

  void _closeCurrent() {
    final socket = _socket;
    _socket = null;
    unawaited(_events?.cancel());
    _events = null;
    socket?.close();
  }

  /// How long [rebind] waits for the old socket to finish closing before it
  /// binds anyway and leaves the rest to its retries.
  static const Duration _closeWait = Duration(milliseconds: 500);

  /// [_closeCurrent], returning once the socket has actually closed.
  ///
  /// dart:io reports that with a `closed` event and then the end of the
  /// stream, on the subscription [_closeCurrent] would have cancelled — so
  /// this one keeps it just long enough to hear it. The socket is no longer
  /// current by then, so nothing here can be mistaken for a loss.
  Future<void> _closeCurrentAndWait() async {
    final socket = _socket;
    final events = _events;
    _socket = null;
    _events = null;
    if (socket == null) return;
    if (events == null) {
      socket.close();
      return;
    }
    final closed = Completer<void>();
    void done() {
      if (!closed.isCompleted) closed.complete();
    }

    events
      ..onData((event) {
        if (event == RawSocketEvent.closed) done();
      })
      ..onError((Object _) => done())
      ..onDone(done);
    socket.close();
    await closed.future.timeout(_closeWait, onTimeout: () {});
    unawaited(events.cancel());
  }

  Future<void> stop() => _serialized(() async {
    _closeCurrent();
    _lostReason = null;
    if (!_disposed) _status.value = JuiceNetListenerStatus.stopped;
  });

  Future<void> dispose() async {
    await stop();
    _disposed = true;
    _lifecycle?.dispose();
    _lifecycle = null;
    await _heard.close();
    _status.dispose();
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

class _StatusNotifier extends ValueNotifier<JuiceNetListenerStatus> {
  _StatusNotifier() : super(JuiceNetListenerStatus.stopped);

  /// Tell listeners again without a new value: the reason behind it moved.
  void changed() => notifyListeners();
}
