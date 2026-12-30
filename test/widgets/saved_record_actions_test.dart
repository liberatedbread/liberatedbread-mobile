// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/models/radio_target.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/providers/health_history_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/reading_history_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_network_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_radio_provider.dart';
import 'package:liberated_bread_mobile/services/health_history_store.dart';
import 'package:liberated_bread_mobile/services/reading_history_store.dart';
import 'package:liberated_bread_mobile/src/rust/api/health_api.dart';
import 'package:liberated_bread_mobile/widgets/saved_record_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/in_memory_settings_store.dart';

const _bleId = 'AA:BB';
final _seen = DateTime(2026, 9, 1);
final _plug = NetworkDevice(
  host: '10.0.0.5',
  name: 'Smart Plug',
  sources: const {NetworkDiscoverySource.mdns},
  discoveredAt: _seen,
);
const _radio = RadioTarget(
  transport: RadioTransport.usb,
  id: 'port',
  name: 'CH340',
);

/// A list with a device's screen on top of it, whose app bar holds [button].
Future<ProviderContainer> _open(
  WidgetTester tester,
  DeviceMenuButton button, {
  SavedLookup? title,
  bool save = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        bleServiceProvider.overrideWithValue(FakeBleService()),
        settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(
                      title: title == null
                          ? null
                          : SavedTitle(title, fallback: 'Heard name'),
                      actions: [button],
                    ),
                    body: const Text('controls'),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.text('open')),
    listen: false,
  );
  if (save) {
    await container
        .read(savedDevicesProvider.notifier)
        .touch(id: _bleId, name: 'LED-1', seenAt: _seen);
    await container.read(savedNetworkDevicesProvider.notifier).touch(_plug);
    await container
        .read(savedRadiosProvider.notifier)
        .touch(target: _radio, seenAt: _seen);
  }
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return container;
}

