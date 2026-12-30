// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:shared_preferences/shared_preferences.dart';

import 'prefs_json_list.dart';

/// One measurement a device sent, as it was shown.
class SavedReading {
  /// The number at the precision the device sent it, without its unit.
  final String text;
  final String? unit;

  /// When it reached the app. The devices kept here send no time of their own.
  final DateTime at;

  /// The spec's name for what was read: a device can have several.
  final String entity;

  /// [text] as a number in [unit], to draw and compare. Null for a reading
  /// that is not one.
  final double? value;

  /// What a reading saved before [entity] was: only distance meters had any.
  static const _unnamed = 'Distance';

  const SavedReading({
    required this.text,
    required this.at,
    this.unit,
    this.entity = _unnamed,
    this.value,
  });

  Map<String, dynamic> toJson() => {
    'text': text,
    if (unit != null) 'unit': unit,
    'at': at.toIso8601String(),
    'entity': entity,
    if (value != null) 'value': value,
  };

  /// Null for a record that cannot be read, so it costs only itself.
  static SavedReading? fromJson(Map<String, dynamic> json) {
    final text = json['text'];
    final unit = json['unit'];
    final parsed = jsonDateTime(json['at']);
    if (text is! String || text.isEmpty || parsed == null) return null;
    return SavedReading(
      text: text,
      unit: unit is String ? unit : null,
      at: parsed,
      entity: json['entity'] is String ? json['entity'] as String : _unnamed,
      value: switch (json['value']) {
        final num value => value.toDouble(),
        _ => double.tryParse(text),
      },
    );
  }
}

/// Readings a device sent, newest first, kept per device in the app's own
/// preferences so they are still here on the next connection.
///
/// PRIVACY: a scale's or a thermometer's readings are health data, and are
/// kept on the same terms as `HealthHistoryStore`'s: never sent by the app,
/// copied by the system's own backups, removed by [clear].
class ReadingHistoryStore {
  final SharedPreferences _prefs;

  ReadingHistoryStore(this._prefs);

  /// Kept of each entity. A meter in continuous mode sends a reading every
  /// moment or so; past this the oldest go.
  static const maxReadings = 200;

  /// [readings], newest first, without what is past [maxReadings].
  static List<SavedReading> capped(Iterable<SavedReading> readings) {
    final kept = <String, int>{};
    return [
      for (final reading in readings)
        if (kept.update(reading.entity, (n) => n + 1, ifAbsent: () => 1) <=
            maxReadings)
          reading,
    ];
  }

  static String _key(String deviceId) => 'reading_history_v1:$deviceId';

  List<SavedReading> load(String deviceId) =>
      loadPrefsJsonList(_prefs, _key(deviceId), SavedReading.fromJson);

  Future<void> save(String deviceId, List<SavedReading> readings) =>
      savePrefsJsonList(
        _prefs,
        _key(deviceId),
        capped(readings),
        (reading) => reading.toJson(),
      );

  Future<void> clear(String deviceId) => _prefs.remove(_key(deviceId));
}
