// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:math';
import 'package:flutter/services.dart' show rootBundle;
import '../core/constants.dart';
import '../core/hex.dart';
import '../core/stop_signal.dart';
import '../models/ble_discovered_service.dart';
import '../models/iot_device.dart';
import '../src/rust/api/mock_api.dart' as rust;
import '../src/rust/frb_generated.dart' show RustLib;
import 'ble_service.dart';

/// Mock device definition for demo mode.
///
/// A mock device is a name, a signal strength, and the spec it pretends to be.
/// Its GATT tree is derived from that spec rather than written out here, so
/// demoing another device is a one-line catalogue entry — the same "the spec is
/// the source of truth" rule the app follows for real hardware.
class _MockDeviceDef {
  final String id;
  final String name;
  final int rssi;

  /// Asset path of the spec this device advertises.
  final String specAsset;

  /// Which of the spec's `device.variants` this is, where the spec covers a
  /// family: the device then has that model's services and not its siblings'.
  final String? model;

  /// GATT tree used when the spec cannot be parsed — i.e. when the native
  /// library isn't loaded, as in plain unit tests.
  final List<BleDiscoveredService> fallbackServices;

  /// Service UUIDs this device pretends to advertise. Separate from
  /// [fallbackServices]: an advertisement is 31 bytes and rarely carries the
  /// whole GATT tree, and the difference is exactly what the scan-time matcher
  /// has to work with.
  final List<String> serviceUuids;

  /// Company IDs this device pretends to advertise under.
  final List<int> companyIds;

  const _MockDeviceDef({
    required this.id,
    required this.name,
    required this.rssi,
    required this.specAsset,
    this.model,
    this.fallbackServices = const [],
    this.serviceUuids = const [],
    this.companyIds = const [],
  });
}

// Service definitions shared by all mock devices. Keep this in sync with
// vendor/protocol-specs/device-specs/examples/example-bulb.yaml.
const _controlService = BleDiscoveredService(
  uuid: '0000fff0-0000-1000-8000-00805f9b34fb',
  characteristics: [
    BleDiscoveredCharacteristic(
      uuid: '0000fff1-0000-1000-8000-00805f9b34fb',
      canRead: false,
      canWrite: true,
      // Matches typical BLE control chars (write-without-response only) and
      // keeps the write-mode invariant: a writable char supports >=1 mode.
      canWriteWithoutResponse: true,
      canNotify: false,
    ),
    BleDiscoveredCharacteristic(
      uuid: '0000fff2-0000-1000-8000-00805f9b34fb',
      canRead: true,
      canWrite: false,
      canNotify: true,
    ),
  ],
);

const _batteryService = BleDiscoveredService(
  uuid: '0000180f-0000-1000-8000-00805f9b34fb',
  characteristics: [
    BleDiscoveredCharacteristic(
      uuid: '00002a19-0000-1000-8000-00805f9b34fb',
      canRead: true,
      canWrite: false,
      canNotify: true,
    ),
  ],
);

/// One characteristic of one device, however a caller spells its UUIDs.
typedef _CharacteristicKey = (String deviceId, String service, String uuid);

/// A characteristic that is sending notifications, and to whom.
class _Feed {
  final Timer timer;
  final Set<StreamController<List<int>>> listeners = {};
  _Feed(this.timer);
}

/// Mock BLE service — transport simulation for demo mode.
///
/// It behaves as RealBleService does towards whoever uses it: a device that is
/// not connected answers nothing, one that does not have what it is asked for
/// says so, and everyone subscribed to a characteristic is given the same
/// notification. test/helpers/ble_service_contract.dart holds both to that, so
/// a screen that works in the demo is one that works on a device.
///
/// Transport plumbing (scan/connect/notify) is pure Dart. Byte-level logic
/// (a device's services, its readings, what was written to it) is the Rust
/// `mock_api`, via flutter_rust_bridge, when the native library is loaded.
/// If [RustLib] isn't initialized — e.g. when the Rust library isn't bundled
/// into the APK or when a unit test skips `RustLib.init()` — a small Dart
/// table stands in for it, and only then: an error from the library is one,
/// and is not covered up with made-up values.
///
/// Enabled at runtime via `--dart-define=LIBERATED_BREAD_MOCK=true`.
class MockBleService implements BleService, BleConnectCanceller {
  /// Loads a spec YAML by asset path. Overridable for tests, which run without
  /// an asset bundle; defaults to `rootBundle`.
  final Future<String> Function(String asset) _loadAsset;

