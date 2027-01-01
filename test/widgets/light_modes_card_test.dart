// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/light_modes.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/sound_source.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/light_modes_card.dart';
import 'package:liberated_bread_mobile/widgets/phone_music_card.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/announcements.dart';

ParameterDto _p(
  String name, {
  double? min = 0,
  double? max = 255,
  List<String>? labels,
}) => ParameterDto(
  name: name,
  valueType: 'uint8',
  min: min,
  max: max,
  labels: labels,
  userSettable: true,
);

CommandDto _command(String name, [List<ParameterDto> parameters = const []]) =>
    CommandDto(
      name: name,
      description: name,
      parameters: parameters,
      isFixed: parameters.isEmpty,
      isEncodable: true,
      advanced: false,
    );

LightMode _mode(
  CommandDto command,
  LightModeShape shape, {
  LightModeGroup group = LightModeGroup.modes,
  String label = 'Scene',
  String? picker,
  List<({double value, String label})> choices = const [],
  List<ParameterDto> sliders = const [],
}) => LightMode(
  group: group,
  shape: shape,
  label: label,
  serviceUuid: 'svc',
  charUuid: 'chr',
  command: command,
  picker: picker,
  choices: choices,
  sliders: sliders,
);

class _FakeSound implements SoundSource {
  final controller = StreamController<Uint8List>();
  Object? refuse;
  int stops = 0;

  @override
  Future<Stream<Uint8List>> start() async {
    if (refuse != null) throw refuse!;
    return controller.stream;
  }

  @override
  Future<void> stop() async => stops++;

  void close() => unawaited(controller.close());
}

