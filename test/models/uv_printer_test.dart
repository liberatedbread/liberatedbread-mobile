// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';

void main() {
  test('a described printer survives being stored', () {
    const other = UvCustomPrinter(
      widthMm: 420.5,
      heightMm: 297,
      maxReliefMm: 2.5,
    );
    final read = UvCustomPrinter.fromJson(jsonDecode(jsonEncode(other)))!;
    expect(read.widthMm, 420.5);
    expect(read.heightMm, 297);
    expect(read.maxReliefMm, 2.5);
    expect(read.profile.beds.single.widthMm, 420.5);
  });

  test('a stored printer nobody could have is not one', () {
    const good = {'widthMm': 100, 'heightMm': 100, 'maxReliefMm': 1};
    expect(UvCustomPrinter.fromJson(good), isNotNull);
    for (final bad in <Object?>[
      null,
      'a printer',
      <String, dynamic>{},
      {...good, 'widthMm': 0},
      {...good, 'heightMm': 99999},
      {...good, 'maxReliefMm': 'tall'},
    ]) {
      expect(UvCustomPrinter.fromJson(bad), isNull, reason: '$bad');
    }
  });

  test('every built-in printer has a bed, and ids are not shared', () {
    final ids = {for (final printer in builtInUvPrinters) printer.id};
    expect(ids, hasLength(builtInUvPrinters.length));
    expect(ids, isNot(contains(otherUvPrinterId)));
    for (final printer in builtInUvPrinters) {
      expect(printer.beds, isNotEmpty, reason: printer.name);
      expect(printer.maxReliefMm, greaterThan(0), reason: printer.name);
      expect(printer.bed('no such bed'), printer.beds.first);
    }
  });

  test('a print is held back by exactly what should hold it', () {
    String? blocker(UvPhase phase, [List<UvFault> faults = const []]) =>
        UvPrinterStatus(phase: phase, faults: faults).printBlocker;

    expect(blocker(UvPhase.idle), isNull);
    expect(blocker(UvPhase.idle, [const UvFault('Lid dusty')]), isNull);
    expect(
      blocker(UvPhase.idle, [
        const UvFault('Lid dusty'),
        const UvFault('No white ink', blocksPrinting: true),
      ]),
      'No white ink',
    );
    // Everything but idle is a no, the states nobody has read included.
    for (final phase in UvPhase.values) {
      if (phase == UvPhase.idle) continue;
      expect(blocker(phase), isNotNull, reason: phase.name);
    }
  });

  test('ink is low or expired only when the printer says so', () {
    final now = DateTime(2026, 6, 1);
    const unknown = UvInkLevel(UvInk.white);
    expect(unknown.low, isFalse);
    expect(unknown.expiredAt(now), isFalse);
    expect(const UvInkLevel(UvInk.white, left: 0.05).low, isTrue);
    expect(
      UvInkLevel(UvInk.white, expires: DateTime(2026, 5, 31)).expiredAt(now),
      isTrue,
    );
  });
}
