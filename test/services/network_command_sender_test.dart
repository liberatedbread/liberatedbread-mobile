// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The extracted send pipeline, driven headlessly — the point of the
// extraction. The screen tests keep pinning the same behaviour through the
// widget; these pin the service's own contract: the signed session as a
// Roku's PRIMARY path with plain ECP as the fallback, the memoized
// unavailability behind that, and the errors a headless caller can now reach
// that a screen's load path used to make impossible.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/action_confirmation.dart';
import 'package:liberated_bread_mobile/core/error_text.dart';
import 'package:liberated_bread_mobile/services/settings_store.dart';
import 'package:liberated_bread_mobile/services/tls_trust.dart';
import 'package:liberated_bread_mobile/services/ecp2_control_service.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/kasa_control_service.dart';
import 'package:liberated_bread_mobile/services/limitlessled_control_service.dart';
import 'package:liberated_bread_mobile/services/philips_air_control_service.dart';
import 'package:liberated_bread_mobile/services/plain_lan_control_service.dart';
import 'package:liberated_bread_mobile/services/yeelight_control_service.dart';
import 'package:liberated_bread_mobile/services/mqtt_session.dart';
import 'package:liberated_bread_mobile/services/ws_control_service.dart';
import 'package:liberated_bread_mobile/services/network_command_sender.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_control_service.dart';
import 'package:liberated_bread_mobile/services/soap_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_ecp2_socket.dart';
import '../fakes/scripted_ws_socket.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/scripted_mqtt_socket.dart';

NetworkActionDto action(
  String role,
  String command, {
  String transport = 'http',
}) => NetworkActionDto(
  role: role,
  commandName: command,
  transport: transport,
  userParams: const [],
  readBack: const [],
  credentials: const [],
  instanceParams: const [],
);

class _RecordingPlainLan extends PlainLanControlClient {
  _RecordingPlainLan(super.codec);
  final sent = <({String host, PlainLanRequestDto request})>[];

  @override
  Future<Map<String, String>> send(
    String host,
    PlainLanRequestDto request,
  ) async {
    sent.add((host: host, request: request));
    return const {};
  }
}

class _RecordingYeelight extends YeelightControlClient {
  _RecordingYeelight(super.codec);
  final sent = <({String host, int port, YeelightRequestDto request})>[];

  @override
  Future<YeelightReplyDto> send(
    String host,
    int port,
    YeelightRequestDto request,
  ) async {
    sent.add((host: host, port: port, request: request));
    return const YeelightReplyDto(answersRequest: true, fields: {});
  }
}

class _RecordingLimitlessled extends LimitlessledControlClient {
  final sent = <({String host, int port})>[];

  @override
  Future<void> send(
    String host,
    int port,
    List<LimitlessledFrameDto> frames,
  ) async {
    sent.add((host: host, port: port));
  }
}

class _RecordingPhilipsAir extends PhilipsAirControlClient {
  final sent = <({int port, String command, Map<String, String> values})>[];

  @override
  Future<void> sendCommand(
    String host,
    int port, {
    required String specYaml,
    required String commandName,
    required Map<String, String> values,
  }) async {
    sent.add((port: port, command: commandName, values: values));
  }
}

