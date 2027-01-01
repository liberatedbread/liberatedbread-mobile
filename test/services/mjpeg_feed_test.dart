// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/mjpeg_feed.dart';

/// A stand-in JPEG: SOI, [fill] bytes of body, EOI.
Uint8List _jpeg(int fill, {int body = 0x11}) => Uint8List.fromList([
  0xFF, 0xD8, //
  ...List.filled(fill, body),
  0xFF, 0xD9,
]);

List<int> _part(
  Uint8List jpeg, {
  bool length = true,
  String boundary = 'frame',
}) => [
  ...ascii.encode('--$boundary\r\nContent-Type: image/jpeg\r\n'),
  if (length) ...ascii.encode('Content-Length: ${jpeg.length}\r\n'),
  ...ascii.encode('\r\n'),
  ...jpeg,
  ...ascii.encode('\r\n'),
];

void main() {
  group('MjpegFrameParser', () {
    test('whole parts in one chunk come out as frames, in order', () {
      final parser = MjpegFrameParser();
      final a = _jpeg(10), b = _jpeg(20, body: 0x22);
      final frames = parser.add([..._part(a), ..._part(b)]);
      expect(frames, [a, b]);
    });

    test('a stream cut at every possible byte gives the same frames', () {
      final a = _jpeg(40), b = _jpeg(7, body: 0x33), c = _jpeg(90, body: 0x44);
      final stream = [..._part(a), ..._part(b, length: false), ..._part(c)];
      for (var cut = 1; cut < stream.length; cut++) {
        final parser = MjpegFrameParser();
        final frames = [
          ...parser.add(stream.sublist(0, cut)),
          ...parser.add(stream.sublist(cut)),
        ];
        expect(frames, [a, b, c], reason: 'cut at $cut');
      }
    });

    test('fed a byte at a time', () {
      final a = _jpeg(30), b = _jpeg(5);
      final parser = MjpegFrameParser();
      final frames = <Uint8List>[];
      for (final byte in [..._part(a), ..._part(b)]) {
        frames.addAll(parser.add([byte]));
      }
      expect(frames, [a, b]);
    });

    test('Content-Length carries a frame past an end marker inside it', () {
      // An embedded thumbnail: FF D9 in the middle of the picture.
      final jpeg = Uint8List.fromList([
        0xFF, 0xD8, 1, 2, 0xFF, 0xD9, 3, 4, 5, 0xFF, 0xD9, //
      ]);
      final parser = MjpegFrameParser();
      expect(parser.add(_part(jpeg)), [jpeg]);
    });

    test('a Content-Length that lies falls back to the markers', () {
      final jpeg = _jpeg(12);
      final bytes = [
        ...ascii.encode('--frame\r\nContent-Length: 6\r\n\r\n'),
        ...jpeg,
        ...ascii.encode('\r\n'),
        ..._part(_jpeg(3)),
      ];
      final parser = MjpegFrameParser();
      expect(parser.add(bytes), [jpeg, _jpeg(3)]);
    });

    test('malformed headers do not stop the frames', () {
      final a = _jpeg(9), b = _jpeg(4);
      final bytes = [
        ...ascii.encode(
          'garbage with no boundary\r\nContent-Length: banana\r\n',
        ),
        ...ascii.encode('Content-Length: 99999999999999999999\r\n\r\n'),
        ...a,
        ...ascii.encode('\r\n--other-boundary\r\nX-Nothing\r\n\r\n'),
        ...b,
      ];
      final parser = MjpegFrameParser();
      expect(parser.add(bytes), [a, b]);
    });

    test('an oversized frame is dropped, and the next one still arrives', () {
      final parser = MjpegFrameParser(maxFrameBytes: 64);
      final big = _jpeg(500), ok = _jpeg(20);
      final frames = <Uint8List>[];
      final stream = [..._part(big, length: false), ..._part(ok)];
      for (var i = 0; i < stream.length; i += 50) {
        frames.addAll(
          parser.add(
            stream.sublist(i, i + 50 > stream.length ? stream.length : i + 50),
          ),
        );
        // Never holds more than a frame's worth plus the header tail.
        expect(parser.bufferedBytes, lessThanOrEqualTo(64 + 600));
      }
      expect(frames, [ok]);
      expect(parser.oversizedFrames, 1);
    });

    test('an oversized frame that states its length is dropped too', () {
      final parser = MjpegFrameParser(maxFrameBytes: 64);
      final frames = parser.add([..._part(_jpeg(500)), ..._part(_jpeg(8))]);
      expect(frames, [_jpeg(8)]);
      expect(parser.oversizedFrames, 1);
    });

    test('bytes that never hold a frame are not kept', () {
      final parser = MjpegFrameParser();
      for (var i = 0; i < 200; i++) {
        expect(parser.add(List.filled(4096, 0x20)), isEmpty);
      }
      expect(parser.bufferedBytes, lessThanOrEqualTo(512));
    });
  });

  group('MjpegFeedService', () {
    test(
      'streams frames from a multipart response and sends Basic auth',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        String? authorization;
        String? requested;
        final a = _jpeg(10), b = _jpeg(25, body: 0x55);
        server.listen((request) async {
          authorization = request.headers.value(
            HttpHeaders.authorizationHeader,
          );
          requested = request.uri.toString();
          request.response.headers.set(
            HttpHeaders.contentTypeHeader,
            'multipart/x-mixed-replace; boundary=frame',
          );
          request.response.add(_part(a));
          await request.response.flush();
          request.response.add(_part(b));
          await request.response.close();
        });

        final frames = await const MjpegFeedService()
            .frames(
              Uri.parse(
                'http://admin:p%40ss@127.0.0.1:${server.port}/video?x=1',
              ),
            )
            .toList();
        expect(frames, [a, b]);
        expect(requested, '/video?x=1');
        expect(
          authorization,
          'Basic ${base64Encode(utf8.encode('admin:p@ss'))}',
        );
      },
    );

    test('a refusal is an error that names no address', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = HttpStatus.unauthorized;
        await request.response.close();
      });
      Object? error;
      await const MjpegFeedService()
          .frames(Uri.parse('http://admin:hunter22@127.0.0.1:${server.port}/v'))
          .handleError((Object e) => error = e)
          .drain<void>();
      expect(error, isA<MjpegUnavailableException>());
      expect('$error', isNot(contains('hunter22')));
    });

    test('a redirect from the camera is not followed', () async {
      var targetHits = 0;
      final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => target.close(force: true));
      target.listen((request) async {
        targetHits++;
        request.response.add(_part(_jpeg(5)));
        await request.response.close();
      });
      final device = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => device.close(force: true));
      device.listen((request) async {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${target.port}/video',
          );
        await request.response.close();
      });
      Object? error;
      await const MjpegFeedService()
          .frames(Uri.parse('http://127.0.0.1:${device.port}/v'))
          .handleError((Object e) => error = e)
          .drain<void>();
      expect(targetHits, 0, reason: 'a redirect must not leave the camera');
      expect(error, isA<MjpegUnavailableException>());
    });

    test('cancelling closes the connection', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final closed = Completer<void>();
      server.listen((request) async {
        request.response.bufferOutput = false;
        final timer = Timer.periodic(const Duration(milliseconds: 10), (_) {
          request.response.add(_part(_jpeg(10)));
        });
        unawaited(
          request.response.done.catchError((Object _) {}).whenComplete(() {
            timer.cancel();
            if (!closed.isCompleted) closed.complete();
          }),
        );
      });
      final first = Completer<void>();
      final sub = const MjpegFeedService()
          .frames(Uri.parse('http://127.0.0.1:${server.port}/v'))
          .listen((_) {
            if (!first.isCompleted) first.complete();
          });
      await first.future.timeout(const Duration(seconds: 5));
      await sub.cancel();
      await closed.future.timeout(const Duration(seconds: 5));
    });
  });
}
