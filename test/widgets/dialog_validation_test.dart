// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A dialog that refuses what was typed says why, including aloud.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/widgets/linked_light_dialog.dart';
import 'package:liberated_bread_mobile/widgets/wake_mac_dialog.dart';

import '../helpers/announcements.dart';

Widget _host(Future<void> Function(BuildContext) open) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => ElevatedButton(
        onPressed: () async => open(context),
        child: const Text('Open'),
      ),
    ),
  ),
);

void main() {
  testWidgets('a bad wake MAC address is announced', (tester) async {
    final said = captureAnnouncements(tester);
    await tester.pumpWidget(
      _host((context) async {
        await askWakeMac(context);
      }),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not a MAC');
    await tester.tap(find.text('Turn on'));
    await tester.pump();

    expect(said, ['Enter 12 digits and letters A to F']);
    expect(find.text('Enter 12 digits and letters A to F'), findsOneWidget);
  });

  testWidgets('a bad linked-light address is announced', (tester) async {
    final said = captureAnnouncements(tester);
    await tester.pumpWidget(
      _host((context) async {
        await askLinkedLight(context);
      }),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'ZZZZZZ');
    await tester.tap(find.text('Add'));
    await tester.pump();

    expect(said, ['Enter six digits and letters A to F']);
    expect(find.text('Enter six digits and letters A to F'), findsOneWidget);
  });
}
