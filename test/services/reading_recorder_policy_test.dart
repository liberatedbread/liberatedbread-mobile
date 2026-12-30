// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Which devices' readings are kept, and how many of them.
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/entity_live_value.dart';
import 'package:liberated_bread_mobile/services/reading_history_store.dart';
import 'package:liberated_bread_mobile/services/reading_recorder.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_spec_codec.dart';
import '../helpers/spec_dtos.dart';

EntityDto _entity(
  String name, {
  String? deviceClass,
  String? unit,
  String platform = 'sensor',
  String char = '2a6e',
  bool canNotify = true,
}) => EntityDto(
  options: const [],
  name: name,
  platform: platform,
  deviceClass: deviceClass,
  unit: unit,
  stateCharacteristic: char,
  canNotify: canNotify,
  hasFormat: true,
  valueField: name.toLowerCase().replaceAll(' ', '_'),
  onWhenNonzero: false,
  actions: const [],
  variants: const [],
);

DeviceSpecDto _spec(
  String category,
  List<EntityDto> entities, [
  List<String> kind = const [],
]) => testDeviceSpec(
  deviceName: 'Thing',
  manufacturer: 'Maker',
  manufacturerStatus: 'active',
  category: category,
  categoryHierarchy: kind,
  entities: entities,
);

DecodedValueDto _number(String field, double value, {String? label}) =>
    DecodedValueDto(
      name: field,
      valueType: 'uint',
      display: '$value',
      rawNumber: value,
      decodedNumber: value,
      decodedText: '$value',
      valueLabel: label,
    );

/// Drives one recorder at times of its own choosing, standing in for the
/// store with a list whose clock can be wound back.
class _Harness {
  final List<SavedReading> kept = [];
  final EntityDto entity;
  final FakeSpecCodec codec;
  late final ReadingRecorder recorder;

  _Harness(DeviceSpecDto spec, {FakeSpecCodec? codec})
    : entity = spec.entities.first,
      codec = codec ?? FakeSpecCodec() {
    recorder = ReadingRecorder(
      deviceName: 'Thing',
      specYaml: 'y',
      entities: recordedEntities(spec),
      codec: this.codec,
      onReading: (reading) => kept.insert(0, reading),
      latest: (name) => kept.where((r) => r.entity == name).firstOrNull,
    );
  }

  void show(double value, {bool pushed = true, String? label}) => recorder.take(
    EntityLiveValue(
      entity: entity,
      status: EntityValueStatus.live,
      decoded: [_number(entity.valueField!, value, label: label)],
    ),
    pushed: pushed,
  );

  void age(Duration by) {
    final last = kept.removeAt(0);
    kept.insert(
      0,
      SavedReading(
        text: last.text,
        unit: last.unit,
        entity: last.entity,
        value: last.value,
        at: last.at.subtract(by),
      ),
    );
  }

  List<double?> get values => [for (final r in kept.reversed) r.value];
}

