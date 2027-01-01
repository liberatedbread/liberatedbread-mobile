// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The BLE card for the platforms the unified role table added: a button
// presses its bound command, a select's chips send the option's RAW value
// through the role's parameter, and a cover renders its three motions.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/entity_cards/ble_entity_action_card.dart';

import '../../fakes/fake_ble_service.dart';
import '../../fakes/fake_spec_codec.dart';
import '../../helpers/announcements.dart';
import '../../helpers/spec_dtos.dart';
import '../../helpers/status_beside_card.dart';

const _cmdChar = '0000fff1-0000-1000-8000-00805f9b34fb';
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

Widget _wrap(
  EntityDto entity, {
  required FakeSpecCodec codec,
  required FakeBleService ble,
  String? stateServiceUuid,
  bool isLock = false,
  String? statusServiceUuid,
  DeviceSpecDto? spec,
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(ble),
    specCodecProvider.overrideWithValue(codec),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: maybeBesideStatus(
        BleEntityActionCard(
          deviceId: 'd',
          stateServiceUuid: stateServiceUuid,
          entity: entity,
          specYaml: 'y',
          isLock: isLock,
          spec: spec,
        ),
        statusServiceUuid,
      ),
    ),
  ),
);

void main() {
  testWidgets('a press re-reads the Status in the same service', (
    tester,
  ) async {
    // Only the typed command card bumped the same-service re-read, so a
    // Status beside this card stayed on its first read after a press. Fails
    // on the old card: one read.
    final entity = EntityDto(
      options: const [],
      name: 'Start',
      platform: 'button',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_action('press', 'start_belt')],
      variants: const [],
    );
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encoded: Uint8List.fromList([1])),
        ble: ble,
        statusServiceUuid: _cmdService.toUpperCase(),
      ),
    );
    await tester.pumpAndSettle();
    int statusReads() =>
        ble.reads.where((r) => r.charUuid == statusChar).length;
    expect(statusReads(), 1);

    await tester.tap(find.text('Press'));
    await tester.pumpAndSettle();

    expect(ble.writes, hasLength(1));
    expect(statusReads(), 2);
  });

  testWidgets('a button presses its bound command', (tester) async {
    final entity = EntityDto(
      options: const [],
      name: 'Start',
      platform: 'button',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_action('press', 'start_belt')],
      variants: const [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0xF7, 0xA2]));
    final ble = FakeBleService();

    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.pumpAndSettle();

    // Momentary: no claimed state, one press control.
    expect(find.text('Momentary'), findsOneWidget);
    await tester.tap(find.text('Press'));
    await tester.pumpAndSettle();

    expect(codec.encodeCalls.single.commandName, 'start_belt');
    // Scoped to the write's service, not whichever twin UUID comes first.
    expect(codec.encodeCalls.single.serviceUuid, _cmdService);
    expect(codec.encodeCalls.single.params, isEmpty);
    expect(ble.writes.single.value, [0xF7, 0xA2]);
  });

  testWidgets('a select chip sends the option raw through the role parameter', (
    tester,
  ) async {
    final entity = EntityDto(
      options: const [
        NetworkOptionDto(raw: '0', label: 'Automatic'),
        NetworkOptionDto(raw: '1', label: 'Manual'),
        NetworkOptionDto(raw: '2', label: 'Standby'),
      ],
      name: 'Belt Mode',
      platform: 'select',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('select_option', 'switch_mode', userParams: ['mode']),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x01]));
    final ble = FakeBleService();

    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Manual'));
    await tester.pumpAndSettle();

    final call = codec.encodeCalls.single;
    expect(call.commandName, 'switch_mode');
    // The RAW value rides the role's own parameter — the label and the chip
    // index must never be what goes on the wire.
    expect(call.params, {'mode': 1.0});
    // The sent option shows as selected until a fresh decode says otherwise.
    final manual = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Manual'),
    );
    expect(manual.selected, isTrue);
  });

  testWidgets('a fan slider follows the finger while the state is live', (
    tester,
  ) async {
    // Regression. With a bound state characteristic the card is rebuilt under
    // EntityValueBuilder, and every rebuild used to clear the in-drag value
    // because it was kept in the same slot as the "assumed after send" value
    // — whose baseline is only recorded at release. So the thumb sat pinned
    // at the device's reported speed for the whole gesture and only the
    // release value went out: a control that looked broken while it was
    // being used.
    final entity = EntityDto(
      options: const [],
      name: 'Circulation',
      platform: 'fan',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      onWhenNonzero: false,
      actions: [
        _action(
          'set_percentage',
          'set_speed',
          userParams: const ['speed'],
          min: 0,
          max: 100,
        ),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(
      encoded: Uint8List.fromList([0x28]),
      decoded: const [
        DecodedValueDto(
          name: 'speed',
          valueType: 'uint',
          display: '40',
          uintValue: 40,
          rawNumber: 40.0,
          decodedNumber: 40.0,
          decodedText: '40',
          decimals: 0,
        ),
      ],
    );
    final ble = FakeBleService(
      readValues: const {
        _stateChar: [40],
      },
    );

    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: 's'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      40,
      reason: 'seeded from the live decode',
    );

    // Press on the track past the thumb and keep the finger down: the slider
    // reports the new position through onChanged before anything is sent.
    final slider = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();

    final held = tester.widget<Slider>(slider).value;
    expect(
      held,
      greaterThan(40),
      reason:
          'the thumb must track the drag, not snap back to the '
          'device value on every rebuild',
    );
    expect(
      ble.writes,
      isEmpty,
      reason: 'nothing goes out until the finger lifts',
    );

    await gesture.up();
    await tester.pumpAndSettle();

    expect(codec.encodeCalls.single.commandName, 'set_speed');
    expect(codec.encodeCalls.single.params, {'speed': held.roundToDouble()});
    expect(ble.writes, hasLength(1));
    // And the sent value stays on the slider until a fresh decode says
    // otherwise, rather than reverting to the pre-drag reading.
    expect(tester.widget<Slider>(slider).value, held);
  });

  testWidgets('a fan draws on/off and oscillate, each sending its own role', (
    tester,
  ) async {
    // R-113. Only the fan's percentage slider was covered; the two verbs and
    // the oscillate row — which send a RAW value through the role's own
    // parameter, the same rule the select's chips follow — were not.
    final entity = EntityDto(
      options: const [],
      name: 'Circulation',
      platform: 'fan',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('turn_on', 'fan_on'),
        _action('turn_off', 'fan_off'),
        _action('set_oscillating', 'set_swing', userParams: const ['swing']),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x01]));
    final ble = FakeBleService();

    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.pumpAndSettle();

    // Two of each: the fan's own verbs, then the oscillate row's.
    expect(find.text('On'), findsNWidgets(2));
    expect(find.text('Off'), findsNWidgets(2));
    expect(find.text('Oscillate'), findsOneWidget);
    // No set_percentage role resolved, so no slider pretending to one.
    expect(find.byType(Slider), findsNothing);

    await tester.tap(find.text('On').first);
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'fan_on');
    expect(codec.encodeCalls.single.params, isEmpty);

    // The oscillate row's own On — the second one in the tree.
    await tester.tap(find.text('On').last);
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.last.commandName, 'set_swing');
    expect(
      codec.encodeCalls.last.params,
      {'swing': 1.0},
      reason: 'the raw value rides the role\'s own parameter',
    );

    await tester.tap(find.text('Off').last);
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.last.params, {'swing': 0.0});
    expect(ble.writes, hasLength(3));
  });

  testWidgets('a platform with no builder still draws what it resolved', (
    tester,
  ) async {
    // R-113, the generic path. A platform none of the four bodies claims
    // used to reach the user as a card with a title and an empty control
    // area; every resolved role is drawn by UnclaimedActions instead, and a
    // press there goes out through the same codec write a curated control
    // would use.
    final entity = EntityDto(
      options: const [],
      name: 'Humidifier',
      platform: 'humidifier',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('turn_on', 'mist_on'),
        _action('set_humidity', 'set_rh', userParams: const ['rh']),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x0A]));
    final ble = FakeBleService();

    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.pumpAndSettle();

    // A fixed role is a button; a role that needs a value says so in words
    // rather than offering a control that cannot send one.
    final fixed = find.byKey(const ValueKey('unclaimed-action:turn_on'));
    expect(fixed, findsOneWidget);
    expect(
      find.byKey(const ValueKey('unclaimed-action:set_humidity')),
      findsNothing,
    );
    expect(
      find.textContaining('has no control here yet'),
      findsOneWidget,
      reason: 'the spec declares it; the app says so instead of hiding it',
    );

    await tester.tap(fixed);
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'mist_on');
    expect(ble.writes.single.value, [0x0A]);
  });

  testWidgets('a cover renders its motions and sends open', (tester) async {
    final entity = EntityDto(
      options: const [],
      name: 'Print Feed',
      platform: 'cover',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('open_cover', 'feed_open'),
        _action('close_cover', 'feed_close'),
        _action('stop_cover', 'feed_stop'),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0xAA]));
    final ble = FakeBleService();

    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.pumpAndSettle();

    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    // No live position: the slider that would claim to show one is absent.
    expect(find.byType(Slider), findsNothing);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'feed_open');
  });

  Future<FakeSpecCodec> pumpShade(
    WidgetTester tester,
    String description,
  ) async {
    final entity = EntityDto(
      options: const [],
      name: 'Shade',
      platform: 'cover',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action('open_cover', 'open'),
        _action(
          'set_cover_position',
          'set_position',
          userParams: const ['position'],
          min: 0,
          max: 100,
        ),
      ],
      variants: const [],
    );
    final spec = testDeviceSpec(
      deviceName: 'Shade',
      manufacturer: 'Acme',
      manufacturerStatus: 'active',
      services: [
        ServiceDto(
          uuid: _cmdService,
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
                  name: 'set_position',
                  description: '',
                  parameters: [
                    ParameterDto(
                      name: 'position',
                      valueType: 'uint8',
                      min: 0,
                      max: 100,
                      description: description,
                      userSettable: true,
                    ),
                  ],
                  isFixed: false,
                  isEncodable: true,
                  advanced: false,
                ),
              ],
              formatFields: [],
            ),
          ],
        ),
      ],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: FakeBleService(), spec: spec),
    );
    return codec;
  }

  testWidgets('a cover that never says where it is can still be sent half '
      'way', (tester) async {
    final codec = await pumpShade(tester, 'Target percent closed');
    // It does not claim to know: no number until one is picked.
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0 is open, 100 is closed.'), findsOneWidget);

    await tester.tap(find.byType(Slider));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'set_position');
    expect(codec.encodeCalls.single.params, {'position': 50.0});
  });

  testWidgets('a cover that counts from closed is not said to count to it', (
    tester,
  ) async {
    await pumpShade(tester, 'Position in percent, 0 = closed, 100 = open');
    expect(find.byType(Slider), findsOneWidget);
    expect(find.textContaining('is closed'), findsNothing);
  });

  testWidgets('a cover slider follows the finger and sends once on release', (
    tester,
  ) async {
    // Old code: `onChanged: (_) {}` pinned the thumb at the reported
    // position for the whole drag, so `held` stayed 40.
    final entity = EntityDto(
      options: const [],
      name: 'Blind',
      platform: 'cover',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      onWhenNonzero: false,
      actions: [
        _action(
          'set_cover_position',
          'set_position',
          userParams: const ['position'],
          min: 0,
          max: 100,
        ),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(
      encoded: Uint8List.fromList([0x28]),
      decoded: const [
        DecodedValueDto(
          name: 'position',
          valueType: 'uint',
          display: '40',
          uintValue: 40,
          rawNumber: 40.0,
          decodedNumber: 40.0,
          decodedText: '40',
          decimals: 0,
        ),
      ],
    );
    final ble = FakeBleService(
      readValues: const {
        _stateChar: [40],
      },
    );
    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: 's'),
    );
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    expect(tester.widget<Slider>(slider).value, 40);

    final gesture = await tester.startGesture(tester.getCenter(slider));
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    final held = tester.widget<Slider>(slider).value;
    expect(held, greaterThan(40), reason: 'the thumb tracks the drag');
    expect(ble.writes, isEmpty);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'set_position');
    expect(codec.encodeCalls.single.params, {'position': held.roundToDouble()});
    expect(ble.writes, hasLength(1));
    // Released: the thumb follows the live position again, not the target.
    expect(tester.widget<Slider>(slider).value, 40);
  });

  group("a lock's momentary button asks before it opens", () {
    // BioKey TouchLock declares `Unlock` as a button pressing `open_lock`.
    // Old code drew 'Press' and sent on one tap.
    EntityDto unlock() => EntityDto(
      options: const [],
      name: 'Unlock',
      platform: 'button',
      icon: 'mdi:lock-open-variant',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_action('press', 'open_lock')],
      variants: const [],
    );

    testWidgets('Cancel sends nothing', (tester) async {
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x01]));
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(unlock(), codec: codec, ble: ble, isLock: true),
      );
      await tester.pumpAndSettle();

      expect(find.text('Press'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
      await tester.pumpAndSettle();
      // Named as what is sent, not 'Unlock Unlock?' (the entity's name in
      // the lock's place).
      expect(find.text('Send "Unlock" to this lock?'), findsOneWidget);
      expect(
        find.textContaining('it opens it for anyone at the door'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(codec.encodeCalls, isEmpty);
      expect(ble.writes, isEmpty);
    });

    testWidgets('Unlock sends once', (tester) async {
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x01]));
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(unlock(), codec: codec, ble: ble, isLock: true),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Unlock'),
        ),
      );
      await tester.pumpAndSettle();
      expect(codec.encodeCalls.single.commandName, 'open_lock');
      expect(ble.writes, hasLength(1));
    });
  });
  group("a lock's other actions still ask, in their own words", () {
    // Old code confirmed every momentary action on a lock with 'Unlock X?
    // This opens the lock for anyone at the door.' — so a 'Lock' button
    // asked the user to confirm unlocking in order to lock.
    EntityDto entity(String name, String platform, EntityActionDto action) =>
        EntityDto(
          options: const [],
          name: name,
          platform: platform,
          canNotify: false,
          hasFormat: false,
          onWhenNonzero: false,
          actions: [action],
          variants: const [],
        );

    testWidgets('a Lock button is not confirmed as an unlock', (tester) async {
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x02]));
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          entity('Lock', 'button', _action('press', 'close_lock')),
          codec: codec,
          ble: ble,
          isLock: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Lock'));
      await tester.pumpAndSettle();

      expect(find.text('Unlock Lock?'), findsNothing);
      expect(
        find.text('This opens the lock for anyone at the door.'),
        findsNothing,
      );
      expect(find.text('Send "Lock" to this lock?'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Lock'),
        ),
      );
      await tester.pumpAndSettle();
      expect(codec.encodeCalls.single.commandName, 'close_lock');
      expect(ble.writes, hasLength(1));
    });

    testWidgets("a cover's Open on a lock keeps the unlock wording", (
      tester,
    ) async {
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x01]));
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          entity('Gate', 'cover', _action('open_cover', 'open_gate')),
          codec: codec,
          ble: ble,
          isLock: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Unlock Gate?'), findsOneWidget);
      expect(
        find.text('This opens the lock for anyone at the door.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(ble.writes, isEmpty);
    });
  });

  group('a fan speed slider says what it is set to', () {
    EntityDto fan({double max = 100}) => EntityDto(
      options: const [],
      name: 'Circulation',
      platform: 'fan',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      onWhenNonzero: false,
      actions: [
        _action(
          'set_percentage',
          'set_speed',
          userParams: const ['speed'],
          min: 0,
          max: max,
        ),
      ],
      variants: const [],
    );
    FakeSpecCodec codec(int raw) => FakeSpecCodec(
      encoded: Uint8List.fromList([raw]),
      decoded: [
        DecodedValueDto(
          name: 'speed',
          valueType: 'uint',
          display: '$raw',
          uintValue: raw,
          rawNumber: raw.toDouble(),
          decodedNumber: raw.toDouble(),
          decodedText: '$raw',
          decimals: 0,
        ),
      ],
    );
    FakeBleService ble(int raw) => FakeBleService(
      readValues: {
        _stateChar: [raw],
      },
    );

    testWidgets('as a percentage, in text and aloud', (tester) async {
      // Old code: a bare Slider — no figure, no unit; announced "Circulation
      // 40".
      await tester.pumpWidget(
        _wrap(fan(), codec: codec(40), ble: ble(40), stateServiceUuid: 's'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Speed: 40%'), findsOneWidget);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.label, '40%');
      expect(slider.semanticFormatterCallback!(40), 'Circulation, speed 40%');
      // A hundred stops would make a screen reader's swipe a 1% step and a
      // device write each; the 0..100 scale stays continuous.
      expect(slider.divisions, isNull);
    });

    testWidgets('a fan that counts speeds gets stops and no percent sign', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(fan(max: 6), codec: codec(3), ble: ble(3), stateServiceUuid: 's'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Speed: 3 of 6'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.divisions, 6);
      expect(slider.semanticFormatterCallback!(3), 'Circulation, speed 3 of 6');
    });

    testWidgets('with no speed known it claims none', (tester) async {
      await tester.pumpWidget(
        _wrap(fan(), codec: codec(0), ble: FakeBleService()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Speed'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(
        tester.widget<Slider>(find.byType(Slider)).semanticFormatterCallback!(
          0,
        ),
        'Circulation, speed not set',
      );
    });
  });

  testWidgets('a cover position slider says its percentage', (tester) async {
    final entity = EntityDto(
      options: const [],
      name: 'Blind',
      platform: 'cover',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      onWhenNonzero: false,
      actions: [
        _action(
          'set_cover_position',
          'set_position',
          userParams: const ['position'],
          min: 0,
          max: 100,
        ),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'position',
          valueType: 'uint',
          display: '25',
          uintValue: 25,
          rawNumber: 25.0,
          decodedNumber: 25.0,
          decodedText: '25',
          decimals: 0,
        ),
      ],
    );
    final ble = FakeBleService(
      readValues: const {
        _stateChar: [25],
      },
    );
    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: 's'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Position: 25%'), findsOneWidget);
    expect(
      tester.widget<Slider>(find.byType(Slider)).semanticFormatterCallback!(25),
      'Blind, position 25%',
    );
  });

  testWidgets('a refused command is announced, and the title is a heading', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final spoken = captureAnnouncements(tester);
    final entity = EntityDto(
      options: const [],
      name: 'Identify',
      platform: 'button',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_action('press', 'identify')],
      variants: const [],
    );
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encodeError: StateError('bad param')),
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('Identify')),
      isSemantics(isHeader: true),
    );

    await tester.tap(find.text('Press'));
    await tester.pumpAndSettle();

    expect(spoken, hasLength(1));
    expect(find.text(spoken.single), findsWidgets);
    handle.dispose();
  });

  testWidgets('an undecodable state is said in plain words', (tester) async {
    final entity = EntityDto(
      options: const [],
      name: 'Blind',
      platform: 'cover',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_action('open_cover', 'open')],
      variants: const [],
    );
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(),
        ble: FakeBleService(),
        stateServiceUuid: 's',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("This state can't be shown yet."), findsOneWidget);
    expect(find.textContaining('spec'), findsNothing);
  });

  testWidgets('a refused unclaimed value lets go of it', (tester) async {
    final entity = EntityDto(
      options: const [],
      name: 'Dial',
      platform: 'number',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _action(
          'set_level',
          'set_level',
          userParams: ['level'],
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

  testWidgets('a cover Stop stays live while a motion write is in flight', (
    tester,
  ) async {
    final gate = Completer<void>();
    final ble = FakeBleService(writeGate: gate.future);
    final entity = EntityDto(
      options: const [],
      name: 'Blind',
      platform: 'cover',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_action('open_cover', 'open'), _action('stop_cover', 'stop')],
      variants: const [],
    );
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encoded: Uint8List.fromList([1])),
        ble: ble,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(ble.writes, isEmpty);
    final stop = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('Stop'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(
      stop.enabled,
      isTrue,
      reason: 'Stop must not wait on a stalled open',
    );
    await tester.tap(find.text('Stop'));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    expect(ble.writes.map((w) => w.value), [
      [1],
      [1],
    ]);
  });

  testWidgets('a motion still being encoded when Stop is pressed is not sent '
      'after it', (tester) async {
    final ble = FakeBleService();
    final codec = _SlowOpenCodec();
    final entity = EntityDto(
      options: const [],
      name: 'Blind',
      platform: 'cover',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_action('open_cover', 'open'), _action('stop_cover', 'stop')],
      variants: const [],
    );
    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(ble.writes, hasLength(1));
    codec.openReady.complete();
    await tester.pumpAndSettle();
    expect(ble.writes, hasLength(1));
  });
}

/// Encodes Open only once told to, and everything else at once.
class _SlowOpenCodec extends FakeSpecCodec {
  _SlowOpenCodec() : super(encoded: Uint8List.fromList([1]));

  final openReady = Completer<void>();

  @override
  Future<List<Uint8List>> encodeCommandWrites({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required String commandName,
    required Map<String, double> params,
  }) async {
    if (commandName == 'open') await openReady.future;
    return [encoded];
  }
}
