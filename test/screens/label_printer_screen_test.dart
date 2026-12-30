// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// F-051: the "Reading printer status…" line sat beside its spinner as a bare
// Text, so at accessibility text sizes on a narrow phone it overflowed the
// status card.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/label_printer_screen.dart';
import 'package:liberated_bread_mobile/services/brother_ql_print_service.dart';
import 'package:liberated_bread_mobile/screens/print_label_screen.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';
import '../helpers/surface.dart';

/// Never answers the status request, so the screen stays in its loading
/// state and no socket is ever opened.
class _HangingCodec extends FakeSpecCodec {
  @override
  Future<Uint8List> brotherQlStatusRequest() => Completer<Uint8List>().future;
}

/// Answers the status request with a fixed payload and decodes it to
/// [status], so the screen's print gate can be driven without a socket.
class _StatusCodec extends FakeSpecCodec {
  final BrotherQlStatusDto status;
  _StatusCodec(this.status, {LabelCanvasDto? canvas, RasterPrintDto? raster})
    : super(brotherLabelCanvas: canvas, rasterPrintResult: raster);

  @override
  Future<Uint8List> brotherQlStatusRequest() async => Uint8List(3);

  @override
  Future<BrotherQlStatusDto> decodeBrotherQlStatus({
    required List<int> reply,
  }) async => status;
}

/// Plays back one scripted result per status read.
class _ScriptedPrinter extends BrotherQlPrintService {
  final List<BrotherQlSendResult> results;
  _ScriptedPrinter(this.results);

  @override
  Future<BrotherQlSendResult> send(
    String host,
    int port,
    List<int> payload, {
    bool readStatus = false,
  }) async => results.removeAt(0);
}

const _raster = RasterPrintDto(
  encodable: true,
  dpi: 300,
  dpiAssumed: false,
  media: [
    PrintMediaDto(
      name: '29x90mm die-cut (DK-11201)',
      kind: 'die_cut',
      widthMm: 29,
      lengthMm: 90,
      printWidthDots: 306,
      printLengthDots: 991,
    ),
    PrintMediaDto(
      name: '62mm continuous (DK-22205)',
      kind: 'continuous',
      widthMm: 62,
      printWidthDots: 696,
    ),
  ],
  variants: [],
  hardwareTested: true,
);

class _MediaCodec extends _StatusCodec {
  final List<BrotherQlJobParamsDto> jobs = [];

  _MediaCodec() : super(_ready, raster: _raster);

  @override
  Future<Uint8List> renderBrotherQlTestLabel({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  }) async {
    jobs.add(params);
    return Uint8List(3);
  }

  @override
  Future<LabelCanvasDto> brotherQlLabelCanvas({
    required String specYaml,
    required BrotherQlJobParamsDto params,
  }) async => LabelCanvasDto(
    widthDots: params.mediaWidthMm == 62 ? 696 : 306,
    dpi: 300,
    mediaName:
        '${params.mediaWidthMm} mm '
        '${params.mediaDieCut ? 'die-cut' : 'continuous'}',
  );
}

const _ready = BrotherQlStatusDto(
  mediaWidthMm: 29,
  mediaType: 'die_cut',
  mediaLengthMm: 90,
  statusType: 0,
  phase: 0,
  errors: [],
  readyToPrint: true,
);

