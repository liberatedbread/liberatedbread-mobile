// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// Ask for a name, starting from [initial]. Returns it trimmed, which may
/// leave it empty, or null when cancelled.
///
/// [clearLabel] adds a button that answers with an empty name.
Future<String?> promptForName(
  BuildContext context, {
  required String title,
  required String initial,
  int? maxLength,
  String? clearLabel,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NamePromptDialog(
    title: title,
    initial: initial,
    maxLength: maxLength,
    clearLabel: clearLabel,
  ),
);

/// The dialog owns its controller.
///
/// Disposing one at the call site the moment `showDialog` returns looks tidy
/// and is a use-after-dispose: the route's exit animation is still running,
/// and the TextField it left behind rebuilds against a controller that has
/// already gone.
class _NamePromptDialog extends StatefulWidget {
  final String title;
  final String initial;
  final int? maxLength;
  final String? clearLabel;

  const _NamePromptDialog({
    required this.title,
    required this.initial,
    required this.maxLength,
    required this.clearLabel,
  });

  @override
  State<_NamePromptDialog> createState() => _NamePromptDialogState();
}

class _NamePromptDialogState extends State<_NamePromptDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: widget.maxLength,
      decoration: const InputDecoration(border: OutlineInputBorder()),
      onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
    ),
    actions: [
      if (widget.clearLabel case final label?)
        TextButton(
          onPressed: () => Navigator.of(context).pop(''),
          child: Text(label),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
        child: const Text('Save'),
      ),
    ],
  );
}
