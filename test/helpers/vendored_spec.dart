// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter/services.dart';

/// Where the vendored device specs live, relative to the package root (which
/// is the working directory `flutter test` runs with).
const vendoredDevicesDir = 'vendor/protocol-specs/device-specs/devices';

/// A device spec as it is vendored, by file name.
Future<String> vendoredSpec(String file) =>
    File('$vendoredDevicesDir/$file').readAsString();

/// [vendoredSpec], read synchronously.
///
/// For a `main()` body or a top-level initialiser, which cannot await, and
/// for inside `testWidgets`, where real file I/O never completes under the
/// fake clock and the async form would hang the test.
String vendoredSpecSync(String file) =>
    File('$vendoredDevicesDir/$file').readAsStringSync();

/// Every bundled device spec, read straight out of the asset manifest rather
/// than through the index or off disk.
///
/// Deliberately the manifest: a spec that is vendored but not declared as an
/// asset is absent from the app, and a suite sweeping the catalogue should
/// see what the build carries, not what the checkout does.
Future<Map<String, String>> bundledSpecs() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final paths =
      manifest
          .listAssets()
          .where(
            (asset) =>
                asset.startsWith('vendor/protocol-specs/device-specs/') &&
                asset.endsWith('.yaml'),
          )
          .toList()
        ..sort();
  return {for (final path in paths) path: await rootBundle.loadString(path)};
}
