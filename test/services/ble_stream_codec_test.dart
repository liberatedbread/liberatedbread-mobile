// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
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

  const service = '331a36f5-2459-45ea-9d95-6142f0c4b307';
  const uuid = 'a73e9a10-628f-4494-a099-12efaf72258f';
  // A long frame of opcode 0x2031 whose payload is 36 000 mV, split in two.
  const frame = [0x40, 2, 0, 0x31, 0x20, 0xa0, 0x8c, 0x7f, 1];

  test(
    'cold stream orders fragments, fans one packet out, and isolates devices',
    () async {
      final a = RealSpecCodec(streamDecoding: true);
      final b = RealSpecCodec(streamDecoding: true);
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
    },
  );

  test(
    'both widget call paths push each packet into the buffer once',
    () async {
      // The entity card names the service; the raw GATT tile used to leave it
      // out, and the bounded memo keyed on it — so each fragment went in
      // twice (head, head, tail, tail) and no split frame ever decoded. Each
      // packet here is asked for in every shape a consumer has used, with
      // other characteristics' packets in between to flush any bounded memo.
      final codec = RealSpecCodec(streamDecoding: true);
      for (var round = 0; round < 3; round++) {
        for (final (index, packet) in [
          frame.sublist(0, 3),
          frame.sublist(3, 6),
          frame.sublist(6),
        ].indexed) {
          final answers = await Future.wait([
            codec.decodeValue(
              specYaml: yaml,
              serviceUuid: service,
              charUuid: uuid,
              bytes: packet,
            ),
            codec.decodeValue(specYaml: yaml, charUuid: uuid, bytes: packet),
            codec.decodeValue(
              specYaml: yaml,
              serviceUuid: service.toUpperCase(),
              charUuid: uuid.toUpperCase(),
              bytes: packet,
            ),
            for (var i = 0; i < 9; i++)
              codec
                  .decodeValue(
                    specYaml: yaml,
                    charUuid: '00002a00-0000-1000-8000-00805f9b34fb',
                    bytes: [0x41 + i],
                  )
                  .then((_) => const <DecodedValueDto>[])
                  .catchError((Object _) => const <DecodedValueDto>[]),
            codec.decodeValue(
              specYaml: yaml,
              serviceUuid: service,
              charUuid: uuid,
              bytes: packet,
            ),
          ]);
          final mine = [...answers.take(3), answers.last];
          if (index < 2) {
            expect(
              mine,
              everyElement(isEmpty),
              reason: 'round $round: partial',
            );
          } else {
            for (final answer in mine) {
              expect(answer.single.decodedNumber, 36, reason: 'round $round');
            }
          }
        }
      }
    },
  );

  test('one packet per service is pushed once when a characteristic UUID '
      'repeats under two services', () async {
    // The spec's one framed service again under a second UUID: two
    // reassembly buffers in Rust, one per (service, characteristic). Packets
    // for the two interleave, and a second widget then asks for the first
    // service's packet again — the same list, so the same push.
    const twin = '331a36f5-0000-45ea-9d95-6142f0c4b307';
    final lines = yaml.split('\n');
    final start = lines.indexOf('  - uuid: "$service"');
    final end = lines.indexOf('features:');
    final twinYaml = [
      ...lines.sublist(0, end),
      ...lines
          .sublist(start, end)
          .map((l) => l == '  - uuid: "$service"' ? '  - uuid: "$twin"' : l),
      ...lines.sublist(end),
    ].join('\n');
    final codec = RealSpecCodec(streamDecoding: true);
    Future<List<DecodedValueDto>> decode(String svc, List<int> bytes) =>
        codec.decodeValue(
          specYaml: twinYaml,
          serviceUuid: svc,
          charUuid: uuid,
          bytes: bytes,
        );
    for (final packets in [
      [frame.sublist(0, 4), frame.sublist(4)],
      [frame.sublist(0, 4), frame.sublist(4)],
    ]) {
      for (final (index, packet) in packets.indexed) {
        final first = await decode(service, packet);
        expect(await decode(twin, [...packet]), first);
        // The second widget on the first service, after the twin's packet.
        final second = await decode(service.toUpperCase(), packet);
        if (index == 0) {
          expect([first, second], everyElement(isEmpty));
        } else {
          expect(first.single.decodedNumber, 36);
          expect(second.single.decodedNumber, 36);
        }
      }
    }
  });

  test('equal but distinct packets are separate pushes', () async {
    // Identity, not equality: a device that repeats a fragment really did
    // send it twice, and the stream must see both.
    final codec = RealSpecCodec(streamDecoding: true);
    final whole = [...frame];
    expect(
      (await codec.decodeValue(
        specYaml: yaml,
        charUuid: uuid,
        bytes: whole,
      )).single.decodedNumber,
      36,
    );
    expect(
      (await codec.decodeValue(
        specYaml: yaml,
        charUuid: uuid,
        bytes: [...frame],
      )).single.decodedNumber,
      36,
    );
  });

  test('the shared codec keeps no partial frame between reads', () async {
    // The process-wide codec serves every device using this YAML; a half
    // frame from one must never complete with another's bytes — warm
    // (held parse) or cold.
    final shared = RealSpecCodec();
    for (var i = 0; i < 2; i++) {
      expect(
        await shared.decodeValue(
          specYaml: yaml,
          charUuid: uuid,
          bytes: frame.sublist(0, 4),
        ),
        isEmpty,
      );
      expect(
        await shared.decodeValue(
          specYaml: yaml,
          charUuid: uuid,
          bytes: frame.sublist(4),
        ),
        isEmpty,
      );
    }
    expect(shared.heldParseCount, 1, reason: 'the warm door was exercised');
  });

  test('a stream spec that fails to parse reports the parser diagnostic', () {
    final codec = RealSpecCodec(streamDecoding: true);
    expect(
      codec.decodeValue(
        specYaml: 'device: [not, a, mapping',
        charUuid: uuid,
        bytes: const [0x40],
      ),
      throwsA(isNot(isA<StateError>())),
    );
  });

  test('a stream spec that fails to parse is not held', () async {
    // A rejected parse kept would be served to every later packet for the
    // life of the connection, and its spec text with it.
    final codec = RealSpecCodec(streamDecoding: true);
    for (final bytes in [
      [0x40],
      [0x41],
    ]) {
      await expectLater(
        codec.decodeValue(
          specYaml: 'device: [not, a, mapping',
          charUuid: uuid,
          bytes: bytes,
        ),
        throwsA(anything),
      );
      expect(codec.streamParseCount, 0);
    }
    await codec.decodeValue(specYaml: yaml, charUuid: uuid, bytes: frame);
    expect(codec.streamParseCount, 1);
  });
}