void main() {
  late FakeSpecCodec codec;
  late _FakeSound sound;

  setUp(() {
    codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    sound = _FakeSound();
    addTearDown(sound.close);
  });

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        bleServiceProvider.overrideWithValue(FakeBleService()),
        specCodecProvider.overrideWithValue(codec),
        soundSourceProvider.overrideWithValue(sound),
      ],
      child: MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );

  Widget card(List<LightMode> modes) =>
      LightModesCard(deviceId: 'AA', specYaml: 'yaml', modes: modes);

  testWidgets('step buttons sit side by side', (tester) async {
    await pump(
      tester,
      card([
        for (final (name, label) in [
          ('brightness_up', 'Brighter'),
          ('brightness_down', 'Dimmer'),
        ])
          _mode(_command(name), LightModeShape.button, label: label),
      ]),
    );
    expect(
      tester.getCenter(find.text('Brighter')).dy,
      tester.getCenter(find.text('Dimmer')).dy,
    );
    await tester.tap(find.text('Dimmer'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'brightness_down');
  });

  testWidgets('a scene goes by its name, with its other byte', (tester) async {
    await pump(
      tester,
      card([
        _mode(
          _command('set_scene', [_p('scene_lo'), _p('scene_hi')]),
          LightModeShape.choice,
          picker: 'scene_lo',
          choices: const [
            (value: 1, label: 'Sunset'),
            (value: 4, label: 'Movie'),
            (value: 9, label: 'Candlelight'),
          ],
        ),
      ]),
    );
    await tester.tap(find.byType(DropdownMenu<double>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Movie').last);
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.params, {'scene_lo': 4, 'scene_hi': 0});
  });

  testWidgets('the colour of the text comes from a swatch', (tester) async {
    await pump(
      tester,
      card([
        _mode(
          _command('set_foreground_color', [
            for (final n in const ['red', 'green', 'blue']) _p(n),
          ]),
          LightModeShape.color,
          label: 'Text colour',
        ),
      ]),
    );
    expect(find.text('Text colour'), findsOneWidget);
    expect(find.text('Any colour'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Red'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.params, {
      'red': 255,
      'green': 0,
      'blue': 0,
    });
  });

  testWidgets('a sensitivity waits for a music mode to go with it', (
    tester,
  ) async {
    final sensitivity = _p('sensitivity', max: 100);
    await pump(
      tester,
      card([
        _mode(
          _command('set_music_mode', [_p('effect'), sensitivity]),
          LightModeShape.choice,
          picker: 'effect',
          choices: const [
            (value: 16, label: 'Energy'),
            (value: 17, label: 'Rhythm'),
          ],
          sliders: [sensitivity],
        ),
      ]),
    );
    await tester.tap(find.byType(Slider));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls, isEmpty);
    await tester.tap(find.text('Rhythm'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.params, {'effect': 17, 'sensitivity': 50});
  });

  testWidgets('a timer sets the clock first', (tester) async {
    await pump(
      tester,
      card([
        _mode(
          _command('sync_time', [_p('hours'), _p('minutes')]),
          LightModeShape.clock,
          group: LightModeGroup.clock,
        ),
        _mode(
          _command('set_timer', [
            _p('hours'),
            _p('minutes'),
            _p('timer_type'),
            _p('days'),
          ]),
          LightModeShape.timer,
          group: LightModeGroup.clock,
        ),
      ]),
    );
    await tester.tap(find.text('Clock and timers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sun'));
    await tester.tap(find.text('Set timer'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.map((c) => c.commandName), [
      'sync_time',
      'set_timer',
    ]);
    // Off at 22:00, every day but Sunday, with the top bit saying it is set.
    expect(codec.encodeCalls.last.params, {
      'hours': 22,
      'minutes': 0,
      'timer_type': 1,
      'days': 0x80 | 0x3F,
    });
  });

  testWidgets('a refused mode says so', (tester) async {
    final said = captureAnnouncements(tester);
    codec = FakeSpecCodec(encodeError: StateError('no'));
    await pump(
      tester,
      card([_mode(_command('mirror_display'), LightModeShape.button)]),
    );
    await tester.tap(find.text('Scene'));
    await tester.pumpAndSettle();
    expect(find.textContaining('did not accept'), findsOneWidget);
    expect(said, hasLength(1));
    expect(said.single, contains('did not accept'));
  });

  testWidgets('a spec swap forgets what was picked for the old one', (
    tester,
  ) async {
    LightMode choice(String first, String second) => _mode(
      _command('set_scene', [_p('scene_lo'), _p('scene_hi')]),
      LightModeShape.choice,
      picker: 'scene_lo',
      choices: [(value: 1, label: first), (value: 2, label: second)],
    );
    await pump(tester, card([choice('Sunset', 'Movie')]));
    await tester.tap(find.text('Sunset'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Sunset'))
          .selected,
      isTrue,
    );

    // Same command key, different choices: the old pick is not this spec's.
    await pump(
      tester,
      LightModesCard(
        deviceId: 'AA',
        specYaml: 'other',
        modes: [choice('New', 'Other')],
      ),
    );
    await tester.pumpAndSettle();
    final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip));
    expect(chips.where((chip) => chip.selected), isEmpty);
  });

  group('music by the phone', () {
    final target = PhoneMusicTarget(
      serviceUuid: 'svc',
      charUuid: 'chr',
      command: _command('set_color', [_p('red'), _p('green'), _p('blue')]),
    );
    Widget music() =>
        PhoneMusicCard(deviceId: 'AA', specYaml: 'yaml', target: target);
    final loud = Uint8List.fromList([
      for (var i = 0; i < 2048; i++)
        i.isEven
            ? 0
            : (i ~/ 40).isEven
            ? 60
            : 196,
    ]);

    testWidgets('sound moves the light, and Off lets go of the microphone', (
      tester,
    ) async {
      await pump(tester, music());
      expect(codec.encodeCalls, isEmpty);
      await tester.tap(find.byType(Switch));
      await tester.pump();
      sound.controller.add(loud);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(codec.encodeCalls, hasLength(1));
      expect(codec.encodeCalls.single.params.keys, ['red', 'green', 'blue']);

      await tester.tap(find.byType(Switch));
      await tester.pump(const Duration(milliseconds: 200));
      expect(sound.stops, 1);
      expect(sound.controller.hasListener, isFalse);
    });

    testWidgets('a burst of sound does not become a queue of writes', (
      tester,
    ) async {
      await pump(tester, music());
      await tester.tap(find.byType(Switch));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        sound.controller.add(loud);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(codec.encodeCalls.length, lessThanOrEqualTo(2));
      await tester.tap(find.byType(Switch));
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('the background is no place to listen from', (tester) async {
      await pump(tester, music());
      await tester.tap(find.byType(Switch));
      await tester.pump();
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(sound.stops, greaterThan(0));
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });

    testWidgets('a refused microphone says why', (tester) async {
      final said = captureAnnouncements(tester);
      sound.refuse = const MicrophoneException('Not allowed.');
      await pump(tester, music());
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Not allowed.'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(said, ['Not allowed.']);
    });

    testWidgets('a different target stops listening and starts off', (
      tester,
    ) async {
      await pump(tester, music());
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(sound.controller.hasListener, isTrue);

      await pump(
        tester,
        PhoneMusicCard(
          deviceId: 'AA',
          specYaml: 'yaml',
          target: PhoneMusicTarget(
            serviceUuid: 'svc',
            charUuid: 'other',
            command: _command('set_color', [
              _p('red'),
              _p('green'),
              _p('blue'),
            ]),
          ),
        ),
      );
      await tester.pump();
      expect(sound.stops, greaterThan(0));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });
  });
}
