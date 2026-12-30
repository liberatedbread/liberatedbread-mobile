// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Which commands become named controls, and what is left where it was.
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/light_modes.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../helpers/spec_dtos.dart';

CommandDto _command(
  String name, {
  ParameterDto? parameter,
  List<ParameterDto>? parameters,
}) => CommandDto(
  name: name,
  description: name,
  parameters: parameters ?? [?parameter],
  isFixed: parameter == null && parameters == null,
  isEncodable: true,
  advanced: false,
);

ParameterDto _byte(
  String name, {
  double min = 0,
  double max = 255,
  List<String>? labels,
}) => ParameterDto(
  name: name,
  valueType: 'uint8',
  min: min,
  max: max,
  labels: labels,
  userSettable: true,
);

/// The modes of a light whose own card sends [bound].
List<LightMode> _modes(
  List<CommandDto> commands, {
  String bound = 'power',
  String maker = 'Acme',
  Set<String>? discovered,
}) {
  final light = EntityDto(
    name: 'Light',
    entityIndex: 0,
    platform: 'light',
    canNotify: false,
    hasFormat: false,
    onWhenNonzero: false,
    options: const [],
    variants: const [],
    actions: [
      EntityActionDto(
        role: 'turn_on',
        serviceUuid: 'svc',
        characteristicUuid: 'chr',
        commandName: bound,
        userParams: const [],
        fixedParams: const {},
      ),
    ],
  );
  return lightModesOf(
    testDeviceSpec(
      deviceName: 'Strip',
      manufacturer: maker,
      manufacturerStatus: 'active',
      entities: [light],
      services: [
        ServiceDto(
          uuid: 'svc',
          name: 'Control',
          characteristics: [
            CharacteristicDto(
              uuid: 'chr',
              name: 'Command',
              canRead: false,
              canWrite: true,
              canNotify: false,
              commands: commands,
              formatFields: const [],
            ),
          ],
        ),
      ],
    ),
    [light],
    discovered: discovered,
  );
}

void main() {
  test('a light with only steps gets its steps as buttons', () {
    final modes = _modes([
      for (final name in [
        'brightness_up',
        'brightness_down',
        'speed_up',
        'speed_down',
        'auto_cycle',
        // Nobody has seen a device answer these.
        'mode_up',
        'mode_down',
        'led_match',
      ])
        _command(name),
    ]);
    expect(modes.map((m) => m.label), [
      'Brighter',
      'Dimmer',
      'Faster',
      'Slower',
      'Go through all',
    ]);
    expect(modes.map((m) => m.shape), everyElement(LightModeShape.button));
  });

  test('playing and inverting are two-way choices, a gain is a slider', () {
    final modes = _modes([
      _command(
        'sp6xxe_effect_play',
        parameter: _byte('play', max: 1, labels: ['Pause', 'Play']),
      ),
      _command(
        'sp6xxe_set_audio_gain',
        parameter: _byte('gain', min: 1, max: 16),
      ),
      _command('invert_display', parameter: _byte('inverted', max: 1)),
    ], bound: 'sp6xxe_power');
    final byName = {for (final m in modes) m.command.name: m};
    expect(byName['sp6xxe_effect_play']!.choices.map((c) => c.label), [
      'Pause',
      'Play',
    ]);
    expect(byName['invert_display']!.choices.map((c) => c.label), [
      'Off',
      'On',
    ]);
    expect(byName['sp6xxe_set_audio_gain']!.shape, LightModeShape.sliders);
  });

  test("one controller's commands are not offered on another's", () {
    final commands = [
      _command('direct_set_speed', parameter: _byte('speed')),
      _command('ledglow_v2_speed', parameter: _byte('speed')),
      _command('ledglow_v2_music', parameter: _byte('value')),
    ];
    Iterable<String> offered(String bound) =>
        _modes(commands, bound: bound).map((m) => m.command.name);
    expect(offered('direct_power_on'), ['direct_set_speed']);
    expect(offered('ledglow_v2_power_on'), [
      'ledglow_v2_speed',
      'ledglow_v2_music',
    ]);
  });

  test('a bare "speed" or "music" is somebody else\'s command', () {
    expect(
      _modes([
        _command('speed', parameter: _byte('speed')),
        _command('music', parameter: _byte('value')),
      ]),
      isEmpty,
    );
  });

  test('a torch has both its buttons', () {
    expect(
      _modes([_command('torch_on'), _command('torch_off')]).map((m) => m.label),
      ['Torch on', 'Torch off'],
    );
  });

  test('a second colour is a colour, not three sliders', () {
    final rgb = [
      for (final n in const ['red', 'green', 'blue']) _byte(n),
    ];
    final modes = _modes([
      _command('set_foreground_color', parameters: [_byte('flag'), ...rgb]),
      _command('direct_set_color_2', parameters: rgb),
      // One frame of somebody's sound, sent many times a second.
      _command('set_music_color', parameters: rgb),
      _command('music_color', parameters: rgb),
    ], bound: 'direct_power_on');
    expect(modes.map((m) => (m.label, m.shape)), [
      ('Second colour', LightModeShape.color),
      ('Text colour', LightModeShape.color),
    ]);
    expect(colorModeParams(modes.last.command, const Color(0xFFFF8000)), {
      'flag': 1,
      'red': 255,
      'green': 128,
      'blue': 0,
    });
  });

  test('a Hue bulb has its effects by name', () {
    final modes = _modes([
      _command('set_effect', parameter: _byte('effect', max: 17)),
    ], maker: 'Signify');
    final choices = modes.single.choices;
    expect(choices, hasLength(13));
    expect(choices.first, (value: 0, label: 'None'));
    expect(choices[4], (value: 9, label: 'Sunrise'));
  });

  test('a mode with nowhere to go is not offered', () {
    final commands = [_command('torch_on')];
    expect(_modes(commands, discovered: {'chr'}), hasLength(1));
    expect(_modes(commands, discovered: {'other'}), isEmpty);
  });
}
