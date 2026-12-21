// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import '../core/constants.dart';
import '../models/ble_discovered_service.dart';
import '../models/iot_device.dart';
import 'ble_service.dart';

/// The BLE service on a platform this build has no Bluetooth stack for.
///
/// Windows is the one such target. flutter_blue_plus 1.36.8 — the last BSD
/// release, and the ceiling pubspec.yaml explains — federates Android, Apple
/// and Linux backends and nothing for Windows, so RealBleService there would
/// answer every call with a MissingPluginException: a scan screen reading
/// "Scan failed" over a plugin's internals, for something no retry fixes.
///
/// So this says it instead, the way [UnsupportedSerialPortService] does for
/// cables. A scan ends in a [BleNoRadioException], which the scan screen
/// already draws as "Bluetooth unavailable" with no promise to start again,
/// and [adapterReady] stays false. Everything that needs a link refuses with
/// the same reason. The Wi-Fi/LAN transport, USB serial and demo mode do not
/// come through here and are whole.
class UnsupportedBleService implements BleService {
  final String reason;

  const UnsupportedBleService(this.reason);

  /// Windows desktop.
  static const String windowsReason =
      'Bluetooth devices are not supported in the Windows build yet. '
      'Devices on your Wi-Fi network and USB radio cables work here.';

  BleNoRadioException get _refusal => BleNoRadioException(reason);

  /// True: there is nothing to ask for, and a false here would be reported
  /// as a denied permission — a switch the user would then go looking for.
  @override
  Future<bool> requestPermissions() async => true;

  @override
  Stream<IoTDevice> scan({
    Duration? timeout = const Duration(
      seconds: AppConstants.defaultScanDuration,
    ),
    ScanIntensity intensity = ScanIntensity.active,
  }) => Stream.error(_refusal);

  @override
  Future<void> stopScan() async {}

  @override
  Stream<bool> adapterReady() => Stream.value(false);

  @override
  Future<void> connect(String deviceId) => Future.error(_refusal);

  /// Harmless, like disconnecting a device that was never connected:
  /// teardown paths call this unconditionally.
  @override
  Future<void> disconnect(String deviceId) async {}

  @override
  Stream<BleConnectionState> connectionState(String deviceId) =>
      Stream.value(BleConnectionState.disconnected);

  @override
  Future<List<BleDiscoveredService>> discoverServices(String deviceId) =>
      Future.error(_refusal);

  @override
  Future<List<int>> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => Future.error(_refusal);

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) => Future.error(_refusal);

  @override
  Stream<List<int>> subscribeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => Stream.error(_refusal);

  @override
  List<List<int>> recentNotifications(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => const [];

  @override
  Future<int> mtu(String deviceId) => Future.error(_refusal);

  @override
  Future<int> readRssi(String deviceId) => Future.error(_refusal);
}
