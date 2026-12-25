// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/reading_history_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/services/reading_history_store.dart';
import 'package:liberated_bread_mobile/widgets/reading_history_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late ReadingHistoryStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = ReadingHistoryStore(prefs);
  });

  Future<ProviderContainer> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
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
