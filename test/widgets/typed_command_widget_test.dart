// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/decoded_value_widget.dart';
import 'package:liberated_bread_mobile/widgets/typed_command_widget.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/announcements.dart';

const _svc = '0000fff0-0000-1000-8000-00805f9b34fb';
const _char = '0000fff1-0000-1000-8000-00805f9b34fb';

const _charDto = CharacteristicDto(
  uuid: _char,
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'power_on',
      description: 'Turn the bulb on',
      parameters: [],
      isFixed: true,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
    ),
    CommandDto(
      name: 'set_brightness',
      description: 'Set brightness',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'brightness',
          valueType: 'uint8',
          min: 0,
          max: 100,
          userSettable: true,
        ),
      ],
    ),
  ],
  formatFields: [],
);

// A command whose parameter type has no numeric range; a slider would be a
// lie, so the widget must render an "unsupported" row instead.
const _stringParamChar = CharacteristicDto(
  uuid: _char,
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'set_label',
      description: 'Set the display label',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(name: 'label', valueType: 'string', userSettable: true),
      ],
    ),
  ],
  formatFields: [],
);

// A malformed spec — as might arrive from an untrusted remote pack — with an
// inverted parameter range (min > max) that would otherwise crash the Slider.
const _malformedChar = CharacteristicDto(
  uuid: _char,
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'set_level',
      description: 'Broken range',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'level',
          valueType: 'uint8',
          min: 200,
          max: 50,
          userSettable: true,
        ),
      ],
    ),
  ],
  formatFields: [],
);

// A command mirroring admore's set_tail_brightness: the device accepts only
// an enumerated set of values with human labels, plus a second free-range
// parameter to prove sliders and dropdowns coexist within one command.
// Not const: `allowed` crosses the FFI as flutter_rust_bridge's Int64List.
final _allowedChar = CharacteristicDto(
  uuid: _char,
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'set_tail_brightness',
      description: 'Set tail light brightness',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'value',
          valueType: 'int32',
          allowed: Int64List.fromList([0, 200, 400, 1000]),
          labels: const ['OFF', 'Low', 'Mid', 'High'],
          userSettable: true,
        ),
        const ParameterDto(
          name: 'speed',
          valueType: 'uint8',
          min: 0,
          max: 100,
          userSettable: true,
        ),
      ],
    ),
  ],
  formatFields: [],
);

// Parameters whose spec declares a `default:` — the seed the control must
// start at, instead of the bottom of the range / the first allowed value.
final _defaultedChar = CharacteristicDto(
  uuid: _char,
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'set_mode',
      description: 'Set mode and level',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'mode',
          valueType: 'int32',
          allowed: Int64List.fromList([0, 200, 400]),
          labels: const ['OFF', 'Low', 'Mid'],
          default_: 400,
          userSettable: false,
        ),
        const ParameterDto(
          name: 'level',
          valueType: 'uint8',
          min: 0,
          max: 100,
          default_: 42,
          userSettable: false,
        ),
      ],
    ),
  ],
  formatFields: [],
);

// Allowed values that arrive without usable labels: one parameter has no
// labels at all, the other has labels that cannot pair 1:1 with allowed
// (hand-built DTOs can bypass the Rust boundary that normally drops these).
// Both must render raw values rather than mispair or crash.
final _unlabeledAllowedChar = CharacteristicDto(
  uuid: _char,
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'set_level',
      description: 'No labels',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'level',
          valueType: 'uint16',
          allowed: Int64List.fromList([5, 10]),
          userSettable: true,
        ),
      ],
    ),
    CommandDto(
      name: 'set_mode',
      description: 'Mispaired labels',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'mode',
          valueType: 'uint8',
          allowed: Int64List.fromList([7, 9]),
          labels: const ['Only'],
          userSettable: true,
        ),
      ],
    ),
  ],
  formatFields: [],
);

// `allowed` on a bool is odd — a switch already enumerates both states, so
// the switch must win over the dropdown.
final _boolAllowedChar = CharacteristicDto(
  uuid: _char,
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'set_enabled',
      description: 'Bool with allowed',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'enabled',
          valueType: 'bool',
          allowed: Int64List.fromList([0, 1]),
          labels: const ['Off', 'On'],
          userSettable: true,
        ),
      ],
    ),
  ],
  formatFields: [],
);

// Mirrors KingSmith's WiLink set_speed: a caller-owned speed parameter with
// presentation metadata (raw counts at 0.1 km/h), plus a checksum byte the
// encoder computes — which must get neither a control nor a seeded value.
const _scaledAutoChar = CharacteristicDto(
  uuid: _char,
  name: 'Command write',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'set_speed',
      description: 'Set belt speed',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'speed',
          valueType: 'uint8',
          min: 0,
          max: 60,
          scale: 0.1,
          unit: 'km/h',
          userSettable: true,
        ),
        ParameterDto(
          name: 'checksum',
          valueType: 'uint8',
          auto: 'checksum',
          userSettable: false,
        ),
      ],
    ),
  ],
  formatFields: [],
);

