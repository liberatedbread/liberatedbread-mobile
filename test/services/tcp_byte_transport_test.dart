// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The shared TCP transport against a real loopback socket: bytes come back,
// a silent peer times out without losing the next reply, and a peer that
// hangs up is a failure in the caller's own words.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/tcp_byte_transport.dart';

void main() {
  late ServerSocket server;

  setUp(() async {
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() => server.close());

  test('hands back bytes, and times out on a silent peer', () async {
    server.listen((socket) {
      socket.listen((request) {
        socket.add(request);
      });
    });
    final transport = SocketByteTransport('the gateway closed the socket');
    await transport.open('127.0.0.1', server.port, const Duration(seconds: 2));
    await transport.write([1, 2, 3]);
    expect(await transport.read(const Duration(seconds: 2)), [1, 2, 3]);
    await expectLater(
      transport.read(const Duration(milliseconds: 40)),
      throwsA(isA<TimeoutException>()),
    );
    // The timed-out wait carries over, so a later reply is still seen.
    await transport.write([4]);
    expect(await transport.read(const Duration(seconds: 2)), [4]);
    await transport.close();
  });

  test('a peer that hangs up is a failure', () async {
    server.listen((socket) => unawaited(socket.close()));
    final transport = SocketByteTransport('the gateway closed the socket');
    await transport.open('127.0.0.1', server.port, const Duration(seconds: 2));
    await expectLater(
      transport.read(const Duration(seconds: 2)),
      throwsA(
        isA<SocketException>().having(
          (e) => e.message,
          'message',
          'the gateway closed the socket',
        ),
      ),
    );
    await transport.close();
  });
}
