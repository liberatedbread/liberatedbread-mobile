// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import '../helpers/host_rust_lib.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String yaml;
  setUpAll(() async {
    expect(await initHostRustLib(), isTrue);
    yaml = File(
      'vendor/protocol-specs/device-specs/devices/gocycle-ebike.yaml',
    ).readAsStringSync();
  });

  test(
    'cold stream orders fragments, memoises fanout, and isolates devices',
    () async {
      final a = RealSpecCodec(streamDecoding: true);
      final b = RealSpecCodec(streamDecoding: true);
      const uuid = 'a73e9a10-628f-4494-a099-12efaf72258f';
      final frame = [0x40, 2, 0, 0x31, 0x20, 0xa0, 0x8c, 0x7f, 1];
      final head = frame.sublist(0, 4);
      final tail = frame.sublist(4);
      final first = a.decodeValue(specYaml: yaml, charUuid: uuid, bytes: head);
      final duplicate = a.decodeValue(
        specYaml: yaml,
        charUuid: uuid,
        bytes: head,
      );
      final second = a.decodeValue(specYaml: yaml, charUuid: uuid, bytes: tail);
      expect(await first, isEmpty);
      expect(await duplicate, isEmpty);
      expect(
        await b.decodeValue(specYaml: yaml, charUuid: uuid, bytes: tail),
        isEmpty,
      );
      final decoded = await second;
      expect(decoded.single.name, 'battery_voltage');
      expect(decoded.single.decodedNumber, 36);
      expect(a.memoisedPacketCount, 2);
    },
  );
}
