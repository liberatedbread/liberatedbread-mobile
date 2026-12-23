// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../core/camera_stream_url.dart';
import '../core/network_overrides.dart';

/// One camera stream being played by the platform's own video player.
///
/// The seam between the camera card and `video_player`: the card knows this
/// and nothing about the plugin, so a widget test plays a fake and no test
/// needs a platform channel.
abstract class CameraVideoSession {
  /// Open the stream and start playing. Throws when it cannot be opened.
  Future<void> start();

  /// The picture. Only valid after [start] completes.
  Widget view();

  /// Width over height, once known.
  double? get aspectRatio;

  /// Fires when playback fails after it started (the camera went away).
  Listenable get changes;

  /// What went wrong, or null while all is well. Never contains the URL.
  String? get failure;

  Future<void> pause();
  Future<void> resume();
  Future<void> dispose();
}

/// Whether this build's platform player can draw [kind] inside the app.
///
/// - HLS: AVPlayer (iOS, macOS) and ExoPlayer (Android) both play it.
/// - RTSP: ExoPlayer only. AVFoundation has no RTSP at all, and the players
///   that do (libVLC, libmpv) are LGPL libraries tens of megabytes large —
///   not something this app links.
/// - RTSPS: nowhere. ExoPlayer's RTSP wants a caller-supplied TLS socket
///   factory the plugin does not expose, and these cameras present
///   certificates nothing vouches for.
/// - Linux and Windows have no `video_player` implementation.
bool cameraPlaysInApp(CameraStreamKind kind) {
  if (kIsWeb) return false;
  switch (kind) {
    case CameraStreamKind.hls:
      return defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS;
    case CameraStreamKind.rtsp:
      return defaultTargetPlatform == TargetPlatform.android;
    case CameraStreamKind.snapshotPoll ||
        CameraStreamKind.mjpeg ||
        CameraStreamKind.rtsps ||
        CameraStreamKind.webrtc ||
        CameraStreamKind.unknown:
      return false;
  }
}

class _VideoPlayerSession implements CameraVideoSession {
  final Uri _url;
  final VideoPlayerController _controller;

  _VideoPlayerSession(this._url, CameraStreamKind kind)
    : _controller = VideoPlayerController.networkUrl(
        _url,
        formatHint: kind == CameraStreamKind.hls ? VideoFormat.hls : null,
        // A camera is watched, not listened to alongside the user's music.
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );

  @override
  Future<void> start() async {
    // The player is the platform's own, so nothing in Dart could stop it.
    NetworkOverrides.global?.refuse(_url.host);
    await _controller.initialize();
    await _controller.setVolume(0);
    await _controller.play();
  }

  @override
  Widget view() => VideoPlayer(_controller);

  @override
  double? get aspectRatio {
    final value = _controller.value;
    if (!value.isInitialized) return null;
    final ratio = value.aspectRatio;
    return ratio.isFinite && ratio > 0 ? ratio : null;
  }

  @override
  Listenable get changes => _controller;

  /// The plugin's error text can quote the URL it was given, and the URL can
  /// hold the camera's password — so this says THAT it failed and no more.
  @override
  String? get failure =>
      _controller.value.hasError ? 'The camera stream stopped.' : null;

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> resume() => _controller.play();

  @override
  Future<void> dispose() => _controller.dispose();
}

/// Makes the session for one stream. Overridden in tests.
final cameraVideoSessionFactoryProvider =
    Provider<CameraVideoSession Function(Uri url, CameraStreamKind kind)>(
      (ref) => _VideoPlayerSession.new,
    );
