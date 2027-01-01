// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Unit tests for the Rabbit Air BLE transport: payload chunking at the
// negotiated MTU, notification reassembly, the response timeout, and the
// connection ownership split between connect() and attach(). Driven against
// FakeBleService with the fake codec's faithful framing.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_ble_client.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

const _serviceUuid = '366048ae-9f36-43cf-8004-010c0c9fa52e';
const _charUuid = '53ef7d7d-c244-42bd-9064-a1569a521ca9';

const _rabbitService = BleDiscoveredService(
  uuid: _serviceUuid,
  characteristics: [
    BleDiscoveredCharacteristic(
      uuid: _charUuid,
      canRead: false,
      canWrite: true,
      canWriteWithResponse: true,
      canNotify: true,
    ),
  ],
);

void main() {
  late StreamController<List<int>> notifications;
  late FakeBleService ble;
  late RabbitAirBleClient client;

  /// The reply the next [RabbitAirBleClient.sendCommand] will reassemble,
  /// framed at [chunkSize] and fed as notifications.
  void answer(List<int> payload, int chunkSize) {
    final framed = [
      payload.length & 0xFF,
      (payload.length >> 8) & 0xFF,
      ...payload,
    ];
    for (var i = 0; i < framed.length; i += chunkSize) {
      notifications.add(
        framed.sublist(
          i,
          i + chunkSize > framed.length ? framed.length : i + chunkSize,
        ),
      );
    }
  }

  void setUpClient({
    int mtu = 515,
    Duration? responseTimeout,
    FakeSpecCodec? codec,
  }) {
    notifications = StreamController<List<int>>.broadcast();
    ble = FakeBleService(
      servicesToReturn: const [_rabbitService],
      notifyStream: notifications.stream,
      mtuToReturn: mtu,
    );
    client = RabbitAirBleClient(
      ble,
      codec ?? FakeSpecCodec(),
      responseTimeout: responseTimeout ?? const Duration(milliseconds: 500),
    );
  }

  tearDown(() async {
    await client.disconnect();
    await notifications.close();
  });

  test('connect locates the command characteristic and subscribes', () async {
    setUpClient();
    await client.connect('01');

    expect(ble.connectedIds, ['01']);
    expect(ble.subscriptions, [_charUuid]);
  });

  test(
    'a payload crossing the 510-byte boundary writes in MTU-5 chunks',
    () async {
      setUpClient(mtu: 515);
      await client.connect('01');

      final payload = List<int>.generate(1200, (i) => i % 251);
      final reply = client.sendCommand(payload);
      answer([1, 2, 3], 510);
      expect(await reply, [1, 2, 3]);

      // 1202 framed bytes (2 prefix + 1200 payload) at 510 per write.
      expect(ble.writes.map((w) => w.value.length), [510, 510, 182]);
      expect(ble.writes.first.value.take(2), [1200 & 0xFF, 1200 >> 8]);
    },
  );

  test(
    'a small MTU floors the chunk size instead of breaking framing',
    () async {
      setUpClient(mtu: 23);
      await client.connect('01');

      final payload = List<int>.filled(40, 0xAB);
      final reply = client.sendCommand(payload);
      answer([9], 18);
      await reply;

      // 42 framed bytes at 18 per write.
      expect(ble.writes.map((w) => w.value.length), [18, 18, 6]);
    },
  );

  test(
    'a multi-chunk reply reassembles, skipping only the first prefix',
    () async {
      setUpClient();
      await client.connect('01');

      final expected = List<int>.generate(600, (i) => i % 251);
      final reply = client.sendCommand([1]);
      answer(expected, 510);
      expect(await reply, expected);
    },
  );

  test(
    'a sub-2-byte notification is ignored when a new message is expected',
    () async {
      setUpClient();
      await client.connect('01');

      final reply = client.sendCommand([1]);
      notifications.add([0x2C]); // a lone prefix byte: noise, not a message
      await Future<void>.delayed(Duration.zero);
      answer([7, 7], 510);
      expect(await reply, [7, 7]);
    },
  );

  test(
    'a dead notify subscription fails the next command at once (R-014)',
    () async {
      // The CCCD enable is confirmed asynchronously, so the stream can fail
      // after attach returned. The client went on believing it was attached:
      // every later command wrote its frames into the void and waited out the
      // whole response window before blaming the purifier for not answering.
      setUpClient(responseTimeout: const Duration(seconds: 30));
      await client.connect('01');
      notifications.addError(
        const RabbitAirBleException('notifications were refused'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final watch = Stopwatch()..start();
      await expectLater(
        client.sendCommand([1]),
        throwsA(
          isA<RabbitAirBleException>().having(
            (e) => e.message,
            'message',
            allOf(contains('stopped sending replies'), contains('reconnect')),
          ),
        ),
      );
      expect(
        watch.elapsed,
        lessThan(const Duration(seconds: 5)),
        reason: 'nothing can arrive on a dead subscription; do not wait for it',
      );
    },
  );

  test('a dead notify subscription can be reconnected', () async {
    setUpClient(responseTimeout: const Duration(seconds: 30));
    await client.connect('01');
    notifications.addError(
      const RabbitAirBleException('notifications were refused'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await expectLater(
      client.sendCommand([1]),
      throwsA(isA<RabbitAirBleException>()),
    );

    await client.connect('01');
    final reply = client.sendCommand([2]);
    await Future<void>.delayed(Duration.zero);
    answer([5, 6], 510);
    expect(await reply, [5, 6]);
  });

  test('attach after a dead subscription attaches afresh', () async {
    setUpClient(responseTimeout: const Duration(seconds: 30));
    await client.attach('01', services: const [_rabbitService]);
    notifications.addError(
      const RabbitAirBleException('notifications were refused'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await expectLater(
      client.sendCommand([1]),
      throwsA(isA<RabbitAirBleException>()),
    );

    await client.attach('01', services: const [_rabbitService]);
    final reply = client.sendCommand([2]);
    await Future<void>.delayed(Duration.zero);
    answer([7], 510);
    expect(await reply, [7]);
  });

  test(
    'a closed notify stream fails the exchange instead of going quiet',
    () async {
      setUpClient(responseTimeout: const Duration(seconds: 30));
      await client.connect('01');
      final command = client.sendCommand([1]);
      await Future<void>.delayed(Duration.zero);

      await notifications.close();

      await expectLater(
        command.timeout(const Duration(seconds: 1)),
        throwsA(
          isA<RabbitAirBleException>().having(
            (e) => e.message,
            'message',
            contains('stopped sending replies'),
          ),
        ),
      );
      await expectLater(
        client.sendCommand([2]),
        throwsA(
          isA<RabbitAirBleException>().having(
            (e) => e.message,
            'message',
            contains('stopped sending replies'),
          ),
        ),
      );
    },
  );

  // Fails on the old code: the chunk's handling completed the exchange the
  // disconnect had already failed, the StateError left the chunk chain
  // errored, and every later reply on this client was dropped.
  test('a disconnect while a reply is being decoded leaves the client '
      'usable', () async {
    final codec = _GatedCodec();
    setUpClient(codec: codec);
    await client.connect('01');

    final gate = codec.gate = Completer<void>();
    final first = client.sendCommand([1]);
    final failed = expectLater(first, throwsA(isA<RabbitAirBleException>()));
    await Future<void>.delayed(Duration.zero);
    answer([1, 2], 510);
    await Future<void>.delayed(Duration.zero);
    await client.disconnect();
    codec.gate = null;
    gate.complete();
    await failed;
    await Future<void>.delayed(Duration.zero);

    await client.connect('01');
    final second = client.sendCommand([2]);
    await Future<void>.delayed(Duration.zero);
    answer([3, 4], 510);
    expect(await second, [3, 4]);
  });

  // The reply's completer exists from before the first write, but nothing
  // listened to it until every chunk was written. A disconnect (or a notify
  // failure) inside that window failed it with no listener: an uncaught
  // async error — a failed test here, PlatformDispatcher.onError in the app.
  test('a disconnect while the command is still being written fails the '
      'command, not the zone', () async {
    final writes = Completer<void>();
    notifications = StreamController<List<int>>.broadcast();
    ble = FakeBleService(
      servicesToReturn: const [_rabbitService],
      notifyStream: notifications.stream,
      writeGate: writes.future,
    );
    client = RabbitAirBleClient(
      ble,
      FakeSpecCodec(),
      responseTimeout: const Duration(milliseconds: 500),
    );
    await client.connect('01');

    final command = client.sendCommand([1]);
    final failed = expectLater(command, throwsA(isA<RabbitAirBleException>()));
    await Future<void>.delayed(Duration.zero);
    await client.disconnect();
    // Let the failed completer's error propagate before anything listens.
    await Future<void>.delayed(Duration.zero);
    writes.complete();
    await failed;
  });

  test('an unanswered command throws after the response window', () async {
    setUpClient(responseTimeout: const Duration(milliseconds: 50));
    await client.connect('01');

    await expectLater(
      client.sendCommand([1]),
      throwsA(
        isA<RabbitAirBleException>().having(
          (e) => e.message,
          'message',
          contains('did not answer'),
        ),
      ),
    );
  });

  test('exchanges serialize: the second request writes after the first '
      'answer lands', () async {
    setUpClient();
    await client.connect('01');

    final first = client.sendCommand([1]);
    final second = client.sendCommand([2]);
    await Future<void>.delayed(Duration.zero);
    expect(ble.writes.length, 1, reason: 'one exchange in flight');
    answer([1], 510);
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(ble.writes.length, 2);
    answer([2], 510);
    expect(await second, [2]);
  });

  test('a device without the command characteristic fails connect and drops '
      'the link it opened', () async {
    notifications = StreamController<List<int>>.broadcast();
    ble = FakeBleService(
      servicesToReturn: const [],
      notifyStream: notifications.stream,
    );
    client = RabbitAirBleClient(ble, FakeSpecCodec());

    await expectLater(
      client.connect('01'),
      throwsA(isA<RabbitAirBleException>()),
    );
    expect(ble.disconnectedIds, ['01']);
  });

  /// RabbitAirBleControl forgets a FAILED attach and retries on the next
  /// tap. That only works if the client forgets it too: with the device id
  /// left claimed, the retry returned at once with no UUIDs and every send
  /// after it threw a bare StateError until the panel was rebuilt.
  test(
    'a failed attach is forgotten, so the retry attaches for real',
    () async {
      setUpClient();
      // The first attempt: discovery handed over a device without the command
      // characteristic (or the link dropped mid-discovery).
      await expectLater(
        client.attach('01', services: const []),
        throwsA(isA<RabbitAirBleException>()),
      );
      expect(ble.subscriptions, isEmpty);

      await client.attach('01', services: const [_rabbitService]);
      expect(ble.subscriptions, [_charUuid], reason: 'a real second attach');

      final reply = client.sendCommand([1]);
      await Future<void>.delayed(Duration.zero);
      answer([7], 510);
      expect(await reply, [7], reason: 'sends work over the retried attach');
    },
  );

  test('attach borrows the caller\'s connection: disconnect releases only '
      'the subscription', () async {
    setUpClient();
    await client.attach('01', services: const [_rabbitService]);

    expect(ble.connectedIds, isEmpty, reason: 'attach never connects');
    expect(ble.subscriptions, [_charUuid]);

    await client.disconnect();
    expect(
      ble.disconnectedIds,
      isEmpty,
      reason: 'the device screen owns the link',
    );
    expect(ble.liveSubscriberCount[_charUuid] ?? 0, 0);
  });
}

/// A codec whose length decode waits on [gate] while one is set: the FRB
/// round trip a disconnect can land in the middle of.
class _GatedCodec extends FakeSpecCodec {
  Completer<void>? gate;

  @override
  Future<int?> rabbitAirBleExpectedPayloadLen({
    required List<int> firstChunk,
  }) async {
    final waitFor = gate;
    if (waitFor != null) await waitFor.future;
    return super.rabbitAirBleExpectedPayloadLen(firstChunk: firstChunk);
  }
}
