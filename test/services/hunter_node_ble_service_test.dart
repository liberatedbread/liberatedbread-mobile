// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Hunter NODE-BT's login and messages against a scripted controller. The
// packets and JSON are judged by the real Rust code, and are the spec's own
// login example (PIN 1234, challenge 98 be) and requests.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/services/ble_reply_queue.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/hunter_node_ble_service.dart';

import '../fakes/scripted_ble_service.dart';
import '../helpers/host_rust_lib.dart';

const _msg = HunterNodeBleService.messageService;
const _request = HunterNodeBleService.requestUuid;
const _response = HunterNodeBleService.responseUuid;
const _pin = HunterNodeBleService.pinUuid;

const _start = '{"Manual":{"StationNumber":1,"RunTime":60}}';
const _stop = '{"Manual":{"StopAll":true}}';
const _read = '{"Read":"Section_State"}';

BleDiscoveredCharacteristic _char(String uuid) => BleDiscoveredCharacteristic(
  uuid: uuid,
  canRead: true,
  canWrite: true,
  canNotify: true,
);

final _uart = BleDiscoveredService(
  uuid: _msg,
  characteristics: [_char(_request), _char(_response)],
);
final _controller = [
  _uart,
  BleDiscoveredService(
    uuid: HunterNodeBleService.pinService,
    characteristics: [_char(_pin)],
  ),
];

/// A controller: challenges, checks the PIN's answer, collects a request
/// until it is whole JSON and gives the reply set for it.
class _Unit {
  final ScriptedBleService radio;
  final requests = <String>[];
  final replies = <String, String>{};
  var challenges = <List<int>>[
    [0xae, 0, 0x98, 0xbe, 0, 0],
  ];
  int logins = 0;
  final _partial = <int>[];

  _Unit(this.radio) {
    radio.onWrite = (char, value) {
      if (char == _pin) return _onPin(value);
      _partial.addAll(value);
      final text = utf8.decode(_partial);
      if ('{'.allMatches(text).length != '}'.allMatches(text).length) return;
      _partial.clear();
      requests.add(text);
      final reply = replies[text];
      if (reply != null) answer(reply);
    };
  }

  void _onPin(List<int> packet) {
    if (packet[0] == 0xad) {
      logins++;
      radio.notify(
        _pin,
        challenges.length > 1 ? challenges.removeAt(0) : challenges.first,
      );
      return;
    }
    final right = packet[4] == 0x4a && packet[5] == 0xba;
    radio.notify(_pin, [0xa8, if (right) 0 else 0xad, 0, 0, 0, 0]);
  }

  /// In 20-byte notifications, ended by a NUL.
  void answer(String reply) {
    final bytes = [...utf8.encode(reply), 0];
    for (var at = 0; at < bytes.length; at += 20) {
      radio.notify(_response, bytes.skip(at).take(20).toList());
    }
  }
}

Matcher _says(String part) => throwsA(
  isA<DeviceReplyException>().having(
    (e) => e.message,
    'message',
    contains(part),
  ),
);

