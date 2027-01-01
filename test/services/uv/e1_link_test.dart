// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// An E1 over its maker's broker, with the real frames and a scripted broker.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/eufy_cloud_service.dart';
import 'package:liberated_bread_mobile/services/eufy_credential_store.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/mqtt_session.dart';
import 'package:liberated_bread_mobile/services/pppp_link.dart';
import 'package:liberated_bread_mobile/services/uv/e1_link.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';
import 'package:liberated_bread_mobile/src/rust/api/eufy_api.dart';

import '../../fakes/fake_spec_codec.dart';
import '../../fakes/in_memory_settings_store.dart';
import '../../fakes/scripted_mqtt_socket.dart';
import '../../helpers/captured_log.dart';
import '../../helpers/host_rust_lib.dart';

const _key = '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
const _otherKey =
    'ff112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
const _printer = EufyDevice(stationSn: 'ST-001', secretKey: _key);
const _account = EufyAccount(
  userId: '42',
  email: 'someone@example.com',
  broker: 'broker.example',
  devices: [_printer],
);

/// Accepts whoever comes, grants every subscription and keeps the rest.
///
/// It answers as the packet is written, not a microtask later: the socket
/// buffers until the session listens, so nothing is lost by being early.
ScriptedMqttSocket _broker() {
  final broker = ScriptedMqttSocket();
  broker.onAdd = (bytes) {
    switch (bytes.first >> 4) {
      case 1:
        broker.send([0x20, 2, 0, 0]);
      case 8:
        broker.send([0x90, 3, bytes[2], bytes[3], 0]);
    }
  };
  return broker;
}

/// Everything the session wrote, as text a topic or client id can be found
/// in.
String _text(ScriptedMqttSocket broker) =>
    broker.written.map(latin1.decode).join('\n');

/// A P2P session with a printer that says what the test has it say.
class _Session implements PpppChannels {
  final _data = StreamController<PpppData>.broadcast();
  final sent = <(int, List<int>)>[];

  @override
  final InternetAddress address;

  _Session(String address) : address = InternetAddress(address);

  void say(int channel, List<int> bytes) =>
      _data.add(PpppData(channel: channel, bytes: Uint8List.fromList(bytes)));

  @override
  Stream<PpppData> get data => _data.stream;

  @override
  bool get isOpen => !_data.isClosed;

  @override
  void send(int channel, List<int> bytes) => sent.add((channel, bytes));

  @override
  void close() => unawaited(_data.close());
}

class _Way implements E1Link {
  @override
  final UvRoute route;

  _Way(this.route);

  @override
  bool get isOpen => true;

  @override
  Future<void> send(E1Message message) async {}

  @override
  Future<void> close() async {}
}