  /// What every pretend delay is multiplied by: 1 for the pace of a real
  /// device, and less for a test with no use for the wait.
  final double _pace;

  /// Parsed-once spec text, keyed by asset path.
  final Map<String, String> _specCache = {};

  /// Derived-once GATT tree, keyed by device. Deriving means an FFI parse,
  /// and every read looks its characteristic up here.
  final Map<String, List<BleDiscoveredService>> _servicesCache = {};

  final _random = Random(42);

  /// The scans in progress, for [stopScan] to end.
  final Set<StopSignal> _scans = {};

  /// The connections being made, for [cancelConnect] to call off.
  final Map<String, Set<StopSignal>> _connecting = {};

  /// Connection claims per device, mirroring RealBleService: overlapping
  /// owners (device screen + group run) share one link, and only the last
  /// release drops it.
  final Map<String, int> _connected = {};
  final Map<String, Map<String, List<int>>> _writtenValues = {};
  final Map<String, StreamController<BleConnectionState>> _connectionStreams =
      {};

  /// Every subscription somebody still holds, for [dispose] to end.
  final Set<StreamController<List<int>>> _subscriptions = {};

  /// The characteristics sending notifications over a connection that is up.
  final Map<_CharacteristicKey, _Feed> _feeds = {};

  /// What [recentNotifications] gives, for the connections that are up.
  final Map<_CharacteristicKey, List<List<int>>> _recent = {};
  static const int _recentCap = 16;

  /// [loadSpec] is a legacy convenience for tests that only care about the
  /// bulb: it supplies that one spec's text regardless of asset path.
  MockBleService({
    Future<String> Function()? loadSpec,
    Future<String> Function(String asset)? loadAsset,
    this._pace = 1,
  }) : _loadAsset =
           loadAsset ??
           (loadSpec == null ? rootBundle.loadString : ((_) => loadSpec()));

  Future<void> _pause(Duration real) => Future<void>.delayed(real * _pace);

  Future<String> _specForAsset(String asset) async =>
      _specCache[asset] ??= await _loadAsset(asset);

  _MockDeviceDef _defFor(String deviceId) => _mockDevices.firstWhere(
    (d) => d.id == deviceId,
    orElse: () => throw StateError('Unknown mock device: $deviceId'),
  );

  bool _isConnected(String deviceId) => (_connected[deviceId] ?? 0) > 0;

  /// Nothing answers over a connection that is not there.
  void _requireLink(String deviceId) {
    if (!_isConnected(deviceId)) throw const BleLinkDroppedException();
  }

  /// True once `RustLib.init()` has successfully loaded the native library.
  /// Exposed as a static so tests and the provider can check initialization.
  static bool get rustAvailable {
    try {
      // ignore: invalid_use_of_internal_member
      return RustLib.instance.initialized;
    } catch (_) {
      return false;
    }
  }

  static const _bulbSpec =
      'vendor/protocol-specs/device-specs/examples/example-bulb.yaml';

  // The four entries deliberately advertise different things, so demo mode
  // exercises every rung of the scan-time confidence ladder rather than only
  // the easy one. See MatchConfidence in the Rust api.
  static const List<_MockDeviceDef> _mockDevices = [
    // Advertises its service UUID: the strongest pre-connect signal there is.
    _MockDeviceDef(
      id: 'AA:BB:CC:DD:EE:01',
      name: 'ACME_Living_Room',
      rssi: -45,
      specAsset: _bulbSpec,
      fallbackServices: [_controlService, _batteryService],
      serviceUuids: ['0000fff0-0000-1000-8000-00805f9b34fb'],
    ),
    // Same product, but advertising nothing except its name — the common case
    // for a device whose advertisement is already full.
    _MockDeviceDef(
      id: 'AA:BB:CC:DD:EE:02',
      name: 'ACME_Bedroom',
      rssi: -62,
      specAsset: _bulbSpec,
      fallbackServices: [_controlService, _batteryService],
    ),
    // A second, unrelated spec from the vendored catalogue. Nothing about this
    // device is written into the app: its services, characteristics and six
    // readings all come out of the YAML, which is the point — it is the same
    // path a real Airthings would take, minus the radio. It is recognised by
    // its manufacturer-data company ID, which is what the real spec declares.
    _MockDeviceDef(
      id: 'AA:BB:CC:DD:EE:03',
      name: 'Airthings Wave Plus',
      rssi: -58,
      specAsset:
          'vendor/protocol-specs/device-specs/devices/airthings-wave-family.yaml',
      model: 'Wave Plus',
      companyIds: [820],
    ),
    // Nameless, silent, and identifiable only by its address. Present because
    // this is the case the scan list used to bury: an unhelpfully anonymous
    // device that is nonetheless worth a second look.
    //
    // The last nibble is load-bearing. C4:7C:8D is an IEEE Registration
    // Authority block subdivided among fifteen unrelated companies, and only
    // C4:7C:8D:6 is HHCC Plant Technology's — the OEM behind the HHCCJCY01
    // model number. An address ending anywhere else in the block resolves to
    // someone else entirely (…:1 is LYNX Innovation), which titled the demo
    // row with one company while badging it with another.
    _MockDeviceDef(
      id: 'C4:7C:8D:61:22:04',
      name: '',
      rssi: -78,
      specAsset:
          'vendor/protocol-specs/device-specs/devices/xiaomi-miflora.yaml',
    ),
  ];

