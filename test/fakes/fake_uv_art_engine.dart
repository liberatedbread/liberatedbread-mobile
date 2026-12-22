// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_image_import.dart';

/// What one preview was asked for.
typedef PreviewAsk = ({
  UvPlacement placement,
  UvRelief relief,
  UvView view,
  double fullScaleMm,
});

class FakeUvArt implements UvArt {
  @override
  final bool hasHeightMap;

  /// Holds previews back until it completes.
  Completer<void>? gate;

  /// Thrown by the next previews while set.
  Object? failure;

  final List<PreviewAsk> asked = [];
  final List<UvPixels> heightMaps = [];
  bool disposed = false;

  FakeUvArt({this.hasHeightMap = false});

  void _requireAlive() {
    if (disposed) throw StateError('used after dispose');
  }

  @override
  Future<UvArt> withHeightMap(UvPixels map) async {
    _requireAlive();
    heightMaps.add(map);
    return FakeUvArt(hasHeightMap: true);
  }

  @override
  Future<UvPreview> preview({
    required UvPlacement placement,
    required UvRelief relief,
    required UvView view,
    required double fullScaleMm,
    required int maxSide,
  }) async {
    _requireAlive();
    asked.add((
      placement: placement,
      relief: relief,
      view: view,
      fullScaleMm: fullScaleMm,
    ));
    await gate?.future;
    if (failure case final failure?) throw failure;
    return UvPreview(
      width: 2,
      height: 1,
      rgba: Uint8List.fromList([255, 0, 0, 255, 0, 0, 255, 255]),
      reliefMl: relief.source == UvReliefSource.flat ? 0 : 4.2,
      peakMm: relief.heightMm,
    );
  }

  @override
  void dispose() {
    _requireAlive();
    disposed = true;
  }
}

/// Answers every export with [png], cropped to nothing.
class FakeUvArtEngine implements UvArtEngine {
  final Uint8List png = Uint8List.fromList([1, 2, 3]);

  /// Everything loaded, and what it was loaded from.
  final List<FakeUvArt> arts = [];
  final List<UvPixels> loaded = [];
  final List<({UvRaster raster, int dpi, List<UvPlacedArt> items})> exports =
      [];

  /// Holds exports back until it completes.
  Completer<void>? gate;

  /// Thrown by the next exports while set.
  Object? failure;

  @override
  Future<UvArt> load(UvPixels image) async {
    loaded.add(image);
    final art = FakeUvArt();
    arts.add(art);
    return art;
  }

  @override
  Future<UvExport> export({
    required double bedWidthMm,
    required double bedHeightMm,
    required List<UvPlacedArt> items,
    required UvRaster raster,
    required int dpi,
  }) async {
    exports.add((raster: raster, dpi: dpi, items: items));
    await gate?.future;
    if (failure case final failure?) throw failure;
    final first = items.first.placement;
    return UvExport(
      png: png,
      width: 10,
      height: 10,
      xMm: first.xMm,
      yMm: first.yMm,
      widthMm: first.widthMm,
      heightMm: first.heightMm,
      fullScaleMm: items.fold(
        0,
        (tallest, i) =>
            i.relief.source != UvReliefSource.flat &&
                i.relief.heightMm > tallest
            ? i.relief.heightMm
            : tallest,
      ),
    );
  }
}
