// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/entity_icon.dart';
import '../core/gatt_read_policy.dart';
import '../core/sensor_reading_level.dart';
import '../core/temperature_display.dart';
import '../core/value_format.dart';
import '../providers/entity_poll_provider.dart';
import '../providers/temperature_unit_provider.dart';
import '../services/reading_recorder.dart';
import '../services/spec_codec.dart';
import 'entity_cards/entity_card_chrome.dart';
import 'entity_cards/sensor_level_chip.dart';
import 'entity_value.dart';

/// A live reading declared by a spec's `entities:` block.
///
/// This is the payoff of spec-driven rendering: the spec says "Internal
/// Temperature, device_class temperature, unit F, read it from characteristic
/// X", and this widget turns that into a labelled reading without any
/// device-specific code. Adding a device becomes a spec refresh, not an app
/// change.
///
/// Readings whose healthy range is established (radon, CO₂, VOC, humidity,
/// particulates, battery — see [sensorReadingLevel]) also carry a one-word
/// verdict chip, because "934 ppm" answers a question nobody asked while
/// "Fair" answers the one everybody did. Quantities with no honest band show
/// the number alone.
///
/// Two layouts share all of that logic:
/// - the default full-width row, used when a reading stands alone;
/// - a [compact] tile for the readings grid, where a sensor device's whole
///   suite is visible at once instead of a scroll of banners.
///
/// The read/notify/decode plumbing lives in [EntityValueBuilder], shared with
/// the control cards; this widget owns only the sensor presentation.
///
/// A reading the device has to be asked for ([EntityDto.poll]), or that is
/// only ever read, carries a refresh button where a streaming one carries the
/// "updates live" mark: it does NOT update by itself, and the way to get a
/// newer value is to ask.
class EntitySensorCard extends ConsumerWidget {
  final String deviceId;
  final String serviceUuid;
  final EntityDto entity;
  final String specYaml;

  /// Grid-tile layout: icon on top, reading below, sized to sit two or three
  /// abreast. The default is the full-width row.
  final bool compact;

  /// What keeps this reading, for one that is kept.
  final ReadingRecorder? recorder;

  const EntitySensorCard({
    super.key,
    required this.deviceId,
    required this.serviceUuid,
    required this.entity,
    required this.specYaml,
    this.compact = false,
    this.recorder,
  });

  /// The spec's `icon` when it names one this build can draw, else what the
  /// `device_class` implies. See [entityIcon] — the choice lives there so the
  /// sensor card and the setpoint control cannot disagree about one entity.
  IconData get _icon => entityIcon(entity);

  /// The verdict to chip onto this reading, or null when there is nothing
  /// honest to say (no established band, no live value, or a level the
  /// reading's class keeps quiet — a healthy battery).
  SensorReadingLevel? _visibleLevel(EntityLiveValue value) {
    if (value.status != EntityValueStatus.live) return null;
    final level = sensorReadingLevel(
      deviceClass: entity.deviceClass,
      unit: value.unit,
      value: value.decodedNumber,
    );
    if (level == null) return null;
    final visible = sensorLevelVisible(
      deviceClass: entity.deviceClass,
      level: level,
    );
    return visible ? level : null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(temperatureUnitProvider);
    final poll = entity.poll;
    // The reply lands on the characteristic the builder below is already
    // subscribed to, so asking is all a refresh has to do. A request that
    // fails leaves the reading on screen as it was; the next one may land.
    final stateChar = entity.stateCharacteristic;
    final VoidCallback? refresh = poll == null
        ? stateChar == null ||
                  entity.canNotify ||
                  !entity.hasFormat ||
                  !allowsAutomaticGattRead(stateChar)
              ? null
              : () => ref
                    .read(
                      readingRefreshProvider(
                        readingRefreshKey(deviceId, serviceUuid, stateChar),
                      ).notifier,
                    )
                    .wrote()
        : () => unawaited(
            ref
                .read(entityPollProvider)
                .request(deviceId: deviceId, specYaml: specYaml, poll: poll)
                .then((_) {
                  // Nothing streams this answer: it waits to be read.
                  if (entity.canNotify ||
                      stateChar == null ||
                      !context.mounted) {
                    return;
                  }
                  ref
                      .read(
                        readingRefreshProvider(
                          readingRefreshKey(deviceId, serviceUuid, stateChar),
                        ).notifier,
                      )
                      .wrote();
                })
                .catchError((Object _) {}),
          );
    return EntityValueBuilder(
      deviceId: deviceId,
      serviceUuid: serviceUuid,
      entity: entity,
      specYaml: specYaml,
      recorder: recorder,
      builder: (context, value) => compact
          ? _tile(context, value, refresh, show)
          : _row(context, value, refresh, show),
    );
  }

