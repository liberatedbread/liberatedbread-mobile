// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The Rust relief engine, behind an interface a widget test can stand in for.

import '../../src/rust/api/uv_print_api.dart' as rust;
import '../../src/rust/uv_art.dart';
import 'uv_image_import.dart';

export '../../src/rust/uv_art.dart';

/// An imported image, held by the engine.
abstract class UvArt {
  bool get hasHeightMap;

  /// The same image with [map] for its height, white tallest. This one is
  /// left as it was.
  Future<UvArt> withHeightMap(UvPixels map);

  /// Draw it as it will lie, at most [maxSide] pixels on its long side.
  /// [fullScaleMm] is the height [UvView.height] paints white.
  Future<UvPreview> preview({
    required UvPlacement placement,
    required UvRelief relief,
    required UvView view,
    required double fullScaleMm,
    required int maxSide,
  });

  /// Let go of the pixels. Nothing may be asked of it afterwards; what is
  /// already being drawn finishes.
  void dispose();
}

/// One artwork's place in an export.
typedef UvPlacedArt = ({UvArt art, UvPlacement placement, UvRelief relief});

abstract class UvArtEngine {
  Future<UvArt> load(UvPixels image);

  /// Write one raster of a bed, later artworks over earlier ones.
  Future<UvExport> export({
    required double bedWidthMm,
    required double bedHeightMm,
    required List<UvPlacedArt> items,
    required UvRaster raster,
    required int dpi,
  });
}

class RustUvArtEngine implements UvArtEngine {
  const RustUvArtEngine();

  @override
  Future<UvArt> load(UvPixels image) async => _RustUvArt(
    await rust.uvArtwork(
      rgba: image.rgba,
      width: image.width,
      height: image.height,
    ),
  );

  @override
  Future<UvExport> export({
    required double bedWidthMm,
    required double bedHeightMm,
    required List<UvPlacedArt> items,
    required UvRaster raster,
    required int dpi,
  }) async {
    final layout = rust.uvLayout(
      bedWidthMm: bedWidthMm,
      bedHeightMm: bedHeightMm,
    );
    try {
      for (final item in items) {
        layout.add(
          art: (item.art as _RustUvArt).artwork,
          placement: item.placement,
          relief: item.relief,
        );
      }
      return await layout.exportPng(raster: raster, dpi: dpi);
    } finally {
      layout.dispose();
    }
  }
}

class _RustUvArt implements UvArt {
  final rust.UvArtwork artwork;

  @override
  final bool hasHeightMap;

  _RustUvArt(this.artwork) : hasHeightMap = artwork.hasHeightMap();

  @override
  Future<UvArt> withHeightMap(UvPixels map) async => _RustUvArt(
    await artwork.withHeightMap(
      rgba: map.rgba,
      width: map.width,
      height: map.height,
    ),
  );

  @override
  Future<UvPreview> preview({
    required UvPlacement placement,
    required UvRelief relief,
    required UvView view,
    required double fullScaleMm,
    required int maxSide,
  }) => artwork.preview(
    placement: placement,
    relief: relief,
    view: view,
    fullScaleMm: fullScaleMm,
    maxSide: maxSide,
  );

  @override
  void dispose() => artwork.dispose();
}
