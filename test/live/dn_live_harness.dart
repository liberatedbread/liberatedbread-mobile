// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What the live DN (smartdawn) panel probes share: the DDP UUIDs, the
// guard, the sequence counter and a solid test frame.
//
// Deliberately NOT here: the scan and the connect. The probes differ in
// them on purpose -- `scan()` against `scan(timeout: null)`, 45 s against
// 120 s, whether LB_LIVE_BLE_DIRECT skips the scan at all -- because BlueZ's
// discovery cache behaves differently for each, and none of it can be
// checked without a panel on the bench. Each probe keeps its own.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// The panel's DDP service, and the characteristics it is written and
/// answers on.
const ddpService = '00000074-1972-1925-3022-077119514e44';
const ddpWrite = '01020074-1972-1925-3022-077119514e44';
const ddpNotify = '01010074-1972-1925-3022-077119514e44';

/// The panel's address from LB_LIVE_BLE_ID, when LB_LIVE_BLE=1 asked for a
/// hardware run. Otherwise marks the test skipped and returns null, for the
/// caller to return on. The only guard on a bare `flutter test`;
/// ./scripts/test.sh and CI also exclude the `live_ble` tag.
String? liveBleDeviceId() {
  final deviceId = Platform.environment['LB_LIVE_BLE_ID'];
  if (Platform.environment['LB_LIVE_BLE'] != '1' || deviceId == null) {
    markTestSkipped('live hardware run not requested');
    return null;
  }
  return deviceId;
}

/// The DDP sequence number: counts up from 1 and wraps back to 1 after
/// 0xFFFF, never passing through 0.
class DdpSequence {
  int _seq = 0;

  int next() => _seq = (_seq % 0xFFFF) + 1;
}

/// A [width] x [height] RGB888 frame of one colour. Typed `List<int>`, as
/// each probe's own copy was, so a list of frames infers as it did.
List<int> solidFrame(int width, int height, int r, int g, int b) {
  final f = Uint8List(width * height * 3);
  for (var i = 0; i < f.length; i += 3) {
    f[i] = r;
    f[i + 1] = g;
    f[i + 2] = b;
  }
  return f;
}
