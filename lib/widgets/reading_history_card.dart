// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/temperature_display.dart';
import '../core/value_format.dart';
import '../providers/reading_history_provider.dart';
import '../providers/temperature_unit_provider.dart';
import '../services/reading_history_store.dart';
import '../services/readings_export_service.dart';
import 'confirm_dialog.dart';
import 'entity_cards/entity_card_chrome.dart';
import 'health/measurement_trend_chart.dart';
import 'share_readings_button.dart';

/// The readings the app has kept for one device, newest first, from this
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

  /// The entity whose readings are shown, once one was picked.
  String? _entity;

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
    final all = ref.watch(readingHistoryProvider(widget.deviceId));
    if (all.isEmpty) return const SizedBox.shrink();
    final entities = {for (final reading in all) reading.entity}.toList()
      ..sort();
    final entity = entities.contains(_entity) ? _entity! : entities.first;
    final readings = [
      for (final reading in all)
        if (reading.entity == entity) reading,
    ];
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final shown = _showAll ? readings : readings.take(_folded);
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: entityCardDecoration(scheme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Wraps: a title and two buttons do not fit one line in large text.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Saved readings',
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Wrap(
                children: [
                  ShareReadingsButton(
                    name: 'saved-readings',
                    table: () => savedReadingsTable(all),
                  ),
                  TextButton(onPressed: _clear, child: const Text('Clear')),
                ],
              ),
            ],
          ),
          if (entities.length > 1)
            Wrap(
              spacing: 8,
              children: [
                for (final name in entities)
                  ChoiceChip(
                    label: Text(name),
                    selected: name == entity,
                    onSelected: (_) => setState(() {
                      _entity = name;
                      _showAll = false;
                    }),
                  ),
              ],
            ),
          ?_chart(entity, readings),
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
          Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 8),
            child: Text(
              'Saved on this phone, and in its backups if those are on. '
              'This list is never sent by the app unless you share it.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  /// The values over time, or null while there are too few to show a trend.
  Widget? _chart(String entity, List<SavedReading> readings) {
    final unit = readings.first.unit;
    final show = ref.watch(temperatureUnitProvider);
    final decimals = readings.map((r) => decimalsIn(r.text)).reduce(math.max);
    ({String text, String unit})? converted(double? value) =>
        convertedTemperature(
          value,
          unit,
          show,
          decimals: decimals,
          name: entity,
        );
    final values = [
      for (final reading in readings.reversed)
        // A meter switched from metres to feet has not measured a jump.
        if (reading.unit == unit)
          if (reading.value case final value?)
            double.tryParse(converted(value)?.text ?? '') ?? value,
    ];
    if (values.length < 3) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
      child: MeasurementTrendChart(
        title: entity,
        unit: converted(readings.first.value)?.unit ?? unit ?? '',
        // As finely as the list below says them.
        decimals: decimals,
        series: [MeasurementTrendSeries(label: entity, values: values)],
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
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 6, 8, 6),
        // Large text puts the time under the value.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(
              temperatureText(
                reading.text,
                reading.unit,
                ref.watch(temperatureUnitProvider),
                name: reading.entity,
              ),
              style: text.bodyLarge?.copyWith(
                fontWeight: latest ? FontWeight.w700 : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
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
