// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart' show protected;

import '../core/constants.dart';
import '../models/ble_discovered_service.dart';
import '../models/iot_device.dart';
import 'ble_service.dart';

/// A [BleService] that hands everything to [inner], for a layer that changes
/// what a few characteristics mean and nothing else.
///
/// The optional interfaces are all here, each answered by [inner] when it has
/// one, so putting a layer in front of a service hides none of what it can do.
abstract class BleServiceLayer
    implements
        BleService,
        BleAuthorizationWatcher,
        BleConnectCanceller,
        BlePacketWriter,
        BleTimedReader,
        BleDescriptorReader,
        BleSystemDevices {
  final BleService inner;

  BleServiceLayer(this.inner);

  @override
  Future<bool> requestPermissions() => inner.requestPermissions();

  @override
  Stream<IoTDevice> scan({
    Duration? timeout = const Duration(
      seconds: AppConstants.defaultScanDuration,
    ),
    ScanIntensity intensity = ScanIntensity.active,
  }) => inner.scan(timeout: timeout, intensity: intensity);

  @override
  Future<void> stopScan() => inner.stopScan();

  @override
  Stream<bool> adapterReady() => inner.adapterReady();

  @override
  Future<void> connect(String deviceId) => inner.connect(deviceId);

  @override
  Future<void> disconnect(String deviceId) => inner.disconnect(deviceId);

  @override
  Stream<BleConnectionState> connectionState(String deviceId) =>
      inner.connectionState(deviceId);

  @override
  Future<List<BleDiscoveredService>> discoverServices(String deviceId) =>
      inner.discoverServices(deviceId);

  @override
  Future<List<int>> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => inner.readCharacteristic(deviceId, serviceUuid, charUuid);

  @override
  Future<List<int>> readCharacteristicWithin(
    String deviceId,
    String serviceUuid,
    String charUuid,
    Duration timeout,
  ) => inner.readCharacteristicWithin(deviceId, serviceUuid, charUuid, timeout);

  @override
  Future<List<int>?> readDescriptor(
    String deviceId,
    String serviceUuid,
    String charUuid,
    String descriptorUuid,
  ) async {
    final reader = inner;
    return reader is BleDescriptorReader
        ? reader.readDescriptor(deviceId, serviceUuid, charUuid, descriptorUuid)
        : null;
  }

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) => inner.writeCharacteristic(deviceId, serviceUuid, charUuid, value);

  /// Whether this layer answers a write of [packets] to the characteristic
  /// itself, rather than passing it to [inner].
  ///
  /// A layer that owns a characteristic says so here and
  /// [writeCharacteristicPackets] then sends each packet through the layer's
  /// own [writeCharacteristic], one at a time. Handing the batch to [inner]
  /// instead would put the bytes on the air without what the layer does to
  /// them. [packets] is here because one layer decides by what is being sent.
  @protected
  bool handlesWrite(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<List<int>> packets,
  ) => false;

  @override
  Future<void> writeCharacteristicPackets(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<List<int>> packets, {
    void Function()? onPacketWritten,
  }) async {
    if (handlesWrite(deviceId, serviceUuid, charUuid, packets)) {
      for (final packet in packets) {
        await writeCharacteristic(deviceId, serviceUuid, charUuid, packet);
        onPacketWritten?.call();
      }
      return;
    }
    final writer = inner;
    if (writer is BlePacketWriter) {
      return writer.writeCharacteristicPackets(
        deviceId,
        serviceUuid,
        charUuid,
        packets,
        onPacketWritten: onPacketWritten,
      );
    }
    for (final packet in packets) {
      await inner.writeCharacteristic(deviceId, serviceUuid, charUuid, packet);
      onPacketWritten?.call();
    }
  }

  @override
  Stream<List<int>> subscribeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => inner.subscribeCharacteristic(deviceId, serviceUuid, charUuid);

  @override
  List<List<int>> recentNotifications(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => inner.recentNotifications(deviceId, serviceUuid, charUuid);

  @override
  Future<List<IoTDevice>> systemDevices(List<String> serviceUuids) async {
    final lister = inner;
    return lister is BleSystemDevices
        ? lister.systemDevices(serviceUuids)
        : const [];
  }

  @override
  Future<int> mtu(String deviceId) => inner.mtu(deviceId);

  @override
  Future<int> readRssi(String deviceId) => inner.readRssi(deviceId);

  @override
  Stream<bool> adapterUnauthorized() {
    final watcher = inner;
    return watcher is BleAuthorizationWatcher
        ? watcher.adapterUnauthorized()
        : const Stream.empty();
  }

  @override
  Future<bool> isAuthorized() async {
    final watcher = inner;
    return watcher is BleAuthorizationWatcher ? watcher.isAuthorized() : true;
  }

  @override
  Future<void> cancelConnect(String deviceId) async {
    final canceller = inner;
    if (canceller is BleConnectCanceller) {
      await canceller.cancelConnect(deviceId);
    }
  }
}
