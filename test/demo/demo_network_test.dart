// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Demo mode's promise is that nothing leaves the machine. Each test that
// proves it has a real server listening, so that what it shows is a refusal
// and not a network that happens to have nobody on it.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:liberated_bread_mobile/core/network_overrides.dart';
import 'package:liberated_bread_mobile/demo/demo_network.dart';
import 'package:liberated_bread_mobile/services/datagram_bind.dart';

/// Documentation addresses (RFC 5737), as the demo's own devices have.
const _bulb = '192.0.2.44';
const _nobody = '192.0.2.200';

void main() {
  tearDown(DemoNetwork.uninstall);

  DemoNetwork install([DemoDevice device = const DemoDevice()]) =>
      DemoNetwork({_bulb: device})..install();

  final isRefusal = isA<DemoNetworkException>().having(
    (e) => e.message,
    'message',
    'Not available in demo mode.',
  );

  group('nothing leaves the machine', () {
    late ServerSocket outside;
    late List<Socket> visitors;

    setUp(() async {
      visitors = [];
      outside = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      outside.listen(visitors.add);
    });
    tearDown(() async {
      expect(visitors, isEmpty, reason: 'a connection got out');
      await outside.close();
    });

    test('by TCP', () async {
      final network = install();
      await expectLater(
        Socket.connect('127.0.0.1', outside.port),
        throwsA(isRefusal),
      );
      await expectLater(
        Socket.connect(outside.address, outside.port),
        throwsA(isRefusal),
      );
      expect(network.refused, {'127.0.0.1'});
    });

    test('by HTTP, with or without a proxy', () async {
      install();
      final client = http.Client();
      addTearDown(client.close);
      for (final scheme in ['http', 'https']) {
        await expectLater(
          client.get(Uri.parse('$scheme://127.0.0.1:${outside.port}/')),
          throwsA(isRefusal),
        );
      }
      final proxied = HttpClient()
        ..findProxy = (_) => 'PROXY 127.0.0.1:${outside.port}';
      addTearDown(proxied.close);
      await expectLater(
        proxied.getUrl(Uri.parse('http://example.com/')),
        throwsA(isRefusal),
      );
    });

    test('by WebSocket', () async {
      install();
      await expectLater(
        WebSocket.connect('ws://127.0.0.1:${outside.port}/'),
        throwsA(isRefusal),
      );
    });

    test('by TLS that is not HTTP', () async {
      install();
      await expectLater(
        connectSecureSocket('127.0.0.1', outside.port),
        throwsA(isRefusal),
      );
      await expectLater(
        connectSecureSocket(_bulb, 8883),
        throwsA(isRefusal),
        reason: 'no simulated device speaks it, and a real one would be asked',
      );
    });

    test('by a name lookup', () async {
      install();
      await expectLater(lookUpHost('example.com'), throwsA(isRefusal));
    });

    test('by UDP, where the socket says so as a real one would', () async {
      final heard = <Datagram?>[];
      final listener = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(listener.close);
      listener.listen((_) => heard.add(listener.receive()));

      install();
      final socket = await bindDatagramSocket(InternetAddress.anyIPv4, 0);
      final sent = socket.send(
        [1],
        InternetAddress.loopbackIPv4,
        listener.port,
      );
      expect(sent, 0);
      await expectLater(socket, emitsInOrder([emitsError(isRefusal)]));
      expect(socket.send([1], InternetAddress(_bulb), 1), 0);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(heard.nonNulls, isEmpty);
    });
  });

  group('a simulated device', () {
    test('has a real connection to it on a port it has open', () async {
      install(
        DemoDevice(
          tcp: {
            9999: (connection) => connection.listen(
              (bytes) => connection.add([...bytes.reversed]),
              onDone: connection.destroy,
            ),
          },
        ),
      );
      final socket = await Socket.connect(_bulb, 9999);
      socket.add([1, 2, 3]);
      expect(await socket.first, [3, 2, 1]);
      await socket.close();
    });

    test('refuses a port it does not have open, as a real one does', () async {
      final network = install();
      await expectLater(
        Socket.connect(_bulb, 80),
        throwsA(isA<SocketException>()),
      );
      expect(network.refused, isEmpty, reason: 'it is there; the port is not');
      await expectLater(
        Socket.connect(_nobody, 80),
        throwsA(isRefusal),
        reason: 'and nothing at all is there',
      );
      expect(network.refused, {_nobody});
    });

    test('answers HTTP, on a connection that is kept', () async {
      final connections = <HttpConnectionInfo?>[];
      install(
        DemoDevice(
          tcp: {
            8060: demoHttpPort((request) async {
              connections.add(request.connectionInfo);
              if (request.uri.path == '/nothing') return null;
              return '${request.method} ${request.uri.path} '
                  '${await utf8.decodeStream(request)}';
            }),
          },
        ),
      );
      final client = http.Client();
      addTearDown(client.close);
      final url = Uri.parse('http://$_bulb:8060/keypress/Home');
      expect((await client.get(url)).body, 'GET /keypress/Home ');
      expect((await client.post(url, body: 'x')).body, 'POST /keypress/Home x');
      expect(
        (await client.get(url.replace(path: '/nothing'))).statusCode,
        HttpStatus.notFound,
      );
      expect(connections.map((c) => c?.remotePort).toSet(), hasLength(1));
    });

    test('answers UDP from the address and port that were asked', () async {
      install(
        DemoDevice(
          udp: {
            56700: (datagram) => [
              datagram,
              [...datagram, 9],
            ],
          },
        ),
      );
      final socket = await bindDatagramSocket(InternetAddress.anyIPv4, 0);
      addTearDown(socket.close);
      final asked = InternetAddress(_bulb);
      expect(socket.send([7], asked, 56700), 1);
      expect(socket.send([7], asked, 1), 1, reason: 'lost, like any datagram');
      await expectLater(
        socket,
        emitsInOrder([RawSocketEvent.read, RawSocketEvent.read]),
      );
      final replies = [socket.receive()!, socket.receive()!];
      expect(
        [for (final r in replies) r.data],
        [
          Uint8List.fromList([7]),
          Uint8List.fromList([7, 9]),
        ],
      );
      expect({for (final r in replies) r.address}, {asked});
      expect({for (final r in replies) r.port}, {56700});
      expect(socket.receive(), isNull);
    });
  });

  test(
    'a desktop program is still reached over its own socket',
    () async {
      // How a Linux app asks for a location, or anything else on D-Bus.
      final folder = await Directory.systemTemp.createTemp('demo-unix-');
      addTearDown(() => folder.delete(recursive: true));
      final path = InternetAddress(
        '${folder.path}/bus',
        type: InternetAddressType.unix,
      );
      final bus = await ServerSocket.bind(path, 0);
      addTearDown(bus.close);
      bus.listen((connection) {
        connection.add([42]);
        connection.close();
      });

      install();
      final socket = await Socket.connect(path, 0);
      addTearDown(socket.destroy);
      expect(await socket.first, [42]);
    },
    skip: Platform.isWindows ? 'no Unix sockets' : false,
  );
}
