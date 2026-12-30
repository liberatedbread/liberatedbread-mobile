// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a stored copy of a radio's memory is, and the plan it makes.
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/channel_plan.dart';
import '../models/radio_profile.dart';
import '../services/radio_codec.dart';
import '../services/radio_programmer.dart';
import '../src/rust/api/radio_api.dart' as rust;
import 'channel_plan_provider.dart';

/// Whether a live radio reporting the firmware in [image] may be programmed
/// as [modelId]: false when the firmware string names another model.
typedef BackupFirmwareCheck =
    Future<bool> Function(String modelId, Uint8List image);

/// The firmware check used to find backups saved under
/// a model the image turned out not to be. Overridden in widget tests,
/// whose fake-async zone never completes a native call.
final backupFirmwareCheckProvider = Provider<BackupFirmwareCheck>(
  (ref) => (modelId, image) async {
    try {
      final firmware = await rust.uv5RFirmware(image: image);
      await rust.uv5RCheckFirmware(modelId: modelId, firmware: firmware);
      return true;
    } catch (_) {
      return false;
    }
  },
);

/// Whether an image of so many bytes is a whole one of a model's. Overridden
/// in widget tests for the reason [backupFirmwareCheckProvider] is.
typedef ImageSizeCheck =
    Future<bool> Function(RadioProfile profile, int length);

final imageSizeCheckProvider = Provider<ImageSizeCheck>(
  (ref) =>
      (profile, length) async =>
          profile.programmingFamily == ProgrammingFamily.serialUv5r
          ? length == await rust.uv5RImageLen()
          : await rust.radioImageIsComplete(
              imageLen: length,
              modelId: profile.id,
            ),
);

/// Whether an image filed under [tagged] can turn out to be [profile]'s: only
/// among the UV-5R's own kind, whose images say what firmware they are from.
bool couldBeMistagged(RadioProfile tagged, RadioProfile profile) =>
    tagged.programmingFamily == ProgrammingFamily.serialUv5r &&
    profile.programmingFamily == ProgrammingFamily.serialUv5r;

/// Whether [image], filed under [tagged], is really [profile]'s: its firmware
/// is refused as the one and accepted as the other.
Future<bool> isMistagged(
  Uint8List image,
  RadioProfile tagged,
  RadioProfile profile,
  BackupFirmwareCheck fitsFirmware,
) async =>
    !await fitsFirmware(tagged.id, image) &&
    await fitsFirmware(profile.id, image);

/// The radio [image] came from, for one filed under [tagged].
Future<RadioProfile> radioOfImage(
  Uint8List image,
  RadioProfile tagged,
  BackupFirmwareCheck fitsFirmware,
) async {
  for (final profile in radioProfiles) {
    if (profile != tagged &&
        couldBeMistagged(tagged, profile) &&
        await isMistagged(image, tagged, profile, fitsFirmware)) {
      return profile;
    }
  }
  return tagged;
}

/// Make a plan called [name] of the channels in [codeplug], a [profile]
/// radio's memory, and say what came of it. No plan when it holds none.
///
/// [source] is what the memory is, as the start of a sentence: "This radio".
Future<({ChannelPlan? plan, String message})> planFromCodeplug({
  required CodeplugDecoder decoder,
  required ChannelPlansNotifier plans,
  required RadioCodeplug codeplug,
  required RadioProfile profile,
  required String name,
  required String source,
}) async {
  final decoded = await decoder.decode(codeplug, profile);
  final fixed = profile.fixedChannels;
  if (decoded.channels.isEmpty) {
    return (
      plan: null,
      message: [
        '$source has no channels programmed',
        if (fixed > 0) " past the radio's own fixed $fixed",
        ', so no plan was made.',
      ].join(),
    );
  }
  final plan = await plans.create(name: name, radioProfileId: profile.id);
  await plans.replaceChannels(plan.id, decoded.channels, profile: profile);
  final n = decoded.channels.length;
  return (
    plan: plan,
    message: [
      '$n ${n == 1 ? 'channel' : 'channels'} read into "${plan.name}".',
      if (fixed > 0)
        "Channels 1-$fixed are the radio's own fixed channels: they are "
            'left out of the plan, and a write leaves them as they are.',
      if (decoded.hadGaps)
        'The radio had empty slots between channels. A plan numbers '
            'its channels from ${profile.firstPlanSlot}, so those gaps '
            'were closed up — writing '
            'this plan back would move the channels after them.',
    ].join(' '),
  );
}
