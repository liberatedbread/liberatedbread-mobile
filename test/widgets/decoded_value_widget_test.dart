// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ha_config.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/providers/svc_report_provider.dart';
import 'package:liberated_bread_mobile/services/ble_service.dart';
import 'package:liberated_bread_mobile/services/ha_sensor_forwarder.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/decoded_value_widget.dart';

import '../fakes/fake_ble_service.dart';
import '../fakes/fake_ha_api_client.dart';
import '../fakes/fake_spec_codec.dart';

const _statusChar = CharacteristicDto(
  uuid: '0000fff2-0000-1000-8000-00805f9b34fb',
  name: 'Status',
  canRead: true,
  canWrite: false,
  canNotify: true,
  commands: [],
  formatFields: [
    FormatFieldDto(
      name: 'power_state',
      fieldType: 'bool',
      offset: 0,
      length: 1,
    ),
    FormatFieldDto(
      name: 'brightness',
      fieldType: 'uint8',
      offset: 1,
      length: 1,
    ),
  ],
);

const _batteryChar = CharacteristicDto(
  uuid: '00002a19-0000-1000-8000-00805f9b34fb',
  name: 'Battery Level',
  canRead: true,
  canWrite: false,
  canNotify: false,
  commands: [],
  formatFields: [
    FormatFieldDto(
      name: 'battery_percent',
      fieldType: 'uint8',
      offset: 0,
      length: 1,
    ),
  ],
);

Widget _wrap(
  Widget child, {
  required FakeBleService ble,
  required FakeSpecCodec codec,
  HaSensorForwarder? forwarder,
}) => ProviderScope(
  overrides: [
    bleServiceProvider.overrideWithValue(ble),
    specCodecProvider.overrideWithValue(codec),
    if (forwarder != null) haForwarderProvider.overrideWithValue(forwarder),
  ],
  child: MaterialApp(home: Scaffold(body: child)),
);

/// A registered Home Assistant forwarder over [api] that sends every value
/// at once: what a decode reaching the forward step would leave a trace in.
HaSensorForwarder _forwarder(FakeHaApiClient api) => HaSensorForwarder(
  api: api,
  readConfig: () async => const HaConfig(
    baseUrl: 'http://ha.local:8123',
    token: 't',
    deviceId: 'app1',
    webhookId: 'wh1',
  ),
  minSendInterval: Duration.zero,
);

/// A codec whose decodes finish only when the test says so, one Completer
/// per call in call order — to finish a later decode before an earlier one.
class _GatedCodec extends FakeSpecCodec {
  final List<Completer<List<DecodedValueDto>>> pending = [];
  final List<String?> specYamls = [];

  @override
  Future<List<DecodedValueDto>> decodeValue({
    String? specYaml,
    String? serviceUuid,
    required String charUuid,
    required List<int> bytes,
  }) {
    specYamls.add(specYaml);
    final c = Completer<List<DecodedValueDto>>();
    pending.add(c);
    return c.future;
  }
}

List<DecodedValueDto> _reading(String name, int raw) => [
  DecodedValueDto(
    name: name,
    valueType: 'uint',
    display: '$raw',
    uintValue: raw,
    rawNumber: raw.toDouble(),
    decodedNumber: raw.toDouble(),
    decodedText: '$raw',
    decimals: 0,
  ),
];

