// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/postal_code.dart';

void main() {
  test('takes the ways people write a code', () {
    for (final (typed, code) in [
      ('98101', '98101'),
      (' 98101 ', '98101'),
      ('98101-1234', '98101'),
      ('981011234', '98101'),
      ('K1A 0B1', 'K1A0B1'),
      ('k1a0b1', 'K1A0B1'),
      ('k1a-0b1', 'K1A0B1'),
      ('m5v', 'M5V'),
    ]) {
      expect(normalizePostalCode(typed), code, reason: typed);
    }
  });

  test('refuses what is neither', () {
    for (final typed in [
      '', '9810', '981011', '98101-12', 'FN31pr', 'K1A 0B', 'K1A 0O1', //
      'D1A 0B1', 'SW1A 1AA',
    ]) {
      expect(normalizePostalCode(typed), isNull, reason: typed);
    }
  });
}
