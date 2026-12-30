// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart' show immutable;
import 'package:shared_preferences/shared_preferences.dart';

import '../prefs_json_list.dart';

/// How one label printer was last set. Null leaves a setting to the printer.
@immutable
class PrinterChoices {
  final int? density;
  final int? paperType;

  /// How long its labels are; null for as long as what is on them.
  final double? lengthMm;

  const PrinterChoices({this.density, this.paperType, this.lengthMm});

  PrinterChoices copyWith({
    int? density,
    int? paperType,
    double? Function()? lengthMm,
  }) => PrinterChoices(
    density: density ?? this.density,
    paperType: paperType ?? this.paperType,
    lengthMm: lengthMm != null ? lengthMm() : this.lengthMm,
  );
}

/// Remembers [PrinterChoices] by [LabelPrintTarget.id], for the printers used
/// last: the stock in a printer seldom changes between two labels.
class PrinterChoicesStore {
  static const _key = 'label_printer_choices_v1';
  static const _maxPrinters = 20;

  final SharedPreferences _prefs;

  const PrinterChoicesStore(this._prefs);

  List<(String, PrinterChoices)> _load() =>
      loadPrefsJsonList(_prefs, _key, (json) {
        final id = jsonNonEmptyString(json['id']);
        if (id == null) return null;
        int? number(String key) => switch (json[key]) {
          final int value => value,
          _ => null,
        };
        return (
          id,
          PrinterChoices(
            density: number('density'),
            paperType: number('paperType'),
            lengthMm: switch (json['lengthMm']) {
              final num value => value.toDouble(),
              _ => null,
            },
          ),
        );
      });

  PrinterChoices get(String printerId) => _load()
      .firstWhere(
        (entry) => entry.$1 == printerId,
        orElse: () => (printerId, const PrinterChoices()),
      )
      .$2;

  Future<void> set(String printerId, PrinterChoices choices) =>
      savePrefsJsonList(
        _prefs,
        _key,
        [
          (printerId, choices),
          ..._load().where((entry) => entry.$1 != printerId),
        ].take(_maxPrinters).toList(),
        (entry) => {
          'id': entry.$1,
          'density': ?entry.$2.density,
          'paperType': ?entry.$2.paperType,
          'lengthMm': ?entry.$2.lengthMm,
        },
      );
}
