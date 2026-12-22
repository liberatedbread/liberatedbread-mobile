// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// One controls screen for every UV printer: it shows what a printer has, and
// nothing a printer lacks.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/screens/uv_printer_screen.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

final _job = UvPrintJob(
  name: 'cat',
  bedId: 'full',
  xMm: 0,
  yMm: 0,
  widthMm: 10,
  heightMm: 10,
  dpi: 300,
  artworkPng: Uint8List(1),
);

/// Remembers what it was told, on top of acting it out.
class _Recording extends SimulatedUvPrinter {
  final List<(String, Set<UvInk>)> ran = [];
  final List<(UvAxis, double)> moves = [];
  Object? failure;

  _Recording(SimulatedUvPrinter like)
    : super(
        id: like.id,
        name: like.name,
        profile: like.profile,
        tasks: like.tasks,
        jog: like.jog,
      );

  @override
  Future<void> runTask(UvPrinterTask task, {Set<UvInk> inks = const {}}) async {
    if (failure case final failure?) throw failure;
    ran.add((task.id, inks));
    await super.runTask(task, inks: inks);
  }

  @override
  Future<void> move(UvAxis axis, double amount) {
    moves.add((axis, amount));
    return super.move(axis, amount);
  }
}

Future<void> _pump(WidgetTester tester, UvPrinterController printer) async {
  tester.view.physicalSize = const Size(500, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(printer.dispose);
  await tester.pumpWidget(MaterialApp(home: UvPrinterScreen(printer: printer)));
  await tester.pump();
}

void main() {
  testWidgets('a printer with everything shows everything', (tester) async {
    final printer = SimulatedUvPrinter.workshop();
    await _pump(tester, printer);
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Move by hand'), findsOneWidget);
    expect(find.text('Gloss'), findsOneWidget);
    for (final task in printer.tasks) {
      expect(find.text(task.title), findsOneWidget);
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
    expect(find.text('Move by hand'), findsNothing);
    expect(find.text('Ink'), findsNothing);
    expect(find.text('Prepare'), findsNothing);
    expect(find.text('Checks'), findsNothing);
  });

  testWidgets('it is moved by the chosen step, the way the arrow points', (
    tester,
  ) async {
    final printer = _Recording(SimulatedUvPrinter.workshop());
    await _pump(tester, printer);
    await tester.tap(find.text('10 mm'));
    await tester.pump();
    for (final way in ['left', 'closer', 'down']) {
      await tester.tap(find.byTooltip('Move $way'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }
    expect(printer.moves, [
      (UvAxis.x, -10.0),
      (UvAxis.y, 10.0),
      (UvAxis.z, -10.0),
    ]);
  });

  testWidgets('a task that moves the head asks first', (tester) async {
    final printer = _Recording(SimulatedUvPrinter.workshop());
    await _pump(tester, printer);
    await tester.tap(find.text('Home the head'));
    await tester.pumpAndSettle();
    expect(find.textContaining('crosses the whole bed'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(printer.ran, isEmpty);

    await tester.tap(find.text('Home the head'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump();
    expect(printer.ran.single.$1, 'home');
    expect(find.text('Maintenance'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a task done per ink asks which, and needs one', (tester) async {
    final printer = _Recording(SimulatedUvPrinter.workshop());
    await _pump(tester, printer);
    await tester.tap(find.text('Quick clean'));
    await tester.pumpAndSettle();
    for (final ink in UvInk.values) {
      final chip = find.widgetWithText(FilterChip, ink.label);
      if (ink != UvInk.white && chip.evaluate().isNotEmpty) {
        await tester.tap(chip);
      }
    }
    await tester.pump();
    await tester.tap(find.widgetWithText(FilterChip, 'White'));
    await tester.pump();
    FilledButton start() =>
        tester.widget(find.widgetWithText(FilledButton, 'Start'));
    expect(start().onPressed, isNull);
    await tester.tap(find.widgetWithText(FilterChip, 'White'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await tester.pump();
    expect(printer.ran.single.$2, {UvInk.white});
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('nothing else starts while it prints, and stopping asks', (
    tester,
  ) async {
    final printer = _Recording(SimulatedUvPrinter.workshop());
    await _pump(tester, printer);
    await printer.print(_job);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Printing'), findsOneWidget);
    expect(find.text('cat'), findsOneWidget);
    await tester.tap(find.text('Stir the white ink'));
    await tester.tap(find.byTooltip('Move left'));
    await tester.pump();
    expect(printer.ran, isEmpty);
    expect(printer.moves, isEmpty);

    await tester.tap(find.text('Stop'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Stop printing?'), findsOneWidget);
    expect(printer.status.phase, UvPhase.printing);
    await tester.tap(find.text('Stop printing'));
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);
  });

  testWidgets('a refusal is told in the words the printer used', (
    tester,
  ) async {
    final printer = _Recording(SimulatedUvPrinter.workshop())
      ..failure = const UvPrinterException('The lid is open.');
    await _pump(tester, printer);
    await tester.tap(find.text('Stir the white ink'));
    await tester.pumpAndSettle();
    expect(find.text('The lid is open.'), findsOneWidget);
  });

  test('a time left is said the way a person would', () {
    expect(
      const [
        Duration(seconds: 20),
        Duration(seconds: 89),
        Duration(minutes: 59),
        Duration(hours: 2),
        Duration(hours: 1, minutes: 5),
      ].map(sayDuration),
      ['under a minute', '1 min', '59 min', '2 h', '1 h 5 min'],
    );
  });
}
