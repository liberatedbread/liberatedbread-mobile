// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Turning a picked file into pixels the relief engine can hold.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../core/error_text.dart';
import '../../core/log.dart';
import '../print/os_print_service.dart';
import '../print/pdf_documents.dart';

/// An image's straight-alpha RGBA, row by row from the top.
class UvPixels {
  final Uint8List rgba;
  final int width;
  final int height;

  const UvPixels({
    required this.rgba,
    required this.width,
    required this.height,
  });
}

/// The file picked is not an image this device can read.
class UvImageException implements UserFacingException {
  const UvImageException();

  @override
  String get message =>
      'That file could not be read as an image. PNG, JPEG, WebP and PDF work '
      'everywhere.';

  @override
  String toString() => message;
}

/// The most pixels kept of an artwork: 96 MB, and 350 dpi over a full
/// 330 x 420 mm bed.
const uvArtworkMaxPixels = 24000000;

/// The most kept of a height map, which only has to be finer than the tenth
/// of a millimetre ink can hold.
const uvHeightMapMaxPixels = 8000000;

/// The resolution a PDF page is drawn at, vector artwork having none.
const _pdfDpi = 300;

/// Decode [bytes], shrinking it as it is read when it has more than
/// [maxPixels]. A PDF comes in as its first page.
///
/// The platform's own decoder reads it, so an iPhone's HEIC works on an
/// iPhone and a sideways photo comes in upright.
Future<UvPixels> decodeUvImage(
  Uint8List bytes, {
  required OsPrintService pdf,
  int maxPixels = uvArtworkMaxPixels,
}) async {
  try {
    if (!isPdf(bytes)) return await _decode(bytes, maxPixels);
    final pages = await pdf.rasterizePdf(bytes, dpi: _pdfDpi);
    return await _decode(pages.first, maxPixels);
  } on Object catch (e) {
    Log.ui.warning('could not decode an image for UV printing', error: e);
    throw const UvImageException();
  }
}

Future<UvPixels> _decode(Uint8List bytes, int maxPixels) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final ui.ImageDescriptor descriptor;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
  } finally {
    buffer.dispose();
  }
  try {
    final pixels = descriptor.width * descriptor.height;
    final scale = pixels > maxPixels ? math.sqrt(maxPixels / pixels) : null;
    int? scaled(int side) =>
        scale == null ? null : math.max(1, (side * scale).floor());
    final codec = await descriptor.instantiateCodec(
      targetWidth: scaled(descriptor.width),
      targetHeight: scaled(descriptor.height),
    );
    final ui.FrameInfo frame;
    try {
      frame = await codec.getNextFrame();
    } finally {
      codec.dispose();
    }
    try {
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      return UvPixels(
        rgba: Uint8List.sublistView(data!),
        width: frame.image.width,
        height: frame.image.height,
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    descriptor.dispose();
  }
}
