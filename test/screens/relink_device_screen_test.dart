// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// "Find and re-link": a saved row whose identifier this phone cannot resolve
// is matched to the device on air and moved to its identifier here. One match
// is linked at once; several are never chosen between silently.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/iot_device.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/scan_match_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/screens/relink_device_screen.dart';
import 'package:liberated_bread_mobile/services/saved_device_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/in_memory_settings_store.dart';

const _old = 'OLD-UUID';

final _saved = SavedDevice(
  id: _old,
  name: 'Desk lamp',
  lastSeen: DateTime(2026, 10, 1),
  specKey: 'Lamp|Acme',
);

IoTDevice _heard(String id, String name, {int rssi = -60}) => IoTDevice(
  id: id,
  name: name,
  rssi: rssi,
  isConnectable: true,
  discoveredAt: DateTime(2026, 12, 1),
);

late SharedPreferences _prefs;
IoTDevice? _popped;
bool _closed = false;

/// Holds up the re-link once it reaches the stored keys, so a test can leave
/// the screen while the move is still running.
class _DelayedKeyReadStore extends InMemorySettingsStore {
  final Completer<void> gate;
  _DelayedKeyReadStore(this.gate);

  @override
  Future<String?> read(String key) async {
    if (key.startsWith('rabbitair.')) await gate.future;
    return super.read(key);
  }
}

Widget _wrap(
  FakeBleService fake, {
  SavedDevice? saved,
  InMemorySettingsStore? settings,
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(fake),
    sharedPreferencesProvider.overrideWithValue(_prefs),
    settingsStoreProvider.overrideWithValue(
      settings ?? InMemorySettingsStore(),
    ),
    // No catalogue in this test: a device the catalogue cannot place is not
    // ruled out, which is the path every candidate here takes.
    scanGuessProvider.overrideWith((ref, identity) async => null),
  ],
  child: MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () async {
              _popped = await Navigator.of(context).push<IoTDevice>(
                MaterialPageRoute<IoTDevice>(
                  builder: (_) => RelinkDeviceScreen(saved: saved ?? _saved),
                ),
              );
              _closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ),
);

