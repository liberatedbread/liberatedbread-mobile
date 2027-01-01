// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/providers/eufy_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/uv_printer_provider.dart';
import 'package:liberated_bread_mobile/screens/eufy_account_screen.dart';
import 'package:liberated_bread_mobile/screens/uv_printer_screen.dart';
import 'package:liberated_bread_mobile/services/eufy_cloud_service.dart';
import 'package:liberated_bread_mobile/services/eufy_credential_store.dart';
import 'package:liberated_bread_mobile/services/tls_trust.dart';
import 'package:liberated_bread_mobile/src/rust/api/eufy_api.dart';

import '../fakes/in_memory_settings_store.dart';

Future<EufySealedPassword> _fakeSeal(String password) async =>
    const EufySealedPassword(
      sealedBase64: 'U0VBTEVE',
      clientPublicKeyHex: '04deadbeef',
    );

/// The sign-in reply, plus one printer and its DSK — or a failure when
/// [loginOverride] is given.
MockClient _eufy({Map<String, Object?>? loginOverride, bool sendsDsk = true}) =>
    MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/v2/passport/login')) {
        return http.Response(
          jsonEncode(
            loginOverride ??
                {
                  'code': 0,
                  'data': {
                    'auth_token': 'auth-tok',
                    'user_id': 42,
                    'domain': 'https://make-app.ankermake.com',
                  },
                },
          ),
          200,
        );
      }
      if (path.endsWith('/v1/app/query_fdm_list')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': [
              {
                'station_sn': 'ST-001',
                'station_name': 'Garage E1',
                'station_model': 'E1',
                'secret_key': 'aabbccddeeff00112233445566778899',
                'p2p_did': 'P2P-XYZ',
              },
            ],
          }),
          200,
        );
      }
      if (path.endsWith('/v1/app/equipment/get_dsk_keys')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'dsk_keys': [
                if (sendsDsk) {'station_sn': 'ST-001', 'dsk_key': 'DSK-ABC'},
              ],
            },
          }),
          200,
        );
      }
      return http.Response('unexpected ${request.url}', 404);
    });

