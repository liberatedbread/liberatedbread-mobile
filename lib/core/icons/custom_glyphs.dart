// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The app's own glyphs, for things Material Icons draws wrongly or not at
// all. Drawn by scripts/regen-icon-font.py, which owns the shapes and code
// points; see README.md in this directory.

import 'package:flutter/widgets.dart';

abstract final class CustomGlyphs {
  static const String _family = 'LiberatedBreadIcons';

  /// A tower purifier with clean air curling out of it.
  static const IconData airPurifier = IconData(0xe000, fontFamily: _family);

  /// Dust going into a pleated panel, clean air coming out. Material's
  /// `filter_alt` is a funnel: it filters a list, not the air.
  static const IconData airFilter = IconData(0xe001, fontFamily: _family);
}
