// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The screen's half of the two handlers that hide behind a transport another
// vendor already uses: a Yeelight polls and sends down its own socket, a
// write-only bridge loads with nothing to poll, and neither goes looking for a
// UPnP description or reaches Kasa's cipher.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart'
    show sharedPreferencesProvider;
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/network_device_screen.dart';
import 'package:liberated_bread_mobile/services/ecp2_control_service.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/limitlessled_control_service.dart';
import 'package:liberated_bread_mobile/services/philips_air_control_service.dart';
import 'package:liberated_bread_mobile/services/plain_lan_control_service.dart';
import 'package:liberated_bread_mobile/services/popled_udp_control_service.dart';
import 'package:liberated_bread_mobile/services/soap_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/yeelight_control_service.dart';
import 'package:liberated_bread_mobile/widgets/led_image_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';

class _FakeYeelight extends YeelightControlClient {
  _FakeYeelight(super.codec, {this.failure});
  final Object? failure;
  final sent = <String>[];

  @override
  Future<YeelightReplyDto> send(
    String host,
    int port,
    YeelightRequestDto request,
  ) async {
    final failed = failure;
    if (failed != null) throw failed;
    sent.add(request.json);
    return const YeelightReplyDto(
      answersRequest: true,
      fields: {'power': 'on', 'bright': '42'},
    );
  }
}

class _FakeBridge extends LimitlessledControlClient {
  _FakeBridge({this.failure});
  final Object? failure;
  final sent = <int>[];

  @override
  Future<void> send(
    String host,
    int port,
    List<LimitlessledFrameDto> frames,
  ) async {
    final failed = failure;
    if (failed != null) throw failed;
    sent.add(port);
  }
}

class _FakePurifier extends PhilipsAirControlClient {
  _FakePurifier({this.failure});
  final Object? failure;
  final reads = <int>[];
  final sent = <String>[];

  @override
  Future<Map<String, String>> readStatus(String host, int port) async {
    final failed = failure;
    if (failed != null) throw failed;
    reads.add(port);
    return const {'state.reported.pwr': '1', 'state.reported.pm25': '7'};
  }

  @override
  Future<void> sendCommand(
    String host,
    int port, {
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    sent.add(commandName);
  }
}

class _FakePanel extends PopledUdpClient {
  _FakePanel(super.codec);
  final sent = <({int port, List<int> body})>[];

  @override
  Future<PopledUdpReplyDto> send(String host, int port, List<int> body) async {
    sent.add((port: port, body: body));
    return const PopledUdpReplyDto(
      seq: 1,
      ackStatus: 0,
      answer: false,
      fields: {},
    );
  }

  @override
  Future<({int width, int height})?> panelSize(String host, int port) async =>
      null;
}

NetworkActionDto _action(String role, String transport) => NetworkActionDto(
  role: role,
  commandName: role,
  transport: transport,
  userParams: const [],
  readBack: const [],
  credentials: const [],
  instanceParams: const [],
);

NetworkEntityDto _light(String transport, {String stateCommand = ''}) =>
    NetworkEntityDto(
      name: 'Lamp',
      platform: 'light',
      stateCommand: stateCommand,
      transport: transport,
      options: const [],
      isInstanced: false,
      actions: [_action('turn_on', transport), _action('turn_off', transport)],
    );

/// Records which commands went out, and answers none of them with anything.
class _FakePlain extends PlainLanControlClient {
  _FakePlain(super.codec);

  int sent = 0;

