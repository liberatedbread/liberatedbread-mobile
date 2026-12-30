// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The °C / °F setting: what it changes on screen, and that it changes nothing
// a device is sent, the history keeps or Home Assistant is told.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/temperature_display.dart';
import 'package:liberated_bread_mobile/models/ha_config.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/providers/temperature_unit_provider.dart';
import 'package:liberated_bread_mobile/screens/temperature_unit_screen.dart';
import 'package:liberated_bread_mobile/services/ha_sensor_forwarder.dart';
import 'package:liberated_bread_mobile/services/reading_history_store.dart';
import 'package:liberated_bread_mobile/services/reading_recorder.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/decoded_value_widget.dart';
import 'package:liberated_bread_mobile/widgets/entity_sensor_card.dart';
import 'package:liberated_bread_mobile/widgets/reading_history_card.dart';
import 'package:liberated_bread_mobile/widgets/setpoint_control_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_ha_api_client.dart';
import '../fakes/fake_spec_codec.dart';

const _char = '2a6e';

EntityDto _entity(String name, {bool setpoint = false}) => EntityDto(
  options: const [],
  name: name,
  platform: setpoint ? 'number' : 'sensor',
  deviceClass: 'temperature',
  unit: 'C',
  stateCharacteristic: _char,
  canNotify: false,
  hasFormat: true,
  onWhenNonzero: false,
  actions: [
    if (setpoint)
      const EntityActionDto(
        fixedParams: {},
        role: 'set_value',
        serviceUuid: 's',
        characteristicUuid: _char,
        userParams: [],
      ),
  ],
  setpointMin: setpoint ? 40 : null,
  setpointMax: setpoint ? 70 : null,
  setpointStep: setpoint ? 1 : null,
  variants: const [],
);

FakeSpecCodec _codec({String? unitSource}) => FakeSpecCodec(
  decoded: [
    DecodedValueDto(
      name: 'temperature',
      valueType: 'uint',
      display: '57',
      uintValue: 57,
      rawNumber: 57,
      decodedNumber: 57,
      decodedText: '57',
      decimals: 0,
      unit: 'C',
      unitSource: unitSource,
    ),
  ],
);

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      TemperatureUnitNotifier.key: 'fahrenheit',
    });
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    FakeSpecCodec? codec,
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bleServiceProvider.overrideWithValue(
            FakeBleService(
              readValues: const {
                _char: [57],
              },
            ),
          ),
          specCodecProvider.overrideWithValue(codec ?? _codec()),
          ...overrides,
        ],
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget sensor(String name, {ReadingRecorder? recorder}) => EntitySensorCard(
    deviceId: 'd',
    serviceUuid: 's',
    entity: _entity(name),
    specYaml: 'y',
    recorder: recorder,
  );

  testWidgets('a reading is converted, and kept as the device gave it', (
    tester,
  ) async {
    final kept = <SavedReading>[];
    await pump(
      tester,
      sensor(
        'Probe',
        recorder: ReadingRecorder(
          deviceName: 'd',
          specYaml: 'y',
          entities: [(entity: _entity('Probe'), policy: RecordPolicy.sampled)],
          codec: _codec(),
          onReading: kept.add,
        ),
      ),
    );
    expect(find.text('135'), findsOneWidget);
    expect(find.text('°F'), findsOneWidget);
    final reading = kept.single;
    expect((reading.text, reading.value, reading.unit), ('57', 57, '°C'));
  });

  testWidgets('an offset and a unit the device decides are left alone', (
    tester,
  ) async {
    await pump(tester, sensor('Temperature Offset'));
    expect(find.text('57'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      sensor('Probe'),
      codec: _codec(unitSource: 'device_setting'),
    );
    expect(find.text('57'), findsOneWidget);
  });

  testWidgets('a setpoint is chosen and sent in the device\'s own unit', (
    tester,
  ) async {
    final codec = _codec();
    await pump(
      tester,
      SetpointControlCard(
        deviceId: 'd',
        stateServiceUuid: 's',
        entity: _entity('Target', setpoint: true),
        specYaml: 'y',
      ),
      codec: codec,
    );
    expect(find.text('135'), findsOneWidget, reason: 'the reading');
    expect(find.text('57 °C (135 °F)'), findsOneWidget);

    final slider = tester.widget<Slider>(find.byType(Slider));
    expect((slider.min, slider.max, slider.divisions), (40, 70, 30));
    expect(slider.semanticFormatterCallback!(60), 'Target 60 °C (140 °F)');
    slider.onChanged!(60);
    await tester.pump();
    expect(find.text('60 °C (140 °F)'), findsOneWidget);
    slider.onChangeEnd!(60);
    await tester.pumpAndSettle();
    expect(codec.encodeEntityValueCalls.single.value, 60);
  });

  testWidgets('the GATT browser converts, Home Assistant is told the same', (
    tester,
  ) async {
    final api = FakeHaApiClient();
    final forwarder = HaSensorForwarder(
      api: api,
      readConfig: () async => const HaConfig(
        baseUrl: 'http://ha.local:8123',
        token: 't',
        deviceId: 'app1',
        webhookId: 'wh1',
      ),
      minSendInterval: Duration.zero,
    );
    await pump(
      tester,
      const DecodedValueWidget(
        deviceId: 'd',
        serviceUuid: 's',
        specYaml: 'y',
        specChar: CharacteristicDto(
          uuid: _char,
          name: 'Temperature',
          canRead: true,
          canWrite: false,
          canNotify: false,
          commands: [],
          formatFields: [],
        ),
        canRead: true,
        canNotify: false,
      ),
      overrides: [haForwarderProvider.overrideWithValue(forwarder)],
    );
    expect(find.text('Temperature: 135 °F'), findsOneWidget);
    await forwarder.idle;
    expect(api.stateUpdates.single.single.state, 57);
  });

  testWidgets('the history follows the setting', (tester) async {
    await ReadingHistoryStore(prefs).save('d', [
      for (final value in [30, 20, 10])
        SavedReading(
          text: '$value',
          unit: '°C',
          entity: 'Probe',
          value: value.toDouble(),
          at: DateTime(2025),
        ),
    ]);
    await pump(tester, const ReadingHistoryCard(deviceId: 'd'));
    expect(find.text('86 °F'), findsOneWidget);
    expect(find.text('Probe: 50 → 86 °F'), findsOneWidget);
    expect(ReadingHistoryStore(prefs).load('d').first.unit, '°C');
  });

  testWidgets('the setting is remembered', (tester) async {
    await pump(tester, const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const MaterialApp(home: TemperatureUnitScreen()),
      ),
    );
    await tester.tap(find.text(TemperatureUnit.celsius.label));
    await tester.pumpAndSettle();
    expect(prefs.getString(TemperatureUnitNotifier.key), 'celsius');
  });
}
