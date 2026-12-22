// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/error_text.dart';
import '../models/uv_printer.dart';
import '../services/uv/uv_export_service.dart' show formatMm;
import '../services/uv/uv_printer_controller.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/uv/uv_printer_status_builder.dart';

/// A UV printer's controls: how it is, its inks, and what it can be told to
/// do.
///
/// One screen for every make. What is on it comes from the
/// [UvPrinterController]: a printer that reports no inks shows none, and one
/// that cannot be moved by hand has no arrows.
class UvPrinterScreen extends StatefulWidget {
  final UvPrinterController printer;

  const UvPrinterScreen({super.key, required this.printer});

  @override
  State<UvPrinterScreen> createState() => _UvPrinterScreenState();
}

class _UvPrinterScreenState extends State<UvPrinterScreen> {
  late double? _step = widget.printer.jog?.steps.first;

  /// A command is on its way, so another would race it.
  bool _sending = false;

  UvPrinterController get _printer => widget.printer;

  Future<void> _send(String what, Future<void> Function() command) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await command();
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorText(
              e,
              context: 'UV printer: $what',
              fallback: 'Could not $what.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _run(UvPrinterTask task) async {
    var inks = const <UvInk>{};
    if (task.inks.isNotEmpty) {
      final picked = await showDialog<Set<UvInk>>(
        context: context,
        builder: (_) => _InkPicker(task: task),
      );
      if (picked == null || !mounted) return;
      inks = picked;
    }
    final warning = task.warning;
    if (warning != null) {
      final agreed = await confirmAction(
        context,
        title: '${task.title}?',
        message: warning,
        confirmLabel: 'Start',
      );
      if (!agreed || !mounted) return;
    }
    await _send('start that', () => _printer.runTask(task, inks: inks));
  }

