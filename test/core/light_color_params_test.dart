// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/light_color_params.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/color_picker_dialog.dart';

ParameterDto _p(String name, double max) => ParameterDto(
  name: name,
  valueType: 'uint16',
  min: 0,
  max: max,
  userSettable: true,
);

void main() {
  test('red, green and blue go as they are', () {
    expect(
      lightColorParams(const Color(0xFF10FF80), [
        for (final n in ['red', 'green', 'blue', 'speed']) _p(n, 255),
      ]),
      {'red': 16, 'green': 255, 'blue': 128},
    );
  });

  test('hue, saturation and value fit the ranges they are given', () {
    final parameters = [
      _p('hue', 360),
      _p('saturation', 1000),
      _p('value', 1000),
    ];
    expect(lightColorParams(const Color(0xFF00FF00), parameters), {
      'hue': 120,
      'saturation': 1000,
      'value': 1000,
    });
    expect(
      lightColorParams(
        const Color(0xFF00FF00),
        parameters,
        level: 0.5,
      )['value'],
      500,
    );
  });

  test('a backwards hue lands on the colours its spec names', () {
    double hue(int rgb) => lightColorParams(Color(0xFF000000 | rgb), [
      _p('hue', 120),
      _p('saturation', 100),
    ])['hue']!;
    expect(hue(0xFF0000), 120);
    expect(hue(0x00FF00), 60);
    expect(hue(0x0000FF), 0);
    // Out of its range: the nearer end.
    expect(hue(0xFF0040), 120);
    expect(hue(0x4000FF), 0);
  });

  test('x and y land on the primaries sRGB defines', () {
    ({double x, double y}) xy(int rgb) {
      final v = lightColorParams(Color(0xFF000000 | rgb), [
        _p('x', 65535),
        _p('y', 65535),
      ]);
      return (x: v['x']! / 65535, y: v['y']! / 65535);
    }

    void near(int rgb, double x, double y) {
      expect(xy(rgb).x, closeTo(x, 0.001), reason: '$rgb');
      expect(xy(rgb).y, closeTo(y, 0.001), reason: '$rgb');
    }

    near(0xFF0000, 0.640, 0.330);
    near(0x00FF00, 0.300, 0.600);
    near(0x0000FF, 0.150, 0.060);
    near(0xFFFFFF, 0.3127, 0.3290);
    // As red, however dark; and black has to be something.
    near(0x800000, 0.640, 0.330);
    near(0x000000, 0.3127, 0.3290);
    // Half a colour is somebody else's parameter.
    expect(lightColorParams(const Color(0xFFFF0000), [_p('x', 100)]), isEmpty);
  });

  test('white runs from orange to blue', () {
    final (warm, cold) = (kelvinToColor(2700), kelvinToColor(6500));
    expect(warm.r, greaterThan(warm.b));
    expect(cold.b, greaterThan(0.95));
  });

  test('colour codes', () {
    expect(parseHexColor('#ff8800'), const Color(0xFFFF8800));
    expect(parseHexColor(' FF8800 '), const Color(0xFFFF8800));
    expect(parseHexColor('#F80'), isNull);
    expect(parseHexColor('nonsense'), isNull);
    expect(hexColor(const Color(0xFF00FF0A)), '#00FF0A');
  });
}
