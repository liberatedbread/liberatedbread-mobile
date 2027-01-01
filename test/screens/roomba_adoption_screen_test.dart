// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The adoption wizard as a view of the two credential routes. The routes'
// own rules — the retry loop, the offset-free extraction, what the account
// route does and does not persist — live in
// roomba_control_service_test.dart and irobot_cloud_service_test.dart.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart'
    show urlOpenerProvider;
import 'package:liberated_bread_mobile/providers/roomba_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/roomba_adoption_screen.dart';
import 'package:liberated_bread_mobile/models/ha_config.dart';
import 'package:liberated_bread_mobile/services/ha_api_client.dart';
import 'package:liberated_bread_mobile/services/ha_roomba_client.dart';
import 'package:liberated_bread_mobile/services/irobot_cloud_service.dart';
import 'package:liberated_bread_mobile/services/roomba_control_service.dart';
import 'package:liberated_bread_mobile/services/roomba_credential_store.dart';
import 'package:liberated_bread_mobile/services/settings_store.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart'
    show SpecModelDto;

import '../fakes/fake_ha_api_client.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';
import '../fakes/scripted_mqtt_socket.dart';
import '../helpers/spec_dtos.dart';
import '../helpers/surface.dart';

const _blid = '3193C60472324700';
const _password = ':1:1486937829:gktkDoYpWaDxCfGh';
const _sku = 'R980020';

/// A robot that answers the disclosure probe with [password].
///
/// It replies when the probe is WRITTEN, which is what a real robot does —
/// and, unlike replying from the constructor, it cannot race the listener the
/// service attaches a moment later.
ScriptedMqttSocket _disclosingRobot(String password) {
  final robot = ScriptedMqttSocket();
  robot.onAdd = (_) {
    final encoded = utf8.encode(password);
    // The documented reply: header, the probe's magic echoed back, a status
    // byte, then the password.
    robot.send([
      0xf0,
      encoded.length + 5,
      0xef,
      0xcc,
      0x3b,
      0x29,
      0x00,
      ...encoded,
    ]);
  };
  return robot;
}

MockClient _irobotAccount() => MockClient(_irobotAccountResponse);

/// The happy-path answers for the three round trips the account route makes,
/// so a test that only cares about ONE of them can reuse the other two.
Future<http.Response> _irobotAccountResponse(http.Request request) async {
  final path = request.url.path;
  if (path.endsWith('/v1/discover/endpoints')) {
    return http.Response(
      jsonEncode({
        'gigya': {
          'api_key': 'K',
          'datacenter_domain': 'accounts.us1.gigya.com',
        },
        'httpBase': 'https://unauth2.prod.iot.irobotapi.com',
      }),
      200,
    );
  }
  if (path.endsWith('/accounts.login')) {
    return http.Response(
      jsonEncode({
        'errorCode': 0,
        'UID': 'u',
        'UIDSignature': 's',
        'signatureTimestamp': 1,
      }),
      200,
    );
  }
  return http.Response(
    jsonEncode({
      'robots': {
        _blid: {'password': _password, 'name': 'Dorita', 'sku': 'R980020'},
      },
    }),
    200,
  );
}

/// Records every provider Riverpod tears down, so a test can assert one WAS.
class _DisposeSpy extends ProviderObserver {
  final List<ProviderBase<Object?>> disposed;
  _DisposeSpy(this.disposed);

  @override
  void didDisposeProvider(
    ProviderBase<Object?> provider,
    ProviderContainer container,
  ) {
    disposed.add(provider);
  }
}

/// A keychain that refuses to write — a locked keystore, a device under MDM,
/// a simulator with no entitlement. Reads still work, so the screen can ask
/// what is stored afterwards and find nothing.
class _RefusingSettingsStore implements SettingsStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async =>
      throw StateError('keychain refused the write');

  @override
  Future<void> delete(String key) async {}

  @override
  Future<Map<String, String>> readAll() async => const {};
}

