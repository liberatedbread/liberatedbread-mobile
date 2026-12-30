// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Android half of "a shared file that could not be taken says why". The
// Kotlin is not compiled by any host test, so this pins the contract the Dart
// side (ShareInService) decodes, the same one ios_share_in_errors_test.dart
// pins for Swift: a file that is too large or unreadable goes to Dart as an
// error payload instead of being dropped.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = File(
    'android/app/src/main/kotlin/ca/pigscanfly/liberatedbread/MainActivity.kt',
  ).readAsStringSync();

  String readShareBody() {
    final start = source.indexOf('private fun readShare(intent: Intent?)');
    final end = source.indexOf('private fun failure(');
    expect(start, greaterThan(0));
    expect(end, greaterThan(start));
    return source.substring(start, end);
  }

  test('a refused file becomes an error payload, not null', () {
    final body = readShareBody();
    expect(body, contains('return failure("too_large", uri)'));
    expect(body, contains('?: return failure("unreadable", uri)'));
    expect(body, contains('if (bytes.isEmpty()) return failure("unreadable"'));
    expect(
      source,
      contains('mapOf("error" to reason, "name" to displayName(uri))'),
    );

    // The only bare nulls left are above the read, for an intent that is not
    // a share at all: no intent, an action that carries no file, or no URI.
    final reading = body.substring(body.indexOf('return try {'));
    expect(reading, isNot(contains('return null')));
    expect(RegExp(r'^\s+null$', multiLine: true).hasMatch(reading), isFalse);
  });

  test('only a content:// URI is opened', () {
    // The SEND filter cannot restrict the scheme, so any app can put a
    // file:// path in EXTRA_STREAM, one into this app's own data included.
    // It is refused before the resolver is asked, with the payload Dart
    // already has a message for.
    final body = readShareBody();
    const refusal =
        'if (uri.scheme != "content") return failure("unreadable", uri)';
    expect(body, contains(refusal));
    expect(
      body.indexOf(refusal),
      lessThan(body.indexOf('contentResolver.openInputStream(uri)')),
    );
  });

  test('a thrown read or an exhausted heap is reported too', () {
    final body = readShareBody();
    expect(
      body,
      matches(
        RegExp(r'catch \(e: Exception\) \{\s+failure\("unreadable", uri\)'),
      ),
    );
    expect(
      body,
      matches(
        RegExp(
          r'catch \(e: OutOfMemoryError\) \{[^}]*failure\("too_large", uri\)',
        ),
      ),
    );
  });

  test('both the cold-launch and the running path pass it on', () {
    // Cold launch: whatever readShare returned is held for `initialShare`.
    expect(
      source,
      contains('waiting.success(share) else pendingShare = share'),
    );
    // Running: only a non-share is dropped, an error payload goes to Dart.
    expect(source, contains('if (share == null) return@readShareInBackground'));
    expect(source, contains('channel.invokeMethod("shared", share)'));
  });
}
