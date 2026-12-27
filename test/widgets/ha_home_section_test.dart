// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ha_config.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_home_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/screens/ha_entity_picker_screen.dart';
import 'package:liberated_bread_mobile/screens/saved_devices_screen.dart';
import 'package:liberated_bread_mobile/services/ws_control_service.dart';
import 'package:liberated_bread_mobile/widgets/ha_entity_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_home_assistant.dart';
import '../fakes/in_memory_settings_store.dart';

const _config = HaConfig(
  baseUrl: 'http://192.168.1.5:8123',
  token: 'tok',
  deviceId: 'dev1',
  webhookId: 'wh-1',
);

void main() {
  late FakeHomeAssistant ha;
  setUp(() {
    ha = FakeHomeAssistant()
      ..states.addAll({
        'light.bed': (
          'on',
          {
            'friendly_name': 'Bed light',
            'brightness': 128,
            'supported_color_modes': ['brightness'],
          },
        ),
        'switch.kettle': ('off', {'friendly_name': 'Kettle'}),
        'scene.film': ('unknown', {'friendly_name': 'Film night'}),
      })
      ..registry = [
        {'ei': 'light.bed', 'ai': 'bed'},
        {'ei': 'switch.kettle', 'ai': 'kitchen'},
      ]
      ..areas = [
        {'area_id': 'kitchen', 'name': 'Kitchen'},
        {'area_id': 'bed', 'name': 'Bedroom'},
      ];
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    List<String> chosen = const [],
    bool connected = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      'saved_ha_entities_v1': jsonEncode([
        for (final id in chosen) {'entityId': id, 'name': 'Saved $id'},
      ]),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(FakeBleService()),
          sharedPreferencesProvider.overrideWithValue(prefs),
          haSocketConnectProvider.overrideWithValue(ha.connect),
          settingsStoreProvider.overrideWithValue(
            InMemorySettingsStore({
              if (connected)
                HaConfigNotifier.configKey: jsonEncode(_config.toJson()),
            }),
          ),
        ],
        child: const MaterialApp(home: SavedDevicesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(SavedDevicesScreen)),
      listen: false,
    );
  }

  Map<String, dynamic> call(String service, String id, [Object? data]) => {
    'domain': service.split('.').first,
    'service': service.split('.').last,
    'service_data': ?data,
    'target': {'entity_id': id},
  };
  List<Map<String, dynamic>> calls() => [
    for (final c in ha.calls)
      {...c}..removeWhere((k, _) => k == 'id' || k == 'type'),
  ];

  testWidgets('without Home Assistant there is no trace of it', (tester) async {
    await pump(tester, connected: false, chosen: ['light.bed']);
    expect(find.text('Home Assistant'), findsNothing);
    expect(find.text('No saved devices yet'), findsOneWidget);
    expect(ha.urls, isEmpty);
  });

  testWidgets('choosing by room puts devices on the Saved tab', (tester) async {
    await pump(tester);
    // Set up, but nothing chosen: nothing to hold a connection open for.
    expect(ha.urls, isEmpty);
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();

    final rooms = ['Bedroom', 'Kitchen', 'No room'];
    final tops = [for (final r in rooms) tester.getTopLeft(find.text(r)).dy];
    expect(tops, [...tops]..sort());

    await tester.enterText(find.byType(TextField), 'kitch');
    await tester.pumpAndSettle();
    expect(find.text('Bed light'), findsNothing);
    await tester.tap(find.text('Kettle'));
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bed light'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(HaEntityPickerScreen), findsNothing);
    expect(find.byType(HaEntityCard), findsNWidgets(2));
    expect(find.text('Bedroom · On, 50%'), findsOneWidget);
    expect(find.text('Kitchen · Off'), findsOneWidget);
  });

  testWidgets('leaving without saving changes nothing', (tester) async {
    final container = await pump(tester, chosen: ['light.bed']);
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kettle'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      container.read(savedHaEntitiesProvider).single.entityId,
      'light.bed',
    );
  });

  testWidgets('one that is gone says so, and can be let go of', (tester) async {
    final container = await pump(tester, chosen: ['light.old', 'light.bed']);
    expect(find.text('Saved light.old'), findsOneWidget);
    expect(find.text('Not in Home Assistant any more'), findsOneWidget);
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Saved light.old'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Saved light.old'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      container.read(savedHaEntitiesProvider).single.entityId,
      'light.bed',
    );
  });

  testWidgets('switching shows at once and follows Home Assistant', (
    tester,
  ) async {
    await pump(tester, chosen: ['switch.kettle']);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.pump();
    expect(calls(), [call('switch.turn_on', 'switch.kettle')]);
    ha.change('switch.kettle', 'on');
    await tester.pumpAndSettle();
    expect(find.text('On'), findsOneWidget);
  });

  testWidgets('one that never moved goes back after a while', (tester) async {
    await pump(tester, chosen: ['switch.kettle']);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('a refusal is told and undone', (tester) async {
    ha.refusals['call_service'] = {
      'code': 'unauthorized',
      'message': 'Unauthorized',
    };
    await pump(tester, chosen: ['switch.kettle']);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.textContaining('is not allowed to do that'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('brightness is sent once, on letting go', (tester) async {
    await pump(tester, chosen: ['light.bed', 'switch.kettle']);
    expect(find.byType(Slider), findsOneWidget);
    final slider = tester.getRect(find.byType(Slider));
    final drag = await tester.startGesture(slider.center);
    for (var i = 0; i < 5; i++) {
      await drag.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    expect(ha.calls, isEmpty);
    await drag.moveTo(slider.centerRight);
    await drag.up();
    await tester.pumpAndSettle();
    expect(calls(), [
      call('light.turn_on', 'light.bed', {'brightness_pct': 100}),
    ]);
    ha.change('light.bed', 'off');
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('a scene can be activated though its state is unknown', (
    tester,
  ) async {
    await pump(tester, chosen: ['scene.film']);
    await tester.tap(find.byTooltip('Activate Film night'));
    await tester.pumpAndSettle();
    expect(calls(), [call('scene.turn_on', 'scene.film')]);
  });

  testWidgets(
    'no answer from the device is not no answer from Home Assistant',
    (tester) async {
      await pump(tester, chosen: ['switch.kettle']);
      ha.change('switch.kettle', 'unavailable');
      await tester.pumpAndSettle();
      expect(find.text('Unavailable'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
      expect(find.text('Retry'), findsNothing);

      ha.change('switch.kettle', 'on');
      ha.unreachable = const WsConnectionException('gone');
      await tester.pump();
      await ha.socket.hangUp();
      await tester.pumpAndSettle();
      expect(find.text('Last known: On'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
      expect(find.textContaining('Could not reach the server'), findsOneWidget);

      ha.unreachable = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNotNull);
    },
  );

  testWidgets('lets go in the background and comes back', (tester) async {
    await pump(tester, chosen: ['light.bed']);
    void go(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    go([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    await tester.pump(const Duration(minutes: 5));
    expect(ha.sockets.single.closed, isTrue);
    go([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await tester.pumpAndSettle();
    expect(ha.sockets, hasLength(2));
    expect(find.text('On, 50%'), findsOneWidget);
  });

  testWidgets('a list that cannot be had can be asked for again', (
    tester,
  ) async {
    await pump(tester);
    ha.unreachable = const WsConnectionException('gone');
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not reach the server'), findsOneWidget);
    ha.unreachable = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Bed light'), findsOneWidget);
  });
}
