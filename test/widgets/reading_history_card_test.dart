// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/file_share_provider.dart';
import 'package:liberated_bread_mobile/providers/reading_history_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/services/plan_export_service.dart'
    show ExportedFile;
import 'package:liberated_bread_mobile/services/reading_history_store.dart';
import 'package:liberated_bread_mobile/widgets/health/measurement_trend_chart.dart';
import 'package:liberated_bread_mobile/widgets/reading_history_card.dart';
import 'package:liberated_bread_mobile/widgets/share_readings_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_readings_export_service.dart';
import '../helpers/surface.dart';

void main() {
  late SharedPreferences prefs;
  late ReadingHistoryStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = ReadingHistoryStore(prefs);
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          ...overrides,
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReadingHistoryCard(deviceId: 'd'),
            ),
          ),
        ),
      ),
    );
    return ProviderScope.containerOf(
      tester.element(find.byType(ReadingHistoryCard)),
    );
  }

  testWidgets('draws nothing until there is a reading, then keeps it', (
    tester,
  ) async {
    final container = await pump(tester);
    expect(find.text('Saved readings'), findsNothing);

    container
        .read(readingHistoryProvider('d').notifier)
        .add(SavedReading(text: '2.509', unit: 'm', at: DateTime.now()));
    await tester.pump();
    expect(find.text('Saved readings'), findsOneWidget);
    expect(find.text('2.509 m'), findsOneWidget);
    expect(store.load('d').single.text, '2.509');
  });

  testWidgets('shows earlier connections\' readings: five, then all', (
    tester,
  ) async {
    await store.save('d', [
      for (var i = 7; i > 0; i--)
        SavedReading(
          text: '$i.000',
          unit: 'm',
          at: DateTime(2025, 3, i, 14, 5),
        ),
    ]);
    await pump(tester);

    expect(find.text('7.000 m'), findsOneWidget);
    expect(find.text('Mar 7, 2025, 2:05 PM'), findsOneWidget);
    expect(find.text('2.000 m'), findsNothing);
    await tester.tap(find.text('Show all 7'));
    await tester.pump();
    expect(find.text('1.000 m'), findsOneWidget);
    expect(find.text('Show fewer'), findsOneWidget);
  });

  testWidgets('charts three numbers or more, one entity at a time', (
    tester,
  ) async {
    SavedReading reading(String entity, double value, int day) => SavedReading(
      text: value.toStringAsFixed(2),
      unit: entity == 'Humidity' ? '%' : 'hPa',
      entity: entity,
      value: value,
      at: DateTime(2025, 3, day),
    );
    await store.save('d', [
      for (var i = 3; i > 0; i--) reading('Humidity', 40.25 + i, i),
      reading('Pressure', 1000, 2),
      reading('Pressure', 1001, 1),
    ]);
    await pump(tester);

    final chart = tester.widget<MeasurementTrendChart>(
      find.byType(MeasurementTrendChart),
    );
    expect(chart.series.single.values, [41.25, 42.25, 43.25]);
    expect(find.text('Humidity: 41.25 → 43.25 %'), findsOneWidget);
    expect(find.text('43.25 %'), findsOneWidget);
    expect(find.text('1001.00 hPa'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Pressure'));
    await tester.pump();
    expect(find.text('1001.00 hPa'), findsOneWidget);
    expect(find.byType(MeasurementTrendChart), findsNothing);
  });

  testWidgets('a long chart is summed up for a screen reader', (tester) async {
    await store.save('d', [
      for (var i = 0; i < 100; i++)
        SavedReading(text: '$i', value: i.toDouble(), at: DateTime(2025)),
    ]);
    await pump(tester);
    expect(
      find.bySemanticsLabel(RegExp('100 values from 99 to 0.*lowest 0')),
      findsOneWidget,
    );
  });

  testWidgets('Share hands one file to the share sheet', (tester) async {
    await store.save('d', [
      SavedReading(text: '1.5', unit: 'm', at: DateTime(2025)),
    ]);
    final exporter = FakeReadingsExportService();
    final shared = <ExportedFile>[];
    await pump(
      tester,
      overrides: [
        readingsExportServiceProvider.overrideWithValue(exporter),
        hasShareSheetProvider.overrideWithValue(true),
        fileShareProvider.overrideWithValue((files, {origin}) async {
          expect(origin, isNotNull);
          shared.addAll(files);
        }),
      ],
    );
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(shared, hasLength(1));
    expect(exporter.exports.single.table.rows.single.skip(1), [
      'Distance',
      '1.5',
      'm',
    ]);
  });

  testWidgets('fits a narrow phone in large text', (tester) async {
    useSurface(tester, const Size(320, 1200));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await store.save('d', [
      for (final name in ['Probe 1 Temperature', 'Probe 2 Temperature'])
        for (var i = 0; i < 3; i++)
          SavedReading(
            text: '2$i.5',
            unit: '°C',
            entity: name,
            value: 20.5 + i,
            at: DateTime(2025),
          ),
    ]);
    await pump(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Clear asks first', (tester) async {
    await store.save('d', [SavedReading(text: '1', at: DateTime(2025))]);
    await pump(tester);

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.load('d'), hasLength(1));

    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Saved readings'), findsNothing);
    expect(store.load('d'), isEmpty);
  });
}
