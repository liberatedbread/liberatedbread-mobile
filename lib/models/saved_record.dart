// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/widgets.dart' show StringCharacters;

/// The longest name a person can give a device, in characters.
const int maxDeviceLabelLength = 40;

/// What the three kinds of saved device (Bluetooth, Wi-Fi, radio) have in
/// common: a name of the device's own, and maybe one the user gave it.
abstract mixin class SavedRecord {
  /// The device's own name. An input to matching, on reconnect and in the
  /// spec catalogue, so what the user calls the device never goes here.
  String get name;

  /// What the user calls it, or null.
  String? get label;

  /// What to call it on screen.
  String get title => label ?? ownTitle;

  /// What it is called on screen without a [label].
  String get ownTitle => name.trim().isNotEmpty ? name : 'Unknown device';
}

/// [value] as a stored label: trimmed, no longer than [maxDeviceLabelLength],
/// and null when that leaves nothing.
String? deviceLabel(Object? value) {
  if (value is! String) return null;
  final label = value.trim().characters.take(maxDeviceLabelLength).toString();
  return label.isEmpty ? null : label;
}
