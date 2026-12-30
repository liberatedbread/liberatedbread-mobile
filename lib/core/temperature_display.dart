// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Temperatures in the unit the user reads, for showing and nothing else. What
// is sent to a device, kept in a history or forwarded to Home Assistant stays
// in the unit the device uses, so this is called where a value becomes text on
// screen and not where one is decoded.

import 'unit_display.dart';
import 'value_format.dart';

/// The unit the user wants to read temperatures in.
enum TemperatureUnit {
  asReported('As the device says', null),
  celsius('Celsius (°C)', '°C'),
  fahrenheit('Fahrenheit (°F)', '°F');

  final String label;
  final String? symbol;

  const TemperatureUnit(this.label, this.symbol);
}

/// A step between temperatures, which has no freezing point to count from:
/// an offset of 2 °C is 3.6 °F, and not 35.6.
final _difference = RegExp(
  'offset|calibration|delta|difference|hysteresis|dead ?band|swing',
  caseSensitive: false,
);

/// [value] in [show], or null where the device's own number and [unit] are
/// what to show: they already are in that unit, or this is not a temperature.
///
/// [name] is what the value is called, and [deviceClass] its class, to tell a
/// difference from a temperature. [decimals] is how finely the device's own
/// text says it.
///
/// Callers must not ask about a unit that is only a device setting: the same
/// number is °C or °F, and converting it would be a guess.
({String text, String unit})? convertedTemperature(
  double? value,
  String? unit,
  TemperatureUnit show, {
  required int decimals,
  String? name,
  String? deviceClass,
}) {
  final from = displayUnit(unit);
  final to = show.symbol;
  if (value == null || !value.isFinite || to == null || from == to) return null;
  if (_difference.hasMatch('$name $deviceClass')) return null;
  final converted = switch (from) {
    '°C' => value * 9 / 5 + 32,
    '°F' => (value - 32) * 5 / 9,
    _ => null,
  };
  if (converted == null) return null;
  final text = converted.toStringAsFixed(decimals);
  return (
    // Just below freezing rounds to "-0".
    text: double.parse(text) == 0 ? 0.0.toStringAsFixed(decimals) : text,
    unit: to,
  );
}

/// [text], a number in [unit], with that unit, or converted to [show].
String temperatureText(
  String text,
  String? unit,
  TemperatureUnit show, {
  String? name,
  String? deviceClass,
}) {
  final converted = convertedTemperature(
    double.tryParse(text),
    unit,
    show,
    decimals: decimalsIn(text),
    name: name,
    deviceClass: deviceClass,
  );
  if (converted != null) return '${converted.text} ${converted.unit}';
  final own = displayUnit(unit);
  return own == null ? text : '$text $own';
}
