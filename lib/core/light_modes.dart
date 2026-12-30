// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Which of an LED device's commands are modes, music, white light, a clock or
// a timer. Specs bind power, colour and brightness to the light itself; the
// rest were only reachable as rows of numbers in the command list.
import 'package:flutter/painting.dart' show Color;

import '../services/spec_codec.dart';
import 'hex.dart';
import 'light_color_params.dart';
import 'light_mode_names.dart';
import 'phone_clock_params.dart';
import 'value_format.dart';

enum LightModeGroup {
  modes('Scenes and effects'),
  music('Music'),
  white('White'),
  screen('Screen'),
  clock('Clock and timers');

  const LightModeGroup(this.title);
  final String title;
}

/// How one command is drawn.
enum LightModeShape {
  /// A button; every value is known.
  button,

  /// One choice from [LightMode.choices], and a slider for each of
  /// [LightMode.sliders].
  choice,

  /// Only sliders.
  sliders,

  /// Warm to cold, split between two channels.
  balance,

  /// Warm to cold, by colour temperature.
  kelvin,

  /// Any colour.
  color,

  /// The phone's time, on a button.
  clock,

  /// A time of day, on which days, and whether it turns on or off.
  timer,

  /// Off again after a while.
  countdown,
}

class LightMode {
  const LightMode({
    required this.group,
    required this.shape,
    required this.label,
    required this.serviceUuid,
    required this.charUuid,
    required this.command,
    this.picker,
    this.choices = const [],
    this.sliders = const [],
  });

  final LightModeGroup group;
  final LightModeShape shape;
  final String label;
  final String serviceUuid;
  final String charUuid;
  final CommandDto command;

  /// The parameter [choices] are values of.
  final String? picker;
  final List<({double value, String label})> choices;
  final List<ParameterDto> sliders;

  String get key => '$charUuid/${command.name}';
}

typedef _Rule = ({LightModeGroup group, String label});

const _rules = <String, _Rule>{
  'set_scene': (group: LightModeGroup.modes, label: 'Scene'),
  'set_light_scene': (group: LightModeGroup.modes, label: 'Scene'),
  'set_effect': (group: LightModeGroup.modes, label: 'Effect'),
  'set_effect_mode': (group: LightModeGroup.modes, label: 'Effect'),
  'set_animation': (group: LightModeGroup.modes, label: 'Effect'),
  'jump_to_mode': (group: LightModeGroup.modes, label: 'Effect'),
  'mode_flash': (group: LightModeGroup.modes, label: 'Flash'),
  'select_animation': (group: LightModeGroup.modes, label: 'Animation'),
  'play_builtin_animation': (group: LightModeGroup.modes, label: 'Animation'),
  'select_image': (group: LightModeGroup.modes, label: 'Picture'),
  'show_builtin_image': (group: LightModeGroup.modes, label: 'Picture'),
  'set_speed': (group: LightModeGroup.modes, label: 'Speed'),
  'set_effect_speed': (group: LightModeGroup.modes, label: 'Speed'),
  'set_scene_mode_speed': (group: LightModeGroup.modes, label: 'Speed'),
  'set_effect_length': (group: LightModeGroup.modes, label: 'Length'),
  'set_effect_direction': (group: LightModeGroup.modes, label: 'Direction'),
  'set_effect_loop': (group: LightModeGroup.modes, label: 'Go through all'),
  'brightness_up': (group: LightModeGroup.modes, label: 'Brighter'),
  'brightness_down': (group: LightModeGroup.modes, label: 'Dimmer'),
  'speed_up': (group: LightModeGroup.modes, label: 'Faster'),
  'speed_down': (group: LightModeGroup.modes, label: 'Slower'),
  'auto_cycle': (group: LightModeGroup.modes, label: 'Go through all'),
  'play_prev': (group: LightModeGroup.modes, label: 'Previous effect'),
  'play_next': (group: LightModeGroup.modes, label: 'Next effect'),
  'effect_play': (group: LightModeGroup.modes, label: 'Effect'),
  'set_music_mode': (group: LightModeGroup.music, label: 'Music mode'),
  'set_mic_effect': (group: LightModeGroup.music, label: 'Music mode'),
  'set_mic_eq_mode': (group: LightModeGroup.music, label: 'Music mode'),
  'set_mic_on_off': (group: LightModeGroup.music, label: 'Microphone'),
  'set_mic_sensitivity': (group: LightModeGroup.music, label: 'Sensitivity'),
  'set_audio_gain': (group: LightModeGroup.music, label: 'Sensitivity'),
  'set_mode_music': (group: LightModeGroup.music, label: 'Follow music'),
  'stop_rhythm': (group: LightModeGroup.music, label: 'Stop following music'),
  'set_rhythm_mode_2': (group: LightModeGroup.music, label: 'Rhythm'),
  'set_white': (group: LightModeGroup.white, label: 'White'),
  'set_cct': (group: LightModeGroup.white, label: 'Warm to cold'),
  'set_color_temperature': (group: LightModeGroup.white, label: 'Warm to cold'),
  'set_color_white': (group: LightModeGroup.white, label: 'Warm to cold'),
  'set_light_warm_white': (group: LightModeGroup.white, label: 'White'),
  'set_mode': (group: LightModeGroup.screen, label: 'Movement'),
  'set_mode_static': (group: LightModeGroup.screen, label: 'Hold still'),
  'set_mode_scroll_left': (group: LightModeGroup.screen, label: 'Scroll left'),
  'set_mode_scroll_right': (
    group: LightModeGroup.screen,
    label: 'Scroll right',
  ),
  'set_mode_scroll_left_linked': (
    group: LightModeGroup.screen,
    label: 'Scroll left across panels',
  ),
  'set_mode_scroll_right_linked': (
    group: LightModeGroup.screen,
    label: 'Scroll right across panels',
  ),
  'set_foreground_color': (group: LightModeGroup.screen, label: 'Text colour'),
  'set_background_color': (
    group: LightModeGroup.screen,
    label: 'Text background',
  ),
  'set_fullscreen_color': (
    group: LightModeGroup.screen,
    label: 'Fill with one colour',
  ),
  'flip_screen': (group: LightModeGroup.screen, label: 'Upside down'),
  'set_rotation': (group: LightModeGroup.screen, label: 'Rotate'),
  'mirror_display': (group: LightModeGroup.screen, label: 'Mirror'),
  'invert_display': (group: LightModeGroup.screen, label: 'Invert'),
  'torch_on': (group: LightModeGroup.screen, label: 'Torch on'),
  'torch_off': (group: LightModeGroup.screen, label: 'Torch off'),
  'set_clock_mode': (group: LightModeGroup.clock, label: 'Show the time'),
  'sync_time': (group: LightModeGroup.clock, label: 'Set the clock'),
  'set_time': (group: LightModeGroup.clock, label: 'Set the clock'),
  'set_system_time': (group: LightModeGroup.clock, label: 'Set the clock'),
  'set_timer': (group: LightModeGroup.clock, label: 'Timer'),
  'set_scheduler': (group: LightModeGroup.clock, label: 'Timer'),
  'set_countdown': (group: LightModeGroup.clock, label: 'Turn off after'),
};