Future<void> _choose(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip('Device menu'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a device that is not saved has no menu', (tester) async {
    await _open(tester, DeviceMenuButton(savedBluetooth(_bleId)), save: false);
    expect(find.text('controls'), findsOneWidget);
    expect(find.byTooltip('Device menu'), findsNothing);
  });

  for (final (kind, lookup, groups) in [
    ('Bluetooth', savedBluetooth(_bleId), true),
    ('Wi-Fi', savedNetwork(_plug), true),
    ('radio', savedRadio(_radio), false),
  ]) {
    testWidgets('a saved $kind device can be renamed'
        '${groups ? ', grouped' : ''} and forgotten', (tester) async {
      await _open(tester, DeviceMenuButton(lookup), title: lookup);
      expect(find.text('Heard name'), findsOneWidget);
      await tester.tap(find.byTooltip('Device menu'));
      await tester.pumpAndSettle();
      expect(
        find.text('Add to a group'),
        groups ? findsOneWidget : findsNothing,
      );
      expect(find.text('Forget'), findsOneWidget);

      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Kitchen');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Kitchen'), findsOneWidget);
    });

    testWidgets('forgetting a $kind device leaves its screen, and Undo works '
        'from there', (tester) async {
      final container = await _open(tester, DeviceMenuButton(lookup));
      int saved() =>
          container.read(savedDevicesProvider).length +
          container.read(savedNetworkDevicesProvider).length +
          container.read(savedRadiosProvider).length;

      await _choose(tester, 'Forget');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(saved(), 3);
      expect(find.text('controls'), findsOneWidget);

      await _choose(tester, 'Forget');
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();
      expect(find.text('controls'), findsNothing);
      expect(saved(), 2);

      await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
      await tester.pumpAndSettle();
      expect(saved(), 3);
    });
  }

  testWidgets('forgetting says so when saved readings stay behind', (
    tester,
  ) async {
    const says = 'readings saved from it stay on this phone';
    final container = await _open(
      tester,
      DeviceMenuButton(savedBluetooth(_bleId)),
    );
    Future<void> ask() async {
      await _choose(tester, 'Forget');
      expect(find.text('Forget LED-1?'), findsOneWidget);
    }

    Future<void> cancel() async {
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }

    await ask();
    expect(find.textContaining(says), findsNothing);
    await cancel();

    final readings = container.read(readingHistoryStoreProvider)!;
    await readings.save(_bleId, [SavedReading(text: '70', at: _seen)]);
    await ask();
    expect(find.textContaining(says), findsOneWidget);
    await cancel();

    await readings.clear(_bleId);
    await container
        .read(healthHistoryStoreProvider)!
        .save(
          _bleId,
          const HealthHistory(
            bloodPressureReadings: [
              BloodPressureReadingDto(
                systolicMmhg: 120,
                diastolicMmhg: 80,
                convertedFromKpa: false,
              ),
            ],
          ),
        );
    await ask();
    expect(find.textContaining(says), findsOneWidget);
  });

  testWidgets('a forgotten Wi-Fi device loses its password with it', (
    tester,
  ) async {
    final container = await _open(
      tester,
      DeviceMenuButton(savedNetwork(_plug)),
    );
    final store = container.read(deviceCredentialStoreProvider);
    final id = container
        .read(savedNetworkDevicesProvider)
        .single
        .credentialIdentity!;
    await store.save(id, 'password', 'secret');

    await _choose(tester, 'Forget');
    await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
    await tester.pumpAndSettle();
    // Kept while it can still be undone.
    expect(await store.credentials(id), isNotEmpty);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(await store.credentials(id), isEmpty);
  });

  testWidgets('the screen lets go of the device before its record goes', (
    tester,
  ) async {
    late ProviderContainer container;
    var stillSaved = false;
    container = await _open(
      tester,
      DeviceMenuButton(
        savedBluetooth(_bleId),
        beforeForget: () async =>
            stillSaved = container.read(savedDevicesProvider).isNotEmpty,
      ),
    );
    await _choose(tester, 'Forget');
    await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
    await tester.pumpAndSettle();
    expect(stillSaved, isTrue);
    expect(container.read(savedDevicesProvider), isEmpty);
  });

  testWidgets('a device joins and leaves groups from its own screen', (
    tester,
  ) async {
    final container = await _open(
      tester,
      DeviceMenuButton(savedNetwork(_plug)),
    );
    final member = networkMemberId(
      container.read(savedNetworkDevicesProvider).single.id,
    );
    final groups = container.read(deviceGroupsProvider.notifier);
    await groups.create(name: 'Room', deviceIds: [_bleId]);
    List<String> idsOf(String name) => container
        .read(deviceGroupsProvider)
        .firstWhere((g) => g.name == name)
        .deviceIds;

    await _choose(tester, 'Add to a group');
    await tester.tap(find.text('Room'));
    await tester.pumpAndSettle();
    expect(idsOf('Room'), [_bleId, member]);
    await tester.tap(find.text('Room'));
    await tester.pumpAndSettle();
    expect(idsOf('Room'), [_bleId]);

    await tester.tap(find.text('New group'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Plugs');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(idsOf('Plugs'), [member]);
    // Leaving would empty it, which is what deleting a group is for.
    await tester.tap(find.text('Plugs'));
    await tester.pumpAndSettle();
    expect(idsOf('Plugs'), [member]);
  });

  testWidgets("a screen's own item stays when the device is not saved", (
    tester,
  ) async {
    var ran = 0;
    await _open(
      tester,
      DeviceMenuButton(
        savedNetwork(_plug),
        extras: [
          (label: 'Greyed', run: null),
          (label: 'Unpair', run: () => ran++),
        ],
        forgetLabel: 'Remove from saved',
      ),
      save: false,
    );
    await _choose(tester, 'Greyed');
    expect(ran, 0);
    await tester.tap(find.text('Unpair'));
    await tester.pumpAndSettle();
    expect(ran, 1);
    await tester.tap(find.byTooltip('Device menu'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from saved'), findsNothing);
  });
}
