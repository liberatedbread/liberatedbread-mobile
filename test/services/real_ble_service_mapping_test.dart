// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart'
    show ScanIdentity;
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/real_ble_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Android BLE permission decisions', () {
    test('location denial blocks BLE scanning', () {
      expect(
        androidBlePermissionsGranted(
          scanGranted: true,
          connectGranted: true,
          locationGranted: false,
        ),
        isFalse,
      );
      expect(
        androidBlePermissionsGranted(
          scanGranted: true,
          connectGranted: true,
          locationGranted: true,
        ),
        isTrue,
      );
    });

    test('nearby-devices denial still blocks scanning', () {
      for (final denied in [
        (scan: false, connect: true),
        (scan: true, connect: false),
      ]) {
        expect(
          androidBlePermissionsGranted(
            scanGranted: denied.scan,
            connectGranted: denied.connect,
            locationGranted: true,
          ),
          isFalse,
        );
      }
    });

    test('requestPermissions and isAuthorized apply the same policy', () async {
      const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var statuses = <Permission, PermissionStatus>{};
      var requested = <Permission>[];
      final checked = <Permission>[];

      int wireValue(PermissionStatus status) => switch (status) {
        PermissionStatus.granted => 1,
        PermissionStatus.denied => 0,
        PermissionStatus.permanentlyDenied => 4,
        _ => 2,
      };

      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'requestPermissions':
            requested = [
              for (final value in List<int>.from(call.arguments as List))
                Permission.byValue(value),
            ];
            return {
              for (final permission in requested)
                permission.value: wireValue(statuses[permission]!),
            };
          case 'checkPermissionStatus':
            final permission = Permission.byValue(call.arguments as int);
            checked.add(permission);
            return wireValue(statuses[permission]!);
          default:
            throw UnimplementedError(call.method);
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final allGranted = {
        Permission.bluetoothScan: PermissionStatus.granted,
        Permission.bluetoothConnect: PermissionStatus.granted,
        Permission.locationWhenInUse: PermissionStatus.granted,
      };
      for (final denied in <Permission?>[
        null,
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ]) {
        statuses = {...allGranted, ?denied: PermissionStatus.denied};
        requested = [];
        checked.clear();
        final service = RealBleService()..isAndroid = true;

        final requestedResult = await service.requestPermissions();
        final authorizedResult = await service.isAuthorized();

        expect(
          requestedResult,
          authorizedResult,
          reason: '$denied must produce the same answer on both paths',
        );
        expect(authorizedResult, denied == null);
        expect(requested, containsAll(allGranted.keys));
        expect(requested, hasLength(allGranted.length));
        expect(checked, requested);
      }
    });

    test('permanent denial is distinct from an ordinary refusal', () {
      expect(
        androidBlePermissionPermanentlyDenied(const [
          PermissionStatus.granted,
          PermissionStatus.denied,
        ]),
        isFalse,
      );
      expect(
        androidBlePermissionPermanentlyDenied(const [
          PermissionStatus.granted,
          PermissionStatus.permanentlyDenied,
        ]),
        isTrue,
      );
    });
  });

  group('mapConnectionState', () {
    test('connected maps through', () {
      expect(
        mapConnectionState(BluetoothConnectionState.connected),
        BleConnectionState.connected,
      );
    });

    test('disconnected maps through', () {
      expect(
        mapConnectionState(BluetoothConnectionState.disconnected),
        BleConnectionState.disconnected,
      );
    });

    test('connecting maps to connecting (not collapsed to disconnected)', () {
      expect(
        // ignore: deprecated_member_use
        mapConnectionState(BluetoothConnectionState.connecting),
        BleConnectionState.connecting,
      );
    });

    test(
      'disconnecting maps to disconnecting (not collapsed to disconnected)',
      () {
        expect(
          // ignore: deprecated_member_use
          mapConnectionState(BluetoothConnectionState.disconnecting),
          BleConnectionState.disconnecting,
        );
      },
    );
  });

  group('adapterStateError (F1: iOS permission denial vs radio off)', () {
    test('on -> no error, scanning may proceed', () {
      expect(adapterStateError(BluetoothAdapterState.on), isNull);
    });

    test('unauthorized -> permission denied, NOT "Bluetooth is off"', () {
      // The regression this pins: on iOS the system Bluetooth prompt is raised
      // natively by CoreBluetooth on first scan, so a refusal never comes back
      // through requestPermissions() — it arrives here, as `unauthorized`.
      // Reporting that as BleUnavailableException would tell the user to turn
      // on a radio that is already on, with no path to the real fix.
      final error = adapterStateError(BluetoothAdapterState.unauthorized);
      expect(error, isA<BlePermissionDeniedException>());
      expect(error, isNot(isA<BleUnavailableException>()));
      expect(error!.message.toLowerCase(), contains('permission'));
    });

    test('off -> radio unavailable', () {
      final error = adapterStateError(BluetoothAdapterState.off);
      expect(error, isA<BleUnavailableException>());
      expect(error!.message.toLowerCase(), contains('turned off'));
    });

    test('unavailable -> no radio, NOT "turned off"', () {
      // A desktop or simulator with no adapter reports `unavailable`. Telling
      // that user to turn Bluetooth on — and the scan screen promising the
      // scan will start again by itself — names a switch that does not exist.
      // Still a BleUnavailableException, so nothing offers a Retry.
      final error = adapterStateError(BluetoothAdapterState.unavailable);
      expect(error, isA<BleNoRadioException>());
      expect(error, isA<BleUnavailableException>());
      expect(error!.message.toLowerCase(), isNot(contains('turned off')));
      expect(error.message.toLowerCase(), contains('no bluetooth adapter'));
    });

    test('every other non-on state keeps the radio-unavailable treatment', () {
      // Behaviour-preserving: before the unauthorized case was split out, ANY
      // state other than `on` produced BleUnavailableException. Only
      // `unauthorized` changed; `unavailable` is a subtype of it.
      for (final state in const [
        BluetoothAdapterState.unknown,
        BluetoothAdapterState.unavailable,
        BluetoothAdapterState.turningOn,
        BluetoothAdapterState.turningOff,
        BluetoothAdapterState.off,
      ]) {
        expect(
          adapterStateError(state),
          isA<BleUnavailableException>(),
          reason: '$state should map to BleUnavailableException',
        );
      }
    });

    test('every adapter state is mapped; only `on` is scannable', () {
      // Guards a future flutter_blue_plus adding an enum member: the switch is
      // exhaustive, so a new state would fail to compile rather than silently
      // fall through to "scanning is fine".
      for (final state in BluetoothAdapterState.values) {
        expect(
          adapterStateError(state) == null,
          state == BluetoothAdapterState.on,
          reason: '$state nullability should match "is it `on`"',
        );
      }
    });
  });

  group('nextEmptyDiscoveryRetryDelay (BlueZ ServicesResolved race)', () {
    test(
      'first retry is quick, so the common fast-resolve case barely waits',
      () {
        final delay = nextEmptyDiscoveryRetryDelay(0);
        expect(delay, isNotNull);
        expect(delay!, lessThanOrEqualTo(const Duration(milliseconds: 500)));
      },
    );

    test('delays never shrink across the schedule', () {
      var attempt = 0;
      var previous = Duration.zero;
      while (true) {
        final delay = nextEmptyDiscoveryRetryDelay(attempt);
        if (delay == null) break;
        expect(
          delay,
          greaterThanOrEqualTo(previous),
          reason: 'attempt $attempt must not back off less than the last',
        );
        previous = delay;
        attempt++;
      }
      expect(attempt, greaterThan(0), reason: 'there must be retries at all');
    });

    test(
      'the schedule ends: a genuinely empty device is accepted as final',
      () {
        // Walk past the schedule and require null from then on — the discovery
        // loop treats null as "stop retrying", so a schedule that never ends
        // would pin the Discovering screen open forever.
        var attempt = 0;
        while (nextEmptyDiscoveryRetryDelay(attempt) != null) {
          attempt++;
          expect(attempt, lessThan(100), reason: 'schedule must terminate');
        }
        expect(nextEmptyDiscoveryRetryDelay(attempt + 1), isNull);
      },
    );

    test('total wait is a few seconds: enough for BlueZ, short enough for a '
        'human watching the Discovering screen', () {
      var total = Duration.zero;
      for (var attempt = 0; ; attempt++) {
        final delay = nextEmptyDiscoveryRetryDelay(attempt);
        if (delay == null) break;
        total += delay;
      }
      // ServicesResolved normally lands well under 2s after connect; the
      // budget covers slow peripherals with margin.
      expect(total, greaterThanOrEqualTo(const Duration(seconds: 2)));
      expect(total, lessThanOrEqualTo(const Duration(seconds: 10)));
    });
  });

  group('isSpuriousLinuxNotifyTimeout (Linux CCCD confirmation quirk)', () {
    FlutterBluePlusException fbpError(String function, FbpErrorCode code) =>
        FlutterBluePlusException(
          ErrorPlatform.fbp,
          function,
          code.index,
          'Timed out after 3s',
        );

    test('setNotifyValue timeout on Linux is tolerated', () {
      expect(
        isSpuriousLinuxNotifyTimeout(
          fbpError('setNotifyValue', FbpErrorCode.timeout),
          isLinux: true,
        ),
        isTrue,
      );
    });

    test(
      'the identical timeout on other platforms still fails the subscribe',
      () {
        // On Android/iOS the CCCD confirmation event is real, so a timeout
        // means the peripheral truly never acked — that must surface.
        expect(
          isSpuriousLinuxNotifyTimeout(
            fbpError('setNotifyValue', FbpErrorCode.timeout),
            isLinux: false,
          ),
          isFalse,
        );
      },
    );

    test('a timeout from a different fbp call is not swallowed', () {
      expect(
        isSpuriousLinuxNotifyTimeout(
          fbpError('discoverServices', FbpErrorCode.timeout),
          isLinux: true,
        ),
        isFalse,
      );
    });

    test('a non-timeout setNotifyValue failure is not swallowed', () {
      expect(
        isSpuriousLinuxNotifyTimeout(
          fbpError('setNotifyValue', FbpErrorCode.deviceIsDisconnected),
          isLinux: true,
        ),
        isFalse,
      );
    });

    test('non-fbp errors are never swallowed', () {
      expect(
        isSpuriousLinuxNotifyTimeout(
          TimeoutException('setNotifyValue', const Duration(seconds: 3)),
          isLinux: true,
        ),
        isFalse,
      );
      expect(
        isSpuriousLinuxNotifyTimeout(StateError('boom'), isLinux: true),
        isFalse,
      );
    });
  });

  group('retryWithoutResponse', () {
    const audio = '1CBD5F8F-6C18-4309-9354-703E7D42A74E';
    bool retry(
      Object error, {
      String charUuid = audio,
      bool canWriteWithoutResponse = true,
    }) => retryWithoutResponse(
      error,
      charUuid: charUuid,
      canWriteWithoutResponse: canWriteWithoutResponse,
    );
    FlutterBluePlusException refused(ErrorPlatform platform, int code) =>
        FlutterBluePlusException(platform, 'writeCharacteristic', code, '');

    test('only for the refusal a Sleepbud gives', () {
      expect(retry(refused(ErrorPlatform.android, 0x42)), isTrue);
      expect(retry(refused(ErrorPlatform.apple, 0x42)), isTrue);
      expect(retry(refused(ErrorPlatform.android, 0x05)), isFalse);
      expect(retry(refused(ErrorPlatform.fbp, 0x42)), isFalse);
      expect(retry(StateError('0x42')), isFalse);
    });

    test('and only on its characteristic, when it takes the other kind', () {
      final error = refused(ErrorPlatform.android, 0x42);
      expect(retry(error, canWriteWithoutResponse: false), isFalse);
      expect(
        retry(error, charUuid: '0000ffe1-0000-1000-8000-00805f9b34fb'),
        isFalse,
      );
    });
  });

  group('useWriteWithoutResponse (write-mode selection)', () {
    test('with-response only -> use response (false)', () {
      expect(
        useWriteWithoutResponse(
          canWriteWithResponse: true,
          canWriteWithoutResponse: false,
        ),
        isFalse,
      );
    });

    test('without-response only -> use without-response (true)', () {
      // The regression: control chars that are write-without-response ONLY must
      // not be sent a with-response write.
      expect(
        useWriteWithoutResponse(
          canWriteWithResponse: false,
          canWriteWithoutResponse: true,
        ),
        isTrue,
      );
    });

    test('both modes -> prefer with-response (false)', () {
      expect(
        useWriteWithoutResponse(
          canWriteWithResponse: true,
          canWriteWithoutResponse: true,
        ),
        isFalse,
      );
    });

    test('neither mode -> default to with-response (false)', () {
      expect(
        useWriteWithoutResponse(
          canWriteWithResponse: false,
          canWriteWithoutResponse: false,
        ),
        isFalse,
      );
    });
  });

  group('ScanResultCoalescer (fbp full-list batch dedupe)', () {
    test('first sighting of a device is emitted', () {
      final coalescer = ScanResultCoalescer();
      final device = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
      );
      expect(device, isNotNull);
      expect(device!.id, 'AA');
      expect(device.rssi, -50);
    });

    test('an unchanged re-delivery (fbp accumulated list) is suppressed', () {
      final coalescer = ScanResultCoalescer();
      coalescer.next(id: 'AA', name: 'Bulb', rssi: -50, isConnectable: true);
      expect(
        coalescer.next(id: 'AA', name: 'Bulb', rssi: -50, isConnectable: true),
        isNull,
      );
    });

    test('an rssi change re-emits with the first-seen discoveredAt', () {
      final coalescer = ScanResultCoalescer();
      final first = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
      )!;
      final updated = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -42,
        isConnectable: true,
      );
      expect(updated, isNotNull);
      expect(updated!.rssi, -42);
      // The device did not become "newly discovered" by advertising again.
      expect(updated.discoveredAt, first.discoveredAt);
    });

    test('a name change re-emits (late scan-response name)', () {
      final coalescer = ScanResultCoalescer();
      coalescer.next(id: 'AA', name: '', rssi: -50, isConnectable: true);
      final updated = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
      );
      expect(updated, isNotNull);
      expect(updated!.name, 'Bulb');
    });

    test('an unchanged device is re-emitted once the heartbeat has passed', () {
      // The point of the re-emit: a device whose advertisement never changes
      // would otherwise be reported once and then look, to anything watching
      // freshness, exactly like one that had been switched off.
      final start = DateTime(2026, 8, 10, 12);
      final coalescer = ScanResultCoalescer();
      final first = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
        seenAt: start,
      )!;

      expect(
        coalescer.next(
          id: 'AA',
          name: 'Bulb',
          rssi: -50,
          isConnectable: true,
          seenAt: start.add(scanHeartbeat ~/ 2),
        ),
        isNull,
        reason: 'inside the heartbeat, an unchanged repeat is still noise',
      );

      final beat = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
        seenAt: start.add(scanHeartbeat),
      );
      expect(beat, isNotNull);
      expect(beat!.lastSeen, start.add(scanHeartbeat));
      expect(beat.discoveredAt, first.discoveredAt);
    });

    test('a device that stops advertising keeps its old lastSeen', () {
      // fbp re-pushes its whole accumulated list on every batch, silent
      // devices included, each carrying the timestamp of when it was last
      // actually heard. Reading the clock instead would keep resurrecting a
      // dead device every time a live one advertised.
      final start = DateTime(2026, 8, 10, 12);
      final coalescer = ScanResultCoalescer();
      coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
        seenAt: start,
      );

      // Ten minutes of batches later, the silent device's entry is unchanged.
      expect(
        coalescer.next(
          id: 'AA',
          name: 'Bulb',
          rssi: -50,
          isConnectable: true,
          seenAt: start,
        ),
        isNull,
      );
    });

    test('lastSeen defaults to the first-seen time', () {
      final coalescer = ScanResultCoalescer();
      final device = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
      )!;
      expect(device.lastSeen, device.discoveredAt);
    });

    test('deviceCount counts distinct devices, not advertisements', () {
      // Feeds the "scan finished: N device(s)" log line, so it must count
      // devices rather than the fbp batches they arrived in.
      final coalescer = ScanResultCoalescer();
      expect(coalescer.deviceCount, 0);

      coalescer.next(id: 'AA', name: 'Bulb', rssi: -50, isConnectable: true);
      coalescer.next(id: 'AA', name: 'Bulb', rssi: -50, isConnectable: true);
      coalescer.next(id: 'AA', name: 'Bulb', rssi: -42, isConnectable: true);
      expect(coalescer.deviceCount, 1);

      coalescer.next(id: 'BB', name: 'Plug', rssi: -60, isConnectable: true);
      expect(coalescer.deviceCount, 2);
    });

    test('devices are tracked independently by id', () {
      final coalescer = ScanResultCoalescer();
      coalescer.next(id: 'AA', name: 'Bulb', rssi: -50, isConnectable: true);
      expect(
        coalescer.next(id: 'BB', name: 'Bulb', rssi: -50, isConnectable: true),
        isNotNull,
      );
    });

    test('advertised service uuids and company ids reach the device', () {
      final coalescer = ScanResultCoalescer();
      final device = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
        serviceUuids: const ['0000fff0-0000-1000-8000-00805f9b34fb'],
        companyIds: const [961],
      )!;
      expect(device.serviceUuids, const [
        '0000fff0-0000-1000-8000-00805f9b34fb',
      ]);
      expect(device.companyIds, const [961]);
    });

    test('a newly-appearing service uuid re-emits', () {
      // A device that only names itself in its scan response, or that starts
      // advertising a service UUID partway through, must reach the matcher
      // with the richer advertisement rather than being deduped away.
      final coalescer = ScanResultCoalescer();
      coalescer.next(id: 'AA', name: 'Bulb', rssi: -50, isConnectable: true);
      final updated = coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
        serviceUuids: const ['0000fff0-0000-1000-8000-00805f9b34fb'],
      );
      expect(updated, isNotNull);
      expect(updated!.serviceUuids, hasLength(1));
    });

    test('an unchanged advertisement is still suppressed', () {
      final coalescer = ScanResultCoalescer();
      coalescer.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
        serviceUuids: const ['0000fff0-0000-1000-8000-00805f9b34fb'],
        companyIds: const [961],
      );
      expect(
        coalescer.next(
          id: 'AA',
          name: 'Bulb',
          rssi: -50,
          isConnectable: true,
          serviceUuids: const ['0000fff0-0000-1000-8000-00805f9b34fb'],
          companyIds: const [961],
        ),
        isNull,
      );
    });
  });

  group(
    'ScanResultCoalescer merges a poorer sighting (identity stability)',
    () {
      // CoreBluetooth hands each advertising packet over on its own, so an
      // ADV_IND can follow the merged ADV+SCAN_RSP sighting without the name
      // or the 128-bit service list. Replacing the device with it re-keyed the
      // row's ScanIdentity and dropped it out of "Likely supported" for a
      // frame.
      const uuid = '0000fff0-0000-1000-8000-00805f9b34fb';
      final start = DateTime(2026, 9, 27, 12);

      IoTDevice rich(ScanResultCoalescer c) => c.next(
        id: 'AA',
        name: 'Bulb',
        rssi: -50,
        isConnectable: true,
        serviceUuids: const [uuid],
        companyIds: const [961],
        manufacturerData: const {
          961: [1, 2, 3],
        },
        seenAt: start,
      )!;

      test('a sighting with no name, uuids or payload keeps all three and is '
          'suppressed inside the heartbeat', () {
        final coalescer = ScanResultCoalescer();
        final first = rich(coalescer);
        expect(
          coalescer.next(
            id: 'AA',
            name: '',
            rssi: -50,
            isConnectable: true,
            seenAt: start.add(const Duration(seconds: 1)),
          ),
          isNull,
          reason: 'merged, it is the same advertisement as before',
        );

        final beat = coalescer.next(
          id: 'AA',
          name: '',
          rssi: -50,
          isConnectable: true,
          seenAt: start.add(scanHeartbeat),
        )!;
        expect(beat.name, 'Bulb');
        expect(beat.serviceUuids, const [uuid]);
        expect(beat.companyIds, const [961]);
        expect(beat.manufacturerData, {
          961: [1, 2, 3],
        });
        expect(ScanIdentity.of(beat), ScanIdentity.of(first));
      });

      test(
        'an rssi change on a poorer sighting still carries the identity',
        () {
          final coalescer = ScanResultCoalescer();
          rich(coalescer);
          final moved = coalescer.next(
            id: 'AA',
            name: '',
            rssi: -70,
            isConnectable: true,
            seenAt: start.add(const Duration(seconds: 1)),
          )!;
          expect(moved.rssi, -70);
          expect(moved.name, 'Bulb');
          expect(moved.serviceUuids, const [uuid]);
        },
      );

      test('new entries are appended in first-seen order, and a reordered '
          'repeat is suppressed', () {
        const other = '0000180f-0000-1000-8000-00805f9b34fb';
        final coalescer = ScanResultCoalescer();
        rich(coalescer);
        final grown = coalescer.next(
          id: 'AA',
          name: 'Bulb',
          rssi: -50,
          isConnectable: true,
          serviceUuids: const [other],
          companyIds: const [76],
          manufacturerData: const {
            76: [9],
          },
          seenAt: start.add(const Duration(seconds: 1)),
        )!;
        expect(grown.serviceUuids, const [uuid, other]);
        expect(grown.companyIds, const [961, 76]);
        expect(grown.manufacturerData.keys, [961, 76]);

        expect(
          coalescer.next(
            id: 'AA',
            name: 'Bulb',
            rssi: -50,
            isConnectable: true,
            serviceUuids: const [other, uuid],
            companyIds: const [76, 961],
            manufacturerData: const {
              76: [9],
              961: [1, 2, 3],
            },
            seenAt: start.add(const Duration(seconds: 2)),
          ),
          isNull,
        );
      });

      test('a changed payload for a company id still wins and re-emits', () {
        // The pixel-panel case: a device re-advertising its dimensions must
        // reach the matcher with the new bytes.
        final coalescer = ScanResultCoalescer();
        rich(coalescer);
        final changed = coalescer.next(
          id: 'AA',
          name: 'Bulb',
          rssi: -50,
          isConnectable: true,
          serviceUuids: const [uuid],
          companyIds: const [961],
          manufacturerData: const {
            961: [7, 7],
          },
          seenAt: start.add(const Duration(seconds: 1)),
        );
        expect(changed, isNotNull);
        expect(changed!.manufacturerData, {
          961: [7, 7],
        });
      });

      test(
        'a device first seen without a name takes the name when it comes',
        () {
          final coalescer = ScanResultCoalescer();
          coalescer.next(id: 'AA', name: '', rssi: -50, isConnectable: true);
          expect(
            coalescer
                .next(id: 'AA', name: 'Bulb', rssi: -50, isConnectable: true)!
                .name,
            'Bulb',
          );
        },
      );
    },
  );

  group('isConnectTimeoutError', () {
    test('fbp giving up on connect is a timeout', () {
      expect(
        isConnectTimeoutError(
          FlutterBluePlusException(
            ErrorPlatform.fbp,
            'connect',
            FbpErrorCode.timeout.index,
            'Timed out after 15s',
          ),
        ),
        isTrue,
      );
    });

    test('a refusal, another operation, or a native code 1 is not', () {
      expect(
        isConnectTimeoutError(
          FlutterBluePlusException(
            ErrorPlatform.apple,
            'connect',
            FbpErrorCode.timeout.index,
            'native code 1 means something else',
          ),
        ),
        isFalse,
      );
      expect(
        isConnectTimeoutError(
          FlutterBluePlusException(
            ErrorPlatform.fbp,
            'readCharacteristic',
            FbpErrorCode.timeout.index,
            'Timed out after 15s',
          ),
        ),
        isFalse,
      );
      expect(
        isConnectTimeoutError(
          FlutterBluePlusException(
            ErrorPlatform.fbp,
            'connect',
            FbpErrorCode.connectionCanceled.index,
            'connection canceled',
          ),
        ),
        isFalse,
      );
      expect(isConnectTimeoutError(StateError('connect')), isFalse);
    });
  });

  group('scan intensity mapping', () {
    test('an active scan listens continuously', () {
      // The user pressed Scan and is watching: discovery latency is the
      // product, so the radio stays in Android's low-latency mode and the
      // firehose is thinned by the divisor instead — on every platform.
      expect(
        androidScanModeFor(ScanIntensity.active).value,
        AndroidScanMode.lowLatency.value,
      );
      for (final isApple in const [false, true]) {
        expect(
          continuousDivisorFor(ScanIntensity.active, isApple: isApple),
          continuousScanDivisor,
          reason: 'isApple: $isApple',
        );
      }
    });

    test('an ambient scan duty-cycles and stops thinning receptions', () {
      // Self-started scanning takes the balanced duty cycle — the single
      // biggest energy saving the scan has — and drops the divisor, because
      // the duty cycle has already thinned receptions at the radio and
      // stacking the two would double a sleepy sensor's reception gaps.
      expect(
        androidScanModeFor(ScanIntensity.ambient).value,
        AndroidScanMode.balanced.value,
      );
      expect(continuousDivisorFor(ScanIntensity.ambient, isApple: false), 1);
    });

    test('on Apple platforms the ambient scan thins harder, not less', () {
      // The regression this pins (F-020): Apple has no scan-mode knob, so the
      // duty cycle the Android ambient scan leans on does not exist there —
      // the divisor is the only thinning available, and an undivided ambient
      // scan was twice as chatty as the burst it is meant to be cheaper than.
      expect(
        continuousDivisorFor(ScanIntensity.ambient, isApple: true),
        appleAmbientScanDivisor,
      );
      expect(
        appleAmbientScanDivisor,
        greaterThan(continuousScanDivisor),
        reason: 'the always-on scan must cost less per second than the burst',
      );
      // A once-a-second advertiser must still refresh lastSeen inside the
      // heartbeat, or the coalescer's own re-emit becomes the bottleneck.
      expect(
        const Duration(seconds: appleAmbientScanDivisor),
        lessThanOrEqualTo(scanHeartbeat),
      );
    });
  });

  group('isAdapterStateSettling (F-002: CoreBluetooth reports late)', () {
    test('unknown and turningOn are states to wait out', () {
      // CoreBluetooth answers `unknown` until its asynchronous state callback
      // fires — on a first launch, not until the user has answered the
      // system Bluetooth prompt. Judging that answer is what put "Bluetooth
      // is turned off" on screen underneath the permission alert.
      expect(isAdapterStateSettling(BluetoothAdapterState.unknown), isTrue);
      expect(isAdapterStateSettling(BluetoothAdapterState.turningOn), isTrue);
    });

    test('every other state is an answer', () {
      for (final state in const [
        BluetoothAdapterState.on,
        BluetoothAdapterState.off,
        BluetoothAdapterState.turningOff,
        BluetoothAdapterState.unavailable,
        BluetoothAdapterState.unauthorized,
      ]) {
        expect(
          isAdapterStateSettling(state),
          isFalse,
          reason: '$state is a settled state',
        );
      }
    });

    test('a state that never settles still reads as unavailable', () {
      // What the settle wait answers with after its window: the mapping for
      // `unknown` is unchanged, so a radio that never reports is still
      // "turned off", just judged after the wait rather than before it.
      expect(
        adapterStateError(BluetoothAdapterState.unknown),
        isA<BleUnavailableException>(),
      );
    });
  });

  group('shouldStopNativeScanOnCancel (N1 re-entrancy guard)', () {
    // Distinct objects stand in for scan subscriptions; identity is what the
    // guard compares.
    final ownSub = Object();
    final newerSub = Object();

    test('stops when our sub is still the active one', () {
      expect(shouldStopNativeScanOnCancel(active: ownSub, own: ownSub), isTrue);
    });

    test(
      'stops when the active field was already cleared (normal completion)',
      () {
        expect(shouldStopNativeScanOnCancel(active: null, own: ownSub), isTrue);
      },
    );

    test('does NOT stop when a newer scan has replaced us', () {
      // Late cancel of scan A must not stop scan B's native session.
      expect(
        shouldStopNativeScanOnCancel(active: newerSub, own: ownSub),
        isFalse,
      );
    });

    test('does NOT stop when this scan was already torn down', () {
      // Our own teardown nulls `own`, and closing the stream afterwards brings
      // us back here. The radio's fate was settled during that teardown; a
      // stop issued now lands on whatever scan is running by then.
      expect(shouldStopNativeScanOnCancel(active: null, own: null), isFalse);
      expect(
        shouldStopNativeScanOnCancel(active: newerSub, own: null),
        isFalse,
      );
    });
  });

  group('isPairingRequiredError', () {
    FlutterBluePlusException native(int? code, [String? description]) =>
        FlutterBluePlusException(
          ErrorPlatform.android,
          'readCharacteristic',
          code,
          description,
        );

    test('recognizes insufficient authentication (ATT 0x05)', () {
      expect(
        isPairingRequiredError(native(5, 'GATT_INSUFFICIENT_AUTHENTICATION')),
        isTrue,
      );
    });

    test('recognizes insufficient authorization (ATT 0x08)', () {
      expect(isPairingRequiredError(native(8)), isTrue);
    });

    test('recognizes insufficient encryption (ATT 0x0F)', () {
      expect(isPairingRequiredError(native(15)), isTrue);
    });

    test('recognizes BlueZ, which reports a name rather than an ATT code', () {
      expect(
        isPairingRequiredError(
          FlutterBluePlusException(
            ErrorPlatform.linux,
            'readCharacteristic',
            0,
            'Not paired',
          ),
        ),
        isTrue,
      );
      expect(
        isPairingRequiredError(
          FlutterBluePlusException(
            ErrorPlatform.linux,
            'writeCharacteristic',
            null,
            'Insufficient Authentication',
          ),
        ),
        isTrue,
      );
    });

    // The trap this guards: FlutterBluePlusException.code is an ATT code only
    // for NATIVE errors. For flutter_blue_plus's own errors it indexes
    // FbpErrorCode, where 5 is removeBondFailed and 8 is
    // characteristicNotFound — reading those as ATT codes would tell the user
    // to pair a device because a characteristic was missing.
    test('does NOT treat flutter_blue_plus own error codes as ATT codes', () {
      for (final code in [
        FbpErrorCode.removeBondFailed.index,
        FbpErrorCode.characteristicNotFound.index,
        FbpErrorCode.serviceNotFound.index,
      ]) {
        expect(
          isPairingRequiredError(
            FlutterBluePlusException(
              ErrorPlatform.fbp,
              'readCharacteristic',
              code,
              'internal',
            ),
          ),
          isFalse,
          reason: 'FbpErrorCode $code is not an ATT code',
        );
      }
    });

    test('ignores an ordinary GATT failure', () {
      expect(isPairingRequiredError(native(133, 'GATT_ERROR')), isFalse);
    });

    // flutter_blue_plus_linux converts a failed READ into a
    // BmCharacteristicData with an error string, which flutter_blue_plus turns
    // into the exception above — but it lets the D-Bus exception from
    // StartNotify propagate untouched. So a refused SUBSCRIPTION arrives as
    // something this function has never heard of, carrying its meaning only in
    // its text.
    test(
      'recognizes a raw D-Bus refusal that never became an fbp exception',
      () {
        expect(
          isPairingRequiredError(
            Exception(
              'DBusMethodResponseException: org.bluez.Error.'
              'NotPermitted: Not paired',
            ),
          ),
          isTrue,
        );
      },
    );

    // Narrow on purpose: BlueZ raises org.bluez.Error.NotPermitted for an
    // ordinary write to a read-only characteristic too, and answering that with
    // "go and pair this device" sends the user after something pairing cannot
    // fix.
    test('does not claim every NotPermitted is about pairing', () {
      expect(
        isPairingRequiredError(
          Exception('org.bluez.Error.NotPermitted: Write not permitted'),
        ),
        isFalse,
      );
    });

    test('ignores an unrelated error', () {
      expect(isPairingRequiredError(StateError('boom')), isFalse);
    });
  });

  group('a characteristic that never answers (found on a Schlage lock)', () {
    // A real BE489WB declares `read` on one of its vendor characteristics and
    // then does not reply: the operation times out after 15 s with the
    // plugin's own error, which used to reach the screen verbatim as
    // "FlutterBluePlusException | readCharacteristic | fbp-code: 1 | Timed
    // out after 15s". It is neither a refusal (an ATT error would say so and
    // become a pairing prompt) nor a dropped link.
    test('the plugin\'s own timeout is recognised', () {
      expect(
        isCharacteristicSilentError(
          FlutterBluePlusException(
            ErrorPlatform.fbp,
            'readCharacteristic',
            FbpErrorCode.timeout.index,
            'Timed out after 15s',
          ),
        ),
        isTrue,
      );
    });

    test('a NATIVE code at the same number is not', () {
      // The number 1 from the platform is an ATT code, not fbp's timeout —
      // the same trap the pairing classifier documents.
      expect(
        isCharacteristicSilentError(
          FlutterBluePlusException(
            ErrorPlatform.apple,
            'readCharacteristic',
            FbpErrorCode.timeout.index,
            'some att error',
          ),
        ),
        isFalse,
      );
    });

    test('a link that drops mid-operation is its own answer', () {
      // The same lock, moments later: having refused one read it hung up,
      // and the next arrived as "fbp-code: 6 | Device is disconnected".
      final dropped = FlutterBluePlusException(
        ErrorPlatform.fbp,
        'readCharacteristic',
        FbpErrorCode.deviceIsDisconnected.index,
        'Device is disconnected',
      );
      expect(isLinkDroppedError(dropped), isTrue);
      expect(isCharacteristicSilentError(dropped), isFalse);
      expect(isPairingRequiredError(dropped), isFalse);
      // …and the same number from a native stack is an ATT code, not this.
      expect(
        isLinkDroppedError(
          FlutterBluePlusException(
            ErrorPlatform.android,
            'readCharacteristic',
            FbpErrorCode.deviceIsDisconnected.index,
            'att',
          ),
        ),
        isFalse,
      );
    });

    test('a refusal stays a refusal, not silence', () {
      final refusal = FlutterBluePlusException(
        ErrorPlatform.apple,
        'readCharacteristic',
        0x05,
        'insufficient authentication',
      );
      expect(isCharacteristicSilentError(refusal), isFalse);
      expect(isPairingRequiredError(refusal), isTrue);
    });
  });
}