// Mousr's `move`: three raw float32s the spec defaults to 0.0 and declares
// no range for, so each is a text field under "values the spec fills in".
// (The real command is advanced; that gate is beside the point here.)
const _defaultedFloatsChar = CharacteristicDto(
  uuid: _char,
  name: 'Command',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'move',
      description: 'Send a raw drive vector',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'speed',
          valueType: 'float32',
          default_: 0.0,
          userSettable: false,
        ),
        ParameterDto(
          name: 'hold',
          valueType: 'float32',
          default_: 0.0,
          userSettable: false,
        ),
        ParameterDto(
          name: 'angle',
          valueType: 'float32',
          default_: 0.0,
          userSettable: false,
        ),
      ],
    ),
  ],
  formatFields: [],
);

// An ordinary command beside two advanced ones — one with the spec's own
// reason text, one without, so the dialog's fallback wording is exercised.
// KingSmith flags its calibration toggle advanced for exactly this reason.
const _advancedChar = CharacteristicDto(
  uuid: _char,
  name: 'Command write',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'start_belt',
      description: 'Start the belt',
      parameters: [],
      isFixed: true,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
    ),
    CommandDto(
      name: 'calibration_mode',
      description: 'Calibration toggle',
      parameters: [],
      isFixed: true,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: true,
      advancedReason:
          'Calibration changes how command values map to real belt speed.',
    ),
    CommandDto(
      name: 'set_max_speed',
      description: 'Raise the speed ceiling',
      parameters: [],
      isFixed: true,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: true,
    ),
  ],
  formatFields: [],
);

// A float32 parameter with both bounds declared: a continuous quantity (an
// Orba-style pitch bend), not three integers to pick between.
const _boundedFloatChar = CharacteristicDto(
  uuid: _char,
  name: 'Command write',
  canRead: false,
  canWrite: true,
  canNotify: false,
  commands: [
    CommandDto(
      name: 'set_bend',
      description: 'Bend the pitch',
      isFixed: false,
      isEncodable: true,
      unsupportedEncoding: null,
      advanced: false,
      parameters: [
        ParameterDto(
          name: 'bend',
          valueType: 'float32',
          min: -1,
          max: 1,
          userSettable: true,
        ),
      ],
    ),
  ],
  formatFields: [],
);

