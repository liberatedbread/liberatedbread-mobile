// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The one mapper every LAN transport runs a connect failure through, and
// the transports themselves raising it. iOS answers a request the Local
// Network gate blocked with errno 65, "No route to host" — which is what
// Home Assistant setup, hubs, Kasa plugs and plain HTTP devices used to put
// on screen, with nothing pointing at the switch that fixes it.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/core/error_text.dart';
import 'package:liberated_bread_mobile/core/ha_url.dart';
import 'package:liberated_bread_mobile/core/local_network.dart';
import 'package:liberated_bread_mobile/services/ha_api_client.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/http_ha_api_client.dart';
import 'package:liberated_bread_mobile/services/hub_credential_store.dart';
import 'package:liberated_bread_mobile/services/hub_http_client.dart';
import 'package:liberated_bread_mobile/services/kasa_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';
import '../fakes/wrapped_socket_failure.dart';

SocketException _errno(int code, {String? address}) => SocketException(
  'Connection failed',
  osError: OSError('No route to host', code),
  address: address == null ? null : InternetAddress(address),
);

void main() {
  group('isConnectionDropped', () {
    test('is one that was made, and broken off', () {
      // EPIPE, then ECONNRESET on Darwin, Linux and Windows.
      for (final code in [32, 54, 104, 10054]) {
        expect(isConnectionDropped(_errno(code)), isTrue, reason: '$code');
        expect(
          isConnectionDropped(WrappedSocketFailure(_errno(code))),
          isTrue,
          reason: '$code, through package:http',
        );
      }
    });

    test('is not one that never was', () {
      // Refused on Darwin and Linux, then no route on Linux and Darwin.
      for (final code in [61, 111, 113, 65]) {
        expect(isConnectionDropped(_errno(code)), isFalse, reason: '$code');
      }
      expect(isConnectionDropped(const SocketException('no errno')), isFalse);
      expect(
        isConnectionDropped(http.ClientException('Connection refused')),
        isFalse,
      );
    });

    // dart:io's HTTP client has words for it and no errno, and they are its
    // own to change.
    test('is what a real server that hangs up looks like', () async {
      const half = 'HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\nhalf an ans';
      for (final answer in ['', half]) {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        server.listen((socket) {
          // Once it has been asked, or the client may still be asking.
          socket.listen((_) async {
            socket.write(answer);
            await socket.flush();
            socket.destroy();
          }, onError: (Object _) {});
        });
        final client = http.Client();
        addTearDown(client.close);
        final error = await client
            .get(Uri.parse('http://127.0.0.1:${server.port}/'))
            .then<Object?>((_) => null, onError: (Object e) => e);
        expect(error, isNotNull);
        expect(isConnectionDropped(error!), isTrue, reason: '$error');
      }
    });
  });

  group('localNetworkDeniedText', () {
    test('errno 65 on an Apple platform is the gate', () {
      expect(
        localNetworkDeniedText(_errno(65), isApplePlatform: true),
        localNetworkDeniedMessage,
      );
      expect(localNetworkDeniedMessage, contains('Local Network'));
      expect(localNetworkDeniedMessage, contains('Settings'));
    });

    // Regression: "Liberated Bread is not allowed to reach devices on your
    // network", for a bulb switched off at the wall. Darwin gives errno 65 for
    // that as well, once it has asked who has the address and had no answer.
    test('and is also what a device that is off gives, so it says so', () {
      expect(
        localNetworkDeniedMessage,
        startsWith('The device is not reachable. It may be off'),
      );
      expect(deviceUnreachableMessage, startsWith('The device is not reach'));
      expect(localNetworkDeniedMessage, isNot(contains('is not allowed')));
    });

    test('errno 65 anywhere else is not (ENOPKG on Linux)', () {
      expect(localNetworkDeniedText(_errno(65), isApplePlatform: false), null);
    });

    test('other socket failures are left alone', () {
      // 51 ENETUNREACH (airplane mode), 61 ECONNREFUSED, 60 ETIMEDOUT.
      for (final code in [51, 61, 60]) {
        expect(
          localNetworkDeniedText(_errno(code), isApplePlatform: true),
          null,
          reason: 'errno $code',
        );
      }
      expect(
        localNetworkDeniedText(
          const SocketException('no errno'),
          isApplePlatform: true,
        ),
        null,
      );
      expect(
        localNetworkDeniedText(StateError('boom'), isApplePlatform: true),
        null,
      );
    });

    test('sees through package:http\'s ClientException', () {
      expect(
        localNetworkDeniedText(
          WrappedSocketFailure(_errno(65)),
          isApplePlatform: true,
        ),
        localNetworkDeniedMessage,
      );
      expect(
        localNetworkDeniedText(
          WrappedSocketFailure(_errno(61)),
          isApplePlatform: true,
        ),
        null,
      );
    });

    test('falls back to an errno quoted in a wrapper\'s text', () {
      expect(
        localNetworkDeniedText(
          http.ClientException(
            'SocketException: Connection failed (OS Error: No route to '
            'host, errno = 65), address = 192.168.1.4, port = 8123',
          ),
          isApplePlatform: true,
        ),
        localNetworkDeniedMessage,
      );
      expect(
        localNetworkDeniedText(
          http.ClientException('OS Error: refused, errno = 651'),
          isApplePlatform: true,
        ),
        null,
      );
    });

    test('a public address is a real "no route", not the gate', () {
      // By the caller's host...
      expect(
        localNetworkDeniedText(
          _errno(65),
          host: '8.8.8.8',
          isApplePlatform: true,
        ),
        null,
      );
      // ...or by the address the socket error names, which wins over a
      // host NAME the caller could not judge.
      expect(
        localNetworkDeniedText(
          _errno(65, address: '93.184.216.34'),
          host: 'ha.example.com',
          isApplePlatform: true,
        ),
        null,
      );
      for (final lan in [
        '192.168.1.20',
        '10.0.0.2',
        '169.254.3.3',
        '239.255.255.250',
        '100.100.1.1',
        'homeassistant.local',
      ]) {
        expect(
          localNetworkDeniedText(_errno(65), host: lan, isApplePlatform: true),
          localNetworkDeniedMessage,
          reason: lan,
        );
      }
    });

    test('a refused datagram names its own socket, not the device', () {
      // dart:io puts the BOUND address on a failed UDP send. Read as the
      // peer, 0.0.0.0 is no private address, and the gate was ruled out for
      // every device spoken to over UDP.
      for (final own in ['0.0.0.0', '::']) {
        expect(
          localNetworkDeniedText(
            _errno(65, address: own),
            host: '192.168.1.40',
            isApplePlatform: true,
          ),
          localNetworkDeniedMessage,
          reason: own,
        );
        expect(
          localNetworkDeniedText(
            _errno(65, address: own),
            host: '8.8.8.8',
            isApplePlatform: true,
          ),
          null,
          reason: '$own, and the host is public',
        );
      }
    });

    test('localNetworkDenialOf and the text check agree with it', () {
      final denial = localNetworkDenialOf(_errno(65), isApplePlatform: true);
      expect(denial, isA<LocalNetworkDenial>());
      expect(denial, isA<UserFacingException>());
      expect(isLocalNetworkDeniedText(denial!.message), isTrue);
      expect(isLocalNetworkDeniedText('prefix: ${denial.message}'), isTrue);
      expect(isLocalNetworkDeniedText('Could not reach the bridge.'), isFalse);
      expect(isLocalNetworkDeniedText(null), isFalse);
      expect(localNetworkDenialOf(_errno(61), isApplePlatform: true), isNull);
    });
  });

  group('transports raise it', () {
    setUp(() => debugLocalNetworkGatePlatform = true);
    tearDown(() => debugLocalNetworkGatePlatform = null);

    test('Home Assistant: direct and ClientException-wrapped', () async {
      for (final failure in <Object>[
        _errno(65),
        WrappedSocketFailure(_errno(65)),
      ]) {
        final client = HttpHaApiClient(MockClient((_) async => throw failure));
        Object? caught;
        try {
          await client.registerDevice(
            baseUrl: 'http://homeassistant.local:8123',
            token: 't',
            deviceInfo: const {},
          );
        } catch (e) {
          caught = e;
        }
        expect(caught, isA<HaLocalNetworkDeniedException>());
        expect(caught, isA<HaNetworkException>());
        expect(caught, isA<LocalNetworkDenial>());
        // The screen's wording keeps the Settings pointer whatever kind of
        // address was typed, instead of "check the address".
        expect(
          friendlyHaMessage(
            caught! as HaApiException,
            urlKind: HaUrlKind.mdnsLocal,
          ),
          localNetworkDeniedMessage,
        );
      }
    });

    test('Home Assistant: any other failure keeps its wording', () async {
      final client = HttpHaApiClient(MockClient((_) async => throw _errno(61)));
      await expectLater(
        client.registerDevice(
          baseUrl: 'http://192.168.1.9:8123',
          token: 't',
          deviceInfo: const {},
        ),
        throwsA(
          isA<HaNetworkException>()
              .having(
                (e) => e,
                'not the denial',
                isNot(isA<LocalNetworkDenial>()),
              )
              .having((e) => e.message, 'message', contains('Could not reach')),
        ),
      );
    });

    test('Kasa', () async {
      final client = KasaControlClient(
        FakeSpecCodec(),
        exchange: (host, port, request, timeout) async => throw _errno(65),
      );
      await expectLater(
        client.send('192.168.1.30', 9999, const KasaRequestDto(json: '{}')),
        throwsA(
          isA<KasaLocalNetworkDeniedException>().having(
            (e) => friendlyErrorText(e, fallback: 'generic'),
            'shown text',
            localNetworkDeniedMessage,
          ),
        ),
      );
    });

    test('generic HTTP control, where the failure arrives wrapped', () async {
      final client = HttpControlClient(
        httpClient: MockClient(
          (_) async => throw WrappedSocketFailure(_errno(65)),
        ),
      );
      const press = HttpRequestDto(
        method: 'POST',
        path: '/keypress/Home',
        body: '',
      );
      await expectLater(
        client.send('10.0.0.9', 8060, press),
        throwsA(
          isA<ControlLocalNetworkDeniedException>()
              // Still "unreachable" to every caller that checks for that.
              .having((e) => e, 'type', isA<ControlUnreachableException>())
              .having((e) => e.message, 'message', localNetworkDeniedMessage),
        ),
      );
      // A refused connect is still the ordinary unreachable wording.
      final refused = HttpControlClient(
        httpClient: MockClient(
          (_) async => throw WrappedSocketFailure(_errno(61)),
        ),
      );
      await expectLater(
        refused.send('10.0.0.9', 8060, press),
        throwsA(
          isA<ControlUnreachableException>().having(
            (e) => e.message,
            'message',
            contains('not reachable'),
          ),
        ),
      );
    });

    test('hub: denied on https is reported, not retried in clear', () async {
      var plainCalls = 0;
      final hub = HubHttpClient(
        credentials: HubCredentialStore(InMemorySettingsStore()),
        secureClientFactory: (_) => MockClient((_) async => throw _errno(65)),
        plainClientFactory: () => MockClient((_) async {
          plainCalls++;
          return http.Response('[]', 200);
        }),
      );
      await expectLater(
        hub.send(
          '10.0.0.2',
          '001788FFFEAABBCC',
          const HttpRequestDto(method: 'GET', path: '/api/u/lights', body: ''),
        ),
        throwsA(
          isA<HubLocalNetworkDeniedException>()
              .having((e) => e, 'type', isA<HubTransportException>())
              .having(
                (e) => friendlyErrorText(e, fallback: 'generic'),
                'shown text',
                localNetworkDeniedMessage,
              ),
        ),
      );
      expect(plainCalls, 0);
    });

    test('a non-Apple platform never reports the gate', () async {
      debugLocalNetworkGatePlatform = false;
      final client = KasaControlClient(
        FakeSpecCodec(),
        exchange: (host, port, request, timeout) async => throw _errno(65),
      );
      await expectLater(
        client.send('192.168.1.30', 9999, const KasaRequestDto(json: '{}')),
        throwsA(
          isA<KasaControlException>().having(
            (e) => e,
            'not the denial',
            isNot(isA<LocalNetworkDenial>()),
          ),
        ),
      );
    });
  });
}
