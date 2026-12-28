// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Four devices from the vendored catalogue to the bytes on the air, with only
// the radio standing in. Controls are found by their kind and position, since
// what they are called is the catalogue's to change.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/ble_discovered_service.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/device_description_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_match_provider.dart';
import 'package:liberated_bread_mobile/providers/device_spec_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_choice_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/ble_credentials.dart';
import 'package:liberated_bread_mobile/services/device_credential_store.dart';
import 'package:liberated_bread_mobile/services/dohm_ble_service.dart';
import 'package:liberated_bread_mobile/services/hunter_node_ble_service.dart';
import 'package:liberated_bread_mobile/services/number_registry.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/device_control_panel.dart';
import 'package:liberated_bread_mobile/widgets/entity_cards/ble_entity_action_card.dart';
import 'package:liberated_bread_mobile/widgets/setpoint_control_card.dart';
import 'package:liberated_bread_mobile/widgets/switch_control_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/in_memory_settings_store.dart';
import '../fakes/scripted_ble_service.dart';
import '../helpers/host_rust_lib.dart';
import '../helpers/vendored_spec.dart';

const _device = '01:02:03:04:05:06';
const _anovaState = '54e53c60-367a-4783-a5c1-b1770c54142b';
const _boseAudio = '1cbd5f8f-6c18-4309-9354-703e7d42a74e';

List<int> _base64(String text) => ascii.encode(base64Encode(utf8.encode(text)));
String _unbase64(List<int> bytes) =>
    utf8.decode(base64Decode(ascii.decode(bytes)));

class _Bench {
  final WidgetTester tester;
  final ScriptedBleService radio;
  final DeviceSpecDto spec;
  final store = InMemorySettingsStore();

  _Bench(this.tester, this.radio, this.spec);

  /// Everything [file]'s spec describes, on a unit that has all of it.
  static Future<_Bench> open(
    WidgetTester tester,
    String file, {
    Map<String, List<int>> readValues = const {},
  }) async {
    tester.view.physicalSize = const Size(900, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (yaml, spec) = (await tester.runAsync(() async {
      final yaml = await vendoredSpec(file);
      return (yaml, await RealSpecCodec().loadDeviceSpec(yaml));
    }))!;
    final services = [
      for (final service in spec.services)
        BleDiscoveredService(
          uuid: service.uuid,
          characteristics: [
            for (final char in service.characteristics)
              BleDiscoveredCharacteristic(
                uuid: char.uuid,
                canRead: char.canRead,
                canWrite: char.canWrite,
                canNotify: char.canNotify,
              ),
          ],
        ),
    ];
    final bench = _Bench(
      tester,
      ScriptedBleService(servicesToReturn: services, readValues: readValues),
      spec,
    );
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    // The service every widget uses, layers and all, asked for the services
    // first as the device screen does.
    final ble = HunterNodeBleService(
      DohmBleService(bench.radio),
      pinOf: (id) => DeviceCredentialStore(
        bench.store,
      ).read(bleCredentialIdentity(id), 'pin'),
    );
    await ble.discoverServices(_device);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(bench.store),
          sharedPreferencesProvider.overrideWithValue(prefs),
          bleServiceProvider.overrideWithValue(ble),
          specCodecProvider.overrideWithValue(RealSpecCodec()),
          deviceSpecsProvider.overrideWith((ref) => {file: yaml}),
          numberRegistryProvider.overrideWith(
            (ref) => const NumberRegistry(
              addressBlocks: [],
              companyIds: RegistryTable.empty,
              serviceUuids: RegistryTable.empty,
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: DeviceControlPanel(
              deviceId: _device,
              deviceName: 'device',
              services: services,
            ),
          ),
        ),
      ),
    );
    // As if picked from the list of types: what a unit calls itself is the
    // matcher's business and its own tests'.
    await ProviderScope.containerOf(
      tester.element(find.byType(DeviceControlPanel)),
    ).read(specChoicesProvider.notifier).choose(_device, specKeyFor(spec));
    return bench;
  }

  /// The codec answers from a real isolate, which the fake clock never waits
  /// for.
  Future<void> until(bool Function() done, String what) async {
    for (var i = 0; i < 150; i++) {
      if (done()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    fail('waited for $what');
  }

  Future<void> appears(Finder finder) =>
      until(() => finder.evaluate().isNotEmpty, '$finder');

  /// Lets what the app does at intervals run out before the test ends.
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  /// Time for anything that should not happen to happen.
  Future<void> idle() async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// The card that sends [command].
  Finder card(String command) => find.byWidgetPredicate((widget) {
    final entity = switch (widget) {
      BleEntityActionCard(:final entity) => entity,
      SetpointControlCard(:final entity) => entity,
      SwitchControlCard(:final entity) => entity,
      _ => null,
    };
    return entity?.actions.any((a) => a.commandName == command) ?? false;
  });

  Finder within(String command, Finder what) =>
      find.descendant(of: card(command), matching: what);

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
  }

  Future<void> confirm() => tap(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
    ),
  );
}

