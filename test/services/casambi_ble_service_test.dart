// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Casambi session layer against a scripted node. The crypto is Rust's and
// is pinned there against the specs' vectors; here a stand-in codec whose
// frames can be read lets the tests check what the layer does with them: the
// order of the handshake on each generation, the numbering, the target, and
// what happens when the node refuses, says nothing or drops the link. The
// last group runs the real codec over FFI.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/casambi_ble_service.dart';
import 'package:liberated_bread_mobile/services/casambi_network_store.dart';
import 'package:liberated_bread_mobile/src/rust/api/casambi_api.dart' as rust;

import '../helpers/host_rust_lib.dart';

const _svc = CasambiBleService.serviceUuid;
const _char = CasambiBleService.sessionUuid;
const _network = CasambiNetwork(
  id: '0a1b2c3d4e5f',
  key: '0102030405060708090a0b0c0d0e0f10',
  keyId: 7,
);
const _level = [1, 128];

/// Frames anyone can read: `5e counter origin kind id body...`.
class _ReadableCodec implements CasambiCodec {
  bool accept = true;

  @override
  rust.CasambiHelloDto readHello(List<int> bytes) => switch (bytes.length) {
    8 => rust.CasambiHelloDto(
      evolution: false,
      nonce: Uint8List.fromList(bytes),
    ),
    23 => rust.CasambiHelloDto(
      evolution: true,
      nonce: Uint8List.fromList(bytes.sublist(7)),
    ),
    _ => throw StateError('not a greeting'),
  };

  @override
  Future<rust.CasambiAgreementDto> agree(List<int> nodePacket) async =>
      rust.CasambiAgreementDto(
        transportKey: Uint8List.fromList([9]),
        clientPublic: Uint8List.fromList([8]),
        reply: Uint8List.fromList([2, 0x0D]),
      );

  @override
  Uint8List signIn({
    required bool evolution,
    required CasambiNetwork network,
    required List<int> nonce,
    required List<int> transportKey,
  }) => Uint8List.fromList([0x51, evolution ? network.keyId : 0]);

  @override
  void checkAccess({
    required List<int> payload,
    required CasambiNetwork network,
    required rust.CasambiAgreementDto agreement,
  }) {
    if (!accept) throw StateError('refused');
  }

  @override
  rust.CasambiPacketDto open({
    required List<int> transportKey,
    required List<int> nonce,
    required int lastCounter,
    required List<int> frame,
  }) {
    if (frame.first != 0xE0) throw StateError('not a frame');
    return rust.CasambiPacketDto(
      counter: lastCounter + 1,
      payload: Uint8List.fromList(frame.sublist(1)),
    );
  }

  @override
  Uint8List seal({
    required bool evolution,
    required List<int> key,
    required List<int> nonce,
    required int counter,
    required int origin,
    required CasambiTarget target,
    required List<int> body,
  }) {
    if (body.first == 9) throw StateError('no such operation');
    return Uint8List.fromList([
      0x5E,
      counter,
      origin,
      target.kind.index,
      target.id,
      ...body,
    ]);
  }
}

/// A node on the other end of the link, as far as the layer can see one.
class _Node implements BleService {
  final bool evolution;

  /// Whether it answers once it is subscribed to.
  bool talks = true;
  List<int>? greeting;

  _Node({required this.evolution});

  final log = <String>[];
  final writes = <List<int>>[];
  final elsewhere = <String>[];
  final _notify = StreamController<List<int>>.broadcast();
  final _state = StreamController<BleConnectionState>.broadcast();

  void drop() => _state.add(BleConnectionState.disconnected);

  @override
  Future<List<int>> readCharacteristic(String d, String s, String c) async {
    log.add('read');
    return greeting ?? List.filled(evolution ? 23 : 8, 1);
  }

  @override
  Stream<List<int>> subscribeCharacteristic(String d, String s, String c) {
    log.add('subscribe');
    if (evolution && talks) {
      scheduleMicrotask(() => _notify.add([2, ...List.filled(64, 4)]));
    }
    return _notify.stream;
  }

  @override
  Future<void> writeCharacteristic(
    String d,
    String s,
    String c,
    List<int> value,
  ) async {
    if (c != _char) {
      elsewhere.add(c);
      return;
    }
    log.add('write');
    writes.add(value);
    if (!evolution || !talks) return;
    if (value.first == 2) _notify.add([3]);
    if (value.first == 0x51) {
      // Light state first, and noise, then the answer.
      _notify
        ..add([0xE0, 6, 1])
        ..add([0x00])
        ..add([0xE0, 5, 1]);
    }
  }

  @override
  Stream<BleConnectionState> connectionState(String deviceId) => _state.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _ReadableCodec codec;
  late CasambiNetwork? network;
  late CasambiTarget target;

  setUp(() {
    codec = _ReadableCodec();
    network = _network;
    target = CasambiTarget.network;
  });

  CasambiBleService over(_Node node) => CasambiBleService(
    node,
    codec: codec,
    networkOf: (_) async => network,
    targetOf: (_) => target,
    timeout: const Duration(milliseconds: 80),
    gap: Duration.zero,
  );

  Future<void> send(CasambiBleService ble, [List<int> body = _level]) =>
      ble.writeCharacteristic('light', _svc, _char, body);

  Matcher says(String text) => throwsA(
    isA<CasambiSessionException>().having(
      (e) => e.message,
      'message',
      contains(text),
    ),
  );

