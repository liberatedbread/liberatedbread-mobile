// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';

void main() {
  final now = DateTime(2026, 6);

  test('a print is held back by exactly what should hold it', () {
    String? blocker(
      UvPhase phase, {
      List<UvFault> faults = const [],
      List<UvSupply> supplies = const [],
    }) => UvPrinterStatus(
      phase: phase,
      faults: faults,
      supplies: supplies,
    ).printBlocker;

    expect(blocker(UvPhase.idle), isNull);
    expect(
      blocker(
        UvPhase.idle,
        faults: [const UvFault('Lid dusty')],
        supplies: [
          const UvSupply('White', level: 0.01),
          UvSupply('Gloss', expires: DateTime(2020)),
          const UvSupply('Waste', level: 0.99, isWaste: true),
          const UvSupply('Black'),
        ],
      ),
      isNull,
    );
    expect(
      blocker(
        UvPhase.idle,
        faults: [
          const UvFault('Lid dusty'),
          const UvFault('Lid open', blocksPrinting: true),
        ],
      ),
      'Lid open',
    );
    expect(
      blocker(UvPhase.idle, supplies: [const UvSupply('White', level: 0)]),
      'White has run out.',
    );
    expect(
      blocker(
        UvPhase.idle,
        supplies: [const UvSupply('Waste', level: 1, isWaste: true)],
      ),
      'Waste is full.',
    );
    // Everything but idle is a no, the states nobody has read included.
    for (final phase in UvPhase.values) {
      if (phase == UvPhase.idle) continue;
      expect(blocker(phase), isNotNull, reason: phase.name);
    }
  });

  test('a supply is warned about only when the printer says enough', () {
    for (final (supply, warning) in [
      (const UvSupply('White'), null),
      (const UvSupply('White', level: 0.5), null),
      (const UvSupply('White', level: 0.05), 'White is low.'),
      (const UvSupply('White', level: 0), 'White has run out.'),
      (
        UvSupply('White', level: 0.5, expires: DateTime(2026, 5, 31)),
        'White is past its date.',
      ),
      (UvSupply('White', expires: DateTime(2026, 7)), null),
      // The other way round for one that fills.
      (const UvSupply('Waste', level: 0.05, isWaste: true), null),
      (
        const UvSupply('Waste', level: 0.8, isWaste: true),
        'Waste is nearly full.',
      ),
    ]) {
      expect(supply.warning(now), warning);
    }
  });

  test('faults and supplies are warned of together', () {
    expect(
      const UvPrinterStatus(
        faults: [UvFault('The filter is worn')],
        supplies: [UvSupply('Cyan', level: 1), UvSupply('White', level: 0.05)],
      ).warnings(now),
      ['The filter is worn.', 'White is low.'],
    );
  });
}
