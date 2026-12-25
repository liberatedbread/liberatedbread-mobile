// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/screens/serial_terminal_screen.dart';

import '../fakes/fake_classic_links.dart';

void main() {
  test('hex is read as people write it, and only whole bytes', () {
    expect(parseHexBytes('41 54 0D'), [0x41, 0x54, 0x0d]);
    expect(parseHexBytes('0x41,0x54'), [0x41, 0x54]);
    expect(parseHexBytes('41540d'), [0x41, 0x54, 0x0d]);
    expect(parseHexBytes('4'), isNull);
    expect(parseHexBytes('hello'), isNull);
    expect(parseHexBytes(''), isNull);
  });

  testWidgets('opens at the chosen speed, sends, shows and lets go', (
    tester,
  ) async {
    final links = FakeClassicLinks(reply: (_) => ['OK\r\n'.codeUnits]);
    int? speed;
    await tester.pumpWidget(
      MaterialApp(
        home: SerialTerminalScreen(
          title: 'Module',
          hasBaudRate: true,
          open: (baudRate) {
            speed = baudRate;
            return links.connect('', const [], timeout: Duration.zero);
          },
        ),
      ),
    );
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('115200 baud, 8N1').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(speed, 115200);

    await tester.enterText(find.byType(TextField), 'AT');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(links.written.single, 'AT\r\n'.codeUnits);
    expect(find.textContaining('← OK'), findsOneWidget);

    await tester.tap(find.byTooltip('Show as hex'));
    await tester.pumpAndSettle();
    expect(find.text('← 4f 4b 0d 0a'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '4');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.textContaining('whole bytes'), findsOneWidget);
    expect(links.written, hasLength(1));

    links.link!.hangUp();
    await tester.pumpAndSettle();
    expect(find.text('The connection ended.'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(links.link!.closed, isTrue);
  });

  testWidgets('with no speed to choose, opens with the screen', (tester) async {
    final links = FakeClassicLinks();
    await tester.pumpWidget(
      MaterialApp(
        home: SerialTerminalScreen(
          title: 'Module',
          hasBaudRate: false,
          open: (_) => links.connect('', const [], timeout: Duration.zero),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Disconnect'), findsOneWidget);
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Connect'), findsOneWidget);
    expect(links.connects, hasLength(1));
  });
}
