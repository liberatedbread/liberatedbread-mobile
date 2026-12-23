// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/error_text.dart';
import '../core/log.dart';
import '../models/radio_band_limits.dart';
import '../models/radio_profile.dart';
import 'json_setting.dart';
import 'spec_pack_provider.dart';

/// The radio the user is working with.
final selectedRadioProfileProvider =
    AsyncNotifierProvider<SelectedRadioProfileNotifier, RadioProfile>(
      SelectedRadioProfileNotifier.new,
    );

class SelectedRadioProfileNotifier extends AsyncNotifier<RadioProfile> {
  static const key = 'radio_selected_profile_v1';

  @override
  Future<RadioProfile> build() async {
    final store = await ref.watch(prefsSettingsStoreProvider.future);
    // A stored id can outlive the build that wrote it — a profile removed or
    // renamed upstream must fall back rather than leaving the Radio tab with
    // no radio selected at all.
    return radioProfileById(await store.read(key)) ?? defaultRadioProfile;
  }

  Future<void> select(RadioProfile profile) async {
    await writeSetting(ref, key, profile.id);
    state = AsyncData(profile);
  }
}

/// Which radios the operator has acknowledged a transmit-range unlock for.
///
/// Per profile, and off for every profile until explicitly turned on. Stored
/// as a map rather than a single flag because the acknowledgement is about a
/// specific radio's specific expanded ranges: agreeing to it for a Mini says
/// nothing about a UV-17R Plus.
final txUnlockProvider =
    AsyncNotifierProvider<TxUnlockNotifier, Map<String, bool>>(
      TxUnlockNotifier.new,
    );

class TxUnlockNotifier extends AsyncNotifier<Map<String, bool>> {
  static const key = 'radio_tx_unlock_v1';

  /// Unreadable means off, which is the safe direction: the worst outcome is
  /// that the operator is asked to acknowledge again.
  @override
  Future<Map<String, bool>> build() async {
    final stored = await readJsonSetting(ref, key) ?? const {};
    return {
      for (final entry in stored.entries)
        if (entry.value is bool) entry.key: entry.value as bool,
    };
  }

  /// Whether the unlock is on for [profile].
  ///
  /// Always false for a radio with no documented software path, whatever is
  /// stored — a setting cannot grant a capability the radio does not have,
  /// and a stale `true` from a build that thought otherwise must not leak
  /// through.
  bool isEnabledFor(RadioProfile profile) {
    if (!profile.txUnlock.supported) return false;
    return state.value?[profile.id] ?? false;
  }

  Future<void> setEnabled(RadioProfile profile, bool enabled) async {
    if (!profile.txUnlock.supported && enabled) return;
    // Waited for rather than read off [state]: a caller that never watched
    // this provider can arrive while it is still loading, and a map built
    // from nothing would overwrite every other radio's setting.
    final current = await future;
    final next = {...current, profile.id: enabled};
    await writeJsonSetting(ref, key, next);
    state = AsyncData(next);
  }
}

/// Whether the unlock is currently on for the selected radio.
///
/// A single boolean for the screens to watch, so no widget has to remember
/// that the stored map and the profile's own capability both have a say.
final txUnlockEnabledProvider = Provider<bool>((ref) {
  final profile = ref.watch(selectedRadioProfileProvider).value;
  ref.watch(txUnlockProvider);
  if (profile == null) return false;
  return ref.read(txUnlockProvider.notifier).isEnabledFor(profile);
});

/// What a radio held could not be saved, so it must not be changed.
class OriginalLimitsNotSavedException implements UserFacingException {
  const OriginalLimitsNotSavedException();

  @override
  String get message =>
      'This device could not save what the radio held, so nothing was written '
      'to it: there would have been no way back. Check the device has space '
      'left, then try again.';

  @override
  String toString() => message;
}

/// The transmit limits radios held just before this app widened them, by
/// profile id and oldest first: what "put back" offers.
///
/// Every different set is kept, not just the first. A cable radio cannot be
/// told from another of its model, so a second one's own limits used to be
/// dropped as already recorded, and put back as the first one's.
final originalBandLimitsProvider =
    AsyncNotifierProvider<
      OriginalBandLimitsNotifier,
      Map<String, List<OriginalBandLimits>>
    >(OriginalBandLimitsNotifier.new);

