// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The iOS half of "a shared file that could not be taken says why". The
// Swift is not compiled by any host test, so this pins the contract the Dart
// side (ShareInService) decodes: a file that is too large or unreadable goes
// to Dart as an error payload on BOTH paths, instead of being dropped.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = File('ios/Runner/AppDelegate.swift').readAsStringSync();

  test('a refused file becomes an error payload, not nil', () {
    expect(source, contains('failure("too_large", url)'));
    expect(source, contains('failure("unreadable", url)'));
    expect(
      source,
      contains('["error": reason, "name": url.lastPathComponent]'),
    );

    // Inside read(), the only bare `return nil` left is for a URL that is
    // not a file at all.
    final start = source.indexOf('private func read(_ url: URL)');
    final end = source.indexOf('private func failure(');
    expect(start, greaterThan(0));
    expect(end, greaterThan(start));
    final read = source.substring(start, end);
    expect('return nil'.allMatches(read), hasLength(1));
    expect(read, contains('guard url.isFileURL else { return nil }'));
  });

  test('both the cold-launch and the running path pass it on', () {
    // Cold launch: whatever read() returned is held for `initialShare`.
    expect(source, contains('pending = share'));
    expect(source, contains('result(self?.pending)'));
    // Running: straight to Dart.
    expect(
      source,
      contains('channel.invokeMethod("shared", arguments: share)'),
    );
  });

  test('the size limit is still checked before the file is read', () {
    final sizeCheck = source.indexOf('.fileSizeKey');
    final readAll = source.indexOf('Data(contentsOf: url)');
    expect(sizeCheck, greaterThan(0));
    expect(readAll, greaterThan(sizeCheck));
  });
}
