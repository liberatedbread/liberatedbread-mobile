// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Linux app people install is single-instance, and the first-run keyring
// wipe relies on it. A debug build is not, so it can run beside one.
//
// Every instance runs its own Dart main() with its own launch-time snapshot
// of SharedPreferences, over one preferences file and one keyring. With the
// template's G_APPLICATION_NON_UNIQUE, two instances on a fresh install both
// decided "fresh"; the first reconciled and saved a credential, and the
// second, reaching the keyring later, wiped it. Nothing in a build or a Dart
// unit test notices that flag coming back (regenerating the runner scaffold
// restores it), so this reads the C++.
//
// The Dart-level half — a second snapshot must not re-wipe once the first
// has reconciled — is in test/services/secure_settings_store_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// [source] with // and /* */ comments removed, so prose that names a flag
/// cannot satisfy or trip an assertion about code.
String _code(String source) => source
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .replaceAll(RegExp(r'//[^\n]*'), '');

void main() {
  final runner = File('linux/my_application.cc');
  late final String code;

  setUpAll(() {
    expect(runner.existsSync(), isTrue, reason: '${runner.path} must exist');
    code = _code(runner.readAsStringSync());
  });

  test('a second launch is refused, not run beside the first', () {
    final flags = RegExp(
      r'#ifndef NDEBUG\n([^#]*)#elif[^\n]*\n([^#]*)#else\n([^#]*)#endif',
    ).firstMatch(code);
    expect(flags, isNotNull);
    expect(flags![1], contains('G_APPLICATION_NON_UNIQUE'));
    expect(code, contains('"flags", kInstanceFlags'));
    expect(
      'G_APPLICATION_NON_UNIQUE'.allMatches(code),
      hasLength(1),
      reason:
          'NON_UNIQUE lets two instances run on one preferences file and '
          'one keyring, and the second to reach the keyring wipes what the '
          'first saved. Regenerating linux/ from the Flutter template puts it '
          'back.',
    );
    expect(
      code,
      contains('"application-id", APPLICATION_ID'),
      reason: 'uniqueness is per application id; without one there is none',
    );
  });

  test('the first instance raises its window rather than building another', () {
    final activate = RegExp(
      r'static void my_application_activate\([^)]*\)\s*\{(.*?)\n\}',
      dotAll: true,
    ).firstMatch(code);
    expect(activate, isNotNull, reason: 'my_application_activate not found');
    final body = activate!.group(1)!;
    final existing = body.indexOf('gtk_application_get_windows');
    final present = body.indexOf('gtk_window_present');
    final create = body.indexOf('gtk_application_window_new');
    expect(
      existing >= 0 && present > existing && create > present,
      isTrue,
      reason:
          'A second launch is delivered to the first process as another '
          'activate. Building a window there starts a second Flutter engine, '
          'and so a second Dart main() with its own preferences snapshot, in '
          'the same process.',
    );
  });

  test('a refused launch says why', () {
    expect(
      code,
      contains('g_application_get_is_remote'),
      reason:
          'the process exits at once; the log line is the only explanation.',
    );
  });
}
