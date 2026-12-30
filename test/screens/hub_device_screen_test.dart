// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The hub screen end to end against fakes: unpaired shows the link-button
// story, paired enumerates children from ONE state GET, a toggle carries the
// credential and the child id, every write is followed by a re-read, and
// error type 1 flips the screen back to pairing with its reason stated.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/hub_control_provider.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/hub_device_screen.dart';
import 'package:liberated_bread_mobile/services/hub_credential_store.dart';
import 'package:liberated_bread_mobile/services/hub_http_client.dart';
import 'package:liberated_bread_mobile/services/hue_bridge_vocabulary.dart';
import 'package:liberated_bread_mobile/services/hue_pairing_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/hub_child_light_card.dart';

import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';

const _bridgeId = '001788FFFEAABBCC';

const _credential = NetworkSourceParamDto(param: 'username', name: 'username');
const _instance = NetworkSourceParamDto(param: 'id', name: 'id');

const _lightEntity = NetworkEntityDto(
  isInstanced: true,
  name: 'Hue Light',
  platform: 'light',
  transport: 'http',
  stateCommand: 'Lights',
  options: [],
  actions: [
    NetworkActionDto(
      role: 'turn_on',
      transport: 'http',
      commandName: 'light_turn_on',
      userParams: [],
      readBack: [],
      credentials: [_credential],
      instanceParams: [_instance],
    ),
    NetworkActionDto(
      role: 'turn_off',
      transport: 'http',
      commandName: 'light_turn_off',
      userParams: [],
      readBack: [],
      credentials: [_credential],
      instanceParams: [_instance],
    ),
    NetworkActionDto(
      role: 'set_brightness',
      transport: 'http',
      commandName: 'light_set_brightness',
      userParams: ['bri'],
      readBack: [],
      credentials: [_credential],
      instanceParams: [_instance],
      min: 1,
      max: 254,
    ),
  ],
);

NetworkDevice _device({
  Map<String, String> txt = const {'bridgeid': _bridgeId, 'modelid': 'BSB002'},
}) => NetworkDevice(
  // RFC 5737 TEST-NET-2, a documentation address: this is a widget test
  // driven by _StubHubClient, so the host is never dialed, but keeping it
  // in a reserved range means the fixture cannot be read as (or collide
  // with) a real device on whatever LAN the suite runs on.
  host: '198.51.100.11',
  name: 'Philips Hue - FCB0',
  txt: txt,
  sources: const {NetworkDiscoverySource.mdns},
  discoveredAt: DateTime(2026),
);

NetworkReadingDto _onOff(bool on) => NetworkReadingDto(
  kind: NetworkReadingKind.onOff,
  isOn: on,
  label: null,
  number: null,
  raw: on ? '1' : '0',
);

NetworkReadingDto _number(double n) => NetworkReadingDto(
  kind: NetworkReadingKind.number,
  isOn: null,
  label: null,
  number: n,
  raw: '$n',
);

/// Answers every send with a canned body and records the requests, in order.
class _StubHubClient extends HubHttpClient {
  final List<HttpRequestDto> sent = [];

  /// The bridge id each [sent] request was addressed under, in order.
  final List<String> sentBridgeIds = [];
  Object? sendError;

  /// When true, [sendError] is thrown on the GET state read too, not only on
  /// writes — how the initial-load auth-failure path is exercised.
  bool errorOnGet = false;

  /// When set, every write waits on it — two sends held in flight at once.
  Completer<void>? putGate;

  /// When set, the first GET after a write fails with it: the bridge took
  /// the write, then the re-read failed.
  Object? getErrorAfterPut;
  bool _putSeen = false;

  /// The `/api/config` identity the screen probes for on every load. An
  /// advertised bridgeid is only a claim — it scopes the credential and the
  /// pin — so the screen confirms it against the device itself, and a stub
  /// that answered nothing here would dial the documentation address.
  String configBody = '{"bridgeid":"$_bridgeId","modelid":"BSB002"}';
  String? observedCn = _bridgeId;
  int configFetches = 0;

