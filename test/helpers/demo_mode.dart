// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/demo/demo_network.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Let the running test start demo mode, and undo it when the test is over.
///
/// The app starts it once and for good, before anything has read a preference.
/// A test shares its process with others, which have, and which want the
/// network and the folders back.
void demoModeForThisTest() {
  final folders = PathProviderPlatform.instance;
  SharedPreferences.resetStatic();
  addTearDown(() {
    DemoNetwork.uninstall();
    SharedPreferences.resetStatic();
    PathProviderPlatform.instance = folders;
  });
}
