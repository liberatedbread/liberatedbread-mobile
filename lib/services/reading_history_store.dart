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

  const SavedReading({required this.text, required this.at, this.unit});

  Map<String, dynamic> toJson() => {
    'text': text,
    if (unit != null) 'unit': unit,
    'at': at.toIso8601String(),
  };

  /// Null for a record that cannot be read, so it costs only itself.
  static SavedReading? fromJson(Map<String, dynamic> json) {
    final text = json['text'];
    final unit = json['unit'];
    final at = json['at'];
    final parsed = at is String ? DateTime.tryParse(at) : null;
    if (text is! String || text.isEmpty || parsed == null) return null;
    return SavedReading(
      text: text,
      unit: unit is String ? unit : null,
      at: parsed,
    );
  }
}

/// Measurements a measuring tool sent, newest first, kept per device in the
/// app's own preferences so they are still here on the next connection.
class ReadingHistoryStore {
  final SharedPreferences _prefs;

  ReadingHistoryStore(this._prefs);

  /// A meter in continuous mode sends a reading every moment or so; past this
  /// the oldest go.
  static const maxReadings = 200;

  static String _key(String deviceId) => 'reading_history_v1:$deviceId';

  List<SavedReading> load(String deviceId) =>
      loadPrefsJsonList(_prefs, _key(deviceId), SavedReading.fromJson);

  Future<void> save(String deviceId, List<SavedReading> readings) =>
      savePrefsJsonList(
        _prefs,
        _key(deviceId),
        readings.take(maxReadings).toList(),
        (reading) => reading.toJson(),
      );

  Future<void> clear(String deviceId) => _prefs.remove(_key(deviceId));
}
