// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The TRÅDFRI client against a gateway on loopback whose DTLS is OpenSSL's:
// `openssl s_server` does the handshake and the records, and this file reads
// and writes the CoAP that comes out of it. Skipped where there is no openssl
// with the cipher suite.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/services/lan_session.dart';
import 'package:liberated_bread_mobile/services/tradfri_control_service.dart';
import 'package:liberated_bread_mobile/src/rust/api/lan_crypto_api.dart';

import '../helpers/host_rust_lib.dart';
import '../helpers/vendored_spec.dart';

const _suite = 'PSK-AES128-CCM8:@SECLEVEL=0';
const _code = 'AbCdEfGh01234567';
const _issued = 'k3yFromTheGate1';
const _held = {
  TradfriCredentials.identity: 'app',
  TradfriCredentials.key: _issued,
};

typedef _Ask = ({int method, String path, String body});

/// The spec's own example objects (`payload_formats`).
String? _objects(_Ask ask) => switch (ask.path) {
  '15001' => '[65537,65538,65539]',
  '15001/65537' =>
    '{"9001":"Hallway","9003":65537,"9019":1,"5750":2,'
        '"3311":[{"5850":1,"5851":203,"5711":370,"9003":0}]}',
  '15001/65538' =>
    '{"9001":"Blind","9019":1,"5750":7,"3":{"9":87},'
        '"15015":[{"5536":25.0}]}',
  '15004' => '[131073]',
  '15004/131073' => '{"9001":"Living room","5850":1,"5851":254,"9039":7}',
  '15005/131073' => '[7,8,9]',
  '15005/131073/7' => '{"9001":"Relax"}',
  '15005/131073/9' => '{"9003":9}',
  _ => null,
};

/// The gateway's end of the CoAP, over OpenSSL's end of the DTLS.
class _Gateway {
  final Process _openssl;
  final int port;
  final asked = <_Ask>[];

  _Gateway(
    this._openssl,
    this.port,
    String? Function(_Ask ask) answer,
    String? silentOn,
  ) {
    unawaited(_openssl.stderr.drain<void>());
    // Confirmable requests come one at a time, so a chunk is a message.
    _openssl.stdout.listen((data) {
      if (data.length < 8 || data[0] >> 4 != 4) return;
      var at = 4 + (data[0] & 15);
      final path = <String>[];
      var number = 0;
      while (at < data.length && data[at] != 0xFF) {
        final head = data[at++];
        number += head >> 4;
        var length = head & 15;
        if (length == 13) length = 13 + data[at++];
        if (number == 11) {
          path.add(ascii.decode(data.sublist(at, at + length)));
        }
        at += length;
      }
      final ask = (
        method: data[1],
        path: path.join('/'),
        body: at < data.length ? utf8.decode(data.sublist(at + 1)) : '',
      );
      asked.add(ask);
      if (ask.path == silentOn) return;
      final body = answer(ask);
      _openssl.stdin.add([
        // An acknowledgement carrying the answer, on the same id and token.
        0x60 | (data[0] & 15),
        body == null
            ? 0x84
            : ask.method == 1
            ? 0x45
            : 0x44,
        ...data.sublist(2, 4 + (data[0] & 15)),
        if (body != null && body.isNotEmpty) ...[0xFF, ...utf8.encode(body)],
      ]);
      unawaited(_openssl.stdin.flush());
    });
  }

  static Future<_Gateway> start(
    String key,
    String? Function(_Ask ask) answer, {
    String? silentOn,
  }) async {
    final probe = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    probe.close();
    final process = await Process.start('openssl', [
      ...['s_server', '-dtls1_2', '-nocert', '-quiet', '-cipher', _suite],
      ...['-psk', utf8.encode(key).map(_hex).join()],
      ...['-accept', '127.0.0.1:$port'],
    ]);
    final gateway = _Gateway(process, port, answer, silentOn);
    addTearDown(process.kill);
    // Nothing says when it listens, and the client sends its hello again.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return gateway;
  }

  static String _hex(int byte) => byte.toRadixString(16).padLeft(2, '0');
}

bool _opensslHasTheSuite() {
  try {
    final out = Process.runSync('openssl', [
      'ciphers',
      '-s',
      '-tls1_2',
      '-psk',
      _suite,
    ]);
    return out.exitCode == 0 && '${out.stdout}'.contains('CCM8');
  } on ProcessException {
    return false;
  }
}

