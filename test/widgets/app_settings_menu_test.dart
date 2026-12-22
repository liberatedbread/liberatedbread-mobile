// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/screens/uv_studio_screen.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:liberated_bread_mobile/widgets/app_settings_menu.dart';

void main() {
  testWidgets('the UV studio is there once there is a printer for it', (
    tester,
  ) async {
    final printer = SimulatedUvPrinter.compact();
    addTearDown(printer.dispose);
    for (final printers in [
      const <SimulatedUvPrinter>[],
      [printer],
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [uvPrintersProvider.overrideWithValue(printers)],
          child: const MaterialApp(
            home: Material(child: AppSettingsMenuButton()),
          ),
        ),
      );
      await tester.tap(find.byType(AppSettingsMenuButton));
      await tester.pumpAndSettle();
      expect(find.text('About'), findsOneWidget);
      expect(
        find.text('UV print studio'),
        printers.isEmpty ? findsNothing : findsOneWidget,
      );
    }
    await tester.tap(find.text('UV print studio'));
    await tester.pumpAndSettle();
    expect(find.byType(UvStudioScreen), findsOneWidget);
  });
}
