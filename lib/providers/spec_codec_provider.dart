// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