void main() {
  late InMemorySettingsStore settings;
  final opened = <Uri>[];

  setUp(() {
    settings = InMemorySettingsStore();
    opened.clear();
  });

  /// The screen under a ProviderScope with every outward edge faked: no
  /// sockets, no HTTP, no keychain, no url_launcher channel.
  Widget wrap({
    RoombaTlsConnect? connect,
    http.Client? cloudClient,
    int passwordAttempts = 1,
    HaRoombaClient? homeAssistant,
    SettingsStore? store,
    SpecModelDto? unreachable,
  }) {
    final codec = FakeSpecCodec();
    return ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(store ?? settings),
        specCodecProvider.overrideWithValue(codec),
        urlOpenerProvider.overrideWithValue((url) async {
          opened.add(url);
          return true;
        }),
        if (connect != null)
          roombaPasswordServiceProvider.overrideWithValue(
            RoombaPasswordService(codec: codec, connect: connect),
          ),
        if (cloudClient != null)
          iRobotCloudServiceProvider.overrideWithValue(
            IRobotCloudService(client: cloudClient),
          ),
        // Overridden directly rather than by seeding the HA config: what the
        // wizard branches on is "is there a client", and going through the
        // config notifier would test that notifier instead.
        haRoombaClientProvider.overrideWithValue(homeAssistant),
        unreachableRoombaProvider.overrideWith(
          (ref, sku) async => sku == _sku ? unreachable : null,
        ),
      ],
      child: MaterialApp(
        home: RoombaAdoptionScreen(
          blid: _blid,
          host: '192.168.1.103',
          robotName: 'Dorita',
          sku: _sku,
          // One attempt by default: the retry loop's own behaviour belongs to
          // roomba_control_service_test, and waiting out four retry intervals
          // here would buy nothing.
          passwordAttempts: passwordAttempts,
        ),
      ),
    );
  }

  /// Let a running route finish, then rebuild.
  ///
  /// Two things make this fiddlier than `pumpAndSettle`. The wizard shows a
  /// [LinearProgressIndicator] while a route runs, and that schedules frames
  /// forever — so settling never happens however fast the work completes. And
  /// the routes are genuine async chains (a socket exchange, three HTTP
  /// round trips) whose continuations do not run on pumped fake time.
  ///
  /// `runAsync` gives them the real event loop for a moment; the pump
  /// afterwards is what draws the result.
  Future<void> pumpBusy(WidgetTester tester, {int rounds = 4}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  Future<RoombaCredentials?> stored() =>
      RoombaCredentialStore(settings).credentials(_blid);

  testWidgets('offers all three password routes', (tester) async {
    await tester.pumpWidget(wrap());

    expect(find.text('Hold the HOME button'), findsOneWidget);
    expect(find.text('Sign in with iRobot'), findsOneWidget);
    expect(find.text('I already have the BLID and password'), findsOneWidget);
    // The account route's ordering trap, stated where the choice is made.
    expect(find.textContaining('before you block'), findsOneWidget);
  });

  testWidgets('the button route saves the password and reveals it', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(connect: (_, _, _) async => _disclosingRobot(_password)),
    );

    await tester.tap(find.text('Hold the HOME button'));
    await tester.pumpAndSettle();
    // The steps are ordered because the order is what makes it work.
    expect(find.text('Do this in order'), findsOneWidget);

    await tester.tap(find.text('I held HOME — ask the robot'));
    await pumpBusy(tester);

    expect(find.text('Screenshot this'), findsOneWidget);
    // The whole credential, on screen, selectable. This is the point of the
    // screen: capture it once and never do this again on any device.
    expect(find.text(_password), findsOneWidget);
    expect(find.text(_blid), findsOneWidget);
    expect(find.text('192.168.1.103'), findsOneWidget);

    final saved = await stored();
    expect(
      saved!.password,
      _password,
      reason: 'stored verbatim, leading colon and all',
    );
    expect(saved.name, 'Dorita');
    expect(saved.lastIp, '192.168.1.103');
  });

  testWidgets('the account route saves the same credentials', (tester) async {
    await tester.pumpWidget(wrap(cloudClient: _irobotAccount()));

    await tester.tap(find.text('Sign in with iRobot'));
    await tester.pumpAndSettle();

    // The promise made at the point the password is typed.
    expect(find.text('Not stored. Sent to iRobot once.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'iRobot account email'),
      'someone@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'iRobot account password'),
      'account-secret',
    );
    await tester.tap(find.text('Sign in and get my robots'));
    await pumpBusy(tester);

    expect(find.text('Screenshot this'), findsOneWidget);
    expect((await stored())!.password, _password);
    // The account password reached the network and nothing else.
    expect(
      settings.values.values.any((v) => v.contains('account-secret')),
      isFalse,
      reason: 'the iRobot account password must never be persisted',
    );
  });

  /// iRobot runs several regional APIs, and the wrong one signs in fine and
  /// then reports no robots. The country therefore has to reach the request,
  /// and has to be correctable — the phone's country and the account's are not
  /// always the same.
  testWidgets('the account route sends the region the user can edit', (
    tester,
  ) async {
    // Opening the region disclosure makes the form taller than the default
    // test viewport; a tall surface keeps the submit button on screen so its
    // tap lands rather than falling off the bottom of the list.
    useSurface(tester, const Size(500, 2000));
    final countries = <String>[];
    await tester.pumpWidget(
      wrap(
        cloudClient: MockClient((request) async {
          if (request.url.path.endsWith('/v1/discover/endpoints')) {
            countries.add(request.url.queryParameters['country_code'] ?? '');
          }
          return _irobotAccountResponse(request);
        }),
      ),
    );

    await tester.tap(find.text('Sign in with iRobot'));
    await tester.pumpAndSettle();

    // The region lives in a collapsed "Account region" disclosure — it is
    // prefilled for the common case and only worth opening when an account was
    // made in another country. Open it to read and correct it.
    await tester.tap(find.text('Account region'));
    await tester.pumpAndSettle();

    // Prefilled from the device locale, which the test binding reports as US —
    // so the field is populated rather than demanding input for the common
    // case.
    final region = find.widgetWithText(TextField, 'Country code');
    expect(tester.widget<TextField>(region).controller!.text, 'US');

    await tester.enterText(region, 'de');
    await tester.enterText(
      find.widgetWithText(TextField, 'iRobot account email'),
      'someone@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'iRobot account password'),
      'account-secret',
    );
    await tester.tap(find.text('Sign in and get my robots'));
    await pumpBusy(tester);

    // Upper-cased on the way out: the API wants DE, the user typed de.
    expect(countries, ['DE']);
  });

  /// The account can hold robots that are not the one this screen was opened
  /// for. Adopting the first of them would store a DIFFERENT robot's password
  /// under that robot's BLID: the screen reports success, the robot the user
  /// picked still has nothing saved, and the failure turns up later somewhere
  /// else entirely.
  testWidgets('a robot missing from the account fails instead of adopting '
      'another one', (tester) async {
    await tester.pumpWidget(
      wrap(
        cloudClient: MockClient((request) async {
          if (request.url.path.endsWith('/v1/discover/endpoints') ||
              request.url.path.endsWith('/accounts.login')) {
            return _irobotAccountResponse(request);
          }
          // A real account, real robots — none of them this one.
          return http.Response(
            jsonEncode({
              'robots': {
                'AAAA1111BBBB2222': {
                  'password': ':1:9999999999:someoneElsesRobot',
                  'name': 'Downstairs',
                  'sku': 'R980020',
                },
              },
            }),
            200,
          );
        }),
      ),
    );

    await tester.tap(find.text('Sign in with iRobot'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'iRobot account email'),
      'someone@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'iRobot account password'),
      'account-secret',
    );
    await tester.tap(find.text('Sign in and get my robots'));
    await pumpBusy(tester);

    // Nothing adopted, and nothing stored under EITHER blid.
    expect(find.text('Screenshot this'), findsNothing);
    expect(await stored(), isNull);
    expect(
      settings.values.values.any((v) => v.contains('someoneElsesRobot')),
      isFalse,
      reason: 'another robot\'s password was saved',
    );
    // The message has to name the robot and say what to do instead, or the
    // user is left with "it did not work".
    expect(find.textContaining(_blid), findsOneWidget);
    expect(find.textContaining('Downstairs'), findsOneWidget);
  });

  /// If Home Assistant is connected it is ALREADY talking to the robot, and
  /// the robot serves one client at a time. Adopting a password here would
  /// make this app a second contender for that slot; going through HA makes it
  /// a client of the thing that already holds it. So the wizard leads with it.
  testWidgets('leads with Home Assistant when it is connected', (tester) async {
    final api = FakeHaApiClient();
    api.entities = {
      'vacuum.dorita': const HaEntityState(
        entityId: 'vacuum.dorita',
        state: 'docked',
        attributes: {'friendly_name': 'Dorita'},
      ),
    };
    await tester.pumpWidget(
      wrap(
        homeAssistant: HaRoombaClient(
          api: api,
          config: const HaConfig(
            baseUrl: 'http://ha.local:8123',
            token: 'llat',
            deviceId: 'device',
          ),
        ),
      ),
    );

    expect(find.text('Use Home Assistant'), findsOneWidget);
    expect(find.textContaining('no password on this phone'), findsOneWidget);
    // The password routes are still reachable — steering, not blocking.
    expect(find.text('Hold the HOME button'), findsOneWidget);
  });

  // Before the fix the reveal always drew a Password row, blank on this
  // route (Home Assistant holds the password), with a working Copy button
  // under text calling it what every local client will ask for.
  testWidgets('adopting through Home Assistant reveals the entity, not a '
      'blank password', (tester) async {
    useSurface(tester, const Size(500, 1800));
    final api = FakeHaApiClient();
    api.entities = {
      'vacuum.dorita': const HaEntityState(
        entityId: 'vacuum.dorita',
        state: 'docked',
        attributes: {'friendly_name': 'Dorita'},
      ),
    };
    await tester.pumpWidget(
      wrap(
        homeAssistant: HaRoombaClient(
          api: api,
          config: const HaConfig(
            baseUrl: 'http://ha.local:8123',
            token: 'llat',
            deviceId: 'device',
          ),
        ),
      ),
    );

    await tester.tap(find.text('Use Home Assistant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('vacuum.dorita'));
    await tester.pumpAndSettle();

    expect(find.text('Adopted — saved to this device'), findsOneWidget);
    expect(find.text('Password'), findsNothing);
    expect(find.byTooltip('Copy Password'), findsNothing);
    expect(find.text('Home Assistant entity'), findsOneWidget);
    expect(find.text('vacuum.dorita'), findsOneWidget);
    expect((await stored())?.haEntityId, 'vacuum.dorita');
  });

  /// And when it is not connected, the option is absent rather than a dead
  /// button: there would be nothing to pick from.
  testWidgets('offers no Home Assistant route when it is not connected', (
    tester,
  ) async {
    await tester.pumpWidget(wrap());

    expect(find.text('Use Home Assistant'), findsNothing);
    expect(find.text('Hold the HOME button'), findsOneWidget);
  });

  // A 2025 Roomba can answer the same scan, and then got the same promise: a
  // local protocol, and three ways to a password that nothing would take.
  testWidgets('a model this app can\'t control directly is told what can', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(unreachable: matterRoomba));
    await tester.pump();

    expect(find.text(matterRoomba.name), findsOneWidget);
    expect(find.text(notDirectlyTitle), findsOneWidget);
    expect(find.textContaining('speaks a local protocol'), findsNothing);
    expect(find.text('Sign in with iRobot'), findsNothing);
    expect(find.text('Hold the HOME button'), findsNothing);

    // The table is only what people have reported, so a try stays possible.
    await tester.tap(find.text('Try to control it directly anyway'));
    await tester.pump();
    expect(find.text('Sign in with iRobot'), findsOneWidget);
    expect(find.text('Hold the HOME button'), findsOneWidget);
  });

  testWidgets('such a model gets to Home Assistant without the advice for '
      'the older ones', (tester) async {
    await tester.pumpWidget(wrap(unreachable: cloudOnlyRoomba));
    await tester.pump();

    // Not connected, and offered all the same: its screen says what to do.
    await tester.tap(find.text('Use Home Assistant'));
    await tester.pumpAndSettle();

    expect(find.text('How to reach this robot'), findsOneWidget);
    expect(find.text(cloudOnlyTitle), findsOneWidget);
    expect(find.textContaining('Connect it in Settings'), findsOneWidget);
    // That integration doesn't work with these.
    expect(find.textContaining('Roomba integration'), findsNothing);
  });

  testWidgets('the paste route keeps the whole password', (tester) async {
    await tester.pumpWidget(wrap());

    await tester.tap(find.text('I already have the BLID and password'));
    await tester.pumpAndSettle();
    // The mistake this field invites, named before it happens.
    expect(
      find.text('Paste the whole thing, including the leading colon.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField).last, _password);
    await tester.tap(find.text('Save'));
    await pumpBusy(tester);

    expect((await stored())!.password, _password);
  });

  // R-101: the paste route's try had a finally and no catch, so a keychain
  // that refused the write threw out of a fire-and-forget button callback —
  // the spinner cleared, the panel did not change, and nothing said the
  // password had not been stored.
  testWidgets('a keychain that refuses the write says so', (tester) async {
    await tester.pumpWidget(wrap(store: _RefusingSettingsStore()));

    await tester.tap(find.text('I already have the BLID and password'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, _password);
    await tester.tap(find.text('Save'));
    await pumpBusy(tester);

    expect(
      find.textContaining('Could not save that password on this device'),
      findsOneWidget,
    );
    expect(find.text('Adopted — saved to this device'), findsNothing);
  });

  testWidgets('an empty paste is refused rather than saved', (tester) async {
    await tester.pumpWidget(wrap());

    await tester.tap(find.text('I already have the BLID and password'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Both the BLID and the password'),
      findsOneWidget,
    );
    expect(await stored(), isNull);
  });

  /// The cipher gap is not a retry situation. The panel has to say what does
  /// work instead of implying "try again" — otherwise someone spends an
  /// evening re-holding a button that was never the problem.
  /// The cipher gap cannot be retried away, so the panel has to offer routes
  /// rather than hope. The first of them is handing the robot to something
  /// that CAN talk to it — which is also the answer to the one-client problem,
  /// and the only answer for a robot this phone cannot reach.
  testWidgets('a legacy-TLS failure offers the routes that do work', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        connect: (_, _, _) async => throw const RoombaConnectionException(
          'The TLS handshake failed.',
          legacyTlsSuspected: true,
        ),
      ),
    );

    await tester.tap(find.text('Hold the HOME button'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I held HOME — ask the robot'));
    await pumpBusy(tester);

    expect(find.textContaining('TLS handshake failed'), findsOneWidget);
    // Says plainly that retrying cannot work, and names what can.
    expect(find.textContaining('no amount of retrying'), findsOneWidget);
    expect(find.textContaining('Home Assistant'), findsOneWidget);
    // The way out is reachable from here, not just described.
    expect(find.text('Reach it another way'), findsOneWidget);
    expect(find.text('dorita980'), findsOneWidget);
    expect(find.text('rest980'), findsOneWidget);
    expect(await stored(), isNull);

    await tester.ensureVisible(find.text('rest980'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('rest980'));
    await tester.pump();
    expect(opened.single.toString(), contains('koalazak/rest980'));
  });

  testWidgets('a failed handshake explains itself and saves nothing', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        connect: (_, _, _) async =>
            throw const RoombaPasswordException('not in disclosure mode'),
      ),
    );

    await tester.tap(find.text('Hold the HOME button'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I held HOME — ask the robot'));
    await pumpBusy(tester);

    // The service's own words, not our fallback: RoombaPasswordException is a
    // UserFacingException precisely so the specific reason survives to the
    // screen. "did not hand over a password" would be true but useless.
    expect(find.textContaining('not in disclosure mode'), findsOneWidget);
    expect(await stored(), isNull);
    // No dead-end advice for a retryable failure — the steps are still there.
    expect(find.text('I held HOME — ask the robot'), findsOneWidget);
  });

  // R-056: the provider's doc promised "constructed per use and disposed with
  // the ref" while it was a plain root-scope Provider — one http.Client
  // holding a Gigya sign-in, kept for the life of the app.
  testWidgets('the iRobot client is closed with the wizard', (tester) async {
    final disposed = <ProviderBase<Object?>>[];
    await tester.pumpWidget(
      ProviderScope(
        observers: [_DisposeSpy(disposed)],
        overrides: [
          settingsStoreProvider.overrideWithValue(settings),
          specCodecProvider.overrideWithValue(FakeSpecCodec()),
          urlOpenerProvider.overrideWithValue((url) async => true),
          haRoombaClientProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(home: SizedBox()),
      ),
    );
    final navigator = Navigator.of(
      tester.element(find.byType(SizedBox)),
      rootNavigator: true,
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const RoombaAdoptionScreen(
            blid: _blid,
            host: '192.168.1.103',
            robotName: 'Dorita',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(disposed, isNot(contains(iRobotCloudServiceProvider)));

    navigator.pop();
    await tester.pumpAndSettle();

    expect(disposed, contains(iRobotCloudServiceProvider));
  });

  testWidgets('credits dorita980 on every step, tappably', (tester) async {
    await tester.pumpWidget(wrap());

    Finder credit() => find.textContaining('koalazak/dorita980\'s work (MIT)');
    expect(credit(), findsOneWidget);

    await tester.tap(find.text('Hold the HOME button'));
    await tester.pumpAndSettle();
    // The credit closes a lazily built list: on this longer step it is below
    // the fold of the test surface, and only exists once scrolled to.
    await tester.scrollUntilVisible(
      credit(),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(credit(), findsOneWidget, reason: 'not just on the first step');

    await tester.ensureVisible(find.text('github.com/koalazak/dorita980'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('github.com/koalazak/dorita980'));
    await tester.pump();
    expect(opened.single.toString(), 'https://github.com/koalazak/dorita980');
  });
}
