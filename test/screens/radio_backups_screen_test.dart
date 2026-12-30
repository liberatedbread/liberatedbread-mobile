// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_channel.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/providers/channel_plan_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_backup_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_programmer_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/screens/channel_plan_screen.dart';
import 'package:liberated_bread_mobile/screens/radio_backups_screen.dart';
import 'package:liberated_bread_mobile/services/file_pick.dart';
import 'package:liberated_bread_mobile/services/radio_codec.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_codeplug_backup_store.dart';
import '../fakes/fake_codeplug_decoder.dart';
import '../fakes/in_memory_settings_store.dart';
import '../helpers/container.dart';
import '../helpers/surface.dart';

const _channels = [
  RadioChannel(name: 'ONE', rxFreqHz: 146520000, txFreqHz: 146520000),
];

RadioCodeplug _codeplug(String modelId) => RadioCodeplug(
  modelId: modelId,
  image: Uint8List(8),
  readAt: DateTime(2026, 8, 1, 10),
);

late ProviderContainer _container;
late FakeCodeplugBackupStore _store;
late FakeCodeplugDecoder _decoder;

Future<void> _pump(
  WidgetTester tester, {
  List<RadioCodeplug> backups = const [],
  List<RadioChannel> channels = _channels,
  PickedFile? file,
  bool rightSize = true,
  Future<bool> Function(String modelId)? fits,
  bool canShare = false,
}) async {
  useSurface(tester, const Size(800, 1600));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  _store = FakeCodeplugBackupStore(existing: backups);
  _decoder = FakeCodeplugDecoder(
    DecodedChannels(channels: channels, hadGaps: false),
  );
  _container = testContainer([
    sharedPreferencesProvider.overrideWithValue(prefs),
    prefsSettingsStoreProvider.overrideWith(
      (ref) async => InMemorySettingsStore(),
    ),
    codeplugBackupStoreProvider.overrideWithValue(_store),
    codeplugDecoderProvider.overrideWithValue(_decoder),
    filePickProvider.overrideWithValue((type) async => file),
    imageSizeCheckProvider.overrideWithValue((_, _) async => rightSize),
    backupFirmwareCheckProvider.overrideWithValue(
      (modelId, _) async => await fits?.call(modelId) ?? true,
    ),
    hasShareSheetProvider.overrideWithValue(canShare),
  ]);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: _container,
      child: const MaterialApp(home: RadioBackupsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openFile(WidgetTester tester) async {
  await tester.tap(find.text('Open a backup file'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a backup opens as a new plan', (tester) async {
    await _pump(tester, backups: [_codeplug(uv5rMiniProfile.id)]);
    expect(find.text(uv5rMiniProfile.displayName), findsOneWidget);
    expect(find.textContaining('2026-08-01 10:00'), findsOneWidget);

    await tester.tap(find.byTooltip('Open as a new plan'));
    await tester.pumpAndSettle();

    expect(find.byType(ChannelPlanScreen), findsOneWidget);
    final plan = _container.read(channelPlansProvider).single;
    expect(plan.channels, _channels);
    expect(plan.radioProfileId, uv5rMiniProfile.id);
    expect(find.textContaining('1 channel read into'), findsOneWidget);
  });

  testWidgets('one with no channels makes no plan, and says so', (
    tester,
  ) async {
    await _pump(
      tester,
      backups: [_codeplug(uv5rMiniProfile.id)],
      channels: const [],
    );
    await tester.tap(find.byTooltip('Open as a new plan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This backup has no channels'), findsOneWidget);
    expect(_container.read(channelPlansProvider), isEmpty);
  });

  testWidgets('a plan made of a backup fits its radio', (tester) async {
    final channel = _channels.single.copyWith(name: 'A' * 40);
    await _pump(
      tester,
      backups: [_codeplug(uv5rMiniProfile.id)],
      channels: List.filled(uv5rMiniProfile.channelCapacity + 1, channel),
    );
    await tester.tap(find.byTooltip('Open as a new plan'));
    await tester.pumpAndSettle();
    final plan = _container.read(channelPlansProvider).single;
    expect(plan.channels, hasLength(uv5rMiniProfile.channelCapacity));
    expect(plan.channels.first.name, 'A' * uv5rMiniProfile.nameLength);
  });

  testWidgets('one filed under a sibling opens as the radio it is from', (
    tester,
  ) async {
    await _pump(
      tester,
      backups: [_codeplug(uv5rProfile.id)],
      fits: (modelId) async => modelId == uv82hpProfile.id,
    );
    await tester.tap(find.byTooltip('Open as a new plan'));
    await tester.pumpAndSettle();
    expect(_decoder.askedAs, [uv82hpProfile.id]);
    expect(
      _container.read(channelPlansProvider).single.radioProfileId,
      uv82hpProfile.id,
    );
  });

  testWidgets('a model this build does not know can only be shared', (
    tester,
  ) async {
    await _pump(tester, backups: [_codeplug('some-radio')], canShare: true);
    expect(find.textContaining('some-radio'), findsOneWidget);
    expect(find.byTooltip('Open as a new plan'), findsNothing);
    expect(find.byTooltip('Share backup'), findsOneWidget);
  });

  group('a file', () {
    PickedFile file(String name) => (name: name, bytes: Uint8List(8));

    testWidgets('opens as the model its name says, and joins no backups', (
      tester,
    ) async {
      await _pump(
        tester,
        file: file('${uv5rMiniProfile.id}_1785000000000.bin'),
      );
      await _openFile(tester);
      expect(find.text(uv5rMiniProfile.displayName), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Open'));
      await tester.pumpAndSettle();
      expect(_container.read(channelPlansProvider).single.channels, _channels);
      expect(await _store.list(), isEmpty);
    });

    testWidgets('with a name that says nothing, has to be told', (
      tester,
    ) async {
      await _pump(tester, file: file('radio.bin'));
      await _openFile(tester);
      final open = find.widgetWithText(FilledButton, 'Open');
      expect(tester.widget<FilledButton>(open).onPressed, isNull);
      await tester.tap(find.byType(DropdownButtonFormField<RadioProfile>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(uv5rMiniProfile.displayName).last);
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(_container.read(channelPlansProvider).single.name, 'radio');
    });

    testWidgets('of the wrong size is not opened', (tester) async {
      await _pump(
        tester,
        file: file('${uv5rMiniProfile.id}_1.bin'),
        rightSize: false,
      );
      await _openFile(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not the size'), findsOneWidget);
      expect(_decoder.askedAs, isEmpty);
      expect(_container.read(channelPlansProvider), isEmpty);
    });

    testWidgets('from another radio than the one chosen is not opened', (
      tester,
    ) async {
      await _pump(
        tester,
        file: file('${uv5rProfile.id}_1.bin'),
        fits: (_) async => false,
      );
      await _openFile(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('does not say it is from'), findsOneWidget);
      expect(_decoder.askedAs, isEmpty);
    });
  });
}
