// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Pushed screens keep to a readable column on a tablet, from one place: the
// theme's page transitions. The home route, dialogs and bottom sheets are
// not squeezed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/widgets/content_width.dart';

const _tablet = Size(1366, 1024);
const _phone = Size(390, 844);

void _size(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

class _Pushed extends StatelessWidget {
  const _Pushed();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pushed')),
    body: Builder(
      builder: (context) => ListView(
        children: [
          ListTile(
            key: const Key('row'),
            title: Text('w=${MediaQuery.sizeOf(context).width}'),
            trailing: const Icon(Icons.chevron_right),
          ),
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const Dialog.fullscreen(
                key: Key('dialog'),
                child: Text('dialog'),
              ),
            ),
            child: const Text('open dialog'),
          ),
          TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              constraints: const BoxConstraints(maxWidth: double.infinity),
              builder: (_) => const SizedBox(
                key: Key('sheet'),
                width: double.infinity,
                height: 100,
              ),
            ),
            child: const Text('open sheet'),
          ),
        ],
      ),
    ),
  );
}

Widget _app() => MaterialApp(
  theme: ThemeData(
    pageTransitionsTheme: const CappedWidthPageTransitionsTheme(),
  ),
  home: Scaffold(
    key: const Key('home'),
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const _Pushed())),
        child: const Text('push'),
      ),
    ),
  ),
);

Future<void> _push(WidgetTester tester) async {
  await tester.pumpWidget(_app());
  await tester.tap(find.text('push'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a pushed screen is a centred 720 dp column on a tablet', (
    tester,
  ) async {
    _size(tester, _tablet);
    await _push(tester);

    final page = tester.getRect(find.byType(_Pushed));
    expect(page.width, kMaxContentWidth);
    expect(page.center.dx, _tablet.width / 2);
    expect(page.height, _tablet.height);
    // The app bar and the rows are in the column, not across the window.
    expect(tester.getSize(find.byType(AppBar)).width, kMaxContentWidth);
    expect(
      tester.getSize(find.byKey(const Key('row'))).width,
      kMaxContentWidth,
    );
    // The screen is told the column is its window.
    expect(find.text('w=$kMaxContentWidth'), findsOneWidget);
  });

  testWidgets('the home route is not capped', (tester) async {
    _size(tester, _tablet);
    await tester.pumpWidget(_app());
    expect(tester.getSize(find.byKey(const Key('home'))).width, _tablet.width);
    expect(find.byType(CappedContentWidth), findsNothing);
  });

  testWidgets('dialogs and bottom sheets over a pushed screen are full bleed', (
    tester,
  ) async {
    _size(tester, _tablet);
    await _push(tester);

    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const Key('dialog'))).width,
      _tablet.width,
    );
    Navigator.of(tester.element(find.byKey(const Key('dialog')))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('sheet'))).width, _tablet.width);
  });

  testWidgets('a phone-width window is left exactly as it was', (tester) async {
    _size(tester, _phone);
    await _push(tester);

    expect(tester.getSize(find.byType(_Pushed)), _phone);
    expect(find.text('w=${_phone.width}'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CappedContentWidth),
        matching: find.byType(ColoredBox),
      ),
      findsNothing,
    );
  });

  testWidgets('side safe-area insets the margin already covers are dropped', (
    tester,
  ) async {
    _size(tester, _tablet);
    late EdgeInsets seen;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: _tablet,
          padding: EdgeInsets.fromLTRB(44, 24, 44, 20),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Theme(
            data: ThemeData(),
            child: CappedContentWidth(
              child: Builder(
                builder: (context) {
                  seen = MediaQuery.paddingOf(context);
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(seen, const EdgeInsets.fromLTRB(0, 24, 0, 20));
  });
}