/// Names too short to mean anything but beside the rest of their family.
const _familyRules = <String, _Rule>{
  'speed': (group: LightModeGroup.modes, label: 'Speed'),
  'music': (group: LightModeGroup.music, label: 'Music'),
  // The first is the light's own.
  'set_color_2': (group: LightModeGroup.modes, label: 'Second colour'),
  'color_b': (group: LightModeGroup.modes, label: 'Second colour'),
  'color_c': (group: LightModeGroup.modes, label: 'Third colour'),
};

/// Commands of one spec that covers several controllers start with the
/// controller's name, as the light's own commands do.
final _family = RegExp(r'^(sp\d+[a-z]*|direct|ledglow_v2)_');

String? _familyOf(String? command) =>
    command == null ? null : _family.firstMatch(command)?.group(1);

/// The modes of the LED device [spec] describes.
///
/// [shown] is the device's own entities, after narrowing to its model. What
/// one of them already draws is left to it, and so is a command that asks
/// first or is marked advanced, which has a warning to give.
///
/// [discovered] is the characteristics the device turned out to have, where
/// that is known.
List<LightMode> lightModesOf(
  DeviceSpecDto spec,
  Iterable<EntityDto> shown, {
  Set<String>? discovered,
}) {
  if (!shown.any((e) => e.platform == 'light' || e.platform == 'switch')) {
    return const [];
  }
  final bound = {
    for (final e in shown)
      for (final a in e.actions) (a.characteristicUuid, a.commandName),
  };
  final families = {
    for (final e in shown)
      for (final a in e.actions) ?_familyOf(a.commandName),
  };
  final out = <LightMode>[];
  for (final service in spec.services) {
    for (final char in service.characteristics) {
      if (discovered?.contains(normalizeUuid(char.uuid)) == false) continue;
      for (final command in char.commands) {
        final family = _familyOf(command.name);
        if (family != null && !families.contains(family)) continue;
        final name = family == null
            ? command.name
            : command.name.substring(family.length + 1);
        final rule =
            _rules[name] ?? (family == null ? null : _familyRules[name]);
        if (rule == null ||
            !command.isEncodable ||
            command.advanced ||
            command.askFirst != null ||
            bound.contains((char.uuid, command.name))) {
          continue;
        }
        final mode = _shape(spec, rule, name, service.uuid, char.uuid, command);
        if (mode != null) out.add(mode);
      }
    }
  }
  return out..sort((a, b) => a.group.index.compareTo(b.group.index));
}

