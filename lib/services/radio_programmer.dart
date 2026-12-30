// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Reading a radio's memory, and writing it back.

import 'dart:typed_data';

import '../core/error_text.dart';
import '../models/radio_band_limits.dart';
import '../models/radio_channel.dart';
import '../models/radio_profile.dart';
import '../models/svc_report.dart' show SvcReportResponse;

/// What stage a programming session has reached.
enum RadioProgressStage {
  connecting,
  identifying,
  reading,
  writing,
  verifying,
  done,
}

/// One step of a programming session, for the UI to render.
class RadioProgressEvent {
  final RadioProgressStage stage;

  /// 0..1, or null where there is nothing to measure yet.
  final double? progress;

  final String message;

  const RadioProgressEvent({
    required this.stage,
    required this.message,
    this.progress,
  });
}

/// A radio failure the user can choose to report: what the radio said that
/// the programmer did not expect, described for a protocol author. Carried
/// by [RadioProtocolException] and [RadioUnsupportedException] when the
/// throw site knows it; the radio screen turns it into the "unexpected
/// response" banner.
///
/// PRIVACY: never codeplug contents — those are the owner's channels. The
/// ident a radio answers with (a model and firmware string), a reply's
/// header, an acknowledgement byte and block addresses are what may go in a
/// [SvcReportResponse.sample]; see [RadioDiagnostics].
typedef RadioDiagnostic = SvcReportResponse;

/// Builders for [RadioDiagnostic]s, one per thing a radio can get wrong, so
/// every throw site describes the same failure the same way.
abstract final class RadioDiagnostics {
  /// A block address as the messages and reports spell it: `0x0040`.
  static String hexAddr(int addr) =>
      '0x${addr.toRadixString(16).padLeft(4, '0')}';

  /// The radio answered the ident request with something no profile knows.
  static RadioDiagnostic unrecognizedIdent(List<int> reply) =>
      SvcReportResponse(
        problem: 'unrecognized_ident',
        where: 'radio:ident',
        detail: '${reply.length}-byte ident reply',
        sample: SvcReportResponse.hexSample(reply),
      );

  /// The radio answered the session request, but not with an acceptance.
  static RadioDiagnostic sessionRefused(List<int> reply) => SvcReportResponse(
    problem: 'session_refused',
    where: 'radio:session',
    detail: '${reply.length}-byte answer instead of an acknowledgement',
    sample: SvcReportResponse.hexSample(reply.take(4).toList()),
  );

  /// A read reply that did not parse. Only its header goes in the sample:
  /// the rest is the radio's memory.
  static RadioDiagnostic badReadReply(
    int addr,
    int len,
    List<int> reply,
    Object error,
  ) => SvcReportResponse(
    problem: 'bad_read_reply',
    where: 'radio:read@${hexAddr(addr)}',
    detail: 'asked for $len bytes, got ${reply.length}; $error',
    sample: SvcReportResponse.hexSample(reply.take(4).toList()),
  );

  /// The radio answered a block write with something other than an ack.
  static RadioDiagnostic writeRefused(int addr, List<int> ack) =>
      SvcReportResponse(
        problem: 'write_refused',
        where: 'radio:write@${hexAddr(addr)}',
        detail: 'answered a write with ${ack.length} byte(s), not an ack',
        sample: SvcReportResponse.hexSample(ack.take(4).toList()),
      );

  /// Reading back a written block gave different bytes. The bytes stay on
  /// the phone; the address is enough to find the region.
  static RadioDiagnostic verifyMismatch(int addr) => SvcReportResponse(
    problem: 'verify_mismatch',
    where: 'radio:verify@${hexAddr(addr)}',
    detail: 'read-back differs from what was written',
  );

  /// A whole read came back as erased memory, or its settings did.
  static RadioDiagnostic blankImage(RadioCodeplug read) => SvcReportResponse(
    problem: 'blank_image',
    where: 'radio:read',
    detail:
        '${read.isBlank ? 'every byte' : 'every setting'} of a '
        '${read.length}-byte image is 0xFF',
  );

