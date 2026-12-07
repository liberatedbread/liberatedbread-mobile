// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Peripherals the phone is already connected to, which a scan cannot see.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/hex.dart';
import '../models/iot_device.dart';
import '../services/ble_service.dart';
import '../services/spec_codec.dart';
import 'ble_provider.dart';
import 'device_spec_match_provider.dart';

/// Services nearly every peripheral exposes: Generic Access, Generic
/// Attribute, Device Information, Battery. Asking the system for devices
/// with one of these returns every pair of headphones and every watch
/// connected to the phone, none of which a spec that merely lists them
/// alongside its own service is about.
const Set<String> _ubiquitousServices = {'1800', '1801', '180a', '180f'};

/// The service UUIDs to ask the system about: every GATT service a
/// catalogue spec declares, once each, minus the ones everything has.
///
/// Sorted so the same catalogue always asks the same question, which keeps
/// the list stable in a log and in a test.
List<String> systemDeviceServiceFilter(Iterable<CatalogueSpec> specs) {
  final byNormalized = <String, String>{};
  for (final spec in specs) {
    for (final uuid in spec.gattServiceUuids) {
      final normalized = normalizeUuid(uuid.trim());
      if (normalized.isEmpty || _ubiquitousServices.contains(normalized)) {
        continue;
      }
      byNormalized.putIfAbsent(normalized, () => uuid.trim());
    }
  }
  final keys = byNormalized.keys.toList()..sort();
  return [for (final key in keys) byNormalized[key]!];
}

/// Catalogue devices already connected to this phone by another app.
///
/// A peripheral held by its vendor's app (or Health) usually stops
/// advertising, so it never appears in a scan — the treadmill someone is
/// standing on is missing from Nearby. Apple platforms will name connected
/// peripherals that expose given services; this asks about the
/// catalogue's.
///
/// Each result is a scan-shaped [IoTDevice] with `rssi == rssiUnavailable`
/// (see [isSystemConnectedSighting]). Empty wherever the stack cannot
/// answer — Android, Linux, mock mode — and on any failure. Read it once a
/// scan is under way (Bluetooth authorized and on); `ref.invalidate` it to
/// ask again on a rescan.
final bleSystemDevicesProvider = FutureProvider.autoDispose<List<IoTDevice>>((
  ref,
) async {
  final ble = ref.watch(bleServiceProvider);
  if (ble is! BleSystemDevices) return const [];
  final catalogue = await ref.watch(specCatalogueProvider.future);
  final filter = systemDeviceServiceFilter(catalogue.specs);
  if (filter.isEmpty) return const [];
  final found = await ble.systemDevices(filter);
  if (found.isEmpty) return found;
  // The system says THAT a device exposes one of the services, not which.
  // Which one is the only thing known about a device that never advertised
  // — a paired Nuki lock shows iOS nothing but an iBeacon, which
  // CoreBluetooth withholds — so it is worth a few more questions.
  final services = await attributeSystemDeviceServices(
    ble.systemDevices,
    filter,
    found,
  );
  return [
    for (final device in found)
      IoTDevice(
        id: device.id,
        name: device.name,
        rssi: device.rssi,
        isConnectable: device.isConnectable,
        discoveredAt: device.discoveredAt,
        lastSeen: device.lastSeen,
        serviceUuids: services[device.id] ?? device.serviceUuids,
      ),
  ];
});

/// Which of [filter]'s services each system-connected device exposes.
///
/// The platform call answers "devices with ANY of these", so the filter is
/// halved until each half is one service or matches nothing: about
/// `2 * log2(filter.length)` questions per service a device has, instead of
/// one per service in the catalogue. [found] is the answer for the whole
/// filter, which the caller already has. [maxAsks] bounds the rest — a stack
/// that answers every question with everything would otherwise be asked
/// about each service in turn — and a device left unattributed is simply
/// listed without a service.
///
/// Keys are device ids; values keep [filter]'s spelling and order.
Future<Map<String, List<String>>> attributeSystemDeviceServices(
  Future<List<IoTDevice>> Function(List<String> serviceUuids) ask,
  List<String> filter,
  List<IoTDevice> found, {
  int maxAsks = 64,
}) async {
  final byDevice = <String, List<String>>{};
  var asks = 0;
  Future<void> narrow(List<String> part, [List<IoTDevice>? known]) async {
    if (part.isEmpty) return;
    final List<IoTDevice> devices;
    if (known != null) {
      devices = known;
    } else {
      if (asks >= maxAsks) return;
      asks++;
      devices = await ask(part);
    }
    if (devices.isEmpty) return;
    if (part.length == 1) {
      for (final device in devices) {
        byDevice.putIfAbsent(device.id, () => []).add(part.single);
      }
      return;
    }
    final middle = part.length ~/ 2;
    await narrow(part.sublist(0, middle));
    await narrow(part.sublist(middle));
  }

  await narrow(filter, found);
  return byDevice;
}

/// The catalogue device a system-connected [device] is, when the service it
/// was found by belongs to exactly one — the fallback for a row the scan
/// matcher cannot place, since there was no advertisement to match.
///
/// Null when no spec declares the service, or when specs of more than one
/// name do: a shared vendor service names a family, not a product.
String? systemDeviceSpecName(IoTDevice device, Iterable<CatalogueSpec> specs) {
  final services = {
    for (final uuid in device.serviceUuids) normalizeUuid(uuid.trim()),
  };
  if (services.isEmpty) return null;
  final names = <String>{};
  for (final spec in specs) {
    final declares = spec.gattServiceUuids.any(
      (uuid) => services.contains(normalizeUuid(uuid.trim())),
    );
    if (declares) names.add(spec.identity.deviceName);
    if (names.length > 1) return null;
  }
  return names.isEmpty ? null : names.single;
}

/// Whether [device] came from [bleSystemDevicesProvider] rather than an
/// advertisement: it is present, and its signal strength is unknown.
bool isSystemConnectedSighting(IoTDevice device) =>
    device.rssi == rssiUnavailable;

/// [scanned] with the system-connected devices a scan did not hear added
/// at the end. A device the scan DID hear keeps its scanned row — that one
/// has a real RSSI and a real advertisement to match on.
List<IoTDevice> mergeSystemDevices(
  List<IoTDevice> scanned,
  List<IoTDevice> systemConnected,
) {
  if (systemConnected.isEmpty) return scanned;
  final heard = {for (final d in scanned) d.id};
  return [
    ...scanned,
    for (final d in systemConnected)
      if (heard.add(d.id)) d,
  ];
}
