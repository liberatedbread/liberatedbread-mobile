// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/providers/ble_pairing_guide_provider.dart';
import 'package:liberated_bread_mobile/screens/ble_pairing_guide_screen.dart';
import 'package:liberated_bread_mobile/screens/setup_instructions_screen.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

BlePairingGuideEntry _entry(
  String name,
  String maker,
  String step, {
  String methodType = 'ble_direct',
  String? protocolHandler,
}) => BlePairingGuideEntry(
  deviceName: name,
  manufacturer: maker,
  category: 'light',
  pictogram: null,
  protocolHandler: protocolHandler,
  instructions: SetupInstructionsDto(
    methods: [
      SetupMethodDto(
        methodType: methodType,
        stages: const [],
        steps: [SetupStepDto(action: step, actor: 'user')],
        troubleshooting: const [],
      ),
    ],
  ),
);

final _entries = [
  _entry('Ember Mug', 'Ember', 'Tap the base twice.'),
  _entry('Govee Strip Light', 'Govee', 'Power it on.'),
  _entry('Govee Bulb', 'Govee', 'Flick it three times.'),
];

Future<void> _pump(
  WidgetTester tester,
  Future<List<BlePairingGuideEntry>> Function() guide,
) async {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [blePairingGuideProvider.overrideWith((ref) => guide())],
      child: const MaterialApp(home: BlePairingGuideScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the general steps and every device', (tester) async {
    await _pump(tester, () async => _entries);

    expect(find.text('Pairing a new device'), findsOneWidget);
    expect(
      find.textContaining('Put the device in pairing mode'),
      findsOneWidget,
    );
    expect(find.textContaining('Go back to Nearby and scan'), findsOneWidget);
    for (final e in _entries) {
      expect(find.text(e.deviceName), findsOneWidget);
    }
    // The maker under each name.
    expect(find.text('Govee'), findsNWidgets(2));
  });

  testWidgets('search narrows by name and maker, every term', (tester) async {
    await _pump(tester, () async => _entries);

    await tester.enterText(find.byType(TextField), 'govee');
    await tester.pump();
    expect(find.text('Ember Mug'), findsNothing);
    expect(find.text('Govee Bulb'), findsOneWidget);
    expect(find.text('Govee Strip Light'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'GOVEE strip');
    await tester.pump();
    expect(find.text('Govee Bulb'), findsNothing);
    expect(find.text('Govee Strip Light'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'toaster');
    await tester.pump();
    expect(find.textContaining('Nothing matches "toaster"'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(find.text('Ember Mug'), findsOneWidget);
  });

  testWidgets('a radio search points at the Radio tab, not "unknown"', (
    tester,
  ) async {
    await _pump(tester, () async => _entries);

    await tester.enterText(find.byType(TextField), 'baofeng');
    await tester.pump();
    expect(find.text('Handheld radios'), findsOneWidget);
    expect(find.textContaining('Baofeng UV-5R Mini'), findsOneWidget);
    expect(find.text('Open Radio'), findsOneWidget);
    expect(find.textContaining('may not know'), findsNothing);

    // An unknown device's note still says where radios live.
    await tester.enterText(find.byType(TextField), 'toaster');
    await tester.pump();
    expect(find.text('Handheld radios'), findsNothing);
    expect(find.textContaining('set up from the Radio tab'), findsOneWidget);
  });

  test('radio search: maker, model, and the word for the thing', () {
    List<String> ids(String q) => [
      for (final r in radiosMatchingSearch(q)) r.id,
    ];
    expect(ids('baofeng'), contains(uv5rMiniProfile.id));
    expect(ids('baofeng'), isNot(contains(rt950ProProfile.id)));
    expect(ids('a'), isEmpty);
    expect(ids('UV-5R mini'), contains(uv5rMiniProfile.id));
    expect(ids('UV-5R mini'), isNot(contains(uv82hpProfile.id)));
    expect(ids('walkie-talkie'), isNotEmpty);
    expect(ids('govee'), isEmpty);
    expect(ids('  '), isEmpty);
  });

  testWidgets('a row opens that device’s instructions, steps first', (
    tester,
  ) async {
    await _pump(tester, () async => _entries);

    await tester.tap(find.text('Ember Mug'));
    await tester.pumpAndSettle();

    final screen = tester.widget<SetupInstructionsScreen>(
      find.byType(SetupInstructionsScreen),
    );
    expect(screen.deviceName, 'Ember Mug');
    expect(screen.afterFailedConnect, isFalse);
    expect(find.text('Tap the base twice.'), findsOneWidget);
  });

  testWidgets('an empty catalogue says so instead of a bare heading', (
    tester,
  ) async {
    await _pump(tester, () async => const []);

    expect(
      find.text('No pairing instructions are in the catalogue yet.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Which device?'), findsNothing);
  });

  testWidgets('a catalogue that will not load says so', (tester) async {
    await _pump(tester, () async => throw StateError('no catalogue'));

    expect(find.text('Could not read the device catalogue.'), findsOneWidget);
  });

  testWidgets('a Wi-Fi device set up over Bluetooth says where that ends', (
    tester,
  ) async {
    await _pump(
      tester,
      () async => [
        // The adopt screen drives this handler's conversation.
        _entry(
          'Rabbit Air Purifier',
          'Rabbit Air',
          'Hold the Wi-Fi button.',
          methodType: 'ble_provisioning',
          protocolHandler: 'rabbit_air_lan',
        ),
        // It does not drive this one; the device's own steps say how.
        _entry(
          'Other Purifier',
          'Other',
          'Use the maker’s app.',
          methodType: 'ble_provisioning',
        ),
      ],
    );

    expect(
      find.text(
        'Rabbit Air\nJoins your Wi-Fi: set it up from Wi-Fi › Set up a new '
        'Wi-Fi device',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Other\nJoins your Wi-Fi: its steps say how to send it your network',
      ),
      findsOneWidget,
    );
  });
}
