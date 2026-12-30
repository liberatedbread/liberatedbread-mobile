// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every screen-reader announcement the widgets under test send, in order.
///
/// Call it before the first pump that could announce: it listens from the
/// moment it is installed, and what was said earlier is gone. The handler is
/// removed again when the test ends, so it must be called inside a test.
///
/// The one copy of what nine suites each installed by hand, differing only
/// in how they spelled the casts.
List<String> captureAnnouncements(WidgetTester tester) {
  final spoken = <String>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      final map = (message as Map).cast<String, dynamic>();
      if (map['type'] == 'announce') {
        spoken.add((map['data'] as Map)['message'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        ),
  );
  return spoken;
}
