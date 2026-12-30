// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/channel_plan.dart';
import 'package:liberated_bread_mobile/models/radio_channel.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/providers/channel_plan_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/screens/channel_plan_screen.dart';
import 'package:liberated_bread_mobile/screens/radio_device_screen.dart';
import 'package:liberated_bread_mobile/services/plan_export_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/container.dart';
import '../helpers/surface.dart';

/// An exporter that records rather than writing, so no widget test does real
/// file I/O -- which never completes inside `testWidgets`' fake-async zone.
class _RecordingExportService implements PlanExportService {
  final List<ChannelPlan> exported = [];
  Object? error;

  @override
  Future<ExportedFile> exportChirpCsv(ChannelPlan plan) async {
    final failure = error;
    if (failure != null) throw failure;
    exported.add(plan);
    return ExportedFile(
      file: File('/tmp/${PlanExportService.fileNameFor(plan)}.csv'),
      displayName: '${PlanExportService.fileNameFor(plan)}.csv',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, Object> _seed({
  int channels = 3,
  bool unlock = false,
  String profileId = 'uv-5r-mini',
  String name = 'Local repeaters',
}) => {
  'radio_channel_plans_v1': jsonEncode([
    {
      'id': 'p1',
      'name': name,
      'radioProfileId': profileId,
      'channels': [
        for (var i = 0; i < channels; i++)
          {
            'name': 'CH$i',
            'rx': 146940000 + i * 25000,
            'tx': 146340000 + i * 25000,
          },
      ],
      if (unlock) 'builtWithTxUnlock': true,
      'createdAt': '2026-08-01T00:00:00.000Z',
      'modifiedAt': '2026-08-02T00:00:00.000Z',
    },
  ]),
};

class _Harness {
  final _RecordingExportService exporter;
  final List<ExportedFile> shared;

  /// The share-sheet anchor each share was given.
  final List<Rect?> origins;
  final ProviderContainer container;

  _Harness(this.exporter, this.shared, this.origins, this.container);
}

Future<_Harness> _pump(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  Object? exportError,
  double textScale = 1,
  bool behindLauncher = false,
  bool shareSheet = false,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sharedPrefs = await SharedPreferences.getInstance();
  final exporter = _RecordingExportService()..error = exportError;
  final shared = <ExportedFile>[];
  final origins = <Rect?>[];

  final container = testContainer([
    sharedPreferencesProvider.overrideWithValue(sharedPrefs),
    prefsSettingsStoreProvider.overrideWith(
      (ref) async => InMemorySettingsStore(),
    ),
    planExportServiceProvider.overrideWithValue(exporter),
    fileShareProvider.overrideWithValue((files, {origin}) async {
      shared.add(files.single);
      origins.add(origin);
    }),
    if (shareSheet) hasShareSheetProvider.overrideWithValue(true),
  ]);

  const screen = ChannelPlanScreen(planId: 'p1');
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        key: UniqueKey(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: behindLauncher
                ? Scaffold(
                    body: Center(
                      child: TextButton(
                        onPressed: () => Navigator.of(
                          context,
                        ).push(MaterialPageRoute<void>(builder: (_) => screen)),
                        child: const Text('Open plan'),
                      ),
                    ),
                  )
                : screen,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(exporter, shared, origins, container);
}

void main() {
  group('channelRangeProblem', () {
    // Broadcast FM is in every profile's rxRanges but is a separate
    // receiver on these radios: a memory channel there is one the radio
    // cannot use, receive-only or not.
    for (final profile in radioProfiles) {
      test('${profile.displayName} refuses a broadcast-FM channel', () {
        expect(
          channelRangeProblem(
            profile,
            rxFreqHz: 101100000,
            txFreqHz: 101100000,
            rxOnly: false,
          ),
          contains('Receive 101.100 MHz'),
        );
        expect(
          channelRangeProblem(
            profile,
            rxFreqHz: 101100000,
            txFreqHz: 101100000,
            rxOnly: true,
          ),
          isNotNull,
        );
        expect(
          channelRangeProblem(
            profile,
            rxFreqHz: 146520000,
            txFreqHz: 101100000,
            rxOnly: false,
          ),
          contains('Transmit 101.100 MHz'),
        );
      });

      // Every codec stores a frequency in 10 Hz steps and refuses a finer
      // one -- but only at write time, after the radio was read and backed
      // up. The editor and the write gate ask this first.
      test('${profile.displayName} refuses a frequency finer than 10 Hz', () {
        expect(
          channelRangeProblem(
            profile,
            rxFreqHz: 146520005,
            txFreqHz: 146520005,
            rxOnly: false,
          ),
          contains('Receive 146.520005 MHz is finer than'),
        );
        expect(
          channelRangeProblem(
            profile,
            rxFreqHz: 146520000,
            txFreqHz: 146520005,
            rxOnly: false,
          ),
          contains('Transmit 146.520005 MHz is finer than'),
        );
        // A receive-only channel's transmit frequency is never written.
        expect(
          channelRangeProblem(
            profile,
            rxFreqHz: 146520000,
            txFreqHz: 146520005,
            rxOnly: true,
          ),
          isNull,
        );
        // Ten hertz is what the radio holds; 12.5 kHz steps are tens.
        for (final hz in [146520010, 462562500]) {
          expect(
            channelRangeProblem(
              profile,
              rxFreqHz: hz,
              txFreqHz: hz,
              rxOnly: false,
            ),
            isNull,
            reason: '$hz',
          );
        }
      });

      test('${profile.displayName} still takes 2 m and 70 cm channels', () {
        for (final hz in [146520000, 446000000]) {
          expect(
            channelRangeProblem(
              profile,
              rxFreqHz: hz,
              txFreqHz: hz,
              rxOnly: false,
            ),
            isNull,
          );
        }
      });
    }

    test('the Pro keeps HF and airband in its memory-channel ranges', () {
      final ranges = memoryChannelRanges(rt950ProProfile);
      expect(ranges, hasLength(4));
      expect(rangesContain(ranges, 27601250), isTrue);
      expect(rangesContain(ranges, 121500000), isTrue);
      expect(rangesContain(ranges, 101100000), isFalse);
    });

    test('a write names the Pro\'s airband and 6 m transmitters', () {
      const channels = [
        RadioChannel(name: '2M', rxFreqHz: 146520000, txFreqHz: 146520000),
        RadioChannel(name: 'AIR', rxFreqHz: 121500000, txFreqHz: 121500000),
        RadioChannel(
          name: 'ATIS',
          rxFreqHz: 127000000,
          txFreqHz: 127000000,
          rxOnly: true,
        ),
        RadioChannel(name: '6M', rxFreqHz: 50125000, txFreqHz: 50125000),
      ];
      final outside = channelsTransmittingOutsideFactoryRange(
        rt950ProProfile,
        channels,
      );
      expect(
        [for (final (n, c) in outside) (n, c.name)],
        [(2, 'AIR'), (4, '6M')],
      );
    });

    test('memory ranges are receive ranges with broadcast FM left out', () {
      for (final profile in radioProfiles) {
        final ranges = memoryChannelRanges(profile);
        expect(ranges, isNotEmpty);
        expect(profile.rxRanges, containsAll(ranges));
        expect(rangesContain(ranges, 101100000), isFalse);
        // Exactly one range (the FM receiver) is left out: a usable band
        // starting at or below the 108 MHz cut-off would otherwise vanish
        // from the editor and the write gate without a failing test.
        expect(ranges, hasLength(profile.rxRanges.length - 1));
      }
    });
  });

  testWidgets('lists channels with slot numbers and a capacity readout', (
    tester,
  ) async {
    await _pump(tester, prefs: _seed());
    expect(find.text('Local repeaters'), findsOneWidget);
    expect(find.text('CH0'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.textContaining('3 of 999 channels'), findsOneWidget);
  });

  testWidgets('shows each channel\'s frequency, offset and mode', (
    tester,
  ) async {
    await _pump(tester, prefs: _seed(channels: 1));
    expect(find.textContaining('146.940 MHz'), findsOneWidget);
    expect(find.textContaining('−0.600'), findsOneWidget);
    expect(find.textContaining('FM'), findsOneWidget);
  });

  testWidgets('an empty plan says how to fill it', (tester) async {
    await _pump(tester, prefs: _seed(channels: 0));
    expect(find.textContaining('No channels yet'), findsOneWidget);
  });

  testWidgets('a plan that no longer exists says so rather than crashing', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('This plan no longer exists.'), findsOneWidget);
  });

  testWidgets('banners a plan built with the transmit range widened', (
    tester,
  ) async {
    await _pump(tester, prefs: _seed(unlock: true));
    expect(find.textContaining('transmit range widened'), findsOneWidget);
    expect(find.textContaining('your own licence'), findsOneWidget);
  });

  testWidgets('an ordinary plan carries no banner', (tester) async {
    await _pump(tester, prefs: _seed());
    expect(find.textContaining('transmit range widened'), findsNothing);
  });

  group('multi-select', () {
    testWidgets('deletes the ticked slots', (tester) async {
      final harness = await _pump(tester, prefs: _seed());

      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pumpAndSettle();
      expect(find.text('0 selected'), findsOneWidget);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      final plan = harness.container.read(channelPlansProvider).single;
      expect(plan.channels, hasLength(2));
      expect(plan.channels.first.name, 'CH1');
      // ...and the mode closes itself once the work is done.
      expect(find.text('Local repeaters'), findsOneWidget);
    });

    testWidgets('cancelling deletion preserves the channels and selection', (
      tester,
    ) async {
      final harness = await _pump(tester, prefs: _seed());
      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.text('Delete 1 selected channel?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(
        harness.container.read(channelPlansProvider).single.channels,
        hasLength(3),
      );
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.text('CH0'), findsOneWidget);
    });

    testWidgets(
      'a long-press drag cannot move a row out from under its tick',
      (tester) async {
        // Regression: the SDK's default drag handles made a long-press
        // anywhere on a row start a reorder, select mode or not. Ticks are
        // slot indices, so dragging CH2 above the ticked CH1 left the tick
        // on slot 1 — now CH2 — and "Delete selected" removed CH2.
        final harness = await _pump(tester, prefs: _seed());
        await tester.tap(find.byIcon(Icons.checklist));
        await tester.pumpAndSettle();
        await tester.tap(find.text('CH1'));
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('CH2')),
        );
        await tester.pump(kLongPressTimeout + kPressTimeout);
        await gesture.moveTo(tester.getCenter(find.text('CH0')));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        List<String> names() => [
          for (final channel
              in harness.container.read(channelPlansProvider).single.channels)
            channel.name,
        ];
        expect(names(), ['CH0', 'CH1', 'CH2']);

        await tester.tap(find.byIcon(Icons.delete_outline));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(names(), ['CH0', 'CH2']);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'a desktop row has one drag handle, not the SDK\'s second',
      (tester) async {
        await _pump(tester, prefs: _seed());
        expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets('outside it, the trailing handle still reorders', (
      tester,
    ) async {
      final harness = await _pump(tester, prefs: _seed());
      final handles = find.byType(ReorderableDragStartListener);
      expect(tester.getSize(handles.first), const Size(48, 48));
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == 'Reorder CH2',
        ),
        findsOneWidget,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.drag_handle).at(2)),
      );
      await tester.pump();
      final to = tester.getCenter(find.text('CH1'));
      final from = tester.getCenter(find.byIcon(Icons.drag_handle).at(2));
      // In steps, so the drag clears the touch slop before it travels.
      for (var i = 1; i <= 10; i++) {
        await gesture.moveTo(
          Offset(from.dx, from.dy + (to.dy - from.dy) * i / 10),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        [
          for (final channel
              in harness.container.read(channelPlansProvider).single.channels)
            channel.name,
        ],
        ['CH0', 'CH2', 'CH1'],
      );
    });

    testWidgets('its close button is named for a screen reader', (
      tester,
    ) async {
      await _pump(tester, prefs: _seed());
      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancel selection'), findsOneWidget);
    });

    testWidgets('can be left without deleting anything', (tester) async {
      final harness = await _pump(tester, prefs: _seed());
      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      expect(
        harness.container.read(channelPlansProvider).single.channels,
        hasLength(3),
      );
      expect(find.text('Local repeaters'), findsOneWidget);
    });

    testWidgets('is not offered for an empty plan', (tester) async {
      await _pump(tester, prefs: _seed(channels: 0));
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.checklist),
            )
            .onPressed,
        isNull,
      );
    });
  });

  group('adding a channel', () {
    /// Open the sheet and type a simplex channel in; the caller saves.
    Future<void> typeIn(WidgetTester tester, String name, String mhz) async {
      await tester.tap(find.byTooltip('Add channel'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name'), name);
      await tester.enterText(
        find.widgetWithText(TextField, 'Receive (MHz)'),
        mhz,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Transmit (MHz)'),
        mhz,
      );
    }

    testWidgets('is offered for an empty plan', (tester) async {
      // The one action that must work with nothing in the plan: it is the
      // only way to fill one by hand.
      await _pump(tester, prefs: _seed(channels: 0));
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add))
            .onPressed,
        isNotNull,
      );
      expect(find.textContaining('Tap + to add one'), findsOneWidget);
    });

    testWidgets('opens a blank sheet, not one pre-filled with a frequency', (
      tester,
    ) async {
      await _pump(tester, prefs: _seed(channels: 0));
      await tester.tap(find.byTooltip('Add channel'));
      await tester.pumpAndSettle();

      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        expect(field.controller?.text, isEmpty);
      }
      expect(find.text('0.000'), findsNothing);
    });

    testWidgets('appends a typed-in channel to an empty plan', (tester) async {
      final harness = await _pump(tester, prefs: _seed(channels: 0));
      await typeIn(tester, 'Calling', '146.520');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      final channel = harness.container
          .read(channelPlansProvider)
          .single
          .channels
          .single;
      expect(channel.name, 'Calling');
      expect(channel.rxFreqHz, 146520000);
      expect(channel.txFreqHz, 146520000);
      expect(find.text('Calling'), findsOneWidget);
      expect(find.textContaining('No channels yet'), findsNothing);
    });

    testWidgets('reads a decimal comma as the point', (tester) async {
      // The comma is a decimal point only where the locale writes one.
      tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      // An iOS decimal pad in de/fr/es/it/pt/nl has a comma key and no
      // period, so "146,940" was the only way to type the frequency there,
      // and it was refused as not looking like 146.940.
      final harness = await _pump(tester, prefs: _seed(channels: 0));
      await tester.tap(find.byTooltip('Add channel'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Rpt');
      await tester.enterText(
        find.widgetWithText(TextField, 'Receive (MHz)'),
        '146,940',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Transmit (MHz)'),
        '146,34',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('should look like'), findsNothing);
      final channel = harness.container
          .read(channelPlansProvider)
          .single
          .channels
          .single;
      expect(channel.rxFreqHz, 146940000);
      expect(channel.txFreqHz, 146340000);
    });

    testWidgets('refuses to save without a frequency', (tester) async {
      final harness = await _pump(tester, prefs: _seed(channels: 0));
      await tester.tap(find.byTooltip('Add channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('should look like'), findsOneWidget);
      expect(
        harness.container.read(channelPlansProvider).single.channels,
        isEmpty,
      );
    });

    testWidgets('cancelling adds nothing', (tester) async {
      final harness = await _pump(tester, prefs: _seed(channels: 0));
      await typeIn(tester, 'Calling', '146.520');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(
        harness.container.read(channelPlansProvider).single.channels,
        isEmpty,
      );
      expect(find.textContaining('No channels yet'), findsOneWidget);
    });

    testWidgets('says so when the plan is full', (tester) async {
      // A UV-5R holds 128; the screen says so the moment + is tapped, before
      // anyone types a channel in that the provider would refuse.
      final harness = await _pump(
        tester,
        prefs: _seed(channels: 128, profileId: 'uv5r'),
      );
      await tester.tap(find.byTooltip('Add channel'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
      expect(find.textContaining('Did not fit'), findsOneWidget);
      expect(find.textContaining('holds 128'), findsOneWidget);
      expect(
        harness.container.read(channelPlansProvider).single.channels,
        hasLength(128),
      );
    });
  });

  group('editing a channel', () {
    testWidgets('opens a sheet seeded from the channel', (tester) async {
      await _pump(tester, prefs: _seed(channels: 1));
      await tester.tap(find.text('CH0'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, 'CH0'), findsOneWidget);
      expect(find.widgetWithText(TextField, '146.940'), findsOneWidget);
      expect(find.textContaining('shows 12 characters'), findsOneWidget);
    });

    testWidgets('saves an edit back to the plan', (tester) async {
      final harness = await _pump(tester, prefs: _seed(channels: 1));
      await tester.tap(find.text('CH0'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'CH0'), 'Renamed');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(
        harness.container
            .read(channelPlansProvider)
            .single
            .channels
            .single
            .name,
        'Renamed',
      );
    });

    testWidgets('refuses a frequency that is not one', (tester) async {
      await _pump(tester, prefs: _seed(channels: 1));
      await tester.tap(find.text('CH0'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '146.940'),
        'about 146',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('should look like'), findsOneWidget);
    });

    // Only "> 0" used to be checked: a dropped digit was saved and written
    // as a channel the radio cannot tune, and an extra one failed every
    // Write after a full read and backup.
    testWidgets('refuses a receive frequency the radio cannot tune', (
      tester,
    ) async {
      final harness = await _pump(tester, prefs: _seed(channels: 1));
      await tester.tap(find.text('CH0'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '146.940'),
        '46.940',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Receive 46.940 MHz is outside what a'),
        findsOneWidget,
      );
      final channel = harness.container
          .read(channelPlansProvider)
          .single
          .channels
          .single;
      expect(channel.rxFreqHz, 146940000);
    });

    testWidgets('refuses a transmit frequency the radio cannot tune', (
      tester,
    ) async {
      final harness = await _pump(tester, prefs: _seed(channels: 1));
      await tester.tap(find.text('CH0'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '146.340'),
        '1462.550',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Transmit 1462.550 MHz'), findsOneWidget);
      final channel = harness.container
          .read(channelPlansProvider)
          .single
          .channels
          .single;
      expect(channel.txFreqHz, 146340000);
    });

    testWidgets(
      'all three power levels fit and Low saves at narrow large text',
      (tester) async {
        useSurface(tester, const Size(320, 844));
        final harness = await _pump(
          tester,
          prefs: _seed(channels: 1, profileId: uv32Profile.id),
          textScale: 1.3,
        );
        await tester.tap(find.text('CH0'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.getRect(find.text('Low')).right, lessThanOrEqualTo(320));
        await tester.tap(find.text('Low'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(
          harness.container
              .read(channelPlansProvider)
              .single
              .channels
              .single
              .power,
          PowerLevel.low,
        );
      },
    );

    // Saved, it failed only at write time, in the codec, after the radio
    // was read and backed up.
    testWidgets('refuses a frequency finer than the radio stores', (
      tester,
    ) async {
      final harness = await _pump(tester, prefs: _seed(channels: 1));
      await tester.tap(find.text('CH0'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '146.940'),
        '146.940005',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Receive 146.940005 MHz is finer than'),
        findsOneWidget,
      );
      final channel = harness.container
          .read(channelPlansProvider)
          .single
          .channels
          .single;
      expect(channel.rxFreqHz, 146940000);
    });

    testWidgets('a receive-only channel drops its transmit tone', (
      tester,
    ) async {
      final harness = await _pump(tester, prefs: _seed(channels: 1));
      await tester.tap(find.text('CH0'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(SwitchListTile, 'Receive only'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      final channel = harness.container
          .read(channelPlansProvider)
          .single
          .channels
          .single;
      expect(channel.rxOnly, isTrue);
      expect(channel.txFreqHz, channel.rxFreqHz);
      expect(channel.txTone.isNone, isTrue);
    });

    group('tones and scanning', () {
      Future<_Harness> open(WidgetTester tester, RadioChannel channel) async {
        useSurface(tester, const Size(800, 2000));
        final harness = await _pump(tester, prefs: _seed(channels: 1));
        final plan = harness.container.read(channelPlansProvider).single;
        await harness.container
            .read(channelPlansProvider.notifier)
            .replaceChannels(plan.id, [channel], profile: uv5gMiniProfile);
        await tester.pumpAndSettle();
        await tester.tap(find.text(channel.name));
        await tester.pumpAndSettle();
        return harness;
      }

      Future<RadioChannel> save(WidgetTester tester, _Harness harness) async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        return harness.container
            .read(channelPlansProvider)
            .single
            .channels
            .single;
      }

      const plain = RadioChannel(
        name: 'Rpt',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
      );

      testWidgets('gives a repeater its access tone', (tester) async {
        final harness = await open(tester, plain);
        await tester.tap(find.text('CTCSS').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('100.0 Hz'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('103.5 Hz').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('103.5 Hz').last);
        await tester.pumpAndSettle();
        expect(
          await save(tester, harness),
          plain.copyWith(txTone: const ToneSetting.ctcss(1035)),
        );
      });

      testWidgets('sets an inverted DCS squelch, and leaves it out of the '
          'scan', (tester) async {
        final harness = await open(tester, plain);
        await tester.tap(find.text('DCS').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(SwitchListTile, 'Inverted'));
        await tester.tap(
          find.widgetWithText(SwitchListTile, 'Include in scan'),
        );
        await tester.pumpAndSettle();
        expect(
          await save(tester, harness),
          plain.copyWith(
            rxTone: const ToneSetting.dcs(23, inverted: true),
            skip: true,
          ),
        );
      });

      testWidgets('takes a tone off', (tester) async {
        final harness = await open(
          tester,
          plain.copyWith(rxTone: const ToneSetting.ctcss(1000)),
        );
        await tester.tap(find.text('None').last);
        await tester.pumpAndSettle();
        expect(await save(tester, harness), plain);
      });

      testWidgets('keeps a tone that is not on the list', (tester) async {
        final odd = plain.copyWith(txTone: const ToneSetting.ctcss(1001));
        final harness = await open(tester, odd);
        expect(find.text('100.1 Hz'), findsOneWidget);
        expect(await save(tester, harness), odd);
      });

      testWidgets('receive only sends no tone, and still listens for one', (
        tester,
      ) async {
        final harness = await open(
          tester,
          plain.copyWith(
            txTone: const ToneSetting.ctcss(1000),
            rxTone: const ToneSetting.ctcss(1035),
          ),
        );
        await tester.tap(find.widgetWithText(SwitchListTile, 'Receive only'));
        await tester.pumpAndSettle();
        expect(find.text('100.0 Hz'), findsNothing);
        final saved = await save(tester, harness);
        expect(saved.txTone, ToneSetting.none);
        expect(saved.rxTone, const ToneSetting.ctcss(1035));
      });

      testWidgets('fits a small phone at a large text size', (tester) async {
        useSurface(tester, const Size(320, 640));
        await _pump(tester, prefs: _seed(channels: 1), textScale: 2);
        await tester.tap(find.text('CH0'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('DCS').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('DCS').last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    });
  });

  group('export', () {
    testWidgets('hands the plan to the exporter', (tester) async {
      final harness = await _pump(tester, prefs: _seed());
      await tester.tap(find.byIcon(Icons.ios_share));
      await tester.pumpAndSettle();

      expect(harness.exporter.exported, hasLength(1));
      expect(harness.exporter.exported.single.name, 'Local repeaters');
    });

    testWidgets('is not offered for an empty plan', (tester) async {
      await _pump(tester, prefs: _seed(channels: 0));
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.ios_share),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('says so when it fails', (tester) async {
      await _pump(tester, prefs: _seed(), exportError: StateError('disk full'));
      await tester.tap(find.byIcon(Icons.ios_share));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not export'), findsOneWidget);
    });
  });

  group('programming a radio', () {
    const savedRadios =
        '[{"transport":"ble","id":"AA:BB","name":"Base radio",'
        '"lastSeen":"2026-09-01T12:00:00.000","radioProfileId":"uv-5r-mini"},'
        '{"transport":"usb","id":"/dev/ttyUSB0","name":"Cable radio",'
        '"lastSeen":"2026-09-01T12:00:00.000","radioProfileId":"uv5r"}]';

    testWidgets(
      'offers the saved radios that can take the plan, and opens one with it',
      (tester) async {
        await _pump(
          tester,
          prefs: {..._seed(), 'saved_radios_v1': savedRadios},
        );
        await tester.tap(find.byTooltip('Program radio'));
        await tester.pumpAndSettle();

        expect(find.text('Base radio'), findsOneWidget);
        expect(
          find.text('Cable radio'),
          findsNothing,
          reason: 'a UV-5R Mini plan goes over Bluetooth, not a cable',
        );

        await tester.tap(find.text('Base radio'));
        await tester.pumpAndSettle();
        final screen = tester.widget<RadioDeviceScreen>(
          find.byType(RadioDeviceScreen),
        );
        expect(screen.target.id, 'AA:BB');
        expect(screen.planId, 'p1');
        expect(screen.initialProfile?.id, 'uv-5r-mini');
        expect(find.text('Write "Local repeaters"'), findsOneWidget);
      },
    );

    testWidgets('with none saved, says where radios are found', (tester) async {
      await _pump(tester, prefs: _seed());
      await tester.tap(find.byTooltip('Program radio'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('No Baofeng UV-5R Mini saved yet'),
        findsOneWidget,
      );
      expect(find.textContaining('Nearby'), findsOneWidget);
      expect(find.textContaining('USB tab'), findsOneWidget);
    });
  });

  group('export hands the share sheet an anchor', () {
    // An iPad shows the sheet as a popover and refuses to without one: the
    // export used to end in "Could not export this plan." on every iPad.
    testWidgets('the Export button\'s own rectangle, on a wide bar', (
      tester,
    ) async {
      useSurface(tester, const Size(1024, 1366));
      final harness = await _pump(
        tester,
        prefs: _seed(name: 'Weekend'),
        shareSheet: true,
      );

      final button = find.byTooltip('Export as CHIRP CSV');
      final expected = tester.getRect(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(harness.shared, hasLength(1));
      // The control's tap target: its visible rectangle plus the padding
      // that brings it up to 48 pt.
      expect(
        harness.origins.single!.inflate(0.5).contains(expected.topLeft),
        isTrue,
      );
      expect(
        harness.origins.single!.inflate(0.5).contains(expected.bottomRight),
        isTrue,
      );
      expect(harness.origins.single!.longestSide, lessThanOrEqualTo(64));
      expect(harness.origins.single!.isEmpty, isFalse);
    });

    testWidgets('the overflow menu\'s rectangle, on a compact bar', (
      tester,
    ) async {
      useSurface(tester, const Size(390, 844));
      final harness = await _pump(
        tester,
        prefs: _seed(name: 'Connecticut weekend'),
        shareSheet: true,
      );

      final menu = find.byTooltip('More plan actions');
      final expected = tester.getRect(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export as CHIRP CSV'));
      await tester.pumpAndSettle();

      expect(harness.shared, hasLength(1));
      // The control's tap target: its visible rectangle plus the padding
      // that brings it up to 48 pt.
      expect(
        harness.origins.single!.inflate(0.5).contains(expected.topLeft),
        isTrue,
      );
      expect(
        harness.origins.single!.inflate(0.5).contains(expected.bottomRight),
        isTrue,
      );
      expect(harness.origins.single!.longestSide, lessThanOrEqualTo(64));
      expect(harness.origins.single!.isEmpty, isFalse);
    });
  });

  group('a compact app bar', () {
    testWidgets('keeps the plan name and both secondary actions reachable', (
      tester,
    ) async {
      for (final (width, scale) in [(390.0, 1.0), (320.0, 1.3)]) {
        useSurface(tester, Size(width, 844));
        final harness = await _pump(
          tester,
          prefs: _seed(name: 'Connecticut weekend'),
          textScale: scale,
          behindLauncher: true,
        );
        await tester.tap(find.text('Open plan'));
        await tester.pumpAndSettle();

        final title = tester.renderObject<RenderParagraph>(
          find.text('Connecticut weekend'),
        );
        expect(
          title.didExceedMaxLines,
          isFalse,
          reason: '$width pt at ${scale}x',
        );
        expect(find.byTooltip('More plan actions'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byTooltip('More plan actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Export as CHIRP CSV'));
        await tester.pumpAndSettle();
        expect(harness.exporter.exported, hasLength(1));

        await tester.tap(find.byTooltip('More plan actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Program radio'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('No Baofeng UV-5R Mini saved yet'),
          findsOneWidget,
        );
      }
    });
  });
}