  /// When set, the probe fails with it instead of answering — a bridge that
  /// is unreachable, or one whose pinned certificate no longer matches.
  Object? configError;

  _StubHubClient(HubCredentialStore store) : super(credentials: store);

  @override
  Future<HubConfigProbe> fetchConfig(
    String host, {
    String? expectedBridgeId,
  }) async {
    configFetches++;
    final error = configError;
    if (error != null) return Future<HubConfigProbe>.error(error);
    return HubConfigProbe(body: configBody, observedCn: observedCn);
  }

  @override
  Future<String> send(
    String host,
    String bridgeId,
    HttpRequestDto request,
  ) async {
    sent.add(request);
    sentBridgeIds.add(bridgeId);
    if (request.method != 'GET') {
      _putSeen = true;
      await putGate?.future;
    } else if (_putSeen && getErrorAfterPut != null) {
      final error = getErrorAfterPut!;
      getErrorAfterPut = null;
      return Future<String>.error(error);
    }
    final error = sendError;
    if (error != null && (errorOnGet || request.method != 'GET')) {
      sendError = null;
      return Future<String>.error(error);
    }
    return '{"canned":true}';
  }
}

/// A keychain that starts refusing when told to.
class _Keychain extends InMemorySettingsStore {
  bool refusesReads = false;
  bool refusesWrites = false;

  void _check(bool refuses) {
    if (refuses) throw PlatformException(code: 'keychain');
  }

  @override
  Future<String?> read(String key) async {
    _check(refusesReads);
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    _check(refusesWrites);
    return super.write(key, value);
  }

  @override
  Future<void> delete(String key) async {
    _check(refusesWrites);
    return super.delete(key);
  }
}

/// A bridge whose button has just been pressed.
class _PairsAtOnce extends HuePairingService {
  _PairsAtOnce({required super.codec, required super.client});

  @override
  Future<PairingResult> pair({
    required String specYaml,
    required String host,
    required String bridgeId,
    Duration window = HuePairingService.defaultWindow,
    Duration interval = HuePairingService.defaultInterval,
    Future<void>? cancelled,
    void Function(int attempt)? onAttempt,
  }) async => const PairingResult(username: 'issued');
}