  // Dart fallback defaults used when the Rust library is unavailable.
  // These intentionally match `rust/src/mock/simulator.rs` output for the
  // example-bulb spec so both code paths produce the same bytes.
  /// Keys are run through [normalizeUuid] so they match however a lookup
  /// spells the UUID (the specs' 128-bit form here, a stack's short form
  /// elsewhere); the literals stay in the readable full form.
  static final Map<String, List<int>> _defaults = {
    // power=on, brightness=80, r=255, g=180, b=50
    '0000fff2-0000-1000-8000-00805f9b34fb': [1, 80, 255, 180, 50],
    // battery=85%
    '00002a19-0000-1000-8000-00805f9b34fb': [85],
  }.map((uuid, value) => MapEntry(normalizeUuid(uuid), value));

  @override
  Future<bool> requestPermissions() async => true;

  /// The one mock device that stops advertising after it is first seen.
  ///
  /// Demo mode is where the scan screen's states get looked at, and "this
  /// device has gone quiet" is one of them. Rather than paint a fake warning,
  /// the anonymous device simply stops broadcasting once a continuous scan has
  /// found it — the same thing a real device does when it is carried out of
  /// range — and the screen reaches the stale state the honest way.
  static const _goesQuietId = 'C4:7C:8D:61:22:04';

  /// How often a continuous mock scan re-advertises a device that is still
  /// present, standing in for the real radio's advertisement interval. Well
  /// inside `DeviceManager.staleAfter`, so devices that are still there stay
  /// looking that way.
  static const _mockAdvertiseInterval = Duration(seconds: 3);

  /// Whether the simulator has been reset for this service instance.
  ///
  /// See the note in [_advertise]: reset once, not once per scan.
  bool _mockStateReset = false;

  // [intensity] is accepted and ignored: the pretend radio has no duty cycle
  // to trade against, so demo mode behaves identically either way.
  @override
  Stream<IoTDevice> scan({
    Duration? timeout = const Duration(
      seconds: AppConstants.defaultScanDuration,
    ),
    ScanIntensity intensity = ScanIntensity.active,
  }) {
    final stop = StopSignal();
    final found = StreamController<IoTDevice>(onCancel: stop.stop);
    found.onListen = () async {
      _scans.add(stop);
      try {
        await _advertise(found, stop, timeout);
      } finally {
        _scans.remove(stop);
        unawaited(found.close());
      }
    };
    return found.stream;
  }

