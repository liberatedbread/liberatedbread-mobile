// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The per-light card: honest unknowns, one write per slider gesture, and a
// drag value that holds until the device answers.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/widgets/hub_child_light_card.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('shows the light and toggles through the callback', (
    tester,
  ) async {
    final toggles = <bool>[];
    await tester.pumpWidget(
      _wrap(
        HubChildLightCard(
          label: 'Kitchen counter',
          isOn: true,
          brightness: 254,
          onToggle: toggles.add,
          onBrightness: (_) {},
        ),
      ),
    );

    expect(find.text('Kitchen counter'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    await tester.tap(find.byType(Switch));
    expect(toggles, [false], reason: 'an on light toggles off');
  });

  testWidgets('an unknown state says so instead of inventing off', (
    tester,
  ) async {
    final toggles = <bool>[];
    await tester.pumpWidget(
      _wrap(
        HubChildLightCard(
          label: 'Hallway',
          isOn: null,
          brightness: null,
          onToggle: toggles.add,
          onBrightness: (_) {},
        ),
      ),
    );

    expect(find.text('State unknown'), findsOneWidget);
    // No Switch: it would have to show a position, and Off is a claim. Two
    // buttons instead, On first — the user can still command a light whose
    // reading was missing.
    expect(find.byType(Switch), findsNothing);
    final on = find.widgetWithText(FilledButton, 'On');
    final off = find.widgetWithText(OutlinedButton, 'Off');
    expect(tester.getCenter(on).dx, lessThan(tester.getCenter(off).dx));

    await tester.tap(on);
    await tester.tap(off);
    expect(toggles, [true, false]);
  });

  testWidgets('a screen reader hears whose switch and whose buttons', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    Widget card({required bool? isOn}) => _wrap(
      HubChildLightCard(
        label: 'Hallway',
        isOn: isOn,
        brightness: 100,
        onToggle: (_) {},
        onBrightness: (_) {},
      ),
    );

    await tester.pumpWidget(card(isOn: true));
    // Old code: a bare Switch beside the name — "switch, on", of what?
    expect(
      tester.getSemantics(find.byType(Switch)),
      isSemantics(label: 'Hallway', hasToggledState: true, isToggled: true),
    );
    expect(
      tester.getSemantics(find.text('Hallway')),
      isSemantics(isHeader: true),
    );
    expect(
      tester.widget<Slider>(find.byType(Slider)).semanticFormatterCallback!(
        100,
      ),
      'Hallway brightness 100',
    );

    await tester.pumpWidget(card(isOn: null));
    expect(find.bySemanticsLabel('Turn on Hallway'), findsOneWidget);
    expect(find.bySemanticsLabel('Turn off Hallway'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the slider commits once, on gesture end, rounded', (
    tester,
  ) async {
    final commits = <double>[];
    await tester.pumpWidget(
      _wrap(
        HubChildLightCard(
          label: 'Desk',
          isOn: true,
          brightness: 100,
          onToggle: (_) {},
          onBrightness: commits.add,
        ),
      ),
    );

    await tester.drag(find.byType(Slider), const Offset(80, 0));
    await tester.pump();

    expect(
      commits,
      hasLength(1),
      reason:
          'one write per gesture is what keeps a throttling bridge '
          'happy — never one per drag pixel',
    );
    expect(commits.single, commits.single.roundToDouble());
    expect(commits.single, inInclusiveRange(1, 254));
  });

  testWidgets('inverted brightness bounds still draw a usable slider', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        HubChildLightCard(
          label: 'Desk',
          isOn: true,
          brightness: 150,
          brightnessMin: 254,
          brightnessMax: 100,
          onToggle: (_) {},
          onBrightness: (_) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, 100);
    expect(slider.max, 254);
    expect(slider.value, 150);
  });

  testWidgets('busy disables the controls and shows progress', (tester) async {
    await tester.pumpWidget(
      _wrap(
        HubChildLightCard(
          label: 'Desk',
          isOn: false,
          brightness: 50,
          busy: true,
          onToggle: (_) {},
          onBrightness: (_) {},
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
  });

  testWidgets('no brightness action means no slider', (tester) async {
    await tester.pumpWidget(
      _wrap(
        HubChildLightCard(
          label: 'Plain bulb',
          isOn: true,
          brightness: null,
          onToggle: (_) {},
        ),
      ),
    );
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('a fresh reading takes the slider back from the drag', (
    tester,
  ) async {
    Widget at(double brightness) => _wrap(
      HubChildLightCard(
        label: 'Desk',
        isOn: true,
        brightness: brightness,
        onToggle: (_) {},
        onBrightness: (_) {},
      ),
    );

    await tester.pumpWidget(at(100));
    await tester.drag(find.byType(Slider), const Offset(80, 0));
    await tester.pump();
    final dragged = tester.widget<Slider>(find.byType(Slider)).value;
    expect(dragged, isNot(100));

    // The re-read after the write answers with the device's own value.
    await tester.pumpWidget(at(200));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 200);
  });

  testWidgets(
    'a write that failed does not leave the dragged value on screen',
    (tester) async {
      // R-126. The slider held the drag until the READING changed — and a
      // failed write never changes the reading, so the card sat showing a
      // brightness the light was not at for as long as the screen stayed
      // open. The end of the send is the other thing that ends the hold.
      Widget at({required bool busy}) => _wrap(
        HubChildLightCard(
          label: 'Desk',
          isOn: true,
          brightness: 100,
          busy: busy,
          onToggle: (_) {},
          onBrightness: (_) {},
        ),
      );

      await tester.pumpWidget(at(busy: false));
      await tester.drag(find.byType(Slider), const Offset(80, 0));
      await tester.pump();
      final dragged = tester.widget<Slider>(find.byType(Slider)).value;
      expect(dragged, isNot(100));

      // The screen marks the child busy for the duration of the send: the
      // dragged value is what the user should still see.
      await tester.pumpWidget(at(busy: true));
      expect(tester.widget<Slider>(find.byType(Slider)).value, dragged);

      // The send finished and the reading did not move — the write failed.
      await tester.pumpWidget(at(busy: false));
      expect(
        tester.widget<Slider>(find.byType(Slider)).value,
        100,
        reason: 'the device has had its say; the reading owns the slider again',
      );
      expect(find.text('100'), findsOneWidget);
    },
  );
}
