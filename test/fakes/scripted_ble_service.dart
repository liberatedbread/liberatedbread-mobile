// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:liberated_bread_mobile/services/ble_service.dart';

import 'fake_ble_service.dart';

/// A [FakeBleService] that answers: each write is recorded and handed to
/// [onWrite], which may [notify] on any characteristic.
class ScriptedBleService extends FakeBleService {
  ScriptedBleService({super.servicesToReturn, super.readValues});

  final _notifications = <String, StreamController<List<int>>>{};
  final _state = StreamController<BleConnectionState>.broadcast(sync: true);

  void Function(String charUuid, List<int> value)? onWrite;

  StreamController<List<int>> _of(String charUuid) => _notifications
      .putIfAbsent(charUuid.toLowerCase(), StreamController.broadcast);

  void notify(String charUuid, List<int> value) => _of(charUuid).add(value);

  void drop() => _state.add(BleConnectionState.disconnected);

  @override
  Stream<BleConnectionState> connectionState(String deviceId) => _state.stream;

  @override
  Stream<List<int>> subscribeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) {
    subscriptions.add(charUuid);
    return _of(charUuid).stream;
  }

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    await super.writeCharacteristic(deviceId, serviceUuid, charUuid, value);
    onWrite?.call(charUuid, value);
  }
}
