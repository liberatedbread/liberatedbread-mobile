// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Walks the demo the way someone who was handed the phone does: every tab,
// every simulated device, every entry of the menu.
//
// WHAT THIS COVERS THAT NOTHING ELSE DID
//
// The simulated devices have tests, and so has every screen, over a fake. With
// all of those green, each Wi-Fi device in the demo ended in an error, because
// nothing put the two together: the shipped entrypoint, built for demo mode,
// with the Rust core loaded.
//
// Nor did anything notice what a demo asked of the world outside. It is meant
// to ask for nothing, and here that is a failure: DemoNetwork refuses whatever
// it does not simulate, and keeps a list of what it refused.
//
// ORDER: after the RustLib divide in ci_all_test.dart, like app_launch, since
// main() brings the core up.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:liberated_bread_mobile/core/network_overrides.dart';
import 'package:liberated_bread_mobile/demo/demo_devices.dart';
import 'package:liberated_bread_mobile/demo/demo_network.dart';
import 'package:liberated_bread_mobile/main.dart' as app;
import 'package:liberated_bread_mobile/providers/ble_provider.dart'
    show isMockMode;
import 'package:liberated_bread_mobile/screens/groups_screen.dart';
import 'package:liberated_bread_mobile/screens/home_shell.dart';
import 'package:liberated_bread_mobile/widgets/build_ribbon.dart';
import 'package:liberated_bread_mobile/widgets/device_failure.dart';
import 'package:liberated_bread_mobile/widgets/entity_sensor_card.dart';

import '../test/helpers/app_boot.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every tab, device and menu entry of the demo opens and works, '
      'and nothing leaves it', (tester) async {
    if (!isMockMode) {
      markTestSkipped('run with --dart-define=LIBERATED_BREAD_MOCK=true');
      return;
    }
    await bootApp(tester, app.main);
    final demo = _Demo(tester, NetworkOverrides.global! as DemoNetwork);

    const bulbs = ['ACME_Living_Room', 'ACME_Bedroom'];
    const nearby = {
      'ACME_Living_Room': 'Battery',
      'ACME_Bedroom': 'Battery',
      'Airthings Wave Plus': 'CO₂',
      'Xiaomi Mi Flora Plant Sensor': 'Soil Moisture',
    };
    await demo.see(find.text('${nearby.length} devices found'));
    for (final MapEntry(key: name, value: reading) in nearby.entries) {
      await demo.open(find.text(name), sees: find.text('Find device'));
      if (bulbs.contains(name)) await demo.flipTheSwitch();
      await demo.seeOn(
        find.widgetWithText(EntitySensorCard, reading),
        RegExp(r'^\d'),
      );
      await demo.goBack();
    }

    await demo.goTo('Saved');
    await demo.see(find.text(bulbs.first));

    await demo.goTo('Groups');
    await demo.open(find.text('Lights'), sees: find.text('Turn all on'));
    await demo.press('Turn all on');
    for (final bulb in bulbs) {
      await demo.seeOn(find.widgetWithText(GroupTile, bulb), '1 command sent');
    }
    await demo.goBack();

    await demo.goTo('Wi-Fi');
    await demo.press('Scan');
    final onWifi = demoDevices().keys;
    await demo.see(find.text('${onWifi.length} devices found'));
    for (final host in onWifi) {
      final (sees, use) = switch (host) {
        // Recognised, and not something the app controls.
        '192.0.2.42' => (find.text('I know what this is'), null),
        '192.0.2.43' => (find.text('Home'), () => demo.press('Home')),
        _ => (find.byType(Switch), demo.flipTheSwitch),
      };
      await demo.open(find.textContaining(host), sees: sees);
      await use?.call();
      await demo.goBack();
    }

    // The plugs among them make a group of their own, which asks before it
    // switches anything: there is no telling what is plugged into one.
    await demo.goTo('Groups');
    await demo.open(find.text('Switches'), sees: find.text('Turn all off'));
    await demo.press('Turn all off');
    await demo.see(find.textContaining('Make sure none of these has to stay'));
    await demo.press('Turn all off');
    await demo.see(find.text('1 command sent'));
    await demo.goBack();

    // Not on an iPhone, which gives apps no way to a cable.
    if (demo.tab('USB').evaluate().isNotEmpty) {
      await demo.goTo('USB');
      await demo.open(
        find.text('Demo programming cable'),
        sees: find.text('Check it answers'),
      );
      await demo.press('Check it answers');
      await demo.see(find.textContaining('The radio answered'));
      await demo.goBack();
    }

    await demo.goTo('Radio');
    await demo.open(
      find.text('Suggest channels near me'),
      sees: find.text('Where are you?'),
    );
    await demo.goBack();

    await demo.openFromMenu('UV print studio');
    await demo.open(
      find.textContaining('Demo workshop printer: '),
      sees: find.text('Ink and fluids'),
    );
    await demo.goBack();
    await demo.goBack();
    for (final entry in [
      'Home Assistant',
      'Device Spec Packs',
      'iRobot sign-in',
      'eufyMake sign-in',
      'Export tokens & passwords',
      'Diagnostics',
      'About',
    ]) {
      await demo.openFromMenu(entry);
      await demo.goBack();
    }
  });
}

