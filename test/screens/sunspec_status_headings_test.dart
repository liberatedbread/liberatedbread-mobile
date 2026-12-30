// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// VoiceOver's rotor can step through a screen by its headings — if it has
// any. The inverter screen's section titles were only larger text.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/temperature_display.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/providers/temperature_unit_provider.dart';
import 'package:liberated_bread_mobile/screens/sunspec_status_screen.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/sunspec_client.dart';
import 'package:liberated_bread_mobile/src/rust/protocol/modbus_sunspec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';
import '../helpers/surface.dart';

class _OneReading implements SunSpecClient {
  @override
  Future<SunSpecReading> read() async => const SunSpecReading(
    common: SunSpecCommonDto(
      manufacturer: 'SolarEdge',
      model: 'SE8K',
      version: '0004.0020.0000',
      serial: '00000000-00',
      unitId: 1,
    ),
    inverter: SunSpecInverterDto(
      modelId: 103,
      acPowerW: 8650,
      heatSinkC: 40,
      lifetimeEnergyWh: null,
      statusCode: 4,
      statusLabel: 'Producing',
    ),
    lifetimeEnergyWh: 12345678,
    meter: null,
    meterPower: null,
  );
}

void main() {
  testWidgets('each section title is a heading, and °F is honoured', (
    tester,
  ) async {
    useSurface(tester, const Size(800, 2000));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          specCodecProvider.overrideWithValue(
            FakeSpecCodec(
              readOnlySurfaceResult: const ReadOnlySurfaceDto(
                handler: 'test',
                commands: [],
              ),
            ),
          ),
          sunSpecClientFactoryProvider.overrideWithValue(
            (_, _, _) => _OneReading(),
          ),
        ],
        child: MaterialApp(
          home: SunSpecStatusScreen(
            device: NetworkDevice(
              host: '192.168.1.50',
              name: 'Inverter',
              port: 1502,
              sources: const {NetworkDiscoverySource.mdns},
              discoveredAt: DateTime(2026),
            ),
            controls: const NetworkControls(
              specYaml: 'solaredge',
              entities: [],
              sunSpecStatus: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final title in ['Inverter', 'Meter', 'Identity']) {
      expect(
        tester.getSemantics(find.text(title).last),
        isSemantics(isHeader: true, label: title),
        reason: '"$title" is not a heading for the rotor',
      );
    }
    handle.dispose();

    // In the unit the user reads.
    expect(find.text('40.0 °C'), findsOneWidget);
    ProviderScope.containerOf(
      tester.element(find.byType(SunSpecStatusScreen)),
    ).read(temperatureUnitProvider.notifier).choose(TemperatureUnit.fahrenheit);
    await tester.pump();
    expect(find.text('104.0 °F'), findsOneWidget);
  });
}
