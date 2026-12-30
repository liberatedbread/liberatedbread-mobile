// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/temperature_display.dart';

void main() {
  const f = TemperatureUnit.fahrenheit;
  const c = TemperatureUnit.celsius;

  test('converts either way, as finely as the device says it', () {
    expect(temperatureText('57', 'C', f), '135 °F');
    expect(temperatureText('21.4', '°C', f), '70.5 °F');
    expect(temperatureText('-40.0', 'degC', f), '-40.0 °F');
    expect(temperatureText('32', 'F', c), '0 °C');
    expect(temperatureText('31.9', 'F', c), '-0.1 °C');
    expect(temperatureText('31', '°F', c), '-1 °C');
    expect(temperatureText('32', 'F', c), isNot(contains('-')));
  });

  test('leaves everything else as the device says it', () {
    expect(temperatureText('57', 'C', TemperatureUnit.asReported), '57 °C');
    expect(temperatureText('57', 'C', c), '57 °C');
    expect(temperatureText('4000', 'K', f), '4000 K');
    expect(temperatureText('40', '%', f), '40 %');
    expect(temperatureText('165', null, f), '165');
    expect(temperatureText('Not plugged in', 'C', f), 'Not plugged in °C');
  });

  test('a difference is not a temperature', () {
    for (final name in ['Temperature Offset', 'calibration', 'Hysteresis']) {
      expect(temperatureText('2', 'C', f, name: name), '2 °C', reason: name);
    }
    expect(
      temperatureText('2', 'C', f, deviceClass: 'temperature_delta'),
      '2 °C',
    );
  });
}
