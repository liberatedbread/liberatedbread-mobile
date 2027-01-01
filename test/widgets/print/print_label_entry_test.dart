// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// PrintLabelEntry: the device panel's way into the label composer, shown only
// for a printer this build can drive over BLE.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/print_label_screen.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/print/print_label_entry.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../fakes/fake_ble_service.dart';
import '../../fakes/fake_spec_codec.dart';
import '../../helpers/surface.dart';

RasterPrintDto _raster({
  String? transport = 'ble_write_plan',
  List<String> variants = const [],
}) => RasterPrintDto(
  handler: 'fichero_d11',
  transport: transport,
  encodable: transport != null,
  dpi: 203,
  dpiAssumed: false,
  printableDots: 96,
  media: const [],
  variants: variants,
  hardwareTested: true,
);

Future<void> _pumpWith(
  WidgetTester tester,
  FakeSpecCodec codec, {
  String specYaml = 'spec',
  Set<String>? matchedVariants,
}) async {
  useSurface(tester, const Size(800, 2400));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        specCodecProvider.overrideWithValue(codec),
        bleServiceProvider.overrideWithValue(FakeBleService()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: PrintLabelEntry(
            deviceId: 'AA:BB',
            specYaml: specYaml,
            deviceName: 'Fichero D11',
            matchedVariants: matchedVariants,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _pump(
  WidgetTester tester,
  RasterPrintDto? raster, {
  Set<String>? matchedVariants,
}) => _pumpWith(
  tester,
  FakeSpecCodec(rasterPrintResult: raster),
  matchedVariants: matchedVariants,
);

class _PerSpecCodec extends FakeSpecCodec {
  _PerSpecCodec(this.bySpec);

  final Map<String, Future<RasterPrintDto?>> bySpec;

  @override
  Future<RasterPrintDto?> rasterPrintForSpec({
    required String specYaml,
    String? variant,
  }) => bySpec[specYaml] ?? Future.value();
}

void main() {
  testWidgets('a BLE printer offers the composer', (tester) async {
    await _pump(tester, _raster());
    await tester.tap(find.text('Print a label'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PrintLabelScreen), findsOneWidget);
    // A 96-dot head is narrow: the composer starts with text along the tape.
    final along = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Text along the tape'),
    );
    expect(along.value, isTrue);
  });

  testWidgets('nothing shows for a device that is not a printer', (
    tester,
  ) async {
    await _pump(tester, null);
    expect(find.text('Print a label'), findsNothing);
  });

  testWidgets('nothing shows for a printer this build cannot drive', (
    tester,
  ) async {
    await _pump(tester, _raster(transport: null));
    expect(find.text('Print a label'), findsNothing);
  });

  testWidgets('a network printer is not offered from a BLE panel', (
    tester,
  ) async {
    await _pump(tester, _raster(transport: 'raw_stream'));
    expect(find.text('Print a label'), findsNothing);
  });

  testWidgets('a surface scoped to another model is not offered', (
    tester,
  ) async {
    await _pump(
      tester,
      _raster(variants: const ['D110']),
      matchedVariants: const {'B21'},
    );
    expect(find.text('Print a label'), findsNothing);
  });

  testWidgets('the right model, or an unknown one, is offered', (tester) async {
    await _pump(
      tester,
      _raster(variants: const ['D110']),
      matchedVariants: const {'D110'},
    );
    expect(find.text('Print a label'), findsOneWidget);
    await _pump(tester, _raster(variants: const ['D110']));
    expect(find.text('Print a label'), findsOneWidget);
  });

  testWidgets('a previous spec\'s surface does not arrive after a swap', (
    tester,
  ) async {
    final oldResult = Completer<RasterPrintDto?>();
    final newResult = Completer<RasterPrintDto?>();
    final codec = _PerSpecCodec({
      'old': oldResult.future,
      'new': newResult.future,
    });
    await _pumpWith(tester, codec, specYaml: 'old');
    expect(find.text('Print a label'), findsNothing);

    await _pumpWith(tester, codec, specYaml: 'new');
    newResult.complete(null);
    await tester.pump();
    expect(find.text('Print a label'), findsNothing);

    oldResult.complete(_raster());
    await tester.pump();
    expect(
      find.text('Print a label'),
      findsNothing,
      reason: 'the old spec\'s printer surface belongs to the old spec',
    );
  });
}
