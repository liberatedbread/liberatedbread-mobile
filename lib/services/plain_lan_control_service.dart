// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../core/error_text.dart';
import '../core/local_network.dart';
import 'datagram_bind.dart';
import 'spec_codec.dart';

/// The transport half of a device that needs no framing: one JSON datagram
/// and the datagram that answers it (a WiZ bulb), one text line down a TCP
/// socket (a TiVo), one complete frame of bytes down it (Magic Home), or one
/// bracketed message addressed to a name the device gives first (a Haiku fan),
/// or one numbered property in a SLIP frame (an i6 fan).
///
/// What goes on the wire, and whether a spec's command may go out unwrapped
/// at all, is `rust/src/protocol/plain_lan.rs`'s decision; this owns the
/// socket and the waiting, and sends the rendered bytes exactly as given.
class PlainLanControlClient {
  /// `crate::protocol::plain_lan::UDP_JSON`.
  static const udpJsonTransport = 'plain_udp_json';

  /// `crate::protocol::plain_lan::TCP_TEXT`.
  static const tcpTextTransport = 'plain_tcp_text';

  /// `crate::protocol::plain_lan::TCP_HEX`.
  static const tcpHexTransport = 'plain_tcp_hex';

  /// `crate::protocol::plain_lan::TCP_TAGGED`.
  static const tcpTaggedTransport = 'plain_tcp_tagged';

  /// `crate::protocol::plain_lan::TCP_SLIP`.
  static const tcpSlipTransport = 'plain_tcp_slip';

  /// How long a device that answers in a burst has to be quiet for the burst
  /// to be over. Nothing marks its end.
  static const burstGap = Duration(milliseconds: 400);

  /// The most of a burst that is read. Every setting a fan has is a few KiB.
  static const maxBurst = 64 * 1024;

  /// How long a datagram's answer may take. These devices answer in tens of
  /// milliseconds on a quiet link; two seconds covers a bulb mid-fade.
  static const replyTimeout = Duration(seconds: 2);

  /// How many times the datagram goes out before the device is called
  /// silent. UDP is lossy, and the vendors' own apps resend.
  static const attempts = 3;

  /// One TCP exchange's ceiling, connect and write each.
  static const tcpTimeout = Duration(seconds: 5);

  /// How long the line's socket stays open after the write. A TiVo acts on
  /// the line when it has read it, and a close that races the read loses the
  /// key press; its clients pause 100-200 ms after each command.
  static const tcpLinger = Duration(milliseconds: 200);

  final SpecCodec _codec;
  final Future<RawDatagramSocket> Function() _bind;
  final Future<Socket> Function(String host, int port, {Duration? timeout})
  _connect;

  PlainLanControlClient(
    this._codec, {
    Future<RawDatagramSocket> Function()? bind,
    Future<Socket> Function(String host, int port, {Duration? timeout})?
    connect,
  }) : _bind = bind ?? (() => bindDatagramSocket(InternetAddress.anyIPv4, 0)),
       _connect = connect ?? Socket.connect;

  /// Send [request] to [host] and return the reply's flattened fields: the
  /// device's answer for a datagram or a byte-frame state request, empty for
  /// a line or a frame that has none to wait for.
  ///
  /// Throws [PlainLanControlException] for a device that cannot be reached,
  /// that never answers a datagram, or that answers with a refusal.
  Future<Map<String, String>> send(
    String host,
    PlainLanRequestDto request,
  ) async {
    switch (request.transport) {
      case udpJsonTransport:
        return _sendDatagram(host, request);
      case tcpTextTransport:
        await _overTcp(host, request, _linger);
        return const <String, String>{};
      case tcpHexTransport:
        return _overTcp(
          host,
          request,
          request.replyLength == 0
              ? _linger
              : (socket) => _readFrame(host, socket, request),
        );
      case tcpTaggedTransport:
        return _overTcp(
          host,
          request,
          (socket) => _addressAndSend(host, socket, request),
          first: request.ask?.payload,
        );
      case tcpSlipTransport:
        return _overTcp(
          host,
          request,
          (socket) => _readBurst(
            StreamIterator(socket.timeout(tcpTimeout)),
            (burst) async {
              final reply = await _codec.plainLanDecodeSlipReply(
                payload: burst,
                names: request.names,
              );
              if (request.replyLength != 0 && !reply.isReply) {
                throw PlainLanControlException(
                  'The device at $host answered with something this app cannot '
                  'read.',
                );
              }
              return reply;
            },
            expected: request.replyLength != 0,
          ),
        );
      default:
        throw PlainLanControlException(
          'This app does not know how to send "${request.transport}".',
        );
    }
  }

