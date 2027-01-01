// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/src/rust/api/device_api.dart';
import 'package:liberated_bread_mobile/widgets/local_access_notice.dart';

Future<void> _pump(
  WidgetTester tester,
  String? status, [
  String? summary,
  List<LocalAccessSoftwareDto> software = const [],
  Future<bool> Function(Uri)? launcher,
]) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: LocalAccessNotice(
        status: status,
        summary: summary,
        software: software,
        launcher: launcher ?? (_) async => true,
      ),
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

  testWidgets('a native spec naming third-party software shows what to use', (
    tester,
  ) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      'native',
      'Driven by community software.',
      const [
        LocalAccessSoftwareDto(
          name: 'smartthings-local',
          vendor: 'Community',
          url: 'https://github.com/QuiteYellow/SmartThings-Local',
          role: 'controller',
          language: 'Python',
          covers: 'OCF over DTLS',
        ),
        LocalAccessSoftwareDto(
          name: 'LocalThings',
          role: 'bridge_daemon',
          url: 'javascript:alert(1)',
        ),
      ],
      (uri) async {
        opened.add(uri);
        return true;
      },
    );
    expect(find.byKey(const ValueKey('local-access-notice')), findsOneWidget);
    expect(
      find.text('Local control uses third-party software'),
      findsOneWidget,
    );
    expect(find.text('Driven by community software.'), findsOneWidget);
    expect(find.text('smartthings-local'), findsOneWidget);
    expect(find.text('Controller · Python · Community'), findsOneWidget);
    expect(find.text('OCF over DTLS'), findsOneWidget);
    expect(find.text('LocalThings'), findsOneWidget);
    expect(find.text('Bridge daemon'), findsOneWidget);
    // Only the web link is offered.
    expect(find.text('Open LocalThings'), findsNothing);

    await tester.tap(find.text('Open smartthings-local'));
    await tester.pump();
    expect(opened, [
      Uri.parse('https://github.com/QuiteYellow/SmartThings-Local'),
    ]);
  });
}
