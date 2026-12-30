// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/wake_on_lan_service.dart';

import '../fakes/fake_datagram_socket.dart';

void main() {
  const address = [0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6];

  test('the packet is six FF bytes and the address sixteen times', () {
    expect(wakePacket('a1:b2:c3:d4:e5:f6'), [
      ...List.filled(6, 0xFF),
      for (var i = 0; i < 16; i++) ...address,
    ]);
  });

  test('an address is read however it is written, and nothing else is', () {
    for (final typed in [
      'A1:B2:C3:D4:E5:F6',
      'a1-b2-c3-d4-e5-f6',
      ' a1b2.c3d4.e5f6 ',
      'A1B2C3D4E5F6',
    ]) {
      expect(parseWakeMac(typed), 'A1B2C3D4E5F6', reason: typed);
    }
    for (final typed in [
      '',
      'A1:B2:C3:D4:E5',
      'A1:B2:C3:D4:E5:F6:00',
      'G1:B2:C3:D4:E5:F6',
      '192.168.1.20',
      '00:00:00:00:00:00',
    ]) {
      expect(parseWakeMac(typed), isNull, reason: typed);
    }
    expect(() => wakePacket('nonsense'), throwsFormatException);
  });

  test('only a TV whose spec says so is woken', () {
    bool wakes(String? category, String? yaml) =>
        wakesOverLan(category: category, specYaml: yaml);
    expect(wakes('tv', 'on is Wake-on-LAN to its MAC'), isTrue);
    expect(wakes('tv', 'on is Wake on\n LAN'), isFalse);
    expect(wakes('tv', 'POST /keypress/PowerOn'), isFalse);
    expect(wakes('light', 'on is Wake-on-LAN'), isFalse);
    expect(wakes(null, 'on is Wake-on-LAN'), isFalse);
    expect(wakes('tv', null), isFalse);
  });

  group('wake', () {
    late List<FakeDatagramSocket> sockets;
    WakeOnLanClient client({bool Function(InternetAddress, int)? refuse}) {
      sockets = [];
      return WakeOnLanClient(
        bind: () async {
          final socket = FakeDatagramSocket(refuse: refuse);
          sockets.add(socket);
          return socket;
        },
      );
    }

    test('goes to everyone and to where the device was', () async {
      await client().wake('A1B2C3D4E5F6', lastHost: '192.168.7.20');
      final sent = [for (final socket in sockets) ...socket.sent];
      expect(sent.map((d) => d.address.address).toSet(), {
        '255.255.255.255',
        '192.168.7.255',
        '192.168.7.20',
      });
      expect(sent, hasLength(9));
      expect(sent.map((d) => d.port).toSet(), {9});
      expect(sent.first.data, wakePacket('A1B2C3D4E5F6'));
      expect(sockets.every((s) => s.closed && s.broadcastEnabled), isTrue);
    });

    test('a refused broadcast does not cost the others', () async {
      await client(
        refuse: (to, _) => to.address == '255.255.255.255',
      ).wake('A1B2C3D4E5F6', lastHost: '192.168.7.20');
      expect(sockets.last.sent, hasLength(3));
    });

    test('a send refused everywhere is an error', () async {
      await expectLater(
        client(
          refuse: (_, _) => true,
        ).wake('A1B2C3D4E5F6', lastHost: 'tv.local'),
        throwsA(isA<SocketException>()),
      );
      expect(sockets.every((s) => s.closed), isTrue);
    });
  });
}
