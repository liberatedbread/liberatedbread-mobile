// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/theme.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/safety_advisory_gate.dart';
import 'package:liberated_bread_mobile/screens/device_screen.dart';
import 'package:liberated_bread_mobile/services/ble_connect_within.dart';
import 'package:liberated_bread_mobile/screens/find_device_screen.dart';
import 'package:liberated_bread_mobile/screens/setup_instructions_screen.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_key_store.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_provision_service.dart';
import 'package:liberated_bread_mobile/services/ha_sensor_forwarder.dart';
import 'package:liberated_bread_mobile/providers/device_description_provider.dart';
import 'package:liberated_bread_mobile/services/number_registry.dart';

import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_ha_api_client.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';
import '../helpers/host_rust_lib.dart';

class _RecordingForwarder extends HaSensorForwarder {
  final Map<String, String> noted = {};

  _RecordingForwarder()
    : super(api: FakeHaApiClient(), readConfig: () async => null);

  @override
  void noteDeviceName(String deviceId, String name) {
    noted[deviceId] = name;
    super.noteDeviceName(deviceId, name);
  }
}

/// [FakeBleService] that records every connect ATTEMPT, not just the ones that
/// succeeded. `connectedIds` is written after the error is thrown, so with a
/// failing connect it stays empty however many times the screen tries — and a
/// retry test has nothing else to look at.
class _CountingBleService extends FakeBleService {
  _CountingBleService({super.connectError});

  final List<String> connectAttempts = [];

  @override
  Future<void> connect(String deviceId) {
    connectAttempts.add(deviceId);
    return super.connect(deviceId);
  }
}

