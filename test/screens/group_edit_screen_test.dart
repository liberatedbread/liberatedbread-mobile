// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/device_group_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/screens/group_edit_screen.dart';
import 'package:liberated_bread_mobile/services/device_group_store.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences _prefs;

Map<String, Object> _saved() => {
  'saved_devices_v1': jsonEncode([
    {
      'id': 'AA:01',
      'name': 'Bulb',
      'lastSeen': '2026-08-11T10:00:00.000',
      'category': 'light',
    },
    {
      'id': 'AA:02',
      'name': 'Wave',
      'lastSeen': '2026-08-11T09:00:00.000',
      'category': 'sensor',
    },
    {
      'id': 'AA:03',
      'name': 'Dongle',
      'lastSeen': '2026-08-11T08:00:00.000',
      'category': 'vehicle',
    },
  ]),
};

Widget _wrap({DeviceGroup? group}) => ProviderScope(
  overrides: [sharedPreferencesProvider.overrideWithValue(_prefs)],
  child: MaterialApp(home: GroupEditScreen(group: group)),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(_saved());
    _prefs = await SharedPreferences.getInstance();
  });

  testWidgets('offers saved devices minus the non-groupable categories', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pump();

    expect(find.text('Bulb'), findsOneWidget);
    expect(find.text('Wave'), findsOneWidget);
    // The OBD dongle is a serial bridge into a car, not a group member.
    expect(find.text('Dongle'), findsNothing);
  });

  testWidgets('a bridge is offered as every light behind it', (tester) async {
    await SavedNetworkDeviceStore(_prefs).save(
      SavedNetworkDevice(
        id: 'hub',
        name: 'Bridge',
        lastSeen: DateTime(2026),
        host: '192.0.2.9',
        txt: const {'bridgeid': '001788fffeaabbcc'},
        category: 'hub',
      ),
    );
    await tester.pumpWidget(_wrap());
    await tester.pump();
    expect(
      find.descendant(
        of: find.widgetWithText(CheckboxListTile, 'Bridge'),
        matching: find.text('Every light on this bridge'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('creating a group needs a name and at least one member', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pump();

    // Captured before saving: the save pops the screen off the navigator, so
    // its element is gone by the time there is a group to assert on.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GroupEditScreen)),
      listen: false,
    );

    FilledButton saveButton() => tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Create group'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );

    expect(saveButton().onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'Living Room');
    await tester.pump();
    expect(saveButton().onPressed, isNull, reason: 'still no members picked');

    await tester.tap(find.text('Bulb'));
    await tester.pump();
    expect(saveButton().onPressed, isNotNull);

    await tester.tap(find.text('Create group'));
    await tester.pumpAndSettle();

    final group = container.read(deviceGroupsProvider).single;
    expect(group.name, 'Living Room');
    expect(group.deviceIds, ['AA:01']);
  });

  testWidgets('editing pre-fills and saves changes', (tester) async {
    SharedPreferences.setMockInitialValues({
      ..._saved(),
      'device_groups_v1': jsonEncode([
        {
          'id': 'g1',
          'name': 'Old name',
          'deviceIds': ['AA:01'],
        },
      ]),
    });
    _prefs = await SharedPreferences.getInstance();
    const group = DeviceGroup(id: 'g1', name: 'Old name', deviceIds: ['AA:01']);
    await tester.pumpWidget(_wrap(group: group));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(GroupEditScreen)),
      listen: false,
    );

    expect(find.text('Old name'), findsOneWidget);
    final bulbRowCheckbox = tester.widget<Checkbox>(
      find.descendant(
        of: find.widgetWithText(CheckboxListTile, 'Bulb'),
        matching: find.byType(Checkbox),
      ),
    );
    expect(bulbRowCheckbox.value, isTrue);

    await tester.enterText(find.byType(TextField), 'New name');
    await tester.tap(find.text('Wave'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final updated = container.read(deviceGroupsProvider).single;
    expect(updated.name, 'New name');
    // Membership keeps the saved-devices (recency) order.
    expect(updated.deviceIds, ['AA:01', 'AA:02']);
  });

  testWidgets('saving purges a member that became non-groupable while '
      'hidden from the checklist', (tester) async {
    // The Wave was in the group when it was unidentified; it has since
    // recorded a vehicle category, so the checklist no longer shows it —
    // saving must drop it rather than silently re-serialize the invisible id.
    SharedPreferences.setMockInitialValues({
      ..._saved(),
      'device_groups_v1': jsonEncode([
        {
          'id': 'g1',
          'name': 'Garage',
          'deviceIds': ['AA:01', 'AA:03'],
        },
      ]),
    });
    _prefs = await SharedPreferences.getInstance();
    const group = DeviceGroup(
      id: 'g1',
      name: 'Garage',
      deviceIds: ['AA:01', 'AA:03'],
    );
    await tester.pumpWidget(_wrap(group: group));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(GroupEditScreen)),
      listen: false,
    );

    expect(find.text('Dongle'), findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(container.read(deviceGroupsProvider).single.deviceIds, ['AA:01']);
  });

  testWidgets('a failed save reports and releases the button', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(_prefs),
          deviceGroupsProvider.overrideWith(
            (ref) => _ExplodingGroupsNotifier(DeviceGroupStore(_prefs)),
          ),
        ],
        child: const MaterialApp(home: GroupEditScreen()),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'Living Room');
    await tester.pump();
    await tester.tap(find.text('Bulb'));
    await tester.pump();
    await tester.tap(find.text('Create group'));
    await tester.pumpAndSettle();

    // Still on the editor, told what happened, free to try again — not a
    // popped screen, a silent zone error, or a button stuck on saving.
    expect(find.byType(GroupEditScreen), findsOneWidget);
    expect(find.text('Could not save this group.'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Create group'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('deleting asks first and keeps the devices', (tester) async {
    SharedPreferences.setMockInitialValues({
      ..._saved(),
      'device_groups_v1': jsonEncode([
        {
          'id': 'g1',
          'name': 'Doomed',
          'deviceIds': ['AA:01'],
        },
      ]),
    });
    _prefs = await SharedPreferences.getInstance();
    const group = DeviceGroup(id: 'g1', name: 'Doomed', deviceIds: ['AA:01']);
    await tester.pumpWidget(_wrap(group: group));
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(GroupEditScreen)),
      listen: false,
    );

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('Delete "Doomed"?'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(container.read(deviceGroupsProvider), isEmpty);
    // The saved devices themselves are untouched.
    expect(container.read(savedDevicesProvider), hasLength(3));
  });

  // Before the fix the header counted _selected, which still held the hidden
  // Dongle, and Save stayed enabled with every visible box unticked -- the
  // save then wrote a group with no members.
  testWidgets('a hidden stale member neither counts nor keeps Save enabled', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      ..._saved(),
      'device_groups_v1': jsonEncode([
        {
          'id': 'g1',
          'name': 'Garage',
          'deviceIds': ['AA:01', 'AA:03'],
        },
      ]),
    });
    _prefs = await SharedPreferences.getInstance();
    const group = DeviceGroup(
      id: 'g1',
      name: 'Garage',
      deviceIds: ['AA:01', 'AA:03'],
    );
    await tester.pumpWidget(_wrap(group: group));
    await tester.pump();

    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsNothing);

    await tester.tap(find.text('Bulb'));
    await tester.pump();
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Save'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  // Before the fix a failed remove escaped the tap unhandled: no message and
  // the screen just sat there.
  testWidgets('a failed delete reports and stays on the editor', (
    tester,
  ) async {
    const group = DeviceGroup(id: 'g1', name: 'Doomed', deviceIds: ['AA:01']);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(_prefs),
          deviceGroupsProvider.overrideWith(
            (ref) => _ExplodingGroupsNotifier(DeviceGroupStore(_prefs)),
          ),
        ],
        child: const MaterialApp(home: GroupEditScreen(group: group)),
      ),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(GroupEditScreen), findsOneWidget);
    expect(find.text('Could not delete this group.'), findsOneWidget);
  });

  testWidgets('a device row is one named checkbox to a screen reader', (
    tester,
  ) async {
    // It used to be two stops: the row, then a checkbox with no name.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_wrap());
    await tester.pump();

    expect(find.byType(CheckboxListTile), findsWidgets);
    final row = tester.getSemantics(
      find.widgetWithText(CheckboxListTile, 'Bulb'),
    );
    expect(
      row,
      isSemantics(hasCheckedState: true, isChecked: false, hasTapAction: true),
    );
    expect(row.getSemanticsData().label, contains('Bulb'));

    await tester.tap(find.text('Bulb'));
    await tester.pump();
    expect(
      tester.getSemantics(find.widgetWithText(CheckboxListTile, 'Bulb')),
      isSemantics(hasCheckedState: true, isChecked: true),
    );
    handle.dispose();
  });
}

/// A notifier whose persistence always fails, for the failed-save path.
class _ExplodingGroupsNotifier extends DeviceGroupsNotifier {
  _ExplodingGroupsNotifier(super.store);

  @override
  Future<void> remove(String id) async {
    throw Exception('disk full');
  }

  @override
  Future<DeviceGroup> create({
    required String name,
    required List<String> deviceIds,
  }) async {
    throw Exception('disk full');
  }
}
