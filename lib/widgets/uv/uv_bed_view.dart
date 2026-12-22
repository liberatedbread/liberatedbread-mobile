// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../models/uv_printer.dart';
import '../../services/uv/uv_art_engine.dart' show UvView;
import '../../services/uv/uv_layout.dart';
import '../../services/uv/uv_previews.dart';

/// The bed from above, as large as fits, with the artwork where it will
/// print. Drag an artwork to move it and its corner to size it. What hangs
/// off the bed is cut off, here as in the print.
///
/// In the height view this is the height map as it is exported: black where
/// there is no height, and where artworks overlap, the taller of them.
class UvBedView extends StatelessWidget {
  final UvLayoutModel layout;
  final UvPreviews previews;

  const UvBedView({super.key, required this.layout, required this.previews});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([layout, previews]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final bed = layout.bed;
          final scale = math.min(
            constraints.maxWidth / bed.widthMm,
            constraints.maxHeight / bed.heightMm,
          );
          final selected = layout.selected;
          return Center(
            child: SizedBox(
              width: bed.widthMm * scale,
              height: bed.heightMm * scale,
              child: ClipRect(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: _surface(context, bed)),
                    for (final item in layout.items)
                      _artwork(context, item, scale),
                    if (selected != null) _handle(context, selected, scale),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  bool get _heights => previews.view == UvView.height;

  Widget _surface(BuildContext context, UvBed bed) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () => layout.select(null),
      child: CustomPaint(
        painter: _BedPainter(
          bed: bed,
          fill: _heights
              ? const Color(0xFF000000)
              : scheme.surfaceContainerHighest,
          line: _heights ? null : scheme.outlineVariant,
          edge: scheme.outline,
        ),
      ),
    );
  }

  Widget _artwork(BuildContext context, UvLayoutItem item, double scale) {
    final scheme = Theme.of(context).colorScheme;
    final picture = previews[item.id];
    final selected = item.id == layout.selected?.id;
    return Positioned(
      key: ValueKey('uv-item-${item.id}'),
      left: item.xMm * scale,
      top: item.yMm * scale,
      width: item.acrossMm * scale,
      height: item.downMm * scale,
      child: Semantics(
        label: item.name,
        image: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => layout.select(item.id),
          onPanStart: (_) => layout.select(item.id),
          onPanUpdate: (drag) => layout.moveBy(
            item.id,
            drag.delta.dx / scale,
            drag.delta.dy / scale,
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: selected
                  ? Border.all(color: scheme.primary, width: 2)
                  : null,
            ),
            child: picture != null
                ? CustomPaint(
                    size: Size.infinite,
                    painter: _ArtworkPainter(
                      picture.image,
                      _heights ? BlendMode.lighten : BlendMode.srcOver,
                    ),
                  )
                : ColoredBox(
                    color: scheme.surfaceDim,
                    child: previews.failed(item.id)
                        ? Icon(Icons.broken_image_outlined, color: scheme.error)
                        : null,
                  ),
          ),
        ),
      ),
    );
  }

  /// The corner to size the artwork by, big enough for a fingertip.
  Widget _handle(BuildContext context, UvLayoutItem item, double scale) {
    const size = 40.0;
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      left: (item.xMm + item.acrossMm) * scale - size / 2,
      top: (item.yMm + item.downMm) * scale - size / 2,
      width: size,
      height: size,
      // The size fields do this for anyone who cannot drag.
      child: ExcludeSemantics(
        child: GestureDetector(
          key: const ValueKey('uv-resize'),
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (drag) {
            final now = layout.selected;
            if (now == null) return;
            // How far the finger went along the artwork's diagonal.
            final (w, h) = (now.acrossMm, now.downMm);
            final along = (drag.delta.dx * w + drag.delta.dy * h) / scale;
            final grown = w * (1 + along / (w * w + h * h));
            // Dragged past the other corner; the layout keeps the least.
            layout.resize(now.id, acrossMm: math.max(grown, 0.01));
          },
          child: Center(
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.onPrimary, width: 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One artwork, laid over what is already painted by [blend].
class _ArtworkPainter extends CustomPainter {
  final ui.Image image;
  final BlendMode blend;

  const _ArtworkPainter(this.image, this.blend);

  @override
  void paint(Canvas canvas, Size size) => paintImage(
    canvas: canvas,
    rect: Offset.zero & size,
    image: image,
    fit: BoxFit.fill,
    filterQuality: FilterQuality.medium,
    blendMode: blend,
  );

  @override
  bool shouldRepaint(_ArtworkPainter old) =>
      !identical(old.image, image) || old.blend != blend;
}

/// The empty bed, ruled every 10 mm and more heavily every 50, or not at all
/// without a [line] colour.
class _BedPainter extends CustomPainter {
  final UvBed bed;
  final Color fill;
  final Color? line;
  final Color edge;

  const _BedPainter({
    required this.bed,
    required this.fill,
    required this.line,
    required this.edge,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = fill);
    if (line case final line?) _rule(canvas, size, line);
    canvas.drawRect(
      (Offset.zero & size).deflate(0.5),
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke,
    );
  }

  void _rule(Canvas canvas, Size size, Color line) {
    final scale = size.width / bed.widthMm;
    // Lines closer than a few pixels are only grey.
    final step = 10 * scale >= 5 ? 10 : 50;
    for (final (length, across) in [
      (bed.widthMm, false),
      (bed.heightMm, true),
    ]) {
      for (var mm = step; mm < length; mm += step) {
        final at = mm * scale;
        canvas.drawLine(
          across ? Offset(0, at) : Offset(at, 0),
          across ? Offset(size.width, at) : Offset(at, size.height),
          Paint()
            ..color = line
            ..strokeWidth = mm % 50 == 0 ? 1 : 0.4,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BedPainter old) =>
      old.bed != bed ||
      old.fill != fill ||
      old.line != line ||
      old.edge != edge;
}