  /// A whole read came back the wrong size.
  static RadioDiagnostic shortImage(int got, int want) => SvcReportResponse(
    problem: 'short_image',
    where: 'radio:read',
    detail: 'image is $got bytes, expected $want',
  );
}

/// The radio said something that is not part of the conversation.
class RadioProtocolException implements UserFacingException {
  @override
  final String message;

  /// What went wrong, for the report banner, when the throw site knows.
  final RadioDiagnostic? diagnostic;

  const RadioProtocolException([
    this.message =
        'The radio did not answer the way this app expects. '
        'Disconnect it, turn it off and on, and try again.',
  ]) : diagnostic = null;

  /// [RadioProtocolException] carrying [diagnostic]. [message] is what the
  /// screen says, unchanged by the diagnostic.
  const RadioProtocolException.diagnosed(
    this.diagnostic, [
    this.message =
        'The radio did not answer the way this app expects. '
        'Disconnect it, turn it off and on, and try again.',
  ]);

  @override
  String toString() => message;
}

/// Reading back what was written gave something else.
///
/// Says all there is to say about it, so a caller adds only which backup.
class RadioMismatchException extends RadioProtocolException {
  /// The block that differs is the one at [addr].
  RadioMismatchException(int addr)
    : super.diagnosed(
        RadioDiagnostics.verifyMismatch(addr),
        'The radio does not hold what was written at '
        '${RadioDiagnostics.hexAddr(addr)}. '
        'Restore your backup before using it.',
      );
}

/// A codeplug with no settings in it, or nothing at all; see
/// [RadioCodeplug.hasNoSettings].
///
/// Refused wherever those would reach a radio: a restore of one erases the
/// radio's settings, and so does a Bluetooth channel write built on one,
/// since that sends the whole image back. One with nothing at all is refused
/// everywhere, and not saved as a backup either.
class BlankCodeplugException extends RadioProtocolException {
  /// The radio just read sent back [read].
  BlankCodeplugException.fromRadio(RadioCodeplug read)
    : super.diagnosed(
        RadioDiagnostics.blankImage(read),
        // Over a cable a blank radio cannot have a copy put back: it no
        // longer says what firmware it runs, and a write checks that.
        read._overCable
            ? 'The radio sent back blank memory where its settings should '
                  'be. Nothing was changed. Check the cable is pushed all the '
                  'way in, turn the radio off and on, then try again. If it '
                  'really is blank, reset it from its own menu.'
            : 'The radio sent back blank memory where its settings should '
                  'be. Nothing was changed. Turn it off and on, then try '
                  'again. If it really is blank, restore a backup, or reset '
                  'it from its own menu.',
      );

  /// A saved copy with no settings to put back.
  const BlankCodeplugException.saved()
    : super(
        'That copy is blank where the radio\'s settings should be, so putting '
        'it back would erase them. Nothing was sent to the radio.',
      );
}

/// The radio stopped answering.
class RadioTimeoutException implements UserFacingException {
  @override
  final String message;

  /// Whether this cut a write off after blocks had gone out, so the radio
  /// may hold part of the new codeplug and part of the old.
  ///
  /// When set, [message] already says so and says to restore the backup;
  /// a caller adds only which backup, never the warning again.
  final bool partlyWritten;

  const RadioTimeoutException([
    this.message =
        'The radio stopped responding. Check it is still on '
        'and in range, then try again.',
  ]) : partlyWritten = false;

  /// The radio stopped answering during the write of the block at [addr].
  ///
  /// Shared by every transport, so the warning reads the same whichever
  /// link dropped.
  RadioTimeoutException.midWrite(int addr)
    : partlyWritten = true,
      message =
          'The radio stopped responding while writing '
          '${RadioDiagnostics.hexAddr(addr)}. It may now hold a '
          'partly written codeplug — restore your backup before using it.';

