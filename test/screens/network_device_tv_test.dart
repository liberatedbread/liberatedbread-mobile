// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a TV's screen has beyond its remote: pairing by a PIN, opening an app,
// typing, and reading the volume.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/models/network_device.dart';
import 'package:liberated_bread_mobile/providers/network_control_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_device_provider.dart';
import 'package:liberated_bread_mobile/providers/saved_network_device_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/screens/network_device_screen.dart';
import 'package:liberated_bread_mobile/services/device_credential_store.dart';
import 'package:liberated_bread_mobile/services/ecp2_control_service.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/kasa_control_service.dart';
import 'package:liberated_bread_mobile/services/network_command_sender.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_control_service.dart';
import 'package:liberated_bread_mobile/services/saved_network_device_store.dart';
import 'package:liberated_bread_mobile/services/soap_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/tls_trust.dart';
import 'package:liberated_bread_mobile/services/ws_control_service.dart';
import 'package:liberated_bread_mobile/widgets/device_failure.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';

final _tv = NetworkDevice(
  host: '10.0.0.9',
  name: 'Lounge TV',
  port: 7345,
  sources: const {NetworkDiscoverySource.mdns},
  discoveredAt: DateTime.utc(2026),
);

NetworkActionDto _action(
  String role,
  String command, {
  String transport = 'http',
  List<String> userParams = const [],
}) => NetworkActionDto(
  role: role,
  commandName: command,
  transport: transport,
  userParams: userParams,
  readBack: const [],
  credentials: const [],
  instanceParams: const [],
);

NetworkEntityDto _entity(
  String name,
  String platform,
  List<NetworkActionDto> actions, {
  String stateCommand = '',
  String? transport,
}) => NetworkEntityDto(
  name: name,
  platform: platform,
  stateCommand: stateCommand,
  transport: transport,
  options: const [],
  isInstanced: false,
  actions: actions,
);

/// A codec that sends each command to `/<its name>` with its values as the
/// body, so the TV below can tell them apart.
FakeSpecCodec _codec() => FakeSpecCodec()
  ..networkHttpRequest = (name, values) =>
      HttpRequestDto(method: 'PUT', path: '/$name', body: jsonEncode(values));

/// A sender whose WebSocket is the test's: what it is asked is answered from
/// [reply], and what it is sent is kept.
class _SocketSender extends NetworkCommandSender {
  bool canAsk = true;
  bool refuses = false;
  Object? reply;
  final asked = <String>[];
  final sent = <(String, Map<String, String>)>[];

  _SocketSender(FakeSpecCodec codec, HttpControlClient http)
    : super(
        host: _tv.host,
        discoveredControlPort: null,
        devicePort: null,
        ssdpTargets: const [],
        capabilities: null,
        specYaml: 'yaml',
        codec: codec,
        http: http,
        soap: SoapControlClient(
          httpClient: MockClient((r) async => fail('no SOAP')),
        ),
        kasa: KasaControlClient(codec),
        rabbitAir: RabbitAirControlClient(codec),
        ecp2: Ecp2ControlService(),
      );

  @override
  Future<bool> canAskWebsocket() async => canAsk;

  @override
  Future<Object?> askWebsocket(String uri) async {
    asked.add(uri);
    return reply ?? (throw const WsConnectionException('no answer'));
  }

  @override
  Future<void> sendAction(
    NetworkActionDto action,
    Map<String, String> rawValues, {
    SoapDeviceDescription? description,
    String? rabbitAirKey,
    bool confirmed = false,
  }) async {
    if (refuses) throw const WsConnectionException('gone');
    sent.add((action.commandName, rawValues));
  }
}

