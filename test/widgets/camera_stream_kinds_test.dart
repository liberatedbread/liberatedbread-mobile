// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What the camera card does for each kind of stream the catalogue declares
// beyond the polled snapshot (camera_view_card_test.dart): MJPEG, HLS, RTSP,
// RTSPS — and what it does with the secrets their addresses carry.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/camera_stream_url.dart';
import 'package:liberated_bread_mobile/core/log.dart';
import 'package:liberated_bread_mobile/demo/demo_network.dart';
import 'package:liberated_bread_mobile/providers/ha_provider.dart'
    show urlOpenerProvider;
import 'package:liberated_bread_mobile/providers/network_control_provider.dart'
    show deviceCredentialStoreProvider;
import 'package:liberated_bread_mobile/providers/spec_codec_provider.dart';
import 'package:liberated_bread_mobile/services/camera_video_player.dart';
import 'package:liberated_bread_mobile/services/device_credential_store.dart';
import 'package:liberated_bread_mobile/services/mjpeg_feed.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/camera_view_card.dart';

import '../fakes/fake_spec_codec.dart';
import '../fakes/in_memory_settings_store.dart';

class _FakeMjpeg implements MjpegFeedService {
  final List<Uri> opened = [];
  final List<StreamController<Uint8List>> feeds = [];

  @override
  Duration get connectTimeout => Duration.zero;
  @override
  Duration get idleTimeout => Duration.zero;

  @override
  Stream<Uint8List> frames(Uri url) {
    opened.add(url);
    final controller = StreamController<Uint8List>();
    feeds.add(controller);
    return controller.stream;
  }
}

class _FakeSession extends ChangeNotifier implements CameraVideoSession {
  final Uri url;
  final CameraStreamKind kind;
  bool started = false, disposed = false, paused = false;
  Object? startError;
  String? _failure;

  _FakeSession(this.url, this.kind);

  void fail(String message) {
    _failure = message;
    notifyListeners();
  }

  @override
  Future<void> start() async {
    if (startError case final error?) throw error;
    started = true;
  }

  @override
  Widget view() => const ColoredBox(
    key: ValueKey('fake-video'),
    color: Colors.blue,
    child: SizedBox.expand(),
  );

  @override
  double? get aspectRatio => 4 / 3;
  @override
  Listenable get changes => this;
  @override
  String? get failure => _failure;
  @override
  Future<void> pause() async => paused = true;
  @override
  Future<void> resume() async => paused = false;
  @override
  // ignore: must_call_super
  Future<void> dispose() async => disposed = true;
}

/// A 1x1 PNG the engine can decode.
Uint8List _png() => Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, //
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, //
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, //
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82, //
]);

const _hikvision = CameraDto(
  streams: [
    CameraStreamDto(
      name: 'Main stream (RTSP)',
      transport: 'rtsp',
      urlTemplate:
          'rtsp://{user}:{password}@{address}:554/Streaming/Channels/101',
    ),
    CameraStreamDto(
      name: 'Sub stream (RTSP)',
      transport: 'rtsp',
      urlTemplate:
          'rtsp://{user}:{password}@{address}:554/Streaming/Channels/102',
    ),
  ],
);

const _vevor = CameraDto(
  streams: [
    CameraStreamDto(
      transport: 'rtsp',
      urlTemplate: 'rtsp://{address}:654/test.264',
    ),
  ],
);

