// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/constants.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/widgets/build_ribbon.dart';

void main() {
  test('a plain build is neither the sideload variant nor a demo', () {
    expect(AppConstants.isSideload, isFalse);
    expect(isMockMode, isFalse);
  });

  for (final (label, ribbon) in [
    (
      'SIDELOAD',
      ({required Widget child}) => BuildRibbon.sideload(child: child),
    ),
    ('DEMO', ({required Widget child}) => BuildRibbon.demo(child: child)),
  ]) {
    testWidgets('$label is on show and lets taps through to the corner', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          // Flutter's own DEBUG ribbon is a Banner too.
          debugShowCheckedModeBanner: false,
          home: ribbon(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Back',
                  onPressed: () => taps++,
                ),
              ),
            ),
          ),
        ),
      );
      final banner = tester.widget<Banner>(find.byType(Banner));
      expect(banner.message, label);
      expect(banner.location, BannerLocation.topStart);

      await tester.tapAt(const Offset(20, 20));
      expect(taps, 1);

      // Paint says nothing to a screen reader. It is told as well, and what
      // is under the ribbon keeps a node of its own to be found by touch.
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(
        tester.getSemantics(find.byTooltip('Back')),
        isSemantics(tooltip: 'Back', isButton: true, label: ''),
      );
      semantics.dispose();
    });
  }

  for (final (where, statusBar, at) in [
    ('over a status bar', 24.0, Offset.zero),
    ('in a window, off its title', 0.0, const Offset(-9, -9)),
  ]) {
    testWidgets('DEMO: $where', (tester) async {
      tester.view.viewPadding = FakeViewPadding(
        top: statusBar * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: BuildRibbon.demo(child: SizedBox.expand()),
        ),
      );
      expect(tester.getTopLeft(find.byType(Banner)), at);
    });
  }
}
