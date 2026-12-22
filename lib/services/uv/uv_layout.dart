// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What is on the bed and where, in millimetres from its top left corner.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../models/uv_printer.dart';
import 'uv_art_engine.dart';

const _mmPerInch = 25.4;

/// A copy of a relief with some of it changed.
extension UvReliefEdit on UvRelief {
  UvRelief copyWith({
    UvReliefSource? source,
    double? heightMm,
    bool? invert,
    double? floor,
    double? ceiling,
    double? gamma,
    double? smoothMm,
    double? taperMm,
  }) => UvRelief(
    source: source ?? this.source,
    heightMm: heightMm ?? this.heightMm,
    invert: invert ?? this.invert,
    floor: floor ?? this.floor,
    ceiling: ceiling ?? this.ceiling,
    gamma: gamma ?? this.gamma,
    smoothMm: smoothMm ?? this.smoothMm,
    taperMm: taperMm ?? this.taperMm,
  );

  /// The tallest it can come out.
  double get peakMm => source == UvReliefSource.flat ? 0 : heightMm;
}

/// One artwork on the bed.
@immutable
class UvLayoutItem {
  final int id;
  final String name;
  final UvArt art;

  /// The size of the image as imported.
  final int pixelWidth;
  final int pixelHeight;

  /// The top left corner of the space it takes up as it lies.
  final double xMm;
  final double yMm;

  /// The image's own width, before turning.
  final double widthMm;

  /// Quarter turns clockwise, 0 to 3.
  final int quarterTurns;
  final UvRelief relief;

  const UvLayoutItem({
    required this.id,
    required this.name,
    required this.art,
    required this.pixelWidth,
    required this.pixelHeight,
    required this.xMm,
    required this.yMm,
    required this.widthMm,
    required this.relief,
    this.quarterTurns = 0,
  });

  UvLayoutItem copyWith({
    int? id,
    UvArt? art,
    double? xMm,
    double? yMm,
    double? widthMm,
    int? quarterTurns,
    UvRelief? relief,
  }) => UvLayoutItem(
    id: id ?? this.id,
    name: name,
    art: art ?? this.art,
    pixelWidth: pixelWidth,
    pixelHeight: pixelHeight,
    xMm: xMm ?? this.xMm,
    yMm: yMm ?? this.yMm,
    widthMm: widthMm ?? this.widthMm,
    quarterTurns: quarterTurns ?? this.quarterTurns,
    relief: relief ?? this.relief,
  );

  double get heightMm => widthMm * pixelHeight / pixelWidth;

  /// Width and height as it lies, turned.
  double get acrossMm => quarterTurns.isOdd ? heightMm : widthMm;
  double get downMm => quarterTurns.isOdd ? widthMm : heightMm;

  /// This at the size that makes it [mm] across as it lies.
  UvLayoutItem scaledTo({required double acrossMm}) =>
      copyWith(widthMm: widthMm * acrossMm / this.acrossMm);

  UvPlacement get placement => UvPlacement(
    xMm: xMm,
    yMm: yMm,
    widthMm: widthMm,
    heightMm: heightMm,
    quarterTurns: quarterTurns,
  );

  /// The image's own pixels per inch at this size.
  double get imageDpi => pixelWidth / widthMm * _mmPerInch;

  bool overhangs(UvBed bed) =>
      xMm < -_slack ||
      yMm < -_slack ||
      xMm + acrossMm > bed.widthMm + _slack ||
      yMm + downMm > bed.heightMm + _slack;

  /// Less than ink spreads; without it, rounding makes a fitted artwork
  /// overhang.
  static const _slack = 0.01;
}

/// The bed being laid out. Tells its listeners about every change.
class UvLayoutModel extends ChangeNotifier {
  UvPrinterProfile _printer;
  UvBed _bed;
  final List<UvLayoutItem> _items = [];
  int? _selectedId;
  int _nextId = 1;

  UvLayoutModel(UvPrinterProfile printer, {UvBed? bed})
    : _printer = printer,
      _bed = bed ?? printer.beds.first;

  UvPrinterProfile get printer => _printer;
  UvBed get bed => _bed;

  /// Bottom to top.
  List<UvLayoutItem> get items => List.unmodifiable(_items);

  UvLayoutItem? get selected =>
      _items.where((item) => item.id == _selectedId).firstOrNull;

  /// The height white stands for in this layout's height map.
  double get fullScaleMm =>
      _items.fold(0, (tallest, i) => math.max(tallest, i.relief.peakMm));

  bool get hasRelief => fullScaleMm > 0;

  /// How much of an artwork always stays on the bed, so it can be got back.
  static const _keepOnBedMm = 5.0;
  static const _minSideMm = 2.0;
  static const _maxSideMm = 3000.0;

  /// The size an image comes in at, when the bed has room: sharp, and not a
  /// decision its owner has to undo.
  static const _importDpi = 300;

  /// Put a new artwork in the middle of the bed and select it.
  void add(
    UvArt art, {
    required String name,
    required int pixelWidth,
    required int pixelHeight,
  }) {
    // Unturned and at any size, to be sized next.
    final raw = UvLayoutItem(
      id: _nextId++,
      name: name,
      art: art,
      pixelWidth: pixelWidth,
      pixelHeight: pixelHeight,
      xMm: 0,
      yMm: 0,
      widthMm: pixelWidth / _importDpi * _mmPerInch,
      relief: UvRelief(
        source: UvReliefSource.flat,
        heightMm: math.min(1, _printer.maxReliefMm),
        invert: false,
        floor: 0,
        ceiling: 1,
        gamma: 1,
        smoothMm: 0.2,
        taperMm: 0.5,
      ),
    );
    final fitted = _fitted(raw);
    final item = _centred(raw.widthMm > fitted.widthMm ? fitted : raw);
    _items.add(_kept(item));
    _selectedId = item.id;
    notifyListeners();
  }

