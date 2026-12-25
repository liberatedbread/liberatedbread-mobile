// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert' show ascii;

import '../core/entity_live_value.dart';
import '../core/hex.dart';
import '../core/log.dart';
import 'reading_history_store.dart';
import 'spec_codec.dart';

/// The entity whose every value is a measurement somebody took and may want
/// back, or null for a device that has none.
///
/// Only a distance meter's distance. Its value arrives because a button was
/// pressed; a scooter's or a treadmill's `distance` is a counter that streams,
/// and a list of those would bury the point of keeping one.
EntityDto? recordedEntity(DeviceSpecDto spec) {
  final kind = spec.categoryHierarchy;
  if (kind.length < 2 || kind[0] != 'measurement' || kind[1] != 'distance') {
    return null;
  }
  return spec.entities
      .where(
        (e) =>
            e.deviceClass == 'distance' &&
            e.stateCharacteristic != null &&
            e.canNotify &&
            e.hasFormat,
      )
      .firstOrNull;
}

/// Turns what a measuring tool sends into kept readings, and says in the log
/// what each frame was.
///
/// Fed from the connection's own subscription rather than from the card that
/// shows the value: a card exists only while it is near the screen, and only
/// from some time after the device started talking.
class ReadingRecorder {
  final String deviceId;
  final String deviceName;
  final String specYaml;
  final EntityDto entity;
  final SpecCodec codec;
  final void Function(SavedReading reading) onReading;

  ReadingRecorder({
    required this.deviceId,
    required this.deviceName,
    required this.specYaml,
    required this.entity,
    required this.codec,
    required this.onReading,
  });

  /// One frame at a time: each decode is its own trip to Rust, and two in
  /// flight can come back in the wrong order.
  Future<void> _queue = Future.value();

  /// Take one notification. Never throws.
  Future<void> add(String serviceUuid, String charUuid, List<int> bytes) {
    if (normalizeUuid(charUuid) != normalizeUuid(entity.stateCharacteristic!)) {
      return Future.value();
    }
    final at = DateTime.now();
    return _queue = _queue.then((_) => _take(serviceUuid, charUuid, bytes, at));
  }

  Future<void> _take(
    String serviceUuid,
    String charUuid,
    List<int> bytes,
    DateTime at,
  ) async {
    try {
      final value = EntityLiveValue(
        entity: entity,
        status: EntityValueStatus.live,
        decoded: await codec.decodeValue(
          specYaml: specYaml,
          serviceUuid: serviceUuid,
          charUuid: charUuid,
          bytes: bytes,
        ),
      );
      final text = value.display;
      if (text == null) {
        // Not an error: this is how a meter says it is switching off, and
        // probably how it says a measurement failed.
        Log.ble.info(
          '$deviceName sent something other than a reading: '
          '${describeFrame(bytes)}',
        );
        return;
      }
      final unit = value.unit;
      Log.ble.info(
        '$deviceName: ${entity.name} $text${unit == null ? '' : ' $unit'} '
        '(from ${describeFrame(bytes)})',
      );
      onReading(SavedReading(text: text, unit: unit, at: at));
    } catch (e) {
      Log.ble.warning(
        'could not read what $deviceName sent: ${describeFrame(bytes)}',
        error: e,
      );
    }
  }
}

/// [bytes] for a log line: as text when that is what they are (trailing zero
/// padding aside), in hex otherwise.
String describeFrame(List<int> bytes) {
  var end = bytes.length;
  while (end > 0 && bytes[end - 1] == 0) {
    end--;
  }
  final text = bytes.sublist(0, end);
  if (text.isNotEmpty && text.every((b) => b >= 0x20 && b < 0x7f)) {
    return '"${ascii.decode(text)}"';
  }
  return bytes.isEmpty ? 'nothing' : bytesToHex(bytes);
}
