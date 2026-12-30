// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/value_format.dart';
import '../models/uv_printer.dart';
import '../providers/uv_printer_provider.dart';
import '../services/uv/uv_printer_controller.dart';
import '../widgets/ad_banner_bar.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/device_list_tile.dart' show SectionHeader;
import '../widgets/snack.dart';
import '../widgets/uv/uv_choices.dart';
import '../widgets/uv/uv_commands.dart';
import '../widgets/uv/uv_status_card.dart';
import 'uv_pattern_screen.dart';

/// A UV printer's controls: how it is, what it has left, and what it can be
/// told to do.
///
/// One screen for every make. What is on it comes from the
/// [UvPrinterController]: a printer that reports no inks shows none, and one
/// that cannot be moved by hand has no arrows.
class UvPrinterScreen extends ConsumerWidget {
  final UvPrinterController printer;

  const UvPrinterScreen({super.key, required this.printer});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(uvCareLogProvider).valueOrNull ?? const UvCareLog();
    return Scaffold(
      bottomNavigationBar: DeviceAdBannerBar(
        category: 'printer',
        specKey: printer.specKey,
      ),
      appBar: AppBar(
        title: Text(printer.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () => unawaited(askUvPrinter(context, printer.refresh)),
          ),
          if (printer.forget case final forget?)
            PopupMenuButton<void>(
              tooltip: 'Device menu',
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: () => unawaited(_forget(context, forget)),
                  child: const Text('Forget this printer'),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: StreamBuilder(
          stream: printer.statusChanges,
          builder: (context, _) {
            final status = printer.status;
            final free = status.blocker == null;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
              children: [
                UvStatusCard(printer),
                for (final fault in status.faults) _FaultCard(fault),
                if (status.lightOn case final on?)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.lightbulb_outline),
                    title: const Text('Light'),
                    value: on,
                    onChanged: (on) => unawaited(
                      askUvPrinter(context, () => printer.run(UvLight(on: on))),
                    ),
                  ),
                if (status.supplies.isNotEmpty) ...[
                  const _Heading('Ink and fluids'),
                  for (final supply in status.supplies) _SupplyRow(supply),
                ],
                if (printer.jogSteps.isNotEmpty) ...[
                  const _Heading('Move by hand'),
                  _JogPad(printer, free: free),
                ],
                for (final group in UvTaskGroup.values)
                  if (printer.tasks.where((t) => t.group == group).toList()
                      case final tasks when tasks.isNotEmpty) ...[
                    _Heading(group.title),
                    for (final task in tasks)
                      _taskTile(context, ref, task, log, free: free),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _forget(
    BuildContext context,
    Future<void> Function() forget,
  ) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirmAction(
      context,
      title: 'Forget ${printer.name}?',
      message:
          "This phone forgets this printer's keys. Nothing changes on the "
          "printer. Sign in to its maker's account again to bring it back.",
      confirmLabel: 'Forget',
    );
    if (!confirmed) return;
    try {
      await forget();
    } on Object catch (e) {
      messenger.sayError(
        e,
        context: 'forget UV printer',
        fallback: 'Could not remove its keys from this phone.',
      );
      return;
    }
    messenger.say('Removed ${printer.name}');
    // Past the studio too, which may have it as the printer to print on.
    if (context.mounted) navigator.popUntil((route) => route.isFirst);
  }

  Widget _taskTile(
    BuildContext context,
    WidgetRef ref,
    UvPrinterTask task,
    UvCareLog log, {
    required bool free,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final last = log.last(printer, task);
    final due = log.isDue(printer, task);
    final about = [
      // What to do by hand is steps, for the dialog.
      if (!task.byHand) ?task.detail,
      ?uvTaskCost(task),
      if (task.every case final every?) 'Do this ${_sayEvery(every)}.',
      if (last != null) 'Last done: ${relativeTime(last)}.',
    ].join(' ');
    final pattern = task.pattern != null;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text.rich(
        TextSpan(
          text: task.title,
          children: [
            if (due)
              TextSpan(
                text: '  Due',
                style: TextStyle(
                  color: scheme.error,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
      ),
      subtitle: about.isEmpty ? null : Text(about),
      trailing: Icon(
        pattern
            ? Icons.chevron_right
            : task.byHand
            ? Icons.check
            : Icons.play_arrow_outlined,
      ),
      // What is only read or done by hand does not wait for the printer.
      enabled: free || pattern || task.byHand,
      onTap: () => unawaited(
        pattern
            ? Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => UvPatternScreen(printer: printer, task: task),
                ),
              )
            : startUvTask(context, ref, printer, task),
      ),
    );
  }

  static String _sayEvery(Duration every) => switch (every.inDays) {
    <= 1 => 'every day',
    7 => 'every week',
    30 => 'every month',
    final days => 'every $days days',
  };
}

class _Heading extends StatelessWidget {
  final String label;

  const _Heading(this.label);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 4),
    child: SectionHeader(label: label),
  );
}

class _FaultCard extends StatelessWidget {
  final UvFault fault;

  const _FaultCard(this.fault);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final detail = fault.detail;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: scheme.errorContainer,
      child: ListTile(
        textColor: scheme.onErrorContainer,
        iconColor: scheme.onErrorContainer,
        leading: const Icon(Icons.warning_amber_outlined),
        title: Text(fault.title),
        subtitle: detail == null ? null : Text(detail),
      ),
    );
  }
}

class _SupplyRow extends StatelessWidget {
  final UvSupply supply;

  const _SupplyRow(this.supply);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final level = supply.level;
    final warning = supply.warning(DateTime.now());
    final bad = warning == null ? null : scheme.error;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(width: 112, child: Text(supply.name)),
                Expanded(
                  child: ExcludeSemantics(
                    child: LinearProgressIndicator(
                      // Not null, which would have it move as if at work.
                      value: level ?? 0,
                      color: bad,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 84,
                  child: Text(
                    level == null
                        ? 'Not reported'
                        : '${(level * 100).round()}%'
                              '${supply.isWaste ? ' full' : ''}',
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
            if (warning != null) Text(warning, style: TextStyle(color: bad)),
          ],
        ),
      ),
    );
  }
}

/// Arrows to move the printer by, and how far each press goes.
class _JogPad extends StatefulWidget {
  final UvPrinterController printer;
  final bool free;

