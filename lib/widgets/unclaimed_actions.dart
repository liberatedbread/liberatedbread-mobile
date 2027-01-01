// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/unit_display.dart';
import '../core/value_format.dart';
import '../services/spec_codec.dart';
import 'filter_menu.dart';
import 'small_spinner.dart';

/// One resolved action as [UnclaimedActions] needs to know it: its role, and
/// the shape of the value it takes, if any.
class UnclaimedAction {
  final String role;
  final bool takesValue;

  /// Declared bounds of the one value the action takes, null where the spec
  /// states none or the action takes several.
  final double? min;
  final double? max;
  final String? unit;

  /// The choices the spec lists for the value, where it lists any.
  final List<({double value, String label})> choices;

  /// Which of [choices] the device says it is on, where it says.
  final double? current;

  const UnclaimedAction({
    required this.role,
    required this.takesValue,
    this.min,
    this.max,
    this.unit,
    this.choices = const [],
    this.current,
  });

  /// A Bluetooth action. Its bounds are the encoder's raw numbers, so no unit
  /// is printed beside them.
  factory UnclaimedAction.ble(EntityActionDto action) {
    final single = action.userParams.length == 1;
    return UnclaimedAction(
      role: action.role,
      takesValue: action.userParams.isNotEmpty,
      min: single ? action.min?.toDouble() : null,
      max: single ? action.max?.toDouble() : null,
    );
  }

  /// A network action. [options] is the entity's own list, which belongs to
  /// whichever of its actions is a picker. An action's own list always counts.
  /// [effects] is what the device itself calls its effects, for a spec that
  /// can only say they are numbered; [effect] is the one it is on.
  factory UnclaimedAction.network(
    NetworkActionDto action, {
    List<NetworkOptionDto> options = const [],
    List<({double value, String label})> effects = const [],
    double? effect,
  }) {
    final single = action.userParams.length == 1;
    final listed = action.choices.isEmpty && _pickerRoles.contains(action.role)
        ? options
        : action.choices;
    final isEffect = action.role == 'set_effect';
    return UnclaimedAction(
      role: action.role,
      takesValue: action.userParams.isNotEmpty,
      min: single ? action.min : null,
      max: single ? action.max : null,
      unit: displayUnit(action.unit),
      choices: [
        if (single)
          for (final option in listed)
            if (double.tryParse(option.raw) case final value?)
              (value: value, label: humanizeName(option.label)),
        if (single && isEffect && listed.isEmpty) ...effects,
      ],
      current: isEffect ? effect : null,
    );
  }

  static const _pickerRoles = {'set_effect', 'set_hvac_mode', 'set_fan_mode'};

  /// Whether the spec says enough about the value to draw a control for it.
  bool get isDrawable =>
      choices.isNotEmpty || (min != null && max != null && min! < max!);
}

/// The actions a curated card resolved but did not draw.
///
/// WHY THIS EXISTS
///
/// The resolver and the cards keep two separate lists of role names. Rust
/// decides which roles an entity supports from the shared `PLATFORM_ROLES`
/// table; each card then asks for the handful it knows how to present —
/// `_action('turn_on')`, `_action('set_brightness')` — and anything else the
/// resolver produced is simply never looked up. It does not appear, and it is
/// not counted in the hidden-controls note either, because that note reports
/// entities that resolved NOTHING and this entity resolved plenty.
///
/// So a role could be added to the table, bound by a spec, resolved by Rust,
/// and still be invisible, with no failure anywhere. `toggle` and `set_effect`
/// both spent a release in exactly that state: a television whose only power
/// channel is a toggle drew a card with a title, a state line, and no control.
/// (The BLE light card has since learned to draw `set_effect` as a picker
/// where the spec bounds its value, and claims it then; an effect command it
/// cannot draw still lands here.)
///
/// This closes the loop from the other end. A card draws what it knows how to
/// draw and hands the rest here; every resolved action reaches the screen one
/// way or another, and adding a role to the table can no longer produce a
/// silent nothing.
///
/// WHAT IT DRAWS, AND WHAT IT DECLINES TO
///
/// A FIXED action — no user parameter — is a button, labelled from its role.
/// That is the whole control: pressing it sends the command, which is exactly
/// what the spec said the role does. `toggle`, `press`, `open_cover` and every
/// fixed role a future table gains work here without another line of code.
///
/// A VALUED action gets the control its spec describes: a picker where the
/// value's choices are listed, a slider where it has bounds. One with neither
/// is NAMED instead, in the same muted line the panels already use for what
/// they cannot show, because guessing a shape is how a dead control gets
/// drawn.
class UnclaimedActions extends StatelessWidget {
  /// Every action the entity resolved.
  final List<UnclaimedAction> actions;

  /// Roles the calling card already drew. Case-sensitive role names, the
  /// same vocabulary `PLATFORM_ROLES` emits.
  final Set<String> claimed;

  /// Send a fixed action. Called with the role, because that is what both
  /// stacks' senders key on.
  final Future<void> Function(String role) onSend;

  /// Send a valued action with the value the user picked.
  /// Answering `false` says it was not sent, and the control lets go of it.
  final Future<Object?> Function(String role, double value) onSendValue;

  /// The role currently in flight, so its button shows the wait and the
  /// others disable — the same convention the curated cards use.
  final String? sendingRole;

