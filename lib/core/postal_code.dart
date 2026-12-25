// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Recognising US ZIP codes and Canadian postal codes as people type them.

final _zip = RegExp(r'^(\d{5})(?:[- ]?\d{4})?$');

// The letters Canada Post leaves out (D F I O Q U everywhere, W and Z as well
// in first place) are what a misread code tends to contain.
final _canadian = RegExp(
  r'^([ABCEGHJ-NPRSTVXY]\d[ABCEGHJ-NPRSTV-Z])'
  r'(?:[- ]?(\d[ABCEGHJ-NPRSTV-Z]\d))?$',
);

/// [input] as the bundled table spells it, or null if it is neither country's
/// code: `98101` for a ZIP or ZIP+4, `K1A0B1` for a Canadian code, `K1A` for
/// just its first half.
String? normalizePostalCode(String input) {
  final text = input.trim().toUpperCase();
  final zip = _zip.firstMatch(text);
  if (zip != null) return zip.group(1);
  final canadian = _canadian.firstMatch(text);
  if (canadian == null) return null;
  return '${canadian.group(1)}${canadian.group(2) ?? ''}';
}