/// The demo, and a person using it.
class _Demo {
  final WidgetTester tester;
  final DemoNetwork network;

  _Demo(this.tester, this.network);

  void _expectWell(String where) {
    expect(find.byType(BuildRibbon), findsOneWidget, reason: where);
    expect(find.byType(DeviceFailure), findsNothing, reason: where);
    expect(find.text('Retry'), findsNothing, reason: where);
    expect(find.textContaining(notInDemoMode), findsNothing, reason: where);
    expect(
      network.refused,
      isEmpty,
      reason: 'the demo asked for something outside it, $where',
    );
  }

  /// Wait for [what] to be there, on a screen where nothing has gone wrong.
  Future<void> see(Finder what) async {
    await pumpUntil(tester, what);
    expect(what, findsWidgets);
    _expectWell('with $what');
  }

  /// Go to [card], and wait for it to say [text].
  Future<void> seeOn(Finder card, Pattern text) async {
    await _reach(card);
    await see(find.descendant(of: card, matching: find.textContaining(text)));
  }

  /// Have [what] in sight, looking down the list for it if need be.
  Future<void> _reach(Finder what) async {
    final inSight = what.hitTestable();
    // Most of it is, or is about to be.
    await pumpUntil(tester, inSight, within: const Duration(seconds: 2));
    for (var i = 0; i < 200 && inSight.evaluate().isEmpty; i++) {
      if (what.evaluate().firstOrNull case final found?) {
        await Scrollable.ensureVisible(found);
      } else {
        // Further down a list than it has been built.
        _scrollOn();
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    await see(inSight);
  }

  /// Scroll down a little, or back to the top from the end.
  void _scrollOn() {
    // The innermost list that has somewhere to go. The cards of a device
    // screen are in a grid that has not: it is as long as they are.
    final list = tester
        .stateList<ScrollableState>(find.byType(Scrollable).hitTestable())
        .map((scrollable) => scrollable.position)
        .where((at) => at.axis == Axis.vertical && at.maxScrollExtent > 0)
        .lastOrNull;
    if (list == null) return;
    list.jumpTo(
      list.extentAfter > 0
          ? math.min(list.pixels + 150, list.maxScrollExtent)
          : 0,
    );
  }

  /// Tap [what], and give what that does time to show.
  Future<void> _tap(Finder what) async {
    await _reach(what);
    await tester.tap(what.hitTestable().first);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Tap [row], and have what [sees] finds in sight.
  Future<void> open(Finder row, {required Finder sees}) async {
    await _tap(row);
    await _reach(sees);
  }

  /// Press the button called [name].
  Future<void> press(String name) async {
    await _tap(find.text(name));
    _expectWell('having pressed $name');
  }

  /// Leave the screen, or the sheet, that was opened last.
  Future<void> goBack() async {
    _expectWell('on the way back');
    final back = find.byTooltip('Back').hitTestable();
    if (back.evaluate().isNotEmpty) {
      await _tap(back);
    } else {
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  Finder tab(String name) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is NavigationBar || w is NavigationRail,
    ),
    matching: find.text(name),
  );

  Future<void> goTo(String name) async {
    await _tap(tab(name));
    _expectWell('on the $name tab');
  }

  Future<void> openFromMenu(String entry) async {
    await _tap(find.byTooltip('More'));
    await _tap(find.text(entry));
    // It is called what the menu calls it. Seen with the tabs gone from under
    // it, it is not the menu's own.
    final tabs = find.byType(HomeShell);
    for (var i = 0; i < 100 && tabs.evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tabs, findsNothing, reason: '$entry did not open');
    await see(find.text(entry));
  }

  /// Flip the first switch on the screen, and see that it stays flipped.
  Future<void> flipTheSwitch() async {
    await _reach(find.byType(Switch));
    final toggle = find.byType(Switch).hitTestable().first;
    bool isOn() => tester.widget<Switch>(toggle).value;
    final before = isOn();
    await _tap(toggle);
    // It flips at once. A device that does not answer, or does not do as it
    // was told, has it flip back.
    await tester.pump(const Duration(seconds: 1));
    expect(isOn(), !before);
  }
}
