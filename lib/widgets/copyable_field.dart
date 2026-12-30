// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/mono_text.dart';

/// One labelled, copyable value.
class CopyableField extends StatelessWidget {
  final String label;
  final String value;

  const CopyableField({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelSmall),
                // Selectable and monospaced: these get read aloud, retyped and
                // pasted into other tools, and a password with a leading colon
                // is easy to mis-transcribe.
                SelectableText(
                  value,
                  style: theme.textTheme.bodyMedium?.monospaced,
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.copy, size: 18),
            tooltip: 'Copy $label',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: value));
              if (!context.mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('$label copied')));
            },
          ),
        ],
      ),
    );
  }
}

/// A shell command in a monospaced box with a copy button beside it.
///
/// The copy is silent on purpose: every caller is a bottom sheet, and a
/// snack bar raised from one is drawn by the page underneath, behind the
/// sheet.
class CopyableCommand extends StatelessWidget {
  final String command;

  const CopyableCommand({super.key, required this.command});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        Expanded(
          child: SelectableText(
            command,
            style: Theme.of(context).textTheme.bodySmall?.monospaced,
          ),
        ),
        IconButton(
          tooltip: 'Copy command',
          icon: const Icon(Icons.copy),
          onPressed: () =>
              unawaited(Clipboard.setData(ClipboardData(text: command))),
        ),
      ],
    ),
  );
}