LightMode? _shape(
  DeviceSpecDto spec,
  _Rule rule,
  String name,
  String serviceUuid,
  String charUuid,
  CommandDto command,
) {
  // Only what a person sets: the encoder fills the rest.
  final open = [
    for (final p in command.parameters)
      if (p.userSettable && p.default_ == null) p,
  ];
  final names = {for (final p in open) p.name};
  LightMode mode(
    LightModeShape shape, {
    String? picker,
    List<({double value, String label})> choices = const [],
    List<ParameterDto> sliders = const [],
  }) => LightMode(
    group: rule.group,
    shape: shape,
    label: rule.label,
    serviceUuid: serviceUuid,
    charUuid: charUuid,
    command: command,
    picker: picker,
    choices: choices,
    sliders: sliders,
  );

  // A slider that ran backwards would be worse than the plain command.
  if (names.any((n) => n.startsWith('six_minus'))) return null;
  if (open.isEmpty) {
    // One fixed sensitivity is not a control.
    return rule.label == 'Sensitivity' ? null : mode(LightModeShape.button);
  }

  if (rule.group == LightModeGroup.clock) {
    if (timerFields(command) != null) return mode(LightModeShape.timer);
    if (names.length == 2 && names.containsAll({'seconds', 'on'})) {
      return mode(LightModeShape.countdown);
    }
    if (rule.label == 'Turn off after' || rule.label == 'Timer') return null;
    final filled = phoneClockParams(command, DateTime(2026));
    final rest = [
      for (final p in open)
        if (!filled.containsKey(p.name)) p,
    ];
    if (rest.isEmpty) return mode(LightModeShape.clock);
    // A clock face has a style, and whether it shows the date.
    if (name != 'set_clock_mode' || rest.any((p) => !_bounded(p))) return null;
    return mode(LightModeShape.clock, sliders: rest);
  }

  final colored = colorModeParams(command, const Color(0xFFFFFFFF));
  if (names.contains('red') && names.every(colored.containsKey)) {
    return mode(LightModeShape.color);
  }
  if (names.length == 2 &&
      names.containsAll({'warm', 'cold'}) &&
      open.every(_bounded)) {
    return mode(LightModeShape.balance);
  }
  if (names.length == 3 &&
      names.containsAll({'shade_red', 'shade_green', 'shade_blue'})) {
    return mode(LightModeShape.kelvin);
  }
  if (names.length == 2 && names.containsAll({'kelvin_hi', 'kelvin_lo'})) {
    return mode(LightModeShape.kelvin);
  }
  // Govee's scene number is two bytes; its built-in scenes need only one.
  if (names.length == 2 && names.containsAll({'scene_lo', 'scene_hi'})) {
    return mode(
      LightModeShape.choice,
      picker: 'scene_lo',
      choices: _named(goveeSceneNames),
    );
  }

  if (open.any((p) => !_bounded(p))) return null;
  final picker =
      open.where((p) => p.allowed?.isNotEmpty ?? false).firstOrNull ??
      open.where((p) => _pickerNames.contains(p.name)).firstOrNull ??
      open.where((p) => p.labels?.isNotEmpty ?? false).firstOrNull;
  if (picker == null) return mode(LightModeShape.sliders, sliders: open);
  // "Mode 1" to "Mode 256" says nothing about what any of them does. An effect
  // is worth trying by number; how the screen moves is not.
  if (name == 'set_mode' &&
      picker.labels == null &&
      _namesFor(spec, name, [picker.min!.round(), picker.max!.round()]) ==
          null) {
    return null;
  }
  return mode(
    LightModeShape.choice,
    picker: picker.name,
    choices: _choices(spec, rule, name, picker),
    sliders: [
      for (final p in open)
        if (!identical(p, picker)) p,
    ],
  );
}

const _pickerNames = {
  'mode',
  'effect',
  'scene',
  'index',
  'image_id',
  'anim_id',
  'eq_code',
  'color_id',
  'flip',
  'state',
  'play',
  'inverted',
};

/// A control needs to know how far it goes, and that what it shows is what is
/// sent.
bool _bounded(ParameterDto p) =>
    (p.allowed?.isNotEmpty ?? false) ||
    p.min != null &&
        p.max != null &&
        p.max! > p.min! &&
        p.scale == null &&
        p.valueOffset == null;

List<({double value, String label})> _named(Map<int, String> names) => [
  for (final e in names.entries) (value: e.key.toDouble(), label: e.value),
];

