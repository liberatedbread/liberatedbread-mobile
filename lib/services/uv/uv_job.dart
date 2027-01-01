// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Turning a layout into something to print: a job for a printer the app can
// send to, or files for the software of one it cannot.

import 'dart:io';

import '../../core/private_directory.dart';
import '../../core/value_format.dart';
import '../../models/uv_printer.dart';
import 'uv_art_engine.dart';
import 'uv_layout.dart';

/// Write everything on [layout]'s bed into [folder] as one job. The folder is
/// this print's own, and goes if it fails. Seconds of work for a full bed.
Future<UvPrintJob> renderUvJob(
  UvArtEngine engine,
  UvLayoutModel layout, {
  required int dpi,
  required Directory folder,
  UvLayers? layers,
  Set<UvOption> options = const {},
  double? surfaceMm,
}) async {
  // Read before anything is awaited, so that the job is of the layout as it
  // was when asked for.
  final bed = layout.bed;
  final reliefMm = layout.fullScaleMm;
  final name = uvJobName(layout);
  final base = '${folder.path}/$name';
  final colours = File('$base-colour.png');
  // The scale is in the name because nothing in a PNG can carry it, and the
  // printer's software has to be told.
  final heights = reliefMm > 0
      ? File('$base-height-${formatMm(reliefMm)}mm.png')
      : null;
  final UvExport placed;
  try {
    placed = await engine.export(
      bed: bed,
      items: [
        for (final item in layout.items)
          (art: item.art, placement: item.placement, relief: item.relief),
      ],
      dpi: dpi,
      colourPath: colours.path,
      heightPath: heights?.path,
    );
  } on Object {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
    rethrow;
  }
  return UvPrintJob(
    name: name,
    bed: bed,
    xMm: placed.xMm,
    yMm: placed.yMm,
    widthMm: placed.widthMm,
    heightMm: placed.heightMm,
    dpi: dpi,
    colours: colours,
    heights: heights,
    reliefMm: reliefMm,
    layers: layers,
    options: options,
    surfaceMm: surfaceMm,
  );
}

/// What to call a print of [layout]: its first artwork's name, as a file's.
String uvJobName(UvLayoutModel layout) {
  final cleaned = (layout.items.firstOrNull?.name ?? '')
      .replaceAll(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '')
      .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), '-');
  if (cleaned.isEmpty) return 'uv-print';
  return cleaned.length <= 40 ? cleaned : cleaned.substring(0, 40);
}

/// A new folder in [downloads] for the print called [name], an earlier one's
/// left alone.
Directory keptUvFolder(Directory downloads, String name) {
  var folder = Directory('${downloads.path}/$name');
  for (var n = 2; folder.existsSync(); n++) {
    folder = Directory('${downloads.path}/$name-$n');
  }
  return folder..createSync(recursive: true);
}

/// A private folder in [temporary] for files that are only passing through.
/// The last print's go first: a full bed is over 100 MB. Created with
/// `createTemp` so it is 0700 on POSIX and cannot be read by another user on
/// a shared Linux /tmp.
Directory passingUvFolder(Directory temporary) {
  if (temporary.existsSync()) {
    for (final entity in temporary.listSync(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = entity.uri.pathSegments.lastWhere(
        (segment) => segment.isNotEmpty,
        orElse: () => '',
      );
      if (name.startsWith('uv-print-')) {
        try {
          entity.deleteSync(recursive: true);
        } catch (_) {
          // Best effort; the next print tries again.
        }
      }
    }
  }
  final folder = temporary.createTempSync('uv-print-');
  restrictDirectorySync(folder);
  return folder;
}