void main() {
  final codec = FakeSpecCodec();
  useHostRustLib();

  test('it signs in, listens where the printer speaks, and is heard', () async {
    if (skipUnlessRust()) return;
    final broker = _broker();
    final logged = captureLog();
    final heard = <E1Message>[];
    final asked = <(String, int)>[];
    final link = await E1CloudLink.open(
      heard.add,
      codec: codec,
      connect: (host, port, _) async {
        asked.add((host, port));
        return broker;
      },
      account: _account,
      printer: _printer,
    );
    expect(asked, [('broker.example', 8789)]);
    expect(_text(broker), contains('eufy_42'));
    expect(
      _text(broker),
      matches(RegExp(r'pc_macos_AnkerMakeStudio_direct_42_[0-9a-f]{12}_\d+')),
    );
    for (final topic in [
      '/phone/maker/ST-001/notice',
      '/phone/maker/ST-001/command/reply',
      '/phone/maker/ST-001/query/reply',
      '/phone/maker/ST-001/change_notice',
      '/phone/user/42/change_notice',
    ]) {
      expect(_text(broker), contains(topic));
    }

    // What goes out: the query to its topic, commands to theirs, and both only
    // for this printer's key.
    broker.written.clear();
    const query = {'commandType': 1027, 'value': 0};
    const command = {'commandType': 1188, 'value': 1};
    await link.send(query);
    await link.send(command);
    for (final (i, (topic, message)) in [
      ('/device/maker/ST-001/query', query),
      ('/device/maker/ST-001/command', command),
    ].indexed) {
      final sent = (await codec.mqttParseIncoming(
        buffer: broker.written[i],
      )).packets;
      expect(sent.single.topic, topic);
      expect(
        jsonDecode(openEufyFrame(secretKey: _key, frame: sent.single.payload)),
        message,
      );
    }

    // What comes in: one message or several, and nothing of what is not ours.
    Future<void> say(String json, {String key = _key}) async => broker.send(
      await codec.mqttPublishPacket(
        topic: '/phone/maker/ST-001/notice',
        payload: sealEufyFrame(secretKey: key, json: json),
      ),
    );
    await say('{"commandType":1000,"state":0,"step":0}');
    await say('[{"commandType":1001,"progress":1},{"commandType":1118}]');
    await say('{"commandType":1}', key: _otherKey);
    await say('["commandType", {"commandType":"x"}, 7]');
    await say('not json');
    await say('{"commandType":1100}');
    await pumpEventQueue();
    expect(heard.map((m) => m['commandType']), [1000, 1001, 1118, 1100]);

    // The log has the conversation, and nobody's name, key or serial number.
    for (final line in [
      'e1: opening broker.example:8789',
      'e1: sending query: commandType=1027 value=0',
      'e1: sending command: commandType=1188 value=1',
      'e1: notice: commandType=1000 state=0 step=0',
      'e1: notice: 3 of 3 without a commandType',
      'bytes that do not open',
      'bytes that are not JSON',
    ]) {
      expect(logged.text, contains(line));
    }
    for (final secret in [_account.email, _key, 'ST-001']) {
      expect(logged.text, isNot(contains(secret)));
    }

    expect(link.isOpen, isTrue);
    await link.close();
    expect(link.isOpen, isFalse);
  });

  test('a message is logged by its readings alone', () {
    expect(
      describeE1Message({
        'commandType': 1001,
        'temp': 21.5,
        'on': true,
        'none': null,
        'id': 1234567890123,
        'file': 'my-secret.png',
        'ink': [1, 2],
        'job': {'name': 'mine'},
      }),
      'commandType=1001 temp=21.5 on=true none=null id=<long number> '
      'file=<13 characters> ink=<2 in a list> job={name}',
    );
  });

  test(
    'a broker that cannot be reached is logged, without who asked',
    () async {
      final logged = captureLog();
      await expectLater(
        E1CloudLink.open(
          (_) {},
          codec: codec,
          connect: (_, _, _) async => throw const MqttConnectionException(
            'no route for someone@example.com',
          ),
          account: _account,
          printer: _printer,
        ),
        throwsA(isA<MqttConnectionException>()),
      );
      expect(logged.text, contains('no line to broker.example:8789'));
      expect(logged.text, contains('no route for <redacted>'));
    },
  );

  test('a changed certificate says how to accept it', () async {
    await expectLater(
      E1CloudLink.open(
        (_) {},
        codec: codec,
        connect: (_, _, _) async => throw const MqttConnectionException(
          mqttCertificateChangedMessage,
          handshakeFailed: true,
          certificateChanged: true,
        ),
        account: _account,
        printer: _printer,
      ),
      throwsA(
        isA<UvPrinterException>().having(
          (e) => e.message,
          'message',
          contains('sign in to eufyMake again'),
        ),
      ),
    );
  });

  test('without its MQTT key the cloud is not even tried', () async {
    await expectLater(
      E1CloudLink.open(
        (_) {},
        codec: codec,
        connect: (_, _, _) => fail('it was'),
        account: _account,
        printer: const EufyDevice(stationSn: 'ST-001', p2pDid: 'P2P'),
      ),
      throwsA(isA<UvPrinterException>()),
    );
  });

  group('on its own network', () {
    const local = EufyDevice(
      stationSn: 'ST-001',
      secretKey: _key,
      p2pDid: 'USPRAKM-012345-ABCDE',
      address: '192.168.1.7',
    );

    /// What the printer would send: a frame of [json], numbered [sign].
    List<int> printerSays(Object json, {int sign = 0, String key = _key}) =>
        sealEufyLocalFrame(
          secretKey: key,
          json: jsonEncode(json),
          sign: sign,
          at: 0,
        );

    test('the same frames go out on the command channel and are heard on '
        'the printer\'s', () async {
      if (skipUnlessRust()) return;
      final sessions = <_Session>[];
      final asked = <(String, String?)>[];
      final found = <String>[];
      final heard = <E1Message>[];
      final link = await E1LocalLink.open(
        heard.add,
        printer: local,
        open: (id, {lastAddress}) async {
          asked.add((id, lastAddress));
          sessions.add(_Session('192.168.1.9'));
          return sessions.last;
        },
        foundAt: found.add,
      );
      expect(link.route, UvRoute.local);
      expect(asked, [('USPRAKM-012345-ABCDE', '192.168.1.7')]);
      expect(found, ['192.168.1.9'], reason: 'it has moved');

      const query = {'commandType': 1027, 'value': 0};
      await link.send(query);
      final (channel, bytes) = sessions.single.sent.single;
      expect(channel, 0);
      expect(latin1.decode(bytes.sublist(0, 4)), 'XZYH');
      expect(bytes[13], 1, reason: 'numbered from one');
      // The printer reads it as it reads its maker's.
      final unit = EufyLocalReader(secretKey: _key).push(bytes: bytes).single;
      expect(jsonDecode(unit.json!), query);

      // In pieces, several to a piece, and with what is not for this key.
      const state = {
        'commandType': 1000,
        'status': {'state': 0, 'step': 0},
      };
      final said = [
        ...printerSays(state),
        ...printerSays(const {'commandType': 1}, key: _otherKey),
        ...printerSays(const [
          {'commandType': 1133, 'light': 0},
          {'no': 'commandType'},
        ]),
      ];
      sessions.single
        ..say(2, said.sublist(0, 40))
        ..say(2, said.sublist(40))
        // A message on the command channel is one all the same.
        ..say(0, printerSays(const {'commandType': 9}));
      await pumpEventQueue();
      expect(heard, [
        state,
        {'commandType': 1133, 'light': 0},
        {'commandType': 9},
      ]);

      await link.close();
      expect(link.isOpen, isFalse);
      expect(sessions.single.isOpen, isFalse);
    });

    test('a session the printer ended, or an old one, gives way to a new '
        'one', () async {
      if (skipUnlessRust()) return;
      final sessions = <_Session>[];
      var now = DateTime(2026);
      final heard = <E1Message>[];
      final link = await E1LocalLink.open(
        heard.add,
        printer: local,
        open: (_, {lastAddress}) async {
          sessions.add(_Session('192.168.1.7'));
          return sessions.last;
        },
        now: () => now,
      );
      const query = {'commandType': 1027, 'value': 0};
      await link.send(query);
      expect(sessions, hasLength(1));

      // Too old for its answer to come back before the printer ends it.
      now = now.add(const Duration(seconds: 9));
      await link.send(query);
      expect(sessions, hasLength(2));
      expect(sessions.first.isOpen, isFalse);

      sessions.last.close();
      await link.send(query);
      expect(sessions, hasLength(3));
      expect(sessions.map((s) => s.sent.length), [1, 1, 1]);
      // What an ended session says late is not heard twice over.
      sessions.last.say(2, printerSays(const {'commandType': 1000}));
      await pumpEventQueue();
      expect(heard, hasLength(1));
      await link.close();
    });

    test('two sent at once share the new session', () async {
      if (skipUnlessRust()) return;
      final sessions = <_Session>[];
      var now = DateTime(2026);
      final link = await E1LocalLink.open(
        (_) {},
        printer: local,
        open: (_, {lastAddress}) async {
          await Future<void>.delayed(Duration.zero);
          sessions.add(_Session('192.168.1.7'));
          return sessions.last;
        },
        now: () => now,
      );
      now = now.add(const Duration(seconds: 9));
      // The status query on its timer, and a command.
      await Future.wait([
        link.send(const {'commandType': 1027, 'value': 0}),
        link.send(const {'commandType': 1188, 'value': 1}),
      ]);
      expect(sessions, hasLength(2));
      expect(sessions.last.sent, hasLength(2));
      await link.close();
      expect(sessions.where((s) => s.isOpen), isEmpty);
    });

    test('a printer that has left the network closes the link', () async {
      if (skipUnlessRust()) return;
      var there = true;
      var now = DateTime(2026);
      final link = await E1LocalLink.open(
        (_) {},
        printer: local,
        open: (_, {lastAddress}) async => there
            ? _Session('192.168.1.7')
            : throw const PpppException('It did not answer on this network.'),
        now: () => now = now.add(const Duration(seconds: 20)),
      );
      there = false;
      // Past the age a session is still sent on.
      expect(link.isOpen, isTrue);
      await Future<void>.delayed(Duration.zero);
      await expectLater(
        link.send(const {'commandType': 1027}),
        throwsA(isA<PpppException>()),
      );
      // So that whoever has it goes another way next.
      expect(link.isOpen, isFalse);
    });

    test('without its key or its id the network is not even tried', () async {
      for (final printer in [
        const EufyDevice(stationSn: 'ST-001', secretKey: _key),
        const EufyDevice(stationSn: 'ST-001', p2pDid: 'USPRAKM-012345-ABCDE'),
      ]) {
        await expectLater(
          E1LocalLink.open(
            (_) {},
            printer: printer,
            open: (_, {lastAddress}) => fail('not to be tried'),
          ),
          throwsA(isA<UvPrinterException>()),
        );
      }
    });
  });

  group('which way', () {
    final cloud = _Way(UvRoute.cloud);
    final local = _Way(UvRoute.local);

    test('its own network when it is there', () async {
      final link = await openE1Link(
        local: () async => local,
        cloud: () => fail('the cloud is not asked'),
      );
      expect(link.route, UvRoute.local);
    });

    test('the cloud when it is not, or was never stored', () async {
      for (final way in <Future<E1Link> Function()?>[
        () async => throw const PpppException('It did not answer.'),
        null,
      ]) {
        final link = await openE1Link(local: way, cloud: () async => cloud);
        expect(link.route, UvRoute.cloud);
      }
    });

    test('and the cloud\'s reason when neither', () async {
      await expectLater(
        openE1Link(
          local: () async => throw const PpppException('It did not answer.'),
          cloud: () async =>
              throw const UvPrinterException('No way to the broker.'),
        ),
        throwsA(
          isA<UvPrinterException>().having(
            (e) => e.message,
            'message',
            'No way to the broker.',
          ),
        ),
      );
    });
  });

  group('looking for it on this network', () {
    late EufyCredentialStore store;
    final asked = <(String, String?)>[];
    InternetAddress? at;

    Future<bool> look() => isE1Nearby(
      'ST-001',
      store: store,
      find: (id, {lastAddress}) async {
        asked.add((id, lastAddress));
        return at;
      },
    );

    setUp(() {
      store = EufyCredentialStore(InMemorySettingsStore());
      asked.clear();
      at = null;
    });

    test('where it was found is where it is looked for next', () async {
      await store.saveDevice(
        const EufyDevice(
          stationSn: 'ST-001',
          p2pDid: 'P2P',
          address: '192.168.1.7',
        ),
      );
      expect(await look(), isFalse);
      at = InternetAddress('192.168.1.99');
      expect(await look(), isTrue);
      at = null;
      expect(await look(), isFalse);
      expect(asked, [
        ('P2P', '192.168.1.7'),
        ('P2P', '192.168.1.7'),
        ('P2P', '192.168.1.99'),
      ]);
    });

    test('no other network is searched', () async {
      await store.saveDevice(
        const EufyDevice(
          stationSn: 'ST-001',
          p2pDid: 'P2P',
          address: '203.0.113.7',
        ),
      );
      await look();
      expect(asked, [('P2P', null)]);
    });

    test('one that is forgotten, or has no P2P id, is not', () async {
      at = InternetAddress('192.168.1.99');
      expect(await look(), isFalse);
      await store.saveDevice(_printer);
      expect(await look(), isFalse);
      expect(asked, isEmpty);
    });
  });
}