  /// Put every device on air, into [found], until [stop] or for [timeout].
  Future<void> _advertise(
    Sink<IoTDevice> found,
    StopSignal stop,
    Duration? timeout,
  ) async {
    // R-018: mock state is reset when demo mode STARTS, not on every scan.
    //
    // A scan used to wipe everything the user had written — a bulb they had
    // turned on, a setpoint they had moved — and the scan screen now starts
    // scans routinely: on the burst downshift, on resume, on coming back
    // from a device screen. So a demo user turned a light on, went back, and
    // found it off again, which reads as the app failing to send rather than
    // as the simulator being reset underneath them. A fresh run still starts
    // clean, because the flag lives with this instance.
    if (rustAvailable && !_mockStateReset) {
      _mockStateReset = true;
      await rust.mockReset();
    }
    IoTDevice advertise(_MockDeviceDef device) => IoTDevice(
      id: device.id,
      name: device.name,
      rssi: device.rssi + _random.nextInt(10) - 5,
      isConnectable: true,
      discoveredAt: DateTime.now(),
      serviceUuids: device.serviceUuids,
      companyIds: device.companyIds,
    );

    for (final device in _mockDevices) {
      if (await stop.sleep(const Duration(milliseconds: 400) * _pace)) return;
      found.add(advertise(device));
    }
    if (timeout != null) {
      // Duration division, not `inSeconds ~/ 3`, which truncates to zero for
      // sub-3-second timeouts.
      await stop.sleep(timeout ~/ 3 * _pace);
      return;
    }
    // Continuous: keep advertising until the consumer cancels or stops it,
    // exactly as the real service does. Without this, demo mode would show
    // every device ageing into the stale state a minute after launch.
    final live = _mockDevices.where((d) => d.id != _goesQuietId).toList();
    while (!await stop.sleep(_mockAdvertiseInterval * _pace)) {
      for (final device in live) {
        found.add(advertise(device));
      }
    }
  }

  @override
  Future<void> stopScan() async {
    for (final scan in _scans.toList()) {
      scan.stop();
    }
  }

  // The pretend radio is always on: demo mode has no quick-settings toggle to
  // recover from, so a single closing `true` satisfies the replay contract.
  @override
  Stream<bool> adapterReady() => Stream.value(true);

  @override
  Future<void> connect(String deviceId) async {
    final calledOff = StopSignal();
    final attempts = _connecting[deviceId] ??= {};
    attempts.add(calledOff);
    try {
      if (await calledOff.sleep(const Duration(milliseconds: 500) * _pace)) {
        throw BleConnectCancelledException(deviceId);
      }
    } finally {
      attempts.remove(calledOff);
    }
    _defFor(deviceId); // Throws for a device that is not there to answer.
    final claims = _connected[deviceId] ?? 0;
    _connected[deviceId] = claims + 1;
    if (claims == 0) {
      _connectionStream(deviceId).add(BleConnectionState.connected);
    }
  }

  @override
  Future<void> cancelConnect(String deviceId) async {
    final attempts = _connecting[deviceId];
    if (_isConnected(deviceId) || attempts == null) return;
    if (attempts.length == 1) attempts.single.stop();
  }

  @override
  Future<void> disconnect(String deviceId) async {
    final claims = _connected[deviceId] ?? 0;
    if (claims > 1) {
      _connected[deviceId] = claims - 1;
      return;
    }
    if (_connected.remove(deviceId) == null) return;
    // What was sent over this connection ends with it. Whoever subscribed
    // simply hears nothing more, as on a real one.
    _feeds.removeWhere((key, feed) {
      final (id, _, _) = key;
      if (id == deviceId) feed.timer.cancel();
      return id == deviceId;
    });
    _recent.removeWhere((key, _) => key.$1 == deviceId);
    _connectionStream(deviceId).add(BleConnectionState.disconnected);
  }

  /// How the connection stands, to whoever asks, and then every change to it.
  @override
  Stream<BleConnectionState> connectionState(String deviceId) =>
      Stream.multi((states) {
        states.add(
          _isConnected(deviceId)
              ? BleConnectionState.connected
              : BleConnectionState.disconnected,
        );
        final changes = _connectionStream(
          deviceId,
        ).stream.listen(states.add, onDone: states.close);
        states.onCancel = changes.cancel;
      }, isBroadcast: true);

  StreamController<BleConnectionState> _connectionStream(String deviceId) {
    return _connectionStreams.putIfAbsent(
      deviceId,
      () => StreamController<BleConnectionState>.broadcast(),
    );
  }

  /// Release resources held by this mock service. Ends every scan, stops
  /// every timer, closes every per-device connection-state controller and
  /// subscription, and drops connection state so nothing keeps "notifying" a
  /// discarded service. Safe to call more than once.
  Future<void> dispose() async {
    await stopScan();
    _connected.clear();
    for (final feed in _feeds.values) {
      feed.timer.cancel();
    }
    _feeds.clear();
    _recent.clear();
    final subscriptions = _subscriptions.toList();
    _subscriptions.clear();
    for (final controller in subscriptions) {
      // Not awaited: a single-subscription controller's close() future only
      // completes once a listener has received the done event, so awaiting a
      // never-listened subscription would hang dispose.
      if (!controller.isClosed) unawaited(controller.close());
    }
    final controllers = _connectionStreams.values.toList();
    _connectionStreams.clear();
    for (final controller in controllers) {
      if (!controller.isClosed) await controller.close();
    }
  }

