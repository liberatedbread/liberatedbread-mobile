// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Dohm Connect's conversation against a scripted machine. What a line
// means is Rust's to say and is used here for real; the lines are the spec's.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/ble_reply_queue.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/dohm_ble_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';

import '../fakes/scripted_ble_service.dart';
import '../helpers/host_rust_lib.dart';
import '../helpers/until.dart';
import '../helpers/vendored_spec.dart';

const _svc = DohmBleService.serviceUuid;
const _char = DohmBleService.channelUuid;

void main() {
  late DeviceSpecDto spec;
  late String yaml;
  setUpAll(() async {
    if (!await initHostRustLib()) return;
    yaml = await vendoredSpec('yogasleep-dohm-connect.yaml');
    spec = await RealSpecCodec().loadDeviceSpec(yaml);
  });

  late ScriptedBleService radio;
  late DohmBleService ble;
  late Map<String, String> replies;
  List<String> sent() => [for (final w in radio.writes) ascii.decode(w.value)];

  setUp(() {
    if (skipUnlessRust()) return;
    radio = ScriptedBleService();
    replies = {
      r'i$': r'I,00532A$',
      r'm,00532A$': r'M,1$',
      r's,00532A$': r'S,02$',
    };
    radio.onWrite = (char, value) {
      final reply = replies[ascii.decode(value)];
      if (reply != null) radio.notify(_char, ascii.encode(reply));
    };
    ble = DohmBleService(
      radio,
      replyTimeout: const Duration(milliseconds: 60),
      idTimeout: const Duration(milliseconds: 30),
    );
  });

  /// For a test about anything but silence: its reply clock must not race CI.
  void bePatient() => ble = DohmBleService(
    radio,
    replyTimeout: const Duration(hours: 1),
    idTimeout: const Duration(hours: 1),
  );

  EntityActionDto action(String command) => spec.entities
      .expand((e) => [...e.actions, ?e.poll])
      .firstWhere((a) => a.commandName == command);

  /// The bytes of a command. This crosses into Rust, so it finishes in its
  /// own time and not in any number of turns of the event queue.
  Future<List<int>> wire(
    String command, [
    Map<String, double> values = const {},
  ]) => RealSpecCodec().encodeCommand(
    specYaml: yaml,
    serviceUuid: action(command).serviceUuid,
    charUuid: action(command).characteristicUuid,
    commandName: command,
    params: {
      ...action(command).fixedParams,
      if (values.isNotEmpty)
        action(command).userParams.single: values.values.single,
    },
  );

  Future<void> write(List<int> bytes) =>
      ble.writeCharacteristic('d', _svc, _char, bytes);

  Future<void> send(String command, [Map<String, double> values = const {}]) =>
      wire(command, values).then(write);

  /// Until the machine has been sent [line]. A test whose point is the order
  /// of things must not guess how long the first of them takes.
  Future<void> untilSent(String line) =>
      until(() => sent().contains(line), what: '$line being sent');

  test('the spec and the layer mean the same characteristic', () {
    if (!hostRustLibLoaded) return;
    expect(action('power_on').serviceUuid, _svc);
    expect(action('power_on').characteristicUuid, _char);
  });

  test('the ID is learned once and every command carries it', () async {
    if (!hostRustLibLoaded) return;
    replies[r'M,00532A,1$'] = r'OK$';
    replies[r'S,00532A,3$'] = r'OK$';
    await send('power_on');
    await send('set_speed', {'speed': 3});
    expect(sent(), [r'i$', r'M,00532A,1$', r'S,00532A,3$']);
  });

  test('a refusal and a silence are each said to be one', () async {
    if (!hostRustLibLoaded) return;
    replies[r'M,00532A,1$'] = r'Failed 03$';
    await expectLater(
      send('power_on'),
      throwsA(
        isA<DeviceReplyException>().having(
          (e) => e.message,
          'message',
          contains('did not accept'),
        ),
      ),
    );
    await expectLater(
      send('power_off'),
      throwsA(
        isA<DeviceReplyException>().having(
          (e) => e.message,
          'message',
          contains('did not answer'),
        ),
      ),
    );
  });

  test('a machine that never says its ID is sent nothing else', () async {
    if (!hostRustLibLoaded) return;
    replies.clear();
    await expectLater(send('power_on'), throwsA(isA<DeviceReplyException>()));
    expect(sent(), [r'i$', r'i$', r'i$']);
  });

  test('a line in pieces is one reply, and subscribers get it whole', () async {
    if (!hostRustLibLoaded) return;
    final heard = <String>[];
    final listening = ble
        .subscribeCharacteristic('d', _svc, _char)
        .listen((line) => heard.add(ascii.decode(line)));
    replies.remove(r'm,00532A$');
    radio.onWrite = (char, value) {
      final line = ascii.decode(value);
      if (line == r'i$') radio.notify(_char, ascii.encode(r'I,00532A$'));
      if (line == r'm,00532A$') {
        radio.notify(_char, ascii.encode('M,'));
        radio.notify(_char, ascii.encode(r'0$'));
      }
    };
    await send('get_power');
    await pumpEventQueue();
    expect(heard, [r'I,00532A$', r'M,0$']);
    await listening.cancel();
    // A card that opens later has the state at once.
    expect(
      await ble
          .subscribeCharacteristic('d', _svc, _char)
          .map(ascii.decode)
          .take(2)
          .toList(),
      contains(r'M,0$'),
    );
  });

  test('off goes ahead of what waits, and drops what was waiting', () async {
    if (!hostRustLibLoaded) return;
    bePatient();
    replies[r'M,00532A,1$'] = r'OK$';
    replies[r'M,00532A,0$'] = r'OK$';
    await send('power_on');
    radio.writes.clear();
    replies.remove(r's,00532A$');
    // Encoded first, so that the three are handed over in this order and
    // nothing but the queue decides which goes out when.
    final getSpeed = await wire('get_speed');
    final setSpeed = await wire('set_speed', {'speed': 9});
    final powerOff = await wire('power_off');
    final reading = write(getSpeed);
    final louder = write(setSpeed);
    unawaited(reading.catchError((Object _) {}));
    unawaited(louder.catchError((Object _) {}));
    await untilSent(r's,00532A$');
    await write(powerOff);
    expect(sent(), [r's,00532A$', r'M,00532A,0$']);
    await expectLater(louder, throwsA(isA<DeviceReplyException>()));
    await expectLater(reading, throwsA(isA<DeviceReplyException>()));
  });

  test(
    'a dropped link fails what waits, and the next one asks again',
    () async {
      if (!hostRustLibLoaded) return;
      bePatient();
      replies.remove(r'm,00532A$');
      final reading = write(await wire('get_power'));
      final dropped = expectLater(
        reading,
        throwsA(isA<BleLinkDroppedException>()),
      );
      // The drop must find the question already asked: one that goes out
      // after it would only time out.
      await untilSent(r'm,00532A$');
      radio.drop();
      await dropped;
      radio.writes.clear();
      replies[r'm,00532A$'] = r'M,1$';
      await send('get_power');
      expect(sent(), [r'i$', r'm,00532A$']);
    },
  );

  test('other services pass through', () async {
    if (!hostRustLibLoaded) return;
    await ble.writeCharacteristic('d', 'svc', 'chr', [1]);
    await ble.writeCharacteristicPackets('d', 'svc', 'chr', [
      [2],
      [3],
    ]);
    expect(radio.writes.map((w) => w.value), [
      [1],
      [2],
      [3],
    ]);
  });
}