  /// Whether the whole row should be inert (a SOAP write is in flight, the
  /// device is unpaired).
  final bool enabled;

  /// Fixed roles that stay pressable whatever [enabled] says: turning off
  /// something hot does not wait for its temperature to be set.
  final Set<String> alwaysEnabled;

  const UnclaimedActions({
    super.key,
    required this.actions,
    required this.claimed,
    required this.onSend,
    required this.onSendValue,
    this.sendingRole,
    this.enabled = true,
    this.alwaysEnabled = const {},
  });

  /// A role's button label. `set_fan_mode` reads "Set fan mode", through the
  /// same humaniser every other spec identifier goes through, so a role and a
  /// command by the same name never appear under two spellings.
  static String labelFor(String role) => humanizeName(role);

  @override
  Widget build(BuildContext context) {
    final unclaimed = actions
        .where((a) => !claimed.contains(a.role))
        .toList(growable: false);
    if (unclaimed.isEmpty) return const SizedBox.shrink();

    final fixed = unclaimed.where((a) => !a.takesValue).toList();
    final drawn = unclaimed.where((a) => a.takesValue && a.isDrawable);
    final valued = unclaimed
        .where((a) => a.takesValue && !a.isDrawable)
        .toList();
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (fixed.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final action in fixed)
                OutlinedButton(
                  key: ValueKey('unclaimed-action:${action.role}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed:
                      (enabled && sendingRole == null) ||
                          alwaysEnabled.contains(action.role)
                      ? () => onSend(action.role)
                      : null,
                  child: sendingRole == action.role
                      ? const SmallSpinner(size: 16)
                      : Text(labelFor(action.role)),
                ),
            ],
          ),
        for (final action in drawn)
          _ValuedAction(
            key: ValueKey('unclaimed-value:${action.role}'),
            action: action,
            onSend: enabled && sendingRole == null
                ? (value) => onSendValue(action.role, value)
                : null,
          ),
        if (valued.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(
              top: fixed.isEmpty && drawn.isEmpty ? 0 : 10,
            ),
            child: Text(
              valued.length == 1
                  ? '${labelFor(valued.single.role)} is in this device’s spec '
                        'but has no control here yet.'
                  : '${valued.map((a) => labelFor(a.role)).join(', ')} are in '
                        'this device’s spec but have no controls here yet.',
              key: const ValueKey('unclaimed-valued-note'),
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// The control for one valued action: the listed choices as a menu, or a
/// slider over the declared range.
///
/// Nothing is selected until the user picks, unless a reading says where the
/// device stands: a position here would be made up.
class _ValuedAction extends StatefulWidget {
  final UnclaimedAction action;

  /// Null while the row is inert.
  final Future<Object?> Function(double value)? onSend;

  const _ValuedAction({super.key, required this.action, required this.onSend});

  @override
  State<_ValuedAction> createState() => _ValuedActionState();
}

class _ValuedActionState extends State<_ValuedAction> {
  double? _picked;

  /// The value before a drag began: onChanged has already moved [_picked] by
  /// the time onChangeEnd sends, so this is what a refusal returns to.
  bool _dragging = false;
  double? _beforeDrag;

  @override
  void didUpdateWidget(_ValuedAction old) {
    super.didUpdateWidget(old);
    // The device has moved on from what was picked here, or got there.
    if (old.action.current != widget.action.current) {
      _picked = null;
      _dragging = false;
      _beforeDrag = null;
    }
  }

  Future<void> _pick(double value, double? before) async {
    setState(() => _picked = value);
    final sent = await widget.onSend?.call(value);
    // Declined or refused, the device is still where it was.
    if (sent == false && mounted && _picked == value) {
      setState(() => _picked = before);
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final label = UnclaimedActions.labelFor(action.role);
    final enabled = widget.onSend != null;
    final text = Theme.of(context).textTheme;
    if (action.choices.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FilterMenu(
          label: label,
          value: _picked ?? action.current,
          choices: action.choices,
          onPick: enabled ? (value) => unawaited(_pick(value, _picked)) : null,
        ),
      );
    }
    final (min, max) = (action.min!, action.max!);
    final unit = action.unit;
    String shown(double value) =>
        unit == null ? '${value.round()}' : '${value.round()} $unit';
    final slider = Row(
      children: [
        Expanded(
          child: Slider(
            min: min,
            max: max,
            value: (_picked ?? min).clamp(min, max),
            semanticFormatterCallback: (v) =>
                _picked == null ? '$label, not set' : '$label ${shown(v)}',
            onChanged: enabled
                ? (v) => setState(() {
                    if (!_dragging) {
                      _dragging = true;
                      _beforeDrag = _picked;
                    }
                    _picked = v.roundToDouble();
                  })
                : null,
            onChangeEnd: enabled
                ? (v) {
                    final before = _dragging ? _beforeDrag : _picked;
                    _dragging = false;
                    _beforeDrag = null;
                    unawaited(_pick(v.roundToDouble(), before));
                  }
                : null,
          ),
        ),
        Text(_picked == null ? '—' : shown(_picked!), style: text.bodySmall),
      ],
    );
    // Above the slider: beside it, a long name in large text left no room.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.bodyMedium),
        slider,
      ],
    );
  }
}