  @override
  Future<List<BleDiscoveredService>> discoverServices(String deviceId) async {
    await _pause(const Duration(milliseconds: 200));
    _requireLink(deviceId);
    return _servicesOf(_defFor(deviceId));
  }

  Future<List<BleDiscoveredService>> _servicesOf(_MockDeviceDef device) async {
    if (!rustAvailable) return device.fallbackServices;
    return _servicesCache[device.id] ??= [
      for (final service in await rust.mockServices(
        specYaml: await _specForAsset(device.specAsset),
        model: device.model,
      ))
        BleDiscoveredService(
          uuid: service.uuid,
          characteristics: [
            for (final char in service.characteristics)
              BleDiscoveredCharacteristic(
                uuid: char.uuid,
                canRead: char.canRead,
                canWrite: char.canWrite,
                // A spec says a characteristic is writable without saying
                // which write mode, and the model requires a writable
                // characteristic to declare at least one. Write-without-
                // response is the common BLE control case.
                canWriteWithoutResponse: char.canWrite,
                canNotify: char.canNotify,
              ),
          ],
        ),
    ];
  }

  /// The characteristic a caller means, over a connection that is up. Its own
  /// UUID is then spelled as the spec spells it.
  Future<BleDiscoveredCharacteristic> _find(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) async {
    _requireLink(deviceId);
    final inService = normalizeUuid(serviceUuid);
    final wanted = normalizeUuid(charUuid);
    for (final service in await _servicesOf(_defFor(deviceId))) {
      if (normalizeUuid(service.uuid) != inService) continue;
      for (final char in service.characteristics) {
        if (normalizeUuid(char.uuid) == wanted) return char;
      }
    }
    throw StateError('Characteristic $charUuid not found');
  }

