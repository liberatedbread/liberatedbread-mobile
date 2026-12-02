// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The handler-less LAN client against local fakes on loopback: a UDP socket
// standing in for a WiZ bulb, a ServerSocket for a TiVo. Nothing here has met
// hardware. What may go out unwrapped at all, and the bytes, are pinned in
// rust/src/protocol/plain_lan.rs and against the vendored specs.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/error_text.dart';
import 'package:liberated_bread_mobile/services/plain_lan_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_spec_codec.dart';

/// A bulb that answers each datagram with [reply] (or nothing), and records
/// what it heard.
Future<({RawDatagramSocket socket, List<String> heard})> _bulb(
  String? Function(int nth) reply,
) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  final heard = <String>[];
  socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final datagram = socket.receive();
    if (datagram == null) return;
    heard.add(utf8.decode(datagram.data));
    final answer = reply(heard.length);
    if (answer != null) {
      socket.send(utf8.encode(answer), datagram.address, datagram.port);
    }
  });
  return (socket: socket, heard: heard);
}

PlainLanRequestDto _datagram(int port, String json) => PlainLanRequestDto(
  transport: PlainLanControlClient.udpJsonTransport,
  payload: utf8.encode(json),
  port: port,
);

void main() {
  final client = PlainLanControlClient(FakeSpecCodec());
  const setPilot = '{"method":"setPilot","params":{"state":true}}';

  test(
    'sends the datagram as written and returns the flattened reply',
    () async {
      final bulb = await _bulb(
        (_) => '{"method":"getPilot","result":{"state":true,"dimming":40}}',
      );
      addTearDown(bulb.socket.close);

      final fields = await client.send(
        '127.0.0.1',
        _datagram(bulb.socket.port, setPilot),
      );

      expect(bulb.heard, [setPilot]);
      expect(fields['result.state'], '1');
      expect(fields['result.dimming'], '40');
    },
  );

  test(
    'a lost datagram is sent again before the device is called silent',
    () async {
      // Deaf to the first one, as a bulb mid-roam is.
      final bulb = await _bulb(
        (nth) =>
            nth < 2 ? null : '{"method":"setPilot","result":{"success":true}}',
      );
      addTearDown(bulb.socket.close);

      final fields = await client.send(
        '127.0.0.1',
        _datagram(bulb.socket.port, setPilot),
      );

      expect(bulb.heard, [setPilot, setPilot]);
      expect(fields['result.success'], '1');
    },
  );

  test('a device that never answers is reported, in plain words', () async {
    final bulb = await _bulb((_) => null);
    addTearDown(bulb.socket.close);

    await expectLater(
      client.send('127.0.0.1', _datagram(bulb.socket.port, setPilot)),
      throwsA(
        isA<PlainLanControlException>()
            .having((e) => e, 'user facing', isA<UserFacingException>())
            .having((e) => e.message, 'message', contains('did not answer')),
      ),
    );
    expect(bulb.heard, hasLength(PlainLanControlClient.attempts));
  });

  test("the device's own refusal is what the user is told", () async {
    final bulb = await _bulb(
      (_) =>
          '{"method":"setPilot","error":{"code":-32602,"message":"Invalid params"}}',
    );
    addTearDown(bulb.socket.close);

    await expectLater(
      client.send('127.0.0.1', _datagram(bulb.socket.port, setPilot)),
      throwsA(
        isA<PlainLanControlException>().having(
          (e) => e.message,
          'message',
          contains('Invalid params'),
        ),
      ),
    );
    // A refusal is an answer: nothing is resent at a device that said no.
    expect(bulb.heard, hasLength(1));
  });

  test('noise on the port is not the answer', () async {
    final bulb = await _bulb(
      (nth) => nth == 1 ? 'not json' : '{"result":{"success":true}}',
    );
    addTearDown(bulb.socket.close);

    final fields = await client.send(
      '127.0.0.1',
      _datagram(bulb.socket.port, setPilot),
    );
    expect(fields['result.success'], '1');
  });

  test('a name that is not an address is refused before any socket', () async {
    await expectLater(
      client.send('bulb.local', _datagram(38899, setPilot)),
      throwsA(isA<PlainLanControlException>()),
    );
  });

  test('a text line goes down the socket exactly as rendered', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final heard = Completer<List<int>>();
    server.listen((socket) {
      final received = <int>[];
      socket.listen(received.addAll, onDone: () => heard.complete(received));
    });

    final fields = await client.send(
      '127.0.0.1',
      PlainLanRequestDto(
        transport: PlainLanControlClient.tcpTextTransport,
        payload: ascii.encode('IRCODE UP\r'),
        port: server.port,
      ),
    );

    // Nothing appended, nothing translated: the CR the spec wrote, alone.
    expect(await heard.future, ascii.encode('IRCODE UP\r'));
    expect(fields, isEmpty);
  });

  test('a box that is not listening is reported, not thrown raw', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();

    await expectLater(
      client.send(
        '127.0.0.1',
        PlainLanRequestDto(
          transport: PlainLanControlClient.tcpTextTransport,
          payload: ascii.encode('IRCODE UP\r'),
          port: port,
        ),
      ),
      throwsA(
        isA<PlainLanControlException>().having(
          (e) => e.message,
          'message',
          contains('Could not reach'),
        ),
      ),
    );
  });

  test('an unknown shape is refused rather than guessed at', () async {
    await expectLater(
      client.send(
        '127.0.0.1',
        PlainLanRequestDto(
          transport: 'plain_tcp_json',
          payload: utf8.encode('{}'),
          port: 1,
        ),
      ),
      throwsA(isA<PlainLanControlException>()),
    );
  });
}
