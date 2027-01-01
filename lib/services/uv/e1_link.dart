// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Ways to reach a eufyMake E1.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;
import 'dart:math';

import '../../core/ha_url.dart' show isPrivateIpv4;
import '../../core/log.dart';
import '../../models/uv_printer.dart' show UvRoute;
import '../../src/rust/api/eufy_api.dart';
import '../eufy_cloud_service.dart';
import '../eufy_credential_store.dart';
import '../mqtt_session.dart';
import '../pppp_link.dart';
import '../spec_codec.dart';
import '../tls_trust.dart';
import 'uv_printer_controller.dart' show UvPrinterException;

/// One message to or from the printer: a `commandType`, and what goes with it.
typedef E1Message = Map<String, Object?>;

/// [message] for the log. Numbers are given, being states and temperatures.
/// Of anything else there is only its size: it could be the name of a file, an
/// address or a key. So could a number too long to be a reading.
String describeE1Message(E1Message message) => [
  for (final MapEntry(:key, :value) in message.entries)
    '$key=${switch (value) {
      null || bool() => value,
      num() when '$value'.length <= 9 => value,
      num() => '<long number>',
      String() => '<${value.length} characters>',
      List() => '<${value.length} in a list>',
      Map() => '{${value.keys.join(',')}}',
      _ => '<${value.runtimeType}>',
    }}',
].join(' ');

/// Asks the printer to say everything about how it is.
const e1StatusQuery = 1027;

/// An open line to one E1.
///
/// The printer speaks the same JSON whichever way it is reached, so this is
/// all the driver knows of a transport. There are two. [E1LocalLink] stays on
/// the printer's own network and is tried first; [E1CloudLink] goes by its
/// maker's broker, for when the printer is somewhere else. [openE1Link] is
/// what picks.
abstract class E1Link {
  /// Which way this goes, to tell whoever is using it.
  UvRoute get route;

  /// False once it is lost, for whatever reason.
  bool get isOpen;
  Future<void> send(E1Message message);
  Future<void> close();
}

/// Opens an [E1Link] that gives all the printer says to [hear].
typedef E1Connect = Future<E1Link> Function(void Function(E1Message) hear);

/// How to look for a device by its P2P id: [PpppLink.find].
typedef PpppFind =
    Future<InternetAddress?> Function(String deviceId, {String? lastAddress});

/// Whether the printer [stationSn] is on this network, from what [store] has of
/// it and nothing else: no cloud is asked.
///
/// Where it is found is remembered. The next time may be on a network that
/// does not pass a broadcast on, and after the router gave it a new address.
Future<bool> isE1Nearby(
  String stationSn, {
  required EufyCredentialStore store,
  required PpppFind find,
}) async {
  try {
    final printer = await store.credentials(stationSn);
    final id = printer?.p2pDid;
    if (id == null) {
      Log.net.debug('e1: no P2P id is saved, so it cannot be looked for');
      return false;
    }
    final last = printer?.address;
    final at = await find(
      id,
      // What the cloud calls its address could be one outside this network.
      lastAddress: last != null && isPrivateIpv4(last) ? last : null,
    );
    if (at == null) return false;
    if (at.address != last) await store.foundAt(stationSn, at.address);
    return true;
  } on Object catch (e) {
    Log.net.debug('e1: could not be looked for: $e');
    return false;
  }
}

/// Opens a P2P session with the device called [deviceId]: [PpppLink.open].
typedef PpppOpen =
    Future<PpppChannels> Function(String deviceId, {String? lastAddress});

/// The messages in what an E1 sent by way of [from]: one, or several in a
/// list. What each is goes in the log, less anything of its owner's.
List<E1Message> _messagesIn(String json, {required String from}) {
  final said = jsonDecode(json);
  final all = said is List ? said : [said];
  final messages = [
    for (final each in all)
      if (each is E1Message && each['commandType'] is int) each,
  ];
  if (Log.hub.isEnabled(LogLevel.debug)) {
    for (final each in messages) {
      Log.hub.debug('e1: $from: ${describeE1Message(each)}');
    }
    if (messages.length < all.length) {
      Log.hub.debug(
        'e1: $from: ${all.length - messages.length} of ${all.length} '
        'without a commandType',
      );
    }
  }
  return messages;
}

/// The local way if there is one, and the maker's cloud if not.
///
/// Going by the cloud is never silent: why the local way failed is logged, and
/// the link says which it is ([E1Link.route]) for the screen to show. When
/// both fail, it is the cloud's reason that is given, with the local one in
/// the log.
Future<E1Link> openE1Link({
  required Future<E1Link> Function()? local,
  required Future<E1Link> Function() cloud,
}) async {
  if (local == null) {
    Log.hub.info(
      'e1: no local way to this printer was stored, going by the cloud',
    );
  } else {
    try {
      final link = await local();
      Log.hub.info('e1: reached on this network');
      return link;
    } on Object catch (e) {
      Log.hub.info('e1: not reached on this network ($e), going by the cloud');
    }
  }
  try {
    final link = await cloud();
    Log.hub.info("e1: reached through eufyMake's cloud");
    return link;
  } on Object catch (e) {
    Log.hub.warning("e1: not reached through eufyMake's cloud either: $e");
    rethrow;
  }
}