void main() {
  final codec = FakeSpecCodec();

  // The ecp2 capability as the resolver hands it over for a real Roku:
  // the spec's own block plus its declared 8060.
  const rokuCapabilities = NetworkCapabilitiesDto(
    mqttClientIdGenerated: false,
    signedSession: 'ecp2',
    defaultPort: 8060,
    tlsSelfSigned: false,
    // As roku-ecp.yaml declares: a Roku serves its control paths only on 8060
    // whatever its SSDP LOCATION carried.
    advertisedPortUnreliable: true,
  );

  NetworkCommandSender sender({
    MockClient? httpClient,
    Ecp2ControlService? ecp2,
    int? discoveredControlPort = 8060,
    List<String> ssdpTargets = const ['roku:ecp'],
    NetworkCapabilitiesDto? capabilities = rokuCapabilities,
    int? devicePort,
    MqttConnect? mqttConnect,
    Map<String, String> storedCredentials = const {},
    WsConnect? wsConnect,
    String? wsCredential,
    Future<void> Function(String, String)? onCredentialIssued,
    SpecCodec? withCodec,
    TlsTrust? trust,
    KasaExchange? kasaExchange,
    RabbitAirExchange? rabbitAirExchange,
  }) => NetworkCommandSender(
    mqttConnect: mqttConnect,
    wsConnect: wsConnect,
    wsCredential: wsCredential,
    onCredentialIssued: onCredentialIssued,
    host: '192.0.2.9',
    discoveredControlPort: discoveredControlPort,
    devicePort: devicePort,
    ssdpTargets: ssdpTargets,
    capabilities: capabilities,
    specYaml: 'yaml',
    codec: withCodec ?? codec,
    http: HttpControlClient(
      httpClient:
          httpClient ?? MockClient((request) async => http.Response('', 200)),
      trust: trust,
    ),
    soap: SoapControlClient(
      httpClient: MockClient(
        (request) async => fail('no SOAP exchange belongs in this test'),
      ),
    ),
    kasa: KasaControlClient(codec, exchange: kasaExchange),
    rabbitAir: RabbitAirControlClient(codec, exchange: rabbitAirExchange),
    ecp2:
        ecp2 ??
        Ecp2ControlService(
          connector: (host, port) async =>
              throw const Ecp2Exception('no ECP2 in this test'),
        ),
  )..useCredentials(() async => storedCredentials);

  test(
    'an http action renders through the codec and posts the result',
    () async {
      final received = <http.Request>[];
      final s = sender(
        httpClient: MockClient((request) async {
          received.add(request);
          return http.Response('', 200);
        }),
      );
      await s.sendAction(action('turn_off', 'press_power_off'), {});
      expect(received.single.url.path, '/fake/press_power_off');
    },
  );

  test('a Twinkly is logged in to before it is sent anything', () async {
    final paths = <String>[];
    final s = sender(
      capabilities: const NetworkCapabilitiesDto(
        mqttClientIdGenerated: false,
        signedSession: 'xled',
        tlsSelfSigned: false,
        advertisedPortUnreliable: false,
      ),
      withCodec: FakeSpecCodec()
        ..networkHttpRequest = (_, _) => const HttpRequestDto(
          method: 'POST',
          path: '/xled/v1/led/mode',
          body: '{}',
        ),
      httpClient: MockClient((request) async {
        paths.add(request.url.path);
        return http.Response(
          '{"authentication_token": "t", "challenge-response": "r"}',
          200,
        );
      }),
    );
    await s.sendAction(action('turn_on', 'turn_on'), {});
    expect(paths, ['/xled/v1/login', '/xled/v1/verify', '/xled/v1/led/mode']);
  });

  test('what a command carries back is read from the device first', () async {
    final asked = <String>[];
    final rendering = FakeSpecCodec()
      ..networkHttpRequest = (name, values) => HttpRequestDto(
        method: name == 'set_input' ? 'PUT' : 'GET',
        path: '/$name',
        body: name == 'set_input' ? jsonEncode(values) : '',
      );
    final s = sender(
      capabilities: null,
      withCodec: rendering,
      httpClient: MockClient((request) async {
        asked.add('${request.url.path} ${request.body}');
        return http.Response('{"ITEMS": [{"HASHVAL": 77}]}', 200);
      }),
    );
    NetworkReadBackDto back(String param, String field) =>
        NetworkReadBackDto(param: param, command: 'get_input', field: field);
    await s.sendAction(
      NetworkActionDto(
        role: 'select_option',
        commandName: 'set_input',
        transport: 'http',
        userParams: const ['input'],
        // One question answers both.
        readBack: [
          back('hash', 'ITEMS[0].HASHVAL'),
          back('gone', 'ITEMS[1].HASHVAL'),
        ],
        credentials: const [],
        instanceParams: const [],
      ),
      {'input': 'HDMI-1'},
    );
    expect(asked, ['/get_input ', '/set_input {"input":"HDMI-1","hash":"77"}']);
  });

  for (final (verdict, thrown) in [
    ('SUCCESS', null),
    ('REQUIRES_PAIRING', isA<ControlRefusedException>()),
    ('failure', isA<HttpControlException>()),
    ('a word nobody has seen', isA<HttpControlException>()),
  ]) {
    for (final refusing in ['get_input', 'set_input']) {
      test('$refusing answering 200 and $verdict is held to it', () async {
        final asked = <String>[];
        final s = sender(
          capabilities: null,
          ssdpTargets: const [],
          withCodec: FakeSpecCodec()
            ..networkHttpRequest = (name, values) =>
                HttpRequestDto(method: 'GET', path: '/$name', body: ''),
          httpClient: MockClient((request) async {
            final name = request.url.path.substring(1);
            asked.add(name);
            final result = name == refusing ? verdict : 'SUCCESS';
            return http.Response(
              '{"STATUS": {"RESULT": "$result"}, "ITEMS": [{"HASHVAL": 7}]}',
              200,
            );
          }),
        );
        final sent = s.sendAction(
          const NetworkActionDto(
            role: 'select_option',
            commandName: 'set_input',
            transport: 'http',
            userParams: [],
            readBack: [
              NetworkReadBackDto(
                param: 'hash',
                command: 'get_input',
                field: 'ITEMS[0].HASHVAL',
              ),
            ],
            credentials: [],
            instanceParams: [],
          ),
          {},
        );
        await expectLater(sent, thrown == null ? completes : throwsA(thrown));
        expect(asked.last, thrown == null ? 'set_input' : refusing);
      });
    }
  }

  test(
    'a roku is driven over the signed session, opened once and reused',
    () async {
      final socket = AutoEcp2Socket();
      var connects = 0;
      // Render real ECP keypress paths — the session translates the path to
      // its ECP2 verb, and a path it does not know falls back to plain.
      final ecpCodec = FakeSpecCodec()
        ..networkHttpRequest = (name, values) => HttpRequestDto(
          method: 'POST',
          path: name == 'press_power_off'
              ? '/keypress/PowerOff'
              : '/keypress/PowerOn',
          body: '',
        );
      final s = NetworkCommandSender(
        host: '192.0.2.9',
        discoveredControlPort: 8060,
        devicePort: null,
        ssdpTargets: const ['roku:ecp'],
        capabilities: rokuCapabilities,
        specYaml: 'yaml',
        codec: ecpCodec,
        http: HttpControlClient(
          httpClient: MockClient((request) async {
            fail('a Roku must not take the plain path when the session is up');
          }),
        ),
        soap: SoapControlClient(
          httpClient: MockClient(
            (request) async => fail('no SOAP exchange belongs in this test'),
          ),
        ),
        kasa: KasaControlClient(ecpCodec),
        rabbitAir: RabbitAirControlClient(ecpCodec),
        ecp2: Ecp2ControlService(
          connector: (host, port) async {
            connects++;
            socket.begin();
            return socket;
          },
        ),
      );
      await s.sendAction(action('turn_off', 'press_power_off'), {});
      await s.sendAction(action('turn_on', 'press_power_on'), {});
      expect(connects, 1, reason: 'the session is opened once and reused');
      await s.close();
    },
  );

  test(
    'a spec that says its announcement lies is pinned to the declared port',
    () {
      // A Roku advertised 7250 in the field and serves control only on 8060.
      expect(sender(discoveredControlPort: 7250).controlPort, 8060);

      // The Envoy is the same fact without the Roku: its mDNS answer still says
      // 80 while firmware 8.x serves the API only over 443 and refuses 80
      // outright. Expressing this as "is this a Roku" is what left the one
      // HTTPS device in the catalogue connecting to a closed port.
      expect(
        sender(
          discoveredControlPort: 80,
          ssdpTargets: const [],
          capabilities: const NetworkCapabilitiesDto(
            mqttClientIdGenerated: false,
            defaultPort: 443,
            defaultScheme: 'https',
            advertisedPortUnreliable: true,
            tlsSelfSigned: true,
            tlsVerification: 'trust_on_first_use',
          ),
        ).controlPort,
        443,
      );

      // And a device whose announcement is trustworthy — the normal case — is
      // still reached where it said it is.
      expect(
        sender(
          discoveredControlPort: 7250,
          ssdpTargets: const [],
          capabilities: null,
        ).controlPort,
        7250,
      );
    },
  );

  test(
    'close waits for a TLS registration it is about to release (R-037)',
    () async {
      // The sender records its registration BEFORE the registration is made:
      // the pin read is awaited inside useTlsPolicy. A close landing in that
      // gap released a registration that had not happened yet — the count went
      // negative, the entry was dropped, and the registration then landed with
      // nobody left to release it, keeping a pinned policy and a
      // blanket-trusted host for the life of the process on a client every
      // screen shares.
      final gate = Completer<void>();
      final s = sender(
        trust: TlsTrust(CertificatePinStore(_GatedPinStore(gate))),
        ssdpTargets: const [],
        capabilities: const NetworkCapabilitiesDto(
          mqttClientIdGenerated: false,
          defaultPort: 443,
          defaultScheme: 'https',
          advertisedPortUnreliable: true,
          tlsSelfSigned: true,
          tlsVerification: 'trust_on_first_use',
        ),
      );

      final sending = s.sendAction(action('turn_off', 'press_power_off'), {});
      await Future<void>.delayed(const Duration(milliseconds: 10));

      var closed = false;
      final closing = s.close().then((_) => closed = true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        closed,
        isFalse,
        reason: 'close cannot release a registration still being made',
      );

      gate.complete();
      await sending.catchError((Object _) {});
      await closing;
      expect(closed, isTrue);
    },
  );

  test('a refusal on a non-roku stays a refusal', () async {
    final s = sender(
      httpClient: MockClient((request) async => http.Response('denied', 403)),
      ssdpTargets: const ['urn:some:other:device'],
      capabilities: null,
    );
    await expectLater(
      s.sendAction(action('turn_off', 'press_power_off'), {}),
      throwsA(isA<ControlRefusedException>()),
    );
  });

  test('a failed session open is remembered, not retried per send', () async {
    var connects = 0;
    final s = sender(
      httpClient: MockClient((request) async => http.Response('denied', 403)),
      ecp2: Ecp2ControlService(
        connector: (host, port) async {
          connects++;
          throw const Ecp2Exception('TV asleep');
        },
      ),
    );
    for (var i = 0; i < 2; i++) {
      await expectLater(
        s.sendAction(action('turn_off', 'press_power_off'), {}),
        throwsA(isA<ControlRefusedException>()),
      );
    }
    expect(connects, 1, reason: 'unavailability is memoized');
  });

  /// The keypress codec the ECP2 tests below share: real ECP paths, which the
  /// session translates to its verbs.
  FakeSpecCodec keypressCodec() => FakeSpecCodec()
    ..networkHttpRequest = (name, values) => HttpRequestDto(
      method: 'POST',
      path: name == 'press_power_off' ? '/keypress/PowerOff' : '/keypress/On',
      body: '',
    );

  /// A Roku sender whose ECP2 connector hands out a fresh auto-answering
  /// socket per connect (recorded in [sockets]) and whose plain path counts
  /// its hits in [plainHits] — 403, as a Limited-mode set answers.
  NetworkCommandSender rokuSender({
    required List<AutoEcp2Socket> sockets,
    required List<int> plainHits,
    bool Function()? tvUp,
  }) {
    final ecpCodec = keypressCodec();
    return NetworkCommandSender(
      host: '192.0.2.9',
      discoveredControlPort: 8060,
      devicePort: null,
      ssdpTargets: const ['roku:ecp'],
      capabilities: rokuCapabilities,
      specYaml: 'yaml',
      codec: ecpCodec,
      http: HttpControlClient(
        httpClient: MockClient((request) async {
          plainHits.add(403);
          return http.Response('denied', 403);
        }),
      ),
      soap: SoapControlClient(
        httpClient: MockClient(
          (request) async => fail('no SOAP exchange belongs in this test'),
        ),
      ),
      kasa: KasaControlClient(ecpCodec),
      rabbitAir: RabbitAirControlClient(ecpCodec),
      ecp2: Ecp2ControlService(
        connector: (host, port) async {
          if (tvUp != null && !tvUp()) {
            throw const Ecp2Exception(
              'the device sent no authenticate challenge',
            );
          }
          final socket = AutoEcp2Socket();
          sockets.add(socket);
          socket.begin();
          return socket;
        },
      ),
    );
  }

  /// The TV reboots, sleeps or the Wi-Fi blips: its WebSocket closes and the
  /// session marks itself dead. Serving that session anyway sent every later
  /// press down the plain path, which a Limited-mode set refuses — the set
  /// was uncontrollable until the screen was closed and reopened.
  test('a session the device dropped is reopened on the next send', () async {
    final sockets = <AutoEcp2Socket>[];
    final plainHits = <int>[];
    final s = rokuSender(sockets: sockets, plainHits: plainHits);
    addTearDown(s.close);

    await s.sendAction(action('turn_off', 'press_power_off'), {});
    expect(sockets, hasLength(1));

    // The device's end goes away.
    await sockets.single.close();
    await pumpEventQueue();

    await s.sendAction(action('turn_on', 'press_power_on'), {});
    expect(
      sockets,
      hasLength(2),
      reason: 'the dead session is replaced, not served',
    );
    expect(
      sockets.last.sent.map((f) => f['request']),
      contains('key-press'),
      reason: 'the press rode the fresh session',
    );
    expect(
      plainHits,
      isEmpty,
      reason: 'a Limited-mode set never sees the plain fallback',
    );
  });

  /// A device that authenticated once speaks ECP2. Failing to open the
  /// REPLACEMENT — the TV is still rebooting — must not latch "no ECP2
  /// here", or the set is back on the permanent fallback the reopen ends.
  test('a proven device\'s failed reopen is retried, not latched', () async {
    final sockets = <AutoEcp2Socket>[];
    final plainHits = <int>[];
    var tvUp = true;
    final s = rokuSender(
      sockets: sockets,
      plainHits: plainHits,
      tvUp: () => tvUp,
    );
    addTearDown(s.close);

    await s.sendAction(action('turn_off', 'press_power_off'), {});
    await sockets.single.close();
    await pumpEventQueue();

    // Still rebooting: the reopen fails and THIS press falls back (and is
    // refused, honestly).
    tvUp = false;
    await expectLater(
      s.sendAction(action('turn_on', 'press_power_on'), {}),
      throwsA(isA<ControlRefusedException>()),
    );
    expect(plainHits, hasLength(1));

    // Back up: the next press reconnects instead of staying on the fallback.
    tvUp = true;
    await s.sendAction(action('turn_on', 'press_power_on'), {});
    expect(sockets, hasLength(2), reason: 'reopened once the set was back');
    expect(plainHits, hasLength(1), reason: 'no further fallback');
  });

  test(
    'a device that advertised no control port fails the http send visibly',
    () async {
      final s = sender(
        discoveredControlPort: null,
        ssdpTargets: const [],
        capabilities: null,
      );
      await expectLater(
        s.sendAction(action('turn_off', 'press_power_off'), {}),
        throwsA(isA<SoapTransportException>()),
      );
    },
  );

  test('the spec\'s port is the fallback when discovery carried none', () async {
    // 67 specs declare `identification.default_port`, and it was read for
    // nothing but the Roku pin. A device added by hand, or found by a
    // transport that carries an address and no port, failed every send with
    // "did not advertise a control port" while its own spec said which port to
    // use. Discovery still wins where it has an answer — the assertion below —
    // because a device that told us where it is knows better than a default.
    Uri? sent;
    final s = sender(
      httpClient: MockClient((request) async {
        sent = request.url;
        return http.Response('', 200);
      }),
      discoveredControlPort: null,
      ssdpTargets: const [],
      capabilities: const NetworkCapabilitiesDto(
        mqttClientIdGenerated: false,
        defaultPort: 8081,
        tlsSelfSigned: false,
        advertisedPortUnreliable: false,
      ),
    );
    await s.sendAction(action('turn_off', 'press_power_off'), {});
    expect(sent?.port, 8081);
  });

  test('a discovered port still beats the spec on a non-roku', () {
    expect(
      sender(
        discoveredControlPort: 7250,
        ssdpTargets: const [],
        capabilities: const NetworkCapabilitiesDto(
          mqttClientIdGenerated: false,
          defaultPort: 80,
          tlsSelfSigned: false,
          advertisedPortUnreliable: false,
        ),
      ).controlPort,
      7250,
    );
  });

  test('a soap action without a fetched description fails visibly', () async {
    final s = sender();
    await expectLater(
      s.sendAction(action('turn_off', 'crockpot_off', transport: 'soap'), {}),
      throwsA(isA<SoapTransportException>()),
    );
  });

  test('transport independence matches the soap-serialization rule', () {
    expect(
      NetworkCommandSender.isIndependentTransport(
        action('press', 'x', transport: 'http'),
      ),
      isTrue,
    );
    expect(
      NetworkCommandSender.isIndependentTransport(
        action('press', 'x', transport: 'tcp-json'),
      ),
      isTrue,
    );
    expect(
      NetworkCommandSender.isIndependentTransport(
        action('press', 'x', transport: 'udp'),
      ),
      isTrue,
    );
    expect(
      NetworkCommandSender.isIndependentTransport(
        action('press', 'x', transport: 'soap'),
      ),
      isFalse,
    );
    expect(
      NetworkCommandSender.isIndependentTransport(
        action('press', 'x', transport: NetworkCommandSender.yeelightTransport),
      ),
      isTrue,
    );
    expect(
      NetworkCommandSender.isIndependentTransport(
        action(
          'press',
          'x',
          transport: NetworkCommandSender.limitlessledTransport,
        ),
      ),
      isTrue,
    );
  });

  group('the handlers that share a declared transport with another vendor', () {
    NetworkCommandSender routed({
      required _RecordingYeelight yeelight,
      required _RecordingLimitlessled limitlessled,
      _RecordingPhilipsAir? philipsAir,
      NetworkCapabilitiesDto? capabilities,
      int? devicePort,
    }) => NetworkCommandSender(
      host: '192.0.2.9',
      discoveredControlPort: null,
      devicePort: devicePort,
      ssdpTargets: const [],
      capabilities: capabilities,
      specYaml: 'yaml',
      codec: codec,
      http: HttpControlClient(
        httpClient: MockClient((request) async => fail('no HTTP here')),
      ),
      soap: SoapControlClient(
        httpClient: MockClient((request) async => fail('no SOAP here')),
      ),
      kasa: KasaControlClient(
        codec,
        exchange: (host, port, request, timeout) async =>
            fail('Kasa\'s cipher must not reach another vendor'),
      ),
      rabbitAir: RabbitAirControlClient(codec),
      ecp2: Ecp2ControlService(
        connector: (host, port) async =>
            throw const Ecp2Exception('no ECP2 in this test'),
      ),
      yeelight: yeelight,
      limitlessled: limitlessled,
      philipsAir: philipsAir,
    );

    test('a purifier action goes to its CoAP session on 5683', () async {
      final yeelight = _RecordingYeelight(codec);
      final limitlessled = _RecordingLimitlessled();
      final philipsAir = _RecordingPhilipsAir();
      await routed(
        yeelight: yeelight,
        limitlessled: limitlessled,
        philipsAir: philipsAir,
      ).sendAction(
        action(
          'select_option',
          'set_mode',
          transport: NetworkCommandSender.philipsAirTransport,
        ),
        {'mode': 'P'},
      );
      expect(philipsAir.sent.single.port, 5683);
      expect(philipsAir.sent.single.command, 'set_mode');
      expect(philipsAir.sent.single.values, containsPair('mode', 'P'));
      expect(yeelight.sent, isEmpty);
      expect(limitlessled.sent, isEmpty);
      expect(
        NetworkCommandSender.isIndependentTransport(
          action('x', 'x', transport: NetworkCommandSender.philipsAirTransport),
        ),
        isTrue,
      );
    });

    test('a send nobody was asked about goes nowhere', () async {
      const lights = NetworkActionDto(
        role: 'turn_on',
        commandName: 'power_on',
        transport: 'http',
        userParams: [],
        readBack: [],
        credentials: [],
        instanceParams: [],
        confirm: 'This lights the grill.',
      );
      var requests = 0;
      final s = sender(
        ssdpTargets: const [],
        capabilities: null,
        httpClient: MockClient((request) async {
          requests++;
          return http.Response('', 200);
        }),
      );
      await expectLater(
        s.sendAction(lights, const {}),
        throwsA(isA<UnconfirmedActionException>()),
      );
      expect(requests, 0);
      await s.sendAction(lights, const {}, confirmed: true);
      expect(requests, 1);
    });

    test('a handler-less action is rendered and sent as its body', () async {
      final yeelight = _RecordingYeelight(codec);
      final limitlessled = _RecordingLimitlessled();
      final plain = _RecordingPlainLan(codec);
      final sender = NetworkCommandSender(
        host: '192.0.2.9',
        discoveredControlPort: 7000,
        devicePort: 7000,
        ssdpTargets: const [],
        specYaml: 'yaml',
        codec: codec,
        http: HttpControlClient(
          httpClient: MockClient((request) async => fail('no HTTP here')),
        ),
        soap: SoapControlClient(
          httpClient: MockClient((request) async => fail('no SOAP here')),
        ),
        kasa: KasaControlClient(
          codec,
          exchange: (host, port, request, timeout) async =>
              fail('Kasa\'s cipher must not reach a WiZ bulb'),
        ),
        rabbitAir: RabbitAirControlClient(codec),
        ecp2: Ecp2ControlService(
          connector: (host, port) async =>
              throw const Ecp2Exception('no ECP2 in this test'),
        ),
        yeelight: yeelight,
        limitlessled: limitlessled,
        plainLan: plain,
      );
      for (final transport in const ['plain_udp_json', 'plain_tcp_text']) {
        await sender.sendAction(
          action('set_brightness', 'set_brightness', transport: transport),
          {'level': '40'},
        );
        expect(
          NetworkCommandSender.isIndependentTransport(
            action('x', 'x', transport: transport),
          ),
          isTrue,
        );
      }
      expect(codec.renderNetworkPlainCommandCalls, hasLength(2));
      expect(
        codec.renderNetworkPlainCommandCalls.first.values,
        containsPair('level', '40'),
      );
      // The request's own port (the spec's), never the one discovery saw.
      expect(plain.sent.map((s) => s.request.port), everyElement(38899));
      expect(plain.sent.map((s) => s.host), everyElement('192.0.2.9'));
      expect(yeelight.sent, isEmpty);
      expect(limitlessled.sent, isEmpty);
    });

    test('a Yeelight action goes down its own socket', () async {
      final yeelight = _RecordingYeelight(codec);
      final limitlessled = _RecordingLimitlessled();
      await routed(yeelight: yeelight, limitlessled: limitlessled).sendAction(
        action(
          'set_color',
          'set_rgb',
          transport: NetworkCommandSender.yeelightTransport,
        ),
        {'rgb': '255'},
      );
      expect(yeelight.sent.single.port, 55443, reason: 'the protocol\'s own');
      expect(limitlessled.sent, isEmpty);
    });

    test('a bridge action plays its frames at the bridge\'s port', () async {
      final yeelight = _RecordingYeelight(codec);
      final limitlessled = _RecordingLimitlessled();
      await routed(yeelight: yeelight, limitlessled: limitlessled).sendAction(
        action(
          'turn_on',
          'turn_on',
          transport: NetworkCommandSender.limitlessledTransport,
        ),
        {'zone': '2'},
      );
      expect(limitlessled.sent.single.port, 8899);
      expect(yeelight.sent, isEmpty);
    });

    test('a port the spec declares wins over the protocol default', () async {
      final limitlessled = _RecordingLimitlessled();
      await routed(
        yeelight: _RecordingYeelight(codec),
        limitlessled: limitlessled,
        capabilities: const NetworkCapabilitiesDto(
          mqttClientIdGenerated: false,
          defaultPort: 9000,
          tlsSelfSigned: false,
          advertisedPortUnreliable: false,
        ),
      ).sendAction(
        action(
          'turn_on',
          'turn_on',
          transport: NetworkCommandSender.limitlessledTransport,
        ),
        const {},
      );
      expect(limitlessled.sent.single.port, 9000);
    });
  });

  // A Kasa device answers every command, and says in the answer when it did
  // not do it: a bulb's brightness sent to a plug comes back "module not
  // support". The reply used to be thrown away, so the screen showed no error
  // and a group counted the command as sent.
  group('a Kasa command', () {
    Future<void> send(String reply) =>
        sender(
          kasaExchange: (host, port, request, timeout) async =>
              Uint8List.fromList(await codec.kasaEncodeFrame(json: reply)),
        ).sendAction(
          action(
            'set_brightness',
            'set_brightness',
            transport: NetworkCommandSender.kasaTransport,
          ),
          {'brightness': '40'},
        );

    test('the device refuses fails, in words for a person', () async {
      await expectLater(
        send(
          '{"smartlife.iot.smartbulb.lightingservice":'
          '{"err_code":-1,"err_msg":"module not support"}}',
        ),
        throwsA(
          isA<KasaRefusedException>()
              .having((e) => e, 'type', isA<KasaControlException>())
              .having(
                (e) => friendlyErrorText(e, fallback: 'generic'),
                'shown text',
                'The device refused that command '
                    '(module not support, error -1).',
              ),
        ),
      );
    });

    test('the device takes does not', () async {
      await send(
        '{"smartlife.iot.smartbulb.lightingservice":'
        '{"transition_light_state":{"brightness":40,"err_code":0}}}',
      );
    });
  });

  // The purifier answers every command too. Its refusal was not read either.
  group('a Rabbit Air command', () {
    const key = '0123456789abcdef0123456789abcdef';

    /// Send one to a purifier that answers it with [answer].
    Future<void> send(String answer) =>
        sender(
          rabbitAirExchange: (host, port, datagram, timeout) async {
            final request =
                jsonDecode(
                      await codec.rabbitAirDecryptDatagram(
                        userKey: key,
                        datagram: datagram,
                      ),
                    )
                    as Map;
            // Asked first, by every session.
            final said = request['cmd'] == 'time_sync'
                ? '"data":{"ts":1760000000}'
                : answer;
            return [
              Uint8List.fromList(
                await codec.rabbitAirEncryptDatagram(
                  userKey: key,
                  plaintext: '{"id":${request['id']},$said}',
                ),
              ),
            ];
          },
        ).sendAction(
          action(
            'turn_on',
            'set_power',
            transport: NetworkCommandSender.rabbitAirTransport,
          ),
          const {},
          rabbitAirKey: key,
        );

    test('the purifier refuses fails', () async {
      await expectLater(
        send('"error":true'),
        throwsA(isA<RabbitAirControlException>()),
      );
    });

    test('the purifier takes does not', () async {
      await send('"error":false,"data":{"power":true}');
    });
  });

  test('close is safe on a sender that never opened a session', () async {
    await sender().close();
  });

  // ── Credentials ───────────────────────────────────────────────────────────
  // A `credential:` parameter is a value the client was given, not one the
  // user picks and not one the device answers. These went to the MQTT render
  // and nowhere else, so the same parameter on any of the four other
  // transports silently had nothing to fill it.

  test('stored credentials reach every transport, not just mqtt', () async {
    final s = sender(storedCredentials: const {'username': 'nUP9k2sQ'});
    addTearDown(s.close);

    await s.sendAction(action('turn_off', 'press_power_off'), {});

    // `.last`, not `.single`: the fake codec is shared across this file's
    // tests and records every render.
    expect(
      codec.renderNetworkHttpCommandCalls.last.values,
      containsPair('username', 'nUP9k2sQ'),
    );
  });

  test('the caller wins over the store for the same name', () async {
    // A read-back value the send just fetched is more current than anything a
    // store holds, and a value the user typed into a control is the point of
    // the control.
    final s = sender(storedCredentials: const {'level': 'stored'});
    addTearDown(s.close);

    await s.sendAction(action('set_brightness', 'set_level'), const {
      'level': 'picked',
    });

    expect(
      codec.renderNetworkHttpCommandCalls.last.values,
      containsPair('level', 'picked'),
    );
  });

  test('a credential entered after the sender was built is used', () async {
    // The reason this is a reader and not a map: a person types the serial off
    // their printer's touchscreen, and the very next press has to use it. A
    // map captured at construction would fail on a value the app is holding.
    final held = <String, String>{};
    final s = sender(storedCredentials: held);
    addTearDown(s.close);

    await s.sendAction(action('turn_off', 'press_power_off'), {});
    expect(
      codec.renderNetworkHttpCommandCalls.last.values,
      isNot(contains('serial')),
    );

    held['serial'] = '01P00A123456789';
    await s.sendAction(action('turn_off', 'press_power_off'), {});
    expect(
      codec.renderNetworkHttpCommandCalls.last.values,
      containsPair('serial', '01P00A123456789'),
    );
  });

  // ── MQTT ──────────────────────────────────────────────────────────────────
  // A device whose control surface is its own broker: a Hisense set's remote.
  // The session is the device's, not the request's — a broker serving one
  // client at a time is held out by a client that reconnects per keypress.

  test('an HTTP send that starts after close() is refused', () async {
    // Every other path here — MQTT, WS, ECP2 — had this gate. sendHttpRequest
    // did not, so a poll or a group-run continuation already past its await
    // when the screen disposed registered the host's TLS policy again
    // through `_tlsReady ??=` after close() had done its one forgetHost —
    // a per-host registration nothing releases, for the life of the process.
    final s = sender();
    await s.close();

    await expectLater(
      s.sendHttpRequest(
        const HttpRequestDto(method: 'POST', path: '/keypress/Home', body: ''),
      ),
      throwsStateError,
    );
  });

  test('an HTTP send in flight when close() lands is refused too', () async {
    // The gate at the top of sendHttpRequest covers a send that STARTS after
    // close(). This one started before: it is parked on its session attempt
    // when the screen disposes, resumes with `_tlsReady` still null after
    // close() has done its one forgetHost, and — without the second gate —
    // registers the host's TLS policy with nobody left to release it.
    final s = sender(ssdpTargets: const [], capabilities: null);
    // The expectation is attached BEFORE the close: the refusal lands while
    // close() is still awaiting its own teardown, and a future nobody is
    // listening to by then reports its error as unhandled instead.
    final refused = expectLater(
      s.sendHttpRequest(
        const HttpRequestDto(method: 'POST', path: '/keypress/Home', body: ''),
      ),
      throwsStateError,
    );
    await s.close();

    await refused;
  });

  group('the mqtt transport', () {
    late ScriptedMqttSocket broker;
    late FakeSpecCodec mqttCodec;

    setUp(() {
      broker = ScriptedMqttSocket();
      mqttCodec = FakeSpecCodec()
        ..mqttRequest = const MqttRequestDto(
          topic: '/remoteapp/tv/remote_service/phone/actions/sendkey',
          payload: 'KEY_POWER',
        );
    });

    /// The ports the sender dialled, in order.
    late List<int> dialled;
    setUp(() => dialled = []);

    /// A Hisense set as discovery really reports it: the SSDP descriptor
    /// server's port (38400), with the broker only in the spec's
    /// `default_port` (hisense-vidaa.yaml: 36669).
    NetworkCommandSender mqttSender({
      Map<String, String> credentials = const {
        'client_id': 'phone',
        'username': 'hisenseservice',
        'password': 'multimqttservice',
      },
      int? devicePort = 38400,
      int? defaultPort = 36669,
    }) => sender(
      withCodec: mqttCodec,
      devicePort: devicePort,
      capabilities: NetworkCapabilitiesDto(
        defaultPort: defaultPort,
        tlsSelfSigned: true,
        advertisedPortUnreliable: false,
        mqttClientIdGenerated: false,
      ),
      storedCredentials: credentials,
      mqttConnect: (host, port, timeout) async {
        dialled.add(port);
        broker.connack();
        return broker;
      },
    );

    test(
      'dials the spec\'s broker port, not the port discovery heard',
      () async {
        // Discovery's port for a Hisense set is the DLNA descriptor (or Cast)
        // service; preferring it opened every session against 38400 and failed
        // with "could not reach" or a TLS error.
        final s = mqttSender();
        addTearDown(s.close);
        await s.sendAction(
          action('press', 'press_power', transport: 'mqtt'),
          {},
        );
        expect(dialled, [36669]);
      },
    );

    test(
      'falls back to the discovered port when the spec declares none',
      () async {
        final s = mqttSender(devicePort: 1883, defaultPort: null);
        addTearDown(s.close);
        await s.sendAction(
          action('press', 'press_power', transport: 'mqtt'),
          {},
        );
        expect(dialled, [1883]);
      },
    );

    test('renders the command and publishes it', () async {
      final s = mqttSender();
      addTearDown(s.close);

      await s.sendAction(action('press', 'press_power', transport: 'mqtt'), {});

      expect(mqttCodec.mqttRenderCalls.single.commandName, 'press_power');
      expect(
        broker.written.last,
        await mqttCodec.mqttPublishPacket(
          topic: '/remoteapp/tv/remote_service/phone/actions/sendkey',
          payload: utf8.encode('KEY_POWER'),
        ),
      );
    });

    test(
      'the stored credentials reach both the session and the renderer',
      () async {
        final s = mqttSender();
        addTearDown(s.close);

        await s.sendAction(
          action('press', 'press_power', transport: 'mqtt'),
          {},
        );

        expect(mqttCodec.mqttConnectArgs?.clientId, 'phone');
        expect(mqttCodec.mqttConnectArgs?.username, 'hisenseservice');
        // The topic is addressed to the client id, so the renderer needs it too.
        expect(mqttCodec.mqttRenderCalls.single.values['client_id'], 'phone');
      },
    );

    test(
      'a generated-client-id broker connects with a synthesized id',
      () async {
        // A Dyson-shaped broker: authenticates on username/password, accepts any
        // client id, and the user stored no client_id. It must connect (with a
        // synthesized, host-stable id), not be refused for lack of one.
        final s = sender(
          withCodec: mqttCodec,
          devicePort: 1883,
          capabilities: const NetworkCapabilitiesDto(
            defaultPort: 1883,
            tlsSelfSigned: false,
            advertisedPortUnreliable: false,
            mqttClientIdGenerated: true,
          ),
          storedCredentials: const {
            'username': 'serial',
            'password': 'derived',
          },
          mqttConnect: (host, port, timeout) async {
            broker.connack();
            return broker;
          },
        );
        addTearDown(s.close);

        await s.sendAction(
          action('press', 'press_power', transport: 'mqtt'),
          {},
        );

        expect(mqttCodec.mqttConnectArgs?.clientId, 'liberatedbread-192.0.2.9');
        expect(mqttCodec.mqttConnectArgs?.username, 'serial');
      },
    );

    test(
      'a broker that pairs on a client id is refused when none is stored',
      () async {
        // The pre-existing rule stands for sets that pair: no client id, no
        // session — a generated one would connect and be silently unauthorised.
        var connectorInvoked = false;
        final s = sender(
          withCodec: mqttCodec,
          devicePort: 8883,
          capabilities: const NetworkCapabilitiesDto(
            defaultPort: 8883,
            tlsSelfSigned: true,
            advertisedPortUnreliable: false,
            mqttClientIdGenerated: false,
          ),
          storedCredentials: const {'username': 'u', 'password': 'p'},
          mqttConnect: (host, port, timeout) async {
            connectorInvoked = true;
            // Answer CONNACK, so if the guard were gone the connect would SUCCEED
            // — the test then fails on the assertions below instead of passing on
            // an incidental ack timeout.
            broker.connack();
            return broker;
          },
        );
        addTearDown(s.close);

        await expectLater(
          s.sendAction(action('press', 'press_power', transport: 'mqtt'), {}),
          // The refusal IDENTITY, not merely the type: the "not been paired"
          // message is the guard talking. A different MqttConnectionException
          // (e.g. an ack timeout) would not have this text.
          throwsA(
            isA<MqttConnectionException>().having(
              (e) => e.message,
              'message',
              contains('paired'),
            ),
          ),
        );
        // The guard must fire BEFORE opening a socket — no CONNECT reaches the
        // broker. This is what makes the test fail if the guard is deleted.
        expect(
          connectorInvoked,
          isFalse,
          reason: 'the client id is checked before any connection is attempted',
        );
        expect(broker.written, isEmpty);
      },
    );

    /// A value the caller set beats a stored credential of the same name:
    /// the caller is the one operating the control.
    test(
      'a caller value wins over a stored credential of the same name',
      () async {
        final s = mqttSender();
        addTearDown(s.close);

        await s.sendAction(action('press', 'press_power', transport: 'mqtt'), {
          'client_id': 'other',
        });
        expect(mqttCodec.mqttRenderCalls.single.values['client_id'], 'other');
      },
    );

    test('the session is opened once and reused across sends', () async {
      final s = mqttSender();
      addTearDown(s.close);

      await s.sendAction(action('press', 'press_power', transport: 'mqtt'), {});
      final afterFirst = broker.written.length;
      await s.sendAction(action('press', 'press_power', transport: 'mqtt'), {});

      // One more PUBLISH, no second CONNECT.
      expect(broker.written.length, afterFirst + 1);
      expect(broker.incomingReads, 1);
    });

    test('subscribing to state topics rides the one session', () async {
      final s = mqttSender();
      addTearDown(s.close);

      const topic = '/remoteapp/mobile/broadcast/ui_service/state';
      final stream = await s.subscribeMqttState(
        action('press', 'press_power', transport: 'mqtt'),
        const [topic],
      );

      // The SUBSCRIBE reached the broker on the SAME session a send would
      // use — one connection, one client identity for state and commands.
      expect(broker.incomingReads, 1);
      expect(
        broker.written.last,
        await mqttCodec.mqttSubscribePacket(topic: topic, packetId: 1),
      );
      await s.sendAction(action('press', 'press_power', transport: 'mqtt'), {});
      expect(broker.incomingReads, 1, reason: 'the send reuses the session');
      expect(stream, isA<Stream<MqttMessage>>());
    });

    /// A readings-only device — entities with state topics, zero MQTT
    /// commands — has no action to carry the credential mapping. The
    /// subscription must still work: the login falls back to stored
    /// credentials under the literal names. Requiring an action here is what
    /// left exactly these devices permanently silent.
    test(
      'a device with no MQTT actions can still subscribe to state',
      () async {
        final s = mqttSender();
        addTearDown(s.close);

        const topic = '438/NN2-EU-ABC1234D/status/current';
        await s.subscribeMqttState(null, const [topic]);

        expect(broker.incomingReads, 1);
        expect(mqttCodec.mqttConnectArgs?.clientId, 'phone');
        expect(mqttCodec.mqttConnectArgs?.username, 'hisenseservice');
        expect(
          broker.written.last,
          await mqttCodec.mqttSubscribePacket(topic: topic, packetId: 1),
        );
      },
    );

    /// Every topic is addressed to the client id, so an unpaired device has no
    /// useful session. Refused by name rather than connecting under a
    /// generated id, which would be silently unauthorised on a set that pairs.
    test(
      'an unpaired device says so instead of improvising an identity',
      () async {
        final s = mqttSender(credentials: const {});
        addTearDown(s.close);

        await expectLater(
          s.sendAction(action('press', 'press_power', transport: 'mqtt'), {}),
          throwsA(
            isA<MqttConnectionException>().having(
              (e) => e.message,
              'message',
              contains('paired'),
            ),
          ),
        );
      },
    );

    /// MQTT is an independent transport, so the screen deliberately does not
    /// serialize sends: two buttons pressed together arrive together. Without
    /// one shared connect in flight each would open a session, the second
    /// overwriting the first's handle so its socket never closes — and on a
    /// broker that serves one client at a time, the second CONNECT evicts the
    /// first.
    test('two sends racing open one session, not two', () async {
      final s = mqttSender();
      addTearDown(s.close);

      await Future.wait([
        s.sendAction(action('press', 'press_power', transport: 'mqtt'), {}),
        s.sendAction(action('press', 'press_up', transport: 'mqtt'), {}),
      ]);

      expect(broker.incomingReads, 1, reason: 'one CONNECT, not one per press');
      // One CONNECT and two PUBLISHes.
      expect(broker.written.length, 3);
    });

    test('closing the sender disconnects the broker', () async {
      final s = mqttSender();
      await s.sendAction(action('press', 'press_power', transport: 'mqtt'), {});

      await s.close();
      // DISCONNECT, not a dropped socket: a broker that serves one local
      // client leaves the owner's own app locked out until it notices.
      expect(broker.written.last, await mqttCodec.mqttDisconnectPacket());
      expect(broker.closed, isTrue);
    });
  });

  // ── WebSocket ─────────────────────────────────────────────────────────────
  // A television's whole control surface is one socket, authorised once. The
  // session is the device's, not the request's: re-pairing per keypress would
  // raise the set's consent prompt every time.

  group('the websocket transport', () {
    late FakeSpecCodec wsCodec;
    late ScriptedWsSocket tv;
    late List<String> tvUrls;

    const surface = WebSocketSurfaceDto(
      port: 8002,
      scheme: 'wss',
      path: '/api/v2/channels/samsung.remote.control?token={samsung_token}',
      headers: [],
      tlsSelfSigned: true,
      pairingMode: 'token_query',
      credentialName: 'samsung_token',
      issuedAt: 'data.token',
      channels: [
        WebSocketChannelDto(name: 'remote', isDefault: true, encoding: 'json'),
      ],
    );

    setUp(() {
      tv = ScriptedWsSocket();
      tvUrls = [];
      wsCodec = FakeSpecCodec()
        ..websocketSurfaceResult = surface
        ..websocketFrameFor = (command, id) => WebSocketFrameDto(
          channel: 'remote',
          text: '{"method":"$command","id":$id}',
        );
    });

    NetworkCommandSender wsSender({
      String? credential = 'stored',
      Future<void> Function(String, String)? onNamedIssue,
      Map<String, String> storedCredentials = const {},
    }) => sender(
      withCodec: wsCodec,
      wsCredential: credential,
      onCredentialIssued: onNamedIssue,
      storedCredentials: storedCredentials,
      wsConnect: (url, headers) async {
        tvUrls.add(url);
        scheduleMicrotask(() => tv.send('{"data":{"token":"issued-1"}}'));
        return tv;
      },
    );

    test('asking is quiet only with a session or a stored key', () async {
      final unpaired = wsSender(credential: null);
      addTearDown(unpaired.close);
      expect(await unpaired.canAskWebsocket(), isFalse);
      expect(tvUrls, isEmpty, reason: 'finding out must not connect');

      final paired = wsSender(credential: 'kept');
      addTearDown(paired.close);
      expect(await paired.canAskWebsocket(), isTrue);

      await unpaired.sendAction(
        action('press', 'press_power', transport: 'websocket'),
        {},
      );
      expect(await unpaired.canAskWebsocket(), isTrue);
    });

    test('renders the frame and writes it to the socket', () async {
      final s = wsSender();
      addTearDown(s.close);

      await s.sendAction(
        action('press', 'press_power', transport: 'websocket'),
        {},
      );

      expect(wsCodec.websocketRenderCalls.single.commandName, 'press_power');
      expect(tv.written.single, contains('"method":"press_power"'));
    });

    test('the session is opened once and reused across sends', () async {
      final s = wsSender();
      addTearDown(s.close);

      await s.sendAction(
        action('press', 'press_up', transport: 'websocket'),
        {},
      );
      await s.sendAction(
        action('press', 'press_down', transport: 'websocket'),
        {},
      );

      expect(tvUrls, hasLength(1), reason: 'one socket, not one per press');
      expect(tv.written, hasLength(2));
    });

    /// Two buttons pressed together arrive together, and websocket is an
    /// independent transport — without one shared open each would pair
    /// separately, and a set that prompts would prompt twice.
    test('two sends racing open one session, not two', () async {
      final s = wsSender();
      addTearDown(s.close);

      await Future.wait([
        s.sendAction(action('press', 'press_up', transport: 'websocket'), {}),
        s.sendAction(action('press', 'press_down', transport: 'websocket'), {}),
      ]);

      expect(tvUrls, hasLength(1));
    });

    test('a newly issued credential is handed back to be stored', () async {
      final issued = <String>[];
      final s = wsSender(
        credential: null,
        onNamedIssue: (name, value) async => issued.add(value),
      );
      addTearDown(s.close);

      await s.sendAction(
        action('press', 'press_power', transport: 'websocket'),
        {},
      );
      expect(issued, ['issued-1']);
    });

    test(
      "a stored credential is read from the store by the spec's name",
      () async {
        // No constructor value: the production factory passes none, and the
        // token a past pairing issued lives in the ONE store map under the
        // spec's credential_name. Before this lookup existed, a stored token
        // was unreachable and every screen open re-raised the Allow prompt.
        final s = wsSender(
          credential: null,
          storedCredentials: const {'samsung_token': 'from-store'},
        );
        addTearDown(s.close);

        await s.sendAction(
          action('press', 'press_power', transport: 'websocket'),
          {},
        );
        expect(tvUrls.single, contains('token=from-store'));
      },
    );

    test("an issued credential is reported under the spec's name", () async {
      // The (name, value) pair is what a store can file: the bare-value
      // callback alone left the factory nothing to save it AS.
      final named = <(String, String)>[];
      final s = wsSender(
        credential: null,
        onNamedIssue: (name, value) async => named.add((name, value)),
      );
      addTearDown(s.close);

      await s.sendAction(
        action('press', 'press_power', transport: 'websocket'),
        {},
      );
      expect(named, [('samsung_token', 'issued-1')]);
    });

    /// The save is AWAITED before the send returns (and before the memoized
    /// store read resets), so the very next read cannot race a write still
    /// in flight and memoize the pre-save map — a token "stored" but never
    /// found, and the Allow prompt back on the next open.
    test('the issued credential is saved before the send completes', () async {
      var saved = false;
      final s = wsSender(
        credential: null,
        onNamedIssue: (name, value) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          saved = true;
        },
      );
      addTearDown(s.close);

      await s.sendAction(
        action('press', 'press_power', transport: 'websocket'),
        {},
      );
      expect(
        saved,
        isTrue,
        reason: 'the send must not resolve ahead of the store write',
      );
    });

    test('a key issued after the sender closed is still saved', () async {
      final issued = <String>[];
      final saving = Completer<void>();
      final connecting = Completer<WsSocket>();
      final asked = Completer<void>();
      final s = sender(
        withCodec: wsCodec,
        onCredentialIssued: (name, value) async {
          issued.add(value);
          saving.complete();
        },
        wsConnect: (url, headers) {
          asked.complete();
          return connecting.future;
        },
      );
      final sent = expectLater(
        s.sendAction(
          action('press', 'press_power', transport: 'websocket'),
          {},
        ),
        throwsA(isA<WsConnectionException>()),
      );
      await asked.future;
      await s.close();
      scheduleMicrotask(() => tv.send('{"data":{"token":"issued-1"}}'));
      connecting.complete(tv);
      await sent;
      await saving.future;
      expect(issued, ['issued-1']);
      expect(tv.written, isEmpty, reason: 'the press itself is not sent');
    });

    /// A locked keystore costs the NEXT open its token — never this press
    /// its session, and never the zone its stability.
    test('a failing save is logged, not fatal to the session', () async {
      final s = wsSender(
        credential: null,
        onNamedIssue: (name, value) async => throw Exception('keystore locked'),
      );
      addTearDown(s.close);

      await s.sendAction(
        action('press', 'press_power', transport: 'websocket'),
        {},
      );
      // The session survived the failed save: the next press rides it.
      await s.sendAction(
        action('press', 'press_up', transport: 'websocket'),
        {},
      );
      expect(tvUrls, hasLength(1));
      expect(tv.written, hasLength(2));
    });

    /// A pairing that reissued the same key is not news, and a store write per
    /// connect is a write per screen open.
    test('an unchanged credential is not reported again', () async {
      final issued = <String>[];
      final s = wsSender(
        credential: 'issued-1',
        onNamedIssue: (name, value) async => issued.add(value),
      );
      addTearDown(s.close);

      await s.sendAction(
        action('press', 'press_power', transport: 'websocket'),
        {},
      );
      expect(issued, isEmpty);
    });

    test('closing the sender closes the socket', () async {
      final s = wsSender();
      await s.sendAction(
        action('press', 'press_power', transport: 'websocket'),
        {},
      );

      await s.close();
      expect(tv.closed, isTrue);
    });
  });

  // ── A frame the TV received is never sent twice ────────────────────────

  group('an ECP2 request that reached the device', () {
    /// A Roku whose ECP2 session answers the handshake and queries normally
    /// but handles key-press through [keyAnswer] (null: never answers), and
    /// whose plain path records every request it takes.
    NetworkCommandSender roku({
      required String? keyAnswer,
      required List<http.Request> plain,
      bool answerQueries = true,
      String method = 'POST',
      String path = '/keypress/VolumeUp',
    }) {
      final ecpCodec = FakeSpecCodec()
        ..networkHttpRequest = (name, values) =>
            HttpRequestDto(method: method, path: path, body: '');
      return NetworkCommandSender(
        host: '192.0.2.9',
        discoveredControlPort: 8060,
        devicePort: null,
        ssdpTargets: const ['roku:ecp'],
        capabilities: rokuCapabilities,
        specYaml: 'yaml',
        codec: ecpCodec,
        http: HttpControlClient(
          httpClient: MockClient((request) async {
            plain.add(request);
            return http.Response('<apps/>', 200);
          }),
        ),
        soap: SoapControlClient(
          httpClient: MockClient(
            (request) async => fail('no SOAP exchange belongs in this test'),
          ),
        ),
        kasa: KasaControlClient(ecpCodec),
        rabbitAir: RabbitAirControlClient(ecpCodec),
        ecp2: Ecp2ControlService(
          timeout: const Duration(milliseconds: 100),
          connector: (host, port) async {
            final socket = _SelectiveEcp2Socket(
              keyAnswer: keyAnswer,
              answerQueries: answerQueries,
            );
            socket.begin();
            return socket;
          },
        ),
      );
    }

    test('a keypress that timed out is not resent over plain ECP', () async {
      // Before the fix the timeout fell back to plain ECP: VolumeUp moved two
      // steps, Mute toggled back — and a Limited-mode set's 403 then blamed
      // "enable network control" for what was a slow answer.
      final plain = <http.Request>[];
      final s = roku(keyAnswer: null, plain: plain);
      addTearDown(s.close);
      await expectLater(
        s.sendAction(action('volume_up', 'volume_up'), {}),
        throwsA(isA<ControlTimeoutException>()),
      );
      expect(plain, isEmpty, reason: 'the TV may already have acted');
    });

    test(
      'a keypress answered with an unexpected status is not resent',
      () async {
        final plain = <http.Request>[];
        final s = roku(keyAnswer: '202', plain: plain);
        addTearDown(s.close);
        await expectLater(
          s.sendAction(action('volume_up', 'volume_up'), {}),
          throwsA(
            isA<Ecp2Exception>().having(
              (e) => e.message,
              'message',
              contains('202'),
            ),
          ),
        );
        expect(plain, isEmpty);
      },
    );

    test('a query that timed out still falls back: it is idempotent', () async {
      final plain = <http.Request>[];
      final s = roku(
        keyAnswer: '200',
        answerQueries: false,
        plain: plain,
        method: 'GET',
        path: '/query/apps',
      );
      addTearDown(s.close);
      final body = await s.sendHttpRequest(
        const HttpRequestDto(method: 'GET', path: '/query/apps', body: ''),
      );
      expect(body, '<apps/>');
      expect(plain.single.url.path, '/query/apps');
    });
  });
}

