// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/entity_icon.dart';
import 'package:liberated_bread_mobile/core/icons/custom_glyphs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('air filter and purifier entities draw the app\'s own glyph', () {
    expect(entityIconFor(icon: 'mdi:air-filter'), CustomGlyphs.airFilter);
    expect(entityIconFor(icon: 'mdi:air-purifier'), CustomGlyphs.airFilter);
  });

  test('the bundled font maps every custom code point', () async {
    // A code point the font lacks draws an empty box, and nothing else fails.
    final font = await rootBundle.load('assets/fonts/LiberatedBreadIcons.ttf');
    final mapped = _codePoints(font);
    for (final IconData glyph in [
      CustomGlyphs.airFilter,
      CustomGlyphs.towerPurifier,
      CustomGlyphs.waterFilter,
    ]) {
      expect(glyph.fontFamily, 'LiberatedBreadIcons');
      expect(mapped, contains(glyph.codePoint));
    }
  });
}

/// The code points in [font]'s format 4 cmap (every segment but the 0xFFFF
/// terminator).
Set<int> _codePoints(ByteData font) {
  final tables = font.getUint16(4);
  for (var i = 0; i < tables; i++) {
    final record = 12 + i * 16;
    if (font.getUint32(record) != 0x636d6170) continue; // 'cmap'
    final cmap = font.getUint32(record + 8);
    final sub = cmap + font.getUint32(cmap + 8);
    expect(font.getUint16(sub), 4, reason: 'cmap format');
    final segX2 = font.getUint16(sub + 6);
    return {
      for (var s = 0; s < segX2; s += 2)
        for (
          var c = font.getUint16(sub + 16 + segX2 + s);
          c <= font.getUint16(sub + 14 + s) && c != 0xffff;
          c++
        )
          c,
    };
  }
  return {};
}
