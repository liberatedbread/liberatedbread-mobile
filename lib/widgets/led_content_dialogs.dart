// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What the LED editor asks before it makes text, a picture or a live face.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/color_names.dart';
import '../core/led_pixels.dart';
import 'color_picker_dialog.dart';

class LedTextOptions {
  const LedTextOptions(this.text, this.color, this.background, this.scroll);

  final String text;
  final Color color;
  final Color background;
  final bool scroll;
}

class LedTextDialog extends StatefulWidget {
  final bool canScroll;
  final Color color;

  /// Whether the panel is lit or not, and nothing between.
  final bool oneColour;

  const LedTextDialog({
    super.key,
    required this.canScroll,
    required this.color,
    this.oneColour = false,
  });

  @override
  State<LedTextDialog> createState() => _LedTextDialogState();
}

class _LedTextDialogState extends State<LedTextDialog> {
  final _text = TextEditingController();
  late Color _color = widget.color;
  Color _background = Colors.black;
  late bool _scroll = widget.canScroll;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Widget _colorRow(String label, Color color, ValueChanged<Color> onPicked) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        subtitle: Text(colorSwatchName(color)),
        trailing: CircleAvatar(radius: 14, backgroundColor: color),
        onTap: () async {
          final picked = await pickColor(context, initial: color);
          if (picked != null && mounted) setState(() => onPicked(picked));
        },
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Text'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('led-text-field'),
            controller: _text,
            autofocus: true,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Message',
              helperText: 'Emoji work too',
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (!widget.oneColour) ...[
            _colorRow('Letters', _color, (c) => _color = c),
            _colorRow('Background', _background, (c) => _background = c),
          ],
          if (widget.canScroll)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Scroll'),
              value: _scroll,
              onChanged: (on) => setState(() => _scroll = on),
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
        onPressed: _text.text.trim().isEmpty
            ? null
            : () => Navigator.of(context).pop(
                LedTextOptions(_text.text.trim(), _color, _background, _scroll),
              ),
        child: const Text('Add'),
      ),
    ],
  );
}

enum LedPictureSource {
  gallery('Photos', Icons.photo_library_outlined),
  file('A file', Icons.folder_open_outlined),
  camera('Camera', Icons.photo_camera_outlined);

  const LedPictureSource(this.label, this.icon);
  final String label;
  final IconData icon;
}

class LedPictureOptions {
  const LedPictureOptions(this.source, this.fit);

  final LedPictureSource source;
  final PictureFit fit;
}

class LedPictureDialog extends StatefulWidget {
  final bool canUseCamera;

  const LedPictureDialog({super.key, required this.canUseCamera});

  @override
  State<LedPictureDialog> createState() => _LedPictureDialogState();
}

class _LedPictureDialogState extends State<LedPictureDialog> {
  PictureFit _fit = PictureFit.fill;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add a picture'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<PictureFit>(
            segments: const [
              ButtonSegment(
                value: PictureFit.fill,
                label: Text('Fill the panel'),
              ),
              ButtonSegment(
                value: PictureFit.whole,
                label: Text('Show it all'),
              ),
            ],
            selected: {_fit},
            onSelectionChanged: (s) => setState(() => _fit = s.first),
          ),
          const SizedBox(height: 8),
          for (final source in LedPictureSource.values)
            if (source != LedPictureSource.camera || widget.canUseCamera)
              ListTile(
                key: ValueKey('led-picture-${source.name}'),
                leading: Icon(source.icon),
                title: Text(source.label),
                onTap: () =>
                    Navigator.of(context).pop(LedPictureOptions(source, _fit)),
              ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
    ],
  );
}

class LedTimerDialog extends StatelessWidget {
  const LedTimerDialog({super.key});

  @override
  Widget build(BuildContext context) => SimpleDialog(
    title: const Text('Count down from'),
    children: [
      for (final minutes in const [1, 3, 5, 10, 15, 30, 60])
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop(minutes),
          child: Text(minutes == 1 ? '1 minute' : '$minutes minutes'),
        ),
    ],
  );
}

enum LiveFaceKind {
  clock('Clock'),
  timer('Countdown'),
  stopwatch('Stopwatch'),
  score('Scoreboard');

  const LiveFaceKind(this.label);
  final String label;
}

/// Something the phone keeps up to date on the panel.
class LiveFace {
  LiveFace(
    this.kind, {
    required this.start,
    this.length = Duration.zero,
    required this.fine,
  });

  final LiveFaceKind kind;
  final DateTime start;
  final Duration length;

  /// Whether to show every second.
  final bool fine;

  final score = [0, 0];

  /// What the panel shows now.
  String? shown;

  String text(DateTime now, {required bool use24Hour}) {
    String two(int n) => n.toString().padLeft(2, '0');
    String minutes(int seconds) => '${seconds ~/ 60}:${two(seconds % 60)}';
    final elapsed = math.max(0, now.difference(start).inSeconds);
    switch (kind) {
      case LiveFaceKind.clock:
        final hour = use24Hour ? now.hour : (now.hour + 11) % 12 + 1;
        return '$hour:${two(now.minute)}';
      case LiveFaceKind.stopwatch:
        return minutes(fine ? elapsed : elapsed ~/ 10 * 10);
      case LiveFaceKind.timer:
        final left = math.max(0, length.inSeconds - elapsed);
        return minutes(fine || left <= 10 ? left : (left / 10).ceil() * 10);
      case LiveFaceKind.score:
        return '${score[0]}-${score[1]}';
    }
  }
}

class LiveFaceControls extends StatelessWidget {
  final LiveFace face;
  final VoidCallback onChanged;
  final VoidCallback onStop;

  const LiveFaceControls({
    super.key,
    required this.face,
    required this.onChanged,
    required this.onStop,
  });

  Widget _side(int side) {
    void add(int by) {
      face.score[side] = (face.score[side] + by).clamp(0, 99);
      onChanged();
    }

    final name = side == 0 ? 'left' : 'right';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Take one off the $name score',
          icon: const Icon(Icons.remove),
          onPressed: () => add(-1),
        ),
        Text('${face.score[side]}'),
        IconButton(
          tooltip: 'Add one to the $name score',
          icon: const Icon(Icons.add),
          onPressed: () => add(1),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${face.kind.label} is on. It stays up to date while this screen is '
        'open.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (face.kind == LiveFaceKind.score) ...[_side(0), _side(1)],
          TextButton.icon(
            icon: const Icon(Icons.stop),
            label: const Text('Stop'),
            onPressed: onStop,
          ),
        ],
      ),
    ],
  );
}
