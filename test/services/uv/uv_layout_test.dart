// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_layout.dart';

import '../../fakes/fake_uv_art_engine.dart';
import '../../helpers/uv_fixtures.dart';

const _shallow = UvPrinterProfile(
  beds: [UvBed(id: 'bed', name: 'Bed', widthMm: 100, heightMm: 100)],
  maxReliefMm: 1,
);

void main() {
  late UvLayoutModel layout;
  setUp(() => layout = UvLayoutModel(testUvProfile));

  /// 600 x 300 pixels, so 50.8 x 25.4 mm at 300 dpi.
  FakeUvArt add([int width = 600, int height = 300]) {
    final art = FakeUvArt();
    layout.add(art, name: 'a.png', pixelWidth: width, pixelHeight: height);
    return art;
  }

  UvLayoutItem item() => layout.selected!;

  test('an image comes in sharp, centred and selected', () {
    add();
    expect(item().widthMm, closeTo(50.8, 1e-6));
    expect(item().heightMm, closeTo(25.4, 1e-6));
    expect(item().xMm + item().acrossMm / 2, closeTo(150, 1e-6));
    expect(item().yMm + item().downMm / 2, closeTo(100, 1e-6));
    expect(item().imageDpi, closeTo(300, 1e-6));
    expect(item().isSoft, isFalse);
    expect(layout.fullScaleMm, 0);
  });

  test('an image too large for the bed comes in filling it', () {
    add(10000, 1000);
    expect(item().acrossMm, closeTo(300, 1e-6));
    expect(item().overhangs(layout.bed), isFalse);
  });

  test('turning keeps the middle where it was, and four turns is none', () {
    add();
    final before = item();
    layout.turn(item().id);
    expect(item().acrossMm, closeTo(before.downMm, 1e-9));
    expect(
      item().xMm + item().acrossMm / 2,
      closeTo(before.xMm + before.acrossMm / 2, 1e-6),
    );
    // The engine takes the image's own size and turns it itself.
    expect(item().placement.widthMm, closeTo(before.widthMm, 1e-9));
    expect(item().placement.quarterTurns, 1);
    for (var i = 0; i < 3; i++) {
      layout.turn(item().id);
    }
    expect(item().quarterTurns, 0);
    expect(item().xMm, closeTo(before.xMm, 1e-6));
  });

  test('a mirror flips it where it lies, turned or not', () {
    add();
    layout.mirror(item().id);
    expect(item().placement.mirrored, isTrue);
    expect(item().placement.quarterTurns, 0);
    layout.turn(item().id);
    final before = item();
    layout.mirror(item().id);
    // Turned right and seen in a mirror is turned left.
    expect(item().placement.mirrored, isFalse);
    expect(item().placement.quarterTurns, 3);
    expect((item().xMm, item().acrossMm), (before.xMm, before.acrossMm));
  });

  test('either side sizes it, as it lies, and its shape is kept', () {
    add();
    layout.resize(item().id, acrossMm: 100);
    expect(item().downMm, closeTo(50, 1e-6));
    layout.resize(item().id, downMm: 30);
    expect(item().acrossMm, closeTo(60, 1e-6));
    layout.turn(item().id);
    layout.resize(item().id, acrossMm: 10);
    expect(item().acrossMm, closeTo(10, 1e-6));
    expect(item().downMm, closeTo(20, 1e-6));
  });

  test('a turned artwork fills the bed too', () {
    add();
    layout.turn(item().id);
    layout.fit(item().id);
    expect(item().downMm, closeTo(200, 1e-6));
    expect(item().acrossMm, closeTo(100, 1e-6));
    expect(item().overhangs(layout.bed), isFalse);
  });

  test('it can hang off the bed but never be lost', () {
    add();
    for (final (dx, dy) in [(-9999.0, 0.0), (9999.0, -9999.0), (0.0, 9999.0)]) {
      layout.moveBy(item().id, dx, dy);
      expect(item().overhangs(layout.bed), isTrue);
      expect(item().xMm, lessThan(300));
      expect(item().xMm + item().acrossMm, greaterThan(0));
      expect(item().yMm, lessThan(200));
      expect(item().yMm + item().downMm, greaterThan(0));
    }
  });

  test('it never gets too small to see or print', () {
    add();
    layout.resize(item().id, acrossMm: 0.0001);
    expect(item().acrossMm, closeTo(2, 1e-6));
    expect(item().downMm, closeTo(1, 1e-6));
  });

  test('a copy shares the pixels, which go with the last of them', () {
    final art = add();
    final first = item().id;
    layout.duplicate(first);
    expect(layout.items, hasLength(2));
    expect(item().id, isNot(first));
    expect(item().xMm, greaterThan(layout.items.first.xMm));

    layout.remove(first);
    expect(art.isDisposed, isFalse);
    layout.remove(item().id);
    expect(art.isDisposed, isTrue);
    expect(layout.items, isEmpty);
    expect(layout.selected, isNull);
  });

  test('a height map goes to one artwork, not to its copy', () {
    final art = add();
    final first = item().id;
    layout.duplicate(first);
    final mapped = FakeUvArt(hasHeightMap: true);
    layout.useHeightMap(first, mapped);
    expect(layout.items.first.art, mapped);
    expect(layout.items.first.relief.source, UvReliefSource.heightMap);
    expect(layout.items.last.art, art);
    expect(layout.items.last.relief.source, UvReliefSource.flat);
    expect(art.isDisposed, isFalse);
  });

  test('a height map that arrives after its artwork has gone is let go', () {
    add();
    final id = item().id;
    layout.remove(id);
    final mapped = FakeUvArt(hasHeightMap: true);
    layout.useHeightMap(id, mapped);
    expect(mapped.isDisposed, isTrue);
  });

  test('the height scale is the tallest relief, and flat ones have none', () {
    add();
    final relief = item().relief;
    layout.setRelief(
      item().id,
      relief.copyWith(source: UvReliefSource.raised, heightMm: 2),
    );
    add();
    layout.setRelief(item().id, relief.copyWith(heightMm: 3));
    expect(layout.fullScaleMm, 2);
  });

  test('no relief is taller than the printer can build', () {
    add();
    layout.setRelief(
      item().id,
      item().relief.copyWith(source: UvReliefSource.raised, heightMm: 99),
    );
    expect(item().relief.heightMm, 4);

    expect(layout.setPrinter(_shallow, _shallow.beds.first), isTrue);
    expect(item().relief.heightMm, 1);
    // Nothing left to lower, so nothing to tell anyone.
    expect(layout.setPrinter(_shallow, _shallow.beds.first), isFalse);
  });

  test('lowering a relief nobody turned on is not news', () {
    add();
    layout.setRelief(item().id, item().relief.copyWith(heightMm: 4));
    expect(layout.setPrinter(_shallow, _shallow.beds.first), isFalse);
    expect(item().relief.heightMm, 1);
  });

  test('a smaller bed brings artwork back within reach', () {
    add();
    layout.moveTo(item().id, xMm: 250, yMm: 170);
    layout.setPrinter(testUvProfile, testUvProfile.beds.last);
    expect(item().xMm, lessThanOrEqualTo(95));
    expect(item().yMm, lessThanOrEqualTo(45));
  });

  test('disposing lets go of every image once', () {
    final one = add();
    layout.duplicate(item().id);
    final two = add();
    // The fake throws if it is disposed twice.
    layout.dispose();
    expect(one.isDisposed, isTrue);
    expect(two.isDisposed, isTrue);
  });
}