Future<ProviderContainer> _open(
  WidgetTester tester,
  FakeBleService fake, {
  SavedDevice? saved,
  InMemorySettingsStore? settings,
}) async {
  await tester.pumpWidget(_wrap(fake, saved: saved, settings: settings));
  final container = ProviderScope.containerOf(
    tester.element(find.text('open')),
  );
  await container.read(savedDevicesProvider.notifier).save(saved ?? _saved);
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
    _popped = null;
    _closed = false;
  });

  group('relinkCandidates', () {
    test('matches on the advertised name, never on the old id', () {
      final out = relinkCandidates(
        saved: _saved,
        scanned: [
          _heard(_old, 'Desk lamp'),
          _heard('A', 'Desk lamp'),
          _heard('B', 'Desk lamp 2'),
          _heard('C', ''),
        ],
      );
      expect(out.map((d) => d.id), ['A']);
    });

    test('a device the catalogue places as something else is ruled out', () {
      final out = relinkCandidates(
        saved: _saved,
        scanned: [_heard('A', 'Desk lamp'), _heard('B', 'Desk lamp')],
        specKeys: {'A': 'Kettle|Acme', 'B': 'Lamp|Acme'},
      );
      expect(out.map((d) => d.id), ['B']);
    });

    test('one the catalogue cannot place is kept', () {
      final out = relinkCandidates(
        saved: _saved,
        scanned: [_heard('A', 'Desk lamp')],
      );
      expect(out, hasLength(1));
    });

    test('a nameless row needs the spec to agree outright', () {
      final nameless = SavedDevice(
        id: _old,
        name: '',
        lastSeen: DateTime(2026),
        specKey: 'Lamp|Acme',
      );
      expect(
        relinkCandidates(
          saved: nameless,
          scanned: [_heard('A', ''), _heard('B', 'Anything')],
          specKeys: {'B': 'Lamp|Acme'},
        ).map((d) => d.id),
        ['B'],
      );
    });

    test('a device saved under its own row is never a candidate', () {
      final out = relinkCandidates(
        saved: _saved,
        scanned: [_heard('TWIN', 'Desk lamp'), _heard('A', 'Desk lamp')],
        savedIds: {_old, 'TWIN'},
      );
      expect(out.map((d) => d.id), ['A']);
    });

    test('strongest signal first', () {
      final out = relinkCandidates(
        saved: _saved,
        scanned: [
          _heard('far', 'Desk lamp', rssi: -90),
          _heard('near', 'Desk lamp', rssi: -40),
        ],
      );
      expect(out.map((d) => d.id), ['near', 'far']);
    });
  });

  testWidgets('one match is linked without another tap', (tester) async {
    final fake = FakeBleService(
      devicesToEmit: [_heard('NEW', 'Desk lamp'), _heard('X', 'Kettle')],
    );
    final container = await _open(tester, fake);
    final group = await container
        .read(deviceGroupsProvider.notifier)
        .create(name: 'Office', deviceIds: ['X', _old]);
    expect(find.text('Looking for Desk lamp…'), findsOneWidget);

    await tester.pump(relinkScanWindow);
    await tester.pumpAndSettle();

    expect(_closed, isTrue);
    expect(_popped?.id, 'NEW');
    final saved = container.read(savedDevicesProvider);
    expect(saved.map((d) => d.id), ['NEW']);
    expect(saved.single.specKey, 'Lamp|Acme');
    expect(
      container
          .read(deviceGroupsProvider)
          .firstWhere((g) => g.id == group.id)
          .deviceIds,
      ['X', 'NEW'],
    );
    expect(
      find.textContaining('Linked Desk lamp to this phone'),
      findsOneWidget,
    );
    expect(fake.stopScanCount, greaterThan(0));
  });

  testWidgets('a saved twin of the same name is not merged into', (
    tester,
  ) async {
    // Two lamps of one model, both saved; one row's identifier is from
    // another phone. The other lamp is the only "Desk lamp" on air, and it
    // has a row of its own: linking to it would delete the lost row into it.
    final fake = FakeBleService(devicesToEmit: [_heard('TWIN', 'Desk lamp')]);
    final container = await _open(tester, fake);
    await container
        .read(savedDevicesProvider.notifier)
        .save(
          SavedDevice(
            id: 'TWIN',
            name: 'Desk lamp',
            lastSeen: DateTime(2026, 11, 1),
          ),
        );
    final group = await container
        .read(deviceGroupsProvider.notifier)
        .create(name: 'Office', deviceIds: [_old]);

    await tester.pump(relinkScanWindow);
    await tester.pumpAndSettle();

    expect(_closed, isFalse);
    expect(find.byKey(const ValueKey('relink-none')), findsOneWidget);
    expect(
      container.read(savedDevicesProvider).map((d) => d.id),
      containsAll([_old, 'TWIN']),
    );
    expect(
      container
          .read(deviceGroupsProvider)
          .firstWhere((g) => g.id == group.id)
          .deviceIds,
      [_old],
    );
  });

  testWidgets('two devices of one name are never chosen between silently', (
    tester,
  ) async {
    final fake = FakeBleService(
      devicesToEmit: [
        _heard('FAR', 'Desk lamp', rssi: -85),
        _heard('NEAR', 'Desk lamp', rssi: -45),
      ],
    );
    final container = await _open(tester, fake);

    await tester.pump(relinkScanWindow);
    await tester.pumpAndSettle();

    // Nothing moved, nothing closed: the user is asked.
    expect(_closed, isFalse);
    expect(container.read(savedDevicesProvider).map((d) => d.id), [_old]);
    expect(find.byKey(const ValueKey('relink-choose')), findsOneWidget);
    final near = tester.getTopLeft(
      find.byKey(const ValueKey('relink-candidate-NEAR')),
    );
    final far = tester.getTopLeft(
      find.byKey(const ValueKey('relink-candidate-FAR')),
    );
    expect(near.dy, lessThan(far.dy), reason: 'strongest signal first');

    await tester.tap(find.byKey(const ValueKey('relink-candidate-FAR')));
    await tester.pumpAndSettle();

    expect(_popped?.id, 'FAR');
    expect(container.read(savedDevicesProvider).map((d) => d.id), ['FAR']);
  });

  testWidgets('nothing found says so and offers another scan', (tester) async {
    final fake = FakeBleService(devicesToEmit: [_heard('X', 'Kettle')]);
    final container = await _open(tester, fake);

    await tester.pump(relinkScanWindow);
    await tester.pumpAndSettle();

    expect(_closed, isFalse);
    expect(find.byKey(const ValueKey('relink-none')), findsOneWidget);
    expect(container.read(savedDevicesProvider).map((d) => d.id), [_old]);

    final scansBefore = fake.scanTimeouts.length;
    await tester.tap(find.text('Scan again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(fake.scanTimeouts.length, scansBefore + 1);
    await tester.pump(relinkScanWindow);
    await tester.pumpAndSettle();
  });

  testWidgets('leaving while linking does not close the screen underneath', (
    tester,
  ) async {
    final gate = Completer<void>();
    final fake = FakeBleService(devicesToEmit: [_heard('NEW', 'Desk lamp')]);
    await _open(tester, fake, settings: _DelayedKeyReadStore(gate));

    // The scan window closes and the single match starts linking, stopping at
    // the delayed key read.
    await tester.pump(relinkScanWindow);
    await tester.pump();
    expect(find.text('Linking…'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_closed, isTrue, reason: 'the user backed out');

    // The move finishes after the screen is gone. It must not pop the route
    // that was underneath it.
    gate.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a nameless row the catalogue cannot place is not linked', (
    tester,
  ) async {
    final nameless = SavedDevice(
      id: _old,
      name: '',
      lastSeen: DateTime(2026),
      specKey: 'Lamp|Acme',
    );
    final fake = FakeBleService(devicesToEmit: [_heard('NEW', 'LAMP-1234')]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(fake),
          sharedPreferencesProvider.overrideWithValue(_prefs),
          settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
          scanGuessProvider.overrideWith(
            (ref, identity) async => ScanGuess.fromMatches(const []),
          ),
        ],
        child: MaterialApp(home: RelinkDeviceScreen(saved: nameless)),
      ),
    );
    await tester.pump();
    await tester.pump(relinkScanWindow);
    await tester.pumpAndSettle();
    // The catalogue named nothing, so nothing agrees outright: not linked.
    expect(find.byKey(const ValueKey('relink-none')), findsOneWidget);
  });
}
