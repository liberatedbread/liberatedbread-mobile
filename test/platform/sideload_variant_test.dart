// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// scripts/sideload.sh builds a play copy that must install NEXT TO the regular
// Android app, and the regular build must not pick up any of it. Both halves
// hang off one define, LIBERATED_BREAD_SIDELOAD, in android/app/build.gradle;
// these assertions keep that wiring from drifting into the release artifact.

import 'package:flutter_test/flutter_test.dart';

import 'platform_config_reader.dart';

void main() {
  final gradle = readRepoFile(
    'android/app/build.gradle',
    consequence: 'It switches the sideload variant on.',
  );
  final manifest = readRepoFile(
    'android/app/src/main/AndroidManifest.xml',
    consequence: 'It names the app on the launcher.',
  );

  test('the launcher label comes from the appLabel placeholder', () {
    expect(
      manifest,
      contains(r'android:label="${appLabel}"'),
      reason:
          'build.gradle sets appLabel per variant; a literal label would '
          'make the sideload copy indistinguishable on the launcher.',
    );
  });

  test('only the sideload define renames the app or changes its id', () {
    expect(
      gradle,
      contains('dartDefines.contains("LIBERATED_BREAD_SIDELOAD=true")'),
    );
    expect(
      gradle,
      contains('appLabel: isSideload ? "LB Sideload" : "Liberated Bread"'),
      reason: 'the regular build must keep its store name',
    );
    expect(
      RegExp(
        r'if \(isSideload\) \{\s*(//[^\n]*\n\s*)*'
        r'applicationIdSuffix = "\.sideload"',
      ).hasMatch(gradle),
      isTrue,
      reason:
          'the .sideload suffix must be conditional on the define, or '
          'every build ships under a different application id',
    );
  });
}
