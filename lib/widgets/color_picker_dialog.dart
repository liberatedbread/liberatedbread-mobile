// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../core/color_names.dart';

/// `#RRGGBB`, or the same without the hash. Null for anything else.
Color? parseHexColor(String text) {
  final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text.trim());
  return match == null
      ? null
      : Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
}

String hexColor(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Ask for any colour, starting from [initial]. Null when the user backs out.
Future<Color?> pickColor(BuildContext context, {required Color initial}) =>
    showDialog<Color>(
      context: context,
      builder: (_) => ColorPickerDialog(initial: initial),
    );

class ColorPickerDialog extends StatefulWidget {
  final Color initial;

  const ColorPickerDialog({super.key, required this.initial});

  @override
  State<ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<ColorPickerDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late final _hex = TextEditingController(text: hexColor(widget.initial));
  bool _badHex = false;

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set(HSVColor hsv) => setState(() {
    _hsv = hsv;
    _badHex = false;
    _hex.text = hexColor(hsv.toColor());
  });

  Widget _slider(
    String label,
    double value,
    double max,
    List<Color> track,
    String Function(double) say,
    ValueChanged<double> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      Stack(
        alignment: Alignment.center,
        children: [
          Container(
            height: 12,
            margin: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              gradient: LinearGradient(colors: track),
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: Colors.transparent,
              inactiveTrackColor: Colors.transparent,
            ),
            child: Slider(
              key: ValueKey('color-picker-${label.toLowerCase()}'),
              value: value,
              max: max,
              semanticFormatterCallback: (v) => '$label ${say(v)}',
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    String percent(double v) => '${(v * 100).round()}%';
    return AlertDialog(
      title: const Text('Pick a colour'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: colorSwatchName(color),
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _slider(
              'Hue',
              _hsv.hue,
              360,
              [
                for (var h = 0; h <= 360; h += 60)
                  HSVColor.fromAHSV(1, h % 360, 1, 1).toColor(),
              ],
              (v) => '${v.round()} degrees',
              (v) => _set(_hsv.withHue(v)),
            ),
            _slider(
              'Saturation',
              _hsv.saturation,
              1,
              [Colors.white, HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor()],
              percent,
              (v) => _set(_hsv.withSaturation(v)),
            ),
            _slider(
              'Brightness',
              _hsv.value,
              1,
              [Colors.black, _hsv.withValue(1).toColor()],
              percent,
              (v) => _set(_hsv.withValue(v)),
            ),
            TextField(
              key: const ValueKey('color-picker-hex'),
              controller: _hex,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Colour code',
                errorText: _badHex ? 'Six digits, like #FF8800' : null,
              ),
              onChanged: (text) {
                final typed = parseHexColor(text);
                setState(() {
                  _badHex = typed == null;
                  if (typed != null) _hsv = HSVColor.fromColor(typed);
                });
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _badHex ? null : () => Navigator.of(context).pop(color),
          child: const Text('Use'),
        ),
      ],
    );
  }
}