List<({double value, String label})> _choices(
  DeviceSpecDto spec,
  _Rule rule,
  String command,
  ParameterDto p,
) {
  final values = p.allowed?.isNotEmpty ?? false
      ? [for (final v in p.allowed!) v.toInt()]
      : [for (var v = p.min!.round(); v <= p.max!.round(); v++) v];
  final labels = p.labels;
  if (labels != null && labels.length == values.length) {
    return [
      for (final (i, v) in values.indexed)
        (value: v.toDouble(), label: humanizeName(labels[i])),
    ];
  }
  if (values.length == 2 && values.first == 0 && values.last == 1) {
    return const [(value: 0, label: 'Off'), (value: 1, label: 'On')];
  }
  final names = _namesFor(spec, command, values);
  // Where the names are known they are the list: Govee's music modes skip a
  // number, and the numbers between 28 and 156 are not scenes.
  if (names != null) {
    return [
      for (final e in names.entries)
        if (values.contains(e.key)) (value: e.key.toDouble(), label: e.value),
    ];
  }
  // Counted from 1, whatever the wire counts from.
  return [
    for (final (i, v) in values.indexed)
      (value: v.toDouble(), label: '${rule.label} ${i + 1}'),
  ];
}

Map<int, String>? _namesFor(
  DeviceSpecDto spec,
  String command,
  List<int> values,
) {
  final (first, last) = (values.first, values.last);
  final maker = '${spec.manufacturer} ${spec.deviceName}'.toLowerCase();
  return switch (command) {
    'set_music_mode' when maker.contains('govee') =>
      first == 16 ? goveeMusicNames : goveeSegmentMusicNames,
    // 213 modes is the Lotus family's table and nobody else's.
    'set_animation' ||
    'set_effect_mode' when first == 0 && last == 212 => lotusModeNames,
    'set_scene' when first == 1 && last == 156 => lotusSceneNames,
    'set_mode' when maker.contains('shining mask') => shiningMaskModeNames,
    'set_effect'
        when maker.contains('philips hue') || maker.contains('signify') =>
      hueEffectNames,
    _ => null,
  };
}

/// Where a timer command keeps whether it turns on or off, and its days.
/// Null when [command] is not one.
({String onOff, String days})? timerFields(CommandDto command) {
  final names = {for (final p in command.parameters) p.name};
  if (!names.containsAll({'hours', 'minutes'})) return null;
  final onOff = ['on_off', 'timer_type', 'mode'].where(names.contains);
  final days = ['days', 'weekdays'].where(names.contains);
  if (onOff.isEmpty || days.isEmpty) return null;
  return (onOff: onOff.first, days: days.first);
}

/// The values of a timer: [weekdays] as Dart counts them, Monday 1. The day
/// flags run from Monday in the lowest bit, and the top bit is whether the
/// timer is set at all.
Map<String, double> timerParams(
  CommandDto command, {
  required int hour,
  required int minute,
  required bool turnsOn,
  required Set<int> weekdays,
  required bool enabled,
}) {
  final fields = timerFields(command)!;
  final days = weekdays.fold(0, (bits, day) => bits | 1 << (day - 1));
  return {
    'hours': hour.toDouble(),
    'minutes': minute.toDouble(),
    if (command.parameters.any((p) => p.name == 'seconds')) 'seconds': 0,
    fields.onOff: turnsOn ? 0 : 1,
    fields.days: (days | (enabled ? 0x80 : 0)).toDouble(),
  };
}

/// [color] as [command] takes it. A flag beside the colour says to use it.
Map<String, double> colorModeParams(CommandDto command, Color color) => {
  ...lightColorParams(color, command.parameters),
  for (final p in command.parameters)
    if (const {'flag', 'enable', 'enabled'}.contains(p.name)) p.name: 1,
};

/// [warmth] from 0 (cold) to 1 (warm) as the two channels of [command].
Map<String, double> balanceParams(CommandDto command, double warmth) => {
  for (final p in command.parameters)
    if (p.name == 'warm' || p.name == 'cold')
      p.name: ((p.name == 'warm' ? warmth : 1 - warmth) * p.max!)
          .roundToDouble(),
};

/// [kelvin] as [command] takes it: the number itself in two bytes, or the red,
/// green and blue to mix that white out of.
Map<String, double> kelvinParams(CommandDto command, double kelvin) {
  if (command.parameters.any((p) => p.name == 'kelvin_hi')) {
    final k = (kelvin / 100).round() * 100;
    return {
      'kelvin_hi': (k >> 8).toDouble(),
      'kelvin_lo': (k & 0xFF).toDouble(),
    };
  }
  final color = kelvinToColor(kelvin);
  return {
    'shade_red': color.r * 255,
    'shade_green': color.g * 255,
    'shade_blue': color.b * 255,
  };
}
