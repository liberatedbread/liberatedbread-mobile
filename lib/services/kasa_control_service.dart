// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/error_text.dart';
import '../core/local_network.dart';
import 'json_fields.dart';
import 'spec_codec.dart';

/// One request/reply exchange with a Kasa device over a raw TCP socket.
///
/// Abstracted so tests can answer from canned bytes instead of a socket, the
/// way [SoapControlClient] takes an `http.Client`. The default opens a
/// [Socket], writes the framed request, and reads until the length-prefixed
/// reply has fully arrived.
typedef KasaExchange =
    Future<Uint8List> Function(
      String host,
      int port,
      List<int> request,
      Duration timeout,
    );

/// The transport half of Kasa control: send a rendered JSON command to the
/// device over TCP port 9999, obfuscated by the XOR-autokey cipher.
///
/// The third transport's sibling of [SoapControlClient]/[HttpControlClient].
/// The cipher and the 4-byte length framing live in the Rust codec (one tested
/// place, not re-implemented here), so this client only opens the socket,
/// writes the bytes the codec framed, and hands the reply back to the codec to
/// decode. Reply *parsing* is the caller's job via [kasaSysinfoFields] and
/// [kasaRefusal], the same way the SOAP client returns name→value pairs and
/// leaves meaning to the entity decoder.
class KasaControlClient {
  final SpecCodec _codec;
  final KasaExchange _exchange;

  /// One exchange's ceiling. Kasa devices answer on a LAN in milliseconds; a
  /// few seconds is generous while still failing a moved or asleep plug
  /// promptly rather than hanging the control screen.
  static const timeout = Duration(seconds: 5);

  /// Largest reply this client will buffer, framing included.
  ///
  /// The same rule as [SoapControlClient.maxResponseBytes] and for the same
  /// reason, only sharper here: the 4-byte prefix is the DEVICE's claim about
  /// how much is coming, so an unchecked `needed` is an allocation a host on
  /// the LAN names outright — four bytes of `FF FF FF FF` asked for a 4 GiB
  /// read. A `get_sysinfo` answer is two or three KB; a quarter of a megabyte
  /// is already not a Kasa device.
  static const maxReplyBytes = 256 * 1024;

  KasaControlClient(this._codec, {KasaExchange? exchange})
    : _exchange = exchange ?? _socketExchange;

  /// Send one rendered command and return the device's decoded JSON reply.
  ///
  /// Transport failures (unreachable host, timeout, truncated frame) throw
  /// [KasaControlException]. The reply's own `err_code` is left to the caller,
  /// because what it means depends on what was asked: a command it refuses
  /// failed ([kasaRefusal]), while a reading it refuses is one this model does
  /// not have — a plug with no energy meter answers `get_emeter` that way.
  Future<String> send(String host, int port, KasaRequestDto request) async {
    final framed = await _codec.kasaEncodeFrame(json: request.json);
    final Uint8List reply;
    try {
      reply = await _exchange(host, port, framed, timeout);
    } on SocketException catch (e) {
      if (localNetworkDeniedText(e, host: host) != null) {
        throw const KasaLocalNetworkDeniedException();
      }
      final detail = connectionFailureDetail(e);
      if (isConnectionDropped(e)) {
        throw KasaControlException('$host:$port hung up — $detail');
      }
      throw KasaUnreachableException('could not reach $host:$port — $detail');
    } on TimeoutException {
      throw KasaUnreachableException(
        '$host:$port did not answer within ${timeout.inSeconds}s',
      );
    }
    try {
      return await _codec.kasaDecodeFrame(frame: reply);
    } catch (e) {
      // A malformed/short frame surfaces from the codec; name it as a device
      // reply problem rather than leaking the FFI error shape.
      throw KasaControlException('$host:$port sent an unreadable reply — $e');
    }
  }
}

/// The default socket exchange: connect, write the framed request, and read
/// until the 4-byte big-endian length prefix's worth of reply has arrived.
Future<Uint8List> _socketExchange(
  String host,
  int port,
  List<int> request,
  Duration timeout,
) async {
  final socket = await Socket.connect(host, port, timeout: timeout);
  try {
    socket.add(request);
    await socket.flush();
    return await readKasaReply(socket.timeout(timeout), host, port);
  } finally {
    socket.destroy();
  }
}

/// Read one length-prefixed Kasa reply off [chunks], refusing past
/// [KasaControlClient.maxReplyBytes].
///
/// Split out from the socket so the cap can be tested without a listener:
/// the thing worth pinning is what happens when the 4-byte prefix announces
/// more than this app will ever hold, and standing up a TCP server to say
/// four bytes would test dart:io.
@visibleForTesting
Future<Uint8List> readKasaReply(
  Stream<List<int>> chunks,
  String host,
  int port,
) async {
  final buffer = BytesBuilder(copy: false);
  int? needed;
  await for (final chunk in chunks) {
    buffer.add(chunk);
    if (needed == null && buffer.length >= 4) {
      final head = buffer.toBytes();
      final payload =
          (head[0] << 24) | (head[1] << 16) | (head[2] << 8) | head[3];
      // The device's own claim, checked BEFORE it becomes a read target.
      if (payload > KasaControlClient.maxReplyBytes) {
        throw KasaControlException(
          '$host:$port announced a $payload-byte reply; refusing to buffer '
          'more than ${KasaControlClient.maxReplyBytes} bytes',
        );
      }
      needed = 4 + payload;
    }
    // And what actually arrived, in case it overruns the frame it announced.
    if (buffer.length > 4 + KasaControlClient.maxReplyBytes) {
      throw KasaControlException(
        '$host:$port sent more than ${KasaControlClient.maxReplyBytes} '
        'bytes; refusing to buffer further',
      );
    }
    if (needed != null && buffer.length >= needed) break;
  }
  return buffer.toBytes();
}

