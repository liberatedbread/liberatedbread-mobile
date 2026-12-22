// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The BLE layer and the per-connection stream codec together: every
// subscriber to one characteristic must be handed the SAME List<int> per
// notification, because that identity is how the codec knows two widgets'
// decodes are one packet and pushes it into the reassembly buffer once.
//
// flutter_blue_plus_linux reads each value out of BlueZ once per listener, so
// listeners there get equal but distinct copies. Unless RealBleService fans
// one upstream listener out to its subscribers, a split frame then goes into
// the buffer once per subscriber (head, head, tail, tail) and never decodes.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/real_ble_service.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/emulated_ble.dart';
import '../helpers/host_rust_lib.dart';

const _bikeId = 'AA:BB:CC:DD:EE:61';
const _service = '331a36f5-2459-45ea-9d95-6142f0c4b307';
const _char = 'a73e9a10-628f-4494-a099-12efaf72258f';

// A long frame of opcode 0x2031 whose payload is 36 000 mV, split in two.
const _frame = [0x40, 2, 0, 0x31, 0x20, 0xa0, 0x8c, 0x7f, 1];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late EmulatedBleAdapter ble;
  late bool rustReady;
  late String yaml;

  setUpAll(() async {
    ble = EmulatedBleAdapter.install();
    rustReady = await initHostRustLib();
    yaml = File(
      'vendor/protocol-specs/device-specs/devices/gocycle-ebike.yaml',
    ).readAsStringSync();
  });

  setUp(() => ble.reset());

  for (final copies in [true, false]) {
    test('two subscribers see one instance per notification and a split '
        'frame decodes once each (per-listener copies: $copies)', () async {
      ble.copyValuesPerListener = copies;
      final bike = ble.add(
        EmulatedPeripheral(
          id: _bikeId,
          name: 'Gocycle',
          services: [
            EmulatedService(
              uuid: _service,
              characteristics: [
                EmulatedCharacteristic(uuid: _char, canNotify: true),
              ],
            ),
          ],
        ),
      );
      final service = RealBleService();
      await service.connect(_bikeId);

      final codec = RealSpecCodec(streamDecoding: true);
      final seen = [<List<int>>[], <List<int>>[]];
      final decodes = [
        <Future<List<DecodedValueDto>>>[],
        <Future<List<DecodedValueDto>>>[],
      ];
      final subs = [
        for (final i in [0, 1])
          service.subscribeCharacteristic(_bikeId, _service, _char).listen((
            bytes,
          ) {
            seen[i].add(bytes);
            if (rustReady) {
              decodes[i].add(
                codec.decodeValue(
                  specYaml: yaml,
                  serviceUuid: _service,
                  charUuid: _char,
                  bytes: bytes,
                ),
              );
            }
          }),
      ];
      await Future<void>.delayed(const Duration(milliseconds: 50));

      bike.pushNotification(_char, _frame.sublist(0, 4));
      bike.pushNotification(_char, _frame.sublist(4));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(seen[0], hasLength(2));
      expect(seen[1], hasLength(2));
      for (var n = 0; n < 2; n++) {
        expect(
          identical(seen[0][n], seen[1][n]),
          isTrue,
          reason: 'notification $n must reach both subscribers as one list',
        );
      }

      if (rustReady) {
        for (final mine in decodes) {
          final answers = await Future.wait(mine);
          expect(answers.first, isEmpty, reason: 'the head alone is partial');
          expect(answers.last.single.name, 'battery_voltage');
          expect(answers.last.single.decodedNumber, 36);
        }
      }

      for (final sub in subs) {
        await sub.cancel();
      }
      await service.disconnect(_bikeId);
    });
  }
}
