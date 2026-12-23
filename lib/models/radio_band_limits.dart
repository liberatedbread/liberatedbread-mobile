// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The transmit limits a radio stores for itself, where it stores any.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'radio_profile.dart';

/// One band's transmit limits, as the radio holds them: whole megahertz, and
/// whether it may transmit in the band at all.
///
/// Whether the radio counts the upper megahertz as allowed — 174 meaning up
/// to 174.995, or only up to 174.000 — is one of the things only a real
/// radio can say, and nothing here assumes either.
@immutable
class BandLimit {
  final bool txEnabled;
  final int lowerMhz;
  final int upperMhz;

  const BandLimit({
    required this.txEnabled,
    required this.lowerMhz,
    required this.upperMhz,
  });

  /// Whether the radio can transmit anywhere in this band. A band it may not
  /// transmit in reaches nowhere, whatever its numbers say, and neither do
  /// limits the wrong way round.
  ///
  /// No numbers are too wide to be true: 0 to 9999 is a radio somebody
  /// opened all the way, not one that is broken.
  bool get _reaches => txEnabled && upperMhz > 0 && lowerMhz <= upperMhz;

  /// This band, opened up as far as [other] wherever [other] goes further.
  ///
  /// Never narrower than either, which is the point: see
  /// [RadioBandLimits.widenedBy].
  BandLimit widenedBy(BandLimit other) {
    if (!other._reaches) return this;
    if (!_reaches) return other;
    return BandLimit(
      txEnabled: true,
      lowerMhz: math.min(lowerMhz, other.lowerMhz),
      upperMhz: math.max(upperMhz, other.upperMhz),
    );
  }

  /// `136–174 MHz`, or `136–174 MHz, transmit off`.
  String get label =>
      '$lowerMhz–$upperMhz MHz${txEnabled ? '' : ', transmit off'}';

  Map<String, dynamic> toJson() => {
    'tx': txEnabled,
    'lower': lowerMhz,
    'upper': upperMhz,
  };

  static BandLimit? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final tx = json['tx'];
    final lower = json['lower'];
    final upper = json['upper'];
    if (tx is! bool || lower is! int || upper is! int) return null;
    return BandLimit(txEnabled: tx, lowerMhz: lower, upperMhz: upper);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BandLimit &&
          txEnabled == other.txEnabled &&
          lowerMhz == other.lowerMhz &&
          upperMhz == other.upperMhz;

  @override
  int get hashCode => Object.hash(txEnabled, lowerMhz, upperMhz);

  @override
  String toString() => 'BandLimit($label)';
}

/// Both bands' stored transmit limits.
///
/// Only the older serial family has these (see `_uv5rExpandedVhf` in
/// radio_profile.dart for which radios, and why the newer family has none).
@immutable
class RadioBandLimits {
  final BandLimit vhf;
  final BandLimit uhf;

  const RadioBandLimits({required this.vhf, required this.uhf});

  /// The limits [profile]'s unlock widens a radio to, or null for a profile
  /// with no unlock.
  ///
  /// Taken from the profile's expanded ranges, so the radio is widened to
  /// exactly what the suggestions and the acknowledgement say it will be —
  /// rounded down to the whole megahertz the fields hold.
  static RadioBandLimits? widenedFor(RadioProfile profile) {
    final unlock = profile.txUnlock;
    if (!unlock.supported) return null;
    BandLimit? band(bool Function(FreqRange range) inBand) {
      final range = unlock.expandedTxRanges.where(inBand).firstOrNull;
      if (range == null) return null;
      return BandLimit(
        txEnabled: true,
        lowerMhz: range.lowHz ~/ 1000000,
        upperMhz: range.highHz ~/ 1000000,
      );
    }

    final vhf = band((r) => r.lowHz < 300000000);
    final uhf = band((r) => r.lowHz >= 300000000);
    if (vhf == null || uhf == null) return null;
    return RadioBandLimits(vhf: vhf, uhf: uhf);
  }

  /// These limits, opened up as far as [other] wherever [other] goes
  /// further, band by band. Never narrower than either.
  ///
  /// What this app writes when it widens a radio, and when a restored copy
  /// opens one up. A radio may be open wider than this app would set it,
  /// with a MARS or CAP modification kept for emergencies, and its owner
  /// would only find out it had been closed when it would not transmit.
  RadioBandLimits widenedBy(RadioBandLimits other) => RadioBandLimits(
    vhf: vhf.widenedBy(other.vhf),
    uhf: uhf.widenedBy(other.uhf),
  );