  @override
  Future<Map<String, String>> send(
    String host,
    PlainLanRequestDto request,
  ) async {
    sent++;
    return const {};
  }
}

NetworkActionDto _plain(
  String role, {
  String? confirm,
  List<String> params = const [],
  List<String> confirmValues = const [],
  List<NetworkOptionDto> choices = const [],
}) => NetworkActionDto(
  role: role,
  commandName: role,
  transport: PlainLanControlClient.udpTextTransport,
  userParams: params,
  readBack: const [],
  credentials: const [],
  instanceParams: const [],
  confirm: confirm,
  confirmValues: confirmValues,
  choices: choices,
);

NetworkEntityDto _climate(List<NetworkActionDto> actions) => NetworkEntityDto(
  name: 'Grill',
  platform: 'climate',
  stateCommand: '',
  transport: PlainLanControlClient.udpTextTransport,
  options: const [],
  isInstanced: false,
  actions: actions,
);

Future<void> _open(
  WidgetTester tester,
  FakeSpecCodec codec,
  List<NetworkEntityDto> entities, {
  YeelightControlClient? yeelight,
  LimitlessledControlClient? bridge,
  PhilipsAirControlClient? purifier,
  PopledUdpClient? panel,
  PlainLanControlClient? plain,
  NetworkCapabilitiesDto? capabilities,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // The picture editor a Wi-Fi panel draws remembers its size.
        sharedPreferencesProvider.overrideWithValue(prefs),
        specCodecProvider.overrideWithValue(codec),
        soapControlClientProvider.overrideWithValue(
          SoapControlClient(
            httpClient: MockClient((r) async => fail('no SOAP: ${r.url}')),
          ),
        ),
        httpControlClientProvider.overrideWithValue(
          HttpControlClient(
            httpClient: MockClient((r) async => fail('no HTTP: ${r.url}')),
          ),
        ),
        ecp2ControlServiceProvider.overrideWithValue(
          Ecp2ControlService(
            connector: (host, port) async =>
                throw const Ecp2Exception('no ECP2 in this test'),
          ),
        ),
        if (yeelight != null)
          yeelightControlClientProvider.overrideWithValue(yeelight),
        if (bridge != null)
          limitlessledControlClientProvider.overrideWithValue(bridge),
        if (purifier != null)
          philipsAirControlClientProvider.overrideWithValue(purifier),
        if (plain != null)
          plainLanControlClientProvider.overrideWithValue(plain),
        if (panel != null)
          popledUdpClientFactoryProvider.overrideWithValue(() => panel),
      ],
      child: const MaterialApp(home: SizedBox()),
    ),
  );
  final context = tester.element(find.byType(SizedBox));
  unawaited(
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => NetworkDeviceScreen(
          device: NetworkDevice(
            host: '10.0.0.15',
            name: 'Lamp',
            sources: const {NetworkDiscoverySource.lanProbe},
            discoveredAt: DateTime.utc(2026),
          ),
          controls: NetworkControls(
            specYaml: 'yaml',
            entities: entities,
            capabilities: capabilities,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Leave the screen, so its four-second poll timer stops.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

/// A light card's power control as it stands: the Switch once a position is
/// known, the On button while it is not (a card that knows nothing draws no
/// Switch, because a Switch has to claim one).
Finder _power() {
  final toggle = find.byType(Switch);
  return toggle.evaluate().isEmpty
      ? find.widgetWithText(FilledButton, 'On')
      : toggle;
}

void main() {
  testWidgets('a toggle over the television\'s own broker is only for on', (
    tester,
  ) async {
    const tv = NetworkEntityDto(
      name: 'Power',
      platform: 'switch',
      stateCommand: '',
      transport: 'mqtt',
      options: [],
      isInstanced: false,
      actions: [
        NetworkActionDto(
          role: 'toggle',
          commandName: 'press_power',
          transport: 'mqtt',
          userParams: [],
          readBack: [],
          credentials: [],
          instanceParams: [],
        ),
      ],
    );
    await _open(tester, FakeSpecCodec(networkEntities: (_) => [tv]), [tv]);
    expect(find.widgetWithText(OutlinedButton, 'Toggle'), findsNothing);
    expect(find.textContaining('once the device says'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a list the television would ask about waits for a tap', (
    tester,
  ) async {
    const app = NetworkEntityDto(
      name: 'App',
      platform: 'select',
      stateCommand: '',
      transport: 'websocket',
      options: [],
      isInstanced: false,
      actions: [],
      optionsSource: QuerySourceDto(
        method: '',
        path: '',
        item: 'apps',
        valueAttribute: 'id',
        socketUri: 'ssap://apps',
      ),
    );
    final codec = FakeSpecCodec(networkEntities: (_) => [app])
      ..websocketSurfaceResult = const WebSocketSurfaceDto(
        port: 3001,
        scheme: 'wss',
        path: '/',
        headers: [],
        tlsSelfSigned: true,
        tlsVerification: 'none',
        pairingMode: 'register_frame',
        credentialName: 'webos_client_key',
        channels: [],
      );
    await _open(tester, codec, [app]);
    expect(find.text('Get the list'), findsOneWidget);
    expect(find.textContaining('whether to allow'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('lighting a grill is asked about every time', (tester) async {
    final grill = _climate([
      _plain('turn_on', confirm: 'This lights the grill.'),
      _plain('turn_off'),
    ]);
    final codec = FakeSpecCodec(networkEntities: (_) => [grill]);
    final plain = _FakePlain(codec);
    await _open(tester, codec, [grill], plain: plain);
    final on = find.widgetWithText(OutlinedButton, 'Turn on');
    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );

    await tester.tap(on);
    await tester.pumpAndSettle();
    expect(find.text('This lights the grill.'), findsOneWidget);
    expect(plain.sent, 0);
    await tester.tap(inDialog('Cancel'));
    await tester.pumpAndSettle();
    expect(plain.sent, 0);

    for (final sent in [1, 2]) {
      await tester.tap(on);
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Turn on'));
      await tester.pumpAndSettle();
      expect(plain.sent, sent);
    }

    await tester.tap(find.widgetWithText(OutlinedButton, 'Turn off'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(plain.sent, 3);

    await _close(tester);
  });

  testWidgets('a mode that heats is asked about, and the others are not', (
    tester,
  ) async {
    final unit = _climate([
      _plain(
        'set_hvac_mode',
        params: const ['mode'],
        confirm: 'This can start heating.',
        confirmValues: const ['2'],
        choices: const [
          NetworkOptionDto(raw: '1', label: 'Cool'),
          NetworkOptionDto(raw: '2', label: 'Heat'),
        ],
      ),
    ]);
    final codec = FakeSpecCodec(networkEntities: (_) => [unit]);
    final plain = _FakePlain(codec);
    await _open(tester, codec, [unit], plain: plain);

    Future<void> pick(String label) async {
      await tester.tap(find.byType(DropdownButton<double>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await pick('Cool');
    expect(plain.sent, 1);
    await pick('Heat');
    expect(find.text('This can start heating.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(plain.sent, 1);
    expect(find.text('Cool'), findsOneWidget, reason: 'the pick went back');

    await _close(tester);
  });

  testWidgets('a send the phone could not make is not shown as sent', (
    tester,
  ) async {
    final codec = FakeSpecCodec(networkEntities: (_) => [_light(kBridge)]);
    await _open(
      tester,
      codec,
      [_light(kBridge)],
      bridge: _FakeBridge(
        failure: const LimitlessledControlException('Local Network is off.'),
      ),
    );

    await tester.tap(_power());
    await tester.pumpAndSettle();

    expect(find.text('Local Network is off.'), findsOneWidget);
    expect(find.text('On (sent)'), findsNothing);

    await _close(tester);
  });

  testWidgets('a Yeelight polls over its own socket and reads the mapping', (
    tester,
  ) async {
    final codec = FakeSpecCodec(
      networkEntities: (_) => [_light(kYeelight, stateCommand: 'get_prop')],
      networkRoleReadings: (name, returned) => [
        NetworkRoleReadingDto(
          role: 'is_on',
          reading: NetworkReadingDto(
            kind: NetworkReadingKind.onOff,
            isOn: returned['power'] == 'on',
            raw: returned['power'] ?? '',
          ),
        ),
      ],
    );
    final yeelight = _FakeYeelight(codec);
    await _open(tester, codec, [
      _light(kYeelight, stateCommand: 'get_prop'),
    ], yeelight: yeelight);

    expect(yeelight.sent, isNotEmpty, reason: 'the load polled');
    expect(yeelight.sent.first, contains('get_prop'));
    expect(find.text('On'), findsOneWidget);

    await _close(tester);
  });

  testWidgets('a Yeelight switch sends down that socket', (tester) async {
    final codec = FakeSpecCodec(
      networkEntities: (_) => [_light(kYeelight, stateCommand: 'get_prop')],
    );
    final yeelight = _FakeYeelight(codec);
    await _open(tester, codec, [
      _light(kYeelight, stateCommand: 'get_prop'),
    ], yeelight: yeelight);

    await tester.tap(_power());
    await tester.pumpAndSettle();

    expect(
      codec.renderNetworkYeelightCommandCalls.single.commandName,
      'turn_on',
    );

    await _close(tester);
  });

  testWidgets('an unreachable Yeelight says why and offers the setup notes', (
    tester,
  ) async {
    final codec =
        FakeSpecCodec(
            networkEntities: (_) => [
              _light(kYeelight, stateCommand: 'get_prop'),
            ],
          )
          ..setupInstructionsFor = (_) => const SetupInstructionsDto(
            notes: 'Turn on LAN Control in the vendor app.',
            methods: [],
          );
    await _open(
      tester,
      codec,
      [_light(kYeelight, stateCommand: 'get_prop')],
      yeelight: _FakeYeelight(
        codec,
        failure: const YeelightControlException(
          'LAN Control is off, probably.',
        ),
      ),
    );

    expect(find.text('LAN Control is off, probably.'), findsOneWidget);
    expect(find.text('How to connect'), findsOneWidget);

    await _close(tester);
  });

  testWidgets('a purifier polls its status over CoAP and sends through it', (
    tester,
  ) async {
    final fan = NetworkEntityDto(
      name: 'Purifier',
      platform: 'fan',
      stateCommand: 'get_status',
      transport: kPurifier,
      options: const [],
      isInstanced: false,
      actions: [_action('turn_on', kPurifier), _action('turn_off', kPurifier)],
    );
    final codec = FakeSpecCodec(
      networkEntities: (_) => [fan],
      networkRoleReadings: (name, returned) => [
        NetworkRoleReadingDto(
          role: 'is_on',
          reading: NetworkReadingDto(
            kind: NetworkReadingKind.onOff,
            isOn: returned['state.reported.pwr'] == '1',
            raw: returned['state.reported.pwr'] ?? '',
          ),
        ),
      ],
    );
    final purifier = _FakePurifier();
    await _open(
      tester,
      codec,
      [fan],
      purifier: purifier,
      capabilities: _purifierCapabilities,
    );

    expect(purifier.reads, [5683], reason: 'the load read the status once');

    await tester.tap(_power());
    await tester.pumpAndSettle();
    // Which way the switch goes is the fan card's business; that it went to
    // the purifier's own client, and nowhere else, is this test's.
    expect(purifier.sent.single, isIn(['turn_on', 'turn_off']));

    await _close(tester);
  });

  testWidgets('a purifier that never answers says so', (tester) async {
    final fan = NetworkEntityDto(
      name: 'Purifier',
      platform: 'fan',
      stateCommand: 'get_status',
      transport: kPurifier,
      options: const [],
      isInstanced: false,
      actions: [_action('turn_on', kPurifier)],
    );
    await _open(
      tester,
      FakeSpecCodec(networkEntities: (_) => [fan]),
      [fan],
      purifier: _FakePurifier(
        failure: const PhilipsAirException('did not answer the session sync'),
      ),
      capabilities: _purifierCapabilities,
    );

    expect(find.text('did not answer the session sync'), findsOneWidget);

    await _close(tester);
  });

  testWidgets('a write-only bridge loads with nothing to poll, and sends', (
    tester,
  ) async {
    final codec = FakeSpecCodec(networkEntities: (_) => [_light(kBridge)]);
    final bridge = _FakeBridge();
    await _open(tester, codec, [_light(kBridge)], bridge: bridge);

    // Write-only: nothing says where the bulbs stand, so On and Off are
    // two buttons until one has been sent.
    expect(find.byType(Switch), findsNothing);
    expect(find.text('State unknown'), findsOneWidget);
    expect(find.text('How to connect'), findsNothing);

    await tester.tap(_power());
    await tester.pumpAndSettle();

    expect(
      codec.renderNetworkLimitlessledCommandCalls.single.commandName,
      'turn_on',
    );
    expect(bridge.sent.single, 8899);
    expect(find.text('On (sent)'), findsOneWidget);

    await _close(tester);
  });

  testWidgets('a Wi-Fi panel draws its picture editor, its setup notes, and '
      'sends its light over its own UDP client', (tester) async {
    final codec =
        FakeSpecCodec(
            spec: _panelSpec(),
            networkEntities: (_) => [_light(kPanel)],
          )
          ..setupInstructionsFor = (_) => const SetupInstructionsDto(
            notes: 'Join the YS hotspot (password 12345678).',
            methods: [],
          );
    final panel = _FakePanel(codec);
    await _open(
      tester,
      codec,
      [_light(kPanel)],
      bridge: _FakeBridge(failure: StateError('not a bridge')),
      panel: panel,
      capabilities: const NetworkCapabilitiesDto(
        defaultPort: 9090,
        tlsSelfSigned: false,
        advertisedPortUnreliable: false,
        protocolHandler: kPanel,
        mqttClientIdGenerated: false,
      ),
    );

    expect(find.byType(LedImageWidget), findsOneWidget);
    expect(find.text('How to connect'), findsOneWidget);

    await tester.tap(_power());
    await tester.pumpAndSettle();

    expect(codec.renderNetworkPopledCommandCalls.single.commandName, 'turn_on');
    expect(panel.sent.single.port, 9090);
    // The panel acknowledged the frame, so the switch keeps what was sent —
    // and says that it is what was sent, not what the light reported.
    expect(find.text('On (sent)'), findsOneWidget);

    await _close(tester);
  });
}

const _purifierCapabilities = NetworkCapabilitiesDto(
  tlsSelfSigned: false,
  advertisedPortUnreliable: false,
  protocolHandler: kPurifier,
  mqttClientIdGenerated: false,
);

const kPurifier = 'philips_air_coap';

const kPanel = 'popled_json';

/// led-space.yaml as far as the screen needs it: a picture surface.
DeviceSpecDto _panelSpec() => DeviceSpecDto(
  protocolHandler: kPanel,
  nameMatchers: const [],
  platformFallbackTypes: const [],
  txtMatchGroups: const [],
  hiddenEntityNames: const [],
  deviceName: 'LED space',
  manufacturer: 'LOY SPACE',
  manufacturerStatus: 'active',
  protocol: 'wifi',
  category: 'display',
  localNamePrefixes: const [],
  localNames: const [],
  serviceUuids: const [],
  companyIds: Uint16List(0),
  macPrefixes: const [],
  mdnsServiceTypes: const [],
  ssdpSearchTargets: const [],
  lanProtocols: const [kPanel],
  defaultPort: 9090,
  entities: const [],
  services: const [],
  imageUpload: const ImageUploadDto(
    handler: kPanel,
    encodable: true,
    maxWidth: 64,
    maxHeight: 64,
    resolutionDeviceReported: true,
    animation: true,
    animatedUpload: true,
  ),
);

const kYeelight = 'yeelight_lan';
const kBridge = 'limitlessled_legacy_8899';
