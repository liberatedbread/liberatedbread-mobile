// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert' show ascii;

import '../core/entity_live_value.dart';
import '../core/hex.dart';
import '../core/log.dart';
import 'reading_history_store.dart';
import 'spec_codec.dart';

/// How much of what an entity sends is worth keeping.
enum RecordPolicy {
  /// All of it: each value arrives because somebody took a measurement.
  everyReading,

  /// What a scale comes to rest at, not the climb there.
  settled,

  /// Now and then: a value that is always there, and moves slowly.
  sampled,
}

typedef RecordedEntity = ({EntityDto entity, RecordPolicy policy});

/// What a sampled reading has to move by to be kept before its time, by
/// `device_class`. Also the list of what is sampled at all.
const _sampledSteps = <String, double>{
  'temperature': 0.5,
  'humidity': 2,
  'pressure': 1,
  'atmospheric_pressure': 1,
  'carbon_dioxide': 50,
  'carbon_monoxide': 2,
  'volatile_organic_compounds': 50,
  'volatile_organic_compounds_parts': 50,
  'aqi': 10,
  'pm1': 5,
  'pm25': 5,
  'pm10': 5,
  _radon: 20,
};

/// Radon has no `device_class`: its unit is what gives it away.
const _radon = 'radon';
const _radonUnits = {'Bq/m³', 'pCi/L'};

String? _sampledClass(EntityDto entity) =>
    _radonUnits.contains(entity.unit) ? _radon : entity.deviceClass;

/// The entities whose readings somebody may want back, and how many of them.
///
/// Only instruments: a rangefinder, a scale, a thermometer, a breathalyser,
/// an air sensor. A scooter's or a treadmill's `distance` is a counter that
/// streams, and a list of those would bury the point of keeping one.
List<RecordedEntity> recordedEntities(DeviceSpecDto spec) => [
  for (final entity in spec.entities)
    if (entity.stateCharacteristic != null && entity.hasFormat)
      if (_policyFor(spec, entity) case final policy?)
        (entity: entity, policy: policy),
];

RecordPolicy? _policyFor(DeviceSpecDto spec, EntityDto entity) {
  final kind = spec.categoryHierarchy;
  final isSensor = entity.platform == null || entity.platform == 'sensor';
  if (entity.canNotify) {
    if (entity.deviceClass == 'distance' &&
        kind.firstOrNull == 'measurement' &&
        kind.contains('distance')) {
      return RecordPolicy.everyReading;
    }
    if (isSensor &&
        entity.deviceClass == 'weight' &&
        (spec.category == 'scale' || kind.contains('body_composition'))) {
      return RecordPolicy.settled;
    }
    if (isSensor &&
        (entity.deviceClass == 'temperature' && kind.contains('thermometry') ||
            spec.category == 'health' &&
                (entity.valueField?.startsWith('breath_alcohol') ?? false))) {
      return RecordPolicy.everyReading;
    }
  }
  return isSensor &&
          spec.category == 'sensor' &&
          _sampledSteps.containsKey(_sampledClass(entity))
      ? RecordPolicy.sampled
      : null;
}

/// Turns what an instrument sends into kept readings, and says in the log
/// what each of a distance meter's frames was.
///
/// Fed from the connection's own subscriptions ([add]) and from the reading
/// cards ([take]). A card exists only while it is near the screen, and only
/// from some time after the device started talking, so where the connection
/// has a subscription of its own that is the one that counts.
class ReadingRecorder {
  final String deviceName;
  final String specYaml;
  final List<RecordedEntity> entities;
  SpecCodec codec;
  final void Function(SavedReading reading) onReading;

  /// The last reading kept of an entity, on this connection or an earlier one.
  final SavedReading? Function(String entity)? latest;

  ReadingRecorder({
    required this.deviceName,
    required this.specYaml,
    required this.entities,
    required this.codec,
    required this.onReading,
    this.latest,
  });

  /// The most a sampled reading is kept, however much it moves, and the least,
  /// however little. Each one kept rewrites the device's whole list.
  static const _soonest = Duration(minutes: 1);
  static const _interval = Duration(minutes: 5);

  /// How long a scale shows the same weight before it is taken as the weight.
  static const settleTime = Duration(seconds: 2);

  /// One frame at a time: each decode is its own trip to Rust, and two in
  /// flight can come back in the wrong order.
  Future<void> _queue = Future.value();

  /// The characteristics [add] has been hearing from, which a card showing the
  /// same notifications must not record a second time.
  final Set<String> _streamed = {};

  /// Weights not yet at rest for [settleTime], and the last one each entity
  /// showed.
  final Map<String, Timer> _settling = {};
  final Map<String, String> _weights = {};

  void dispose() {
    for (final timer in _settling.values) {
      timer.cancel();
    }
    _settling.clear();
  }

  /// A new connection: nothing is subscribed yet, and [codec] holds none of
  /// the last one's half-received frames.
  void restart(SpecCodec codec) {
    this.codec = codec;
    _streamed.clear();
    _weights.clear();
  }

  Iterable<RecordedEntity> _on(String charUuid) => entities.where(
    (e) =>
        normalizeUuid(e.entity.stateCharacteristic!) == normalizeUuid(charUuid),
  );

