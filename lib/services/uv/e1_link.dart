// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Ways to reach a eufyMake E1.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../../core/log.dart';
import '../../src/rust/api/eufy_api.dart';
import '../eufy_cloud_service.dart';
import '../mqtt_session.dart';
import '../pppp_link.dart';
import '../spec_codec.dart';
import '../tls_trust.dart';
import 'uv_printer_controller.dart' show UvPrinterException;

/// One message to or from the printer: a `commandType`, and what goes with it.
typedef E1Message = Map<String, Object?>;

/// Asks the printer to say everything about how it is.
const e1StatusQuery = 1027;

/// An open line to one E1.
///
/// The printer speaks the same JSON whichever way it is reached, so this is
/// all the driver knows of a transport. There is one so far, [E1CloudLink].
///
/// The one to put ahead of it is P2P, which does not need the maker's cloud.
/// `PpppLink` finds the printer and opens a session with it. What this app
/// cannot do yet is the handshake that comes next: the spec
/// (`eufymake-e1.yaml`, `local_control_observed`) has its outline, a P-256
/// exchange and then AES-CBC under an `XZYH` header, and not its bytes.
abstract class E1Link {
  /// False once it is lost, for whatever reason.
  bool get isOpen;
  Future<void> send(E1Message message);
  Future<void> close();
}

/// Opens an [E1Link] that gives all the printer says to [hear].
typedef E1Connect = Future<E1Link> Function(void Function(E1Message) hear);

/// Whether [printer] is on this network, found by its P2P id with no cloud
/// asked.
Future<bool> isE1Nearby(EufyDevice printer) async {
  try {
    final link = await PpppLink.open(
      printer.p2pDid ?? '',
      lastAddress: printer.address,
    );
    link.close();
    return true;
  } on PpppException catch (e) {
    return e.address != null;
  } on Object catch (e) {
    Log.net.debug('e1: could not be looked for: $e');
    return false;
  }
}

/// An E1 by way of its maker's MQTT broker, from `cloud_mqtt` in the spec.
class E1CloudLink implements E1Link {
  static const _port = 8789;

  final MqttSession _session;
  final EufyDevice _printer;

  E1CloudLink._(this._session, this._printer);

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
    final session = MqttSession(codec: codec, connect: connect, label: 'e1');
    final link = E1CloudLink._(session, printer);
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
      if (e is MqttConnectionException && e.certificateChanged) {
        throw const UvPrinterException(
          "eufyMake's server shows another certificate than before. It may "
          'have a new one, or something else may be answering in its place. '
          'On a network you trust, sign in to eufyMake again to accept it.',
        );
      }
      rethrow;
    }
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
    try {
      final said = jsonDecode(
        openEufyFrame(secretKey: _printer.secretKey, frame: message.bytes),
      );
      return [
        for (final each in said is List ? said : [said])
          if (each is E1Message && each['commandType'] is int) each,
      ];
    } on FormatException {
      // Which would quote what it could not read.
      Log.hub.debug('e1: a message that is not JSON');
    } on Object catch (e) {
      Log.hub.debug('e1: a message that does not open: $e');
    }
    return const [];
  }

  @override
  bool get isOpen => _session.isConnected;

  @override
  Future<void> send(E1Message message) => _session.publishBytes(
    '/device/maker/${_printer.stationSn}/'
    '${message['commandType'] == e1StatusQuery ? 'query' : 'command'}',
    sealEufyFrame(secretKey: _printer.secretKey, json: jsonEncode(message)),
  );

  @override
  Future<void> close() => _session.dispose();
}
