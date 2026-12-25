// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/providers/classic_link_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/classic_link_service.dart';
import 'package:liberated_bread_mobile/services/real_spec_codec.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/classic_device_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_classic_links.dart';
import '../fakes/fake_spec_codec.dart';
import '../helpers/host_rust_lib.dart';

void main() {
  final yaml = File(
    'vendor/protocol-specs/device-specs/devices/quin-pillcalendar.yaml',
  ).readAsStringSync();
  late DeviceSpecDto spec;
  late bool rust;
  setUpAll(() async {
    rust = await initHostRustLib();
    if (rust) spec = await RealSpecCodec().loadDeviceSpec(yaml);
  });

  Future<void> show(WidgetTester tester, ClassicLinkService links) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          classicLinkServiceProvider.overrideWithValue(links),
          specCodecProvider.overrideWithValue(
            FakeSpecCodec(specByYaml: {yaml: spec}),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ClassicDevicePanel(
              address: '00:00:5E:00:53:01',
              name: 'A170',
              profile: ClassicStreamProfile(specYaml: yaml, specKey: 'box'),
              save: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tile(String name) =>
      find.ancestor(of: find.text(name), matching: find.byType(ListTile));

  testWidgets('a pill box: warned about, connected to, read and set', (
    tester,
  ) async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final box = FakePillBox();
    final links = FakeClassicLinks(reply: box.answer);
    await show(tester, links);

    // Medication: nothing is opened before the warning is answered.
    expect(links.connects, isEmpty);
    await tester.tap(find.textContaining('I understand'));
    await tester.pumpAndSettle();

    // Then it connects by itself.
    expect(links.connects, hasLength(1));
    // The readings follow, spaced as the device needs.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: tile('Battery'), matching: find.text('90 %')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tile('Charging'),
        matching: find.text('Not reported yet'),
      ),
      findsOneWidget,
    );
    // The other model's controls are not this one's.
    expect(find.text('Speaker Volume'), findsNothing);

    await tester.tap(
      find.descendant(of: tile('Alarm Sound'), matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
    expect((box.ring, box.volume), (1, 0));

    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ring C').last);
    await tester.pumpAndSettle();
    expect((box.ring, box.volume), (3, 0));

    links.written.clear();
    final before = DateTime.now();
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
    final clock = links.written.single;
    expect(clock.sublist(0, 3), [0x23, 0x53, 0x01]);
    expect(clock[3], isIn([before.year - 2000, DateTime.now().year - 2000]));
    expect(clock, hasLength(9));

    await tester.tap(find.text('All commands'));
    await tester.pumpAndSettle();
    expect(find.text('Advanced commands'), findsOneWidget);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Query battery'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Battery: 90 %'), findsWidgets);

    final context = tester.element(find.byType(ClassicDevicePanel));
    final saved = ProviderScope.containerOf(context).read(savedDevicesProvider);
    expect(saved.single.specKey, 'box');

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Not connected'), findsOneWidget);
    expect(links.link!.closed, isTrue);
    // And stays disconnected until asked.
    expect(links.connects, hasLength(1));
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a device that does not answer is tried once, then on request', (
    tester,
  ) async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final links = FakeClassicLinks()
      ..connectError = const ClassicLinkException('Nobody there.');
    await show(tester, links);
    await tester.tap(find.textContaining('I understand'));
    await tester.pumpAndSettle();
    expect(links.connects, hasLength(1));
    expect(find.text('Nobody there.'), findsOneWidget);
    expect(find.textContaining('Wake it first'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(links.connects, hasLength(2));
  });

  testWidgets('where no such link can be opened, it says why', (tester) async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    await show(tester, const ClassicLinkService.unavailable('Not on this.'));
    await tester.tap(find.textContaining('I understand'));
    await tester.pumpAndSettle();
    expect(find.text('Not on this.'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
  });
}