Widget _wrap({
  required FakeBleService ble,
  required FakeSpecCodec codec,
  CharacteristicDto specChar = _charDto,
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(ble),
    specCodecProvider.overrideWithValue(codec),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: TypedCommandWidget(
          deviceId: 'd',
          serviceUuid: _svc,
          specYaml: 'yaml',
          specChar: specChar,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('fixed command encodes and writes, then shows Sent', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1, 1]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec));

    await tester.tap(find.widgetWithText(ElevatedButton, 'Power on'));
    await tester.pumpAndSettle();

    expect(
      codec.encodeCalls.where((c) => c.commandName == 'power_on').length,
      1,
    );
    expect(ble.writes.single.value, [1, 1]);
    expect(find.text('Sent'), findsOneWidget);
  });

  testWidgets('parameterized command sends the rounded slider value', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([2, 64]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec));

    // Move the slider to a fractional value; the UI rounds to an integer.
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(63.7);
    await tester.pump();
    expect(find.text('Brightness: 64'), findsOneWidget);

    // 'Send' is an ElevatedButton.icon (a private subtype), so tap its label.
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    final call = codec.encodeCalls.firstWhere(
      (c) => c.commandName == 'set_brightness',
    );
    expect(call.params['brightness'], 64.0);
    // Scoped to the service it is drawn under, which is where it is written.
    expect(call.serviceUuid, _svc);
    expect(ble.writes.single.value, [2, 64]);
  });

  /// The Send button of the one parameterised command on screen.
  ButtonStyleButton sendButton(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('Send'),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );

  testWidgets('an untouched slider says it is not the device\'s value, and '
      'cannot be sent', (tester) async {
    // "Brightness: 0" sat above a Status reading "Brightness: 80"; the card
    // cannot know the device's setting, so it must not pass off the bottom of
    // the range as one — nor send it: Send used to write that placeholder 0
    // (a volume, a belt speed) to the device on one tap.
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([2, 40]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec));
    final hint = find.byKey(const ValueKey('set-values-first'));
    expect(hint, findsOneWidget);
    expect(tester.widget<Text>(hint).data, startsWith('Choose Brightness '));
    // No number is shown as if it were a setting.
    expect(find.text('Brightness: not set'), findsOneWidget);
    expect(find.text('Brightness: 0'), findsNothing);
    expect(sendButton(tester).onPressed, isNull);

    await tester.tap(find.text('Send'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(codec.encodeCalls, isEmpty);
    expect(ble.writes, isEmpty);

    tester.widget<Slider>(find.byType(Slider)).onChanged!(40);
    await tester.pump();
    expect(hint, findsNothing);
    expect(find.text('Brightness: 40'), findsOneWidget);
    expect(sendButton(tester).onPressed, isNotNull);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.params['brightness'], 40.0);
  });

  testWidgets('touching a slider without moving it is still a choice', (
    tester,
  ) async {
    // Someone who wants the lowest value presses a thumb that is already
    // there. onChanged never fires for that, so the touch itself has to
    // count, or the minimum could never be sent at all.
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([2, 0]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec));
    expect(sendButton(tester).onPressed, isNull);

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(slider.value);
    await tester.pump();
    expect(find.byKey(const ValueKey('set-values-first')), findsNothing);
    expect(find.text('Brightness: 0'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.params['brightness'], 0.0);
    expect(ble.writes, hasLength(1));
  });

  testWidgets('a slider shows both ends of its range', (tester) async {
    await tester.pumpWidget(
      _wrap(ble: FakeBleService(), codec: FakeSpecCodec()),
    );
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(find.text('${slider.min.round()}'), findsOneWidget);
    expect(find.text('${slider.max.round()}'), findsOneWidget);
  });

  testWidgets('a scaled slider shows its range in the unit it is set in', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
        specChar: _scaledAutoChar,
      ),
    );
    expect(find.text('0.0 km/h'), findsOneWidget);
    expect(find.text('6.0 km/h'), findsOneWidget);
  });

  testWidgets('a slider tells a screen reader its name, value and unit', (
    tester,
  ) async {
    // The default read the thumb as a percentage of the range with no name:
    // "30 percent, adjustable", for a speed in km/h.
    await tester.pumpWidget(
      _wrap(
        ble: FakeBleService(),
        codec: FakeSpecCodec(),
        specChar: _scaledAutoChar,
      ),
    );
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.semanticFormatterCallback!(3.0), 'Speed 3.0 km/h');

    await tester.pumpWidget(
      _wrap(ble: FakeBleService(), codec: FakeSpecCodec()),
    );
    await tester.pump();
    expect(
      tester.widget<Slider>(find.byType(Slider)).semanticFormatterCallback!(64),
      'Brightness 64',
    );
  });

  testWidgets('the outcome of a send is announced', (tester) async {
    // The status line beside the button changes silently and focus stays on
    // the button, so a failed command sounded exactly like a sent one.
    final announced = captureAnnouncements(tester);

    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(_wrap(ble: FakeBleService(), codec: codec));
    await tester.tap(find.text('Power on').last);
    await tester.pumpAndSettle();
    expect(announced, ['Sent Power on']);

    announced.clear();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _wrap(
        ble: FakeBleService(),
        codec: FakeSpecCodec(encodeError: StateError('nope')),
      ),
    );
    await tester.tap(find.text('Power on').last);
    await tester.pumpAndSettle();
    expect(announced, ['The device did not accept that command.']);
  });

  testWidgets('a successful send re-reads the readings in the same service', (
    tester,
  ) async {
    const statusChar = CharacteristicDto(
      uuid: '0000fff2-0000-1000-8000-00805f9b34fb',
      name: 'Status',
      canRead: true,
      canWrite: false,
      canNotify: false,
      commands: [],
      formatFields: [],
    );
    final ble = FakeBleService(
      readValues: const {
        '0000fff2-0000-1000-8000-00805f9b34fb': [1, 80],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          specCodecProvider.overrideWithValue(
            FakeSpecCodec(encoded: Uint8List.fromList([1, 1])),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TypedCommandWidget(
                    deviceId: 'd',
                    serviceUuid: _svc,
                    specYaml: 'yaml',
                    specChar: _charDto,
                  ),
                  // The short spelling of the same service: the platform
                  // and the spec disagree on UUID form all the time.
                  DecodedValueWidget(
                    deviceId: 'd',
                    serviceUuid: 'fff0',
                    specYaml: 'yaml',
                    specChar: statusChar,
                    canRead: true,
                    canNotify: false,
                  ),
                  // Another service's reading has no reason to re-read.
                  DecodedValueWidget(
                    deviceId: 'd',
                    serviceUuid: '0000180f-0000-1000-8000-00805f9b34fb',
                    specYaml: 'yaml',
                    specChar: statusChar,
                    canRead: true,
                    canNotify: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(ble.reads, hasLength(2), reason: 'one initial read each');

    await tester.tap(find.widgetWithText(ElevatedButton, 'Power on'));
    await tester.pumpAndSettle();
    expect(ble.writes, hasLength(1));
    expect(ble.reads, hasLength(3), reason: 'only the same service re-reads');
  });

  testWidgets('renders a valid Slider for a malformed inverted range', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([3, 0]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _malformedChar),
    );

    // No assertion/throw during build, and the slider gets a well-ordered range.
    expect(tester.takeException(), isNull);
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min < slider.max, isTrue);
    expect(slider.value, inInclusiveRange(slider.min, slider.max));
  });

  testWidgets('string parameter gets an unsupported row, not a Slider', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _stringParamChar),
    );

    expect(find.byType(Slider), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(
      find.text('Label: this app cannot set this kind of value yet.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'allowed values render as a labeled dropdown, coexisting with a slider',
    (tester) async {
      final ble = FakeBleService();
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
      await tester.pumpWidget(
        _wrap(ble: ble, codec: codec, specChar: _allowedChar),
      );

      // The enumerated parameter gets a dropdown defaulting to the first
      // allowed value; the free-range parameter keeps its slider.
      expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);
      expect(find.text('OFF (0)'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);

      // Opening the menu shows every allowed value with its label.
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      for (final entry in ['Low (200)', 'Mid (400)', 'High (1000)']) {
        expect(find.text(entry), findsOneWidget);
      }
      // Close the menu again to leave the tree settled.
      await tester.tap(find.text('Low (200)'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a defaulted parameter gets no control and is never sent — the '
      'encoder fills it', (tester) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _defaultedChar),
    );

    // This command's every parameter is defaulted, so it has no blanks the
    // user owns and draws no inputs at all. It used to draw both, seeded at
    // their defaults, which invited the user to write over values the spec
    // had already answered — the same mistake as a "checksum" slider, one
    // field along. (The whole surface offered 150 of these across eight
    // shipped specs; SmartDawn's fixed "turn on" drew four.)
    expect(find.byType(Slider), findsNothing);
    expect(find.byType(DropdownButtonFormField<int>), findsNothing);
    expect(find.textContaining('Level'), findsNothing);
    expect(find.textContaining('Mid'), findsNothing);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    // And nothing crosses the FFI for them: the encoder resolves supplied
    // value, then the spec's default, so the bytes on the wire are the same
    // ones the seeded controls used to produce.
    final call = codec.encodeCalls.firstWhere(
      (c) => c.commandName == 'set_mode',
    );
    expect(call.params, isEmpty);
  });

  testWidgets('a defaulted parameter is one tap away, seeded where the spec '
      'put it', (tester) async {
    // Off the default surface, not gone. Most defaulted parameters are
    // protocol filler nobody should be handed, but some are the second axis of
    // a real command — the Urevo's incline beside its speed, the LIFX strip's
    // kelvin beside its colour — and this is the only place they can be set.
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _defaultedChar),
    );

    await tester.tap(find.text('2 more settings, filled in for you'));
    await tester.pumpAndSettle();

    // Seeded at the spec's own answer, so revealing one and sending without
    // touching it puts the same bytes on the wire as leaving it hidden.
    expect(tester.widget<Slider>(find.byType(Slider)).value, 42.0);
    expect(find.text('Mid (400)'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    final call = codec.encodeCalls.firstWhere(
      (c) => c.commandName == 'set_mode',
    );
    expect(call.params['level'], 42.0);
    expect(call.params['mode'], 400.0);
  });

  testWidgets('collapsing the defaults takes their values off the wire too', (
    tester,
  ) async {
    // Otherwise the label lies: it says the spec fills these in while an
    // edited value rides along with no control anywhere to see or undo it.
    // Collapsed, the encoder resolves each default itself, which puts exactly
    // the bytes on the wire the label promises.
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _defaultedChar),
    );

    await tester.tap(find.text('2 more settings, filled in for you'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide extra settings'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    final call = codec.encodeCalls.firstWhere(
      (c) => c.commandName == 'set_mode',
    );
    expect(call.params, isEmpty);
  });

  testWidgets('a cleared float folded away with the defaults does not block '
      'Send', (tester) async {
    // Reveal, clear Speed, hide: the encoder fills Speed in again, as the
    // folded label promises, yet Send refused with "Enter a finite number
    // for Speed" and no Speed field anywhere on screen.
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x30]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _defaultedFloatsChar),
    );

    await tester.tap(find.text('3 more settings, filled in for you'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Speed'), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide extra settings'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Enter a number'), findsNothing);
    expect(codec.encodeCalls.single.params, isEmpty);
    expect(ble.writes, hasLength(1));

    // Shown again, the field it left blank is the one that blocks. (The
    // status line, at least: its snackbar queues behind the "Sent" one.)
    await tester.tap(find.text('3 more settings, filled in for you'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a number for Speed.'), findsWidgets);
    expect(ble.writes, hasLength(1));
  });

  testWidgets(
    'selecting an allowed entry sends its value, not label or index',
    (tester) async {
      final ble = FakeBleService();
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([9, 232, 3]));
      await tester.pumpWidget(
        _wrap(ble: ble, codec: codec, specChar: _allowedChar),
      );

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('High (1000)'));
      await tester.pumpAndSettle();

      // The slider beside it has to be set before Send is offered; pressing
      // it where it sits chooses the value it shows.
      final speed = tester.widget<Slider>(find.byType(Slider));
      speed.onChangeStart!(speed.value);
      await tester.pump();

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();

      final call = codec.encodeCalls.firstWhere(
        (c) => c.commandName == 'set_tail_brightness',
      );
      // The wire value is the allowed value itself — 1000 — never the label
      // ("High") or the dropdown index (3).
      expect(call.params['value'], 1000.0);
      // The slider parameter sends the value it was left at.
      expect(call.params['speed'], 0.0);
      expect(ble.writes.single.value, [9, 232, 3]);
      expect(find.text('Sent'), findsOneWidget);
    },
  );

  testWidgets('allowed without usable labels falls back to raw values', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _unlabeledAllowedChar),
    );

    // Both enumerated parameters render dropdowns seeded with their first
    // allowed value, shown raw.
    expect(find.byType(DropdownButtonFormField<int>), findsNWidgets(2));
    expect(find.text('5'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);

    // The mispaired label must not attach to any value.
    await tester.tap(find.byType(DropdownButtonFormField<int>).last);
    await tester.pumpAndSettle();
    expect(find.text('9'), findsOneWidget);
    expect(find.textContaining('Only'), findsNothing);
    await tester.tap(find.text('9'));
    await tester.pumpAndSettle();
  });

  testWidgets('bool parameter keeps its switch even when allowed is declared', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _boolAllowedChar),
    );

    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<int>), findsNothing);
  });

  testWidgets('surfaces an error when encoding fails', (tester) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encodeError: StateError('bad param'));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec));

    await tester.tap(find.widgetWithText(ElevatedButton, 'Power on'));
    await tester.pumpAndSettle();

    expect(find.textContaining('did not accept that command'), findsWidgets);
    expect(find.textContaining('Bad state'), findsNothing);
    expect(find.textContaining('bad param'), findsNothing);
    expect(ble.writes, isEmpty);
  });

  testWidgets('an encoder-filled (auto) parameter gets no control and is '
      'never sent', (tester) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0xF7, 0xFD]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _scaledAutoChar),
    );

    // One slider (speed), no checksum control anywhere: offering one would
    // let the user write over a byte the protocol computes.
    expect(find.byType(Slider), findsOneWidget);
    expect(find.textContaining('Checksum'), findsNothing);

    final speed = tester.widget<Slider>(find.byType(Slider));
    speed.onChangeStart!(speed.value);
    await tester.pump();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    final call = codec.encodeCalls.firstWhere(
      (c) => c.commandName == 'set_speed',
    );
    // Only the caller-owned parameter crosses the FFI; the encoder fills the
    // checksum itself.
    expect(call.params.containsKey('checksum'), isFalse);
    expect(call.params.keys, ['speed']);
  });

  testWidgets('a bounded float32 parameter sends a fractional value', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([3]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _boundedFloatChar),
    );

    // -1..1 is a continuous range, not the three whole numbers in it.
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.divisions, isNull);
    expect(slider.min, -1);
    expect(slider.max, 1);
    slider.onChanged!(0.37);
    await tester.pump();
    expect(find.text('Bend: 0.37'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    final call = codec.encodeCalls.firstWhere(
      (c) => c.commandName == 'set_bend',
    );
    expect(call.params['bend'], closeTo(0.37, 1e-9));
  });

  testWidgets('a scaled parameter presents in decoded units and sends raw', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0xF7, 0xFD]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _scaledAutoChar),
    );

    // Raw range 0..60 at scale 0.1 presents as 0.0..6.0 km/h. Seeded at the
    // bottom of the range, which is not shown as a value until one is chosen.
    expect(find.text('Speed: not set'), findsOneWidget);
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, closeTo(0.0, 1e-9));
    expect(slider.max, closeTo(6.0, 1e-9));

    // The slider works in display space; 3.0 km/h is raw 30 on the wire.
    slider.onChanged!(3.0);
    await tester.pump();
    expect(find.text('Speed: 3.0 km/h'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    final call = codec.encodeCalls.firstWhere(
      (c) => c.commandName == 'set_speed',
    );
    expect(call.params['speed'], 30.0);
  });

  testWidgets('advanced commands stay collapsed until the section is opened', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _advancedChar),
    );

    // The ordinary command renders inline; both advanced ones are tucked
    // under the collapsed, warning-marked section rather than sitting between
    // the everyday controls.
    expect(find.text('Start belt'), findsWidgets);
    expect(find.text('Calibration mode'), findsNothing);
    expect(find.text('Set max speed'), findsNothing);
    expect(find.text('Advanced commands'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

    await tester.tap(find.text('Advanced commands'));
    await tester.pumpAndSettle();
    // Title and send button both carry the command's name.
    expect(find.text('Calibration mode'), findsWidgets);
    expect(
      find.widgetWithText(ElevatedButton, 'Calibration mode'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(ElevatedButton, 'Set max speed'),
      findsOneWidget,
    );
  });

  testWidgets('the first send of an advanced command confirms with the '
      'spec’s reason; cancel sends nothing', (tester) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _advancedChar),
    );

    await tester.tap(find.text('Advanced commands'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Calibration mode'));
    await tester.pumpAndSettle();

    // The dialog carries the spec's own reason — the warning that says
    // something — with a way back out.
    expect(
      find.text(
        'Calibration changes how command values map to real belt '
        'speed.',
      ),
      findsOneWidget,
    );
    expect(codec.encodeCalls, isEmpty);

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls, isEmpty);
    expect(ble.writes, isEmpty);

    // Confirming sends; a later send of the same command does not ask again.
    await tester.tap(find.widgetWithText(ElevatedButton, 'Calibration mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pumpAndSettle();
    expect(
      codec.encodeCalls.where((c) => c.commandName == 'calibration_mode'),
      hasLength(1),
    );
    expect(ble.writes.single.value, [1]);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Calibration mode'));
    await tester.pumpAndSettle();
    expect(
      codec.encodeCalls.where((c) => c.commandName == 'calibration_mode'),
      hasLength(2),
    );
  });

  testWidgets('two taps in one frame send a command once', (tester) async {
    // The button disables itself only from the next frame, while a tap fires
    // during pointer dispatch: both taps saw it enabled, and with the first
    // write still in flight the second encoded and wrote a second command.
    final gate = Completer<void>();
    final ble = FakeBleService(writeGate: gate.future);
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1, 1]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec));

    final button = find.widgetWithText(ElevatedButton, 'Power on');
    await tester.tap(button);
    await tester.tap(button);
    expect(
      codec.encodeCalls.where((c) => c.commandName == 'power_on'),
      hasLength(1),
    );

    gate.complete();
    await tester.pumpAndSettle();
    expect(ble.writes, hasLength(1));
    expect(find.text('Sent'), findsOneWidget);
  });

  testWidgets('two activations of an advanced command ask once and send once', (
    tester,
  ) async {
    // The confirmation dialog is an await before the button ever shows
    // "Sending...", so nothing held a second send back while it was up: two
    // activations stacked two dialogs, and confirming both sent twice.
    // Activated through semantics, as an accessibility tap is: a second
    // POINTER tap in the frame that pushes the dialog is absorbed by the
    // Navigator, but nothing absorbs an action sent to the button's node.
    final handle = tester.ensureSemantics();
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _advancedChar),
    );
    await tester.tap(find.text('Advanced commands'));
    await tester.pumpAndSettle();

    final button = find.semantics.byLabel('Calibration mode');
    tester.semantics.tap(button);
    tester.semantics.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Send'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      codec.encodeCalls.where((c) => c.commandName == 'calibration_mode'),
      hasLength(1),
    );
    expect(ble.writes, hasLength(1));
    handle.dispose();
  });

  testWidgets('an advanced command without a reason falls back to a generic '
      'warning', (tester) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(ble: ble, codec: codec, specChar: _advancedChar),
    );

    await tester.tap(find.text('Advanced commands'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Set max speed'));
    await tester.pumpAndSettle();

    expect(find.textContaining('outlast this app'), findsOneWidget);
    expect(codec.encodeCalls, isEmpty);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
  });

  // F-055: the description, status and unsupported-parameter lines used
  // Colors.grey/red/green literals, which fail contrast on the light surface
  // and ignore dark mode.
  testWidgets('description and status lines use theme roles, not literals', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        ble: FakeBleService(),
        codec: FakeSpecCodec(encoded: Uint8List.fromList([1, 1])),
      ),
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Power on'));
    await tester.pumpAndSettle();
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(
      tester.widget<Text>(find.text('Turn the bulb on')).style?.color,
      scheme.onSurfaceVariant,
    );
    expect(
      tester.widget<Text>(find.text('Sent')).style?.color,
      scheme.tertiary,
    );

    await tester.pumpWidget(
      _wrap(
        ble: FakeBleService(),
        codec: FakeSpecCodec(encodeError: StateError('bad param')),
      ),
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Power on'));
    await tester.pumpAndSettle();
    final status = find.descendant(
      of: find.byType(Card),
      matching: find.textContaining('did not accept that command'),
    );
    expect(tester.widget<Text>(status).style?.color, scheme.error);
  });

  group('choicesFor', () {
    test('a small unlabelled range is a choice, not a slider', () {
      // The catalogue writes a contiguous set as min/max now; a 0..3
      // orientation is four things to pick, as it was when it was a list.
      const orientation = ParameterDto(
        name: 'orientation',
        valueType: 'uint8',
        min: 0,
        max: 3,
        userSettable: true,
      );
      expect(choicesFor(orientation), [
        BigInt.zero,
        BigInt.one,
        BigInt.two,
        BigInt.from(3),
      ]);
    });

    test('a wide range, or a quantity, stays a slider', () {
      const brightness = ParameterDto(
        name: 'brightness',
        valueType: 'uint8',
        min: 0,
        max: 255,
        userSettable: true,
      );
      const speed = ParameterDto(
        name: 'speed',
        valueType: 'uint8',
        min: 0,
        max: 3,
        unit: 'km/h',
        userSettable: true,
      );
      expect(choicesFor(brightness), isNull);
      expect(choicesFor(speed), isNull);
    });
  });

  testWidgets('a command that starts something asks before every send', (
    tester,
  ) async {
    const heat = CharacteristicDto(
      uuid: _char,
      name: 'Command write',
      canRead: false,
      canWrite: true,
      canNotify: false,
      commands: [
        CommandDto(
          name: 'heat',
          description: 'Heat',
          parameters: [],
          isFixed: true,
          isEncodable: true,
          unsupportedEncoding: null,
          advanced: false,
          askFirst: AskFirstDto(
            message: 'It gets hot.',
            confirmLabel: 'Heat',
            params: [],
          ),
        ),
      ],
      formatFields: [],
    );
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(ble: ble, codec: FakeSpecCodec(), specChar: heat),
    );
    await tester.pumpAndSettle();
    final button = find.byType(ElevatedButton);

    for (var sent = 1; sent <= 2; sent++) {
      final press = tester.widget<ElevatedButton>(button).onPressed!;
      press();
      press();
      await tester.pumpAndSettle();
      expect(find.text('It gets hot.'), findsOneWidget);
      expect(ble.writes, hasLength(sent - 1));
      await tester.tap(find.widgetWithText(FilledButton, 'Heat'));
      await tester.pumpAndSettle();
      expect(ble.writes, hasLength(sent));
    }
  });

  testWidgets('a send of zeros that is no declared stop still asks', (
    tester,
  ) async {
    // As the Anova Mini's start_cooking, its setpoint and timer chosen as 0,
    // and its unit change, whose first choice is 0: a 0 is not a stop.
    const unit = ParameterDto(
      name: 'unit',
      valueType: 'uint8',
      min: 0,
      max: 1,
      userSettable: true,
    );
    const change = CharacteristicDto(
      uuid: _char,
      name: 'Command write',
      canRead: false,
      canWrite: true,
      canNotify: false,
      commands: [
        CommandDto(
          name: 'set_temperature_unit',
          description: 'Unit',
          parameters: [unit],
          isFixed: false,
          isEncodable: true,
          unsupportedEncoding: null,
          advanced: false,
          askFirst: AskFirstDto(
            message: 'Every temperature is then in the new unit.',
            confirmLabel: 'Change',
            params: [unit],
          ),
        ),
      ],
      formatFields: [],
    );
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec, specChar: change));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(
      find.text('Every temperature is then in the new unit.'),
      findsOneWidget,
    );
    expect(codec.encodeCalls, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Change'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.params, {'unit': 0.0});
  });

  testWidgets('what the question is answered with is what is sent', (
    tester,
  ) async {
    const setpoint = ParameterDto(
      name: 'setpoint',
      valueType: 'uint8',
      min: 0,
      max: 1,
      userSettable: true,
    );
    // Folded away on the card, so the question asks for it.
    const timer = ParameterDto(
      name: 'timer',
      valueType: 'uint32',
      min: 0,
      default_: 0,
      userSettable: false,
    );
    const start = CharacteristicDto(
      uuid: _char,
      name: 'Command write',
      canRead: false,
      canWrite: true,
      canNotify: false,
      commands: [
        CommandDto(
          name: 'start_cooking',
          description: 'Start',
          parameters: [setpoint, timer],
          isFixed: false,
          isEncodable: true,
          unsupportedEncoding: null,
          advanced: false,
          askFirst: AskFirstDto(
            message: 'This turns the heater on.',
            confirmLabel: 'Start heating',
            params: [setpoint, timer],
          ),
        ),
      ],
      formatFields: [],
    );
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec, specChar: start));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ask-timer')), '600');
    await tester.tap(find.widgetWithText(FilledButton, 'Start heating'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.params, {'setpoint': 0.0, 'timer': 600.0});
  });

  testWidgets('an invalid answer to the question is announced', (tester) async {
    const timer = ParameterDto(
      name: 'timer',
      valueType: 'uint32',
      min: 0,
      max: 1,
      userSettable: false,
    );
    const start = CharacteristicDto(
      uuid: _char,
      name: 'Command write',
      canRead: false,
      canWrite: true,
      canNotify: false,
      commands: [
        CommandDto(
          name: 'start_cooking',
          description: 'Start',
          parameters: [timer],
          isFixed: false,
          isEncodable: true,
          unsupportedEncoding: null,
          advanced: false,
          askFirst: AskFirstDto(
            message: 'This turns the heater on.',
            confirmLabel: 'Start heating',
            params: [timer],
          ),
        ),
      ],
      formatFields: [],
    );
    final said = captureAnnouncements(tester);
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec, specChar: start));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ask-timer')), '5');
    await tester.tap(find.widgetWithText(FilledButton, 'Start heating'));
    await tester.pumpAndSettle();

    expect(codec.encodeCalls, isEmpty);
    expect(said, ['Timer: From 0 to 1.']);
  });

  testWidgets('a send its handler declares a stop goes without the question', (
    tester,
  ) async {
    const mode = ParameterDto(
      name: 'mode',
      valueType: 'uint8',
      min: 0,
      max: 3,
      userSettable: true,
    );
    const run = CharacteristicDto(
      uuid: _char,
      name: 'Command write',
      canRead: false,
      canWrite: true,
      canNotify: false,
      commands: [
        CommandDto(
          name: 'run',
          description: 'Run',
          parameters: [mode],
          isFixed: false,
          isEncodable: true,
          unsupportedEncoding: null,
          advanced: false,
          askFirst: AskFirstDto(
            message: 'It starts.',
            confirmLabel: 'Run',
            params: [mode],
            stopWhen: {'mode': 0},
          ),
        ),
      ],
      formatFields: [],
    );
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec, specChar: run));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(find.text('It starts.'), findsNothing);
    expect(codec.encodeCalls.single.params, {'mode': 0.0});
  });

  testWidgets('a clock takes the time of the tap, in one tap', (tester) async {
    const setClock = CharacteristicDto(
      uuid: _char,
      name: 'Date time',
      canRead: false,
      canWrite: true,
      canNotify: false,
      commands: [
        CommandDto(
          name: 'set_clock',
          description: 'Set the clock',
          parameters: [
            ParameterDto(
              name: 'year',
              valueType: 'uint16',
              min: 2000,
              max: 2099,
              userSettable: true,
            ),
            ParameterDto(
              name: 'month',
              valueType: 'uint8',
              min: 1,
              max: 12,
              userSettable: true,
            ),
            ParameterDto(
              name: 'day',
              valueType: 'uint8',
              min: 1,
              max: 31,
              userSettable: true,
            ),
            ParameterDto(
              name: 'hour',
              valueType: 'uint8',
              min: 0,
              max: 23,
              userSettable: true,
            ),
            ParameterDto(
              name: 'minute',
              valueType: 'uint8',
              min: 0,
              max: 59,
              userSettable: true,
            ),
          ],
          isFixed: false,
          isEncodable: true,
          advanced: false,
        ),
      ],
      formatFields: [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    var now = DateTime(2026, 12, 30, 14, 5);
    await withClock(Clock(() => now), () async {
      await tester.pumpWidget(
        _wrap(ble: FakeBleService(), codec: codec, specChar: setClock),
      );
      expect(find.byType(Slider), findsNothing);
      now = DateTime(2026, 12, 30, 14, 6);
      await tester.tap(find.text("Set to this phone's time"));
      await tester.pumpAndSettle();
    });
    expect(codec.encodeCalls.single.params, {
      'year': 2026.0,
      'month': 12.0,
      'day': 30.0,
      'hour': 14.0,
      'minute': 6.0,
    });
    expect(find.text('Sent'), findsOneWidget);

    // And by hand, for a clock that is meant to be wrong.
    await tester.tap(find.text('Set by hand'));
    await tester.pumpAndSettle();
    expect(find.text('Year: 2026'), findsOneWidget);
    expect(find.text('Send'), findsOneWidget);
  });

  testWidgets('a command swapped in place starts from its own values', (
    tester,
  ) async {
    const first = CharacteristicDto(
      uuid: _char,
      name: 'Command',
      canRead: false,
      canWrite: true,
      canNotify: false,
      commands: [
        CommandDto(
          name: 'set_level',
          description: 'Set level',
          isFixed: false,
          isEncodable: true,
          unsupportedEncoding: null,
          advanced: false,
          parameters: [
            ParameterDto(
              name: 'level',
              valueType: 'uint8',
              min: 0,
              max: 100,
              userSettable: true,
            ),
          ],
        ),
      ],
      formatFields: [],
    );
    const second = CharacteristicDto(
      uuid: _char,
      name: 'Command',
      canRead: false,
      canWrite: true,
      canNotify: false,
      commands: [
        CommandDto(
          name: 'set_brightness',
          description: 'Set brightness',
          isFixed: false,
          isEncodable: true,
          unsupportedEncoding: null,
          advanced: false,
          parameters: [
            ParameterDto(
              name: 'brightness',
              valueType: 'uint8',
              min: 0,
              max: 100,
              userSettable: true,
            ),
          ],
        ),
      ],
      formatFields: [],
    );
    final ble = FakeBleService();
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(_wrap(ble: ble, codec: codec, specChar: first));
    tester.widget<Slider>(find.byType(Slider)).onChanged!(64);
    await tester.pump();
    expect(find.text('Level: 64'), findsOneWidget);

    await tester.pumpWidget(_wrap(ble: ble, codec: codec, specChar: second));
    await tester.pump();

    expect(find.text('Level: 64'), findsNothing);
    expect(find.text('Brightness: not set'), findsOneWidget);
    expect(sendButton(tester).enabled, isFalse);
  });
}