void main() {
  late _Keychain settings;
  late HubCredentialStore store;
  late _StubHubClient client;
  late FakeSpecCodec codec;

  setUp(() {
    settings = _Keychain();
    store = HubCredentialStore(settings);
    client = _StubHubClient(store);
    codec = FakeSpecCodec(
      networkEntities: (_) => const [_lightEntity],
      networkHttpRequest: (name, values) => HttpRequestDto(
        method: name == 'Lights' ? 'GET' : 'PUT',
        path: '/rendered/$name',
        body: name == 'Lights' ? '' : '{"rendered":"$name"}',
      ),
      instances: const [
        NetworkInstanceDto(id: '1', label: 'Kitchen counter'),
        NetworkInstanceDto(id: '2', label: 'Hallway'),
      ],
      instanceReadings: (id) => id == '1'
          ? [
              NetworkRoleReadingDto(role: 'is_on', reading: _onOff(true)),
              NetworkRoleReadingDto(role: 'brightness', reading: _number(254)),
            ]
          : [
              NetworkRoleReadingDto(role: 'is_on', reading: _onOff(false)),
              NetworkRoleReadingDto(role: 'brightness', reading: _number(77)),
            ],
    );
  });

  Widget wrap({NetworkDevice? device}) => ProviderScope(
    overrides: [
      settingsStoreProvider.overrideWithValue(settings),
      specCodecProvider.overrideWithValue(codec),
      hubHttpClientProvider.overrideWithValue(client),
      huePairingServiceProvider.overrideWithValue(
        _PairsAtOnce(codec: codec, client: client),
      ),
    ],
    child: MaterialApp(
      home: HubDeviceScreen(
        device: device ?? _device(),
        controls: const NetworkControls(
          specYaml: 'yaml',
          entities: [_lightEntity],
        ),
      ),
    ),
  );

  testWidgets('the ad bar is there', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Dismiss ad'), findsOneWidget);
  });

  testWidgets('unpaired shows the link-button story, not empty controls', (
    tester,
  ) async {
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.text('Not paired yet'), findsOneWidget);
    expect(find.text('Pair with bridge'), findsOneWidget);
    expect(find.byType(HubChildLightCard), findsNothing);
    expect(
      client.sent,
      isEmpty,
      reason:
          'no credential, no requests — the unpaired state must not '
          'improvise sends the bridge answers with error 1',
    );
  });

  testWidgets('paired enumerates every light from one state GET', (
    tester,
  ) async {
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.byType(HubChildLightCard), findsNWidgets(2));
    expect(find.text('Kitchen counter'), findsOneWidget);
    expect(find.text('Hallway'), findsOneWidget);
    expect(
      client.sent.where((r) => r.method == 'GET'),
      hasLength(1),
      reason:
          'enumeration and every child\'s state ride the one GET the '
          'spec binds — per-child polling is how a client gets throttled',
    );

    final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches.map((s) => s.value), [true, false]);
  });

  testWidgets('a toggle carries the credential and child id, then re-reads', (
    tester,
  ) async {
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    // Hallway is off; its switch asks for on.
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();

    final call = codec.renderNetworkHttpCommandCalls.single;
    expect(call.commandName, 'light_turn_on');
    expect(call.values, {'username': 'testuser', 'id': '2'});

    // PUT then a fresh GET: the reply was an acknowledgement, not state.
    final methods = client.sent.map((r) => r.method).toList();
    expect(methods, ['GET', 'PUT', 'GET']);
  });

  // The in-flight marker was one slot: tapping a second light moved it, so
  // the first card re-enabled mid-write and could be sent again.
  testWidgets('two lights in flight at once both stay busy', (tester) async {
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    client.putGate = Completer<void>();

    await tester.tap(find.byType(Switch).last);
    await tester.pump();
    // Hallway is busy; Kitchen counter's switch is the one left.
    await tester.tap(find.byType(Switch));
    await tester.pump();

    expect(find.byType(Switch), findsNothing);
    expect(
      find.descendant(
        of: find.byType(HubChildLightCard),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNWidgets(2),
    );

    client.putGate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNWidgets(2));
  });

  testWidgets('a refused write says so however far down the light is', (
    tester,
  ) async {
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );
    codec.instances = [
      for (var i = 1; i <= 30; i++) NetworkInstanceDto(id: '$i', label: 'L$i'),
    ];
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('L30'), 300);
    await tester.pumpAndSettle();
    client.sendError = HubTransportException('HTTP 503');

    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('did not accept that').hitTestable(),
      findsOneWidget,
    );
  });

  // By the re-read the bridge has taken the write. Sharing one catch called
  // a failed re-read "did not accept that. Try again." — a retry writes
  // twice.
  testWidgets('a failed re-read after a write is not called a refusal', (
    tester,
  ) async {
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    client.getErrorAfterPut = Exception('re-read timed out');

    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();

    expect(find.textContaining('did not accept'), findsNothing);
    expect(find.textContaining('could not read back'), findsOneWidget);
  });

  testWidgets('a brightness commit sends the rounded value', (tester) async {
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    await tester.drag(find.byType(Slider).first, const Offset(-60, 0));
    await tester.pumpAndSettle();

    final call = codec.renderNetworkHttpCommandCalls.single;
    expect(call.commandName, 'light_set_brightness');
    expect(call.values['username'], 'testuser');
    expect(call.values['id'], '1');
    expect(
      int.tryParse(call.values['bri'] ?? ''),
      isNotNull,
      reason: 'the slider commits a whole number in the device range',
    );
  });

  testWidgets('error type 1 flips back to pairing and says why', (
    tester,
  ) async {
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'stale'),
    );
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    expect(find.byType(HubChildLightCard), findsNWidgets(2));

    client.sendError = HubAuthException('unauthorized user');
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    expect(find.text('Pair with bridge'), findsOneWidget);
    expect(find.textContaining('no longer recognizes'), findsOneWidget);
  });

  testWidgets('error type 1 on the initial load flips to pairing, not a '
      'dead "try scanning again"', (tester) async {
    // A bridge reset since pairing: the very first state GET answers error 1,
    // so _load (not just _send) must recover. Without the on-HubAuthException
    // clause the screen sat paired-but-empty behind a scan-again banner a
    // re-scan could never fix.
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'stale'),
    );
    client
      ..errorOnGet = true
      ..sendError = HubAuthException('unauthorized user');

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.text('Pair with bridge'), findsOneWidget);
    expect(find.textContaining('no longer recognizes'), findsOneWidget);
    expect(find.byType(HubChildLightCard), findsNothing);
    // The misleading transport banner must not be what the user sees.
    expect(find.textContaining('try scanning again'), findsNothing);
  });

  testWidgets('a cached bridgeid the device disagrees with is refused', (
    tester,
  ) async {
    // Regression. The advertised id used to be trusted outright whenever it
    // was 16 characters, which skipped the probe entirely on a saved device —
    // and that id scopes both the stored pairing credential and the pinned
    // certificate. So a cached host whose lease has moved to another device
    // would fetch the OLD bridge's whitelist username and send it there.
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );
    client.configBody = '{"bridgeid":"001788FFFE999999","modelid":"BSB002"}';
    client.observedCn = '001788FFFE999999';

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(
      client.configFetches,
      1,
      reason: 'the probe must run even when the sighting carried an id',
    );
    expect(find.byType(HubChildLightCard), findsNothing);
    expect(
      find.textContaining('forget it below and pair again'),
      findsOneWidget,
    );
    expect(
      client.sent,
      isEmpty,
      reason:
          'the credential for the id we no longer trust must not be '
          'sent to whatever device now holds that address',
    );
  });

  testWidgets('after a bridgeid mismatch, Forget clears the stale material and '
      'pairing targets the bridge that is actually there', (tester) async {
    // Regression. The mismatch is thrown before _bridgeId is ever assigned,
    // and Forget used to key off _bridgeId alone: the banner said "forget it
    // below and pair again", the menu item did nothing, Pair stayed greyed
    // out, and the only exit was the back button — with the credential and
    // pin for the id we no longer trust still in the store.
    const newBridge = '001788FFFE999999';
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );
    await store.saveCertPin(_bridgeId, 'ab' * 32);
    client.configBody = '{"bridgeid":"$newBridge","modelid":"BSB002"}';
    client.observedCn = newBridge;

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    expect(
      find.textContaining('forget it below and pair again'),
      findsOneWidget,
    );

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget this bridge'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
    await tester.pumpAndSettle();

    expect(await store.credentials(_bridgeId), isNull);
    expect(await store.certPin(_bridgeId), isNull);
    expect(
      find.textContaining('forget it below'),
      findsNothing,
      reason: 'the instruction has been carried out',
    );
    expect(
      client.sent,
      isEmpty,
      reason: 'still nothing sent under the id we did not trust',
    );

    // The device's own (certificate-confirmed) identity is what the screen
    // now runs on: the reload did not re-probe and re-refuse, and Pair is
    // live so the new credential and pin will land under that key.
    expect(client.configFetches, 1);
    final pair = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Pair with bridge'),
    );
    expect(pair.onPressed, isNotNull, reason: 'Pair is the promised way out');
  });

  testWidgets(
    'after the forget, a pairing already held for the bridge actually '
    'there is used, keyed by its own id',
    (tester) async {
      // The other half of the mismatch recovery: once the stale sighting is
      // forgotten, the identity in force is the one the device proved, so a
      // credential stored under it (paired from a fresh scan, say) is the one
      // that goes out — and it goes out addressed to that id, never the old.
      const newBridge = '001788FFFE999999';
      await store.saveCredentials(
        _bridgeId,
        const HubCredentials(username: 'stale'),
      );
      await store.saveCredentials(
        newBridge,
        const HubCredentials(username: 'fresh'),
      );
      client.configBody = '{"bridgeid":"$newBridge","modelid":"BSB002"}';
      client.observedCn = newBridge;

      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();
      expect(client.sent, isEmpty);

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forget this bridge'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();

      expect(await store.credentials(_bridgeId), isNull);
      expect(
        (await store.credentials(newBridge))?.username,
        'fresh',
        reason: 'forgetting the old bridge must not touch the new one',
      );
      expect(find.byType(HubChildLightCard), findsNWidgets(2));
      expect(
        client.sentBridgeIds,
        [newBridge],
        reason: 'the one state GET goes out under the id the device proved',
      );
    },
  );

  testWidgets(
    'a mismatch with nothing known to forget under greys the menu item '
    'and does not promise a forget',
    (tester) async {
      // A sighting with no bridgeid, and a device whose certificate disagrees
      // with its own claim: there is no id any stored material could be keyed
      // by, so the honest thing is a disabled item and a banner that does not
      // instruct an action the screen cannot perform.
      client.observedCn = '001788FFFE999999';

      await tester.pumpWidget(wrap(device: _device(txt: const {})));
      await tester.pumpAndSettle();

      expect(find.textContaining('security check'), findsOneWidget);
      expect(find.textContaining('forget it below'), findsNothing);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      final item = tester.widget<PopupMenuItem<String>>(
        find.widgetWithText(PopupMenuItem<String>, 'Forget this bridge'),
      );
      expect(item.enabled, isFalse);
    },
  );

  testWidgets('a probe iOS blocked at the Local Network gate says so and '
      'offers Settings', (tester) async {
    client.configError = HubLocalNetworkDeniedException();
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.textContaining('Local Network'), findsOneWidget);
    expect(find.textContaining('Could not reach the bridge'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Open Settings'), findsOneWidget);

    // Allowed, then Refresh: the error and its button both go.
    client.configError = null;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Open Settings'), findsNothing);
  });

  testWidgets('a failed probe can be retried from the app bar', (tester) async {
    // Refresh used to be built only when paired, so a transient failure on
    // the very first probe left no way to try again from this screen.
    client.configError = HubTransportException('no route to host');
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not reach the bridge'), findsOneWidget);
    expect(find.text('Open Settings'), findsNothing);

    client.configError = null;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not reach the bridge'), findsNothing);
    expect(find.text('Not paired yet'), findsOneWidget);
    expect(client.configFetches, 2);
  });

  testWidgets('a bridge that hangs up is there, and is not called gone', (
    tester,
  ) async {
    client.configError = HubHungUpException('reset by peer');
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.textContaining('hung up'), findsOneWidget);
    expect(find.textContaining('Could not reach'), findsNothing);
    expect(find.textContaining('new address'), findsNothing);
  });

  testWidgets('forgetting the bridge clears the pairing after confirmation', (
    tester,
  ) async {
    await store.saveCredentials(
      _bridgeId,
      const HubCredentials(username: 'testuser'),
    );
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget this bridge'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget'));
    await tester.pumpAndSettle();

    expect(await store.credentials(_bridgeId), isNull);
    expect(find.text('Pair with bridge'), findsOneWidget);
  });

  group('a keychain that refuses', () {
    testWidgets('to be read is not called an unreachable bridge', (
      tester,
    ) async {
      settings.refusesReads = true;
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not reach'), findsNothing);
      expect(find.textContaining("device's keychain"), findsOneWidget);

      settings.refusesReads = false;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.textContaining("device's keychain"), findsNothing);
    });

    // Sending reads the certificate the bridge was paired under.
    testWidgets('during a press is not called a refusal by the bridge', (
      tester,
    ) async {
      await store.saveCredentials(
        _bridgeId,
        const HubCredentials(username: 'testuser'),
      );
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      client.sendError = PlatformException(code: 'keychain');
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(find.textContaining("device's keychain"), findsOneWidget);
      expect(find.textContaining('did not accept'), findsNothing);
    });

    testWidgets('to store a pairing says so, and pairing again works', (
      tester,
    ) async {
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      settings.refusesWrites = true;
      await tester.tap(find.text('Pair with bridge'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining("device's keychain").hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Not paired yet'), findsOneWidget);

      settings.refusesWrites = false;
      await tester.tap(find.text('Pair with bridge'));
      await tester.pumpAndSettle();
      expect(find.byType(HubChildLightCard), findsNWidgets(2));
      expect(find.textContaining("device's keychain"), findsNothing);
      expect((await store.credentials(_bridgeId))?.username, 'issued');
    });

    testWidgets('to forget the bridge says so, and it stays paired', (
      tester,
    ) async {
      await store.saveCredentials(
        _bridgeId,
        const HubCredentials(username: 'testuser'),
      );
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      Future<void> forget() async {
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Forget this bridge'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Forget'));
        await tester.pumpAndSettle();
      }

      settings.refusesWrites = true;
      await forget();
      expect(find.byType(HubChildLightCard), findsNWidgets(2));
      expect(
        find.textContaining("device's keychain").hitTestable(),
        findsOneWidget,
      );

      settings.refusesWrites = false;
      await forget();
      expect(find.text('Not paired yet'), findsOneWidget);
      expect(find.textContaining("device's keychain"), findsNothing);
    });
  });

  group('R-103: the bridge\'s dialect is stated in one place', () {
    // The `/api/config` parse and the credential-name mapping were written
    // out inside the widget — a jsonDecode in a State method and a switch on
    // credential names beside a setState. They are protocol statements and
    // the fix is Rust-side; until then they are one named, tested place.
    test('the bridge id is the 16-character bridgeid field, upper-cased', () {
      expect(
        HueBridgeVocabulary.bridgeIdFrom('{"bridgeid":"001788fffe0a1b2c"}'),
        '001788FFFE0A1B2C',
      );
    });

    test('anything that is not a config document is not an identity', () {
      // A device answering 200 with something else, a captive portal, or an
      // id of the wrong shape: none of these is a bridge saying who it is,
      // and treating one as an id would key a credential and a certificate
      // pin to it.
      expect(HueBridgeVocabulary.bridgeIdFrom('not json'), isNull);
      expect(HueBridgeVocabulary.bridgeIdFrom('[]'), isNull);
      expect(HueBridgeVocabulary.bridgeIdFrom('{"name":"Bridge"}'), isNull);
      expect(HueBridgeVocabulary.bridgeIdFrom('{"bridgeid":"short"}'), isNull);
      expect(HueBridgeVocabulary.bridgeIdFrom('{"bridgeid":42}'), isNull);
    });

    test('only the pairing fields a credential can name resolve', () {
      const credentials = HubCredentials(
        username: 'testuser',
        clientKey: 'CAFE',
      );
      expect(
        HueBridgeVocabulary.credentialValue('username', credentials),
        'testuser',
      );
      expect(
        HueBridgeVocabulary.credentialValue('clientkey', credentials),
        'CAFE',
      );
      // An unknown name fails the send visibly rather than being improvised
      // — the spec's own rule for a `source:` nothing can fill.
      expect(
        HueBridgeVocabulary.credentialValue('applicationkey', credentials),
        isNull,
      );
    });
  });
}
