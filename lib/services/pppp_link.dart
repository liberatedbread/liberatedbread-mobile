// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/error_text.dart';
import '../core/hex.dart';
import '../core/log.dart';
import '../src/rust/api/pppp_api.dart';
import 'datagram_bind.dart';

export '../src/rust/api/pppp_api.dart' show PpppData;

/// Enough of a P2P id to follow it in a log: `USPRAKM-…`. The rest is one
/// person's printer.
String p2pIdForLog(String id) {
  final dash = id.indexOf('-');
  return dash < 0 ? '<not a P2P id>' : '${id.substring(0, dash)}-…';
}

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

/// What a device's driver needs of an open session: eight ordered streams of
/// bytes each way.
abstract interface class PpppChannels {
  /// What the device says. Ends when either side closes the session.
  Stream<PpppData> get data;

  /// Where the device answered from.
  InternetAddress get address;

  /// False once either side has closed it.
  bool get isOpen;

  /// Send [bytes] on [channel], after whatever was sent on it before.
  void send(int channel, List<int> bytes);

  void close();
}

/// An open PPPP session with a device on this network: the peer-to-peer
/// transport of the eufyMake E1 and of many IP cameras.
///
/// Rust says what to send and what it means (`rust/src/protocol/pppp.rs`,
/// which also says how much of this has been proven). This has the socket and
/// the clock.
class PpppLink implements PpppChannels {
  /// How often to say again what may have been lost, and that this end is
  /// still here.
  static const _tick = Duration(milliseconds: 500);

  final RawDatagramSocket _socket;
  final PpppSession _session;
  final _data = StreamController<PpppData>.broadcast();
  final _found = Completer<void>();
  final _opened = Completer<void>();
  late final Timer _ticker;

  /// Whether to leave it at finding the device.
  final bool _onlyFind;

  /// Where to look for the device until it answers.
  final List<InternetAddress> _search;
  final int _searchPort;

  /// Where it answered from.
  (InternetAddress, int)? _device;

  /// What it is called in the log.
  final String _name;
  final _since = Stopwatch()..start();
  int _sent = 0;
  int _refused = 0;

  /// Who else answered the search.
  final _others = <String>{};

  void _log(String what) => Log.net.debug(
    'pppp $_name: $what, after ${formatElapsed(_since.elapsed)}',
  );

