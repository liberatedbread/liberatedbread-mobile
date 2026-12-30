// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/services/twinkly_session.dart';

/// Lights that take one token at a time, the last one verified.
class _Lights {
  final heard = <HttpRequestDto>[];
  var _issued = 0;
  String? live;

  /// Turns away every token, however fresh.
  bool stubborn = false;

  List<String> get paths => [
    for (final request in heard) request.path.replaceFirst('/xled/v1/', ''),
  ];

  static String? token(HttpRequestDto request) => request.headers
      .where((h) => h.name == 'X-Auth-Token')
      .map((h) => h.value)
      .firstOrNull;

  Future<String> send(HttpRequestDto request) async {
    await Future<void>.delayed(Duration.zero);
    heard.add(request);
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;
    switch (request.path) {
      case '/xled/v1/login':
        expect(token(request), isNull);
        expect(base64.decode(body['challenge'] as String), hasLength(32));
        return jsonEncode({
          'authentication_token': 'token-${++_issued}',
          'authentication_token_expires_in': 14400,
          'challenge-response': 'answer',
          'code': 1000,
        });
      case '/xled/v1/verify':
        expect(body, {'challenge-response': 'answer'});
        live = token(request);
        return '{"code": 1000}';
      default:
        if (stubborn || token(request) != live) {
          throw const ControlRefusedException();
        }
        return request.path.endsWith('bad')
            ? '{"code": 1104}'
            : '{"code":1000}';
    }
  }
}

HttpRequestDto _post(String path) =>
    HttpRequestDto(method: 'POST', path: '/xled/v1/$path', body: '{}');

void main() {
  late _Lights lights;
  late TwinklySession session;

  setUp(() {
    lights = _Lights();
    session = TwinklySession(lights.send);
  });

  test('logs in before the first command and not before the next', () async {
    await session.send(_post('led/mode'));
    await session.send(_post('led/out/brightness'));
    expect(lights.paths, ['login', 'verify', 'led/mode', 'led/out/brightness']);
    expect(_Lights.token(lights.heard.last), 'token-1');
  });

  test('commands sent together share one login', () async {
    await Future.wait([
      session.send(_post('led/mode')),
      session.send(_post('led/out/brightness')),
    ]);
    expect(lights.paths.where((p) => p == 'login'), hasLength(1));
  });

  test('a colour is followed by the mode that shows it', () async {
    await session.send(_post('led/color'));
    expect(lights.paths.skip(2), ['led/color', 'led/mode']);
    expect(jsonDecode(lights.heard.last.body), {'mode': 'color'});
  });

  test('a token another app ended is replaced once', () async {
    await session.send(_post('led/mode'));
    lights.live = 'somebody else';
    lights.heard.clear();
    await session.send(_post('led/mode'));
    expect(lights.paths, ['led/mode', 'login', 'verify', 'led/mode']);

    lights
      ..stubborn = true
      ..heard.clear();
    await expectLater(
      session.send(_post('led/mode')),
      throwsA(isA<ControlRefusedException>()),
    );
    expect(lights.paths, ['led/mode', 'login', 'verify', 'led/mode']);
  });

  test('a token is let go before it runs out', () async {
    final start = DateTime(2026);
    await withClock(Clock.fixed(start), () => session.send(_post('led/mode')));
    lights.heard.clear();
    await withClock(
      Clock.fixed(start.add(const Duration(hours: 4))),
      () => session.send(_post('led/mode')),
    );
    expect(lights.paths.first, 'login');
  });

  test(
    'what needs no login gets none, and a refusal in words is one',
    () async {
      await expectLater(
        session.send(_post('bad')),
        throwsA(isA<HttpControlException>()),
      );
      final before = lights.heard.length;
      lights.live = null;
      await session.send(
        const HttpRequestDto(method: 'GET', path: '/xled/v1/gestalt', body: ''),
      );
      expect(lights.heard, hasLength(before + 1));
    },
  );
}
