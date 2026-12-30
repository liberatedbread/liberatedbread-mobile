// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../core/error_text.dart';
import '../core/log.dart';

/// Say [message] in a snack bar, or nothing at all where there is no
/// [Scaffold] to show it — a card reused inside a sheet or a test harness
/// should not throw just because it had something to report.
void showSnack(BuildContext context, String message) =>
    ScaffoldMessenger.maybeOf(context)?.say(message);

/// The plain one-line snack bars, for the many handlers that capture the
/// messenger before an `await` and speak through it afterwards. Anything with
/// an action, a duration or other dressing still builds its own [SnackBar].
extension SnackMessages on ScaffoldMessengerState {
  void say(String message) => showSnackBar(SnackBar(content: Text(message)));

  /// Say what went wrong, worded (and logged) by [friendlyErrorText].
  void sayError(
    Object error, {
    required String fallback,
    String? context,
    Logger? log,
  }) => say(
    friendlyErrorText(error, fallback: fallback, context: context, log: log),
  );
}
