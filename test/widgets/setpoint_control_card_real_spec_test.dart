// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// End-to-end check of a spec-driven temperature control: a real CLIMATE
// entity, the real Rust codec over FFI, and the setpoint card the panel
// mounts for it. No fakes in the encode chain — the only thing that says
// "Comet Blue" is the YAML. This is the shape every BLE temp control takes
// (a `climate` or `number` entity with a set_value action), so proving one
// drives the card end to end is what "ready for the next thermostat" means.
//
// The specs are pinned copies under test/fixtures/specs/, taken verbatim from
// the vendored catalogue. The subject here is the card and the codec, not
// those two products, and upstream has flipped the heated gear's `advanced`
// flag both ways: reading the live files made each flip a test edit.
//
// Hotwired's heated gear is the counterpart, in both shapes: as pinned its
// heat level is an ordinary control and gets a slider; with set_heat flagged
// advanced the same card must offer no slider and still offer Off.
//
// Requires the host-target Rust library (cargo build + LD_LIBRARY_PATH, same
// as CI); tests are skipped if it isn't loaded.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/ble_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/setpoint_control_card.dart';

import '../fakes/fake_ble_service.dart';
import '../helpers/host_rust_lib.dart';
import '../helpers/vendored_spec.dart';

const _cometChar = '47e9ee2b-47e9-11e4-8939-164230d1df67';
const _hotwiredChar = '0000ffb1-0000-1000-8000-00805f9b34fb';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final codec = RealSpecCodec();
  late final String cometYaml;
  late final String hotwiredYaml;
  late final DeviceSpecDto comet;
  late final DeviceSpecDto hotwired;

  setUpAll(() async {
    await initHostRustLib();
    cometYaml = await fixtureSpec('eurotronic-comet-blue.yaml');
    hotwiredYaml = await fixtureSpec('hotwired-heated-gear.yaml');
    if (hostRustLibLoaded) {
      comet = await codec.loadDeviceSpec(cometYaml);
      hotwired = await codec.loadDeviceSpec(hotwiredYaml);
    }
  });

  Widget card(FakeBleService ble, EntityDto entity, String yaml) =>
      ProviderScope(
        overrides: [
          bleServiceProvider.overrideWithValue(ble),
          specCodecProvider.overrideWithValue(codec),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SetpointControlCard(
                deviceId: 'd',
                // No readable state wired up: this exercises the write path,
                // which is the half a brand-new thermostat needs first.
                stateServiceUuid: null,
                entity: entity,
                specYaml: yaml,
              ),
            ),
          ),
        ),
      );

  testWidgets('a spec\'s climate entity arrives with its bounds and action', (
    tester,
  ) async {
    if (skipUnlessRust()) return;

    final entity = comet.entities.firstWhere(
      (e) => e.name == 'Radiator Thermostat',
    );
    expect(entity.platform, 'climate');
    // min_temp/max_temp flow through the same setpoint fields min/max use,
    // so the card needs no climate-specific code to bound its slider.
    expect(entity.setpointMin, 8);
    expect(entity.setpointMax, 28);
    final action = entity.actions.where((a) => a.role == 'set_value');
    expect(
      action,
      hasLength(1),
      reason: 'the set_value -> set_manual_temperature binding must resolve',
    );
    expect(action.single.characteristicUuid, _cometChar);
  });

  testWidgets('dialling the card writes the real setpoint frame', (
    tester,
  ) async {
    if (skipUnlessRust()) return;

    final entity = comet.entities.firstWhere(
      (e) => e.name == 'Radiator Thermostat',
    );
    final ble = FakeBleService();

    // The real codec crosses into Rust on a background isolate, which the
    // widget-test binding's fake clock never advances — runAsync hands back
    // the real clock long enough for the encode to land.
    await tester.runAsync(() async {
      await tester.pumpWidget(card(ble, entity, cometYaml));
      await tester.pump();

      // Drag the 8-28 slider hard right.
      await tester.drag(find.byType(Slider), const Offset(600, 0));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();

    // `80 <setpoint> 80 80 80 80 80`, the setpoint in half degrees: 28 is
    // 0x38. The bytes come out of the spec's template, not any Dart code.
    expect(ble.writes, hasLength(1));
    expect(ble.writes.single.charUuid, _cometChar);
    expect(ble.writes.single.value, [0x80, 0x38, 0x80, 0x80, 0x80, 0x80, 0x80]);
  });

  testWidgets('heated gear gets a slider for its level, and Off is one tap', (
    tester,
  ) async {
    if (skipUnlessRust()) return;

    final entity = hotwired.entities.firstWhere((e) => e.name == 'Heat Level');
    final ble = FakeBleService();
    await tester.runAsync(() async {
      await tester.pumpWidget(card(ble, entity, hotwiredYaml));
      await tester.pump();
      expect(find.byType(Slider), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('unclaimed-action:turn_off')));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();

    // The spec's heat_off frame: status 0, level 0.
    expect(ble.writes, hasLength(1));
    expect(ble.writes.single.charUuid, _hotwiredChar);
    expect(ble.writes.single.value, [0xAA, 0, 0, 0, 0, 0, 0, 0x55]);
  });

  testWidgets('an advanced heat level gets no slider but Off is one tap', (
    tester,
  ) async {
    if (skipUnlessRust()) return;

    // The same spec with its level command flagged advanced, as upstream
    // has shipped it before: the level is then not something to offer on a
    // slider, but stopping the heat must stay one tap away.
    const setHeat = '          set_heat:\n';
    expect(hotwiredYaml, contains(setHeat));
    final advancedYaml = hotwiredYaml.replaceFirst(
      setHeat,
      '$setHeat            advanced: true\n',
    );
    final ble = FakeBleService();
    await tester.runAsync(() async {
      final advanced = await codec.loadDeviceSpec(advancedYaml);
      final entity = advanced.entities.firstWhere(
        (e) => e.name == 'Heat Level',
      );
      await tester.pumpWidget(card(ble, entity, advancedYaml));
      await tester.pump();
      expect(find.byType(Slider), findsNothing);

      await tester.tap(find.byKey(const ValueKey('unclaimed-action:turn_off')));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();

    expect(ble.writes, hasLength(1));
    expect(ble.writes.single.charUuid, _hotwiredChar);
    expect(ble.writes.single.value, [0xAA, 0, 0, 0, 0, 0, 0, 0x55]);
  });
}