  @override
  String toString() => message;
}

/// This build cannot program the selected radio.
class RadioUnsupportedException implements UserFacingException {
  @override
  final String message;

  /// What the radio said, when it answered as a model no profile knows —
  /// the report a protocol author needs to add the variant.
  final RadioDiagnostic? diagnostic;

  const RadioUnsupportedException([
    this.message =
        'This app cannot program that radio yet. You can still '
        'export a plan as a CHIRP file.',
  ]) : diagnostic = null;

  const RadioUnsupportedException.diagnosed(this.diagnostic, this.message);

  @override
  String toString() => message;
}

/// A full copy of a radio's memory.
///
/// Held as bytes rather than as channels because it is the whole thing: the
/// settings, the DTMF codes, everything the channel codec does not model. It
/// is what a backup restores and what a write is built on top of.
class RadioCodeplug {
  final String modelId;
  final Uint8List image;
  final DateTime readAt;

  const RadioCodeplug({
    required this.modelId,
    required this.image,
    required this.readAt,
  });

  int get length => image.length;

  /// How much of a cable radio's image is the ident it answered with, ahead
  /// of its memory: `IDENT_LEN` in the codec.
  static const int _identLength = 8;

  /// Where a cable radio's image comes to its auxiliary block: past the
  /// ident and the main memory. The firmware's name and the transmit limits
  /// are in it.
  static const int _auxStart = _identLength + 0x1800;

  /// Where a newer radio's image comes to its settings: past the first of
  /// its regions (`regions` in the codec's `models.rs`), all channels.
  static const int settingsStart = 0x8040;

  /// The first region boundary in this model's image.
  static int settingsStartFor(String modelId) =>
      radioProfileById(modelId)?.programmingFamily == ProgrammingFamily.bleRt950
      ? 0x8000
      : settingsStart;

  /// Whether this is an image of the older family, all of them read over a
  /// cable.
  bool get _overCable =>
      radioProfileById(modelId)?.programmingFamily ==
      ProgrammingFamily.serialUv5r;

  /// Whether this holds nothing at all: every byte of the radio's memory
  /// reads as erased.
  ///
  /// No radio in use looks like this. Even one with no channels has its
  /// settings.
  bool get isBlank => _erasedFrom(_overCable ? _identLength : 0);

  /// Whether the part past the channels reads as erased, whatever they hold.
  /// On a cable radio that is only its last block, which names the firmware
  /// and holds the transmit limits: its menu settings lie among the channels.
  ///
  /// No radio in use looks like this either. Copies like it exist all the
  /// same: demo mode once saved its made-up radio's among the real ones.
  bool get hasNoSettings {
    final start = _overCable ? _auxStart : settingsStartFor(modelId);
    return isBlank || (length > start && _erasedFrom(start));
  }

  bool _erasedFrom(int start) =>
      image.skip(start).every((byte) => byte == 0xFF);
}

/// What a radio said when asked to start a programming session.
class RadioIdentity {
  /// The model the session was asked for — and answered.
  final RadioProfile profile;

  /// Anything the radio reported beyond acknowledging, verbatim: a variant
  /// or firmware string. Null when it reported nothing, which is the
  /// UV-17Pro family's normal answer: it accepts a request and names nothing.
  final String? reported;

  const RadioIdentity({required this.profile, this.reported});

  /// One line for the screen, claiming no more than the radio said.
  String get summary {
    final said = reported;
    if (said != null) return 'The radio answered: $said.';
    return 'The radio answered, and accepted a ${profile.displayName} '
        'programming session. Radios in this family share one request, so '
        'that confirms the family rather than the exact model.';
  }
}

/// Reads and writes a radio.
///
/// An interface so the screens can be driven by a mock with no hardware, and
/// so a second transport -- a USB cable -- slots in beside the Bluetooth one
/// without the UI knowing.
abstract class RadioProgrammer {
  /// Whether this programmer can drive [profile].
  bool supports(RadioProfile profile);

