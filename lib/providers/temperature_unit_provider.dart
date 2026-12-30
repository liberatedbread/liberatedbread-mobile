// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/temperature_display.dart';
import 'saved_device_provider.dart' show sharedPreferencesProvider;

/// The unit temperatures are shown in, everywhere in the app. As the device
/// reports them until the user says otherwise, and where preferences are not
/// wired in this scope.
final temperatureUnitProvider =
    NotifierProvider<TemperatureUnitNotifier, TemperatureUnit>(
      TemperatureUnitNotifier.new,
    );

class TemperatureUnitNotifier extends Notifier<TemperatureUnit> {
  static const key = 'temperature_unit';

  SharedPreferences? _prefs;

  @override
  TemperatureUnit build() {
    try {
      _prefs = ref.watch(sharedPreferencesProvider);
    } on Object {
      _prefs = null;
    }
    return TemperatureUnit.values.asNameMap()[_prefs?.getString(key)] ??
        TemperatureUnit.asReported;
  }

  void choose(TemperatureUnit unit) {
    state = unit;
    unawaited(_prefs?.setString(key, unit.name));
  }
}
