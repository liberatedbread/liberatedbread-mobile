// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/src/rust/api/device_api.dart'
    show buildLifxZonesRequest, lifxReplySequence;

import '../helpers/host_rust_lib.dart';
import 'package:liberated_bread_mobile/services/lifx_control_service.dart';

void main() {
  test('send delivers the packet twice (lossy UDP gets two shots)', () async {
    final responder = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final received = <List<int>>[];
    responder.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = responder.receive();
      if (datagram != null) received.add(datagram.data);
    });

    final client = LifxControlClient(port: responder.port);
    await client.send('127.0.0.1', Uint8List.fromList(const [1, 2, 3]));
    await Future<void>.delayed(const Duration(milliseconds: 150));

    expect(received.length, 2, reason: 'a set is sent twice');
    expect(received.first, const [1, 2, 3]);
    responder.close();
  });

  test('request returns the reply whose sequence byte matches', () async {
    final responder = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    responder.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = responder.receive();
      if (datagram == null) return;
      // Answer with a 40-byte "reply" that echoes the request's sequence in
      // the LIFX header's sequence slot (offset 23), as real firmware does.
      final reply = Uint8List(40);
      reply[23] = datagram.data[23];
      reply[0] = 0xAB; // a marker so we can prove it is our reply
      responder.send(reply, datagram.address, datagram.port);
    });

    final client = LifxControlClient(port: responder.port);
    final seq = client.nextSequence();
    final request = Uint8List(36)..[23] = seq;
    final reply = await client.request(
      '127.0.0.1',
      request,
      sequence: seq,
      timeout: const Duration(milliseconds: 500),
    );

    expect(reply, isNotNull);
    expect(reply![23], seq);
    expect(reply[0], 0xAB);
    responder.close();
  });

  test('request ignores a reply whose sequence does not match', () async {
    final responder = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    responder.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = responder.receive();
      if (datagram == null) return;
      // Reply with the WRONG sequence: a datagram meant for a different
      // request must not satisfy this one.
      final reply = Uint8List(40)..[23] = (datagram.data[23] + 1) & 0xFF;
      responder.send(reply, datagram.address, datagram.port);
    });

    final client = LifxControlClient(port: responder.port);
    final reply = await client.request(
      '127.0.0.1',
      Uint8List(36)..[23] = 9,
      sequence: 9,
      timeout: const Duration(milliseconds: 60),
      retries: 1,
    );
    expect(reply, isNull);
    responder.close();
  });

  test('request returns null after every attempt times out', () async {
    // A bound-but-silent port: the sends land, nothing answers.
    final silent = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final client = LifxControlClient(port: silent.port);
    final reply = await client.request(
      '127.0.0.1',
      Uint8List(36)..[23] = 5,
      sequence: 5,
      timeout: const Duration(milliseconds: 40),
      retries: 1,
    );
    expect(reply, isNull);
    silent.close();
  });

  group('a command', () {
    /// A light that hears every datagram and answers from the [answersFrom]th
    /// on, with a frame of type [answer].
    Future<(RawDatagramSocket, List<int>)> light({
      required int answersFrom,
      int answer = 45,
      bool echoesSequence = true,
    }) async {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final heard = <int>[];
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        heard.add(datagram.data[23]);
        if (heard.length < answersFrom) return;
        socket.send(
          Uint8List(36)
            ..[23] = echoesSequence ? datagram.data[23] : 0
            ..[32] = answer & 0xFF
            ..[33] = answer >> 8,
          datagram.address,
          datagram.port,
        );
      });
      addTearDown(socket.close);
      return (socket, heard);
    }

    test('is done as soon as the light acknowledges it', () async {
      final (socket, heard) = await light(answersFrom: 1);
      final client = LifxControlClient(port: socket.port);

      await client.command('127.0.0.1', Uint8List(36)..[23] = 9, sequence: 9);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(heard, [9], reason: 'nothing left to say again');
    });

    test('is said again when the first goes missing', () async {
      final (socket, heard) = await light(answersFrom: 3);
      final client = LifxControlClient(port: socket.port);

      await client.command(
        '127.0.0.1',
        Uint8List(36)..[23] = 9,
        sequence: 9,
        timeout: const Duration(milliseconds: 40),
      );

      expect(heard, [9, 9, 9]);
    });

    // Some firmware zeroes the sequence in what it sends back. The light would
    // be called unreachable having just switched.
    test('is done when the acknowledgement leaves out the sequence', () async {
      final (socket, heard) = await light(
        answersFrom: 1,
        echoesSequence: false,
      );
      final client = LifxControlClient(port: socket.port);

      await client.command('127.0.0.1', Uint8List(36)..[23] = 9, sequence: 9);

      expect(heard, [9]);
    });

    test('is not done by a light that says it cannot', () async {
      for (final echoesSequence in [true, false]) {
        final (socket, heard) = await light(
          answersFrom: 1,
          answer: 223,
          echoesSequence: echoesSequence,
        );
        final client = LifxControlClient(port: socket.port);

        await expectLater(
          client.command('127.0.0.1', Uint8List(36)..[23] = 9, sequence: 9),
          throwsA(
            isA<LifxTransportException>().having(
              (e) => e,
              'it answered',
              isNot(isA<DeviceUnreachable>()),
            ),
          ),
        );
        expect(heard, [9], reason: 'asking again would not change its mind');
      }
    });

    test('nothing answers has failed, and says so', () async {
      final (socket, heard) = await light(answersFrom: 100);
      final client = LifxControlClient(port: socket.port);

      await expectLater(
        client.command(
          '127.0.0.1',
          Uint8List(36)..[23] = 9,
          sequence: 9,
          timeout: const Duration(milliseconds: 40),
        ),
        throwsA(
          isA<LifxUnreachableException>()
              .having((e) => e.message, 'shown', deviceUnreachableMessage)
              .having((e) => '$e', 'logged', contains('127.0.0.1')),
        ),
      );
      expect(heard.length, greaterThan(2));
    });
  });

  test('a stray datagram is no answer to a command', () async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(socket.close);
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      for (final stray in [
        // Somebody else's acknowledgement, a state nobody asked for, a type
        // that is only half an acknowledgement's, and things cut short.
        Uint8List(36)
          ..[23] = 200
          ..[32] = 45,
        Uint8List(88)..[32] = 107,
        Uint8List(36)
          ..[32] = 45
          ..[33] = 1,
        Uint8List(33),
        Uint8List(20),
      ]) {
        socket.send(stray, datagram.address, datagram.port);
      }
    });
    await expectLater(
      LifxControlClient(port: socket.port).command(
        '127.0.0.1',
        Uint8List(36)..[23] = 9,
        sequence: 9,
        timeout: const Duration(milliseconds: 40),
      ),
      throwsA(isA<LifxUnreachableException>()),
    );
  });

  test('nextSequence cycles 1..255 and never yields 0', () {
    final client = LifxControlClient();
    final seqs = [for (var i = 0; i < 256; i++) client.nextSequence()];
    expect(seqs, isNot(contains(0)));
    expect(seqs.first, 1);
    expect(seqs[254], 255);
    expect(seqs[255], 1, reason: 'wraps back to 1 after 255');
  });

  group('the documented failure contract (R-044)', () {
    // The class documents LifxTransportException for a bind failure and an
    // unresolvable host, and then threw neither: a caller following the
    // contract caught nothing, and a SocketException or ArgumentError
    // reached the UI as an unclassified error.
    test('a host that is not an address is a transport failure', () async {
      final client = LifxControlClient();
      await expectLater(
        client.send('not-an-address', Uint8List(36)),
        throwsA(
          isA<LifxTransportException>().having(
            (e) => e.message,
            'message',
            contains('reached by IP'),
          ),
        ),
      );
    });

    test('so is one on the request path', () async {
      final client = LifxControlClient();
      await expectLater(
        client.request('bulb.local', Uint8List(36), sequence: 1),
        throwsA(isA<LifxTransportException>()),
      );
    });

    test('and on the collect path', () async {
      final client = LifxControlClient();
      await expectLater(
        client.collect('bulb.local', Uint8List(36), sequence: 1),
        throwsA(isA<LifxTransportException>()),
      );
    });

    // A send the OS refuses. dart:io never throws it from send(): it lands
    // on the socket stream a microtask later and closes the socket. Port 0
    // is refused on every host OS (EADDRNOTAVAIL on Darwin, EINVAL on
    // Linux) — the stand-in for iOS Local Network denial's EHOSTUNREACH.
    // Before the fix each of these was an uncaught zone error (which fails
    // the test) and read as a silent null / empty list / no-op.
    final refused = throwsA(
      isA<LifxUnreachableException>().having(
        (e) => '$e',
        'the log line',
        contains('could not send to the light'),
      ),
    );

    test('a refused send on the request path is a transport failure, '
        'not a write-only light', () async {
      final client = LifxControlClient(port: 0);
      final clock = Stopwatch()..start();
      await expectLater(
        client.request('127.0.0.1', Uint8List(36), sequence: 1),
        refused,
      );
      expect(
        clock.elapsed,
        lessThan(const Duration(seconds: 1)),
        reason: 'no retries into a closed socket',
      );
    });

    test('a refused send on the collect path is a transport failure, '
        'not an empty setup network', () async {
      final client = LifxControlClient(port: 0);
      final clock = Stopwatch()..start();
      await expectLater(
        client.collect('127.0.0.1', Uint8List(36), sequence: 1),
        refused,
      );
      expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('a refused set is a transport failure, not a silent no-op', () async {
      final client = LifxControlClient(port: 0);
      await expectLater(client.send('127.0.0.1', Uint8List(36)), refused);
    });
  });

  group('the header layout the client reads (R-160)', () {
    late final bool rustReady;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      rustReady = await initHostRustLib();
    });

    test(
      'Rust agrees the sequence byte is where the client reads it',
      () async {
        // The client reads data[23] itself rather than asking, because
        // correlation has to keep working on a build whose native library did
        // not load — main() carries on without it by design. What that offset
        // must not do is drift away from `lifx::parse_header`, so this decodes
        // a crafted frame through Rust and requires the two to agree.
        if (!rustReady) {
          markTestSkipped('Rust lib not loaded');
          return;
        }
        for (final sequence in [1, 42, 255]) {
          final frame = Uint8List(36);
          frame[23] = sequence;
          // A well-formed enough header for the parser: type at 32..33.
          frame[32] = 0x6B; // StateService (107)
          expect(
            await lifxReplySequence(datagram: frame),
            sequence,
            reason: 'the client\'s offset and lifx::parse_header must agree',
          );
        }
      },
    );

    test('Rust writes the message type where the client reads it', () async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final frame = await buildLifxZonesRequest(
        targetMac: '',
        start: 0,
        end: 7,
        sequence: 1,
      );
      // GetColorZones, which takes both bytes.
      expect(frame[32] | frame[33] << 8, 502);
    });

    test('a datagram too short to be a LIFX frame yields nothing', () async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      expect(await lifxReplySequence(datagram: Uint8List(8)), isNull);
    });
  });
}
