// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A radio that is not there.

import 'dart:async';
import 'dart:typed_data';

import '../models/radio_band_limits.dart';
import '../models/radio_channel.dart';
import '../models/radio_profile.dart';
import 'preset_channels.dart';
import 'radio_codec.dart';
import 'radio_programmer.dart';

/// The programmer demo mode uses.
///
/// Holds an image in memory and walks the same stages the real driver does,
/// so the screens can be built and tested without hardware -- and so demo
/// mode shows a working flow rather than an error.
///
/// Every write goes through the real codec, so a read after "Write
/// complete" decodes to what was written and not to what was there before.
/// Demo mode is a shipped feature, and a write that reported success and
/// changed nothing would misreport the one thing it is there to show.
class MockRadioProgrammer implements BandLimitProgrammer {
  /// How long each simulated stage takes. Zero in tests.
  final Duration stepDelay;

  /// Puts channels into an image, and makes the one a radio starts from.
  /// The native codec unless a test says otherwise.
  final CodeplugEncoder encoder;

  /// What each mock radio holds, by profile id: its channels, and the
  /// transmit limits of a model that stores any, where a real one has them.
  ///
  /// One image per model rather than one for the mock, because the codecs
  /// check an image's length against the model's -- a UV-5R Mini's 0x8240
  /// bytes are refused as a UV-5R's 0x1948 -- and demo mode reaches this
  /// same mock for every radio in the catalogue. Filled on the first read of
  /// each model, since that is when its length is first needed.
  final Map<String, Uint8List> images = {};

  static const BandLimitCodec _limits = BandLimitCodec();

  MockRadioProgrammer({
    this.stepDelay = const Duration(milliseconds: 40),
    this.encoder = const CodeplugEncoder(),
  });

  @override
  bool supports(RadioProfile profile) => profile.isProgrammable;

  @override
  Future<RadioIdentity> identify({
    required String deviceId,
    required RadioProfile profile,
  }) async {
    await _stages(
      RadioProgressStage.identifying,
      'Waking the radio…',
    ).drain<void>();
    return RadioIdentity(profile: profile);
  }

  @override
  Stream<RadioProgressEvent> readCodeplug({
    required String deviceId,
    required RadioProfile profile,
    required void Function(RadioCodeplug) onResult,
  }) async* {
    // Made before any progress is reported, as writeChannels encodes
    // first: a model the codec does not know fails here, not at 100%.
    final held = images[profile.id] ??= await _asBought(profile);
    yield* _stages(RadioProgressStage.reading, 'Reading the radio…');
    onResult(
      RadioCodeplug(
        modelId: profile.id,
        // A copy: what a caller does to its read must not reach the radio
        // without a write, here as anywhere.
        image: Uint8List.fromList(held),
        readAt: DateTime.now(),
      ),
    );
    yield const RadioProgressEvent(
      stage: RadioProgressStage.done,
      message: 'Read complete.',
      progress: 1,
    );
  }

  /// What a [profile] radio holds before the demo writes to it: a few
  /// channels that are the same everywhere.
  ///
  /// It used to hold nothing, so the first thing demo mode showed of
  /// reading a radio was a plan with no channels in it.
  Future<Uint8List> _asBought(RadioProfile profile) async => encoder.encode(
    RadioCodeplug(
      modelId: profile.id,
      image: await encoder.factoryImage(profile),
      readAt: DateTime.now(),
    ),
    profile,
    [
      // Its own fixed channels are what a GMRS radio calls on.
      if (!profile.gmrsLocked) ...callingChannels(),
      ...weatherChannels(),
    ],
  );

  @override
  Stream<RadioProgressEvent> writeChannels({
    required String deviceId,
    required RadioProfile profile,
    required RadioCodeplug base,
    required List<RadioChannel> channels,
  }) async* {
    if (base.hasNoSettings) throw BlankCodeplugException.fromRadio(base);
    // Encoded before anything is "sent", as the real drivers do it: a plan
    // the codec refuses fails here, with the radio untouched.
    final image = await encoder.encode(base, profile, channels);
    yield* _stages(
      RadioProgressStage.writing,
      'Writing to the radio — do not turn it off…',
    );
    images[profile.id] = image;
    yield const RadioProgressEvent(
      stage: RadioProgressStage.done,
      message: 'Write complete.',
      progress: 1,
    );
  }

  @override
  Stream<RadioProgressEvent> restoreCodeplug({
    required String deviceId,
    required RadioProfile profile,
    required RadioCodeplug codeplug,
  }) async* {
    if (codeplug.hasNoSettings) throw const BlankCodeplugException.saved();
    yield* _stages(RadioProgressStage.writing, 'Restoring the backup…');
    images[profile.id] = Uint8List.fromList(codeplug.image);
    yield const RadioProgressEvent(
      stage: RadioProgressStage.done,
      message: 'Restore complete.',
      progress: 1,
    );
  }

  @override
  Future<RadioBandLimits> bandLimitsIn(
    RadioCodeplug codeplug,
    RadioProfile profile,
  ) => _limits.read(codeplug, profile);

  @override
  Future<RadioCodeplug> withBandLimits(
    RadioCodeplug codeplug,
    RadioProfile profile,
    RadioBandLimits limits,
  ) => _limits.apply(codeplug, profile, limits);

  @override
  Future<RadioCodeplug> withLimitsOf(
    RadioCodeplug codeplug,
    RadioProfile profile, {
    required RadioCodeplug from,
  }) => _limits.carryOver(codeplug, profile, from: from);

  @override
  Stream<RadioProgressEvent> writeBandLimits({
    required String deviceId,
    required RadioProfile profile,
    required RadioCodeplug base,
    required RadioBandLimits limits,
  }) async* {
    final updated = await withBandLimits(base, profile, limits);
    yield* _stages(
      RadioProgressStage.writing,
      'Writing to the radio — do not turn it off…',
    );
    images[profile.id] = updated.image;
    yield const RadioProgressEvent(
      stage: RadioProgressStage.done,
      message: 'Write complete.',
      progress: 1,
    );
  }

  Stream<RadioProgressEvent> _stages(
    RadioProgressStage stage,
    String message,
  ) async* {
    yield const RadioProgressEvent(
      stage: RadioProgressStage.connecting,
      message: 'Connecting to the radio…',
    );
    await Future<void>.delayed(stepDelay);
    yield const RadioProgressEvent(
      stage: RadioProgressStage.identifying,
      message: 'Waking the radio…',
    );
    await Future<void>.delayed(stepDelay);
    for (var step = 1; step <= 4; step++) {
      yield RadioProgressEvent(
        stage: stage,
        message: message,
        progress: step / 4,
      );
      await Future<void>.delayed(stepDelay);
    }
  }
}
