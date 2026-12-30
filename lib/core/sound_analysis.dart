// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a light needs to know about a moment of sound: how loud it is, and
// how that divides from bass to treble.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

const soundBandCount = 11;

class SoundFrame {
  const SoundFrame(this.level, this.bands);

  /// How loud, from 0 to 1, against the loudest of the last few seconds.
  final double level;

  /// The same for each of [soundBandCount] bands, bass first.
  final List<double> bands;
}

/// Turns 16-bit mono sound into [SoundFrame]s. It follows the volume in the
/// room, so quiet music and loud music both move the light.
class SoundAnalyzer {
  SoundAnalyzer({this.sampleRate = 16000});

  final int sampleRate;

  /// Below this a room is silent, and turning the hiss up would flicker.
  static const _floor = 0.004;

  static const _window = 1024;
  double _peak = _floor;
  double _bandPeak = _floor;
  final _pending = <double>[];

  /// The latest frame in [pcm] (little-endian), or null until there is enough
  /// sound for one.
  SoundFrame? add(Uint8List pcm) {
    final data = ByteData.sublistView(pcm);
    for (var i = 0; i + 1 < pcm.length; i += 2) {
      _pending.add(data.getInt16(i, Endian.little) / 32768);
    }
    if (_pending.length < _window) return null;
    final samples = _pending.sublist(_pending.length - _window);
    _pending.clear();

    var sum = 0.0;
    for (final s in samples) {
      sum += s * s;
    }
    final rms = math.sqrt(sum / _window);
    // The reference falls slowly, so a song's quiet part is still quiet.
    _peak = math.max(math.max(rms, _peak * 0.99), _floor);
    final raw = [
      for (var b = 0; b < soundBandCount; b++) _strength(samples, _bandHz(b)),
    ];
    _bandPeak = math.max(
      math.max(raw.reduce(math.max), _bandPeak * 0.99),
      _floor,
    );
    final silent = rms < _floor;
    return SoundFrame(silent ? 0 : (rms / _peak).clamp(0.0, 1.0), [
      for (final v in raw) silent ? 0 : (v / _bandPeak).clamp(0.0, 1.0),
    ]);
  }

  /// Even steps up the scale from 60 Hz to 6 kHz.
  static double _bandHz(int band) =>
      60 * math.pow(100, band / (soundBandCount - 1)).toDouble();

  /// How much of [hz] is in [samples] (Goertzel's algorithm, with a Hann
  /// window so one note stays in one band).
  double _strength(List<double> samples, double hz) {
    final coefficient = 2 * math.cos(2 * math.pi * hz / sampleRate);
    var (previous, before) = (0.0, 0.0);
    for (var i = 0; i < samples.length; i++) {
      final hann = 0.5 - 0.5 * math.cos(2 * math.pi * i / (samples.length - 1));
      final next = samples[i] * hann + coefficient * previous - before;
      before = previous;
      previous = next;
    }
    final power =
        previous * previous + before * before - coefficient * previous * before;
    return math.sqrt(math.max(0, power)) * 4 / samples.length;
  }
}

/// The colour a moment of music gives a light: bass is red, treble violet,
/// and louder is brighter.
///
/// Each step goes only part of the way from [last], so the light swells with
/// the music instead of flashing at it, which can bring on a seizure.
HSVColor soundColor(SoundFrame sound, HSVColor last, {double gain = 1}) {
  final total = sound.bands.fold(0.0, (a, b) => a + b);
  var hue = last.hue;
  if (total > 0) {
    var weighted = 0.0;
    for (final (i, v) in sound.bands.indexed) {
      weighted += i * v;
    }
    final target = weighted / total / (soundBandCount - 1) * 280;
    hue = last.hue + (target - last.hue) * 0.4;
  }
  final target = 0.08 + 0.92 * (sound.level * gain).clamp(0.0, 1.0);
  return HSVColor.fromAHSV(
    1,
    hue.clamp(0, 360),
    1,
    (last.value + (target - last.value) * 0.35).clamp(0.0, 1.0),
  );
}
