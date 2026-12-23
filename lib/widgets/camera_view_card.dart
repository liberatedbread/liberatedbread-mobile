// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/mono_text.dart';
import '../core/camera_stream_url.dart';
import '../core/error_text.dart';
import '../core/log.dart';
import '../providers/ha_provider.dart' show urlOpenerProvider;
import '../providers/network_control_provider.dart'
    show deviceCredentialStoreProvider;
import '../providers/spec_codec_provider.dart';
import '../services/camera_feed_service.dart';
import '../services/camera_video_player.dart';
import '../services/mjpeg_feed.dart';
import '../services/spec_codec.dart';
import '../services/tls_trust.dart' show identityFor;

/// Live camera view for a device whose spec declares a `camera:` block.
/// Renders nothing when the spec has no camera, so it can sit unconditionally
/// in a device screen.
///
/// What each kind of stream gets:
///
/// - `mjpeg_snapshot_poll` (the Snapmaker U1): one JPEG fetched at the spec's
///   rate, with the WebSocket keepalive held open while the card is mounted.
/// - `mjpeg`: the multipart stream, cut into frames in Dart ([MjpegFeedService]).
/// - `hls`, and `rtsp` on Android: the platform's own player, through
///   `video_player` ([CameraVideoSession]).
/// - `rtsp` elsewhere and `rtsps` everywhere: the stream's address, an action
///   that hands it to a video player (VLC on iOS) and one that copies it —
///   see [cameraPlaysInApp] for why those are not drawn here.
/// - `webrtc`: a sentence. It needs per-vendor signalling no spec states.
///
/// A stream whose address needs something only the user knows (a user name,
/// a password, a stream token) asks for it first and keeps it in the device's
/// credentials. An address holding one is a secret: it is drawn masked, never
/// logged, and leaves the card only for the player or the clipboard, on a tap.
///
/// Everything stops when the app is backgrounded and starts again on return:
/// a camera nobody is looking at should not be streaming to a locked phone.
///
/// Frames are held as one [ImageProvider] at a time. `Image.memory` keys the
/// global [ImageCache] on the bytes object, so a polled feed that handed each
/// frame straight to it left every decoded bitmap resident until the cache's
/// 100 MB ceiling forced the oldest out — ~30 s of a 720p feed at 1 fps, and
/// held for as long as the screen stayed open. Each new frame evicts the
/// previous provider, dispose evicts the last, and decoding is sized to the
/// card's own width so a 1280-wide snapshot is not decoded at 1280 to be drawn
/// at 360.
class CameraViewCard extends ConsumerStatefulWidget {
  final String specYaml;
  final String host;

  /// The device's credential-store identity (`NetworkDevice.credentialIdentity`),
  /// so what the user types for the camera is kept — and forgotten — with the
  /// rest of the device's secrets. Defaults to the host-keyed identity.
  final String? identity;

  const CameraViewCard({
    super.key,
    required this.specYaml,
    required this.host,
    this.identity,
  });

  @override
  ConsumerState<CameraViewCard> createState() => _CameraViewCardState();
}

/// What the card is showing for the chosen stream.
enum _Surface {
  /// Frames drawn here: a polled snapshot or an MJPEG stream.
  frames,

  /// The platform player.
  video,

  /// The address, to open in another app.
  external,

  /// The address needs values the user has not given yet.
  signIn,
}

