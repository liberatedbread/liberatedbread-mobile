// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/android_classic_link_service.dart';
import 'package:liberated_bread_mobile/services/byte_inbox.dart';
import 'package:liberated_bread_mobile/services/byte_link.dart';
import 'package:liberated_bread_mobile/services/classic_link_service.dart';
import 'package:liberated_bread_mobile/services/classic_spp_service.dart';
import 'package:liberated_bread_mobile/services/link_classic_spp_service.dart';
import 'package:liberated_bread_mobile/services/serial_port_service.dart';

import '../fakes/fake_classic_links.dart';

const _address = '00:00:5E:00:53:01';
const _other = '0ef0f502-f0ee-46c9-986c-54ed027807fb';

class _Port implements SerialLink {
  final ByteInbox inbox = ByteInbox();
  final List<List<int>> written = [];
  bool closed = false;

  @override
  Future<void> write(List<int> bytes) async => written.add(bytes);

  @override
  Future<Uint8List> read(int length, {required Duration timeout}) async =>
      Uint8List.fromList(await inbox.take(length, timeout));

  @override
  Future<Uint8List> readAvailable({required Duration timeout}) async =>
      Uint8List.fromList(await inbox.takeAvailable(timeout));

  @override
  Future<void> discardInput() async => inbox.clear();

  @override
  Future<void> close() async => closed = true;
}

