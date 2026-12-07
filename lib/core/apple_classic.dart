// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

/// What a spec says about reaching its device over Bluetooth Classic from an
/// Apple phone or tablet.
enum AppleClassicVerdict {
  /// Classic only, and not an Apple-certified accessory: no app can open it.
  unreachable,

  /// Classic only, reached through the maker's MFi accessory protocol:
  /// possible for an app that is allowed that protocol, which is in practice
  /// the maker's own.
  vendorMfi,
}

final _stackLine = RegExp(r'''^(\s*)-\s+stack:\s*["']?([a-z_]+)["']?\s*$''');
final _field = RegExp(r'''^\s*([a-z_]+):\s*["']?([a-z_]+)["']?\s*$''');

/// Read the `device.host_compatibility` entry for `stack: corebluetooth`
/// that says the device needs RFCOMM, or null when the spec makes no such
/// statement (or scopes it to some variants only).
///
/// Read from the YAML text because the parsed spec does not carry this block
/// to Dart; the shape read is exactly the one the catalogue writes — a list
/// entry opening with `- stack:`, scalar fields beneath it — and anything
/// else reads as "no statement", never as a verdict.
AppleClassicVerdict? appleClassicVerdict(String specYaml) {
  final lines = specYaml.split('\n');
  AppleClassicVerdict? verdict;
  for (var i = 0; i < lines.length; i++) {
    final open = _stackLine.firstMatch(lines[i]);
    if (open == null || open.group(2) != 'corebluetooth') continue;
    final indent = open.group(1)!.length;
    final fields = <String, String>{};
    var scoped = false;
    for (var j = i + 1; j < lines.length; j++) {
      final line = lines[j];
      if (line.trim().isEmpty) continue;
      final depth = line.length - line.trimLeft().length;
      // The next list entry, or anything back out at the list's own depth.
      if (depth <= indent) break;
      if (line.trimLeft().startsWith('variants:')) scoped = true;
      final field = _field.firstMatch(line);
      if (field != null) {
        fields.putIfAbsent(field.group(1)!, () => field.group(2)!);
      }
    }
    // A Low Energy path that is not ruled out outranks any Classic dead
    // end: the device may well work, and saying it cannot would be wrong.
    if (fields['link'] == 'ble' && fields['status'] != 'incompatible') {
      return null;
    }
    if (fields['status'] != 'incompatible' ||
        fields['missing_api'] != 'rfcomm') {
      continue;
    }
    // A claim about some variants is not a claim about the device in hand,
    // which may be one of the others.
    if (scoped) continue;
    switch (fields['workaround']) {
      case 'vendor_mfi':
        verdict ??= AppleClassicVerdict.vendorMfi;
      case 'none_known':
        verdict ??= AppleClassicVerdict.unreachable;
    }
  }
  return verdict;
}

/// The sentence shown for [verdict] on an iPhone.
String appleClassicMessage(AppleClassicVerdict verdict) => switch (verdict) {
  AppleClassicVerdict.unreachable =>
    'This device uses Bluetooth Classic, which iPhones only open to '
        'Apple-certified accessories. It can\'t be controlled from an iPhone.',
  AppleClassicVerdict.vendorMfi =>
    'This device uses Bluetooth Classic, which iPhones only open to '
        'Apple-certified accessories through their maker\'s own protocol. '
        'This app can\'t control it from an iPhone.',
};