void main() {
  useHostRustLib();

  late ScriptedBleService radio;
  late _Unit unit;
  late HunterNodeBleService ble;
  String? pin;

  setUp(() async {
    if (skipUnlessRust()) return;
    pin = '1234';
    radio = ScriptedBleService(servicesToReturn: _controller);
    unit = _Unit(radio);
    unit.replies[_start] = '{"Status":0}';
    unit.replies[_stop] = '{"Status":0}';
    unit.replies[_read] =
        '{"State":{"ControllerState":"Idle","Padding":"long enough to split"}}';
    ble = HunterNodeBleService(
      radio,
      pinOf: (_) async => pin,
      replyTimeout: const Duration(milliseconds: 60),
    );
    await ble.discoverServices('d');
  });

  Future<void> send(String body) =>
      ble.writeCharacteristic('d', _msg, _request, utf8.encode(body));

  /// For a test about anything but silence: its reply clock must not race CI.
  Future<void> bePatient() async {
    ble = HunterNodeBleService(
      radio,
      pinOf: (_) async => pin,
      replyTimeout: const Duration(hours: 1),
    );
    await ble.discoverServices('d');
  }

  test('the PIN is proved once and requests go in 20-byte pieces', () async {
    if (!hostRustLibLoaded) return;
    await send(_start);
    await send(_stop);
    expect(unit.logins, 1);
    expect(unit.requests, [_start, _stop]);
    expect(
      radio.writes.where((w) => w.charUuid == _request),
      everyElement(
        predicate<({String deviceId, String charUuid, List<int> value})>(
          (w) => w.value.length <= 20 && !w.value.contains(0),
        ),
      ),
    );
  });

  test('a reply in pieces reaches subscribers whole', () async {
    if (!hostRustLibLoaded) return;
    final heard = <String>[];
    final listening = ble
        .subscribeCharacteristic('d', _msg, _response)
        .listen((reply) => heard.add(utf8.decode(reply)));
    await send(_read);
    await pumpEventQueue();
    expect(heard, [unit.replies[_read]]);
    await listening.cancel();
  });

  test('without a PIN nothing is written at all', () async {
    if (!hostRustLibLoaded) return;
    pin = null;
    await expectLater(send(_stop), _says('PIN'));
    pin = '12';
    await expectLater(send(_stop), _says('four digits'));
    expect(radio.writes, isEmpty);
  });

  test('a wrong PIN is not offered twice, and a new one is', () async {
    if (!hostRustLibLoaded) return;
    pin = '0000';
    await expectLater(send(_read), _says('did not accept the PIN'));
    await expectLater(send(_read), _says('did not accept the PIN'));
    expect(unit.logins, 1);
    pin = '1234';
    await send(_read);
    expect(unit.requests, [_read]);
  });

  test('a challenge that cannot be answered is asked for again', () async {
    if (!hostRustLibLoaded) return;
    unit.challenges = [
      [0xae, 0, 0, 0xbe, 0, 0],
      [0xae, 0, 0x98, 0xbe, 0, 0],
    ];
    await send(_read);
    expect(unit.logins, 2);
  });

  test('a start nobody confirmed is sent once and said to be open', () async {
    if (!hostRustLibLoaded) return;
    unit.replies.remove(_start);
    await expectLater(send(_start), _says('may be watering'));
    expect(unit.requests, [_start]);
  });

  test('a refused start says so', () async {
    if (!hostRustLibLoaded) return;
    unit.replies[_start] = '{"Status":3}';
    await expectLater(send(_start), _says('did not accept'));
  });

  test('stop overtakes a start in flight and drops the one behind', () async {
    if (!hostRustLibLoaded) return;
    await bePatient();
    await send(_read);
    unit.requests.clear();
    unit.replies.remove(_start);
    unit.replies.remove(_stop);
    final first = expectLater(send(_start), _says('told to stop'));
    final second = expectLater(send(_start), _says('told to stop'));
    await pumpEventQueue();
    var stopped = false;
    final stop = send(_stop).then((_) => stopped = true);
    await pumpEventQueue();
    expect(unit.requests, [_start, _stop]);
    // The start's own late answer is not the stop's.
    unit.answer('{"Status":0}');
    await pumpEventQueue();
    expect(stopped, isFalse);
    unit.answer('{"Status":0}');
    await stop;
    await first;
    await second;
    expect(unit.requests, [_start, _stop]);
  });

  test('a new link logs in again', () async {
    if (!hostRustLibLoaded) return;
    await send(_read);
    radio.drop();
    await send(_read);
    expect(unit.logins, 2);
  });

  test('a link lost mid-request fails it', () async {
    if (!hostRustLibLoaded) return;
    await bePatient();
    unit.replies.remove(_read);
    final failed = expectLater(
      send(_read),
      throwsA(isA<BleLinkDroppedException>()),
    );
    await pumpEventQueue();
    radio.drop();
    await failed;
  });

  test('nothing else is written to a controller', () async {
    if (!hostRustLibLoaded) return;
    await expectLater(send('{"HunterCustom":{}}'), _says('not a request'));
    await expectLater(
      ble.writeCharacteristic('d', HunterNodeBleService.pinService, _pin, [1]),
      throwsA(isA<DeviceReplyException>()),
    );
    expect(radio.writes, isEmpty);
  });

  test('another UART device keeps its UART, and gets no watering', () async {
    if (!hostRustLibLoaded) return;
    final other = ScriptedBleService(servicesToReturn: [_uart]);
    final over = HunterNodeBleService(other, pinOf: (_) async => pin);
    await over.writeCharacteristic('d', _msg, _request, [1, 2]);
    await over.writeCharacteristicPackets('d', _msg, _request, [
      [0x7b, 1],
    ]);
    await expectLater(
      over.writeCharacteristic('d', _msg, _request, utf8.encode(_start)),
      _says('not a Hunter'),
    );
    expect(other.writes.map((w) => w.value), [
      [1, 2],
      [0x7b, 1],
    ]);
  });
}
