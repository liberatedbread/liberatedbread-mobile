// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/color_names.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/decoded_value_widget.dart';
import 'package:liberated_bread_mobile/widgets/filter_menu.dart';
import 'package:liberated_bread_mobile/widgets/light_control_card.dart';
import 'package:liberated_bread_mobile/widgets/light_swatches.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/announcements.dart';
import '../helpers/surface.dart';
import '../helpers/spec_dtos.dart';

const _cmdChar = '0000fff3-0000-1000-8000-00805f9b34fb';
const _cmdService = '0000fff0-0000-1000-8000-00805f9b34fb';
const _stateChar = '0000fff2-0000-1000-8000-00805f9b34fb';

EntityActionDto _action(
  String role,
  String command, {
  List<String> userParams = const [],
  double? min,
  double? max,
}) => EntityActionDto(
  fixedParams: const {},
  role: role,
  serviceUuid: _cmdService,
  characteristicUuid: _cmdChar,
  commandName: command,
  userParams: userParams,
  min: min,
  max: max,
);

/// elk-bledom's resolved shape: brightness (bounded 0..100) and color, no
/// power.
EntityDto _stripEntity() => EntityDto(
  options: const [],
  name: 'LED Strip',
  platform: 'light',
  canNotify: false,
  hasFormat: false,
  onWhenNonzero: false,
  actions: [
    _action(
      'set_brightness',
      'set_brightness',
      userParams: const ['brightness'],
      min: 0,
      max: 100,
    ),
    _action(
      'set_color',
      'set_rgb_color',
      userParams: const ['red', 'green', 'blue'],
    ),
  ],
  variants: const [],
);

/// A spec whose `set_brightness` parameter declares [unit] (or none), bound
/// where [_stripEntity]'s actions point.
DeviceSpecDto _specWithBrightnessUnit(
  String? unit, {
  double? scale,
}) => testDeviceSpec(
  deviceName: 'Strip',
  manufacturer: 'Test Co',
  manufacturerStatus: 'abandoned',
  serviceUuids: const [_cmdService],
  defaultPort: null,
  services: [
    ServiceDto(
      // Upper-case: the lookup folds, as the discovered spelling may differ.
      uuid: _cmdService.toUpperCase(),
      name: 'Control',
      characteristics: [
        CharacteristicDto(
          uuid: _cmdChar,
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
                  unit: unit,
                  scale: scale,
                  userSettable: true,
                ),
              ],
            ),
          ],
          formatFields: const [],
        ),
      ],
    ),
  ],
);

/// A spec with one command, bound where [_action] points.
DeviceSpecDto _specWithCommand(String name, List<ParameterDto> parameters) =>
    _specWithCommands({name: parameters});

/// A spec with these commands and their parameters.
DeviceSpecDto _specWithCommands(Map<String, List<ParameterDto>> commands) {
  final base = _specWithBrightnessUnit(null);
  final service = base.services.single;
  final char = service.characteristics.single;
  return testDeviceSpec(
    deviceName: 'Light',
    manufacturer: 'Test Co',
    manufacturerStatus: 'abandoned',
    serviceUuids: const [_cmdService],
    defaultPort: null,
    services: [
      ServiceDto(
        uuid: service.uuid,
        name: service.name,
        characteristics: [
          CharacteristicDto(
            uuid: char.uuid,
            name: char.name,
            canRead: false,
            canWrite: true,
            canNotify: false,
            commands: [
              for (final MapEntry(key: name, value: parameters)
                  in commands.entries)
                CommandDto(
                  name: name,
                  description: name,
                  isFixed: false,
                  isEncodable: true,
                  unsupportedEncoding: null,
                  advanced: false,
                  parameters: parameters,
                ),
            ],
            formatFields: const [],
          ),
        ],
      ),
    ],
  );
}

