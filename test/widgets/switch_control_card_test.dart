// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/decoded_value_widget.dart';
import 'package:liberated_bread_mobile/widgets/switch_control_card.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';

const _cmdChar = '00010203-0405-0607-0809-0a0b0c0d2b11';
const _cmdService = '00010203-0405-0607-0809-0a0b0c0d1910';
const _stateChar = 'fc540003-236c-4c94-8fa9-944a3e5353fa';

/// A second readable characteristic in the written service, which no card
/// reads itself.
const _statusChar = '0000beef-0000-1000-8000-00805f9b34fb';

/// A readable Status under [serviceUuid], mounted beside the card: the
/// reading the card's writes must re-read.
Widget _besideStatus(Widget card, String serviceUuid) => SingleChildScrollView(
  child: Column(
    children: [
      card,
      DecodedValueWidget(
        deviceId: 'd',
        serviceUuid: serviceUuid,
        specYaml: 'y',
        specChar: const CharacteristicDto(
          uuid: _statusChar,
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
);

EntityActionDto _fixedAction(String role, String command) => EntityActionDto(
  fixedParams: const {},
  role: role,
  serviceUuid: _cmdService,
  characteristicUuid: _cmdChar,
  commandName: command,
  userParams: const [],
);

Widget _maybeBesideStatus(Widget card, String? svc) =>
    svc == null ? card : _besideStatus(card, svc);

Widget _wrap(
  EntityDto entity, {
  required FakeSpecCodec codec,
  required FakeBleService ble,
  String? stateServiceUuid,
  bool isLock = false,
  bool onLockDevice = false,
  String? statusServiceUuid,
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(ble),
    specCodecProvider.overrideWithValue(codec),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: _maybeBesideStatus(
        SwitchControlCard(
          deviceId: 'd',
          stateServiceUuid: stateServiceUuid,
          entity: entity,
          specYaml: 'y',
          isLock: isLock,
          onLockDevice: onLockDevice,
        ),
        statusServiceUuid,
      ),
    ),
  ),
);

/// Every screen-reader announcement the widgets under test send, in order.
List<String> _captureAnnouncements(WidgetTester tester) {
  final spoken = <String>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      final map = (message as Map).cast<String, dynamic>();
      if (map['type'] == 'announce') {
        spoken.add((map['data'] as Map)['message'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        ),
  );
  return spoken;
}

void main() {
  testWidgets('a switch sent from the card re-reads the Status in the same '
      'service', (tester) async {
    // Only the typed command card bumped the same-service re-read, so a
    // Status under the folded service stayed on its first read after a send
    // from here. Fails on the old card: one read.
    final entity = EntityDto(
      options: const [],
      name: 'Plug Outlet',
      platform: 'switch',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _fixedAction('turn_on', 'turn_on'),
        _fixedAction('turn_off', 'turn_off'),
      ],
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
        ble.reads.where((r) => r.charUuid == _statusChar).length;
    expect(statusReads(), 1);

    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();

    expect(ble.writes, hasLength(1));
    expect(statusReads(), 2);
  });

  testWidgets(
    'a stateless switch renders On/Off buttons and sends the bound command',
    (tester) async {
      // govee's plug: commands only, no state characteristic at all. A toggle
      // would claim to know the current state; buttons promise nothing.
      final entity = EntityDto(
        options: const [],
        name: 'Plug Outlet',
        platform: 'switch',
        canNotify: false,
        hasFormat: false,
        onWhenNonzero: false,
        actions: [
          _fixedAction('turn_on', 'turn_on'),
          _fixedAction('turn_off', 'turn_off'),
        ],
        variants: const [],
      );
      final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x33, 0x01]));
      final ble = FakeBleService();

      await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
      await tester.pumpAndSettle();

      expect(find.byType(Switch), findsNothing);
      expect(find.text('State unknown — commands send blind'), findsOneWidget);

      await tester.tap(find.text('On'));
      await tester.pumpAndSettle();

      expect(codec.encodeCalls, hasLength(1));
      expect(codec.encodeCalls.single.commandName, 'turn_on');
      expect(codec.encodeCalls.single.charUuid, _cmdChar);
      expect(ble.writes, hasLength(1));
      expect(ble.writes.single.charUuid, _cmdChar);
      expect(ble.writes.single.value, [0x33, 0x01]);

      // Once a command has been taken the card shows it, as its own word
      // rather than the plug's: it used to stay on the two buttons and
      // "commands send blind" for ever.
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('On (sent)'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(codec.encodeCalls.last.commandName, 'turn_off');
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text('Off (sent)'), findsOneWidget);
    },
  );

  testWidgets('a lock says Lock and Unlock, and unlocking asks first', (
    tester,
  ) async {
    // SESAME and August/Yale declare the bolt as a switch, on = locked. As a
    // generic switch the button that opens the door read "Off".
    final entity = EntityDto(
      options: const [],
      name: 'Lock',
      platform: 'switch',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _fixedAction('turn_on', 'lock'),
        _fixedAction('turn_off', 'unlock'),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x0A]));
    final ble = FakeBleService();

    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, isLock: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('On'), findsNothing);
    expect(find.text('Off'), findsNothing);
    expect(
      find.text("The lock doesn't report whether it is locked"),
      findsOneWidget,
    );

    // Unlock is confirmed; backing out sends nothing.
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Unlock Lock?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(ble.writes, isEmpty);

    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.commandName, 'unlock');
    expect(ble.writes, hasLength(1));

    // Locking needs no confirmation.
    await tester.tap(find.text('Lock').last);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(codec.encodeCalls.last.commandName, 'lock');
    expect(ble.writes, hasLength(2));
  });

  group('on a lock device, what is not known to lock asks first', () {
    // The bolt was recognised by name alone ('Lock'), and Press and every
    // unclaimed role (a `toggle`) skipped the question entirely, though
    // every other momentary action on a lock asks. Each case below fails on
    // the old card: the write goes out with no dialog.
    EntityDto latch() => EntityDto(
      options: const [],
      name: 'Latch',
      platform: 'switch',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _fixedAction('turn_on', 'latch_on'),
        _fixedAction('turn_off', 'latch_off'),
        _fixedAction('press', 'latch_press'),
        _fixedAction('toggle', 'latch_toggle'),
      ],
      variants: const [],
    );

    Future<FakeBleService> pump(WidgetTester tester) async {
      final ble = FakeBleService();
      await tester.pumpWidget(
        _wrap(
          latch(),
          codec: FakeSpecCodec(encoded: Uint8List.fromList([1])),
          ble: ble,
          onLockDevice: true,
        ),
      );
      await tester.pumpAndSettle();
      return ble;
    }

    // On is in the list too: it went out unprompted, though nothing says
    // On is the direction that leaves an unrecognised bolt locked. Fails
    // on the old card: no dialog, and the write goes out at once.
    for (final (label, dialogTitle, confirm) in [
      ('On', 'Send "Turn on" to this lock?', 'Turn on'),
      ('Off', 'Send "Turn off" to this lock?', 'Turn off'),
      ('Press', 'Send "Latch" to this lock?', 'Latch'),
      ('Toggle', 'Send "Toggle" to this lock?', 'Toggle'),
    ]) {
      testWidgets('$label asks, and cancelling sends nothing', (tester) async {
        final ble = await pump(tester);
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text(dialogTitle), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(ble.writes, isEmpty);

        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, confirm));
        await tester.pumpAndSettle();
        expect(ble.writes, hasLength(1));
      });
    }
  });

  testWidgets('the encode is scoped to the service the write goes to', (
    tester,
  ) async {
    // A characteristic UUID can repeat under two services with different
    // command tables; unscoped, the codec answered from the first twin.
    // Fails on the old card: serviceUuid was null.
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([1]));
    await tester.pumpWidget(
      _wrap(
        EntityDto(
          options: const [],
          name: 'Plug Outlet',
          platform: 'switch',
          canNotify: false,
          hasFormat: false,
          onWhenNonzero: false,
          actions: [
            _fixedAction('turn_on', 'turn_on'),
            _fixedAction('turn_off', 'turn_off'),
          ],
          variants: const [],
        ),
        codec: codec,
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();
    expect(codec.encodeCalls.single.serviceUuid, _cmdService);
  });

  testWidgets('a switch with readable state renders a toggle that sends', (
    tester,
  ) async {
    final entity = EntityDto(
      options: const [],
      name: 'Temperature Control',
      platform: 'switch',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      valueField: 'target_temp_raw',
      onWhenNonzero: true,
      actions: [
        _fixedAction('turn_on', 'enable'),
        _fixedAction('turn_off', 'disable'),
      ],
      variants: const [],
    );
    // Device reports a nonzero target temperature: on.
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'target_temp_raw',
          valueType: 'uint',
          display: '5320',
          uintValue: 5320,
          rawNumber: 5320.0,
          decodedNumber: 5320.0,
          decodedText: '5320',
          decimals: 0,
        ),
      ],
      encoded: Uint8List.fromList([0x00]),
    );
    final ble = FakeBleService(
      readValues: const {
        _stateChar: [0xC8, 0x14],
      },
    );

    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: 's'),
    );
    await tester.pumpAndSettle();

    final toggle = tester.widget<Switch>(find.byType(Switch));
    expect(toggle.value, isTrue, reason: 'nonzero reading means on');

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(
      codec.encodeCalls.single.commandName,
      'disable',
      reason: 'toggling an on switch sends turn_off',
    );
    expect(ble.writes, hasLength(1));
    expect(find.text('Off (sent)'), findsOneWidget);
  });

  testWidgets('a press action renders a momentary button', (tester) async {
    // SwitchBot's bot: press alongside on/off. All three must be sendable.
    final entity = EntityDto(
      options: const [],
      name: 'Bot Press',
      platform: 'switch',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _fixedAction('turn_on', 'bot_turn_on'),
        _fixedAction('turn_off', 'bot_turn_off'),
        _fixedAction('press', 'bot_press'),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(encoded: Uint8List.fromList([0x57, 0x01]));
    final ble = FakeBleService();

    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.pumpAndSettle();

    // Without readable state everything renders as buttons: assumed-state
    // On/Off, and the momentary Press alongside them.
    expect(find.byType(Switch), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'On'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Off'), findsOneWidget);
    await tester.tap(find.text('Press'));
    await tester.pumpAndSettle();

    expect(codec.encodeCalls.single.commandName, 'bot_press');
    expect(ble.writes, hasLength(1));
  });

  testWidgets('a switch with state but no sendable actions is read-only', (
    tester,
  ) async {
    // ember's temperature-control switch binds prose, not commands: live
    // state with no way to change it is exactly what the spec supports.
    const entity = EntityDto(
      options: [],
      name: 'Temperature Control',
      platform: 'switch',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      valueField: 'target_temp_raw',
      onWhenNonzero: true,
      actions: [],
      variants: [],
    );
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'target_temp_raw',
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
        _stateChar: [0, 0],
      },
    );

    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: 's'),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Switch), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('an encode failure surfaces instead of pretending success', (
    tester,
  ) async {
    final entity = EntityDto(
      options: const [],
      name: 'Plug Outlet',
      platform: 'switch',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _fixedAction('turn_on', 'turn_on'),
        _fixedAction('turn_off', 'turn_off'),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(encodeError: StateError('bad param'));
    final ble = FakeBleService();

    await tester.pumpWidget(_wrap(entity, codec: codec, ble: ble));
    await tester.pumpAndSettle();

    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();

    expect(ble.writes, isEmpty, reason: 'nothing must be written on failure');
    expect(find.byType(SnackBar), findsOneWidget);
  });

  group('a switch whose position is not known', () {
    // Readable in principle, but this read says nothing about on or off:
    // the state field the entity names is not in what came back.
    EntityDto entity() => EntityDto(
      options: const [],
      name: 'Night Mode',
      platform: 'switch',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      isOnField: 'not_in_this_frame',
      onWhenNonzero: true,
      actions: [
        _fixedAction('turn_on', 'enable'),
        _fixedAction('turn_off', 'disable'),
      ],
      variants: const [],
    );
    FakeSpecCodec codec() => FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'something_else',
          valueType: 'uint',
          display: '7',
          uintValue: 7,
        ),
      ],
      encoded: Uint8List.fromList([0x01]),
    );
    FakeBleService ble() => FakeBleService(
      readValues: const {
        _stateChar: [7],
      },
    );

    testWidgets('offers On then Off instead of a switch drawn as Off', (
      tester,
    ) async {
      // Old code: `Switch(value: shownOn ?? false)` — an unread switch shown
      // as Off.
      await tester.pumpWidget(
        _wrap(entity(), codec: codec(), ble: ble(), stateServiceUuid: 's'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Switch), findsNothing);
      expect(find.text('State unknown'), findsOneWidget);
      final on = find.widgetWithText(OutlinedButton, 'On');
      final off = find.widgetWithText(OutlinedButton, 'Off');
      expect(on, findsOneWidget);
      expect(off, findsOneWidget);
      expect(
        tester.getCenter(on).dx,
        lessThan(tester.getCenter(off).dx),
        reason: 'On comes first, everywhere',
      );
    });

    testWidgets('On sends turn_on', (tester) async {
      final c = codec();
      await tester.pumpWidget(
        _wrap(entity(), codec: c, ble: ble(), stateServiceUuid: 's'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'On'));
      await tester.pumpAndSettle();
      expect(c.encodeCalls.single.commandName, 'enable');
    });
  });

  testWidgets('the toggle carries the switch\'s name for a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final entity = EntityDto(
      options: const [],
      name: 'Temperature Control',
      platform: 'switch',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      valueField: 'target_temp_raw',
      onWhenNonzero: true,
      actions: [
        _fixedAction('turn_on', 'enable'),
        _fixedAction('turn_off', 'disable'),
      ],
      variants: const [],
    );
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'target_temp_raw',
          valueType: 'uint',
          display: '5320',
          uintValue: 5320,
        ),
      ],
    );
    final ble = FakeBleService(
      readValues: const {
        _stateChar: [0xC8, 0x14],
      },
    );
    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: 's'),
    );
    await tester.pumpAndSettle();

    // Old code: a bare Switch — "On, switch button", of what?
    expect(
      tester.getSemantics(find.byType(Switch)),
      isSemantics(
        label: 'Temperature Control',
        hasToggledState: true,
        isToggled: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Temperature Control')),
      isSemantics(isHeader: true),
    );
    handle.dispose();
  });

  testWidgets('a refused command is announced, not only drawn', (tester) async {
    final spoken = _captureAnnouncements(tester);
    final entity = EntityDto(
      options: const [],
      name: 'Plug Outlet',
      platform: 'switch',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _fixedAction('turn_on', 'turn_on'),
        _fixedAction('turn_off', 'turn_off'),
      ],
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
    expect(spoken, isEmpty);

    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();

    expect(spoken, hasLength(1));
    // The same words the status line now shows.
    expect(find.text(spoken.single), findsWidgets);
  });

  testWidgets('an undecodable state is said in plain words', (tester) async {
    final entity = EntityDto(
      options: const [],
      name: 'Boost',
      platform: 'switch',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        _fixedAction('turn_on', 'turn_on'),
        _fixedAction('turn_off', 'turn_off'),
      ],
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
    expect(find.textContaining('format block'), findsNothing);
    expect(find.textContaining('spec'), findsNothing);
  });
}
