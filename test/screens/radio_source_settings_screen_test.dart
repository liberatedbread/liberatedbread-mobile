// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/geo.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart'
    show urlOpenerProvider;
import 'package:liberated_bread_mobile/providers/location_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_source_settings_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_pack_provider.dart';
import 'package:liberated_bread_mobile/screens/radio_source_settings_screen.dart';
import 'package:liberated_bread_mobile/services/repeaterbook_client.dart';

import '../fakes/in_memory_settings_store.dart';

/// RepeaterBook's real refusal bodies. See test/fixtures/radio/README.md.
const _authInvalid =
    '{"ok":false,"error_code":"auth_invalid",'
    '"message":"Invalid user app token format."}';
const _authUnknown =
    '{"ok":false,"error_code":"auth_unknown",'
    '"message":"Unknown token."}';

/// A keychain that refuses some of what it is asked: a locked keystore, a
/// device under MDM, a simulator with no entitlement, a Linux desktop with no
/// keyring running. What it does answer is right.
class _RefusingSettingsStore extends InMemorySettingsStore {
  bool reads;
  final bool writes;

  _RefusingSettingsStore({this.reads = false, this.writes = true}) : super();
  _RefusingSettingsStore.holding(super.initial) : reads = false, writes = true;

  Never _refuse() => throw PlatformException(code: 'keychain');

  @override
  Future<String?> read(String key) async =>
      reads ? _refuse() : await super.read(key);

  @override
  Future<void> write(String key, String value) async =>
      writes ? _refuse() : await super.write(key, value);

  @override
  Future<void> delete(String key) async =>
      writes ? _refuse() : await super.delete(key);
}

class _Harness {
  final InMemorySettingsStore prefs;
  final InMemorySettingsStore secure;
  final List<Uri> opened;

  _Harness(this.prefs, this.secure, this.opened);
}

/// This screen is a long scrolling walkthrough, and a ListView does not build
/// what is below the fold. An 800x600 surface would leave steps 2 to 4 -- the
/// whole token flow -- unbuilt and unfindable, so the tests run on a tall
/// window instead of scrolling between every assertion.
void _useTallWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// There is no clipboard behind a widget test, and Clipboard.setData throws
/// MissingPluginException rather than quietly doing nothing -- which would
/// swallow the snackbar that follows it.
void _stubClipboard(WidgetTester tester) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

Future<_Harness> _pump(
  WidgetTester tester, {
  Map<String, String> secure = const {},
  Map<String, String> prefs = const {},
  InMemorySettingsStore? secureStore,
  MockClient? client,
  bool openSucceeds = true,
}) async {
  _useTallWindow(tester);
  _stubClipboard(tester);
  final prefsStore = InMemorySettingsStore({...prefs});
  secureStore ??= InMemorySettingsStore({...secure});
  final opened = <Uri>[];

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        prefsSettingsStoreProvider.overrideWith((ref) async => prefsStore),
        settingsStoreProvider.overrideWithValue(secureStore),
        if (client != null) radioHttpClientProvider.overrideWithValue(client),
        urlOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return openSucceeds;
        }),
      ],
      child: const MaterialApp(home: RadioSourceSettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(prefsStore, secureStore, opened);
}

