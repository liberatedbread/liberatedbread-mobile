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
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/error_text.dart';
import 'package:liberated_bread_mobile/services/plain_lan_control_service.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_spec_codec.dart';
import '../helpers/host_rust_lib.dart';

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

  group('a frame of bytes', () {
    const status = [0x81, 0x8A, 0x8B, 0x96];

    /// A controller that answers whatever it hears with [pieces], one write
    /// each, and records what it heard.
    Future<({ServerSocket server, List<int> heard})> controller(
      List<List<int>> pieces,
    ) async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final heard = <int>[];
      server.listen((socket) {
        socket.listen((data) async {
          heard.addAll(data);
          for (final piece in pieces) {
            socket.add(piece);
            await socket.flush();
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }, onError: (Object _) {});
      });
      return (server: server, heard: heard);
    }

    PlainLanRequestDto request(int port, {int replyLength = 0}) =>
        PlainLanRequestDto(
          transport: PlainLanControlClient.tcpHexTransport,
          payload: Uint8List.fromList(status),
          port: port,
          replyLength: replyLength,
        );

    test('a status reply is read whole, however it was cut up', () async {
      final codec = FakeSpecCodec()..binaryReplyFields = {'is_on': '1'};
      final it = await controller([
        [1, 2],
        [3, 4],
      ]);
      addTearDown(it.server.close);

      final fields = await PlainLanControlClient(
        codec,
      ).send('127.0.0.1', request(it.server.port, replyLength: 4));

      expect(it.heard, status);
      expect(fields, {'is_on': '1'});
      expect(codec.binaryReplies.single.request, status);
      expect(codec.binaryReplies.single.payload, [1, 2, 3, 4]);
    });

    test('a status nobody can read is an error, not an empty state', () async {
      final it = await controller([
        [9, 9],
      ]);
      addTearDown(it.server.close);

      await expectLater(
        client.send('127.0.0.1', request(it.server.port, replyLength: 2)),
        throwsA(
          isA<PlainLanControlException>().having(
            (e) => e.message,
            'message',
            contains('cannot read'),
          ),
        ),
      );
    });

    test('a command waits for no reply', () async {
      final it = await controller(const []);
      addTearDown(it.server.close);

      final fields = await client.send('127.0.0.1', request(it.server.port));
      expect(it.heard, status);
      expect(fields, isEmpty);
    });
  });

  group('a bracketed message', () {
    setUpAll(initHostRustLib);

    const hello = '(Den;DEVICE;ID;20:F8:5E:AA:BB:CC;FAN,HAIKU,SENSEME)';

    /// A fan that answers the question and then whatever is addressed to it,
    /// each reply in two pieces. The MAC straddles them.
    Future<({ServerSocket server, List<String> heard})> fan(
      String reply, {
      String greeting = hello,
    }) async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final heard = <String>[];
      server.listen((socket) {
        socket.listen((bytes) async {
          heard.add(ascii.decode(bytes));
          final answer = heard.length == 1 ? greeting : reply;
          final cut = answer.length ~/ 2;
          for (final piece in [
            answer.substring(0, cut),
            answer.substring(cut),
          ]) {
            socket.add(ascii.encode(piece));
            await socket.flush();
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }, onError: (Object _) {});
      });
      addTearDown(server.close);
      return (server: server, heard: heard);
    }

    PlainLanRequestDto request(int port, String message, {int reply = 0}) =>
        PlainLanRequestDto(
          transport: PlainLanControlClient.tcpTaggedTransport,
          payload: ascii.encode(message),
          port: port,
          replyLength: reply,
          ask: PlainLanAskDto(
            payload: ascii.encode('<ALL;DEVICE;ID;GET>'),
            key: 'DEVICE;ID',
            tokens: 5,
            token: 3,
            blank: '{target}',
          ),
        );

    final client = PlainLanControlClient(RealSpecCodec());

    test('is addressed to what the device calls itself', () async {
      final it = await fan('(Den;FAN;PWR;ON)(Den;FAN;SPD;ACTUAL;3)');
      final fields = await client.send(
        '127.0.0.1',
        request(it.server.port, '<{target};GETALL>', reply: 1),
      );
      expect(it.heard, ['<ALL;DEVICE;ID;GET>', '<20:F8:5E:AA:BB:CC;GETALL>']);
      expect(fields['FAN;PWR'], 'ON');
      expect(fields['FAN;SPD;ACTUAL'], '3');
    });

    test('a command nothing answers is still sent', () async {
      final it = await fan('');
      final fields = await client.send(
        '127.0.0.1',
        request(it.server.port, '<{target};FAN;PWR;ON>'),
      );
      expect(it.heard.last, '<20:F8:5E:AA:BB:CC;FAN;PWR;ON>');
      expect(fields, isEmpty);
    });

    test('a device that never says its name is given up on', () async {
      final it = await fan('', greeting: '(Den;FAN;PWR;ON)' * 5000);
      await expectLater(
        client.send(
          '127.0.0.1',
          request(it.server.port, '<{target};FAN;PWR;ON>'),
        ),
        throwsA(
          isA<PlainLanControlException>().having(
            (e) => e.message,
            'message',
            contains('did not say what it is called'),
          ),
        ),
      );
    });

    test('a refusal is the device\'s own word', () async {
      final it = await fan('(Den;ERROR;PARSE)');
      await expectLater(
        client.send(
          '127.0.0.1',
          request(it.server.port, '<{target};FAN;PWR;ON>'),
        ),
        throwsA(
          isA<PlainLanControlException>().having(
            (e) => e.message,
            'message',
            contains('PARSE'),
          ),
        ),
      );
    });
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

  group('a numbered property in a SLIP frame', () {
    setUpAll(initHostRustLib);
    const names = {46: 'speed', 86: 'temperature'};

    /// A fan that answers whatever it hears with [reply], in two pieces.
    Future<({ServerSocket server, List<int> heard})> fan(
      List<int> reply,
    ) async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final heard = <int>[];
      server.listen((socket) {
        socket.listen((bytes) async {
          heard.addAll(bytes);
          for (final piece in [reply.take(5), reply.skip(5)]) {
            socket.add(piece.toList());
            await socket.flush();
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }, onError: (Object _) {});
      });
      addTearDown(server.close);
      return (server: server, heard: heard);
    }

    final question = [0xc0, 0x12, 0x04, 0x1a, 0x02, 0x08, 0x00, 0xc0];
    PlainLanRequestDto request(int port, {int reply = 1}) => PlainLanRequestDto(
      transport: PlainLanControlClient.tcpSlipTransport,
      payload: Uint8List.fromList(question),
      port: port,
      replyLength: reply,
      names: names,
    );
    final client = PlainLanControlClient(RealSpecCodec());

    test('is read whole, by the names the spec gives', () async {
      final it = await fan([
        ...[0xc0, 0x12, 0x07, 0x22, 0x05, 0x12, 0x03, 0xf0, 0x02, 0x03, 0xc0],
        ...[0xc0, 0x12, 0x08, 0x22, 0x06, 0x12, 0x04],
        ...[0xb0, 0x05, 0xae, 0x12, 0xc0],
      ]);
      final fields = await client.send('127.0.0.1', request(it.server.port));
      expect(it.heard, question);
      expect(fields, {'speed': '3', 'temperature': '2350'});
    });

    test('something else on the port is not taken for a fan', () async {
      final it = await fan(ascii.encode('HTTP/1.1 400 Bad Request'));
      await expectLater(
        client.send('127.0.0.1', request(it.server.port)),
        throwsA(isA<PlainLanControlException>()),
      );
    });

    test('a command nothing answers is still sent', () async {
      final it = await fan(const []);
      final sent = request(it.server.port, reply: 0);
      expect(await client.send('127.0.0.1', sent), isEmpty);
      expect(it.heard, question);
    });
  });
}
