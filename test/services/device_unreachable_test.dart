// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a person reads when nothing answers at a Wi-Fi device's address, on
// every transport the control screens send over.
//
// A plug pulled out of the wall used to read "The device did not accept that.
// Try again.": only plain HTTP said "not reachable" in words meant for a
// person, and every other transport's failure fell through to the screen's
// text for a device that had refused. The two need different next steps, so
// each transport has to say which one it was — and must not call a device
// that did answer, badly, unreachable.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/error_text.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/hub_credential_store.dart';
import 'package:liberated_bread_mobile/services/hub_http_client.dart';
import 'package:liberated_bread_mobile/services/kasa_control_service.dart';
import 'package:liberated_bread_mobile/services/lifx_control_service.dart';
import 'package:liberated_bread_mobile/services/limitlessled_control_service.dart';
import 'package:liberated_bread_mobile/services/plain_lan_control_service.dart';
import 'package:liberated_bread_mobile/services/popled_udp_control_service.dart';
import 'package:liberated_bread_mobile/services/rabbit_air_control_service.dart';
import 'package:liberated_bread_mobile/services/soap_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/yeelight_control_service.dart';

import '../fakes/fake_datagram_socket.dart';
import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';
import '../fakes/wrapped_socket_failure.dart';

const _host = '192.168.1.40';
const _rabbitKey = '0123456789abcdeffedcba9876543210';
const _get = HttpRequestDto(method: 'GET', path: '/state', body: '');
const _soap = SoapRequestDto(
  service: 'urn:Belkin:service:basicevent:1',
  action: 'SetBinaryState',
  soapAction: '"urn:Belkin:service:basicevent:1#SetBinaryState"',
  body: '<envelope/>',
);

/// 113 is Linux and Android's EHOSTUNREACH: what a plug that has been
/// unplugged gives there.
const _noRoute = SocketException(
  'Connection failed',
  osError: OSError('No route to host', 113),
);

HubHttpClient _hub(MockClient Function() client) => HubHttpClient(
  credentials: HubCredentialStore(InMemorySettingsStore()),
  secureClientFactory: (_) => client(),
  plainClientFactory: client,
);

/// Every transport, pressing one button on a device that fails [failure].
Map<String, Future<void> Function()> _presses(SocketException failure) {
  final codec = FakeSpecCodec();
  MockClient web() =>
      MockClient((_) async => throw WrappedSocketFailure(failure));
  return {
    'HTTP': () => HttpControlClient(httpClient: web()).send(_host, 80, _get),
    'SOAP': () => SoapControlClient(
      httpClient: web(),
    ).send(_host, 49153, '/upnp/control/basicevent1', _soap),
    'Kasa': () => KasaControlClient(
      codec,
      exchange: (host, port, request, timeout) async => throw failure,
    ).send(_host, 9999, const KasaRequestDto(json: '{}')),
    'Rabbit Air': () =>
        RabbitAirControlClient(
          codec,
          exchange: (host, port, datagram, timeout) async => throw failure,
        ).send(
          _host,
          9009,
          const RabbitAirRequestDto(json: '{"id":1}', requestId: 1),
          userKey: _rabbitKey,
        ),
    'Hue': () => _hub(web).send(_host, 'AABBCCFFFE112233', _get),
    'LIFX': () => LifxControlClient(
      bind: () async => FakeDatagramSocket(
        refuse: (address, port) => true,
        refuseErrno: failure.osError!.errorCode,
      ),
    ).send(_host, Uint8List(36)),
  };
}

