// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The SOAP transport, against canned HTTP. Every rule exercised here is one
// the Wemo spec publishes: control URLs come from the device's own service
// list (never a hardcoded path), the SOAPACTION quotes are part of the value,
// responses parse as envelope → Body → first child → name/text pairs, and a
// namespace-less description must parse because some firmware serves one.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/soap_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

const _setupXml = '''
<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:Belkin:device:crockpot:1</deviceType>
    <friendlyName>Kitchen Crock-Pot</friendlyName>
    <serialNumber>221517K0101769</serialNumber>
    <UDN>uuid:Crockpot-1_0-221517K0101769</UDN>
    <firmwareVersion>WeMo_WW_2.00.10966</firmwareVersion>
    <serviceList>
      <service>
        <serviceType>urn:Belkin:service:basicevent:1</serviceType>
        <controlURL>/upnp/control/basicevent1</controlURL>
      </service>
      <service>
        <serviceType>urn:Belkin:service:metainfo:1</serviceType>
        <controlURL>/upnp/control/metainfo1</controlURL>
      </service>
    </serviceList>
  </device>
</root>
''';

const _stateResponse = '''
<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
<s:Body>
<u:GetCrockpotStateResponse xmlns:u="urn:Belkin:service:basicevent:1">
<mode>51</mode>
<time>240</time>
<cookedTime>15</cookedTime>
</u:GetCrockpotStateResponse>
</s:Body>
</s:Envelope>
''';

const _faultResponse = '''
<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
<s:Body>
<s:Fault>
<faultcode>s:Client</faultcode>
<faultstring>UPnPError</faultstring>
</s:Fault>
</s:Body>
</s:Envelope>
''';

const _request = SoapRequestDto(
  service: 'urn:Belkin:service:basicevent:1',
  action: 'GetCrockpotState',
  soapAction: '"urn:Belkin:service:basicevent:1#GetCrockpotState"',
  path: '/from-the-spec',
  body: '<envelope/>',
);

