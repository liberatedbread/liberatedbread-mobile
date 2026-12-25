// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/reading_history_provider.dart';
import '../services/reading_history_store.dart';
import 'confirm_dialog.dart';

/// The measurements the app has kept for one device, newest first, from this
/// connection and earlier ones. Draws nothing until there is one.
class ReadingHistoryCard extends ConsumerStatefulWidget {
  final String deviceId;

  const ReadingHistoryCard({super.key, required this.deviceId});

  @override
  ConsumerState<ReadingHistoryCard> createState() => _ReadingHistoryCardState();
}

class _ReadingHistoryCardState extends ConsumerState<ReadingHistoryCard> {
  static const _folded = 5;
  bool _showAll = false;

  Future<void> _clear() async {
    final confirmed = await confirmAction(
      context,
      title: 'Clear saved readings?',
      message:
          'This removes the readings this app has kept for this device. '
          "Anything in the device's own memory stays there.",
      confirmLabel: 'Clear',
    );
    if (!confirmed || !mounted) return;
    ref.read(readingHistoryProvider(widget.deviceId).notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final readings = ref.watch(readingHistoryProvider(widget.deviceId));
    if (readings.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final shown = _showAll ? readings : readings.take(_folded);
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Saved readings',
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              TextButton(onPressed: _clear, child: const Text('Clear')),
            ],
          ),
          for (final reading in shown)
            _row(context, reading, latest: identical(reading, readings.first)),
          if (readings.length > _folded)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(
                  _showAll ? 'Show fewer' : 'Show all ${readings.length}',
                ),
              ),
            )
          else
            const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    SavedReading reading, {
    required bool latest,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final unit = reading.unit;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 6, 8, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                unit == null ? reading.text : '${reading.text} $unit',
                style: text.bodyLarge?.copyWith(
                  fontWeight: latest ? FontWeight.w700 : null,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              _when(context, reading.at),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  /// A clock time, with the day in front once it is not today. Not "4m ago",
  /// which would go stale on a screen that stays open.
  static String _when(BuildContext context, DateTime at) {
    final l10n = MaterialLocalizations.of(context);
    final time = l10n.formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return DateUtils.isSameDay(at, DateTime.now())
        ? time
        : '${l10n.formatShortDate(at)}, $time';
  }
}
