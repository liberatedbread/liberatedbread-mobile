// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/widgets/local_access_notice.dart';

import '../helpers/spec_dtos.dart';

Future<void> _pump(WidgetTester tester, String? status, [String? summary]) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalAccessNotice(status: status, summary: summary),
        ),
      ),
    );

void main() {
  testWidgets('none_known says so, with the spec\'s own summary', (
    tester,
  ) async {
    await _pump(tester, 'none_known', '  Cloud only as shipped.  ');
    expect(find.byKey(const ValueKey('local-access-notice')), findsOneWidget);
    expect(
      find.text('No known way to control this without its maker\'s app'),
      findsOneWidget,
    );
    expect(find.text('Cloud only as shipped.'), findsOneWidget);
  });

  testWidgets('hardware statuses name the hardware', (tester) async {
    await _pump(tester, 'bridge_hardware');
    expect(
      find.text('Local control needs extra bridge hardware'),
      findsOneWidget,
    );
    await _pump(tester, 'replacement_hardware');
    expect(
      find.text('Local control needs replacement hardware'),
      findsOneWidget,
    );
  });

  testWidgets('native, unknown and absent statuses render nothing', (
    tester,
  ) async {
    for (final status in ['native', 'something_new', null]) {
      await _pump(tester, status, 'ignored');
      expect(find.byKey(const ValueKey('local-access-notice')), findsNothing);
      expect(find.text('ignored'), findsNothing);
    }
  });

  testWidgets('a model this app can\'t control is named, whatever it needs', (
    tester,
  ) async {
    for (final (model, title) in [
      (cloudOnlyRoomba, cloudOnlyTitle),
      (matterRoomba, notDirectlyTitle),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: LocalAccessNotice.unreachableModel(model)),
        ),
      );
      expect(find.text(model.name), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.text(model.localAccessSummary!), findsOneWidget);
    }
  });
}