  /// Connect, ask the radio to start a session as a [profile], and let go.
  ///
  /// Nothing on the radio changes. It is the cheapest proof that the link
  /// works and the model is right, and the moment a radio counts as having
  /// answered.
  Future<RadioIdentity> identify({
    required String deviceId,
    required RadioProfile profile,
  });

  /// Read the radio's whole memory.
  ///
  /// Emits progress as it goes, and hands the image to [onResult] before the
  /// last event. [ReadWhole.readWhole] is the same read as one call.
  Stream<RadioProgressEvent> readCodeplug({
    required String deviceId,
    required RadioProfile profile,
    required void Function(RadioCodeplug) onResult,
  });

  /// Write [channels] into the radio, on top of [base].
  ///
  /// [base] is a codeplug just read from this radio. It is required rather
  /// than optional: writing channels into an image the app invented would
  /// wipe every setting the owner has, and making the caller produce one
  /// means the read always happens first.
  Stream<RadioProgressEvent> writeChannels({
    required String deviceId,
    required RadioProfile profile,
    required RadioCodeplug base,
    required List<RadioChannel> channels,
  });

  /// Write a whole image back, byte for byte. What "restore my backup" runs.
  Stream<RadioProgressEvent> restoreCodeplug({
    required String deviceId,
    required RadioProfile profile,
    required RadioCodeplug codeplug,
  });
}

/// A read as one call, for a caller that wants the image.
extension ReadWhole on RadioProgrammer {
  /// Read the radio's whole memory and return it, passing each progress
  /// event to [onProgress].
  ///
  /// Throws [RadioProtocolException] if the read ends without an image: a
  /// session that finished without saying what went wrong still failed.
  Future<RadioCodeplug> readWhole({
    required String deviceId,
    required RadioProfile profile,
    void Function(RadioProgressEvent event)? onProgress,
  }) async {
    RadioCodeplug? result;
    await readCodeplug(
      deviceId: deviceId,
      profile: profile,
      onResult: (codeplug) => result = codeplug,
    ).forEach(onProgress ?? (_) {});
    return result ?? (throw const RadioProtocolException());
  }
}

/// A programmer that can also set the transmit limits a radio stores.
///
/// Only the older serial family stores any, so this is a capability a
/// programmer has or lacks rather than a method every programmer would have
/// to refuse.
abstract class BandLimitProgrammer implements RadioProgrammer {
  /// The limits held in [codeplug], a copy just read from a [profile] radio.
  ///
  /// Asks the radio nothing: the limits are in the copy.
  Future<RadioBandLimits> bandLimitsIn(
    RadioCodeplug codeplug,
    RadioProfile profile,
  );

  /// A copy of [codeplug] holding [limits], and otherwise the same.
  ///
  /// Sends the radio nothing. For a restore, whose copy may hold narrower
  /// limits than the radio does now.
  Future<RadioCodeplug> withBandLimits(
    RadioCodeplug codeplug,
    RadioProfile profile,
    RadioBandLimits limits,
  );

  /// A copy of [codeplug] holding the limits [from] holds, byte for byte,
  /// and otherwise the same.
  ///
  /// Sends the radio nothing. For a restore that leaves the radio's own as
  /// they are, numbers this app can read or not: those it cannot may be how
  /// somebody opened it up.
  Future<RadioCodeplug> withLimitsOf(
    RadioCodeplug codeplug,
    RadioProfile profile, {
    required RadioCodeplug from,
  });

  /// Put [limits] on the radio [base] was read from, change nothing else,
  /// and read them back.
  Stream<RadioProgressEvent> writeBandLimits({
    required String deviceId,
    required RadioProfile profile,
    required RadioCodeplug base,
    required RadioBandLimits limits,
  });
}