  Future<void> _stop(UvPrinterStatus status) async {
    if (status.phase == UvPhase.printing) {
      final agreed = await confirmAction(
        context,
        title: 'Stop printing?',
        message: 'The print cannot be picked up again from where it stopped.',
        confirmLabel: 'Stop printing',
      );
      if (!agreed || !mounted) return;
    }
    await _send('stop the printer', _printer.stop);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_printer.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () =>
                unawaited(_send('reach the printer', _printer.refresh)),
          ),
        ],
      ),
      body: SafeArea(
        child: UvPrinterStatusBuilder(
          printer: _printer,
          builder: (context, status) {
            final free = !_sending && status.takesWork;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
              children: [
                _status(context, status),
                for (final fault in status.faults) _fault(context, fault),
                if (status.inks.isNotEmpty) ...[
                  _heading(context, 'Ink'),
                  for (final ink in status.inks) _InkRow(ink),
                ],
                if (_printer.jog case final jog?) ...[
                  _heading(context, 'Move by hand'),
                  _jog(context, jog, free: free),
                ],
                for (final group in UvTaskGroup.values)
                  ..._tasks(context, group, free: free),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 4),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
  );

  Widget _status(BuildContext context, UvPrinterStatus status) {
    final text = Theme.of(context).textTheme;
    final progress = status.progress;
    final left = status.timeLeft;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(status.phase.label, style: text.titleLarge),
            if (status.activity case final activity?) Text(activity),
            if (status.phase.busy) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: progress),
              const SizedBox(height: 4),
              Row(
                children: [
                  if (progress != null) Text('${(progress * 100).round()}%'),
                  const Spacer(),
                  if (left != null) Text('${sayDuration(left)} left'),
                ],
              ),
            ],
            if (status.canStop) ...[
              const SizedBox(height: 8),
              // Not held back while a command is on its way: this is the
              // button someone reaches for when a command was a mistake.
              FilledButton.tonalIcon(
                onPressed: () => unawaited(_stop(status)),
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _fault(BuildContext context, UvFault fault) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: scheme.errorContainer,
      child: ListTile(
        textColor: scheme.onErrorContainer,
        iconColor: scheme.onErrorContainer,
        leading: const Icon(Icons.warning_amber_outlined),
        title: Text(fault.title),
        subtitle: fault.detail == null ? null : Text(fault.detail!),
      ),
    );
  }

  Widget _jog(BuildContext context, UvJogSupport jog, {required bool free}) {
    final step = _step ?? jog.steps.first;
    Widget button(IconData icon, String way, UvAxis axis, double by) =>
        IconButton.filledTonal(
          icon: Icon(icon),
          tooltip: 'Move $way',
          onPressed: free
              ? () => unawaited(
                  _send('move the printer', () => _printer.move(axis, by)),
                )
              : null,
        );
    final x = jog.axes.contains(UvAxis.x);
    final y = jog.axes.contains(UvAxis.y);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final distance in jog.steps)
              ChoiceChip(
                label: Text('${formatMm(distance)} ${jog.unit}'),
                selected: distance == step,
                onSelected: (_) => setState(() => _step = distance),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            if (x || y)
              Column(
                children: [
                  if (y) button(Icons.arrow_upward, 'away', UvAxis.y, -step),
                  Row(
                    children: [
                      if (x) button(Icons.arrow_back, 'left', UvAxis.x, -step),
                      const SizedBox(width: 48),
                      if (x)
                        button(Icons.arrow_forward, 'right', UvAxis.x, step),
                    ],
                  ),
                  if (y) button(Icons.arrow_downward, 'closer', UvAxis.y, step),
                ],
              ),
            if (jog.axes.contains(UvAxis.z))
              Column(
                children: [
                  button(Icons.vertical_align_top, 'up', UvAxis.z, step),
                  const SizedBox(height: 16),
                  button(Icons.vertical_align_bottom, 'down', UvAxis.z, -step),
                ],
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _tasks(
    BuildContext context,
    UvTaskGroup group, {
    required bool free,
  }) {
    final tasks = _printer.tasks.where((t) => t.group == group);
    if (tasks.isEmpty) return const [];
    return [
      _heading(context, group.title),
      for (final task in tasks)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(task.title),
          subtitle: switch ([
            ?task.detail,
            if (task.usually case final usually?)
              'Takes about ${sayDuration(usually)}.',
          ].join(' ')) {
            '' => null,
            final about => Text(about),
          },
          trailing: const Icon(Icons.play_arrow_outlined),
          enabled: free,
          onTap: () => unawaited(_run(task)),
        ),
    ];
  }
}

/// [time] to the nearest thing worth saying.
String sayDuration(Duration time) {
  if (time.inSeconds < 60) return 'under a minute';
  final minutes = (time.inSeconds / 60).round();
  if (minutes < 60) return '$minutes min';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60} h' : '${minutes ~/ 60} h $rest min';
}

class _InkRow extends StatelessWidget {
  final UvInkLevel level;

  const _InkRow(this.level);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final left = level.left;
    final expired = level.expiredAt(DateTime.now());
    final note = expired
        ? 'Expired'
        : left == null
        ? 'Not known'
        : '${(left * 100).round()}%${level.low ? ', low' : ''}';
    final bad = expired || level.low;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(width: 112, child: Text(level.ink.label)),
            Expanded(
              child: ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: left ?? 0,
                  color: bad ? scheme.error : null,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 84,
              child: Text(
                note,
                textAlign: TextAlign.end,
                style: bad ? TextStyle(color: scheme.error) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks which inks a task is for. All of them, to begin with.
class _InkPicker extends StatefulWidget {
  final UvPrinterTask task;

  const _InkPicker({required this.task});

  @override
  State<_InkPicker> createState() => _InkPickerState();
}

class _InkPickerState extends State<_InkPicker> {
  late final _picked = widget.task.inks.toSet();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.task.title),
    content: Wrap(
      spacing: 8,
      children: [
        for (final ink in widget.task.inks)
          FilterChip(
            label: Text(ink.label),
            selected: _picked.contains(ink),
            onSelected: (on) =>
                setState(() => on ? _picked.add(ink) : _picked.remove(ink)),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _picked.isEmpty
            ? null
            : () => Navigator.pop(context, _picked),
        child: const Text('Start'),
      ),
    ],
  );
}