/// An E1 on its own network, with no server in between: the frames of
/// [E1CloudLink] under the same key, over a P2P session.
///
/// Tried on one E1 (V8260): it answers the status query and says how it is
/// unasked. The printer ends a session fifteen seconds after it opens, which
/// the handshake its maker's software sends probably prevents; what that takes
/// is not known, so a new session is opened as often as one is needed.
class E1LocalLink implements E1Link {
  /// Where commands go, and where the printer speaks.
  static const _commands = 0;
  static const _said = 2;

  /// How old a session may be and still be sent on: young enough that the
  /// answer comes back before the printer ends it.
  static const _young = Duration(seconds: 8);

  final void Function(E1Message) _hear;
  final Future<PpppChannels> Function() _openSession;
  final String _key;
  final DateTime Function() _now;

  PpppChannels? _session;

  /// The session being opened, for everything sent meanwhile to share.
  Future<PpppChannels>? _renewing;
  StreamSubscription<PpppData>? _listening;
  DateTime _since = DateTime.fromMillisecondsSinceEpoch(0);
  int _sign = 0;
  bool _closed = false;

  E1LocalLink._(this._hear, this._openSession, this._key, this._now);

  static Future<E1LocalLink> open(
    void Function(E1Message) hear, {
    required EufyDevice printer,
    PpppOpen open = PpppLink.open,
    DateTime Function() now = DateTime.now,
    // Told where it answered from, when that is not where it was last.
    void Function(String address)? foundAt,
  }) async {
    final key = printer.secretKey;
    final id = printer.p2pDid;
    if (key == null || id == null) {
      throw const UvPrinterException(
        'eufyMake did not send what it takes to reach this printer on your '
        'own network. Sign in to eufyMake again to get it.',
      );
    }
    final last = printer.address;
    final link = E1LocalLink._(
      hear,
      () => open(
        id,
        // What the cloud calls its address could be one outside this network.
        lastAddress: last != null && isPrivateIpv4(last) ? last : null,
      ),
      key,
      now,
    );
    final at = (await link._renew()).address.address;
    if (at != last) foundAt?.call(at);
    return link;
  }

  /// Let go of the session there is, and open another.
  Future<PpppChannels> _renew() async {
    _drop();
    PpppChannels session;
    try {
      try {
        session = await _openSession();
      } on PpppException catch (e) {
        // It has been seen to turn down one opened the moment another ended.
        if (e.address == null) rethrow;
        Log.hub.debug('e1: found but no local session ($e), trying once more');
        session = await _openSession();
      }
    } on Object {
      // Not on this network any more: whoever has the link goes another way.
      _closed = true;
      rethrow;
    }
    if (_closed) {
      session.close();
      throw const UvPrinterException('The printer was let go of.');
    }
    final reader = EufyLocalReader(secretKey: _key);
    final answers = EufyLocalReader(secretKey: _key);
    _session = session;
    _since = _now();
    _listening = session.data.listen(
      (data) => _read(session, data, data.channel == _said ? reader : answers),
      onDone: () {
        if (_session != session) return;
        Log.hub.debug(
          'e1: local session ended after '
          '${_now().difference(_since).inSeconds}s',
        );
      },
    );
    return session;
  }

  void _read(PpppChannels session, PpppData data, EufyLocalReader reader) {
    if (data.channel != _said && data.channel != _commands) return;
    final List<EufyLocalUnit> units;
    try {
      units = reader.push(bytes: data.bytes);
    } on Object catch (e) {
      // Nothing after this on the channel can be read.
      Log.hub.warning('e1: local session is not speaking as an E1 does: $e');
      if (_session == session) _drop();
      return;
    }
    for (final unit in units) {
      if (unit.answers case final sign?) {
        Log.hub.debug('e1: local frame $sign was taken');
      } else if (unit.json case final json?) {
        try {
          _messagesIn(json, from: 'local').forEach(_hear);
        } on FormatException {
          // Which would quote what it could not read.
          Log.hub.debug('e1: a local message that is not JSON');
        }
      } else {
        Log.hub.debug('e1: a local message not read: ${unit.unread}');
      }
    }
  }

  void _drop() {
    unawaited(_listening?.cancel());
    _listening = null;
    _session?.close();
    _session = null;
  }

  @override
  UvRoute get route => UvRoute.local;

  @override
  bool get isOpen => !_closed;

  @override
  Future<void> send(E1Message message) async {
    if (_closed) throw const UvPrinterException('The printer was let go of.');
    var session = _session;
    if (session == null ||
        !session.isOpen ||
        _now().difference(_since) > _young) {
      session = await (_renewing ??= _renew().whenComplete(
        () => _renewing = null,
      ));
    }
    if (_closed) throw const UvPrinterException('The printer was let go of.');
    final sign = _sign = (_sign + 1) & 0xFF;
    Log.hub.debug(
      'e1: sending locally as $sign: ${describeE1Message(message)}',
    );
    session.send(
      _commands,
      sealEufyLocalFrame(
        secretKey: _key,
        json: jsonEncode(message),
        sign: sign,
        at: _now().millisecondsSinceEpoch ~/ 1000,
      ),
    );
  }