void main() {
  late InMemorySettingsStore secrets;
  late SharedPreferences prefs;
  late List<({String command, Map<String, dynamic> values})> sent;

  setUp(() async {
    secrets = InMemorySettingsStore();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    sent = [];
  });

  Future<void> open(
    WidgetTester tester, {
    required FakeSpecCodec codec,
    required NetworkControls controls,
    FutureOr<Object?> Function(String command, Map<String, dynamic> values)?
    answer,
    _SocketSender? sender,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          specCodecProvider.overrideWithValue(codec),
          settingsStoreProvider.overrideWithValue(secrets),
          sharedPreferencesProvider.overrideWithValue(prefs),
          if (sender != null)
            networkCommandSenderFactoryProvider.overrideWithValue(
              ({required device, required specYaml, capabilities}) => sender,
            ),
          httpControlClientProvider.overrideWithValue(
            HttpControlClient(
              httpClient: MockClient((request) async {
                final command = request.url.path.substring(1);
                final values = request.body.isEmpty
                    ? <String, dynamic>{}
                    : jsonDecode(request.body) as Map<String, dynamic>;
                sent.add((command: command, values: values));
                final reply = await answer?.call(command, values) ?? const {};
                return reply is int
                    ? http.Response('', reply)
                    : http.Response(jsonEncode(reply), 200);
              }),
            ),
          ),
        ],
        child: MaterialApp(
          home: NetworkDeviceScreen(device: _tv, controls: controls),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('pairing by a PIN', () {
    const pairing = NetworkPinPairingDto(
      credential: 'token',
      startCommand: 'start',
      confirmCommand: 'confirm',
      cancelCommand: 'cancel',
      replyPath: 'ITEM.TOKEN',
      pinParam: 'pin',
      echoes: [
        NetworkReadBackDto(param: 'req', command: 'start', field: 'ITEM.REQ'),
      ],
    );
    final controls = NetworkControls(
      specYaml: 'yaml',
      entities: [
        _entity('Mute', 'button', [_action('press', 'mute')]),
        _entity(
          'Volume',
          'sensor',
          const [],
          stateCommand: 'get_volume',
          transport: 'http',
        ),
      ],
    );
    FakeSpecCodec codec() =>
        FakeSpecCodec(
            networkEntities: (_) => controls.entities,
            networkCredentials: const [
              NetworkCredentialDto(
                name: 'token',
                neededBy: ['mute'],
                mustBeAskedFor: false,
              ),
            ],
          )
          ..pinPairing = pairing
          ..networkHttpRequest = _codec().networkHttpRequest;
    Object started() => {
      'STATUS': {'RESULT': 'SUCCESS'},
      'ITEM': {'REQ': 42},
    };
    Object refused(String why) => {
      'STATUS': {'RESULT': why},
    };
    Future<String?> held() async => (await DeviceCredentialStore(
      secrets,
    ).credentials(_tv.credentialIdentity))['token'];

    Future<void> enter(WidgetTester tester, String pin) async {
      await tester.enterText(find.byType(TextField), pin);
      await tester.tap(find.text('Finish pairing'));
      await tester.pumpAndSettle();
    }

    testWidgets('a PIN from the screen is traded for the stored key', (
      tester,
    ) async {
      await open(
        tester,
        codec: codec(),
        controls: controls,
        answer: (command, values) => switch (command) {
          'start' => started(),
          'confirm' when values['pin'] == '1234' => {
            'STATUS': {'RESULT': 'SUCCESS'},
            'ITEM': {'TOKEN': 'abc'},
          },
          'confirm' => refused('PAIRING_DENIED'),
          _ => null,
        },
      );
      // Nothing it would refuse is asked of a TV that has not paired.
      expect(sent, isEmpty);

      await tester.tap(find.text('Show PIN on the TV'));
      await tester.pumpAndSettle();
      await enter(tester, '9999');
      expect(find.textContaining('not the PIN on the TV'), findsOneWidget);
      expect(await held(), isNull);

      await enter(tester, '1234');
      expect(sent.map((s) => s.command), [
        'start',
        'confirm',
        'confirm',
        'get_volume',
      ]);
      expect(sent[2].values, {'req': '42', 'pin': '1234'});
      expect(await held(), 'abc');
      expect(find.textContaining('Pair with this TV'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('leaving takes the PIN off the TV', (tester) async {
      await open(
        tester,
        codec: codec(),
        controls: controls,
        answer: (command, _) => command == 'start' ? started() : null,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(sent, isEmpty);

      await open(
        tester,
        codec: codec(),
        controls: controls,
        answer: (command, _) => command == 'start' ? started() : null,
      );
      await tester.tap(find.text('Show PIN on the TV'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      expect(sent.last.command, 'cancel');
      expect(sent.last.values, {'req': '42'});
    });

    testWidgets('leaving while the TV puts up the PIN takes it off too', (
      tester,
    ) async {
      final slow = Completer<Object?>();
      await open(
        tester,
        codec: codec(),
        controls: controls,
        answer: (command, _) => command == 'start' ? slow.future : null,
      );
      await tester.tap(find.text('Show PIN on the TV'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(sent.map((s) => s.command), ['start']);

      slow.complete(started());
      await tester.pumpAndSettle();
      expect(sent.last.command, 'cancel');
      expect(sent.last.values, {'req': '42'});
    });

    testWidgets('a key the TV issues after the screen closed is kept', (
      tester,
    ) async {
      final slow = Completer<Object?>();
      await open(
        tester,
        codec: codec(),
        controls: controls,
        answer: (command, _) => command == 'start' ? started() : slow.future,
      );
      await tester.tap(find.text('Show PIN on the TV'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.text('Finish pairing'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());

      slow.complete({
        'STATUS': {'RESULT': 'SUCCESS'},
        'ITEM': {'TOKEN': 'abc'},
      });
      await tester.pumpAndSettle();
      expect(await held(), 'abc');
      expect(sent.map((s) => s.command), isNot(contains('cancel')));
    });

    testWidgets('a refusal that carries a key is still a refusal', (
      tester,
    ) async {
      await open(
        tester,
        codec: codec(),
        controls: controls,
        answer: (command, _) => command == 'start'
            ? started()
            : {
                'STATUS': {'RESULT': 'PAIRING_DENIED'},
                'ITEM': {'TOKEN': 'abc'},
              },
      );
      await tester.tap(find.text('Show PIN on the TV'));
      await tester.pumpAndSettle();
      await enter(tester, '9999');
      expect(find.textContaining('not the PIN on the TV'), findsOneWidget);
      expect(await held(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    for (final (why, says) in [
      ('BLOCKED', 'already pairing with something'),
      ('MAX_CHALLENGES_EXCEEDED', 'Too many wrong PINs'),
    ]) {
      testWidgets('a TV that answers $why says so', (tester) async {
        await open(
          tester,
          codec: codec(),
          controls: controls,
          answer: (command, _) => refused(why),
        );
        await tester.tap(find.text('Show PIN on the TV'));
        await tester.pumpAndSettle();
        expect(find.textContaining(says), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Show PIN on the TV'), findsOneWidget);
      });
    }

    testWidgets('a key the TV has forgotten offers to pair again', (
      tester,
    ) async {
      await DeviceCredentialStore(
        secrets,
      ).save(_tv.credentialIdentity, 'token', 'old');
      await open(
        tester,
        codec: codec(),
        controls: controls,
        answer: (command, _) =>
            command == 'mute' ? refused('REQUIRES_PAIRING') : null,
      );
      expect(find.textContaining('Pair with this TV'), findsNothing);
      await tester.tap(find.text('Mute'));
      await tester.pumpAndSettle();
      expect(find.text('Pair with this TV again'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('opening an app', () {
    NetworkControls controls({String? takes}) => NetworkControls(
      specYaml: 'yaml',
      entities: [
        _entity('Mute', 'button', [_action('press', 'mute')]),
        _entity('Source', 'select', [
          _action('select_option', 'source', userParams: ['source']),
        ]),
      ],
      appLauncher: takes == null
          ? null
          : _action('launch_app', 'launch_app', userParams: [takes]),
    );
    Finder field() => find.widgetWithText(TextField, 'Other app link or id');

    testWidgets('one typed is opened, and offered again next time', (
      tester,
    ) async {
      final store = SavedNetworkDeviceStore(prefs);
      await SavedNetworkDevicesNotifier(store).touch(_tv);
      final launches = controls(takes: 'app_id');
      Object? answer(String command, Map<String, dynamic> values) =>
          values['app_id'] == 'missing' ? 404 : null;
      await open(tester, codec: _codec(), controls: launches, answer: answer);

      await tester.tap(find.text('Web browser'));
      await tester.pumpAndSettle();
      expect(sent.single.command, 'launch_app');
      expect(sent.single.values, {'app_id': 'org.tizen.browser'});

      await tester.enterText(field(), 'missing');
      await tester.tap(find.byTooltip('Open app'));
      await tester.pumpAndSettle();
      expect(find.textContaining('did not find that app'), findsOneWidget);
      expect(store.load().single.recentApps, isEmpty);

      await tester.enterText(field(), ' 1234 ');
      await tester.tap(find.byTooltip('Open app'));
      await tester.pumpAndSettle();
      expect(sent.last.values, {'app_id': '1234'});
      expect(store.load().single.recentApps, ['1234']);

      await tester.tap(find.widgetWithText(ActionChip, '1234'));
      await tester.pumpAndSettle();
      expect(sent, hasLength(4));
    });

    testWidgets('a device that cannot has no card, and an empty list says so', (
      tester,
    ) async {
      await open(tester, codec: _codec(), controls: controls());
      expect(find.text('Open an app'), findsNothing);
      expect(
        find.text('This device did not list any choices.'),
        findsOneWidget,
      );
    });
  });

  group('over a WebSocket', () {
    late _SocketSender sender;
    setUp(() => sender = _SocketSender(_codec(), HttpControlClient()));

    NetworkActionDto action(String role, String command, [String? takes]) =>
        _action(role, command, transport: 'websocket', userParams: [?takes]);
    final keyboard = NetworkControls(
      specYaml: 'yaml',
      entities: [
        _entity('Keyboard', 'text', [
          action('submit', 'insert_text', 'text'),
          action('enter', 'send_enter'),
        ]),
      ],
    );

    testWidgets('text goes whole, once, when it is sent', (tester) async {
      await open(tester, codec: _codec(), controls: keyboard, sender: sender);
      final field = find.byType(TextField);
      await tester.enterText(field, 'hello');
      await tester.pumpAndSettle();
      expect(sender.sent, isEmpty);

      sender.refuses = true;
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(find.text('hello'), findsOneWidget, reason: 'nothing was typed');

      sender.refuses = false;
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(sender.sent.single.$1, 'insert_text');
      expect(sender.sent.single.$2, {'text': 'hello'});
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);

      await tester.tap(find.byTooltip('Enter'));
      await tester.pumpAndSettle();
      expect(sender.sent.last.$1, 'send_enter');
      expect(find.byTooltip('Backspace'), findsNothing);
    });

    final volume = NetworkControls(
      specYaml: 'yaml',
      entities: [
        NetworkEntityDto(
          name: 'Volume',
          platform: 'number',
          stateCommand: '',
          options: const [],
          isInstanced: false,
          setpointMin: 0,
          setpointMax: 100,
          stateSource: const QuerySourceDto(
            method: '',
            path: '',
            item: '',
            valueAttribute: 'volume',
            socketUri: 'ssap://audio/getVolume',
          ),
          actions: [action('set_value', 'set_volume', 'volume')],
        ),
        NetworkEntityDto(
          name: 'Mute',
          key: 'mute',
          platform: 'button',
          stateCommand: '',
          options: const [],
          isInstanced: false,
          actions: [action('press', 'mute')],
        ),
      ],
    );

    for (final (shape, reply) in [
      ('flat', {'volume': 12}),
      (
        'nested',
        {
          'volumeStatus': {'volume': 12},
        },
      ),
    ]) {
      testWidgets('a $shape volume is read, and again after a change', (
        tester,
      ) async {
        sender.reply = reply;
        await open(tester, codec: _codec(), controls: volume, sender: sender);
        expect(find.text('12'), findsOneWidget);
        sender.reply = {'volume': 0};
        await tester.tap(find.text('Mute'));
        await tester.pumpAndSettle();
        expect(find.text('0'), findsOneWidget);
      });
    }

    testWidgets('a TV that would prompt is not asked, nor silence an error', (
      tester,
    ) async {
      sender.canAsk = false;
      await open(tester, codec: _codec(), controls: volume, sender: sender);
      expect(sender.asked, isEmpty);
      expect(find.text('Unknown'), findsOneWidget);

      sender.canAsk = true;
      await tester.tap(find.text('Mute'));
      await tester.pumpAndSettle();
      expect(sender.asked, hasLength(1));
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.byType(DeviceFailure), findsNothing);
    });
  });
}
