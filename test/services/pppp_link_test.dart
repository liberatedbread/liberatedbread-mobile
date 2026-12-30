// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A PPPP session over real sockets, with a stand-in for the device on this
// same machine. The bytes themselves are `rust/src/protocol/pppp.rs`'s to test.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/pppp_link.dart';
import 'package:liberated_bread_mobile/src/rust/api/pppp_api.dart';

import '../helpers/captured_log.dart';
import '../helpers/host_rust_lib.dart';

/// `ABCDEF-012345-WXYZ`, as it is on the wire.
final _id = [
  ...ascii.encode('ABCDEF'), 0, 0, //
  0, 0, 0x30, 0x39, //
  ...ascii.encode('WXYZ'), 0, 0, 0, 0,
];

List<int> _packet(int kind, List<int> body) => [
  0xF1,
  kind,
  body.length >> 8,
  body.length & 0xFF,
  ...body,
];

/// Answers a search as [_id], and says back whatever it is sent.
class _Device {
  final RawDatagramSocket socket;

  /// Whether it answers a search, and whether it goes on to be ready.
  final bool answers;
  final bool opens;
  final got = <int>[];

  _Device._(this.socket, {required this.answers, required this.opens}) {
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      final Datagram(:data, :address, :port) = datagram;
      void say(int kind, [List<int> body = const []]) =>
          socket.send(_packet(kind, body), address, port);
      got.add(data[1]);
      switch (data[1]) {
        case 0x30 when answers:
          say(0x41, _id);
        case 0x42 when opens:
          say(0x42, _id);
        case 0xD0:
          final body = Uint8List.sublistView(data, 4);
          say(0xD1, [0xD1, body[1], 0, 1, body[2], body[3]]);
          say(0xD0, body);
      }
    });
  }

  static Future<_Device> start({
    bool answers = true,
    bool opens = true,
  }) async => _Device._(
    await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0),
    answers: answers,
    opens: opens,
  );
}

void main() {
  late bool native;
  setUpAll(() async => native = await initHostRustLib());

  Future<PpppLink> open(_Device device) => PpppLink.open(
    'ABCDEF-012345-WXYZ',
    broadcast: '127.0.0.1',
    port: device.socket.port,
    within: const Duration(milliseconds: 1200),
  );

  test('it finds the device, opens a session and carries data', () async {
    if (!native) return markTestSkipped('no host Rust library');
    final device = await _Device.start();
    addTearDown(device.socket.close);
    final link = await open(device);
    expect(link.address, InternetAddress.loopbackIPv4);

    final heard = link.data.first;
    link.send(2, utf8.encode('hello'));
    final data = await heard.timeout(const Duration(seconds: 5));
    expect((data.channel, utf8.decode(data.bytes)), (2, 'hello'));

    final ended = link.data.drain<void>();
    link
      ..close()
      ..close();
    await ended;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(device.got.last, 0xF0, reason: 'the device is told');
  });

  test('finding it opens no session', () async {
    if (!native) return markTestSkipped('no host Rust library');
    for (final (answers, address) in [
      (true, InternetAddress.loopbackIPv4),
      (false, null),
    ]) {
      final device = await _Device.start(answers: answers);
      addTearDown(device.socket.close);
      expect(
        await PpppLink.find(
          'ABCDEF-012345-WXYZ',
          broadcast: '127.0.0.1',
          port: device.socket.port,
          within: const Duration(milliseconds: 1200),
        ),
        address,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(device.got, contains(0x30));
      expect(device.got, isNot(contains(0x42)));
    }
  });

  test(
    'it is found where it was last, when a broadcast gets nowhere',
    () async {
      if (!native) return markTestSkipped('no host Rust library');
      final device = await _Device.start();
      addTearDown(device.socket.close);
      expect(
        await PpppLink.find(
          'ABCDEF-012345-WXYZ',
          // Nobody is there: it is kept for documentation.
          broadcast: '192.0.2.255',
          lastAddress: '127.0.0.1',
          port: device.socket.port,
        ),
        InternetAddress.loopbackIPv4,
      );
    },
  );

  test('it says whether the device was there at all', () async {
    if (!native) return markTestSkipped('no host Rust library');
    for (final (answers, address) in [
      (true, InternetAddress.loopbackIPv4),
      (false, null),
    ]) {
      final device = await _Device.start(answers: answers, opens: false);
      addTearDown(device.socket.close);
      await expectLater(
        open(device),
        throwsA(
          isA<PpppException>().having((e) => e.address, 'address', address),
        ),
      );
    }
  });

  test(
    'it searches from the port it searches on, unless that is taken',
    () async {
      if (!native) return markTestSkipped('no host Rust library');
      for (final taken in [false, true]) {
        final asked = <(int, bool)>[];
        await PpppLink.find(
          'ABCDEF-012345-WXYZ',
          broadcast: '127.0.0.1',
          within: const Duration(milliseconds: 20),
          bind:
              (host, port, {reuseAddress = true, reusePort = false, ttl = 1}) {
                asked.add((port, reuseAddress));
                if (taken && port != 0) throw const SocketException('in use');
                // Not the real one: another program may have it.
                return RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
              },
        );
        expect(asked.first, (32108, false));
        expect(asked.skip(1).map((a) => a.$1), taken ? [0] : isEmpty);
      }
    },
  );

  test('it searches each network, and the one that means them all', () {
    if (!native) return markTestSkipped('no host Rust library');
    expect(
      PpppLink.searchAddresses([
        '10.69.255.255',
        '255.255.255.255',
        '192.168.1.255',
      ]).map((a) => a.address),
      ['255.255.255.255', '10.69.255.255', '192.168.1.255'],
    );
    // Whatever this machine is on, they are addresses.
    expect(
      PpppLink.searchAddresses(lanBroadcastAddresses()).first.address,
      '255.255.255.255',
    );
  });

  test('the log says how a search went, and not whose device it is', () async {
    if (!native) return markTestSkipped('no host Rust library');
    final device = await _Device.start();
    addTearDown(device.socket.close);
    final logged = captureLog();
    (await open(device)).close();
    for (final step in [
      'searching from',
      'found at 127.0.0.1',
      'session open',
    ]) {
      expect(logged.text, contains(step));
    }

    logged.clear();
    // One that is there, and is another.
    await PpppLink.find(
      'OTHERS-000001-ABCDE',
      broadcast: '127.0.0.1',
      port: device.socket.port,
      within: const Duration(milliseconds: 700),
    );
    expect('which is not it'.allMatches(logged.text), hasLength(1));
    expect(logged.text, contains('24 bytes, f1 41'));
    expect(logged.text, contains('not found; 2 datagrams sent, 0 refused'));
    expect(logged.text, contains('OTHERS-…'));
    expect(logged.text, isNot(contains('000001')));
  });
}
