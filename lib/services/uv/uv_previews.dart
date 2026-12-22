// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Keeping a drawing of each artwork up to date with the layout.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../core/log.dart';
import 'uv_art_engine.dart';
import 'uv_layout.dart';

/// Everything a drawing depends on. Where the artwork lies is not in it, so
/// dragging draws nothing.
typedef _Look = ({
  UvArtwork art,
  double widthMm,
  bool mirrored,
  int turns,
  UvRelief relief,
  UvView view,
  double fullScaleMm,
});

/// One artwork as last drawn. It may be a moment behind the layout.
class UvPicture {
  /// Null when it could not be drawn.
  final ui.Image? image;

  /// The ink its relief takes, in millilitres.
  final double reliefMl;
  final _Look _look;

  UvPicture._(this.image, this.reliefMl, this._look);
}

/// Draws the artworks of a [UvLayoutModel], one at a time.
///
/// A slider moves faster than a relief can be drawn. Changes that land while
/// one is being drawn are not queued: the next drawing is of the latest.
class UvPreviews extends ChangeNotifier {
  /// The long side of a drawing, in pixels. Enough for a phone's width, few
  /// enough to keep up with a finger on a slider.
  static const _maxSide = 720;

  final UvLayoutModel _layout;
  final Map<int, UvPicture> _pictures = {};
  UvView _view = UvView.colour;
  bool _drawing = false;
  bool _disposed = false;

  UvPreviews(this._layout) {
    _layout.addListener(_update);
    _update();
  }

  UvView get view => _view;

  set view(UvView view) {
    if (view == _view) return;
    _view = view;
    notifyListeners();
    _update();
  }

  UvPicture? operator [](int id) => _pictures[id];

  _Look _lookOf(UvLayoutItem item) => (
    art: item.art,
    // Only a relief is of a size: smoothing and slopes are in mm.
    widthMm: item.relief.source == UvReliefSource.flat ? 0 : item.widthMm,
    mirrored: item.mirrored,
    turns: item.quarterTurns,
    relief: item.relief,
    view: _view,
    fullScaleMm: _view == UvView.height ? _layout.fullScaleMm : 0,
  );

  void _update() {
    final ids = {for (final item in _layout.items) item.id};
    _pictures.removeWhere((id, picture) {
      if (ids.contains(id)) return false;
      picture.image?.dispose();
      return true;
    });
    if (!_drawing) unawaited(_drawAll());
  }

  Future<void> _drawAll() async {
    _drawing = true;
    try {
      while (!_disposed) {
        final item = _next();
        if (item == null) return;
        await _draw(item, _lookOf(item));
        if (!_disposed) notifyListeners();
      }
    } finally {
      _drawing = false;
    }
  }

  /// An artwork whose drawing is out of date, the selected one first.
  UvLayoutItem? _next() {
    bool stale(UvLayoutItem item) => _pictures[item.id]?._look != _lookOf(item);

    final selected = _layout.selected;
    if (selected != null && stale(selected)) return selected;
    return _layout.items.where(stale).firstOrNull;
  }

  Future<void> _draw(UvLayoutItem item, _Look look) async {
    var picture = UvPicture._(null, 0, look);
    try {
      final drawn = await look.art.preview(
        placement: item.placement,
        relief: look.relief,
        view: look.view,
        fullScaleMm: look.fullScaleMm,
        maxSide: _maxSide,
      );
      picture = UvPicture._(await _toImage(drawn), drawn.reliefMl, look);
    } on Object catch (e) {
      // Kept as it is, so that it is not tried again until something changes.
      Log.ui.warning('could not draw a UV artwork', error: e);
    }
    if (_disposed || !_layout.items.any((i) => i.id == item.id)) {
      picture.image?.dispose();
      return;
    }
    _pictures[item.id]?.image?.dispose();
    _pictures[item.id] = picture;
  }

  static Future<ui.Image> _toImage(UvPreview preview) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      preview.rgba,
      preview.width,
      preview.height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  @override
  void dispose() {
    _disposed = true;
    _layout.removeListener(_update);
    for (final picture in _pictures.values) {
      picture.image?.dispose();
    }
    _pictures.clear();
    super.dispose();
  }
}
