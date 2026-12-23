// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/widgets/confirm_dialog.dart';

import '../helpers/whole_text.dart';

/// Opens the dialog from a button and records what it answered.
Future<List<bool>> _open(
  WidgetTester tester, {
  String message = 'Its channels are replaced.',
}) async {
  final answers = <bool>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answers.add(
            await confirmAction(
              context,
              title: 'Write to the radio?',
              message: message,
              confirmLabel: 'Write',
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return answers;
}

void main() {
  testWidgets('says what it asks, and yes only for the confirm button', (
    tester,
  ) async {
    final answers = await _open(tester);
    expect(find.text('Write to the radio?'), findsOneWidget);
    expect(find.text('Its channels are replaced.'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Write'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('cancel is no', (tester) async {
    final answers = await _open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });

  // Regression: a question too long for the screen lost its end without so
  // much as an overflow stripe, and the end of a radio's says what a restore
  // cannot put back.
  testWidgets('a long question can be read to its end on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final message = 'Everything on it is replaced. ' * 40;
    final answers = await _open(tester, message: message);

    expectWholeText(tester, find.text(message));
    await tester.tap(find.widgetWithText(FilledButton, 'Write'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('dismissing it is no', (tester) async {
    final answers = await _open(tester);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });
}
