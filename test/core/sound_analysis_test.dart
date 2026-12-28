// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/sound_analysis.dart';

Uint8List _tone(double hz, double volume, {int samples = 1024}) {
  final data = ByteData(samples * 2);
  for (var i = 0; i < samples; i++) {
    data.setInt16(
      i * 2,
      (math.sin(2 * math.pi * hz * i / 16000) * volume * 32767).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

int _loudest(SoundFrame f) => f.bands.indexOf(f.bands.reduce(math.max));

void main() {
  test('says nothing until it has heard enough', () {
    final analyzer = SoundAnalyzer();
    expect(analyzer.add(_tone(440, 0.5, samples: 512)), isNull);
    expect(analyzer.add(_tone(440, 0.5, samples: 512)), isNotNull);
  });

  test('bass is in the low bands and treble in the high ones', () {
    expect(_loudest(SoundAnalyzer().add(_tone(70, 0.5))!), lessThan(2));
    expect(_loudest(SoundAnalyzer().add(_tone(6000, 0.5))!), 10);
  });

  test('silence is silent, and a quiet song after a loud one is quieter', () {
    final analyzer = SoundAnalyzer();
    expect(analyzer.add(_tone(440, 0))!.level, 0);
    final loud = analyzer.add(_tone(440, 0.8))!.level;
    final quiet = analyzer.add(_tone(440, 0.1))!.level;
    expect(loud, closeTo(1, 0.01));
    expect(quiet, inInclusiveRange(0.05, 0.3));
  });

  test('a room that stays quiet comes up again', () {
    final analyzer = SoundAnalyzer()..add(_tone(440, 0.8));
    var level = 0.0;
    for (var i = 0; i < 300; i++) {
      level = analyzer.add(_tone(440, 0.1))!.level;
    }
    expect(level, greaterThan(0.9));
  });

  test('the light swells with the sound and never jumps to it', () {
    const dark = HSVColor.fromAHSV(1, 0, 1, 0.08);
    final bang = SoundFrame(1, List.filled(soundBandCount, 1));
    final once = soundColor(bang, dark);
    expect(once.value - dark.value, lessThan(0.4));
    var color = dark;
    for (var i = 0; i < 20; i++) {
      color = soundColor(bang, color);
    }
    expect(color.value, greaterThan(0.95));
    expect(color.hue, inInclusiveRange(0, 360));
  });
}
