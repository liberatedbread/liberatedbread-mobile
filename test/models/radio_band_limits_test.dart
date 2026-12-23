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

    test('numbers no radio could hold open nothing up', () {
      for (final broken in [
        mhz(0, 1000, 400, 520),
        mhz(174, 136, 400, 520),
        mhz(136, 1665, 400, 520),
      ]) {
        expect(_stock.widenedBy(broken), _stock, reason: broken.label);
        expect(broken.widenedBy(_stock), _stock, reason: broken.label);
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
