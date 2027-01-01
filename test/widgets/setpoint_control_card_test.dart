// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/decoded_number.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/setpoint_control_card.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/status_beside_card.dart';

const _stateChar = '90759319-1668-44da-9ef3-492d593bd1e5';

EntityActionDto _setValue({String? command}) => EntityActionDto(
  fixedParams: const {},
  role: 'set_value',
  serviceUuid: '0313fb4e-198b-4f64-a883-52b218c10ccc',
  characteristicUuid: _stateChar,
  commandName: command,
  userParams: const [],
);

/// Gerbing's resolved shape: a 0-100% heat channel written directly, read
/// back through the same characteristic.
EntityDto _heatEntity({bool writable = true}) => EntityDto(
  options: const [],
  name: 'Heat Level 1',
  platform: 'number',
  unit: '%',
  stateCharacteristic: _stateChar,
  canNotify: false,
  hasFormat: true,
  valueField: 'heat_percent',
  onWhenNonzero: false,
  actions: writable ? [_setValue()] : const [],
  setpointMin: 0,
  setpointMax: 100,
  setpointStep: 1,
  variants: const [],
);

/// Not the shared `maybeBesideStatus`: this suite has always put the lone
/// card in a scroll view as well, and that is kept as it was.
Widget _maybeBesideStatus(Widget card, String? svc) =>
    svc == null ? SingleChildScrollView(child: card) : besideStatus(card, svc);

Widget _wrap(
  EntityDto entity, {
  required FakeSpecCodec codec,
  required FakeBleService ble,
  String? stateServiceUuid = 's',
  String? statusServiceUuid,
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(ble),
    specCodecProvider.overrideWithValue(codec),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: _maybeBesideStatus(
        SetpointControlCard(
          deviceId: 'd',
          stateServiceUuid: stateServiceUuid,
          entity: entity,
          specYaml: 'y',
        ),
        statusServiceUuid,
      ),
    ),
  ),
);

FakeSpecCodec _codecReading(
  int raw, {
  double? scale,
  double? valueOffset,
  String? unit,
  String? unitSource,
}) => FakeSpecCodec(
  decoded: [
    DecodedValueDto(
      name: 'heat_percent',
      valueType: 'uint',
      display: '$raw',
      uintValue: raw,
      // Shaped the way the Rust decoder fills a DTO in: the transform is
      // applied there, and the card reads the answer.
      rawNumber: raw.toDouble(),
      decodedNumber: raw * (scale ?? 1.0) + (valueOffset ?? 0.0),
      decodedText: (raw * (scale ?? 1.0) + (valueOffset ?? 0.0))
          .toStringAsFixed(
            decimalsForTransform(scale: scale, valueOffset: valueOffset),
          ),
      decimals: decimalsForTransform(scale: scale, valueOffset: valueOffset),
      scale: scale,
      valueOffset: valueOffset,
      unit: unit,
      unitSource: unitSource,
    ),
  ],
  entityWrite: EntityWriteDto(
    serviceUuid: 's',
    characteristicUuid: _stateChar,
    bytes: Uint8List.fromList([60]),
  ),
);

