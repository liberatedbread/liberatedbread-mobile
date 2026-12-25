// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Demo mode's own world: nothing it does reaches the network, or the ordinary
// app's settings, secrets and files. On a developer's phone, or a machine that
// has run both, they are the same app to the operating system.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/adopt_provider.dart';
import '../providers/classic_link_provider.dart';
import '../providers/classic_printer_provider.dart';
import '../providers/settings_store_provider.dart';
import '../services/classic_link_service.dart';
import '../services/classic_spp_service.dart';
import '../services/in_memory_settings_store.dart';
import '../services/wifi_network_scanner.dart';
import 'demo_devices.dart';
import 'demo_network.dart';

/// Move the app into demo mode's world, and return what the provider scope
/// needs to stay in it.
///
/// Before anything reads a preference or opens a connection: a preference
/// already read came from the ordinary app's, and is written back there.
List<Override> startDemo() {
  SharedPreferences.setPrefix('demo.');
  PathProviderPlatform.instance = DemoFolders(PathProviderPlatform.instance);
  DemoNetwork(demoDevices()).install();
  return [
    settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
    // The two ways to a radio that are neither Dart's nor simulated.
    wifiNetworkScannerProvider.overrideWithValue(
      WifiNetworkScanner(isSupported: false),
    ),
    classicSppServiceProvider.overrideWithValue(
      const ClassicSppService.unavailable(notInDemoMode),
    ),
    classicLinkServiceProvider.overrideWithValue(
      const ClassicLinkService.unavailable(notInDemoMode),
    ),
  ];
}

/// The folders an app keeps things in, moved to one of demo mode's own.
///
/// Temporary files and downloads stay where they are: the first are nobody's,
/// and the second are where a person expects to find what they asked for.
class DemoFolders extends PathProviderPlatform {
  final PathProviderPlatform _ordinary;

  DemoFolders(this._ordinary);

  Future<String?> _folder(String name) async {
    final support = await _ordinary.getApplicationSupportPath();
    if (support == null) return null;
    final folder = Directory(
      [support, 'demo', name].join(Platform.pathSeparator),
    );
    return (await folder.create(recursive: true)).path;
  }

  @override
  Future<String?> getApplicationDocumentsPath() => _folder('documents');

  @override
  Future<String?> getApplicationSupportPath() => _folder('support');

  @override
  Future<String?> getApplicationCachePath() => _folder('cache');

  @override
  Future<String?> getTemporaryPath() => _ordinary.getTemporaryPath();

  @override
  Future<String?> getDownloadsPath() => _ordinary.getDownloadsPath();
}
