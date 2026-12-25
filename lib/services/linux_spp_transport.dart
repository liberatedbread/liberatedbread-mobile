// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:ffi';
import 'dart:io' show sleep;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'byte_link.dart';
import 'direct_att/att_channel.dart' show bdaddrBytes;
import '../src/rust/api/sdp_api.dart';

class SppTransportException implements Exception {
  final String stage;
  final int? errno;
  final String message;

  const SppTransportException(this.stage, this.message, {this.errno});

  @override
  String toString() =>
      'SppTransportException($stage): $message'
      '${errno == null ? '' : ' (errno $errno)'}';
}

/// Resolve SPP over SDP, then make one Brother status request over RFCOMM.
/// The blocking socket calls run on a worker isolate and have their own
/// deadlines; Dart sockets have no AF_BLUETOOTH support. Rust owns the SDP
/// wire format, on the calling isolate where the FRB library was initialized.
Future<Uint8List> linuxSppProbe(
  String address,
  List<int> payload,
  Duration timeout,
) async {
  final clock = Stopwatch()..start();
  int left() {
    final ms = timeout.inMilliseconds - clock.elapsedMilliseconds;
    if (ms <= 0) {
      throw const SppTransportException('timeout', 'SPP probe timed out');
    }
    return ms;
  }

  final request = await buildSppSdpRequest();
  final response = await Isolate.run(
    () => _sdpExchange(address, request, left()),
  );
  final channel = await rfcommChannelFromSdpResponse(response);
  if (channel == null) {
    throw const SppTransportException(
      'sdp',
      'the printer did not publish an SPP RFCOMM channel',
    );
  }
  return Isolate.run(() => _serialExchange(address, channel, payload, left()));
}

/// Resolve SPP over SDP, then write a whole print job over RFCOMM and read
/// the [frameLength]-byte status frames the printer pushes back, until one
/// carries a value in [stopValues] at [stopOffset] (the frame that ends the
/// job) or [timeout] runs out. [settle] is the pause between connecting and
/// the first write, which some printers need. Returns every frame read.
Future<List<Uint8List>> linuxSppJob(
  String address,
  List<int> payload, {
  required Duration timeout,
  Duration settle = Duration.zero,
  int frameLength = 32,
  required int stopOffset,
  required Set<int> stopValues,
}) async {
  final clock = Stopwatch()..start();
  int left() {
    final ms = timeout.inMilliseconds - clock.elapsedMilliseconds;
    if (ms <= 0) {
      throw const SppTransportException('timeout', 'SPP job timed out');
    }
    return ms;
  }

  final request = await buildSppSdpRequest();
  final response = await Isolate.run(
    () => _sdpExchange(address, request, left()),
  );
  final channel = await rfcommChannelFromSdpResponse(response);
  if (channel == null) {
    throw const SppTransportException(
      'sdp',
      'the printer did not publish an SPP RFCOMM channel',
    );
  }
  final settleMs = settle.inMilliseconds;
  return Isolate.run(
    () => _jobExchange(
      address,
      channel,
      payload,
      settleMs,
      left(),
      frameLength,
      stopOffset,
      stopValues,
    ),
  );
}

/// The RFCOMM channel [address] publishes the service [uuid] on, or null when
/// it publishes no such service.
Future<int?> linuxRfcommChannel(
  String address,
  String uuid,
  Duration timeout,
) async {
  final request = await serviceSdpRequest(transactionId: 1, serviceUuid: uuid);
  final ms = timeout.inMilliseconds;
  final response = await Isolate.run(() => _sdpExchange(address, request, ms));
  return rfcommChannelFromSdpResponse(response);
}

/// Open an RFCOMM stream that stays open.
Future<LinuxRfcommLink> openLinuxRfcomm(
  String address,
  int channel, {
  required bool secure,
  required Duration timeout,
}) async {
  final ms = timeout.inMilliseconds;
  final fd = await Isolate.run(
    () => _openSocket(_SocketKind.rfcomm, address, channel, ms, secure: secure),
  );
  return LinuxRfcommLink._(fd);
}

