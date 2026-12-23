// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Expect the text [finder] finds to be laid out in full, whether or not it
/// has to be scrolled to.
///
/// A [Text] with less room than it needs is cut off, and nothing says so: no
/// exception and no overflow stripe.
void expectWholeText(WidgetTester tester, Finder finder) {
  final text = tester.renderObject<RenderParagraph>(finder);
  expect(
    text.size.height,
    greaterThanOrEqualTo(text.getMaxIntrinsicHeight(text.size.width)),
    reason: 'none of it is cut off',
  );
}
