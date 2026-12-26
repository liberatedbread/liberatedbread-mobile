// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The app's own glyphs, for things Material Icons draws wrongly or not at
// all. Drawn by scripts/regen-icon-font.py, which owns the shapes and code
// points; see README.md in this directory.

import 'package:flutter/widgets.dart';

abstract final class CustomGlyphs {
  static const String _family = 'LiberatedBreadIcons';

  /// Dust going into a pleated panel, clean air coming out. Material's
  /// `filter_alt` is a funnel: it filters a list, not the air. Also what a
  /// purifier of unknown shape wears.
  static const IconData airFilter = IconData(0xe000, fontFamily: _family);

  /// A purifier known to be a tower, with clean air curling out of it.
  static const IconData towerPurifier = IconData(0xe001, fontFamily: _family);

  /// The same pleated panel laid flat, with a drop of water below it.
  static const IconData waterFilter = IconData(0xe002, fontFamily: _family);
}