/// The transports whose own "could not reach" text says something more than
/// the shared one (which setting to check on a Yeelight, which network a
/// panel is on), failing the same way.
Map<String, Future<void> Function()> _pressesWithOwnWords(
  SocketException failure,
) {
  final codec = FakeSpecCodec();
  Future<Socket> connect(String host, int port, {Duration? timeout}) async =>
      throw failure;
  Future<RawDatagramSocket> bind() async => FakeDatagramSocket(
    refuse: (address, port) => true,
    refuseErrno: failure.osError!.errorCode,
  );
  final plain = PlainLanControlClient(
    codec,
    connect: connect,
    bind: (_) => bind(),
  );
  PlainLanRequestDto request(String transport) => PlainLanRequestDto(
    transport: transport,
    port: 38899,
    payload: Uint8List.fromList(const [1]),
  );
  return {
    'Yeelight': () => YeelightControlClient(
      codec,
      connect: connect,
    ).send(_host, 55443, const YeelightRequestDto(json: '{"id":1}')),
    'a bare datagram': () =>
        plain.send(_host, request(PlainLanControlClient.udpJsonTransport)),
    'a bare line': () =>
        plain.send(_host, request(PlainLanControlClient.tcpTextTransport)),
    'LimitlessLED': () =>
        LimitlessledControlClient(bind: bind).send(_host, 8899, [
          LimitlessledFrameDto(
            bytes: Uint8List.fromList(const [0x45, 0, 0x55]),
            delayAfterMs: 0,
          ),
        ]),
    'an LED panel': () => PopledUdpClient(
      codec,
      bind: bind,
    ).send(_host, 9090, Uint8List.fromList(const [1])),
  };
}

Future<Object?> _caught(Future<void> Function() press) async {
  try {
    await press();
  } catch (e) {
    return e;
  }
  return null;
}

String _shown(Object? error) =>
    friendlyErrorText(error!, fallback: 'The device did not accept that.');

