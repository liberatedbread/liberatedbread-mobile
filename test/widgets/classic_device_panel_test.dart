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
import 'package:liberated_bread_mobile/widgets/classic_alarms_card.dart';
import 'package:liberated_bread_mobile/widgets/classic_device_panel.dart';
import 'package:liberated_bread_mobile/widgets/typed_command_widget.dart';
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

  Future<void> show(
    WidgetTester tester,
    ClassicLinkService links, {
    String name = 'A170',
  }) async {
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
              name: name,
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
    expect(links.written, hasLength(2));
    expect(links.written.first, [0x23, 0x53, 0x02, 0x00]);
    final clock = links.written.last;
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
    // Its clock is set again, and then the readings follow.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('daily alarms: added, sent whole, switched off and deleted', (
    tester,
  ) async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final box = FakePillBox();
    final links = FakeClassicLinks(reply: box.answer);
    await show(tester, links);
    await tester.tap(find.textContaining('I understand'));
    Future<void> settle() async {
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    await settle();
    Finder card(Finder inside) =>
        find.descendant(of: find.byType(ClassicAlarmsCard), matching: inside);
    // The list stands in for the spec's button per slot.
    expect(find.textContaining('Clear Alarm Slot'), findsNothing);
    // Nor can the raw commands change a slot behind its back.
    await tester.tap(find.text('All commands'));
    await tester.pumpAndSettle();
    final commands = tester
        .widget<TypedCommandWidget>(find.byType(TypedCommandWidget))
        .specChar
        .commands
        .map((c) => c.name);
    expect(commands, contains('query_battery'));
    expect(commands.where((name) => name.contains('alarm')), isEmpty);
    await tester.tap(find.text('All commands'));
    await tester.pumpAndSettle();

    // It would wipe what the box holds, so it asks, and no means no.
    await tester.tap(card(find.text('Add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await settle();
    expect(box.slots, isEmpty);
    expect(card(find.byType(Switch)), findsNothing);

    await tester.tap(card(find.text('Add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    links.written.clear();
    await tester.tap(find.text('Replace'));
    await settle();
    expect(links.written.first, [0x23, 0x53, 0x02, 0x00]);
    expect(links.written[1].sublist(0, 3), [0x23, 0x53, 0x01]);
    expect(box.slots.keys, [1, 2, 3, 4, 5, 6, 7]);
    expect(box.slots[1]!.sublist(0, 2), [1, 1], reason: 'on, every day');
    final cleared = [0, 0, 1, 1, 1, 1, 1, 0];
    expect(box.slots[2], cleared);
    expect(card(find.textContaining('Sent.')), findsOneWidget);

    await tester.tap(card(find.text('Every day')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Some days').last);
    await tester.pumpAndSettle();
    final set = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
    );
    expect(tester.widget<FilledButton>(set).onPressed, isNull);
    for (final day in ['Sun', 'Mon', 'Fri']) {
      await tester.tap(find.widgetWithText(FilterChip, day));
    }
    await tester.pump();
    await tester.tap(set);
    await settle();
    expect(box.slots[1]!.sublist(0, 2), [1, 0x80 | 0x02 | 0x20]);

    // Picking the days again starts from the ones it has.
    await tester.tap(card(find.text('Mon, Fri, Sun')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mon, Fri, Sun').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Sun'));
    await tester.pump();
    await tester.tap(set);
    await settle();
    expect(box.slots[1]!.sublist(0, 2), [1, 0x02 | 0x20]);

    await tester.tap(card(find.text('Mon, Fri')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Once').last);
    await settle();
    expect(box.slots[1]!.sublist(0, 2), [1, 0]);
    expect(card(find.textContaining('Once, ')), findsOneWidget);

    await tester.tap(card(find.byType(Switch)));
    await settle();
    expect(box.slots[1], cleared);

    // Remembered over a new connection.
    links.link!.hangUp();
    await settle();
    await tester.tap(find.text('Connect'));
    await settle();
    expect(card(find.byType(Switch)), findsOneWidget, reason: 'remembered');
    box.slots.clear();
    await tester.tap(card(find.byTooltip('Delete alarm')));
    await settle();
    expect(card(find.byType(Switch)), findsNothing);
    expect(box.slots.values, everyElement(cleared));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a model that only rings daily is offered nothing else', (
    tester,
  ) async {
    if (!rust) return markTestSkipped('Rust lib not loaded');
    final box = FakePillBox();
    final links = FakeClassicLinks(reply: box.answer);
    await show(tester, links, name: 'A1310');
    await tester.tap(find.textContaining('I understand'));
    // The handshake, then its clock, each write spaced as the box needs.
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    // Sent after the readings, some of which the fake leaves unanswered.
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(box.slots.keys, [1, 2, 3, 4, 5, 6]);
    await tester.tap(find.text('Every day'));
    await tester.pumpAndSettle();
    expect(find.text('Every day'), findsWidgets);
    expect(find.text('Some days'), findsNothing);
    expect(find.text('Once'), findsNothing);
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