class OriginalBandLimitsNotifier
    extends AsyncNotifier<Map<String, List<OriginalBandLimits>>> {
  static const key = 'radio_original_limits_v2';

  /// Where one record per model was kept. Read as well as [key] and never
  /// written: it may hold the only copy of what a radio came with, and an
  /// older build of the app would not understand a list in its place.
  static const keyV1 = 'radio_original_limits_v1';

  /// What can be put back on a [profile] radio, oldest first, each different
  /// set of limits once.
  ///
  /// The model's own records, and what the earlier version kept under an id
  /// it was saved as before it had this one ([RadioProfile.legacyProfileIds]).
  /// Not what this version keeps there: it will not program a radio as a
  /// model its firmware says it is not, so that is another model's.
  ///
  /// For showing and Put back only. A legacy record is not proven to be this
  /// radio's, so [record] never lets one stand in for the radio's own.
  static List<KeptBandLimits> lookup(
    Map<String, List<OriginalBandLimits>> recorded,
    RadioProfile profile,
  ) {
    final all = [
      for (final id in [profile.id, ...profile.legacyProfileIds])
        for (final each in recorded[id] ?? const <OriginalBandLimits>[])
          if (id == profile.id || each.setTo == null) (id, each),
    ];
    final byLimits = <RadioBandLimits, List<(String, OriginalBandLimits)>>{};
    for (final record in all) {
      (byLimits[record.$2.limits] ??= []).add(record);
    }
    final othersNotKept = all.any((record) => record.$2.setTo == null);
    return [
      for (final records in byLimits.values)
        _offer(records, othersNotKept: othersNotKept),
    ]..sort((a, b) => a.readAt.compareTo(b.readAt));
  }

  /// [records] of one set of limits, each with the id it was kept under, as
  /// the one thing to offer.
  static KeptBandLimits _offer(
    List<(String, OriginalBandLimits)> records, {
    required bool othersNotKept,
  }) {
    // One this version kept says the most about whose it is.
    final (fromId, shown) = records.firstWhere(
      (record) => record.$2.setTo != null,
      orElse: () => records.first,
    );
    return KeptBandLimits(
      limits: shown.limits,
      readAt: shown.readAt,
      fromId: fromId,
      firstRadioOnly: shown.setTo == null,
      othersNotKept: othersNotKept,
      setTo: {
        for (final (id, record) in records)
          if (record.setTo case final setTo?)
            setTo
          else
            ..._setByEarlierVersion(id, record.limits),
      },
    );
  }

  /// Where an earlier version left a radio that had [limits], programmed as
  /// [id]: at the one range it set every radio to. Or at that and [limits]
  /// both, once a restored copy has given back what it cut off.
  static Set<RadioBandLimits> _setByEarlierVersion(
    String id,
    RadioBandLimits limits,
  ) {
    final profile = radioProfileById(id);
    final range = profile == null ? null : RadioBandLimits.widenedFor(profile);
    return range == null ? const {} : {range, limits.widenedBy(range)};
  }

  @override
  Future<Map<String, List<OriginalBandLimits>>> build() async {
    // Both asked for before either is awaited: a watch after an await is
    // unsound.
    final (one, many) = await (
      readJsonSetting(ref, keyV1),
      readJsonSetting(ref, key),
    ).wait;
    final recorded = <String, List<OriginalBandLimits>>{};
    for (final entry in [...?one?.entries, ...?many?.entries]) {
      final stored = entry.value;
      final readings = [
        for (final each in stored is List ? stored : [stored])
          ?OriginalBandLimits.fromJson(each),
      ];
      if (readings.isEmpty) continue;
      recorded[entry.key] = _merged([...?recorded[entry.key], ...readings]);
    }
    return recorded;
  }

  /// Keep [reading] as what one [profile] radio held before it was widened,
  /// unless the same is kept for the model already.
  ///
  /// Throws [OriginalLimitsNotSavedException] when it cannot be saved, for
  /// the caller to leave the radio alone.
  ///
  /// Only the own id counts, never a legacy one: a 'uv5r' record is most
  /// often a real UV-5R's, and nothing in it says which radio it was read
  /// from. Letting it stand in here dropped a UV-82HP's own pre-widen
  /// reading for good, and Put back then wrote a UV-5R's limits into it.
  Future<void> record(RadioProfile profile, OriginalBandLimits reading) async {
    final current = await future;
    final own = current[profile.id] ?? const [];
    if (own.any(
      (kept) => kept.limits == reading.limits && kept.setTo == reading.setTo,
    )) {
      return;
    }
    final next = {
      ...current,
      profile.id: _merged([...own, reading]),
    };
    try {
      await writeJsonSetting(ref, key, {
        for (final entry in next.entries)
          entry.key: [for (final each in entry.value) each.toJson()],
      }, mustSave: true);
    } on Exception catch (error) {
      Log.radio.warning('could not keep a radio\'s limits', error: error);
      throw const OriginalLimitsNotSavedException();
    }
    state = AsyncData(next);
  }

  /// [readings] oldest first, each different one once.
  static List<OriginalBandLimits> _merged(List<OriginalBandLimits> readings) {
    final sorted = [...readings]..sort((a, b) => a.readAt.compareTo(b.readAt));
    final seen = <(RadioBandLimits, RadioBandLimits?)>{};
    return [
      for (final each in sorted)
        if (seen.add((each.limits, each.setTo))) each,
    ];
  }
}
