// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/mock_ble_service.dart';

class _Connections extends MockBleService {
  final states = <String, StreamController<BleConnectionState>>{};

  StreamController<BleConnectionState> controller(String id) => states
      .putIfAbsent(id, () => StreamController<BleConnectionState>.broadcast());

  @override
  Stream<BleConnectionState> connectionState(String deviceId) =>
      controller(deviceId).stream;
}

void main() {
  test(
    'device buffers share a lifetime and are dropped on disconnect',
    () async {
      final ble = _Connections();
      final container = ProviderContainer(
        overrides: [bleServiceProvider.overrideWithValue(ble)],
      );
      final a = bleSpecCodecProvider('a');
      final b = bleSpecCodecProvider('b');
      final first = container.listen(a, (_, _) {});
      final second = container.listen(a, (_, _) {});
      final other = container.listen(b, (_, _) {});
      addTearDown(() async {
        first.close();
        second.close();
        other.close();
        container.dispose();
        for (final state in ble.states.values) {
          await state.close();
        }
        await ble.dispose();
      });
      final initial = first.read();
      expect(second.read(), same(initial));
      expect(other.read(), isNot(same(initial)));
      ble.controller('a').add(BleConnectionState.disconnected);
      await container.pump();
      expect(first.read(), same(initial));
      ble.controller('a').add(BleConnectionState.connected);
      await container.pump();
      ble.controller('a').add(BleConnectionState.disconnected);
      await container.pump();
      expect(first.read(), isNot(same(initial)));
      expect(first.read(), same(second.read()));
    },
  );
}
