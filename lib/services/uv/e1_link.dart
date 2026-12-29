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
/// all the driver knows of a transport. There is one so far, [E1CloudLink].
///
/// The one to put ahead of it is P2P, which does not need the maker's cloud:
/// the P2P id, login key (DSK) and last address of a printer are in
/// [EufyCredentialStore] from the sign-in on. [PpppLink] finds the printer and
/// opens a session with it. What this app cannot do yet is the handshake that
/// comes next: the spec (`eufymake-e1.yaml`, `local_control_observed`) has its
/// outline, a P-256 exchange and then AES-CBC under an `XZYH` header, and not
/// its bytes. `docs/BACKLOG.md` says what is missing and how to get it.
abstract class E1Link {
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
      final said = jsonDecode(
        openEufyFrame(secretKey: _key, frame: message.bytes),
      );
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
    } on FormatException {
      // Which would quote what it could not read.
      Log.hub.debug('e1: $from: $size bytes that are not JSON');
    } on Object catch (e) {
      Log.hub.debug('e1: $from: $size bytes that do not open: $e');
    }
    return const [];
  }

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
