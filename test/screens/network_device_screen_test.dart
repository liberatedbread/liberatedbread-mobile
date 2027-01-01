// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The network control screen, end to end against a fake codec and canned
// HTTP: load state, render one card per entity, and — the part that must
// never regress — send a mode change WITH the cook time read back from the
// device first, so changing the mode does not clear the timer.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show OSError, SocketException;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/roomba_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/core/temperature_display.dart';
import 'package:liberated_bread_mobile/providers/temperature_unit_provider.dart';
import 'package:liberated_bread_mobile/screens/network_device_screen.dart';
import 'package:liberated_bread_mobile/screens/roomba_transport_screen.dart';
import 'package:liberated_bread_mobile/services/device_credential_store.dart';
import 'package:liberated_bread_mobile/services/ecp2_control_service.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/kasa_control_service.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_control_service.dart';
import 'package:liberated_bread_mobile/widgets/network_light_card.dart';
import 'package:liberated_bread_mobile/widgets/rabbit_air_controls_panel.dart';
import 'package:liberated_bread_mobile/widgets/safety_advisory_gate.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_key_store.dart';
import 'package:liberated_bread_mobile/models/ha_config.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart';
import 'package:liberated_bread_mobile/services/ha_api_client.dart';
import 'package:liberated_bread_mobile/services/ha_roomba_client.dart';
import 'package:liberated_bread_mobile/services/roomba_control_service.dart';
import 'package:liberated_bread_mobile/services/roomba_credential_store.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:liberated_bread_mobile/services/soap_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/tls_trust.dart';

import '../fakes/fake_ecp2_socket.dart';
import '../fakes/fake_ha_api_client.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';
import '../fakes/wrapped_socket_failure.dart';
import '../helpers/announcements.dart';
import '../helpers/surface.dart';
import '../helpers/spec_dtos.dart';
import '../helpers/until.dart';

/// The ECP2 override for tests that assert the PLAIN path: a service that
/// never opens a session, so a refusal stays a refusal — without opening a
/// real socket to the test's fictional addresses.
Ecp2ControlService noEcp2() => Ecp2ControlService(
  connector: (host, port) async =>
      throw const Ecp2Exception('no ECP2 in this test'),
);

/// The ECP2 override for tests of the fallback itself: sessions run on the
/// scripted [socket], which leads with its challenge on connect like a real
/// Roku does.
Ecp2ControlService ecp2On(AutoEcp2Socket socket) => Ecp2ControlService(
  connector: (host, port) async {
    socket.begin();
    return socket;
  },
);

const _setupXml = '''
<root><device>
  <deviceType>urn:Belkin:device:crockpot:1</deviceType>
  <friendlyName>Kitchen Crock-Pot</friendlyName>
  <serviceList><service>
    <serviceType>urn:Belkin:service:basicevent:1</serviceType>
    <controlURL>/upnp/control/basicevent1</controlURL>
  </service></serviceList>
</device></root>
''';

String _stateResponse({required int mode, required int time}) =>
    '''
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
<s:Body>
<u:GetCrockpotStateResponse xmlns:u="urn:Belkin:service:basicevent:1">
<mode>$mode</mode>
<time>$time</time>
<cookedTime>15</cookedTime>
</u:GetCrockpotStateResponse>
</s:Body>
</s:Envelope>
''';

const _ackResponse = '''
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
<s:Body>
<u:SetCrockpotStateResponse xmlns:u="urn:Belkin:service:basicevent:1">
</u:SetCrockpotStateResponse>
</s:Body>
</s:Envelope>
''';

final _cookerDevice = NetworkDevice(
  host: '10.0.0.5',
  name: 'Kitchen Crock-Pot',
  port: 49153,
  ssdpTargets: const ['urn:Belkin:device:crockpot:1'],
  sources: const {NetworkDiscoverySource.ssdp},
  discoveredAt: DateTime.utc(2026),
);

/// The Crock-Pot's entities as the FFI would hand them over, with the
/// mode-change action carrying its documented read-back.
const _entities = [
  NetworkEntityDto(
    isInstanced: false,
    name: 'Slow Cooker',
    platform: 'switch',
    stateCommand: 'GetCrockpotState',
    valueField: 'mode',
    options: [],
    actions: [
      NetworkActionDto(
        credentials: [],
        instanceParams: [],
        role: 'turn_on',
        transport: 'soap',
        commandName: 'crockpot_turn_on',
        userParams: [],
        readBack: [
          NetworkReadBackDto(
            param: 'time',
            command: 'GetCrockpotState',
            field: 'time',
          ),
        ],
      ),
      NetworkActionDto(
        credentials: [],
        instanceParams: [],
        role: 'turn_off',
        transport: 'soap',
        commandName: 'crockpot_turn_off',
        userParams: [],
        readBack: [],
      ),
    ],
  ),
  NetworkEntityDto(
    isInstanced: false,
    name: 'Cook Mode',
    platform: 'select',
    stateCommand: 'GetCrockpotState',
    valueField: 'mode',
    options: [
      NetworkOptionDto(raw: '0', label: 'off'),
      NetworkOptionDto(raw: '50', label: 'warm'),
      NetworkOptionDto(raw: '51', label: 'low'),
      NetworkOptionDto(raw: '52', label: 'high'),
    ],
    actions: [
      NetworkActionDto(
        credentials: [],
        instanceParams: [],
        role: 'select_option',
        transport: 'soap',
        commandName: 'set_cook_mode',
        userParams: ['mode'],
        readBack: [
          NetworkReadBackDto(
            param: 'time',
            command: 'GetCrockpotState',
            field: 'time',
          ),
        ],
      ),
    ],
  ),
  NetworkEntityDto(
    isInstanced: false,
    name: 'Cooked Time',
    platform: 'sensor',
    unit: 'min',
    stateCommand: 'GetCrockpotState',
    valueField: 'cookedTime',
    options: [],
    actions: [],
  ),
];

NetworkReadingDto? _readCooker(String entity, Map<String, String> returned) {
  switch (entity) {
    case 'Slow Cooker':
      final mode = returned['mode'];
      if (mode == null) return null;
      final on = mode != '0';
      return NetworkReadingDto(
        kind: NetworkReadingKind.onOff,
        isOn: on,
        raw: on ? '1' : '0',
      );
    case 'Cook Mode':
      const labels = {'0': 'off', '50': 'warm', '51': 'low', '52': 'high'};
      final mode = returned['mode'];
      if (mode == null) return null;
      final label = labels[mode];
      return label == null
          ? NetworkReadingDto(kind: NetworkReadingKind.unknownOption, raw: mode)
          : NetworkReadingDto(
              kind: NetworkReadingKind.option,
              label: label,
              raw: mode,
            );
    case 'Cooked Time':
      final cooked = returned['cookedTime'];
      if (cooked == null) return null;
      return NetworkReadingDto(
        kind: NetworkReadingKind.number,
        number: double.parse(cooked),
        raw: cooked,
      );
  }
  return null;
}

/// Answer the "are you sure" a garage door asks before it moves, with the
/// dialog's own [label] button.
Future<void> _confirm(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(FilledButton, label));
  await tester.pumpAndSettle();
}

