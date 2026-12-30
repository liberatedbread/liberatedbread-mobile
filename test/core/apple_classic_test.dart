// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/apple_classic.dart';

import '../helpers/vendored_spec.dart';

void main() {
  // The reader is a text scan of the block as the catalogue writes it, so
  // one sweep runs it over every vendored spec: none may make it throw, and
  // it has to find a verdict in at least one. That is what notices upstream
  // changing how it writes the block (every device would then read as "no
  // statement"), without naming which devices are dead ends today.
  test('the catalogue\'s own host_compatibility blocks are readable', () {
    final verdicts = [
      for (final file in Directory(vendoredDevicesDir).listSync())
        if (file is File && file.path.endsWith('.yaml'))
          appleClassicVerdict(file.readAsStringSync()),
    ];
    expect(verdicts, isNotEmpty);
    expect(
      verdicts.nonNulls,
      isNotEmpty,
      reason:
          'no vendored spec reads as a Classic dead end for CoreBluetooth; '
          'either upstream has none left or the scan has stopped matching',
    );
  });

  test('a dead end beside a BLE path that is not ruled out is not a verdict '
      'on the device', () {
    // The shape quin-pillcalendar and anker-soundcore write, entries as
    // they stand there: Classic is out, but a second corebluetooth entry
    // gives a Low Energy path as "unknown", which is not ruled out.
    const bleUnknown = '''
device:
  host_compatibility:
    - stack: "android"
      status: "compatible"
      verification: "reported"
    - stack: "corebluetooth"
      link: "br_edr"
      status: "incompatible"
      symptom: "no_transport"
      cause:
        missing_api: "rfcomm"
      workaround: "none_known"
      verification: "reported"
      basis: >
        Static analysis of the vendor Android app, whose whole control
        surface is SPP over RFCOMM, plus CoreBluetooth having no RFCOMM API.
      notes: >
        An iPhone or iPad cannot open the SPP socket this spec documents.
    - stack: "corebluetooth"
      link: "ble"
      status: "unknown"
      verification: "hypothesis"
      basis: >
        The vendor sells an app on the App Store, so an iPhone reaches some
        box somehow.

  variants:
    - model: "A170"
''';
    expect(appleClassicVerdict(bleUnknown), isNull);
    // obdlink-mx-plus's shape: an MFi-only Classic link, and a Low Energy
    // one that works in part.
    const bleDegraded = '''
device:
  host_compatibility:
    - stack: "corebluetooth"
      link: "br_edr"
      status: "incompatible"
      symptom: "no_transport"
      cause:
        missing_api: "rfcomm"
      workaround: "vendor_mfi"
      verification: "reported"
    - stack: "corebluetooth"
      link: "ble"
      status: "degraded"
      verification: "reported"
''';
    expect(appleClassicVerdict(bleDegraded), isNull);
  });

  test('an unscoped maker-protocol entry reads as vendor MFi', () {
    const mfi = '''
device:
  host_compatibility:
    - stack: "corebluetooth"
      link: "br_edr"
      status: "incompatible"
      cause:
        missing_api: "rfcomm"
      workaround: "vendor_mfi"
''';
    expect(appleClassicVerdict(mfi), AppleClassicVerdict.vendorMfi);
  });

  test('a spec that says nothing has no verdict', () {
    expect(appleClassicVerdict(''), isNull);
    expect(appleClassicVerdict('device:\n  name: x\n'), isNull);
  });

  test('only the corebluetooth entry counts, and a variant-scoped dead end '
      'is not the whole device\'s', () {
    const bluezOnly = '''
device:
  host_compatibility:
    - stack: "bluez"
      status: "incompatible"
      cause:
        missing_api: "rfcomm"
      workaround: "none_known"
    - stack: "corebluetooth"
      status: "compatible"
''';
    expect(appleClassicVerdict(bluezOnly), isNull);
    const scoped = '''
device:
  host_compatibility:
    - stack: "corebluetooth"
      status: "incompatible"
      cause:
        missing_api: "rfcomm"
      workaround: "none_known"
      variants: ["Old model"]
''';
    expect(appleClassicVerdict(scoped), isNull);
    const whole = '''
device:
  host_compatibility:
    - stack: corebluetooth
      link: br_edr
      status: incompatible
      cause:
        missing_api: rfcomm
      workaround: none_known
  category: "sensor"
''';
    expect(appleClassicVerdict(whole), AppleClassicVerdict.unreachable);
  });

  test('the message says what the user was told to expect', () {
    expect(
      appleClassicMessage(AppleClassicVerdict.unreachable),
      'This device uses Bluetooth Classic, which iPhones only open to '
      'Apple-certified accessories. It can\'t be controlled from an iPhone.',
    );
  });
}
