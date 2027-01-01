// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import 'light_swatches.dart';
import 'small_spinner.dart';

/// One light behind a hub: its owner-given name, an on/off switch, and a
/// brightness slider in the device's own range.
///
/// Pure view — the screen owns state, sending and read-back. Two rules from
/// the spec's data shape live here as behaviour:
///
///  * an unknown reading renders as "State unknown" beside an On and an Off
///    button, never a switch: a switch has to show a position, and the only
///    one it could show is Off — a fabricated state for a light that may be
///    on;
///  * the slider commits on `onChangeEnd`, not per pixel of drag, with the
///    dragged value held locally until the next reading arrives — one write
///    per gesture is what keeps a bridge that throttles chatty clients
///    happy, without any debounce machinery. The hold ends when the reading
///    changes OR when [busy] falls, so a failed write cannot leave a
///    fabricated level on screen forever.
class HubChildLightCard extends StatefulWidget {
  final String label;
  final bool? isOn;
  final double? brightness;
  final double brightnessMin;
  final double brightnessMax;

  /// Disables every control — a send for this child is in flight.
  final bool busy;

  /// Null when the matching role resolved no command (the control hides).
  final ValueChanged<bool>? onToggle;
  final ValueChanged<double>? onBrightness;

  /// Changes what the owner entered for it. Null for a light the hub lists.
  final VoidCallback? onEdit;

  const HubChildLightCard({
    super.key,
    required this.label,
    required this.isOn,
    required this.brightness,
    this.brightnessMin = 1,
    this.brightnessMax = 254,
    this.busy = false,
    this.onToggle,
    this.onBrightness,
    this.onEdit,
  });

  @override
  State<HubChildLightCard> createState() => _HubChildLightCardState();
}

class _HubChildLightCardState extends State<HubChildLightCard> {
  /// The value mid-drag, shown instead of the reading until the drag commits
  /// and the next refresh replaces it.
  double? _dragging;

  @override
  void didUpdateWidget(covariant HubChildLightCard old) {
    super.didUpdateWidget(old);
    // A new reading arrived: the device has answered, so it owns the slider
    // again.
    if (old.brightness != widget.brightness) _dragging = null;
    // The send finished and the reading did NOT move. That is the write
    // having failed, or the bridge answering with the level it already had;
    // either way the device has now had its say, and the dragged value must
    // stop standing in for a reading it never became. Without this the
    // slider kept showing a brightness the light is not at, for as long as
    // the screen stayed open — the one case the `brightness` check above
    // cannot see, because nothing changed.
    if (old.busy && !widget.busy) _dragging = null;
  }

  /// A spec may state only one bound, which can lie past the assumed other
  /// one: put in order, or `clamp` throws.
  ({double min, double max}) get _brightnessRange {
    var min = widget.brightnessMin;
    var max = widget.brightnessMax;
    if (min > max) (min, max) = (max, min);
    return (min: min, max: max);
  }

  double get _sliderValue {
    final range = _brightnessRange;
    return (_dragging ?? widget.brightness ?? range.min).clamp(
      range.min,
      range.max,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final isOn = widget.isOn;
    final onToggle = widget.onToggle;
    final brightness = _brightnessRange;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  (isOn ?? false) ? Icons.lightbulb : Icons.lightbulb_outline,
                  color: (isOn ?? false)
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // A heading, so a screen reader can jump light to
                      // light down a bridge's long list.
                      Semantics(
                        container: true,
                        header: true,
                        child: Text(
                          widget.label,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (isOn == null)
                        Text('State unknown', style: text.bodySmall),
                    ],
                  ),
                ),
                if (widget.busy)
                  const SmallSpinner(size: 24)
                else if (isOn == null) ...[
                  // On first, as everywhere else in the app.
                  FilledButton.tonal(
                    onPressed: onToggle == null ? null : () => onToggle(true),
                    child: Text(
                      'On',
                      semanticsLabel: 'Turn on ${widget.label}',
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: onToggle == null ? null : () => onToggle(false),
                    child: Text(
                      'Off',
                      semanticsLabel: 'Turn off ${widget.label}',
                    ),
                  ),
                ] else
                  // Named, or a screen reader says only "switch, on" — of
                  // which light, in a list of twenty, it does not say.
                  Semantics(
                    container: true,
                    label: widget.label,
                    child: Switch(value: isOn, onChanged: onToggle),
                  ),
              ],
            ),
            if (widget.onBrightness != null) ...[
              const SizedBox(height: 4),
              LightSliderRow(
                icon: Icons.brightness_6,
                valueLabel: '${_sliderValue.round()}',
                slider: Slider(
                  semanticFormatterCallback: (v) =>
                      '${widget.label} brightness ${v.round()}',
                  min: brightness.min,
                  max: brightness.max,
                  value: _sliderValue,
                  label: '${_sliderValue.round()}',
                  onChanged: widget.busy
                      ? null
                      : (value) => setState(() => _dragging = value),
                  onChangeEnd: widget.busy
                      ? null
                      : (value) =>
                            widget.onBrightness?.call(value.roundToDouble()),
                ),
              ),
            ],
            if (widget.onEdit case final onEdit?)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: onEdit,
                  child: Text('Edit', semanticsLabel: 'Edit ${widget.label}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
