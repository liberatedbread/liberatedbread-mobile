// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Pairing with and driving a fake television over real TLS on loopback. Its
// messages were encoded by `protoc` from the published .proto files and are
// the ones the Rust tests use.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/services/android_tv_control_service.dart';
import 'package:liberated_bread_mobile/services/lan_session.dart';
import 'package:liberated_bread_mobile/src/rust/api/lan_crypto_api.dart';

import '../helpers/host_rust_lib.dart';

const _helloAck = '0b080210c8015a040a025456';
const _options = '10080210c801a201080a04080310061801';
const _tvOptions = '10080210c801a201081204080310061802';
const _configurationAck = '08080210c801fa0100';
const _secretAck = '0b080210c801ca02030a0178';
const _badSecret = '050802109203';
const _code = '3AA1B2';
const _secret =
    '3a2fa4e2c81bad68d60bebc5070851ea859ce3787ed64dba2284528f98322206';
const _serverKey =
    '0b7311afe0686489329fa2abbb4e6c74848c2b8120cab992b7e600db033b1005';

const _configure =
    '1d0a1b08ee0412160a03426f78120441636d6518012201312a0170320136';
const _setActive = '021200';
const _volume = '0c9203091a0178306438254001';
const _ping = '07420508ac021007';
const _pong = '054a0308ac02';
const _hdmi1 = '07520508f3011003';

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

String _fixture(String name) =>
    File('test/fixtures/android_tv_tls/$name').readAsStringSync();

/// A television: hands each whole message it hears to [answer].
class _Tv {
  final SecureServerSocket _server;
  final heard = <String>[];
  Socket? connection;

  _Tv(this._server, Iterable<String> Function(_Tv tv, String message) answer) {
    _server.listen((socket) {
      connection = socket;
      final pending = <int>[];
      socket.listen((data) {
        pending.addAll(data);
        while (pending.isNotEmpty && pending.length > pending.first) {
          final message = _hex(pending.sublist(0, pending.first + 1));
          pending.removeRange(0, pending.first + 1);
          heard.add(message);
          answer(this, message).forEach(say);
        }
      }, onError: (Object _) {});
      onConnect?.call(this);
    }, onError: (Object _) {});
  }

  void Function(_Tv tv)? onConnect;

  static Future<_Tv> start(
    Iterable<String> Function(_Tv tv, String message) answer, {
    bool knowsClient = true,
    String? clientCertificate,
  }) async {
    final context = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(_fixture('server.crt')))
      ..usePrivateKeyBytes(utf8.encode(_fixture('server.key')));
    if (knowsClient) {
      context.setTrustedCertificatesBytes(
        utf8.encode(clientCertificate ?? _fixture('client.crt')),
      );
    }
    return _Tv(
      await SecureServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
        context,
        requestClientCertificate: true,
        requireClientCertificate: true,
      ),
      answer,
    );
  }

  int get port => _server.port;

  void say(String message) => connection!.add(_bytes(message));

  Future<void> stop() async {
    connection?.destroy();
    await _server.close();
  }
}

Iterable<String> _pairingAnswer(_Tv tv, String message) =>
    switch (tv.heard.length) {
      1 => const [_helloAck],
      2 => const [_tvOptions],
      3 => const [_configurationAck],
      _ => [message.contains(_secret) ? _secretAck : _badSecret],
    };

LanSessionTarget _target({String serverKey = _serverKey}) => LanSessionTarget(
  host: '127.0.0.1',
  txt: const {},
  specYaml: '',
  credentials: {
    AndroidTvCredentials.certificate: _fixture('client.crt'),
    AndroidTvCredentials.privateKey: _fixture('client.key'),
    AndroidTvCredentials.serverKey: serverKey,
  },
);

