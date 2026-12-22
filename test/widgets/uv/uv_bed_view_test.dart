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

void main() {
  testWidgets('heights that overlap show the taller, as they print', (
    tester,
  ) async {
    const bed = UvBed(id: 'bed', name: 'Bed', widthMm: 100, heightMm: 100);
    final layout = UvLayoutModel(
      const UvPrinterProfile(beds: [bed], maxReliefMm: 5),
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
    await tester.pumpWidget(
      Center(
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
                  builder: (_, _) =>
                      UvBedView(layout: layout, previews: previews),
                ),
              ),
            ),
          ),
        ),
      ),
    );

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
