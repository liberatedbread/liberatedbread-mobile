// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';

/// What one preview was asked for.
typedef PreviewAsk = ({
  UvPlacement placement,
  UvRelief relief,
  UvView view,
  double fullScaleMm,
});

class FakeUvArt implements UvArtwork {
  final bool _hasHeightMap;

  /// Holds previews back until it completes.
  Completer<void>? gate;

  /// Thrown by the next previews while set.
  Object? failure;

  final List<PreviewAsk> asked = [];

  /// The height map it was last given a copy with.
  UvPixels? heightMap;

  @override
  bool isDisposed = false;

  FakeUvArt({this._hasHeightMap = false});

  void _requireAlive() {
    if (isDisposed) throw StateError('used after dispose');
  }

  @override
  bool hasHeightMap() => _hasHeightMap;

  @override
  Future<UvArtwork> withHeightMap({
    required int width,
    required int height,
    required List<int> rgba,
  }) async {
    _requireAlive();
    heightMap = (rgba: Uint8List.fromList(rgba), width: width, height: height);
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
    );
  }

  @override
  void dispose() {
    _requireAlive();
    isDisposed = true;
  }
}

/// Writes nothing, and says each export covers its first artwork.
class FakeUvArtEngine implements UvArtEngine {
  /// Everything loaded.
  final List<FakeUvArt> arts = [];

  /// The paths each export was to write.
  final List<({String colour, String? height})> exports = [];

  /// Holds exports back until it completes.
  Completer<void>? gate;

  /// Thrown by the next exports while set.
  Object? failure;

  @override
  Future<UvArtwork> load(UvPixels image) async {
    final art = FakeUvArt();
    arts.add(art);
    return art;
  }

  @override
  Future<UvExport> export({
    required UvBed bed,
    required List<UvPlacedArt> items,
    required int dpi,
    required String colourPath,
    String? heightPath,
  }) async {
    exports.add((colour: colourPath, height: heightPath));
    await gate?.future;
    if (failure case final failure?) throw failure;
    final first = items.first.placement;
    return UvExport(
      xMm: first.xMm,
      yMm: first.yMm,
      widthMm: first.widthMm,
      heightMm: first.heightMm,
    );
  }
}