Uint8List _status(int type) => Uint8List(32)
  ..setAll(0, const [0x80, 0x20, 0x42])
  ..[18] = type;

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  group('Android', () {
    const channel = AndroidClassicLinkService.channel;
    late List<MethodCall> calls;
    late Set<String> open;
    var allowed = true;

    setUp(() {
      calls = [];
      open = {sppServiceUuid};
      allowed = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'paired':
            return [
              {
                'address': _address,
                'name': 'HC-05',
                'uuids': [sppServiceUuid.toUpperCase()],
              },
              {'address': _address, 'name': null, 'uuids': <String>[]},
            ];
          case 'connect':
            final uuid = (call.arguments as Map)['uuid'];
            if (open.contains(uuid)) return 7;
            throw PlatformException(code: 'connect');
        }
        return null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    AndroidClassicLinkService service() => AndroidClassicLinkService(
      allowed: ({required ask}) async => allowed || (allowed = ask),
    );

    Future<void> tell(String method, Map<String, Object> arguments) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, arguments)),
          (_) {},
        );

    test('lists paired devices, asking only when told to', () async {
      allowed = false;
      final links = service();
      await expectLater(
        links.pairedDevices(),
        throwsA(isA<ClassicPermissionException>()),
      );
      final devices = await links.pairedDevices(ask: true);
      expect(devices.first.offersSerial, isTrue);
      expect(devices.last.name, '');
    });

    test('takes the first service that opens, and carries bytes', () async {
      final link = await service().connect(_address, const [
        ClassicEndpoint(serviceUuid: _other, secure: true),
        ClassicEndpoint(serviceUuid: sppServiceUuid),
      ], timeout: const Duration(seconds: 5));
      expect(calls.map((c) => c.method), ['connect', 'connect']);
      expect((calls.last.arguments as Map)['secure'], isFalse);

      final got = <int>[];
      Object? error;
      final done = Completer<void>();
      link.input.listen(
        got.addAll,
        onError: (Object e) => error = e,
        onDone: done.complete,
      );
      expect(calls.last.method, 'listen');
      await tell('data', {
        'id': 7,
        'bytes': Uint8List.fromList([1, 2]),
      });
      await tell('data', {
        'id': 8,
        'bytes': Uint8List.fromList([3]),
      });
      await link.write([9]);
      expect((calls.last.arguments as Map)['bytes'], [9]);
      await tell('closed', {'id': 7});
      await done.future;
      expect(got, [1, 2]);
      expect(error, isA<ClassicLinkException>());
      await link.close();
      expect(calls.last.method, 'close');
    });

    test('does not wait for good on a device that takes nothing', () async {
      final link = await service().connect(_address, const [
        ClassicEndpoint(serviceUuid: sppServiceUuid),
      ], timeout: const Duration(seconds: 5));
      messenger.setMockMethodCallHandler(
        channel,
        (_) => Completer<Object?>().future,
      );
      await expectLater(
        link.write([1], timeout: const Duration(milliseconds: 20)),
        throwsA(isA<ClassicLinkException>()),
      );
    });

    test('says so in words when nothing opens', () {
      open.clear();
      expect(
        service().connect(_address, const [
          ClassicEndpoint(serviceUuid: _other),
        ], timeout: const Duration(seconds: 5)),
        throwsA(isA<ClassicLinkException>()),
      );
    });
  });

  test('a serial port is read until it is closed', () async {
    final port = _Port();
    final link = SerialByteLink(port);
    final got = <int>[];
    final sub = link.input.listen(got.addAll);
    port.inbox.add([1, 2, 3]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    port.inbox.add([4]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(got, [1, 2, 3, 4]);
    await link.close();
    expect(port.closed, isTrue);
    await sub.cancel();
  });

  test('a pulled cable ends the stream with its reason', () async {
    final port = _Port();
    final link = SerialByteLink(port);
    port.inbox.fail(const SerialPortException('gone'));
    await expectLater(
      link.input,
      emitsInOrder([emitsError(isA<SerialPortException>()), emitsDone]),
    );
    await link.close();
  });

  group('printers', () {
    test('a paired printer is not paired again', () async {
      final links = FakeClassicLinks(
        paired: const [ClassicDevice(address: _address, name: 'QL')],
      );
      await LinkClassicSppService(links).pair(_address.toLowerCase());
      expect(links.connects, isEmpty);
    });

    test('an unpaired one is paired by a secure link', () async {
      final links = FakeClassicLinks();
      await LinkClassicSppService(links).pair(_address);
      expect(links.connects.single.single.secure, isTrue);
      expect(links.link!.closed, isTrue);
    });

    test('a job ends with the frame that says so, however it is cut', () async {
      final frames = [..._status(6), ..._status(1), ..._status(6)];
      final links = FakeClassicLinks(
        reply: (_) => [frames.sublist(0, 40), frames.sublist(40)],
      );
      final got = await LinkClassicSppService(
        links,
      ).sendJob(_address, [1], stopOffset: 18, stopValues: {1, 2});
      expect(got.map((f) => f[18]), [6, 1]);
      expect(links.link!.closed, isTrue);
    });

    test('a platform that pairs its own way does', () async {
      final links = FakeClassicLinks();
      final paired = <String>[];
      await LinkClassicSppService(
        links,
        pair: (address) async => paired.add(address),
      ).pair(_address);
      expect(paired, [_address]);
      expect(links.connects, isEmpty);
    });

    test('a status is asked for either way, and has to be one', () async {
      final links = FakeClassicLinks(reply: (_) => [_status(0)]);
      final service = LinkClassicSppService(links);
      expect(await service.request(_address, [1]), _status(0));
      expect(links.connects.single.map((e) => e.secure), [false, true]);
      links.reply = (_) => [Uint8List(32)];
      await expectLater(
        service.request(_address, [1]),
        throwsA(isA<ClassicSppException>()),
      );
    });

    test('a job that never finishes says so', () async {
      final service = LinkClassicSppService(FakeClassicLinks());
      await expectLater(
        service.sendJob(
          _address,
          [1],
          stopOffset: 18,
          stopValues: const {1},
          timeout: const Duration(milliseconds: 30),
        ),
        throwsA(
          isA<ClassicSppException>().having(
            (e) => e.message,
            'message',
            contains('never said it had finished'),
          ),
        ),
      );
    });

    test('a printer that takes nothing has the whole job to start', () async {
      final links = FakeClassicLinks()..stalled = true;
      const timeout = Duration(milliseconds: 60);
      await expectLater(
        LinkClassicSppService(links).sendJob(
          _address,
          [1],
          stopOffset: 18,
          stopValues: const {1},
          timeout: timeout,
        ),
        throwsA(isA<ClassicSppException>()),
      );
      expect(links.writeTimeouts.single, lessThanOrEqualTo(timeout));
      expect(links.link!.closed, isTrue);
    });

    test('a silent printer is a failure in words, and is let go', () async {
      final links = FakeClassicLinks();
      await expectLater(
        LinkClassicSppService(
          links,
        ).request(_address, [1], timeout: const Duration(milliseconds: 30)),
        throwsA(isA<ClassicSppException>()),
      );
      expect(links.link!.closed, isTrue);
    });
  });
}
