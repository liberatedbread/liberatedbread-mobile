// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Turning a layout into something to print: a job for a printer the app can
// drive, or files for the software of one it cannot.

import 'dart:io';

import '../../models/uv_printer.dart';
import '../plan_export_service.dart' show ExportedFile;
import '../spec_pack_service.dart' show CacheDirResolver;
import 'uv_art_engine.dart';
import 'uv_layout.dart';

/// Everything on [layout]'s bed as one job. Seconds of work for a full bed.
Future<UvPrintJob> renderUvJob(
  UvArtEngine engine,
  UvLayoutModel layout, {
  required int dpi,
}) async {
  final bed = layout.bed;
  final hasRelief = layout.hasRelief;
  final name = uvJobName(layout.items);
  final items = [
    for (final item in layout.items)
      (art: item.art, placement: item.placement, relief: item.relief),
  ];
  Future<UvExport> export(UvRaster raster) => engine.export(
    bedWidthMm: bed.widthMm,
    bedHeightMm: bed.heightMm,
    items: items,
    raster: raster,
    dpi: dpi,
  );

  // Both are started before anything is awaited, so that both are of the
  // layout as it was when asked, artworks since removed included.
  final (colour, height) = await (
    export(UvRaster.colour),
    hasRelief ? export(UvRaster.height) : Future<UvExport?>.value(),
  ).wait;
  return UvPrintJob(
    name: name,
    bedId: bed.id,
    xMm: colour.xMm,
    yMm: colour.yMm,
    widthMm: colour.widthMm,
    heightMm: colour.heightMm,
    dpi: dpi,
    artworkPng: colour.png,
    heightMapPng: height?.png,
    reliefMm: height?.fullScaleMm ?? 0,
  );
}

/// What to call a print of [items]: the first one's name, as a file's.
String uvJobName(List<UvLayoutItem> items) {
  final cleaned = (items.firstOrNull?.name ?? '')
      .replaceAll(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '')
      .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), '-');
  if (cleaned.isEmpty) return 'uv-print';
  return cleaned.length <= 40 ? cleaned : cleaned.substring(0, 40);
}

/// Writes a job out as PNGs to open in a printer's own software.
class UvExportService {
  final CacheDirResolver _resolveDir;

  /// Whether the folder is only a stop on the way to the share sheet. The
  /// last job's files are then removed first: a full bed is over 100 MB.
  final bool temporary;

  UvExportService({
    required CacheDirResolver dirResolver,
    required this.temporary,
  }) : _resolveDir = dirResolver;

  Future<List<ExportedFile>> save(UvPrintJob job) async {
    final dir = Directory('${(await _resolveDir()).path}/uv_prints');
    if (temporary && await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);

    final base = await _unusedName(dir, job.name);
    final heightMap = job.heightMapPng;
    return [
      await _write(dir, '$base-colour.png', job.artworkPng),
      if (heightMap != null)
        // The scale is in the name because nothing in a PNG can carry it, and
        // the printer's software has to be told.
        await _write(
          dir,
          '$base-height-${formatMm(job.reliefMm)}mm.png',
          heightMap,
        ),
    ];
  }

  Future<ExportedFile> _write(Directory dir, String name, List<int> png) async {
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(png, flush: true);
    return ExportedFile(file: file, displayName: name);
  }

  /// [name], or it numbered, so an earlier print's files are never replaced.
  static Future<String> _unusedName(Directory dir, String name) async {
    var tried = name;
    for (var n = 2; await File('${dir.path}/$tried-colour.png').exists(); n++) {
      tried = '$name-$n';
    }
    return tried;
  }
}

/// [mm] to a hundredth, without zeros that say nothing: 3, 2.5, 0.25.
String formatMm(double mm) {
  final text = mm.toStringAsFixed(2);
  return text
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '')
      .replaceFirst(RegExp(r'^-0$'), '0');
}
