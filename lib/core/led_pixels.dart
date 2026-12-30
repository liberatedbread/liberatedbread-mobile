// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Drawing operations on the LED editor's frames, which are row-major RGB888
// buffers of width * height * 3 bytes. Each returns a new buffer.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'error_text.dart';
import 'log.dart';

/// [color] as packed 0xRRGGBB.
int packRgb(Color color) => color.toARGB32() & 0xFFFFFF;

/// Fill the area of one colour that ([x], [y]) sits in with [rgb].
Uint8List floodFill(
  Uint8List frame,
  int width,
  int height,
  int x,
  int y,
  int rgb,
) {
  int at(int i) =>
      (frame[i * 3] << 16) | (frame[i * 3 + 1] << 8) | frame[i * 3 + 2];
  final start = y * width + x;
  final from = at(start);
  final out = Uint8List.fromList(frame);
  if (from == rgb) return out;
  final seen = Uint8List(width * height)..[start] = 1;
  final stack = <int>[start];
  void visit(int i) {
    if (seen[i] == 0 && at(i) == from) {
      seen[i] = 1;
      stack.add(i);
    }
  }

  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    out[i * 3] = rgb >> 16;
    out[i * 3 + 1] = (rgb >> 8) & 0xFF;
    out[i * 3 + 2] = rgb & 0xFF;
    final column = i % width;
    if (column > 0) visit(i - 1);
    if (column < width - 1) visit(i + 1);
    if (i >= width) visit(i - width);
    if (i < width * (height - 1)) visit(i + width);
  }
  return out;
}

/// Each pixel of the result taken from where [source] says it came from.
Uint8List _remap(
  Uint8List frame,
  int width,
  int height,
  (int, int) Function(int x, int y) source,
) {
  final out = Uint8List(frame.length);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final (sx, sy) = source(x, y);
      final to = (y * width + x) * 3;
      final from = (sy * width + sx) * 3;
      out.setRange(to, to + 3, frame, from);
    }
  }
  return out;
}

Uint8List flipHorizontal(Uint8List frame, int width, int height) =>
    _remap(frame, width, height, (x, y) => (width - 1 - x, y));

Uint8List flipVertical(Uint8List frame, int width, int height) =>
    _remap(frame, width, height, (x, y) => (x, height - 1 - y));

/// Move the picture by ([dx], [dy]), wrapping round the edges.
Uint8List shiftFrame(Uint8List frame, int width, int height, int dx, int dy) =>
    _remap(
      frame,
      width,
      height,
      (x, y) => ((x - dx) % width, (y - dy) % height),
    );

Uint8List invertFrame(Uint8List frame) =>
    Uint8List.fromList([for (final b in frame) 255 - b]);

