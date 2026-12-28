// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/led_pixels.dart';

/// A frame from rows of letters: r, g, w and '.' for off.
Uint8List _frame(List<String> rows) => Uint8List.fromList([
  for (final row in rows)
    for (final c in row.split(''))
      ...switch (c) {
        'r' => [255, 0, 0],
        'g' => [0, 255, 0],
        'w' => [255, 255, 255],
        _ => [0, 0, 0],
      },
]);

int _lit(Uint8List f) {
  var n = 0;
  for (var i = 0; i < f.length; i += 3) {
    if (f[i] + f[i + 1] + f[i + 2] > 0) n++;
  }
  return n;
}

int _colors(Uint8List f) => {
  for (var i = 0; i < f.length; i += 3)
    (f[i] << 16) | (f[i + 1] << 8) | f[i + 2],
}.length;

/// A two-frame GIF, 1x1: red for 100 ms, then green for 300 ms.
final _gif = base64Decode(
  'R0lGODlhAQABAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAA'
  'AQABAAAIBAABBAQAIfkEAR4AAQAsAAAAAAEAAQCBAP8AAAAAAAAAAAAACAQAAQQEADs=',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fill stays inside the outline and leaves the original alone', () {
    final before = _frame(['rrr.', 'r.r.', 'rrr.']);
    final after = floodFill(before, 4, 3, 1, 1, 0x00FF00);
    expect(after, _frame(['rrr.', 'rgr.', 'rrr.']));
    expect(before, _frame(['rrr.', 'r.r.', 'rrr.']));
    expect(
      floodFill(before, 4, 3, 3, 0, 0x00FF00),
      _frame(['rrrg', 'r.rg', 'rrrg']),
    );
  });

  test('fill does not leak round the edge from row to row', () {
    expect(
      floodFill(_frame(['..r', 'r..']), 3, 2, 0, 0, 0x00FF00),
      _frame(['ggr', 'rgg']),
    );
    expect(
      floodFill(_frame(['.rr', 'rr.']), 3, 2, 0, 0, 0x00FF00),
      _frame(['grr', 'rr.']),
    );
  });

  test('flips, moves and inverts', () {
    final f = _frame(['rg.', '..w']);
    expect(flipHorizontal(f, 3, 2), _frame(['.gr', 'w..']));
    expect(flipVertical(f, 3, 2), _frame(['..w', 'rg.']));
    expect(shiftFrame(f, 3, 2, 1, 0), _frame(['.rg', 'w..']));
    expect(shiftFrame(f, 3, 2, -1, 0), _frame(['g.r', '.w.']));
    expect(shiftFrame(f, 3, 2, 0, 1), _frame(['..w', 'rg.']));
    expect(invertFrame(_frame(['w.'])), _frame(['.w']));
  });

  test('a photo is reduced to few colours, and black stays off', () {
    final smooth = Uint8List.fromList([
      for (var i = 0; i < 256; i++) ...[i, 255 - i, i ~/ 2],
      0,
      0,
      0,
    ]);
    final reduced = reduceColors(smooth, 16);
    expect(_colors(reduced), lessThanOrEqualTo(16));
    expect(reduced.sublist(reduced.length - 3), [0, 0, 0]);
    final few = _frame(['rgw.']);
    expect(identical(reduceColors(few, 16), few), isTrue);
  });

  testWidgets('a GIF keeps its frames and its pace', (tester) async {
    await tester.runAsync(() async {
      final picture = await importPicture(
        _gif,
        width: 2,
        height: 2,
        fit: PictureFit.fill,
        maxFrames: 10,
      );
      expect(picture.frames, [
        _frame(['rr', 'rr']),
        _frame(['gg', 'gg']),
      ]);
      expect(picture.delayMs, 200);
      expect(picture.shortened, isFalse);

      final still = await importPicture(
        _gif,
        width: 2,
        height: 2,
        fit: PictureFit.fill,
        maxFrames: 1,
      );
      expect(still.frames, [
        _frame(['rr', 'rr']),
      ]);
      expect(still.delayMs, isNull);
      expect(still.shortened, isTrue);
    });
  });

  testWidgets('a wide picture fills the panel or shows whole', (tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 40, 10),
        Paint()..color = const Color(0xFFFF0000),
      );
      final image = await recorder.endRecording().toImage(40, 10);
      final png = (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      Future<int> lit(PictureFit fit) async => _lit(
        (await importPicture(
          png,
          width: 8,
          height: 8,
          fit: fit,
          maxFrames: 1,
        )).frames.single,
      );
      expect(await lit(PictureFit.fill), 64);
      expect(await lit(PictureFit.whole), lessThan(40));
    });
  });

  testWidgets('a file that is no picture says so', (tester) async {
    await tester.runAsync(() async {
      await expectLater(
        importPicture(
          Uint8List.fromList(utf8.encode('%PDF-1.4 not a picture')),
          width: 8,
          height: 8,
          fit: PictureFit.fill,
          maxFrames: 1,
        ),
        throwsA(isA<LedPictureException>()),
      );
    });
  });

  testWidgets('text fits, scrolls off, and never exceeds its frames', (
    tester,
  ) async {
    await tester.runAsync(() async {
      Future<List<Uint8List>> make(String text, bool scroll, int max) =>
          textFrames(
            text,
            width: 32,
            height: 16,
            color: const Color(0xFFFF0000),
            scroll: scroll,
            maxFrames: max,
          );
      final still = await make('Hi', false, 60);
      expect(still, hasLength(1));
      expect(_lit(still.single), greaterThan(0));

      final scrolled = await make('Hello there', true, 20);
      expect(scrolled, hasLength(20));
      // It comes in from the right, so the first frame is still empty.
      expect(_lit(scrolled.first), 0);
      expect(scrolled.skip(1).any((f) => _lit(f) > 0), isTrue);
    });
  });
}
