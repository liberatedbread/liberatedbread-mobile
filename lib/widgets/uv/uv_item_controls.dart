// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/value_format.dart';
import '../../services/uv/uv_art_engine.dart';
import '../../services/uv/uv_layout.dart';
import '../../services/uv/uv_previews.dart';
import '../device_list_tile.dart' show SectionHeader;
import 'mm_field.dart';

/// Where the selected artwork lies and how large it is.
class UvPlacementControls extends StatelessWidget {
  final UvLayoutModel layout;
  final UvLayoutItem item;

  const UvPlacementControls({
    super.key,
    required this.layout,
    required this.item,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final dpi = item.imageDpi.round();
    final id = item.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(label: item.name),
        const SizedBox(height: 8),
        for (final (left, right) in [
          (
            MmField(
              label: 'Width',
              value: item.acrossMm,
              min: 1,
              max: UvLayoutModel.maxSideMm,
              onChanged: (mm) => layout.resize(id, acrossMm: mm),
            ),
            MmField(
              label: 'Height',
              value: item.downMm,
              min: 1,
              max: UvLayoutModel.maxSideMm,
              onChanged: (mm) => layout.resize(id, downMm: mm),
            ),
          ),
          (
            MmField(
              label: 'From left',
              value: item.xMm,
              min: -item.acrossMm,
              max: layout.bed.widthMm,
              onChanged: (mm) => layout.moveTo(id, xMm: mm),
            ),
            MmField(
              label: 'From top',
              value: item.yMm,
              min: -item.downMm,
              max: layout.bed.heightMm,
              onChanged: (mm) => layout.moveTo(id, yMm: mm),
            ),
          ),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: left),
                const SizedBox(width: 12),
                Expanded(child: right),
              ],
            ),
          ),
        Wrap(
          spacing: 4,
          children: [
            for (final (icon, tip, act) in [
              (Icons.rotate_90_degrees_cw_outlined, 'Turn', layout.turn),
              (Icons.flip, 'Mirror', layout.mirror),
              (Icons.filter_center_focus, 'Centre', layout.centre),
              (Icons.fit_screen_outlined, 'Fill the bed', layout.fit),
              (Icons.copy_outlined, 'Duplicate', layout.duplicate),
              (Icons.delete_outline, 'Remove', layout.remove),
            ])
              IconButton(
                icon: Icon(icon),
                tooltip: tip,
                onPressed: () => act(id),
              ),
          ],
        ),
        Text(
          item.isSoft
              ? 'The image has only $dpi dots per inch at this size, so it '
                    'will look soft.'
              : 'The image has $dpi dots per inch at this size.',
          style: text.bodySmall?.copyWith(
            color: item.isSoft ? scheme.error : scheme.onSurfaceVariant,
          ),
        ),
        if (item.overhangs(layout.bed))
          Text(
            'Part of it is off the bed and will not print.',
            style: text.bodySmall?.copyWith(color: scheme.error),
          ),
      ],
    );
  }
}

/// How the selected artwork stands up from the surface.
class UvReliefControls extends StatelessWidget {
  final UvLayoutModel layout;
  final UvLayoutItem item;

  /// The item as last drawn, for the ink its relief takes.
  final UvPicture? picture;

  /// Asks for a height map file and gives it to the item.
  final VoidCallback onImportHeightMap;

  const UvReliefControls({
    super.key,
    required this.layout,
    required this.item,
    required this.picture,
    required this.onImportHeightMap,
  });

  static const _sources = {
    UvReliefSource.flat: 'Flat',
    UvReliefSource.raised: 'Raised',
    UvReliefSource.brightness: 'From brightness',
    UvReliefSource.heightMap: 'Height map',
  };

  static const _explain = {
    UvReliefSource.flat: 'Ink only, with no height.',
    UvReliefSource.raised: 'The whole shape stands up to one height.',
    UvReliefSource.brightness: 'Light parts stand tall and dark parts low.',
    UvReliefSource.heightMap:
        'The height comes from the greyscale picture you imported: white is '
        'tallest, black is flat.',
  };

