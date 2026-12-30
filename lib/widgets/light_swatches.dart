// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../core/color_names.dart';
import 'color_picker_dialog.dart';

/// Preset swatches both light cards offer — the BLE [LightControlCard] and
/// the Wi-Fi NetworkLightCard — from one list, so a colour means the same on
/// either screen. Plain RGB values sent verbatim; the device's own
/// gamma/order handling is the spec template's business.
///
/// One copy, not two: the pair had already needed the same semantics fix
/// applied to each separately.
const lightSwatches = <Color>[
  Color(0xFFFFFFFF), // white
  Color(0xFFFFE4B5), // warm white
  Color(0xFFFF0000),
  Color(0xFFFF6600),
  Color(0xFFFFAA00),
  Color(0xFFFFFF00),
  Color(0xFFAAFF00),
  Color(0xFF00FF00),
  Color(0xFF00FFAA),
  Color(0xFF00FFFF),
  Color(0xFF00AAFF),
  Color(0xFF0000FF),
  Color(0xFF6600FF),
  Color(0xFFAA00FF),
  Color(0xFFFF00FF),
  Color(0xFFFF0066),
];

/// The preset in [swatches] that [color] should be shown as, or null when
/// none is close enough to honestly call it that.
///
/// Devices rarely report a preset's exact RGB: a strip at half brightness
/// says (128, 0, 0) for red, and exact equality left the row with no
/// selection for a light that was plainly red. So the comparison is by
/// colour, not by level — [color] is scaled until its strongest channel is
/// full before it is measured against the presets. Black has no colour to
/// match and returns null.
Color? nearestLightSwatch(Color color, {List<Color> swatches = lightSwatches}) {
  final peak = [color.r, color.g, color.b].reduce((a, b) => a > b ? a : b);
  if (peak <= 0) return null;
  final (r, g, b) = (color.r / peak, color.g / peak, color.b / peak);
  Color? best;
  var bestDistance = double.infinity;
  for (final swatch in swatches) {
    final (dr, dg, db) = (swatch.r - r, swatch.g - g, swatch.b - b);
    final distance = dr * dr + dg * dg + db * db;
    if (distance < bestDistance) {
      bestDistance = distance;
      best = swatch;
    }
  }
  // Further than this from every preset — a pastel, a pink the row has no
  // swatch for — and none of them is the current colour. Well under the
  // gap between the closest neighbours (orange and amber, 0.27 apart).
  const maxDistance = 0.2;
  return bestDistance <= maxDistance * maxDistance ? best : null;
}

/// How many swatches to put on each row of a [LightSwatchGrid] that is
/// [width] wide and holds [count] of them.
///
/// The most that fit — unless that leaves a short last row, in which case
/// the largest smaller number that divides [count] evenly: sixteen swatches
/// on a phone wrapped five, five, five and one, the last alone on its own
/// row. A count with no usable divisor (a prime) keeps the plain fit, since
/// a ragged last row beats a column of one.
int lightSwatchColumns(double width, int count, {double cell = 48}) {
  if (count <= 0) return 1;
  final fit = (width / cell).floor().clamp(1, count);
  for (var columns = fit; columns * 2 > fit && columns > 1; columns--) {
    if (count % columns == 0) return columns;
  }
  return fit;
}

/// The preset swatches as an even grid: full rows that span the card, with
/// the current colour marked.
///
/// A plain `Wrap` packed them from the left, which on a phone left a wide
/// gutter down the right-hand side and one swatch stranded on a fourth row.
class LightSwatchGrid extends StatelessWidget {
  /// The swatch to mark as current, or null when the colour is not known.
  final Color? selected;
  final bool enabled;
  final ValueChanged<Color> onPick;
  final List<Color> swatches;

  const LightSwatchGrid({
    super.key,
    required this.selected,
    required this.enabled,
    required this.onPick,
    this.swatches = lightSwatches,
  });

  /// Widest a cell grows before the grid stops stretching: past this the
  /// swatches of a single tablet-width row would drift apart into dots.
  static const double _maxCell = 96;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 48.0 * swatches.length;
        final columns = lightSwatchColumns(width, swatches.length);
        final cell = (width / columns).clamp(48.0, _maxCell);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var start = 0; start < swatches.length; start += columns)
              Padding(
                padding: EdgeInsets.only(top: start == 0 ? 0 : 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final swatch in swatches.skip(start).take(columns))
                      SizedBox(
                        width: cell,
                        child: Center(
                          child: SwatchButton(
                            color: swatch,
                            selected: swatch == selected,
                            enabled: enabled,
                            onTap: () => onPick(swatch),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// One tappable colour swatch, named for a screen reader by
/// [colorSwatchName].
class SwatchButton extends StatelessWidget {
  final Color color;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const SwatchButton({
    super.key,
    required this.color,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Dark checkmark on light swatches, light on dark ones.
    final luminance = color.computeLuminance();
    // Merged into ONE node: the InkWell inside publishes its own unlabelled
    // tappable node, so the swatch was announced twice — once by colour
    // name, once as a nameless button. Merging keeps the InkWell's tap
    // action on the node the label rides.
    //
    // A radio group, as Flutter's own Radio describes itself: each swatch a
    // checkable choice of one ("Red, not checked, radio button" on Android),
    // so which colour is on is part of every swatch's announcement.
    return MergeSemantics(
      child: Semantics(
        label: colorSwatchName(color),
        inMutuallyExclusiveGroup: true,
        checked: selected,
        enabled: enabled,
        child: _swatch(scheme, luminance),
      ),
    );
  }

  Widget _swatch(ColorScheme scheme, double luminance) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 3 : 1,
              ),
            ),
            child: selected
                ? Icon(
                    Icons.check,
                    size: 18,
                    color: luminance > 0.5 ? Colors.black87 : Colors.white,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// Any colour: the preset swatches with [current]'s marked, and the way to
/// one they do not have.
class LightColorPicker extends StatelessWidget {
  /// Null when the colour is not known.
  final Color? current;
  final bool enabled;
  final ValueChanged<Color> onPick;

  /// A light with a palette of its own takes nothing else.
  final List<Color> swatches;

  const LightColorPicker({
    super.key,
    required this.current,
    required this.enabled,
    required this.onPick,
    this.swatches = lightSwatches,
  });

  Future<void> _pickAny(BuildContext context) async {
    final picked = await pickColor(
      context,
      initial: current ?? const Color(0xFFFF0000),
    );
    // The card may have gone while the dialog was up.
    if (picked != null && context.mounted) onPick(picked);
  }

  @override
  Widget build(BuildContext context) {
    final color = current;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LightSwatchGrid(
          selected: color == null
              ? null
              : nearestLightSwatch(color, swatches: swatches),
          enabled: enabled,
          onPick: onPick,
          swatches: swatches,
        ),
        if (identical(swatches, lightSwatches))
          TextButton.icon(
            key: const ValueKey('light-custom-color'),
            icon: const Icon(Icons.colorize_outlined, size: 18),
            label: const Text('Any colour'),
            onPressed: enabled ? () => _pickAny(context) : null,
          ),
      ],
    );
  }
}

/// The frame of a light card's slider row: what the slider sets on the left,
/// its current value on the right.
///
/// Only the frame is shared. Each card builds its own [slider], because what
/// a drag commits — and what a screen reader is told — differs per card.
class LightSliderRow extends StatelessWidget {
  final IconData icon;
  final String valueLabel;
  final Widget slider;

  const LightSliderRow({
    super.key,
    required this.icon,
    required this.valueLabel,
    required this.slider,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: scheme.onSurfaceVariant),
        Expanded(child: slider),
        Text(
          valueLabel,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
