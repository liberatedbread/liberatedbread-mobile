// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/constants.dart';
import 'package:liberated_bread_mobile/models/ha_config.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/screens/ha_settings_screen.dart';
import 'package:liberated_bread_mobile/services/ha_api_client.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_ha_api_client.dart';
import '../fakes/in_memory_settings_store.dart';

const _registeredConfig = HaConfig(
  baseUrl: 'http://192.168.1.5:8123',
  token: 'tok',
  deviceId: 'dev1',
  webhookId: 'wh-0123456789abcdef',
);

Widget _wrap({
  required InMemorySettingsStore store,
  required FakeHaApiClient api,
  List<Uri>? openedUrls,
}) {
  return ProviderScope(
    overrides: [
      settingsStoreProvider.overrideWithValue(store),
      haApiClientProvider.overrideWithValue(api),
      urlOpenerProvider.overrideWithValue((url) async {
        openedUrls?.add(url);
        return true;
      }),
    ],
    child: const MaterialApp(home: HaSettingsScreen()),
  );
}

InMemorySettingsStore _registeredStore() => InMemorySettingsStore({
  HaConfigNotifier.configKey: jsonEncode(_registeredConfig.toJson()),
  HaConfigNotifier.deviceIdKey: 'dev1',
});

void main() {
  testWidgets('shows the setup form when unconfigured', (tester) async {
    await tester.pumpWidget(
      _wrap(store: InMemorySettingsStore(), api: FakeHaApiClient()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Home Assistant URL'), findsOneWidget);
    expect(find.text('Long-lived access token'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });

  for (final scale in [1.0, 3.1]) {
    testWidgets('each field is announced by its label (text x$scale)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      // Tall enough that the lazy form builds both fields at 3.1x.
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        _wrap(store: InMemorySettingsStore(), api: FakeHaApiClient()),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      for (final (i, label) in [
        'Home Assistant URL',
        'Long-lived access token',
      ].indexed) {
        final node = tester.getSemantics(fields.at(i));
        expect(
          node.getSemanticsData().flagsCollection.isTextField,
          isTrue,
          reason: 'the label is on the editable node itself',
        );
        expect(node.label, contains(label));
      }
      semantics.dispose();
    });
  }

  testWidgets('at the largest text size the labels sit above their fields, '
      'whole', (tester) async {
    // Inside an outlined field a label is one line: "Home Assistant …",
    // "Long-lived …". Above it, each wraps instead of cutting off.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 3.1;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      _wrap(store: InMemorySettingsStore(), api: FakeHaApiClient()),
    );
    await tester.pumpAndSettle();

    for (final label in ['Home Assistant URL', 'Long-lived access token']) {
      final text = find.text(label);
      // The form is a lazy list and, at this size, taller than the screen.
      await tester.scrollUntilVisible(
        text,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(text, findsOneWidget);
      // Not the field's own decoration, and not clipped to one line.
      expect(
        find.ancestor(of: text, matching: find.byType(TextField)),
        findsNothing,
        reason: label,
      );
      expect(tester.widget<Text>(text).maxLines, isNull);
      expect(tester.getSize(text).width, lessThanOrEqualTo(390 - 32));
    }
    await tester.scrollUntilVisible(
      find.byType(TextField).last,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    final token = tester.widget<TextField>(find.byType(TextField).last);
    expect(token.decoration!.helperMaxLines, 8);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the empty URL field shows an example address', (tester) async {
    // A hint under a resting label is invisible until the field has focus;
    // the label floats from the start so the example is there to read.
    await tester.pumpWidget(
      _wrap(store: InMemorySettingsStore(), api: FakeHaApiClient()),
    );
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Home Assistant URL'),
    );
    expect(field.decoration!.hintText, 'http://homeassistant.local:8123');
    expect(
      field.decoration!.floatingLabelBehavior,
      FloatingLabelBehavior.always,
    );
    // Painted, not merely configured: the hint fades in only when shown.
    final hint = find.text('http://homeassistant.local:8123');
    expect(hint, findsOneWidget);
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(of: hint, matching: find.byType(AnimatedOpacity)),
          )
          .opacity,
      1.0,
    );
  });

  testWidgets('a malformed URL is explained before anything is sent', (
    tester,
  ) async {
    final api = FakeHaApiClient();
    await tester.pumpWidget(_wrap(store: InMemorySettingsStore(), api: api));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'http://homeassistant.local:8123:8123',
    );
    await tester.enterText(find.byType(TextField).last, 'token');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.textContaining('The port must be a number'), findsOneWidget);
    expect(find.textContaining('Something went wrong'), findsNothing);
    expect(api.registeredDevices, isEmpty);
  });

  testWidgets('LAN URL shows the Tailscale suggestion live', (tester) async {
    await tester.pumpWidget(
      _wrap(store: InMemorySettingsStore(), api: FakeHaApiClient()),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'http://192.168.1.5:8123',
    );
    await tester.pump();

    expect(
      find.textContaining('only works on your home network'),
      findsOneWidget,
    );
  });

  testWidgets('tailnet URL shows the Tailscale-detected card', (tester) async {
    await tester.pumpWidget(
      _wrap(store: InMemorySettingsStore(), api: FakeHaApiClient()),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'https://ha.tail1234.ts.net',
    );
    await tester.pump();

    expect(find.text('Tailscale detected'), findsOneWidget);
  });

  testWidgets('learn-more opens the Tailscale HA guide', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      _wrap(
        store: InMemorySettingsStore(),
        api: FakeHaApiClient(),
        openedUrls: opened,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'http://192.168.1.5:8123',
    );
    await tester.pump();
    await tester.tap(find.text('Set up Tailscale'));

    expect(opened, [Uri.parse(AppConstants.tailscaleHaKbUrl)]);
  });

  testWidgets('connect registers, persists, and shows the connected view', (
    tester,
  ) async {
    final store = InMemorySettingsStore();
    final api = FakeHaApiClient();
    await tester.pumpWidget(_wrap(store: store, api: api));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'http://192.168.1.5:8123/',
    );
    await tester.enterText(find.byType(TextField).last, 'secret-token');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.text('Connected'), findsOneWidget);
    // Registration carried the app identity and normalized URL.
    final registration = api.registeredDevices.single;
    expect(registration['app_id'], AppConstants.haAppId);
    expect(registration['base_url'], 'http://192.168.1.5:8123');
    // Config persisted with the webhook id.
    final saved = HaConfig.fromJson(
      jsonDecode(store.values[HaConfigNotifier.configKey]!)
          as Map<String, dynamic>,
    );
    expect(saved.webhookId, api.webhookId);
    expect(saved.baseUrl, 'http://192.168.1.5:8123');
    // A stable device id was generated and stored separately.
    expect(store.values[HaConfigNotifier.deviceIdKey], isNotNull);
  });

  testWidgets('shows a friendly message when the token is rejected', (
    tester,
  ) async {
    final api = FakeHaApiClient()
      ..registerDeviceError = const HaAuthException();
    await tester.pumpWidget(_wrap(store: InMemorySettingsStore(), api: api));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'http://ha:8123');
    await tester.enterText(find.byType(TextField).last, 'bad');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.textContaining('rejected the access token'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets('a connect iOS blocked at the Local Network gate points at '
      'Settings, not at the address', (tester) async {
    final api = FakeHaApiClient()
      ..registerDeviceError = const HaLocalNetworkDeniedException();
    await tester.pumpWidget(_wrap(store: InMemorySettingsStore(), api: api));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'http://homeassistant.local:8123',
    );
    await tester.enterText(find.byType(TextField).last, 'tok');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Local Network'), findsOneWidget);
    expect(find.textContaining('Could not reach'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Open Settings'), findsOneWidget);

    // Editing a field clears the error, and the button with it.
    await tester.enterText(find.byType(TextField).last, 'tok2');
    await tester.pump();
    expect(find.text('Open Settings'), findsNothing);
  });

  testWidgets('suggests Tailscale when a LAN server is unreachable', (
    tester,
  ) async {
    final api = FakeHaApiClient()
      ..registerDeviceError = const HaNetworkException('no route');
    await tester.pumpWidget(_wrap(store: InMemorySettingsStore(), api: api));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'http://192.168.1.10:8123',
    );
    await tester.enterText(find.byType(TextField).last, 'tok');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    // An ordinary unreachable server is not a permissions problem.
    expect(find.text('Open Settings'), findsNothing);
    // The suggestion card also says "try Tailscale" for a LAN address.
    expect(
      find.textContaining('same network? For access away from home, try'),
      findsOneWidget,
    );
    // The card sits above the error, and is absent for a public https URL,
    // so the message must not point "below" at it.
    expect(find.textContaining('tip below'), findsNothing);
  });

  // Being on the same Wi-Fi changes nothing for a public address, and Tailscale
  // is not the fix for one the user reaches directly.
  testWidgets('an unreachable public server gets no same-network advice', (
    tester,
  ) async {
    final api = FakeHaApiClient()
      ..registerDeviceError = const HaNetworkException('no route');
    await tester.pumpWidget(_wrap(store: InMemorySettingsStore(), api: api));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'http://192.0.2.10:8123',
    );
    await tester.enterText(find.byType(TextField).last, 'tok');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.textContaining('same network'), findsNothing);
    expect(find.textContaining('try Tailscale'), findsNothing);
    expect(find.textContaining('Check the address and port'), findsOneWidget);
  });

  testWidgets('the missing-field prompt names the empty field', (tester) async {
    final api = FakeHaApiClient();
    await tester.pumpWidget(_wrap(store: InMemorySettingsStore(), api: api));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'tok');
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.text('Enter the Home Assistant URL.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'http://ha:8123');
    await tester.enterText(find.byType(TextField).last, '');
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.text('Enter an access token.'), findsOneWidget);
    expect(api.registeredDevices, isEmpty);
  });

  testWidgets('the intro and token helper read plainly', (tester) async {
    await tester.pumpWidget(
      _wrap(store: InMemorySettingsStore(), api: FakeHaApiClient()),
    );
    await tester.pumpAndSettle();

    // The app also forwards Wi-Fi/LAN devices, and "BLE" is jargon.
    expect(find.textContaining('your BLE'), findsNothing);
    expect(find.textContaining('from your devices'), findsOneWidget);
    expect(
      find.text(
        'In Home Assistant: Profile › Security › Long-lived access tokens',
      ),
      findsOneWidget,
    );
  });

  testWidgets('typing in either field clears the "Enter both" prompt', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(store: InMemorySettingsStore(), api: FakeHaApiClient()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.textContaining('Enter both'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'http://ha:8123');
    await tester.pump();
    expect(find.textContaining('Enter both'), findsNothing);

    await tester.enterText(find.byType(TextField).first, '');
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(find.textContaining('Enter both'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'tok');
    await tester.pump();
    expect(find.textContaining('Enter both'), findsNothing);
  });

  testWidgets('leaving the screen mid-connect does not crash on failure', (
    tester,
  ) async {
    final api = FakeHaApiClient()
      ..registerDeviceError = const HaNetworkException('no route')
      ..registerDeviceDelay = const Duration(milliseconds: 100);
    await tester.pumpWidget(_wrap(store: InMemorySettingsStore(), api: api));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'http://ha:8123');
    await tester.enterText(find.byType(TextField).last, 'tok');
    await tester.tap(find.text('Connect'));
    await tester.pump();

    // Dispose the screen while the registration request is in flight, then
    // let it fail; the error handlers must not call setState after dispose.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('requires both fields before connecting', (tester) async {
    final api = FakeHaApiClient();
    await tester.pumpWidget(_wrap(store: InMemorySettingsStore(), api: api));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Connect'));
    await tester.pump();

    expect(find.textContaining('Enter both'), findsOneWidget);
    expect(api.registeredDevices, isEmpty);
  });

  testWidgets('registered view shows status and forwarding toggle', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(store: _registeredStore(), api: FakeHaApiClient()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('http://192.168.1.5:8123'), findsOneWidget);
    // Webhook id is masked, not shown in full.
    expect(find.textContaining('wh-01234...'), findsOneWidget);
    expect(find.textContaining(_registeredConfig.webhookId!), findsNothing);
    // LAN URL still gets the Tailscale nudge.
    expect(
      find.textContaining('only works on your home network'),
      findsOneWidget,
    );

    final toggle = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(toggle.value, isTrue);
  });

  testWidgets('toggling forwarding persists the flag', (tester) async {
    final store = _registeredStore();
    await tester.pumpWidget(_wrap(store: store, api: FakeHaApiClient()));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    final saved = HaConfig.fromJson(
      jsonDecode(store.values[HaConfigNotifier.configKey]!)
          as Map<String, dynamic>,
    );
    expect(saved.enabled, isFalse);
  });

  testWidgets('disconnect clears the config after confirmation', (
    tester,
  ) async {
    final store = _registeredStore();
    await tester.pumpWidget(_wrap(store: store, api: FakeHaApiClient()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not deleted'), findsOneWidget);

    // Forgetting the token is destructive, so the confirm wears the error
    // colours rather than a primary action's.
    final scheme = Theme.of(
      tester.element(find.byType(AlertDialog)),
    ).colorScheme;
    final style = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Disconnect'))
        .style!;
    expect(style.backgroundColor!.resolve({}), scheme.error);
    expect(style.foregroundColor!.resolve({}), scheme.onError);

    await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tester.pumpAndSettle();

    expect(find.text('Home Assistant URL'), findsOneWidget);
    expect(store.values.containsKey(HaConfigNotifier.configKey), isFalse);
    // Device id survives so a re-registration reuses the same HA entry.
    expect(store.values[HaConfigNotifier.deviceIdKey], 'dev1');
  });

  testWidgets('connecting again clears what was said of the old connection', (
    tester,
  ) async {
    final api = FakeHaApiClient()
      ..registerSensorError = const HaRegistrationRemovedException();
    await tester.pumpWidget(_wrap(store: _registeredStore(), api: api));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HaSettingsScreen)),
    );
    await tester.runAsync(
      () => container
          .read(haForwarderProvider)
          .onDecodedValues(
            deviceId: 'd',
            specChar: const CharacteristicDto(
              uuid: '0000fff2-0000-1000-8000-00805f9b34fb',
              name: 'Status',
              canRead: true,
              canWrite: false,
              canNotify: true,
              commands: [],
              formatFields: [],
            ),
            values: const [
              DecodedValueDto(
                name: 'mode',
                valueType: 'string',
                display: 'eco',
              ),
            ],
          ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('was removed from Home'), findsOneWidget);

    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'http://192.168.1.5:8123');
    await tester.enterText(fields.at(1), 'tok');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Connect'));
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
    expect(find.textContaining('was removed from Home'), findsNothing);
  });

  // F-018 / F-055: the explicitly-padded ListViews ignored MediaQuery.padding
  // (so in landscape the form sat under the notch), and the error/status
  // lines used Colors.red/grey/green literals that fail contrast on the light
  // surface and ignore dark mode.
  group('insets and colour roles', () {
    Widget wrapAt({
      required InMemorySettingsStore store,
      EdgeInsets padding = EdgeInsets.zero,
    }) => ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        haApiClientProvider.overrideWithValue(FakeHaApiClient()),
        urlOpenerProvider.overrideWithValue((url) async => true),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(padding: padding),
            child: const HaSettingsScreen(),
          ),
        ),
      ),
    );

    ColorScheme schemeOf(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(Scaffold))).colorScheme;

    Color? colorOf(WidgetTester tester, Finder finder) =>
        tester.widget<Text>(finder).style?.color;

    testWidgets('the form is inset from the notch side in landscape', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(667, 375);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrapAt(
          store: InMemorySettingsStore(),
          padding: const EdgeInsets.only(left: 59),
        ),
      );
      await tester.pumpAndSettle();

      // The 59 pt inset plus the list's own 16 pt padding.
      expect(
        tester.getTopLeft(find.byType(TextField).first).dx,
        closeTo(75, 1),
      );
    });

    testWidgets('the setup form error uses the error role', (tester) async {
      await tester.pumpWidget(wrapAt(store: InMemorySettingsStore()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Connect'));
      await tester.pump();

      expect(
        colorOf(tester, find.text('Enter both a URL and an access token.')),
        schemeOf(tester).error,
      );
    });

    testWidgets('the registered view uses theme roles for its status', (
      tester,
    ) async {
      await tester.pumpWidget(wrapAt(store: _registeredStore()));
      await tester.pumpAndSettle();

      final scheme = schemeOf(tester);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.check_circle)).color,
        scheme.tertiary,
      );
      expect(
        colorOf(tester, find.textContaining('Webhook:')),
        scheme.onSurfaceVariant,
      );
      expect(
        colorOf(tester, find.textContaining('No updates sent yet')),
        scheme.onSurfaceVariant,
      );
    });
  });

  // Before the fix the raw DateTime was interpolated, microseconds included.
  test('the last-update line is a plain local timestamp', () {
    expect(
      lastUpdateSentText(DateTime(2026, 9, 27, 14, 3, 11, 482, 913)),
      'Last update sent: 2026-09-27 14:03:11',
    );
  });
}
