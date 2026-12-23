// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_band_limits.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/providers/radio_profile_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/services/settings_store.dart';

import '../fakes/in_memory_settings_store.dart';

/// A device with no room to save anything while [full].
class _FullStore extends InMemorySettingsStore {
  bool full = true;

  @override
  Future<void> write(String key, String value) {
    if (full) throw SettingNotSavedException(key);
    return super.write(key, value);
  }
}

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

    test('is the one chosen even when it cannot be saved', () async {
      final container = _container(_FullStore());
      await container.read(selectedRadioProfileProvider.future);
      await container
          .read(selectedRadioProfileProvider.notifier)
          .select(uv5gProfile);
      expect(container.read(selectedRadioProfileProvider).value, uv5gProfile);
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

    // It is set once the radio has been written, so there is nothing to
    // stop, and "that did not finish" would be untrue.
    test('that cannot be saved holds until the app closes', () async {
      final container = _container(_FullStore());
      await container.read(txUnlockProvider.future);
      final notifier = container.read(txUnlockProvider.notifier);
      await notifier.setEnabled(uv5rProfile, true);
      expect(notifier.isEnabledFor(uv5rProfile), isTrue);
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
    final widened = RadioBandLimits.widenedFor(uv5rProfile)!;
    OriginalBandLimits read(
      RadioBandLimits limits,
      int day, {
      RadioBandLimits? setTo,
    }) => OriginalBandLimits(
      limits: limits,
      readAt: DateTime.utc(2026, 9, day),
      setTo: setTo,
    );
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
      final kept = read(stock, 20, setTo: widened);
      await notifier.record(uv5rProfile, kept);
      await notifier.record(uv5rProfile, read(stock, 25, setTo: widened));
      expect(await _container(store).read(originalBandLimitsProvider.future), {
        uv5rProfile.id: [kept],
      });
      // Not the same once this app has set one to something else.
      final other = read(stock, 26, setTo: regional);
      await notifier.record(uv5rProfile, other);
      expect(await _container(store).read(originalBandLimitsProvider.future), {
        uv5rProfile.id: [kept, other],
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
      // originals are keyed 'uv5r'; the HP profile still finds them for Put
      // back.
      final kept = {
        uv5rProfile.id: [first],
      };
      final found = OriginalBandLimitsNotifier.lookup(kept, uv82hpProfile);
      expect(found.single.limits, stock);
      expect(found.single.fromId, uv5rProfile.id);
      expect(found.single.firstRadioOnly, isTrue);
      // Nothing was kept of what it was set to, but it was always the same.
      expect(found.single.setTo, {widened});
      // The legacy id is the HP's only: another model does not borrow it.
      expect(OriginalBandLimitsNotifier.lookup(kept, bfF8hpProfile), isEmpty);
    });

    test('a UV-82HP is not shown what this version kept of a UV-5R', () {
      // Which it will not program a UV-82HP as, so it is never an HP's.
      final found = OriginalBandLimitsNotifier.lookup({
        uv5rProfile.id: [read(stock, 20, setTo: widened)],
      }, uv82hpProfile);
      expect(found, isEmpty);
    });

    test('a UV-82HP widened keeps its own reading, not a UV-5R\'s', () async {
      // Regression: recording looked under the legacy 'uv5r' id too, so a
      // real UV-5R's record stood in for the HP, the HP's own `before` was
      // dropped for good, and Put back wrote the UV-5R's limits into it.
      final container = _container(InMemorySettingsStore());
      final notifier = container.read(originalBandLimitsProvider.notifier);
      await notifier.record(uv5rProfile, first);
      // The very same limits, so only whose they are tells them apart.
      final hpBefore = read(stock, 28, setTo: widened);
      await notifier.record(uv82hpProfile, hpBefore);
      final kept = container.read(originalBandLimitsProvider).value!;
      expect(kept[uv82hpProfile.id], [hpBefore]);
      expect(kept[uv5rProfile.id], [first]);
      // One set to offer, and its own reading says whose.
      final found = OriginalBandLimitsNotifier.lookup(kept, uv82hpProfile);
      expect(found.single.fromId, uv82hpProfile.id);
      expect(found.single.readAt, hpBefore.readAt);
      expect(found.single.firstRadioOnly, isFalse);
    });

    // Regression: the first id with anything under it was all that was
    // shown, so one HP's own record hid another's from before.
    test('a UV-82HP is offered its own and the older ones, oldest '
        'first', () {
      final found = OriginalBandLimitsNotifier.lookup({
        uv82hpProfile.id: [read(regional, 28, setTo: widened)],
        uv5rProfile.id: [first],
      }, uv82hpProfile);
      expect(found.map((each) => (each.limits, each.fromId)), [
        (stock, uv5rProfile.id),
        (regional, uv82hpProfile.id),
      ]);
    });

    // It set one open further to the same range too. The copy taken before
    // that, put back with its limits, then opens the radio up to both.
    test('one an earlier version cut down is known as it left it, and with '
        'what it lost', () {
      const openEdge = RadioBandLimits(
        vhf: BandLimit(txEnabled: true, lowerMhz: 108, upperMhz: 174),
        uhf: BandLimit(txEnabled: true, lowerMhz: 400, upperMhz: 520),
      );
      final found = OriginalBandLimitsNotifier.lookup({
        uv5rProfile.id: [read(openEdge, 20)],
      }, uv5rProfile);
      expect(found.single.setTo, {widened, openEdge.widenedBy(widened)});
      expect(found.single.cutDown, isTrue);
    });

    // An earlier version widened radios and kept nothing of them, so once it
    // widened one of a model, no set is sure to be the one to put back.
    test('every set says whether others may not have been kept', () {
      List<bool> othersNotKept(Map<String, List<OriginalBandLimits>> kept) => [
        for (final each in OriginalBandLimitsNotifier.lookup(
          kept,
          uv82hpProfile,
        ))
          each.othersNotKept,
      ];
      final own = [
        read(stock, 27, setTo: widened),
        read(regional, 28, setTo: widened),
      ];
      expect(othersNotKept({uv82hpProfile.id: own}), [false, false]);
      expect(
        othersNotKept({
          uv82hpProfile.id: [first, ...own],
        }),
        [true, true],
      );
      expect(
        othersNotKept({
          uv82hpProfile.id: own,
          uv5rProfile.id: [first],
        }),
        [true, true],
      );
    });

    test('one set of limits is offered once, with all it was set to', () {
      const open = RadioBandLimits(
        vhf: BandLimit(txEnabled: true, lowerMhz: 108, upperMhz: 199),
        uhf: BandLimit(txEnabled: true, lowerMhz: 350, upperMhz: 550),
      );
      final found = OriginalBandLimitsNotifier.lookup({
        uv5rProfile.id: [
          first,
          read(stock, 24, setTo: widened),
          read(stock, 26, setTo: open),
        ],
      }, uv5rProfile);
      expect(found.single.limits, stock);
      expect(found.single.setTo, {widened, open});
      expect(found.single.firstRadioOnly, isFalse);
      expect(found.single.readAt, DateTime.utc(2026, 9, 24));
    });

    // What a radio held is only worth reading if it outlives the write.
    test('that cannot be saved are not kept, and it says so', () async {
      final store = _FullStore();
      final container = _container(store);
      final notifier = container.read(originalBandLimitsProvider.notifier);
      await expectLater(
        notifier.record(uv5rProfile, first),
        throwsA(isA<OriginalLimitsNotSavedException>()),
      );
      expect(await container.read(originalBandLimitsProvider.future), isEmpty);
      // Room again, so the next try is not told it is there already.
      store.full = false;
      await notifier.record(uv5rProfile, first);
      expect(await _container(store).read(originalBandLimitsProvider.future), {
        uv5rProfile.id: [first],
      });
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