Future<void> _pumpScreen(
  WidgetTester tester, {
  required List<BrotherQlSendResult> results,
  FakeSpecCodec? codec,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        specCodecProvider.overrideWithValue(codec ?? _StatusCodec(_ready)),
        brotherQlPrintServiceProvider.overrideWithValue(
          _ScriptedPrinter(results),
        ),
      ],
      child: MaterialApp(
        home: LabelPrinterScreen(device: _printer, controls: _controls),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

bool _printEnabled(WidgetTester tester) {
  final button = tester.widget<ButtonStyleButton>(
    find.ancestor(
      of: find.text('Print test label'),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    ),
  );
  return button.onPressed != null;
}

final _printer = NetworkDevice(
  host: '192.168.1.40',
  name: 'Brother QL-820NWB',
  port: 9100,
  sources: const {NetworkDiscoverySource.mdns},
  discoveredAt: DateTime(2026, 1, 1),
);

const _controls = NetworkControls(
  specYaml: 'spec',
  entities: [],
  rasterPrintHandler: 'brother_ql_raster',
);

void main() {
  testWidgets('the loading state renders without overflow at 320 pt and 3x '
      'text', (tester) async {
    useSurface(tester, const Size(320, 800));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [specCodecProvider.overrideWithValue(_HangingCodec())],
        child: MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(3.0)),
              child: LabelPrinterScreen(device: _printer, controls: _controls),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Reading printer status…'), findsOneWidget);
  });

  // Before the fix _canPrint ignored _error, so an unreachable printer (a
  // null status) enabled Print and the dialog claimed it "did not report
  // its media".
  testWidgets('a failed status read keeps Print disabled', (tester) async {
    await _pumpScreen(
      tester,
      results: [const BrotherQlSendFailed('Could not reach the printer.')],
    );
    expect(find.text('Could not reach the printer.'), findsOneWidget);
    expect(_printEnabled(tester), isFalse);
  });

  // Before the fix a failed Refresh kept the previous roll's status, so
  // Print stayed enabled against stale media.
  testWidgets('a failed refresh after a good read disables Print', (
    tester,
  ) async {
    await _pumpScreen(
      tester,
      results: [
        BrotherQlSendOk(Uint8List(32)),
        const BrotherQlSendFailed('Could not reach the printer.'),
      ],
    );
    expect(_printEnabled(tester), isTrue);

    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Could not reach the printer.'), findsOneWidget);
    expect(_printEnabled(tester), isFalse);
  });

  testWidgets('reachable but silent still offers Print with the 62 mm '
      'fallback', (tester) async {
    await _pumpScreen(tester, results: [const BrotherQlSendOk(null)]);
    expect(_printEnabled(tester), isTrue);
    await tester.tap(find.text('Print test label'));
    await tester.pumpAndSettle();
    expect(find.textContaining('62 mm continuous roll'), findsOneWidget);
  });

  testWidgets('Compose a label opens the composer sized to the roll', (
    tester,
  ) async {
    useSurface(tester, const Size(800, 1600));
    await _pumpScreen(
      tester,
      results: [BrotherQlSendOk(Uint8List(32))],
      codec: _StatusCodec(
        _ready,
        canvas: const LabelCanvasDto(
          widthDots: 306,
          dpi: 300,
          mediaName: '29mm x 90mm die-cut (DK-11201)',
        ),
      ),
    );

    await tester.tap(find.text('Compose a label'));
    // Not pumpAndSettle: the composer's preview spinner runs until its
    // (real, async) render lands, which a fake clock never lets happen.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(PrintLabelScreen), findsOneWidget);
    expect(
      find.text('Brother QL-820NWB · 29mm x 90mm die-cut (DK-11201)'),
      findsOneWidget,
    );
  });

  testWidgets('an explicit media choice drives the job and composer', (
    tester,
  ) async {
    useSurface(tester, const Size(800, 1600));
    final codec = _MediaCodec();
    await _pumpScreen(
      tester,
      results: [BrotherQlSendOk(Uint8List(32)), const BrotherQlSendOk(null)],
      codec: codec,
    );

    await tester.tap(find.text('Printer reported'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('62mm continuous (DK-22205)').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Print test label'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Print'));
    await tester.pumpAndSettle();

    expect(codec.jobs.single.mediaWidthMm, 62);
    expect(codec.jobs.single.mediaLengthMm, 0);
    expect(codec.jobs.single.mediaDieCut, isFalse);

    await tester.tap(find.text('Compose a label'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Brother QL-820NWB · 62 mm continuous'), findsOneWidget);
  });
}
