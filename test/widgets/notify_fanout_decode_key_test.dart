// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A raw GATT tile (DecodedValueWidget) and an entity card
// (EntityValueBuilder) for the same characteristic are mounted together —
// the GATT browser keeps its children alive — and both decode every
// notification. For a framed characteristic each decode PUSHES the packet
// into the connection's reassembly buffer, so the two must present the
// codec with the same key and the very same bytes, or one packet is pushed
// twice. The codec side of that guarantee is pinned with the real Rust in
// test/services/ble_stream_codec_test.dart.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/decoded_value_widget.dart';
import 'package:liberated_bread_mobile/widgets/entity_value.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

const _svc = '331a36f5-2459-45ea-9d95-6142f0c4b307';
const _char = 'a73e9a10-628f-4494-a099-12efaf72258f';

const _reading = DecodedValueDto(
  name: 'battery_voltage',
  valueType: 'int',
  display: '36',
  intValue: 36,
  rawNumber: 36.0,
  decodedNumber: 36.0,
  decodedText: '36',
  decimals: 0,
  scale: 1.0,
);

/// Records the bytes each decode was handed AS IS — [FakeSpecCodec] keeps a
/// copy, and identity is the point here.
class _IdentityCodec extends FakeSpecCodec {
  _IdentityCodec() : super(decoded: const [_reading]);

  final List<List<int>> handed = [];

  @override
  Future<List<DecodedValueDto>> decodeValue({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required List<int> bytes,
  }) {
    handed.add(bytes);
    return super.decodeValue(
      specYaml: specYaml,
      serviceUuid: serviceUuid,
      charUuid: charUuid,
      bytes: bytes,
    );
  }
}

void main() {
  testWidgets(
    'the raw GATT tile and the entity card decode one packet under one key',
    (tester) async {
      final notify = StreamController<List<int>>.broadcast();
      addTearDown(notify.close);
      final ble = FakeBleService(
        servicesToReturn: const [
          BleDiscoveredService(
            uuid: _svc,
            characteristics: [
              BleDiscoveredCharacteristic(
                uuid: _char,
                canRead: false,
                canWrite: false,
                canNotify: true,
              ),
            ],
          ),
        ],
        notifyStream: notify.stream,
      );
      final codec = _IdentityCodec();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(ble),
            specCodecProvider.overrideWithValue(codec),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  const DecodedValueWidget(
                    deviceId: 'd',
                    serviceUuid: _svc,
                    specYaml: 'y',
                    specChar: CharacteristicDto(
                      uuid: _char,
                      name: 'Peripheral TX',
                      canRead: false,
                      canWrite: false,
                      canNotify: true,
                      commands: [],
                      formatFields: [],
                    ),
                    canRead: false,
                    canNotify: true,
                  ),
                  EntityValueBuilder(
                    deviceId: 'd',
                    serviceUuid: _svc,
                    entity: const EntityDto(
                      options: [],
                      name: 'Battery voltage',
                      platform: 'sensor',
                      stateCharacteristic: _char,
                      canNotify: true,
                      hasFormat: true,
                      onWhenNonzero: false,
                      actions: [],
                      variants: [],
                    ),
                    specYaml: 'y',
                    builder: (context, value) => const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(ble.liveSubscriberCount[_char], 2, reason: 'both are listening');

      final packet = <int>[0x40, 58, 0, 0x31, 0xa0];
      notify.add(packet);
      await tester.pumpAndSettle();

      final calls = codec.decodeCalls;
      expect(calls, hasLength(2), reason: 'one decode per mounted consumer');
      for (final call in calls) {
        // The GATT tile used to leave the service out, so the codec saw two
        // different keys for one packet and pushed it twice.
        expect(call.serviceUuid, _svc);
        expect(call.charUuid, _char);
      }
      // The same instance, which is what lets the codec tell one packet
      // asked for twice from a device that sent the same bytes twice.
      expect(codec.handed, hasLength(2));
      expect(codec.handed.every((bytes) => identical(bytes, packet)), isTrue);
    },
  );
}
