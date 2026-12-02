// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Bluetooth Classic on iOS: the Dart side of the ExternalAccessory pipe,
// against a fake of the native channel. What the Swift does is pinned in
// test/platform/ios_external_accessory_test.dart; none of it has met a
// printer.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/classic_spp_service.dart';
import 'package:liberated_bread_mobile/services/external_accessory_spp_service.dart';

const _channel = MethodChannel(ExternalAccessoryLink.channelName);

Map<String, Object?> _accessory({
  int id = 7,
  String name = 'PT-P710BT1234',
  String serial = 'SN1',
  List<String> protocols = const [brotherAccessoryProtocol],
}) => {
  'id': id,
  'name': name,
  'manufacturer': 'Brother',
  'model': 'PT-P710BT',
  'serial': serial,
  'protocols': protocols,
};

/// A Brother status frame: 80 20 42 …, [type] at offset 18.
Uint8List _status([int type = 0]) => Uint8List(32)
  ..[0] = 0x80
  ..[1] = 0x20
  ..[2] = 0x42
  ..[18] = type;

class _FakeNative {
  List<Map<String, Object?>> connected = [];
  final calls = <String>[];
  final written = <Uint8List>[];
  int? openId;
  String? openProtocol;

  /// Runs on `showPicker`; throw a PlatformException to refuse.
  void Function()? onPicker;

