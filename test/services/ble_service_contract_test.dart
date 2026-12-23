// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The real Bluetooth service and the simulated one, held to one contract.
// The real one runs over the emulated adapter; the simulated one as it does
// where the Rust core is missing, and as demo mode runs it, with the core.
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/mock_ble_service.dart';
import 'package:liberated_bread_mobile/services/real_ble_service.dart';

import '../fakes/emulated_ble.dart';
import '../helpers/ble_service_contract.dart';
import '../helpers/host_rust_lib.dart';

class _RealRig implements BleRig {
  static EmulatedBleAdapter? _adapter;

  final EmulatedPeripheral _bulb;
  @override
  final RealBleService service;

  _RealRig._(this._bulb, this.service);

  static Future<_RealRig> start() async {
    // On a Mac the service waits this long for a packet size nobody reports.
    RealBleService.appleMtuSettle = const Duration(milliseconds: 50);
    final adapter = _adapter ??= EmulatedBleAdapter.install();
    await adapter.reset();
    adapter.add(
      EmulatedPeripheral(id: contractAbsent, name: 'Gone')
        ..advertising = false
        ..connectError = EmulatedGattError.refused,
    );
    final bulb = adapter.add(EmulatedPeripheral.bulb(id: contractBulb));
    return _RealRig._(bulb, RealBleService());
  }

  @override
  void notifyStatus() =>
      _bulb.pushNotification(EmulatedUuids.controlState, [1, 80, 255, 180, 50]);

  @override
  Future<void> tearDown() async {
    await service.stopScan();
    await service.disconnect(contractBulb);
  }
}

class _MockRig implements BleRig {
  @override
  final MockBleService service = MockBleService(pace: 0.01);

  /// It sends its status by itself, every so often.
  @override
  void notifyStatus() {}

  @override
  Future<void> tearDown() => service.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  bleServiceContract('the real service', _RealRig.start);

  bleServiceContract(
    'the simulated service without the Rust core',
    () async => _MockRig(),
    skip: () => MockBleService.rustAvailable ? 'The Rust core is loaded' : null,
  );

  // Last: once loaded, the core stays for the rest of the file.
  group('with the Rust core', () {
    var ready = false;
    setUpAll(() async => ready = await initHostRustLib());

    bleServiceContract(
      'the simulated service',
      () async => _MockRig(),
      skip: () => ready ? null : 'Rust lib not loaded',
    );
  });
}