/// Opens [NetworkDeviceScreen] for [device] on the host a test has already
/// pumped, and lets it settle.
///
/// Every group here pumps a bare `MaterialApp(home: SizedBox())` under its
/// own `ProviderScope` and then navigates, rather than making the screen the
/// home: the screen is always reached by a push in the app, and pushing from
/// inside the scope is what lets it see that group's overrides. Which
/// overrides those are differs per group, so only the push is shared.
Future<void> _pushScreen(
  WidgetTester tester, {
  required NetworkDevice device,
  required NetworkControls controls,
}) async {
  final context = tester.element(find.byType(SizedBox));
  unawaited(
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => NetworkDeviceScreen(device: device, controls: controls),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A SOAP client for a device that has no UPnP description to fetch: any
/// request through it fails the test, saying [why] and which URL was asked
/// for. Each group passes its own [why], since the reason a fetch would be
/// wrong is the point of the stub.
Override _noSoap([String why = 'no description exists for this device']) =>
    soapControlClientProvider.overrideWithValue(
      SoapControlClient(
        httpClient: MockClient((r) async => fail('$why: ${r.url}')),
      ),
    );

void main() {
  late FakeSpecCodec codec;
  late List<http.Request> posts;

  /// The virtual Crock-Pot: serves its description, answers the state call,
  /// and acknowledges writes. Mode/time move when a Set arrives, like the
  /// appliance's do.
  MockClient cooker({int mode = 0, int time = 0}) {
    var currentMode = mode;
    var currentTime = time;
    return MockClient((request) async {
      if (request.url.path == '/setup.xml') {
        return http.Response(_setupXml, 200);
      }
      posts.add(request);
      final action = request.headers['SOAPACTION'] ?? '';
      if (action.contains('GetCrockpotState')) {
        return http.Response(
          _stateResponse(mode: currentMode, time: currentTime),
          200,
        );
      }
      if (action.contains('set_cook_mode') ||
          action.contains('crockpot_turn')) {
        final body = request.body;
        final modeMatch = RegExp('<mode>(\\d+)</mode>').firstMatch(body);
        final timeMatch = RegExp('<time>(\\d+)</time>').firstMatch(body);
        if (modeMatch != null) currentMode = int.parse(modeMatch.group(1)!);
        if (timeMatch != null) currentTime = int.parse(timeMatch.group(1)!);
        return http.Response(_ackResponse, 200);
      }
      return http.Response('unexpected', 500);
    });
  }

  Widget screen(
    MockClient http, {
    DeviceSpecDto? spec,
    List<Override> overrides = const [],
  }) {
    codec = FakeSpecCodec(
      spec: spec,
      networkEntities: (_) => _entities,
      networkReading: _readCooker,
    );
    // Commands render with the command name in the SOAPACTION so the virtual
    // device — and the assertions — can tell requests apart, and with the
    // values spelled as SetCrockpotState arguments so the device can apply
    // them. What the REAL renderer produces is pinned by the Rust tests
    // against the spec's published bodies; this fake only has to be honest
    // about carrying the values it was handed.
    codec.networkRequest = (name, values) => SoapRequestDto(
      service: 'urn:Belkin:service:basicevent:1',
      action: name,
      soapAction: '"urn:Belkin:service:basicevent:1#$name"',
      path: null,
      body: switch (name) {
        'GetCrockpotState' => '<get/>',
        // The real renderer bakes the fixed commands' literals in; the
        // fake mirrors the published bodies so the virtual device can
        // apply them.
        'crockpot_turn_off' => '<set><mode>0</mode><time>0</time></set>',
        'crockpot_turn_on' =>
          '<set><mode>52</mode><time>${values['time'] ?? '0'}</time></set>',
        _ =>
          '<set>'
              '${values.containsKey('mode') ? '<mode>${values['mode']}</mode>' : ''}'
              '${values.containsKey('time') ? '<time>${values['time']}</time>' : ''}'
              '</set>',
      },
    );
    return ProviderScope(
      overrides: [
        specCodecProvider.overrideWithValue(codec),
        soapControlClientProvider.overrideWithValue(
          SoapControlClient(httpClient: http),
        ),
        ...overrides,
      ],
      child: const MaterialApp(home: SizedBox()),
    );
  }

  Future<void> pump(
    WidgetTester tester,
    MockClient http, {
    DeviceSpecDto? spec,
    List<Override> overrides = const [],
  }) async {
    posts = [];
    await tester.pumpWidget(screen(http, spec: spec, overrides: overrides));
    // Navigate inside the ProviderScope so the screen sees the overrides.
    await _pushScreen(
      tester,
      device: _cookerDevice,
      controls: const NetworkControls(specYaml: 'yaml', entities: _entities),
    );
  }

  testWidgets('a reading is polled over its own transport, not its '
      'sibling switch\'s', (tester) async {
    // A Bravia: the Power switch SENDS over IRCC SOAP and READS
    // get_power_status over JSON-RPC HTTP, and a Power Status sensor reads
    // the same command. The poll took the switch's transport, rendered the
    // HTTP command as SOAP, threw, and the screen opened on an error banner
    // with no state anywhere.
    const bravia = [
      NetworkEntityDto(
        isInstanced: false,
        name: 'Power',
        platform: 'switch',
        stateCommand: 'get_power_status',
        transport: 'soap',
        options: [],
        actions: [
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'turn_on',
            transport: 'soap',
            commandName: 'press_power_on',
            userParams: [],
            readBack: [],
          ),
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'turn_off',
            transport: 'soap',
            commandName: 'press_power_off',
            userParams: [],
            readBack: [],
          ),
        ],
      ),
      NetworkEntityDto(
        isInstanced: false,
        name: 'Power Status',
        platform: 'sensor',
        stateCommand: 'get_power_status',
        transport: 'http',
        options: [],
        actions: [],
      ),
    ];
    final soapPosts = <http.Request>[];
    final jsonRpc = <http.Request>[];
    codec = FakeSpecCodec(networkEntities: (_) => bravia);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          specCodecProvider.overrideWithValue(codec),
          soapControlClientProvider.overrideWithValue(
            SoapControlClient(
              httpClient: MockClient((request) async {
                if (request.url.path == '/setup.xml') {
                  return http.Response(_setupXml, 200);
                }
                soapPosts.add(request);
                return http.Response('unexpected', 500);
              }),
            ),
          ),
          httpControlClientProvider.overrideWithValue(
            HttpControlClient(
              httpClient: MockClient((request) async {
                jsonRpc.add(request);
                return http.Response('{"result":[{"status":"active"}]}', 200);
              }),
            ),
          ),
        ],
        child: const MaterialApp(home: SizedBox()),
      ),
    );
    await _pushScreen(
      tester,
      device: _cookerDevice,
      controls: const NetworkControls(specYaml: 'yaml', entities: bravia),
    );

    expect(find.textContaining('Could not reach'), findsNothing);
    expect(jsonRpc.map((r) => r.url.path), contains('/fake/get_power_status'));
    expect(soapPosts, isEmpty, reason: 'no state read went out as SOAP');
  });

  testWidgets('loads state and renders one card per entity', (tester) async {
    await pump(tester, cooker(mode: 51, time: 240));

    // The description's own name, not the SSDP one.
    expect(find.text('Kitchen Crock-Pot'), findsOneWidget);
    // The switch reads on (mode 51 != 0), the select highlights low, the
    // sensor shows its number with the unit.
    final toggle = tester.widget<Switch>(find.byType(Switch));
    expect(toggle.value, isTrue);
    final low = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'low'),
    );
    expect(low.selected, isTrue);
    expect(find.text('15 min'), findsOneWidget);
  });

  testWidgets('a spec with a safety advisory gates the controls behind it', (
    tester,
  ) async {
    // The BLE screen wraps its controls in SafetyAdvisoryGate; this one
    // showed a Wi-Fi heater's controls with no word of its advisory.
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final advised = testDeviceSpec(
      deviceName: 'Crock-Pot',
      manufacturer: 'Acme',
      manufacturerStatus: 'active',
      protocol: 'wifi',
      category: 'kitchen',
      safetyAdvisory: const SafetyAdvisoryDto(
        severity: 'warning',
        summary: 'Heats unattended; keep it clear of anything that burns.',
        acknowledgeRequired: true,
      ),
    );
    await pump(
      tester,
      cooker(mode: 51, time: 240),
      spec: advised,
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );

    expect(find.byType(SafetyAdvisoryGate), findsOneWidget);
    expect(find.text('Use with care'), findsOneWidget);
    expect(find.byType(Switch), findsNothing, reason: 'gated until agreed');

    await tester.tap(find.textContaining('I understand'));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsOneWidget);
    expect(
      prefs.getKeys(),
      contains(startsWith(SafetyAdvisoryGate.prefsPrefix)),
    );
  });

  testWidgets('changing the mode reads the cook time back first', (
    tester,
  ) async {
    await pump(tester, cooker(mode: 52, time: 240));

    await tester.tap(find.widgetWithText(ChoiceChip, 'warm'));
    await tester.pumpAndSettle();

    // The command carried BOTH the picked mode and the time the device
    // reported — the documented Crock-Pot rule. A send without the time
    // would have cleared the timer to the spec default of 0.
    final call = codec.renderNetworkCommandCalls.single;
    expect(call.commandName, 'set_cook_mode');
    expect(call.values, {'mode': '50', 'time': '240'});

    // And the device's reply, not the tap, is what the UI now shows.
    final warm = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'warm'),
    );
    expect(warm.selected, isTrue);
  });

  // A background poll asked before a send answers with the state the send
  // is about to change. The tick skipped only NEW ticks while a send was in
  // flight, so one already on the wire landed after the send's read-back
  // and redrew the old mode until the next tick, four seconds later.
  testWidgets('a poll overtaken by a send does not redraw the old state', (
    tester,
  ) async {
    var mode = 51;
    Completer<void>? held;
    final device = MockClient((request) async {
      if (request.url.path == '/setup.xml') {
        return http.Response(_setupXml, 200);
      }
      final action = request.headers['SOAPACTION'] ?? '';
      if (action.contains('GetCrockpotState')) {
        // What the device holds when the poll ASKS, whenever it answers.
        final asked = mode;
        final gate = held;
        held = null;
        if (gate != null) await gate.future;
        return http.Response(_stateResponse(mode: asked, time: 240), 200);
      }
      final picked = RegExp('<mode>(\\d+)</mode>').firstMatch(request.body);
      if (picked != null) mode = int.parse(picked.group(1)!);
      return http.Response(_ackResponse, 200);
    });
    await pump(tester, device);
    bool selected(String label) => tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
        .selected;
    expect(selected('low'), isTrue);

    // The next tick's poll goes out and is held on the wire, carrying low.
    final gate = held = Completer<void>();
    await tester.pump(const Duration(seconds: 4));
    expect(held, isNull, reason: 'the tick has asked');

    // A send now: its read-back reports warm.
    await tester.tap(find.widgetWithText(ChoiceChip, 'warm'));
    await tester.pumpAndSettle();
    expect(selected('warm'), isTrue);

    // The stale reply lands last.
    gate.complete();
    await tester.pumpAndSettle();
    expect(selected('warm'), isTrue, reason: 'low is what the device WAS');
    expect(selected('low'), isFalse);
  });

  testWidgets('an unknown mode reads as unrecognized, never as off', (
    tester,
  ) async {
    await pump(tester, cooker(mode: 99, time: 0));

    expect(find.textContaining('Unrecognized state (99)'), findsOneWidget);
    final off = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'off'),
    );
    expect(off.selected, isFalse);
  });

  testWidgets('turning off sends without a read-back', (tester) async {
    await pump(tester, cooker(mode: 51, time: 240));

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    final call = codec.renderNetworkCommandCalls.single;
    expect(call.commandName, 'crockpot_turn_off');
    // Off is the one write with nothing to read first — the spec defaults
    // both arguments, so the screen sends no values at all.
    expect(call.values, isEmpty);
    final toggle = tester.widget<Switch>(find.byType(Switch));
    expect(toggle.value, isFalse);
  });

  testWidgets('an unreachable device degrades to an error, not a crash', (
    tester,
  ) async {
    await pump(tester, MockClient((request) async => http.Response('no', 500)));

    expect(find.byType(Switch), findsNothing);
    expect(find.textContaining('Could not reach'), findsOneWidget);
    expect(
      find.textContaining('offline or have a new network address'),
      findsOne,
    );
    expect(find.textContaining('moved ports'), findsNothing);
  });

  // ── The other transport: a remote of stateless plain-HTTP buttons ────────
  //
  // Roku-shaped: every entity is a `button` whose press renders to
  // POST /keypress/<Key>. No setup.xml, no state polling — the screen must
  // work without ever fetching a description, and a 403 is a settings
  // problem, not a network one.
  group('plain-HTTP remote', () {
    final rokuDevice = NetworkDevice(
      host: '10.0.0.9',
      name: '',
      port: 8060,
      ssdpTargets: const ['roku:ecp'],
      sources: const {NetworkDiscoverySource.ssdp},
      discoveredAt: DateTime.utc(2026),
    );

    const remoteEntities = [
      NetworkEntityDto(
        isInstanced: false,
        name: 'Power On',
        platform: 'button',
        icon: 'mdi:power',
        stateCommand: '',
        options: [],
        actions: [
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'press',
            commandName: 'press_power_on',
            transport: 'http',
            userParams: [],
            readBack: [],
          ),
        ],
      ),
      NetworkEntityDto(
        isInstanced: false,
        name: 'Home',
        platform: 'button',
        icon: 'mdi:home',
        stateCommand: '',
        options: [],
        actions: [
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'press',
            commandName: 'press_home',
            transport: 'http',
            userParams: [],
            readBack: [],
          ),
        ],
      ),
    ];

    /// Requests the virtual Roku received, and its canned answer.
    Future<void> pumpRemote(
      WidgetTester tester, {
      required List<http.Request> received,
      int statusCode = 200,
      Object? failure,
      List<NetworkEntityDto> entities = remoteEntities,
      Ecp2ControlService? ecp2,
    }) async {
      codec = FakeSpecCodec(
        networkEntities: (_) => entities,
        networkHttpRequest: (name, _) => HttpRequestDto(
          method: 'POST',
          path: switch (name) {
            'press_power_on' => '/keypress/PowerOn',
            'press_home' => '/keypress/Home',
            _ => '/keypress/$name',
          },
          body: '',
        ),
      );
      final roku = MockClient((request) async {
        received.add(request);
        if (failure != null) throw failure;
        return http.Response('', statusCode);
      });
      // The SOAP client MUST go unused: a Roku serves no setup.xml, and a
      // screen that asks for one turns the remote into an error screen.
      final soap = MockClient((request) async {
        fail(
          'the description was fetched for a device that needs none: '
          '${request.url}',
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            soapControlClientProvider.overrideWithValue(
              SoapControlClient(httpClient: soap),
            ),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(httpClient: roku),
            ),
            ecp2ControlServiceProvider.overrideWithValue(ecp2 ?? noEcp2()),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: rokuDevice,
        controls: NetworkControls(
          specYaml: 'yaml',
          entities: entities,
          capabilities: const NetworkCapabilitiesDto(
            mqttClientIdGenerated: false,
            signedSession: 'ecp2',
            defaultPort: 8060,
            tlsSelfSigned: false,
            advertisedPortUnreliable: false,
          ),
        ),
      );
    }

    testWidgets('renders the remote without fetching any description', (
      tester,
    ) async {
      final received = <http.Request>[];
      await pumpRemote(tester, received: received);

      // One Remote card carrying every button, ready with no I/O at all.
      expect(find.text('Remote'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Power On'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Home'), findsOneWidget);
      expect(received, isEmpty);
      expect(find.textContaining('Could not reach'), findsNothing);
    });

    NetworkEntityDto key(String name, String command, {String? icon}) =>
        NetworkEntityDto(
          isInstanced: false,
          name: name,
          platform: 'button',
          icon: icon,
          stateCommand: '',
          options: const [],
          actions: [
            NetworkActionDto(
              credentials: const [],
              instanceParams: const [],
              role: 'press',
              commandName: command,
              transport: 'http',
              userParams: const [],
              readBack: const [],
            ),
          ],
        );

    NetworkEntityDto statelessSwitch(Map<String, String> commands) =>
        NetworkEntityDto(
          isInstanced: false,
          name: 'Power',
          key: 'power',
          platform: 'switch',
          stateCommand: '',
          options: const [],
          actions: [
            for (final entry in commands.entries)
              NetworkActionDto(
                credentials: const [],
                instanceParams: const [],
                role: entry.key,
                commandName: entry.value,
                transport: 'http',
                userParams: const [],
                readBack: const [],
              ),
          ],
        );

    testWidgets('a TV\'s own keys get the slots a hand looks for', (
      tester,
    ) async {
      // Sony, Samsung, Hisense and Panasonic: an unkeyed "Power Key",
      // discrete Play/Pause/Stop, a number pad and the colour keys. All of
      // them used to fall into the leftover wrap at the foot of the card.
      await pumpRemote(
        tester,
        received: [],
        entities: [
          key('Power Key', 'press_power', icon: 'mdi:power'),
          key('Up', 'press_up', icon: 'mdi:chevron-up'),
          key('Play', 'press_play', icon: 'mdi:play'),
          key('Pause', 'press_pause', icon: 'mdi:pause'),
          key('Stop', 'press_stop', icon: 'mdi:stop'),
          for (var d = 0; d < 10; d++) key('$d', 'press_num$d'),
          key('Red', 'press_red'),
          key('Blue', 'press_blue'),
          key('Guide', 'press_guide'),
        ],
      );

      // Power sits above the pad, the digits in a 3x4 pad with 0 centred
      // under 8, and only the key nothing lays out (Guide) is left over.
      final power = tester.getCenter(find.text('Power Key')).dy;
      final up = tester.getCenter(find.byTooltip('Up')).dy;
      expect(power, lessThan(up));
      final eight = tester.getCenter(find.widgetWithText(FilledButton, '8'));
      final zero = tester.getCenter(find.widgetWithText(FilledButton, '0'));
      expect(zero.dx, closeTo(eight.dx, 1));
      expect(zero.dy, greaterThan(eight.dy));
      final one = tester.getCenter(find.widgetWithText(FilledButton, '1'));
      final three = tester.getCenter(find.widgetWithText(FilledButton, '3'));
      expect(one.dy, closeTo(three.dy, 1));
      expect(one.dx, lessThan(three.dx));
      // Play/Pause/Stop share the transport row.
      final play = tester.getCenter(find.byTooltip('Play')).dy;
      expect(tester.getCenter(find.byTooltip('Stop')).dy, closeTo(play, 1));
      // The colour keys are drawn in their colour, and still named.
      final red = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Red'),
      );
      expect(
        red.style?.backgroundColor?.resolve(const {}),
        Colors.red.shade600,
      );
      // Guide is the only key below the colour row.
      final guide = tester.getCenter(
        find.widgetWithText(FilledButton, 'Guide'),
      );
      final blue = tester.getCenter(find.widgetWithText(FilledButton, 'Blue'));
      expect(guide.dy, greaterThan(blue.dy));
    });

    testWidgets('a stateless power switch the remote already covers is not '
        'drawn twice', (tester) async {
      // Roku: a Power switch with no state, whose on and off are exactly the
      // Power On and Power Off keys. It drew a card above the remote with a
      // toggle stuck at Off.
      await pumpRemote(
        tester,
        received: [],
        entities: [
          statelessSwitch({
            'turn_on': 'press_power_on',
            'turn_off': 'press_power_off',
          }),
          key('Power On', 'press_power_on', icon: 'mdi:power'),
          key('Power Off', 'press_power_off', icon: 'mdi:power-off'),
        ],
      );

      expect(find.byType(Switch), findsNothing);
      expect(find.text("Doesn't report its state"), findsNothing);
      expect(find.text('Power On'), findsOneWidget);
      expect(find.text('Power Off'), findsOneWidget);
    });

    testWidgets('a stateless switch the remote does not cover sends On and Off '
        'rather than showing a toggle it cannot read', (tester) async {
      final received = <http.Request>[];
      await pumpRemote(
        tester,
        received: received,
        entities: [
          statelessSwitch({
            'turn_on': 'press_power_on',
            'turn_off': 'press_power_off',
          }),
          key('Home', 'press_home', icon: 'mdi:home'),
        ],
      );

      expect(find.byType(Switch), findsNothing);
      expect(find.text("Doesn't report its state"), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'On'));
      await tester.pumpAndSettle();
      expect(
        codec.renderNetworkHttpCommandCalls.single.commandName,
        'press_power_on',
      );
    });

    testWidgets('pressing a button POSTs the rendered keypress', (
      tester,
    ) async {
      final received = <http.Request>[];
      await pumpRemote(tester, received: received);

      await tester.tap(find.widgetWithText(FilledButton, 'Power On'));
      await tester.pumpAndSettle();

      final call = codec.renderNetworkHttpCommandCalls.single;
      expect(call.commandName, 'press_power_on');
      expect(call.values, isEmpty);

      final request = received.single;
      expect(request.method, 'POST');
      expect(request.url.toString(), 'http://10.0.0.9:8060/keypress/PowerOn');
      expect(request.body, isEmpty);
      // Nothing about a keypress warrants a state poll afterwards.
      expect(received, hasLength(1));
    });

    testWidgets('a 403 explains the device-side setting', (tester) async {
      final received = <http.Request>[];
      await pumpRemote(tester, received: received, statusCode: 403);

      await tester.tap(find.widgetWithText(FilledButton, 'Home'));
      await tester.pumpAndSettle();

      // The wording is the ControlRefusedException's: a settings problem on
      // the device, not a network failure and not the generic fallback.
      expect(find.textContaining('control by mobile apps'), findsOneWidget);
      expect(find.textContaining('did not accept'), findsNothing);

      // And the standing note, which says what still worked — a user whose
      // TV ignores every button is otherwise left wondering whether the app
      // found the right device at all.
      expect(find.text('The device is refusing commands'), findsOneWidget);
      expect(find.textContaining('answered discovery'), findsOneWidget);
    });

    NetworkEntityDto button(String name, [String? icon, String? key]) =>
        NetworkEntityDto(
          name: name,
          key: key,
          platform: 'button',
          icon: icon,
          isInstanced: false,
          stateCommand: '',
          options: [],
          actions: [
            NetworkActionDto(
              role: 'press',
              commandName: 'press_${name.toLowerCase().replaceAll(' ', '_')}',
              transport: 'http',
              userParams: [],
              readBack: [],
              credentials: [],
              instanceParams: [],
            ),
          ],
        );

    testWidgets('lays the full key set out like a remote', (tester) async {
      // The whole Roku entity list from the spec, placed by name: D-pad with
      // OK in the middle, rockers for volume and channel, inputs in a wrap.
      final fullRemote = [
        button('Power On', 'mdi:power'),
        button('Power Off', 'mdi:power-off'),
        button('Back', 'mdi:arrow-u-left-top'),
        button('Home', 'mdi:home'),
        button('Up', 'mdi:chevron-up'),
        button('Left', 'mdi:chevron-left'),
        button('OK'),
        button('Right', 'mdi:chevron-right'),
        button('Down', 'mdi:chevron-down'),
        button('Replay', 'mdi:replay'),
        button('Options', 'mdi:asterisk'),
        button('Rewind', 'mdi:rewind'),
        button('Play/Pause', 'mdi:play-pause'),
        button('Fast Forward', 'mdi:fast-forward'),
        button('Volume Down', 'mdi:volume-minus'),
        button('Mute', 'mdi:volume-mute'),
        button('Volume Up', 'mdi:volume-plus'),
        button('Channel Up', 'mdi:chevron-double-up'),
        button('Channel Down', 'mdi:chevron-double-down'),
        button('Search', 'mdi:magnify'),
        button('Find Remote', 'mdi:remote'),
        button('HDMI 1', 'mdi:hdmi-port'),
        button('HDMI 2', 'mdi:hdmi-port'),
        button('AV', 'mdi:video-input-component'),
        button('Antenna', 'mdi:antenna'),
      ];
      await pumpRemote(tester, received: [], entities: fullRemote);

      // The D-pad's keys are icon buttons; OK is the labelled centre.
      Finder iconKey(String tooltip) => find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == tooltip,
      );
      for (final key in ['Up', 'Down', 'Left', 'Right']) {
        expect(
          iconKey(key),
          findsOneWidget,
          reason: '$key should be an icon key on the D-pad',
        );
      }
      expect(find.widgetWithText(FilledButton, 'OK'), findsOneWidget);

      // The rockers: volume and channel as icon keys, not labelled chips.
      for (final key in ['Volume Up', 'Volume Down', 'Mute']) {
        expect(iconKey(key), findsOneWidget);
      }

      // Inputs get their own section; nothing landed in the leftover wrap.
      expect(find.text('Inputs'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'HDMI 1'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Antenna'), findsOneWidget);

      // Up sits directly above OK, Down directly below — the pad's shape.
      final upPos = tester.getCenter(iconKey('Up'));
      final okPos = tester.getCenter(find.widgetWithText(FilledButton, 'OK'));
      final downPos = tester.getCenter(iconKey('Down'));
      expect(upPos.dx, closeTo(okPos.dx, 1));
      expect(downPos.dx, closeTo(okPos.dx, 1));
      expect(upPos.dy, lessThan(okPos.dy));
      expect(okPos.dy, lessThan(downPos.dy));
    });

    // The failure was the first line of the list, so a press further down the
    // remote looked like a press that did nothing.
    testWidgets('a failed press says so wherever the remote is scrolled to, '
        'and moves nothing', (tester) async {
      useSurface(tester, const Size(360, 640));
      final received = <http.Request>[];
      await pumpRemote(
        tester,
        received: received,
        failure: WrappedSocketFailure(
          const SocketException(
            'Connection failed',
            osError: OSError('No route to host', 113),
          ),
        ),
        entities: [
          for (var i = 1; i <= 24; i++) button('Input $i', 'mdi:hdmi-port'),
        ],
      );
      final last = find.widgetWithText(FilledButton, 'Input 24');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(last);

      await tester.tap(last);
      await tester.pumpAndSettle();

      expect(received, hasLength(1));
      expect(find.text(deviceUnreachableMessage).hitTestable(), findsOneWidget);
      // A button that slid down as the message appeared would put its
      // neighbour under the finger about to press it again.
      expect(tester.getTopLeft(last), before);
    });

    testWidgets('a keyed remote fits a phone', (tester) async {
      // The rows the layout fills from the spec hold whatever the spec keyed,
      // and a keyed button is an icon AND a label AND padding — so the width
      // is the spec's to decide. Six TV specs key back+home+exit, and viera
      // keys menu+options+info too; as bare Rows those overflowed a 360dp
      // phone by 131px inside the Card's padding chain and clipped the last
      // key into something untappable. Every other test here runs at 800x600,
      // which is why this one names its width.
      useSurface(tester, const Size(360, 800));

      await pumpRemote(
        tester,
        received: [],
        entities: [
          button('Back', 'mdi:arrow-u-left-top', 'back'),
          button('Home', 'mdi:home', 'home'),
          button('Exit', 'mdi:exit-to-app', 'exit'),
          button('Menu', 'mdi:menu', 'menu'),
          button('Options', 'mdi:asterisk', 'options'),
          button('Info', 'mdi:information', 'info'),
        ],
      );

      expect(
        tester.takeException(),
        isNull,
        reason: 'a keyed remote must not overflow a phone',
      );
      // And every key is still reachable, not clipped off the edge.
      for (final label in ['Back', 'Home', 'Exit', 'Menu', 'Options', 'Info']) {
        expect(find.widgetWithText(FilledButton, label), findsOneWidget);
      }
    });

    testWidgets('renders the channel picker below the button pad', (
      tester,
    ) async {
      // A spec-optioned picker (no device fetch needed) next to one remote
      // button: the pad must sit above the picker, so the remote keeps its
      // place whether or not the channel list has loaded yet.
      const picker = NetworkEntityDto(
        isInstanced: false,
        name: 'Channel',
        platform: 'select',
        stateCommand: '',
        options: [
          NetworkOptionDto(raw: '12', label: 'Netflix'),
          NetworkOptionDto(raw: '837', label: 'YouTube'),
        ],
        actions: [
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'select_option',
            commandName: 'launch_app',
            transport: 'http',
            userParams: ['app_id'],
            readBack: [],
          ),
        ],
      );
      await pumpRemote(
        tester,
        received: [],
        entities: [button('Home', 'mdi:home'), picker],
      );

      expect(find.widgetWithText(FilledButton, 'Home'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Netflix'), findsOneWidget);

      final padPos = tester.getCenter(
        find.widgetWithText(FilledButton, 'Home'),
      );
      final pickerPos = tester.getCenter(
        find.widgetWithText(ChoiceChip, 'Netflix'),
      );
      expect(
        pickerPos.dy,
        greaterThan(padPos.dy),
        reason:
            'the channel picker is the foot of the remote, '
            'below the button pad',
      );
    });
  });

  // ── Which port control talks to ─────────────────────────────────────────
  //
  // A real Roku is heard on BOTH transports, and the mDNS half advertises
  // services that have nothing to do with control: Living Room TV (TCL
  // 50S525, Roku OS 15.2.4) publishes `_airplay._tcp` on 7000,
  // `_display._tcp` on 7250 and `_hap._tcp` on 44003 while ECP listens on
  // the SSDP LOCATION port, 8060. `NetworkDevice.mergedWith` deliberately
  // prefers the mDNS SRV port for `port`, so a merged row's `port` is
  // whichever of those resolved first — and every one of them is wrong for
  // control.
  //
  // This is not a failure that announces itself. The AirPlay port answers a
  // keypress with 403, which is byte-identical to the device-side "Control
  // by mobile apps" gate, so the screen showed the settings note and the
  // buttons did nothing — on a TV whose ECP was answering fine the whole
  // time. Every path here must address `controlPort`, never `port`.
  group('control port', () {
    /// A Roku as discovery really hands it over: an mDNS service port in
    /// `port`, the ECP endpoint in `ssdpPort`.
    final dualPortRoku = NetworkDevice(
      host: '10.0.0.9',
      name: '',
      port: 7250,
      ssdpPort: 8060,
      ssdpTargets: const ['roku:ecp'],
      serviceTypes: const ['_display._tcp.local', '_airplay._tcp.local'],
      sources: const {NetworkDiscoverySource.ssdp, NetworkDiscoverySource.mdns},
      discoveredAt: DateTime.utc(2026),
    );

    const homeButton = NetworkEntityDto(
      name: 'Home',
      platform: 'button',
      icon: 'mdi:home',
      isInstanced: false,
      stateCommand: '',
      options: [],
      actions: [
        NetworkActionDto(
          role: 'press',
          commandName: 'press_home',
          transport: 'http',
          userParams: [],
          readBack: [],
          credentials: [],
          instanceParams: [],
        ),
      ],
    );

    Future<void> pumpDualPort(
      WidgetTester tester, {
      required http.Client plain,
      required Ecp2ControlService ecp2,
    }) async {
      codec = FakeSpecCodec(
        networkEntities: (_) => const [homeButton],
        networkHttpRequest: (name, _) => const HttpRequestDto(
          method: 'POST',
          path: '/keypress/Home',
          body: '',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap(),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(httpClient: plain),
            ),
            ecp2ControlServiceProvider.overrideWithValue(ecp2),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: dualPortRoku,
        controls: const NetworkControls(
          specYaml: 'yaml',
          entities: [homeButton],
          // The spec's ecp2 block + declared port 8060, as the
          // capabilities resolver hands them over for a real Roku.
          capabilities: NetworkCapabilitiesDto(
            mqttClientIdGenerated: false,
            signedSession: 'ecp2',
            defaultPort: 8060,
            tlsSelfSigned: false,
            advertisedPortUnreliable: false,
          ),
        ),
      );
    }

    testWidgets('a keypress goes to the SSDP port, not the mDNS one', (
      tester,
    ) async {
      final received = <http.Request>[];
      await pumpDualPort(
        tester,
        plain: MockClient((request) async {
          received.add(request);
          return http.Response('', 200);
        }),
        ecp2: noEcp2(),
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Home'));
      await tester.pumpAndSettle();

      // 8060, the LOCATION port — not 7250, the `_display._tcp` SRV port
      // that happens to be sitting in `port`.
      expect(
        received.single.url.toString(),
        'http://10.0.0.9:8060/keypress/Home',
      );
    });

    testWidgets('the ECP2 session opens on the SSDP port', (tester) async {
      // The second half of the same bug: a session dialled at the wrong port
      // finds no WebSocket answering, so ECP2 was written off as unavailable
      // on a TV whose ECP was fine the whole time.
      final socket = AutoEcp2Socket();
      final dialled = <String>[];
      await pumpDualPort(
        tester,
        plain: MockClient(
          (request) async =>
              fail('a Roku keypress goes over the session, not plain ECP'),
        ),
        ecp2: Ecp2ControlService(
          connector: (host, port) async {
            dialled.add('$host:$port');
            socket.begin();
            return socket;
          },
        ),
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Home'));
      await tester.pumpAndSettle();

      expect(dialled, ['10.0.0.9:8060']);
      // And the press actually landed, over the session.
      expect(
        socket.sent.where((frame) => frame['request'] == 'key-press'),
        hasLength(1),
      );
    });

    testWidgets('the UPnP description is fetched from the SSDP port', (
      tester,
    ) async {
      // The SOAP half of the same contract: a Wemo-class device heard over
      // mDNS too must still resolve its description against the LOCATION
      // port, or state reads and every SOAP write go to a stranger.
      posts = [];
      final fetched = <String>[];
      final client = MockClient((request) async {
        if (request.url.path == '/setup.xml') {
          fetched.add(request.url.toString());
          return http.Response(_setupXml, 200);
        }
        posts.add(request);
        return http.Response(_stateResponse(mode: 0, time: 0), 200);
      });
      await tester.pumpWidget(screen(client));
      await _pushScreen(
        tester,
        device: NetworkDevice(
          host: '10.0.0.5',
          name: 'Kitchen Crock-Pot',
          port: 80, // an `_http._tcp` sighting
          ssdpPort: 49153, // where the UPnP surface actually is
          ssdpTargets: const ['urn:Belkin:device:crockpot:1'],
          sources: const {
            NetworkDiscoverySource.ssdp,
            NetworkDiscoverySource.mdns,
          },
          discoveredAt: DateTime.utc(2026),
        ),
        controls: const NetworkControls(specYaml: 'yaml', entities: _entities),
      );

      expect(fetched, ['http://10.0.0.5:49153/setup.xml']);
    });
  });

  // ── The channel launcher: options that live on the device ───────────────
  group('device-sourced channel list', () {
    final rokuDevice = NetworkDevice(
      host: '10.0.0.9',
      name: '',
      port: 8060,
      ssdpTargets: const ['roku:ecp'],
      sources: const {NetworkDiscoverySource.ssdp},
      discoveredAt: DateTime.utc(2026),
    );

    const channelEntity = NetworkEntityDto(
      isInstanced: false,
      name: 'Channel',
      platform: 'select',
      stateCommand: '',
      options: [],
      optionsSource: QuerySourceDto(
        method: 'GET',
        path: '/query/apps',
        item: 'app',
        valueAttribute: 'id',
      ),
      stateSource: QuerySourceDto(
        method: 'GET',
        path: '/query/active-app',
        item: 'app',
        valueAttribute: 'id',
      ),
      actions: [
        NetworkActionDto(
          credentials: [],
          instanceParams: [],
          role: 'select_option',
          commandName: 'launch_app',
          transport: 'http',
          userParams: ['app_id'],
          readBack: [],
        ),
      ],
    );

    const apps = '''
<apps>
  <app id="12">Netflix</app>
  <app id="837">YouTube</app>
</apps>
''';

    /// A virtual Roku: serves both query lists, records launches, and moves
    /// its foreground channel when one arrives — like the device does.
    /// [appsStatus]/[appsBody] let a test make the device refuse the list.
    Future<List<http.Request>> pumpChannels(
      WidgetTester tester, {
      String activeApp = '<active-app><app id="837">YouTube</app></active-app>',
      int appsStatus = 200,
      String appsBody = apps,
      Ecp2ControlService? ecp2,
    }) async {
      final received = <http.Request>[];
      var current = activeApp;
      codec = FakeSpecCodec(
        networkEntities: (_) => [channelEntity],
        networkHttpRequest: (name, values) => HttpRequestDto(
          method: 'POST',
          path: '/launch/${values['app_id']}',
          body: '',
        ),
      );
      final roku = MockClient((request) async {
        received.add(request);
        if (request.url.path == '/query/apps') {
          return http.Response(appsBody, appsStatus);
        }
        if (request.url.path == '/query/active-app') {
          return http.Response(current, 200);
        }
        final launched = request.url.path.split('/').last;
        current = '<active-app><app id="$launched">Now</app></active-app>';
        return http.Response('', 200);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap(),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(httpClient: roku),
            ),
            ecp2ControlServiceProvider.overrideWithValue(ecp2 ?? noEcp2()),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: rokuDevice,
        controls: const NetworkControls(
          specYaml: 'yaml',
          entities: [channelEntity],
          capabilities: NetworkCapabilitiesDto(
            mqttClientIdGenerated: false,
            signedSession: 'ecp2',
            defaultPort: 8060,
            tlsSelfSigned: false,
            advertisedPortUnreliable: false,
          ),
        ),
      );
      return received;
    }

    testWidgets('lists the channels the device says it has', (tester) async {
      final received = await pumpChannels(tester);

      expect(find.widgetWithText(ChoiceChip, 'Netflix'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'YouTube'), findsOneWidget);
      // The foreground channel is the selected one — read from the device,
      // not guessed.
      final youtube = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'YouTube'),
      );
      expect(youtube.selected, isTrue);
      final netflix = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Netflix'),
      );
      expect(netflix.selected, isFalse);
      expect(
        received.map((r) => r.url.path),
        containsAll(<String>['/query/apps', '/query/active-app']),
      );
    });

    testWidgets('tapping a channel launches it and re-reads what is current', (
      tester,
    ) async {
      final received = await pumpChannels(tester);
      received.clear();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Netflix'));
      await tester.pumpAndSettle();

      // The launch carried the id the list gave it...
      final call = codec.renderNetworkHttpCommandCalls.single;
      expect(call.commandName, 'launch_app');
      expect(call.values, {'app_id': '12'});
      expect(received.first.url.path, '/launch/12');
      // ...and the selection now follows the device, which is why the state
      // source is re-read rather than assumed from the tap.
      final netflix = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Netflix'),
      );
      expect(netflix.selected, isTrue);
    });

    testWidgets('a refused list says so, instead of reading as no channels', (
      tester,
    ) async {
      // Limited mode answers /query/apps with 400 and this body — the fleet's
      // other spelling of 403. The list exists; the device will not share it.
      await pumpChannels(
        tester,
        appsStatus: 400,
        appsBody: 'ECP command not allowed in Limited mode.',
      );

      expect(find.widgetWithText(ChoiceChip, 'Netflix'), findsNothing);
      expect(
        find.textContaining('refusing to share this list'),
        findsOneWidget,
      );
      expect(find.text('The device is refusing commands'), findsOneWidget);
      expect(find.text('The device listed nothing here.'), findsNothing);
    });

    testWidgets('an unanswered list says the device did not answer', (
      tester,
    ) async {
      // Distinct from refused and from empty: the query failed outright
      // (asleep TV, stale address), and "listed nothing" would be a lie.
      await pumpChannels(tester, appsStatus: 500, appsBody: 'gone');

      expect(find.widgetWithText(ChoiceChip, 'Netflix'), findsNothing);
      expect(find.textContaining('did not answer'), findsOneWidget);
      expect(find.text('The device listed nothing here.'), findsNothing);
      expect(find.text('The device is refusing commands'), findsNothing);
    });

    testWidgets('the home screen reads as no channel selected', (tester) async {
      // Roku's home screen answers with an <app> carrying no id at all.
      await pumpChannels(
        tester,
        activeApp: '<active-app><app>Roku</app></active-app>',
      );

      for (final label in ['Netflix', 'YouTube']) {
        final chip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, label),
        );
        expect(
          chip.selected,
          isFalse,
          reason: '$label must not read as current on the home screen',
        );
      }
    });
  });

  // ── The on-screen keyboard: shown only when a field is focused ───────────
  group('keyboard usability gate', () {
    final rokuDevice = NetworkDevice(
      host: '10.0.0.9',
      name: '',
      port: 8060,
      ssdpTargets: const ['roku:ecp'],
      sources: const {NetworkDiscoverySource.ssdp},
      discoveredAt: DateTime.utc(2026),
    );

    const keyboardEntity = NetworkEntityDto(
      isInstanced: false,
      name: 'Keyboard',
      platform: 'text',
      stateCommand: '',
      options: [],
      actions: [
        NetworkActionDto(
          credentials: [],
          instanceParams: [],
          role: 'submit',
          commandName: 'type_char',
          transport: 'http',
          userParams: ['char'],
          readBack: [],
        ),
        NetworkActionDto(
          credentials: [],
          instanceParams: [],
          role: 'press',
          commandName: 'press_backspace',
          transport: 'http',
          userParams: [],
          readBack: [],
        ),
      ],
    );

    /// Mount the keyboard-only Roku screen against a virtual Limited-mode TV
    /// whose ECP2 session reports [textEditId] as the focused field ('none'
    /// for nothing focused). [ecp2] null runs with no ECP2 at all, so the
    /// signal can never be read.
    Future<void> pumpKeyboard(
      WidgetTester tester, {
      String textEditId = 'none',
      bool withEcp2 = true,
    }) async {
      codec = FakeSpecCodec(networkEntities: (_) => [keyboardEntity]);
      final ecp2 = withEcp2
          ? ecp2On(
              AutoEcp2Socket(
                queryPayloads: {
                  'query-textedit-state':
                      '{"textedit-state":{"textedit-id":"$textEditId"}}',
                },
              ),
            )
          : noEcp2();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap('a keyboard remote fetches no description'),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(
                httpClient: MockClient(
                  (request) async => fail('nothing types during a render'),
                ),
              ),
            ),
            ecp2ControlServiceProvider.overrideWithValue(ecp2),
          ],
          child: MaterialApp(
            home: NetworkDeviceScreen(
              device: rokuDevice,
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: [keyboardEntity],
                capabilities: NetworkCapabilitiesDto(
                  mqttClientIdGenerated: false,
                  signedSession: 'ecp2',
                  defaultPort: 8060,
                  tlsSelfSigned: false,
                  advertisedPortUnreliable: false,
                ),
              ),
            ),
          ),
        ),
      );
      // Let the load drop the spinner and the ECP2 textedit poll resolve — a
      // handful of microtask turns, not a settle (the poll timer never idles).
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
    }

    testWidgets('hides the keyboard when no field is focused', (tester) async {
      await pumpKeyboard(tester, textEditId: 'none');

      expect(
        find.byType(TextField),
        findsNothing,
        reason: 'a keystroke with nothing focused has nowhere to land',
      );
      // The remote itself loaded — it is the keyboard specifically that waits.
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.pumpWidget(const SizedBox()); // dispose: cancel the poll.
    });

    testWidgets('shows the keyboard when a field is focused', (tester) async {
      await pumpKeyboard(tester, textEditId: 'search-1');

      expect(find.byType(TextField), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a live textedit notice flips the keyboard on without a poll', (
      tester,
    ) async {
      // The device volunteers focus changes; the card must react to the notice,
      // not wait out the 3s backstop poll.
      final socket = AutoEcp2Socket(
        queryPayloads: {
          'query-textedit-state': '{"textedit-state":{"textedit-id":"none"}}',
        },
      );
      codec = FakeSpecCodec(networkEntities: (_) => [keyboardEntity]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap('no description'),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(
                httpClient: MockClient((r) async => fail('nothing types')),
              ),
            ),
            ecp2ControlServiceProvider.overrideWithValue(ecp2On(socket)),
          ],
          child: MaterialApp(
            home: NetworkDeviceScreen(
              device: rokuDevice,
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: [keyboardEntity],
                capabilities: NetworkCapabilitiesDto(
                  mqttClientIdGenerated: false,
                  signedSession: 'ecp2',
                  defaultPort: 8060,
                  tlsSelfSigned: false,
                  advertisedPortUnreliable: false,
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      expect(
        find.byType(TextField),
        findsNothing,
        reason: 'the poll read "none"',
      );

      socket.receive({
        'notify': 'textedit',
        'textedit-state': {'textedit-id': 'search-9'},
      });
      await tester.pump();
      await tester.pump();
      expect(
        find.byType(TextField),
        findsOneWidget,
        reason: 'the notice flips it on live',
      );

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('shows the keyboard when the signal cannot be read', (
      tester,
    ) async {
      // No ECP2 session means no textedit-state to read; the keyboard shows
      // rather than hide a control the user might have been able to use.
      await pumpKeyboard(tester, withEcp2: false);

      expect(find.byType(TextField), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'a focused keyboard sits above the channel picker; an uncertain one '
      'sits below it',
      (tester) async {
        const channelEntity = NetworkEntityDto(
          isInstanced: false,
          name: 'Channel',
          platform: 'select',
          stateCommand: '',
          options: [],
          optionsSource: QuerySourceDto(
            method: 'GET',
            path: '/query/apps',
            item: 'app',
            valueAttribute: 'id',
          ),
          actions: [],
        );

        Future<void> pumpRemote({
          required bool withEcp2,
          String textEditId = 'none',
        }) async {
          codec = FakeSpecCodec(
            networkEntities: (_) => [channelEntity, keyboardEntity],
          );
          final ecp2 = withEcp2
              ? ecp2On(
                  AutoEcp2Socket(
                    queryPayloads: {
                      'query-textedit-state':
                          '{"textedit-state":{"textedit-id":"$textEditId"}}',
                    },
                  ),
                )
              : noEcp2();
          final roku = MockClient(
            (request) async => request.url.path == '/query/apps'
                ? http.Response('<apps><app id="12">Netflix</app></apps>', 200)
                : http.Response('', 200),
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                specCodecProvider.overrideWithValue(codec),
                _noSoap('a remote fetches no xml'),
                httpControlClientProvider.overrideWithValue(
                  HttpControlClient(httpClient: roku),
                ),
                ecp2ControlServiceProvider.overrideWithValue(ecp2),
              ],
              child: MaterialApp(
                home: NetworkDeviceScreen(
                  device: rokuDevice,
                  controls: const NetworkControls(
                    specYaml: 'yaml',
                    entities: [channelEntity, keyboardEntity],
                    capabilities: NetworkCapabilitiesDto(
                      mqttClientIdGenerated: false,
                      signedSession: 'ecp2',
                      defaultPort: 8060,
                      tlsSelfSigned: false,
                      advertisedPortUnreliable: false,
                    ),
                  ),
                ),
              ),
            ),
          );
          for (var i = 0; i < 8; i++) {
            await tester.pump();
          }
        }

        // A focused field: the keyboard rides above the channel picker.
        await pumpRemote(withEcp2: true, textEditId: 'search-1');
        expect(find.byType(TextField), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Keyboard')).dy,
          lessThan(tester.getTopLeft(find.text('Channel')).dy),
        );
        await tester.pumpWidget(const SizedBox());

        // Unknown (no signed session): it drops to the foot, below the channels.
        await pumpRemote(withEcp2: false);
        expect(find.byType(TextField), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Keyboard')).dy,
          greaterThan(tester.getTopLeft(find.text('Channel')).dy),
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  // ── The TV keyboard: one keystroke per character ─────────────────────────
  group('text entry', () {
    final rokuDevice = NetworkDevice(
      host: '10.0.0.9',
      name: '',
      port: 8060,
      ssdpTargets: const ['roku:ecp'],
      sources: const {NetworkDiscoverySource.ssdp},
      discoveredAt: DateTime.utc(2026),
    );

    const keyboardEntity = NetworkEntityDto(
      name: 'Keyboard',
      platform: 'text',
      icon: 'mdi:keyboard',
      isInstanced: false,
      stateCommand: '',
      options: [],
      actions: [
        NetworkActionDto(
          role: 'submit',
          commandName: 'type_char',
          transport: 'http',
          userParams: ['char'],
          readBack: [],
          credentials: [],
          instanceParams: [],
        ),
        NetworkActionDto(
          role: 'press',
          commandName: 'press_backspace',
          transport: 'http',
          userParams: [],
          readBack: [],
          credentials: [],
          instanceParams: [],
        ),
      ],
    );

    Future<List<http.Request>> pumpKeyboard(
      WidgetTester tester, {
      Ecp2ControlService? ecp2,
    }) async {
      final received = <http.Request>[];
      codec = FakeSpecCodec(
        networkEntities: (_) => [keyboardEntity],
        networkHttpRequest: (name, values) => HttpRequestDto(
          method: 'POST',
          path: name == 'type_char'
              ? '/keypress/Lit_${values['char']}'
              : '/keypress/Backspace',
          body: '',
        ),
      );
      final roku = MockClient((request) async {
        received.add(request);
        return http.Response('', 200);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap(),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(httpClient: roku),
            ),
            ecp2ControlServiceProvider.overrideWithValue(ecp2 ?? noEcp2()),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: rokuDevice,
        controls: const NetworkControls(
          specYaml: 'yaml',
          entities: [keyboardEntity],
          capabilities: NetworkCapabilitiesDto(
            mqttClientIdGenerated: false,
            signedSession: 'ecp2',
            defaultPort: 8060,
            tlsSelfSigned: false,
            advertisedPortUnreliable: false,
          ),
        ),
      );
      return received;
    }

    testWidgets('typing sends one keypress per character, in order', (
      tester,
    ) async {
      final received = await pumpKeyboard(tester);

      await tester.enterText(find.byType(TextField), 'ab');
      await tester.pumpAndSettle();

      expect(received.map((r) => r.url.path), [
        '/keypress/Lit_a',
        '/keypress/Lit_b',
      ]);
    });

    testWidgets('deleting sends backspace per removed character', (
      tester,
    ) async {
      final received = await pumpKeyboard(tester);
      await tester.enterText(find.byType(TextField), 'ab');
      await tester.pumpAndSettle();
      received.clear();

      await tester.enterText(find.byType(TextField), 'a');
      await tester.pumpAndSettle();

      expect(received.map((r) => r.url.path), ['/keypress/Backspace']);
    });

    testWidgets('an edit in the middle retypes only the difference', (
      tester,
    ) async {
      final received = await pumpKeyboard(tester);
      await tester.enterText(find.byType(TextField), 'abc');
      await tester.pumpAndSettle();
      received.clear();

      await tester.enterText(find.byType(TextField), 'abx');
      await tester.pumpAndSettle();

      expect(received.map((r) => r.url.path), [
        '/keypress/Backspace',
        '/keypress/Lit_x',
      ]);
    });

    testWidgets('the backspace key deletes on the device and in the field', (
      tester,
    ) async {
      final received = await pumpKeyboard(tester);
      await tester.enterText(find.byType(TextField), 'ab');
      await tester.pumpAndSettle();
      received.clear();

      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.pumpAndSettle();

      expect(received.map((r) => r.url.path), ['/keypress/Backspace']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'a',
      );
    });
  });

  // ── The ECP2 session is the primary path for every Roku ─────────────────
  //
  // A Roku is driven over the app's authenticated ECP2 session for
  // everything — the remote, the channel list and the keyboard — the same
  // path the official Roku app uses. Plain ECP is only a fallback for when the
  // session is unavailable (that path is the plain-HTTP remote group), so here
  // the plain client is wired to fail if it is ever touched. These tests run
  // the whole surface against a scripted socket playing the device.
  group('ECP2 session (primary Roku path)', () {
    final rokuDevice = NetworkDevice(
      host: '10.0.0.9',
      name: '',
      port: 8060,
      ssdpTargets: const ['roku:ecp'],
      sources: const {NetworkDiscoverySource.ssdp},
      discoveredAt: DateTime.utc(2026),
    );

    const channelEntity = NetworkEntityDto(
      name: 'Channel',
      platform: 'select',
      isInstanced: false,
      stateCommand: '',
      options: [],
      optionsSource: QuerySourceDto(
        method: 'GET',
        path: '/query/apps',
        item: 'app',
        valueAttribute: 'id',
      ),
      stateSource: QuerySourceDto(
        method: 'GET',
        path: '/query/active-app',
        item: 'app',
        valueAttribute: 'id',
      ),
      actions: [
        NetworkActionDto(
          role: 'select_option',
          commandName: 'launch_app',
          transport: 'http',
          userParams: ['app_id'],
          readBack: [],
          credentials: [],
          instanceParams: [],
        ),
      ],
    );

    const homeButton = NetworkEntityDto(
      name: 'Home',
      platform: 'button',
      icon: 'mdi:home',
      isInstanced: false,
      stateCommand: '',
      options: [],
      actions: [
        NetworkActionDto(
          role: 'press',
          commandName: 'press_home',
          transport: 'http',
          userParams: [],
          readBack: [],
          credentials: [],
          instanceParams: [],
        ),
      ],
    );

    const keyboardEntity = NetworkEntityDto(
      name: 'Keyboard',
      platform: 'text',
      icon: 'mdi:keyboard',
      isInstanced: false,
      stateCommand: '',
      options: [],
      actions: [
        NetworkActionDto(
          role: 'submit',
          commandName: 'type_char',
          transport: 'http',
          userParams: ['char'],
          readBack: [],
          credentials: [],
          instanceParams: [],
        ),
      ],
    );

    /// A virtual Roku driven entirely over the ECP2 session on [socket]. The
    /// plain-ECP client fails if it is ever called, so a passing test proves
    /// the session carried the whole surface, not the plain path.
    Future<AutoEcp2Socket> pumpRoku(
      WidgetTester tester, {
      required List<NetworkEntityDto> entities,
      required Map<String, String> queryPayloads,
      required HttpRequestDto Function(String, Map<String, String>) render,
    }) async {
      final socket = AutoEcp2Socket(queryPayloads: queryPayloads);
      codec = FakeSpecCodec(
        networkEntities: (_) => entities,
        networkHttpRequest: render,
      );
      final plain = MockClient(
        (request) async => fail(
          'plain ECP was used while the ECP2 session was available: '
          '${request.url}',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap(),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(httpClient: plain),
            ),
            ecp2ControlServiceProvider.overrideWithValue(ecp2On(socket)),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: rokuDevice,
        controls: NetworkControls(
          specYaml: 'yaml',
          entities: entities,
          capabilities: const NetworkCapabilitiesDto(
            mqttClientIdGenerated: false,
            signedSession: 'ecp2',
            defaultPort: 8060,
            tlsSelfSigned: false,
            advertisedPortUnreliable: false,
          ),
        ),
      );
      return socket;
    }

    testWidgets('the channel list loads over the session', (tester) async {
      await pumpRoku(
        tester,
        entities: const [channelEntity],
        queryPayloads: const {
          'query-apps':
              '<apps>'
              '<app id="12">Netflix</app>'
              '<app id="837">YouTube</app>'
              '</apps>',
          'query-active-app':
              '<active-app><app id="837">YouTube</app></active-app>',
        },
        render: (name, values) => HttpRequestDto(
          method: 'POST',
          path: '/launch/${values['app_id']}',
          body: '',
        ),
      );

      expect(find.widgetWithText(ChoiceChip, 'Netflix'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'YouTube'), findsOneWidget);
      final youtube = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'YouTube'),
      );
      expect(youtube.selected, isTrue);
      // Control works, so no gate note and no "list refused" note.
      expect(find.text('The device is refusing commands'), findsNothing);
      expect(find.textContaining('refusing to share this list'), findsNothing);
    });

    testWidgets('a keypress goes through the session', (tester) async {
      final socket = await pumpRoku(
        tester,
        entities: const [homeButton],
        queryPayloads: const {},
        render: (name, values) => const HttpRequestDto(
          method: 'POST',
          path: '/keypress/Home',
          body: '',
        ),
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Home'));
      await tester.pumpAndSettle();

      expect(socket.sent, contains(containsPair('request', 'key-press')));
      final keypress = socket.sent.firstWhere(
        (frame) => frame['request'] == 'key-press',
      );
      expect(keypress['param-key'], 'Home');
      expect(find.text('The device is refusing commands'), findsNothing);
    });

    testWidgets('typing goes over the session, one key-press per character', (
      tester,
    ) async {
      final socket = await pumpRoku(
        tester,
        entities: const [keyboardEntity],
        queryPayloads: const {},
        render: (name, values) => HttpRequestDto(
          method: 'POST',
          path: '/keypress/Lit_${values['char']}',
          body: '',
        ),
      );

      await tester.enterText(find.byType(TextField), 'ab');
      await tester.pumpAndSettle();

      final keys = [
        for (final frame in socket.sent)
          if (frame['request'] == 'key-press') frame['param-key'],
      ];
      expect(keys, ['Lit_a', 'Lit_b']);
    });
  });

  // ── The third transport: a Kasa smart plug over TCP-JSON ─────────────────
  //
  // Switch-shaped like the Crock-Pot, but over a raw socket: no setup.xml and
  // no UPnP control URLs. The screen polls get_sysinfo, reflects the reported
  // relay state, and after a toggle sends set_relay_state and re-polls, so the
  // switch shows the plug's true state either way.
  group('Kasa smart plug', () {
    final kasaDevice = NetworkDevice(
      host: '10.0.0.7',
      name: 'Desk Lamp',
      port: 9999,
      sources: const {NetworkDiscoverySource.mdns},
      discoveredAt: DateTime.utc(2026),
    );

    const kasaEntities = [
      NetworkEntityDto(
        name: 'Outlet',
        platform: 'switch',
        deviceClass: 'outlet',
        stateCommand: 'get_sysinfo',
        valueField: 'relay_state',
        options: [],
        isInstanced: false,
        actions: [
          NetworkActionDto(
            role: 'turn_on',
            commandName: 'relay_on',
            transport: 'tcp-json',
            userParams: [],
            readBack: [],
            credentials: [],
            instanceParams: [],
          ),
          NetworkActionDto(
            role: 'turn_off',
            commandName: 'relay_off',
            transport: 'tcp-json',
            userParams: [],
            readBack: [],
            credentials: [],
            instanceParams: [],
          ),
        ],
      ),
    ];

    late int relayState;
    late FakeSpecCodec kasaCodec;

    // The HS110's energy meter: four pure readings polled by get_emeter,
    // their value fields the dotted paths into the reply root.
    const emeterEntities = [
      NetworkEntityDto(
        name: 'Voltage',
        platform: 'sensor',
        deviceClass: 'voltage',
        unit: 'V',
        stateCommand: 'get_emeter',
        valueField: 'emeter.get_realtime.voltage',
        transport: 'tcp-json',
        options: [],
        isInstanced: false,
        actions: [],
      ),
      NetworkEntityDto(
        name: 'Power',
        platform: 'sensor',
        deviceClass: 'power',
        unit: 'W',
        stateCommand: 'get_emeter',
        valueField: 'emeter.get_realtime.power',
        transport: 'tcp-json',
        options: [],
        isInstanced: false,
        actions: [],
      ),
    ];

    // A stand-in plug: it holds a relay state, answers get_sysinfo with it, and
    // flips it on set_relay_state — so the screen's poll-after-send loop runs
    // for real over the (faithful-cipher) fake codec. With [emeter] it also
    // answers get_realtime, the way an HS110 does.
    Future<void> pumpPlug(
      WidgetTester tester, {
      int initial = 0,
      bool emeter = false,
      bool bulb = false,
      bool strip = false,
    }) async {
      relayState = initial;
      final entities = [...kasaEntities, if (emeter) ...emeterEntities];
      // The variant-scoped light the spec resolves for a smartbulb-class
      // reply (light_state present; a strip also reports length): the plug
      // family's relay switch is scoped away and this takes its place.
      // The Rust kasa suite pins the real probe narrowing; this fake mirrors
      // its contract for the screen.
      final light = NetworkEntityDto(
        name: strip ? 'Light Strip' : 'Bulb',
        platform: 'light',
        transport: 'tcp-json',
        stateCommand: 'get_sysinfo',
        options: const [],
        isInstanced: false,
        actions: [
          for (final (role, command) in [
            ('turn_on', strip ? 'strip_on' : 'light_on'),
            ('turn_off', strip ? 'strip_off' : 'light_off'),
          ])
            NetworkActionDto(
              role: role,
              commandName: command,
              transport: 'tcp-json',
              userParams: const [],
              readBack: const [],
              credentials: const [],
              instanceParams: const [],
            ),
          NetworkActionDto(
            role: 'set_brightness',
            commandName: strip ? 'strip_brightness' : 'set_brightness',
            transport: 'tcp-json',
            userParams: const ['brightness'],
            min: 1,
            max: 100,
            readBack: const [],
            credentials: const [],
            instanceParams: const [],
          ),
        ],
      );
      kasaCodec = FakeSpecCodec(
        networkEntities: (_) => entities,
        networkEntitiesForState: (replies) =>
            (replies['get_sysinfo']?.keys.any(
                  (k) => k.startsWith('light_state'),
                ) ??
                false)
            ? [light]
            : entities,
        networkKasaRequest: (name, _) => KasaRequestDto(
          json: switch (name) {
            'relay_on' => '{"system":{"set_relay_state":{"state":1}}}',
            'relay_off' => '{"system":{"set_relay_state":{"state":0}}}',
            'get_emeter' => '{"emeter":{"get_realtime":null}}',
            _ => '{"system":{"get_sysinfo":null}}',
          },
        ),
        networkReading: (entity, returned) {
          if (entity == 'Outlet') {
            final on = (int.tryParse(returned['relay_state'] ?? '0') ?? 0) != 0;
            return NetworkReadingDto(
              kind: NetworkReadingKind.onOff,
              isOn: on,
              raw: on ? '1' : '0',
            );
          }
          // A light declares no `value`, so the real single read answers
          // null for it; its state is the role read below. This fake used to
          // answer both at once, which is how a card that real Rust never
          // seeded passed here.
          if (entity == 'Bulb' || entity == 'Light Strip') return null;
          // The sensors: the dotted path the flattener keys the reply by.
          final field = switch (entity) {
            'Voltage' => 'emeter.get_realtime.voltage',
            'Power' => 'emeter.get_realtime.power',
            _ => entity,
          };
          final raw = returned[field];
          if (raw == null) return null;
          return NetworkReadingDto(
            kind: NetworkReadingKind.number,
            number: double.parse(raw),
            raw: raw,
          );
        },
        // The spec's `is_on: light_state.on_off` (on_when: nonzero) and
        // `brightness: light_state.brightness`, over the dotted keys the
        // flattener emits for light_state.
        networkRoleReadings: (entity, returned) {
          if (entity != 'Bulb' && entity != 'Light Strip') return const [];
          final onOff = returned['light_state.on_off'];
          final brightness = returned['light_state.brightness'];
          return [
            if (onOff != null)
              NetworkRoleReadingDto(
                role: 'is_on',
                reading: NetworkReadingDto(
                  kind: NetworkReadingKind.onOff,
                  isOn: onOff != '0',
                  raw: onOff,
                ),
              ),
            if (brightness != null)
              NetworkRoleReadingDto(
                role: 'brightness',
                reading: NetworkReadingDto(
                  kind: NetworkReadingKind.number,
                  number: double.parse(brightness),
                  raw: brightness,
                ),
              ),
          ];
        },
      );

      Future<Uint8List> exchange(
        String host,
        int port,
        List<int> request,
        Duration timeout,
      ) async {
        final json = await kasaCodec.kasaDecodeFrame(frame: request);
        final String reply;
        if (json.contains('set_relay_state')) {
          relayState = json.contains('"state":1') ? 1 : 0;
          reply = '{"system":{"set_relay_state":{"err_code":0}}}';
        } else if (json.contains('get_realtime')) {
          reply =
              '{"emeter":{"get_realtime":{"voltage":120.4,"current":0.5,'
              '"power":60.2,"total":12.34,"err_code":0}}}';
        } else {
          reply = bulb
              ? '{"system":{"get_sysinfo":{"mic_type":"IOT.SMARTBULB",'
                    '${strip ? '"length":80,' : ''}'
                    '"light_state":{"on_off":1,"brightness":75},"alias":"Reading Lamp"}}}'
              : '{"system":{"get_sysinfo":{"relay_state":$relayState,'
                    '"alias":"Desk Lamp"}}}';
        }
        return Uint8List.fromList(await kasaCodec.kasaEncodeFrame(json: reply));
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(kasaCodec),
            // A plug serves no setup.xml — reaching for one is a bug.
            _noSoap('fetched a description for a Kasa plug'),
            kasaControlClientProvider.overrideWithValue(
              KasaControlClient(kasaCodec, exchange: exchange),
            ),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: kasaDevice,
        controls: NetworkControls(
          specYaml: 'yaml',
          entities: entities,
          capabilities: const NetworkCapabilitiesDto(
            mqttClientIdGenerated: false,
            signedSession: 'ecp2',
            defaultPort: 8060,
            tlsSelfSigned: false,
            advertisedPortUnreliable: false,
          ),
        ),
      );
    }

    testWidgets('polls get_sysinfo and reflects the relay state', (
      tester,
    ) async {
      await pumpPlug(tester, initial: 1);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.textContaining('Could not reach'), findsNothing);
    });

    testWidgets('the emeter sensors poll get_emeter alongside the switch', (
      tester,
    ) async {
      await pumpPlug(tester, initial: 1, emeter: true);

      // The switch still reads the sysinfo poll; the sensors read the emeter
      // one — two state commands over the same socket, decoded from the two
      // reply shapes.
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('120.4 V'), findsOneWidget);
      expect(find.text('60.2 W'), findsOneWidget);
      expect(find.textContaining('Could not reach'), findsNothing);
    });

    testWidgets('toggling sends set_relay_state and re-polls the new state', (
      tester,
    ) async {
      await pumpPlug(tester, initial: 0);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      // The on command rendered, and the switch now reads on because the
      // post-send poll saw the flipped relay.
      expect(
        kasaCodec.renderNetworkKasaCommandCalls.map((c) => c.commandName),
        contains('relay_on'),
      );
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });

    testWidgets('a Kasa light gets real on/off and brightness controls', (
      tester,
    ) async {
      // A KL-class bulb answers the plug protocol but reports light_state,
      // not relay_state. The first poll settles the surface on the spec's
      // Bulb light — the plug's relay switch is gone — and the light card
      // drives it through the lightingservice over the same socket.
      await pumpPlug(tester, bulb: true);

      expect(find.text('Bulb'), findsOneWidget);
      expect(find.text('Outlet'), findsNothing);
      // On/off reflects light_state.on_off (on); the brightness slider is
      // bounded by the spec's 1..100, seeded at the reported 75.
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect((slider.min, slider.max), (1.0, 100.0));
      expect(slider.value, 75.0);

      // Toggling sends light_off (the lightingservice), not set_relay_state.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      final sent = kasaCodec.renderNetworkKasaCommandCalls.map(
        (c) => c.commandName,
      );
      expect(sent, contains('light_off'));
      expect(sent, isNot(contains('relay_off')));
      expect(find.textContaining('Could not reach'), findsNothing);

      // Brightness rides the action's own parameter name.
      await tester.drag(find.byType(Slider), const Offset(-40, 0));
      await tester.pumpAndSettle();
      final brightness = kasaCodec.renderNetworkKasaCommandCalls.lastWhere(
        (c) => c.commandName == 'set_brightness',
      );
      expect(brightness.values.keys, ['brightness']);
    });

    testWidgets('a Kasa light STRIP switches over the lightStrip service', (
      tester,
    ) async {
      // A KL430 reports a `length` (LED count) and silently ignores the bulb's
      // lightingservice — the spec's Light Strip variant binds the strip
      // commands, and the surface settles on it.
      await pumpPlug(tester, bulb: true, strip: true);

      expect(find.text('Light Strip'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      // The strip command, not the bulb one.
      final sent = kasaCodec.renderNetworkKasaCommandCalls.map(
        (c) => c.commandName,
      );
      expect(sent, contains('strip_off'));
      expect(sent, isNot(contains('light_off')));
    });
  });

  // ── A Kasa power strip: outlets are instanced children over the socket ────
  //
  // A HS300 reports a `children` array; each outlet is its own switch, named by
  // its alias, toggled by scoping the write to the outlet's id via
  // context.child_ids. The plain "Outlet" switch is hidden on a strip.
  group('Kasa power strip', () {
    final stripDevice = NetworkDevice(
      host: '10.0.0.8',
      name: 'Rack Strip',
      port: 9999,
      sources: const {NetworkDiscoverySource.mdns},
      discoveredAt: DateTime.utc(2026),
    );

    const stripEntities = [
      // The plain single-outlet switch the shared spec also declares — drawn
      // optimistically before the first poll, scoped away by it (the spec
      // scopes it to the plug family, and a strip is not one).
      NetworkEntityDto(
        name: 'Outlet',
        platform: 'switch',
        deviceClass: 'outlet',
        stateCommand: 'get_sysinfo',
        valueField: 'relay_state',
        options: [],
        isInstanced: false,
        actions: [
          NetworkActionDto(
            role: 'turn_on',
            commandName: 'relay_on',
            transport: 'tcp-json',
            userParams: [],
            readBack: [],
            credentials: [],
            instanceParams: [],
          ),
          NetworkActionDto(
            role: 'turn_off',
            commandName: 'relay_off',
            transport: 'tcp-json',
            userParams: [],
            readBack: [],
            credentials: [],
            instanceParams: [],
          ),
        ],
      ),
      // The instanced multi-outlet switch: each child a switch, its id threaded
      // into the child-scoped command through the instance param.
      NetworkEntityDto(
        name: 'Outlets',
        platform: 'switch',
        deviceClass: 'outlet',
        stateCommand: 'get_sysinfo',
        options: [],
        isInstanced: true,
        actions: [
          NetworkActionDto(
            role: 'turn_on',
            commandName: 'relay_on_child',
            transport: 'tcp-json',
            userParams: [],
            readBack: [],
            credentials: [],
            instanceParams: [
              NetworkSourceParamDto(param: 'child_id', name: 'id'),
            ],
          ),
          NetworkActionDto(
            role: 'turn_off',
            commandName: 'relay_off_child',
            transport: 'tcp-json',
            userParams: [],
            readBack: [],
            credentials: [],
            instanceParams: [
              NetworkSourceParamDto(param: 'child_id', name: 'id'),
            ],
          ),
        ],
      ),
    ];

    const children = [
      NetworkInstanceDto(id: '8006AAA00', label: 'RackFans'),
      NetworkInstanceDto(id: '8006AAA01', label: 'Pleaky1'),
      NetworkInstanceDto(id: '8006AAA02', label: 'Spare'),
    ];

    late Map<String, bool> childOn;
    late FakeSpecCodec stripCodec;

    Future<void> pumpStrip(
      WidgetTester tester, {
      List<NetworkCredentialDto> declaredCredentials = const [],
      InMemorySettingsStore? settings,
      bool pollsFailAfterToggle = false,
    }) async {
      childOn = {'8006AAA00': true, '8006AAA01': false, '8006AAA02': true};
      var toggled = false;
      stripCodec = FakeSpecCodec(
        networkCredentials: declaredCredentials,
        networkEntities: (_) => stripEntities,
        // The spec scopes the plain Outlet to the plug family and the
        // instanced Outlets to the strip family; a children-bearing reply
        // settles the surface on the latter.
        networkEntitiesForState: (_) =>
            stripEntities.where((e) => e.isInstanced).toList(),
        instances: children,
        instanceReadings: (id) => [
          NetworkRoleReadingDto(
            role: 'is_on',
            reading: NetworkReadingDto(
              kind: NetworkReadingKind.onOff,
              isOn: childOn[id] ?? false,
              raw: (childOn[id] ?? false) ? '1' : '0',
            ),
          ),
        ],
        // The plain "Outlet" reads nothing on a strip.
        networkReading: (entity, returned) => null,
        // Echo command + child so the exchange can flip the addressed outlet.
        networkKasaRequest: (name, values) => KasaRequestDto(
          json: '{"cmd":"$name","child":"${values['child_id'] ?? ''}"}',
        ),
      );

      Future<Uint8List> exchange(
        String host,
        int port,
        List<int> request,
        Duration timeout,
      ) async {
        final json = await stripCodec.kasaDecodeFrame(frame: request);
        final child = RegExp(r'"child":"([^"]*)"').firstMatch(json)?.group(1);
        if (child != null && child.isNotEmpty) {
          if (json.contains('relay_on_child')) childOn[child] = true;
          if (json.contains('relay_off_child')) childOn[child] = false;
          toggled = true;
        } else if (pollsFailAfterToggle && toggled) {
          throw Exception('read-back timed out');
        }
        // Every poll answers get_sysinfo; the fake codec enumerates the
        // children from its configured list, so the body's exact shape is moot.
        const reply = '{"system":{"get_sysinfo":{"alias":"Rack Strip"}}}';
        return Uint8List.fromList(
          await stripCodec.kasaEncodeFrame(json: reply),
        );
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(stripCodec),
            _noSoap('fetched a description for a Kasa strip'),
            kasaControlClientProvider.overrideWithValue(
              KasaControlClient(stripCodec, exchange: exchange),
            ),
            if (settings != null)
              settingsStoreProvider.overrideWithValue(settings),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: stripDevice,
        controls: const NetworkControls(
          specYaml: 'yaml',
          entities: stripEntities,
        ),
      );
    }

    Switch outletSwitch(WidgetTester tester, String label) =>
        tester.widget<Switch>(
          find.descendant(
            of: find.widgetWithText(Card, label),
            matching: find.byType(Switch),
          ),
        );

    testWidgets(
      'renders one switch per outlet by alias, hiding the plain one',
      (tester) async {
        await pumpStrip(tester);

        expect(find.text('RackFans'), findsOneWidget);
        expect(find.text('Pleaky1'), findsOneWidget);
        expect(find.text('Spare'), findsOneWidget);
        // Three outlets, and no fourth plain "Outlet" switch beside them.
        expect(find.byType(Switch), findsNWidgets(3));
        expect(find.text('Outlet'), findsNothing);
        // Each reflects its child's reported state.
        expect(outletSwitch(tester, 'RackFans').value, isTrue);
        expect(outletSwitch(tester, 'Pleaky1').value, isFalse);
        expect(outletSwitch(tester, 'Spare').value, isTrue);
      },
    );

    testWidgets('toggling an outlet scopes the write to its child id', (
      tester,
    ) async {
      await pumpStrip(tester);

      // Pleaky1 is off; turn it on.
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(Card, 'Pleaky1'),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      // The child-scoped command rendered, carrying Pleaky1's id — not the
      // whole-device relay_on.
      expect(
        stripCodec.renderNetworkKasaCommandCalls,
        contains(
          predicate<({String commandName, Map<String, String> values})>(
            (c) =>
                c.commandName == 'relay_on_child' &&
                c.values['child_id'] == '8006AAA01',
          ),
        ),
      );
      // The post-send poll shows Pleaky1 on now, its siblings untouched.
      expect(outletSwitch(tester, 'Pleaky1').value, isTrue);
      expect(outletSwitch(tester, 'RackFans').value, isTrue);
      expect(outletSwitch(tester, 'Spare').value, isTrue);
    });

    // The strip took the toggle, then the get_sysinfo re-read failed. The
    // shared catch reported that as "The outlet did not accept that. Try
    // again." — wrong about the device, and a retry sends the toggle twice.
    testWidgets('a failed re-read after a toggle is not called a refusal', (
      tester,
    ) async {
      await pumpStrip(tester, pollsFailAfterToggle: true);

      await tester.tap(
        find.descendant(
          of: find.widgetWithText(Card, 'Pleaky1'),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      expect(childOn['8006AAA01'], isTrue);
      expect(find.textContaining('did not accept'), findsNothing);
      expect(find.textContaining('could not read back'), findsOneWidget);
    });

    testWidgets('an outlet send goes through the same sender every other '
        'control uses', (tester) async {
      // R-105. The outlet switches rendered and wrote the socket themselves —
      // their own codec call, their own client, their own idea of the port —
      // so they were the one control on this screen that did not inherit what
      // NetworkCommandSender does for every other send. The stored credential
      // it merges in is the visible half of that: a strip whose spec declares
      // one used to send without it.
      await pumpStrip(
        tester,
        declaredCredentials: const [
          NetworkCredentialDto(
            name: 'serial',
            description: 'The strip serial.',
            neededBy: ['relay_on_child'],
            mustBeAskedFor: true,
          ),
        ],
        settings: InMemorySettingsStore({
          'credential.host:10.0.0.8.serial': 'S-123',
        }),
      );

      await tester.tap(
        find.descendant(
          of: find.widgetWithText(Card, 'Pleaky1'),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();

      final call = stripCodec.renderNetworkKasaCommandCalls.lastWhere(
        (c) => c.commandName == 'relay_on_child',
      );
      expect(call.values['child_id'], '8006AAA01');
      expect(
        call.values['serial'],
        'S-123',
        reason: 'the sender merges the device\'s stored credentials',
      );
    });
  });

  // ── HTTP state polling: read-only telemetry (Enphase Envoy) ──────────────
  //
  // The Envoy's whole surface is three sensors whose state command is a
  // plain-HTTP GET declared in the spec's `commands` block. No setup.xml, no
  // actions — and on firmware 7+ a JWT gate that refuses the poll with
  // 401/403, which must read as the device's gate, not as a broken screen.
  group('HTTP telemetry (Enphase Envoy)', () {
    final envoyDevice = NetworkDevice(
      host: '10.0.0.11',
      name: 'Envoy',
      port: 80,
      sources: const {NetworkDiscoverySource.mdns},
      discoveredAt: DateTime.utc(2026),
    );

    NetworkEntityDto sensor(String name, String field, String unit) =>
        NetworkEntityDto(
          name: name,
          platform: 'sensor',
          unit: unit,
          stateCommand: 'get_production_v1',
          valueField: field,
          // What the codec fills from the state command's own declaration —
          // the signal the screen routes the poll on.
          transport: 'http',
          options: const [],
          isInstanced: false,
          actions: const [],
        );

    final envoyEntities = [
      sensor('Solar Production', 'wattsNow', 'W'),
      sensor("Today's Energy", 'wattHoursToday', 'Wh'),
      sensor('Lifetime Energy', 'wattHoursLifetime', 'Wh'),
    ];

    const productionJson =
        '{"wattsNow":2532,"wattHoursToday":18320,'
        '"wattHoursSevenDays":120440,"wattHoursLifetime":10324050}';

    /// A stand-in gateway: answers the production GET with [body]/[status]
    /// and records what it was asked. No setup.xml exists to fetch.
    Future<List<http.Request>> pumpEnvoy(
      WidgetTester tester, {
      int status = 200,
      String body = productionJson,
    }) async {
      final received = <http.Request>[];
      codec = FakeSpecCodec(
        networkEntities: (_) => envoyEntities,
        networkHttpRequest: (name, _) => const HttpRequestDto(
          method: 'GET',
          path: '/api/v1/production',
          body: '',
        ),
        networkReading: (entity, returned) {
          final field = switch (entity) {
            'Solar Production' => 'wattsNow',
            "Today's Energy" => 'wattHoursToday',
            _ => 'wattHoursLifetime',
          };
          final raw = returned[field];
          if (raw == null) return null;
          return NetworkReadingDto(
            kind: NetworkReadingKind.number,
            number: double.parse(raw),
            raw: raw,
          );
        },
      );
      final envoy = MockClient((request) async {
        received.add(request);
        return http.Response(body, status);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            // The gateway serves no UPnP description — asking is a bug.
            _noSoap('fetched a description for an Envoy'),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(httpClient: envoy),
            ),
            ecp2ControlServiceProvider.overrideWithValue(noEcp2()),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: envoyDevice,
        controls: NetworkControls(specYaml: 'yaml', entities: envoyEntities),
      );
      return received;
    }

    testWidgets('polls production over HTTP and renders the sensors', (
      tester,
    ) async {
      final received = await pumpEnvoy(tester);

      // Exactly one GET, the one the spec declares — and no description.
      // (Dart's Uri drops the default port when it stringifies, so no :80.)
      expect(received, hasLength(1));
      expect(received.single.method, 'GET');
      expect(
        received.single.url.toString(),
        'http://10.0.0.11/api/v1/production',
      );

      expect(find.text('2532 W'), findsOneWidget);
      expect(find.text('18320 Wh'), findsOneWidget);
      expect(find.text('10324050 Wh'), findsOneWidget);
      expect(find.textContaining('Could not reach'), findsNothing);
    });

    testWidgets(
      'a 403 (JWT-gated firmware) shows the gate note, not an error',
      (tester) async {
        await pumpEnvoy(tester, status: 403);

        // The refusal is a device-side policy: the standing note names it, the
        // readings stay honestly unknown, and the screen is not an error page.
        expect(find.text('The device is refusing commands'), findsOneWidget);
        expect(find.textContaining('answered discovery'), findsOneWidget);
        expect(find.text('Unknown'), findsNWidgets(3));
        expect(find.textContaining('Could not reach'), findsNothing);
      },
    );
  });

  group('variant probes on commands no entity polls (Elgato)', () {
    final elgatoDevice = NetworkDevice(
      host: '10.0.0.12',
      name: 'Elgato Light Strip',
      port: 9123,
      sources: const {NetworkDiscoverySource.mdns},
      discoveredAt: DateTime.utc(2026),
    );

    NetworkEntityDto light(String name) => NetworkEntityDto(
      name: name,
      platform: 'light',
      stateCommand: 'get_lights',
      transport: 'http',
      options: const [],
      isInstanced: false,
      actions: const [],
    );

    // The spec tells a white-only light from a strip by its settings and
    // accessory info: a strip in white mode answers get_lights exactly as a
    // Key Light does. Neither probe command is any entity's state command.
    const probes = [
      NetworkStateProbeDto(command: 'get_light_settings', transport: 'http'),
      NetworkStateProbeDto(command: 'get_accessory_info', transport: 'http'),
    ];
    const paths = {
      'get_lights': '/elgato/lights',
      'get_light_settings': '/elgato/lights/settings',
      'get_accessory_info': '/elgato/accessory-info',
    };

    // A group acts on this device with nobody watching it, so what the
    // screen learned has to be there for it.
    for (final (what, accessoryInfo, kept) in [
      ('is kept', 200, ['Strip']),
      ('is not kept while a probe is missing', 500, <String>[]),
    ]) {
      testWidgets('the model its replies proved $what', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final store = SavedNetworkDeviceStore(prefs);
        await store.save(
          SavedNetworkDevice(
            id: SavedNetworkDevice.stableIdFor(elgatoDevice),
            name: elgatoDevice.name,
            lastSeen: DateTime(2026),
            host: elgatoDevice.host,
          ),
        );
        codec = FakeSpecCodec(
          networkEntities: (_) => [light('Light Strip')],
          networkStateProbes: probes,
          networkProbeVariants: ['Strip'],
          networkHttpRequest: (name, _) =>
              HttpRequestDto(method: 'GET', path: paths[name]!, body: ''),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              specCodecProvider.overrideWithValue(codec),
              httpControlClientProvider.overrideWithValue(
                HttpControlClient(
                  httpClient: MockClient(
                    (request) async => http.Response(
                      '{"lights":[{"on":1}]}',
                      request.url.path == paths['get_accessory_info']
                          ? accessoryInfo
                          : 200,
                    ),
                  ),
                ),
              ),
              ecp2ControlServiceProvider.overrideWithValue(noEcp2()),
            ],
            child: MaterialApp(
              home: NetworkDeviceScreen(
                device: elgatoDevice,
                controls: NetworkControls(
                  specYaml: 'yaml',
                  entities: [light('Light Strip')],
                  stateProbes: probes,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Long enough for a probe that never answers to be settled without.
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(seconds: 4));
          await tester.pumpAndSettle();
        }
        expect(codec.networkEntitiesForStateKeysCalls, hasLength(1));
        expect(store.load().single.variants, kept);
      });
    }

    testWidgets('the first poll reads the probes, and the strip stays on '
        'screen', (tester) async {
      final received = <String>[];
      final optimistic = [light('Key Light'), light('Light Strip')];
      codec = FakeSpecCodec(
        networkEntities: (_) => optimistic,
        networkStateProbes: probes,
        networkHttpRequest: (name, _) =>
            HttpRequestDto(method: 'GET', path: paths[name]!, body: ''),
        // The real resolver's contract (rust/tests/network_light_state.rs):
        // a probe with no reply matches nothing.
        networkEntitiesForState: (replies) => [
          if (replies['get_accessory_info']?['productName']?.contains(
                'Light Strip',
              ) ??
              false)
            light('Light Strip')
          else if (replies['get_light_settings']?.containsKey(
                'powerOnTemperature',
              ) ??
              false)
            light('Key Light'),
        ],
      );
      final elgato = MockClient((request) async {
        received.add(request.url.path);
        return http.Response(switch (request.url.path) {
          '/elgato/lights/settings' =>
            '{"powerOnBrightness":20,"powerOnTemperature":213,'
                '"powerOnHue":40.0,"powerOnSaturation":15.0}',
          '/elgato/accessory-info' => '{"productName":"Elgato Light Strip"}',
          _ =>
            '{"numberOfLights":1,'
                '"lights":[{"on":1,"brightness":50,"temperature":200}]}',
        }, 200);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap('fetched a description for an Elgato'),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(httpClient: elgato),
            ),
            ecp2ControlServiceProvider.overrideWithValue(noEcp2()),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: elgatoDevice,
        controls: NetworkControls(
          specYaml: 'yaml',
          entities: optimistic,
          stateProbes: probes,
        ),
      );

      expect(received.toSet(), {
        '/elgato/lights',
        '/elgato/lights/settings',
        '/elgato/accessory-info',
      }, reason: 'the first round must feed every probe');
      final refined = codec.networkEntitiesForStateKeysCalls.single;
      expect(refined.keys, containsAll(paths.keys));
      expect(find.text('Light Strip'), findsOneWidget);
      expect(find.text('Key Light'), findsNothing);

      // Settled: the variant cannot change while the screen is open, so the
      // background poll goes back to the entities' own state command alone.
      received.clear();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(received, ['/elgato/lights']);
      expect(find.text('Light Strip'), findsOneWidget);
    });
  });

  // ── A device that needs something before it can be driven ───────────────
  //
  // A `credential:` parameter is a value the client was GIVEN — a printer's
  // serial off its touchscreen. Every word of the prompt comes from the spec,
  // which is what makes it generic: a device added to the catalogue tomorrow
  // gets a working ask with no UI written for it.
  group('a spec-declared credential', () {
    final printer = NetworkDevice(
      host: '10.0.0.14',
      name: 'X1 Carbon',
      port: 8883,
      sources: const {NetworkDiscoverySource.mdns},
      discoveredAt: DateTime.utc(2026),
    );

    const serialNeeded = NetworkCredentialDto(
      name: 'serial',
      description:
          'The printer serial, read off the touchscreen beside the '
          'Access Code during setup.',
      neededBy: ['pause', 'resume', 'stop'],
      mustBeAskedFor: true,
    );

    // Issued by a pairing flow instead: nothing should ask for it.
    const pairedInstead = NetworkCredentialDto(
      name: 'username',
      description: 'The whitelist username the link button issues.',
      neededBy: ['set_light'],
      issuedBy: NetworkCredentialIssuanceDto(
        method: 'button_pairing',
        replyPath: '[0].success.username',
      ),
      mustBeAskedFor: false,
    );

    final buttons = [
      const NetworkEntityDto(
        name: 'Pause',
        platform: 'button',
        stateCommand: '',
        options: [],
        isInstanced: false,
        actions: [
          NetworkActionDto(
            role: 'press',
            commandName: 'pause',
            transport: 'http',
            userParams: [],
            readBack: [],
            credentials: [
              NetworkSourceParamDto(param: 'serial', name: 'serial'),
            ],
            instanceParams: [],
          ),
        ],
      ),
    ];

    Future<InMemorySettingsStore> pumpPrinter(
      WidgetTester tester, {
      required List<NetworkCredentialDto> declared,
      InMemorySettingsStore? settings,
      int Function()? status,
    }) async {
      final store = settings ?? InMemorySettingsStore();
      codec = FakeSpecCodec(
        networkEntities: (_) => buttons,
        networkCredentials: declared,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            settingsStoreProvider.overrideWithValue(store),
            _noSoap('a printer serves no UPnP description'),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(
                httpClient: MockClient(
                  (r) async => http.Response('', status?.call() ?? 200),
                ),
              ),
            ),
            ecp2ControlServiceProvider.overrideWithValue(noEcp2()),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: printer,
        controls: NetworkControls(specYaml: 'yaml', entities: buttons),
      );
      return store;
    }

    testWidgets('is asked for in the spec\'s own words', (tester) async {
      await pumpPrinter(tester, declared: const [serialNeeded]);

      expect(find.text('This device needs one more thing'), findsOneWidget);
      // The description is the spec author's sentence, not UI copy written
      // here — which is the whole point of driving the prompt off the spec.
      expect(find.textContaining('read off the touchscreen'), findsOneWidget);
      expect(find.text('Enter serial'), findsOneWidget);
    });

    testWidgets('stores what is typed and stops asking', (tester) async {
      final store = await pumpPrinter(tester, declared: const [serialNeeded]);

      await tester.tap(find.text('Enter serial'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '01P00A123456789');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(store.values.values, contains('01P00A123456789'));
      expect(find.text('This device needs one more thing'), findsNothing);
    });

    testWidgets(
      'a declared derivation stores the derived value, not the typed',
      (tester) async {
        // Dyson's password: the person types the sticker Wi-Fi password and the
        // client stores base64(SHA-512(it)). The fake codec marks the
        // transformation, so this pins that _saveCredential routed the typed
        // value through the codec's derivation rather than storing it raw.
        const passwordNeeded = NetworkCredentialDto(
          name: 'password',
          description: 'The Wi-Fi password printed on the sticker.',
          neededBy: ['MQTT state'],
          mustBeAskedFor: true,
          derivation: 'base64_sha512',
        );
        final store = await pumpPrinter(
          tester,
          declared: const [passwordNeeded],
        );

        await tester.tap(find.text('Enter password'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'sticker-wifi-pw');
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();

        expect(
          store.values.values,
          contains('derived:base64_sha512:sticker-wifi-pw'),
        );
        expect(
          store.values.values,
          isNot(contains('sticker-wifi-pw')),
          reason:
              'the raw sticker password must never be stored as the '
              'broker password',
        );
      },
    );

    /// Everything stored about [printer], by credential name.
    Future<Map<String, String>> held(InMemorySettingsStore store) =>
        DeviceCredentialStore(store).credentials(printer.credentialIdentity);

    Future<InMemorySettingsStore> holding(Map<String, String> values) async {
      final store = InMemorySettingsStore();
      for (final MapEntry(:key, :value) in values.entries) {
        await DeviceCredentialStore(
          store,
        ).save(printer.credentialIdentity, key, value);
      }
      return store;
    }

    testWidgets('a saved one can be changed, and is still derived', (
      tester,
    ) async {
      final store = await pumpPrinter(
        tester,
        declared: const [
          NetworkCredentialDto(
            name: 'password',
            neededBy: ['pause'],
            mustBeAskedFor: true,
            derivation: 'base64_sha512',
          ),
        ],
        settings: await holding({'password': 'old'}),
      );
      expect(find.text('Enter password'), findsNothing);
      await tester.tap(find.text('Change saved codes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('old'), findsNothing);
      await tester.tap(find.text('Enter password'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'new');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(await held(store), {'password': 'derived:base64_sha512:new'});
      expect(find.text('Enter password'), findsNothing);
    });

    testWidgets('forgetting keeps what a pairing issued', (tester) async {
      final store = await pumpPrinter(
        tester,
        declared: const [serialNeeded, pairedInstead],
        settings: await holding({'serial': 'x', 'username': 'token'}),
      );
      await tester.tap(find.text('Forget saved codes'));
      await tester.pumpAndSettle();
      expect(await held(store), hasLength(2));
      await tester.tap(find.widgetWithText(FilledButton, 'Forget'));
      await tester.pumpAndSettle();

      expect(await held(store), {'username': 'token'});
      expect(find.text('Enter serial'), findsOneWidget);
      expect(find.text('Forget saved codes'), findsNothing);
    });

    testWidgets('a refused one is asked for again', (tester) async {
      var status = 401;
      await pumpPrinter(
        tester,
        declared: const [serialNeeded],
        settings: await holding({'serial': 'wrong'}),
        status: () => status,
      );
      expect(find.text('The device refused the saved code'), findsNothing);
      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();
      expect(find.text('The device refused the saved code'), findsOneWidget);
      expect(find.textContaining('Control by mobile'), findsNothing);

      status = 200;
      await tester.tap(find.text('Enter serial'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'right');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('The device refused the saved code'), findsNothing);
    });

    testWidgets('one a pairing issues is never asked for', (tester) async {
      // Prompting for it would teach people to paste a secret that a button
      // press was about to hand over.
      await pumpPrinter(tester, declared: const [pairedInstead]);
      expect(find.textContaining('needs one more thing'), findsNothing);
      expect(find.text('Enter username'), findsNothing);
    });

    testWidgets('one already stored is not asked for again', (tester) async {
      await pumpPrinter(
        tester,
        declared: const [serialNeeded],
        settings: InMemorySettingsStore({
          'credential.host:10.0.0.14.serial': '01P00A123456789',
        }),
      );
      expect(find.textContaining('needs one more thing'), findsNothing);
    });
  });

  // ── A tcp-json device whose renderer is gated away ──────────────────────
  //
  // The Kasa renderer is gated on `protocol_handler: tplink_smarthome`, so the
  // tcp-json specs with no handler here — a Tuya gas sensor — resolve no
  // actions at all. Their entities still carry a tcp-json state command, and
  // the screen's "does anything need the UPnP description" test used to be the
  // negative "is any state command not http", which caught them: both devices
  // went off to fetch a `/setup.xml` from hardware that speaks framed JSON on
  // a raw socket, burned the full timeout, and sat on a permanent error page.
  group('a tcp-json device with no resolved actions', () {
    final sensor = NetworkDevice(
      host: '10.0.0.15',
      name: 'Gas Sensor',
      port: 6668,
      sources: const {NetworkDiscoverySource.lanProbe},
      discoveredAt: DateTime.utc(2026),
    );

    // A reading with a tcp-json state binding and nothing to send: exactly
    // what the gate leaves behind.
    const entities = [
      NetworkEntityDto(
        name: 'Gas',
        platform: 'sensor',
        stateCommand: 'dp_query',
        valueField: 'dps.1',
        transport: 'tcp-json',
        options: [],
        isInstanced: false,
        actions: [],
      ),
    ];

    testWidgets('does not go looking for a UPnP description', (tester) async {
      codec = FakeSpecCodec(networkEntities: (_) => entities);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap('a Tuya sensor serves no setup.xml'),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(
                httpClient: MockClient(
                  (r) async => fail('and it speaks no HTTP either: ${r.url}'),
                ),
              ),
            ),
            ecp2ControlServiceProvider.overrideWithValue(noEcp2()),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: sensor,
        controls: const NetworkControls(specYaml: 'yaml', entities: entities),
      );

      // The reading is honestly unknown — nothing here can poll a tcp-json
      // command whose renderer this device does not qualify for — but the
      // screen LOADED, which is the difference between an unavailable value
      // and a device that reads as broken.
      expect(find.textContaining('Could not reach'), findsNothing);
      expect(find.text('Gas'), findsOneWidget);
    });
  });

  // ── HTTP state polling: a bare path, answered in XML (Denon receiver) ────
  //
  // The Envoy above names a COMMAND to poll. A large part of the catalogue
  // instead declares `state_topic`, which is a location rather than a name —
  // the receiver's readings live at `/goform/formMainZone_MainZoneXmlStatusLite
  // .xml` and no command names that path. The Rust resolver turns such a
  // location into the GET it is; what this pins is the half on this side:
  // that the reply is flattened by the encoding it ARRIVED in.
  //
  // The receiver answers XML, and its spec's `state_mapping` paths
  // (`MasterVolume.value`) are written against that document. Flattening every
  // reply as JSON — which is what this path did before — yields an empty map,
  // so every reading reads Unknown on a device that answered correctly.
  group('HTTP telemetry answered in XML (Denon receiver)', () {
    final denonDevice = NetworkDevice(
      host: '10.0.0.13',
      name: 'AVR-S720W',
      port: 80,
      sources: const {NetworkDiscoverySource.ssdp},
      discoveredAt: DateTime.utc(2026),
    );

    // The path IS the state binding — exactly what the DTO carries for an
    // entity whose spec declares `state_topic` and no `state_command`.
    const statusPath = '/goform/formMainZone_MainZoneXmlStatusLite.xml';

    final denonEntities = [
      const NetworkEntityDto(
        name: 'Volume',
        platform: 'sensor',
        unit: 'dB',
        stateCommand: statusPath,
        valueField: 'MasterVolume.value',
        transport: 'http',
        options: [],
        isInstanced: false,
        actions: [],
      ),
    ];

    const statusXml =
        '<?xml version="1.0" encoding="utf-8"?>'
        '<item><Power><value>ON</value></Power>'
        '<MasterVolume><value>-40.0</value></MasterVolume></item>';

    testWidgets('polls the bare path and reads the XML reply', (tester) async {
      final received = <http.Request>[];
      codec = FakeSpecCodec(
        networkEntities: (_) => denonEntities,
        // What the Rust renderer makes of a bare path: the GET it is.
        networkHttpRequest: (name, _) =>
            HttpRequestDto(method: 'GET', path: name, body: ''),
        // Reads the dotted path the spec names. It is only present if the XML
        // was flattened; a JSON-only reader hands this an empty map.
        networkReading: (entity, returned) {
          final raw = returned['MasterVolume.value'];
          if (raw == null) return null;
          return NetworkReadingDto(
            kind: NetworkReadingKind.number,
            number: double.parse(raw),
            raw: raw,
          );
        },
      );
      final receiver = MockClient((request) async {
        received.add(request);
        return http.Response(statusXml, 200);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap('fetched a description for a plain HTTP poll'),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(httpClient: receiver),
            ),
            ecp2ControlServiceProvider.overrideWithValue(noEcp2()),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: denonDevice,
        controls: NetworkControls(specYaml: 'yaml', entities: denonEntities),
      );

      expect(received, hasLength(1));
      expect(received.single.url.path, statusPath);
      expect(find.text('-40.0 dB'), findsOneWidget);
      expect(find.text('Unknown'), findsNothing);
    });
  });

  // ── The fourth transport: a Rabbit Air purifier over encrypted UDP ──────
  //
  // Switch/select/number/sensor-shaped like the others, but every exchange is
  // an AES-128-CBC datagram under the per-device user key: the screen asks for
  // the key when none is stored, syncs the device clock once per session, and
  // polls get_state for everything.
  group('Rabbit Air purifier', () {
    const rabbitKey = '0123456789abcdeffedcba9876543210';

    final rabbitDevice = NetworkDevice(
      host: '10.0.0.12',
      name: 'Bedroom Purifier',
      // The mDNS hostname IS the Thing ID — the identity the key is stored
      // under.
      hostname: 'abcdef1234_000000000000000000.local',
      port: 9009,
      sources: const {NetworkDiscoverySource.mdns},
      discoveredAt: DateTime.utc(2026),
    );

    NetworkActionDto udpAction(
      String role,
      String command, [
      List<String> params = const [],
    ]) => NetworkActionDto(
      role: role,
      commandName: command,
      transport: 'udp',
      userParams: params,
      readBack: const [],
      credentials: const [],
      instanceParams: const [],
    );

    // The spec's control surface, mirrored: power/mode/speed as controls,
    // quality/filter-life/rssi as readings, ionizer/lock as switches.
    late final rabbitEntities = [
      NetworkEntityDto(
        name: 'Power',
        platform: 'switch',
        stateCommand: 'get_state',
        valueField: 'power',
        options: const [],
        isInstanced: false,
        actions: [
          udpAction('turn_on', 'turn_on'),
          udpAction('turn_off', 'turn_off'),
        ],
      ),
      NetworkEntityDto(
        name: 'Mode',
        platform: 'select',
        stateCommand: 'get_state',
        valueField: 'mode',
        options: const [
          NetworkOptionDto(raw: '0', label: 'Auto'),
          NetworkOptionDto(raw: '1', label: 'Pollen'),
          NetworkOptionDto(raw: '2', label: 'Manual'),
        ],
        isInstanced: false,
        actions: [
          udpAction('select_option', 'set_mode', ['mode']),
        ],
      ),
      NetworkEntityDto(
        name: 'Fan Speed',
        platform: 'number',
        stateCommand: 'get_state',
        valueField: 'speed',
        setpointMin: 1,
        setpointMax: 5,
        setpointStep: 1,
        options: const [],
        isInstanced: false,
        actions: [
          udpAction('set_value', 'set_speed', ['speed']),
        ],
      ),
      const NetworkEntityDto(
        name: 'Air Quality',
        platform: 'sensor',
        stateCommand: 'get_state',
        valueField: 'quality',
        transport: 'udp',
        options: [
          NetworkOptionDto(raw: '0', label: 'Lowest'),
          NetworkOptionDto(raw: '1', label: 'Low'),
          NetworkOptionDto(raw: '2', label: 'Medium'),
          NetworkOptionDto(raw: '3', label: 'High'),
          NetworkOptionDto(raw: '4', label: 'Highest'),
        ],
        isInstanced: false,
        actions: [],
      ),
      const NetworkEntityDto(
        name: 'Filter Life',
        platform: 'sensor',
        unit: 'min',
        stateCommand: 'get_state',
        valueField: 'filter_life',
        transport: 'udp',
        options: [],
        isInstanced: false,
        actions: [],
      ),
      const NetworkEntityDto(
        name: 'Wi-Fi RSSI',
        platform: 'sensor',
        unit: 'dBm',
        stateCommand: 'get_state',
        valueField: 'rssi',
        transport: 'udp',
        options: [],
        isInstanced: false,
        actions: [],
      ),
      NetworkEntityDto(
        name: 'Ionizer',
        platform: 'switch',
        stateCommand: 'get_state',
        valueField: 'ionizer',
        options: const [],
        isInstanced: false,
        actions: [
          udpAction('turn_on', 'ionizer_on'),
          udpAction('turn_off', 'ionizer_off'),
        ],
      ),
      NetworkEntityDto(
        name: 'Child Lock',
        platform: 'switch',
        stateCommand: 'get_state',
        valueField: 'lock',
        options: const [],
        isInstanced: false,
        actions: [
          udpAction('turn_on', 'child_lock_on'),
          udpAction('turn_off', 'child_lock_off'),
        ],
      ),
    ];

    late Map<String, Object?> purifierState;
    late int timeSyncs;
    late FakeSpecCodec rabbitCodec;

    /// Entity decodes since the screen opened — the work the screen's own
    /// 4 s poll used to do for nothing on a device whose exchange it cannot
    /// make. See the poll test below.
    late int rabbitDecodes;

    /// A stand-in purifier: holds state, answers the time sync with its
    /// clock, answers get_state with the lot, applies cmd-4 writes — all
    /// encrypted under [rabbitKey], over the fake codec's faithful cipher.
    Future<void> pumpPurifier(
      WidgetTester tester, {
      bool withKey = true,
    }) async {
      purifierState = {
        'power': false,
        'mode': 2,
        'speed': 3,
        'quality': 2,
        'ionizer': false,
        'lock': false,
        'filter_life': 4320,
        'rssi': -55,
        'model': 1,
      };
      timeSyncs = 0;
      rabbitCodec = FakeSpecCodec(
        networkEntities: (_) => rabbitEntities,
        // Render the way the real renderer does: body fields + runtime id/ts,
        // data last.
        networkRabbitAirRequest: (name, values, requestId, deviceTs) {
          final data = switch (name) {
            'turn_on' => ',"data":{"power":true}',
            'turn_off' => ',"data":{"power":false}',
            'set_mode' => ',"data":{"mode":${values['mode']}}',
            'set_speed' => ',"data":{"mode":2,"speed":${values['speed']}}',
            'ionizer_on' => ',"data":{"ionizer":true}',
            'ionizer_off' => ',"data":{"ionizer":false}',
            'child_lock_on' => ',"data":{"lock":true}',
            'child_lock_off' => ',"data":{"lock":false}',
            _ => '',
          };
          return RabbitAirRequestDto(
            json:
                '{"id":$requestId,"cmd":${name == 'time_sync' ? 9 : 4},"ts":$deviceTs$data}',
            requestId: requestId,
          );
        },
        networkReading: (entity, returned) {
          rabbitDecodes++;
          const boolFields = {
            'Power': 'power',
            'Ionizer': 'ionizer',
            'Child Lock': 'lock',
          };
          const optionFields = {'Mode': 'mode', 'Air Quality': 'quality'};
          final entity_ = rabbitEntities.firstWhere((e) => e.name == entity);
          final boolField = boolFields[entity];
          if (boolField != null) {
            final raw = returned[boolField];
            if (raw == null) return null;
            final on = raw == 'true';
            return NetworkReadingDto(
              kind: NetworkReadingKind.onOff,
              isOn: on,
              raw: on ? '1' : '0',
            );
          }
          final optionField = optionFields[entity];
          if (optionField != null) {
            final raw = returned[optionField];
            if (raw == null) return null;
            String? label;
            for (final option in entity_.options) {
              if (option.raw == raw) label = option.label;
            }
            if (label == null) {
              return NetworkReadingDto(
                kind: NetworkReadingKind.unknownOption,
                raw: raw,
              );
            }
            return NetworkReadingDto(
              kind: NetworkReadingKind.option,
              label: label,
              raw: raw,
            );
          }
          final field = switch (entity) {
            'Fan Speed' => 'speed',
            'Filter Life' => 'filter_life',
            'Wi-Fi RSSI' => 'rssi',
            _ => entity,
          };
          final raw = returned[field];
          if (raw == null) return null;
          return NetworkReadingDto(
            kind: NetworkReadingKind.number,
            number: double.parse(raw),
            raw: raw,
          );
        },
      );
      rabbitDecodes = 0;

      Future<List<Uint8List>> exchange(
        String host,
        int port,
        Uint8List datagram,
        Duration timeout,
      ) async {
        final plaintext = await rabbitCodec.rabbitAirDecryptDatagram(
          userKey: rabbitKey,
          datagram: datagram,
        );
        final decoded = jsonDecode(plaintext) as Map<String, Object?>;
        final id = decoded['id'];
        if (decoded['cmd'] == 9) {
          timeSyncs++;
          final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          return [
            Uint8List.fromList(
              await rabbitCodec.rabbitAirEncryptDatagram(
                userKey: rabbitKey,
                plaintext: '{"id":$id,"data":{"ts":$ts}}',
              ),
            ),
          ];
        }
        final data = decoded['data'];
        if (data is Map) purifierState.addAll(data.cast());
        final reply = jsonEncode({'id': id, 'data': purifierState});
        return [
          Uint8List.fromList(
            await rabbitCodec.rabbitAirEncryptDatagram(
              userKey: rabbitKey,
              plaintext: reply,
            ),
          ),
        ];
      }

      final store = InMemorySettingsStore();
      if (withKey) {
        await RabbitAirKeyStore(
          store,
        ).saveUserKey(rabbitDevice.hostname!, rabbitKey);
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(rabbitCodec),
            settingsStoreProvider.overrideWithValue(store),
            // A purifier serves no setup.xml — reaching for one is a bug.
            _noSoap('fetched a description for a purifier'),
            rabbitAirControlClientProvider.overrideWithValue(
              RabbitAirControlClient(rabbitCodec, exchange: exchange),
            ),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: rabbitDevice,
        controls: NetworkControls(specYaml: 'yaml', entities: rabbitEntities),
      );
    }

    testWidgets('asks for the user key when none is stored, then drives the '
        'device once it is', (tester) async {
      await pumpPurifier(tester, withKey: false);

      // No key: the entry card is the surface, and nothing was sent.
      expect(find.text('This purifier needs its user key'), findsOneWidget);
      expect(timeSyncs, 0);
      expect(find.byType(Switch), findsNothing);

      await tester.tap(find.text('Enter user key'));
      await tester.pumpAndSettle();
      expect(find.text('Rabbit Air user key'), findsOneWidget);

      // A malformed key is refused in the dialog, not stored.
      await tester.enterText(find.byType(TextField), 'not-a-key');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('32 hex characters'), findsWidgets);

      await tester.enterText(find.byType(TextField), rabbitKey);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // The key landed, the clock synced, and the first poll rendered.
      expect(find.text('This purifier needs its user key'), findsNothing);
      expect(timeSyncs, 1);
      expect(find.text('4320 min'), findsOneWidget);
      expect(find.text('-55 dBm'), findsOneWidget);
    });

    testWidgets('with a stored key, syncs once, polls get_state and renders', (
      tester,
    ) async {
      await pumpPurifier(tester);

      expect(timeSyncs, 1);
      expect(find.textContaining('Could not reach'), findsNothing);
      // The switch reflects the reported power, the select its option, the
      // number its speed, and the sensors their readings.
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      expect(find.text('Medium'), findsOneWidget); // Air Quality, labelled
      expect(find.text('4320 min'), findsOneWidget);
      expect(find.text('-55 dBm'), findsOneWidget);
      expect(find.text('3'), findsWidgets); // Fan Speed
      final manualChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Manual'),
      );
      expect(manualChip.selected, isTrue);
    });

    testWidgets('toggling power sends the encrypted write and re-polls', (
      tester,
    ) async {
      await pumpPurifier(tester);

      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();

      expect(
        rabbitCodec.renderNetworkRabbitAirCommandCalls.map(
          (c) => c.commandName,
        ),
        contains('turn_on'),
      );
      expect(purifierState['power'], isTrue);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
    });

    testWidgets('the mode select sends set_mode with the picked option', (
      tester,
    ) async {
      await pumpPurifier(tester);

      // The select card sits below the switches and sensors — scroll it into
      // view before tapping, or the tap misses the fold.
      final autoChip = find.widgetWithText(ChoiceChip, 'Auto');
      await tester.ensureVisible(autoChip);
      await tester.pumpAndSettle();
      await tester.tap(autoChip);
      await tester.pumpAndSettle();

      final call = rabbitCodec.renderNetworkRabbitAirCommandCalls.firstWhere(
        (c) => c.commandName == 'set_mode',
      );
      expect(call.values, {'mode': '0'});
      expect(purifierState['mode'], 0);
    });

    testWidgets('Refresh drives the panel instead of replacing it', (
      tester,
    ) async {
      // R-097. Refresh flipped the SCREEN into its loading state, which swaps
      // the panel out for a spinner on the very next frame — destroying the
      // State whose refresh was in flight, and building a fresh one
      // afterwards that starts the key lookup and the clock sync over. The
      // panel owns the conversation; Refresh forwards to it.
      await pumpPurifier(tester);
      final before = tester.state(find.byType(RabbitAirControlsPanel));
      expect(find.text('4320 min'), findsOneWidget);

      await tester.tap(find.byTooltip('Refresh'));
      await tester.pump();
      // No screen-level spinner in place of the controls mid-refresh.
      expect(find.text('Asking the device...'), findsNothing);
      await tester.pumpAndSettle();

      expect(
        tester.state(find.byType(RabbitAirControlsPanel)),
        same(before),
        reason: 'the refresh must not throw away what it is refreshing',
      );
      expect(find.text('4320 min'), findsOneWidget);
    });

    testWidgets('the screen runs no background poll of its own', (
      tester,
    ) async {
      // R-097. The screen started its 4 s state poll for a purifier too, and
      // that poll cannot make the encrypted exchange — it found no UPnP
      // description, logged, and then re-decoded every entity and rebuilt the
      // whole screen. Four times a minute, for as long as the screen was
      // open, and never a changed reading.
      await pumpPurifier(tester);
      final decodesAfterLoad = rabbitDecodes;
      expect(decodesAfterLoad, greaterThan(0));

      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(
        rabbitDecodes,
        decodesAfterLoad,
        reason:
            'the panel polls on its own terms; the screen has nothing '
            'to poll',
      );
    });
  });

  group('cover, fan and number parity', () {
    // A garage-door-shaped cover, a fan, and a bounded number, all over the
    // SOAP harness: the card layer does not care which transport carries a
    // send, and the virtual Crock-Pot acks anything.
    const utilityEntities = [
      NetworkEntityDto(
        isInstanced: false,
        name: 'Garage Door',
        platform: 'cover',
        deviceClass: 'garage',
        stateCommand: 'GetCrockpotState',
        valueField: 'mode',
        options: [],
        actions: [
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'open_cover',
            transport: 'soap',
            commandName: 'door_open',
            userParams: [],
            readBack: [],
          ),
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'close_cover',
            transport: 'soap',
            commandName: 'door_close',
            userParams: [],
            readBack: [],
          ),
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'stop_cover',
            transport: 'soap',
            commandName: 'door_stop',
            userParams: [],
            readBack: [],
          ),
        ],
      ),
      NetworkEntityDto(
        isInstanced: false,
        name: 'Fan',
        platform: 'fan',
        stateCommand: 'GetCrockpotState',
        valueField: 'mode',
        options: [],
        actions: [
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'turn_on',
            transport: 'soap',
            commandName: 'fan_on',
            userParams: [],
            readBack: [],
          ),
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'turn_off',
            transport: 'soap',
            commandName: 'fan_off',
            userParams: [],
            readBack: [],
          ),
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'set_percentage',
            transport: 'soap',
            commandName: 'fan_speed',
            userParams: ['value'],
            min: 0,
            max: 100,
            readBack: [],
          ),
        ],
      ),
      NetworkEntityDto(
        isInstanced: false,
        name: 'Target Speed',
        platform: 'number',
        unit: 'km/h',
        stateCommand: 'GetCrockpotState',
        valueField: 'time',
        setpointMin: 0,
        setpointMax: 6,
        setpointStep: 0.1,
        options: [],
        actions: [
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'set_value',
            transport: 'soap',
            commandName: 'set_speed',
            userParams: ['speed'],
            readBack: [],
          ),
        ],
      ),
    ];

    NetworkReadingDto? readUtility(String entity, Map<String, String> ret) =>
        switch (entity) {
          'Fan' => NetworkReadingDto(
            kind: NetworkReadingKind.onOff,
            isOn: ret['mode'] != '0',
            raw: ret['mode'] ?? '0',
          ),
          'Target Speed' => NetworkReadingDto(
            kind: NetworkReadingKind.number,
            number: double.tryParse(ret['time'] ?? ''),
            raw: ret['time'] ?? '',
          ),
          _ => null,
        };

    Future<void> pumpUtility(
      WidgetTester tester, {
      List<NetworkEntityDto> entities = utilityEntities,
      List<String> hiddenNames = const [],
      List<NetworkActionDto> extraActions = const [],
      NetworkReadingDto? Function(String, Map<String, String>)? reading,
      List<NetworkRoleReadingDto> Function(String, Map<String, String>)? roles,
      MockClient? device,
    }) async {
      posts = [];
      codec = FakeSpecCodec(
        networkEntities: (_) => entities,
        networkHiddenNames: hiddenNames,
        networkReading: reading ?? readUtility,
        networkRoleReadings: roles,
      );
      codec.networkRequest = (name, values) => SoapRequestDto(
        service: 'urn:Belkin:service:basicevent:1',
        action: name,
        soapAction: '"urn:Belkin:service:basicevent:1#$name"',
        path: null,
        body: name == 'GetCrockpotState' ? '<get/>' : '<set/>',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            soapControlClientProvider.overrideWithValue(
              SoapControlClient(httpClient: device ?? cooker(mode: 1, time: 3)),
            ),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: _cookerDevice,
        controls: NetworkControls(
          specYaml: 'yaml',
          entities: entities,
          hiddenNames: hiddenNames,
          extraActions: extraActions,
        ),
      );
    }

    /// The unbounded 'Target Speed' number entity, reading [number]: the
    /// entry dialog is its only control, pre-filled from that reading.
    Future<void> pumpNumberReading(WidgetTester tester, double number) =>
        pumpUtility(
          tester,
          entities: utilityEntities
              .where((e) => e.platform == 'number')
              .map(
                (e) => NetworkEntityDto(
                  isInstanced: e.isInstanced,
                  name: e.name,
                  platform: e.platform,
                  unit: e.unit,
                  stateCommand: e.stateCommand,
                  valueField: e.valueField,
                  options: e.options,
                  actions: e.actions,
                ),
              )
              .toList(),
          reading: (entity, ret) => entity == 'Target Speed'
              ? NetworkReadingDto(
                  kind: NetworkReadingKind.number,
                  number: number,
                  raw: '$number',
                )
              : null,
        );

    const resume = NetworkActionDto(
      role: 'resume',
      commandName: 'resume_charging',
      transport: 'http',
      userParams: [],
      readBack: [],
      credentials: [],
      instanceParams: [],
      confirm: 'This can start charging now. Continue?',
    );

    testWidgets('commands nothing binds are under More commands', (
      tester,
    ) async {
      await pumpUtility(tester, extraActions: const [resume]);
      await tester.ensureVisible(find.text('More commands (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Resume'), findsNothing);
      await tester.tap(find.text('More commands (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('cannot show whether'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('alone they are open, and a declined Resume sends nothing', (
      tester,
    ) async {
      await pumpUtility(
        tester,
        entities: const [],
        extraActions: const [resume],
      );
      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      expect(find.text(resume.confirm!), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(codec.renderNetworkHttpCommandCalls, isEmpty);

      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();
      expect(
        codec.renderNetworkHttpCommandCalls.single.commandName,
        'resume_charging',
      );
    });

    testWidgets('a cover renders its three motions and sends open', (
      tester,
    ) async {
      await pumpUtility(
        tester,
        entities: utilityEntities.where((e) => e.platform == 'cover').toList(),
      );

      expect(find.widgetWithText(OutlinedButton, 'Open'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Stop'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Close'), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Open'));
      await tester.pumpAndSettle();
      // A garage door asks first: nothing has gone out yet.
      expect(codec.renderNetworkCommandCalls, isEmpty);
      await _confirm(tester, 'Open');
      expect(
        codec.renderNetworkCommandCalls.map((c) => c.commandName),
        contains('door_open'),
      );
    });

    testWidgets('a fan renders power and a percentage slider that sends', (
      tester,
    ) async {
      await pumpUtility(
        tester,
        entities: utilityEntities.where((e) => e.platform == 'fan').toList(),
      );

      // Power reads on (mode 1); the slider is live.
      final toggle = tester.widget<Switch>(find.byType(Switch));
      expect(toggle.value, isTrue);
      await tester.drag(find.byType(Slider), const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(
        codec.renderNetworkCommandCalls.map((c) => c.commandName),
        contains('fan_speed'),
      );
    });

    testWidgets('an unbounded number keeps a decimal and offers a signed pad', (
      tester,
    ) async {
      // The dialog is the only path for a number entity with no range. Its
      // keypad has to be able to type a minus and a decimal (iOS's plain
      // number pad has neither), and what was typed has to be what is sent:
      // 21.5 used to go out as '22'.
      final unbounded = utilityEntities
          .where((e) => e.platform == 'number')
          .map(
            (e) => NetworkEntityDto(
              isInstanced: e.isInstanced,
              name: e.name,
              platform: e.platform,
              unit: e.unit,
              stateCommand: e.stateCommand,
              valueField: e.valueField,
              options: e.options,
              actions: e.actions,
            ),
          )
          .toList();
      await pumpUtility(tester, entities: unbounded);

      expect(find.byType(Slider), findsNothing);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(
        field.keyboardType,
        const TextInputType.numberWithOptions(signed: true, decimal: true),
      );

      await tester.enterText(find.byType(TextField), '21.5');
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      final call = codec.renderNetworkCommandCalls.lastWhere(
        (c) => c.commandName == 'set_speed',
      );
      expect(call.values['speed'], '21.5');
    });

    // The dialog pre-filled the reading rounded to a whole number, so a
    // Send with no edit moved a 21.5 setpoint to 22 (and a one-decimal
    // formatter would still move 21.25 to 21.3). The helper text rounded
    // the bounds too: 0.5-1.5 read "Between 1 and 2".
    testWidgets('an unedited number entry sends the reading unrounded', (
      tester,
    ) async {
      final unbounded = utilityEntities
          .where((e) => e.platform == 'number')
          .map(
            (e) => NetworkEntityDto(
              isInstanced: e.isInstanced,
              name: e.name,
              platform: e.platform,
              unit: e.unit,
              stateCommand: e.stateCommand,
              valueField: e.valueField,
              setpointMin: 0.5,
              options: e.options,
              actions: e.actions,
            ),
          )
          .toList();
      await pumpUtility(
        tester,
        entities: unbounded,
        reading: (entity, ret) => entity == 'Target Speed'
            ? const NetworkReadingDto(
                kind: NetworkReadingKind.number,
                number: 21.25,
                raw: '21.25',
              )
            : null,
      );

      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '21.25',
      );
      expect(find.text('At least 0.5'), findsOneWidget);

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      final call = codec.renderNetworkCommandCalls.lastWhere(
        (c) => c.commandName == 'set_speed',
      );
      expect(call.values['speed'], '21.25');
    });

    // Network readings are not rounded in Rust (SOAP multiplies by the
    // value scale), so the pre-fill must be the shortest text that parses
    // back to the SAME double: clean where the double allows ('21.3' for
    // 0.1 * 213), whole numbers without '.0', and exact otherwise, since
    // Send-without-edit has to send the current value and nothing else.
    for (final (label, reading, text) in <(String, double, String)>[
      ('a computed 21.3', 0.1 * 213, '21.3'),
      ('a whole number', 22.0, '22'),
      ('a scaled value', 2133 * 0.01, (2133 * 0.01).toString()),
      // round() clamps to int64 on the VM: this pre-filled and sent
      // '9223372036854775807' for a reading of 1e20.
      ('a whole number past int64', 1e20, 1e20.toString()),
      // Past 2^53 but inside int64 round() is still exact: a 2^53 cutoff
      // sent this as '1152921504606847000.0', decimal text for a whole
      // value.
      (
        'a whole number past 2^53',
        1152921504606846976.0,
        '1152921504606846976',
      ),
    ]) {
      testWidgets('the entry pre-fills $label so it round-trips', (
        tester,
      ) async {
        await pumpNumberReading(tester, reading);
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        final shown = tester
            .widget<TextField>(find.byType(TextField))
            .controller
            ?.text;
        expect(shown, text);
        expect(double.parse(shown!), reading);

        await tester.tap(find.text('Send'));
        await tester.pumpAndSettle();
        final call = codec.renderNetworkCommandCalls.lastWhere(
          (c) => c.commandName == 'set_speed',
        );
        expect(call.values['speed'], text);
      });
    }

    // Rust's f64 parse accepts "inf": a device reporting it made the card's
    // label call Infinity.round(), which throws mid-build, so the whole
    // screen became an error page (and the pre-fill threw the same way).
    testWidgets('an infinite reading renders and opens an empty entry', (
      tester,
    ) async {
      await pumpNumberReading(tester, double.infinity);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Infinity'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '',
      );
    });

    // "Infinity" and "NaN" both parse, NaN passes every bound comparison,
    // and formatting either for the wire threw in the send path.
    for (final typed in ['Infinity', 'NaN']) {
      testWidgets('typing $typed is refused, not sent', (tester) async {
        await pumpNumberReading(tester, 21.0);
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), typed);
        await tester.tap(find.text('Send'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          codec.renderNetworkCommandCalls.where(
            (c) => c.commandName == 'set_speed',
          ),
          isEmpty,
        );
        expect(find.text('Enter a number.'), findsOneWidget);
      });
    }

    // An iOS decimal pad in de/fr/es/it/pt/nl locales has a comma key and no
    // period, so a comma is the only way such a user can type a fraction.
    testWidgets('a value typed with a decimal comma is sent as a number', (
      tester,
    ) async {
      // The comma is a decimal point only where the locale writes one.
      tester.platformDispatcher.localeTestValue = const Locale('de', 'DE');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await pumpNumberReading(tester, 21.0);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '21,5');
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      final call = codec.renderNetworkCommandCalls.lastWhere(
        (c) => c.commandName == 'set_speed',
      );
      expect(call.values['speed'], '21.5');
    });

    // The cover's position slider drew only the live reading and its
    // onChanged did nothing, so the thumb sat still under the finger and the
    // door was sent to a position the user never saw.
    testWidgets('a cover position slider follows the finger while dragged', (
      tester,
    ) async {
      final cover = utilityEntities.firstWhere((e) => e.platform == 'cover');
      final withPosition = NetworkEntityDto(
        isInstanced: cover.isInstanced,
        name: cover.name,
        platform: cover.platform,
        deviceClass: cover.deviceClass,
        stateCommand: cover.stateCommand,
        valueField: cover.valueField,
        options: cover.options,
        actions: [
          ...cover.actions,
          const NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'set_cover_position',
            transport: 'soap',
            commandName: 'door_position',
            userParams: ['position'],
            min: 0,
            max: 100,
            readBack: [],
          ),
        ],
      );
      await pumpUtility(
        tester,
        entities: [withPosition],
        reading: (entity, ret) => const NetworkReadingDto(
          kind: NetworkReadingKind.number,
          number: 20,
          raw: '20',
        ),
      );

      final slider = find.byType(Slider);
      expect(tester.widget<Slider>(slider).value, 20);
      final gesture = await tester.startGesture(tester.getCenter(slider));
      await tester.pump();
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      final held = tester.widget<Slider>(slider).value;
      expect(held, isNot(20), reason: 'the thumb must move with the drag');
      await gesture.up();
      await tester.pumpAndSettle();
      await _confirm(tester, 'Move');

      final call = codec.renderNetworkCommandCalls.lastWhere(
        (c) => c.commandName == 'door_position',
      );
      expect(double.parse(call.values['position']!), closeTo(held, 1e-9));
    });

    // A refused position goes back to the last reading; a timed-out one may
    // have reached the door, so the slider keeps what was sent.
    for (final (label, error, rollsBack) in [
      ('refused', StateError('refused'), true),
      ('timed out', const ControlTimeoutException(), false),
    ]) {
      testWidgets(
        'a $label position ${rollsBack ? 'puts the cover slider back' : 'keeps the slider where it was sent'}',
        (tester) async {
          final cover = utilityEntities.firstWhere(
            (e) => e.platform == 'cover',
          );
          final withPosition = NetworkEntityDto(
            isInstanced: cover.isInstanced,
            name: cover.name,
            platform: cover.platform,
            deviceClass: cover.deviceClass,
            stateCommand: cover.stateCommand,
            valueField: cover.valueField,
            options: cover.options,
            actions: [
              ...cover.actions,
              const NetworkActionDto(
                credentials: [],
                instanceParams: [],
                role: 'set_cover_position',
                transport: 'soap',
                commandName: 'door_position',
                userParams: ['position'],
                min: 0,
                max: 100,
                readBack: [],
              ),
            ],
          );
          await pumpUtility(
            tester,
            entities: [withPosition],
            reading: (entity, ret) => const NetworkReadingDto(
              kind: NetworkReadingKind.number,
              number: 20,
              raw: '20',
            ),
          );
          final render = codec.networkRequest!;
          codec.networkRequest = (name, values) =>
              name == 'door_position' ? throw error : render(name, values);

          final slider = find.byType(Slider);
          final gesture = await tester.startGesture(tester.getCenter(slider));
          await tester.pump();
          await gesture.moveBy(const Offset(40, 0));
          await tester.pump();
          final sent = tester.widget<Slider>(slider).value;
          await gesture.up();
          await tester.pumpAndSettle();
          await _confirm(tester, 'Move');

          expect(
            codec.renderNetworkCommandCalls.where(
              (c) => c.commandName == 'door_position',
            ),
            isNotEmpty,
          );
          expect(tester.widget<Slider>(slider).value, rollsBack ? 20 : sent);
        },
      );
    }

    // ---- A door that lets people in asks before it moves.

    NetworkEntityDto coverWithPosition({String? deviceClass = 'garage'}) {
      final cover = utilityEntities.firstWhere((e) => e.platform == 'cover');
      return NetworkEntityDto(
        isInstanced: cover.isInstanced,
        name: cover.name,
        platform: cover.platform,
        deviceClass: deviceClass,
        stateCommand: cover.stateCommand,
        valueField: cover.valueField,
        options: cover.options,
        actions: [
          ...cover.actions,
          const NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'set_cover_position',
            transport: 'soap',
            commandName: 'door_position',
            userParams: ['position'],
            min: 0,
            max: 100,
            readBack: [],
          ),
        ],
      );
    }

    NetworkReadingDto at20(String entity, Map<String, String> ret) =>
        const NetworkReadingDto(
          kind: NetworkReadingKind.number,
          number: 20,
          raw: '20',
        );

    Iterable<String> doorCommands() => codec.renderNetworkCommandCalls
        .map((c) => c.commandName)
        .where((name) => name.startsWith('door_'));

    // Old code: Open and Close went to the motor on one tap, though a BLE
    // lock beside it in the same app asked first.
    for (final (label, command) in [
      ('Open', 'door_open'),
      ('Close', 'door_close'),
    ]) {
      testWidgets(
        'a garage door asks before $label, and Cancel sends nothing',
        (tester) async {
          await pumpUtility(tester, entities: [coverWithPosition()]);

          await tester.tap(find.widgetWithText(OutlinedButton, label));
          await tester.pumpAndSettle();
          expect(find.text('$label Garage Door?'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(doorCommands(), isEmpty);

          await tester.tap(find.widgetWithText(OutlinedButton, label));
          await tester.pumpAndSettle();
          await _confirm(tester, label);
          expect(doorCommands(), [command]);
        },
      );
    }

    testWidgets('Stop never asks: it is the one needed in a hurry', (
      tester,
    ) async {
      await pumpUtility(tester, entities: [coverWithPosition()]);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Stop'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(doorCommands(), ['door_stop']);
    });

    testWidgets('a blind opens on one tap: only a way in asks', (tester) async {
      await pumpUtility(
        tester,
        entities: [coverWithPosition(deviceClass: 'blind')],
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Open'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(doorCommands(), ['door_open']);
    });

    testWidgets('a declined garage position goes back and sends nothing', (
      tester,
    ) async {
      await pumpUtility(tester, entities: [coverWithPosition()], reading: at20);
      // Old code: a bare track, no number anywhere.
      expect(find.text('Position: 20% open'), findsOneWidget);

      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!(70);
      slider.onChangeEnd!(70);
      await tester.pumpAndSettle();
      expect(find.text('Move Garage Door to 70% open?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(doorCommands(), isEmpty);
      expect(tester.widget<Slider>(find.byType(Slider)).value, 20);
      expect(find.text('Position: 20% open'), findsOneWidget);
    });

    testWidgets('a 0..1 position reads as a percentage', (tester) async {
      final door = coverWithPosition();
      await pumpUtility(
        tester,
        entities: [
          NetworkEntityDto(
            isInstanced: door.isInstanced,
            name: door.name,
            platform: door.platform,
            deviceClass: door.deviceClass,
            stateCommand: door.stateCommand,
            valueField: door.valueField,
            options: door.options,
            actions: [
              for (final a in door.actions)
                if (a.role != 'set_cover_position') a,
              const NetworkActionDto(
                credentials: [],
                instanceParams: [],
                role: 'set_cover_position',
                transport: 'soap',
                commandName: 'door_position',
                userParams: ['position'],
                min: 0,
                max: 1,
                readBack: [],
              ),
            ],
          ),
        ],
        reading: (_, _) => const NetworkReadingDto(
          kind: NetworkReadingKind.number,
          number: 0.25,
          raw: '0.25',
        ),
      );
      expect(find.text('Position: 25% open'), findsOneWidget);
    });

    // ---- A switch nobody has heard from claims no position.

    const plug = NetworkEntityDto(
      isInstanced: false,
      name: 'Plug',
      platform: 'switch',
      stateCommand: 'GetCrockpotState',
      valueField: 'mode',
      options: [],
      actions: [
        NetworkActionDto(
          credentials: [],
          instanceParams: [],
          role: 'turn_on',
          transport: 'soap',
          commandName: 'plug_on',
          userParams: [],
          readBack: [],
        ),
        NetworkActionDto(
          credentials: [],
          instanceParams: [],
          role: 'turn_off',
          transport: 'soap',
          commandName: 'plug_off',
          userParams: [],
          readBack: [],
        ),
      ],
    );

    /// On is drawn left of Off, wherever the pair appears.
    void expectOnThenOff(WidgetTester tester) {
      final on = find.widgetWithText(FilledButton, 'On');
      final off = find.widgetWithText(OutlinedButton, 'Off');
      expect(on, findsOneWidget);
      expect(off, findsOneWidget);
      expect(tester.getCenter(on).dx, lessThan(tester.getCenter(off).dx));
    }

    // Old code: `Switch(value: isOn ?? false)` — a plug that is on, drawn
    // Off because its reading had not arrived.
    testWidgets('a switch with no reading offers On and Off, not a toggle', (
      tester,
    ) async {
      await pumpUtility(tester, entities: [plug], reading: (_, _) => null);

      expect(find.byType(Switch), findsNothing);
      expect(find.text('State unknown'), findsOneWidget);
      expectOnThenOff(tester);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Off'));
      await tester.pumpAndSettle();
      expect(
        codec.renderNetworkCommandCalls.map((c) => c.commandName),
        contains('plug_off'),
      );
    });

    testWidgets('a fan with no reading does the same, and says so', (
      tester,
    ) async {
      await pumpUtility(
        tester,
        entities: utilityEntities.where((e) => e.platform == 'fan').toList(),
        reading: (_, _) => null,
      );

      expect(find.byType(Switch), findsNothing);
      expect(find.text('State unknown'), findsOneWidget);
      expectOnThenOff(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'On'));
      await tester.pumpAndSettle();
      expect(
        codec.renderNetworkCommandCalls.map((c) => c.commandName),
        contains('fan_on'),
      );
    });

    testWidgets('a stateless switch puts On before Off too', (tester) async {
      await pumpUtility(
        tester,
        entities: [
          NetworkEntityDto(
            isInstanced: plug.isInstanced,
            name: plug.name,
            platform: plug.platform,
            stateCommand: '',
            options: plug.options,
            actions: plug.actions,
          ),
        ],
      );
      expect(find.text("Doesn't report its state"), findsOneWidget);
      expectOnThenOff(tester);
    });

    testWidgets('a stateless switch shows what was last sent, as sent', (
      tester,
    ) async {
      // Fails before `_lastSentOn`: a switch that reports nothing kept the
      // same two buttons and the same caption after every tap, so nothing
      // on the card said the command had been taken.
      final stateless = NetworkEntityDto(
        isInstanced: plug.isInstanced,
        name: plug.name,
        platform: plug.platform,
        stateCommand: '',
        options: plug.options,
        actions: plug.actions,
      );
      var refuse = false;
      await pumpUtility(
        tester,
        entities: [stateless],
        device: MockClient((request) async {
          if (request.url.path == '/setup.xml') {
            return http.Response(_setupXml, 200);
          }
          return refuse
              ? http.Response('no', 500)
              : http.Response(_ackResponse, 200);
        }),
      );
      expect(find.byType(Switch), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'On'));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('On (sent)'), findsOneWidget);
      expect(find.text("Doesn't report its state"), findsNothing);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text('Off (sent)'), findsOneWidget);

      // A send that fails leaves the position unknown again.
      refuse = true;
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Off (sent)'), findsNothing);
      expect(find.text("Doesn't report its state"), findsOneWidget);
      expectOnThenOff(tester);
    });

    // ---- What a screen reader hears.

    Semantics sliderSemantics(WidgetTester tester) => tester.widget<Semantics>(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.slider == true,
      ),
    );

    testWidgets('a switch is named, and card titles are headings', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpUtility(
        tester,
        entities: [plug, ...utilityEntities],
        reading: (entity, ret) => entity == 'Plug'
            ? const NetworkReadingDto(
                kind: NetworkReadingKind.onOff,
                isOn: true,
                raw: '1',
              )
            : readUtility(entity, ret),
      );

      // Old code: a bare Switch — "switch, on", with nothing saying of what.
      final plugSwitch = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Plug',
      );
      expect(
        tester.getSemantics(plugSwitch),
        isSemantics(label: 'Plug', hasToggledState: true, isToggled: true),
      );
      expect(
        tester.getSemantics(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == 'Fan',
          ),
        ),
        isSemantics(label: 'Fan', hasToggledState: true, isToggled: true),
      );
      for (final title in ['Plug', 'Garage Door', 'Fan', 'Target Speed']) {
        expect(
          tester.getSemantics(find.text(title)),
          isSemantics(label: title, isHeader: true),
          reason: title,
        );
      }
      handle.dispose();
    });

    testWidgets('unknown-state buttons say what they turn on', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpUtility(tester, entities: [plug], reading: (_, _) => null);
      expect(find.bySemanticsLabel('Turn on Plug'), findsOneWidget);
      expect(find.bySemanticsLabel('Turn off Plug'), findsOneWidget);
      handle.dispose();
    });

    // Old code: nothing was said. The error line is at the top of the list
    // and the focus is on the control that was just used.
    testWidgets('a refused command is announced, once', (tester) async {
      final said = captureAnnouncements(tester);
      await pumpUtility(tester, entities: [coverWithPosition()]);
      expect(said, isEmpty, reason: 'a clean load says nothing');

      final render = codec.networkRequest!;
      codec.networkRequest = (name, values) => name == 'door_stop'
          ? throw StateError('refused')
          : render(name, values);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Stop'));
      await tester.pumpAndSettle();

      expect(said, hasLength(1));
      expect(find.text(said.single), findsOneWidget);
    });

    testWidgets('a value the device cannot take is announced with its range', (
      tester,
    ) async {
      final said = captureAnnouncements(tester);
      final speed = utilityEntities.firstWhere((e) => e.platform == 'number');
      await pumpUtility(
        tester,
        entities: [
          NetworkEntityDto(
            isInstanced: speed.isInstanced,
            name: speed.name,
            platform: speed.platform,
            unit: speed.unit,
            stateCommand: speed.stateCommand,
            valueField: speed.valueField,
            setpointMin: 0.5,
            options: speed.options,
            actions: speed.actions,
          ),
        ],
      );
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '0.2');
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();

      // Beside what was typed, which is still there to be put right.
      const message = 'At least 0.5.';
      expect(find.text(message), findsOneWidget);
      expect(find.widgetWithText(TextField, '0.2'), findsOneWidget);
      expect(said, [message]);
      expect(
        codec.renderNetworkCommandCalls.where(
          (c) => c.commandName == 'set_speed',
        ),
        isEmpty,
      );
    });

    // Old code: one swipe moved one division, so 0..6 by 0.1 was sixty
    // swipes end to end and each one a write to the device.
    testWidgets('a screen-reader swipe moves a fine slider a tenth of its '
        'range, in one write', (tester) async {
      await pumpUtility(
        tester,
        entities: utilityEntities.where((e) => e.platform == 'number').toList(),
      );
      final semantics = sliderSemantics(tester).properties;
      expect(semantics.value, 'Target Speed 3 km/h');
      expect(semantics.increasedValue, 'Target Speed 3.6 km/h');
      expect(semantics.decreasedValue, 'Target Speed 2.4 km/h');

      semantics.onIncrease!();
      await tester.pumpAndSettle();
      final sent = codec.renderNetworkCommandCalls
          .where((c) => c.commandName == 'set_speed')
          .toList();
      expect(sent, hasLength(1));
      expect(sent.single.values['speed'], '3.6');
    });

    testWidgets('a fan speaks its speed with its unit', (tester) async {
      await pumpUtility(
        tester,
        entities: utilityEntities.where((e) => e.platform == 'fan').toList(),
      );
      final fan = sliderSemantics(tester).properties;
      expect(fan.value, 'Fan speed 0%');
      expect(fan.increasedValue, 'Fan speed 10%');
      expect(fan.onDecrease, isNull, reason: 'already at the bottom');
    });

    testWidgets('a garage door speaks its position, and one swipe is one '
        'question', (tester) async {
      await pumpUtility(tester, entities: [coverWithPosition()], reading: at20);
      final door = sliderSemantics(tester).properties;
      expect(door.value, 'Garage Door position 20% open');
      expect(door.increasedValue, 'Garage Door position 30% open');
      door.onIncrease!();
      await tester.pumpAndSettle();
      expect(find.text('Move Garage Door to 30% open?'), findsOneWidget);
      await _confirm(tester, 'Move');
      expect(
        codec.renderNetworkCommandCalls
            .lastWhere((c) => c.commandName == 'door_position')
            .values['position'],
        '30',
      );
    });

    // ---- An on/off sensor is worded by what it senses.

    /// A binary sensor of [deviceClass], beside the fan: the harness polls
    /// over the transport its actions name, and a sensor has none.
    List<NetworkEntityDto> sensed(String deviceClass) => [
      NetworkEntityDto(
        isInstanced: false,
        name: 'Sensor',
        platform: 'binary_sensor',
        deviceClass: deviceClass,
        stateCommand: 'GetCrockpotState',
        valueField: 'mode',
        options: const [],
        actions: const [],
      ),
      ...utilityEntities.where((e) => e.platform == 'fan'),
    ];

    NetworkReadingDto? Function(String, Map<String, String>) onOff(
      bool? isOn,
    ) =>
        (entity, _) => entity == 'Sensor'
        ? NetworkReadingDto(
            kind: NetworkReadingKind.onOff,
            isOn: isOn,
            raw: '$isOn',
          )
        : null;

    /// Within the sensor's own card — the fan beside it has an On button.
    Finder inSensorCard(Finder matching) => find.descendant(
      of: find.ancestor(of: find.text('Sensor'), matching: find.byType(Card)),
      matching: matching,
    );

    /// The sensor card's warning mark: the triangle, in the error colour. (A
    /// carbon-monoxide sensor's ordinary icon is a triangle too; it is the
    /// colour that says something is wrong now.)
    Finder alarmIcon(WidgetTester tester) {
      final error = Theme.of(
        tester.element(find.text('Sensor')),
      ).colorScheme.error;
      return inSensorCard(
        find.byWidgetPredicate(
          (w) =>
              w is Icon &&
              w.icon == Icons.warning_amber_rounded &&
              w.color == error,
        ),
      );
    }

    // Old code: every one of these read 'On', a gas alarm included.
    for (final (deviceClass, on, off, alarm) in [
      ('gas', 'Detected', 'Clear', true),
      ('carbon_monoxide', 'Detected', 'Clear', true),
      ('smoke', 'Detected', 'Clear', true),
      ('moisture', 'Wet', 'Dry', true),
      ('safety', 'Unsafe', 'Safe', true),
      ('problem', 'Problem', 'OK', true),
      ('battery', 'Low', 'Normal', true),
      ('door', 'Open', 'Closed', false),
      ('window', 'Open', 'Closed', false),
      ('motion', 'Detected', 'Clear', false),
      ('occupancy', 'Detected', 'Clear', false),
    ]) {
      testWidgets('a $deviceClass sensor reads $on / $off'
          '${alarm ? ', as a warning when on' : ''}', (tester) async {
        await pumpUtility(
          tester,
          entities: sensed(deviceClass),
          reading: onOff(true),
        );
        expect(inSensorCard(find.text(on)), findsOneWidget);
        expect(inSensorCard(find.text('On')), findsNothing);
        expect(alarmIcon(tester), alarm ? findsOneWidget : findsNothing);
        final error = Theme.of(
          tester.element(find.text('Sensor')),
        ).colorScheme.error;
        expect(
          tester.widget<Text>(inSensorCard(find.text(on))).style?.color ==
              error,
          alarm,
          reason: 'only an alarm is drawn in the error colour',
        );
        expect(find.byIcon(Icons.check_circle), findsNothing);
      });

      testWidgets('a $deviceClass sensor that is off reads $off, calmly', (
        tester,
      ) async {
        await pumpUtility(
          tester,
          entities: sensed(deviceClass),
          reading: onOff(false),
        );
        expect(inSensorCard(find.text(off)), findsOneWidget);
        expect(alarmIcon(tester), findsNothing);
      });
    }

    // Old code: `isOn ?? false` — an all-clear nobody gave.
    testWidgets('a sensor with no verdict reads Unknown, not Clear', (
      tester,
    ) async {
      await pumpUtility(tester, entities: sensed('gas'), reading: onOff(null));
      expect(inSensorCard(find.text('Unknown')), findsOneWidget);
      expect(find.text('Clear'), findsNothing);
      expect(inSensorCard(find.text('Off')), findsNothing);
      expect(alarmIcon(tester), findsNothing);
    });

    testWidgets('a bounded number renders a slider, not the edit dialog', (
      tester,
    ) async {
      await pumpUtility(
        tester,
        entities: utilityEntities.where((e) => e.platform == 'number').toList(),
      );

      expect(find.byType(Slider), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      await tester.drag(find.byType(Slider), const Offset(120, 0));
      await tester.pumpAndSettle();
      final call = codec.renderNetworkCommandCalls.lastWhere(
        (c) => c.commandName == 'set_speed',
      );
      expect(double.parse(call.values['speed']!), inInclusiveRange(0, 6));
    });

    // Flutter's Slider reports stop k of n as `k / n * (max - min) + min`,
    // which binary floating point does not always land exactly: stop 23 of
    // OpenEVSE's 6..48 A charge limit is 29.000000000000004, and stop 29 of
    // a SoundTouch's 0..100 volume is 28.999999999999996. Both went out as
    // "29.0", which Rust's integer parameters refuse ("declared integer, and
    // this is not an integer") — the send failed and the slider rolled back.
    // The fake codec takes any string, so the assertion is the exact text.
    for (final (label, min, max, step, stop, sent) in [
      ('a 6..48 A charge limit', 6.0, 48.0, 1.0, 23, '29'),
      ('a 0..100 volume', 0.0, 100.0, 1.0, 29, '29'),
      ('a 0..100 volume', 0.0, 100.0, 1.0, 57, '57'),
      ('a -80..18 dB half-step volume', -80.0, 18.0, 0.5, 187, '13.5'),
    ]) {
      testWidgets('$label sends stop $stop as "$sent"', (tester) async {
        final entity = NetworkEntityDto(
          isInstanced: false,
          name: 'Setpoint',
          platform: 'number',
          stateCommand: 'GetCrockpotState',
          valueField: 'time',
          setpointMin: min,
          setpointMax: max,
          setpointStep: step,
          options: const [],
          actions: const [
            NetworkActionDto(
              credentials: [],
              instanceParams: [],
              role: 'set_value',
              transport: 'soap',
              commandName: 'set_point',
              userParams: ['value'],
              readBack: [],
            ),
          ],
        );
        await pumpUtility(tester, entities: [entity], reading: (_, _) => null);

        final slider = tester.widget<Slider>(find.byType(Slider));
        final divisions = ((max - min) / step).round();
        expect(slider.divisions, divisions);
        // The value Slider itself hands its callbacks for that stop.
        final released = stop / divisions * (max - min) + min;
        slider.onChanged!(released);
        slider.onChangeEnd!(released);
        await tester.pumpAndSettle();

        final call = codec.renderNetworkCommandCalls.lastWhere(
          (c) => c.commandName == 'set_point',
        );
        expect(call.values['value'], sent);
      });
    }

    testWidgets('Fahrenheit changes what is read, not what is sent', (
      tester,
    ) async {
      NetworkEntityDto entity(String name, String platform) => NetworkEntityDto(
        isInstanced: false,
        name: name,
        platform: platform,
        deviceClass: 'temperature',
        unit: 'C',
        stateCommand: 'GetCrockpotState',
        valueField: 'time',
        setpointMin: platform == 'sensor' ? null : 5,
        setpointMax: platform == 'sensor' ? null : 30,
        setpointStep: platform == 'sensor' ? null : 0.5,
        options: const [],
        actions: [
          if (platform != 'sensor')
            const NetworkActionDto(
              credentials: [],
              instanceParams: [],
              role: 'set_value',
              transport: 'soap',
              commandName: 'set_point',
              userParams: ['value'],
              readBack: [],
            ),
        ],
      );
      await pumpUtility(
        tester,
        entities: [entity('Room', 'sensor'), entity('Target', 'number')],
        reading: (_, _) => const NetworkReadingDto(
          kind: NetworkReadingKind.number,
          number: 21.5,
          raw: '21.5',
        ),
      );
      expect(find.text('21.5 °C'), findsNWidgets(2));

      ProviderScope.containerOf(
            tester.element(find.byType(NetworkDeviceScreen)),
          )
          .read(temperatureUnitProvider.notifier)
          .choose(TemperatureUnit.fahrenheit);
      await tester.pumpAndSettle();
      expect(find.text('70.7 °F'), findsOneWidget);
      expect(find.text('21.5 °C (70.7 °F)'), findsOneWidget);

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect((slider.min, slider.max), (5, 30));
      slider.onChanged!(20);
      slider.onChangeEnd!(20);
      await tester.pumpAndSettle();
      final call = codec.renderNetworkCommandCalls.lastWhere(
        (c) => c.commandName == 'set_point',
      );
      expect(call.values['value'], '20.0');
    });

    // The fan and cover sliders sent the same noisy doubles: the fan through
    // the one-decimal trim, the cover through toString(), so a cover at 50
    // went out as "50.0".
    testWidgets('a stepped fan speed sends a whole percentage', (tester) async {
      final fan = utilityEntities.firstWhere((e) => e.platform == 'fan');
      await pumpUtility(
        tester,
        entities: [
          NetworkEntityDto(
            isInstanced: fan.isInstanced,
            name: fan.name,
            platform: fan.platform,
            stateCommand: fan.stateCommand,
            valueField: fan.valueField,
            setpointStep: 1,
            options: fan.options,
            actions: fan.actions,
          ),
        ],
      );

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.divisions, 100);
      slider.onChanged!(28.999999999999996);
      slider.onChangeEnd!(28.999999999999996);
      await tester.pumpAndSettle();

      final call = codec.renderNetworkCommandCalls.lastWhere(
        (c) => c.commandName == 'fan_speed',
      );
      expect(call.values['value'], '29');
    });

    for (final (label, step, released, sent) in [
      ('an unstepped cover position', null, 50.0, '50'),
      ('a stepped cover position', 1.0, 49.99999999999999, '50'),
    ]) {
      testWidgets('$label at $released sends "$sent"', (tester) async {
        final cover = utilityEntities.firstWhere((e) => e.platform == 'cover');
        await pumpUtility(
          tester,
          entities: [
            NetworkEntityDto(
              isInstanced: cover.isInstanced,
              name: cover.name,
              platform: cover.platform,
              deviceClass: cover.deviceClass,
              stateCommand: cover.stateCommand,
              valueField: cover.valueField,
              setpointStep: step,
              options: cover.options,
              actions: [
                ...cover.actions,
                const NetworkActionDto(
                  credentials: [],
                  instanceParams: [],
                  role: 'set_cover_position',
                  transport: 'soap',
                  commandName: 'door_position',
                  userParams: ['position'],
                  min: 0,
                  max: 100,
                  readBack: [],
                ),
              ],
            ),
          ],
          reading: (entity, ret) => const NetworkReadingDto(
            kind: NetworkReadingKind.number,
            number: 20,
            raw: '20',
          ),
        );

        final slider = tester.widget<Slider>(find.byType(Slider));
        slider.onChanged!(released);
        slider.onChangeEnd!(released);
        await tester.pumpAndSettle();
        await _confirm(tester, 'Move');

        final call = codec.renderNetworkCommandCalls.lastWhere(
          (c) => c.commandName == 'door_position',
        );
        expect(call.values['position'], sent);
      });
    }

    // A light declares roles, not a `value`: the single read is null for it,
    // and the card was built with no reading at all — an Elgato opened
    // "Ready", its brightness pinned at the top and its white point at an
    // invented 344 mired, whatever the light was doing.
    testWidgets('a light card is seeded from its role readings', (
      tester,
    ) async {
      NetworkActionDto action(
        String role,
        String command, {
        List<String> params = const [],
        double? min,
        double? max,
        String? unit,
      }) => NetworkActionDto(
        credentials: const [],
        instanceParams: const [],
        role: role,
        transport: 'soap',
        commandName: command,
        userParams: params,
        min: min,
        max: max,
        unit: unit,
        readBack: const [],
      );
      NetworkRoleReadingDto number(String role, double value) =>
          NetworkRoleReadingDto(
            role: role,
            reading: NetworkReadingDto(
              kind: NetworkReadingKind.number,
              number: value,
              raw: '$value',
            ),
          );
      await pumpUtility(
        tester,
        entities: [
          NetworkEntityDto(
            isInstanced: false,
            name: 'Key Light',
            platform: 'light',
            stateCommand: 'GetCrockpotState',
            options: const [],
            actions: [
              action('turn_on', 'light_on'),
              action('turn_off', 'light_off'),
              action(
                'set_brightness',
                'set_brightness',
                params: ['brightness'],
                min: 3,
                max: 100,
              ),
              action(
                'set_color_temperature',
                'set_temperature',
                params: ['temperature'],
                min: 143,
                max: 344,
                unit: 'mired',
              ),
            ],
          ),
        ],
        reading: (_, _) => null,
        roles: (entity, _) => [
          const NetworkRoleReadingDto(
            role: 'is_on',
            reading: NetworkReadingDto(
              kind: NetworkReadingKind.onOff,
              isOn: true,
              raw: '1',
            ),
          ),
          number('brightness', 40),
          number('color_temperature', 213),
        ],
      );

      final card = tester.widget<NetworkLightCard>(
        find.byType(NetworkLightCard),
      );
      expect(card.initialOn, isTrue);
      expect(card.initialBrightness, 40);
      expect(card.initialColorTemperature, 213);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      final sliders = tester
          .widgetList<Slider>(find.byType(Slider))
          .map((s) => s.value)
          .toList();
      expect(sliders, [40, 213]);
      expect(find.text('213 mired'), findsOneWidget);
    });

    // A ratgdo's door maps `state` and `position` and no `value`, so the
    // single read is null for it, the way it is for a light: the card showed
    // no OPEN/CLOSED and, with no live position to anchor it, never drew its
    // position slider at all.
    testWidgets('a cover card reads its state and position by role', (
      tester,
    ) async {
      final cover = utilityEntities.firstWhere((e) => e.platform == 'cover');
      final door = NetworkEntityDto(
        isInstanced: false,
        name: cover.name,
        platform: cover.platform,
        deviceClass: cover.deviceClass,
        stateCommand: cover.stateCommand,
        options: const [],
        actions: [
          ...cover.actions,
          // ratgdo's set_cover_position: ESPHome's 0.0..1.0 fraction.
          const NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'set_cover_position',
            transport: 'soap',
            commandName: 'door_set_position',
            userParams: ['position'],
            min: 0,
            max: 1,
            readBack: [],
          ),
        ],
      );
      await pumpUtility(
        tester,
        entities: [door],
        // A device that takes the position, so the read-back after it runs.
        device: MockClient((request) async {
          if (request.url.path == '/setup.xml') {
            return http.Response(_setupXml, 200);
          }
          final action = request.headers['SOAPACTION'] ?? '';
          return http.Response(
            action.contains('GetCrockpotState')
                ? _stateResponse(mode: 1, time: 3)
                : _ackResponse,
            200,
          );
        }),
        reading: (_, _) => null,
        // What read_network_entity_roles answers for the vendored ratgdo
        // door given {"state":"OPEN","position":0.25,...}: the state as
        // text, the position as a number on the wire's own scale.
        roles: (entity, _) => const [
          NetworkRoleReadingDto(
            role: 'state',
            reading: NetworkReadingDto(
              kind: NetworkReadingKind.text,
              raw: 'OPEN',
            ),
          ),
          NetworkRoleReadingDto(
            role: 'position',
            reading: NetworkReadingDto(
              kind: NetworkReadingKind.number,
              number: 0.25,
              raw: '0.25',
            ),
          ),
          NetworkRoleReadingDto(
            role: 'current_operation',
            reading: NetworkReadingDto(
              kind: NetworkReadingKind.text,
              raw: 'IDLE',
            ),
          ),
        ],
      );

      expect(find.text('OPEN'), findsOneWidget);
      final slider = find.byType(Slider);
      expect(slider, findsOneWidget);
      expect(tester.widget<Slider>(slider).value, 0.25);

      // A drag is held until the device's next reading supersedes it — a
      // role reading is that reading too, or the dragged position would
      // stand for the door's own for as long as the screen stayed open.
      final gesture = await tester.startGesture(tester.getCenter(slider));
      await tester.pump();
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(tester.widget<Slider>(slider).value, isNot(0.25));
      await gesture.up();
      await tester.pumpAndSettle();
      await _confirm(tester, 'Move');
      expect(
        codec.renderNetworkCommandCalls.map((c) => c.commandName),
        contains('door_set_position'),
      );
      expect(find.textContaining('did not accept'), findsNothing);
      expect(
        tester.widget<Slider>(slider).value,
        0.25,
        reason: 'the read-back after the send is where the door is',
      );
    });

    // A Denon receiver's Power and Mute, and ratgdo's remote lock-out, map
    // `is_on` (with an `on_value`) and no `value`: the single read is null,
    // and the switch read "State unknown" with its toggle drawn Off whether
    // the receiver was on or in standby.
    testWidgets('a switch reads its power from its is_on role', (tester) async {
      NetworkActionDto action(String role) => NetworkActionDto(
        credentials: const [],
        instanceParams: const [],
        role: role,
        transport: 'soap',
        commandName: 'power_$role',
        userParams: const [],
        readBack: const [],
      );
      await pumpUtility(
        tester,
        entities: [
          NetworkEntityDto(
            isInstanced: false,
            name: 'Power',
            platform: 'switch',
            stateCommand: 'GetCrockpotState',
            options: const [],
            actions: [action('turn_on'), action('turn_off')],
          ),
        ],
        reading: (_, _) => null,
        // What the real codec answers for the vendored Denon's
        // `is_on: Power.value` / `on_value: "ON"` over a powered-on status.
        roles: (_, _) => const [
          NetworkRoleReadingDto(
            role: 'is_on',
            reading: NetworkReadingDto(
              kind: NetworkReadingKind.onOff,
              isOn: true,
              raw: 'ON',
            ),
          ),
        ],
      );

      expect(find.text('State unknown'), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });

    testWidgets('hidden declared controls are counted, not vanished', (
      tester,
    ) async {
      await pumpUtility(
        tester,
        entities: utilityEntities.where((e) => e.platform == 'cover').toList(),
        hiddenNames: const ['Vacation Mode', 'Learn Button'],
      );

      expect(
        find.textContaining(
          '2 controls in this device’s spec are not supported',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Vacation Mode'), findsOneWidget);
    });
  });

  group('the Roomba transport', () {
    /// A Roomba's control surface: one button on the robot's own MQTT
    /// transport. Enough for the screen to take the Roomba branch.
    const roombaEntities = [
      NetworkEntityDto(
        isInstanced: false,
        name: 'Clean',
        platform: 'button',
        // A button carries no state binding: the robot pushes, and there is no
        // request whose reply is the battery level.
        stateCommand: '',
        options: [],
        actions: [
          NetworkActionDto(
            credentials: [],
            instanceParams: [],
            role: 'press',
            transport: 'mqtt',
            commandName: 'clean',
            userParams: [],
            readBack: [],
          ),
        ],
      ),
    ];

    const roombaCapabilities = NetworkCapabilitiesDto(
      mqttClientIdGenerated: false,
      protocolHandler: roombaProtocolHandler,
      tlsSelfSigned: false,
      advertisedPortUnreliable: false,
    );

    final robot = NetworkDevice(
      host: '10.0.0.7',
      name: 'Dorita',
      sources: const {NetworkDiscoverySource.lanProbe},
      discoveredAt: DateTime.utc(2026),
      txt: const {'blid': '3193C60472324700'},
    );

    /// `roombaClientProvider` is `autoDispose`, and its `onDispose` closes the
    /// robot's TLS socket. Reading it without keeping a listener lets Riverpod
    /// reclaim it a frame later — killing the session the screen is holding,
    /// moments after it opened. The robot serves one client at a time, so the
    /// screen cannot simply reconnect its way out of that.
    ///
    /// The override swaps the SOCKET and nothing else: it is still
    /// `autoDispose`, and it still registers the same `onDispose`, because
    /// those two facts together ARE the bug. Only the connector changes, to one
    /// that refuses immediately — the real one dials a fictional address and
    /// leaves its timeout Timer pending past the end of the test. The refusal
    /// lands on the screen's error path, which is not what is being asserted.
    testWidgets('holds the direct client for as long as the screen lives', (
      tester,
    ) async {
      final disposed = <ProviderBase<Object?>>[];
      final store = InMemorySettingsStore();
      await RoombaCredentialStore(store).save(
        const RoombaCredentials(
          blid: '3193C60472324700',
          password: ':1:1486937829:gktkDoYpWaDxCfGh',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          observers: [_DisposeSpy(disposed)],
          overrides: [
            specCodecProvider.overrideWithValue(FakeSpecCodec()),
            settingsStoreProvider.overrideWithValue(store),
            roombaClientProvider.overrideWith((ref, blid) {
              final client = RoombaMqttClient(
                codec: FakeSpecCodec(),
                connect: (_, _, _) async =>
                    throw const RoombaConnectionException(
                      'no robot in this test',
                    ),
              );
              ref.onDispose(client.dispose);
              return client;
            }),
          ],
          child: MaterialApp(
            home: NetworkDeviceScreen(
              device: robot,
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: roombaEntities,
                // The spec's own handler is what makes this a robot rather
                // than merely an MQTT device — a Hisense set rides `mqtt`
                // too, and only this one has a BLID to look up.
                capabilities: roombaCapabilities,
              ),
            ),
          ),
        ),
      );
      // Several frames: autoDispose reclaims on the turn after the last
      // listener goes, so one pump would pass even unfixed.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(
        disposed.whereType<ProviderBase<RoombaMqttClient>>(),
        isEmpty,
        reason: 'the screen let go of the robot while still driving it',
      );
    });

    group('a model with nothing for this app to connect to', () {
      Future<void> pumpRobot(
        WidgetTester tester,
        RoombaMqttClient client,
      ) async {
        final store = InMemorySettingsStore();
        await RoombaCredentialStore(store).save(
          const RoombaCredentials(
            blid: '3193C60472324700',
            password: ':1:1486937829:gktkDoYpWaDxCfGh',
            sku: 'G185020',
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              specCodecProvider.overrideWithValue(FakeSpecCodec()),
              settingsStoreProvider.overrideWithValue(store),
              roombaClientProvider.overrideWith((ref, blid) => client),
              haRoombaClientProvider.overrideWithValue(null),
              unreachableRoombaProvider.overrideWith(
                (ref, sku) async => sku == 'G185020' ? cloudOnlyRoomba : null,
              ),
            ],
            child: MaterialApp(
              home: NetworkDeviceScreen(
                device: NetworkDevice(
                  host: robot.host,
                  name: robot.name,
                  sources: robot.sources,
                  discoveredAt: robot.discoveredAt,
                  txt: {...robot.txt, 'sku': 'G185020'},
                ),
                controls: const NetworkControls(
                  specYaml: 'yaml',
                  entities: roombaEntities,
                  capabilities: roombaCapabilities,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('says why it failed, and offers the way around', (
        tester,
      ) async {
        var tries = 0;
        await pumpRobot(
          tester,
          RoombaMqttClient(
            codec: FakeSpecCodec(),
            connect: (_, _, _) async {
              tries++;
              throw const RoombaConnectionException('Connection refused');
            },
          ),
        );
        expect(find.text(cloudOnlyTitle), findsOneWidget);

        await tester.tap(find.text('Reach it another way'));
        await tester.pumpAndSettle();
        expect(find.byType(RoombaTransportScreen), findsOneWidget);

        // Back again, it tries once more and says the same.
        await tester.pageBack();
        await tester.pump();
        await pumpUntilTrue(
          tester,
          () => tries == 2 && find.text(cloudOnlyTitle).evaluate().isNotEmpty,
          what: 'a second try',
        );
      });

      testWidgets('says nothing when the robot answers after all', (
        tester,
      ) async {
        await pumpRobot(tester, _AnsweringRobot());

        expect(find.text('Clean'), findsOneWidget);
        expect(find.text(cloudOnlyTitle), findsNothing);
        expect(find.text('Reach it another way'), findsNothing);
      });
    });

    /// A push whose decode blows up must not take the app down with it.
    ///
    /// R-098. The robot's state stream had an `async` listener with no catch
    /// and no coalescing — unlike the other push transport, whose
    /// `_scheduleDecode` exists for exactly these two problems. An `async`
    /// callback has nowhere to throw, so one undecodable push became an
    /// uncaught zone error instead of a logged line and a next chance; and a
    /// robot's shadow arrives as a burst, each message starting its own
    /// concurrent full-entity decode.
    testWidgets('a push whose decode fails does not escape the stream', (
      tester,
    ) async {
      const batteryEntity = NetworkEntityDto(
        isInstanced: false,
        name: 'Battery',
        platform: 'sensor',
        deviceClass: 'battery',
        stateCommand: 'state',
        valueField: 'state.reported.batPct',
        options: [],
        actions: [],
      );

      final store = InMemorySettingsStore();
      await RoombaCredentialStore(store).save(
        const RoombaCredentials(
          blid: '3193C60472324700',
          password: ':1:1486937829:gktkDoYpWaDxCfGh',
          // The Home Assistant route: a controller whose state stream this
          // test can drive without a TLS socket or an MQTT broker.
          haEntityId: 'vacuum.dorita',
        ),
      );

      final api = FakeHaApiClient()
        ..entities = {
          'vacuum.dorita': const HaEntityState(
            entityId: 'vacuum.dorita',
            state: 'cleaning',
            attributes: {'battery_level': 94, 'status': 'Clean'},
          ),
        };

      var decodes = 0;
      final codec = FakeSpecCodec(
        networkEntities: (_) => const [batteryEntity],
        networkReading: (entity, returned) {
          decodes++;
          throw StateError('a reading this build cannot decode');
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            settingsStoreProvider.overrideWithValue(store),
            haRoombaClientProvider.overrideWithValue(
              HaRoombaClient(
                api: api,
                config: const HaConfig(
                  baseUrl: 'http://ha.local:8123',
                  token: 'llat',
                  deviceId: 'device',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: NetworkDeviceScreen(
              device: robot,
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: [batteryEntity],
                capabilities: roombaCapabilities,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));

      expect(decodes, greaterThan(0), reason: 'pushes did reach the decode');
      expect(
        tester.takeException(),
        isNull,
        reason: 'the stream outlives one bad payload',
      );
      // And the screen is still there to take the next push.
      expect(find.byType(NetworkDeviceScreen), findsOneWidget);

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
    });

    /// A television is not a robot. Both ride `mqtt`, so the transport string
    /// cannot tell them apart — only the spec's `protocol_handler` can. Taking
    /// the robot's load path here would look up a BLID that does not exist and
    /// leave a working set on an error screen.
    testWidgets('a non-Roomba MQTT device does not take the robot load path', (
      tester,
    ) async {
      final television = NetworkDevice(
        host: '10.0.0.9',
        name: 'Living Room TV',
        sources: const {NetworkDiscoverySource.ssdp},
        discoveredAt: DateTime.utc(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(FakeSpecCodec()),
            settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
            roombaClientProvider.overrideWith(
              (ref, blid) => fail('a television must not open a robot session'),
            ),
          ],
          child: MaterialApp(
            home: NetworkDeviceScreen(
              device: television,
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: roombaEntities,
                // Same transport, no robot handler.
                capabilities: NetworkCapabilitiesDto(
                  mqttClientIdGenerated: false,
                  tlsSelfSigned: false,
                  advertisedPortUnreliable: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // And it is not left on the "fetch a description" path either: an MQTT
      // device pushes, so there is nothing to fetch and nothing to poll. A
      // set that loads cleanly shows its control and no banner — demanding a
      // UPnP control port it never advertised is what this arm prevents.
      expect(find.text('Clean'), findsOneWidget);
      expect(
        find.textContaining('did not advertise a control port'),
        findsNothing,
      );
    });

    testWidgets('a websocket TV loads without demanding a control port', (
      tester,
    ) async {
      // Samsung-shaped: every action rides the spec's websocket surface. The
      // load path used to fall through to the SOAP else, demand a UPnP
      // control port, and try to fetch /setup.xml from a set that serves no
      // such document — the sender opens and pairs the session on the first
      // send, so loading has nothing to do at all.
      const wsEntities = [
        NetworkEntityDto(
          isInstanced: false,
          name: 'Power',
          platform: 'button',
          stateCommand: '',
          options: [],
          actions: [
            NetworkActionDto(
              credentials: [],
              instanceParams: [],
              role: 'press',
              transport: 'websocket',
              commandName: 'press_power',
              userParams: [],
              readBack: [],
            ),
          ],
        ),
      ];
      final television = NetworkDevice(
        host: '10.0.0.9',
        name: 'Samsung TV',
        sources: const {NetworkDiscoverySource.ssdp},
        discoveredAt: DateTime.utc(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(FakeSpecCodec()),
            settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
          ],
          child: MaterialApp(
            home: NetworkDeviceScreen(
              device: television,
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: wsEntities,
                capabilities: NetworkCapabilitiesDto(
                  mqttClientIdGenerated: false,
                  tlsSelfSigned: true,
                  advertisedPortUnreliable: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Power'), findsOneWidget);
      expect(
        find.textContaining('did not advertise a control port'),
        findsNothing,
      );
    });

    /// The half the load test could not see. Loading cleanly proved the screen
    /// did not open a robot session; it said nothing about where a PRESS goes,
    /// and the press was the broken half — `_send` forked on the transport
    /// string, which is `mqtt` for the robot and for every other MQTT device
    /// alike, so a television's every key and a printer's every print command
    /// were answered "Not connected to the robot."
    ///
    /// Asserted through the error rather than through a fake sender because
    /// the error names the path taken. This device was discovered over SSDP
    /// with no broker port, so the generic arm's own first refusal is the one
    /// that lands — a sentence only `_sendMqtt` produces. Nothing here touches
    /// the network either way; both paths refuse before opening a socket.
    testWidgets('a non-Roomba MQTT press takes the generic send path', (
      tester,
    ) async {
      final television = NetworkDevice(
        host: '10.0.0.9',
        name: 'Living Room TV',
        sources: const {NetworkDiscoverySource.ssdp},
        discoveredAt: DateTime.utc(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(FakeSpecCodec()),
            settingsStoreProvider.overrideWithValue(InMemorySettingsStore()),
            roombaClientProvider.overrideWith(
              (ref, blid) => fail('a television must not open a robot session'),
            ),
          ],
          child: MaterialApp(
            home: NetworkDeviceScreen(
              device: television,
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: roombaEntities,
                capabilities: NetworkCapabilitiesDto(
                  mqttClientIdGenerated: false,
                  tlsSelfSigned: false,
                  advertisedPortUnreliable: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Clean'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Not connected to the robot'),
        findsNothing,
        reason: 'a television has no BLID and never wanted the robot path',
      );
      expect(
        find.textContaining('broker port'),
        findsOneWidget,
        reason: 'only the MQTT arm of the generic sender says this',
      );
    });
  });

  // ── The three small honesty/lifetime bugs (R-095, R-099, R-100) ──────────
  group('control screen lifetime and honesty', () {
    // R-095: the first _load runs on the far side of the credential lookup
    // (an FFI hop plus a keychain read). Backing out while that is in flight
    // used to land setState — and a string of ref.reads — on a dead State.
    testWidgets('backing out during the credential lookup is not an error', (
      tester,
    ) async {
      final slow = _SlowCredentialsCodec();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(slow),
            soapControlClientProvider.overrideWithValue(
              SoapControlClient(
                httpClient: MockClient(
                  (request) async => http.Response(_setupXml, 200),
                ),
              ),
            ),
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
            builder: (_) => NetworkDeviceScreen(
              device: _cookerDevice,
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: _entities,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(
        find.byType(NetworkDeviceScreen),
        findsNothing,
        reason: 'the screen is gone before the lookup answers',
      );

      // Only now does the credential lookup answer — to nobody.
      slow.gate.complete();
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    // R-099: the read-back shared the send's catch, so a device that TOOK the
    // command and then failed to answer the state poll was reported as one
    // that refused it — with "Try again", which would send it twice.
    testWidgets('a failed read-back is not reported as a refusal', (
      tester,
    ) async {
      var written = 0;
      await pump(
        tester,
        MockClient((request) async {
          if (request.url.path == '/setup.xml') {
            return http.Response(_setupXml, 200);
          }
          posts.add(request);
          final action = request.headers['SOAPACTION'] ?? '';
          if (action.contains('GetCrockpotState')) {
            // The opening poll answers; the one after the write does not.
            return written == 0
                ? http.Response(_stateResponse(mode: 0, time: 0), 200)
                : http.Response('gone', 500);
          }
          written++;
          return http.Response(_ackResponse, 200);
        }),
      );

      await tester.tap(find.widgetWithText(ChoiceChip, 'low'));
      await tester.pumpAndSettle();

      expect(written, 1, reason: 'the command was sent and acknowledged');
      expect(find.textContaining('did not accept that'), findsNothing);
      expect(find.textContaining('could not read back'), findsOneWidget);
    });

    // R-100: the row is labelled the control address and said so in its own
    // comment, while reading the port discovery captured — the one the sender
    // deliberately ignores on a device whose announcement is unreliable.
    testWidgets('the Address row names the port the sender actually uses', (
      tester,
    ) async {
      final codec = FakeSpecCodec(
        networkEntities: (_) => const <NetworkEntityDto>[],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            soapControlClientProvider.overrideWithValue(
              SoapControlClient(
                httpClient: MockClient(
                  (request) async => http.Response('no', 404),
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: NetworkDeviceScreen(
              // Discovery captured 80 — an Envoy's mDNS answer — while the
              // spec says the API is on 443 and the announcement is not to be
              // believed.
              device: NetworkDevice(
                host: '10.0.0.7',
                name: 'Gateway',
                port: 80,
                sources: const {NetworkDiscoverySource.mdns},
                discoveredAt: DateTime.utc(2026),
              ),
              controls: const NetworkControls(
                specYaml: 'yaml',
                entities: [],
                capabilities: NetworkCapabilitiesDto(
                  mqttClientIdGenerated: false,
                  defaultPort: 443,
                  tlsSelfSigned: true,
                  advertisedPortUnreliable: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('10.0.0.7:443'), findsOneWidget);
      expect(find.text('10.0.0.7:80'), findsNothing);
    });
  });

  group('a light that lists its own effects', () {
    const strip = [
      NetworkEntityDto(
        isInstanced: false,
        name: 'Strip',
        platform: 'light',
        transport: 'http',
        stateCommand: '/json/state',
        options: [],
        actions: [
          NetworkActionDto(
            role: 'set_effect',
            commandName: 'set_effect',
            transport: 'http',
            userParams: ['effect'],
            readBack: [],
            credentials: [],
            instanceParams: [],
            min: 0,
          ),
        ],
      ),
    ];

    /// The paths asked for, with [effects] answering for the list.
    Future<List<String>> pumpStrip(
      WidgetTester tester,
      http.Response effects,
    ) async {
      final asked = <String>[];
      codec = FakeSpecCodec(
        networkEntities: (_) => strip,
        networkHttpRequest: (name, _) =>
            HttpRequestDto(method: 'GET', path: name, body: ''),
        networkRoleReadings: (_, _) => const [
          NetworkRoleReadingDto(
            role: 'effect',
            reading: NetworkReadingDto(
              kind: NetworkReadingKind.number,
              number: 2,
              raw: '2',
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            specCodecProvider.overrideWithValue(codec),
            _noSoap(),
            httpControlClientProvider.overrideWithValue(
              HttpControlClient(
                httpClient: MockClient((request) async {
                  asked.add(request.url.path);
                  return request.url.path == '/json/eff'
                      ? effects
                      : http.Response('{"on":true}', 200);
                }),
              ),
            ),
          ],
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await _pushScreen(
        tester,
        device: _cookerDevice,
        controls: const NetworkControls(specYaml: 'yaml', entities: strip),
      );
      return asked;
    }

    testWidgets('offers them by name, and is asked for them once', (
      tester,
    ) async {
      final asked = await pumpStrip(
        tester,
        http.Response('["Solid","RSVD","Fire 2012"]', 200),
      );
      // The one it is on.
      expect(find.text('Fire 2012'), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(asked.where((p) => p == '/json/eff'), hasLength(1));
      expect(asked.where((p) => p == '/json/state').length, greaterThan(1));
    });

    testWidgets('says so where the list cannot be had', (tester) async {
      await pumpStrip(tester, http.Response('no', 500));
      expect(find.textContaining('has no control here yet'), findsOneWidget);
    });
  });
}

/// A codec whose credential lookup does not answer until [gate] is completed —
/// standing in for the FFI hop plus keychain read the real one makes.
class _SlowCredentialsCodec extends FakeSpecCodec {
  final Completer<void> gate = Completer<void>();

  _SlowCredentialsCodec() : super(networkEntities: _allEntities);

  static List<NetworkEntityDto> _allEntities(List<String> _) => _entities;

  @override
  Future<List<NetworkCredentialDto>> credentialsForDevice(
    String specYaml,
  ) async {
    await gate.future;
    return const [];
  }
}

/// Records every provider Riverpod tears down, so a test can assert one was
/// NOT torn down.
/// A robot that lets the app in.
class _AnsweringRobot extends RoombaMqttClient {
  _AnsweringRobot() : super(codec: FakeSpecCodec());

  @override
  Future<void> connect(
    String host,
    RoombaCredentials credentials, {
    int port = roombaPort,
  }) async {}
}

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