  /// Whether each band of these is as [original] has it or widened to
  /// [widened], one way or the other: what a write cut off between the bands
  /// leaves on older firmware, which keeps them in two blocks.
  ///
  /// Only ever a hint of what to try. A radio nobody touched may look the
  /// same, since most come with one band at the range this app widens to.
  bool partWayFrom(
    RadioBandLimits original, {
    required RadioBandLimits widened,
  }) {
    final whole = original.widenedBy(widened);
    return (vhf == whole.vhf || vhf == original.vhf) &&
        (uhf == whole.uhf || uhf == original.uhf);
  }

  /// `VHF 136–174 MHz and UHF 400–520 MHz`.
  String get label => 'VHF ${vhf.label} and UHF ${uhf.label}';

  Map<String, dynamic> toJson() => {'vhf': vhf.toJson(), 'uhf': uhf.toJson()};

  /// Null for anything that is not a pair of readable limits.
  static RadioBandLimits? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final vhf = BandLimit.fromJson(json['vhf']);
    final uhf = BandLimit.fromJson(json['uhf']);
    if (vhf == null || uhf == null) return null;
    return RadioBandLimits(vhf: vhf, uhf: uhf);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RadioBandLimits && vhf == other.vhf && uhf == other.uhf;

  @override
  int get hashCode => Object.hash(vhf, uhf);

  @override
  String toString() => 'RadioBandLimits($label)';
}

/// The limits one radio held just before this app widened it.
///
/// Which radio is not recorded, because a cable radio does not say: its
/// ident names the model and the firmware, never the unit. Radios of one
/// model do not all come with the same limits either (they differ by where
/// they were sold), so every different set is kept, and the person holding
/// the radio is asked which was its own.
@immutable
class OriginalBandLimits {
  final RadioBandLimits limits;

  /// When the radio they were read from was read.
  final DateTime readAt;

  /// What this app then set the radio to, which is all that putting
  /// [limits] back may take away again.
  ///
  /// Null when an earlier version kept this. That one set every radio to
  /// exactly the range this app widens to, whatever it held, and kept only
  /// the first radio's limits of each model.
  final RadioBandLimits? setTo;

  const OriginalBandLimits({
    required this.limits,
    required this.readAt,
    this.setTo,
  });

  Map<String, dynamic> toJson() => {
    ...limits.toJson(),
    'readAt': readAt.toUtc().toIso8601String(),
    'setTo': ?setTo?.toJson(),
  };

  static OriginalBandLimits? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final limits = RadioBandLimits.fromJson(json);
    // `as String?` would THROW on a non-string readAt (an epoch int from a
    // hand-edited store), and one throwing entry fails the whole
    // original-limits provider for every model. Unreadable reads as null.
    final rawReadAt = json['readAt'];
    final readAt = rawReadAt is String ? DateTime.tryParse(rawReadAt) : null;
    if (limits == null || readAt == null) return null;
    return OriginalBandLimits(
      limits: limits,
      readAt: readAt,
      setTo: RadioBandLimits.fromJson(json['setTo']),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OriginalBandLimits &&
          limits == other.limits &&
          readAt == other.readAt &&
          setTo == other.setTo;

  @override
  int get hashCode => Object.hash(limits, readAt, setTo);

  @override
  String toString() =>
      'OriginalBandLimits(${limits.label} at $readAt, set to ${setTo?.label})';
}

/// One set of limits "Put back" offers for a model, and all that is known of
/// the radios that held it.
@immutable
class KeptBandLimits {
  final RadioBandLimits limits;

  /// When one of those radios was read.
  final DateTime readAt;

  /// The profile it was kept under. Not always the model's own: a UV-82HP
  /// could only be programmed as a UV-5R before it had a profile.
  final String fromId;

  /// Whether only an earlier version kept it, which kept the first radio's
  /// of each model and no other's.
  final bool firstRadioOnly;

  /// Whether an earlier version kept any of what is offered for the model.
  /// It may have widened others and kept nothing of theirs, and the one to
  /// put back may be such a radio, whichever set is picked for it.
  final bool othersNotKept;

  /// Everything this app may have left a radio that held [limits] at.
  final Set<RadioBandLimits> setTo;

  const KeptBandLimits({
    required this.limits,
    required this.readAt,
    required this.fromId,
    required this.firstRadioOnly,
    required this.othersNotKept,
    required this.setTo,
  });

  /// Whether [held] is exactly what this app set a radio that had [limits]
  /// to.
  ///
  /// Asked before [limits] go back on, which may narrow a radio. Limits set
  /// any other way are not this app's to take away.
  bool leftAt(RadioBandLimits held) => setTo.contains(held);

  /// Whether a radio that had [limits] was cut down when it was widened, as
  /// an earlier version did to one open further than it went. Putting them
  /// back is then what gives its owner the range back.
  bool get cutDown => setTo.any((set) => set.widenedBy(limits) != set);
}
