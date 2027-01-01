// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Yummly and AC Infinity readers against a fake BLE service and the real
// Rust codec: the spec's literal frames, a device that answers garbage or
// nothing, and exactly which bytes are ever written.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/services/acinfinity_ble_client.dart';
import 'package:liberated_bread_mobile/services/read_only_ble_session.dart';
import 'package:liberated_bread_mobile/services/yummly_ble_client.dart';
import 'package:liberated_bread_mobile/src/rust/protocol/acinfinity.dart';

import '../fakes/fake_ble_service.dart';
import '../helpers/hex.dart';
import '../helpers/host_rust_lib.dart';

const _yummlyService = '6e40abcd-b5a3-f393-e0a9-e50e4159414d';
const _acInfinityService = '70d51000-2c7f-4e75-ae8a-d758951ce4e0';

const _status =
    '1e ff 02 09 07 30 80 01 08 ca 15 7c 00 7a 00 00 00 01 00 00 00 00 27 10 da 02 00 00 00 00 2e e0 00 01 00 00 00 00 ff ff 00 01 00 00 00 00 ff ff 00 01 00 00 00 00';

class _Device extends FakeBleService {
  final StreamController<List<int>> notifications;

  /// Answers a write, by pushing notifications.
  final void Function(List<int> written, _Device device)? onWrite;

  factory _Device(
    String service, {
    void Function(List<int>, _Device)? onWrite,
  }) {
    // ignore: close_sinks — lives as long as the fake device.
    final notifications = StreamController<List<int>>.broadcast();
    return _Device._(notifications, service, onWrite);
  }

  _Device._(this.notifications, String service, this.onWrite)
    : super(
        notifyStream: notifications.stream,
        servicesToReturn: [
          BleDiscoveredService(uuid: service, characteristics: const []),
        ],
      );

  void push(List<int> bytes) => notifications.add(bytes);

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    await super.writeCharacteristic(deviceId, serviceUuid, charUuid, value);
    onWrite?.call(value, this);
  }
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 60));

Future<T> _next<T>(Stream<T> stream, bool Function(T) test) =>
    stream.firstWhere(test).timeout(const Duration(seconds: 5));

