// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Waiting on an outcome rather than on a count of event-loop turns. Ten
// suites each had their own loop for this, with budgets counted in rounds
// and four different ideas of what running out means — one of them nothing
// at all, which turns a hang into an unrelated assertion further down.
//
// Both waits here are bounded in REAL time and both FAIL the test, naming
// what they waited for. The default budgets are generous on purpose: a wait
// costs only as long as the condition takes, and the limit is reached only
// by a test that was going to fail anyway.
//
// Not to be confused with `pumpUntil` in app_boot.dart, which advances the
// FAKE clock only and is deliberately silent when it runs out.
import 'package:flutter_test/flutter_test.dart';

/// Polls [done] in real time until it holds, failing after [within].
///
/// For plain `test`s (and code already inside `tester.runAsync`). Prefer a
/// fixed sleep only where the wait is deterministic; poll where a production
/// timer re-arms itself from when it last fired, or real I/O is involved —
/// load stretches those, and a fixed sleep then races them.
Future<void> until(
  bool Function() done, {
  String what = 'condition',
  Duration within = const Duration(seconds: 5),
  Duration every = const Duration(milliseconds: 5),
}) async {
  final waited = Stopwatch()..start();
  while (!done()) {
    if (waited.elapsed > within) fail('never: $what (waited $within)');
    await Future<void>.delayed(every);
  }
}

/// The widget-test form of [until]: lets [every] of REAL time pass, then
/// pumps the same amount of fake time, until [done] holds.
///
/// For work the fake clock never waits for — the Rust codec answers from
/// another thread — where each answer also needs a pump of its own to be
/// heard. [describe], when given, is asked only on failure, for what was on
/// screen instead.
Future<void> pumpUntilTrue(
  WidgetTester tester,
  bool Function() done, {
  String what = 'condition',
  Duration within = const Duration(seconds: 10),
  Duration every = const Duration(milliseconds: 20),
  String Function()? describe,
}) async {
  final waited = Stopwatch()..start();
  while (!done()) {
    if (waited.elapsed > within) {
      final detail = describe == null ? '' : ': ${describe()}';
      fail('never: $what (waited $within)$detail');
    }
    await tester.runAsync(() => Future<void>.delayed(every));
    await tester.pump(every);
  }
}