Widget _wrap(
  EntityDto entity, {
  required FakeSpecCodec codec,
  required FakeBleService ble,
  String? stateServiceUuid,
  DeviceSpecDto? spec,
  Set<String>? discovered,
  double textScale = 1,
  bool enclosed = false,
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(ble),
    specCodecProvider.overrideWithValue(codec),
  ],
  child: MaterialApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Semantics(
              // As a list item or another card would: the enclosing node
              // that loose annotations inside the card merge into.
              container: enclosed,
              child: LightControlCard(
                deviceId: 'd',
                stateServiceUuid: stateServiceUuid,
                entity: entity,
                specYaml: 'y',
                spec: spec,
                discovered: discovered,
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('renders only the controls whose roles resolved', (tester) async {
    final codec = FakeSpecCodec();
    await tester.pumpWidget(
      _wrap(_stripEntity(), codec: codec, ble: FakeBleService()),
    );
    await tester.pumpAndSettle();

    // No power action resolved (elk's on/off byte is ambiguous), so no
    // toggle and no On/Off buttons — but brightness and color are live.
    expect(find.byType(Switch), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'On'), findsNothing);
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('tapping a swatch sends the color command with RGB params', (
    tester,
  ) async {
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1, 2, 3]));
    final ble = FakeBleService();
    await tester.pumpWidget(_wrap(_stripEntity(), codec: codec, ble: ble));
    await tester.pumpAndSettle();

    // The third swatch is pure red (after white and warm white).
    final swatches = find.byWidgetPredicate(
      (w) => w is InkWell && w.borderRadius == BorderRadius.circular(24),
    );
    await tester.tap(swatches.at(2));
    await tester.pumpAndSettle();

    expect(codec.encodeCalls, hasLength(1));
    final call = codec.encodeCalls.single;
    expect(call.commandName, 'set_rgb_color');
    // Scoped to the write's service, not whichever twin UUID comes first.
    expect(call.serviceUuid, _cmdService);
    expect(call.params['red'], 255.0);
    expect(call.params['green'], 0.0);
    expect(call.params['blue'], 0.0);
    expect(ble.writes.single.value, [1, 2, 3]);
  });

  testWidgets('the brightness slider honors the spec bounds and sends on '
      'release', (tester) async {
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([9]));
    final ble = FakeBleService();
    await tester.pumpWidget(_wrap(_stripEntity(), codec: codec, ble: ble));
    await tester.pumpAndSettle();

    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.max, 100, reason: 'elk-bledom tops out at 100, not 255');

    await tester.drag(find.byType(Slider), const Offset(-400, 0));
    await tester.pumpAndSettle();

    expect(codec.encodeCalls, hasLength(1));
    final call = codec.encodeCalls.single;
    expect(call.commandName, 'set_brightness');
    expect(call.params.containsKey('brightness'), isTrue);
    expect(ble.writes, hasLength(1));
  });

  testWidgets('the brightness figure carries the unit the spec declares, and '
      'none it does not', (tester) async {
    // It used to be guessed from the bounds: 0..100 read as "%", so
    // elk-bledom's unitless brightness said "100%" here while its typed
    // command card said a bare 100. Fails on the bounds guess: the
    // unitless 0..100 spec below showed "100%".
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: FakeSpecCodec(),
        ble: FakeBleService(),
        spec: _specWithBrightnessUnit(null),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('100'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);

    // yeelight-cube-lamp declares `unit: "%"`; spelled as the typed card
    // spells it.
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: FakeSpecCodec(),
        ble: FakeBleService(),
        spec: _specWithBrightnessUnit('%'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);

    // A `percent` spelling goes through the same display table.
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: FakeSpecCodec(),
        ble: FakeBleService(),
        spec: _specWithBrightnessUnit('percent'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
  });

  testWidgets('a scaled brightness shows no unit beside its raw value', (
    tester,
  ) async {
    // The unit names raw * scale, and the slider shows the raw value it
    // sends: a 0..100 raw at scale 0.5 said "100 %" for what is 50 %. Fails
    // on the old card, which labelled the raw number with the unit.
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: FakeSpecCodec(),
        ble: FakeBleService(),
        spec: _specWithBrightnessUnit('%', scale: 0.5),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('100'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('a brightness sent from the card re-reads the Status in the '
      'same service', (tester) async {
    // The light's own service folds under this card, so its Status reading
    // stayed on its first read after a send from here — only the typed
    // command card bumped the re-read. Fails on the old card: one read.
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([9]));
    final ble = FakeBleService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          specCodecProvider.overrideWithValue(codec),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  LightControlCard(
                    deviceId: 'd',
                    stateServiceUuid: null,
                    entity: _stripEntity(),
                    specYaml: 'y',
                  ),
                  const DecodedValueWidget(
                    deviceId: 'd',
                    // Spelled differently from the action's UUID: the key
                    // folds, so the reader and writer still agree.
                    serviceUuid: '0000FFF0-0000-1000-8000-00805F9B34FB',
                    specYaml: 'y',
                    specChar: CharacteristicDto(
                      uuid: _stateChar,
                      name: 'Status',
                      canRead: true,
                      canWrite: false,
                      canNotify: false,
                      commands: [],
                      formatFields: [],
                    ),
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
    int statusReads() =>
        ble.reads.where((r) => r.charUuid == _stateChar).length;
    expect(statusReads(), 1);

    await tester.drag(find.byType(Slider), const Offset(-400, 0));
    await tester.pumpAndSettle();

    expect(ble.writes, hasLength(1));
    expect(statusReads(), 2);
  });

  testWidgets(
    'brightness riding the color command stages until a color is known',
    (tester) async {
      // ember's LED: no dedicated brightness command; set_led_color carries
      // brightness. Committing the slider before any color is known must NOT
      // invent a color to send.
      final entity = EntityDto(
        options: const [],
        name: 'LED',
        platform: 'light',
        canNotify: false,
        hasFormat: false,
        onWhenNonzero: false,
        actions: [
          _action(
            'set_color',
            'set_led_color',
            userParams: const ['red', 'green', 'blue', 'brightness'],
          ),
        ],
        variants: const [],
      );
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([0]));
      final ble = FakeBleService();
      await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
      await tester.pumpAndSettle();

      expect(
        find.byType(Slider),
        findsOneWidget,
        reason: 'the color command carries brightness, so the slider shows',
      );

      await tester.drag(find.byType(Slider), const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(
        codec.encodeCalls,
        isEmpty,
        reason: 'no color known yet — nothing safe to send',
      );

      final swatches = find.byWidgetPredicate(
        (w) => w is InkWell && w.borderRadius == BorderRadius.circular(24),
      );
      await tester.tap(swatches.at(2));
      await tester.pumpAndSettle();
      expect(codec.encodeCalls, hasLength(1));
      expect(codec.encodeCalls.single.params.containsKey('brightness'), isTrue);

      await tester.drag(find.byType(Slider), const Offset(100, 0));
      await tester.pumpAndSettle();
      expect(
        codec.encodeCalls,
        hasLength(2),
        reason: 'with a color known, brightness commits re-send the color',
      );
      expect(codec.encodeCalls.last.commandName, 'set_led_color');
    },
  );

  testWidgets('unknown power offers explicit choices before showing a switch', (
    tester,
  ) async {
    final entity = EntityDto(
      options: const [],
      name: 'Bulb',
      platform: 'light',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('turn_on', 'power_on'),
        _action('turn_off', 'power_off'),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0xCC]));
    final ble = FakeBleService();
    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.pumpAndSettle();

    expect(find.text('State unknown'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'On'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Off'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'On'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'power_on');
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    // The switch now shows this card's own last command, and the line
    // beside it says so: a write-only light used to read "Ready" here.
    expect(find.text('On (sent)'), findsOneWidget);
    expect(find.text('State unknown'), findsNothing);

    await tester.pumpWidget(
      KeyedSubtree(
        key: UniqueKey(),
        child: _wrap(entity, codec: codec, ble: ble),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Off'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls, hasLength(2));
    expect(codec.encodeCalls.last.commandName, 'power_off');
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('swatches keep 48 px targets and send the intended colour', (
    tester,
  ) async {
    useSurface(tester, const Size(320, 800));
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1, 2, 3]));
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: codec,
        ble: FakeBleService(),
        textScale: 1.3,
      ),
    );
    await tester.pumpAndSettle();

    final swatches = find.byType(SwatchButton);
    expect(tester.getSize(swatches.first), const Size(48, 48));
    await tester.tap(swatches.at(2));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'set_rgb_color');
    expect(codec.encodeCalls.single.params['red'], 255.0);
    expect(codec.encodeCalls.single.params['green'], 0.0);
    expect(codec.encodeCalls.single.params['blue'], 0.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('seeds control positions from decoded device state', (
    tester,
  ) async {
    // example-bulb's shape: readable power/brightness/color. The card must
    // open showing what the device reports, not defaults.
    final entity = EntityDto(
      options: const [],
      name: 'Bulb',
      platform: 'light',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      isOnField: 'power_state',
      brightnessField: 'brightness',
      colorRedField: 'red',
      colorGreenField: 'green',
      colorBlueField: 'blue',
      onWhenNonzero: false,
      actions: [
        _action('turn_on', 'power_on'),
        _action('turn_off', 'power_off'),
        _action(
          'set_brightness',
          'set_brightness',
          userParams: const ['brightness'],
          min: 0,
          max: 255,
        ),
        _action(
          'set_color',
          'set_color',
          userParams: const ['red', 'green', 'blue'],
        ),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'power_state',
          valueType: 'bool',
          display: 'on',
          boolValue: true,
        ),
        DecodedValueDto(
          name: 'brightness',
          valueType: 'uint',
          display: '80',
          uintValue: 80,
          rawNumber: 80.0,
          decodedNumber: 80.0,
          decodedText: '80',
          decimals: 0,
        ),
        DecodedValueDto(
          name: 'red',
          valueType: 'uint',
          display: '255',
          uintValue: 255,
          rawNumber: 255.0,
          decodedNumber: 255.0,
          decodedText: '255',
          decimals: 0,
        ),
        DecodedValueDto(
          name: 'green',
          valueType: 'uint',
          display: '0',
          uintValue: 0,
          rawNumber: 0.0,
          decodedNumber: 0.0,
          decodedText: '0',
          decimals: 0,
        ),
        DecodedValueDto(
          name: 'blue',
          valueType: 'uint',
          display: '0',
          uintValue: 0,
          rawNumber: 0.0,
          decodedNumber: 0.0,
          decodedText: '0',
          decimals: 0,
        ),
      ],
    );
    final ble = FakeBleService(
      readValues: const {
        _stateChar: [1, 80, 255, 0, 0],
      },
    );

    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: 's'),
    );
    await tester.pumpAndSettle();

    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 80);
    expect(find.text('On'), findsOneWidget);
    // The reported colour is marked on the swatch row: red, and only red.
    final selected = tester
        .widgetList<SwatchButton>(find.byType(SwatchButton))
        .where((s) => s.selected)
        .toList();
    expect(selected.single.color, const Color(0xFFFF0000));
  });
  testWidgets(
    'a parameter the card has no value for is omitted, never zeroed',
    (tester) async {
      // A spec naming its knob something this card does not know (`warmth`)
      // used to get 0.0 written to the hardware — a real value nobody chose,
      // sent silently while the card looked like it had worked. Omitting it
      // hands the choice to the encoder: the spec's own default, or a visible
      // ParameterMissing.
      final entity = EntityDto(
        options: const [],
        name: 'Tunable Strip',
        platform: 'light',
        canNotify: false,
        hasFormat: false,
        onWhenNonzero: false,
        actions: [
          _action(
            'set_color',
            'set_rgb_color',
            userParams: const ['red', 'green', 'blue', 'warmth'],
          ),
        ],
        variants: const [],
      );
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
      await tester.pumpWidget(
        _wrap(entity, codec: codec, ble: FakeBleService()),
      );
      await tester.pumpAndSettle();

      final swatches = find.byWidgetPredicate(
        (w) => w is InkWell && w.borderRadius == BorderRadius.circular(24),
      );
      await tester.tap(swatches.at(2));
      await tester.pumpAndSettle();

      final sent = codec.encodeCalls.single.params;
      expect(sent.keys, containsAll(<String>['red', 'green', 'blue']));
      expect(
        sent.containsKey('warmth'),
        isFalse,
        reason: 'an unknown parameter must not be sent as 0',
      );
    },
  );

  testWidgets('the power switch carries the light\'s name, and the title is '
      'a heading', (tester) async {
    final handle = tester.ensureSemantics();
    final entity = EntityDto(
      options: const [],
      name: 'Bulb',
      platform: 'light',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('turn_on', 'power_on'),
        _action('turn_off', 'power_off'),
      ],
      variants: const [],
    );
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encoded: Uint8List.fromList([1])),
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'On'));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.byType(Switch)),
      isSemantics(label: 'Bulb', hasToggledState: true, isToggled: true),
    );
    expect(tester.getSemantics(find.text('Bulb')), isSemantics(isHeader: true));
    handle.dispose();
  });

  testWidgets('inside an enclosing node the switch and the 16 swatches are '
      'separate controls', (tester) async {
    final handle = tester.ensureSemantics();
    final entity = EntityDto(
      options: const [],
      name: 'Bulb',
      platform: 'light',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('turn_on', 'power_on'),
        _action('turn_off', 'power_off'),
        ..._stripEntity().actions,
      ],
      variants: const [],
    );
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encoded: Uint8List.fromList([1])),
        ble: FakeBleService(),
        enclosed: true,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'On'));
    await tester.pumpAndSettle();

    // It was one "Bulb, switch" node, a header too, with every swatch
    // as its child: a screen reader could not reach a colour on its own.
    final power = tester.getSemantics(find.byType(Switch));
    expect(power, isSemantics(label: 'Bulb', hasToggledState: true));
    expect(power.mergeAllDescendantsIntoThisNode, isFalse);
    expect(power.childrenCount, 0);
    expect(power.getSemanticsData().flagsCollection.isHeader, isFalse);

    final swatches = find.byType(SwatchButton);
    expect(swatches, findsNWidgets(lightSwatches.length));
    final ids = <int>{};
    for (var i = 0; i < lightSwatches.length; i++) {
      final node = tester.getSemantics(swatches.at(i));
      ids.add(node.id);
      expect(
        node,
        isSemantics(
          label: colorSwatchName(lightSwatches[i]),
          hasCheckedState: true,
          isInMutuallyExclusiveGroup: true,
          isFocusable: true,
          hasTapAction: true,
        ),
      );
    }
    expect(ids, hasLength(lightSwatches.length), reason: 'one node each');

    await tester.tap(swatches.at(2));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(swatches.at(2)),
      isSemantics(label: colorSwatchName(lightSwatches[2]), isChecked: true),
    );
    handle.dispose();
  });

  testWidgets('a refused command is announced, not only drawn', (tester) async {
    final spoken = captureAnnouncements(tester);
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: FakeSpecCodec(encodeError: StateError('bad param')),
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    expect(spoken, isEmpty);

    await tester.tap(find.byType(SwatchButton).first);
    await tester.pumpAndSettle();

    expect(spoken, hasLength(1));
    expect(find.text(spoken.single), findsWidgets);
  });

  testWidgets('brightness is a sun, not the half-shaded contrast disc', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(_stripEntity(), codec: FakeSpecCodec(), ble: FakeBleService()),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.wb_sunny_outlined), findsOneWidget);
    expect(find.byIcon(Icons.brightness_6), findsNothing);
  });

  group('the swatch row', () {
    testWidgets('fills whole rows on a phone: no swatch alone on a last '
        'row, no gutter down the right', (tester) async {
      // 390 pt wide: the old Wrap gave five, five, five and one.
      useSurface(tester, const Size(390, 900));
      await tester.pumpWidget(
        _wrap(_stripEntity(), codec: FakeSpecCodec(), ble: FakeBleService()),
      );
      await tester.pumpAndSettle();

      final swatches = find.byType(SwatchButton);
      expect(swatches, findsNWidgets(16));
      final rows = <double, List<double>>{};
      for (final e in swatches.evaluate()) {
        final c = tester.getCenter(find.byWidget(e.widget));
        rows.putIfAbsent(c.dy, () => []).add(c.dx);
      }
      expect(
        rows.values.map((r) => r.length).toSet(),
        hasLength(1),
        reason: 'every row holds the same number: $rows',
      );
      // The row spans the card: the gap right of the last swatch matches
      // the gap left of the first, rather than a gutter on one side.
      final grid = tester.getRect(find.byType(LightSwatchGrid));
      final first = rows.values.first..sort();
      expect(
        first.first - grid.left,
        moreOrLessEquals(grid.right - first.last, epsilon: 1),
      );
      expect(tester.getSize(swatches.first), const Size(48, 48));
    });

    testWidgets('marks the swatch just picked', (tester) async {
      await tester.pumpWidget(
        _wrap(
          _stripEntity(),
          codec: FakeSpecCodec(encoded: Uint8List.fromList([1])),
          ble: FakeBleService(),
        ),
      );
      await tester.pumpAndSettle();
      Iterable<SwatchButton> selected() => tester
          .widgetList<SwatchButton>(find.byType(SwatchButton))
          .where((s) => s.selected);
      // Nothing is known about the strip's colour yet, and nothing is
      // claimed.
      expect(selected(), isEmpty);

      await tester.tap(find.byType(SwatchButton).at(11));
      await tester.pumpAndSettle();
      expect(selected().single.color, lightSwatches[11]);
    });

    test('lightSwatchColumns never strands a swatch when a divisor fits', () {
      expect(lightSwatchColumns(326, 16), 4, reason: 'phone: 6 fit, 4 divide');
      expect(lightSwatchColumns(300, 16), 4);
      expect(lightSwatchColumns(440, 16), 8);
      expect(lightSwatchColumns(1000, 16), 16, reason: 'tablet: one row');
      // A prime count has no tidy answer; the plain fit stands.
      expect(lightSwatchColumns(300, 7), 6);
      // Degenerate inputs still give a usable count.
      expect(lightSwatchColumns(10, 16), 1);
      expect(lightSwatchColumns(300, 0), 1);
    });

    test('nearestLightSwatch matches by colour, not by level', () {
      const red = Color(0xFFFF0000);
      expect(nearestLightSwatch(red), red);
      // A strip at half brightness reports half the level.
      expect(nearestLightSwatch(const Color(0xFF800000)), red);
      expect(nearestLightSwatch(const Color(0xFFFE0302)), red);
      // Black is no colour; a pastel is none of the presets.
      expect(nearestLightSwatch(const Color(0xFF000000)), isNull);
      expect(nearestLightSwatch(const Color(0xFFFF9999)), isNull);
      expect(
        nearestLightSwatch(const Color(0xFFFFFFFF)),
        const Color(0xFFFFFFFF),
      );
    });
  });

  testWidgets('a power command that fails goes back to State unknown', (
    tester,
  ) async {
    final entity = EntityDto(
      options: const [],
      name: 'Bulb',
      platform: 'light',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('turn_on', 'power_on'),
        _action('turn_off', 'power_off'),
      ],
      variants: const [],
    );
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encoded: Uint8List.fromList([0xCC])),
        ble: ble,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'On'));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsOneWidget);

    // The same card, now with a codec that refuses: flipping the switch
    // fails, and the position it showed no longer describes anything.
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encodeError: StateError('refused')),
        ble: ble,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'On'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Off'), findsOneWidget);
    expect(find.text('On (sent)'), findsNothing);
  });

  group('the white slider', () {
    const slider = ValueKey('light-white');

    Future<FakeSpecCodec> pump(
      WidgetTester tester, {
      required double min,
      required double max,
      double? scale,
      String? unit,
      String? description,
      Set<String>? discovered,
    }) async {
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
      await tester.pumpWidget(
        _wrap(
          EntityDto(
            options: const [],
            name: 'Bulb',
            platform: 'light',
            canNotify: false,
            hasFormat: false,
            onWhenNonzero: false,
            actions: [
              _action(
                'set_color_temperature',
                'set_white',
                userParams: const ['white'],
                min: min,
                max: max,
              ),
            ],
            variants: const [],
          ),
          codec: codec,
          ble: FakeBleService(),
          discovered: discovered,
          spec: _specWithCommand('set_white', [
            ParameterDto(
              name: 'white',
              valueType: 'uint16',
              min: min,
              max: max,
              scale: scale,
              unit: unit,
              description: description,
              userSettable: true,
            ),
          ]),
        ),
      );
      return codec;
    }

    Future<void> dragTo(WidgetTester tester, double dx) async {
      await tester.drag(find.byKey(slider), Offset(dx, 0));
      await tester.pumpAndSettle();
    }

    testWidgets('shows kelvin and sends what the device counts in', (
      tester,
    ) async {
      final codec = await pump(tester, min: 54, max: 130, scale: 50, unit: 'K');
      expect(find.text('—'), findsOneWidget);
      await dragTo(tester, 900);
      expect(find.text('6500 K'), findsOneWidget);
      await dragTo(tester, -900);
      expect(find.text('2700 K'), findsOneWidget);
      expect(codec.encodeCalls.map((c) => c.params['white']), [130, 54]);
    });

    testWidgets('has warm on the left when more mireds are warmer', (
      tester,
    ) async {
      final codec = await pump(tester, min: 153, max: 500, unit: 'mired');
      await dragTo(tester, -900);
      expect(find.text('2000 K'), findsOneWidget);
      await dragTo(tester, 900);
      expect(find.text('6536 K'), findsOneWidget);
      expect(codec.encodeCalls.map((c) => c.params['white']), [500, 153]);
    });

    testWidgets('shows no number for a scale that is not kelvin', (
      tester,
    ) async {
      final codec = await pump(
        tester,
        min: 1,
        max: 100,
        description: 'Position on the white range, 1 (warm) to 100 (cool).',
      );
      expect(find.text('Warm'), findsOneWidget);
      await dragTo(tester, 900);
      expect(codec.encodeCalls.single.params, {'white': 100.0});
      expect(find.text('100'), findsNothing);
      expect(find.text('—'), findsNothing);
    });

    testWidgets('names no warm end where the spec does not', (tester) async {
      await pump(tester, min: 1, max: 100);
      expect(find.byKey(slider), findsNothing);
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('Warm'), findsNothing);
    });

    testWidgets('is not there on a lamp without the characteristic', (
      tester,
    ) async {
      await pump(
        tester,
        min: 153,
        max: 500,
        unit: 'mired',
        discovered: const {'fff2'},
      );
      expect(find.byType(Slider), findsNothing);
    });
  });

  group('a colour as x and y', () {
    Future<FakeSpecCodec> pump(
      WidgetTester tester, {
      required Set<String> discovered,
    }) async {
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
      await tester.pumpWidget(
        _wrap(
          EntityDto(
            options: const [],
            name: 'Bulb',
            platform: 'light',
            canNotify: false,
            hasFormat: false,
            onWhenNonzero: false,
            actions: [
              _action(
                'set_color',
                'set_color_xy',
                userParams: const ['x', 'y'],
              ),
            ],
            variants: const [],
          ),
          codec: codec,
          ble: FakeBleService(),
          discovered: discovered,
          spec: _specWithCommand('set_color_xy', [
            for (final name in const ['x', 'y'])
              ParameterDto(
                name: name,
                valueType: 'uint16',
                min: 0,
                max: 65535,
                userSettable: true,
              ),
          ]),
        ),
      );
      return codec;
    }

    testWidgets('is picked like any other', (tester) async {
      final codec = await pump(tester, discovered: const {'fff3'});
      await tester.tap(find.bySemanticsLabel('Red'));
      await tester.pumpAndSettle();
      final params = codec.encodeCalls.single.params;
      expect(params['x']! / 65535, closeTo(0.640, 0.001));
      expect(params['y']! / 65535, closeTo(0.330, 0.001));
    });

    testWidgets('is not offered by a bulb that has none', (tester) async {
      await pump(tester, discovered: const {'fff2'});
      expect(find.bySemanticsLabel('Red'), findsNothing);
      expect(find.text('Any colour'), findsNothing);
    });
  });

  group('the effect picker', () {
    EntityDto entity(List<String> userParams) => EntityDto(
      options: const [],
      name: 'Shoes',
      platform: 'light',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_action('set_effect', 'set_mode', userParams: userParams)],
      variants: const [],
    );

    DeviceSpecDto spec(List<ParameterDto> parameters) =>
        _specWithCommand('set_mode', parameters);

    testWidgets('offers the spec\'s named choices and sends the one picked', (
      tester,
    ) async {
      // Fails before the picker: set_effect was only ever named in the
      // "no control here yet" note, on eleven specs that bind it.
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
      await tester.pumpWidget(
        _wrap(
          entity(const ['mode']),
          codec: codec,
          ble: FakeBleService(),
          spec: spec([
            ParameterDto(
              name: 'mode',
              valueType: 'uint8',
              allowed: Int64List.fromList([0, 1, 0x20]),
              labels: const ['slow_fade', 'strobe', 'music'],
              userSettable: true,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilterMenu, 'Effect'), findsOneWidget);
      expect(find.byKey(const ValueKey('unclaimed-valued-note')), findsNothing);
      // Nothing is sent, and nothing is claimed about the light, until the
      // user picks.
      expect(codec.encodeCalls, isEmpty);

      await tester.tap(find.byKey(const ValueKey('light-effect-picker')));
      await tester.pumpAndSettle();
      expect(find.text('Slow fade'), findsWidgets);
      expect(find.text('Strobe'), findsWidgets);
      await tester.tap(find.text('Music').last);
      await tester.pumpAndSettle();

      expect(codec.encodeCalls.single.commandName, 'set_mode');
      expect(codec.encodeCalls.single.params, {'mode': 32.0});
      expect(find.widgetWithText(TextField, 'Music'), findsOneWidget);
    });

    testWidgets('numbers a bounded range, and carries the other knobs', (
      tester,
    ) async {
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
      await tester.pumpWidget(
        _wrap(
          entity(const ['mode', 'speed']),
          codec: codec,
          ble: FakeBleService(),
          spec: spec(const [
            ParameterDto(
              name: 'mode',
              valueType: 'uint8',
              min: 1,
              max: 3,
              userSettable: true,
            ),
            ParameterDto(
              name: 'speed',
              valueType: 'uint8',
              min: 5,
              max: 100,
              userSettable: true,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('light-effect-param:speed')),
        findsOneWidget,
      );
      // Midway: the slowest a device goes may be not at all.
      expect(find.text('Speed 53'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('light-effect-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Effect 2').last);
      await tester.pumpAndSettle();
      expect(codec.encodeCalls.single.params, {'mode': 2.0, 'speed': 53.0});
    });

    testWidgets(
      'beside a mode, waits for that too, and either one resends both',
      (tester) async {
        final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
        const range = ParameterDto(
          name: 'effect',
          valueType: 'uint8',
          min: 0,
          max: 9,
          userSettable: true,
        );
        await tester.pumpWidget(
          _wrap(
            entity(const ['mode', 'effect']),
            codec: codec,
            ble: FakeBleService(),
            spec: spec(const [
              ParameterDto(
                name: 'mode',
                valueType: 'uint8',
                min: 1,
                max: 7,
                userSettable: true,
              ),
              range,
            ]),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('light-effect-picker')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Effect 3').last);
        await tester.pumpAndSettle();
        // Which mode is the light's to know or the user's to say: a first one
        // made up here was "static colour" on a BanlanX.
        expect(codec.encodeCalls, isEmpty);
        final hint = find.textContaining('Pick a mode too');
        expect(hint, findsOneWidget);
        for (final mode in ['Mode 5', 'Mode 4']) {
          await tester.tap(
            find.byKey(const ValueKey('light-effect-param:mode')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(mode).last);
          await tester.pumpAndSettle();
        }
        expect(hint, findsNothing);
        expect(codec.encodeCalls.map((c) => c.params), [
          {'mode': 5.0, 'effect': 3.0},
          {'mode': 4.0, 'effect': 3.0},
        ]);
      },
    );

    testWidgets('brightness goes out in the range of the command taking it', (
      tester,
    ) async {
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
      ParameterDto p(String name, double min, double max) => ParameterDto(
        name: name,
        valueType: 'uint8',
        min: min,
        max: max,
        userSettable: true,
      );
      await tester.pumpWidget(
        _wrap(
          EntityDto(
            name: 'Garment',
            platform: 'light',
            canNotify: false,
            hasFormat: false,
            onWhenNonzero: false,
            options: const [],
            variants: const [],
            actions: [
              _action(
                'set_color',
                'set_hsv',
                userParams: const ['hue', 'saturation', 'brightness'],
              ),
              _action(
                'set_effect',
                'set_effect',
                userParams: const ['effect', 'brightness'],
              ),
            ],
          ),
          codec: codec,
          ble: FakeBleService(),
          spec: _specWithCommands({
            'set_hsv': [
              p('hue', 0, 120),
              p('saturation', 0, 100),
              p('brightness', 0, 100),
            ],
            'set_effect': [p('effect', 1, 3), p('brightness', 1, 100)],
          }),
        ),
      );
      Future<double?> pick(String effect) async {
        await tester.tap(find.byKey(const ValueKey('light-effect-picker')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(effect).last);
        await tester.pumpAndSettle();
        return codec.encodeCalls.last.params['brightness'];
      }

      expect(await pick('Effect 2'), 100);
      await tester.tap(find.bySemanticsLabel('Red'));
      await tester.pumpAndSettle();
      expect(codec.encodeCalls.last.commandName, 'set_hsv');
      expect(codec.encodeCalls.last.params['brightness'], 100);
      await tester.drag(find.byType(Slider), const Offset(-900, 0));
      await tester.pumpAndSettle();
      expect(codec.encodeCalls.last.params['brightness'], 0);
      expect(await pick('Effect 3'), 1);
    });

    testWidgets('an effect value with no declared shape stays a named note', (
      tester,
    ) async {
      // No bounds and no choices: a picker here would be invented.
      await tester.pumpWidget(
        _wrap(
          entity(const ['mode']),
          codec: FakeSpecCodec(),
          ble: FakeBleService(),
          spec: spec(const [
            ParameterDto(name: 'mode', valueType: 'string', userSettable: true),
          ]),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('light-effect-picker')), findsNothing);
      expect(
        find.byKey(const ValueKey('unclaimed-valued-note')),
        findsOneWidget,
      );
    });
  });

  testWidgets('a refused unclaimed value lets go of it', (tester) async {
    final entity = EntityDto(
      options: const [],
      name: 'Strip',
      platform: 'light',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action(
          'set_level',
          'set_level',
          userParams: const ['level'],
          min: 0,
          max: 100,
        ),
      ],
      variants: const [],
    );
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encodeError: StateError('refused')),
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('—'), findsOneWidget);

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(50);
    await tester.pump();
    slider.onChangeEnd!(50);
    await tester.pumpAndSettle();

    expect(find.text('—'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 0);
  });

  testWidgets('a refused brightness goes back to what was shown', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: FakeSpecCodec(encodeError: StateError('refused')),
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.value, 100);
    slider.onChanged!(30);
    await tester.pump();
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(30);
    await tester.pumpAndSettle();

    expect(tester.widget<Slider>(find.byType(Slider)).value, 100);
  });

  testWidgets('a refused colour does not stay marked as picked', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: FakeSpecCodec(encodeError: StateError('refused')),
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwatchButton).at(11));
    await tester.pumpAndSettle();

    expect(
      tester
          .widgetList<SwatchButton>(find.byType(SwatchButton))
          .where((s) => s.selected),
      isEmpty,
    );
  });

  testWidgets('a brightness the light never answered stays as sent', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        _stripEntity(),
        codec: FakeSpecCodec(encoded: Uint8List.fromList([1])),
        ble: FakeBleService(
          writeError: const BleCharacteristicSilentException(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byType(Slider)).onChanged!(30);
    await tester.pump();
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(30);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 30);
  });

  testWidgets('an inverted brightness range still draws a usable slider', (
    tester,
  ) async {
    final entity = EntityDto(
      options: const [],
      name: 'Odd Strip',
      platform: 'light',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action(
          'set_brightness',
          'set_brightness',
          userParams: const ['brightness'],
          min: 200,
          max: 100,
        ),
      ],
      variants: const [],
    );
    await tester.pumpWidget(
      _wrap(entity, codec: FakeSpecCodec(), ble: FakeBleService()),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, 100);
    expect(slider.max, 200);
  });

  testWidgets('a live colour still lands after the brightness was touched', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final entity = EntityDto(
      options: const [],
      name: 'Bulb',
      platform: 'light',
      stateCharacteristic: _stateChar,
      canNotify: true,
      hasFormat: true,
      brightnessField: 'brightness',
      colorRedField: 'red',
      colorGreenField: 'green',
      colorBlueField: 'blue',
      onWhenNonzero: false,
      actions: [
        _action(
          'set_brightness',
          'set_brightness',
          userParams: const ['brightness'],
          min: 0,
          max: 255,
        ),
        _action(
          'set_color',
          'set_color',
          userParams: const ['red', 'green', 'blue'],
        ),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(
      encoded: Uint8List.fromList([1]),
      decodedFor: (charUuid, bytes) => [
        DecodedValueDto(
          name: 'brightness',
          valueType: 'uint',
          display: '${bytes[0]}',
          uintValue: bytes[0],
          rawNumber: bytes[0].toDouble(),
          decodedNumber: bytes[0].toDouble(),
          decodedText: '${bytes[0]}',
          decimals: 0,
        ),
        DecodedValueDto(
          name: 'red',
          valueType: 'uint',
          display: '${bytes[1]}',
          uintValue: bytes[1],
          rawNumber: bytes[1].toDouble(),
          decodedNumber: bytes[1].toDouble(),
          decodedText: '${bytes[1]}',
          decimals: 0,
        ),
        DecodedValueDto(
          name: 'green',
          valueType: 'uint',
          display: '${bytes[2]}',
          uintValue: bytes[2],
          rawNumber: bytes[2].toDouble(),
          decodedNumber: bytes[2].toDouble(),
          decodedText: '${bytes[2]}',
          decimals: 0,
        ),
        DecodedValueDto(
          name: 'blue',
          valueType: 'uint',
          display: '${bytes[3]}',
          uintValue: bytes[3],
          rawNumber: bytes[3].toDouble(),
          decodedNumber: bytes[3].toDouble(),
          decodedText: '${bytes[3]}',
          decimals: 0,
        ),
      ],
    );
    final ble = FakeBleService(
      readValues: const {
        _stateChar: [80, 255, 0, 0],
      },
      notifyStream: notify.stream,
    );
    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: 's'),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 80);

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(40);
    await tester.pump();
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(40);
    await tester.pumpAndSettle();

    // The device now reports blue; the untouched colour follows it.
    notify.add(const [40, 0, 0, 255]);
    await tester.pumpAndSettle();
    final selected = tester
        .widgetList<SwatchButton>(find.byType(SwatchButton))
        .where((s) => s.selected)
        .toList();
    expect(selected.single.color, const Color(0xFF0000FF));
  });
}