/// Flatten a Kasa `get_sysinfo` reply into the name→value pairs the generic
/// entity decoder reads — the JSON counterpart of the SOAP client's XML parse.
///
/// The reply is nested (`{"system":{"get_sysinfo":{...}}}`); this lifts the
/// sysinfo object and stringifies its scalar members (so `relay_state` becomes
/// `"1"`). Nested objects flatten to dotted keys (`light_state.on_off`, the
/// path a bulb's entity `state_mapping` names) and an array lands under its
/// own key as JSON — so a variant `state_probe` can see that `children` or
/// `light_state` is PRESENT, which is how the spec tells a strip, a bulb and
/// a plug apart from this one reply. A reply that is not a sysinfo answer (an
/// on/off ack, say) yields an empty map, which reads as "no state here" — the
/// screen re-polls for state separately.
Map<String, String> kasaSysinfoFields(String replyJson) {
  final Object? decoded;
  try {
    decoded = jsonDecode(replyJson);
  } on FormatException {
    return const {};
  }
  if (decoded is! Map) return const {};
  final system = decoded['system'];
  final sysinfo = system is Map ? system['get_sysinfo'] : null;
  if (sysinfo is! Map) return const {};

  final out = <String, String>{};
  // Depth-capped like the HTTP flattener next to it (R-043): the document is
  // device-supplied, and recursion a device sizes is a stack overflow that
  // takes the whole poll down.
  void flatten(Map<dynamic, dynamic> node, String prefix, int depth) {
    if (depth > 32) return;
    node.forEach((key, value) {
      final path = '$prefix$key';
      if (value is String || value is num || value is bool) {
        out[path] = value.toString();
      } else if (value is Map) {
        flatten(value, '$path.', depth + 1);
      } else if (value is List) {
        out[path] = jsonEncode(value);
      }
    });
  }

  flatten(sysinfo, '', 0);
  return out;
}

/// Flatten whatever a Kasa state poll answered — the dispatch wrapper every
/// state command goes through.
///
/// A `get_sysinfo` reply lifts as [kasaSysinfoFields] describes — top-level
/// scalars stay bare keys, because the outlet switch's `state_mapping` names
/// `relay_state` that way, while nested objects flatten to dotted paths and
/// arrays land whole under their key. Anything else — the HS110's
/// `get_emeter` reply — flattens recursively from the reply root via
/// [jsonStateFields], so the emeter sensors' dotted `state_mapping` paths
/// (`emeter.get_realtime.voltage`) name their values. Milli-unit hardware
/// (HS110 hw v1's `voltage_mv`/`current_ma`/`power_mw`/`total_wh`) is NOT
/// normalized here: no spec path names those keys, so such a unit reads as
/// unknown rather than as mislabeled volts.
Map<String, String> kasaStateFields(String replyJson) {
  final sysinfo = kasaSysinfoFields(replyJson);
  return sysinfo.isNotEmpty ? sysinfo : jsonStateFields(replyJson);
}

/// Why a Kasa reply says its command was not carried out, or null when it does
/// not say so.
///
/// The reply mirrors the request, and a non-zero `err_code` refuses at either
/// level of it: a whole module this model does not have (a bulb's command sent
/// to a plug: `{"err_code":-1,"err_msg":"module not support"}` where the
/// module's answers would be), or one command in it
/// (`{"system":{"set_relay_state":{"err_code":-3}}}`). Zero is success, and so
/// is no code at all — firmware leaves it out of some answers — so only a
/// stated refusal counts as one.
String? kasaRefusal(String replyJson) {
  final Object? decoded;
  try {
    decoded = jsonDecode(replyJson);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  for (final module in decoded.values.whereType<Map<dynamic, dynamic>>()) {
    for (final answer in [
      module,
      ...module.values.whereType<Map<dynamic, dynamic>>(),
    ]) {
      final code = answer['err_code'];
      if (code is! num || code == 0) continue;
      final said = answer['err_msg'];
      return said is String && said.isNotEmpty
          ? '$said, error $code'
          : 'error $code';
    }
  }
  return null;
}

/// The Kasa transport failed: unreachable host, timeout, or an unreadable
/// reply.
class KasaControlException implements Exception {
  final String message;
  const KasaControlException(this.message);
  @override
  String toString() => 'KasaControlException: $message';
}

/// The command never left the phone: iOS's Local Network gate is closed.
/// Written for the user ([LocalNetworkDenial]), unlike its parent, so the
/// screen shows it as is and can offer Settings.
class KasaLocalNetworkDeniedException extends KasaControlException
    implements LocalNetworkDenial {
  const KasaLocalNetworkDeniedException() : super(localNetworkDeniedMessage);
}

/// Nothing answered at the plug's address. What a person is told is in
/// [message]; [detail] is what the socket said, for the log.
class KasaUnreachableException extends KasaControlException
    implements DeviceUnreachable {
  final String detail;
  const KasaUnreachableException(this.detail) : super(deviceUnreachableMessage);
  @override
  String toString() => 'KasaUnreachableException: $detail';
}

/// The device answered a command, and the answer was no ([kasaRefusal]).
class KasaRefusedException extends KasaControlException
    implements UserFacingException {
  const KasaRefusedException(String why)
    : super('The device refused that command ($why).');
}
