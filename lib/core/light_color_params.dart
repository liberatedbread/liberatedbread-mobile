// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../services/spec_codec.dart';

/// The values [color] gives the parameters of a colour command, for the ones
/// that spell a colour: `red`/`green`/`blue`, `hue`/`saturation`/`value`, or
/// the `x` and `y` of [cieXy].
///
/// [level], from 0 to 1, is how bright the colour should be where the command
/// has a `value` of its own; null leaves it as bright as [color] is.
Map<String, double> lightColorParams(
  Color color,
  Iterable<ParameterDto> parameters, {
  double? level,
}) {
  final hsv = HSVColor.fromColor(color);
  final names = {for (final p in parameters) p.name};
  final hasHue = names.contains('hue');
  final xy = names.containsAll({'x', 'y'}) ? cieXy(color) : null;
  double part(ParameterDto p, double of) {
    final min = p.min ?? 0;
    return (min + of * ((p.max ?? 255) - min)).roundToDouble();
  }

  final values = <String, double>{};
  for (final p in parameters) {
    final value = switch (p.name) {
      'red' => color.r * 255.0,
      'green' => color.g * 255.0,
      'blue' => color.b * 255.0,
      'hue' => _wireHue(hsv.hue, p.max ?? 360),
      'saturation' when hasHue => part(p, hsv.saturation),
      'value' when hasHue => part(p, level ?? hsv.value),
      'x' when xy != null => part(p, xy.x),
      'y' when xy != null => part(p, xy.y),
      _ => null,
    };
    if (value != null) values[p.name] = value;
  }
  return values;
}

/// [color] as CIE 1931 chromaticity, by the standard sRGB conversion. It says
/// nothing of how bright: a dark red is red, and black, which has no colour,
/// is white.
({double x, double y}) cieXy(Color color) {
  double linear(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  final dark = color.r == 0 && color.g == 0 && color.b == 0;
  final r = dark ? 1.0 : linear(color.r);
  final g = dark ? 1.0 : linear(color.g);
  final b = dark ? 1.0 : linear(color.b);
  final x = 0.4124 * r + 0.3576 * g + 0.1805 * b;
  final y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  final z = 0.0193 * r + 0.1192 * g + 0.9505 * b;
  final sum = x + y + z;
  return (x: x / sum, y: y / sum);
}

/// [hue] in degrees as a command whose hue runs to [max] takes it.
///
/// SugarFur's controllers run theirs backwards from blue in steps of two
/// degrees, so that blue is 0, green 60 and red 120. The pinks and purples
/// between red and blue would be 120 to 180, which the command refuses: they
/// go to whichever end is nearer.
double _wireHue(double hue, double max) {
  if (max == 120) {
    final reflected = (((240 - hue) % 360) / 2).floorToDouble();
    return reflected <= 120 ? reflected : (reflected < 150 ? 120 : 0);
  }
  return (hue / 360 * max).roundToDouble();
}

/// The colour of white light at [kelvin], for lights that mix their own white
/// (Tanner Helland's fit to the black-body curve, good from 1000 to 40000 K).
Color kelvinToColor(double kelvin) {
  final t = kelvin / 100;
  int channel(double v) => v.round().clamp(0, 255);
  final warm = t <= 66;
  return Color.fromARGB(
    255,
    warm ? 255 : channel(329.698727446 * _pow(t - 60, -0.1332047592)),
    warm
        ? channel(99.4708025861 * _ln(t) - 161.1195681661)
        : channel(288.1221695283 * _pow(t - 60, -0.0755148492)),
    t >= 66
        ? 255
        : t <= 19
        ? 0
        : channel(138.5177312231 * _ln(t - 10) - 305.0447927307),
  );
}

double _ln(double v) => math.log(v);
double _pow(double v, double e) => math.pow(v, e).toDouble();
