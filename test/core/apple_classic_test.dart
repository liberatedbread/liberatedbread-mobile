// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/apple_classic.dart';

String _spec(String name) => File(
  'vendor/protocol-specs/device-specs/devices/$name.yaml',
).readAsStringSync();

void main() {
  // Against the catalogue's own files: the reader is a text scan, so what
  // pins it is the specs it has to read, not a fixture written to suit it.
  test('a Classic-only device with no way in reads as unreachable', () {
    expect(
      appleClassicVerdict(_spec('beddit-2-sleep-tracker')),
      AppleClassicVerdict.unreachable,
    );
  });

  test('a dead end beside a BLE path, or scoped to some variants, is not a '
      'verdict on the device', () {
    // quin-pillcalendar and obdlink-mx-plus also list a Low Energy link;
    // brother-ptouch-cube scopes its entry to the Classic models (the
    // PT-N25BT is BLE), and those are driven as certified accessories.
    for (final name in [
      'quin-pillcalendar',
      'obdlink-mx-plus',
      'brother-ptouch-cube',
    ]) {
      expect(appleClassicVerdict(_spec(name)), isNull, reason: name);
    }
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

  test('a spec CoreBluetooth may drive, one whose dead end is scoped to some '
      'variants, or one that says nothing, has no verdict', () {
    // anker-soundcore: Classic is out, but a BLE path is "unknown", not
    // ruled out. obd2-bluetooth-adapter: only its Classic variants are out.
    for (final name in [
      'anker-soundcore',
      'obd2-bluetooth-adapter',
      'govee-h5075',
    ]) {
      final file = File(
        'vendor/protocol-specs/device-specs/devices/$name.yaml',
      );
      if (!file.existsSync()) continue;
      expect(
        appleClassicVerdict(file.readAsStringSync()),
        isNull,
        reason: name,
      );
    }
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