void main() {
  test(
    'a command that takes several writes sends them all, in order',
    () async {
      final ble = FakeBleService();
      final container = ProviderContainer(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          specCodecProvider.overrideWithValue(
            FakeSpecCodec(
              encodedWrites: [
                Uint8List.fromList([1, 2]),
                Uint8List.fromList([3]),
              ],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      var encoded = 0;
      await sendServiceCommand(
        container,
        deviceId: 'd',
        specYaml: 'y',
        serviceUuid: 's',
        charUuid: 'c',
        commandName: 'set_text',
        params: const {},
        onEncoded: () {
          encoded++;
          expect(ble.writes, isEmpty);
        },
      );
      expect(encoded, 1);
      expect(ble.writes.map((w) => w.value), [
        [1, 2],
        [3],
      ]);
    },
  );

  testWidgets('reads then shows decoded named fields', (tester) async {
    final ble = FakeBleService(
      readValues: const {
        '0000fff2-0000-1000-8000-00805f9b34fb': [1, 80],
      },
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
      ],
    );

    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _statusChar,
          canRead: true,
          canNotify: false,
        ),
        ble: ble,
        codec: codec,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Power state: on'), findsOneWidget);
    expect(find.text('Brightness: 80'), findsOneWidget);
  });

  testWidgets('renders a progress bar for battery-style fields', (
    tester,
  ) async {
    final ble = FakeBleService();
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'battery_percent',
          valueType: 'uint',
          display: '85',
          uintValue: 85,
          rawNumber: 85.0,
          decodedNumber: 85.0,
          decodedText: '85',
          decimals: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _batteryChar,
          canRead: true,
          canNotify: false,
        ),
        ble: ble,
        codec: codec,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Battery percent: 85'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('a battery field in other units gets no percentage bar', (
    tester,
  ) async {
    // R-109. The bar is a claim about a RANGE, and the name fallback made it
    // from a WORD: `battery_voltage` in millivolts matched `battery` and drew
    // a 0-100% bar pinned at full under a reading of 3700. A field that
    // declares its unit has already said it is not a percentage.
    final ble = FakeBleService();
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'battery_voltage',
          valueType: 'uint',
          display: '3700',
          uintValue: 3700,
          unit: 'mV',
          rawNumber: 3700.0,
          decodedNumber: 3700.0,
          decodedText: '3700',
          decimals: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _batteryChar,
          canRead: true,
          canNotify: false,
        ),
        ble: ble,
        codec: codec,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Battery voltage: 3700 mV'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('an unitless battery field outside 0..100 gets no bar', (
    tester,
  ) async {
    // The same claim, made without a unit to contradict it: a raw battery
    // count of 3700 is not 100%, and a bar clamped to full says it is.
    final ble = FakeBleService();
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'battery_raw',
          valueType: 'uint',
          display: '3700',
          uintValue: 3700,
          rawNumber: 3700.0,
          decodedNumber: 3700.0,
          decodedText: '3700',
          decimals: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _batteryChar,
          canRead: true,
          canNotify: false,
        ),
        ble: ble,
        codec: codec,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('a declared percent unit keeps its bar whatever it is called', (
    tester,
  ) async {
    // The other half of the rule: `unit: "%"` is the spec asserting the
    // scale, so the bar is drawn on a field whose name says nothing.
    final ble = FakeBleService();
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'tank_level',
          valueType: 'uint',
          display: '40',
          uintValue: 40,
          unit: '%',
          rawNumber: 40.0,
          decodedNumber: 40.0,
          decodedText: '40',
          decimals: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _batteryChar,
          canRead: true,
          canNotify: false,
        ),
        ble: ble,
        codec: codec,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tank level: 40 %'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      closeTo(0.4, 1e-9),
    );
  });

  testWidgets('forwards decoded values to Home Assistant when registered', (
    tester,
  ) async {
    final ble = FakeBleService(
      readValues: const {
        '0000fff2-0000-1000-8000-00805f9b34fb': [1, 80],
      },
    );
    final codec = FakeSpecCodec(
      decoded: const [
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
      ],
    );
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

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          specCodecProvider.overrideWithValue(codec),
          haForwarderProvider.overrideWithValue(forwarder),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: DecodedValueWidget(
              deviceId: 'd',
              serviceUuid: 's',
              specYaml: 'y',
              specChar: _statusChar,
              canRead: true,
              canNotify: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await forwarder.idle;

    expect(api.registeredSensors, hasLength(1));
    expect(api.registeredSensors.single.uniqueId, 'ogiot_d_fff2_brightness');
    expect(api.stateUpdates, hasLength(1));
    expect(api.stateUpdates.single.single.state, 80);
  });

  group('spec number semantics', () {
    /// Pump the browser over one decoded field and return nothing — the
    /// caller asserts on what rendered.
    Future<void> show(WidgetTester tester, DecodedValueDto value) async {
      await tester.pumpWidget(
        _wrap(
          const DecodedValueWidget(
            deviceId: 'd',
            serviceUuid: 's',
            specYaml: 'y',
            specChar: _statusChar,
            canRead: true,
            canNotify: false,
          ),
          ble: FakeBleService(),
          codec: FakeSpecCodec(decoded: [value]),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('applies the transform and names the unit', (tester) async {
      // This view printed `display` — the raw wire integer — while scale,
      // value_offset and unit all crossed the FFI beside it. The same
      // characteristic then read "2350" here and "23.50 °C" on the entity
      // card directly above it.
      await show(
        tester,
        const DecodedValueDto(
          name: 'temperature',
          valueType: 'int',
          display: '2350',
          intValue: 2350,
          rawNumber: 2350.0,
          decodedNumber: 23.5,
          decodedText: '23.50',
          decimals: 2,
          scale: 0.01,
          unit: '°C',
        ),
      );
      expect(find.text('Temperature: 23.50 °C'), findsOneWidget);
      expect(find.text('Temperature: 2350'), findsNothing);
    });

    testWidgets('applies an offset scaling', (tester) async {
      await show(
        tester,
        const DecodedValueDto(
          name: 'temp_raw',
          valueType: 'uint',
          display: '100',
          uintValue: 100,
          rawNumber: 100.0,
          decodedNumber: 135.0,
          decodedText: '135.0',
          decimals: 1,
          scale: 0.5,
          valueOffset: 85,
          unit: '°F',
        ),
      );
      expect(find.text('Temp raw: 135.0 °F'), findsOneWidget);
    });

    testWidgets('names an enumerated code and keeps the code beside it', (
      tester,
    ) async {
      // The browser shows both, unlike the entity card: someone reverse-
      // engineering a device needs the byte that produced the word.
      await show(
        tester,
        const DecodedValueDto(
          name: 'liquid_state',
          valueType: 'uint',
          display: '5',
          uintValue: 5,
          rawNumber: 5.0,
          decodedNumber: 5.0,
          decodedText: '5',
          decimals: 0,
          valueLabel: 'heating',
        ),
      );
      expect(find.text('Liquid state: heating (5)'), findsOneWidget);
    });

    testWidgets('a non-numeric status has no number or unit', (tester) async {
      await show(
        tester,
        const DecodedValueDto(
          name: 'probe_1_temp',
          valueType: 'string',
          display: 'disconnected',
          stringValue: 'disconnected',
          valueLabel: 'disconnected',
          unit: 'C',
        ),
      );

      expect(find.text('Probe 1 temp: disconnected'), findsOneWidget);
      expect(find.textContaining('-1.0'), findsNothing);
      expect(find.textContaining('disconnected ('), findsNothing);
      expect(find.textContaining('disconnected C'), findsNothing);
    });

    testWidgets('says a device-setting unit is not fixed by the protocol', (
      tester,
    ) async {
      // The Inkbird iBBQ sends whichever unit the device is set to, so
      // printing "165 °C" would be a guess dressed as a fact — and printing
      // a bare "165" would imply it is dimensionless.
      await show(
        tester,
        const DecodedValueDto(
          name: 'probe_1',
          valueType: 'uint',
          display: '165',
          uintValue: 165,
          rawNumber: 165.0,
          decodedNumber: 165.0,
          decodedText: '165',
          decimals: 0,
          unit: 'C',
          unitSource: 'device_setting',
        ),
      );
      expect(
        find.text('Probe 1: 165 (unit set on the device)'),
        findsOneWidget,
      );
    });

    testWidgets('a bool still reads as on/off, not 1', (tester) async {
      await show(
        tester,
        const DecodedValueDto(
          name: 'power_state',
          valueType: 'bool',
          display: 'on',
          boolValue: true,
        ),
      );
      expect(find.text('Power state: on'), findsOneWidget);
    });

    testWidgets('a scaled percentage fills its bar from the decoded value', (
      tester,
    ) async {
      // The bar is 0..100 in DECODED terms; driving it from the raw count
      // would peg a 50.0% reading (raw 500, scale 0.1) at full.
      await show(
        tester,
        const DecodedValueDto(
          name: 'charge',
          valueType: 'uint',
          display: '500',
          uintValue: 500,
          rawNumber: 500.0,
          decodedNumber: 50.0,
          decodedText: '50.0',
          decimals: 1,
          scale: 0.1,
          unit: '%',
        ),
      );
      expect(find.text('Charge: 50.0 %'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(0.5, 1e-9));
    });
  });

  // iOS test pass, 2026-11-30: a WalkingPad's 0xFE01 advertises read and
  // never answers one. The read's whole timeout is the cost of asking.
  testWidgets('a read the device never answers shows why, and a command in '
      'the service does not ask again', (tester) async {
    final ble = FakeBleService(
      readError: const BleCharacteristicSilentException.notifies(),
    );
    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'dev',
          serviceUuid: '0000fff0-0000-1000-8000-00805f9b34fb',
          specYaml: 'yaml',
          specChar: _statusChar,
          canRead: true,
          canNotify: false,
        ),
        ble: ble,
        codec: FakeSpecCodec(),
      ),
    );
    await tester.pumpAndSettle();

    // The service's own words, and no spinner left behind.
    expect(find.textContaining('updates by notification'), findsOneWidget);
    expect(find.text('Reading...'), findsNothing);
    expect(ble.reads, hasLength(1));

    // Every command sent to this service re-reads its readings. For a
    // characteristic that will not answer, that was a spinner for the whole
    // timeout after every button press.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DecodedValueWidget)),
    );
    await writeServiceCommand(
      container,
      deviceId: 'dev',
      serviceUuid: '0000fff0-0000-1000-8000-00805f9b34fb',
      charUuid: '0000fff1-0000-1000-8000-00805f9b34fb',
      bytes: const [1],
    );
    await tester.pumpAndSettle();
    expect(ble.reads, hasLength(1));
    expect(find.textContaining('updates by notification'), findsOneWidget);

    // Asking by hand still asks.
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(ble.reads, hasLength(2));
  });

  testWidgets('an ordinary failed read is still re-read after a command', (
    tester,
  ) async {
    // Only an unanswered read stops the automatic re-read: any other
    // failure (a refusal that a command may have lifted) is asked again.
    final ble = FakeBleService(readError: StateError('denied'));
    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'dev',
          serviceUuid: '0000fff0-0000-1000-8000-00805f9b34fb',
          specYaml: 'yaml',
          specChar: _statusChar,
          canRead: true,
          canNotify: false,
        ),
        ble: ble,
        codec: FakeSpecCodec(),
      ),
    );
    await tester.pumpAndSettle();
    expect(ble.reads, hasLength(1));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DecodedValueWidget)),
    );
    await writeServiceCommand(
      container,
      deviceId: 'dev',
      serviceUuid: '0000fff0-0000-1000-8000-00805f9b34fb',
      charUuid: '0000fff1-0000-1000-8000-00805f9b34fb',
      bytes: const [1],
    );
    await tester.pumpAndSettle();
    expect(ble.reads, hasLength(2));
  });

  testWidgets('Ember DSK is not read initially or after another characteristic '
      'is written, but its refresh button still reads it', (tester) async {
    const serviceUuid = 'fc543622-236c-4c94-8fa9-944a3e5353fa';
    const dskUuid = 'fc54000e-236c-4c94-8fa9-944a3e5353fa';
    const dskChar = CharacteristicDto(
      uuid: dskUuid,
      name: 'DSK',
      canRead: true,
      canWrite: false,
      canNotify: false,
      commands: [],
      formatFields: [
        FormatFieldDto(name: 'dsk', fieldType: 'bytes', offset: 0, length: 20),
      ],
    );
    final ble = FakeBleService();
    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'dev',
          serviceUuid: serviceUuid,
          specYaml: 'yaml',
          specChar: dskChar,
          canRead: true,
          canNotify: false,
        ),
        ble: ble,
        codec: FakeSpecCodec(),
      ),
    );
    await tester.pumpAndSettle();
    expect(ble.reads, isEmpty);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(DecodedValueWidget)),
    );
    await writeServiceCommand(
      container,
      deviceId: 'dev',
      serviceUuid: serviceUuid,
      charUuid: 'fc540014-236c-4c94-8fa9-944a3e5353fa',
      bytes: const [1, 2, 3, 4],
    );
    await tester.pumpAndSettle();
    expect(ble.reads, isEmpty);

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(ble.reads.map((read) => read.charUuid), [dskUuid]);
  });

  testWidgets('updates on a notify event', (tester) async {
    final controller = StreamController<List<int>>.broadcast();
    addTearDown(controller.close);
    final ble = FakeBleService(notifyStream: controller.stream);
    final codec = FakeSpecCodec(
      decoded: const [
        DecodedValueDto(
          name: 'brightness',
          valueType: 'uint',
          display: '42',
          uintValue: 42,
          rawNumber: 42.0,
          decodedNumber: 42.0,
          decodedText: '42',
          decimals: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _statusChar,
          canRead: false,
          canNotify: true,
        ),
        ble: ble,
        codec: codec,
      ),
    );
    await tester.pump();
    expect(find.text('Brightness: 42'), findsNothing);

    controller.add([0, 42]);
    await tester.pumpAndSettle();
    expect(find.text('Brightness: 42'), findsOneWidget);
  });

  testWidgets('an unmatched notification keeps the last decoded value', (
    tester,
  ) async {
    final controller = StreamController<List<int>>.broadcast();
    addTearDown(controller.close);
    final ble = FakeBleService(notifyStream: controller.stream);
    final codec = FakeSpecCodec(
      decodedFor: (charUuid, bytes) =>
          bytes.single == 1 ? _reading('brightness', 42) : const [],
    );

    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _statusChar,
          canRead: false,
          canNotify: true,
        ),
        ble: ble,
        codec: codec,
      ),
    );
    controller.add(const [1]);
    await tester.pumpAndSettle();
    expect(find.text('Brightness: 42'), findsOneWidget);

    controller.add(const [0]);
    await tester.pumpAndSettle();

    expect(find.text('Brightness: 42'), findsOneWidget);
    expect(find.text('(no value)'), findsNothing);
  });

  // F-055: the error and empty lines used Colors.red/grey literals, which
  // fail contrast on the light surface and ignore dark mode.
  testWidgets('error and empty states use theme roles, not literals', (
    tester,
  ) async {
    const widget = DecodedValueWidget(
      deviceId: 'd',
      serviceUuid: 's',
      specYaml: 'y',
      specChar: _statusChar,
      canRead: true,
      canNotify: false,
    );

    await tester.pumpWidget(
      _wrap(
        widget,
        ble: FakeBleService(readError: StateError('denied')),
        codec: FakeSpecCodec(),
      ),
    );
    await tester.pumpAndSettle();
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(
      tester.widget<Text>(find.textContaining('Error:')).style?.color,
      scheme.error,
    );

    // A fresh tree, not a rebuild: pumping the same widget shape reuses its
    // State and the first read (the error) would stay on screen.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _wrap(
        widget,
        ble: FakeBleService(
          readValues: const {
            '0000fff2-0000-1000-8000-00805f9b34fb': [1, 80],
          },
        ),
        codec: FakeSpecCodec(decoded: const []),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('(no value)')).style?.color,
      scheme.onSurfaceVariant,
    );
  });

  testWidgets('a read decoded after a newer notification does not replace '
      'it', (tester) async {
    // Old code: last decode to finish won, older reading back on screen.
    final notify = StreamController<List<int>>();
    addTearDown(notify.close);
    final ble = FakeBleService(
      readValues: const {
        '0000fff2-0000-1000-8000-00805f9b34fb': [10],
      },
      notifyStream: notify.stream,
    );
    final codec = _GatedCodec();
    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _statusChar,
          canRead: true,
          canNotify: true,
        ),
        ble: ble,
        codec: codec,
      ),
    );
    await tester.pump();
    expect(codec.pending, hasLength(1));
    notify.add(const [30]);
    await tester.pump();
    expect(codec.pending, hasLength(2));

    codec.pending[1].complete(_reading('brightness', 30));
    await tester.pump();
    codec.pending[0].complete(_reading('brightness', 10));
    await tester.pump();

    expect(find.text('Brightness: 30'), findsOneWidget);
    expect(find.text('Brightness: 10'), findsNothing);
  });

  testWidgets('an older notification failure does not hide a newer reading', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(notifyStream: notify.stream);
    final codec = _GatedCodec();
    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _statusChar,
          canRead: false,
          canNotify: true,
        ),
        ble: ble,
        codec: codec,
      ),
    );

    notify.add(const [10]);
    await tester.pump();
    notify.add(const [20]);
    await tester.pump();
    expect(codec.pending, hasLength(2));

    codec.pending[1].complete(_reading('brightness', 20));
    await tester.pump();
    codec.pending[0].completeError(StateError('stale malformed frame'));
    await tester.pumpAndSettle();

    expect(find.text('Brightness: 20'), findsOneWidget);
    expect(find.textContaining('Error:'), findsNothing);
  });

  testWidgets('didUpdateWidget follows canNotify in both directions', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(notifyStream: notify.stream);
    final codec = FakeSpecCodec(
      decodedFor: (_, bytes) => _reading('brightness', bytes.single),
    );
    Widget build(bool canNotify) => _wrap(
      DecodedValueWidget(
        deviceId: 'd',
        serviceUuid: 's',
        specYaml: 'y',
        specChar: _statusChar,
        canRead: false,
        canNotify: canNotify,
      ),
      ble: ble,
      codec: codec,
    );

    await tester.pumpWidget(build(true));
    notify.add(const [42]);
    await tester.pumpAndSettle();
    expect(find.text('Brightness: 42'), findsOneWidget);
    expect(ble.subscriptions, hasLength(1));

    await tester.pumpWidget(build(false));
    await tester.pump();
    expect(ble.cancelledSubscriptions, hasLength(1));
    notify.add(const [10]);
    await tester.pumpAndSettle();
    expect(codec.decodeCalls, hasLength(1));
    expect(find.text('Brightness: 42'), findsNothing);

    await tester.pumpWidget(build(true));
    await tester.pump();
    expect(ble.subscriptions, hasLength(2));
    notify.add(const [10]);
    await tester.pumpAndSettle();
    expect(find.text('Brightness: 10'), findsOneWidget);
    expect(codec.decodeCalls, hasLength(2));
  });

  testWidgets('disposal drops successful and failed decodes in flight', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      readValues: const {
        '0000fff2-0000-1000-8000-00805f9b34fb': [10],
      },
      notifyStream: notify.stream,
    );
    final codec = _GatedCodec();
    final api = FakeHaApiClient();
    final forwarder = _forwarder(api);
    await tester.pumpWidget(
      _wrap(
        const DecodedValueWidget(
          deviceId: 'd',
          serviceUuid: 's',
          specYaml: 'y',
          specChar: _statusChar,
          canRead: true,
          canNotify: true,
        ),
        ble: ble,
        codec: codec,
        forwarder: forwarder,
      ),
    );
    await tester.pump();
    notify.add(const [20]);
    await tester.pump();
    expect(codec.pending, hasLength(2));

    await tester.pumpWidget(const SizedBox());
    expect(ble.cancelledSubscriptions, hasLength(1));
    codec.pending[0].complete(_reading('brightness', 10));
    codec.pending[1].completeError(StateError('late malformed frame'));
    await tester.pumpAndSettle();
    await forwarder.idle;

    expect(tester.takeException(), isNull);
    // A widget that is gone forwards nothing it decodes afterwards.
    expect(api.stateUpdates, isEmpty);
  });

  testWidgets('a spec update resubscribes and rejects stale decodes', (
    tester,
  ) async {
    final notify = StreamController<List<int>>.broadcast();
    addTearDown(notify.close);
    final ble = FakeBleService(
      readValues: const {
        '0000fff2-0000-1000-8000-00805f9b34fb': [10],
      },
      notifyStream: notify.stream,
    );
    final codec = _GatedCodec();
    final api = FakeHaApiClient();
    final forwarder = _forwarder(api);
    Widget build(String specYaml) => _wrap(
      DecodedValueWidget(
        deviceId: 'd',
        serviceUuid: 's',
        specYaml: specYaml,
        specChar: _statusChar,
        canRead: true,
        canNotify: true,
      ),
      ble: ble,
      codec: codec,
      forwarder: forwarder,
    );

    await tester.pumpWidget(build('old'));
    await tester.pump();
    expect(codec.pending, hasLength(1));
    expect(codec.specYamls, ['old']);

    await tester.pumpWidget(build('new'));
    await tester.pump();
    expect(codec.pending, hasLength(2));
    expect(codec.specYamls, ['old', 'new']);
    expect(ble.subscriptions, hasLength(2));
    expect(ble.cancelledSubscriptions, hasLength(1));

    codec.pending[0].complete(_reading('old_reading', 10));
    await tester.pump();
    await forwarder.idle;
    expect(find.textContaining('Old reading'), findsNothing);
    // Nor is the stale decode forwarded to Home Assistant.
    expect(api.stateUpdates, isEmpty);

    notify.add(const [30]);
    await tester.pump();
    expect(codec.pending, hasLength(3));
    expect(codec.specYamls, ['old', 'new', 'new']);
    codec.pending[2].complete(_reading('new_reading', 30));
    await tester.pumpAndSettle();
    expect(find.text('New reading: 30'), findsOneWidget);

    codec.pending[1].complete(_reading('new_seed', 20));
    await tester.pumpAndSettle();
    expect(find.text('New reading: 30'), findsOneWidget);
    expect(find.textContaining('New seed'), findsNothing);
  });

  testWidgets('a value the spec cannot decode is recorded for the banner', (
    tester,
  ) async {
    final ble = FakeBleService(
      readValues: const {
        '0000fff2-0000-1000-8000-00805f9b34fb': [9, 9, 9],
      },
    );
    final codec = FakeSpecCodec(decodeError: Exception('expected 2 bytes'));
    late WidgetRef captured;
    await tester.pumpWidget(
      _wrap(
        Consumer(
          builder: (context, ref, _) {
            captured = ref;
            return const DecodedValueWidget(
              deviceId: 'd',
              serviceUuid: 's',
              specYaml: 'y',
              specChar: _statusChar,
              canRead: true,
              canNotify: false,
            );
          },
        ),
        ble: ble,
        codec: codec,
      ),
    );
    await tester.pumpAndSettle();
    final recorded = captured.read(
      responseAnomaliesProvider,
    )[bleAnomalyKey('d', 'y')];
    expect(recorded, hasLength(1));
    expect(recorded!.single.problem, 'undecodable_value');
    expect(recorded.single.where, 'gatt:fff2');
    expect(recorded.single.sample, '090909');
    expect(recorded.single.entity, 'Status');
    // Recorded against the spec it was decoded with, so a different spec
    // for the same device starts clean (the "Change" chooser).
    expect(
      captured.read(responseAnomaliesProvider)[bleAnomalyKey('d', 'other')],
      isNull,
    );
  });
}