  /// What sits in the corner of the card: a way to ask again for a reading
  /// that is polled or read once, the "updates live" mark for one that streams.
  Widget? _freshness(
    ColorScheme scheme,
    VoidCallback? refresh, {
    required double size,
  }) {
    if (refresh != null) {
      return IconButton(
        onPressed: refresh,
        tooltip: 'Refresh ${entity.name}',
        icon: Icon(Icons.refresh, size: size + 4),
        color: scheme.onSurfaceVariant,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      );
    }
    if (entity.canNotify) return _liveBolt(scheme, size: size);
    return null;
  }

  /// The full-width layout: icon beside the reading.
  Widget _row(
    BuildContext context,
    EntityLiveValue value,
    VoidCallback? refresh,
    TemperatureUnit show,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final level = _visibleLevel(value);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: entityCardDecoration(scheme),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _iconBox(scheme, size: 44, iconSize: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          entity.name,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    ?_freshness(scheme, refresh, size: 16),
                  ],
                ),
                const SizedBox(height: 6),
                if (value.status == EntityValueStatus.live &&
                    value.primaryError == null)
                  Row(
                    children: [
                      Expanded(child: _reading(value, scheme, text, show)),
                      if (level != null) ...[
                        const SizedBox(width: 8),
                        SensorLevelChip(level: level),
                      ],
                    ],
                  )
                else
                  _statusContent(value, scheme, text),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The grid-tile layout: icon above the reading, verdict chip at the foot.
  Widget _tile(
    BuildContext context,
    EntityLiveValue value,
    VoidCallback? refresh,
    TemperatureUnit show,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final level = _visibleLevel(value);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: entityCardDecoration(scheme),
      // `spaceBetween` rather than a Spacer: when the grid stretches the
      // tiles of a row to one height it pins the verdict chip to the foot so
      // chips line up across the row, and in an unbounded column (a lone
      // tile, a test harness) it degrades to hugging the content — where a
      // Spacer's flex would be an error.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _iconBox(scheme, size: 36, iconSize: 19),
                  const Spacer(),
                  ?_freshness(scheme, refresh, size: 14),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                entity.name,
                style: text.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              if (value.status == EntityValueStatus.live &&
                  value.primaryError == null)
                _reading(value, scheme, text, show)
              else
                _statusContent(value, scheme, text),
            ],
          ),
          if (level != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SensorLevelChip(level: level),
            ),
        ],
      ),
    );
  }

  Widget _iconBox(
    ColorScheme scheme, {
    required double size,
    required double iconSize,
  }) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(size * 0.3),
    ),
    child: Icon(_icon, color: scheme.onSecondaryContainer, size: iconSize),
  );

  /// The "this reading updates by itself" mark. Not a lightning bolt, which
  /// it used to be: beside a Battery reading that says "charging".
  Widget _liveBolt(ColorScheme scheme, {required double size}) => Tooltip(
    message: 'Updates live',
    child: Icon(Icons.sync, size: size, color: scheme.onSurfaceVariant),
  );

  /// The decoded value with its unit, for a live reading.
  Widget _reading(
    EntityLiveValue value,
    ColorScheme scheme,
    TextTheme text,
    TemperatureUnit show,
  ) {
    final display = value.display;
    final converted = display == null || value.unitIsDeviceSetting
        ? null
        : convertedTemperature(
            value.decodedNumber,
            value.unit,
            show,
            decimals: decimalsIn(display),
            name: entity.name,
            deviceClass: entity.deviceClass,
          );
    final unit = converted?.unit ?? value.unit;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            converted?.text ?? display ?? '--',
            // Two hyphens are read out as "minus minus".
            semanticsLabel: display == null ? 'No reading' : null,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              // Tabular figures keep a live-updating reading from shifting
              // width digit by digit.
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (unit != null) ...[
          const SizedBox(width: 4),
          Text(
            unit,
            style: text.titleSmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }

  /// Everything that is not a clean live reading: pending, failed, or a spec
  /// gap, said in words rather than left as a blank tile.
  Widget _statusContent(
    EntityLiveValue value,
    ColorScheme scheme,
    TextTheme text,
  ) {
    switch (value.status) {
      case EntityValueStatus.unavailable:
        // An entity whose characteristic has no `format:` block can't be
        // decoded. Say so plainly instead of reading bytes we can't
        // interpret: it's a gap in the spec, and reporting it is more useful
        // than a blank tile.
        return Text(
          "This reading can't be shown yet.",
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        );
      case EntityValueStatus.loading:
        return Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Reading...',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        );
      case EntityValueStatus.error:
        return Text(
          value.error ?? 'Could not read this value.',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        );
      case EntityValueStatus.live:
        // Reached only with a mapping problem — a spec bug worth showing
        // verbatim, distinct from a transport error.
        return Text(
          value.primaryError ?? 'Could not read this value.',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        );
    }
  }
}
