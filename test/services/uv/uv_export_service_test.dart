// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_export_service.dart';
import 'package:liberated_bread_mobile/services/uv/uv_layout.dart';

import '../../fakes/fake_uv_art_engine.dart';

UvPrintJob _job({double reliefMm = 0, String name = 'cat'}) => UvPrintJob(
  name: name,
  bedId: 'bed',
  xMm: 0,
  yMm: 0,
  widthMm: 10,
  heightMm: 10,
  dpi: 300,
  artworkPng: Uint8List.fromList([1]),
  heightMapPng: reliefMm > 0 ? Uint8List.fromList([2]) : null,
  reliefMm: reliefMm,
);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('uv_export'));
  tearDown(() => dir.deleteSync(recursive: true));

  UvExportService service({required bool temporary}) =>
      UvExportService(dirResolver: () async => dir, temporary: temporary);

  List<String> onDisk() => [
    for (final entry in dir.listSync(recursive: true))
      if (entry is File) entry.uri.pathSegments.last,
  ]..sort();

  test(
    'a flat print is one file; a relief adds one that says its scale',
    () async {
      final flat = await service(temporary: false).save(_job());
      expect(flat.map((f) => f.displayName), ['cat-colour.png']);

      final tall = await service(
        temporary: false,
      ).save(_job(name: 'dog', reliefMm: 2.5));
      expect(tall.map((f) => f.displayName), [
        'dog-colour.png',
        'dog-height-2.5mm.png',
      ]);
      expect(await tall.last.file.readAsBytes(), [2]);
    },
  );

  test('files that stay are never replaced', () async {
    await service(temporary: false).save(_job());
    await service(temporary: false).save(_job());
    expect(onDisk(), ['cat-2-colour.png', 'cat-colour.png']);
  });

  test('files on their way elsewhere do not pile up', () async {
    await service(temporary: true).save(_job(reliefMm: 1));
    await service(temporary: true).save(_job(name: 'dog'));
    expect(onDisk(), ['dog-colour.png']);
  });

  test('a job carries both rasters, the scale and where it goes', () async {
    final engine = FakeUvArtEngine();
    final layout = UvLayoutModel(builtInUvPrinters.first);
    layout.add(
      FakeUvArt(),
      name: 'A cat.jpg',
      pixelWidth: 100,
      pixelHeight: 100,
    );
    final item = layout.selected!;

    final flat = await renderUvJob(engine, layout, dpi: 300);
    expect(flat.heightMapPng, isNull);
    expect(flat.reliefMm, 0);
    expect(flat.name, 'A-cat');
    expect(flat.bedId, 'standard');
    expect(flat.xMm, item.xMm);
    expect(engine.exports.map((e) => e.raster), [UvRaster.colour]);

    layout.setRelief(
      item.id,
      item.relief.copyWith(source: UvReliefSource.raised, heightMm: 2),
    );
    final tall = await renderUvJob(engine, layout, dpi: 720);
    expect(tall.heightMapPng, isNotNull);
    expect(tall.reliefMm, 2);
    expect(engine.exports.last.dpi, 720);
  });

  test('any name an image has makes a file name', () {
    String named(String name) => uvJobName([
      UvLayoutItem(
        id: 1,
        name: name,
        art: FakeUvArt(),
        pixelWidth: 1,
        pixelHeight: 1,
        xMm: 0,
        yMm: 0,
        widthMm: 1,
        relief: const UvRelief(
          source: UvReliefSource.flat,
          heightMm: 1,
          invert: false,
          floor: 0,
          ceiling: 1,
          gamma: 1,
          smoothMm: 0,
          taperMm: 0,
        ),
      ),
    ]);
    expect(named('../../etc/passwd'), 'etc-passwd');
    expect(named('猫.png'), 'uv-print');
    expect(named('x' * 200), hasLength(40));
    expect(uvJobName(const []), 'uv-print');
  });

  test('millimetres are written without zeros that say nothing', () {
    expect([3.0, 2.5, 0.25, 100.0, 0.0, -0.001].map(formatMm), [
      '3',
      '2.5',
      '0.25',
      '100',
      '0',
      '0',
    ]);
  });
}
