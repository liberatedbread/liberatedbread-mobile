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

  /// The highest limit a radio's field holds: the codec's `LIMIT_MAX_MHZ`.
  static const int maxMhz = 1000;

  /// Whether the radio can transmit anywhere in this band. A band it may not
  /// transmit in reaches nowhere, whatever its numbers say, and neither do
  /// numbers no radio could hold.
  bool get _reaches =>
      txEnabled && lowerMhz > 0 && lowerMhz <= upperMhz && upperMhz <= maxMhz;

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
  /// What this app writes when it widens a radio, and when it restores a
  /// copy onto one. A radio may be open wider than this app would set it,
  /// with a MARS or CAP modification kept for emergencies, and its owner
  /// would only find out it had been closed when it would not transmit.
  RadioBandLimits widenedBy(RadioBandLimits other) => RadioBandLimits(
    vhf: vhf.widenedBy(other.vhf),
    uhf: uhf.widenedBy(other.uhf),
  );

  /// Whether a radio that held [original] would hold these limits after
  /// this app widened it to [widened].
  ///
  /// Asked before [original] is put back, the one thing the app does that
  /// narrows a radio: limits it did not set are not its to take away. Each
  /// band is asked about alone, because older firmware keeps the two in two
  /// blocks and a write cut off between them widens one.
  bool cameFrom(RadioBandLimits original, {required RadioBandLimits widened}) {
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

  const OriginalBandLimits({required this.limits, required this.readAt});

  Map<String, dynamic> toJson() => {
    ...limits.toJson(),
    'readAt': readAt.toUtc().toIso8601String(),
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
    return OriginalBandLimits(limits: limits, readAt: readAt);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OriginalBandLimits &&
          limits == other.limits &&
          readAt == other.readAt;

  @override
  int get hashCode => Object.hash(limits, readAt);
}
