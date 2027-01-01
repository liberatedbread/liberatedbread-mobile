// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// One controls screen for every UV printer: it shows what a printer has, and
// nothing a printer lacks. With it, the test patterns that open from there.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/screens/uv_printer_screen.dart';
import 'package:liberated_bread_mobile/services/uv/e1_printer.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

import '../fakes/in_memory_settings_store.dart';
import '../helpers/announcements.dart';
import '../helpers/surface.dart';
import '../helpers/uv_fixtures.dart';

/// Will not do anything, and says why.
class _LidOpen extends SimulatedUvPrinter {
  _LidOpen()
    : super(
        id: 'open',
        name: 'Open',
        profile: testUvProfile,
        tasks: const [
          UvPrinterTask(id: 'go', title: 'Go', group: UvTaskGroup.prepare),
        ],
      );

  @override
  Future<void> send(UvCommand command) =>
      throw const UvPrinterException('The lid is open.');
}

Future<InMemorySettingsStore> _pump(
  WidgetTester tester,
  UvPrinterController printer,
) async {
  final store = InMemorySettingsStore();
  useSurface(tester, const Size(500, 2600));
  addTearDown(printer.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        prefsSettingsStoreProvider.overrideWith((ref) async => store),
      ],
      child: MaterialApp(home: UvPrinterScreen(printer: printer)),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

/// Let whatever the printer is doing finish.
Future<void> _finish(WidgetTester tester) async {
  await tester.pump(const Duration(minutes: 1));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  // Not until it settles: a printer at work keeps its progress bar moving.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.bySubtype<ButtonStyleButton>(),
);

void main() {
  testWidgets('a printer with a light has a switch for it, busy or not', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      false,
    );

    await _tap(tester, find.byType(SwitchListTile));
    expect(printer.taken.last, isA<UvLight>().having((l) => l.on, 'on', true));
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      true,
    );
    await _finish(tester);
  });

  testWidgets('one without a light has no switch', (tester) async {
    await _pump(tester, SimulatedUvPrinter.compact());
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('a printer with everything shows everything', (tester) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Move by hand'), findsOneWidget);
    expect(find.text('The air filter is worn'), findsOneWidget);
    expect(find.text('Gloss is past its date.'), findsOneWidget);
    expect(find.text('White is low.'), findsOneWidget);
    expect(find.text('84% full'), findsOneWidget);
    expect(find.text('Waste tank is nearly full.'), findsOneWidget);
    // What a cleaning costs is there before it is run.
    expect(
      find.textContaining('Takes about 3 min and uses 0.2 ml of each ink.'),
      findsOneWidget,
    );
    for (final task in printer.tasks) {
      expect(find.textContaining(task.title), findsOneWidget);
    }
    // Nothing is happening, so there is nothing to stop.
    expect(find.text('Stop'), findsNothing);
  });

  testWidgets('a printer with little shows no more than it has', (
    tester,
  ) async {
    await _pump(tester, SimulatedUvPrinter.compact());
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Clean'), findsOneWidget);
    for (final absent in [
      'Move by hand',
      'Ink and fluids',
      'Prepare',
      'Checks and calibration',
      'Care',
    ]) {
      expect(find.text(absent), findsNothing);
    }
  });

  testWidgets('an E1 shows the ad for its own parts', (tester) async {
    await _pump(
      tester,
      E1Printer(
        id: 'ST-001',
        name: 'Garage E1',
        connect: (_) async => throw const UvPrinterException('Away.'),
        isNearby: () async => false,
      ),
    );
    expect(find.text('E1 parts'), findsOneWidget);
  });

  testWidgets('a supply with no level says so rather than empty', (
    tester,
  ) async {
    await _pump(
      tester,
      SimulatedUvPrinter(
        id: 'quiet',
        name: 'Quiet',
        profile: testUvProfile,
        supplies: const [UvSupply('White')],
      ),
    );
    expect(find.text('Not reported'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
  });

  testWidgets('it is moved by the chosen step, the way the arrow points', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    await _tap(tester, find.text('10 mm'));
    for (final way in ['left', 'closer', 'down']) {
      await _tap(tester, find.byTooltip('Move $way'));
      await _finish(tester);
    }
    expect(printer.taken.cast<UvMove>().map((move) => (move.axis, move.mm)), [
      (UvAxis.x, -10.0),
      (UvAxis.y, 10.0),
      (UvAxis.z, -10.0),
    ]);
  });

  testWidgets('a task that moves the head asks first', (tester) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    await _tap(tester, find.text('Home the head'));
    expect(find.textContaining('crosses the whole bed'), findsOneWidget);
    await _tap(tester, find.text('Cancel'));
    expect(printer.taken, isEmpty);

    await _tap(tester, find.text('Home the head'));
    await _tap(tester, find.text('Start'));
    expect((printer.taken.single as UvRunTask).task.id, 'home');
    expect(find.text('Working'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('a task done per channel asks which, and needs one', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    await _tap(tester, find.text('Quick clean'));
    for (final channel in ['Cyan', 'Magenta', 'Yellow', 'Black', 'Gloss']) {
      await tester.tap(find.widgetWithText(FilterChip, channel));
    }
    final white = find.widgetWithText(FilterChip, 'White');
    await _tap(tester, white);
    bool canStart() =>
        tester.widget<ButtonStyleButton>(_button('Start')).onPressed != null;
    expect(canStart(), isFalse);
    await _tap(tester, white);
    expect(canStart(), isTrue);
    await _tap(tester, find.text('Start'));
    expect((printer.taken.single as UvRunTask).channels, {'White'});
    await _finish(tester);
  });

  testWidgets('care done by hand is written down, not sent', (tester) async {
    final printer = SimulatedUvPrinter.workshop();
    final store = await _pump(tester, printer);
    expect(find.textContaining('Do this every week.'), findsOneWidget);
    await _tap(tester, find.text('Wipe the UV lamp'));
    expect(find.textContaining('lint-free cloth'), findsOneWidget);
    await _tap(tester, find.text('Mark as done'));
    await tester.pumpAndSettle();
    expect(printer.taken, isEmpty);
    expect(find.textContaining('Last done: Just now.'), findsOneWidget);
    expect(store.values[UvCareLogNotifier.key], contains('wipe-lamp'));
  });

  testWidgets('nothing else starts while it prints, and stopping asks', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    await printer.run(UvPrint(testUvJob(printer.profile.beds.first)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Printing'), findsOneWidget);
    expect(find.text('cat'), findsOneWidget);
    await _tap(tester, find.text('Stir the white ink'));
    await _tap(tester, find.byTooltip('Move left'));
    expect(printer.taken, hasLength(1));

    await _tap(tester, find.text('Pause'));
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Pause'), findsNothing);
    await _tap(tester, find.text('Resume'));
    expect(find.text('Printing'), findsOneWidget);

    // Stopping is one tap, asked nothing.
    await _tap(tester, find.text('Stop'));
    expect(find.text('Stop printing?'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);
  });

  testWidgets('a refusal is told in the words the printer used', (
    tester,
  ) async {
    final said = captureAnnouncements(tester);
    final store = await _pump(tester, _LidOpen());
    await _tap(tester, find.text('Go'));
    expect(find.text('The lid is open.'), findsOneWidget);
    expect(said, ['The lid is open.']);
    // It was not done, so it is not written down as done.
    expect(store.values, isNot(contains(UvCareLogNotifier.key)));
  });

  testWidgets('blocked nozzles are cleaned harder by turns, then left', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    await _tap(tester, find.text('Check the nozzles'));
    await tester.pumpAndSettle();
    await _tap(tester, _button('Print the pattern'));
    expect(find.textContaining('Put a test sheet down'), findsOneWidget);
    await _tap(tester, find.text('Start'));
    await _finish(tester);

    for (final clean in [
      'Quick clean',
      'Quick clean',
      'Deep clean',
      'Deep clean',
    ]) {
      await _tap(tester, _button(clean));
      await _tap(tester, find.text('Start'));
      await _finish(tester);
    }
    expect(find.textContaining('Leave the printer'), findsOneWidget);
    expect(_button('Deep clean'), findsNothing);
    expect(printer.taken.map((c) => (c as UvRunTask).task.id), [
      'nozzles',
      'clean',
      'clean',
      'deep-clean',
      'deep-clean',
    ]);
  });

  testWidgets('a calibration takes the numbers read and keeps them', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    final tile = find.textContaining('Calibrate bidirectional printing');
    expect(find.textContaining('  Due'), findsOneWidget);
    await _tap(tester, tile);
    await tester.pumpAndSettle();
    expect(find.textContaining('can be used once this is saved'), findsOne);
    for (var i = 0; i < 3; i++) {
      await _tap(tester, find.byTooltip('Left head: less'));
    }
    await _tap(tester, find.byTooltip('Right head: more'));
    expect(find.text('-1.5'), findsOneWidget);
    await _tap(tester, find.text('Save'));
    expect((printer.taken.single as UvCalibrate).values, [-1.5, 0.5]);
    expect(find.textContaining('can be used once this is saved'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('  Due'), findsNothing);
    // What was saved is where the next one starts.
    await _tap(tester, tile);
    await tester.pumpAndSettle();
    expect(find.text('-1.5'), findsOneWidget);
  });

  testWidgets('a number stops at the ends of its range', (tester) async {
    final printer = SimulatedUvPrinter(
      id: 'p',
      name: 'P',
      profile: testUvProfile,
      tasks: const [
        UvPrinterTask(
          id: 'calibrate',
          title: 'Align',
          group: UvTaskGroup.check,
          pattern: UvCalibration(min: 0, max: 0.2, step: 0.1),
        ),
      ],
    );
    await _pump(tester, printer);
    await _tap(tester, find.text('Align'));
    await tester.pumpAndSettle();
    IconButton button(String way) => tester.widget(
      find.ancestor(
        of: find.byTooltip('Value: $way'),
        matching: find.byType(IconButton),
      ),
    );
    expect(button('less').onPressed, isNull);
    await _tap(tester, find.byTooltip('Value: more'));
    await _tap(tester, find.byTooltip('Value: more'));
    expect(find.text('0.2'), findsOneWidget);
    expect(button('more').onPressed, isNull);
  });
}