  /// Take one notification. Never throws.
  Future<void> add(String serviceUuid, String charUuid, List<int> bytes) {
    final on = _on(charUuid).toList();
    if (on.isEmpty) return Future.value();
    _streamed.add(normalizeUuid(charUuid));
    final at = DateTime.now();
    if (on.every(
      (e) => e.policy == RecordPolicy.sampled && _tooSoon(e.entity.name, at),
    )) {
      return Future.value();
    }
    return _queue = _queue.then(
      (_) => _decode(on, serviceUuid, charUuid, bytes, at),
    );
  }

  /// Take what a card is showing. [pushed] says the device sent it, rather
  /// than the app reading it: a meter read on connecting still holds its last
  /// measurement, which is not a new one.
  void take(EntityLiveValue value, {required bool pushed}) {
    final char = value.entity.stateCharacteristic;
    if (char == null || _streamed.contains(normalizeUuid(char))) return;
    final recorded = _on(
      char,
    ).where((e) => e.entity.name == value.entity.name).firstOrNull;
    if (recorded == null) return;
    if (!pushed && recorded.policy != RecordPolicy.sampled) return;
    _keep(recorded.policy, value, DateTime.now());
  }

  Future<void> _decode(
    List<RecordedEntity> on,
    String serviceUuid,
    String charUuid,
    List<int> bytes,
    DateTime at,
  ) async {
    // Only what a tape measure says goes in the log, which people share: a
    // weight or a temperature is nobody else's.
    final logged = on.any((e) => e.entity.deviceClass == 'distance');
    try {
      final decoded = await codec.decodeValue(
        specYaml: specYaml,
        serviceUuid: serviceUuid,
        charUuid: charUuid,
        bytes: bytes,
      );
      // A family's spec can bind one name twice, once for each model.
      final kept = <String>{};
      for (final (:entity, :policy) in on) {
        final value = EntityLiveValue(
          entity: entity,
          status: EntityValueStatus.live,
          decoded: decoded,
        );
        final text = value.display;
        if (text == null || !kept.add(entity.name)) continue;
        if (logged) {
          final unit = value.unit;
          Log.ble.info(
            '$deviceName: ${entity.name} $text${unit == null ? '' : ' $unit'} '
            '(from ${describeFrame(bytes)})',
          );
        }
        _keep(policy, value, at);
      }
      if (kept.isEmpty && logged) {
        // Not an error: this is how a meter says it is switching off, and
        // probably how it says a measurement failed.
        Log.ble.info(
          '$deviceName sent something other than a reading: '
          '${describeFrame(bytes)}',
        );
      }
    } catch (e) {
      Log.ble.warning(
        'could not read what $deviceName sent'
        '${logged ? ': ${describeFrame(bytes)}' : ''}',
        error: e,
      );
    }
  }

  void _keep(RecordPolicy policy, EntityLiveValue value, DateTime at) {
    final entity = value.entity;
    final text = value.display;
    final number = value.decodedNumber;
    if (text == null) return;
    final reading = SavedReading(
      text: text,
      unit: value.unit,
      at: at,
      entity: entity.name,
      value: number != null && number.isFinite ? number : null,
    );
    // "No probe" is not a temperature. A meter's own words are kept: they are
    // its answer to a button somebody pressed.
    final isNumber = reading.value != null && value.primary?.valueLabel == null;
    if (!isNumber && entity.deviceClass != 'distance') return;
    switch (policy) {
      case RecordPolicy.everyReading:
        onReading(reading);
      case RecordPolicy.settled:
        _settle(reading);
      case RecordPolicy.sampled:
        if (_isDue(reading, _sampledSteps[_sampledClass(entity)]!)) {
          onReading(reading);
        }
    }
  }

  void _settle(SavedReading reading) {
    final name = reading.entity;
    final shown = _weights[name];
    _weights[name] = reading.text;
    if (reading.text == shown) return;
    _settling.remove(name)?.cancel();
    // The one kept just before a reconnect counts: a scale can still be
    // showing it. Yesterday's does not, however alike the two are.
    final since = _since(name, reading.at);
    if (shown == null &&
        since != null &&
        since < _interval &&
        latest!(name)!.text == reading.text) {
      return;
    }
    // Empty, or a cup taken off after it was tared.
    if (reading.value! <= 0) return;
    _settling[name] = Timer(settleTime, () {
      _settling.remove(name);
      onReading(reading);
    });
  }

  Duration? _since(String entity, DateTime at) =>
      switch (latest?.call(entity)) {
        // Not one from the future: a clock put back must not stop the list.
        final last? when !last.at.isAfter(at) => at.difference(last.at),
        _ => null,
      };

  bool _tooSoon(String entity, DateTime at) =>
      (_since(entity, at) ?? _soonest) < _soonest;

  bool _isDue(SavedReading reading, double step) {
    final since = _since(reading.entity, reading.at);
    if (since == null || since >= _interval) return true;
    if (since < _soonest) return false;
    final last = latest!(reading.entity)!;
    return last.value == null || (reading.value! - last.value!).abs() >= step;
  }
}

/// [bytes] for a log line: as text when that is what they are (trailing zero
/// padding aside), in hex otherwise.
String describeFrame(List<int> bytes) {
  var end = bytes.length;
  while (end > 0 && bytes[end - 1] == 0) {
    end--;
  }
  final text = bytes.sublist(0, end);
  if (text.isNotEmpty && text.every((b) => b >= 0x20 && b < 0x7f)) {
    return '"${ascii.decode(text)}"';
  }
  return bytes.isEmpty ? 'nothing' : bytesToHex(bytes);
}