void main() {
  group('fetchDescription', () {
    test('parses identity and the service list from setup.xml', () async {
      final client = SoapControlClient(
        httpClient: MockClient((request) async {
          expect(request.url.toString(), 'http://10.0.0.5:49153/setup.xml');
          return http.Response(_setupXml, 200);
        }),
      );
      final description = await client.fetchDescription('10.0.0.5', 49153);
      expect(description.friendlyName, 'Kitchen Crock-Pot');
      expect(description.deviceType, 'urn:Belkin:device:crockpot:1');
      expect(description.udn, 'uuid:Crockpot-1_0-221517K0101769');
      expect(description.firmwareVersion, 'WeMo_WW_2.00.10966');
      expect(
        description.controlUrls['urn:Belkin:service:basicevent:1'],
        '/upnp/control/basicevent1',
      );
    });

    test('reads a root-level URLBase and resolves against it', () async {
      final withUrlBase = _setupXml.replaceFirst(
        '<device>',
        '<URLBase>http://10.0.0.5:49153/upnp/</URLBase>\n  <device>',
      );
      final client = SoapControlClient(
        httpClient: MockClient(
          (request) async => http.Response(withUrlBase, 200),
        ),
      );
      final description = await client.fetchDescription('10.0.0.5', 49153);
      expect(description.urlBase, 'http://10.0.0.5:49153/upnp/');
      expect(
        resolveControlUri(
          host: '10.0.0.5',
          port: 49153,
          controlUrl: 'control/basicevent1',
          urlBase: description.urlBase,
        ).toString(),
        'http://10.0.0.5:49153/upnp/control/basicevent1',
      );
    });

    test('reads the Wemo rtos/iot markers when present, null when not', () async {
      // A Wemo setup.xml carries <rtos>/<iot>; they pick the credential layout.
      final withMarkers = _setupXml.replaceFirst(
        '<friendlyName>',
        '<rtos>1</rtos><iot>0</iot><friendlyName>',
      );
      final client = SoapControlClient(
        httpClient: MockClient(
          (request) async => http.Response(withMarkers, 200),
        ),
      );
      final description = await client.fetchDescription('10.0.0.5', 49153);
      expect(description.rtos, 1);
      expect(description.iot, 0);

      // A device without them (the plain fixture) reads null, not zero.
      final plain = SoapControlClient(
        httpClient: MockClient(
          (request) async => http.Response(_setupXml, 200),
        ),
      );
      final bare = await plain.fetchDescription('10.0.0.5', 49153);
      expect(bare.rtos, isNull);
      expect(bare.iot, isNull);
    });

    test('parses a description with no namespace at all', () async {
      // The spec records that some firmware serves setup.xml with no
      // namespace; a parser that requires it loses exactly those devices.
      final stripped = _setupXml.replaceFirst(
        ' xmlns="urn:schemas-upnp-org:device-1-0"',
        '',
      );
      final client = SoapControlClient(
        httpClient: MockClient((request) async => http.Response(stripped, 200)),
      );
      final description = await client.fetchDescription('10.0.0.5', 49153);
      expect(description.friendlyName, 'Kitchen Crock-Pot');
      expect(description.controlUrls, isNotEmpty);
    });

    test(
      'fetches the path the device advertised, not always setup.xml',
      () async {
        // A Panasonic Viera's LOCATION is http://<ip>:55000/nrc/ddd.xml; asking
        // it for /setup.xml turns a working device into a permanent error.
        final client = SoapControlClient(
          httpClient: MockClient((request) async {
            expect(request.url.toString(), 'http://10.0.0.5:55000/nrc/ddd.xml');
            return http.Response(_setupXml, 200);
          }),
        );
        final description = await client.fetchDescription(
          '10.0.0.5',
          55000,
          path: '/nrc/ddd.xml',
        );
        expect(description.controlUrls, isNotEmpty);
      },
    );

    test('a non-200 is a transport error naming the URL', () async {
      final client = SoapControlClient(
        httpClient: MockClient((request) async => http.Response('gone', 404)),
      );
      await expectLater(
        client.fetchDescription('10.0.0.5', 49153),
        throwsA(isA<SoapTransportException>()),
      );
    });

    test('a friendlyName in UTF-8 is not mangled into Latin-1', () async {
      // R-040. package:http reads a body whose Content-Type states no charset
      // as Latin-1, and a Wemo's setup.xml states none — so the one string the
      // user actually reads came back as "KÃ¼che" for every device not named
      // in ASCII. The XML declaration says utf-8 and the bytes agree.
      final named = _setupXml.replaceFirst(
        'Kitchen Crock-Pot',
        'Küche – Crock-Pot',
      );
      final client = SoapControlClient(
        httpClient: MockClient(
          (request) async => http.Response.bytes(
            utf8.encode(named),
            200,
            headers: const {'content-type': 'text/xml'},
          ),
        ),
      );
      final description = await client.fetchDescription('10.0.0.5', 49153);
      expect(description.friendlyName, 'Küche – Crock-Pot');
    });

    test('a description past the cap is refused, not buffered', () async {
      // R-042: the cap the class comment explains was pinned by nothing. The
      // host chooses the length, so this is an allocation the LAN controls.
      final client = SoapControlClient(
        httpClient: MockClient(
          (request) async => http.Response.bytes(
            Uint8List(SoapControlClient.maxResponseBytes + 1),
            200,
          ),
        ),
      );
      await expectLater(
        client.fetchDescription('10.0.0.5', 49153),
        throwsA(
          isA<SoapTransportException>().having(
            (e) => e.message,
            'message',
            contains('refusing to buffer further'),
          ),
        ),
      );
    });

    test('an oversized action reply is refused the same way', () async {
      final client = SoapControlClient(
        httpClient: MockClient(
          (request) async => http.Response.bytes(
            Uint8List(SoapControlClient.maxResponseBytes + 1),
            200,
          ),
        ),
      );
      await expectLater(
        client.send('10.0.0.5', 49153, '/upnp/control/basicevent1', _request),
        throwsA(
          isA<SoapTransportException>().having(
            (e) => e.message,
            'message',
            contains('sent more than ${SoapControlClient.maxResponseBytes}'),
          ),
        ),
      );
    });
  });

  group('send', () {
    Future<Map<String, String>> sent(
      http.Response reply, {
      List<HttpHeaderDto> headers = const [],
      void Function(http.Request)? onRequest,
    }) =>
        SoapControlClient(
          httpClient: MockClient((request) async {
            onRequest?.call(request);
            return reply;
          }),
        ).send(
          'h',
          1,
          '/c',
          SoapRequestDto(
            service: _request.service,
            action: _request.action,
            soapAction: _request.soapAction,
            body: _request.body,
            headers: headers,
          ),
        );

    test('the rendered headers go out beside its own', () async {
      late http.Request seen;
      await sent(
        http.Response(_stateResponse, 200),
        headers: const [HttpHeaderDto(name: 'X-Key', value: '0000')],
        onRequest: (request) => seen = request,
      );
      expect(seen.headers['X-Key'], '0000');
      expect(seen.headers['SOAPACTION'], _request.soapAction);
    });

    test('a 200 that returns nothing is a success with no values', () async {
      expect(await sent(http.Response('', 200)), isEmpty);
      expect(await sent(http.Response('<E><Body/></E>', 200)), isEmpty);
      await expectLater(
        sent(http.Response('not xml', 200)),
        throwsA(isA<SoapTransportException>()),
      );
      await expectLater(
        sent(http.Response(_faultResponse, 200)),
        throwsA(isA<SoapFaultException>()),
      );
    });

    test('401 and 403 are a refusal, not a failed transport', () async {
      for (final code in [401, 403]) {
        await expectLater(
          sent(http.Response('', code)),
          throwsA(isA<ControlRefusedException>()),
        );
      }
    });
  });

  group('controlPathFor', () {
    test('the device answer wins over the spec path', () {
      const description = SoapDeviceDescription(
        host: 'h',
        port: 1,
        controlUrls: {
          'urn:Belkin:service:basicevent:1': '/upnp/control/device-truth',
        },
      );
      // Published paths move across firmware generations; the device's own
      // serviceList is the authority and the spec's path only a fallback.
      expect(
        description.controlPathFor(_request),
        '/upnp/control/device-truth',
      );
    });

    test('falls back to the spec path, and to null past that', () {
      const empty = SoapDeviceDescription(host: 'h', port: 1, controlUrls: {});
      expect(empty.controlPathFor(_request), '/from-the-spec');
      const pathless = SoapRequestDto(
        service: 'urn:Belkin:service:absent:1',
        action: 'X',
        soapAction: '"urn:Belkin:service:absent:1#X"',
        path: null,
        body: '<x/>',
      );
      // Null, not a guess: POSTing to an invented path fails at the device
      // with less information than declining here.
      expect(empty.controlPathFor(pathless), isNull);
    });
  });

  group('resolveControlUri (R-039)', () {
    // UDA 1.0 lets a service spell its controlURL as an absolute URL, and
    // Sony/Panasonic-era firmware does. Treated as a bare path — which is
    // what this client did — it became
    // http://<host>:<port>/http://<host>/control, which the device answers
    // with a 404 reported to the user as "the device did not accept that".
    test('a bare path is joined to the device', () {
      expect(
        resolveControlUri(host: '10.0.0.5', port: 49153, controlUrl: '/ctl'),
        Uri.parse('http://10.0.0.5:49153/ctl'),
      );
    });

    test('an absolute url naming this device is honoured whole', () {
      expect(
        resolveControlUri(
          host: '10.0.0.5',
          port: 49153,
          controlUrl: 'http://10.0.0.5:49153/upnp/control/basicevent1',
        ),
        Uri.parse('http://10.0.0.5:49153/upnp/control/basicevent1'),
      );
    });

    test('an absolute url naming somewhere else keeps only its path', () {
      // A description that points its control endpoint at another host is
      // either broken or someone else's business, and the POST carries the
      // command — so the path is taken and the host is not.
      final uri = resolveControlUri(
        host: '10.0.0.5',
        port: 49153,
        controlUrl: 'http://192.168.9.9:80/upnp/control/basicevent1',
      );
      expect(uri.host, '10.0.0.5');
      expect(uri.port, 49153);
      expect(uri.path, '/upnp/control/basicevent1');
    });

    test('a relative url resolves against a declared URLBase', () {
      expect(
        resolveControlUri(
          host: '10.0.0.5',
          port: 49153,
          controlUrl: 'control/basicevent1',
          urlBase: 'http://10.0.0.5:49153/upnp/',
        ),
        Uri.parse('http://10.0.0.5:49153/upnp/control/basicevent1'),
      );
    });

    test('a malformed URLBase falls back to the device address', () {
      expect(
        resolveControlUri(
          host: '10.0.0.5',
          port: 49153,
          controlUrl: '/ctl',
          urlBase: '   ',
        ),
        Uri.parse('http://10.0.0.5:49153/ctl'),
      );
    });
  });

  group('send', () {
    test('POSTs the rendered body with the exact SOAPACTION header', () async {
      late http.Request seen;
      final client = SoapControlClient(
        httpClient: MockClient((request) async {
          seen = request;
          return http.Response(_stateResponse, 200);
        }),
      );
      final values = await client.send(
        '10.0.0.5',
        49153,
        '/upnp/control/basicevent1',
        _request,
      );

      expect(seen.method, 'POST');
      expect(
        seen.url.toString(),
        'http://10.0.0.5:49153/upnp/control/basicevent1',
      );
      // The quotes are part of the header value — firmware that rejects a
      // bare value does not say why.
      expect(
        seen.headers['SOAPACTION'],
        '"urn:Belkin:service:basicevent:1#GetCrockpotState"',
      );
      expect(seen.headers['Content-Type'], startsWith('text/xml'));
      expect(seen.body, '<envelope/>');

      // The reply, parsed by the published rule: Body → first child →
      // {tag: text}. One call carries the whole Crock-Pot state.
      expect(values, {'mode': '51', 'time': '240', 'cookedTime': '15'});
    });

    test('a SOAP Fault surfaces as its own exception type', () async {
      final client = SoapControlClient(
        httpClient: MockClient(
          (request) async => http.Response(_faultResponse, 200),
        ),
      );
      // A fault is the device refusing, not the network failing — a caller
      // that retries transport errors must not retry these.
      await expectLater(
        client.send('10.0.0.5', 49153, '/p', _request),
        throwsA(isA<SoapFaultException>()),
      );
    });

    test('unparseable XML is a transport error, not a crash', () async {
      final client = SoapControlClient(
        httpClient: MockClient(
          (request) async => http.Response('not xml', 200),
        ),
      );
      await expectLater(
        client.send('10.0.0.5', 49153, '/p', _request),
        throwsA(isA<SoapTransportException>()),
      );
    });

    test('a timed-out exchange says which one it was and where it went', () {
      // The motivating log line: "TimeoutException after 0:00:10.000000:
      // Future not completed". Every exchange in a Wemo adoption times out
      // identically, so a caller that logs the caught object — all of them,
      // eventually — prints something no reader can act on. The deadline
      // names itself instead.
      fakeAsync((async) {
        final client = SoapControlClient(
          // A device that accepted the connection and then went quiet, which
          // is what a Wemo does while its radio hops away.
          httpClient: MockClient(
            (request) => Completer<http.Response>().future,
          ),
        );
        Object? thrown;
        unawaited(
          client
              .send('10.22.22.1', 49153, '/upnp/control/metainfo1', _request)
              .catchError((Object e) {
                thrown = e;
                return <String, String>{};
              }),
        );

        async.elapse(SoapControlClient.timeout + const Duration(seconds: 1));
        expect(thrown, isA<SoapTransportException>());
        expect(
          thrown.toString(),
          allOf(
            contains('GetCrockpotState'),
            contains('timed out after 10s'),
            contains('http://10.22.22.1:49153/upnp/control/metainfo1'),
          ),
        );
      });
    });

    test('a timed-out description fetch names the port it was probing', () {
      fakeAsync((async) {
        final client = SoapControlClient(
          httpClient: MockClient(
            (request) => Completer<http.Response>().future,
          ),
        );
        Object? thrown;
        unawaited(
          client
              .fetchDescription('10.22.22.1', 49153)
              .then<void>((_) {}, onError: (Object e) => thrown = e),
        );

        async.elapse(SoapControlClient.timeout + const Duration(seconds: 1));
        expect(
          thrown.toString(),
          allOf(
            contains('description fetch timed out'),
            contains('10.22.22.1:49153/setup.xml'),
          ),
        );
      });
    });

    // A bare Future.timeout only abandoned the future: the request stayed in
    // flight holding a socket against a Wemo that has a handful of worker
    // threads. HttpControlClient aborts through the trigger; SOAP now does.
    for (final (name, run)
        in <(String, Future<Object?> Function(SoapControlClient))>[
          (
            'an action',
            (c) => c.send(
              '10.22.22.1',
              49153,
              '/upnp/control/basicevent1',
              _request,
            ),
          ),
          (
            'a description fetch',
            (c) => c.fetchDescription('10.22.22.1', 49153),
          ),
        ]) {
      test('the deadline aborts $name, not just the waiting', () {
        fakeAsync((async) {
          var aborted = false;
          final client = SoapControlClient(
            httpClient: MockClient.streaming((request, body) async {
              if (request case http.Abortable(:final abortTrigger?)) {
                unawaited(abortTrigger.then((_) => aborted = true));
              }
              // Connected, then silent.
              return http.StreamedResponse(
                StreamController<List<int>>().stream,
                200,
              );
            }),
          );
          Object? thrown;
          unawaited(
            run(client).then<void>((_) {}, onError: (Object e) => thrown = e),
          );

          async.elapse(SoapControlClient.timeout + const Duration(seconds: 1));
          expect(thrown, isA<SoapTransportException>());
          expect(aborted, isTrue, reason: 'the request must actually end');
        });
      });
    }
  });
  test('a redirect from the device is not followed', () async {
    final follows = <bool>[];
    final client = SoapControlClient(
      httpClient: MockClient((request) async {
        follows.add(request.followRedirects);
        return request.url.path.endsWith('setup.xml')
            ? http.Response(_setupXml, 200)
            : http.Response(_stateResponse, 200);
      }),
    );
    await client.fetchDescription('10.0.0.5', 49153);
    await client.send('10.0.0.5', 49153, '/upnp/control/basicevent1', _request);
    expect(follows, [false, false]);
  });
}
