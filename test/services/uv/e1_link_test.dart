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
import 'package:liberated_bread_mobile/services/mqtt_session.dart';
import 'package:liberated_bread_mobile/services/uv/e1_link.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';
import 'package:liberated_bread_mobile/src/rust/api/eufy_api.dart';

import '../../fakes/fake_spec_codec.dart';
import '../../fakes/in_memory_settings_store.dart';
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
class _Broker implements MqttSocket {
  final _out = StreamController<Uint8List>();
  final written = <List<int>>[];

  @override
  Stream<Uint8List> get incoming => _out.stream;

  @override
  void add(List<int> bytes) {
    written.add(bytes);
    switch (bytes.first >> 4) {
      case 1:
        _out.add(Uint8List.fromList([0x20, 2, 0, 0]));
      case 8:
        _out.add(Uint8List.fromList([0x90, 3, bytes[2], bytes[3], 0]));
    }
  }

  void send(List<int> bytes) => _out.add(Uint8List.fromList(bytes));

  @override
  Future<void> close() async => unawaited(_out.close());

  String get text => written.map(latin1.decode).join('\n');
}

void main() {
  final codec = FakeSpecCodec();
  late bool native;
  setUpAll(() async => native = await initHostRustLib());

  test('it signs in, listens where the printer speaks, and is heard', () async {
    if (!native) return markTestSkipped('no host Rust library');
    final broker = _Broker();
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
    expect(broker.text, contains('eufy_42'));
    expect(
      broker.text,
      matches(RegExp(r'pc_macos_AnkerMakeStudio_direct_42_[0-9a-f]{12}_\d+')),
    );
    for (final topic in [
      '/phone/maker/ST-001/notice',
      '/phone/maker/ST-001/command/reply',
      '/phone/maker/ST-001/query/reply',
      '/phone/maker/ST-001/change_notice',
      '/phone/user/42/change_notice',
    ]) {
      expect(broker.text, contains(topic));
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
