// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/camera_stream_url.dart';

void main() {
  group('cameraStreamKind', () {
    test('reads the transport', () {
      expect(
        cameraStreamKind('mjpeg_snapshot_poll', 'http://{address}/a.jpg'),
        CameraStreamKind.snapshotPoll,
      );
      expect(
        cameraStreamKind('MJPEG', 'http://{address}/v'),
        CameraStreamKind.mjpeg,
      );
      expect(
        cameraStreamKind('hls', 'http://{address}/v.m3u8'),
        CameraStreamKind.hls,
      );
      expect(
        cameraStreamKind('rtsp', 'rtsp://{address}/v'),
        CameraStreamKind.rtsp,
      );
      expect(
        cameraStreamKind('rtsps', 'rtsps://{address}/v'),
        CameraStreamKind.rtsps,
      );
      expect(
        cameraStreamKind('webrtc', 'http://{address}/v'),
        CameraStreamKind.webrtc,
      );
      expect(
        cameraStreamKind('onvif', 'http://{address}/v'),
        CameraStreamKind.unknown,
      );
    });

    test('an rtsp transport over an rtsps address is RTSPS', () {
      // bambu-lab-lan declares exactly this.
      expect(
        cameraStreamKind(
          'rtsp',
          'rtsps://bblp:{access_code}@{address}:322/streaming/live/1',
        ),
        CameraStreamKind.rtsps,
      );
    });
  });

  group('cameraUrlFields', () {
    test('everything but the address, once each, in order', () {
      final fields = cameraUrlFields(
        'rtsp://{user}:{password}@{address}:{port}/x?u={user}',
      );
      expect(fields.map((f) => f.name), ['user', 'password']);
      expect(fields.map((f) => f.secret), [false, true]);
      expect(fields.map((f) => f.label), ['User name', 'Password']);
    });

    test('the bridge address is the device, not a question', () {
      final fields = cameraUrlFields(
        'rtsp://{bridge_address}:8554/{camera_name}',
      );
      expect(fields.map((f) => f.name), ['camera_name']);
      expect(fields.single.secret, isFalse);
    });

    test('a stream token is a secret, and store names hold no dot', () {
      final field = cameraUrlFields('rtsp://{address}:7447/{stream_id}').single;
      expect(field.secret, isTrue);
      expect(field.storeName, 'camera_stream_id');
      expect(const CameraUrlField('a.b').storeName, 'camera_a_b');
      expect(const CameraUrlField('nvr_token').label, 'Nvr token');
    });
  });

  group('buildCameraStreamUrl', () {
    test('fills the address and masks the secrets', () {
      final built = buildCameraStreamUrl(
        template:
            'rtsp://{user}:{password}@{address}:554/Streaming/Channels/101',
        host: '192.168.1.20',
        values: {'user': 'admin', 'password': 'hunter22'},
      );
      expect(
        built.url.toString(),
        'rtsp://admin:hunter22@192.168.1.20:554/Streaming/Channels/101',
      );
      expect(
        built.masked,
        'rtsp://admin:••••@192.168.1.20:554/Streaming/Channels/101',
      );
      expect(built.masked, isNot(contains('hunter22')));
      expect(built.hasSecrets, isTrue);
    });

    test('a password cannot move the host', () {
      final built = buildCameraStreamUrl(
        template: 'rtsp://{user}:{password}@{address}:554/live',
        host: '192.168.1.20',
        values: {'user': 'admin', 'password': 'p@evil.example/x'},
      );
      expect(built.url.host, '192.168.1.20');
      expect(Uri.decodeComponent(built.url.userInfo), 'admin:p@evil.example/x');
    });

    test('nothing to hide: not marked secret, shown whole', () {
      final built = buildCameraStreamUrl(
        template: 'rtsp://{address}:654/test.264',
        host: '192.168.1.10',
      );
      expect(built.hasSecrets, isFalse);
      expect(built.masked, 'rtsp://192.168.1.10:654/test.264');
    });

    test('a password the spec wrote in is masked too', () {
      final built = buildCameraStreamUrl(
        template: 'rtsp://admin:factory12@{address}/live',
        host: '10.0.0.5',
      );
      expect(built.hasSecrets, isTrue);
      expect(built.masked, 'rtsp://admin:••••@10.0.0.5/live');
    });

    test('a missing value is named by its label, never guessed', () {
      expect(
        () => buildCameraStreamUrl(
          template: 'rtsp://{user}:{password}@{address}/live',
          host: '10.0.0.5',
          values: {'user': 'admin'},
        ),
        throwsA(
          isA<CameraStreamUrlException>()
              .having((e) => e.message, 'message', 'Password is missing')
              .having((e) => e.offDevice, 'offDevice', isFalse),
        ),
      );
    });

    test('an address off the device is refused', () {
      for (final template in [
        'rtsp://{user}:{password}@203.0.113.7/live',
        'rtsp://203.0.113.7/{address}',
      ]) {
        expect(
          () => buildCameraStreamUrl(
            template: template,
            host: '10.0.0.5',
            values: {'user': 'admin', 'password': 'hunter22'},
          ),
          throwsA(
            isA<CameraStreamUrlException>().having(
              (e) => e.offDevice,
              'offDevice',
              isTrue,
            ),
          ),
          reason: template,
        );
      }
    });

    test('a whole-URL placeholder is kept as the URL it was given', () {
      const raw = 'rtsp://admin:secret@10.0.0.5:554/live';
      final built = buildCameraStreamUrl(
        template: '{stream_url}',
        host: '10.0.0.5',
        values: {'stream_url': raw},
      );
      expect(built.url.toString(), raw);
      expect(built.hasSecrets, isTrue);
      expect(built.masked, isNot(contains('secret')));
      expect(
        () => buildCameraStreamUrl(
          template: '{stream_url}',
          host: '10.0.0.5',
          values: {'stream_url': 'rtsp://admin:secret@203.0.113.7/live'},
        ),
        throwsA(
          isA<CameraStreamUrlException>().having(
            (e) => e.offDevice,
            'offDevice',
            isTrue,
          ),
        ),
      );
    });

    test('a scheme that is not a camera stream is refused', () {
      expect(
        () => buildCameraStreamUrl(
          template: 'shortcuts://{address}/run',
          host: '10.0.0.5',
        ),
        throwsA(isA<CameraStreamUrlException>()),
      );
    });

    test('a host that came with a port still matches', () {
      final built = buildCameraStreamUrl(
        template: 'http://{address}/video',
        host: '127.0.0.1:8080',
      );
      expect(built.url.host, '127.0.0.1');
    });
  });

  test('the VLC hand-over carries the whole address, encoded', () {
    final uri = vlcStreamUri(
      Uri.parse('rtsp://admin:pw%40x@10.0.0.5:554/a?b=1&c=2'),
    );
    expect(uri.scheme, 'vlc-x-callback');
    expect(uri.host, 'x-callback-url');
    expect(uri.path, '/stream');
    expect(
      uri.queryParameters['url'],
      'rtsp://admin:pw%40x@10.0.0.5:554/a?b=1&c=2',
    );
    expect(uri.toString(), isNot(contains('&c=2')));
  });
}
