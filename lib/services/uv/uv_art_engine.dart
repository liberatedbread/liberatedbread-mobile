// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Rust relief engine, behind an interface a widget test can stand in for.

import 'dart:typed_data';

import '../../models/uv_printer.dart';
import '../../src/rust/api/uv_print_api.dart';
import '../../src/rust/uv_art.dart';

export '../../src/rust/api/uv_print_api.dart' show UvArtwork;
export '../../src/rust/uv_art.dart';

/// An image's straight-alpha RGBA, row by row from the top.
typedef UvPixels = ({Uint8List rgba, int width, int height});

/// One artwork's place in an export.
typedef UvPlacedArt = ({UvArtwork art, UvPlacement placement, UvRelief relief});

abstract class UvArtEngine {
  Future<UvArtwork> load(UvPixels image);

  /// Write [items] on [bed] as PNGs, later ones over earlier ones: the
  /// colours, and to [heightPath] the heights, white as tall as the tallest.
  Future<UvExport> export({
    required UvBed bed,
    required List<UvPlacedArt> items,
    required int dpi,
    required String colourPath,
    String? heightPath,
  });
}

class RustUvArtEngine implements UvArtEngine {
  const RustUvArtEngine();

  @override
  Future<UvArtwork> load(UvPixels image) =>
      uvArtwork(width: image.width, height: image.height, rgba: image.rgba);

  @override
  Future<UvExport> export({
    required UvBed bed,
    required List<UvPlacedArt> items,
    required int dpi,
    required String colourPath,
    String? heightPath,
  }) async {
    final layout = uvLayout(bedWidthMm: bed.widthMm, bedHeightMm: bed.heightMm);
    try {
      for (final (:art, :placement, :relief) in items) {
        layout.add(art: art, placement: placement, relief: relief);
      }
      return await layout.exportPng(
        dpi: dpi,
        colourPath: colourPath,
        heightPath: heightPath,
      );
    } finally {
      layout.dispose();
    }
  }
}
