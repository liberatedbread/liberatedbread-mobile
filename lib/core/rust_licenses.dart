// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// The licences of the Rust crates linked into the app's native library.
///
/// Flutter's licence page lists Dart packages (and the engine) on its own;
/// the crates the native core is built from are invisible to it. This asset is
/// generated from rust/Cargo.lock by scripts/regen-rust-licenses.py, and a
/// test fails when the lockfile moves without it.
const rustLicensesAsset = 'assets/licenses/rust_crates.json';

/// The notice for the mode names in light_mode_names.dart, which came from a
/// Python project no package list knows about.
const lotusNamesLicenseAsset = 'assets/licenses/lotus_lamp_python.txt';

bool _registered = false;

/// Add [rustLicensesAsset]'s entries to [LicenseRegistry]. Lazy: the asset is
/// read only when the licence page asks. Safe to call more than once.
void registerRustLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(rustLicenseEntries);
  LicenseRegistry.addLicense(copiedDataLicenseEntries);
}

/// Licences of data copied into the app's own source.
Stream<LicenseEntry> copiedDataLicenseEntries() async* {
  yield LicenseEntryWithLineBreaks(const [
    'lotus-lamp-python',
  ], await rootBundle.loadString(lotusNamesLicenseAsset));
}

/// One [LicenseEntry] per distinct text, under every crate that ships it.
/// Crates are named with their version ("serde 1.0.229"), which keeps them
/// apart from a Dart package of the same name on the licence page.
Stream<LicenseEntry> rustLicenseEntries() async* {
  final data =
      jsonDecode(await rootBundle.loadString(rustLicensesAsset))
          as Map<String, dynamic>;
  for (final entry in data['entries'] as List<dynamic>) {
    final e = entry as Map<String, dynamic>;
    yield LicenseEntryWithLineBreaks(
      (e['packages'] as List<dynamic>).cast<String>(),
      e['text'] as String,
    );
  }
}

@visibleForTesting
void debugResetRustLicenses() => _registered = false;