/// An open RFCOMM socket.
///
/// Read by asking it, without waiting, several times a second: a blocking
/// read would need an isolate parked in it that nothing could then interrupt.
class LinuxRfcommLink implements ByteLink {
  static const _interval = Duration(milliseconds: 25);
  static const _writeTimeout = Duration(seconds: 15);

  final int _fd;
  late final StreamController<Uint8List> _input = StreamController(
    onListen: () => _timer = Timer.periodic(_interval, (_) => _drain()),
    onCancel: () => _timer?.cancel(),
  );
  Timer? _timer;
  Future<void> _writing = Future.value();
  bool _closed = false;

  LinuxRfcommLink._(this._fd);

  @override
  Stream<Uint8List> get input => _input.stream;

  void _drain() {
    if (_closed) return;
    try {
      while (true) {
        final bytes = _readNow(_fd);
        if (bytes == null) return;
        _input.add(bytes);
      }
    } on SppTransportException catch (e) {
      _timer?.cancel();
      _input.addError(e);
      unawaited(_input.close());
    }
  }

  @override
  Future<void> write(List<int> bytes) {
    if (_closed) {
      return Future.error(
        const SppTransportException('send', 'the link is closed'),
      );
    }
    final fd = _fd;
    final data = Uint8List.fromList(bytes);
    final ms = _writeTimeout.inMilliseconds;
    final write = _writing.then(
      (_) => Isolate.run(() {
        final clock = Stopwatch()..start();
        _writeAll(fd, data, () => ms - clock.elapsedMilliseconds);
      }),
    );
    _writing = write.catchError((Object _) {});
    return write;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    // The number is free for reuse the moment it is closed, so not while a
    // write still holds it.
    await _writing;
    _close(_fd);
    if (!_input.isClosed) unawaited(_input.close());
  }
}

/// What has arrived, or null for nothing yet.
Uint8List? _readNow(int fd) {
  final buffer = calloc<Uint8>(4096);
  try {
    final count = _libc.recv(fd, buffer, 4096, _msgDontwait);
    if (count > 0) return Uint8List.fromList(buffer.asTypedList(count));
    if (count == 0) {
      throw const SppTransportException(
        'recv',
        'the device closed the connection',
      );
    }
    final error = _libc.errno;
    if (error == _eagain || error == _eintr) return null;
    throw SppTransportException(
      'recv',
      'could not read from the device',
      errno: error,
    );
  } finally {
    calloc.free(buffer);
  }
}

List<Uint8List> _jobExchange(
  String address,
  int channel,
  List<int> payload,
  int settleMs,
  int timeoutMs,
  int frameLength,
  int stopOffset,
  Set<int> stopValues,
) {
  final clock = Stopwatch()..start();
  int left() {
    final ms = timeoutMs - clock.elapsedMilliseconds;
    if (ms <= 0) {
      throw const SppTransportException('timeout', 'SPP job timed out');
    }
    return ms;
  }

  var serial = -1;
  try {
    serial = _openSocket(_SocketKind.rfcomm, address, channel, left());
    if (settleMs > 0) sleep(Duration(milliseconds: settleMs));
    _writeAll(serial, payload, left);
    final frames = <Uint8List>[];
    final pending = BytesBuilder();
    while (true) {
      pending.add(_readSome(serial, left));
      while (pending.length >= frameLength) {
        final bytes = pending.takeBytes();
        final frame = Uint8List.fromList(bytes.sublist(0, frameLength));
        pending.add(bytes.sublist(frameLength));
        frames.add(frame);
        if (stopValues.contains(frame[stopOffset])) return frames;
      }
    }
  } finally {
    if (serial >= 0) _close(serial);
  }
}

