// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import '../core/error_text.dart';

class MicrophoneException implements UserFacingException {
  const MicrophoneException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// The phone's microphone as 16-bit mono sound. Tests override the provider.
///
/// Nothing is written to storage or sent anywhere: the caller turns each piece
/// into a loudness and lets it go.
abstract class SoundSource {
  static const sampleRate = 16000;

  /// Ask for the microphone if need be, and start listening.
  Future<Stream<Uint8List>> start();
  Future<void> stop();
}

class MicrophoneSoundSource implements SoundSource {
  AudioRecorder? _recorder;

  @override
  Future<Stream<Uint8List>> start() async {
    await stop();
    final recorder = _recorder = AudioRecorder();
    if (!await recorder.hasPermission()) {
      await stop();
      throw const MicrophoneException(
        'The app is not allowed to use the microphone. Allow it in your '
        "device's settings to have the lights follow music.",
      );
    }
    return recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: SoundSource.sampleRate,
        numChannels: 1,
      ),
    );
  }

  @override
  Future<void> stop() async {
    final recorder = _recorder;
    _recorder = null;
    if (recorder == null) return;
    try {
      await recorder.stop();
    } finally {
      await recorder.dispose();
    }
  }
}

final soundSourceProvider = Provider.autoDispose<SoundSource>((ref) {
  final source = MicrophoneSoundSource();
  ref.onDispose(source.stop);
  return source;
});
