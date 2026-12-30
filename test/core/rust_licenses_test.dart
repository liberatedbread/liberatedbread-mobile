// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/rust_licenses.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    LicenseRegistry.reset();
    debugResetRustLicenses();
  });

  Map<String, dynamic> asset() =>
      jsonDecode(File(rustLicensesAsset).readAsStringSync())
          as Map<String, dynamic>;

  test('the asset knows every crate in Cargo.lock', () {
    final data = asset();
    // Without a source it is the app's own crate, whose version may change.
    final locked = {
      for (final m in RegExp(
        r'name = "([^"]+)"\r?\nversion = "([^"]+)"\r?\nsource = ',
      ).allMatches(File('rust/Cargo.lock').readAsStringSync()))
        '${m[1]} ${m[2]}',
    };
    expect(locked, isNotEmpty);
    expect(
      {...data['crates'] as List, ...data['not_linked'] as List},
      locked,
      reason:
          'rust/Cargo.lock changed, so the crates linked into the app may '
          'have too. Run: python3 scripts/regen-rust-licenses.py',
    );
  });

  test('every listed crate has a text', () {
    final data = asset();
    final covered = {
      for (final e in data['entries'] as List<dynamic>)
        ...((e as Map<String, dynamic>)['packages'] as List<dynamic>),
    };
    expect(covered, (data['crates'] as List<dynamic>).toSet());
  });

  test('the licence page lists the native core\'s crates', () async {
    registerRustLicenses();
    registerRustLicenses(); // idempotent
    final entries = await LicenseRegistry.licenses.toList();
    final packages = {for (final e in entries) ...e.packages};
    for (final crate in ['serde', 'regex', 'aes', 'p256', 'serialport']) {
      expect(
        packages.any((p) => p.startsWith('$crate ')),
        isTrue,
        reason: '$crate is linked into the native library',
      );
    }
    final serialport = entries.firstWhere(
      (e) => e.packages.any((p) => p.startsWith('serialport ')),
    );
    expect(
      serialport.paragraphs.map((p) => p.text).join('\n'),
      contains('Mozilla Public License'),
    );
    expect(
      entries.length,
      // One more for the borrowed mode names.
      (asset()['entries'] as List<dynamic>).length + 1,
      reason: 'registered once, not twice',
    );
  });

  test('the borrowed mode names carry their notice', () async {
    final entry = await copiedDataLicenseEntries().single;
    expect(entry.packages, ['lotus-lamp-python']);
    expect(
      entry.paragraphs.map((p) => p.text).join(' '),
      contains('Lotus Lamp Python Contributors'),
    );
  });
}
