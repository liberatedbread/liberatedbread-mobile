// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../services/spec_codec.dart';
import 'entity_value.dart';

/// How much a binary sensor's "on" state wants the user's attention.
enum BinarySensorTone {
  /// "On" is the reassuring state: running, charging, connected.
  positive,

  /// "On" is just a fact: a door is open, something moved.
  neutral,

  /// "On" is a warning: gas, smoke, a leak, a low battery. Drawn with a
  /// warning icon in the error colour — never a check mark.
  alarm,
}

/// The words for a binary sensor's two states, and the weight of "on".
class BinarySensorWording {
  /// The state name when the sensor is on (active).
  final String on;

  /// The state name when the sensor is off (idle).
  final String off;

  /// How "on" should be drawn; "off" is always quiet.
  final BinarySensorTone onTone;

  const BinarySensorWording(this.on, this.off, this.onTone);

  /// Whether "on" is an alarm.
  bool get onIsAlarm => onTone == BinarySensorTone.alarm;

  /// The word for [isOn].
  String label({required bool isOn}) => isOn ? on : off;
}

/// What "on" and "off" mean for a binary sensor of [deviceClass], after Home
/// Assistant's `binary_sensor` device-class table — the vocabulary the spec
/// catalogue is written in.
///
/// A gas, smoke or carbon-monoxide sensor's "on" is DETECTED, and it read
/// 'On' under a green check mark: an alarm shown as all-clear. So does a
/// `battery` sensor's (on = low) and a `lock` sensor's (on = UNLOCKED).
/// Every class whose "on" is the bad state is [BinarySensorTone.alarm] here.
///
/// Pure, and shared by both transports: a Wi-Fi sensor and a BLE one of the
/// same class must not be worded differently. An unknown or absent class
/// reads plain On / Off.
BinarySensorWording binarySensorWording(String? deviceClass) {
  const positive = BinarySensorTone.positive;
  const neutral = BinarySensorTone.neutral;
  const alarm = BinarySensorTone.alarm;
  return switch (deviceClass?.trim().toLowerCase()) {
    // Hazards.
    'gas' ||
    'carbon_monoxide' ||
    'co' ||
    'smoke' => const BinarySensorWording('Detected', 'Clear', alarm),
    'moisture' => const BinarySensorWording('Wet', 'Dry', alarm),
    'safety' => const BinarySensorWording('Unsafe', 'Safe', alarm),
    'problem' => const BinarySensorWording('Problem', 'OK', alarm),
    'tamper' => const BinarySensorWording('Tampering detected', 'Clear', alarm),
    'vibration' => const BinarySensorWording('Detected', 'Clear', alarm),
    'heat' => const BinarySensorWording('Hot', 'Normal', alarm),
    'cold' => const BinarySensorWording('Cold', 'Normal', alarm),
    'battery' => const BinarySensorWording('Low', 'Normal', alarm),
    'lock' => const BinarySensorWording('Unlocked', 'Locked', alarm),
    // Openings.
    'door' ||
    'garage_door' ||
    'opening' ||
    'window' => const BinarySensorWording('Open', 'Closed', neutral),
    // Things noticed.
    'motion' ||
    'occupancy' ||
    'presence' ||
    'sound' => const BinarySensorWording('Detected', 'Clear', neutral),
    'light' => const BinarySensorWording('Light detected', 'No light', neutral),
    'moving' => const BinarySensorWording('Moving', 'Stopped', neutral),
    'update' => const BinarySensorWording(
      'Update available',
      'Up to date',
      neutral,
    ),
    // Things working.
    'running' => const BinarySensorWording('Running', 'Stopped', positive),
    'battery_charging' => const BinarySensorWording(
      'Charging',
      'Not charging',
      positive,
    ),
    'connectivity' => const BinarySensorWording(
      'Connected',
      'Disconnected',
      positive,
    ),
    'plug' => const BinarySensorWording('Plugged in', 'Unplugged', positive),
    _ => const BinarySensorWording('On', 'Off', positive),
  };
}

