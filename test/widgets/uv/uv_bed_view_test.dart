// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The bed is a promise about the print: what it shows is what is exported.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/uv_printer.dart';
import 'package:liberated_bread_mobile/services/uv/uv_art_engine.dart';
import 'package:liberated_bread_mobile/services/uv/uv_layout.dart';
import 'package:liberated_bread_mobile/services/uv/uv_previews.dart';
import 'package:liberated_bread_mobile/widgets/uv/uv_bed_view.dart';

import '../../fakes/fake_uv_art_engine.dart';

/// Draws as one flat grey, whatever it is asked for.
class _Grey extends FakeUvArt {
  final int grey;
  _Grey(this.grey);

  @override
  Future<UvPreview> preview({
    required UvPlacement placement,
    required UvRelief relief,
    required UvView view,
    required double fullScaleMm,
    required int maxSide,
  }) async => UvPreview(
    width: 1,
    height: 1,
    rgba: Uint8List.fromList([grey, grey, grey, 255]),
    reliefMl: 0,
  );
}

const _bed = UvBed(id: 'bed', name: 'Bed', widthMm: 100, heightMm: 100);

/// The bed, drawn a pixel to the millimetre.
Widget _view(UvLayoutModel layout, UvPreviews previews, {Key? key}) => Center(
  child: SizedBox.square(
    dimension: 100,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: RepaintBoundary(
          key: key,
          child: ListenableBuilder(
            listenable: Listenable.merge([layout, previews]),
            builder: (_, _) => UvBedView(layout: layout, previews: previews),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a tap selects what it lands on, or nothing', (tester) async {
    final layout = UvLayoutModel(
      const UvPrinterProfile(beds: [_bed], maxReliefMm: 5),
    );
    addTearDown(layout.dispose);
    for (final (name, x) in [('left', 5.0), ('right', 55.0)]) {
      layout.add(FakeUvArt(), name: name, pixelWidth: 9, pixelHeight: 9);
      final id = layout.selected!.id;
      layout.resize(id, acrossMm: 40);
      layout.moveTo(id, xMm: x, yMm: 5);
    }
    final previews = UvPreviews(layout);
    addTearDown(previews.dispose);
    await tester.pumpWidget(_view(layout, previews));
    final corner = tester.getTopLeft(find.byType(UvBedView));

    Future<String?> tap(double x, double y) async {
      await tester.tapAt(corner + Offset(x, y));
      await tester.pump();
      return layout.selected?.name;
    }

    expect(await tap(15, 15), 'left');
    expect(await tap(65, 15), 'right');
    expect(await tap(50, 95), isNull);
  });

  testWidgets('an artwork that cannot be drawn shows that, in its place', (
    tester,
  ) async {
    final layout = UvLayoutModel(
      const UvPrinterProfile(beds: [_bed], maxReliefMm: 5),
    );
    addTearDown(layout.dispose);
    layout.add(
      FakeUvArt()..failure = StateError('no memory'),
      name: 'cat',
      pixelWidth: 9,
      pixelHeight: 9,
    );
    layout.fit(layout.selected!.id);
    final previews = UvPreviews(layout);
    addTearDown(previews.dispose);
    await tester.pumpWidget(_view(layout, previews));
    await tester.pump();
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });

  testWidgets('heights that overlap show the taller, as they print', (
    tester,
  ) async {
    final layout = UvLayoutModel(
      const UvPrinterProfile(beds: [_bed], maxReliefMm: 5),
    );
    addTearDown(layout.dispose);
    // The low one goes over the tall one.
    for (final grey in [200, 50]) {
      layout.add(_Grey(grey), name: '$grey', pixelWidth: 100, pixelHeight: 100);
      layout.resize(layout.selected!.id, acrossMm: 40);
    }
    final [tall, low] = layout.items;
    layout.moveTo(tall.id, xMm: 10, yMm: 10);
    layout.moveTo(low.id, xMm: 30, yMm: 10);
    layout.select(null);
    final previews = UvPreviews(layout);
    addTearDown(previews.dispose);

    final key = GlobalKey();
    await tester.pumpWidget(_view(layout, previews, key: key));

    /// The grey at a point of the bed, a pixel being a millimetre.
    Future<int> Function(int x, int y) bedAt() {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (x, y) async {
        final image = await boundary.toImage();
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        image.dispose();
        return data!.getUint8((y * 100 + x) * 4);
      };
    }

    Future<List<int>> look() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      return (await tester.runAsync(() async {
        final at = bedAt();
        return [await at(20, 30), await at(40, 30), await at(60, 30)];
      }))!;
    }

    // Colours: the one on top is what is seen.
    expect(await look(), [200, 50, 50]);
    previews.view = UvView.height;
    expect(await look(), [200, 200, 50]);
    // And no height at all is black, as in the file.
    expect(await tester.runAsync(() => bedAt()(5, 90)), 0);
  });
}
