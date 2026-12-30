// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/hex.dart';
import '../core/log.dart';
import '../models/ble_discovered_service.dart';
import '../providers/ble_provider.dart';
import '../providers/device_spec_match_provider.dart' show findCharForUuid;
import '../providers/spec_codec_provider.dart';
import '../services/spec_codec.dart';
import 'treadmill_control_card.dart';

const _machineControls = '2ad9';
const _treadmillData = '2acd';
const _speedRange = '2ad4';

/// Whether [service] is a treadmill of the Bluetooth standard that will take
/// commands. A bike or a rower takes the same ones, but has no belt.
bool isStandardTreadmill(BleDiscoveredService service) {
  final chars = {
    for (final c in service.characteristics) normalizeUuid(c.uuid): c,
  };
  return chars.containsKey(_treadmillData) &&
      (chars[_machineControls]?.canWrite ?? false);
}

/// The commands this card draws, so that the list under it does not offer a
/// Start that skips the card's question, or a speed past what the treadmill
/// says it goes: the card's slider waits for that, and the list's goes to
/// the standard's 25 km/h.
const standardTreadmillCommands = {
  'start_or_resume',
  'pause',
  'stop',
  'set_target_speed',
};

/// [TreadmillControlCard] for a treadmill nobody wrote a spec for.
///
/// Its speed slider waits for the treadmill to say how fast it goes. The
/// standard has it say so, and without that the slider would offer speeds
/// this belt may not be safe at.
class StandardTreadmillCard extends ConsumerStatefulWidget {
  final String deviceId;
  final BleDiscoveredService service;
  final ServiceDto standard;

  const StandardTreadmillCard({
    super.key,
    required this.deviceId,
    required this.service,
    required this.standard,
  });

  @override
  ConsumerState<StandardTreadmillCard> createState() =>
      _StandardTreadmillCardState();
}

class _StandardTreadmillCardState extends ConsumerState<StandardTreadmillCard> {
  SpeedLimits? _limits;

  @override
  void initState() {
    super.initState();
    unawaited(_readLimits());
  }

  Future<void> _readLimits() async {
    final range = widget.service.characteristics
        .where((c) => normalizeUuid(c.uuid) == _speedRange)
        .firstOrNull;
    if (range == null || !range.canRead) return;
    final codec = ref.read(specCodecProvider);
    try {
      final values = await codec.decodeStandardValue(
        serviceUuid: widget.service.uuid,
        charUuid: range.uuid,
        bytes: await ref
            .read(bleServiceProvider)
            .readCharacteristic(
              widget.deviceId,
              widget.service.uuid,
              range.uuid,
            ),
      );
      double? named(String name) =>
          values.where((v) => v.name == name).firstOrNull?.decodedNumber;
      final min = named('lowest_speed');
      final max = named('highest_speed');
      if (!mounted || min == null || max == null || max <= min) return;
      setState(() => _limits = (min: min, max: max));
    } catch (e) {
      Log.ble.warning('${widget.deviceId} gave no speed range', error: e);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Only the controls: the readings have their own cards.
    final controls = findCharForUuid(widget.standard, _machineControls);
    if (controls == null) return const SizedBox.shrink();
    return TreadmillControlCard(
      deviceId: widget.deviceId,
      specYaml: null,
      specServices: [widget.standard],
      services: [widget.service],
      entities: const [],
      speedLimits: _limits,
    );
  }
}