void main() {
  test('nothing at the address reads the same on every transport', () async {
    for (final MapEntry(key: transport, value: press) in _presses(
      _noRoute,
    ).entries) {
      final error = await _caught(press);
      expect(error, isA<DeviceUnreachable>(), reason: transport);
      expect(_shown(error), deviceUnreachableMessage, reason: transport);
      expect(
        '$error',
        contains('No route to host'),
        reason: '$transport: the log still needs the cause',
      );
    }
  });

  group('a device that never answers is not reachable either', () {
    void neverAnswers(
      String transport,
      Future<void> Function() press,
      Duration wait,
    ) => test(transport, () {
      fakeAsync((async) {
        Object? error;
        unawaited(press().then((_) {}, onError: (Object e) => error = e));
        async.elapse(wait);
        expect(error, isA<DeviceUnreachable>());
        expect(_shown(error), deviceUnreachableMessage);
      });
    });

    MockClient silent() => MockClient((_) => Completer<http.Response>().future);

    neverAnswers(
      'SOAP',
      () => SoapControlClient(
        httpClient: silent(),
      ).send(_host, 49153, '/upnp/control/basicevent1', _soap),
      const Duration(minutes: 1),
    );
    neverAnswers(
      'Hue',
      () => _hub(silent).send(_host, 'AABBCCFFFE112233', _get),
      const Duration(minutes: 1),
    );
    neverAnswers(
      'Kasa',
      () => KasaControlClient(
        FakeSpecCodec(),
        exchange: (host, port, request, timeout) async =>
            throw TimeoutException('no answer', timeout),
      ).send(_host, 9999, const KasaRequestDto(json: '{}')),
      Duration.zero,
    );
  });

  test('the transports with their own words still name the cause', () async {
    for (final MapEntry(key: transport, value: press) in _pressesWithOwnWords(
      _noRoute,
    ).entries) {
      final error = await _caught(press);
      expect(error, isNot(isA<LocalNetworkDenial>()), reason: transport);
      expect(
        _shown(error),
        isNot('The device did not accept that.'),
        reason: transport,
      );
    }
  });

  // Every datagram to a purifier is encrypted under its user key, so one that
  // was reset (and has a new key) is as silent as one that is switched off.
  test('a silent purifier may be off, or may have a new key', () async {
    final error = await _caught(
      () =>
          RabbitAirControlClient(
            FakeSpecCodec(),
            exchange: (host, port, datagram, timeout) async => const [],
          ).send(
            _host,
            9009,
            const RabbitAirRequestDto(json: '{"id":1}', requestId: 1),
            userKey: _rabbitKey,
          ),
    );
    expect(error, isA<DeviceUnreachable>());
    expect(_shown(error), contains('user key'));
    expect('$error', contains('did not answer'));
  });

  test('a device that answered, badly, is not called unreachable', () async {
    // Linux's ECONNRESET: something was there, and hung up.
    const reset = SocketException(
      'Connection reset by peer',
      osError: OSError('Connection reset by peer', 104),
    );
    final presses = <String, Future<void> Function()>{
      'HTTP, a reset': () => _presses(reset)['HTTP']!(),
      'HTTP, hung up mid-answer': () => HttpControlClient(
        httpClient: MockClient(
          (_) async => throw http.ClientException(
            'Connection closed before full header was received',
          ),
        ),
      ).send(_host, 80, _get),
      'SOAP, a reset': () => _presses(reset)['SOAP']!(),
      'Kasa, a reset': () => _presses(reset)['Kasa']!(),
      'Hue, a reset': () => _presses(reset)['Hue']!(),
      'SOAP, an error page': () => SoapControlClient(
        httpClient: MockClient((_) async => http.Response('busy', 503)),
      ).send(_host, 49153, '/upnp/control/basicevent1', _soap),
      'SOAP, hung up mid-answer': () => SoapControlClient(
        httpClient: MockClient(
          (_) async => throw http.ClientException(
            'Connection closed before full header was received',
          ),
        ),
      ).send(_host, 49153, '/upnp/control/basicevent1', _soap),
      'Kasa, a frame cut short': () => KasaControlClient(
        FakeSpecCodec(),
        exchange: (host, port, request, timeout) async =>
            Uint8List.fromList(const [0, 0, 0, 16, 0xAB]),
      ).send(_host, 9999, const KasaRequestDto(json: '{}')),
      'Hue, an error page': () => _hub(
        () => MockClient((_) async => http.Response('gone', 404)),
      ).send(_host, 'AABBCCFFFE112233', _get),
    };
    for (final MapEntry(key: what, value: press) in presses.entries) {
      final error = await _caught(press);
      expect(error, isNotNull, reason: what);
      expect(error, isNot(isA<DeviceUnreachable>()), reason: what);
      expect(_shown(error), 'The device did not accept that.', reason: what);
    }
  });

  // A press that worked and a reading that then failed are two pieces of news,
  // and the first is the one that must not be lost: told "not reachable", a
  // person presses again.
  test('a device that took a command and went quiet still took it', () {
    const took = 'The device took that, but could not be read back.';
    String shown(Object error) =>
        silenceExplainedErrorText(error, fallback: took, context: 'test');

    expect(shown(const KasaUnreachableException('no answer')), took);
    // A TV that has just been told to switch off.
    expect(shown(const ControlTimeoutException()), took);
    expect(shown(StateError('unparseable')), took);
    // A setting on the device or the phone that blocks reading keeps its own
    // words: there is something to do about it.
    expect(
      shown(const ControlRefusedException()),
      const ControlRefusedException().message,
    );
    expect(
      shown(const ControlLocalNetworkDeniedException()),
      localNetworkDeniedMessage,
    );
  });

  group('iOS stopped it at the Local Network gate', () {
    setUp(() => debugLocalNetworkGatePlatform = true);
    tearDown(() => debugLocalNetworkGatePlatform = null);

    test('every transport says so, and offers Settings', () async {
      const gate = SocketException(
        'Connection failed',
        osError: OSError('No route to host', 65),
      );
      for (final MapEntry(key: transport, value: press) in {
        ..._presses(gate),
        ..._pressesWithOwnWords(gate),
      }.entries) {
        final error = await _caught(press);
        expect(error, isA<LocalNetworkDenial>(), reason: transport);
        expect(_shown(error), localNetworkDeniedMessage, reason: transport);
      }
    });
  });
}
