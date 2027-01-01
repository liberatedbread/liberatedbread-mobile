// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/http_control_service.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';

void main() {
  late HttpServer device;
  late HttpServer elsewhere;
  final heard = <String>[];
  final strayed = <String>[];

  setUp(() async {
    heard.clear();
    strayed.clear();
    elsewhere = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    elsewhere.listen((request) async {
      strayed.add(request.uri.path);
      await request.response.close();
    });
    device = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    device.listen((request) async {
      heard.add('${request.method} ${request.uri.path}');
      final response = request.response;
      switch (request.uri.path) {
        case '/moved':
          response
            ..statusCode = HttpStatus.movedPermanently
            ..headers.set('location', '/moved/')
            ..write('see there');
        case '/done':
          response
            ..statusCode = HttpStatus.seeOther
            ..headers.set('location', '/moved/');
        case '/away':
          response
            ..statusCode = HttpStatus.found
            ..headers.set('location', 'http://127.0.0.1:${elsewhere.port}/x');
        case '/loop':
          response
            ..statusCode = HttpStatus.found
            ..headers.set('location', '/loop');
        default:
          response.write('state for ${request.headers.value('AUTH')}');
      }
      await response.close();
    });
  });

  tearDown(() async {
    await device.close(force: true);
    await elsewhere.close(force: true);
  });

  Future<String> send(String method, String path) => HttpControlClient().send(
    '127.0.0.1',
    device.port,
    HttpRequestDto(
      method: method,
      path: path,
      body: '',
      headers: const [HttpHeaderDto(name: 'AUTH', value: 'key')],
    ),
  );

  test('a redirect within the device is followed, headers and all', () async {
    expect(await send('GET', '/moved'), 'state for key');
    expect(await send('POST', '/done'), 'state for key');
    expect(heard, ['GET /moved', 'GET /moved/', 'POST /done', 'GET /moved/']);
  });

  test('a redirect off the device is not, and a loop ends', () async {
    for (final path in ['/away', '/loop']) {
      await expectLater(
        send('GET', path),
        throwsA(isA<HttpControlException>()),
      );
    }
    expect(strayed, isEmpty);
  });
}