  @override
  Future<List<int>> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) async {
    await _pause(const Duration(milliseconds: 50));
    final char = await _find(deviceId, serviceUuid, charUuid);
    if (!char.canRead) {
      throw StateError('Characteristic $charUuid cannot be read');
    }
    return _valueOf(deviceId, char.uuid);
  }

  /// What a characteristic the device has would read as now.
  Future<List<int>> _valueOf(String deviceId, String charUuid) async {
    if (!rustAvailable) {
      final key = normalizeUuid(charUuid);
      return List.of(
        _writtenValues[deviceId]?[key] ?? _defaults[key] ?? const [0],
      );
    }
    final bytes = await rust.mockReadCharacteristic(
      deviceId: deviceId,
      charUuid: charUuid,
      specYaml: await _specForAsset(_defFor(deviceId).specAsset),
    );
    return bytes.toList();
  }

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) async {
    await _pause(const Duration(milliseconds: 50));
    final char = await _find(deviceId, serviceUuid, charUuid);
    if (!char.canWrite) {
      throw StateError('Characteristic $charUuid cannot be written');
    }
    if (rustAvailable) {
      await rust.mockWriteCharacteristic(
        deviceId: deviceId,
        charUuid: char.uuid,
        value: value,
      );
      return;
    }
    final key = normalizeUuid(char.uuid);
    final writes = _writtenValues.putIfAbsent(deviceId, () => {});
    writes[key] = List.of(value);
    // The bulb's status follows its commands, as in the Rust simulator: a
    // status poll that ignored them showed a demo user's Off as not sent.
    if (key == _bulbCommandKey) {
      final status = List<int>.of(
        writes[_bulbStatusKey] ?? _defaults[_bulbStatusKey]!,
      );
      switch (value) {
        case [0x01, final power]:
          status[0] = power;
        case [0x02, final brightness]:
          status[1] = brightness;
        case [0x03, final r, final g, final b]:
          status.setRange(2, 5, [r, g, b]);
      }
      writes[_bulbStatusKey] = status;
    }
  }

  /// The example bulb's Command and Status characteristics (example-bulb.yaml):
  /// `01 pp` power, `02 bb` brightness, `03 rr gg bb` colour on the first, and
  /// power, brightness, r, g, b at offsets 0..5 of the second.
  static final _bulbCommandKey = normalizeUuid(
    '0000fff1-0000-1000-8000-00805f9b34fb',
  );
  static final _bulbStatusKey = normalizeUuid(
    '0000fff2-0000-1000-8000-00805f9b34fb',
  );

  @override
  Future<int> mtu(String deviceId) async {
    // Demo mode pretends to be a modern link (the fbp Android default request
    // is 512) so bulk features like image upload exercise their chunking at a
    // realistic size instead of the 23-byte floor, which is all there is
    // until a connection has negotiated more.
    return _isConnected(deviceId) ? 512 : 23;
  }

  /// Reads served so far, per device. Drives the simulated wander from a
  /// counter rather than the wall clock: `DateTime.now()` is not the widget
  /// tests' fake clock, so a clock-driven value would be unassertable and
  /// flaky, and it would make demo output differ run to run.
  final Map<String, int> _rssiReadCounts = {};

  /// Deterministic jitter, kept off the shared [_random] so reading RSSI
  /// cannot shift the scan results drawn from that seeded stream.
  final _rssiRandom = Random(1337);

  @override
  Future<int> readRssi(String deviceId) async {
    await _pause(const Duration(milliseconds: 80));
    if (!_isConnected(deviceId)) {
      throw StateError('Not connected to $deviceId');
    }
    // A slow approach/retreat cycle (16 reads per period, ±9 dBm) plus
    // per-read jitter, so the Find Device view demonstrably reacts in demo
    // mode instead of pinning to one value.
    final reads = _rssiReadCounts.update(
      deviceId,
      (n) => n + 1,
      ifAbsent: () => 0,
    );
    final base = _defFor(deviceId).rssi;
    final phase = reads / 16 * 2 * pi;
    return (base + sin(phase) * 9).round() + _rssiRandom.nextInt(5) - 2;
  }

  @override
  Stream<List<int>> subscribeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) {
    final key = _keyOf(deviceId, serviceUuid, charUuid);
    final ready = Completer<void>();
    final told = StreamController<List<int>>();
    var cancelled = false;
    told.onListen = () async {
      try {
        final char = await _find(deviceId, serviceUuid, charUuid);
        if (!char.canNotify) {
          throw StateError('Characteristic $charUuid does not notify');
        }
        if (!cancelled) _feedOf(key, char.uuid).listeners.add(told);
      } catch (error) {
        told.addError(error);
        unawaited(told.close());
      }
      if (!ready.isCompleted) ready.complete();
    };
    told.onCancel = () {
      cancelled = true;
      _subscriptions.remove(told);
      final feed = _feeds[key];
      if (feed != null && feed.listeners.remove(told)) {
        // The last one out stops the device sending.
        if (feed.listeners.isEmpty) _feeds.remove(key)?.timer.cancel();
      }
      if (!ready.isCompleted) ready.complete();
    };
    _subscriptions.add(told);
    return BleReadyNotificationStream(told.stream, ready.future);
  }

  _CharacteristicKey _keyOf(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => (deviceId, normalizeUuid(serviceUuid), normalizeUuid(charUuid));

  /// Have [charUuid] send its value every so often, to everyone subscribed to
  /// it: one value for all of them, as one notification is.
  _Feed _feedOf(_CharacteristicKey key, String charUuid) =>
      _feeds[key] ??= _Feed(
        Timer.periodic(const Duration(seconds: 2) * _pace, (_) async {
          try {
            final value = await _valueOf(key.$1, charUuid);
            _tell(key, (listener) => listener.add(value), value);
          } catch (error) {
            _tell(key, (listener) => listener.addError(error));
          }
        }),
      );

  /// Give the subscribers of [key] what [give] gives, if it is still sending
  /// by now, and remember the [value] if there is one.
  void _tell(
    _CharacteristicKey key,
    void Function(StreamController<List<int>> listener) give, [
    List<int>? value,
  ]) {
    final feed = _feeds[key];
    if (feed == null) return;
    if (value != null) {
      final recent = _recent[key] ??= [];
      recent.add(List.of(value));
      if (recent.length > _recentCap) recent.removeAt(0);
    }
    for (final listener in feed.listeners.toList()) {
      if (!listener.isClosed) give(listener);
    }
  }

  @override
  List<List<int>> recentNotifications(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => _recent[_keyOf(deviceId, serviceUuid, charUuid)] ?? const [];
}