Uint8List _sdpExchange(String address, List<int> payload, int timeoutMs) {
  final clock = Stopwatch()..start();
  int left() {
    final ms = timeoutMs - clock.elapsedMilliseconds;
    if (ms <= 0) {
      throw const SppTransportException('timeout', 'SPP probe timed out');
    }
    return ms;
  }

  var sdp = -1;
  try {
    sdp = _openSocket(_SocketKind.l2cap, address, 1, left());
    _writeAll(sdp, payload, left);
    return _readSome(sdp, left);
  } finally {
    if (sdp >= 0) _close(sdp);
  }
}

Uint8List _serialExchange(
  String address,
  int channel,
  List<int> payload,
  int timeoutMs,
) {
  final clock = Stopwatch()..start();
  int left() {
    final ms = timeoutMs - clock.elapsedMilliseconds;
    if (ms <= 0) {
      throw const SppTransportException('timeout', 'SPP probe timed out');
    }
    return ms;
  }

  var serial = -1;
  try {
    serial = _openSocket(_SocketKind.rfcomm, address, channel, left());
    _writeAll(serial, payload, left);
    final reply = BytesBuilder();
    while (reply.length < 32) {
      reply.add(_readSome(serial, left));
    }
    final status = reply.takeBytes().sublist(0, 32);
    if (status[0] != 0x80 || status[1] != 0x20 || status[2] != 0x42) {
      throw const SppTransportException(
        'status',
        'the SPP reply was not a Brother status frame',
      );
    }
    return Uint8List.fromList(status);
  } finally {
    if (serial >= 0) _close(serial);
  }
}

Future<Uint8List> buildSppSdpRequest({int transactionId = 1}) =>
    sppSdpRequest(transactionId: transactionId);

Future<int?> rfcommChannelFromSdpResponse(List<int> response) =>
    sppRfcommChannelFromSdpResponse(response: response);

enum _SocketKind { l2cap, rfcomm }

const _afBluetooth = 31;
const _sockStream = 1;
const _sockSeqpacket = 5;
const _btprotoL2cap = 0;
const _btprotoRfcomm = 3;
const _solBluetooth = 274;
const _btSecurity = 4;
const _btSecurityMedium = 2;
const _fGetfl = 3;
const _fSetfl = 4;
const _oNonblock = 0x800;
const _einprogress = 115;
const _eintr = 4;
const _eagain = 11;
const _etimedout = 110;
const _pollin = 1;
const _pollout = 4;
const _pollerr = 8;
const _pollhup = 0x10;
const _pollnval = 0x20;
const _msgDontwait = 0x40;
const _msgNosignal = 0x4000;

typedef _SocketC = Int32 Function(Int32, Int32, Int32);
typedef _SocketD = int Function(int, int, int);
typedef _SockaddrC = Int32 Function(Int32, Pointer<Uint8>, Uint32);
typedef _SockaddrD = int Function(int, Pointer<Uint8>, int);
typedef _IoC = IntPtr Function(Int32, Pointer<Uint8>, IntPtr, Int32);
typedef _IoD = int Function(int, Pointer<Uint8>, int, int);
typedef _SockoptC = Int32 Function(Int32, Int32, Int32, Pointer<Uint8>, Uint32);
typedef _SockoptD = int Function(int, int, int, Pointer<Uint8>, int);
typedef _FcntlC = Int32 Function(Int32, Int32, VarArgs<(Int32,)>);
typedef _FcntlD = int Function(int, int, int);
typedef _PollC = Int32 Function(Pointer<Uint8>, UintPtr, Int32);
typedef _PollD = int Function(Pointer<Uint8>, int, int);
typedef _FdC = Int32 Function(Int32);
typedef _FdD = int Function(int);
typedef _ErrnoC = Pointer<Int32> Function();
typedef _ErrnoD = Pointer<Int32> Function();