  void select(int? id) {
    if (id == _selectedId) return;
    _selectedId = id;
    notifyListeners();
  }

  void moveBy(int id, double dxMm, double dyMm) =>
      _change(id, (i) => i.copyWith(xMm: i.xMm + dxMm, yMm: i.yMm + dyMm));

  void moveTo(int id, {double? xMm, double? yMm}) =>
      _change(id, (i) => i.copyWith(xMm: xMm, yMm: yMm));

  /// Size it by how wide or how tall it lies, its shape and corner kept.
  void resize(int id, {double? acrossMm, double? downMm}) => _change(id, (i) {
    final across = acrossMm ?? downMm! * i.acrossMm / i.downMm;
    return i.scaledTo(acrossMm: across);
  });

  /// Turn it a quarter clockwise where it lies.
  void turn(int id) => _change(id, (i) {
    final turned = i.copyWith(quarterTurns: (i.quarterTurns + 1) % 4);
    return turned.copyWith(
      xMm: i.xMm + (i.acrossMm - turned.acrossMm) / 2,
      yMm: i.yMm + (i.downMm - turned.downMm) / 2,
    );
  });

  void centre(int id) => _change(id, _centred);

  /// As large as the bed allows.
  void fit(int id) => _change(id, (i) => _centred(_fitted(i)));

  void setRelief(int id, UvRelief relief) => _change(
    id,
    (i) => i.copyWith(
      relief: relief.copyWith(
        heightMm: math.min(relief.heightMm, _printer.maxReliefMm),
      ),
    ),
  );

  /// Give it [art], the same image with a height map, and print that height.
  void useHeightMap(int id, UvArt art) {
    final before = _items.where((i) => i.id == id).firstOrNull;
    if (before == null) return art.dispose();
    _change(
      id,
      (i) => i.copyWith(
        art: art,
        relief: i.relief.copyWith(source: UvReliefSource.heightMap),
      ),
    );
    _release(before.art);
  }

  /// Another of the same, a little down and to the right.
  void duplicate(int id) {
    final item = _items.where((i) => i.id == id).firstOrNull;
    if (item == null) return;
    final copy = item.copyWith(
      id: _nextId++,
      xMm: item.xMm + 10,
      yMm: item.yMm + 10,
    );
    _items.add(_kept(copy));
    _selectedId = copy.id;
    notifyListeners();
  }

  void remove(int id) {
    final item = _items.where((i) => i.id == id).firstOrNull;
    if (item == null) return;
    _items.remove(item);
    if (_selectedId == id) _selectedId = _items.lastOrNull?.id;
    _release(item.art);
    notifyListeners();
  }

  /// Lay out for another printer or bed. Answers whether a relief had to be
  /// lowered to what [printer] can build.
  bool setPrinter(UvPrinterProfile printer, UvBed bed) {
    _printer = printer;
    _bed = bed;
    var lowered = false;
    for (final (at, item) in _items.indexed) {
      var kept = _kept(item);
      if (kept.relief.heightMm > printer.maxReliefMm) {
        lowered |= kept.relief.source != UvReliefSource.flat;
        kept = kept.copyWith(
          relief: kept.relief.copyWith(heightMm: printer.maxReliefMm),
        );
      }
      _items[at] = kept;
    }
    notifyListeners();
    return lowered;
  }

  void _change(int id, UvLayoutItem Function(UvLayoutItem) change) {
    final at = _items.indexWhere((i) => i.id == id);
    if (at < 0) return;
    _items[at] = _kept(change(_items[at]));
    notifyListeners();
  }

  UvLayoutItem _fitted(UvLayoutItem i) => i.scaledTo(
    acrossMm:
        i.acrossMm *
        math.min(_bed.widthMm / i.acrossMm, _bed.heightMm / i.downMm),
  );

  UvLayoutItem _centred(UvLayoutItem i) => i.copyWith(
    xMm: (_bed.widthMm - i.acrossMm) / 2,
    yMm: (_bed.heightMm - i.downMm) / 2,
  );

  /// [i] at a size that can be printed and seen, and reachable on the bed.
  UvLayoutItem _kept(UvLayoutItem i) {
    final longest = math.max(i.acrossMm, i.downMm);
    final sized = i.scaledTo(
      acrossMm: i.acrossMm * longest.clamp(_minSideMm, _maxSideMm) / longest,
    );
    double kept(double at, double size, double bed) {
      final keep = math.min(_keepOnBedMm, size);
      return at.clamp(keep - size, bed - keep);
    }

    return sized.copyWith(
      xMm: kept(sized.xMm, sized.acrossMm, _bed.widthMm),
      yMm: kept(sized.yMm, sized.downMm, _bed.heightMm),
    );
  }

  /// Let go of [art] once no artwork on the bed is made from it.
  void _release(UvArt art) {
    if (!_items.any((i) => identical(i.art, art))) art.dispose();
  }

  @override
  void dispose() {
    for (final art in {for (final item in _items) item.art}) {
      art.dispose();
    }
    _items.clear();
    super.dispose();
  }
}
