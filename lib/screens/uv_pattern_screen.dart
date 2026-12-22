// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/value_format.dart';
import '../models/uv_printer.dart';
import '../services/uv/uv_printer_controller.dart';
import '../widgets/device_list_tile.dart' show SectionHeader;
import '../widgets/uv/uv_commands.dart';
import '../widgets/uv/uv_status_card.dart';

/// Print a test pattern, act on what is seen in it, and print it again to
/// see that it helped: checking the nozzles, or lining the print up.
class UvPatternScreen extends ConsumerStatefulWidget {
  final UvPrinterController printer;

  /// One that has a [UvPrinterTask.pattern].
  final UvPrinterTask task;

  const UvPatternScreen({super.key, required this.printer, required this.task});

  @override
  ConsumerState<UvPatternScreen> createState() => _UvPatternScreenState();
}

class _UvPatternScreenState extends ConsumerState<UvPatternScreen> {
  UvPrinterController get _printer => widget.printer;
  UvPrinterTask get _task => widget.task;

  /// How many cleanings have been run from here.
  int _cleaned = 0;

  /// The numbers read off, once any has been changed.
  List<double>? _read;

  Future<void> _clean(UvPrinterTask task) async {
    if (await startUvTask(context, ref, _printer, task) && mounted) {
      setState(() => _cleaned++);
    }
  }

  Future<void> _save(List<double> values) async {
    final saved = await askUvPrinter(
      context,
      () => _printer.run(UvCalibrate(_task, values)),
    );
    if (!saved || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Saved. Print the pattern again to check.')),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_task.title)),
    body: SafeArea(
      child: StreamBuilder(
        stream: _printer.statusChanges,
        builder: (context, _) {
          final free = _printer.status.blocker == null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: [
              UvStatusCard(_printer),
              const SizedBox(height: 24),
              const SectionHeader(label: '1. Print the pattern'),
              const SizedBox(height: 4),
              if (_task.detail case final detail?) Text(detail),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(
                  onPressed: free
                      ? () => unawaited(
                          startUvTask(context, ref, _printer, _task),
                        )
                      : null,
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Print the pattern'),
                ),
              ),
              const SizedBox(height: 24),
              ...switch (_task.pattern) {
                UvNozzleCheck() => _cleaning(free: free),
                final UvCalibration calibration => _numbers(
                  calibration,
                  free: free,
                ),
                null => const [],
              },
            ],
          );
        },
      ),
    ),
  );

  /// Each cleaning is worth this many goes before a stronger one.
  static const _goes = 2;

  List<Widget> _cleaning({required bool free}) {
    final cleanings = _printer.tasks
        .where((t) => t.group == UvTaskGroup.clean && !t.byHand)
        .toList();
    final next = cleanings.elementAtOrNull(_cleaned ~/ _goes);
    return [
      const SectionHeader(label: '2. Look for gaps in the lines'),
      const SizedBox(height: 4),
      const Text('With no gaps, the head is clean and you are done.'),
      const SizedBox(height: 8),
      if (next != null) ...[
        Text(
          _cleaned == 0
              ? 'With gaps, clean the head, then print the pattern again.'
              : 'Cleaned $_cleaned ${_cleaned == 1 ? 'time' : 'times'}. Print '
                    'the pattern again. If there are still gaps, clean once '
                    'more.',
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: free ? () => unawaited(_clean(next)) : null,
            icon: const Icon(Icons.cleaning_services_outlined),
            label: Text(next.title),
          ),
        ),
        if (uvTaskCost(next) case final cost?) Text(cost),
      ] else if (_cleaned > 0)
        const Text(
          'More cleaning now would waste ink and can wear the head. Leave the '
          'printer for a few hours and check again. If there are still gaps, '
          "ask the printer's maker.",
        ),
    ];
  }

  List<Widget> _numbers(UvCalibration calibration, {required bool free}) {
    final (:min, :max, :step) = (
      min: calibration.min,
      max: calibration.max,
      step: calibration.step,
    );
    final held = _printer.status.calibrated[_task.id];
    final values = [
      for (var i = 0; i < calibration.values.length; i++)
        _read?[i] ?? held?.elementAtOrNull(i) ?? 0.0.clamp(min, max),
    ];
    // Counted in whole steps, so that they do not drift.
    void nudge(int i, int by) => setState(
      () =>
          _read = [...values]
            ..[i] = (((values[i] / step).round() + by) * step).clamp(min, max),
    );
    return [
      const SectionHeader(label: '2. Enter the best match'),
      const SizedBox(height: 4),
      const Text(
        'Find the pair of lines that meet best, and enter the number beside '
        'it.',
      ),
      for (final (i, name) in calibration.values.indexed)
        Row(
          children: [
            Expanded(child: Text(name)),
            IconButton(
              icon: const Icon(Icons.remove),
              tooltip: '$name: less',
              onPressed: values[i] > min ? () => nudge(i, -1) : null,
            ),
            SizedBox(
              width: 56,
              child: Text(
                formatMm(values[i]),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: '$name: more',
              onPressed: values[i] < max ? () => nudge(i, 1) : null,
            ),
          ],
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton(
          onPressed: free ? () => unawaited(_save(values)) : null,
          child: const Text('Save'),
        ),
      ),
      if (calibration.allows case final option?)
        if (_printer.calibrationFor(option) != null) ...[
          const SizedBox(height: 8),
          Text('“${option.label}” can be used once this is saved.'),
        ],
    ];
  }
}
