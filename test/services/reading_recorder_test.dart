// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The laser meter's own spec through the real Rust codec: what is kept, what
// is only logged, and which devices keep anything. Skipped without the host
// library, like every FFI-backed suite.
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/services/reading_history_store.dart';
import 'package:liberated_bread_mobile/services/reading_recorder.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/host_rust_lib.dart';

const _service = '0000f150-0000-1000-8000-00805f9b34fb';
const _data = '0000f154-0000-1000-8000-00805f9b34fb';
const _specs = 'vendor/protocol-specs/device-specs/devices';

List<int> _frame(String text) => [
  ...text.codeUnits,
  ...List.filled(10 - text.length, 0),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final codec = RealSpecCodec();
  useHostRustLib();

  test('keeps the meter\'s readings in order and logs every frame', () async {
    if (skipUnlessRust()) return;
    final yaml = await rootBundle.loadString(
      '$_specs/jlx-laser-distance-meter.yaml',
    );
    final entities = recordedEntities(await codec.loadDeviceSpec(yaml));
    expect(entities.single.entity.name, 'Distance');
    expect(entities.single.policy, RecordPolicy.everyReading);

    final lines = <String>[];
    final sink = Log.sink;
    Log.sink = (r) => lines.add(r.message);
    addTearDown(() => Log.sink = sink);
    final kept = <SavedReading>[];
    final recorder = ReadingRecorder(
      deviceName: 'Meter',
      specYaml: yaml,
      entities: entities,
      codec: codec,
      onReading: kept.add,
    );
    await Future.wait([
      recorder.add(_service, _data, _frame('A02.509b')),
      recorder.add(_service, _data, _frame('B02.572b')),
      recorder.add(_service, _data, _frame('Zbleoff')),
      // Another characteristic's traffic is not this recorder's.
      recorder.add(_service, '2a19', [100]),
    ]);

    expect(kept.map((r) => '${r.text} ${r.unit}'), ['2.509 m', '2.572 m']);
    expect(lines.where((l) => l.startsWith('Meter')), [
      'Meter: Distance 2.509 m (from "A02.509b")',
      'Meter: Distance 2.572 m (from "B02.572b")',
      'Meter sent something other than a reading: "Zbleoff"',
    ]);
  });

  test('a scooter\'s distance counter is not kept', () async {
    if (skipUnlessRust()) return;
    final yaml = await rootBundle.loadString('$_specs/exway-eskate.yaml');
    expect(recordedEntities(await codec.loadDeviceSpec(yaml)), isEmpty);
  });

  test('frames are logged as text only when they are text', () {
    expect(describeFrame(_frame('error1')), '"error1"');
    expect(describeFrame([0x03, 0x0d, 0x0a]), '03 0d 0a');
    expect(describeFrame([0, 0]), '00 00');
    expect(describeFrame([]), 'nothing');
  });

  test('the store keeps the newest, and skips what it cannot read', () async {
    SharedPreferences.setMockInitialValues({
      'reading_history_v1:bad': '[{"text":"1"},{"text":"2","at":"2026-12-24"}]',
    });
    final store = ReadingHistoryStore(await SharedPreferences.getInstance());
    final old = store.load('bad').single;
    expect((old.text, old.entity, old.value), ('2', 'Distance', 2));

    await store.save('d', [
      for (var i = 0; i < ReadingHistoryStore.maxReadings + 5; i++)
        SavedReading(text: '$i', unit: 'm', at: DateTime(2026)),
    ]);
    final loaded = store.load('d');
    expect(loaded, hasLength(ReadingHistoryStore.maxReadings));
    // Another entity's readings are not crowded out by them.
    final weight = SavedReading(
      text: '1.5',
      at: DateTime(2025),
      entity: 'Weight',
      value: 1.5,
    );
    await store.save('two', [...loaded, weight]);
    final last = store.load('two').last;
    expect((last.entity, last.value), ('Weight', 1.5));
    expect((loaded.first.text, loaded.first.unit), ('0', 'm'));
    expect(loaded.first.at, DateTime(2026));

    await store.clear('d');
    expect(store.load('d'), isEmpty);
    expect(store.load('bad'), hasLength(1));
  });
}