/// Fail the screen's opening connect on [fake] and each automatic retry that
/// follows it (see [deviceConnectAutoRetries]), leaving the error card up.
///
/// Pumped by hand: the connecting screen ticks its clock every second, so a
/// pumpAndSettle while a gate is still shut would never settle.
Future<void> _failOpeningAttempts(
  WidgetTester tester,
  _GatedBleService fake,
) async {
  for (var i = 0; i <= deviceConnectAutoRetries; i++) {
    while (fake.gates.length <= i) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    fake.failAt.add(i);
    fake.gates[i].complete();
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// A [FakeBleService] whose connects are held open, one completer per call,
/// so a test can overlap two of the screen's connect attempts and choose
/// which resolves first — and which of them fails.
class _GatedBleService extends FakeBleService {
  _GatedBleService({super.servicesToReturn, super.connectionStateStream});

  /// One gate per connect() call, in call order. The test completes them.
  final List<Completer<void>> gates = [];

  /// Call indexes whose connect throws once its gate opens.
  final Set<int> failAt = {};

  @override
  Future<void> connect(String deviceId) async {
    final index = gates.length;
    final gate = Completer<void>();
    gates.add(gate);
    await gate.future;
    if (failAt.contains(index)) throw StateError('connect $index failed');
    return super.connect(deviceId);
  }
}

/// A [FakeBleService] that counts connection claims the way RealBleService
/// does: one per successful connect(), one released per disconnect(), and
/// every claim expired when the link drops ([dropLink]).
class _ClaimCountingBleService extends FakeBleService {
  _ClaimCountingBleService(this.states, {super.servicesToReturn})
    : super(connectionStateStream: states.stream);

  final StreamController<BleConnectionState> states;

  int claims = 0;

  /// The link went down under every owner: the platform says
  /// `disconnected`, and RealBleService's link-drop watcher expires the
  /// claims before anyone releases them.
  void dropLink() {
    claims = 0;
    states.add(BleConnectionState.disconnected);
  }

  @override
  Future<void> connect(String deviceId) async {
    await super.connect(deviceId);
    claims++;
  }

  @override
  Future<void> disconnect(String deviceId) async {
    await super.disconnect(deviceId);
    if (claims > 0) claims--;
  }
}

/// A [FakeBleService] whose [connect] stays pending until [cancelConnect]
/// cancels it, the way flutter_blue_plus's `disconnect(queue: false)`
/// cancels a platform connect: the pending call then throws, and no link is
/// ever made.
class _CancellableConnectBleService extends FakeBleService {
  Completer<void>? _pending;

  @override
  Future<void> connect(String deviceId) async {
    final pending = _pending = Completer<void>();
    await pending.future;
    return super.connect(deviceId);
  }

  @override
  Future<void> cancelConnect(String deviceId) async {
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(StateError('connection canceled'));
    }
    return super.cancelConnect(deviceId);
  }
}

/// A [FakeBleService] that keeps RealBleService's claim books: one claim per
/// resolved connect, disconnect() releases one and drops the link with the
/// last, and cancelConnect() releases nothing. Starts with [otherOwners]
/// claims already held — a group run or device client connected to the
/// same peripheral before the screen opened. Connects wait on [gate].
class _SharedLinkBleService extends FakeBleService {
  _SharedLinkBleService({required int otherOwners, required this.gate})
    : claims = otherOwners;

  final Completer<void> gate;
  int claims;
  bool linkUp = true;

  @override
  Future<void> connect(String deviceId) async {
    await gate.future;
    claims++;
    linkUp = true;
    return super.connect(deviceId);
  }

  @override
  Future<void> disconnect(String deviceId) async {
    if (claims > 1) {
      claims--;
    } else {
      claims = 0;
      linkUp = false;
    }
    return super.disconnect(deviceId);
  }
}

/// A [FakeBleService] whose first [timeouts] connects wait out a platform
/// attempt and then throw the [TimeoutException] RealBleService raises for a
/// device that never answered.
class _SlowToAnswerBleService extends FakeBleService {
  _SlowToAnswerBleService({required this.timeouts, super.servicesToReturn});

  final int timeouts;
  int attempts = 0;

  @override
  Future<void> connect(String deviceId) async {
    attempts++;
    if (attempts <= timeouts) {
      await Future<void>.delayed(const Duration(seconds: 15));
      throw TimeoutException('no answer', const Duration(seconds: 15));
    }
    return super.connect(deviceId);
  }
}

/// A [FakeBleService] whose first [failures] connects fail at once with
/// [error] — by default a plain error, as a platform's GATT failure arrives.
class _FlakyBleService extends FakeBleService {
  _FlakyBleService({
    required this.failures,
    this.error,
    super.servicesToReturn,
  });

  final int failures;
  final Object? error;
  int attempts = 0;

  @override
  Future<void> connect(String deviceId) async {
    attempts++;
    if (attempts <= failures) {
      throw error ?? StateError('GATT_ERROR 133');
    }
    return super.connect(deviceId);
  }
}

const _batteryService = BleDiscoveredService(
  uuid: '0000180f-0000-1000-8000-00805f9b34fb',
  characteristics: [],
);

final _device = IoTDevice(
  id: '01',
  name: 'ACME_A',
  rssi: -40,
  isConnectable: true,
  discoveredAt: DateTime(2026),
);

/// Resolved in [setUp]; the device screen records a saved device on a
/// successful connect, so the store must be wired the same way `main()` does.
late SharedPreferences _prefs;

const _goveeSpecAsset =
    'vendor/protocol-specs/device-specs/devices/govee-h5075-thermo.yaml';

String _table(Map<String, String> rows) {
  final keys = rows.keys.toList()..sort();
  return keys.map((k) => '$k\t${rows[k]}\n').join();
}

/// Just enough registry to resolve the addresses these tests use. Built here
/// rather than read from the vendored TSVs so the assertions do not move when
/// IEEE reassigns something.
final _registry = NumberRegistry(
  addressBlocks: [
    RegistryTable.parse(
      _table({
        'A4C138': 'Telink Semiconductor (Taipei) Co. Ltd.',
        'B894D9': 'Texas Instruments',
      }),
      keyWidth: 6,
    ),
  ],
  companyIds: RegistryTable.parse(
    _table({'00961': 'Ember Technologies'}),
    keyWidth: 5,
  ),
  serviceUuids: RegistryTable.parse(
    _table({'180f': 'Battery Service'}),
    keyWidth: 4,
  ),
);

Widget _wrap(
  FakeBleService fake, {
  IoTDevice? device,
  double textScale = 1,
  ThemeData? theme,
  List<Override> overrides = const [],
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(fake),
    sharedPreferencesProvider.overrideWithValue(_prefs),
    // Without this the provider indexes the real vendored registry off
    // rootBundle, so an assertion here would depend on IEEE's data.
    numberRegistryProvider.overrideWith((ref) async => _registry),
    ...overrides,
  ],
  child: MaterialApp(
    theme: theme,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: DeviceScreen(device: device ?? _device),
      ),
    ),
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  testWidgets('shows connecting state immediately', (tester) async {
    final fake = FakeBleService();
    await tester.pumpWidget(_wrap(fake));

    expect(find.text('Connecting...'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('renders services after discovery succeeds', (tester) async {
    final fake = FakeBleService(
      servicesToReturn: const [
        BleDiscoveredService(
          uuid: '0000180f-0000-1000-8000-00805f9b34fb',
          characteristics: [],
        ),
      ],
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    expect(find.text('Battery Service'), findsOneWidget);
  });

  testWidgets('reports the device name to the HA forwarder on connect', (
    tester,
  ) async {
    final forwarder = _RecordingForwarder();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(FakeBleService()),
          haForwarderProvider.overrideWithValue(forwarder),
        ],
        child: MaterialApp(home: DeviceScreen(device: _device)),
      ),
    );
    await tester.pumpAndSettle();

    expect(forwarder.noted, {'01': 'ACME_A'});
  });

  testWidgets('shows error state and retry when connect fails', (tester) async {
    final fake = FakeBleService(connectError: StateError('no BLE'));
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not connect to this device'),
      findsOneWidget,
    );
    expect(find.textContaining('no BLE'), findsNothing);
    expect(find.textContaining('Bad state'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
  });

  testWidgets('retry re-attempts connection', (tester) async {
    // What this has to prove is that the tap reaches the SERVICE. It used to
    // leave connectError sticky and then assert the error card was still on
    // screen — which is the state the screen was already in, and is exactly
    // what a Retry button wired to nothing at all would show. So: count the
    // attempts, and then let the second one succeed, which no amount of
    // rebuilding the error card can fake.
    final fake = _CountingBleService(connectError: StateError('boom'));
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();
    // The opening attempt and the screen's own retries of it.
    const perTap = deviceConnectAutoRetries + 1;
    expect(fake.connectAttempts, hasLength(perTap));
    expect(fake.connectedIds, isEmpty);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    // A second attempt was made, and it still failed, so the error state and
    // the button are still there for a third.
    expect(fake.connectAttempts, hasLength(2 * perTap));
    expect(
      find.textContaining('Could not connect to this device'),
      findsOneWidget,
    );
    expect(find.textContaining('Bad state'), findsNothing);

    // And when the retry succeeds, the screen leaves the error state — the
    // half of "re-attempts" that a sticky error can never show.
    fake.connectError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(fake.connectAttempts, hasLength(2 * perTap + 1));
    expect(fake.connectedIds, ['01']);
    expect(
      find.textContaining('Could not connect to this device'),
      findsNothing,
    );
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('discovery failure disconnects the half-open peripheral', (
    tester,
  ) async {
    final fake = FakeBleService(discoverError: StateError('gatt fail'));
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    // Error surfaced — as guidance, not as the raw GATT exception...
    expect(
      find.textContaining('Could not connect to this device'),
      findsOneWidget,
    );
    expect(find.textContaining('gatt fail'), findsNothing);
    expect(find.textContaining('Bad state'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    // ...and every half-open link we established — the opening attempt's and
    // each automatic retry's — was torn down exactly once, so nothing is
    // left connected behind the error state.
    const attempts = deviceConnectAutoRetries + 1;
    expect(fake.connectedIds, List.filled(attempts, '01'));
    expect(fake.disconnectedIds, List.filled(attempts, '01'));
  });

  testWidgets('unmount during pending connect still disconnects (no leak)', (
    tester,
  ) async {
    // Hold connect() in flight so we can dispose the screen mid-connect.
    final connectGate = Completer<void>();
    final fake = FakeBleService(connectGate: connectGate);

    await tester.pumpWidget(_wrap(fake));
    await tester.pump(); // initState -> _connect() starts; connect() pending
    expect(find.text('Connecting...'), findsOneWidget);
    expect(fake.events, isEmpty);

    // Deterministically unmount the DeviceScreen (dispose() runs synchronously
    // during this pump) while connect() is still in flight. Leaving cancels
    // the pending connect straight away: waiting for it to resolve held
    // flutter_blue_plus's global mutex for up to 15 s, stalling the next
    // device's connect behind an attempt nobody was watching.
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    expect(fake.events, ['cancel:01']);

    // This fake's connect ignores the cancel and resolves anyway (the race
    // where the link came up just as the screen left). The (unmounted)
    // _connect() must still tear down the now-live connection instead of
    // leaking it — the disconnect landing AFTER the connect.
    connectGate.complete();
    await tester.pump();
    await tester.pump();

    expect(fake.events, ['cancel:01', 'connect:01', 'disconnect:01']);
  });

  testWidgets('backing out during Connecting cancels the platform connect '
      'before it resolves', (tester) async {
    final fake = _CancellableConnectBleService();
    await tester.pumpWidget(_wrap(fake));
    await tester.pump();
    expect(find.text('Connecting...'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    // The cancel went out while the connect was pending, and the connect
    // then failed rather than establishing a link nobody owns.
    expect(fake.events, ['cancel:01']);
    expect(fake.connectedIds, isEmpty);
  });

  testWidgets('backing out during Connecting leaves a link another owner '
      'holds', (tester) async {
    // The screen's connect was still pending, so it held no claim. Leaving
    // used to call disconnect(), which with one claim on the books — the
    // OTHER owner's — removed it and dropped the link under them.
    final gate = Completer<void>();
    final fake = _SharedLinkBleService(otherOwners: 1, gate: gate);
    await tester.pumpWidget(_wrap(fake));
    await tester.pump();
    expect(find.text('Connecting...'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(fake.claims, 1, reason: "the other owner's claim is untouched");
    expect(fake.linkUp, isTrue);
    expect(fake.events, ['cancel:01']);

    // The connect lands anyway (the real service leaves an owned link
    // alone). The unmounted screen releases exactly the claim it got.
    gate.complete();
    await tester.pump();
    await tester.pump();
    expect(fake.events, ['cancel:01', 'connect:01', 'disconnect:01']);
    expect(fake.claims, 1);
    expect(fake.linkUp, isTrue);
  });

  testWidgets('a stale connect attempt cannot tear down the newer link', (
    tester,
  ) async {
    // R-084. Nothing stopped two _connect() calls from overlapping, and the
    // older one carried on as though it owned the screen: its catch called
    // _cleanupConnection(), which disconnected the peripheral the NEWER
    // attempt had just connected, and then painted "Could not connect to
    // this device" over a screen that was working.
    final fake = _GatedBleService(
      servicesToReturn: const [
        BleDiscoveredService(
          uuid: '0000180f-0000-1000-8000-00805f9b34fb',
          characteristics: [],
        ),
      ],
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pump();
    // The opening attempt fails, leaving the error state and its buttons.
    await _failOpeningAttempts(tester, fake);
    expect(find.text('Retry'), findsOneWidget);
    const stale = deviceConnectAutoRetries + 1, newer = stale + 1;
    fake.failAt.add(stale);

    // Two taps before the rebuild greys the button out: attempt 1 (which
    // will fail) and attempt 2 (which will not). This is the race — two
    // live attempts against one peripheral.
    await tester.tap(find.text('Retry'));
    await tester.tap(find.text('Retry'), warnIfMissed: false);
    await tester.pump();
    expect(fake.gates, hasLength(newer + 1));

    // The newer attempt lands first and takes the screen to ready.
    fake.gates[newer].complete();
    await tester.pumpAndSettle();
    expect(find.text('Battery Service'), findsOneWidget);
    expect(fake.connectedIds, ['01']);

    // Now the stale attempt fails. It must do nothing at all — not even
    // retry by itself.
    fake.gates[stale].complete();
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not connect to this device'),
      findsNothing,
      reason: 'a superseded attempt does not own the error state',
    );
    expect(find.text('Battery Service'), findsOneWidget);
    expect(
      fake.disconnectedIds,
      isEmpty,
      reason: 'the live link belongs to the newer attempt',
    );
    expect(fake.gates, hasLength(newer + 1));
  });

  testWidgets('a stale attempt that connected releases its own claim', (
    tester,
  ) async {
    // RealBleService takes one claim per successful connect(), and the
    // screen's single disconnect() on leaving released only one of them:
    // when a superseded attempt's connect succeeded and it simply returned,
    // the peripheral stayed connected (and invisible to every other phone)
    // until the app died.
    final fake = _GatedBleService(servicesToReturn: const [_batteryService]);

    await tester.pumpWidget(_wrap(fake));
    await tester.pump();
    await _failOpeningAttempts(tester, fake);
    expect(find.text('Retry'), findsOneWidget);
    const stale = deviceConnectAutoRetries + 1, newer = stale + 1;

    await tester.tap(find.text('Retry'));
    await tester.tap(find.text('Retry'), warnIfMissed: false);
    await tester.pump();
    expect(fake.gates, hasLength(newer + 1));

    fake.gates[newer].complete();
    await tester.pumpAndSettle();
    expect(find.text('Battery Service'), findsOneWidget);

    // The stale attempt connects too. It releases what it took, and the
    // screen stays on the newer attempt's working panel.
    fake.gates[stale].complete();
    await tester.pumpAndSettle();
    expect(fake.events, ['connect:01', 'connect:01', 'disconnect:01']);
    expect(find.text('Battery Service'), findsOneWidget);
    expect(find.textContaining('Could not connect'), findsNothing);

    // Leaving releases the newer attempt's claim: every connect is matched.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(fake.connectedIds, hasLength(2));
    expect(fake.disconnectedIds, hasLength(2));
  });

  testWidgets('a connect that fails transiently is retried by itself', (
    tester,
  ) async {
    // Android's GATT 133 and BlueZ's connection aborts fail a connect that
    // works when tried again a second later. The user used to see "Could not
    // connect" and tap Retry; the screen now does that itself.
    final fake = _FlakyBleService(
      failures: deviceConnectAutoRetries,
      servicesToReturn: const [_batteryService],
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pump();
    expect(find.text('Trying again...'), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Connection failed'), findsNothing);
    }
    await tester.pumpAndSettle();

    expect(fake.attempts, deviceConnectAutoRetries + 1);
    expect(find.text('Battery Service'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('a connect failure that is an answer is not retried', (
    tester,
  ) async {
    // Bluetooth off: asking again gets the same answer, so the advice that
    // fixes it comes at once instead of after the retries.
    final fake = _FlakyBleService(
      failures: 1000,
      error: const BleUnavailableException(),
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    expect(fake.attempts, 1);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('an identifier this phone never heard offers Find and re-link '
      'for a saved device', (tester) async {
    // A row restored from another phone's backup: Retry asks the same dead
    // identifier again, so the action that can fix it leads.
    SharedPreferences.setMockInitialValues({
      'saved_devices_v1':
          '[{"id":"01","name":"ACME_A","lastSeen":"2026-10-01T00:00:00.000"}]',
    });
    _prefs = await SharedPreferences.getInstance();
    final fake = _FlakyBleService(
      failures: 1000,
      error: const BleDeviceUnheardException(),
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    expect(fake.attempts, 1);
    expect(find.text('Find and re-link'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Find device'), findsNothing);
    expect(find.textContaining('hasn\'t seen this device yet'), findsOneWidget);

    await tester.tap(find.text('Find and re-link'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Looking for ACME_A…'), findsOneWidget);
    // Let the scan window close so no timer outlives the test.
    await tester.pump(const Duration(seconds: 9));
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a device that was never saved keeps Retry and Find device', (
    tester,
  ) async {
    final fake = _FlakyBleService(
      failures: 1000,
      error: const BleDeviceUnheardException(),
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    expect(find.text('Find and re-link'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Find device'), findsOneWidget);
  });

  test('isTransientConnectFailure keeps the answers out of the retry', () {
    expect(isTransientConnectFailure(StateError('GATT 133')), isTrue);
    expect(isTransientConnectFailure(TimeoutException('slow')), isTrue);
    expect(isTransientConnectFailure(const BleLinkDroppedException()), isTrue);
    for (final answer in <Object>[
      const BleUnavailableException(),
      const BleNoRadioException(),
      const BlePermissionDeniedException(),
      const BlePairingRequiredException(),
      const BleDeviceUnheardException(),
      const BleCharacteristicSilentException(),
      // Before the fix a connect the app cancelled itself was retried.
      const BleConnectCancelledException('AA:BB'),
    ]) {
      expect(isTransientConnectFailure(answer), isFalse, reason: '$answer');
    }
  });

  testWidgets('a connect the device did not answer is retried on screen', (
    tester,
  ) async {
    // The Airthings Wave took about a minute to answer. Each 15 s platform
    // attempt that timed out used to land on "Could not connect — move
    // closer" with a manual Retry; the screen now keeps trying while it is
    // showing the attempt.
    final fake = _SlowToAnswerBleService(
      timeouts: 2,
      servicesToReturn: const [_batteryService],
    );
    await tester.pumpWidget(_wrap(fake));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text('Connection failed'),
        findsNothing,
        reason: 'no error card between attempts (${i + 1} s)',
      );
    }
    await tester.pumpAndSettle();

    expect(fake.attempts, 3);
    expect(find.text('Battery Service'), findsOneWidget);
  });

  testWidgets('a device that never answers gets "no answer within N s" once '
      'the minute is up', (tester) async {
    final fake = _SlowToAnswerBleService(timeouts: 1000);
    await tester.pumpWidget(_wrap(fake));
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('Connecting...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 40));
    await tester.pumpAndSettle();

    // 0-15, 16-31, 32-47, 48-63: the fourth starts inside the budget.
    expect(fake.attempts, 4);
    expect(find.textContaining('No answer from this device within'), findsOne);
    expect(find.textContaining('Move closer'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a slow connect says it can take up to a minute, with the time', (
    tester,
  ) async {
    final fake = FakeBleService(connectGate: Completer<void>());
    await tester.pumpWidget(_wrap(fake));
    await tester.pump(const Duration(seconds: 2));
    expect(
      find.text('Some devices take up to a minute to answer.'),
      findsNothing,
      reason: 'a quick connect must not flash the hint',
    );

    await tester.pump(slowConnectHintAfter);
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('Some devices take up to a minute to answer.'),
      findsOneWidget,
    );
    expect(find.text('8 s'), findsOneWidget);
  });

  testWidgets('Find device opens the find screen for the connected device', (
    tester,
  ) async {
    final fake = FakeBleService(
      servicesToReturn: const [
        BleDiscoveredService(
          uuid: '0000180f-0000-1000-8000-00805f9b34fb',
          characteristics: [],
        ),
      ],
      rssiValues: const [-58],
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    expect(find.text('Find device'), findsOneWidget);
    await tester.tap(find.text('Find device'));
    // Explicit pumps: once pushed, the find screen polls RSSI on a periodic
    // timer, so this stays on deterministic durations.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(FindDeviceScreen), findsOneWidget);
    // The find screen reads RSSI over the connection this screen owns.
    expect(fake.rssiReadCount, greaterThanOrEqualTo(1));

    // Unmount everything so the find screen's poll timer is cancelled
    // before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the failed state offers Find device, and it lands in the find '
      'screen once the connect succeeds', (tester) async {
    // A failed connect usually MEANS out of range or powered off — "where is
    // it?" is the question that state poses, so the find affordance belongs
    // on it, not only on the connected header. Finding needs a live link for
    // its RSSI ping, so the button is connect-first.
    final fake = FakeBleService(connectError: StateError('out of range'));
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    // Twice: the app-bar status line and the state card both say it.
    expect(find.text('Connection failed'), findsNWidgets(2));
    expect(find.text('Find device'), findsOneWidget);

    // The user moved closer: the retry connect works now.
    fake.connectError = null;
    await tester.tap(find.text('Find device'));
    await tester.pumpAndSettle();

    expect(find.byType(FindDeviceScreen), findsOneWidget);
  });

  testWidgets('a failed Find device stays on the error state, and a later '
      'plain Retry does not surprise-open the find screen', (tester) async {
    final fake = FakeBleService(connectError: StateError('still out of range'));
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Find device'));
    await tester.pumpAndSettle();
    expect(find.byType(FindDeviceScreen), findsNothing);
    expect(find.text('Connection failed'), findsNWidgets(2));

    // The intent to find died with its attempt: a Retry pressed later is a
    // request for the controls screen, not the locator.
    fake.connectError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.byType(FindDeviceScreen), findsNothing);
    expect(
      find.text('Find device'),
      findsOneWidget,
      reason: 'the ready header, with its usual find button',
    );
  });

  testWidgets('the disconnected state offers Find device too', (tester) async {
    final conn = StreamController<BleConnectionState>.broadcast();
    addTearDown(conn.close);
    final fake = FakeBleService(connectionStateStream: conn.stream);
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    conn.add(BleConnectionState.disconnected);
    await tester.pumpAndSettle();

    expect(find.text('Device disconnected'), findsOneWidget);
    expect(find.text('Find device'), findsOneWidget);

    await tester.tap(find.text('Find device'));
    await tester.pumpAndSettle();
    expect(find.byType(FindDeviceScreen), findsOneWidget);
  });

  testWidgets('an unexpected disconnect flips to the reconnect state', (
    tester,
  ) async {
    final conn = StreamController<BleConnectionState>.broadcast();
    addTearDown(conn.close);
    final fake = FakeBleService(
      servicesToReturn: const [
        BleDiscoveredService(
          uuid: '0000180f-0000-1000-8000-00805f9b34fb',
          characteristics: [],
        ),
      ],
      connectionStateStream: conn.stream,
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    // Reached the ready state (controls visible).
    expect(find.text('Battery Service'), findsOneWidget);

    // Peripheral drops.
    conn.add(BleConnectionState.disconnected);
    await tester.pumpAndSettle();

    expect(find.text('Device disconnected'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.text('Battery Service'), findsNothing);
    // The screen cannot know why the link went, and the commonest reason
    // is the device's own idle hang-up: no range/power verdict.
    expect(find.textContaining('Move closer'), findsNothing);
    expect(find.textContaining('hang up on their own'), findsOneWidget);
  });

  // iOS test pass, 2026-11-30 (VoiceOver): a dropped link changed the app
  // bar's subtitle and swapped the body, and said nothing.
  testWidgets('a dropped link and the reconnect after it are announced', (
    tester,
  ) async {
    final announced = <String>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        final map = (message! as Map).cast<String, Object?>();
        if (map['type'] == 'announce') {
          announced.add(
            ((map['data']! as Map).cast<String, Object?>())['message']!
                as String,
          );
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
            SystemChannels.accessibility,
            null,
          ),
    );

    final conn = StreamController<BleConnectionState>.broadcast();
    addTearDown(conn.close);
    final fake = _GatedBleService(
      servicesToReturn: const [_batteryService],
      connectionStateStream: conn.stream,
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pump();
    fake.gates[0].complete();
    await tester.pumpAndSettle();
    // The first connect is the screen arriving, which a screen reader reads
    // anyway: nothing extra is said.
    expect(announced, isEmpty);

    conn.add(BleConnectionState.disconnected);
    await tester.pumpAndSettle();
    expect(announced, ['${_device.displayName} disconnected']);

    await tester.tap(find.text('Reconnect'));
    await tester.pump();
    fake.gates[1].complete();
    await tester.pumpAndSettle();
    expect(announced, [
      '${_device.displayName} disconnected',
      '${_device.displayName} reconnected',
    ]);
  });

  // iOS test pass, 2026-11-30 (screenshots 06-08): the device's name and
  // "Connected" sat in the app bar, again in the header card, and again in
  // the matched device's own card.
  group('the connected header', () {
    IoTDevice addressed() => IoTDevice(
      id: 'B8:94:D9:11:22:33',
      name: 'ACME_A',
      rssi: -40,
      isConnectable: true,
      discoveredAt: DateTime(2026),
    );

    Future<void> pumpReady(WidgetTester tester, {double textScale = 1}) async {
      await tester.pumpWidget(
        _wrap(
          FakeBleService(servicesToReturn: const [_batteryService]),
          device: addressed(),
          textScale: textScale,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('does not repeat the name and status the app bar shows', (
      tester,
    ) async {
      await pumpReady(tester);

      expect(find.text('ACME_A'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('ACME_A')),
        findsOneWidget,
      );
      expect(find.text('Connected'), findsOneWidget);
      expect(find.textContaining('Connected  ·'), findsNothing);
      // What only this card carries is still here.
      expect(find.text('Address'), findsOneWidget);
      expect(find.text('B8:94:D9:11:22:33'), findsOneWidget);
      expect(find.text('Find device'), findsOneWidget);
      expect(find.text('Disconnect'), findsOneWidget);
    });

    testWidgets('puts each label above its value at large text', (
      tester,
    ) async {
      // Beside a fixed 92pt label column, "Address" broke as "Addr / ess"
      // and the MAC wrapped mid-octet.
      await pumpReady(tester);
      final besideLabel = tester.getRect(find.text('Address'));
      final besideValue = tester.getRect(find.text('B8:94:D9:11:22:33'));
      expect(besideValue.left, greaterThan(besideLabel.left));
      expect(besideValue.top, moreOrLessEquals(besideLabel.top, epsilon: 2));

      await tester.pumpWidget(const SizedBox());
      await pumpReady(tester, textScale: 2.5);
      final label = tester.getRect(find.text('Address'));
      final value = tester.getRect(find.text('B8:94:D9:11:22:33'));
      expect(value.top, greaterThanOrEqualTo(label.bottom));
      expect(value.left, moreOrLessEquals(label.left, epsilon: 1));
      // One line each: the label is not broken mid-word.
      final oneLine = tester.getSize(find.text('Connected')).height;
      expect(label.height, lessThan(oneLine * 2.2));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Reconnect after a device hang-up tears the old link down once, '
      'and the next hang-up flips the screen again', (tester) async {
    // The GVH5075 closes its link ~12 s after connecting, every time, so on
    // that device Reconnect is the main path, not an edge case.
    final conn = StreamController<BleConnectionState>.broadcast();
    addTearDown(conn.close);
    final fake = _GatedBleService(
      servicesToReturn: const [_batteryService],
      connectionStateStream: conn.stream,
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pump();
    fake.gates[0].complete();
    await tester.pumpAndSettle();
    expect(find.text('Battery Service'), findsOneWidget);

    conn.add(BleConnectionState.disconnected);
    await tester.pumpAndSettle();
    expect(find.text('Device disconnected'), findsOneWidget);

    await tester.tap(find.text('Reconnect'));
    await tester.pump();
    expect(find.text('Connecting...'), findsOneWidget);
    // No disconnect: the drop already took the screen's claim, so a release
    // here would be someone else's (see the second-owner tests below).
    expect(fake.events, ['connect:01']);
    expect(fake.gates, hasLength(2));

    fake.gates[1].complete();
    await tester.pumpAndSettle();
    expect(fake.events, ['connect:01', 'connect:01']);
    expect(find.text('Battery Service'), findsOneWidget);
    expect(find.text('Device disconnected'), findsNothing);

    // The second hang-up reaches the re-subscribed watcher.
    conn.add(BleConnectionState.disconnected);
    await tester.pumpAndSettle();
    expect(find.text('Device disconnected'), findsOneWidget);
    expect(find.text('Battery Service'), findsNothing);

    await tester.tap(find.text('Reconnect'));
    await tester.pump();
    fake.gates[2].complete();
    await tester.pumpAndSettle();
    expect(fake.connectedIds, ['01', '01', '01']);
    expect(fake.disconnectedIds, isEmpty);
    expect(find.text('Battery Service'), findsOneWidget);
  });

  group('a drop releases the claim, so a later owner keeps theirs', () {
    // Old code kept `_connected` true after the link dropped, so the
    // screen's next teardown (Reconnect's cleanup, or dispose on pop) sent a
    // disconnect() that released the claim of whoever connected after the
    // drop, and on their last claim tore their link down.
    late _ClaimCountingBleService fake;

    Future<void> connectThenDrop(WidgetTester tester) async {
      final states = StreamController<BleConnectionState>.broadcast();
      addTearDown(states.close);
      fake = _ClaimCountingBleService(
        states,
        servicesToReturn: const [_batteryService],
      );
      await tester.pumpWidget(_wrap(fake));
      await tester.pumpAndSettle();
      expect(fake.claims, 1);

      fake.dropLink();
      await tester.pumpAndSettle();
      expect(find.text('Device disconnected'), findsOneWidget);
      expect(fake.claims, 0);

      // A second owner (a group run, a device client) connects.
      await fake.connect('01');
      expect(fake.claims, 1);
    }

    testWidgets('leaving the screen', (tester) async {
      await connectThenDrop(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(fake.claims, 1, reason: "the second owner's claim is intact");
      expect(fake.disconnectedIds, isEmpty);
    });

    testWidgets('Reconnect', (tester) async {
      await connectThenDrop(tester);
      await tester.tap(find.text('Reconnect'));
      await tester.pumpAndSettle();
      // The second owner's claim plus the screen's fresh one.
      expect(fake.claims, 2);
      expect(fake.disconnectedIds, isEmpty);
    });

    testWidgets('a link still disconnecting is still ours to release', (
      tester,
    ) async {
      final states = StreamController<BleConnectionState>.broadcast();
      addTearDown(states.close);
      fake = _ClaimCountingBleService(
        states,
        servicesToReturn: const [_batteryService],
      );
      await tester.pumpWidget(_wrap(fake));
      await tester.pumpAndSettle();
      states.add(BleConnectionState.disconnecting);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(fake.disconnectedIds, ['01']);
      expect(fake.claims, 0);
    });
  });

  testWidgets('a link dropped during discovery is "disconnected", not a '
      'failed connect', (tester) async {
    final fake = FakeBleService(discoverError: const BleLinkDroppedException());
    await tester.pumpWidget(_wrap(fake));
    await tester.pumpAndSettle();

    expect(find.text('Device disconnected'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.textContaining('Could not connect'), findsNothing);
    expect(fake.disconnectedIds, ['01']);
  });

  testWidgets('a drop the watcher saw first survives discovery failing', (
    tester,
  ) async {
    // The other order: the state event lands first, then discovery fails
    // with whatever the platform said. The catch used to paint "Could not
    // connect" over the watcher's "Device disconnected".
    final conn = StreamController<BleConnectionState>.broadcast();
    addTearDown(conn.close);
    final gate = Completer<void>();
    final fake = FakeBleService(
      connectionStateStream: conn.stream,
      discoverGate: gate,
      discoverError: StateError('Device is disconnected'),
    );
    await tester.pumpWidget(_wrap(fake));
    await tester.pump();
    await tester.pump();
    expect(find.text('Almost there...'), findsOneWidget);

    conn.add(BleConnectionState.disconnected);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('Device disconnected'), findsOneWidget);
    expect(find.textContaining('Could not connect'), findsNothing);
  });

  testWidgets('Disconnect tears down the link and returns to the listing', (
    tester,
  ) async {
    // The deliberate counterpart to the unexpected-disconnect test above: a
    // chosen disconnect means "done with this device", so it pops back to the
    // listing the screen was pushed from instead of parking on the reconnect
    // state. Mounted behind a pushable route — the way scan_screen and
    // saved_devices_screen actually open it — so the pop has somewhere to land.
    final fake = FakeBleService(
      servicesToReturn: const [
        BleDiscoveredService(
          uuid: '0000180f-0000-1000-8000-00805f9b34fb',
          characteristics: [],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(fake),
          sharedPreferencesProvider.overrideWithValue(_prefs),
          numberRegistryProvider.overrideWith((ref) async => _registry),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => DeviceScreen(device: _device),
                    ),
                  ),
                  child: const Text('The listing'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('The listing'));
    await tester.pumpAndSettle();
    expect(find.text('Battery Service'), findsOneWidget);

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();

    // The link was actually dropped (exactly once), and we are back on the
    // listing route rather than a "Device disconnected" dead end.
    expect(fake.disconnectedIds, ['01']);
    expect(find.byType(DeviceScreen), findsNothing);
    expect(find.text('The listing'), findsOneWidget);
  });

  testWidgets(
    'a second Disconnect tap while the first is tearing down does not pop the listing',
    (tester) async {
      // The deliberate counterpart to the unexpected-disconnect test above: a
      // chosen disconnect means "done with this device", so it pops back to the
      // listing the screen was pushed from instead of parking on the reconnect
      // state. Mounted behind a pushable route — the way scan_screen and
      // saved_devices_screen actually open it — so the pop has somewhere to land.
      final fake = _GatedDisconnectFakeBleService(
        servicesToReturn: const [
          BleDiscoveredService(
            uuid: '0000180f-0000-1000-8000-00805f9b34fb',
            characteristics: [],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(fake),
            sharedPreferencesProvider.overrideWithValue(_prefs),
            numberRegistryProvider.overrideWith((ref) async => _registry),
          ],
          child: MaterialApp(
            // Three routes deep ON PURPOSE. With the device screen pushed
            // straight over the root, Navigator.canPop() alone refuses the
            // second pop and the latch under test is never what saves the
            // listing — which is how this test stayed green with the latch
            // deleted. Here the listing sits over a home route, so a second
            // pop has somewhere to go.
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (context) => Scaffold(
                          body: Center(
                            child: ElevatedButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => DeviceScreen(device: _device),
                                ),
                              ),
                              child: const Text('The listing'),
                            ),
                          ),
                        ),
                      ),
                    ),
                    child: const Text('Home'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The listing'));
      await tester.pumpAndSettle();
      expect(find.text('Battery Service'), findsOneWidget);

      // Two taps before the first one's teardown finishes: the second used to
      // pop again after the screen was gone, taking the listing (the root
      // route) with it and leaving an empty Navigator.
      // The first tap starts a teardown the fake HOLDS, so the route is still
      // up and pointer-live when the second tap arrives. The old version let
      // the fake's disconnect complete in a microtask: after `pump()` the
      // route was already animating out under IgnorePointer, the second tap
      // hit nothing, and the assertions held with the `_leaving` latch
      // deleted — the double-pop regression shipped green.
      await tester.tap(find.text('Disconnect'));
      await tester.pump();
      expect(find.byType(DeviceScreen), findsOneWidget);
      await tester.tap(find.text('Disconnect'));
      await tester.pump();
      fake.release();
      await tester.pumpAndSettle();

      // The link was actually dropped (exactly once), and we are back on the
      // listing route rather than a "Device disconnected" dead end.
      expect(fake.disconnectedIds, ['01']);
      expect(find.byType(DeviceScreen), findsNothing);
      expect(
        find.text('The listing'),
        findsOneWidget,
        reason: 'a second pop takes the listing with it',
      );
      expect(find.text('Home'), findsNothing);
    },
  );

  group('identity rows', () {
    IoTDevice deviceWith({
      String id = 'B8:94:D9:11:22:33',
      List<int> companyIds = const [],
    }) => IoTDevice(
      id: id,
      name: 'ACME_A',
      rssi: -40,
      isConnectable: true,
      discoveredAt: DateTime(2026),
      companyIds: companyIds,
    );

    Future<void> pumpReady(WidgetTester tester, IoTDevice device) async {
      await tester.pumpWidget(
        _wrap(
          FakeBleService(
            servicesToReturn: const [
              BleDiscoveredService(
                uuid: '0000180f-0000-1000-8000-00805f9b34fb',
                characteristics: [],
              ),
            ],
          ),
          device: device,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the address and the radio maker whose block it is', (
      tester,
    ) async {
      await pumpReady(tester, deviceWith());

      expect(find.text('Address'), findsOneWidget);
      expect(find.text('B8:94:D9:11:22:33'), findsOneWidget);
      // TI made the radio module, not the device, and the label says so.
      expect(find.text('Radio made by'), findsOneWidget);
      expect(find.text('Address block'), findsNothing);
      expect(find.text('Texas Instruments'), findsOneWidget);
    });

    testWidgets('keeps the advertised company distinct from the block', (
      tester,
    ) async {
      // The Caseta bridge in miniature: the address block is the radio
      // module's vendor and the company ID is the product's. Collapsing them
      // into one "manufacturer" line would report Texas Instruments as the
      // maker of an Ember device.
      await pumpReady(tester, deviceWith(companyIds: const [961]));

      expect(find.text('Advertises as'), findsOneWidget);
      expect(find.text('Ember Technologies'), findsOneWidget);
      // TI made the radio module, not the device, and the label says so.
      expect(find.text('Radio made by'), findsOneWidget);
      expect(find.text('Address block'), findsNothing);
      expect(find.text('Texas Instruments'), findsOneWidget);
    });

    testWidgets('an unassigned block contributes no row', (tester) async {
      await pumpReady(tester, deviceWith(id: 'FF:FF:FF:11:22:33'));

      expect(find.text('Address'), findsOneWidget);
      expect(find.text('Address block'), findsNothing);
      expect(find.text('Radio made by'), findsNothing);
    });

    testWidgets('a CoreBluetooth UUID is not offered as an address', (
      tester,
    ) async {
      // Apple platforms substitute a per-host UUID for the hardware address.
      // It is not a MAC, so there is no block to look up and nothing to show —
      // printing the UUID under "Address" would invite a registry lookup that
      // can only ever be wrong.
      await pumpReady(
        tester,
        deviceWith(id: 'C47C8DAB-1234-5678-9ABC-DEF012345678'),
      );

      expect(find.text('Address'), findsNothing);
      expect(find.text('Address block'), findsNothing);
      expect(find.text('Radio made by'), findsNothing);
    });
  });

  testWidgets('a resolved spec match lands on the saved-device record', (
    tester,
  ) async {
    final matched = DeviceSpecDto(
      nameMatchers: const [],
      platformFallbackTypes: const [],
      txtMatchGroups: const [],
      hiddenEntityNames: const [],
      deviceName: 'Example Smart Bulb',
      manufacturer: 'Acme Corp',
      manufacturerStatus: 'abandoned',
      protocol: 'ble',
      category: 'light',
      localNamePrefixes: const [],
      localNames: const [],
      serviceUuids: const [],
      companyIds: Uint16List(0),
      macPrefixes: const [],
      mdnsServiceTypes: const [],
      ssdpSearchTargets: const [],
      lanProtocols: const [],
      services: const [],
      entities: const [],
    );
    final fake = FakeBleService(
      servicesToReturn: const [
        BleDiscoveredService(
          uuid: '0000180f-0000-1000-8000-00805f9b34fb',
          characteristics: [],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(fake),
          sharedPreferencesProvider.overrideWithValue(_prefs),
          numberRegistryProvider.overrideWith((ref) async => _registry),
          matchedDeviceSpecProvider.overrideWith(
            (ref, request) async =>
                SpecMatchOutcome.auto(MatchedSpec(spec: matched, yaml: 'yaml')),
          ),
        ],
        child: MaterialApp(home: DeviceScreen(device: _device)),
      ),
    );
    await tester.pumpAndSettle();

    final element = tester.element(find.byType(DeviceScreen));
    final container = ProviderScope.containerOf(element, listen: false);
    final saved = container
        .read(savedDevicesProvider)
        .firstWhere((d) => d.id == _device.id);
    expect(saved.category, 'light');
    expect(saved.specKey, 'Example Smart Bulb|Acme Corp');
  });

  testWidgets(
    'a matched spec with a safety advisory wraps the controls in the gate',
    (tester) async {
      // The IPL wiring: when the resolved spec declares a safety_advisory, the
      // control panel is wrapped in SafetyAdvisoryGate — and with
      // acknowledge_required and no stored acknowledgement, the controls stay
      // behind the consent step.
      final matched = DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'Zappy IPL',
        manufacturer: 'Acme',
        manufacturerStatus: 'active',
        protocol: 'ble',
        category: 'personal_care',
        localNamePrefixes: const [],
        localNames: const [],
        serviceUuids: const [],
        companyIds: Uint16List(0),
        macPrefixes: const [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: const [],
        lanProtocols: const [],
        services: const [],
        entities: const [],
        safetyAdvisory: const SafetyAdvisoryDto(
          severity: 'danger',
          summary: 'Intense light pulses can permanently burn skin.',
          acknowledgeRequired: true,
        ),
      );
      final fake = FakeBleService(
        servicesToReturn: const [
          BleDiscoveredService(
            uuid: '0000180f-0000-1000-8000-00805f9b34fb',
            characteristics: [],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(fake),
            sharedPreferencesProvider.overrideWithValue(_prefs),
            numberRegistryProvider.overrideWith((ref) async => _registry),
            matchedDeviceSpecProvider.overrideWith(
              (ref, request) async => SpecMatchOutcome.auto(
                MatchedSpec(spec: matched, yaml: 'yaml'),
              ),
            ),
          ],
          child: MaterialApp(home: DeviceScreen(device: _device)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SafetyAdvisoryGate), findsOneWidget);
      expect(find.text('Safety warning'), findsOneWidget);
      // acknowledge_required + nothing stored: the consent step gates the panel.
      expect(find.textContaining('I understand'), findsOneWidget);
      // The device shows a service the spec does not declare (Battery), but
      // the report banner waits behind the warning: nothing is pinned above
      // the consent step to push it off the screen.
      expect(find.textContaining('Oh hey'), findsNothing);
    },
  );

  testWidgets(
    'a failed connect offers "How to connect" when the catalogue names the '
    'device, and it opens the setup screen',
    (tester) async {
      final specSpec = DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'Ember Mug',
        manufacturer: 'Ember',
        manufacturerStatus: 'active',
        protocol: 'ble',
        category: 'appliance',
        localNamePrefixes: const ['Ember'],
        localNames: const [],
        serviceUuids: const [],
        companyIds: Uint16List(0),
        macPrefixes: const [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: const [],
        lanProtocols: const [],
        services: const [],
        entities: const [],
      );
      final codec =
          FakeSpecCodec(
              spec: specSpec,
              scanMatches: (_) => [
                ScanMatch(
                  specIndex: 0,
                  deviceName: 'Ember Mug',
                  manufacturer: 'Ember',
                  category: 'appliance',
                  pictogram: null,
                  integration: null,
                  securityAdvisory: null,
                  confidence: MatchConfidence.strong,
                  matchedByNamePrefix: true,
                  matchedServiceUuids: const [],
                  matchedCompanyIds: Uint16List(0),
                  matchedMacPrefix: null,
                  matchedServiceTypes: const [],
                ),
              ],
            )
            ..setupInstructionsFor = (_) => const SetupInstructionsDto(
              notes: null,
              methods: [],
              factoryReset: null,
              rejoin: RejoinDto(
                inPlaceSupported: true,
                requiresFactoryReset: false,
                notes: 'Close the other client that is holding the connection.',
              ),
            );

      final fake = FakeBleService(connectError: StateError('out of range'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(fake),
            sharedPreferencesProvider.overrideWithValue(_prefs),
            numberRegistryProvider.overrideWith((ref) async => _registry),
            specCodecProvider.overrideWithValue(codec),
            deviceSpecsProvider.overrideWith(
              (ref) => {'ember.yaml': 'ember-yaml'},
            ),
          ],
          child: MaterialApp(home: DeviceScreen(device: _device)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Connection failed'), findsNWidgets(2));
      final howTo = find.text('How to connect');
      expect(howTo, findsOneWidget);

      await tester.tap(howTo);
      await tester.pumpAndSettle();

      expect(find.byType(SetupInstructionsScreen), findsOneWidget);
      expect(find.textContaining('Close the other client'), findsOneWidget);
    },
  );

  testWidgets('a failed connect hides "How to connect" when nothing matches', (
    tester,
  ) async {
    final codec = FakeSpecCodec(
      spec: DeviceSpecDto(
        nameMatchers: const [],
        platformFallbackTypes: const [],
        txtMatchGroups: const [],
        hiddenEntityNames: const [],
        deviceName: 'Unknown',
        manufacturer: 'Unknown',
        manufacturerStatus: 'active',
        protocol: 'ble',
        localNamePrefixes: const [],
        localNames: const [],
        serviceUuids: const [],
        companyIds: Uint16List(0),
        macPrefixes: const [],
        mdnsServiceTypes: const [],
        ssdpSearchTargets: const [],
        lanProtocols: const [],
        services: const [],
        entities: const [],
      ),
      scanMatches: (_) => const [],
    );

    final fake = FakeBleService(connectError: StateError('out of range'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(fake),
          sharedPreferencesProvider.overrideWithValue(_prefs),
          numberRegistryProvider.overrideWith((ref) async => _registry),
          specCodecProvider.overrideWithValue(codec),
          deviceSpecsProvider.overrideWith((ref) => {'x.yaml': 'x-yaml'}),
        ],
        child: MaterialApp(home: DeviceScreen(device: _device)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connection failed'), findsNWidgets(2));
    expect(find.text('How to connect'), findsNothing);
  });
  // ── Rabbit Air setup CTA ────────────────────────────────────────────────
  // An unprovisioned purifier advertises as "RabbitAirSetup": the device
  // screen leads with the way into the BLE setup flow. Which name that is, and
  // whether it is matched whole, comes from the catalogue — so these tests
  // install one, the same way the screen's users have one. A quiet
  // provisioning service keeps the pushed screen from touching the fake radio.
  group('Rabbit Air setup CTA', () {
    final catalogue = FakeSpecCodec(spec: _rabbitAirSpec)
      ..bleProvisioningProfilesResult = const [
        BleProvisioningProfileDto(
          specName: 'Rabbit Air Purifier',
          category: 'fan',
          advertisedName: 'RabbitAirSetup',
          exactName: false,
          serviceUuid: '366048ae-9f36-43cf-8004-010c0c9fa52e',
          writeCharacteristic: '53ef7d7d-c244-42bd-9064-a1569a521ca9',
          readCharacteristic: '53ef7d7d-c244-42bd-9064-a1569a521ca9',
          mtu: 515,
        ),
      ];
    final catalogueOverrides = [
      specCodecProvider.overrideWithValue(catalogue),
      deviceSpecsProvider.overrideWith((ref) => {'rabbit.yaml': 'r-yaml'}),
    ];
    final setupDevice = IoTDevice(
      id: '07',
      name: 'RabbitAirSetup-789A',
      rssi: -40,
      isConnectable: true,
      discoveredAt: DateTime(2026),
    );

    /// A provisioning service that answers begin() with silence: the CTA
    /// test asserts the way IN, not the conversation.
    RabbitAirProvisionService quietService() => _QuietProvisionService();

    testWidgets('a RabbitAirSetup device gets a Set up Wi-Fi card that opens '
        'the setup flow', (tester) async {
      final fake = FakeBleService(
        servicesToReturn: const [
          BleDiscoveredService(
            uuid: '0000180f-0000-1000-8000-00805f9b34fb',
            characteristics: [],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(fake),
            sharedPreferencesProvider.overrideWithValue(_prefs),
            numberRegistryProvider.overrideWith((ref) async => _registry),
            rabbitAirProvisionServiceProvider.overrideWithValue(quietService()),
            ...catalogueOverrides,
          ],
          child: MaterialApp(home: DeviceScreen(device: setupDevice)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Finish setting up this purifier'), findsOneWidget);

      await tester.tap(find.text('Set up Wi-Fi'));
      // No pumpAndSettle: the pushed screen is mid-conversation with the
      // purifier, a spinner state that never settles by design.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Set up a Rabbit Air purifier'), findsOneWidget);
      // A preselected device skips the intro and the scan.
      expect(find.text('Find the purifier'), findsNothing);
    });

    testWidgets('a provisioned purifier (plain "RabbitAir") gets no card', (
      tester,
    ) async {
      final provisioned = IoTDevice(
        id: '08',
        name: 'RabbitAir',
        rssi: -40,
        isConnectable: true,
        discoveredAt: DateTime(2026),
      );
      final fake = FakeBleService(
        servicesToReturn: const [
          BleDiscoveredService(
            uuid: '0000180f-0000-1000-8000-00805f9b34fb',
            characteristics: [],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bleServiceProvider.overrideWithValue(fake),
            sharedPreferencesProvider.overrideWithValue(_prefs),
            numberRegistryProvider.overrideWith((ref) async => _registry),
            rabbitAirProvisionServiceProvider.overrideWithValue(quietService()),
            ...catalogueOverrides,
          ],
          child: MaterialApp(home: DeviceScreen(device: provisioned)),
        ),
      );
      await tester.pumpAndSettle();

      // The catalogue IS installed here — a plain "RabbitAir" is simply not a
      // setup-mode name, which is the distinction under test.
      expect(find.text('Finish setting up this purifier'), findsNothing);
      expect(find.text('Set up Wi-Fi'), findsNothing);
    });
  });
  // F-016 / F-018: the full-screen connecting and failed states were bare
  // centred Columns with no SafeArea. In landscape (declared for iPhone) the
  // body is ~300 pt tall and those stacks need ~400, so Retry and "Try to
  // find device" were pushed off-screen; at an accessibility text size the
  // same happened in portrait; and the padding sat under the notch.
  group('small surfaces', () {
    Widget wrapAt(
      FakeBleService fake, {
      EdgeInsets padding = EdgeInsets.zero,
      double textScale = 1.0,
    }) => ProviderScope(
      overrides: [
        bleServiceProvider.overrideWithValue(fake),
        sharedPreferencesProvider.overrideWithValue(_prefs),
        numberRegistryProvider.overrideWith((ref) async => _registry),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: padding,
              textScaler: TextScaler.linear(textScale),
            ),
            child: DeviceScreen(device: _device),
          ),
        ),
      ),
    );

    void surface(WidgetTester tester, Size size) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }

    const landscape = Size(667, 375);
    const portrait = Size(375, 667);

    // The gate is never released, so the screen stays on its connecting
    // state for the whole test instead of racing the fake's instant connect.
    testWidgets('the connecting state does not overflow in landscape', (
      tester,
    ) async {
      surface(tester, landscape);
      await tester.pumpWidget(
        wrapAt(FakeBleService(connectGate: Completer<void>())),
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Connecting...'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the connecting steps do not overflow at 3x text', (
      tester,
    ) async {
      surface(tester, portrait);
      await tester.pumpWidget(
        wrapAt(FakeBleService(connectGate: Completer<void>()), textScale: 3.0),
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Reading device features'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the failed state scrolls in landscape, keeping every action '
        'reachable', (tester) async {
      surface(tester, landscape);
      await tester.pumpWidget(
        wrapAt(FakeBleService(connectError: StateError('out of range'))),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Find device'), findsOneWidget);
      // The quietest action sits at the bottom; scrolling to it must work,
      // and tapping Retry afterwards must still land.
      await tester.ensureVisible(find.text('Find device'));
      await tester.pump();
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('the failed state does not overflow at 3x text in portrait', (
      tester,
    ) async {
      surface(tester, portrait);
      await tester.pumpWidget(
        wrapAt(
          FakeBleService(connectError: StateError('out of range')),
          textScale: 3.0,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Find device'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the body is inset from the notch side and the home '
        'indicator', (tester) async {
      surface(tester, landscape);
      await tester.pumpWidget(
        wrapAt(
          FakeBleService(connectError: StateError('out of range')),
          padding: const EdgeInsets.only(left: 59, bottom: 34),
        ),
      );
      await tester.pumpAndSettle();

      final body = tester.getRect(find.byType(SingleChildScrollView));
      // Centred within the 608 pt right of the notch inset, not the full
      // 667 — which is where it sat without the SafeArea.
      expect(body.center.dx, closeTo(59 + (667 - 59) / 2, 1));
      // And it stops above the home indicator rather than running under it.
      expect(body.bottom, closeTo(375 - 34, 1));
    });
  });

  group('screenshot review', () {
    const battery = BleDiscoveredService(
      uuid: '0000180f-0000-1000-8000-00805f9b34fb',
      characteristics: [],
    );

    Color dotColor(WidgetTester tester) =>
        ((tester
                    .widget<Container>(
                      find.byKey(const ValueKey('connection-status-dot')),
                    )
                    .decoration
                as BoxDecoration?)
            ?.color)!;

    ColorScheme schemeOf(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(Scaffold))).colorScheme;

    testWidgets('the connected header scrolls with the controls', (
      tester,
    ) async {
      // Pinned above the list it held a third of a phone screen and hid the
      // readings under it; as the list's first item it scrolls away.
      await tester.pumpWidget(
        _wrap(FakeBleService(servicesToReturn: const [battery])),
      );
      await tester.pumpAndSettle();

      for (final label in ['Find device', 'Disconnect']) {
        expect(
          find.ancestor(of: find.text(label), matching: find.byType(ListView)),
          findsOneWidget,
          reason: '$label is in the scrolling list',
        );
      }
    });

    testWidgets('connected actions keep whole labels and stack when narrow', (
      tester,
    ) async {
      Future<void> pump(double width, double scale) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _wrap(
            FakeBleService(servicesToReturn: const [battery]),
            textScale: scale,
          ),
        );
        await tester.pumpAndSettle();
      }

      int lines(String label) => tester
          .renderObject<RenderParagraph>(find.text(label))
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: label.length),
          )
          .map((box) => box.top)
          .toSet()
          .length;

      await pump(390, 1);
      expect(
        tester.getCenter(find.text('Find device')).dy,
        closeTo(tester.getCenter(find.text('Disconnect')).dy, 0.1),
      );

      await pump(320, 1.3);
      expect(
        tester.getRect(find.text('Disconnect')).top,
        greaterThan(tester.getRect(find.text('Find device')).top),
      );
      for (final label in ['Find device', 'Disconnect']) {
        expect(lines(label), 1, reason: label);
      }
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(
                of: find.text('Find device'),
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.ancestor(
                of: find.text('Disconnect'),
                matching: find.byType(OutlinedButton),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('identity labels meet contrast in both themes', (tester) async {
      double contrast(Color foreground, Color background) {
        final composited = Color.alphaBlend(foreground, background);
        final a = composited.computeLuminance();
        final b = background.computeLuminance();
        return (a > b ? a + 0.05 : b + 0.05) / (a > b ? b + 0.05 : a + 0.05);
      }

      final addressed = IoTDevice(
        id: 'B8:94:D9:11:22:33',
        name: 'ACME_A',
        rssi: -40,
        isConnectable: true,
        discoveredAt: DateTime(2026),
      );
      for (final theme in [
        LiberatedBreadTheme.light,
        LiberatedBreadTheme.dark,
      ]) {
        await tester.pumpWidget(
          _wrap(
            FakeBleService(servicesToReturn: const [battery]),
            device: addressed,
            theme: theme,
          ),
        );
        await tester.pumpAndSettle();
        final foreground = tester
            .widget<Text>(find.text('Address'))
            .style!
            .color!;
        final decoration = tester
            .widgetList<Container>(
              find.ancestor(
                of: find.text('Address'),
                matching: find.byType(Container),
              ),
            )
            .map((container) => container.decoration)
            .whereType<BoxDecoration>()
            .firstWhere((decoration) => decoration.color != null);
        expect(
          contrast(foreground, decoration.color!),
          greaterThanOrEqualTo(4.5),
          reason: theme.brightness.toString(),
        );
      }
    });

    testWidgets('the app-bar status dot is coloured by state', (tester) async {
      final conn = StreamController<BleConnectionState>.broadcast();
      addTearDown(conn.close);
      await tester.pumpWidget(
        _wrap(
          FakeBleService(
            servicesToReturn: const [battery],
            connectionStateStream: conn.stream,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scheme = schemeOf(tester);
      expect(dotColor(tester), scheme.secondary);

      conn.add(BleConnectionState.disconnected);
      await tester.pumpAndSettle();
      expect(dotColor(tester), scheme.outline);
    });

    testWidgets('a failed connect gets the error-coloured dot', (tester) async {
      await tester.pumpWidget(
        _wrap(FakeBleService(connectError: StateError('out of range'))),
      );
      await tester.pumpAndSettle();
      expect(dotColor(tester), schemeOf(tester).error);
    });

    testWidgets('"Device disconnected" sits on a neutral disc', (tester) async {
      await tester.pumpWidget(
        _wrap(FakeBleService(discoverError: const BleLinkDroppedException())),
      );
      await tester.pumpAndSettle();

      final disc = tester.widget<Container>(
        find
            .ancestor(
              of: find.byIcon(Icons.bluetooth_disabled),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(
        (disc.decoration! as BoxDecoration).color,
        schemeOf(tester).surfaceContainerHighest,
      );
    });

    testWidgets('the finished pairing step says Connected, and discovery is '
        'named for the user', (tester) async {
      final gate = Completer<void>();
      await tester.pumpWidget(_wrap(FakeBleService(discoverGate: gate)));
      await tester.pump();
      await tester.pump();

      expect(find.text('Connecting'), findsNothing);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.textContaining('services'), findsNothing);
      // Named once, by the active step: not again as the headline, and not
      // a second time in the app bar's status line either.
      expect(find.text('Almost there...'), findsOneWidget);
      expect(find.textContaining('Reading device features'), findsOneWidget);
      expect(find.text('Setting up'), findsOneWidget);
      // The step icons share one left edge rather than each row centring
      // on its own text's length.
      expect(
        tester.getTopLeft(find.byIcon(Icons.check_circle)).dx,
        tester.getTopLeft(find.byType(CircularProgressIndicator)).dx,
      );

      gate.complete();
      await tester.pumpAndSettle();
    });
  });

  group('anonymous scan-row titles against the real catalogue matcher', () {
    late final bool rustReady;

    setUpAll(() async {
      rustReady = await initHostRustLib();
    });

    testWidgets('a possible match keeps the registry title', (tester) async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final device = IoTDevice(
        id: 'A4:C1:38:11:22:04',
        name: '',
        rssi: -78,
        isConnectable: true,
        discoveredAt: DateTime(2026),
      );
      await tester.pumpWidget(
        _wrap(
          FakeBleService(),
          device: device,
          overrides: [
            specCodecProvider.overrideWithValue(RealSpecCodec()),
            deviceSpecsProvider.overrideWith((ref) async {
              return {
                _goveeSpecAsset: await rootBundle.loadString(_goveeSpecAsset),
              };
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Device with a Telink radio'), findsOneWidget);
      expect(find.text('Unknown (${device.id})'), findsNothing);
    });

    testWidgets('registry identity needs no catalogue guess', (tester) async {
      if (!rustReady) {
        markTestSkipped('Rust lib not loaded');
        return;
      }
      final device = IoTDevice(
        id: 'B8:94:D9:11:22:04',
        name: '',
        rssi: -78,
        isConnectable: true,
        discoveredAt: DateTime(2026),
      );
      await tester.pumpWidget(
        _wrap(
          FakeBleService(),
          device: device,
          overrides: [
            specCodecProvider.overrideWithValue(RealSpecCodec()),
            deviceSpecsProvider.overrideWith((ref) async {
              return {
                _goveeSpecAsset: await rootBundle.loadString(_goveeSpecAsset),
              };
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Device with a Texas Instruments radio'),
        findsOneWidget,
      );
      expect(find.text('Unknown (${device.id})'), findsNothing);
    });
  });
}

/// The one catalogue entry the setup-CTA tests need: a spec that declares the
/// Rabbit Air provisioning handler, so the profile above joins to it.
final _rabbitAirSpec = DeviceSpecDto(
  nameMatchers: const [],
  platformFallbackTypes: const [],
  txtMatchGroups: const [],
  hiddenEntityNames: const [],
  deviceName: 'Rabbit Air Purifier',
  manufacturer: 'Rabbit Air',
  manufacturerStatus: 'active',
  protocol: 'wifi',
  category: 'fan',
  protocolHandler: 'rabbit_air_lan',
  localNamePrefixes: const [],
  localNames: const [],
  serviceUuids: const [],
  companyIds: Uint16List(0),
  macPrefixes: const [],
  mdnsServiceTypes: const [],
  ssdpSearchTargets: const [],
  lanProtocols: const [],
  defaultPort: null,
  entities: const <EntityDto>[],
  services: const [],
);

/// The provisioning service the CTA tests install: records nothing, answers
/// begin() with a held "connecting" state, never touches the radio.
class _QuietProvisionService extends RabbitAirProvisionService {
  _QuietProvisionService()
    : super(
        codec: FakeSpecCodec(),
        keyStore: RabbitAirKeyStore(InMemorySettingsStore()),
        linkFactory: () => throw UnimplementedError('no link in this fake'),
      );

  @override
  Future<void> begin(String deviceId) async {
    emit(const RabbitAirProvisionState(RabbitAirProvisionStep.connecting));
  }

  @override
  Future<void> join({
    required String ssid,
    required String passphrase,
    required int security,
  }) async {}
}

/// A [FakeBleService] whose [disconnect] waits for [release], so a test can
/// land a second tap while the first teardown is still in flight — the only
/// window in which the screen's `_leaving` latch has anything to do.
class _GatedDisconnectFakeBleService extends FakeBleService {
  Completer<void>? _gate = Completer<void>();

  _GatedDisconnectFakeBleService({super.servicesToReturn});

  void release() {
    _gate?.complete();
    _gate = null;
  }

  @override
  Future<void> disconnect(String deviceId) async {
    await _gate?.future;
    return super.disconnect(deviceId);
  }
}