  /// Runs after each `write`, to play the printer.
  void Function(Uint8List bytes)? onWrite;
  PlatformException? openError;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'accessories':
              return connected;
            case 'showPicker':
              onPicker?.call();
              return null;
            case 'open':
              if (openError != null) throw openError!;
              final args = call.arguments as Map;
              openId = args['id'] as int;
              openProtocol = args['protocol'] as String;
              return null;
            case 'write':
              final bytes = (call.arguments as Map)['bytes'] as Uint8List;
              written.add(bytes);
              onWrite?.call(bytes);
              return null;
            case 'close':
              return null;
          }
          return null;
        });
  }

  Future<void> emit(String method, [Object? arguments]) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            ExternalAccessoryLink.channelName,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, arguments),
            ),
            (_) {},
          );

  Future<void> data(List<int> bytes) => emit('data', Uint8List.fromList(bytes));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeNative native;
  late ExternalAccessorySppService service;

  setUp(() {
    native = _FakeNative()..install();
    service = ExternalAccessorySppService();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test(
    'only accessories that speak the declared protocol are listed',
    () async {
      native.connected = [
        _accessory(),
        _accessory(id: 8, name: 'Other', serial: 'SN2', protocols: const []),
        {'id': 'nope'},
      ];
      final list = await service.accessories();
      expect(list.map((a) => a.name), ['PT-P710BT1234']);
      expect(list.single.deviceId, 'ea:SN1');
      expect(list.single.manufacturer, 'Brother');
    },
  );

  test('an accessory with no serial is filed under its name', () {
    const a = ExternalAccessory(connectionId: 1, name: 'QL-1110NWB5678');
    expect(a.deviceId, 'ea:QL-1110NWB5678');
  });

  test('pair is a no-op for a connected accessory', () async {
    native.connected = [_accessory()];
    await service.pair('ea:SN1');
    expect(native.calls, isNot(contains('showPicker')));
  });

  test('pair opens the system sheet when nothing is connected', () async {
    native.onPicker = () => native.connected = [_accessory()];
    await service.pair('ea:SN1');
    expect(native.calls, contains('showPicker'));
  });

  test(
    'a cancelled sheet, and one that connected something else, say so',
    () async {
      native.onPicker = () =>
          throw PlatformException(code: 'picker_cancelled', message: 'x');
      await expectLater(
        service.pair('ea:SN1'),
        throwsA(
          isA<ClassicSppException>().having(
            (e) => e.message,
            'message',
            'No printer was chosen.',
          ),
        ),
      );
      native.onPicker = () =>
          native.connected = [_accessory(id: 9, serial: 'OTHER', name: 'X')];
      await expectLater(
        service.pair('ea:SN1'),
        throwsA(
          isA<ClassicSppException>().having(
            (e) => e.message,
            'message',
            contains('not connected to this iPhone yet'),
          ),
        ),
      );
    },
  );

  test(
    'an id from a BLE scan resolves only when one printer is connected',
    () async {
      native.connected = [_accessory()];
      await service.pair('6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
      native.connected = [_accessory(), _accessory(id: 8, serial: 'SN2')];
      await expectLater(
        service.pair('6E400001-B5A3-F393-E0A9-E50E24DCCA9E'),
        throwsA(
          isA<ClassicSppException>().having(
            (e) => e.message,
            'message',
            contains('More than one certified printer'),
          ),
        ),
      );
    },
  );

  test('a status request opens the session, writes, and returns one frame '
      'however the bytes are split', () async {
    native.connected = [_accessory()];
    final frame = _status();
    native.onWrite = (_) {
      native.data(frame.sublist(0, 10));
      native.data([...frame.sublist(10), 0xAA, 0xBB]);
    };
    final reply = await service.request('ea:SN1', [0x1B, 0x69, 0x53]);
    expect(reply, frame);
    expect(native.openId, 7);
    expect(native.openProtocol, brotherAccessoryProtocol);
    expect(native.written.single, [0x1B, 0x69, 0x53]);
    expect(native.calls.last, 'close');
  });

  test('a reply that is not a Brother status is refused', () async {
    native.connected = [_accessory()];
    native.onWrite = (_) => native.data(List.filled(32, 0x11));
    await expectLater(
      service.request('ea:SN1', [1]),
      throwsA(
        isA<ClassicSppException>().having(
          (e) => e.message,
          'message',
          contains('not a Brother status'),
        ),
      ),
    );
    expect(native.calls.last, 'close');
  });

  test('silence is a timeout, with the session closed after', () async {
    native.connected = [_accessory()];
    await expectLater(
      service.request('ea:SN1', [1], timeout: const Duration(milliseconds: 30)),
      throwsA(
        isA<ClassicSppException>().having(
          (e) => e.message,
          'message',
          contains('did not answer its status request'),
        ),
      ),
    );
    expect(native.calls.last, 'close');
  });

  test('the accessory going away mid-request is reported as that', () async {
    native.connected = [_accessory()];
    native.onWrite = (_) => native.emit('closed');
    await expectLater(
      service.request('ea:SN1', [1]),
      throwsA(
        isA<ClassicSppException>().having(
          (e) => e.message,
          'message',
          contains('disconnected before it answered'),
        ),
      ),
    );
  });

  test(
    'an accessory that is not connected fails before anything opens',
    () async {
      await expectLater(
        service.request('ea:SN1', [1]),
        throwsA(isA<ClassicSppException>()),
      );
      expect(native.calls, isNot(contains('open')));
    },
  );

  test('iOS refusing the session is put in words', () async {
    native.connected = [_accessory()];
    native.openError = PlatformException(code: 'open_failed');
    await expectLater(
      service.request('ea:SN1', [1]),
      throwsA(
        isA<ClassicSppException>().having(
          (e) => e.message,
          'message',
          contains('would not open the printer'),
        ),
      ),
    );
  });

  test('a job returns every status frame up to the one that ends it', () async {
    native.connected = [_accessory()];
    native.onWrite = (_) {
      // Phase change, then completed (0x01), then a stray frame after.
      native.data(_status(0x06));
      native.data([..._status(0x01), ..._status(0x00)]);
    };
    final frames = await service.sendJob(
      'ea:SN1',
      List.filled(100, 0x42),
      stopOffset: 18,
      stopValues: const {0x01, 0x02, 0x04},
    );
    expect(frames.map((f) => f[18]), [0x06, 0x01]);
    expect(native.written.single, hasLength(100));
    expect(native.calls.last, 'close');
  });

  test(
    'a job the printer never finishes times out in the job\'s words',
    () async {
      native.connected = [_accessory()];
      native.onWrite = (_) => native.data(_status(0x06));
      await expectLater(
        service.sendJob(
          'ea:SN1',
          [1, 2, 3],
          stopOffset: 18,
          stopValues: const {0x01},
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
    },
  );

  test('two requests take turns on the one session', () async {
    native.connected = [_accessory()];
    var opens = 0;
    native.onWrite = (bytes) {
      opens++;
      native.data(_status(bytes.first));
    };
    final both = await Future.wait([
      service.request('ea:SN1', [0]),
      service.request('ea:SN1', [0]),
    ]);
    expect(both, hasLength(2));
    expect(opens, 2);
    final order = native.calls.where((c) => c == 'open' || c == 'close');
    expect(order, ['open', 'close', 'open', 'close']);
  });
}