  Future<Map<String, String>> _sendDatagram(
    String host,
    PlainLanRequestDto request,
  ) async {
    final address = InternetAddress.tryParse(host);
    if (address == null) {
      throw PlainLanControlException(
        '"$host" is not an address this app can send to.',
      );
    }
    final RawDatagramSocket socket;
    try {
      socket = await _bind();
    } on SocketException catch (e) {
      throw PlainLanControlException(
        'Could not open a socket to talk to the device (${e.message}).',
      );
    }
    final answer = Completer<PlainLanReplyDto>();
    // dart:io never throws a refused send: it returns 0 and delivers the
    // SocketException on this stream a turn later, which also closes the
    // socket. Listening is the only way a refusal is seen.
    final subscription = socket.listen(
      (event) async {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        // Only the device asked. Anything else on the link that happens to
        // hit this port is not its answer.
        if (datagram == null || datagram.address != address) return;
        final reply = await _codec.plainLanDecodeReply(payload: datagram.data);
        if (reply.isReply && !answer.isCompleted) answer.complete(reply);
      },
      onError: (Object e) {
        if (!answer.isCompleted) answer.completeError(e);
      },
      onDone: () {
        if (!answer.isCompleted) {
          answer.completeError(const SocketException('socket closed'));
        }
      },
    );
    final payload = Uint8List.fromList(request.payload);
    try {
      PlainLanReplyDto? reply;
      for (var attempt = 0; attempt < attempts && reply == null; attempt++) {
        socket.send(payload, address, request.port);
        try {
          reply = await answer.future.timeout(replyTimeout);
        } on TimeoutException {
          // Resend: the datagram or its answer may simply have been lost.
        }
      }
      if (reply == null) {
        throw PlainLanControlException(
          'The device at $host did not answer. Check it is powered on and on '
          'this Wi-Fi network.',
        );
      }
      final refusal = reply.errorMessage;
      if (refusal != null) {
        throw PlainLanControlException('The device refused that: $refusal.');
      }
      return reply.fields;
    } on SocketException catch (e) {
      throw _socketError(e, host);
    } finally {
      await subscription.cancel();
      socket.close();
    }
  }

  /// Write [request] down a fresh socket, or [first] where something has to be
  /// said before it, then let [after] decide how long the socket is needed and
  /// what came back on it.
  Future<Map<String, String>> _overTcp(
    String host,
    PlainLanRequestDto request,
    Future<Map<String, String>> Function(Socket socket) after, {
    Uint8List? first,
  }) async {
    try {
      final socket = await _connect(host, request.port, timeout: tcpTimeout);
      try {
        socket.add(first ?? request.payload);
        await socket.flush().timeout(tcpTimeout);
        return await after(socket);
      } finally {
        socket.destroy();
      }
    } on SocketException catch (e) {
      throw _socketError(e, host, port: request.port);
    } on TimeoutException {
      throw PlainLanControlException(
        'The device at $host:${request.port} did not answer within '
        '${tcpTimeout.inSeconds} seconds.',
      );
    }
  }

  static Future<Map<String, String>> _linger(Socket socket) async {
    await Future<void>.delayed(tcpLinger);
    return const <String, String>{};
  }