class _Libc {
  final DynamicLibrary _lib = DynamicLibrary.process();
  late final socket = _lib.lookupFunction<_SocketC, _SocketD>('socket');
  late final bind = _lib.lookupFunction<_SockaddrC, _SockaddrD>('bind');
  late final connect = _lib.lookupFunction<_SockaddrC, _SockaddrD>('connect');
  late final send = _lib.lookupFunction<_IoC, _IoD>('send');
  late final recv = _lib.lookupFunction<_IoC, _IoD>('recv');
  late final setsockopt = _lib.lookupFunction<_SockoptC, _SockoptD>(
    'setsockopt',
  );
  late final fcntl = _lib.lookupFunction<_FcntlC, _FcntlD>('fcntl');
  late final poll = _lib.lookupFunction<_PollC, _PollD>('poll');
  late final closeFd = _lib.lookupFunction<_FdC, _FdD>('close');
  late final _errnoLocation = _lib.lookupFunction<_ErrnoC, _ErrnoD>(
    '__errno_location',
  );

  int get errno => _errnoLocation().value;
}

final _libc = _Libc();

void _close(int fd) => _libc.closeFd(fd);

int _openSocket(
  _SocketKind kind,
  String address,
  int channel,
  int timeoutMs, {
  bool secure = false,
}) {
  final isSdp = kind == _SocketKind.l2cap;
  final fd = _libc.socket(
    _afBluetooth,
    isSdp ? _sockSeqpacket : _sockStream,
    isSdp ? _btprotoL2cap : _btprotoRfcomm,
  );
  if (fd < 0) {
    throw SppTransportException(
      'socket',
      'could not open Bluetooth socket',
      errno: _libc.errno,
    );
  }
  try {
    final size = isSdp ? 14 : 10;
    final addr = calloc<Uint8>(size);
    try {
      final local = addr.asTypedList(size);
      local[0] = _afBluetooth;
      if (_libc.bind(fd, addr, size) < 0) {
        throw SppTransportException(
          'bind',
          'could not bind Bluetooth socket',
          errno: _libc.errno,
        );
      }
      if (secure) {
        // struct bt_security { level, key_size }: an authenticated link,
        // which has the system pair first when it has not.
        local.fillRange(0, 2, 0);
        local[0] = _btSecurityMedium;
        final set = _libc.setsockopt(fd, _solBluetooth, _btSecurity, addr, 2);
        if (set < 0) {
          throw SppTransportException(
            'security',
            'could not ask for a secure link',
            errno: _libc.errno,
          );
        }
      }
      final flags = _libc.fcntl(fd, _fGetfl, 0);
      if (flags < 0 || _libc.fcntl(fd, _fSetfl, flags | _oNonblock) < 0) {
        throw SppTransportException(
          'fcntl',
          'could not make the socket non-blocking',
          errno: _libc.errno,
        );
      }
      local.fillRange(0, size, 0);
      local[0] = _afBluetooth;
      local.setAll(isSdp ? 4 : 2, bdaddrBytes(address));
      if (isSdp) {
        local[2] = channel & 0xff;
        local[3] = (channel >> 8) & 0xff;
      } else {
        local[8] = channel;
      }
      if (_libc.connect(fd, addr, size) < 0) {
        final error = _libc.errno;
        if (error != _einprogress) {
          throw SppTransportException(
            'connect',
            'could not connect to the device',
            errno: error,
          );
        }
        _wait(fd, _pollout, timeoutMs, 'connect');
      }
      _libc.fcntl(fd, _fSetfl, flags);
      return fd;
    } finally {
      calloc.free(addr);
    }
  } on Object {
    _close(fd);
    rethrow;
  }
}

/// What one poll(2) wake means for a wait on [events].
enum SppPollVerdict {
  /// What was waited for is there.
  ready,

  /// The link is gone (an error, a hangup, or a closed descriptor).
  dropped,

  /// Neither: wait again.
  notYet,
}

