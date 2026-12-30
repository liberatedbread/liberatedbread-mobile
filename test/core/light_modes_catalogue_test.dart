// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Every mode control the app offers for the catalogue's own LED devices, sent
// through the real encoder. A control the encoder refuses is a dead one.
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/entity_action_params.dart';
import 'package:liberated_bread_mobile/core/light_color_params.dart';
import 'package:liberated_bread_mobile/core/light_modes.dart';
import 'package:liberated_bread_mobile/core/phone_clock_params.dart';
import 'package:liberated_bread_mobile/core/sound_analysis.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/phone_music_card.dart';

import '../helpers/host_rust_lib.dart';

const _devices = 'vendor/protocol-specs/device-specs/devices';

/// The least and the most each control can send.
List<Map<String, double>> _sends(LightMode mode) {
  final now = DateTime(2026, 12, 31, 23, 59, 58);
  Map<String, double> sliders(bool most) => {
    for (final p in mode.sliders) p.name: most ? p.max! : p.min!,
  };
  switch (mode.shape) {
    case LightModeShape.button:
      return [const {}];
    case LightModeShape.choice:
      return [
        for (final c in mode.choices)
          for (final most in [false, true])
            {
              ...sliders(most),
              mode.picker!: c.value,
              if (mode.picker == 'scene_lo') 'scene_hi': 0,
            },
      ];
    case LightModeShape.sliders:
      return [sliders(false), sliders(true)];
    case LightModeShape.balance:
      return [
        for (final w in [0.0, 0.5, 1.0]) balanceParams(mode.command, w),
      ];
    case LightModeShape.kelvin:
      return [
        kelvinParams(mode.command, 2700),
        kelvinParams(mode.command, 6500),
      ];
    case LightModeShape.color:
      return [
        for (final color in const [Color(0xFF000000), Color(0xFFFFFFFF)])
          colorModeParams(mode.command, color),
      ];
    case LightModeShape.clock:
      return [
        {...sliders(true), ...phoneClockParams(mode.command, now)},
      ];
    case LightModeShape.timer:
      return [
        for (final on in [true, false])
          timerParams(
            mode.command,
            hour: 23,
            minute: 59,
            turnsOn: on,
            weekdays: {1, 7},
            enabled: on,
          ),
      ];
    case LightModeShape.countdown:
      return [
        {'seconds': 900, 'on': 1},
        {'seconds': 0, 'on': 0},
      ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final codec = RealSpecCodec();
  useHostRustLib();

  Future<Map<String, (String, DeviceSpecDto)>> leds() async => {
    for (final file in Directory(_devices).listSync().whereType<File>())
      if (file.path.endsWith('.yaml'))
        if (file.readAsStringSync() case final yaml
            when RegExp(
              '^  category: "?(light|display)',
              multiLine: true,
            ).hasMatch(yaml))
          file.uri.pathSegments.last: (yaml, await codec.loadDeviceSpec(yaml)),
  };

  Future<Object?> refusal(
    String yaml,
    String charUuid,
    String command,
    Map<String, double> params,
  ) async {
    try {
      await codec.encodeCommandWrites(
        specYaml: yaml,
        charUuid: charUuid,
        commandName: command,
        params: params,
      );
      return null;
    } on Object catch (e) {
      return e;
    }
  }

  test('every mode control encodes, at both ends of its range', () async {
    if (skipUnlessRust()) return;
    final refused = <String>[];
    var offered = 0;
    for (final MapEntry(key: name, value: (yaml, spec))
        in (await leds()).entries) {
      for (final mode in lightModesOf(spec, spec.entities)) {
        offered++;
        printOnFailure('$name ${mode.command.name} ${mode.shape.name}');
        for (final params in _sends(mode)) {
          final e = await refusal(
            yaml,
            mode.charUuid,
            mode.command.name,
            params,
          );
          if (e != null) refused.add('$name ${mode.command.name} $params: $e');
        }
      }
    }
    expect(refused, isEmpty);
    expect(offered, greaterThan(0));
  });

  test('every light takes any colour, and the phone music mode', () async {
    if (skipUnlessRust()) return;
    final refused = <String>[];
    for (final MapEntry(key: name, value: (yaml, spec))
        in (await leds()).entries) {
      for (final hue in [0.0, 60.0, 120.0, 240.0, 300.0, 359.0]) {
        final color = HSVColor.fromAHSV(1, hue, 1, 1);
        for (final entity in spec.entities.where(
          (e) => e.platform == 'light',
        )) {
          final target = phoneMusicTarget(spec, [entity]);
          if (target == null) continue;
          final sound = SoundFrame(1, List.filled(soundBandCount, 1));
          final params = target.params(sound, color, 2);
          final e = await refusal(
            yaml,
            target.charUuid,
            target.command.name,
            params,
          );
          if (e != null) {
            refused.add('$name ${target.command.name} $params: $e');
          }
        }
      }
    }
    expect(refused, isEmpty);
  });

  test('a light that takes hue, or x and y, gets them from a swatch', () async {
    if (skipUnlessRust()) return;
    var checked = 0;
    for (final (_, spec) in (await leds()).values) {
      for (final entity in spec.entities) {
        for (final action in entity.actions) {
          if (action.role != 'set_color') continue;
          final wanted = action.userParams.contains('hue')
              ? const ['hue', 'saturation']
              : const ['x', 'y'];
          if (!action.userParams.contains(wanted.first)) continue;
          checked++;
          final parameters = [
            for (final s in spec.services)
              for (final c in s.characteristics)
                if (c.uuid == action.characteristicUuid)
                  for (final command in c.commands)
                    if (command.name == action.commandName)
                      ...command.parameters,
          ];
          expect(
            action
                .withFixed(
                  lightColorParams(const Color(0xFF00FF00), parameters),
                )
                .keys,
            containsAll(wanted),
            reason: spec.deviceName,
          );
        }
      }
    }
    if (checked == 0) markTestSkipped('no spec takes hue any more');
  });
}