void main() {
  Map<String, RecordPolicy> policies(DeviceSpecDto spec) => {
    for (final (:entity, :policy) in recordedEntities(spec))
      entity.name: policy,
  };

  test('an air sensor is sampled, without its battery and its states', () {
    expect(
      policies(
        _spec('sensor', [
          _entity('Temperature', deviceClass: 'temperature', canNotify: false),
          _entity('CO2', deviceClass: 'carbon_dioxide'),
          _entity('Radon 24h Average', unit: 'Bq/m³'),
          _entity('Battery', deviceClass: 'battery'),
          _entity('Signal', deviceClass: 'signal_strength'),
          _entity('Mode', deviceClass: 'enum'),
          _entity('Count'),
          _entity('Temperature Alarm', platform: 'binary_sensor'),
        ]),
      ),
      {
        'Temperature': RecordPolicy.sampled,
        'CO2': RecordPolicy.sampled,
        'Radon 24h Average': RecordPolicy.sampled,
      },
    );
  });

  test('one-shot instruments keep what somebody measured', () {
    expect(
      policies(
        _spec(
          'scale',
          [_entity('Weight', deviceClass: 'weight')],
          const ['measurement', 'other'],
        ),
      ),
      {'Weight': RecordPolicy.settled},
    );
    expect(
      policies(
        _spec(
          'health',
          [_entity('Temperature', deviceClass: 'temperature')],
          const ['measurement', 'health', 'thermometry'],
        ),
      ),
      {'Temperature': RecordPolicy.everyReading},
    );
    expect(policies(_spec('health', [_entity('Breath Alcohol', unit: '%')])), {
      'Breath Alcohol': RecordPolicy.everyReading,
    });
  });

  test('vehicles, treadmills and wearables keep nothing', () {
    for (final category in ['vehicle', 'treadmill', 'lock', 'wearable']) {
      expect(
        policies(
          _spec(category, [
            _entity('Trip', deviceClass: 'distance'),
            _entity('Motor', deviceClass: 'temperature'),
          ]),
        ),
        isEmpty,
        reason: category,
      );
    }
  });

  group('a sampled reading', () {
    late _Harness h;
    setUp(
      () => h = _Harness(
        _spec('sensor', [
          _entity('Temperature', deviceClass: 'temperature', unit: 'C'),
        ]),
      ),
    );

    test('is kept every five minutes, or sooner once it moves', () {
      h
        ..show(20)
        ..show(25);
      expect(h.values, [20], reason: 'not twice in a minute');

      h
        ..age(const Duration(minutes: 2))
        ..show(20.2);
      expect(h.values, [20], reason: 'it has hardly moved');
      h.show(20.5);
      expect(h.values, [20, 20.5]);

      h
        ..age(const Duration(minutes: 5))
        ..show(20.5);
      expect(h.values, [20, 20.5, 20.5]);
    });

    test('counts when the app read it, and never when it is a word', () {
      h.show(99, label: 'No probe');
      expect(h.kept, isEmpty);
      h.show(21, pushed: false);
      expect(h.values, [21]);
      expect((h.kept.single.unit, h.kept.single.entity), ('°C', 'Temperature'));
    });

    test('is not decoded for nothing', () async {
      final codec = FakeSpecCodec(decoded: [_number('temperature', 20)]);
      h = _Harness(
        _spec('sensor', [_entity('Temperature', deviceClass: 'temperature')]),
        codec: codec,
      );
      await h.recorder.add('s', '2a6e', [1]);
      await h.recorder.add('s', '2a6e', [2]);
      expect(h.values, [20]);
      expect(codec.decodeCalls, hasLength(1));
    });
  });

  test('a card does not record what the connection already has', () async {
    final codec = FakeSpecCodec(decoded: [_number('distance', 2)]);
    final h = _Harness(
      _spec(
        'sensor',
        [_entity('Distance', deviceClass: 'distance')],
        const ['measurement', 'distance'],
      ),
      codec: codec,
    );
    // Read on connecting: the last measurement, not a new one.
    h.show(1, pushed: false);
    expect(h.kept, isEmpty);

    await h.recorder.add('s', '2a6e', [2]);
    h.show(2);
    expect(h.values, [2]);

    // Reconnected to a device whose stream the connection does not open.
    h.recorder.restart(codec);
    h.show(3);
    expect(h.values, [2, 3]);
  });

  testWidgets('a scale keeps the weight it comes to rest at, once', (
    tester,
  ) async {
    final h = _Harness(
      _spec('scale', [_entity('Weight', deviceClass: 'weight', unit: 'kg')]),
    );
    h
      ..show(12)
      ..show(70.5);
    await tester.pump(const Duration(seconds: 1));
    h.show(71);
    await tester.pump(const Duration(seconds: 1));
    h.show(71);
    expect(h.kept, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(h.values, [71]);

    // Still standing there, then off it.
    h.show(71);
    await tester.pump(ReadingRecorder.settleTime);
    h.show(0);
    await tester.pump(ReadingRecorder.settleTime);
    expect(h.values, [71]);

    // Reconnected while it still shows the weight.
    h
      ..recorder.restart(h.codec)
      ..show(71);
    await tester.pump(ReadingRecorder.settleTime);
    expect(h.values, [71]);

    // The link dropped as it wavered, and it came back to the same weight.
    h
      ..show(40)
      ..recorder.restart(h.codec)
      ..show(71);
    await tester.pump(ReadingRecorder.settleTime);
    expect(h.values, [71]);

    // The same weight on another day is another reading.
    h
      ..age(const Duration(days: 1))
      ..recorder.restart(h.codec)
      ..show(71);
    await tester.pump(ReadingRecorder.settleTime);
    expect(h.values, [71, 71]);
    // Still showing it long after the reading.
    h
      ..recorder.restart(h.codec)
      ..show(71)
      ..age(const Duration(hours: 1))
      ..show(71);
    await tester.pump(ReadingRecorder.settleTime);
    expect(h.values, [71, 71]);

    // Left mid-climb.
    h.show(30);
    h.recorder.dispose();
    await tester.pump(ReadingRecorder.settleTime);
    expect(h.values, [71, 71]);
  });
}