void main() {
  late InMemorySettingsStore settings;

  setUp(() => settings = InMemorySettingsStore());

  tearDown(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.resetPhysicalSize();
  });

  Widget wrap({Map<String, Object?>? loginOverride, bool sendsDsk = true}) =>
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(settings),
          eufyCloudServiceProvider.overrideWithValue(
            EufyCloudService(
              client: _eufy(loginOverride: loginOverride, sendsDsk: sendsDsk),
              seal: _fakeSeal,
            ),
          ),
        ],
        child: const MaterialApp(home: EufyAccountScreen()),
      );

  // The result list can be tall; give it room so the submit button and the
  // revealed fields are on-screen to tap and read.
  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1.0;
  }

  /// Let the genuine async sign-in (three HTTP round trips) run, then rebuild —
  /// the progress bar means pumpAndSettle never settles.
  Future<void> pumpBusy(WidgetTester tester, {int rounds = 4}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'eufyMake account email'),
      'someone@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'eufyMake account password'),
      'hunter2',
    );
    await tester.tap(find.text('Sign in and get my printers'));
    await pumpBusy(tester);
  }

  testWidgets('shows the eufyMake sign-in form', (tester) async {
    tall(tester);
    await tester.pumpWidget(wrap());
    expect(find.text('eufyMake sign-in'), findsOneWidget);
    expect(
      find.widgetWithText(TextField, 'eufyMake account email'),
      findsOneWidget,
    );
    expect(find.text('Sign in and get my printers'), findsOneWidget);
  });

  testWidgets('signs in, saves the printer, and reveals its keys', (
    tester,
  ) async {
    tall(tester);
    settings.values['tls.pin.eufymake:make-mqtt.ankermake.com'] = 'old';
    await tester.pumpWidget(wrap());
    await signIn(tester);

    expect(find.text('Saved 1 printer to this device'), findsOneWidget);
    expect(find.text('Garage E1'), findsOneWidget);
    expect(find.text('MQTT key'), findsOneWidget);
    expect(find.text('aabbccddeeff00112233445566778899'), findsOneWidget);
    expect(find.text('P2P login key'), findsOneWidget);
    expect(find.textContaining('Sign in again another day'), findsNothing);

    // And they are actually on the keychain-backed store.
    final saved = await EufyCredentialStore(settings).credentials('ST-001');
    expect(saved, isNotNull);
    expect(saved!.secretKey, 'aabbccddeeff00112233445566778899');
    expect(saved.dskKey, 'DSK-ABC');

    // The UV studio has it from here on, and the broker is met afresh.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EufyAccountScreen)),
    );
    await tester.runAsync(() => container.read(eufyAccountProvider.future));
    expect(container.read(uvPrintersProvider).single.name, 'Garage E1');
    expect(settings.values.keys.where((k) => k.startsWith('tls.')), isEmpty);
  });

  testWidgets('says when the keys for the local network did not all come', (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(wrap(sendsDsk: false));
    await signIn(tester);
    expect(find.text('Saved 1 printer to this device'), findsOneWidget);
    expect(find.textContaining('Sign in again another day'), findsOneWidget);
  });

  testWidgets('a rejected sign-in shows the error, saves nothing', (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(
      wrap(loginOverride: {'code': 26006, 'message': 'no such account'}),
    );
    await signIn(tester);

    expect(find.textContaining('did not recognise'), findsOneWidget);
    expect(settings.values.keys.where((k) => k.startsWith('eufy.')), isEmpty);
  });

  testWidgets('asks for the code eufyMake emails, and sends it back', (
    tester,
  ) async {
    tall(tester);
    final logins = <http.Request>[];
    final good = _eufy();
    final client = MockClient((request) async {
      if (!request.url.path.endsWith('/v2/passport/login')) {
        return http.Response.fromStream(await good.send(_copy(request)));
      }
      logins.add(request);
      final code = jsonDecode(request.body)['verify_code'];
      if (code == '654321') {
        return http.Response.fromStream(await good.send(_copy(request)));
      }
      return http.Response(
        jsonEncode(
          code == ''
              ? {
                  'code': 0,
                  'data': {
                    'auth_token': 'temporary',
                    'fa_info': {'step': 26052},
                  },
                }
              : {'code': 26050, 'msg': 'wrong'},
        ),
        200,
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(settings),
          eufyCloudServiceProvider.overrideWithValue(
            EufyCloudService(client: client, seal: _fakeSeal),
          ),
        ],
        child: const MaterialApp(home: EufyAccountScreen()),
      ),
    );
    final field = find.widgetWithText(TextField, 'Code from the email');
    expect(field, findsNothing);
    await signIn(tester);
    expect(field, findsOneWidget);
    expect(find.textContaining('has emailed you a code'), findsOneWidget);
    expect(settings.values.keys.where((k) => k.startsWith('eufy.')), isEmpty);

    Future<void> answer(String code) async {
      await tester.enterText(field, code);
      await tester.tap(find.text('Sign in and get my printers'));
      await pumpBusy(tester);
    }

    await answer('111111');
    expect(find.textContaining('not the code'), findsOneWidget);
    // Left empty it starts over, without the token of the code before.
    await answer('');
    expect(logins.last.headers, isNot(contains('X-Auth-Token')));
    await answer(' 654321 ');
    expect(logins.last.headers['X-Auth-Token'], 'temporary');
    expect(find.text('Saved 1 printer to this device'), findsOneWidget);
    expect(field, findsNothing);
  });

  group('with a sign-in stored', () {
    const pin = 'eufymake:broker.example';

    Future<ProviderContainer> open(WidgetTester tester) async {
      tall(tester);
      await EufyCredentialStore(settings).save(
        const EufyAccount(
          userId: '42',
          email: 'someone@example.com',
          broker: 'broker.example',
          devices: [
            EufyDevice(
              stationSn: 'ST-001',
              secretKey: '00',
              name: 'Garage E1',
              model: 'V8260',
            ),
            EufyDevice(
              stationSn: 'ST-002',
              secretKey: '00',
              name: 'Shed E1',
              model: 'V8260',
            ),
          ],
        ),
      );
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EufyAccountScreen)),
      );
      await CertificatePinStore(settings).save(pin, 'aa');
      return container;
    }

    testWidgets('signing out leaves nothing of it', (tester) async {
      final container = await open(tester);
      expect(find.text('someone@example.com'), findsOneWidget);
      expect(find.text('Garage E1, Shed E1'), findsOneWidget);
      expect(container.read(e1PrintersProvider), hasLength(2));

      await tester.tap(find.text('Sign out and remove keys'));
      await tester.pumpAndSettle();
      expect(find.textContaining('to print'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await tester.pumpAndSettle();

      expect(settings.values.keys.where((k) => k.startsWith('eufy.')), isEmpty);
      expect(await CertificatePinStore(settings).pin(pin), null);
      expect(container.read(e1PrintersProvider), isEmpty);
      expect(find.text('Sign out and remove keys'), findsNothing);
      expect(find.text('Sign in and get my printers'), findsOneWidget);
    });

    testWidgets('leaving while signing out still removes the keys', (
      tester,
    ) async {
      tall(tester);
      final gate = Completer<void>();
      final delayed = _DelayedPinDeleteStore(gate);
      await EufyCredentialStore(delayed).save(
        const EufyAccount(
          userId: '42',
          email: 'someone@example.com',
          broker: 'broker.example',
          devices: [
            EufyDevice(
              stationSn: 'ST-001',
              secretKey: '00',
              name: 'Garage E1',
              model: 'V8260',
            ),
          ],
        ),
      );
      await CertificatePinStore(delayed).save(pin, 'aa');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsStoreProvider.overrideWithValue(delayed),
            eufyCloudServiceProvider.overrideWithValue(
              EufyCloudService(client: _eufy(), seal: _fakeSeal),
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const EufyAccountScreen(),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.text('open')),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(container.read(e1PrintersProvider), hasLength(1));

      await tester.tap(find.text('Sign out and remove keys'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await tester.pump();
      await tester.pump();
      expect(delayed.waiting, isTrue);

      // Back out while the pin delete is still running.
      await tester.pageBack();
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(delayed.values.keys.where((k) => k.startsWith('eufy.')), isEmpty);
      expect(await CertificatePinStore(delayed).pin(pin), null);
      expect(container.read(e1PrintersProvider), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('changing your mind changes nothing', (tester) async {
      final container = await open(tester);
      final before = {...settings.values};
      await tester.tap(find.text('Sign out and remove keys'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(settings.values, before);
      expect(container.read(e1PrintersProvider), hasLength(2));
    });

    testWidgets('one printer can be forgotten without the other', (
      tester,
    ) async {
      final container = await open(tester);
      final printer = container.read(e1PrintersProvider).first;
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => UvPrinterScreen(printer: printer),
          ),
        ),
      );
      // Not until it settles: a printer it cannot reach is asked for ever.
      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      await settle();
      await tester.tap(find.byTooltip('Device menu'));
      await settle();
      await tester.tap(find.text('Forget this printer'));
      await settle();
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await settle();

      expect(find.byType(UvPrinterScreen), findsNothing);
      expect(await EufyCredentialStore(settings).stationSerials(), ['ST-002']);
      expect(container.read(e1PrintersProvider).map((p) => p.id), ['ST-002']);
      await tester.pump(const Duration(minutes: 2));
    });
  });
}

/// Holds up the sign-out at its first keychain delete, so a test can leave
/// the screen while it is running.
class _DelayedPinDeleteStore extends InMemorySettingsStore {
  final Completer<void> gate;
  bool waiting = false;
  _DelayedPinDeleteStore(this.gate);

  @override
  Future<void> delete(String key) async {
    if (key.startsWith('tls.pin.')) {
      waiting = true;
      await gate.future;
    }
    return super.delete(key);
  }
}

/// A request can be sent only once.
http.Request _copy(http.Request request) =>
    http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..body = request.body;
