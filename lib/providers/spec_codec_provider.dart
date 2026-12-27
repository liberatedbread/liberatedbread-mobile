// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/hex.dart';
import '../services/ble_service.dart';
import '../services/real_spec_codec.dart';
import '../services/spec_codec.dart';
import 'ble_provider.dart';

/// Provides the device-spec codec (Rust FFI in production). Override in tests
/// with a fake, mirroring [bleServiceProvider].
/// One codec per container, not a shared const: the real one holds the
/// parses it is asked about repeatedly (see [RealSpecCodec]), and that state
/// belongs to the container that owns the catalogue.
final specCodecProvider = Provider<SpecCodec>((ref) => RealSpecCodec());

/// Notification buffers are shared by a device's tiles, but never by two
/// devices using the same YAML. Dropping the connection drops its buffers.
final bleSpecCodecProvider = Provider.autoDispose.family<SpecCodec, String>((
  ref,
  deviceId,
) {
  final base = ref.watch(specCodecProvider);
  if (base is! RealSpecCodec) return base;
  final codec = RealSpecCodec(streamDecoding: true);
  var wasConnected = false;
  final subscription = ref
      .read(bleServiceProvider)
      .connectionState(deviceId)
      .listen((state) {
        if (state == BleConnectionState.connected) wasConnected = true;
        if (state == BleConnectionState.disconnected && wasConnected) {
          ref.invalidateSelf();
        }
      });
  ref.onDispose(subscription.cancel);
  return codec;
});

/// The standard Bluetooth services among a device's own, by [normalizeUuid]
/// form: what the app can show and drive with no spec at all.
///
/// Keyed by [standardServicesKey], since a list is only equal to itself.
final standardServicesProvider = FutureProvider.autoDispose
    .family<Map<String, ServiceDto>, String>((ref, key) async {
      if (key.isEmpty) return const {};
      final found = await ref
          .watch(specCodecProvider)
          .identifyStandardProfiles(key.split(','));
      return {
        for (final service in found) normalizeUuid(service.uuid): service,
      };
    });

/// The [standardServicesProvider] key for a set of discovered services.
String standardServicesKey(Iterable<String> serviceUuids) => ({
  for (final uuid in serviceUuids) normalizeUuid(uuid),
}.toList()..sort()).join(',');
