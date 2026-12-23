// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_band_limits.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/providers/radio_profile_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';

import '../fakes/in_memory_settings_store.dart';

ProviderContainer _container(InMemorySettingsStore store) {
  final container = ProviderContainer(
    overrides: [prefsSettingsStoreProvider.overrideWith((ref) async => store)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('the selected radio', () {
    test('defaults to one this build can program', () async {
      final profile = await _container(
        InMemorySettingsStore(),
      ).read(selectedRadioProfileProvider.future);
      expect(profile, defaultRadioProfile);
      expect(profile.isProgrammable, isTrue);
    });

    test('reads back what was stored', () async {
      final store = InMemorySettingsStore({
        SelectedRadioProfileNotifier.key: uv17rPlusProfile.id,
      });
      expect(
        await _container(store).read(selectedRadioProfileProvider.future),
        uv17rPlusProfile,
      );
    });

    test('a profile this build no longer knows falls back', () async {
      // A stored id can outlive the build that wrote it. Leaving the Radio
      // tab with no radio selected would be worse than picking the default.
      final store = InMemorySettingsStore({
        SelectedRadioProfileNotifier.key: 'discontinued-radio',
      });
      expect(
        await _container(store).read(selectedRadioProfileProvider.future),
        defaultRadioProfile,
      );
    });

    test('selecting persists', () async {
      final store = InMemorySettingsStore();
      final container = _container(store);
      await container.read(selectedRadioProfileProvider.future);

      await container
          .read(selectedRadioProfileProvider.notifier)
          .select(uv5gProfile);

      expect(container.read(selectedRadioProfileProvider).value, uv5gProfile);
      expect(store.values[SelectedRadioProfileNotifier.key], uv5gProfile.id);
      expect(
        await _container(store).read(selectedRadioProfileProvider.future),
        uv5gProfile,
      );
    });
  });

  group('the transmit-range unlock', () {
    test('is off for every radio until turned on', () async {
      final container = _container(InMemorySettingsStore());
      await container.read(txUnlockProvider.future);
      final notifier = container.read(txUnlockProvider.notifier);
      for (final profile in radioProfiles) {
        expect(notifier.isEnabledFor(profile), isFalse, reason: profile.id);
      }
    });

    test('is per radio, because the acknowledgement is', () async {
      // Agreeing to widen a Mini says nothing about a UV-17R Plus: different
      // radio, different ranges, different acknowledgement.
      final container = _container(InMemorySettingsStore());
      await container.read(txUnlockProvider.future);
      final notifier = container.read(txUnlockProvider.notifier);

      await notifier.setEnabled(uv5rProfile, true);

      expect(notifier.isEnabledFor(uv5rProfile), isTrue);
      expect(notifier.isEnabledFor(bfF8hpProfile), isFalse);
    });

    test('persists across containers', () async {
      final store = InMemorySettingsStore();
      final first = _container(store);
      await first.read(txUnlockProvider.future);
      await first.read(txUnlockProvider.notifier).setEnabled(uv5rProfile, true);

      final second = _container(store);
      await second.read(txUnlockProvider.future);
      expect(
        second.read(txUnlockProvider.notifier).isEnabledFor(uv5rProfile),
        isTrue,
      );
    });

    test('cannot be turned on for a radio with no software path', () async {
      const locked = RadioProfile(
        id: 'test-locked',
        displayName: 'Test',
        rxRanges: [FreqRange(136000000, 174000000)],
        factoryTxRanges: [FreqRange(144000000, 148000000)],
        channelCapacity: 16,
        nameLength: 6,
        programmingFamily: ProgrammingFamily.serialUv5r,
      );
      final store = InMemorySettingsStore();
      final container = _container(store);
      await container.read(txUnlockProvider.future);
      final notifier = container.read(txUnlockProvider.notifier);

      await notifier.setEnabled(locked, true);

      expect(notifier.isEnabledFor(locked), isFalse);
      expect(store.values, isEmpty, reason: 'nothing should have been stored');
    });

    test(
      'a stale stored true for an unlockable-no-more radio reads false',
      () async {
        // A setting cannot grant a capability the radio does not have, whatever
        // an older build wrote.
        const locked = RadioProfile(
          id: 'test-locked',
          displayName: 'Test',
          rxRanges: [FreqRange(136000000, 174000000)],
          factoryTxRanges: [FreqRange(144000000, 148000000)],
          channelCapacity: 16,
          nameLength: 6,
          programmingFamily: ProgrammingFamily.serialUv5r,
        );
        final store = InMemorySettingsStore({
          TxUnlockNotifier.key: jsonEncode({'test-locked': true}),
        });
        final container = _container(store);
        await container.read(txUnlockProvider.future);
        expect(
          container.read(txUnlockProvider.notifier).isEnabledFor(locked),
          isFalse,
        );
      },
    );

    test('an unreadable setting reads as off', () async {
      for (final corrupt in ['not json', '[]', '{"a": "yes"}']) {
        final store = InMemorySettingsStore({TxUnlockNotifier.key: corrupt});
        final container = _container(store);
        await container.read(txUnlockProvider.future);
        expect(
          container.read(txUnlockProvider.notifier).isEnabledFor(uv5rProfile),
          isFalse,
          reason: corrupt,
        );
      }
    });

    test('turning it off again persists', () async {
      final store = InMemorySettingsStore();
      final container = _container(store);
      await container.read(txUnlockProvider.future);
      final notifier = container.read(txUnlockProvider.notifier);

      await notifier.setEnabled(uv5rProfile, true);
      await notifier.setEnabled(uv5rProfile, false);

      expect(notifier.isEnabledFor(uv5rProfile), isFalse);
      final reread = _container(store);
      await reread.read(txUnlockProvider.future);
      expect(
        reread.read(txUnlockProvider.notifier).isEnabledFor(uv5rProfile),
        isFalse,
      );
    });
  });

  group('txUnlockEnabledProvider', () {
    test('follows the selected radio', () async {
      final store = InMemorySettingsStore({
        SelectedRadioProfileNotifier.key: uv5rProfile.id,
        TxUnlockNotifier.key: jsonEncode({uv5rProfile.id: true}),
      });
      final container = _container(store);
      await container.read(selectedRadioProfileProvider.future);
      await container.read(txUnlockProvider.future);

      expect(container.read(txUnlockEnabledProvider), isTrue);

      // Switching to a radio whose family has no band limits turns it off,
      // whatever is stored for the previous one.
      await container
          .read(selectedRadioProfileProvider.notifier)
          .select(uv5rMiniProfile);
      expect(container.read(txUnlockEnabledProvider), isFalse);
    });

    test('is false while anything is still loading', () {
      final container = _container(InMemorySettingsStore());
      expect(container.read(txUnlockEnabledProvider), isFalse);
    });
  });

  test('turning the unlock on before the stored settings have loaded keeps '
      'every other radio\'s', () async {
    // The device screen turns it on without ever having watched it, so it
    // can arrive while the stored map is still loading.
    final store = InMemorySettingsStore({
      TxUnlockNotifier.key: jsonEncode({bfF8hpProfile.id: true}),
    });
    final container = _container(store);
    await container
        .read(txUnlockProvider.notifier)
        .setEnabled(uv5rProfile, true);

    expect(jsonDecode(store.values[TxUnlockNotifier.key]!), {
      bfF8hpProfile.id: true,
      uv5rProfile.id: true,
    });
  });

  group('the limits radios came with', () {
    const stock = RadioBandLimits(
      vhf: BandLimit(txEnabled: true, lowerMhz: 136, upperMhz: 174),
      uhf: BandLimit(txEnabled: true, lowerMhz: 400, upperMhz: 520),
    );
    const regional = RadioBandLimits(
      vhf: BandLimit(txEnabled: true, lowerMhz: 144, upperMhz: 148),
      uhf: BandLimit(txEnabled: true, lowerMhz: 420, upperMhz: 450),
    );
    OriginalBandLimits read(RadioBandLimits limits, int day) =>
        OriginalBandLimits(limits: limits, readAt: DateTime.utc(2026, 9, day));
    final first = read(stock, 20);

    // Regression: only the first was kept, so the second radio of a model
    // lost its own and was put back to the first one's.
    test('are kept for every radio of a model, oldest first', () async {
      final store = InMemorySettingsStore();
      final notifier = _container(
        store,
      ).read(originalBandLimitsProvider.notifier);
      final second = read(regional, 21);
      await notifier.record(uv5rProfile, second);
      await notifier.record(uv5rProfile, first);

      final reloaded = await _container(
        store,
      ).read(originalBandLimitsProvider.future);
      expect(reloaded, {
        uv5rProfile.id: [first, second],
      });
    });

    test('are kept once each, as first read', () async {
      final store = InMemorySettingsStore();
      final notifier = _container(
        store,
      ).read(originalBandLimitsProvider.notifier);
      await notifier.record(uv5rProfile, first);
      await notifier.record(uv5rProfile, read(stock, 25));
      expect(await _container(store).read(originalBandLimitsProvider.future), {
        uv5rProfile.id: [first],
      });
    });

    test('are kept per model', () async {
      final container = _container(InMemorySettingsStore());
      await container
          .read(originalBandLimitsProvider.notifier)
          .record(uv5rProfile, first);
      final kept = container.read(originalBandLimitsProvider).value!;
      expect(kept[uv5rProfile.id], [first]);
      expect(kept[bfF8hpProfile.id], isNull);
    });

    test('kept by an earlier version are still there, and stay where they '
        'were', () async {
      // One record for each model, which is what an older build reads.
      final old = jsonEncode({uv5rProfile.id: first.toJson()});
      final store = InMemorySettingsStore({
        OriginalBandLimitsNotifier.keyV1: old,
      });
      final container = _container(store);
      expect(await container.read(originalBandLimitsProvider.future), {
        uv5rProfile.id: [first],
      });

      final second = read(regional, 28);
      await container
          .read(originalBandLimitsProvider.notifier)
          .record(uv5rProfile, second);
      expect(store.values[OriginalBandLimitsNotifier.keyV1], old);
      expect(await _container(store).read(originalBandLimitsProvider.future), {
        uv5rProfile.id: [first, second],
      });
    });

    test('a UV-82HP shows what was recorded when it was a UV-5R', () {
      // Widened under the UV-5R profile before the HP had its own, its
      // originals are keyed 'uv5r'; with nothing of its own recorded the
      // HP profile still finds them for Put back.
      final kept = {
        uv5rProfile.id: [first],
      };
      final found = OriginalBandLimitsNotifier.lookup(kept, uv82hpProfile)!;
      expect(found.originals, [first]);
      expect(found.fromId, uv5rProfile.id);
      // The legacy id is the HP's only: another model does not borrow it.
      expect(OriginalBandLimitsNotifier.lookup(kept, bfF8hpProfile), isNull);
    });

    test('a UV-82HP widened keeps its own reading, not a UV-5R\'s', () async {
      // Regression: recording looked under the legacy 'uv5r' id too, so a
      // real UV-5R's record stood in for the HP, the HP's own `before` was
      // dropped for good, and Put back wrote the UV-5R's limits into it.
      final container = _container(InMemorySettingsStore());
      final notifier = container.read(originalBandLimitsProvider.notifier);
      await notifier.record(uv5rProfile, first);
      // The very same limits, so only whose they are tells them apart.
      final hpBefore = read(stock, 28);
      await notifier.record(uv82hpProfile, hpBefore);
      final kept = container.read(originalBandLimitsProvider).value!;
      expect(kept[uv82hpProfile.id], [hpBefore]);
      expect(kept[uv5rProfile.id], [first]);
      // Its own reading now wins over the legacy one.
      final found = OriginalBandLimitsNotifier.lookup(kept, uv82hpProfile)!;
      expect(found.originals, [hpBefore]);
      expect(found.fromId, uv82hpProfile.id);
    });

    test('one record that cannot be read does not hide the others', () async {
      final store = InMemorySettingsStore({
        OriginalBandLimitsNotifier.key: jsonEncode({
          uv5rProfile.id: [
            {'vhf': 'wide'},
            first.toJson(),
            7,
          ],
          bfF8hpProfile.id: <Object?>[],
        }),
      });
      expect(await _container(store).read(originalBandLimitsProvider.future), {
        uv5rProfile.id: [first],
      });
    });

    test('a record that cannot be read is no record, not a guess', () async {
      for (final raw in [
        '{not json',
        '[1, 2]',
        jsonEncode({
          uv5rProfile.id: {'vhf': 'wide'},
        }),
      ]) {
        final store = InMemorySettingsStore({
          OriginalBandLimitsNotifier.key: raw,
          OriginalBandLimitsNotifier.keyV1: raw,
        });
        expect(
          await _container(store).read(originalBandLimitsProvider.future),
          isEmpty,
          reason: raw,
        );
      }
    });
  });
}