void main() {
  testWidgets('a setpoint sent from the card re-reads the Status in the '
      'same service', (tester) async {
    // Only the typed command card bumped the same-service re-read, so a
    // Status beside this card stayed on its first read after a send. Fails
    // on the old card: one read.
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(
        _heatEntity(),
        codec: _codecReading(40),
        ble: ble,
        // Where the codec's entity write lands.
        statusServiceUuid: 's',
      ),
    );
    await tester.pumpAndSettle();
    int statusReads() =>
        ble.reads.where((r) => r.charUuid == statusChar).length;
    expect(statusReads(), 1);

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();

    expect(ble.writes, hasLength(1));
    expect(statusReads(), 2);
  });

  testWidgets('the card\'s own headline re-reads after its write', (
    tester,
  ) async {
    // Gerbing's Heat Level: read+write, no notify. Only the GATT browser's
    // reader listened for writes, so the headline kept its first read (40)
    // for the whole session after the user set a new value. The write goes
    // to a different service than the state is read from, so this also
    // covers the card bumping its own state service. Fails on the old
    // card: the headline still says 40.
    final device = <String, List<int>>{
      _stateChar: [40],
    };
    final ble = FakeBleService(readValues: device);
    final codec = FakeSpecCodec(
      decodedFor: (_, bytes) => [
        DecodedValueDto(
          name: 'heat_percent',
          valueType: 'uint',
          display: '${bytes.first}',
          uintValue: bytes.first,
          rawNumber: bytes.first.toDouble(),
          decodedNumber: bytes.first.toDouble(),
          decodedText: '${bytes.first}',
          decimals: 0,
        ),
      ],
      entityWrite: EntityWriteDto(
        serviceUuid: 'cmd',
        characteristicUuid: _stateChar,
        bytes: Uint8List.fromList([80]),
      ),
    );
    await tester.pumpWidget(_wrap(_heatEntity(), codec: codec, ble: ble));
    await tester.pumpAndSettle();
    expect(find.text('40'), findsOneWidget);

    // The device takes the value; its next read reports it.
    device[_stateChar] = [80];
    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();

    expect(ble.writes, hasLength(1));
    expect(find.text('40'), findsNothing);
    expect(find.text('80'), findsOneWidget);
  });

  testWidgets('shows the live reading and a slider bounded by the spec', (
    tester,
  ) async {
    final codec = _codecReading(40);
    await tester.pumpWidget(
      _wrap(_heatEntity(), codec: codec, ble: FakeBleService()),
    );
    await tester.pumpAndSettle();

    expect(find.text('40'), findsOneWidget);
    expect(find.text('%'), findsOneWidget);
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, 0);
    expect(slider.max, 100);
    expect(slider.value, 40, reason: 'the control opens where the device is');
    expect(slider.divisions, 100, reason: 'step 1 over a 0-100 range');
  });

  testWidgets('sends the chosen value in decoded units on release', (
    tester,
  ) async {
    final codec = _codecReading(40);
    final ble = FakeBleService();
    await tester.pumpWidget(_wrap(_heatEntity(), codec: codec, ble: ble));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();

    expect(codec.encodeEntityValueCalls, hasLength(1));
    final call = codec.encodeEntityValueCalls.single;
    expect(call.entityName, 'Heat Level 1');
    // Dragged to the far end of a 0-100 slider.
    expect(call.value, 100);
    // The codec decides the bytes AND the target; the card just writes them.
    expect(ble.writes.single.charUuid, _stateChar);
    expect(ble.writes.single.value, [60]);
  });

  testWidgets('dragging does not write until the gesture ends', (tester) async {
    // Each change is a BLE write; a per-frame send would flood the device.
    final codec = _codecReading(40);
    final ble = FakeBleService();
    await tester.pumpWidget(_wrap(_heatEntity(), codec: codec, ble: ble));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(codec.encodeEntityValueCalls, isEmpty);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(codec.encodeEntityValueCalls, hasLength(1));
  });

  testWidgets('applies scale and offset to the displayed reading', (
    tester,
  ) async {
    // Gerbing's thermometer: value = raw * 0.5 + 85 °F. Raw 100 is 135 °F,
    // and dropping the offset would read 50.
    const entity = EntityDto(
      options: [],
      name: 'Temperature Channel 1',
      platform: 'number',
      deviceClass: 'temperature',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      valueField: 'heat_percent',
      onWhenNonzero: false,
      actions: [],
      variants: [],
    );
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: _codecReading(100, scale: 0.5, valueOffset: 85, unit: '°F'),
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('135'), findsOneWidget);
    expect(find.text('50'), findsNothing);
    expect(find.text('100'), findsNothing);
  });

  testWidgets('a read-only setpoint states its range instead of a control', (
    tester,
  ) async {
    // Ember's target temperature: its bytes cannot be encoded yet, but the
    // declared 49-63 °C range is still worth telling the user.
    const entity = EntityDto(
      options: [],
      name: 'Target Temperature',
      platform: 'number',
      deviceClass: 'temperature',
      unit: 'C',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      valueField: 'heat_percent',
      valueScale: 0.01,
      onWhenNonzero: false,
      actions: [],
      setpointMin: 49,
      setpointMax: 63,
      variants: [],
    );
    await tester.pumpWidget(
      _wrap(entity, codec: _codecReading(5500), ble: FakeBleService()),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Slider), findsNothing);
    // 5500 centidegrees, shown to the 0.5 resolution a 49-63 range implies.
    expect(find.text('55.0'), findsOneWidget);
    expect(find.textContaining("but the app can't set it yet"), findsOneWidget);
    expect(find.textContaining('49'), findsOneWidget);
  });

  group('bounds a spec cannot make a range out of', () {
    /// A writable setpoint with whatever bounds a case wants to try.
    EntityDto boundedEntity({double? min, double? max, double? step}) =>
        EntityDto(
          options: const [],
          name: 'Heat Level 1',
          platform: 'number',
          unit: '%',
          stateCharacteristic: _stateChar,
          canNotify: false,
          hasFormat: true,
          valueField: 'heat_percent',
          onWhenNonzero: false,
          actions: [_setValue()],
          setpointMin: min,
          setpointMax: max,
          setpointStep: step,
          variants: const [],
        );

    testWidgets('inverted bounds fall back to steppers instead of throwing', (
      tester,
    ) async {
      // `Slider` asserts min <= max and `num.clamp` throws on an inverted
      // range, so this used to take the whole device panel down. Specs load
      // from arbitrary remote pack URLs and the Rust parser validates command
      // PARAMETER bounds, not entity min/max — and an entity declaring `min`
      // alone can invert on its own, when the fallback `max` comes from the
      // bound field's raw range mapped through a scale below 1.
      await tester.pumpWidget(
        _wrap(
          boundedEntity(min: 100, max: 2.55),
          codec: _codecReading(40),
          ble: FakeBleService(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(Slider), findsNothing);
      expect(
        find.text('Set'),
        findsOneWidget,
        reason: 'the unbounded stepper control is the honest fallback',
      );
    });

    testWidgets('zero-width bounds fall back too', (tester) async {
      await tester.pumpWidget(
        _wrap(
          boundedEntity(min: 50, max: 50),
          codec: _codecReading(40),
          ble: FakeBleService(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(Slider), findsNothing);
    });

    testWidgets('a read-only entity with inverted bounds states nothing', (
      tester,
    ) async {
      // The "Accepts 100–2.55" line would be the same nonsense in prose.
      const entity = EntityDto(
        options: [],
        name: 'Target',
        platform: 'number',
        unit: '%',
        stateCharacteristic: _stateChar,
        canNotify: false,
        hasFormat: true,
        valueField: 'heat_percent',
        onWhenNonzero: false,
        actions: [],
        setpointMin: 100,
        setpointMax: 2.55,
        variants: [],
      );
      await tester.pumpWidget(
        _wrap(entity, codec: _codecReading(40), ble: FakeBleService()),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining("but the app can't set it yet"), findsNothing);
    });

    testWidgets('a range finer than the screen becomes a continuous slider', (
      tester,
    ) async {
      // A uint32 direct-write setpoint stepped by 1 asks for 4.3 billion
      // discrete stops. Divisions are capped rather than handed through.
      await tester.pumpWidget(
        _wrap(
          boundedEntity(min: 0, max: 4294967295, step: 1),
          codec: _codecReading(40),
          ble: FakeBleService(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.divisions, isNull);
    });
  });

  testWidgets('a write-only setpoint says the current value is unknown', (
    tester,
  ) async {
    final entity = EntityDto(
      options: const [],
      name: 'Heat Level 1',
      platform: 'number',
      unit: '%',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_setValue()],
      setpointMin: 0,
      setpointMax: 100,
      setpointStep: 1,
      variants: const [],
    );
    final codec = _codecReading(0);
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: codec,
        ble: FakeBleService(),
        stateServiceUuid: null,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Current value unknown'), findsOneWidget);
    expect(
      find.byType(Slider),
      findsOneWidget,
      reason: 'not knowing the state does not stop us setting it',
    );
  });

  testWidgets('marks a unit that follows a device setting', (tester) async {
    // The Inkbird iBBQ sends raw numbers in whichever unit it is set to, so
    // the reading must not present its unit as fact.
    await tester.pumpWidget(
      _wrap(
        _heatEntity(writable: false),
        codec: _codecReading(165, unit: 'C', unitSource: 'device_setting'),
        ble: FakeBleService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byTooltip(
        'The device decides this unit; it is not fixed by the '
        'protocol.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a rejected value surfaces instead of looking applied', (
    tester,
  ) async {
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'heat_percent',
          valueType: 'uint',
          display: '40',
          uintValue: 40,
          rawNumber: 40.0,
          decodedNumber: 40.0,
          decodedText: '40',
          decimals: 0,
        ),
      ],
      encodeEntityValueError: StateError('out of range'),
    );
    final ble = FakeBleService();
    await tester.pumpWidget(_wrap(_heatEntity(), codec: codec, ble: ble));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();

    expect(
      ble.writes,
      isEmpty,
      reason: 'nothing is written when encoding fails',
    );
    expect(find.byType(SnackBar), findsOneWidget);
    expect(
      tester.widget<Slider>(find.byType(Slider)).value,
      40,
      reason: 'the slider goes back to the reading, not the refused value',
    );
  });

  testWidgets('a value the device refuses puts the slider back on the '
      'reading', (tester) async {
    // The write itself refused, past the codec: the slider sat at 100 over
    // a device still at 40, as the network screen's did before it learned
    // the same rule.
    final ble = FakeBleService(writeError: Exception('GATT_ERROR'));
    await tester.pumpWidget(
      _wrap(_heatEntity(), codec: _codecReading(40), ble: ble),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 40);
  });

  testWidgets('a write the device never answered keeps the value it was '
      'sent', (tester) async {
    // A timeout is not a refusal: the device may have taken the value, so
    // drawing the old one back would be the guess in the other direction.
    final ble = FakeBleService(
      writeError: const BleCharacteristicSilentException(),
    );
    await tester.pumpWidget(
      _wrap(_heatEntity(), codec: _codecReading(40), ble: ble),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 100);
  });

  testWidgets('another action failing leaves the setpoint where it was set', (
    tester,
  ) async {
    // Only a send that carried the setpoint can take it back: a refused
    // power toggle says nothing about the heat level.
    final entity = EntityDto(
      options: const [],
      name: 'Heat Level 1',
      platform: 'number',
      unit: '%',
      stateCharacteristic: _stateChar,
      canNotify: false,
      hasFormat: true,
      valueField: 'heat_percent',
      onWhenNonzero: false,
      actions: [
        _setValue(),
        const EntityActionDto(
          fixedParams: {},
          role: 'turn_on',
          serviceUuid: 's',
          characteristicUuid: _stateChar,
          commandName: 'power_on',
          userParams: [],
        ),
      ],
      setpointMin: 0,
      setpointMax: 100,
      setpointStep: 1,
      variants: const [],
    );
    final ble = FakeBleService();
    await tester.pumpWidget(_wrap(entity, codec: _codecReading(40), ble: ble));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(ble.writes, hasLength(1));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 100);

    ble.writeError = Exception('GATT_ERROR');
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 100);
  });

  testWidgets('a refused value on a write-only setpoint goes back to the last '
      'one it took', (tester) async {
    // No reading to fall back on, so the slider returns to what the device
    // last accepted rather than holding the value it turned down.
    final entity = EntityDto(
      options: const [],
      name: 'Heat Level 1',
      platform: 'number',
      unit: '%',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_setValue()],
      setpointMin: 0,
      setpointMax: 100,
      setpointStep: 1,
      variants: const [],
    );
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(entity, codec: _codecReading(0), ble: ble, stateServiceUuid: null),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 100);

    ble.writeError = Exception('GATT_ERROR');
    await tester.drag(find.byType(Slider), const Offset(-200, 0));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsWidgets);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 100);
  });

  testWidgets('without a declared range the control offers steppers', (
    tester,
  ) async {
    // No min/max means a slider would be inventing bounds.
    final entity = EntityDto(
      options: const [],
      name: 'Animation Speed',
      platform: 'number',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_setValue(command: 'set_speed')],
      variants: const [],
    );
    final codec = _codecReading(0);
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(entity, codec: codec, ble: ble, stateServiceUuid: null),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(
      codec.encodeEntityValueCalls,
      isEmpty,
      reason: 'nudging stages a value; Set sends it',
    );

    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    expect(codec.encodeEntityValueCalls, hasLength(1));
    expect(ble.writes, hasLength(1));
  });

  testWidgets('a number with no upper limit can be typed', (tester) async {
    final entity = EntityDto(
      options: const [],
      name: 'Timer',
      platform: 'number',
      unit: 'min',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [_setValue(command: 'set_timer')],
      setpointMin: 0,
      setpointStep: 1,
      variants: const [],
    );
    final codec = _codecReading(0);
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: codec,
        ble: FakeBleService(),
        stateServiceUuid: null,
      ),
    );
    await tester.tap(find.text('Set to 0'));
    await tester.pumpAndSettle();
    for (final (typed, problem) in [
      ('-1', 'At least 0.'),
      ('1.5', 'In steps of 1.'),
      ('two hours', 'Enter a number.'),
    ]) {
      await tester.enterText(find.byType(TextField), typed);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text(problem), findsOneWidget, reason: typed);
    }
    await tester.enterText(find.byType(TextField), '120');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Set to 120'), findsOneWidget);
    expect(codec.encodeEntityValueCalls, isEmpty);

    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    expect(codec.encodeEntityValueCalls.single.value, 120);
  });

  testWidgets('the slider says its unit aloud, and the title is a heading', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(_heatEntity(), codec: _codecReading(40), ble: FakeBleService()),
    );
    await tester.pumpAndSettle();

    final slider = tester.widget<Slider>(find.byType(Slider));
    // Old code: "Heat Level 1 40" — forty what?
    expect(slider.semanticFormatterCallback!(40), 'Heat Level 1 40 %');
    expect(slider.label, endsWith('%'));
    expect(
      tester.getSemantics(find.text('Heat Level 1')),
      isSemantics(isHeader: true),
    );
    handle.dispose();
  });

  testWidgets('a value that starts something asks, and its stop never does', (
    tester,
  ) async {
    const current = EntityDto(
      options: [],
      name: 'Charging current',
      platform: 'number',
      unit: 'A',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        EntityActionDto(
          fixedParams: {},
          role: 'set_value',
          serviceUuid: 's',
          characteristicUuid: _stateChar,
          commandName: 'set_current',
          userParams: ['amps'],
          askFirst: AskFirstDto(
            message: 'The car can start to charge.',
            confirmLabel: 'Start',
            params: [],
            // As the charger's handler declares: 0 A is a stop.
            stopWhen: {'amps': 0},
          ),
        ),
      ],
      setpointMin: 0,
      setpointMax: 32,
      setpointStep: 1,
      variants: [],
    );
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(current, codec: FakeSpecCodec(), ble: ble, stateServiceUuid: null),
    );
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    Future<void> slideTo(double value) async {
      tester.widget<Slider>(slider).onChanged!(value);
      await tester.pump();
      tester.widget<Slider>(slider).onChangeEnd!(value);
      await tester.pumpAndSettle();
    }

    await slideTo(16);
    expect(find.text('The car can start to charge.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(ble.writes, isEmpty);

    await slideTo(16);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(ble.writes, hasLength(1));

    await slideTo(0);
    expect(find.byType(AlertDialog), findsNothing);
    expect(ble.writes, hasLength(2));
  });

  testWidgets('a refused unclaimed value lets go of it', (tester) async {
    const entity = EntityDto(
      options: [],
      name: 'Dial',
      platform: 'number',
      canNotify: false,
      hasFormat: false,
      onWhenNonzero: false,
      actions: [
        EntityActionDto(
          fixedParams: {},
          role: 'set_level',
          serviceUuid: 's',
          characteristicUuid: _stateChar,
          commandName: 'set_level',
          userParams: ['level'],
          min: 0,
          max: 100,
        ),
      ],
      variants: [],
    );
    await tester.pumpWidget(
      _wrap(
        entity,
        codec: FakeSpecCodec(encodeError: StateError('refused')),
        ble: FakeBleService(),
        stateServiceUuid: null,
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
}
