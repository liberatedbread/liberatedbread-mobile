// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_band_limits.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';

const _stock = RadioBandLimits(
  vhf: BandLimit(txEnabled: true, lowerMhz: 136, upperMhz: 174),
  uhf: BandLimit(txEnabled: true, lowerMhz: 400, upperMhz: 520),
);

void main() {
  group('RadioBandLimits.widenedFor', () {
    test('widens a UV-5R to the ranges its unlock promises', () {
      final widened = RadioBandLimits.widenedFor(uv5rProfile)!;
      // The same spans the acknowledgement lists and suggestions use,
      // rounded down to whole megahertz.
      expect(
        widened.vhf,
        const BandLimit(txEnabled: true, lowerMhz: 130, upperMhz: 179),
      );
      expect(
        widened.uhf,
        const BandLimit(txEnabled: true, lowerMhz: 400, upperMhz: 520),
      );
    });

    test('every radio with an unlock widens to something', () {
      for (final profile in radioProfiles) {
        if (!profile.txUnlock.supported) continue;
        expect(
          RadioBandLimits.widenedFor(profile),
          isNotNull,
          reason: profile.id,
        );
      }
    });

    test('a radio with no unlock has nothing to widen to', () {
      expect(RadioBandLimits.widenedFor(uv5rMiniProfile), isNull);
      expect(RadioBandLimits.widenedFor(uv5gProfile), isNull);
    });
  });

  RadioBandLimits mhz(
    int vLow,
    int vHigh,
    int uLow,
    int uHigh, {
    bool vhfTx = true,
  }) => RadioBandLimits(
    vhf: BandLimit(txEnabled: vhfTx, lowerMhz: vLow, upperMhz: vHigh),
    uhf: BandLimit(txEnabled: true, lowerMhz: uLow, upperMhz: uHigh),
  );

  group('widenedBy', () {
    test('takes the wider of every edge, whichever side it is on', () {
      final a = mhz(108, 174, 420, 520);
      final b = mhz(130, 179, 400, 450);
      expect(a.widenedBy(b), mhz(108, 179, 400, 520));
      expect(b.widenedBy(a), mhz(108, 179, 400, 520));
    });

    test('leaves limits that are wider already exactly as they are', () {
      final opened = mhz(108, 199, 350, 550);
      expect(opened.widenedBy(_stock), opened);
      expect(opened.widenedBy(opened), opened);
    });

    test('a band that may not transmit has nothing to keep, however wide '
        'its numbers', () {
      final off = mhz(100, 200, 400, 520, vhfTx: false);
      expect(_stock.widenedBy(off), _stock);
      expect(off.widenedBy(_stock), _stock);
      expect(off.widenedBy(off), off);
    });

    // Regression: only 1 to 1000 MHz, all CHIRP offers, was taken for limits.
    // A radio opened all the way another way was closed by this app as one
    // that could not transmit at all.
    test('a radio opened up as far as its memory goes keeps all of it', () {
      for (final uncapped in [
        mhz(0, 999, 0, 999),
        mhz(1, 1000, 1, 1000),
        mhz(0, 9999, 0, 9999),
      ]) {
        expect(uncapped.widenedBy(_stock), uncapped, reason: uncapped.label);
        expect(_stock.widenedBy(uncapped), uncapped, reason: uncapped.label);
      }
      expect(mhz(0, 150, 420, 1300).widenedBy(_stock), mhz(0, 174, 400, 1300));
    });

    test('limits that reach nowhere open nothing up', () {
      for (final closed in [mhz(174, 136, 400, 520), mhz(0, 0, 400, 520)]) {
        expect(_stock.widenedBy(closed), _stock, reason: closed.label);
        expect(closed.widenedBy(_stock), _stock, reason: closed.label);
      }
    });

    test('is never narrower than either, whatever they hold', () {
      const edges = [0, 1, 108, 136, 174, 520, 999, 1000, 1001, 9999];
      final bands = [
        for (final lower in edges)
          for (final upper in edges)
            BandLimit(txEnabled: true, lowerMhz: lower, upperMhz: upper),
      ];
      // Whether a radio with [limit] transmits on [mhz].
      bool allows(BandLimit limit, int mhz) =>
          limit.txEnabled && limit.lowerMhz <= mhz && mhz <= limit.upperMhz;
      for (final a in bands) {
        for (final b in bands) {
          final both = a.widenedBy(b);
          for (final mhz in [1, 50, 108, 146, 174, 300, 446, 520, 999]) {
            if (allows(a, mhz) || allows(b, mhz)) {
              expect(allows(both, mhz), isTrue, reason: '$a, $b at $mhz');
            }
          }
        }
      }
    });
  });

  group('cameFrom', () {
    final widened = RadioBandLimits.widenedFor(uv5rProfile)!;

    test('what this app widened came from what it was', () {
      for (final original in [
        _stock,
        mhz(144, 148, 420, 450),
        // Open wider at one edge than this app goes, and left so.
        mhz(108, 174, 400, 520),
        mhz(136, 174, 400, 520, vhfTx: false),
      ]) {
        final after = original.widenedBy(widened);
        for (final held in [
          after,
          original,
          RadioBandLimits(vhf: after.vhf, uhf: original.uhf),
          RadioBandLimits(vhf: original.vhf, uhf: after.uhf),
        ]) {
          expect(
            held.cameFrom(original, widened: widened),
            isTrue,
            reason: '${held.label} from ${original.label}',
          );
        }
      }
    });

    test('limits opened another way did not', () {
      for (final held in [
        mhz(108, 199, 350, 550),
        mhz(130, 180, 400, 520),
        mhz(130, 179, 350, 520),
        // Another radio of the model, as it was sold.
        mhz(144, 148, 420, 450),
      ]) {
        expect(
          held.cameFrom(_stock, widened: widened),
          isFalse,
          reason: held.label,
        );
      }
    });
  });

  test('reads the way a person says it', () {
    expect(_stock.label, 'VHF 136–174 MHz and UHF 400–520 MHz');
    const uhfOff = RadioBandLimits(
      vhf: BandLimit(txEnabled: true, lowerMhz: 136, upperMhz: 174),
      uhf: BandLimit(txEnabled: false, lowerMhz: 400, upperMhz: 520),
    );
    expect(uhfOff.label, contains('UHF 400–520 MHz, transmit off'));
  });

  test('limits survive a trip through JSON', () {
    final original = OriginalBandLimits(
      limits: _stock,
      readAt: DateTime.utc(2026, 9, 20),
    );
    final back = OriginalBandLimits.fromJson(
      jsonDecode(jsonEncode(original.toJson())),
    );
    expect(back, original);
  });

  test('anything unreadable reads as nothing, not as a guess', () {
    expect(RadioBandLimits.fromJson('136-174'), isNull);
    expect(
      RadioBandLimits.fromJson({
        'vhf': {'tx': true, 'lower': 136, 'upper': 174},
        'uhf': {'tx': 'yes', 'lower': 400, 'upper': 520},
      }),
      isNull,
    );
    expect(
      OriginalBandLimits.fromJson({..._stock.toJson()}),
      isNull,
      reason: 'no read time',
    );
    expect(
      OriginalBandLimits.fromJson({
        ..._stock.toJson(),
        'readAt': 'last Tuesday',
      }),
      isNull,
    );
    // A non-string readAt used to throw a TypeError out of fromJson
    // instead of returning null, failing the provider that maps every
    // stored entry through it.
    expect(
      OriginalBandLimits.fromJson({..._stock.toJson(), 'readAt': 1758326400}),
      isNull,
    );
  });

  test('two readings of the same limits are equal', () {
    expect(RadioBandLimits.fromJson(_stock.toJson()), _stock);
    expect(_stock.hashCode, RadioBandLimits.fromJson(_stock.toJson()).hashCode);
    expect(_stock, isNot(RadioBandLimits.widenedFor(uv5rProfile)));
  });
}