  void _set(UvRelief relief) => layout.setRelief(item.id, relief);

  void _pick(UvReliefSource source) {
    if (source == UvReliefSource.heightMap && !item.art.hasHeightMap()) {
      onImportHeightMap();
    } else {
      _set(item.relief.copyWith(source: source));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final relief = item.relief;
    final maxHeight = layout.printer.maxReliefMm;
    final hasTones =
        relief.source == UvReliefSource.brightness ||
        relief.source == UvReliefSource.heightMap;
    final ml = picture?.reliefMl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(label: 'Relief'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final MapEntry(key: source, value: label) in _sources.entries)
              ChoiceChip(
                label: Text(label),
                selected: relief.source == source,
                onSelected: (_) => _pick(source),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(_explain[relief.source]!, style: text.bodySmall),
        if (relief.source == UvReliefSource.heightMap)
          TextButton.icon(
            onPressed: onImportHeightMap,
            icon: const Icon(Icons.image_outlined),
            label: const Text('Use another height map'),
          ),
        if (relief.source != UvReliefSource.flat) ...[
          const SizedBox(height: 8),
          UvDial(
            label: 'Relief height',
            value: relief.heightMm,
            min: math.min(0.1, maxHeight),
            max: maxHeight,
            step: 0.1,
            say: _mm,
            onChanged: (mm) => _set(relief.copyWith(heightMm: mm)),
          ),
          if (hasTones) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dark parts tall'),
              value: relief.invert,
              onChanged: (on) => _set(relief.copyWith(invert: on)),
            ),
            _tones(context),
            UvDial(
              label: 'Midtones',
              // Doublings, so that half and twice are equally far.
              value: math.log(relief.gamma) / math.ln2,
              min: -2,
              max: 2,
              step: 0.1,
              say: (by) => by.abs() < 0.05
                  ? 'As they are'
                  : by > 0
                  ? 'Taller'
                  : 'Lower',
              onChanged: (by) =>
                  _set(relief.copyWith(gamma: math.pow(2, by).toDouble())),
            ),
          ],
          UvDial(
            label: 'Smoothing',
            value: relief.smoothMm,
            max: 3,
            step: 0.1,
            say: _mm,
            onChanged: (mm) => _set(relief.copyWith(smoothMm: mm)),
          ),
          UvDial(
            label: 'Edge slope',
            value: relief.taperMm,
            max: 10,
            step: 0.5,
            say: _mm,
            onChanged: (mm) => _set(relief.copyWith(taperMm: mm)),
          ),
          if (ml != null)
            Text(
              'The relief takes about ${ml < 0.1 ? 'a drop' : '${ml.toStringAsFixed(1)} ml'} '
              'of ink if it is printed solid.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ],
    );
  }

  Widget _tones(BuildContext context) {
    final relief = item.relief;
    String percent(double at) => '${(at * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DialLabel(
          'Tones used',
          '${percent(relief.floor)} to ${percent(relief.ceiling)}',
        ),
        RangeSlider(
          values: RangeValues(relief.floor, relief.ceiling),
          divisions: 100,
          semanticFormatterCallback: percent,
          onChanged: (range) =>
              _set(relief.copyWith(floor: range.start, ceiling: range.end)),
        ),
      ],
    );
  }
}

String _mm(double mm) => '${formatMm(mm)} mm';

/// A labelled slider that says its value in words.
class UvDial extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final double step;
  final String Function(double value) say;
  final ValueChanged<double> onChanged;

  const UvDial({
    super.key,
    required this.label,
    required this.value,
    required this.max,
    required this.step,
    required this.say,
    required this.onChanged,
    this.min = 0,
  });

  @override
  Widget build(BuildContext context) {
    final steps = ((max - min) / step).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DialLabel(label, say(value)),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: steps > 0 ? steps : null,
          semanticFormatterCallback: (v) => '$label: ${say(v)}',
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _DialLabel extends StatelessWidget {
  final String label;
  final String value;

  const _DialLabel(this.label, this.value);

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      Text(value, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