void main() {
  late _FakeMjpeg mjpeg;
  late List<_FakeSession> sessions;
  late List<Uri> launched;
  late bool launchResult;
  late InMemorySettingsStore settings;

  setUp(() {
    mjpeg = _FakeMjpeg();
    sessions = [];
    launched = [];
    launchResult = true;
    settings = InMemorySettingsStore();
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    Log.clearSecrets();
  });

  Future<void> pump(
    WidgetTester tester,
    CameraDto camera, {
    Object Function(Uri url)? startError,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          specCodecProvider.overrideWithValue(
            FakeSpecCodec(cameraResult: camera),
          ),
          mjpegFeedServiceProvider.overrideWithValue(mjpeg),
          cameraVideoSessionFactoryProvider.overrideWithValue((url, kind) {
            final session = _FakeSession(url, kind)
              ..startError = startError?.call(url);
            sessions.add(session);
            return session;
          }),
          urlOpenerProvider.overrideWithValue((url) async {
            launched.add(url);
            return launchResult;
          }),
          deviceCredentialStoreProvider.overrideWithValue(
            DeviceCredentialStore(settings),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CameraViewCard(
                specYaml: 'yaml',
                host: '10.0.0.5',
                identity: 'mac:aa:bb',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> disposeCard(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    await tester.pump();
  }

  /// Everything a person could read off the card.
  String onScreen(WidgetTester tester) => [
    for (final e in find.byType(Text).evaluate()) (e.widget as Text).data ?? '',
    for (final e in find.byType(SelectableText).evaluate())
      (e.widget as SelectableText).data ?? '',
  ].join('\n');

  testWidgets('MJPEG: frames are drawn, and a stream that ends is reopened', (
    tester,
  ) async {
    await pump(
      tester,
      const CameraDto(
        streams: [
          CameraStreamDto(
            transport: 'mjpeg',
            urlTemplate: 'http://{address}:8080/video',
          ),
        ],
      ),
    );
    expect(mjpeg.opened, [Uri.parse('http://10.0.0.5:8080/video')]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    mjpeg.feeds.single.add(_png());
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);

    // The camera ends the response: the card opens it again after a pause.
    await mjpeg.feeds.single.close();
    await tester.pump(const Duration(seconds: 4));
    expect(mjpeg.opened, hasLength(2));

    await disposeCard(tester);
    expect(mjpeg.feeds.last.hasListener, isFalse);
  });

  testWidgets('MJPEG stops in the background and starts again on return', (
    tester,
  ) async {
    await pump(
      tester,
      const CameraDto(
        streams: [
          CameraStreamDto(
            transport: 'mjpeg',
            urlTemplate: 'http://{address}/v',
          ),
        ],
      ),
    );
    mjpeg.feeds.single.add(_png());
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(mjpeg.feeds.single.hasListener, isFalse);
    // The last picture stays up rather than a spinner.
    expect(find.byType(Image), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(mjpeg.opened, hasLength(2));
    expect(mjpeg.feeds.last.hasListener, isTrue);
    await disposeCard(tester);
  });

  testWidgets('a camera address off the device is refused, not opened', (
    tester,
  ) async {
    await pump(
      tester,
      const CameraDto(
        streams: [
          CameraStreamDto(
            transport: 'mjpeg',
            urlTemplate: 'http://203.0.113.7/video',
          ),
        ],
      ),
    );
    expect(mjpeg.opened, isEmpty);
    expect(find.textContaining('different address'), findsOneWidget);
    await disposeCard(tester);
  });

  testWidgets('HLS plays in the platform player', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(
      tester,
      const CameraDto(
        streams: [
          CameraStreamDto(
            transport: 'hls',
            urlTemplate: 'http://{address}/live/index.m3u8',
          ),
        ],
      ),
    );
    expect(sessions.single.url, Uri.parse('http://10.0.0.5/live/index.m3u8'));
    expect(sessions.single.kind, CameraStreamKind.hls);
    expect(sessions.single.started, isTrue);
    expect(find.byKey(const ValueKey('fake-video')), findsOneWidget);
    expect(
      tester.widget<AspectRatio>(find.byType(AspectRatio)).aspectRatio,
      4 / 3,
    );

    // Backgrounded: paused, not torn down. Back: resumed, same session.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(sessions.single.paused, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(sessions, hasLength(1));
    expect(sessions.single.paused, isFalse);

    sessions.single.fail('The camera stream stopped.');
    await tester.pump();
    expect(find.text('The camera stream stopped.'), findsOneWidget);

    await disposeCard(tester);
    expect(sessions.single.disposed, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a player that will not start says the camera is not answering', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pump(
      tester,
      _vevor,
      startError: (url) => StateError('player refused $url'),
    );
    expect(find.text('The camera isn’t responding.'), findsOneWidget);
    expect(sessions.single.disposed, isTrue);
    await disposeCard(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a reason written for the user is given as it is', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pump(tester, _vevor, startError: (_) => const DemoNetworkException());
    expect(find.text('Not available in demo mode.'), findsOneWidget);
    await disposeCard(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('RTSP plays in the app on Android', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pump(tester, _vevor);
    expect(sessions.single.url, Uri.parse('rtsp://10.0.0.5:654/test.264'));
    expect(sessions.single.kind, CameraStreamKind.rtsp);
    expect(find.byKey(const ValueKey('fake-video')), findsOneWidget);
    expect(find.text('Open in VLC'), findsNothing);
    await disposeCard(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('RTSP on iPhone: the address, Open in VLC, and why', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(tester, _vevor);
    expect(sessions, isEmpty);
    expect(find.byType(AspectRatio), findsNothing);
    expect(find.textContaining('no built-in player for RTSP'), findsOneWidget);
    expect(find.text('rtsp://10.0.0.5:654/test.264'), findsOneWidget);
    // Nothing to hand over, so no warning about a sign-in.
    expect(find.textContaining('hands over'), findsNothing);

    await tester.tap(find.text('Open in VLC'));
    await tester.pump();
    expect(launched.single.scheme, 'vlc-x-callback');
    expect(
      launched.single.queryParameters['url'],
      'rtsp://10.0.0.5:654/test.264',
    );
    expect(find.text('Install VLC to view this camera.'), findsNothing);
    await disposeCard(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('no player installed: says to install VLC', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    launchResult = false;
    await pump(tester, _vevor);
    await tester.tap(find.text('Open in VLC'));
    await tester.pump();
    expect(find.text('Install VLC to view this camera.'), findsOneWidget);
    await disposeCard(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('RTSPS is handed to a player everywhere, Android included', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    settings.values['credential.mac:aa:bb.access_code'] = '12345678';
    await pump(
      tester,
      const CameraDto(
        streams: [
          // bambu-lab-lan: transport says rtsp, the address says rtsps.
          CameraStreamDto(
            transport: 'rtsp',
            urlTemplate:
                'rtsps://bblp:{access_code}@{address}:322/streaming/live/1',
          ),
        ],
      ),
    );
    expect(sessions, isEmpty);
    expect(find.textContaining('encrypted RTSP (RTSPS)'), findsOneWidget);
    // The code the printer's own commands stored is reused, and masked.
    expect(
      find.text('rtsps://bblp:••••@10.0.0.5:322/streaming/live/1'),
      findsOneWidget,
    );
    expect(onScreen(tester), isNot(contains('12345678')));

    await tester.tap(find.text('Open in a video player'));
    await tester.pump();
    expect(
      launched.single.toString(),
      'rtsps://bblp:12345678@10.0.0.5:322/streaming/live/1',
    );
    await disposeCard(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'a camera that needs a sign-in asks, stores it, then masks it on screen',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final logged = <String>[];
      final previous = Log.sink;
      Log.sink = (record) => logged.add('$record');
      addTearDown(() => Log.sink = previous);

      await pump(tester, _hikvision);
      // Nothing opened, nothing shown, until the user says who they are.
      expect(find.text('Open in VLC'), findsNothing);
      expect(find.byKey(const ValueKey('camera-field-user')), findsOneWidget);
      final password = find.byKey(const ValueKey('camera-field-password'));
      expect(tester.widget<TextField>(password).obscureText, isTrue);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('camera-field-user')))
            .obscureText,
        isFalse,
      );

      // Half a form is not a sign-in.
      await tester.enterText(
        find.byKey(const ValueKey('camera-field-user')),
        'admin',
      );
      await tester.tap(find.text('Show camera'));
      await tester.pump();
      expect(
        find.text('Fill in every field to see the camera.'),
        findsOneWidget,
      );
      expect(settings.values, isEmpty);

      await tester.enterText(password, 'hunter22/@');
      await tester.tap(find.text('Show camera'));
      await tester.pump();
      await tester.pump();

      expect(settings.values, {
        'credential.mac:aa:bb.camera_user': 'admin',
        'credential.mac:aa:bb.camera_password': 'hunter22/@',
      });
      expect(
        find.text('rtsp://admin:••••@10.0.0.5:554/Streaming/Channels/101'),
        findsOneWidget,
      );
      expect(onScreen(tester), isNot(contains('hunter22')));
      expect(
        find.textContaining('hands over the camera’s sign-in'),
        findsOneWidget,
      );

      // The player gets the real thing, the password encoded so it cannot
      // move the host.
      await tester.tap(find.text('Open in VLC'));
      await tester.pump();
      final handed = Uri.parse(launched.single.queryParameters['url']!);
      expect(handed.host, '10.0.0.5');
      expect(Uri.decodeComponent(handed.userInfo), 'admin:hunter22/@');

      // So does the clipboard, and the card says what it copied.
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.tap(find.text('Copy address'));
      await tester.pump();
      expect(copied.single, handed.toString());
      expect(
        find.text('Copied, including the camera’s sign-in.'),
        findsOneWidget,
      );

      // Nothing logged along the way holds the password.
      expect(logged.join('\n'), isNot(contains('hunter22')));

      // The other stream uses the same sign-in without asking again.
      await tester.tap(find.byKey(const ValueKey('camera-stream-choice')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sub stream (RTSP)').last);
      await tester.pumpAndSettle();
      expect(
        find.text('rtsp://admin:••••@10.0.0.5:554/Streaming/Channels/102'),
        findsOneWidget,
      );

      // And it can be corrected.
      await tester.tap(find.text('Change sign-in'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('camera-field-password')),
        findsOneWidget,
      );
      expect(find.text('Open in VLC'), findsNothing);

      await disposeCard(tester);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('WebRTC beside RTSP: the RTSP stream is the one offered', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    settings.values['credential.mac:aa:bb.camera_camera_name'] = 'porch';
    await pump(
      tester,
      const CameraDto(
        streams: [
          CameraStreamDto(
            transport: 'webrtc',
            urlTemplate: 'http://{bridge_address}:8889/{camera_name}',
          ),
          CameraStreamDto(
            transport: 'rtsp',
            urlTemplate: 'rtsp://{bridge_address}:8554/{camera_name}',
          ),
        ],
      ),
    );
    expect(find.textContaining('supported yet'), findsNothing);
    // A camera's name is not a secret, so it is shown.
    expect(find.text('rtsp://10.0.0.5:8554/porch'), findsOneWidget);
    // One presentable stream: no chooser.
    expect(find.byKey(const ValueKey('camera-stream-choice')), findsNothing);
    await disposeCard(tester);
    debugDefaultTargetPlatformOverride = null;
  });
}
