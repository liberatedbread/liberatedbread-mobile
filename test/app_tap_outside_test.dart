// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The iOS number pad has no Return key, so the only way to put it away is a
// tap somewhere else. These pin the app-wide handler that makes that work,
// and — as important — that it takes no tap away from anything.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/app.dart';

Widget _app({required VoidCallback onButton}) => MaterialApp(
  builder: (context, child) => TapOutsideUnfocus(child: child!),
  home: Scaffold(
    body: ListView(
      children: [
        const TextField(key: Key('amps'), keyboardType: TextInputType.number),
        const TextField(key: Key('other')),
        const SizedBox(height: 120, child: Text('blank space')),
        ElevatedButton(onPressed: onButton, child: const Text('Send')),
        const SizedBox(height: 1200),
      ],
    ),
  ),
);

bool _focused(WidgetTester tester, Key key) => tester
    .widget<EditableText>(
      find.descendant(of: find.byKey(key), matching: find.byType(EditableText)),
    )
    .focusNode
    .hasFocus;

void main() {
  testWidgets('a tap outside a focused field unfocuses it', (tester) async {
    await tester.pumpWidget(_app(onButton: () {}));
    await tester.tap(find.byKey(const Key('amps')));
    await tester.pump();
    expect(_focused(tester, const Key('amps')), isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.text('blank space'));
    await tester.pump();

    expect(_focused(tester, const Key('amps')), isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('a button outside the field still gets its tap', (tester) async {
    var sent = 0;
    await tester.pumpWidget(_app(onButton: () => sent++));
    await tester.tap(find.byKey(const Key('amps')));
    await tester.pump();

    await tester.tap(find.text('Send'));
    await tester.pump();

    expect(sent, 1, reason: 'the dismissal must not swallow the tap');
    expect(_focused(tester, const Key('amps')), isFalse);
  });

  testWidgets('tapping another field moves focus instead of dropping it', (
    tester,
  ) async {
    await tester.pumpWidget(_app(onButton: () {}));
    await tester.tap(find.byKey(const Key('amps')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('other')));
    await tester.pump();

    expect(_focused(tester, const Key('other')), isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('scrolling the form is not a dismissal', (tester) async {
    await tester.pumpWidget(_app(onButton: () {}));
    await tester.tap(find.byKey(const Key('amps')));
    await tester.pump();

    await tester.drag(find.text('blank space'), const Offset(0, -30));
    await tester.pump();

    expect(_focused(tester, const Key('amps')), isTrue);
  });
}