/// A live on/off reading declared by a spec's `binary_sensor` entity.
///
/// The spec carries the judgement rules, not just the bytes: ember's charging
/// base is "on" when a status byte equals `state_mapping.on_value`, and a
/// plain bool field speaks for itself. [EntityLiveValue.isOn] applies those
/// rules; this widget only presents the verdict.
class BinarySensorCard extends StatelessWidget {
  final String deviceId;
  final String serviceUuid;
  final EntityDto entity;
  final String specYaml;

  const BinarySensorCard({
    super.key,
    required this.deviceId,
    required this.serviceUuid,
    required this.entity,
    required this.specYaml,
  });

  /// How this sensor's two states are worded and weighted; see
  /// [binarySensorWording].
  BinarySensorWording get _wording => binarySensorWording(entity.deviceClass);

  /// Why no verdict can be drawn from [value] even though it decoded: the
  /// spec names neither a value field nor an is_on field, and the
  /// characteristic decodes to several fields. [EntityLiveValue.primary]
  /// then falls back to field 0 — on BioKey's multiplexed notify frame that
  /// is the `opcode` byte (0xFF on status frames), so 'Lock State' read
  /// 'On' for ever, whatever the bolt did. Null when a verdict is sound.
  String? _ambiguousFields(EntityLiveValue value) {
    if (entity.valueField != null || entity.isOnField != null) return null;
    if (value.decoded.length <= 1) return null;
    final names = value.decoded.map((d) => d.name).join(', ');
    return "The app can't tell which of this device's values is the "
        'state yet ($names).';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return EntityValueBuilder(
      deviceId: deviceId,
      serviceUuid: serviceUuid,
      entity: entity,
      specYaml: specYaml,
      builder: (context, value) {
        final ambiguous = _ambiguousFields(value);
        final isOn = ambiguous == null ? value.isOn : null;
        final wording = _wording;
        final active = isOn == true;
        final alarm = active && wording.onTone == BinarySensorTone.alarm;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                // An alarm is drawn on the error container, so it is not
                // told apart from a healthy tile by icon shape alone.
                decoration: BoxDecoration(
                  color: alarm
                      ? scheme.errorContainer
                      : scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  active
                      ? switch (wording.onTone) {
                          BinarySensorTone.alarm => Icons.warning_amber_rounded,
                          BinarySensorTone.positive => Icons.check_circle,
                          BinarySensorTone.neutral => Icons.circle,
                        }
                      : Icons.circle_outlined,
                  color: active
                      ? (alarm ? scheme.error : scheme.primary)
                      : scheme.onSecondaryContainer,
                  size: 22,
                ),
              ),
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
                        // Not a lightning bolt: beside a battery or a
                        // charging base that reads as "charging".
                        if (entity.canNotify)
                          Tooltip(
                            message: 'Updates live',
                            child: Icon(
                              Icons.sync,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _buildState(value, isOn, ambiguous, scheme, text),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildState(
    EntityLiveValue value,
    bool? isOn,
    String? ambiguous,
    ColorScheme scheme,
    TextTheme text,
  ) {
    switch (value.status) {
      case EntityValueStatus.unavailable:
        return Text(
          "This state can't be shown yet.",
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
          value.error ?? 'Could not read this state.',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        );
      case EntityValueStatus.live:
        if (isOn == null) {
          return Text(
            ambiguous ??
                value.primaryError ??
                "This state can't be shown as on or off.",
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          );
        }
        final wording = _wording;
        return Text(
          isOn ? wording.on : wording.off,
          style: text.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            // The word carries the alarm too, for anyone the icon's
            // colour does not reach.
            color: isOn && wording.onTone == BinarySensorTone.alarm
                ? scheme.error
                : null,
          ),
        );
    }
  }
}