/// [frame] in at most [max] colours chosen to suit it (median cut), for a
/// photo or smooth-edged text, where no few colours stand out.
Uint8List reduceColors(Uint8List frame, int max) {
  final counts = <int, int>{};
  for (var i = 0; i + 2 < frame.length; i += 3) {
    final c = (frame[i] << 16) | (frame[i + 1] << 8) | frame[i + 2];
    counts[c] = (counts[c] ?? 0) + 1;
  }
  if (counts.length <= max) return frame;
  int channel(int c, int shift) => (c >> shift) & 0xFF;
  // The channel a box of colours is widest in, and how wide.
  (int, int) widest(List<int> box) {
    var (shift, range) = (16, -1);
    for (final s in const [16, 8, 0]) {
      final values = box.map((c) => channel(c, s));
      final r = values.reduce(math.max) - values.reduce(math.min);
      if (r > range) (shift, range) = (s, r);
    }
    return (shift, range);
  }

  final boxes = [counts.keys.toList()];
  while (boxes.length < max) {
    var at = -1;
    var best = 0;
    for (final (i, box) in boxes.indexed) {
      final range = widest(box).$2;
      if (box.length > 1 && range > best) (at, best) = (i, range);
    }
    if (at < 0) break;
    final box = boxes.removeAt(at);
    final (shift, _) = widest(box);
    box.sort((a, b) => channel(a, shift).compareTo(channel(b, shift)));
    final half = box.fold(0, (n, c) => n + counts[c]!) / 2;
    var (cut, seen) = (0, 0);
    while (cut < box.length - 1 && (cut == 0 || seen < half)) {
      seen += counts[box[cut++]]!;
    }
    boxes
      ..add(box.sublist(0, cut))
      ..add(box.sublist(cut));
  }
  final to = <int, int>{};
  for (final box in boxes) {
    final total = box.fold(0, (n, c) => n + counts[c]!);
    int mean(int shift) =>
        box.fold(0, (n, c) => n + channel(c, shift) * counts[c]!) ~/ total;
    // The background stays off: a nearly black average glows on a panel.
    final color = box.contains(0)
        ? 0
        : (mean(16) << 16) | (mean(8) << 8) | mean(0);
    for (final c in box) {
      to[c] = color;
    }
  }
  final out = Uint8List(frame.length);
  for (var i = 0; i + 2 < frame.length; i += 3) {
    final c = to[(frame[i] << 16) | (frame[i + 1] << 8) | frame[i + 2]]!;
    out[i] = channel(c, 16);
    out[i + 1] = channel(c, 8);
    out[i + 2] = channel(c, 0);
  }
  return out;
}

/// How a picture that is not the panel's shape is made to fit it.
enum PictureFit { whole, fill }

/// The picked file is not a picture this device can read.
class LedPictureException implements UserFacingException {
  const LedPictureException();

  @override
  String get message =>
      'That file could not be read as a picture. PNG, JPEG, GIF and WebP work '
      'everywhere.';

  @override
  String toString() => message;
}

/// The pictures in an encoded image, drawn at the panel's size.
class ImportedPicture {
  const ImportedPicture(this.frames, this.delayMs, {required this.shortened});

  final List<Uint8List> frames;

  /// The average time a frame of the file is shown, or null for a still.
  final int? delayMs;

  /// Whether the file had more frames than were asked for.
  final bool shortened;
}

/// Decode [bytes] (a photo, a drawing or an animated GIF) into at most
/// [maxFrames] frames of [width] x [height].
///
/// An animation longer than [maxFrames] is sampled evenly rather than cut
/// off, so it still plays from beginning to end.
Future<ImportedPicture> importPicture(
  Uint8List bytes, {
  required int width,
  required int height,
  required PictureFit fit,
  required int maxFrames,
}) async {
  try {
    // Decoded no larger than it needs to be: a camera's photo is 48 MB of
    // pixels, and this panel is a few dozen dots across.
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (w, h) {
        final scale = math.min(
          1.0,
          8 * math.max(width, height) / math.min(w, h),
        );
        return ui.TargetImageSize(
          width: math.max(1, (w * scale).round()),
          height: math.max(1, (h * scale).round()),
        );
      },
    );
    try {
      final total = codec.frameCount;
      final wanted = math.max(1, math.min(total, maxFrames));
      final frames = <Uint8List>[];
      var elapsed = Duration.zero;
      for (var i = 0; i < total && frames.length < wanted; i++) {
        final frame = await codec.getNextFrame();
        elapsed += frame.duration;
        try {
          if (i == frames.length * total ~/ wanted) {
            frames.add(await _drawAt(frame.image, width, height, fit));
          }
        } finally {
          frame.image.dispose();
        }
      }
      return ImportedPicture(
        frames,
        frames.length > 1
            ? math.max(1, elapsed.inMilliseconds ~/ frames.length)
            : null,
        shortened: total > wanted,
      );
    } finally {
      codec.dispose();
    }
  } on Object catch (e) {
    Log.ui.warning('could not decode a picture for an LED panel', error: e);
    throw const LedPictureException();
  }
}

Future<Uint8List> _drawAt(
  ui.Image image,
  int width,
  int height,
  PictureFit fit,
) => _paintFrame(width, height, (canvas) {
  paintImage(
    canvas: canvas,
    rect: Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    image: image,
    fit: fit == PictureFit.fill ? BoxFit.cover : BoxFit.contain,
    filterQuality: FilterQuality.medium,
  );
});