/// Read one poll(2) result. Data already received outlives the hangup that
/// follows it: a printer that sends its last status frame and closes sets
/// POLLIN and POLLHUP together, and that frame is the answer, so readable
/// data is ready before a hangup is looked at (the hangup is seen on the next
/// read, as recv returning 0). A writable socket with an error is not ready:
/// POLLOUT with POLLERR is how a failed non-blocking connect reports itself.
@visibleForTesting
SppPollVerdict sppPollVerdict(int events, int revents) {
  if (events & _pollin != 0 && revents & _pollin != 0) {
    return SppPollVerdict.ready;
  }
  if (revents & (_pollerr | _pollhup | _pollnval) != 0) {
    return SppPollVerdict.dropped;
  }
  if (revents & events != 0) return SppPollVerdict.ready;
  return SppPollVerdict.notYet;
}

/// Wait for [events] on [fd]. [stage] names what the wait is for
/// (`connect`, `send` or `recv`) in what it throws; a send or receive wait
/// is bounded by the job's remaining time, so running out is the job's
/// `timeout`.
void _wait(int fd, int events, int timeoutMs, String stage) {
  final pfd = calloc<Uint8>(8);
  final timeout = stage == 'connect'
      ? const SppTransportException(
          'connect',
          'Bluetooth connect timed out',
          errno: _etimedout,
        )
      : SppTransportException(
          'timeout',
          'Bluetooth $stage timed out',
          errno: _etimedout,
        );
  try {
    final view = ByteData.sublistView(pfd.asTypedList(8))
      ..setInt32(0, fd, Endian.host)
      ..setInt16(4, events, Endian.host);
    final clock = Stopwatch()..start();
    while (true) {
      final left = timeoutMs - clock.elapsedMilliseconds;
      if (left <= 0) throw timeout;
      view.setUint16(6, 0, Endian.host);
      final rc = _libc.poll(pfd, 1, left);
      if (rc < 0 && _libc.errno == _eintr) continue;
      if (rc < 0) {
        throw SppTransportException(
          stage,
          'Bluetooth wait failed',
          errno: _libc.errno,
        );
      }
      if (rc == 0) throw timeout;
      switch (sppPollVerdict(events, view.getUint16(6, Endian.host))) {
        case SppPollVerdict.ready:
          return;
        case SppPollVerdict.dropped:
          throw SppTransportException(
            stage,
            'the device dropped the connection',
          );
        case SppPollVerdict.notYet:
          continue;
      }
    }
  } finally {
    calloc.free(pfd);
  }
}

void _writeAll(int fd, List<int> bytes, int Function() left) {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final buffer = calloc<Uint8>(data.length);
  try {
    buffer.asTypedList(data.length).setAll(0, data);
    var offset = 0;
    while (offset < data.length) {
      _wait(fd, _pollout, left(), 'send');
      final sent = _libc.send(
        fd,
        buffer + offset,
        data.length - offset,
        _msgDontwait | _msgNosignal,
      );
      if (sent < 0) {
        final error = _libc.errno;
        if (error == _eagain || error == _eintr) continue;
        throw SppTransportException(
          'send',
          'could not write to the device',
          errno: error,
        );
      }
      offset += sent;
    }
  } finally {
    calloc.free(buffer);
  }
}

Uint8List _readSome(int fd, int Function() left) {
  final buffer = calloc<Uint8>(4096);
  try {
    _wait(fd, _pollin, left(), 'recv');
    final count = _libc.recv(fd, buffer, 4096, _msgDontwait);
    if (count < 0) {
      final error = _libc.errno;
      throw SppTransportException(
        'recv',
        'could not read from the device',
        errno: error,
      );
    }
    if (count == 0) {
      throw const SppTransportException(
        'recv',
        'the device closed the connection',
      );
    }
    return Uint8List.fromList(buffer.asTypedList(count));
  } finally {
    calloc.free(buffer);
  }
}
