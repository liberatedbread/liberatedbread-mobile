// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/widgets/filter_menu.dart';

void main() {
  testWidgets('a refused first pick is not left standing', (tester) async {
    Widget menu(double? value) => MaterialApp(
      home: Scaffold(
        body: FilterMenu(
          label: 'Mode',
          value: value,
          choices: const [(value: 1, label: 'Cool'), (value: 2, label: 'Heat')],
          onPick: (_) {},
        ),
      ),
    );
    await tester.pumpWidget(menu(null));
    await tester.pumpWidget(menu(2));
    expect(find.widgetWithText(TextField, 'Heat'), findsOneWidget);
    await tester.pumpWidget(menu(null));
    expect(find.widgetWithText(TextField, 'Heat'), findsNothing);
  });
}