void main() {
  setUpAll(() async {
    if (!await initHostRustLib()) {
      markTestSkipped('host Rust library not available');
    }
  });

  group('closing while the connect is pending', () {
    const notify = '6e40aa03-b5a3-f393-e0a9-e50e4159414d';

    ReadOnlyBleSession session(BleService ble) => ReadOnlyBleSession(
      ble: ble,
      deviceId: 'dock',
      serviceUuid: _yummlyService,
      writeUuid: '6e40aa02-b5a3-f393-e0a9-e50e4159414d',
      notifyUuid: notify,
    );

    Future<void> open(ReadOnlyBleSession session) => session.open(
      onBytes: (_) {},
      onError: (_) {},
      missingService: 'missing',
    );

    test('a connect that lands afterwards is released', () async {
      final gate = Completer<void>();
      final ble = FakeBleService(connectGate: gate);
      final reader = session(ble);
      final opening = open(reader);
      await reader.close();

      // A pending connect holds no claim, so nothing may be released yet: that
      // disconnect would land on whoever else holds this peripheral.
      expect(ble.disconnectedIds, isEmpty);
      expect(ble.events, contains('cancel:dock'));

      gate.complete();
      await opening;
      expect(ble.connectedIds, ['dock']);
      expect(ble.disconnectedIds, ['dock']);
      expect(ble.subscriptions, isEmpty);
      expect(ble.writes, isEmpty);
    });

    test('a connect that fails afterwards has nothing to release', () async {
      final gate = Completer<void>();
      final ble = FakeBleService(connectGate: gate)
        ..connectError = StateError('cancelled');
      final reader = session(ble);
      final opening = open(reader);
      await reader.close();
      gate.complete();
      await expectLater(opening, throwsStateError);
      expect(ble.disconnectedIds, isEmpty);
    });

    test('closing twice afterwards releases once', () async {
      final gate = Completer<void>();
      final ble = FakeBleService(connectGate: gate);
      final reader = session(ble);
      final opening = open(reader);
      await reader.close();
      gate.complete();
      await opening;
      await reader.close();
      expect(ble.disconnectedIds, ['dock']);
    });

    test('a session closed before opening does not connect', () async {
      final ble = FakeBleService();
      final reader = session(ble);
      await reader.close();
      await open(reader);
      expect(ble.connectedIds, isEmpty);
      expect(ble.events, isNot(contains('cancel:dock')));
    });

    test('an open connection is still released by close', () async {
      final ble = FakeBleService(
        servicesToReturn: [
          const BleDiscoveredService(uuid: _yummlyService, characteristics: []),
        ],
      );
      final reader = session(ble);
      await open(reader);
      expect(ble.subscriptions, [notify]);
      await reader.close();
      await reader.close();
      expect(ble.disconnectedIds, ['dock']);
    });

    test('stopping a Yummly read mid-connect lets the dock go', () async {
      final gate = Completer<void>();
      final ble = FakeBleService(connectGate: gate);
      final yummly = YummlyBleClient(ble: ble, deviceId: 'dock');
      unawaited(yummly.watch().drain<void>().catchError((Object _) {}));
      await yummly.close();
      gate.complete();
      await _settle();
      expect(ble.disconnectedIds, ['dock']);
      expect(ble.writes, isEmpty);
    });

    test('stopping an AC Infinity read mid-connect lets it go', () async {
      final gate = Completer<void>();
      final ble = FakeBleService(connectGate: gate);
      final controller = AcInfinityBleClient(ble: ble, deviceId: 'dock');
      unawaited(controller.watch().drain<void>().catchError((Object _) {}));
      await controller.close();
      gate.complete();
      await _settle();
      expect(ble.disconnectedIds, ['dock']);
      expect(ble.writes, isEmpty);
    });
  });

  group('Yummly T1', () {
    YummlyBleClient client(
      _Device device, {
      Duration answerWait = const Duration(seconds: 5),
      Duration staleAfter = const Duration(seconds: 5),
    }) => YummlyBleClient(
      ble: device,
      deviceId: 'dock',
      pingWait: const Duration(milliseconds: 40),
      requestGap: const Duration(milliseconds: 5),
      answerWait: answerWait,
      staleAfter: staleAfter,
    );

    test('reads the temperatures the spec frames carry', () async {
      final device = _Device(_yummlyService);
      final yummly = client(device);
      final stream = yummly.watch();
      final core = _next(stream, (r) => r.coreF != null);
      await _settle();
      device.push(hexBytes('07 07 01 53 00 5e 00 00 04 01 4b 01 20'));
      expect((await core).coreF, 132.4);

      final body = _next(stream, (r) => r.bodyF != null);
      device.push(hexBytes('07 07 01 53 00 5e 00 00 03 02 89 18'));
      expect((await body).bodyF, 275);
      await yummly.close();
      expect(device.disconnectedIds, contains('dock'));
    });

    test('a reading at its clamp carries the flag', () async {
      final device = _Device(_yummlyService);
      final yummly = client(device);
      final core = _next(yummly.watch(), (r) => r.coreF != null);
      await _settle();
      device.push(hexBytes('07 07 01 53 00 5e 00 00 04 01 09 01 30'));
      final reading = await core;
      expect(reading.coreF, 212);
      expect(reading.coreAtLimit, isTrue);
      await yummly.close();
    });

    test('writes only the challenge reply and the named reads', () async {
      final device = _Device(
        _yummlyService,
        onWrite: (written, device) {
          if (written[1] == 0x21) {
            device.push(hexBytes('07 20 01 53 00 5e 00 00'));
          }
        },
      );
      final yummly = client(device);
      unawaited(yummly.watch().drain<void>().catchError((Object _) {}));
      device.push(hexBytes('01 ab'));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await yummly.close();

      expect(device.writes.map((w) => w.value).toList(), [
        hexBytes('02 aa 02'),
        hexBytes('01 09'),
        hexBytes('01 16'),
        hexBytes('01 21'),
        hexBytes('07 07 01 53 00 5e 00 00 01 23'),
        hexBytes('07 07 01 53 00 5e 00 00 01 0c'),
      ]);
      for (final write in device.writes) {
        expect(write.charUuid, '6e40aa02-b5a3-f393-e0a9-e50e4159414d');
        // 0xac is the bootloader request.
        expect(write.value.last, isNot(0xac));
      }
    });

    test('answers the challenge even when no ping arrives', () async {
      final device = _Device(_yummlyService);
      final yummly = client(device);
      unawaited(yummly.watch().drain<void>().catchError((Object _) {}));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(device.writes.first.value, hexBytes('02 aa 02'));
      await yummly.close();
    });

    test('a dock that says nothing is reported, and let go', () async {
      final device = _Device(_yummlyService);
      final yummly = client(
        device,
        answerWait: const Duration(milliseconds: 80),
      );
      await expectLater(
        yummly.watch(),
        emitsError(
          isA<ReadOnlyBleException>().having(
            (e) => e.message,
            'message',
            contains('did not answer'),
          ),
        ),
      );
      await _settle();
      expect(device.disconnectedIds, contains('dock'));
    });

    test('a dock that only pings is still reported as not answering', () async {
      final device = _Device(_yummlyService);
      final yummly = client(
        device,
        answerWait: const Duration(milliseconds: 120),
      );
      final failure = expectLater(
        yummly.watch(),
        emitsError(
          isA<ReadOnlyBleException>().having(
            (e) => e.message,
            'message',
            contains('did not answer'),
          ),
        ),
      );
      await _settle();
      device.push(hexBytes('01 ab'));
      await failure;
    });

    test('a dock that only sends garbage is reported as such', () async {
      final device = _Device(_yummlyService);
      // Long enough for the first decode's trip across the FFI boundary, which
      // can take longer than a frame's on a cold library.
      final yummly = client(
        device,
        answerWait: const Duration(milliseconds: 600),
      );
      final stream = yummly.watch();
      final failure = expectLater(
        stream,
        emitsError(
          isA<ReadOnlyBleException>().having(
            (e) => e.message,
            'message',
            contains('not with frames'),
          ),
        ),
      );
      await _settle();
      device.push(hexBytes('ff ff ff'));
      device.push(hexBytes('00'));
      await failure;
    });

    test('garbage between good frames does not end the session', () async {
      final device = _Device(_yummlyService);
      final yummly = client(device);
      final core = _next(yummly.watch(), (r) => r.coreF != null);
      await _settle();
      device.push(hexBytes('ff ff ff'));
      device.push(hexBytes('07 07 01 53 00 5e 00 00 04 01 4b 01 20'));
      expect((await core).coreF, 132.4);
      await yummly.close();
    });

    test('a stream that stops marks the reading stale', () async {
      final device = _Device(_yummlyService);
      final yummly = client(
        device,
        staleAfter: const Duration(milliseconds: 40),
      );
      final stale = _next(yummly.watch(), (r) => r.stale);
      await _settle();
      device.push(hexBytes('07 07 01 53 00 5e 00 00 04 01 4b 01 20'));
      expect((await stale).coreF, 132.4);
      await yummly.close();
    });

    test('a dock without the T1 service is not spoken to', () async {
      final device = _Device('f84cbbbb-b8bb-494e-86c5-01fd7341f217');
      final yummly = client(device);
      await expectLater(
        yummly.watch(),
        emitsError(
          isA<ReadOnlyBleException>().having(
            (e) => e.message,
            'message',
            contains('T3 and P3'),
          ),
        ),
      );
      expect(device.writes, isEmpty);
    });
  });

  group('AC Infinity', () {
    AcInfinityBleClient client(
      _Device device, {
      Duration answerWait = const Duration(seconds: 5),
    }) => AcInfinityBleClient(
      ble: device,
      deviceId: 'controller',
      answerWait: answerWait,
      replyWait: const Duration(milliseconds: 40),
    );

    test('reads climate and ports from the spec example', () async {
      final device = _Device(_acInfinityService);
      final controller = client(device);
      final first = _next(controller.watch(), (_) => true);
      await _settle();
      device.push(hexBytes(_status));
      final status = (await first).status;
      expect(status.temperatureCentiC, 2250);
      expect(status.humidityCentiPercent, 5500);
      expect(status.vpdCentiKpa, 122);
      expect(status.ports[0].outputOn, isTrue);
      expect(status.ports[0].level, 6);
      expect(status.ports[0].mode, 'on');
      expect(status.ports[2].occupied, isFalse);
      await controller.close();
    });

    test('a status frame split across notifications assembles', () async {
      final device = _Device(_acInfinityService);
      final controller = client(device);
      final first = _next(controller.watch(), (_) => true);
      await _settle();
      final frame = hexBytes(_status);
      device.push(frame.sublist(0, 20));
      device.push(frame.sublist(20));
      expect((await first).status.selectedPort, 1);
      await controller.close();
    });

    test('every byte it writes is a read of an occupied port', () async {
      final device = _Device(_acInfinityService);
      final controller = client(device);
      unawaited(controller.watch().drain<void>().catchError((Object _) {}));
      await _settle();
      device.push(hexBytes(_status));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await controller.close();

      // FakeBleService splits nothing itself; the session sends MTU-sized
      // packets. Rejoined, each frame is get_model_data for port 1 then 2.
      final bytes = [for (final write in device.writes) ...write.value];
      expect(
        bytes,
        hasLength(44),
        reason: 'two 22-byte reads and nothing else',
      );
      for (var start = 0; start < bytes.length; start += 22) {
        final frame = bytes.sublist(start, start + 22);
        expect(frame[0], 0xa5);
        expect(frame[9], 0x01, reason: 'opcode 0x01, a read');
        expect(frame.sublist(10, 18), [
          0x10,
          0x11,
          0x12,
          0x13,
          0x14,
          0x15,
          0x16,
          0x17,
        ]);
        expect(frame[18], 0xff);
      }
      expect(bytes[19], 1);
      expect(bytes[22 + 19], 2);
      for (final write in device.writes) {
        expect(write.charUuid, '70d51001-2c7f-4e75-ae8a-d758951ce4e0');
      }
    });

    // SYNTHETIC: the spec example's four ports, then ports 5-8 built from the
    // Controller 69 Pro+ variant's stated (inferred, never captured) layout:
    // 8-byte blocks continuing from byte 54. Port 6 is empty.
    final eightPort = [
      ...hexBytes(_status.replaceFirst('07 30', '07 50')),
      ...hexBytes('13 88 0e 03 00 00 00 02 ff ff 00 01 00 00 00 00'),
      ...hexBytes('00 01 01 81 00 00 00 84 27 10 2a 06 00 00 00 06'),
    ];

    test('an eight-port frame shows ports 5-8 and reads only', () async {
      final device = _Device(_acInfinityService);
      final controller = AcInfinityBleClient(
        ble: device,
        deviceId: 'controller',
        // Controller 69 Pro+ (type 18) at revision 7.
        advertisement: [...List.filled(11, 0), 7, 18, 0, 0, 0, 0],
        replyWait: const Duration(milliseconds: 20),
      );
      final first = _next(controller.watch(), (_) => true);
      await _settle();
      device.push(eightPort);
      final status = (await first).status;
      expect(status.ports, hasLength(8));
      expect(status.ports[4].loadType, 'humidifier');
      expect(status.ports[5].occupied, isFalse);
      expect(status.ports[7].level, 10);
      expect(status.caveat, contains('Ports 5-8'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await controller.close();

      // One get_model_data per occupied port: 1, 2, 5, 7, 8.
      final bytes = [for (final write in device.writes) ...write.value];
      expect(bytes, hasLength(5 * 22));
      final ports = <int>[];
      for (var start = 0; start < bytes.length; start += 22) {
        expect(bytes[start + 9], 0x01, reason: 'opcode 0x01, a read');
        ports.add(bytes[start + 19]);
      }
      expect(ports, [1, 2, 5, 7, 8]);
    });

    test('a power strip is read from its stream and written nothing', () async {
      final device = _Device(_acInfinityService);
      final controller = AcInfinityBleClient(
        ble: device,
        deviceId: 'strip',
        // OUTLET AI+ (type 22).
        advertisement: [...List.filled(11, 0), 3, 22, 0, 0, 0, 0],
        replyWait: const Duration(milliseconds: 20),
      );
      final first = _next(controller.watch(), (_) => true);
      await _settle();
      // SYNTHETIC, from power_strip_stream's expanded header: 2 records (the
      // strip, then outlet 1 with a light switched on), 1 sensor (79.00 F),
      // no calibration records. 13 + 20 + 4 = 37 bytes.
      device.push(
        hexBytes(
          '1e ff 02 09 0c 1f 00 01 00 00 00 21 00 '
          '00 00 00 00 00 00 00 00 00 00 '
          '3d b8 ff ff 81 02 01 00 00 00 '
          '00 60 1e dc',
        ),
      );
      final status = (await first).status;
      expect(status.layout, AcInfinityLayout.powerStrip);
      expect(status.ports.single.loadType, 'light');
      expect(status.ports.single.outputOn, isTrue);
      expect(status.sensors.single.valueHundredths, 7900);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await controller.close();
      expect(device.writes, isEmpty);
    });

    test('a controller that says nothing is reported, and let go', () async {
      final device = _Device(_acInfinityService);
      final controller = client(
        device,
        answerWait: const Duration(milliseconds: 60),
      );
      await expectLater(
        controller.watch(),
        emitsError(
          isA<ReadOnlyBleException>().having(
            (e) => e.message,
            'message',
            contains('did not send'),
          ),
        ),
      );
      expect(device.writes, isEmpty);
      await _settle();
      expect(device.disconnectedIds, contains('controller'));
    });

    test('a layout it cannot decode is refused, never misread', () async {
      final device = _Device(_acInfinityService);
      final controller = client(
        device,
        answerWait: const Duration(milliseconds: 600),
      );
      final stream = controller.watch();
      final failure = expectLater(
        stream,
        emitsError(
          isA<ReadOnlyBleException>().having(
            (e) => e.message,
            'message',
            contains('does not decode'),
          ),
        ),
      );
      await _settle();
      // The power strip's 139-byte frame.
      device.push([0x1e, 0xff, 0x02, 0x09, 0x0c, 133, ...List.filled(133, 0)]);
      await failure;
      expect(device.writes, isEmpty);
    });

    test('noise is ignored, and is not a reading', () async {
      final device = _Device(_acInfinityService);
      final controller = client(
        device,
        answerWait: const Duration(milliseconds: 80),
      );
      final stream = controller.watch();
      final failure = expectLater(
        stream,
        emitsError(isA<ReadOnlyBleException>()),
      );
      await _settle();
      device.push([0xde, 0xad, 0xbe, 0xef]);
      await failure;
    });

    test('a read nobody answers costs only the stored levels', () async {
      final device = _Device(_acInfinityService);
      final controller = client(device);
      final stream = controller.watch();
      final first = _next(stream, (_) => true);
      await _settle();
      device.push(hexBytes(_status));
      await first;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final later = _next(stream, (_) => true);
      device.push(hexBytes(_status));
      final reading = await later;
      expect(reading.stored, isEmpty);
      expect(reading.status.temperatureCentiC, 2250);
      await controller.close();
    });

    test('a stream that stops marks the reading stale', () async {
      final device = _Device(_acInfinityService);
      final controller = AcInfinityBleClient(
        ble: device,
        deviceId: 'controller',
        replyWait: const Duration(milliseconds: 10),
        staleAfter: const Duration(milliseconds: 40),
      );
      final stale = _next(controller.watch(), (r) => r.stale);
      await _settle();
      device.push(hexBytes(_status));
      expect((await stale).status.temperatureCentiC, 2250);
      await controller.close();
    });

    test('a device without the service is not written to', () async {
      final device = _Device('180f');
      final controller = client(device);
      await expectLater(
        controller.watch(),
        emitsError(isA<ReadOnlyBleException>()),
      );
      expect(device.writes, isEmpty);
    });
  });
}