  PpppLink._(
    this._socket,
    this._session,
    this._search,
    this._searchPort,
    this._onlyFind,
    this._name,
  ) {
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

  static Future<PpppLink> _start(
    String deviceId, {
    required String? lastAddress,
    required DatagramBinder bind,
    required String? broadcast,
    required int? port,
    bool onlyFind = false,
  }) async {
    // First, since it fails when that is no device id.
    final session = PpppSession(deviceId: deviceId);
    final to = port ?? ppppPort();
    final search = [
      if (broadcast != null)
        InternetAddress(broadcast)
      else
        ...searchAddresses(lanBroadcastAddresses()),
      ?InternetAddress.tryParse(lastAddress ?? ''),
    ];
    final RawDatagramSocket socket;
    try {
      socket = await _bind(bind, port == null ? to : 0);
    } on Object {
      session.dispose();
      rethrow;
    }
    final name = p2pIdForLog(deviceId);
    Log.net.debug(
      'pppp $name: searching from :${socket.port}, at '
      '${search.map((a) => '${a.address}:$to').join(', ')}',
    );
    return PpppLink._(socket, session, search, to, onlyFind, name);
  }

  /// A socket on [port], which is where the maker's own software searches from,
  /// or else on any that is free. An E1 answers either.
  ///
  /// Not shared, so that nothing else on this machine gets the answers meant
  /// for this, nor this theirs.
  static Future<RawDatagramSocket> _bind(DatagramBinder bind, int port) async {
    try {
      return await bind(InternetAddress.anyIPv4, port, reuseAddress: false);
    } on SocketException catch (e) {
      if (port == 0) rethrow;
      Log.net.debug('pppp: :$port is taken, searching from elsewhere: $e');
      return bind(InternetAddress.anyIPv4, 0);
    }
  }

  /// Everywhere to search: the address that means the whole network, which only
  /// goes out on one of them, and each network's [own].
  @visibleForTesting
  static List<InternetAddress> searchAddresses(Iterable<String> own) => [
    for (final address in {'255.255.255.255', ...own}) InternetAddress(address),
  ];

  /// Where the device called [deviceId] is on this network, or null when it
  /// does not answer. No server is asked. [lastAddress] is tried too, for
  /// networks and phones that do not pass a broadcast on.
  ///
  /// This opens no session, to leave a device that is in use alone.
  static Future<InternetAddress?> find(
    String deviceId, {
    String? lastAddress,
    Duration within = const Duration(seconds: 4),
    DatagramBinder bind = bindDatagramSocket,
    String? broadcast,
    int? port,
  }) async {
    final link = await _start(
      deviceId,
      lastAddress: lastAddress,
      bind: bind,
      broadcast: broadcast,
      port: port,
      onlyFind: true,
    );
    try {
      await link._found.future.timeout(within);
      return link.address;
    } on TimeoutException {
      link._log('not found; ${link._tally}');
      return null;
    } finally {
      link.close();
    }
  }

  /// [find] the device called [deviceId] and open a session with it.
  static Future<PpppLink> open(
    String deviceId, {
    String? lastAddress,
    Duration within = const Duration(seconds: 4),
    DatagramBinder bind = bindDatagramSocket,
    String? broadcast,
    int? port,
  }) async {
    final link = await _start(
      deviceId,
      lastAddress: lastAddress,
      bind: bind,
      broadcast: broadcast,
      port: port,
    );
    try {
      await link._opened.future.timeout(within);
      return link;
    } on TimeoutException {
      final address = link._device?.$1;
      link
        .._log(
          '${address == null ? 'not found' : 'found, but no session'}; '
          '${link._tally}',
        )
        ..close();
      throw PpppException(
        address == null
            ? 'It did not answer on this network.'
            : 'It answered from ${address.address}, but opened no session.',
        address: address,
      );
    }
  }

  @override
  InternetAddress get address => _device!.$1;

  @override
  Stream<PpppData> get data => _data.stream;

  @override
  bool get isOpen => !_data.isClosed;

  @override
  void send(int channel, List<int> bytes) =>
      _send(_session.send(channel: channel, bytes: bytes));

  void _send(List<List<int>> datagrams) {
    final to = switch (_device) {
      final device? => [device],
      null => [for (final address in _search) (address, _searchPort)],
    };
    for (final datagram in datagrams) {
      for (final (address, port) in to) {
        _sent++;
        if (_socket.send(datagram, address, port) == 0) _refused++;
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
      if (state == PpppState.searching) {
        _heardOther(datagram);
        continue;
      }
      _device = (datagram.address, datagram.port);
      if (!_found.isCompleted) {
        _log('found at ${datagram.address.address}:${datagram.port}');
        _found.complete();
      }
      if (_onlyFind) return;
      _send(received.reply);
      received.data.forEach(_data.add);
      if (state == PpppState.open && !_opened.isCompleted) {
        _log('session open');
        _opened.complete();
      }
      if (state == PpppState.closed) {
        _log('it closed the session');
        return close();
      }
    }
  }

  /// Something that is not the device looked for. Said once for each sender:
  /// a printer that is there under another id shows up here.
  void _heardOther(Datagram datagram) {
    final bytes = datagram.data;
    // The search itself, which comes back from a broadcast.
    if (bytes.length >= 2 && bytes[0] == 0xF1 && bytes[1] == 0x30) return;
    if (!_others.add(datagram.address.address)) return;
    final type = bytesToHex(bytes.take(2));
    _log(
      'heard from ${datagram.address.address}:${datagram.port}, which is not '
      'it (${bytes.length} bytes, $type)',
    );
  }

  String get _tally =>
      '$_sent datagrams sent, $_refused refused by this device, '
      '${_others.length} others answered';

  @override
  void close() {
    if (_data.isClosed) return;
    _ticker.cancel();
    _send(_session.close());
    _socket.close();
    _session.dispose();
    unawaited(_data.close());
  }
}
