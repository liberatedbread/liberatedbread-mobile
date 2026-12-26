// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A Big Ass Fans fan from its real spec through the real codec to the screen:
// the way a scan opens it, not knowing which model it is.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart'
    show sharedPreferencesProvider;
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/network_device_screen.dart';
import 'package:liberated_bread_mobile/services/plain_lan_control_service.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/host_rust_lib.dart';

class _Fan extends PlainLanControlClient {
  _Fan(super.codec, this.model);
  final String model;
  final sent = <List<int>>[];

  @override
  Future<Map<String, String>> send(
    String host,
    PlainLanRequestDto request,
  ) async {
    if (request.replyLength == 0) {
      sent.add(request.payload);
      return const {};
    }
    return {
      'model': model,
      'fan_mode': '1',
      'speed': '3',
      'whoosh': '0',
      'eco': '0',
      'light_mode': '0',
      'temperature': '2150',
      'comfort_ideal_temperature': '2350',
      'fan_occupancy': '1',
    };
  }
}

void main() {
  setUpAll(initHostRustLib);
  final yaml = File(
    'vendor/protocol-specs/device-specs/devices/big-ass-fans-i6.yaml',
  ).readAsStringSync();
  final codec = RealSpecCodec();

  /// The codec answers from another thread, so real time has to pass, and each
  /// answer needs a pump of its own to be heard.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 1000 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(done(), isTrue, reason: 'gave up waiting');
  }

  Future<_Fan> open(WidgetTester tester, String model) async {
    // Tall enough that the whole list is built.
    tester.view.physicalSize = const Size(1000, 12000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final surface = (await tester.runAsync(
      () =>
          codec.networkEntitiesForDevice(specYaml: yaml, ssdpTargets: const []),
    ))!;
    final capabilities = await tester.runAsync(
      () => codec.networkCapabilities(specYaml: yaml),
    );
    final fan = _Fan(codec, model);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          specCodecProvider.overrideWithValue(codec),
          plainLanControlClientProvider.overrideWithValue(fan),
        ],
        child: MaterialApp(
          home: NetworkDeviceScreen(
            device: NetworkDevice(
              host: '10.0.0.15',
              name: 'Den',
              sources: const {NetworkDiscoverySource.mdns},
              discoveredAt: DateTime.utc(2026),
            ),
            controls: NetworkControls(
              specYaml: yaml,
              entities: surface.entities,
              capabilities: capabilities,
              stateProbes: surface.stateProbes,
            ),
          ),
        ),
      ),
    );
    await waitFor(
      tester,
      () => find.textContaining('Asking').evaluate().isEmpty,
    );
    return fan;
  }

  /// Leave the screen, so its poll timer stops.
  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('an i6 is read, and a switch on it is sent', (tester) async {
    final fan = await open(tester, 'i6');
    expect(find.text('Fan'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.textContaining('21.5'), findsWidgets);
    // Only the Haiku fans have it.
    expect(find.text('Eco Mode'), findsNothing);

    // What it answered is on the cards, the fan's own first.
    Finder on(String title, Type control) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(Card)),
      matching: find.byType(control),
    );
    expect(tester.widget<Switch>(on('Fan', Switch)).value, isTrue);
    expect(tester.widget<Slider>(on('Fan', Slider)).value, 3);
    expect(tester.widget<Switch>(on('Whoosh', Switch)).value, isFalse);
    expect(find.textContaining('23.5'), findsWidgets);
    final occupancy = find.ancestor(
      of: find.text('Fan Occupancy'),
      matching: find.byType(Card),
    );
    expect(
      find.descendant(of: occupancy, matching: find.text('Unknown')),
      findsNothing,
    );

    await tester.tap(on('Whoosh', Switch));
    await waitFor(tester, () => fan.sent.isNotEmpty);
    expect(fan.sent.single, [
      ...[0xc0, 0x12, 0x07, 0x12, 0x05, 0x1a, 0x03, 0xd0, 0x03, 0x01, 0xc0],
    ]);
    await close(tester);
  });

  testWidgets('a Haiku light has no fan to control', (tester) async {
    await open(tester, 'Haiku Light');
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Whoosh'), findsNothing);
    await close(tester);
  });
}