  const _JogPad(this.printer, {required this.free});

  @override
  State<_JogPad> createState() => _JogPadState();
}

class _JogPadState extends State<_JogPad> {
  late double _step = widget.printer.jogSteps.first;

  Widget _button(IconData icon, String way, UvAxis axis, double by) =>
      IconButton.filledTonal(
        icon: Icon(icon),
        tooltip: 'Move $way',
        onPressed: widget.free
            ? () => unawaited(
                askUvPrinter(
                  context,
                  () => widget.printer.run(UvMove(axis, by)),
                ),
              )
            : null,
      );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      UvChoices(
        widget.printer.jogSteps,
        selected: _step,
        label: (step) => '${formatMm(step)} mm',
        onSelected: (step) => setState(() => _step = step),
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Column(
            children: [
              _button(Icons.arrow_upward, 'away', UvAxis.y, -_step),
              Row(
                children: [
                  _button(Icons.arrow_back, 'left', UvAxis.x, -_step),
                  const SizedBox(width: 48),
                  _button(Icons.arrow_forward, 'right', UvAxis.x, _step),
                ],
              ),
              _button(Icons.arrow_downward, 'closer', UvAxis.y, _step),
            ],
          ),
          Column(
            children: [
              _button(Icons.vertical_align_top, 'up', UvAxis.z, _step),
              const SizedBox(height: 16),
              _button(Icons.vertical_align_bottom, 'down', UvAxis.z, -_step),
            ],
          ),
        ],
      ),
    ],
  );
}
