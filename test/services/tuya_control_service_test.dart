// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Tuya control client against a fake device on loopback, with the
// vendored gas sensor's own spec. The device's frames were made by tinytuya
// with this key and are the ones the Rust tests use.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/services/lan_session.dart';
import 'package:liberated_bread_mobile/services/tuya_control_service.dart';

import '../helpers/host_rust_lib.dart';

const _key = '0123456789abcdef';
const _id = 'bf0000000000000000test';
const _query = 0x0a;
const _control = 0x07;

const _answer =
    '000055aa000000010000000a0000005c000000001dd89c1281a1deb692d9e15dfe1c332c'
    '803323d25106c0186d200083db41345fca5ec6400948d11b02dcde556b13bdec276620cd'
    'e59337b6c0f07551142b94356238557db5ce1b96671a69b68369a88d6c301cc20000aa55';
const _push =
    '000055aa00000000000000080000004b00000000332e330000000000000000000000001d'
    'd89c1281a1deb692d9e15dfe1c332c65c9ac1c664d0f9696192c834d367bb603000aeb4f'
    'f51d29188f82e4a162a1f6663fbeb30000aa55';
const _ack = '000055aa00000002000000070000000c0000000018cfc5da0000aa55';

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

/// A device: notes the command word of each frame and says what [answers]
/// holds for it, or hangs up on one it holds nothing for.
class _Device {
  final ServerSocket _server;
  final Map<int, List<String>> answers;
  final heard = <int>[];

  _Device(this._server, this.answers) {
    _server.listen((socket) {
      socket.listen((data) {
        final view = ByteData.sublistView(data);
        for (var at = 0; at + 16 <= data.length;) {
          final command = view.getUint32(at + 8);
          at += 16 + view.getUint32(at + 12);
          heard.add(command);
          final answer = answers[command];
          if (answer == null) {
            socket.destroy();
            return;
          }
          for (final frame in answer) {
            socket.add(_bytes(frame));
          }
        }
      }, onError: (Object _) {});
    });
  }

  static Future<_Device> start(Map<int, List<String>> answers) async => _Device(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    answers,
  );

  int get port => _server.port;
  Future<void> stop() => _server.close();
}

LanSessionTarget _target({
  String key = _key,
  Map<String, String> txt = const {'gwId': _id, 'version': '3.3'},
}) => LanSessionTarget(
  host: '127.0.0.1',
  txt: txt,
  specYaml: File(
    'vendor/protocol-specs/device-specs/devices/tuya-wifi-gas-sensor.yaml',
  ).readAsStringSync(),
  credentials: {if (key.isNotEmpty) 'local_key': key},
);

Matcher _says(String text) => throwsA(
  isA<LanSessionException>().having(
    (e) => e.message,
    'message',
    contains(text),
  ),
);

Future<void> main() async {
  final rustLoaded = await initHostRustLib();

  group('TuyaControl', () {
    Future<LanSession> open(_Device device, {String key = _key}) =>
        TuyaControl.open(
          _target(key: key),
          port: device.port,
          timeout: const Duration(milliseconds: 600),
        );

    test('reads, and does not ask again while the reading is fresh', () async {
      final device = await _Device.start({
        _query: [_answer],
      });
      addTearDown(device.stop);
      final session = await open(device);
      addTearDown(session.close);
      final state = await session.state();
      expect(state['dps.2'], 'normal');
      expect(state['dps.5'], '12');
      await session.state();
      expect(device.heard, [_query]);
    });

    test('a write is done when the device says so, and is read back', () async {
      final device = await _Device.start({
        _query: [_answer],
        _control: [_push, _ack],
      });
      addTearDown(device.stop);
      final session = await open(device);
      addTearDown(session.close);
      await session.send('muffle_alarm', const {});
      await session.state();
      expect(device.heard, [_control, _query]);
    });

    test('a write nothing answers is not called done', () async {
      final device = await _Device.start({_control: const []});
      addTearDown(device.stop);
      final session = await open(device);
      addTearDown(session.close);
      await expectLater(
        session.send('self_test', const {}),
        _says('did not say whether'),
      );
    });

    test('a value outside the spec never leaves', () async {
      final device = await _Device.start({_control: const []});
      addTearDown(device.stop);
      final session = await open(device);
      addTearDown(session.close);
      await expectLater(
        session.send('set_alarm_duration', const {'duration': '9999'}),
        _says('Not sent'),
      );
      expect(device.heard, isEmpty);
    });

    test('a wrong key is said, by an unreadable answer or a hang-up', () async {
      for (final answers in [
        {
          _query: [_answer],
        },
        <int, List<String>>{},
      ]) {
        final device = await _Device.start(answers);
        addTearDown(device.stop);
        final session = await open(device, key: 'fedcba9876543210');
        await expectLater(
          session.state(),
          throwsA(
            isA<LanSessionKeyException>().having(
              (e) => e.message,
              'message',
              isNot(contains('fedcba')),
            ),
          ),
        );
        expect(session.isOpen, isFalse);
      }
    });

    test('says what is missing before it connects', () async {
      await expectLater(TuyaControl.open(_target(key: '')), _says('local key'));
      await expectLater(
        TuyaControl.open(_target(txt: const {})),
        _says('Scan for devices'),
      );
      await expectLater(
        TuyaControl.open(_target(txt: const {'gwId': _id, 'version': '3.5'})),
        _says('3.5'),
      );
    });

    test('nobody at the address is said as that', () async {
      final device = await _Device.start(const {});
      final port = device.port;
      await device.stop();
      await expectLater(
        TuyaControl.open(_target(), port: port),
        throwsA(isA<DeviceUnreachable>()),
      );
    });
  }, skip: rustLoaded ? false : 'host Rust library not built');

  test('what silences a gas alarm asks first; turning it on does not', () {
    expect(tuyaWarning('muffle_alarm'), contains('gas'));
    expect(tuyaWarning('audible_alarm_off'), isNotNull);
    expect(tuyaWarning('set_alarm_duration'), isNotNull);
    expect(tuyaWarning('audible_alarm_on'), isNull);
    expect(tuyaWarning('self_test'), isNull);
    expect(tuyaWarning('something_new'), isNotNull);
  });
}
