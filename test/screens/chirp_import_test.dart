// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/channel_plan.dart';
import 'package:liberated_bread_mobile/models/radio_channel.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/providers/channel_plan_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/screens/channel_plan_screen.dart';
import 'package:liberated_bread_mobile/screens/radio_screen.dart';
import 'package:liberated_bread_mobile/services/chirp_csv.dart';
import 'package:liberated_bread_mobile/services/file_pick.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/container.dart';
import '../helpers/surface.dart';

RadioChannel _channel(String name, {int hz = 146520000}) =>
    RadioChannel(name: name, rxFreqHz: hz, txFreqHz: hz);

late ProviderContainer _container;

Future<void> _pump(
  WidgetTester tester,
  Widget Function(ChannelPlan plan) screen, {
  required String? csv,
}) async {
  useSurface(tester, const Size(800, 2000));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  _container = testContainer([
    sharedPreferencesProvider.overrideWithValue(prefs),
    prefsSettingsStoreProvider.overrideWith(
      (ref) async => InMemorySettingsStore(),
    ),
    settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
    filePickProvider.overrideWithValue(
      (type) async => csv == null
          ? null
          : (
              name: 'Field day.csv',
              bytes: Uint8List.fromList(utf8.encode(csv)),
            ),
    ),
  ]);
  final plan = await _container
      .read(channelPlansProvider.notifier)
      .create(
        name: 'Mine',
        radioProfileId: uv5gMiniProfile.id,
        channels: [_channel('Old')],
      );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: _container,
      child: MaterialApp(home: screen(plan)),
    ),
  );
  await tester.pumpAndSettle();
}

List<String> _names(String plan) => [
  for (final channel
      in _container
          .read(channelPlansProvider)
          .firstWhere((p) => p.name == plan)
          .channels)
    channel.name,
];

Future<void> _import(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Import CHIRP CSV'));
  await tester.pumpAndSettle();
}

void main() {
  final two = encodeChirpCsv([_channel('One'), _channel('Two')]);

  testWidgets('from the Radio tab it makes a plan named after the file', (
    tester,
  ) async {
    await _pump(tester, (_) => const RadioScreen(), csv: two);
    await _import(tester);
    expect(find.text('Imported 2 channels'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(ChannelPlanScreen), findsOneWidget);
    expect(_names('Field day'), ['One', 'Two']);
    expect(_names('Mine'), ['Old']);
  });

  testWidgets('it says what was left out, what will not work and what did '
      'not fit', (tester) async {
    final room = defaultRadioProfile.channelCapacity;
    final csv = encodeChirpCsv([
      _channel('Low', hz: 46940000),
      for (var i = 0; i < room; i++) _channel('N$i'),
    ]);
    await _pump(
      tester,
      (_) => const RadioScreen(),
      csv:
          '${csv}9999,Air,121.500000,,0.0,,88.5,88.5,023,NN,023,,AM,5,,,,,,\r\n',
    );
    await _import(tester);
    expect(find.text('Imported $room channels'), findsOneWidget);
    expect(find.textContaining('1 channel did not fit'), findsOneWidget);
    expect(find.textContaining('(Low): Receive 46.940 MHz'), findsOneWidget);
    expect(find.textContaining('Air: AM channels'), findsOneWidget);
  });

  testWidgets('into a plan, it adds to the end', (tester) async {
    await _pump(tester, (p) => ChannelPlanScreen(planId: p.id), csv: two);
    await _import(tester);
    await tester.tap(find.text('Add to the end'));
    await tester.pumpAndSettle();
    expect(_names('Mine'), ['Old', 'One', 'Two']);
  });

  testWidgets('replacing asks once more, and can still be called off', (
    tester,
  ) async {
    await _pump(tester, (p) => ChannelPlanScreen(planId: p.id), csv: two);
    await _import(tester);
    await tester.tap(find.text('Replace the channels'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(_names('Mine'), ['Old']);

    await _import(tester);
    await tester.tap(find.text('Replace the channels'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Replace'));
    await tester.pumpAndSettle();
    expect(_names('Mine'), ['One', 'Two']);
  });

  testWidgets('the wrong file is refused in words, and changes nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      (p) => ChannelPlanScreen(planId: p.id),
      csv: 'a,b\n1,2',
    );
    await _import(tester);
    expect(find.textContaining('no Frequency column'), findsOneWidget);
    expect(_names('Mine'), ['Old']);
  });

  testWidgets('choosing no file says nothing', (tester) async {
    await _pump(tester, (_) => const RadioScreen(), csv: null);
    await _import(tester);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