/// A scripted television behind the sender's WebSocket seam.

/// A pin store whose reads wait on a gate, so a test can hold a TLS
/// registration genuinely in flight (R-037).
class _GatedPinStore implements SettingsStore {
  final Completer<void> gate;
  final Map<String, String> _values = {};

  _GatedPinStore(this.gate);

  @override
  Future<String?> read(String key) async {
    await gate.future;
    return _values[key];
  }

  @override
  Future<void> write(String key, String value) async => _values[key] = value;

  @override
  Future<void> delete(String key) async => _values.remove(key);

  @override
  Future<Map<String, String>> readAll() async => Map.of(_values);
}

/// An ECP2 device that answers the handshake, then key-press with
/// [keyAnswer] (null: silence) and queries with 200 (or silence when
/// [answerQueries] is false) — the slow or odd reply after the frame landed.
class _SelectiveEcp2Socket extends FakeEcp2Socket {
  final String? keyAnswer;
  final bool answerQueries;

  _SelectiveEcp2Socket({required this.keyAnswer, required this.answerQueries});

  void begin() => receive({
    'notify': 'authenticate',
    'param-challenge': 'QUJDREVGR0hJSg==',
  });

  @override
  void add(String frame) {
    super.add(frame);
    final decoded = sent.last;
    final request = '${decoded['request']}';
    final status = switch (request) {
      'authenticate' => '200',
      'key-press' => keyAnswer,
      _ => answerQueries ? '200' : null,
    };
    if (status == null) return;
    scheduleMicrotask(
      () => receive({
        'response': request,
        'response-id': '${decoded['request-id']}',
        'status': status,
      }),
    );
  }
}