  @override
  Future<void> close() async {
    _closed = true;
    _drop();
  }
}

/// An E1 by way of its maker's MQTT broker, from `cloud_mqtt` in the spec.
class E1CloudLink implements E1Link {
  static const _port = 8789;

  final MqttSession _session;
  final String _stationSn;
  final String _key;

  E1CloudLink._(this._session, this._stationSn, this._key);

  /// What the broker's certificate is pinned under. The maker's own app checks
  /// it against a CA that this one does not have, so the first one seen after a
  /// sign-in is the one that counts.
  static String pinOf(EufyAccount account) => 'eufymake:${account.broker}';

  /// The socket to the broker of [account].
  static MqttConnect pinned(TlsTrust trust, EufyAccount account) =>
      pinnedTlsConnect(
        trust,
        identity: pinOf(account),
        policy: TlsPolicy.vendorCa,
      );

  static Future<E1CloudLink> open(
    void Function(E1Message) hear, {
    required SpecCodec codec,
    required MqttConnect connect,
    required EufyAccount account,
    required EufyDevice printer,
  }) async {
    final key = printer.secretKey;
    if (key == null) {
      throw const UvPrinterException(
        "eufyMake sent no key for this printer's messages, so it cannot be "
        'reached through its cloud. Sign in to eufyMake again to get it.',
      );
    }
    Log.hub.debug('e1: opening ${account.broker}:$_port');
    final watch = Stopwatch()..start();
    final session = MqttSession(codec: codec, connect: connect, label: 'e1');
    final link = E1CloudLink._(session, printer.stationSn, key);
    session.messages.listen(
      (message) => link._open(message).forEach(hear),
      // Whoever has the link sees that it is not open any more.
      onError: (Object e) => Log.hub.warning('e1: the broker', error: e),
    );
    try {
      final user = account.userId;
      await session.connect(
        account.broker,
        _port,
        clientId: _clientId(user),
        username: 'eufy_$user',
        password: account.email,
      );
      for (final topic in [
        for (final kind in [
          'notice',
          'command/reply',
          'query/reply',
          'change_notice',
        ])
          '/phone/maker/${printer.stationSn}/$kind',
        '/phone/user/$user/change_notice',
      ]) {
        await session.subscribe(topic);
      }
    } on Object catch (e) {
      await session.dispose();
      final said = redactAll('$e', [
        account.email,
        account.userId,
        printer.stationSn,
        key,
      ]);
      Log.hub.warning(
        'e1: no line to ${account.broker}:$_port, after '
        '${formatElapsed(watch.elapsed)}: $said',
      );
      if (e is MqttConnectionException && e.certificateChanged) {
        throw const UvPrinterException(
          "eufyMake's server shows another certificate than before. It may "
          'have a new one, or something else may be answering in its place. '
          'On a network you trust, sign in to eufyMake again to accept it.',
        );
      }
      rethrow;
    }
    Log.hub.debug('e1: listening, after ${formatElapsed(watch.elapsed)}');
    return link;
  }

  /// The broker takes clients that are named as the maker's desktop app is.
  static String _clientId(String user) {
    final random = Random.secure();
    final fresh = [
      for (var i = 0; i < 12; i++) random.nextInt(16).toRadixString(16),
    ].join();
    final now = DateTime.now().millisecondsSinceEpoch;
    return 'pc_macos_AnkerMakeStudio_direct_${user}_${fresh}_$now';
  }

  /// The messages in a frame: one, or several in a list. None in a frame that
  /// is not for this printer's key, or not to be read.
  List<E1Message> _open(MqttMessage message) {
    // Less the serial number or user id in it.
    final from = message.topic.split('/').skip(4).join('/');
    final size = message.bytes.length;
    try {
      return _messagesIn(
        openEufyFrame(secretKey: _key, frame: message.bytes),
        from: from,
      );
    } on FormatException {
      // Which would quote what it could not read.
      Log.hub.debug('e1: $from: $size bytes that are not JSON');
    } on Object catch (e) {
      Log.hub.debug('e1: $from: $size bytes that do not open: $e');
    }
    return const [];
  }

  @override
  UvRoute get route => UvRoute.cloud;

  @override
  bool get isOpen => _session.isConnected;

  @override
  Future<void> send(E1Message message) {
    final to = message['commandType'] == e1StatusQuery ? 'query' : 'command';
    Log.hub.debug('e1: sending $to: ${describeE1Message(message)}');
    return _session.publishBytes(
      '/device/maker/$_stationSn/$to',
      sealEufyFrame(secretKey: _key, json: jsonEncode(message)),
    );
  }

  @override
  Future<void> close() => _session.dispose();
}
