// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';

import '../core/error_text.dart';
import '../core/log.dart';
import '../src/rust/api/pppp_api.dart';
import 'datagram_bind.dart';

export '../src/rust/api/pppp_api.dart' show PpppData;

/// A device did not open a PPPP session.
class PpppException implements UserFacingException {
  @override
  final String message;

  /// Where it is, when it answered that much.
  final InternetAddress? address;

  const PpppException(this.message, {this.address});

  @override
  String toString() => message;
}

/// An open PPPP session with a device on this network: the peer-to-peer
/// transport of the eufyMake E1 and of many IP cameras.
///
/// Rust says what to send and what it means (`rust/src/protocol/pppp.rs`,
/// which also says how much of this has been proven). This has the socket and
/// the clock.
class PpppLink {
  /// How often to say again what may have been lost, and that this end is
  /// still here.
  static const _tick = Duration(milliseconds: 500);

  final RawDatagramSocket _socket;
  final PpppSession _session;
  final _data = StreamController<PpppData>.broadcast();
  final _opened = Completer<void>();
  late final Timer _ticker;

  /// Where to look for the device until it answers.
  final List<InternetAddress> _search;
  final int _searchPort;

  /// Where it answered from.
  (InternetAddress, int)? _device;

  PpppLink._(this._socket, this._session, this._search, this._searchPort) {
    _socket
      ..broadcastEnabled = true
      ..listen(
        (event) {
          if (event == RawSocketEvent.read) _read();
        },
        // An address that cannot be sent to: another may, and if none does
        // the search runs out.
        onError: (Object e) => Log.net.debug('pppp: $e'),
      );
    _ticker = Timer.periodic(_tick, (_) => _send(_session.tick()));
    _send(_session.tick());
  }

  /// Find the device called [deviceId] and open a session with it. No server
  /// is asked. [lastAddress] is tried too, for networks and phones that do not
  /// pass a broadcast on.
  static Future<PpppLink> open(
    String deviceId, {
    String? lastAddress,
    Duration within = const Duration(seconds: 4),
    DatagramBinder bind = bindDatagramSocket,
    String broadcast = '255.255.255.255',
    int? port,
  }) async {
    // First, since it fails when that is no device id.
    final session = PpppSession(deviceId: deviceId);
    final link = PpppLink._(await bind(InternetAddress.anyIPv4, 0), session, [
      InternetAddress(broadcast),
      ?InternetAddress.tryParse(lastAddress ?? ''),
    ], port ?? ppppPort());
    try {
      await link._opened.future.timeout(within);
      return link;
    } on TimeoutException {
      final address = link._device?.$1;
      link.close();
      throw PpppException(
        address == null
            ? 'It did not answer on this network.'
            : 'It answered from ${address.address}, but opened no session.',
        address: address,
      );
    }
  }

  InternetAddress get address => _device!.$1;

  /// What the device says. Ends when either side closes the session.
  Stream<PpppData> get data => _data.stream;

  /// Send [bytes] on [channel], after whatever was sent on it before.
  void send(int channel, List<int> bytes) =>
      _send(_session.send(channel: channel, bytes: bytes));

  void _send(List<List<int>> datagrams) {
    final to = switch (_device) {
      final device? => [device],
      null => [for (final address in _search) (address, _searchPort)],
    };
    for (final datagram in datagrams) {
      for (final (address, port) in to) {
        _socket.send(datagram, address, port);
      }
    }
  }

  void _read() {
    for (
      var datagram = _socket.receive();
      datagram != null;
      datagram = _socket.receive()
    ) {
      // Once it has answered, nobody else is listened to.
      if (_device case (final known, _) when known != datagram.address) {
        continue;
      }
      final received = _session.receive(datagram: datagram.data);
      final state = _session.state();
      if (state == PpppState.searching) continue;
      _device = (datagram.address, datagram.port);
      _send(received.reply);
      received.data.forEach(_data.add);
      if (state == PpppState.open && !_opened.isCompleted) _opened.complete();
      if (state == PpppState.closed) return close();
    }
  }

  void close() {
    if (_data.isClosed) return;
    _ticker.cancel();
    _send(_session.close());
    _socket.close();
    _session.dispose();
    unawaited(_data.close());
  }
}