void main() {
  var rustReady = false;
  setUpAll(() async => rustReady = await initHostRustLib());

  bool skipped() {
    if (!rustReady) markTestSkipped('Rust lib not loaded');
    return !rustReady;
  }

  group('a sous vide cooker', () {
    const anova = 'anova-precision-cooker-mini.yaml';
    String state(String state, [String? unit = 'C']) =>
        jsonEncode({'state': state, 'temperatureUnit': ?unit});

    testWidgets('is set to a temperature after a question', (tester) async {
      if (skipped()) return;
      final readValues = {_anovaState: _base64(state('idle'))};
      final bench = await _Bench.open(tester, anova, readValues: readValues);
      await bench.appears(bench.card('set_target_temperature'));
      expect(
        bench.within('set_target_temperature', find.byType(Slider)),
        findsNothing,
      );
      await bench.tap(
        bench.within('set_target_temperature', find.text('Set...')),
      );
      await bench.appears(find.byType(AlertDialog));
      await tester.enterText(
        find.byKey(const ValueKey('ask-setpoint')),
        '56,5',
      );
      await bench.confirm();
      await bench.until(() => bench.radio.writes.isNotEmpty, 'the write');
      expect(_unbase64(bench.radio.writes.single.value), '{"setpoint": 56.5}');
      await bench.close();
    });

    testWidgets('starts only on a yes and stops without one', (tester) async {
      if (skipped()) return;
      final readValues = {_anovaState: _base64(state('idle'))};
      final bench = await _Bench.open(tester, anova, readValues: readValues);
      await bench.appears(bench.card('start_cooking'));
      final start = bench.within(
        'start_cooking',
        find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      await bench.tap(start);
      await bench.appears(find.byType(AlertDialog));
      // Nothing entered is nothing sent.
      await bench.confirm();
      expect(find.byType(AlertDialog), findsOneWidget);
      await bench.tap(find.text('Cancel'));
      await bench.idle();
      expect(bench.radio.writes, isEmpty);

      await bench.tap(start);
      await bench.appears(find.byType(AlertDialog));
      await tester.enterText(find.byKey(const ValueKey('ask-setpoint')), '65');
      await tester.enterText(find.byKey(const ValueKey('ask-timer')), '3600');
      await bench.confirm();
      await bench.until(() => bench.radio.writes.isNotEmpty, 'the start');
      final sent =
          jsonDecode(_unbase64(bench.radio.writes.single.value)) as Map;
      expect(sent['command'], 'start');
      expect((sent['payload'] as Map)['setpoint'], 65);
      expect((sent['payload'] as Map)['timer'], 3600);

      bench.radio.writes.clear();
      await bench.idle();
      await bench.tap(
        bench
            .within(
              'stop_cooking',
              find.byWidgetPredicate((w) => w is ButtonStyleButton),
            )
            .last,
      );
      await bench.until(() => bench.radio.writes.isNotEmpty, 'the stop');
      expect(find.byType(AlertDialog), findsNothing);
      expect(_unbase64(bench.radio.writes.single.value), '{"command": "stop"}');
      await bench.close();
    });

    testWidgets('is sent nothing while its unit is unknown', (tester) async {
      if (skipped()) return;
      final readValues = {_anovaState: _base64(state('idle', null))};
      final bench = await _Bench.open(tester, anova, readValues: readValues);
      await bench.appears(bench.card('set_target_temperature'));
      await bench.tap(
        bench.within('set_target_temperature', find.text('Set...')),
      );
      await bench.appears(find.textContaining('which unit'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(bench.radio.writes, isEmpty);
      await bench.close();
    });

    testWidgets('is sent nothing if the unit changes meanwhile', (
      tester,
    ) async {
      if (skipped()) return;
      final readValues = {_anovaState: _base64(state('idle'))};
      final bench = await _Bench.open(tester, anova, readValues: readValues);
      await bench.appears(bench.card('set_target_temperature'));
      await bench.tap(
        bench.within('set_target_temperature', find.text('Set...')),
      );
      await bench.appears(find.byType(AlertDialog));
      readValues[_anovaState] = _base64(state('idle', 'F'));
      await tester.enterText(find.byKey(const ValueKey('ask-setpoint')), '60');
      await bench.confirm();
      await bench.appears(find.textContaining('changed its unit'));
      expect(bench.radio.writes, isEmpty);
      await bench.close();
    });

    testWidgets('keeps its unit while it cooks', (tester) async {
      if (skipped()) return;
      final readValues = {_anovaState: _base64(state('cooking'))};
      final bench = await _Bench.open(tester, anova, readValues: readValues);
      await bench.appears(bench.card('set_temperature_unit'));
      await bench.tap(
        bench.within('set_temperature_unit', find.byType(ChoiceChip)).last,
      );
      await bench.idle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(bench.radio.writes, isEmpty);
      await bench.close();
    });
  });

  testWidgets('a sprinkler controller asks for its PIN, then waters', (
    tester,
  ) async {
    if (skipped()) return;
    final bench = await _Bench.open(tester, 'hunter-node-bt.yaml');
    final requests = <String>[];
    final partial = <int>[];
    bench.radio.onWrite = (char, value) {
      void answer(String reply) => bench.radio.notify(
        HunterNodeBleService.responseUuid,
        [...utf8.encode(reply), 0],
      );
      if (char == HunterNodeBleService.pinUuid) {
        return bench.radio.notify(char, [
          if (value.first == 0xad) ...[
            0xae,
            0,
            0x98,
            0xbe,
            0,
            0,
          ] else ...[
            0xa8, 0, 0, 0, 0, 0, //
          ],
        ]);
      }
      partial.addAll(value);
      final text = utf8.decode(partial);
      if ('{'.allMatches(text).length != '}'.allMatches(text).length) return;
      partial.clear();
      requests.add(text);
      answer(
        text.contains('Read')
            ? '{"Sensor":{"Battery":88},"State":{"ControllerState":"Idle"}}'
            : '{"Status":0}',
      );
    };
    final enter = find.text('Enter pin');
    await bench.appears(enter);
    await bench.idle();
    expect(bench.radio.writes, isEmpty, reason: 'there is no PIN to prove');

    await bench.tap(enter);
    await bench.appears(find.byType(AlertDialog));
    await tester.enterText(find.byType(TextField).last, '1234');
    await bench.confirm();
    await bench.appears(find.text('Forget saved keys'));
    await bench.appears(find.textContaining('88'));

    requests.clear();
    await bench.tap(
      bench.within(
        'start_station_1',
        find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    await bench.appears(find.byType(AlertDialog));
    expect(requests, isEmpty);
    await tester.enterText(find.byType(TextField).last, '90');
    await bench.confirm();
    await bench.until(() => requests.isNotEmpty, 'the start');
    expect(requests.first, '{"Manual":{"StationNumber":1,"RunTime":90}}');
    await bench.idle();
    requests.clear();
    await bench.tap(
      bench.within(
        'stop_all',
        find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    await bench.until(() => requests.isNotEmpty, 'the stop');
    expect(requests.first, '{"Manual":{"StopAll":true}}');
    await bench.idle();
    await bench.close();
  });

  testWidgets('a noise machine shows and changes its state', (tester) async {
    if (skipped()) return;
    final bench = await _Bench.open(tester, 'yogasleep-dohm-connect.yaml');
    var power = 1;
    bench.radio.onWrite = (char, value) {
      final line = ascii.decode(value);
      if (line.startsWith('M,')) power = line.contains(r',1$') ? 1 : 0;
      bench.radio.notify(
        char,
        ascii.encode(switch (line[0]) {
          'i' => r'I,00532A$',
          'm' => 'M,$power\$',
          's' => r'S,04$',
          _ => r'OK$',
        }),
      );
    };
    Switch toggle() =>
        tester.widget(bench.within('power_off', find.byType(Switch)));
    await bench.appears(bench.within('power_off', find.byType(Switch)));
    await bench.until(() => toggle().value, 'the power state');
    Slider speed() =>
        tester.widget(bench.within('set_speed', find.byType(Slider)));
    await bench.until(() => speed().value == 4, 'the fan speed');

    await bench.tap(bench.within('power_off', find.byType(Switch)));
    await bench.until(() => power == 0, 'the off');
    await bench.until(() => !toggle().value, 'the switch to follow');
    expect(speed().value, 4);
    await bench.idle();
    await bench.close();
  });

  testWidgets('a volume goes out inside the frame just read', (tester) async {
    if (skipped()) return;
    final readValues = {
      _boseAudio: [1, 50, 0x4f, 0x7b, 0x10, 0x0e, 0, 0, 0, 0, 0, 0],
    };
    final bench = await _Bench.open(
      tester,
      'bose-sleepbuds-ii.yaml',
      readValues: readValues,
    );
    final slider = bench.within('set_volume', find.byType(Slider));
    await bench.appears(slider);
    await bench.until(
      () => tester.widget<Slider>(slider).value == 50,
      'the volume',
    );
    // The timer has moved on since the card read it.
    readValues[_boseAudio] = [1, 50, 0x4f, 0x7b, 0x0f, 0x0e, 0, 0, 0, 0, 0, 0];
    tester.widget<Slider>(slider).onChangeEnd!(20);
    await bench.until(() => bench.radio.writes.isNotEmpty, 'the write');
    expect(bench.radio.writes.single.value, [
      1, 20, 0x4f, 0x7b, 0x0f, 0x0e, 0, 0, 0, 0, 0, 0, //
    ]);
    await bench.idle();
    await bench.close();
  });
}