class _CameraViewCardState extends ConsumerState<CameraViewCard>
    with WidgetsBindingObserver {
  CameraDto? _camera;

  /// The streams this card can do something with, in the spec's order.
  List<CameraStreamDto> _streams = const [];
  CameraStreamDto? _stream;
  _Surface? _surface;

  /// The chosen stream's address once it could be built.
  CameraStreamUrl? _address;

  /// What the user has stored for this device, by store name.
  Map<String, String> _stored = const {};
  final Map<String, TextEditingController> _fieldControllers = {};
  bool _saving = false;

  StreamSubscription<Uint8List>? _sub;
  CameraVideoSession? _session;
  bool _videoReady = false;
  Timer? _reconnect;

  /// Bumped whenever the feed is stopped or restarted, so a late completion
  /// from the one before is dropped.
  int _feedEpoch = 0;
  bool _backgrounded = false;

  /// The latest frame, as the one provider the card owns — see the class
  /// note. Replaced, never accumulated.
  ImageProvider? _frame;

  /// The decode width for the next frame, in physical pixels: the card's
  /// laid-out width times the device pixel ratio, recorded by the layout
  /// pass so the next frame is decoded no larger than it will be drawn. Null
  /// until the card has laid out once, in which case a frame decodes at its
  /// native size.
  int? _cacheWidth;
  String? _error;

  /// A line under the external actions: "Copied", "Install VLC…".
  String? _notice;

  /// Set when the device has a camera but no stream this app can do anything
  /// with: the plain-language note that replaces the picture. Not an error —
  /// nothing failed — so it is not drawn as one.
  String? _unsupported;
  Timer? _firstFrameTimeout;

  /// How long to wait for the first frame before telling the user the camera
  /// is not responding, rather than spinning forever on a declared-but-
  /// unreachable feed.
  static const _firstFrameGrace = Duration(seconds: 15);

  /// How long after an MJPEG stream ends before it is opened again.
  static const _reconnectDelay = Duration(seconds: 3);

  /// What a feed refused for pointing off the device says: the spec, not the
  /// camera, is at fault, and a pack is the only way such a spec arrives.
  static const _refusedText =
      'This device’s spec points its camera at a different address than the '
      'device’s own, so it is not shown. If the spec came from a spec pack, '
      'remove that pack.';

  String get _identity => widget.identity ?? identityFor(host: widget.host);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_resolve());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (_backgrounded) return;
      _backgrounded = true;
      _stopFeed(keepPicture: true);
    } else if (state == AppLifecycleState.resumed && _backgrounded) {
      _backgrounded = false;
      if (mounted && _stream != null) _startFeed();
    }
  }

  static CameraStreamKind _kindOf(CameraStreamDto stream) =>
      cameraStreamKind(stream.transport, stream.urlTemplate);

  /// Whether the card has anything to offer for [kind].
  static bool _presentable(CameraStreamKind kind) =>
      kind != CameraStreamKind.webrtc && kind != CameraStreamKind.unknown;

  /// Lower is better: a picture drawn here before one played here before
  /// one opened elsewhere.
  static int _rank(CameraStreamKind kind) => switch (kind) {
    CameraStreamKind.snapshotPoll => 0,
    CameraStreamKind.mjpeg => 1,
    _ when cameraPlaysInApp(kind) => 2,
    CameraStreamKind.rtsp => 3,
    _ => 4,
  };

  Future<void> _resolve() async {
    try {
      final camera = await ref
          .read(specCodecProvider)
          .cameraForDevice(specYaml: widget.specYaml);
      if (!mounted) return;
      final streams = [
        for (final stream in camera?.streams ?? const <CameraStreamDto>[])
          if (_presentable(_kindOf(stream))) stream,
      ];
      if (streams.isEmpty) {
        setState(() {
          _camera = camera;
          _unsupported = _unsupportedText(camera?.streams);
        });
        return;
      }
      // The first of the best kind: the spec lists its main stream first.
      var chosen = streams.first;
      for (final stream in streams) {
        if (_rank(_kindOf(stream)) < _rank(_kindOf(chosen))) chosen = stream;
      }
      final needsStore = streams.any(
        (s) => cameraUrlFields(s.urlTemplate).isNotEmpty,
      );
      final stored = needsStore
          ? await ref.read(deviceCredentialStoreProvider).credentials(_identity)
          : const <String, String>{};
      if (!mounted) return;
      setState(() {
        _camera = camera;
        _streams = streams;
        _stream = chosen;
        _stored = stored;
      });
      _startFeed();
    } on Object catch (e) {
      Log.spec.warning('camera resolve failed', error: e);
      if (mounted) {
        setState(() => _error = 'Could not read the camera configuration.');
      }
    }
  }

  /// The stored value for [field]: the camera's own entry, or one the spec's
  /// commands already had the user enter under the same name (Bambu's
  /// `access_code` drives both the printer and its camera).
  String? _valueFor(CameraUrlField field) =>
      _stored[field.storeName] ?? _stored[field.name];

  /// Stop whatever is feeding the picture. [keepPicture] leaves the last
  /// frame up (backgrounding); otherwise the surface is cleared.
  void _stopFeed({bool keepPicture = false}) {
    _feedEpoch++;
    _firstFrameTimeout?.cancel();
    _firstFrameTimeout = null;
    _reconnect?.cancel();
    _reconnect = null;
    unawaited(_sub?.cancel());
    _sub = null;
    final session = _session;
    if (session != null) {
      if (keepPicture) {
        unawaited(session.pause().catchError((Object _) {}));
      } else {
        session.changes.removeListener(_onVideoChanged);
        _session = null;
        _videoReady = false;
        unawaited(session.dispose().catchError((Object _) {}));
      }
    }
    if (!keepPicture) {
      final last = _frame;
      _frame = null;
      if (last != null) _evict(last);
    }
  }

  /// Start the chosen stream: work out its address, then whichever surface
  /// its kind gets.
  void _startFeed() {
    final stream = _stream;
    if (stream == null || _backgrounded) return;
    final kind = _kindOf(stream);

    // A paused player picks up where it was.
    if (_session != null && _surface == _Surface.video) {
      unawaited(_session!.resume().catchError((Object _) {}));
      return;
    }

    if (kind == CameraStreamKind.snapshotPoll) {
      // The feed service fills and checks this one's address itself.
      setState(() {
        _surface = _Surface.frames;
        _address = null;
        _error = null;
      });
      _listen(
        ref
            .read(cameraFeedServiceProvider)
            .frames(
              host: widget.host,
              stream: stream,
              keepalive: _camera?.keepalive,
            ),
        reconnects: false,
      );
      return;
    }

    final fields = cameraUrlFields(stream.urlTemplate);
    final values = <String, String>{
      for (final field in fields)
        if (_valueFor(field) case final String value) field.name: value,
    };
    if (values.length < fields.length) {
      setState(() {
        _surface = _Surface.signIn;
        _address = null;
        _error = null;
      });
      return;
    }
    final CameraStreamUrl address;
    try {
      address = buildCameraStreamUrl(
        template: stream.urlTemplate,
        host: widget.host,
        port: stream.defaultPort,
        values: values,
      );
    } on CameraStreamUrlException catch (e) {
      // The message names a label, never a value.
      Log.spec.debug('camera address not usable: ${e.message}');
      setState(() {
        _surface = _Surface.frames;
        _address = null;
        _error = e.offDevice
            ? _refusedText
            : 'Could not work out this camera’s address.';
      });
      return;
    }

    if (kind == CameraStreamKind.mjpeg) {
      setState(() {
        _surface = _Surface.frames;
        _address = address;
        _error = null;
      });
      _listen(
        ref.read(mjpegFeedServiceProvider).frames(address.url),
        reconnects: true,
      );
    } else if (cameraPlaysInApp(kind)) {
      setState(() {
        _surface = _Surface.video;
        _address = address;
        _error = null;
        _videoReady = false;
      });
      unawaited(_startVideo(address.url, kind));
    } else {
      setState(() {
        _surface = _Surface.external;
        _address = address;
        _error = null;
      });
    }
  }

  /// Draw [frames] as they come. An MJPEG stream that ends ([reconnects]) is
  /// opened again after a pause; the polled feed never ends by itself.
  void _listen(Stream<Uint8List> frames, {required bool reconnects}) {
    final epoch = ++_feedEpoch;
    void again() {
      if (!reconnects || !mounted || epoch != _feedEpoch) return;
      _reconnect?.cancel();
      _reconnect = Timer(_reconnectDelay, () {
        if (mounted && epoch == _feedEpoch && !_backgrounded) _startFeed();
      });
    }

    _sub = frames.listen(
      (bytes) {
        if (!mounted || epoch != _feedEpoch) return;
        // A frame arrived: the feed works, so cancel the not-responding
        // timeout and clear any prior error.
        _firstFrameTimeout?.cancel();
        _firstFrameTimeout = null;
        _showFrame(bytes);
      },
      onError: (Object e) {
        // Never the error itself for a stream with an address of ours: it
        // may quote a URL holding the camera's password.
        Log.spec.debug(
          'camera feed error',
          error: reconnects ? e.runtimeType : e,
        );
        // A refused camera URL is final: the feed started nothing and
        // never will, so waiting out the first-frame grace would only
        // end on "isn't responding", blaming a camera nobody asked.
        if (e is CameraUrlRefusedException && mounted) {
          _firstFrameTimeout?.cancel();
          _firstFrameTimeout = null;
          setState(() => _error = _refusedText);
          return;
        }
        again();
      },
      onDone: again,
    );
    // The feed service swallows transient fetch failures and keeps polling,
    // so a camera that never answers surfaces no error — it would spin
    // forever. Time out the wait for the first frame and say so.
    _firstFrameTimeout?.cancel();
    _firstFrameTimeout = Timer(_firstFrameGrace, () {
      if (mounted && epoch == _feedEpoch && _frame == null) {
        setState(() => _error = 'The camera isn’t responding.');
      }
    });
  }

  Future<void> _startVideo(Uri url, CameraStreamKind kind) async {
    final epoch = ++_feedEpoch;
    final session = ref.read(cameraVideoSessionFactoryProvider)(url, kind);
    _session = session;
    try {
      await session.start().timeout(_firstFrameGrace);
      if (!mounted || epoch != _feedEpoch) {
        if (identical(_session, session)) _session = null;
        unawaited(session.dispose().catchError((Object _) {}));
        return;
      }
      session.changes.addListener(_onVideoChanged);
      setState(() => _videoReady = true);
    } on Object catch (e) {
      // The plugin's error can quote the URL it was handed.
      Log.spec.debug('camera video did not start: ${e.runtimeType}');
      if (identical(_session, session)) _session = null;
      unawaited(session.dispose().catchError((Object _) {}));
      if (mounted && epoch == _feedEpoch) {
        setState(
          () => _error = e is UserFacingException
              ? e.message
              : 'The camera isn’t responding.',
        );
      }
    }
  }

  void _onVideoChanged() {
    final failure = _session?.failure;
    if (!mounted || failure == null || failure == _error) return;
    setState(() => _error = failure);
  }

  void _choose(CameraStreamDto stream) {
    if (stream == _stream) return;
    _stopFeed();
    setState(() {
      _stream = stream;
      _notice = null;
    });
    _startFeed();
  }

  TextEditingController _controllerFor(CameraUrlField field) =>
      _fieldControllers.putIfAbsent(
        field.name,
        () => TextEditingController(text: _valueFor(field) ?? ''),
      );

  Future<void> _saveSignIn() async {
    final stream = _stream;
    if (stream == null || _saving) return;
    final fields = cameraUrlFields(stream.urlTemplate);
    final entered = {
      for (final field in fields) field: _controllerFor(field).text.trim(),
    };
    if (entered.values.any((v) => v.isEmpty)) {
      setState(() => _notice = 'Fill in every field to see the camera.');
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      final store = ref.read(deviceCredentialStoreProvider);
      for (final entry in entered.entries) {
        await store.save(_identity, entry.key.storeName, entry.value);
      }
      if (!mounted) return;
      setState(() {
        _stored = {
          ..._stored,
          for (final entry in entered.entries) entry.key.storeName: entry.value,
        };
        _saving = false;
      });
      _startFeed();
    } on Object catch (e) {
      Log.spec.warning('camera sign-in not stored: ${e.runtimeType}');
      if (mounted) {
        setState(() {
          _saving = false;
          _notice = 'Could not store that on this phone.';
        });
      }
    }
  }

  /// Back to the sign-in form, to correct what was typed.
  void _editSignIn() {
    _stopFeed();
    setState(() {
      _surface = _Surface.signIn;
      _address = null;
      _error = null;
      _notice = null;
    });
  }

  /// Hand the stream to another app. On iOS that is VLC by name — nothing
  /// else there takes an RTSP address; elsewhere whatever app claims the
  /// scheme.
  Future<void> _openExternally() async {
    final address = _address;
    if (address == null) return;
    final apple = defaultTargetPlatform == TargetPlatform.iOS;
    var opened = false;
    try {
      opened = await ref.read(urlOpenerProvider)(
        apple ? vlcStreamUri(address.url) : address.url,
      );
    } on Object catch (e) {
      // Not the error: a launch failure quotes the URL it could not open.
      Log.spec.debug('camera stream not opened: ${e.runtimeType}');
    }
    if (!mounted) return;
    setState(
      () => _notice = opened ? null : 'Install VLC to view this camera.',
    );
  }

  Future<void> _copyAddress() async {
    final address = _address;
    if (address == null) return;
    await Clipboard.setData(ClipboardData(text: address.url.toString()));
    if (!mounted) return;
    setState(
      () => _notice = address.hasSecrets
          ? 'Copied, including the camera’s sign-in.'
          : 'Copied.',
    );
  }

  /// What to say for a camera none of whose [streams] can be drawn, or null
  /// when there is no camera to speak of.
  static String? _unsupportedText(List<CameraStreamDto>? streams) {
    if (streams == null || streams.isEmpty) return null;
    final kinds = <String>{
      for (final stream in streams)
        cameraStreamKindName(_kindOf(stream), stream.transport),
    }.where((name) => name.isNotEmpty).toList();
    if (kinds.isEmpty) return 'This camera’s stream type isn’t supported yet.';
    final plural = kinds.length > 1;
    return 'This camera’s stream type${plural ? 's' : ''} '
        '(${kinds.join(', ')}) ${plural ? 'aren’t' : 'isn’t'} supported yet.';
  }

  /// Why the chosen stream is offered as an address and not as a picture.
  static String _externalReason(CameraStreamKind kind) =>
      kind == CameraStreamKind.rtsps
      ? 'This camera streams encrypted RTSP (RTSPS), which the app can’t '
            'play itself. Open it in a video player such as VLC.'
      : 'This phone has no built-in player for RTSP, so the app can’t show '
            'this stream itself. Open it in a video player such as VLC.';

  /// Swap the displayed frame for [bytes], and drop the one it replaces
  /// from the image cache.
  ///
  /// The provider is built here rather than in build(), because the cache
  /// key is the provider: the previous one has to be the very object that
  /// was drawn for its eviction to find the entry. `ResizeImage` wraps the
  /// bytes so the decode is sized to the card; its key wraps the inner key,
  /// which is why the eviction goes through the wrapper.
  void _showFrame(Uint8List bytes) {
    final previous = _frame;
    final next = ResizeImage.resizeIfNeeded(
      _cacheWidth,
      null,
      MemoryImage(bytes),
    );
    setState(() {
      _frame = next;
      _error = null;
    });
    if (previous != null) _evict(previous);
  }

  /// Best effort: an entry that is still decoding or was never inserted
  /// evicts as false, which is fine — the point is that nothing stays.
  static void _evict(ImageProvider provider) {
    unawaited(
      provider.evict().catchError((Object e) {
        Log.spec.debug('camera frame evict failed', error: e);
        return false;
      }),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopFeed();
    for (final controller in _fieldControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Draw nothing until we KNOW this device has a camera stream (or reading
    // its config errored). Rendering the card+spinner while resolving flashed
    // it on every network device screen, cameraless ones included.
    final unsupported = _unsupported;
    final surface = _surface;
    if (surface == null && _error == null && unsupported == null) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final stream = _stream;
    final showsPicture =
        surface == _Surface.frames ||
        surface == _Surface.video ||
        (surface == null && _error != null);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: [
                Icon(Icons.videocam_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Semantics(
                  container: true,
                  header: true,
                  child: Text('Camera', style: text.titleSmall),
                ),
              ],
            ),
          ),
          if (_streams.length > 1 && stream != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: DropdownButton<CameraStreamDto>(
                key: const ValueKey('camera-stream-choice'),
                isExpanded: true,
                value: stream,
                items: [
                  for (final (index, option) in _streams.indexed)
                    DropdownMenuItem(
                      value: option,
                      child: Text(
                        option.name ?? 'Stream ${index + 1}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) _choose(value);
                },
              ),
            ),
          // No black 16:9 box for a picture that is not coming: just the
          // sentence.
          if (surface == null && _error == null && unsupported != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Text(
                unsupported,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          if (surface == _Surface.signIn && stream != null)
            _signInForm(context, stream),
          if (surface == _Surface.external && stream != null)
            _externalPanel(context, stream),
          if (showsPicture) _picture(context),
          if (showsPicture &&
              stream != null &&
              cameraUrlFields(stream.urlTemplate).isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _editSignIn,
                child: const Text('Change sign-in'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _signInForm(BuildContext context, CameraStreamDto stream) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final fields = cameraUrlFields(stream.urlTemplate);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This camera needs its own sign-in before it will show a '
            'picture. It is stored on this phone only.',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          for (final field in fields) ...[
            const SizedBox(height: 12),
            TextField(
              key: ValueKey('camera-field-${field.name}'),
              controller: _controllerFor(field),
              obscureText: field.secret,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: field == fields.last
                  ? TextInputAction.done
                  : TextInputAction.next,
              onSubmitted: field == fields.last
                  ? (_) => unawaited(_saveSignIn())
                  : null,
              decoration: InputDecoration(
                labelText: field.label,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          if (_notice != null) ...[
            const SizedBox(height: 8),
            Text(
              _notice!,
              style: text.bodySmall?.copyWith(color: scheme.error),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _saving ? null : () => unawaited(_saveSignIn()),
            child: const Text('Show camera'),
          ),
        ],
      ),
    );
  }

  Widget _externalPanel(BuildContext context, CameraStreamDto stream) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final address = _address;
    final apple = defaultTargetPlatform == TargetPlatform.iOS;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _externalReason(_kindOf(stream)),
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (address != null) ...[
            const SizedBox(height: 8),
            // Masked: this text can be read over a shoulder and screenshotted.
            SelectableText(
              address.masked,
              key: const ValueKey('camera-address'),
              style: text.bodySmall?.monospaced,
            ),
            if (address.hasSecrets) ...[
              const SizedBox(height: 4),
              Text(
                'Opening or copying it hands over the camera’s sign-in.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => unawaited(_openExternally()),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(apple ? 'Open in VLC' : 'Open in a video player'),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_copyAddress()),
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy address'),
                ),
                if (cameraUrlFields(stream.urlTemplate).isNotEmpty)
                  TextButton(
                    onPressed: _editSignIn,
                    child: const Text('Change sign-in'),
                  ),
              ],
            ),
          ],
          if (_notice != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(_notice!, style: text.bodySmall),
            ),
          ],
        ],
      ),
    );
  }

  Widget _picture(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final frame = _frame;
    final session = _session;
    final playing =
        _surface == _Surface.video && _videoReady && session != null;
    return AspectRatio(
      aspectRatio: (playing ? session.aspectRatio : null) ?? 16 / 9,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Recorded, not setState'd: it is read when the NEXT frame
          // arrives, and the frame in hand is already sized.
          final width = constraints.maxWidth;
          if (width.isFinite && width > 0) {
            _cacheWidth = (width * MediaQuery.devicePixelRatioOf(context))
                .ceil();
          }
          return Container(
            color: Colors.black,
            alignment: Alignment.center,
            padding: _error != null ? const EdgeInsets.all(12) : null,
            child: _error != null
                ? Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: text.bodySmall?.copyWith(color: scheme.error),
                  )
                : playing
                ? session.view()
                : frame != null
                ? Image(
                    image: frame,
                    gaplessPlayback: true,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white54,
                    ),
                  )
                : const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
          );
        },
      ),
    );
  }
}
