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

/// The parameters of [command] a person fills in.
Future<List<String>> _userValues(String device, String command) async {
  final surface = await RealSpecCodec().networkEntitiesForDevice(
    specYaml: File(
      'vendor/protocol-specs/device-specs/devices/$device.yaml',
    ).readAsStringSync(),
    ssdpTargets: const [],
  );
  return surface.entities
      .expand((entity) => entity.actions)
      .firstWhere((action) => action.commandName == command)
      .userParams;
}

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

  group('a device asked before it is told', () {
    setUpAll(initHostRustLib);

    String spec(String name) => File(
      'vendor/protocol-specs/device-specs/devices/$name.yaml',
    ).readAsStringSync();

    /// The spec's own command, sent to [port] on this machine instead, and
    /// answered on any port rather than the device's.
    Future<PlainLanRequestDto> command(
      String device,
      String name,
      int port, [
      Map<String, String> values = const {},
    ]) async {
      final it = await RealSpecCodec().renderNetworkPlainCommand(
        specYaml: spec(device),
        commandName: name,
        values: values,
      );
      return PlainLanRequestDto(
        transport: it.transport,
        payload: it.payload,
        port: port,
        replyLength: it.replyLength,
        blanks: it.blanks,
        attempts: it.attempts,
        check: it.check,
        lead: it.lead,
        localPort: 0,
      );
    }

    /// Something that answers what it hears with [answer], or not at all.
    Future<({int port, List<Uint8List> heard})> device(
      FutureOr<List<int>?> Function(Uint8List heard) answer,
    ) async {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(socket.close);
      final heard = <Uint8List>[];
      socket.listen((event) async {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        heard.add(datagram.data);
        final reply = await answer(datagram.data);
        if (reply != null) {
          socket.send(reply, datagram.address, datagram.port);
        }
      });
      return (port: socket.port, heard: heard);
    }

    /// A grill's status, by the spec's layout: byte 30 is whether it is lit.
    List<int> grill(int power) => Uint8List(36)
      ..setAll(0, ascii.encode('UR'))
      ..[2] = 70
      ..[30] = power;

    PlainLanControlClient newClient() => PlainLanControlClient(RealSpecCodec());
    const gmg = 'green-mountain-grills';

    Matcher refused(String words) => throwsA(
      isA<PlainLanControlException>().having(
        (e) => e.message,
        'message',
        contains(words),
      ),
    );

    test('a cold grill is lit once, after being asked', () async {
      final it = await device(
        (heard) =>
            ascii.decode(heard) == 'UR001!' ? grill(0) : ascii.encode('OK'),
      );
      await newClient().send(
        '127.0.0.1',
        await command(gmg, 'power_on', it.port),
      );
      expect(it.heard.map(ascii.decode), ['UR001!', 'UK001!']);
    });

    test('a grill that does not say it was lit is not lit twice', () async {
      final it = await device(
        (heard) => ascii.decode(heard) == 'UR001!' ? grill(0) : null,
      );
      await expectLater(
        newClient().send('127.0.0.1', await command(gmg, 'power_on', it.port)),
        refused('It may have'),
      );
      expect(it.heard.map(ascii.decode), ['UR001!', 'UK001!']);
    });

    test('a grill that is lit, cooling down or silent is not lit', () async {
      for (final power in [1, 2, null]) {
        final it = await device((_) => power == null ? null : grill(power));
        await expectLater(
          newClient().send(
            '127.0.0.1',
            await command(gmg, 'power_on', it.port),
          ),
          throwsA(isA<PlainLanControlException>()),
        );
        expect(it.heard.map(ascii.decode).toSet(), {'UR001!'});
      }
    });

    test('turning off asks nothing and is said again if unheard', () async {
      var nth = 0;
      final it = await device((_) => ++nth < 2 ? null : ascii.encode('OK'));
      await newClient().send(
        '127.0.0.1',
        await command(gmg, 'power_off', it.port),
      );
      expect(it.heard.map(ascii.decode), ['UK004!', 'UK004!']);
    });

    test('turning off drops a lighting still being asked about', () async {
      final asked = Completer<void>();
      final offSent = Completer<void>();
      final it = await device((heard) async {
        switch (ascii.decode(heard)) {
          case 'UR001!':
            asked.complete();
            await offSent.future;
            return grill(0);
          case 'UK004!':
            offSent.complete();
        }
        return ascii.encode('OK');
      });
      final client = newClient();
      final lighting = expectLater(
        client.send('127.0.0.1', await command(gmg, 'power_on', it.port)),
        refused('meantime'),
      );
      await asked.future;
      await client.send('127.0.0.1', await command(gmg, 'power_off', it.port));
      await lighting;
      expect(it.heard.map(ascii.decode), ['UR001!', 'UK004!']);
    });

    /// An air conditioner cooling to 24 degrees, fan on low, its status laid
    /// out as the spec gives it.
    List<int> unit(Uint8List heard) {
      final frame = Uint8List(heard[16] == 0xE4 ? 29 : 17)
        ..setAll(1, const [0xAC, 0xCF, 0x23, 1, 2, 3])
        ..[13] = heard[13];
      switch (heard[16]) {
        case 0xE4:
          frame
            ..[16] = 0xFD
            ..[17] = 6
            ..[18] = 1
            ..[19] = 1;
          ByteData.sublistView(frame)
            ..setInt16(21, 2650, Endian.little)
            ..setInt16(23, 2400, Endian.little);
        case 0x61:
          frame[16] = 0x80;
        default:
          frame[16] = 0xFF;
      }
      return frame;
    }

    const bgh = 'bgh-smart-control';

    test('an air conditioner keeps what a command does not change', () async {
      final it = await device(unit);
      final request = await command(bgh, 'set_temperature', it.port, {
        for (final name in (await _userValues(bgh, 'set_temperature')))
          name: '22',
      });
      await newClient().send('127.0.0.1', request);

      final sent = it.heard.last;
      expect(sent[16], 0x61);
      expect(sent.sublist(7, 13), const [0xAC, 0xCF, 0x23, 1, 2, 3]);
      expect(sent.sublist(17, 19), const [1, 1], reason: 'mode and fan kept');
      expect(sent.join(','), contains('152,8'), reason: '2200, low byte first');
    });

    test('an air conditioner nobody can hear is sent nothing', () async {
      final it = await device((_) => null);
      final request = await command(bgh, 'set_fan_mode', it.port, {
        for (final name in (await _userValues(bgh, 'set_fan_mode'))) name: '2',
      });
      await expectLater(
        newClient().send('127.0.0.1', request),
        refused('nothing was sent'),
      );
      expect(it.heard.where((frame) => frame[16] == 0x61), isEmpty);
    });
  });
}
