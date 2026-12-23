// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/screens/scan_screen.dart';
import 'package:liberated_bread_mobile/screens/terms_screen.dart';

import 'demo_mode.dart';

/// Pump until [what] is there, or [within] has gone by.
///
/// Bounded, never pumpAndSettle: a screen that scans, or watches a device,
/// never settles, and waiting for it to is ten minutes to a certain timeout
/// (the trap documented at length in mock_flow_test.dart).
Future<void> pumpUntil(
  WidgetTester tester,
  Finder what, {
  Duration within = const Duration(seconds: 20),
}) async {
  const step = Duration(milliseconds: 100);
  for (
    var waited = Duration.zero;
    waited < within && what.evaluate().isEmpty;
    waited += step
  ) {
    await tester.pump(step);
  }
}

/// Start the app by its own [main], and get past the terms to the first
/// screen.
///
/// No ProviderScope, no overrides, no pumpWidget: main() calls runApp itself,
/// and anything put together here would be testing this file instead.
Future<void> bootApp(WidgetTester tester, Future<void> Function() main) async {
  // In demo mode main() gives the app its own preferences, folders and
  // network, for as long as the process lasts. ci_all_test.dart runs other
  // suites in this one.
  demoModeForThisTest();

  // main() takes uncaught errors for the app's log. This test's own failures
  // are among them, and one the test never hears of leaves it waiting for its
  // timeout.
  final onError = FlutterError.onError;
  await main();
  FlutterError.onError = onError;

  // On a fresh install the first-launch disclaimer gate is shown before the
  // app proper. Accept it so the boot proceeds; where terms were already
  // accepted the gate never appears and this is a no-op.
  final terms = find.byType(TermsScreen);
  await pumpUntil(
    tester,
    find.byWidgetPredicate((w) => w is TermsScreen || w is ScanScreen),
  );
  if (terms.evaluate().isNotEmpty) {
    final accept = find.text('I understand and agree');
    // Scrolled to, not just made visible: the gate is a ListView, and on a
    // short phone the button below its cache extent is not built at all —
    // ensureVisible on a finder with no element is "Bad state: No element".
    // Unseen for as long as the terms happened to be accepted already on the
    // simulator; the keychain suite's fresh-install case now runs first and
    // clears them.
    await tester.scrollUntilVisible(
      accept,
      200,
      scrollable: find.descendant(of: terms, matching: find.byType(Scrollable)),
    );
    await tester.pump();
    await tester.tap(accept);
  }
  await pumpUntil(tester, find.byType(ScanScreen));
}
