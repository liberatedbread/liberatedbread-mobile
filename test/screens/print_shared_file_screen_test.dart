// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// "Print this" for a file another app shared in.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/printer_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/screens/print_shared_file_screen.dart';
import 'package:liberated_bread_mobile/screens/uv_studio_screen.dart';
import 'package:liberated_bread_mobile/services/print/os_print_service.dart';
import 'package:liberated_bread_mobile/services/share_in_service.dart';
import 'package:liberated_bread_mobile/services/uv/simulated_uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_printer_controller.dart';

import '../fakes/fake_os_print_service.dart';
import '../fakes/in_memory_settings_store.dart';

final _pdf = SharedFile(
  bytes: Uint8List.fromList('%PDF-1.7 a document'.codeUnits),
  mime: 'application/pdf',
  name: 'shipping.pdf',
);

Future<FakeOsPrintService> _pump(
  WidgetTester tester,
  SharedFile file, {
  List<UvPrinterController> uvPrinters = const [],
}) async {
  final osPrint = FakeOsPrintService();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        osPrintServiceProvider.overrideWithValue(osPrint),
        uvPrintersProvider.overrideWithValue(uvPrinters),
        savedPrintersProvider.overrideWith((ref) async => const []),
        prefsSettingsStoreProvider.overrideWith(
          (ref) async => InMemorySettingsStore(),
        ),
      ],
      child: MaterialApp(home: PrintSharedFileScreen(file: file)),
    ),
  );
  await tester.pumpAndSettle();
  return osPrint;
}

void main() {
  testWidgets('a shared PDF goes to the print dialog untouched', (
    tester,
  ) async {
    final osPrint = await _pump(tester, _pdf);
    expect(find.text('shipping.pdf'), findsOneWidget);

    await tester.tap(find.text('On a regular printer'));
    await tester.pumpAndSettle();

    expect(osPrint.jobs.single.name, 'shipping.pdf');
    expect(osPrint.jobs.single.pdf, _pdf.bytes);
  });

  testWidgets('with no saved label printer, it says how to get one', (
    tester,
  ) async {
    await _pump(tester, _pdf);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('On a label printer'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
    expect(find.textContaining('Save a label printer first'), findsOneWidget);
  });

  testWidgets('it opens in the UV print studio, with a printer for it', (
    tester,
  ) async {
    await _pump(tester, _pdf);
    expect(find.text('On a UV printer'), findsNothing);

    final printer = SimulatedUvPrinter.compact();
    addTearDown(printer.dispose);
    await _pump(tester, _pdf, uvPrinters: [printer]);
    await tester.tap(find.text('On a UV printer'));
    await tester.pumpAndSettle();
    final studio = tester.widget<UvStudioScreen>(find.byType(UvStudioScreen));
    expect(studio.file, _pdf);
  });
}