Future<void> main() async {
  final rustLoaded = await initHostRustLib();
  final skip = !rustLoaded
      ? 'host Rust library not built'
      : _opensslHasTheSuite()
      ? false
      : 'no openssl with PSK-AES128-CCM8';
  final specYaml = vendoredSpecSync('ikea-tradfri-gateway.yaml');

  TradfriClient clientFor(int port) {
    final client = TradfriClient(
      port: port,
      timeout: const Duration(seconds: 5),
    );
    addTearDown(client.close);
    return client;
  }

  group('TradfriClient', () {
    test('trades the code on the label for a key of its own', () async {
      final gateway = await _Gateway.start(
        _code,
        (_) => '{"9091":"$_issued","9029":"1.21.57"}',
      );
      final issued = await clientFor(
        gateway.port,
      ).enrol('127.0.0.1', ' $_code ');
      expect(TradfriCredentials.enrolled(issued), isTrue);
      expect(issued[TradfriCredentials.key], _issued);
      expect(issued.values, isNot(contains(_code)));
      final ask = gateway.asked.single;
      expect(ask.method, 2);
      expect(ask.path, '15011/9063');
      expect(jsonDecode(ask.body), {
        '9090': issued[TradfriCredentials.identity],
      });
    });

    test('a code of the wrong length is not tried', () async {
      await expectLater(
        clientFor(1).enrol('127.0.0.1', 'short'),
        throwsA(isA<LanSessionKeyException>()),
      );
    });

    test('lists what the gateway has, one session for all of it', () async {
      final gateway = await _Gateway.start(_issued, _objects);
      final client = clientFor(gateway.port);
      final items = await client.items('127.0.0.1', _held);
      // 65539 was removed between the list and the read.
      expect(items.map((i) => (i.name, i.kind)), [
        ('Hallway', TradfriItemKind.light),
        ('Blind', TradfriItemKind.blind),
        ('Living room', TradfriItemKind.group),
      ]);
      expect(items[1].percentOpen, 75);
      expect(items.last.currentScene, 7);
    });

    test('lists a group\'s scenes, named or not', () async {
      final gateway = await _Gateway.start(_issued, _objects);
      final client = clientFor(gateway.port);
      // 8 was removed between the list and the read.
      expect(await client.scenes('127.0.0.1', _held, 131073), [
        (id: 7, name: 'Relax'),
        (id: 9, name: null),
      ]);
      expect(await client.scenes('127.0.0.1', _held, 5), isEmpty);
      await client.send(
        '127.0.0.1',
        _held,
        specYaml: specYaml,
        commandName: 'group_activate_scene',
        id: 131073,
        values: const {'scene_id': '7'},
      );
      expect(gateway.asked.last.path, '15004/131073');
      expect(jsonDecode(gateway.asked.last.body), {'5850': 1, '9039': 7});
    });

    test('sends the spec\'s write, and says a refusal', () async {
      final gateway = await _Gateway.start(
        _issued,
        (ask) => ask.path == '15001/65538' ? '' : null,
      );
      final client = clientFor(gateway.port);
      Future<void> move(int id) => client.send(
        '127.0.0.1',
        _held,
        specYaml: specYaml,
        commandName: 'blind_set_position',
        id: id,
        values: const {'position': '30'},
      );
      await move(65538);
      final ask = gateway.asked.single;
      expect(ask.method, 3);
      // The wire counts percent closed.
      expect(jsonDecode(ask.body), {
        '15015': [
          {'5536': 70},
        ],
      });
      await expectLater(
        move(1),
        throwsA(
          isA<LanSessionException>().having(
            (e) => e.message,
            'message',
            contains('4.04'),
          ),
        ),
      );
    });

    test('paints a light in the two numbers it reads', () async {
      final gateway = await _Gateway.start(_issued, (_) => '');
      await clientFor(gateway.port).send(
        '127.0.0.1',
        _held,
        specYaml: specYaml,
        commandName: 'light_set_color_xy',
        id: 65537,
        values: const {'x': '41942', 'y': '21627'},
      );
      expect(gateway.asked.single.path, '15001/65537');
      expect(jsonDecode(gateway.asked.single.body), {
        '3311': [
          {'5709': 41942, '5710': 21627},
        ],
      });
    });

    test('opens for new accessories and restarts, and nothing else', () async {
      // A gateway that restarts may be gone before it has answered.
      final gateway = await _Gateway.start(
        _issued,
        (_) => '',
        silentOn: '15011/9030',
      );
      final client = TradfriClient(
        port: gateway.port,
        timeout: const Duration(seconds: 2),
      );
      addTearDown(client.close);
      Future<void> act(
        String command, {
        Map<String, String> values = const {},
        bool endsSession = false,
      }) => client.gatewayAction(
        '127.0.0.1',
        _held,
        specYaml: specYaml,
        commandName: command,
        values: values,
        endsSession: endsSession,
      );
      await expectLater(
        act('factory_reset', endsSession: true),
        throwsA(isA<LanSessionException>()),
      );
      expect(gateway.asked, isEmpty);
      await act('reboot_gateway', endsSession: true);
      expect(gateway.asked.single.method, 2);
    });

    test('a key the gateway does not know says to pair again', () async {
      final gateway = await _Gateway.start('somethingElse', _objects);
      await expectLater(
        clientFor(gateway.port).items('127.0.0.1', _held),
        throwsA(isA<LanSessionKeyException>()),
      );
      expect(gateway.asked, isEmpty);
    });

    test('silence is not taken for a refused key', () async {
      final silent = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(silent.close);
      final client = TradfriClient(
        port: silent.port,
        timeout: const Duration(milliseconds: 500),
      );
      addTearDown(client.close);
      await expectLater(
        client.items('127.0.0.1', _held),
        throwsA(isA<DeviceUnreachable>()),
      );
    });
  }, skip: skip);
}
