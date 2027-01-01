// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Having a UV printer do things, from whichever screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error_text.dart';
import '../../core/value_format.dart';
import '../../models/uv_printer.dart';
import '../../providers/uv_printer_provider.dart';
import '../../services/uv/uv_printer_controller.dart';
import '../announce.dart';

/// Do [ask], and say so if the printer will not. Answers whether it did.
Future<bool> askUvPrinter(
  BuildContext context,
  Future<void> Function() ask,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ask();
    return true;
  } on Object catch (e) {
    final message = friendlyErrorText(
      e,
      context: 'UV printer',
      fallback: 'The printer did not do that.',
    );
    messenger.showSnackBar(SnackBar(content: Text(message)));
    if (context.mounted) announce(context, message, assertive: true);
    return false;
  }
}

/// Start [task] once its owner has agreed to what it needs agreeing to, and
/// note that it was done. Answers whether it was.
Future<bool> startUvTask(
  BuildContext context,
  WidgetRef ref,
  UvPrinterController printer,
  UvPrinterTask task,
) async {
  final log = ref.read(uvCareLogProvider.notifier);
  var channels = const <String>{};
  if (task.byHand || task.warning != null || task.channels.isNotEmpty) {
    final agreed = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _TaskDialog(task),
    );
    if (agreed == null || !context.mounted) return false;
    channels = agreed;
  }
  final done =
      task.byHand ||
      await askUvPrinter(
        context,
        () => printer.run(UvRunTask(task, channels: channels)),
      );
  if (done) await log.done(printer, task);
  return done;
}

/// What [task] takes in time and ink, in a sentence.
String? uvTaskCost(UvPrinterTask task) {
  final cost = [
    if (task.takes case final takes?) 'takes about ${sayDuration(takes)}',
    if (task.uses case final uses?) 'uses $uses',
  ].join(' and ');
  return cost.isEmpty ? null : '${capitalizeFirst(cost)}.';
}

/// Says what a task involves and asks which channels it is for, all of them
/// to begin with. Answers with those, or null for no.
class _TaskDialog extends StatefulWidget {
  final UvPrinterTask task;

  const _TaskDialog(this.task);

  @override
  State<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<_TaskDialog> {
  late final _picked = widget.task.channels.toSet();

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final about = [
      if (task.byHand) ?task.detail,
      ?uvTaskCost(task),
      ?task.warning,
    ];
    return AlertDialog(
      title: Text(task.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (about.isNotEmpty) Text(about.join('\n\n')),
          if (task.channels.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final channel in task.channels)
                  FilterChip(
                    label: Text(channel),
                    selected: _picked.contains(channel),
                    onSelected: (on) => setState(
                      () => on ? _picked.add(channel) : _picked.remove(channel),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: task.channels.isNotEmpty && _picked.isEmpty
              ? null
              : () => Navigator.pop(context, _picked),
          child: Text(task.byHand ? 'Mark as done' : 'Start'),
        ),
      ],
    );
  }
}