  test('a Classic session is read, subscribed to and signed in once', () async {
    final node = _Node(evolution: false);
    final ble = over(node);
    await Future.wait([
      send(ble),
      send(ble, [2]),
    ]);
    expect(node.log, ['read', 'subscribe', 'write', 'write', 'write']);
    expect(node.writes, [
      [0x51, 0],
      // The sign-in was number 1.
      [0x5E, 2, 1, CasambiTargetKind.network.index, 0, 1, 128],
      [0x5E, 3, 2, CasambiTargetKind.network.index, 0, 2],
    ]);
  });

  test('an Evolution session agrees a key and proves the network\'s', () async {
    final node = _Node(evolution: true);
    await send(over(node));
    expect(node.log, ['read', 'subscribe', 'write', 'write', 'write']);
    expect(node.writes, [
      [2, 0x0D],
      [0x51, 7],
      [0x5E, 2, 1, CasambiTargetKind.network.index, 0, 1, 128],
    ]);
  });

  test('an operation goes to what is picked when it is sent', () async {
    final node = _Node(evolution: false);
    final ble = over(node);
    target = const CasambiTarget(CasambiTargetKind.group, 4, 'Kitchen');
    final first = send(ble);
    target = CasambiTarget.network;
    await first;
    await send(ble);
    expect(node.writes[1].sublist(3, 5), [CasambiTargetKind.group.index, 4]);
    expect(node.writes[2].sublist(3, 5), [CasambiTargetKind.network.index, 0]);
  });

  test('a dropped link is a new session with new numbers', () async {
    final node = _Node(evolution: false);
    final ble = over(node);
    await send(ble);
    node.drop();
    await pumpEventQueue();
    await send(ble);
    expect(node.log.where((e) => e == 'read'), hasLength(2));
    expect(node.writes[2], [0x51, 0]);
    expect(node.writes[3][1], 2);
  });

  test('a key that changed is a new session too', () async {
    final node = _Node(evolution: false);
    final ble = over(node);
    await send(ble);
    network = CasambiNetwork(id: _network.id, key: 'f' * 32);
    await send(ble);
    expect(node.log.where((e) => e == 'read'), hasLength(2));
  });

  test('what goes wrong is said, and the next command starts over', () async {
    final node = _Node(evolution: true);
    final ble = over(node);

    network = null;
    await expectLater(send(ble), says('Sign in to the network first'));
    expect(node.log, isEmpty);
    network = _network;

    node.talks = false;
    await expectLater(send(ble), says('stopped answering'));
    node.talks = true;

    codec.accept = false;
    await expectLater(send(ble), says('did not accept this network\'s key'));
    codec.accept = true;

    node.greeting = [1, 2, 3];
    await expectLater(send(ble), says('version of Casambi'));
    node.greeting = null;

    await send(ble);
    await expectLater(send(ble, [9]), says('not something'));
    target = const CasambiTarget(CasambiTargetKind.scene, 1, 'Dinner');
    await expectLater(send(ble, [9]), says('A scene only takes'));
  });

  test('the session\'s characteristic is the session\'s to hear', () async {
    final node = _Node(evolution: true);
    final ble = over(node);
    var ended = false;
    final heard = <List<int>>[];
    final sub = ble
        .subscribeCharacteristic('light', _svc, _char)
        .listen(heard.add, onDone: () => ended = true);
    await pumpEventQueue();
    expect(node.log, isEmpty);
    expect(heard, isEmpty);
    expect(ended, isFalse);
    await sub.cancel();

    // Everything else is none of its business.
    await ble.writeCharacteristic('light', _svc, 'other', [1]);
    // However a platform spells the service.
    await ble.writeCharacteristic('light', 'FE4D', _char.toUpperCase(), _level);
    expect(node.writes.last.first, 0x5E);
    await ble.writeCharacteristicPackets('light', 'svc', 'more', [
      [1],
      [2],
    ]);
    expect(node.elsewhere, ['other', 'more', 'more']);
  });

  group('over the real codec', () {
    setUpAll(initHostRustLib);

    test('the channels are the ones Rust adopts the specs on', () {
      final channels = rust.casambiChannels();
      expect(channels.serviceUuid, _svc);
      expect(channels.sessionUuid, _char);
    });

    test('a Classic write is the spec\'s envelope', () async {
      final node = _Node(evolution: false)
        ..greeting = [0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6, 0x07, 0x18];
      final ble = CasambiBleService(
        node,
        networkOf: (_) async => _network,
        targetOf: (_) => CasambiTarget.network,
        gap: Duration.zero,
      );
      await send(ble);
      // selector, four bytes of CMAC, sequence, payload.
      expect(node.writes[0].length, 10);
      expect(node.writes[0].sublist(5), [0, 1, 0, 1, 0x0B]);
      expect(node.writes[1][0], 2);
      expect(node.writes[1].sublist(5), [0, 2, 0xF4, 0x44, 1, 200, 128]);
    });

    test('an Evolution node that is not one is refused', () async {
      final node = _Node(evolution: true)
        ..greeting = [1, 0x2B, 0x9E, 0, 5, 0x12, 0x34, ...List.filled(16, 1)];
      final ble = CasambiBleService(
        node,
        networkOf: (_) async => _network,
        targetOf: (_) => CasambiTarget.network,
      );
      // Its key is 64 fours, which is not a point on the curve.
      await expectLater(send(ble), says('did not accept'));
      expect(node.writes, isEmpty);
    });
  });
}