Future<void> main() async {
  final rustLoaded = await initHostRustLib();
  final skip = rustLoaded ? false : 'host Rust library not built';

  AndroidTvPairingClient client(_Tv tv) => AndroidTvPairingClient(
    port: tv.port,
    makeIdentity: () async => AndroidTvIdentityDto(
      certificatePem: _fixture('client.crt'),
      privateKeyPem: _fixture('client.key'),
    ),
  );

  Future<AndroidTvRemote> connect(_Tv tv) async {
    tv.onConnect = (tv) => tv
      ..say(_configure)
      ..say(_setActive)
      ..say(_volume);
    return await AndroidTvRemote.open(_target(), port: tv.port)
        as AndroidTvRemote;
  }

  group('pairing', () {
    test('a code read off the screen yields the credentials', () async {
      final tv = await _Tv.start(_pairingAnswer);
      addTearDown(tv.stop);
      final flow = await client(tv).begin('127.0.0.1');
      addTearDown(flow.close);
      expect(tv.heard[1], _options);

      // A slip is caught here, the television hears nothing of it, and the
      // same code can still be entered.
      await expectLater(
        flow.enter('000000'),
        throwsA(isA<LanSessionKeyException>()),
      );
      expect(tv.heard, hasLength(3));

      final issued = await flow.enter(_code);
      expect(issued[AndroidTvCredentials.serverKey], _serverKey);
      expect(AndroidTvCredentials.paired(issued), isTrue);
    });

    test('a television that turns the code down ends it', () async {
      final tv = await _Tv.start(
        (tv, message) => tv.heard.length < 4
            ? _pairingAnswer(tv, message)
            : const [_badSecret],
      );
      addTearDown(tv.stop);
      final flow = await client(tv).begin('127.0.0.1');
      await expectLater(
        flow.enter(_code),
        throwsA(
          isA<LanSessionException>().having(
            (e) => e.message,
            'message',
            contains('did not take that code'),
          ),
        ),
      );
    });

    test('the identity the app makes is one a television takes', () async {
      final made = await androidTvMakeIdentity();
      final tv = await _Tv.start(
        _pairingAnswer,
        clientCertificate: made.certificatePem,
      );
      addTearDown(tv.stop);
      final flow = await AndroidTvPairingClient(
        port: tv.port,
        makeIdentity: () async => made,
      ).begin('127.0.0.1');
      await flow.close();
      expect(tv.heard, hasLength(3));
    });

    test('nobody at the address is said as that', () async {
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = free.port;
      await free.close();
      await expectLater(
        AndroidTvPairingClient(
          port: port,
          makeIdentity: () async => AndroidTvIdentityDto(
            certificatePem: _fixture('client.crt'),
            privateKeyPem: _fixture('client.key'),
          ),
        ).begin('127.0.0.1'),
        throwsA(isA<DeviceUnreachable>()),
      );
    });
  }, skip: skip);

  group('the remote', () {
    test('reads what is pushed, presses keys and answers pings', () async {
      final tv = await _Tv.start((_, _) => const []);
      addTearDown(tv.stop);
      final remote = await connect(tv);
      addTearDown(remote.close);
      for (var i = 0; i < 50 && (await remote.state()).isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect((await remote.state())['volume_level'], isNotNull);

      tv.say(_ping);
      await remote.send('press_input_hdmi1', const {});
      for (var i = 0; i < 50 && tv.heard.length < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(tv.heard, containsAll([_pong, _hdmi1]));
      await expectLater(
        remote.send('launch_app', const {}),
        throwsA(isA<LanSessionException>()),
      );
    });

    test('another television at the address is refused', () async {
      final tv = await _Tv.start((_, _) => const []);
      addTearDown(tv.stop);
      await expectLater(
        AndroidTvRemote.open(_target(serverKey: 'ab' * 32), port: tv.port),
        throwsA(
          isA<LanSessionKeyException>().having(
            (e) => e.message,
            'message',
            contains('not the TV'),
          ),
        ),
      );
      expect(tv.heard, isEmpty);
    });

    test('a television that forgot this app says to pair again', () async {
      final tv = await _Tv.start((_, _) => const [], knowsClient: false);
      addTearDown(tv.stop);
      await expectLater(
        AndroidTvRemote.open(_target(), port: tv.port),
        throwsA(isA<LanSessionKeyException>()),
      );
    });

    test('a television that goes away closes the session', () async {
      final tv = await _Tv.start((_, _) => const []);
      addTearDown(tv.stop);
      final remote = await connect(tv);
      tv.connection!.destroy();
      for (var i = 0; i < 50 && remote.isOpen; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(remote.isOpen, isFalse);
      await expectLater(
        remote.send('press_home', const {}),
        throwsA(isA<LanSessionException>()),
      );
    });
  }, skip: skip);
}
