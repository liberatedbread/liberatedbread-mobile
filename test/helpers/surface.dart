// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lays the test out on a [size] surface at one logical pixel per physical
/// one, and puts the default view back when the test ends.
///
/// The three lines this replaces were written out in some sixty files, with
/// three spellings of the teardown. The size stays the caller's to choose:
/// a 320-wide phone, a landscape 667x375 and a surface tall enough for a lazy
/// list to build its last row are each a deliberate part of the test using
/// them, so there is no "tall" or "phone" constant here to round them onto.
void useSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
