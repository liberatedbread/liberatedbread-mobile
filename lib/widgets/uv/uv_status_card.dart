// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/value_format.dart';
import '../../models/uv_printer.dart';
import '../../services/uv/uv_printer_controller.dart';
import '../confirm_dialog.dart';
import 'uv_commands.dart';

/// What a UV printer is doing and how far along it is, with the buttons to
/// pause and stop it.
class UvStatusCard extends StatelessWidget {
  final UvPrinterController printer;

  const UvStatusCard(this.printer, {super.key});

  Future<void> _stop(BuildContext context) async {
    final phase = printer.status.phase;
    if (phase == UvPhase.printing || phase == UvPhase.paused) {
      final agreed = await confirmAction(
        context,
        title: 'Stop printing?',
        message: 'The print cannot be picked up again from where it stopped.',
        confirmLabel: 'Stop printing',
      );
      if (!agreed || !context.mounted) return;
    }
    await askUvPrinter(context, () => printer.run(const UvStop()));
  }

  @override
  Widget build(BuildContext context) {
    final status = printer.status;
    final progress = status.progress;
    final left = status.timeLeft;
    void send(UvCommand command) =>
        unawaited(askUvPrinter(context, () => printer.run(command)));
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              status.phase.label,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (status.activity case final activity?) Text(activity),
            if (status.route case final route?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Tooltip(
                  message: route.detail,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        route == UvRoute.local
                            ? Icons.lan_outlined
                            : Icons.cloud_outlined,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Flexible(child: Text(route.label)),
                    ],
                  ),
                ),
              ),
            if (status.busy) ...[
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
              Wrap(
                spacing: 8,
                children: [
                  if (status.canPause)
                    FilledButton.tonalIcon(
                      onPressed: () => send(const UvPause()),
                      icon: const Icon(Icons.pause),
                      label: const Text('Pause'),
                    ),
                  if (status.canResume)
                    FilledButton.icon(
                      onPressed: () => send(const UvResume()),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Resume'),
                    ),
                  if (status.canStop)
                    FilledButton.tonalIcon(
                      onPressed: () => unawaited(_stop(context)),
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
