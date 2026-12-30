// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import '../core/hex.dart';
import '../core/log.dart';
import '../models/ble_discovered_service.dart';
import 'ble_service.dart';
import 'ble_write_plan_runner.dart';
import 'spec_codec.dart';

/// Go on sending what [timers] says keeps this device from hanging up, until
/// the caller cancels what this returns, which it must when the link goes.
///
/// A timer for a characteristic the device does not have is left out: a spec
/// that covers two generations of a product lists one for each.
///
/// One that comes due while a picture or a print job is going out is missed.
/// The job is traffic enough to hold the link, and a frame dropped into the
/// middle of it can spoil it.
List<Timer> startKeepAlives({
  required BleService ble,
  required String deviceId,
  required List<BleKeepAliveDto> timers,
  required List<BleDiscoveredService> services,
}) {
  bool has(BleKeepAliveDto timer) => services.any(
    (s) =>
        normalizeUuid(s.uuid) == normalizeUuid(timer.serviceUuid) &&
        s.characteristics.any(
          (c) =>
              normalizeUuid(c.uuid) == normalizeUuid(timer.characteristicUuid),
        ),
  );
  return [
    for (final timer in timers)
      if (timer.writes.isNotEmpty && has(timer)) _start(ble, deviceId, timer),
  ];
}

Timer _start(BleService ble, String deviceId, BleKeepAliveDto keepAlive) {
  Log.ble.debug(
    'keeping $deviceId connected: a write to ${keepAlive.characteristicUuid} '
    'every ${keepAlive.everyMs} ms',
  );
  var next = 0;
  // A stalled write is not joined by another: they would only queue.
  var sending = false;
  // A link that has gone is the connection watcher's to report, so a failure
  // is logged once rather than at every turn.
  var failed = false;
  return Timer.periodic(Duration(milliseconds: keepAlive.everyMs), (_) async {
    if (sending || writePlanRunning(deviceId)) return;
    sending = true;
    try {
      await ble.writeCharacteristic(
        deviceId,
        keepAlive.serviceUuid,
        keepAlive.characteristicUuid,
        keepAlive.writes[next],
      );
      next = (next + 1) % keepAlive.writes.length;
      failed = false;
    } catch (e) {
      if (!failed) {
        Log.ble.debug('could not keep $deviceId connected', error: e);
      }
      failed = true;
    } finally {
      sending = false;
    }
  });
}