  /// Collect one status frame and have the codec read it. TCP may deliver it
  /// in pieces, so the declared length is what ends the wait.
  Future<Map<String, String>> _readFrame(
    String host,
    Socket socket,
    PlainLanRequestDto request,
  ) async {
    final received = BytesBuilder(copy: false);
    await for (final chunk in socket.timeout(tcpTimeout)) {
      received.add(chunk);
      if (received.length >= request.replyLength) break;
    }
    final reply = await _codec.plainLanDecodeBinaryReply(
      request: request.payload,
      payload: received.takeBytes(),
    );
    if (!reply.isReply) {
      throw PlainLanControlException(
        'The device at $host answered with a status this app cannot read.',
      );
    }
    return reply.fields;
  }

  /// Finish a bracketed exchange: read the answer to the question already
  /// sent, address the message with it, send that, and collect the settings
  /// that come back.
  Future<Map<String, String>> _addressAndSend(
    String host,
    Socket socket,
    PlainLanRequestDto request,
  ) async {
    final incoming = StreamIterator(socket.timeout(tcpTimeout));
    final received = BytesBuilder();
    final ask = request.ask;
    if (ask != null) {
      Uint8List? message;
      while (message == null) {
        if (!await incoming.moveNext()) {
          throw PlainLanControlException(
            'The device at $host closed the connection without saying what it '
            'is called.',
          );
        }
        received.add(incoming.current);
        if (received.length > maxBurst) {
          throw PlainLanControlException(
            'The device at $host did not say what it is called.',
          );
        }
        message = await _codec.plainLanAddress(
          payload: request.payload,
          ask: ask,
          answer: received.toBytes(),
        );
      }
      socket.add(message);
      await socket.flush().timeout(tcpTimeout);
    }
    return _readBurst(
      incoming,
      (burst) => _codec.plainLanDecodeTaggedReply(payload: burst),
      expected: request.replyLength != 0,
    );
  }

  /// Collect what a device sends until it stops talking, and have [decode]
  /// read it.
  Future<Map<String, String>> _readBurst(
    StreamIterator<Uint8List> incoming,
    Future<PlainLanReplyDto> Function(Uint8List burst) decode, {
    required bool expected,
  }) async {
    final received = BytesBuilder();
    // A setting that was changed is confirmed, or refused, in the same burst;
    // the wait is only longer where an answer is what was asked for.
    var patience = expected ? tcpTimeout : burstGap;
    while (received.length < maxBurst &&
        await incoming.moveNext().timeout(patience, onTimeout: () => false)) {
      received.add(incoming.current);
      patience = burstGap;
    }
    if (expected && received.isEmpty) {
      throw TimeoutException('no answer');
    }
    final reply = await decode(received.takeBytes());
    final refusal = reply.errorMessage;
    if (refusal != null && reply.fields.isEmpty) {
      throw PlainLanControlException('The device refused that: $refusal.');
    }
    return reply.fields;
  }

  static PlainLanControlException _socketError(
    SocketException error,
    String host, {
    int? port,
  }) {
    if (localNetworkDeniedText(error, host: host) != null) {
      return const PlainLanLocalNetworkDeniedException();
    }
    final where = port == null ? host : '$host:$port';
    final detail = error.osError?.message ?? error.message;
    return PlainLanControlException(
      'Could not reach the device at $where ($detail).',
    );
  }
}

/// Control of an unframed LAN device failed, in words meant for the person
/// holding the phone.
class PlainLanControlException implements UserFacingException {
  @override
  final String message;
  const PlainLanControlException(this.message);
  @override
  String toString() => 'PlainLanControlException: $message';
}

/// The request may not have left the phone: see [LocalNetworkDenial].
class PlainLanLocalNetworkDeniedException extends PlainLanControlException
    implements LocalNetworkDenial {
  const PlainLanLocalNetworkDeniedException()
    : super(localNetworkDeniedMessage);
}