/// What [draw] paints over black, as an RGB888 frame.
Future<Uint8List> _paintFrame(
  int width,
  int height,
  void Function(Canvas canvas) draw, {
  Color background = const Color(0xFF000000),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final bounds = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  canvas
    ..clipRect(bounds)
    ..drawRect(bounds, Paint()..color = background);
  draw(canvas);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw const LedPictureException();
      final rgba = Uint8List.sublistView(data);
      final rgb = Uint8List(width * height * 3);
      for (var i = 0; i < width * height; i++) {
        rgb.setRange(i * 3, i * 3 + 3, rgba, i * 4);
      }
      return rgb;
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

TextPainter _textPainter(
  String text, {
  required double size,
  required Color color,
  double? wrapAt,
}) => TextPainter(
  text: TextSpan(
    text: text,
    style: TextStyle(
      fontSize: size,
      height: 1.0,
      color: color,
      fontWeight: FontWeight.w700,
    ),
  ),
  textDirection: TextDirection.ltr,
  textAlign: TextAlign.center,
  maxLines: wrapAt == null ? 1 : null,
)..layout(maxWidth: wrapAt ?? double.infinity);

/// [text] on one line as long as it needs, for a panel that scrolls a wide
/// picture by itself. A whole number of bytes wide at one bit a pixel. Null
/// when that is more than [maxWidth].
Future<({int width, Uint8List rgb})?> textStrip(
  String text, {
  required int height,
  required Color color,
  required int maxWidth,
}) async {
  final painter = _textPainter(text, size: height.toDouble(), color: color);
  try {
    final width = (painter.width / 8).ceil() * 8;
    if (width > maxWidth) return null;
    return (
      width: width,
      rgb: await _paintFrame(
        width,
        height,
        (c) => painter.paint(c, Offset(0, (height - painter.height) / 2)),
      ),
    );
  } finally {
    painter.dispose();
  }
}

/// [text] as frames for the panel. When [scroll] is false it is one frame, the
/// type shrunk until the whole message fits. When true it is a loop that moves
/// right to left, leaving the panel before it comes round again, and stepping
/// further per frame if it would otherwise need more than [maxFrames].
Future<List<Uint8List>> textFrames(
  String text, {
  required int width,
  required int height,
  required Color color,
  Color background = const Color(0xFF000000),
  required bool scroll,
  required int maxFrames,
}) async {
  TextPainter layout(double size) => _textPainter(
    text,
    size: size,
    color: color,
    wrapAt: scroll ? null : width.toDouble(),
  );

  // A still is wrapped, and shrunk until every word fits whole.
  var size = height.toDouble();
  var painter = layout(size);
  bool overflows() {
    if (painter.height > height) return true;
    final longest = text
        .split(RegExp(r'\s+'))
        .map((word) {
          final p = TextPainter(
            text: TextSpan(text: word, style: painter.text!.style),
            textDirection: TextDirection.ltr,
          )..layout();
          final w = p.width;
          p.dispose();
          return w;
        })
        .fold(0.0, math.max);
    return longest > width;
  }

  while (!scroll && size > 5 && overflows()) {
    painter.dispose();
    size -= 1;
    painter = layout(size);
  }
  try {
    final top = (height - painter.height) / 2;
    if (!scroll) {
      return [
        await _paintFrame(
          width,
          height,
          (c) => painter.paint(c, Offset((width - painter.width) / 2, top)),
          background: background,
        ),
      ];
    }
    final travel = painter.width.ceil() + width;
    final count = math.max(1, math.min(travel, maxFrames));
    return [
      for (var i = 0; i < count; i++)
        await _paintFrame(
          width,
          height,
          (c) => painter.paint(c, Offset(width - i * travel / count, top)),
          background: background,
        ),
    ];
  } finally {
    painter.dispose();
  }
}
