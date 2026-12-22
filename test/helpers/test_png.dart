// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';
import 'dart:ui' as ui;

/// A PNG whose left half is [left] and whose right half is [right].
Future<Uint8List> testPng(
  int width,
  int height, {
  ui.Color left = const ui.Color(0xFF000000),
  ui.Color right = const ui.Color(0xFFFFFFFF),
}) async {
  final recorder = ui.PictureRecorder();
  final (half, tall) = (width / 2, height.toDouble());
  ui.Canvas(recorder)
    ..drawRect(ui.Rect.fromLTWH(0, 0, half, tall), ui.Paint()..color = left)
    ..drawRect(
      ui.Rect.fromLTWH(half, 0, half, tall),
      ui.Paint()..color = right,
    );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
