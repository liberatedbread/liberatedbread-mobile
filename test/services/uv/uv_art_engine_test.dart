// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The import, the native engine and the export, for real, end to end.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_export_service.dart';
import 'package:liberated_bread_mobile/services/uv/uv_image_import.dart';
import 'package:liberated_bread_mobile/services/uv/uv_layout.dart';

import '../../fakes/fake_os_print_service.dart';
import '../../helpers/host_rust_lib.dart';

const _white = ui.Color(0xFFFFFFFF);
const _black = ui.Color(0xFF000000);
const _red = ui.Color(0xFFFF0000);

/// A PNG whose left half is [left] and right half [right].
Future<Uint8List> _png(
  int width,
  int height,
  ui.Color left,
  ui.Color right,
) async {
  final recorder = ui.PictureRecorder();
  final half = width / 2;
  ui.Canvas(recorder)
    ..drawRect(
      ui.Rect.fromLTWH(0, 0, half, height.toDouble()),
      ui.Paint()..color = left,
    )
    ..drawRect(
      ui.Rect.fromLTWH(half, 0, half, height.toDouble()),
      ui.Paint()..color = right,
    );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  final pdf = FakeOsPrintService();
  late bool native;
  setUpAll(() async => native = await initHostRustLib());

  group('reading an image', () {
    test('keeps its pixels', () async {
      final pixels = await decodeUvImage(
        await _png(40, 20, _red, _white),
        pdf: pdf,
      );
      expect((pixels.width, pixels.height), (40, 20));
      expect(pixels.rgba, hasLength(40 * 20 * 4));
      expect(pixels.rgba.sublist(0, 4), [255, 0, 0, 255]);
    });

    test('shrinks one with too many, in shape', () async {
      final pixels = await decodeUvImage(
        await _png(400, 200, _red, _white),
        pdf: pdf,
        maxPixels: 20000,
      );
      expect((pixels.width, pixels.height), (200, 100));
    });

    test('takes the first page of a PDF', () async {
      final page = await _png(30, 10, _red, _white);
      final pixels = await decodeUvImage(
        Uint8List.fromList('%PDF-1.7'.codeUnits),
        pdf: FakeOsPrintService(pages: [page]),
      );
      expect((pixels.width, pixels.height), (30, 10));
    });

    test('says so when it is not one, or a PDF has no pages', () async {
      for (final bytes in [
        Uint8List(0),
        Uint8List.fromList('not a picture'.codeUnits),
        Uint8List.fromList('%PDF-1.7'.codeUnits),
      ]) {
        await expectLater(
          decodeUvImage(bytes, pdf: pdf),
          throwsA(isA<UvImageException>()),
        );
      }
    });
  });

  test('an image with a height map becomes two matching rasters', () async {
    if (!native) return markTestSkipped('Rust library not built');
    const engine = RustUvArtEngine();
    final layout = UvLayoutModel(builtInUvPrinters.first);
    addTearDown(layout.dispose);

    final picture = await decodeUvImage(
      await _png(60, 30, _red, _white),
      pdf: pdf,
    );
    final art = await engine.load(picture);
    expect(art.hasHeightMap, isFalse);
    layout.add(art, name: 'flag', pixelWidth: 60, pixelHeight: 30);
    final id = layout.selected!.id;
    layout.useHeightMap(
      id,
      await art.withHeightMap(
        await decodeUvImage(await _png(8, 8, _white, _black), pdf: pdf),
      ),
    );
    expect(layout.selected!.art.hasHeightMap, isTrue);
    layout.setRelief(
      id,
      layout.selected!.relief.copyWith(heightMm: 2, smoothMm: 0, taperMm: 0),
    );

    final drawn = await layout.selected!.art.preview(
      placement: layout.selected!.placement,
      relief: layout.selected!.relief,
      view: UvView.height,
      fullScaleMm: layout.fullScaleMm,
      maxSide: 60,
    );
    expect((drawn.width, drawn.height), (60, 30));
    expect(drawn.peakMm, closeTo(2, 0.01));
    // Half of 5.08 x 2.54 mm, 2 mm tall.
    expect(drawn.reliefMl, closeTo(5.08 * 2.54 / 1000, 0.002));

    final job = await renderUvJob(engine, layout, dpi: 300);
    expect(job.reliefMm, 2);
    expect(job.widthMm, closeTo(5.08, 0.01));
    final colour = await decodeUvImage(job.artworkPng, pdf: pdf);
    final height = await decodeUvImage(job.heightMapPng!, pdf: pdf);
    expect((colour.width, colour.height), (60, 30));
    expect((height.width, height.height), (60, 30));
    List<int> at(UvPixels p, int x) => p.rgba.sublist(x * 4, x * 4 + 3);
    expect(at(colour, 5), [255, 0, 0]);
    expect(at(colour, 55), [255, 255, 255]);
    expect(at(height, 5), [255, 255, 255]);
    expect(at(height, 55), [0, 0, 0]);
  });

  test('what the engine cannot do is an error, not a crash', () async {
    if (!native) return markTestSkipped('Rust library not built');
    const engine = RustUvArtEngine();
    await expectLater(
      engine.load(UvPixels(rgba: Uint8List(3), width: 1, height: 1)),
      throwsA(anything),
    );
    await expectLater(
      engine.export(
        bedWidthMm: 100,
        bedHeightMm: 100,
        items: const [],
        raster: UvRaster.colour,
        dpi: 300,
      ),
      throwsA(anything),
    );
  });
}
