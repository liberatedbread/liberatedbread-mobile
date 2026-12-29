// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/log.dart';

/// Everything logged from here to the end of the test, down to debug.
List<LogRecord> captureLog() {
  final (sink, level) = (Log.sink, Log.minLevel);
  addTearDown(() {
    Log.sink = sink;
    Log.minLevel = level;
  });
  final logged = <LogRecord>[];
  Log.sink = logged.add;
  Log.minLevel = LogLevel.debug;
  return logged;
}

extension CapturedText on List<LogRecord> {
  String get text => map((r) => r.format()).join('\n');
}
