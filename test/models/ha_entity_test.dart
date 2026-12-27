// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ha_entity.dart';
import 'package:liberated_bread_mobile/widgets/ha_entity_card.dart';

HaEntityState _state(String id, String state, [Map<String, dynamic>? a]) =>
    HaEntityState(entityId: id, state: state, attributes: a ?? const {});

void main() {
  test('entities get their own room, or their device\'s', () {
    Map<String, dynamic> state(String id) => {
      'entity_id': id,
      'state': 'on',
      'attributes': <String, dynamic>{},
    };
    final entities = listHaEntities(
      states: [
        for (final id in [
          'light.own_room',
          'light.device_room',
          'light.yaml',
          'light.hidden',
          'switch.child_lock_setting',
          'lock.front_door',
          'sun.sun',
        ])
          state(id),
      ],
      registry: {
        'entities': [
          {'ei': 'light.own_room', 'ai': 'attic', 'di': 'd1'},
          {'ei': 'light.device_room', 'di': 'd1'},
          {'ei': 'light.hidden', 'hb': true},
          // Category 0 is a real category, not "none".
          {'ei': 'switch.child_lock_setting', 'ec': 0},
        ],
      },
      devices: [
        {'id': 'd1', 'area_id': 'bed'},
      ],
      areas: [
        {'area_id': 'bed', 'name': 'Bedroom'},
        {'area_id': 'attic', 'name': 'Attic'},
      ],
    );
    expect(
      {for (final e in entities) e.id: e.area},
      {
        'light.own_room': 'Attic',
        'light.device_room': 'Bedroom',
        'light.yaml': null,
      },
    );
  });

  test('an event adds, changes and removes, and leaves the rest alone', () {
    var states = applyEntityEvent(const {}, {
      'a': {
        'light.a': {
          's': 'on',
          'a': {'brightness': 10, 'effect': 'x'},
        },
        'light.b': {'s': 'off', 'a': <String, dynamic>{}},
      },
    });
    final b = states['light.b'];
    states = applyEntityEvent(states, {
      'c': {
        'light.a': {
          '+': {
            'a': {'brightness': 20},
          },
          '-': {
            'a': ['effect'],
          },
        },
        'light.never_heard_of': {
          '+': {'s': 'on'},
        },
      },
    });
    expect(states.keys, ['light.a', 'light.b']);
    expect(states['light.a']!.state, 'on');
    expect(states['light.a']!.attributes, {'brightness': 20});
    expect(states['light.b'], same(b));
    states = applyEntityEvent(states, {
      'r': ['light.a'],
    });
    expect(states.keys, ['light.b']);
  });

  test('a light dims by what it can do, not by being a light', () {
    bool dims(Object? modes) =>
        haLightDims(_state('light.x', 'on', {'supported_color_modes': modes}));
    expect(dims(['onoff']), isFalse);
    expect(dims(null), isFalse);
    expect(dims(['brightness']), isTrue);
    expect(dims(['hs', 'color_temp']), isTrue);
  });

  test('brightness is a percentage, and a lit bulb is never at 0', () {
    int? percent(Object? raw) =>
        haLightPercent(_state('light.x', 'on', {'brightness': raw}));
    expect(percent(255), 100);
    expect(percent(128), 50);
    expect(percent(1), 1);
    expect(percent(0), isNull);
    expect(percent(null), isNull);
  });

  test('buttons are pressed and scenes turned on', () {
    expect(haPressService('button.x'), 'button.press');
    expect(haPressService('input_button.x'), 'input_button.press');
    expect(haPressService('scene.x'), 'scene.turn_on');
  });

  test('states read as words', () {
    String text(String id, String state, [Map<String, dynamic>? a]) =>
        haStateText(_state(id, state, a));
    expect(text('light.x', 'on', {'brightness': 128}), 'On, 50%');
    expect(text('switch.x', 'off'), 'Off');
    expect(text('switch.x', 'unavailable'), 'Unavailable');
    expect(text('scene.x', '2026-12-27T10:00:00+00:00'), '');
    expect(
      text('sensor.t', '21.456666667', {'unit_of_measurement': '°C'}),
      '21.46 °C',
    );
    expect(text('sensor.t', '20.000'), '20');
    expect(text('sensor.version', '1.2.3456'), '1.2.3456');
    expect(text('binary_sensor.d', 'on', {'device_class': 'door'}), 'Open');
  });
}
