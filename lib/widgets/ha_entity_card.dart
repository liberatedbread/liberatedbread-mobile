// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../core/error_text.dart';
import '../core/ha_url.dart';
import '../models/ha_entity.dart';
import '../services/ha_api_client.dart';
import '../services/saved_ha_entity_store.dart';
import 'binary_sensor_card.dart' show binarySensorWording;

/// Asks Home Assistant to run [service] on the card's entity.
typedef HaCall =
    Future<void> Function(String service, {Map<String, Object> data});

IconData haEntityIcon(String entityId) => switch (HaEntityKind.of(entityId)) {
  HaEntityKind.light => Icons.lightbulb_outline,
  HaEntityKind.toggle when entityId.startsWith('fan.') => Icons.air_outlined,
  HaEntityKind.toggle => Icons.toggle_on_outlined,
  HaEntityKind.press => Icons.play_arrow_outlined,
  HaEntityKind.reading => Icons.sensors_outlined,
  HaEntityKind.onOffReading => Icons.sensors_outlined,
  null => Icons.devices_other_outlined,
};

/// What [state] says, in words.
String haStateText(HaEntityState state) {
  if (state.state == 'unavailable') return 'Unavailable';
  final kind = HaEntityKind.of(state.entityId);
  // A button's state is when it was last pressed, and a scene's likewise.
  if (kind == HaEntityKind.press) return '';
  if (state.state == 'unknown') return 'Unknown';
  final deviceClass = state.attributes['device_class'];
  switch (kind) {
    case HaEntityKind.onOffReading:
      return binarySensorWording(
        deviceClass is String ? deviceClass : null,
      ).label(isOn: state.state == 'on');
    case HaEntityKind.light || HaEntityKind.toggle:
      if (state.state != 'on') return 'Off';
      final percent = haLightPercent(state);
      return percent == null ? 'On' : 'On, $percent%';
    default:
      if (deviceClass == 'timestamp') {
        final when = DateTime.tryParse(state.state)?.toLocal();
        if (when != null) return '$when'.substring(0, 16);
      }
      final unit = state.attributes['unit_of_measurement'];
      return [_tidyNumber(state.state), if (unit is String) unit].join(' ');
  }
}

/// Home Assistant passes on every digit a sensor computed: 21.456666667.
String _tidyNumber(String raw) {
  if (!RegExp(r'^-?\d+\.\d{3,}$').hasMatch(raw)) return raw;
  return double.parse(
    raw,
  ).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

/// One Home Assistant entity the user chose, with its control.
class HaEntityCard extends StatefulWidget {
  final SavedHaEntity saved;

  /// What Home Assistant last said, or null when it has not mentioned it.
  final HaEntityState? state;

  /// Whether [state] is what Home Assistant says now, not before a lost
  /// connection.
  final bool live;
  final HaCall onCall;

  /// Where Home Assistant is, for saying why it could not be reached.
  final HaUrlKind urlKind;

  const HaEntityCard({
    super.key,
    required this.saved,
    required this.state,
    required this.live,
    required this.onCall,
    required this.urlKind,
  });

  @override
  State<HaEntityCard> createState() => _HaEntityCardState();
}

class _HaEntityCardState extends State<HaEntityCard> {
  /// How long to show what was asked for once Home Assistant has accepted it.
  /// A bulb reports the change itself a moment later, and going back to the
  /// old state in between looks like a refusal.
  static const _settleTime = Duration(seconds: 4);

  bool? _askedOn;
  double? _askedPercent;
  double? _dragging;
  Timer? _settle;

  /// Counts the calls, so that an earlier one finishing late does not undo
  /// what a later one asked for.
  int _calls = 0;

  @override
  void didUpdateWidget(HaEntityCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.state, widget.state)) _forgetAsked();
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  void _forgetAsked() {
    _settle?.cancel();
    _askedOn = null;
    _askedPercent = null;
  }

  Future<void> _call(
    String service, {
    Map<String, Object> data = const {},
    bool? on,
    double? percent,
  }) async {
    final call = ++_calls;
    setState(() {
      _forgetAsked();
      _askedOn = on;
      _askedPercent = percent;
    });
    try {
      await widget.onCall(service, data: data);
      if (!mounted || call != _calls) return;
      _settle = Timer(_settleTime, () => setState(_forgetAsked));
    } on Object catch (e) {
      if (!mounted) return;
      if (call == _calls) setState(_forgetAsked);
      final text = e is HaApiException
          ? friendlyHaMessage(e, urlKind: widget.urlKind)
          : friendlyErrorText(
              e,
              context: 'control ${widget.saved.entityId}',
              fallback: 'Home Assistant did not do that.',
            );
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(text)));
      // Said aloud as well: a snack bar is only announced on Android.
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          text,
          Directionality.of(context),
          assertiveness: Assertiveness.assertive,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final id = widget.saved.entityId;
    final kind = HaEntityKind.of(id);
    final state = widget.state;
    final usable = widget.live && state != null && state.state != 'unavailable';
    final on = _askedOn ?? state?.state == 'on';
    final name = state?.friendlyName ?? widget.saved.name;
    final status = switch (state) {
      null => widget.live ? 'Not in Home Assistant any more' : '',
      _ when _askedOn != null => _askedOn! ? 'On' : 'Off',
      // Never as if it were current: the light may have changed since.
      _ when !widget.live => switch (haStateText(state)) {
        '' => '',
        final last => 'Last known: $last',
      },
      _ => haStateText(state),
    };
    final detail = [
      ?widget.saved.area,
      if (status.isNotEmpty) status,
    ].join(' · ');
    final domain = id.split('.').first;

    final Widget? control = switch (kind) {
      HaEntityKind.light || HaEntityKind.toggle => Switch(
        value: on,
        onChanged: usable
            ? (value) => unawaited(
                _call('$domain.turn_${value ? 'on' : 'off'}', on: value),
              )
            : null,
      ),
      HaEntityKind.press => IconButton.filledTonal(
        tooltip: switch (domain) {
          'scene' => 'Activate $name',
          'script' => 'Run $name',
          _ => 'Press $name',
        },
        onPressed: usable ? () => unawaited(_call(haPressService(id))) : null,
        icon: const Icon(Icons.play_arrow),
      ),
      _ => null,
    };
    final percent =
        _dragging ??
        _askedPercent ??
        (state == null ? null : haLightPercent(state)?.toDouble());
    final dims =
        kind == HaEntityKind.light && state != null && haLightDims(state);

    final row = Row(
      children: [
        Icon(
          haEntityIcon(id),
          color: usable && on ? scheme.primary : scheme.onSurfaceVariant,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: usable ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
              if (detail.isNotEmpty)
                Text(
                  detail,
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        if (control != null) ...[const SizedBox(width: 8), control],
      ],
    );
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          children: [
            // Read as one: "Bed light, Bedroom, on, switch".
            if (control is Switch) MergeSemantics(child: row) else row,
            if (dims && on && percent != null)
              Slider(
                min: 1,
                max: 100,
                value: percent,
                label: '${percent.round()}%',
                semanticFormatterCallback: (v) =>
                    '$name brightness ${v.round()}%',
                onChanged: usable
                    ? (value) => setState(() => _dragging = value)
                    : null,
                // Once, on letting go: a Zigbee bulb cannot keep up with a
                // finger.
                onChangeEnd: (value) {
                  _dragging = null;
                  unawaited(
                    _call(
                      'light.turn_on',
                      data: {'brightness_pct': value.round()},
                      on: true,
                      percent: value,
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