void main() {
  testWidgets('lists the sources and says the built-ins always work', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('RepeaterBook'), findsWidgets);
    expect(find.text('myGMRS'), findsOneWidget);
    expect(find.textContaining('always available'), findsOneWidget);
    expect(find.textContaining('No account needed'), findsOneWidget);
  });

  testWidgets('a source can be switched off', (tester) async {
    final harness = await _pump(tester);
    await tester.tap(find.widgetWithText(SwitchListTile, 'myGMRS'));
    await tester.pumpAndSettle();

    expect(
      harness.prefs.values[RadioSourceSettingsNotifier.key],
      contains('mygmrs'),
    );
  });

  testWidgets('the radius can be changed', (tester) async {
    final harness = await _pump(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, '160 km').first);
    await tester.pumpAndSettle();

    expect(
      harness.prefs.values[RadioSourceSettingsNotifier.key],
      contains('160'),
    );
  });

  group('the token walkthrough', () {
    testWidgets('explains what the token is and where it lives', (
      tester,
    ) async {
      await _pump(tester);
      expect(find.textContaining('free'), findsWidgets);
      expect(
        find.textContaining('not an account you log into here'),
        findsOneWidget,
      );
      expect(find.textContaining('keychain'), findsOneWidget);
    });

    testWidgets('carries all four steps in order', (tester) async {
      await _pump(tester);
      for (final step in ['1.', '2.', '3.', '4.']) {
        expect(find.textContaining(step), findsWidgets, reason: step);
      }
    });

    testWidgets('opens their token-request page', (tester) async {
      final harness = await _pump(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Request a token'));
      await tester.pumpAndSettle();

      expect(harness.opened, hasLength(1));
      expect(
        harness.opened.single.toString(),
        RepeaterBookClient.tokenRequestUrl,
      );
    });

    testWidgets('says so when the page cannot be opened', (tester) async {
      await _pump(tester, openSucceeds: false);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Request a token'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not open'), findsOneWidget);
    });

    testWidgets('copies the app details their form asks for', (tester) async {
      await _pump(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Copy app details'));
      await tester.pumpAndSettle();
      expect(find.textContaining('copied'), findsOneWidget);
    });

    testWidgets('shows a saved token and marks it saved', (tester) async {
      await _pump(
        tester,
        secure: {RepeaterBookTokenNotifier.key: 'rbuapp_saved'},
      );
      expect(find.text('Saved'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'rbuapp_saved'))
            .controller
            ?.text,
        'rbuapp_saved',
      );
    });

    testWidgets('an empty field is refused before any request', (tester) async {
      var requests = 0;
      await _pump(
        tester,
        client: MockClient((_) async {
          requests++;
          return http.Response('{}', 200);
        }),
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Save and check'));
      await tester.pumpAndSettle();

      expect(requests, 0);
      expect(find.textContaining('Enter a token first'), findsOneWidget);
    });

    testWidgets('a working token is saved and confirmed', (tester) async {
      final harness = await _pump(
        tester,
        client: MockClient((_) async => http.Response('{"results": []}', 200)),
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Access token'),
        'rbuapp_good',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save and check'));
      await tester.pumpAndSettle();

      expect(
        harness.secure.values[RepeaterBookTokenNotifier.key],
        'rbuapp_good',
      );
      expect(find.textContaining('That token works'), findsOneWidget);
    });

    testWidgets('a mis-pasted token says to check the paste', (tester) async {
      // RepeaterBook distinguishes these itself, and they are very different
      // problems: one is a bad copy, the other an expired credential.
      await _pump(
        tester,
        client: MockClient((_) async => http.Response(_authInvalid, 401)),
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Access token'),
        'rbuapp_short',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save and check'));
      await tester.pumpAndSettle();

      expect(find.textContaining('did not recognise'), findsOneWidget);
      expect(find.textContaining('rbuapp_'), findsWidgets);
    });

    testWidgets('a refused token says to request a new one', (tester) async {
      await _pump(
        tester,
        client: MockClient((_) async => http.Response(_authUnknown, 401)),
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Access token'),
        'rbuapp_stale',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save and check'));
      await tester.pumpAndSettle();

      expect(find.textContaining('refused'), findsOneWidget);
      expect(find.textContaining('request a new one'), findsOneWidget);
    });

    testWidgets('an unreachable service still saves what was pasted', (
      tester,
    ) async {
      // Losing a pasted token because a train went into a tunnel would be its
      // own small disaster, so the save happens before the check.
      final harness = await _pump(
        tester,
        client: MockClient((_) async => throw http.ClientException('offline')),
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Access token'),
        'rbuapp_offline',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save and check'));
      await tester.pumpAndSettle();

      expect(
        harness.secure.values[RepeaterBookTokenNotifier.key],
        'rbuapp_offline',
      );
      expect(find.textContaining('has been saved'), findsOneWidget);
    });

    testWidgets('a keychain that refuses the save says so, not "saved"', (
      tester,
    ) async {
      // The save and the check shared one catch, so a throwing keychain
      // write was reported as an unreachable RepeaterBook with "The token has
      // been saved" -- about a token that was never stored.
      var requests = 0;
      await _pump(
        tester,
        secureStore: _RefusingSettingsStore(),
        client: MockClient((_) async {
          requests++;
          return http.Response('{"results": []}', 200);
        }),
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Access token'),
        'rbuapp_x',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save and check'));
      await tester.pumpAndSettle();

      expect(find.textContaining('has been saved'), findsNothing);
      expect(find.textContaining('Could not reach'), findsNothing);
      expect(find.text('Saved'), findsNothing);
      expect(find.textContaining('Could not save the token'), findsOneWidget);
      expect(requests, 0, reason: 'nothing is checked after a failed save');
      // ...and the button works again for a retry.
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save and check'),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('a keychain that cannot be read costs only the saved token', (
      tester,
    ) async {
      // The failed read was thrown again by the build, so the sources, the
      // radius and the way to paste a new token were all an error box.
      await _pump(
        tester,
        secureStore: _RefusingSettingsStore(reads: true, writes: false),
        client: MockClient((_) async => http.Response('{"results": []}', 200)),
      );

      expect(find.text('Where suggestions come from'), findsOneWidget);
      expect(find.textContaining('could not be read'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Access token'),
        'rbuapp_x',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save and check'));
      await tester.pumpAndSettle();

      expect(find.textContaining('That token works'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
      expect(find.textContaining('could not be read'), findsNothing);
    });

    testWidgets('a keychain that can be read again is, on coming back', (
      tester,
    ) async {
      // It said so for the rest of the run: nothing asked a second time.
      final keychain = _RefusingSettingsStore.holding({
        RepeaterBookTokenNotifier.key: 'rbuapp_saved',
      })..reads = true;
      await _pump(tester, secureStore: keychain);
      expect(find.textContaining('could not be read'), findsOneWidget);

      keychain.reads = false;
      final screen = tester.element(find.byType(RadioSourceSettingsScreen));
      unawaited(
        Navigator.of(screen).push(
          MaterialPageRoute<void>(
            builder: (_) => const RadioSourceSettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be read'), findsNothing);
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('a keychain that refuses to remove the token says so', (
      tester,
    ) async {
      await _pump(
        tester,
        secureStore: _RefusingSettingsStore.holding({
          RepeaterBookTokenNotifier.key: 'rbuapp_saved',
        }),
      );

      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not remove the token'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget, reason: 'it still is');
      expect(find.widgetWithText(TextButton, 'Remove'), findsOneWidget);
    });

    testWidgets('a token can be removed', (tester) async {
      final harness = await _pump(
        tester,
        secure: {RepeaterBookTokenNotifier.key: 'rbuapp_saved'},
      );

      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();

      expect(
        harness.secure.values.containsKey(RepeaterBookTokenNotifier.key),
        isFalse,
      );
      expect(find.text('Saved'), findsNothing);
    });

    testWidgets('carries the attribution their terms require', (tester) async {
      await _pump(tester);
      expect(
        find.textContaining(RepeaterBookClient.attributionLine),
        findsOneWidget,
      );
    });
  });

  testWidgets('offers to clear the cached listings', (tester) async {
    await _pump(tester);
    expect(find.text('Clear cached listings'), findsOneWidget);
    expect(find.textContaining('works offline'), findsOneWidget);
  });

  group('the remembered search position', () {
    testWidgets('can be forgotten, from disk and from memory', (tester) async {
      // Nothing removed it before: "Clear cached listings" cleared the
      // listings only, and the position stayed on the phone indefinitely.
      final harness = await _pump(
        tester,
        prefs: {
          LastLocationNotifier.key: jsonEncode(
            const SavedLocation(
              point: GeoPoint(47.61, -122.33),
              label: 'Washington',
            ).toJson(),
          ),
        },
      );
      expect(find.text('Forget location'), findsOneWidget);
      expect(find.textContaining('near Washington'), findsOneWidget);

      await tester.tap(find.text('Forget location'));
      await tester.pumpAndSettle();

      expect(
        harness.prefs.values.containsKey(LastLocationNotifier.key),
        isFalse,
      );
      expect(find.textContaining('near Washington'), findsNothing);
      expect(find.textContaining('No search position'), findsOneWidget);
      expect(find.text('Search position forgotten.'), findsOneWidget);
    });

    testWidgets('is offered but idle when nothing is remembered', (
      tester,
    ) async {
      await _pump(tester);
      final tile = tester.widget<ListTile>(
        find.widgetWithText(ListTile, 'Forget location'),
      );
      expect(tile.enabled, isFalse);
    });
  });
}
