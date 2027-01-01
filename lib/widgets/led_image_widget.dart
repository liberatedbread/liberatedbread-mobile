// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/color_names.dart';
import '../core/error_text.dart';
import '../core/hex.dart';
import '../core/led_pixels.dart';
import '../core/log.dart';
import '../core/value_format.dart';
import '../providers/ble_provider.dart';
import '../providers/command_sequence_provider.dart';
import '../providers/panel_resolution_cache_provider.dart';
import '../providers/saved_designs_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../services/ble_write_plan_runner.dart';
import '../services/led_image_link.dart';
import '../services/print/photo_source.dart';
import '../services/panel_size_query.dart';
import '../services/saved_designs_store.dart';
import '../services/spec_codec.dart';
import '../services/stored_upload_event_reader.dart';
import 'color_picker_dialog.dart';
import 'confirm_dialog.dart';
import 'filter_menu.dart';
import 'led_content_dialogs.dart';
import 'led_designs.dart';
import 'small_spinner.dart';

// Sized here for years before printing needed it too; re-exported so callers
// that learned it from this file keep finding it.
export '../services/ble_write_plan_runner.dart' show writePayloadForMtu;

/// The cids of the USER (diy==1) effects in an effect-list snapshot — the ones
/// to remove so a freshly stored animation loop is the only thing the device
/// autoruns. Non-diy / built-in effects (diy==0) are excluded: hardware showed
/// they do not join the autorun rotation, and removing them is not ours to do.
/// Pure so the diy/built-in split is unit-testable without the BLE machinery.
List<int> diyEffectCidsToClear(Iterable<EffectEntryDto> entries) => [
  for (final e in entries)
    if (e.diy == 1) e.cid,
];

/// The first id of a fresh stored design spanning [count] consecutive cids:
/// one for a picture or text, one per frame for an animation (stored as a
/// still per frame at `base..base+count-1`).
///
/// Ids come from a high band, unlikely to collide with catalogue effects
/// (hardware accepts ids it has never seen). The search starts where [seed]
/// (the clock) lands in the band and walks forward, wrapping within it, to the
/// first base whose whole range is clear of [saved] — every design's `cid`
/// AND its `frameCids`, because an animation occupies each frame's id on the
/// device while its entry records only the base as `cid`. A clash would store
/// the new design over another's slot, and leave the replay list with two
/// entries addressing it. Pure so the choice is unit-testable.
int freshStoredCid(int seed, Iterable<SavedDesign> saved, {int count = 1}) {
  const first = 900001;
  const band = 90000;
  final taken = {
    for (final d in saved) ...[d.cid, ...d.frameCids],
  };
  bool clear(int base) {
    for (var i = 0; i < count; i++) {
      if (taken.contains(base + i)) return false;
    }
    return true;
  }

  for (var step = 0; step < band; step++) {
    final base = first + (seed + step) % band;
    if (clear(base)) return base;
  }
  throw StateError('no free stored-design id left on this device');
}

/// The TUTU doodle format's palette ceiling (see the daniao encoder): a frame
/// with more distinct colours than this cannot be sent at all.
const int maxFrameColors = 16;

/// Reduce [rgb] to at most [maxColors] distinct colours by keeping the
/// most-used ones and remapping every dropped colour to its nearest kept
/// neighbour (squared RGB distance).
///
/// The encoder REJECTS an over-palette frame rather than quantizing silently,
/// so what the device shows always matches the preview — which means the
/// preview itself must never exceed the palette. Every mutation that can push
/// a frame past the limit (painting a 17th colour onto a 16-colour design,
/// resize padding with black, loading a design) runs its result through this,
/// so the canvas the user sees IS the canvas the device gets.
///
/// [protect], a packed 0xRRGGBB value, is always kept when present in the
/// frame — the colour the user just painted must win over a least-used
/// background colour, or strokes would visibly come out wrong.
///
/// Returns [rgb] unchanged (same identity) when it already fits, which is
/// every frame outside the pathological cases. Pure for tests.
Uint8List quantizeFrame(Uint8List rgb, {int? protect}) {
  final counts = <int, int>{};
  for (var i = 0; i + 2 < rgb.length; i += 3) {
    final c = (rgb[i] << 16) | (rgb[i + 1] << 8) | rgb[i + 2];
    counts[c] = (counts[c] ?? 0) + 1;
  }
  if (counts.length <= maxFrameColors) return rgb;

  final byUse = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  final kept = <int>{};
  if (protect != null && counts.containsKey(protect)) kept.add(protect);
  for (final c in byUse) {
    if (kept.length >= maxFrameColors) break;
    kept.add(c);
  }

  int distance(int a, int b) {
    final dr = ((a >> 16) & 0xFF) - ((b >> 16) & 0xFF);
    final dg = ((a >> 8) & 0xFF) - ((b >> 8) & 0xFF);
    final db = (a & 0xFF) - (b & 0xFF);
    return dr * dr + dg * dg + db * db;
  }

  final remap = <int, int>{};
  for (final c in counts.keys) {
    if (kept.contains(c)) continue;
    var best = kept.first;
    var bestDist = distance(c, best);
    for (final k in kept) {
      final d = distance(c, k);
      if (d < bestDist) {
        best = k;
        bestDist = d;
      }
    }
    remap[c] = best;
  }

  final out = Uint8List.fromList(rgb);
  for (var i = 0; i + 2 < out.length; i += 3) {
    final c = (out[i] << 16) | (out[i + 1] << 8) | out[i + 2];
    final to = remap[c];
    if (to == null) continue;
    out[i] = (to >> 16) & 0xFF;
    out[i + 1] = (to >> 8) & 0xFF;
    out[i + 2] = to & 0xFF;
  }
  return out;
}

/// Copy an RGB888 frame onto a new canvas size, preserving the overlapping
/// region (anchored top-left) and filling new area with black.
///
/// Resizing must not eat the user's drawing: shrinking crops, growing pads.
/// Pure so the geometry is unit-testable.
Uint8List resizeFrame(
  Uint8List src,
  int oldWidth,
  int oldHeight,
  int newWidth,
  int newHeight,
) {
  final out = Uint8List(newWidth * newHeight * 3);
  final copyWidth = oldWidth < newWidth ? oldWidth : newWidth;
  final copyHeight = oldHeight < newHeight ? oldHeight : newHeight;
  for (var y = 0; y < copyHeight; y++) {
    for (var x = 0; x < copyWidth; x++) {
      final from = (y * oldWidth + x) * 3;
      final to = (y * newWidth + x) * 3;
      out[to] = src[from];
      out[to + 1] = src[from + 1];
      out[to + 2] = src[from + 2];
    }
  }
  return out;
}

/// Starting canvas dimension for a device-reported panel the app hasn't
/// queried yet: a common small size, clamped to the spec's platform bound.
/// A bound below 1 is a malformed spec (spec packs are refreshable input);
/// floor it rather than divide the grid by zero. Pure for tests.
int initialCanvasSize(int? max) {
  if (max == null || max >= 16) return 16;
  return max < 1 ? 1 : max;
}

/// The largest dimension worth opening a canvas at, for a device that states
/// a fixed resolution.
///
/// A display's fixed resolution IS its canvas, so it is used as given. A roll
/// printer's "resolution" is how far the paper could go — tens of thousands
/// of rows — and an RGB buffer that size is tens of megabytes allocated
/// before the user has drawn anything. Above this the editor opens small and
/// the size box raises it, which is what the box is for.
///
/// 576 covers every display in the catalogue (the widest is the Even G1's
/// 576x136 lens; the biggest matrix panels are 64x64), and a square canvas
/// that size is under 1 MB rather than 75.
const int maxInitialFixedCanvas = 576;

/// [max] when it is a plausible display dimension, else a small canvas.
@visibleForTesting
int plausibleCanvasSizeForTest(int? max) => _plausibleCanvasSize(max);

int _plausibleCanvasSize(int? max) {
  if (max == null) return 16;
  if (max < 1) return 1;
  return max <= maxInitialFixedCanvas ? max : initialCanvasSize(max);
}

/// Parse a user-entered canvas dimension, clamped to `1..max`.
///
/// Free-form entry rather than a preset list: real panels report sizes like
/// 25x50, and forcing the nearest preset shears every row on the device (the
/// display buffer is row-major at the device's true width). Returns null for
/// non-numeric input so the caller can keep the previous size. A declared
/// `max` below 1 is malformed spec data; treat it as 1 rather than hand
/// `clamp` an inverted range, which throws. Pure for tests.
int? parseCanvasSize(String input, {int? max}) {
  final value = int.tryParse(input.trim());
  if (value == null) return null;
  final ceiling = max == null ? 255 : (max < 1 ? 1 : max);
  return value.clamp(1, ceiling);
}

/// Animation-rate slider bounds and initial value in milliseconds per frame,
/// from the spec's declared limits with usable defaults where it is silent.
/// A declared interval at or below zero would spin the preview timer and the
/// stream loop flat out; 16 ms (~60 fps) is faster than any real panel and
/// keeps both loops sane. Pure for tests.
({int min, int max, int initial}) frameIntervalBoundsMs(ImageUploadDto spec) {
  final declared = spec.minFrameIntervalMs ?? 50;
  final min = declared < 16 ? 16 : declared;
  final max = min > 2000 ? min : 2000;
  final initial = (spec.defaultFrameIntervalMs ?? 200).clamp(min, max);
  return (min: min, max: max, initial: initial);
}

/// Generic editor for pixel-display devices: draw a static image or an
/// animation and push it over BLE.
///
/// Entirely spec-driven — nothing here is specific to one brand. The spec's
/// `image_upload` feature declares the surface (resolution, animation
/// support, rate bounds) and its `protocol_handler` names the Rust encoder
/// that turns RGB frames into device writes, so a new pixel device gets this
/// UI by shipping a spec plus a handler, with no widget changes. Animations
/// are streamed: frames are encoded and written at the chosen interval until
/// stopped, which is also how rate control works — the interval slider IS the
/// animation rate.
class LedImageWidget extends ConsumerStatefulWidget {
  final String deviceId;
  final ImageUploadDto imageUpload;

  /// The spec's device-side STORAGE capability, when it declares one — lets the
  /// editor persist the canvas as a standalone microapp that plays after
  /// disconnect. `null` for devices that only take live frames.
  final StoredUploadDto? storedUpload;
  final String specYaml;

  /// The device's advertised manufacturer data (company id -> value bytes),
  /// captured at scan. For a `device_reported` panel that advertises its real
  /// resolution (see the spec's `resolution_advertisement`), this lets the
  /// canvas default to the true panel size instead of a guessed 16×16 — a
  /// too-small canvas leaves the panel's outer strands unwritten. Empty when
  /// no advertisement was captured; the canvas then falls back to the default
  /// the user can adjust.
  final Map<int, List<int>> manufacturerData;

  /// Whether the pixel surface is paper rather than LEDs — a cat printer, a
  /// label printer. The editor is the same (draw or import, then send), but a
  /// printer's card said "LED image" and "Send to device", which describes
  /// the wrong kind of device; as a printer it says what the button does.
  final bool isPrinter;

  /// The device's link when it is not BLE — a Wi-Fi panel. Null (every BLE
  /// device) keeps the BLE write plans and queries; set, every picture and
  /// the size query go through it instead, and nothing here touches BLE.
  final LedImageLink? link;

  const LedImageWidget({
    super.key,
    required this.deviceId,
    required this.imageUpload,
    this.storedUpload,
    required this.specYaml,
    this.manufacturerData = const {},
    this.isPrinter = false,
    this.link,
  });

  @override
  ConsumerState<LedImageWidget> createState() => _LedImageWidgetState();
}

/// Drawing palette. Black doubles as the eraser — LEDs off.
const List<Color> _palette = [
  Colors.white,
  Colors.red,
  Colors.orange,
  Colors.yellow,
  Colors.green,
  Colors.cyan,
  Colors.blue,
  Colors.purple,
  Colors.pink,
  Colors.black,
];

// AutomaticKeepAliveClientMixin: this State holds the user's drawing and the
// live streaming loop, and it lives inside the control panel's virtualized
// ListView — without keep-alive, scrolling the editor past the cache extent
// disposes it, silently stopping an active stream and discarding the frames.
class _LedImageWidgetState extends ConsumerState<LedImageWidget>
    with AutomaticKeepAliveClientMixin {
  late int _width;
  late int _height;
  final List<Uint8List> _frames = [];
  int _current = 0;
  bool _animationMode = false;
  late int _intervalMs;
  // Red is visible on the black default canvas, and too dark to light a panel
  // that is only on or off.
  late Color _brush = _palette[_oneColour ? 0 : 1];

  /// What was chosen of [ImageUploadDto.uploadOptions], by name.
  final Map<String, int> _options = {};

  /// The last message whole, for a panel that will scroll it: the canvas
  /// shows it shrunk to fit. Gone once the canvas is something else.
  ({int width, Uint8List rgb})? _strip;

  /// Whether a tap fills an area instead of setting one pixel.
  bool _filling = false;

  /// Earlier and undone states of the canvas, newest last.
  final List<_CanvasState> _undo = [];
  final List<_CanvasState> _redo = [];
  static const _undoLimit = 30;

  LiveFace? _liveFace;
  Timer? _liveTimer;
  bool _liveSending = false;
  Timer? _previewTimer;
  bool _streaming = false;

  /// While connected the curtain HOLDS one frame — it only autoruns the cycle
  /// after disconnect. This timer drives the cycle in-app by stepping through
  /// the loop's frames with `play_effect`, so the panel animates without the
  /// user disconnecting. The device's own autorun (set up by [_startLoop]) is
  /// what takes over once disconnected.
  Timer? _deviceCycleTimer;
  List<({int cid, int slot})> _deviceCycleFrames = const [];
  int _deviceCycleIndex = 0;
  bool _deviceCycleSending = false;
  String _deviceCycleService = '';
  String _deviceCycleChar = '';

  /// Fastest the on-device cycle steps, regardless of the animation's rate — a
  /// BLE round-trip at the curtain's 23-byte MTU cannot keep up much faster.
  static const int _minDeviceCycleMs = 150;

  /// Incremented on every stream start/stop. The streaming loop captures its
  /// epoch and exits when it no longer matches, so a stop followed by a quick
  /// restart cannot revive the old loop off the shared boolean and leave two
  /// loops interleaving writes.
  int _streamEpoch = 0;
  bool _sending = false;
  int _frameSequence = 0;

  /// True once a live preview/stream has opened the doodle session on this
  /// connection (`ui_end_sync` + `doodle_start`). While it is open the panel is
  /// owned by the doodle canvas, so a stored-design play is ignored until
  /// `ui_start_sync` hands playback back — the vendor's own editor never needs
  /// this because it does not stream previews, but ours does. Cleared once we
  /// send that resume, and reset on reconnect via [didUpdateWidget].
  bool _doodleSessionOpen = false;

  /// True while a device-side STORAGE upload is in flight; disables the editor's
  /// controls the same way [_sending] does for a live send.
  bool _saving = false;

  /// Bumped on every edit that mutates pixel bytes in place, so the painter
  /// can detect changes the buffer identity cannot (see [_GridPainter]).
  int _paintRevision = 0;

  /// Whether a drag on the grid paints (true) or is left to the page to
  /// scroll (false). The grid sits in the device screen's scrolling list and
  /// a tall canvas fills the phone: with drags always painting there was no
  /// way to scroll past it, and with the list winning the drag a vertical
  /// stroke could not be drawn. The user says which they mean; a tap paints
  /// one pixel either way.
  bool _dragPaints = true;
  String? _error;

  /// Designs memoized for the current canvas size — regenerating them (three
  /// stripe buffers + two scaled images per open) on every popup tap is pure
  /// waste, since they only change when the canvas resizes.
  List<LedDesign>? _designsCache;
  int _designsW = -1;
  int _designsH = -1;

  List<LedDesign> get _designs {
    if (_designsCache == null || _designsW != _width || _designsH != _height) {
      _designsCache = defaultDesigns(_width, _height);
      _designsW = _width;
      _designsH = _height;
    }
    return _designsCache!;
  }

  ImageUploadDto get _spec => widget.imageUpload;

  bool get _oneColour => _spec.format == '1bit-bitmap' && !widget.isPrinter;

  /// Whether what was chosen scrolls a picture wider than the panel.
  bool get _scrollsWide => _spec.uploadOptions.any(
    (o) => o.wide.contains(_options[o.name] ?? o.defaultValue),
  );

  /// [frame] in as many colours as this device can be sent. Only the doodle
  /// format carries a palette; every other panel takes any colour per pixel.
  Uint8List _sendable(Uint8List frame, {int? protect}) =>
      _spec.handler == 'daniao_ddp'
      ? quantizeFrame(frame, protect: protect)
      : frame;

  _CanvasState get _state => (
    frames: List.of(_frames),
    current: _current,
    width: _width,
    height: _height,
    strip: _strip,
  );

  /// Keep the canvas as it is now, to come back to with Undo.
  void _remember() {
    _undo.add(_state);
    _strip = null;
    if (_undo.length > _undoLimit) _undo.removeAt(0);
    _redo.clear();
    // Painting changes a frame in place, and the state just kept holds it.
    _frames[_current] = Uint8List.fromList(_frames[_current]);
  }

  void _restore(List<_CanvasState> from, List<_CanvasState> to) {
    if (from.isEmpty) return;
    setState(() {
      to.add(_state);
      final state = from.removeLast();
      _strip = state.strip;
      _frames
        ..clear()
        ..addAll(state.frames);
      _frames[state.current] = Uint8List.fromList(_frames[state.current]);
      _current = state.current;
      _width = state.width;
      _height = state.height;
      if (_frames.length > 1 && _spec.animation) _animationMode = true;
      _paintRevision++;
    });
  }

  void _transform(Uint8List Function(Uint8List frame, int w, int h) change) {
    setState(() {
      _remember();
      _frames[_current] = _sendable(change(_frames[_current], _width, _height));
      _paintRevision++;
    });
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _applySpecDefaults();
    // After the first frame, not during it: the lookup reads/writes providers
    // and calls setState, none of which is allowed mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _applyReportedResolution();
    });
  }

  /// Snap the canvas to the device's REAL resolution, when we can learn it.
  ///
  /// A `device_reported` panel starts at a guessed default (see
  /// [_applySpecDefaults]); a 16×16 canvas on a 20×20 curtain leaves the outer
  /// strands unwritten. Three sources, in order of how cheap/fresh they are:
  ///   1. the ADVERTISEMENT (present on the scan→connect path);
  ///   2. the persistent per-device CACHE (a reconnect with no advertisement);
  ///   3. a DeviceInfo QUERY over BLE (never scanned on this install).
  /// A live answer (1 or 3) is written to the cache for next time. Runs async
  /// and only resizes while the canvas is still the untouched default, so it
  /// never discards user edits.
  Future<void> _applyReportedResolution() async {
    if (!_spec.resolutionDeviceReported || !mounted) return;
    final defaultW = initialCanvasSize(_spec.maxWidth);
    final defaultH = initialCanvasSize(_spec.maxHeight);
    final codec = ref.read(specCodecProvider);
    final cache = ref.read(panelResolutionCacheProvider);

    ({int width, int height})? res;
    var fromLiveSource = false;

    // Each source is taken only inside the spec's own bounds, and one that
    // is not falls through to the next. A garbled advertisement or DeviceInfo
    // decode (a 0 is how a truncated field reads) sized the canvas to 0 wide
    // — every stroke off-grid and every send refused by the encoder — or past
    // the declared maximum, which the size box refuses to type; and being a
    // live answer it was cached, so every later reconnect restored it. Where
    // the spec states no maximum there is still one: anything nearby can
    // advertise 65535x65535, which is 12 GB of canvas.
    bool fits(int width, int height) =>
        width >= 1 &&
        height >= 1 &&
        width <= (_spec.maxWidth ?? maxInitialFixedCanvas) &&
        height <= (_spec.maxHeight ?? maxInitialFixedCanvas);

    // 1. Advertisement.
    if (widget.manufacturerData.isNotEmpty) {
      final adv = await codec.advertisedResolution(
        specYaml: widget.specYaml,
        manufacturerData: widget.manufacturerData,
      );
      if (adv != null && fits(adv.width, adv.height)) {
        res = (width: adv.width, height: adv.height);
        fromLiveSource = true;
      }
    }
    // 2. Persistent cache — which an older build may have filled with an
    // out-of-bounds answer, so it is checked too.
    if (res == null) {
      final cached = cache.get(widget.deviceId);
      if (cached != null && fits(cached.width, cached.height)) res = cached;
    }
    // 3. DeviceInfo query over BLE.
    if (!mounted) return;
    if (res == null) {
      final info = await _queryDeviceInfoResolution();
      if (info != null && fits(info.width, info.height)) {
        res = info;
        fromLiveSource = true;
      }
    }
    if (res == null || !mounted) return;

    if (fromLiveSource) {
      await cache.set(widget.deviceId, res.width, res.height);
    }
    final untouched =
        _width == defaultW &&
        _height == defaultH &&
        _frames.length == 1 &&
        _frames.first.every((b) => b == 0);
    if (mounted && untouched) {
      _resizeCanvas(width: res.width, height: res.height);
    }
  }

  /// Ask the device for its resolution via M_DEVICE_INFO_NOTIFY: subscribe to
  /// the DDP notify channel, poke it with `get_running_status` (the device also
  /// pushes DeviceInfo on connect, but that may already have passed), collect
  /// the notifications for a moment, and let the core reassemble + decode them.
  /// Needs the device-side STORAGE capability (that is where the DDP command +
  /// notify characteristics are named); returns null for panels without it, or
  /// when nothing decodable arrived.
  Future<({int width, int height})?> _queryDeviceInfoResolution() async {
    final link = widget.link;
    if (link != null) {
      try {
        return await link.panelSize();
      } catch (e) {
        // A panel that does not answer leaves the canvas at its default.
        Log.net.debug('no panel size from ${widget.deviceId}: $e');
        return null;
      }
    }
    final codec = ref.read(specCodecProvider);
    final ble = ref.read(bleServiceProvider);
    // A handler with a query of its own for this needs none of what follows.
    final asked = await queryPanelSize(
      ble,
      codec,
      widget.deviceId,
      widget.specYaml,
    );
    if (asked != null || !mounted) return asked;
    if (widget.storedUpload == null) return null;
    // A no-BLE encode of the blank default canvas, purely to learn the DDP
    // service + notify + write characteristics from the spec.
    final probe = await codec.encodeStoredImage(
      specYaml: widget.specYaml,
      width: _width,
      height: _height,
      rgb: Uint8List(_width * _height * 3),
      name: 'probe',
      cid: 1,
      timeSecs: 1,
      scroll: 'none',
      speed: 5,
      sequence: _nextSequence(),
    );
    final notifyChar = probe.responseCharacteristicUuid;
    final writeChar = probe.playWrite?.characteristicUuid;
    if (notifyChar == null || writeChar == null || !mounted) return null;

    // The device pushes its info ONCE on connect — before this editor mounted —
    // so start from what the BLE layer already buffered on that characteristic,
    // then add anything the poke below elicits.
    final collected = <List<int>>[
      ...ble.recentNotifications(
        widget.deviceId,
        probe.serviceUuid,
        notifyChar,
      ),
    ];
    final sub = ble
        .subscribeCharacteristic(widget.deviceId, probe.serviceUuid, notifyChar)
        .listen(collected.add);
    final previous = _probeSub;
    _probeSub = sub;
    unawaited(previous?.cancel() ?? Future<void>.value());
    try {
      final cmd = await codec.encodeCommand(
        specYaml: widget.specYaml,
        charUuid: writeChar,
        commandName: 'get_running_status',
        params: {'sn': _nextSequence().toDouble()},
      );
      await ble.writeCharacteristic(
        widget.deviceId,
        probe.serviceUuid,
        writeChar,
        cmd,
      );
      await Future<void>.delayed(const Duration(milliseconds: 2500));
    } catch (_) {
      // A device that does not answer just leaves the canvas at its default.
    } finally {
      await sub.cancel();
      if (identical(_probeSub, sub)) _probeSub = null;
    }
    if (!mounted) return null;
    final info = await codec.deviceInfoResolution(notifications: collected);
    return info == null ? null : (width: info.width, height: info.height);
  }

  /// Derive the canvas from the spec, discarding whatever was on it.
  ///
  /// Called from `initState` and again whenever the spec underneath changes.
  void _applySpecDefaults() {
    // Fixed-resolution panels get their declared size; device-reported ones
    // start at a common small size the user can adjust.
    //
    // …with one exception, and it is not a small one. A roll printer states
    // its maximum as the paper it could print before running out — 384x65535
    // for one in the catalogue, 1296x35434 for another — which as an RGB
    // canvas is 75 to 138 MB, allocated the moment the editor mounts, on a
    // phone, for a surface nobody asked to draw on yet. Worse, it happened
    // even when the build cannot encode for this device at all and the
    // screen only ever shows the "not supported" message. So a fixed
    // resolution is taken at its word only while it is a plausible display;
    // beyond that the editor starts small and the user raises it, exactly as
    // a device-reported panel does.
    final usable = _spec.encodable;
    _width = _spec.resolutionDeviceReported || !usable
        ? initialCanvasSize(_spec.maxWidth)
        : _plausibleCanvasSize(_spec.maxWidth);
    _height = _spec.resolutionDeviceReported || !usable
        ? initialCanvasSize(_spec.maxHeight)
        : _plausibleCanvasSize(_spec.maxHeight);
    _intervalMs = frameIntervalBoundsMs(_spec).initial;
    // A spec refresh can withdraw animation support; the mode toggle unmounts
    // then, so the flag must fall back too or the frame controls and stream
    // button linger with no way back to Static.
    _animationMode = _animationMode && _spec.animation;
    _frames
      ..clear()
      ..add(Uint8List(_width * _height * 3));
    _current = 0;
    _frameSequence = 0;
  }

  @override
  void didUpdateWidget(LedImageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.specYaml == oldWidget.specYaml) return;
    // The panel mounts this under a constant key, so a spec change updates the
    // widget in place and this State survives it. Every geometry field is
    // derived once in initState, so without this a 16x16 editor would go on
    // encoding `width: 16, height: 16` against the new spec's YAML: a sheared
    // image on the panel, or `ImageDimensionsInvalid` surfaced as "Could not
    // send the image to the device" when the new maximum is smaller. Specs
    // change under a live screen when a remote spec pack refreshes and a
    // different candidate wins.
    //
    // The canvas resets rather than being carried across. It cannot be carried
    // honestly — the frames are sized for a surface that is no longer the one
    // being drawn on — and half-translating them would put a corrupted image
    // in front of the user under a name they did not pick.
    setState(() {
      _stopPreview();
      _stopLiveFace();
      _undo.clear();
      _redo.clear();
      _options.clear();
      _strip = null;
      // The in-app loop cycle encodes `play_effect` against the spec it was
      // started under; left running it would go on addressing the old
      // device's cids and slots through the new spec's YAML.
      _stopDeviceCycle();
      _streaming = false;
      _streamEpoch++;
      // A new spec means a new device/session: any doodle session we opened
      // belongs to the old one.
      _doodleSessionOpen = false;
      _error = null;
      _applySpecDefaults();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _applyReportedResolution();
    });
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _liveTimer?.cancel();
    _deviceCycleTimer?.cancel();
    // The effect-list diagnostic holds a notify subscription open for 2.5 s
    // to collect the device's reply burst. Left alone it outlives the
    // screen: the widget is gone, the subscription is not, and the log line
    // lands for a device nobody is looking at. Both are cancelled here.
    _effectListTimer?.cancel();
    unawaited(_effectListSub?.cancel() ?? Future<void>.value());
    _effectListSub = null;
    unawaited(_probeSub?.cancel() ?? Future<void>.value());
    _probeSub = null;
    _streaming = false;
    _streamEpoch++;
    super.dispose();
  }

  /// The effect-list diagnostic's in-flight subscription and its settle
  /// timer, held so [dispose] can end them. Null whenever none is running.
  StreamSubscription<List<int>>? _effectListSub;
  Timer? _effectListTimer;

  /// The DeviceInfo probe's notify subscription, held for the same reason:
  /// a panel closed while it waits must not leave the CCCD enabled behind it.
  StreamSubscription<List<int>>? _probeSub;

  /// Drive the on-device cycle in-app: step [cids]/[slots] with `play_effect`
  /// every [frameMs] (floored to [_minDeviceCycleMs]) so the panel animates
  /// while connected. Fewer than two frames just stops any running cycle.
  void _startDeviceCycle({
    required List<int> cids,
    required List<int> slots,
    required int frameMs,
    required String serviceUuid,
    required String ddpChar,
  }) {
    _stopDeviceCycle();
    if (cids.length < 2) return;
    _deviceCycleFrames = [
      for (var i = 0; i < cids.length; i++)
        (cid: cids[i], slot: i < slots.length ? slots[i] : 0),
    ];
    _deviceCycleIndex = 0;
    _deviceCycleService = serviceUuid;
    _deviceCycleChar = ddpChar;
    final ms = frameMs < _minDeviceCycleMs ? _minDeviceCycleMs : frameMs;
    _deviceCycleTimer = Timer.periodic(
      Duration(milliseconds: ms),
      (_) => _tickDeviceCycle(),
    );
  }

  void _stopDeviceCycle() {
    _deviceCycleTimer?.cancel();
    _deviceCycleTimer = null;
    _deviceCycleFrames = const [];
  }

  /// Show the next loop frame with `play_effect`. Guarded so a slow BLE write
  /// never lets two ticks overlap; a dropped frame is harmless.
  Future<void> _tickDeviceCycle() async {
    if (_deviceCycleSending || _deviceCycleFrames.isEmpty || !mounted) return;
    _deviceCycleSending = true;
    try {
      final frame =
          _deviceCycleFrames[_deviceCycleIndex % _deviceCycleFrames.length];
      _deviceCycleIndex++;
      final cmd = await ref
          .read(specCodecProvider)
          .encodeCommand(
            specYaml: widget.specYaml,
            charUuid: _deviceCycleChar,
            commandName: 'play_effect',
            params: {
              'effect_id': frame.cid.toDouble(),
              'slot': frame.slot.toDouble(),
              'sn': _nextSequence().toDouble(),
            },
          );
      await ref
          .read(bleServiceProvider)
          .writeCharacteristic(
            widget.deviceId,
            _deviceCycleService,
            _deviceCycleChar,
            cmd,
          );
    } catch (_) {
      // A dropped frame is harmless; the next tick tries again.
    } finally {
      _deviceCycleSending = false;
    }
  }

  void _paintCell(Offset local, double cellSize) {
    final x = (local.dx / cellSize).floor();
    final y = (local.dy / cellSize).floor();
    if (x < 0 || y < 0 || x >= _width || y >= _height) return;
    final color = _brush;
    if (_filling) {
      _transform((f, w, h) => floodFill(f, w, h, x, y, packRgb(color)));
      return;
    }
    final index = (y * _width + x) * 3;
    final frame = _frames[_current];
    setState(() {
      final r = (color.r * 255).round();
      final g = (color.g * 255).round();
      final b = (color.b * 255).round();
      frame[index] = r;
      frame[index + 1] = g;
      frame[index + 2] = b;
      // Painting a 17th distinct colour onto a full-palette frame would make
      // it unsendable (the TUTU encoder rejects rather than quantizes).
      // Quantize with the brush colour protected: the stroke the user just
      // made wins, and the least-used colour merges into its nearest
      // neighbour — visible immediately, so preview and device stay equal.
      final quantized = _sendable(frame, protect: (r << 16) | (g << 8) | b);
      if (!identical(quantized, frame)) _frames[_current] = quantized;
      _paintRevision++;
    });
  }

  void _resizeCanvas({int? width, int? height}) {
    final newWidth = width ?? _width;
    final newHeight = height ?? _height;
    if (newWidth == _width && newHeight == _height) return;
    setState(() {
      _remember();
      for (var i = 0; i < _frames.length; i++) {
        // Growing pads with black, which on a frame already using 16 colours
        // none of them black would be an unsendable 17th — protect the pad
        // colour (off LEDs are the point of padding) and let a least-used
        // colour merge instead.
        _frames[i] = _sendable(
          resizeFrame(_frames[i], _width, _height, newWidth, newHeight),
          protect: 0x000000,
        );
      }
      _width = newWidth;
      _height = newHeight;
      _paintRevision++;
    });
  }

  bool get _atFrameLimit =>
      _spec.maxFrames != null && _frames.length >= _spec.maxFrames!;

  void _addFrame({required bool duplicate}) {
    if (_atFrameLimit) return;
    setState(() {
      _remember();
      _frames.insert(
        _current + 1,
        duplicate
            ? Uint8List.fromList(_frames[_current])
            : Uint8List(_width * _height * 3),
      );
      _current += 1;
    });
  }

  void _deleteFrame() {
    if (_frames.length <= 1) return;
    setState(() {
      _remember();
      _frames.removeAt(_current);
      if (_current >= _frames.length) _current = _frames.length - 1;
    });
  }

  void _stopPreview() {
    _previewTimer?.cancel();
    _previewTimer = null;
  }

  void _togglePreview() {
    if (_previewTimer != null) {
      setState(_stopPreview);
      return;
    }
    setState(_startPreviewTimer);
  }

  void _startPreviewTimer() {
    _previewTimer = Timer.periodic(Duration(milliseconds: _intervalMs), (_) {
      if (!mounted) return;
      setState(() => _current = (_current + 1) % _frames.length);
    });
  }

  /// Timer.periodic captures its Duration at creation, so a running preview
  /// must be re-armed when the rate slider moves — otherwise the preview
  /// keeps the stale cadence and misrepresents what streaming will send.
  void _setIntervalMs(int value) {
    setState(() {
      _intervalMs = value;
      if (_previewTimer != null) {
        _stopPreview();
        _startPreviewTimer();
      }
    });
  }

  /// Leaving animation mode must stop the preview: its only stop control
  /// unmounts in static mode, and a hidden timer would keep cycling frames
  /// under the user's cursor (and under Send).
  void _setAnimationMode(bool animation) {
    setState(() {
      _animationMode = animation;
      if (!animation) _stopPreview();
    });
  }

  /// Load a ready-made design onto the canvas, replacing the current frames.
  ///
  /// The design is generated for the current canvas size, so its frames drop in
  /// without a resize. A multi-frame (animation) design switches to animation
  /// mode when the device supports it, and otherwise loads only its first frame
  /// as a static image. Sequence resets to 0 so the next send re-opens the
  /// doodle session.
  void _loadDesign(LedDesign design) {
    final asAnimation = design.animation && _spec.animation;
    // Build the design's pixels now, on selection — the menu carried only its
    // name. Choose the frames first (static keeps one), THEN clamp to the
    // spec's frame cap — never below 1, so a maxFrames of 0 can't leave the
    // canvas empty and crash the indexing in build()/_sendCurrentFrame.
    final built = design.buildFrames();
    var frames = asAnimation ? built : built.take(1).toList();
    final maxFrames = _spec.maxFrames;
    if (maxFrames != null && frames.length > maxFrames) {
      frames = frames.sublist(0, maxFrames < 1 ? 1 : maxFrames);
    }
    // Designs are built to fit the palette, but quantize defensively: a
    // future design (or scaling artefact) that slipped past 16 colours
    // must not produce a canvas that cannot be sent.
    _loadFrames([for (final f in frames) _sendable(Uint8List.fromList(f))]);
  }

  /// Put [frames] on the canvas in place of what is there. More than one is an
  /// animation. The sequence goes back to 0 so the next send opens a session.
  void _loadFrames(List<Uint8List> frames, {int? intervalMs}) {
    setState(() {
      _remember();
      _stopPreview();
      _error = null;
      _animationMode = frames.length > 1;
      _frames
        ..clear()
        ..addAll(frames);
      _current = 0;
      _frameSequence = 0;
      if (intervalMs != null) {
        final bounds = frameIntervalBoundsMs(_spec);
        _intervalMs = intervalMs.clamp(bounds.min, bounds.max);
      }
      _paintRevision++;
    });
  }

  /// The most frames to make from a long animation or a long message: what the
  /// device holds, and no more than a phone should keep in memory.
  int get _maxNewFrames {
    if (!_spec.animation) return 1;
    final bytes = _width * _height * 3;
    final room = (1 << 23) ~/ bytes;
    return (_spec.maxFrames ?? 60).clamp(1, room.clamp(1, 120));
  }

  Uint8List _reduced(Uint8List frame) => _spec.handler == 'daniao_ddp'
      ? reduceColors(frame, maxFrameColors)
      : frame;

  Future<void> _makeText() async {
    final options = await showDialog<LedTextOptions>(
      context: context,
      builder: (_) => LedTextDialog(
        canScroll: _maxNewFrames > 1,
        color: _brush == Colors.black || _oneColour ? Colors.white : _brush,
        oneColour: _oneColour,
      ),
    );
    if (options == null || !mounted) return;
    await _makeContent('make the text', () async {
      final (width, height) = (_width, _height);
      final frames = await textFrames(
        options.text,
        width: width,
        height: height,
        color: options.color,
        background: options.background,
        scroll: options.scroll,
        maxFrames: _maxNewFrames,
      );
      final scrolls = _spec.uploadOptions.any((o) => o.wide.isNotEmpty);
      final strip = scrolls
          ? await textStrip(
              options.text,
              height: height,
              color: options.color,
              maxWidth: (_spec.maxBitmapBytes ?? 0) ~/ height * 8,
            )
          : null;
      if (!mounted || width != _width || height != _height) return;
      _loadFrames(frames.map(_reduced).toList());
      _strip = strip;
      if (scrolls && strip == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'That message is too long to scroll. It was made small enough to '
              'fit instead.',
            ),
          ),
        );
      }
    });
  }

  Future<void> _importPicture() async {
    final photos = ref.read(photoSourceProvider);
    final options = await showDialog<LedPictureOptions>(
      context: context,
      builder: (_) => LedPictureDialog(canUseCamera: photos.canUseCamera),
    );
    if (options == null || !mounted) return;
    await _makeContent('open the picture', () async {
      final bytes = switch (options.source) {
        LedPictureSource.file => await photos.pickFile(),
        // Not scaled by the picker, which would keep only a GIF's first frame.
        LedPictureSource.gallery => await photos.pick(
          camera: false,
          maxSide: null,
        ),
        LedPictureSource.camera => await photos.pick(camera: true),
      };
      if (bytes == null || !mounted) return;
      final (width, height) = (_width, _height);
      final picture = await importPicture(
        bytes,
        width: width,
        height: height,
        fit: options.fit,
        maxFrames: _maxNewFrames,
      );
      if (!mounted || width != _width || height != _height) return;
      _loadFrames(
        picture.frames.map(_reduced).toList(),
        intervalMs: picture.delayMs,
      );
      if (picture.shortened) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              picture.frames.length == 1
                  ? 'This device shows still pictures, so only the first frame '
                        'was kept.'
                  : 'Kept ${picture.frames.length} frames, spread over the '
                        'whole animation.',
            ),
          ),
        );
      }
    });
  }

  Future<void> _makeContent(String what, Future<void> Function() make) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await make();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorText(
          e,
          context: what,
          fallback: 'Could not $what.',
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Send the whole animation once, for the device to play by itself.
  Future<void> _uploadAnimation() async {
    final frames = [for (final f in _frames) Uint8List.fromList(f)];
    final (width, height, specYaml) = (_width, _height, widget.specYaml);
    setState(() {
      _saving = true;
      _error = null;
      _streaming = false;
      _streamEpoch++;
      _stopPreview();
      _stopDeviceCycle();
    });
    await _sendTail;
    try {
      final plan = await ref
          .read(specCodecProvider)
          .encodeImageAnimation(
            specYaml: specYaml,
            width: width,
            height: height,
            frames: frames,
            delayMs: _intervalMs,
            maxPayloadPerWrite: await _resolvePayloadPerWrite(),
          );
      if (!mounted) return;
      await runImageWritePlan(
        ref.read(bleServiceProvider),
        widget.deviceId,
        plan,
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Sent. The device plays it without this phone.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorText(
          e,
          context: 'send animation to ${widget.deviceId}',
          fallback: 'Could not send the animation to the device.',
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── clock, timer, stopwatch and score ─────────────────────────────────────

  Future<void> _startLiveFace(LiveFaceKind kind) async {
    var length = Duration.zero;
    if (kind == LiveFaceKind.timer) {
      final minutes = await showDialog<int>(
        context: context,
        builder: (_) => const LedTimerDialog(),
      );
      if (minutes == null || !mounted) return;
      length = Duration(minutes: minutes);
    }
    _liveTimer?.cancel();
    setState(() {
      _remember();
      _stopPreview();
      _stopDeviceCycle();
      _animationMode = false;
      _error = null;
      _streamEpoch++;
      _frameSequence = 0;
      _liveFace = LiveFace(
        kind,
        start: clock.now(),
        length: length,
        // A panel that keeps every picture in its memory wears a little with
        // each one, so its timer counts in tens until the end.
        fine: _spec.handler == 'daniao_ddp',
      );
    });
    _liveTimer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(_tickLiveFace()),
    );
    unawaited(_tickLiveFace());
  }

  void _stopLiveFace() {
    _liveTimer?.cancel();
    _liveTimer = null;
    _liveFace = null;
  }

  Future<void> _tickLiveFace() async {
    final face = _liveFace;
    if (face == null || _liveSending || !mounted) return;
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final text = face.text(clock.now(), use24Hour: use24);
    if (text == face.shown) return;
    _liveSending = true;
    try {
      final (width, height) = (_width, _height);
      final frame = (await textFrames(
        text,
        width: width,
        height: height,
        color: _brush == Colors.black ? Colors.white : _brush,
        scroll: false,
        maxFrames: 1,
      )).single;
      if (!mounted || _liveFace != face || width != _width) return;
      setState(() {
        _frames[_current] = _reduced(frame);
        _paintRevision++;
      });
      await _enqueueSend(_current, await _resolvePayloadPerWrite());
      face.shown = text;
    } catch (e) {
      if (!mounted || _liveFace != face) return;
      setState(() {
        _stopLiveFace();
        _error = friendlyErrorText(
          e,
          context: 'show a live face on ${widget.deviceId}',
          fallback: 'Could not send the image to the device.',
        );
      });
    } finally {
      _liveSending = false;
    }
  }

  /// Usable bytes per BLE write, resolved once per send/stream — the MTU is
  /// fixed for the life of the connection, so re-querying it per frame would
  /// only add an async hop inside the frame budget. An unreported MTU shows
  /// up as the 23-byte floor, which encodes to the spec-safe 20-byte payload.
  Future<int> _resolvePayloadPerWrite() async {
    // Not a BLE write at all: the link sizes its own.
    if (widget.link != null) return 512;
    return writePayloadFor(ref.read(bleServiceProvider), widget.deviceId);
  }

  /// Tail of the frame-send queue. Every send chains onto it, so two sends
  /// can never interleave their ordered fragment writes on the
  /// characteristic. This matters beyond the epoch guard: stopping a stream
  /// only stops the LOOP — its in-flight frame keeps writing fragments, and
  /// the UI immediately re-enables Stream/Send, so an eager next send would
  /// otherwise splice into the old frame's fragment sequence.
  Future<void> _sendTail = Future<void>.value();

  /// Queue a send of the frame at [index].
  ///
  /// The pixels and the canvas size are read *here*, not inside the queued
  /// work: a send sits behind `_sendTail` and then awaits the encoder and one
  /// write per fragment, and the user can edit throughout. Indexing the live
  /// list on the far side of those awaits meant deleting a frame mid-send
  /// threw a RangeError out of the loop (or, one frame earlier, quietly sent
  /// whatever slid into that slot), and resizing the canvas encoded the old
  /// buffer against the new dimensions. What is queued is a snapshot of what
  /// the user asked to send.
  Future<void> _enqueueSend(int index, int payloadPerWrite) {
    // Snapshot the pixels by COPY: the encode runs later (behind _sendTail and
    // an MTU await) and the paint gesture stays live, so aliasing the frame
    // buffer would let an edit-in-progress leak into the frame being sent.
    final strip = _scrollsWide ? _strip : null;
    final rgb = Uint8List.fromList(strip?.rgb ?? _frames[index]);
    final width = strip?.width ?? _width;
    final options = Map.of(_options);
    final height = _height;
    // The spec YAML is part of the same snapshot, and leaving it out undid the
    // rest: `didUpdateWidget` resets the canvas when the spec changes, so a
    // send queued before the swap carried the OLD dimensions into
    // `widget.specYaml` read after it — the pre-swap geometry encoded against
    // the post-swap spec, which is exactly the sheared image this snapshot
    // exists to prevent, arrived at from the other direction.
    final specYaml = widget.specYaml;
    final send = _sendTail.then(
      (_) => _sendFrame(
        rgb,
        width,
        height,
        specYaml,
        payloadPerWrite,
        options: options,
      ),
    );
    // Callers observe failures through `send`; the tail itself must swallow
    // them or every later send would rethrow a stale error.
    _sendTail = send.then((_) {}, onError: (_) {});
    return send;
  }

  Future<void> _sendFrame(
    Uint8List rgb,
    int width,
    int height,
    String specYaml,
    int payloadPerWrite, {
    required Map<String, int> options,
  }) async {
    // Pin this frame to the operation that launched it. A stop+restart (or a
    // new single send) bumps _streamEpoch and resets _frameSequence to 0; if a
    // prior in-flight frame lands after that reset, it must NOT write its stale
    // nextFrameIndex back, or the restart would skip the session-open.
    final epoch = _streamEpoch;
    final link = widget.link;
    if (link != null) {
      await link.sendImage(rgb, width, height, specYaml);
      return;
    }
    final ble = ref.read(bleServiceProvider);
    final plan = await ref
        .read(specCodecProvider)
        .encodeImageFrame(
          specYaml: specYaml,
          width: width,
          height: height,
          rgb: rgb,
          frameIndex: _frameSequence,
          maxPayloadPerWrite: payloadPerWrite,
          options: options,
        );
    // Each write names its own characteristic: the doodle flow opens the
    // session on the command channel and streams pixels on the bulk one. A
    // request/response device (a NIIMBOT printer) also gets its replies
    // waited for; a plain stream still goes back to back.
    await runImageWritePlan(ble, widget.deviceId, plan);
    // A frame-0 send opened the doodle session; note it so a later save/replay
    // sends `ui_start_sync` to hand the panel back before playing.
    _doodleSessionOpen = true;
    if (epoch != _streamEpoch) {
      return; // a newer operation owns the sequence now
    }
    // Advance ONLY after every write lands, not before: if a write throws
    // mid-frame the session may not have opened, so the sequence must stay put
    // and the retry re-send frame 0 (which re-opens the session). Continue from
    // the plan's next index, not += 1 — a frame spanning several wire packets
    // consumes that many sequence numbers, and re-using them on the next frame
    // corrupts fragment reassembly on the device.
    _frameSequence = plan.nextFrameIndex;
  }

  Future<void> _sendCurrentFrame() async {
    setState(() {
      _sending = true;
      _error = null;
      // Start every discrete send at frame 0 so it re-opens the doodle session
      // (ui_end_sync + doodle_start). Without this, a send after a BLE reconnect
      // — or after a prior send failed partway — would carry frame_index > 0,
      // skip the session-open, and silently render nothing on a device no
      // longer in doodle mode. Bump the epoch too so a still-in-flight frame
      // from a previous operation can't write its stale sequence back over
      // this reset.
      _streamEpoch++;
      _frameSequence = 0;
      // A saved loop still cycling would play over this picture.
      _stopDeviceCycle();
    });
    try {
      await _enqueueSend(_current, await _resolvePayloadPerWrite());
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = friendlyErrorText(
            e,
            context: 'send frame to ${widget.deviceId}',
            fallback: 'Could not send the image to the device.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Stream the frame loop to the device until toggled off: encode + write a
  /// frame, wait out the remainder of the interval, advance, repeat. The
  /// interval slider therefore directly controls the on-device animation
  /// rate, including for devices (like Daniao's) whose animation support IS
  /// streamed frames.
  Future<void> _toggleStreaming() async {
    if (_streaming) {
      setState(() {
        _streaming = false;
        _streamEpoch++;
      });
      return;
    }
    // The epoch pins this loop to this activation: a stop + quick restart
    // bumps it, so an old loop parked in an await exits at its next check
    // instead of being revived by the shared boolean and doubling the send
    // rate with interleaved fragments.
    // A live stream takes over the panel — stop any in-app loop cycle first.
    _stopDeviceCycle();
    final epoch = ++_streamEpoch;
    setState(() {
      _streaming = true;
      _error = null;
      // Open the doodle session on this stream's first frame — and re-open it
      // for a stream restarted after a reconnect — by starting from frame 0.
      _frameSequence = 0;
      // The local preview advances _current on its own timer; left running
      // it would fight the stream loop's advance (with 2 frames the net is
      // zero — the device would receive the same frame forever).
      _stopPreview();
    });
    Log.ble.info(
      'streaming ${_frames.length}-frame animation to '
      '${widget.deviceId} every ${_intervalMs}ms',
    );
    final payloadPerWrite = await _resolvePayloadPerWrite();
    while (mounted && _streaming && epoch == _streamEpoch) {
      final started = DateTime.now();
      try {
        await _enqueueSend(_current, payloadPerWrite);
      } catch (e) {
        if (!mounted || epoch != _streamEpoch) return;
        setState(() {
          _streaming = false;
          _error = friendlyErrorText(
            e,
            context: 'stream animation to ${widget.deviceId}',
            fallback: 'Could not stream the animation to the device.',
          );
        });
        return;
      }
      if (!mounted || !_streaming || epoch != _streamEpoch) break;
      setState(() => _current = (_current + 1) % _frames.length);
      final elapsed = DateTime.now().difference(started);
      final wait = Duration(milliseconds: _intervalMs) - elapsed;
      if (wait > Duration.zero) {
        await Future<void>.delayed(wait);
      }
    }
  }

  /// Whether this device can persist the canvas as a standalone microapp — the
  /// spec declares a `stored_upload` feature AND this build can encode its
  /// container. Mirrors [ImageUploadDto.encodable] for the live path.
  bool get _contentBusy =>
      _streaming || _sending || _saving || _liveFace != null;

  bool get _canStore => widget.storedUpload?.encodable ?? false;

  /// Persist content on the device so it plays after disconnect.
  ///
  /// The dialog picks the kind — a still/scrolling picture (the current frame),
  /// a scrolling-text marquee, or the whole frame sequence as an animation. Each
  /// encodes its own container + uploader transport in Rust; the writes then
  /// stream to the device, which plays the stored item by its id.
  Future<void> _saveToDevice() async {
    final options = await showDialog<_StoredSaveOptions>(
      context: context,
      builder: (_) => _StoredSaveDialog(frameCount: _frames.length),
    );
    if (options == null || !mounted) return;

    // Snapshot geometry + pixels BY COPY now: the encode + writes run across
    // awaits and the paint gesture stays live, so aliasing a buffer would let a
    // mid-save edit leak into what gets stored.
    final width = _width;
    final height = _height;
    final specYaml = widget.specYaml;
    final currentFrame = Uint8List.fromList(_frames[_current]);
    final allFrames = _frames.map(List<int>.from).toList();

    setState(() {
      _saving = true;
      _error = null;
      // The play write at the end of this save is what should own the panel:
      // a stream left running would repaint the canvas over the stored design
      // within one interval of it starting to play. Stop the loop, and bump
      // the epoch so an iteration parked in an await exits instead of
      // reviving on the shared boolean.
      _streaming = false;
      _streamEpoch++;
      // Likewise the in-app loop cycle: its `play_effect` ticks would swap
      // the panel back to a loop frame within one interval of the new
      // design playing (and interleave with the upload writes before that).
      // An animation save restarts it from _startLoop once its frames are up.
      _stopDeviceCycle();
    });
    // Wait out the frame already being written, if any — uploader packets
    // spliced into a half-sent doodle frame would corrupt both channels.
    await _sendTail;
    try {
      final codec = ref.read(specCodecProvider);
      final ble = ref.read(bleServiceProvider);
      final store = ref.read(savedDesignsStoreProvider);

      // Rasterise text now so its bitmap can feed the content hash too.
      ({int width, int height, Uint8List bits})? raster;
      if (options.kind == _StoredKind.text) {
        raster = await _rasterizeText(options.text, height);
      }

      // The interval the preview plays at IS the animation's setting; the
      // stored container carries the matching frame rate.
      final frameMs = _intervalMs;

      // Hash the inputs that shape the stored bytes (everything but the cid).
      // A byte-identical re-save then re-uses the slot it already occupies on
      // the device instead of storing a copy under a fresh id.
      final hashInput = BytesBuilder(copy: false)
        ..add(utf8.encode(options.kind.name))
        ..addByte(0);
      switch (options.kind) {
        case _StoredKind.picture:
          hashInput
            ..add(_hashInts([width, height, 10, 5]))
            ..add(utf8.encode(options.scroll))
            ..addByte(0)
            ..add(currentFrame);
        case _StoredKind.text:
          hashInput
            ..add(_hashInts([raster!.width, raster.height, 10, 5]))
            ..add(
              utf8.encode(options.scroll == 'none' ? 'left' : options.scroll),
            )
            ..addByte(0)
            ..add(raster.bits);
        case _StoredKind.animation:
          hashInput.add(_hashInts([width, height, frameMs]));
          for (final frame in allFrames) {
            hashInput.add(frame);
          }
      }
      final contentHash = designContentHash(hashInput.takeBytes());

      // Same content already on the device -> same cid (the device just
      // overwrites its slot); otherwise a novel app-chosen id clear of every
      // slot this app's saved designs hold — an animation's whole frame range
      // included ([freshStoredCid]). clock.now(), not DateTime.now(): the
      // same in production, and a test can pin it onto a taken id.
      final prior = store.findByContent(widget.deviceId, contentHash);
      final cid =
          prior?.cid ??
          freshStoredCid(
            clock.now().millisecondsSinceEpoch,
            store.load(widget.deviceId),
            count: options.kind == _StoredKind.animation ? allFrames.length : 1,
          );

      // A multi-frame animation can't be one stored blob on this curtain: the
      // firmware has no .eff renderer (hardware-confirmed — a committed .eff
      // never registers as a playable effect). The captures show the vendor
      // animating by cycling stored type-3 stills, so store each frame as its
      // own still and loop them on-device. This owns its whole flow (N uploads
      // + set_playlist + play_next) and returns.
      if (options.kind == _StoredKind.animation) {
        await _saveAnimationLoop(
          options: options,
          frames: allFrames,
          width: width,
          height: height,
          contentHash: contentHash,
          baseCid: cid,
          specYaml: specYaml,
        );
        return;
      }

      // The play write the plan tacks on carries this rolling serial, distinct
      // from the pre-play `ui_start_sync`/`effect_list` writes below.
      final playSeq = _nextSequence();
      // DATA packets are sized to the link: the spec's 500-byte frames only
      // fit a 512-byte MTU, and flutter_blue_plus refuses a write longer than
      // MTU - 3 outright.
      final maxWrite = await _resolvePayloadPerWrite();
      final StoredUploadPlanDto plan;
      switch (options.kind) {
        case _StoredKind.picture:
          plan = await codec.encodeStoredImage(
            specYaml: specYaml,
            maxWrite: maxWrite,
            width: width,
            height: height,
            rgb: currentFrame,
            name: options.name,
            cid: cid,
            timeSecs: 10,
            scroll: options.scroll,
            speed: 5,
            sequence: playSeq,
          );
        case _StoredKind.text:
          plan = await codec.encodeStoredText(
            specYaml: specYaml,
            maxWrite: maxWrite,
            textWidth: raster!.width,
            textHeight: raster.height,
            bits: raster.bits,
            name: options.name,
            cid: cid,
            timeSecs: 10,
            scroll: options.scroll == 'none' ? 'left' : options.scroll,
            speed: 5,
            sequence: playSeq,
          );
        case _StoredKind.animation:
          throw StateError('animation is handled by _saveAnimationLoop above');
      }

      Log.ble.info(
        'storing "${options.name}" (${options.kind.name}, cid $cid'
        '${prior != null ? ', re-using ${prior.name}\'s slot' : ''}) '
        'to ${widget.deviceId}: ${plan.uploadWrites.length} uploader writes',
      );

      // Stream the container, then wait for the device to commit it: it plays
      // a cid only once it has — an early play is a silent no-op (observed on
      // hardware). M_UPLOAD_COMPLETE resolves this `true`; a device-side
      // refusal throws into the error path below. A silent firmware resolves
      // it to `false` after a bounded wait rather than hanging the save.
      final wasConfirmed = await _uploadAndAwaitCommit(codec, plan, specYaml);

      // Mirror the vendor's store-then-show (smartdawn_longer2 t=205.9): hand
      // the panel back from any doodle preview, refresh the effect list so the
      // freshly committed cid is addressable, THEN play it. Each is a framed
      // command on the play write's own characteristic.
      final play = plan.playWrite;
      if (play != null) {
        final charUuid = play.characteristicUuid;
        if (_doodleSessionOpen) {
          await _sendFramedCommand(
            specYaml,
            plan.serviceUuid,
            charUuid,
            'ui_start_sync',
          );
          _doodleSessionOpen = false;
        }
        // Refresh the effect list so the freshly committed cid is addressable,
        // and log what the device reports holding — this is the diagnostic that
        // shows whether the design registered (and as which `type`) before we
        // play it.
        await _refreshAndLogEffectList(
          specYaml,
          plan.serviceUuid,
          charUuid,
          plan.responseCharacteristicUuid,
          cid,
        );
        await ble.writeCharacteristic(
          widget.deviceId,
          plan.serviceUuid,
          charUuid,
          play.bytes,
        );
        // Pin the device to THIS design: fixed mode stops it from
        // autorunning/randomly cycling every stored effect once the app
        // disconnects, and it persists device-side.
        await _pinAutorunFixed(specYaml, plan.serviceUuid);
      }

      await store.save(
        widget.deviceId,
        SavedDesign(
          name: options.name,
          cid: cid,
          kind: options.kind.name,
          contentHash: contentHash,
          savedAt: DateTime.now(),
        ),
      );

      if (mounted) {
        setState(() {}); // the replay list below gains/refreshes an entry
        final String message;
        if (play == null) {
          message = 'Saved "${options.name}" to the device.';
        } else if (wasConfirmed) {
          message = 'Saved "${options.name}" — now playing on the device.';
        } else {
          // The upload was sent but the device never confirmed it committed,
          // so the play may not have taken. Do not claim it is playing.
          message =
              'Saved "${options.name}", but the device did not confirm — '
              'try Replay if it is not showing.';
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = friendlyErrorText(
            e,
            context: 'store content on ${widget.deviceId}',
            fallback: 'Could not save to the device.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Little-endian bytes of each value, feeding the design content hash.
  static List<int> _hashInts(List<int> values) {
    final b = BytesBuilder(copy: false);
    for (final v in values) {
      b.add([v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);
    }
    return b.takeBytes();
  }

  /// The next rolling command sequence for this device — see
  /// [commandSequenceProvider]. Drives the fragment serial and DNX `sn` so
  /// repeated framed writes (replay, re-save) differ on the wire.
  int _nextSequence() =>
      ref.read(commandSequenceProvider(widget.deviceId).notifier).next();

  /// Encode a no-payload framed DDP command (`ui_start_sync`, `effect_list`,
  /// `play_next`) and write it, carrying a fresh sequence so it is distinct on
  /// both the fragment and DNX layers. Logs the exact bytes sent. Reused for the
  /// pre-play/play steps of save and replay.
  Future<void> _sendFramedCommand(
    String specYaml,
    String serviceUuid,
    String charUuid,
    String commandName,
  ) async {
    final bytes = await ref
        .read(specCodecProvider)
        .encodeCommand(
          specYaml: specYaml,
          charUuid: charUuid,
          commandName: commandName,
          params: {'sn': _nextSequence().toDouble()},
        );
    Log.ble.info(
      '${widget.deviceId} → $commandName '
      '${bytesToHex(bytes)}',
    );
    await ref
        .read(bleServiceProvider)
        .writeCharacteristic(
          widget.deviceId,
          serviceUuid,
          charUuid,
          bytes.toList(),
        );
  }

  /// Write one already-encoded framed command and LOG its bytes — the "what are
  /// we sending, and when" trace for the playlist setup (clear/enable/save).
  Future<void> _writeFramed(
    String label,
    String serviceUuid,
    ImageWriteDto write,
  ) async {
    Log.ble.info('${widget.deviceId} → $label ${bytesToHex(write.bytes)}');
    await ref
        .read(bleServiceProvider)
        .writeCharacteristic(
          widget.deviceId,
          serviceUuid,
          write.characteristicUuid,
          write.bytes,
        );
  }

  /// Request the device's stored-effect list and LOG what came back — each
  /// entry's cid, the `type` the firmware filed it under, its DIY flag, and
  /// whether [expectCid] is present. This is a diagnostic, not a control step:
  /// it is how a field log tells us whether a just-committed design actually
  /// registered as a playable effect (and as which family — the captures only
  /// ever show `type = 3` AMX playing, so a `.eff` sent as `type = 0` that comes
  /// back MISSING or under a different type explains a commit-but-never-render).
  /// Falls back to a plain `effect_list` send when the reply channel is unknown.
  Future<void> _refreshAndLogEffectList(
    String specYaml,
    String serviceUuid,
    String charUuid,
    String? respChar,
    int expectCid,
  ) async {
    // Send the list request inline (keeps the vendor's effect_list-then-play
    // ordering), but gather and log the REPLY in the background so the play
    // write does not wait on a notification burst.
    if (respChar == null) {
      await _sendFramedCommand(specYaml, serviceUuid, charUuid, 'effect_list');
      return;
    }
    final ble = ref.read(bleServiceProvider);
    final codec = ref.read(specCodecProvider);
    final deviceId = widget.deviceId;
    final entries = <int, EffectEntryDto>{};
    // A previous run's subscription would otherwise be orphaned by this one.
    unawaited(_effectListSub?.cancel() ?? Future<void>.value());
    _effectListTimer?.cancel();
    final sub = ble
        .subscribeCharacteristic(deviceId, serviceUuid, respChar)
        .listen((bytes) async {
          final decoded = await codec.decodeEffectList(
            specYaml: specYaml,
            bytes: bytes,
          );
          for (final e in decoded) {
            entries[e.cid] = e;
          }
        });
    _effectListSub = sub;
    try {
      await _sendFramedCommand(specYaml, serviceUuid, charUuid, 'effect_list');
    } catch (_) {
      // No timer is armed to release a request that never went out, so the
      // listener (and the notify interest under it) would stay held until
      // dispose.
      unawaited(sub.cancel());
      if (identical(_effectListSub, sub)) _effectListSub = null;
      rethrow;
    }
    // The await above is where dispose lands: a timer created after it
    // belongs to a dead widget — dispose already ran its cancels, so this
    // one would tick for 2.5 s and log from a screen that no longer exists.
    if (!mounted) {
      unawaited(sub.cancel());
      if (identical(_effectListSub, sub)) _effectListSub = null;
      return;
    }
    _effectListTimer = Timer(const Duration(milliseconds: 2500), () {
      unawaited(sub.cancel());
      if (identical(_effectListSub, sub)) _effectListSub = null;
      final summary = entries.values
          .map((e) => 'cid=${e.cid} type=${e.type} diy=${e.diy}')
          .join(', ');
      Log.ble.info(
        '$deviceId effect list (${entries.length}): '
        '${summary.isEmpty ? '<none decoded>' : summary} — saved cid '
        '$expectCid ${entries.containsKey(expectCid) ? 'REGISTERED' : 'MISSING'}',
      );
    });
  }

  /// Store a multi-frame animation as a CYCLE of stored type-3 stills and start
  /// it looping on the device.
  ///
  /// This is the curtain's real animation path (the `.eff` blob does not render
  /// here — see [_saveToDevice]). It mirrors the vendor: upload each frame as a
  /// still, wait for each to commit, read back the effect list to learn the
  /// device slot each frame landed in, save the set as a bookmark
  /// ([SpecCodec.encodeSetPlaylist]), then start the loop with `play_next`. The
  /// per-frame cids are recorded so a later replay re-sets the same loop.
  /// Clear the device's OTHER diy effects, upload [frames] as stills, resolve
  /// their slots, and start the loop. Shared by the initial save and by
  /// replay/pin, which RE-UPLOAD a saved design's pixels — a later save wipes a
  /// design's frames off the device, so addressing the old cids would show
  /// nothing. Returns the frame cids, their device slots, and the count the
  /// device confirmed committed.
  Future<({List<int> frameCids, List<int> slots, int confirmed})>
  _uploadFramesAndLoop({
    required List<List<int>> frames,
    required int width,
    required int height,
    required int baseCid,
    required String name,
    required int frameMs,
    required String specYaml,
  }) async {
    final codec = ref.read(specCodecProvider);
    final ble = ref.read(bleServiceProvider);

    // A distinct cid per frame, contiguous from the design's base id, so a
    // byte-identical re-save re-uses the very same device slots. A new
    // design's base was picked with the whole range clear ([freshStoredCid]).
    final frameCids = [for (var i = 0; i < frames.length; i++) baseCid + i];

    // Encode every frame's upload plan up front (no BLE) so we can subscribe to
    // the response channel ONCE — re-subscribing per frame cost ~6s of CCCD
    // churn each on the Linux backend (7 frames ≈ 50s wasted before this).
    final plans = <StoredUploadPlanDto>[];
    final maxWrite = await _resolvePayloadPerWrite();
    for (var i = 0; i < frames.length; i++) {
      plans.add(
        await codec.encodeStoredImage(
          specYaml: specYaml,
          maxWrite: maxWrite,
          width: width,
          height: height,
          rgb: frames[i],
          name: '$name ${i + 1}/${frames.length}',
          cid: frameCids[i],
          timeSecs: 10,
          scroll: 'none',
          speed: 5,
          sequence: _nextSequence(),
        ),
      );
    }
    final serviceUuid = plans.first.serviceUuid;
    final ddpChar = plans.first.playWrite?.characteristicUuid;
    if (ddpChar == null) {
      throw StateError('the stored-image plan carried no play characteristic');
    }
    final respChar = plans.first.responseCharacteristicUuid;

    // ONE notify subscription for the whole save: every frame's commit verdict
    // and the effect-list reply both demux off this single broadcast stream.
    //
    // `onCancel` is load-bearing: without it the wrapper stays subscribed to
    // the BLE stream after its last listener leaves, so the service's
    // ref-counted notify interest (and the CCCD enable) was never released —
    // one orphaned subscription per save/replay for the life of the link.
    // [notifyKeepAlive] below is the last listener; cancelling it in `finally`
    // is what tears the source down.
    final Stream<List<int>>? notify = respChar == null
        ? null
        : ble
              .subscribeCharacteristic(widget.deviceId, serviceUuid, respChar)
              .asBroadcastStream(onCancel: (sub) => sub.cancel());
    final notifyKeepAlive = notify?.listen((_) {});

    var confirmedCount = 0;
    final slotByCid = <int, int>{};
    try {
      // SCOPE THE LOOP: hardware-verified (2026-08-12, webcam on DN0B88) that
      // the device autoruns EVERY stored diy effect, so any leftover design
      // interleaves with this animation (the panel wanders red/green/other on
      // disconnect). Clearing diy effects first, then storing only these
      // frames, makes the device's autorun cycle EXACTLY this loop — tight and
      // standalone after disconnect. Destructive to OTHER device-stored designs
      // by design: an animation loop takes over the panel.
      if (notify != null) {
        final wiped = await _clearDiyEffects(
          notify,
          specYaml,
          serviceUuid,
          ddpChar,
        );
        // The replay strip must not go on offering designs that no longer
        // exist on the device.
        await _forgetWipedDesigns(wiped, uploadingCid: baseCid);
      }
      for (var i = 0; i < frames.length; i++) {
        final plan = plans[i];
        // Attach the verdict listener BEFORE the writes so a fast completion
        // cannot slip past between the last packet and the subscribe.
        // Through a reader that keeps a window: a 23-byte MTU splits the
        // device's M_UPLOAD_COMPLETE in two, and read one notification at a
        // time it was never decoded.
        final reader = StoredUploadEventReader(
          codec: codec,
          specYaml: specYaml,
        );
        // An explicit subscription, cancelled in `finally` whether the
        // verdict arrives or the timer fires. The old `firstWhere(...)
        // .timeout(...)` chain left its listener attached after a timeout
        // (Future.timeout cancels nothing), so a frame the firmware never
        // answered kept the broadcast stream subscribed past
        // [notifyKeepAlive]'s cancel — `onCancel` never ran and the BLE
        // notify interest leaked for the life of the link — and a late
        // verdict could land on the next frame's wait.
        final verdict = Completer<bool>();
        void settle(bool ok) {
          if (!verdict.isCompleted) verdict.complete(ok);
        }

        final verdictSub = notify?.listen((bytes) async {
          final StoredUploadEventDto? event;
          try {
            event = await reader.feed(bytes);
          } catch (_) {
            settle(false);
            return;
          }
          switch (event?.kind) {
            case StoredUploadEventKind.complete:
              settle(true);
            case StoredUploadEventKind.failed:
            case StoredUploadEventKind.startRejected:
              settle(false);
            case StoredUploadEventKind.startAccepted:
            case StoredUploadEventKind.progress:
            case null:
              break; // transfer in flight; keep listening
          }
        }, onError: (Object _) => settle(false));
        if (verdictSub == null) settle(false);
        try {
          for (final write in plan.uploadWrites) {
            await ble.writeCharacteristic(
              widget.deviceId,
              serviceUuid,
              write.characteristicUuid,
              write.bytes,
            );
          }
          final ok = await verdict.future.timeout(
            const Duration(seconds: 15),
            onTimeout: () => false,
          );
          if (ok) confirmedCount++;
        } finally {
          // Detached before the next frame subscribes; see above.
          unawaited(verdictSub?.cancel());
        }
        Log.ble.info(
          '${widget.deviceId} stored frame ${i + 1}/'
          '${frames.length} cid=${frameCids[i]}',
        );
      }

      // Learn each frame's device slot from the effect list, on the SAME
      // subscription. A slot-0 playlist does not cycle.
      if (notify != null) {
        final elSub = notify.listen((bytes) async {
          for (final e in await codec.decodeEffectList(
            specYaml: specYaml,
            bytes: bytes,
          )) {
            slotByCid[e.cid] = e.slot;
          }
        });
        await _sendFramedCommand(specYaml, serviceUuid, ddpChar, 'effect_list');
        await Future<void>.delayed(const Duration(seconds: 3));
        unawaited(elSub.cancel()); // see _clearDiyEffects
      }
    } finally {
      unawaited(notifyKeepAlive?.cancel());
    }

    final slots = [for (final c in frameCids) slotByCid[c] ?? 0];
    Log.ble.info(
      '${widget.deviceId} loop slots: '
      '${[for (var i = 0; i < frameCids.length; i++) '${frameCids[i]}->${slots[i]}'].join(', ')}',
    );

    // Set up + start the loop on the device: set_playlist(save) → play_next
    // (the vendor's actual on-wire sequence; see _startLoop).
    await _startLoop(frameCids, slots, frameMs);
    return (frameCids: frameCids, slots: slots, confirmed: confirmedCount);
  }

  /// Save the current animation as a device loop and record it — WITH its
  /// pixels — in the replay list, so it can be re-uploaded later.
  Future<void> _saveAnimationLoop({
    required _StoredSaveOptions options,
    required List<List<int>> frames,
    required int width,
    required int height,
    required String contentHash,
    required int baseCid,
    required String specYaml,
  }) async {
    final result = await _uploadFramesAndLoop(
      frames: frames,
      width: width,
      height: height,
      baseCid: baseCid,
      name: options.name,
      frameMs: _intervalMs,
      specYaml: specYaml,
    );
    await ref
        .read(savedDesignsStoreProvider)
        .save(
          widget.deviceId,
          SavedDesign(
            name: options.name,
            cid: baseCid,
            kind: options.kind.name,
            contentHash: contentHash,
            savedAt: DateTime.now(),
            frameCids: result.frameCids,
            frameSlots: result.slots,
            // Keep the pixels so replay can RE-UPLOAD: a later save clears this
            // design's frames off the device, so cid-only replay would show nothing.
            frames: [for (final f in frames) Uint8List.fromList(f)],
            width: width,
            height: height,
            frameMs: _intervalMs,
          ),
        );

    if (mounted) {
      setState(() {}); // the replay list gains/refreshes an entry
      final allCommitted = result.confirmed == frames.length;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            allCommitted
                ? 'Saved "${options.name}" — cycling ${frames.length} frames '
                      'on the device.'
                : 'Saved "${options.name}" (${result.confirmed}/${frames.length} '
                      'frames confirmed) — try Replay if it is not cycling.',
          ),
        ),
      );
    }
  }

  /// Pin the device to the currently-playing design: fixed autorun mode, so
  /// once the app disconnects the device HOLDS this one effect instead of
  /// autorunning/randomly cycling every stored effect (the persisted
  /// disconnect behaviour). See [SpecCodec.encodeAutorunMode]. `serviceUuid` is
  /// unused — the encoder carries its own service — kept for call-site clarity.
  Future<void> _pinAutorunFixed(String specYaml, String serviceUuid) =>
      _setAutorunMode(specYaml, AutorunMode.fixed);

  /// Set the device's autorun [mode] (`0=fixed | 1=repeat | 2=random`) — the
  /// behaviour it persists across disconnect.
  Future<void> _setAutorunMode(String specYaml, int mode) async {
    final autorun = await ref
        .read(specCodecProvider)
        .encodeAutorunMode(
          specYaml: specYaml,
          mode: mode,
          sequence: _nextSequence(),
        );
    await ref
        .read(bleServiceProvider)
        .writeCharacteristic(
          widget.deviceId,
          autorun.serviceUuid,
          autorun.write.characteristicUuid,
          autorun.write.bytes,
        );
  }

  /// Write [plan]'s upload packets, then wait for the device's verdict on
  /// them: `true` once it confirms the stored upload committed, `false` when
  /// it stays silent past a bounded wait; throws when the device actively
  /// refuses it (or a write fails).
  ///
  /// The verdict listener attaches BEFORE the first write, so a fast
  /// completion cannot slip past between the last data packet and a late
  /// subscribe — but the bounded wait starts only once the last packet is
  /// out, as in [_uploadFramesAndLoop]. It bounds how long the device may
  /// take to COMMIT, not how long the link takes to carry the container: a
  /// 255x255 picture is ~45 KB, some 260 writes at iOS's MTU, and a clock
  /// started at the first packet ran out mid-upload — the play then went out
  /// before the device had committed, and its confirmation went unread.
  ///
  /// When the spec names no response channel it returns `false` once the
  /// writes are out (store-and-hope — the caller keeps its messaging honest
  /// rather than claiming playback). A silent firmware likewise returns
  /// `false` after the wait instead of turning every save into an error.
  Future<bool> _uploadAndAwaitCommit(
    SpecCodec codec,
    StoredUploadPlanDto plan,
    String specYaml,
  ) async {
    const commitWait = Duration(seconds: 10);
    final ble = ref.read(bleServiceProvider);
    final respChar = plan.responseCharacteristicUuid;
    final verdict = Completer<StoredUploadEventDto>();
    final reader = StoredUploadEventReader(codec: codec, specYaml: specYaml);
    final sub = respChar == null
        ? null
        : ble
              .subscribeCharacteristic(
                widget.deviceId,
                plan.serviceUuid,
                respChar,
              )
              .listen((bytes) async {
                final event = await reader.feed(bytes);
                if (event == null || verdict.isCompleted) return;
                switch (event.kind) {
                  case StoredUploadEventKind.complete:
                  case StoredUploadEventKind.failed:
                  case StoredUploadEventKind.startRejected:
                    verdict.complete(event);
                  case StoredUploadEventKind.startAccepted:
                  case StoredUploadEventKind.progress:
                    break; // transfer in flight; keep listening
                }
              });
    try {
      for (final write in plan.uploadWrites) {
        await ble.writeCharacteristic(
          widget.deviceId,
          plan.serviceUuid,
          write.characteristicUuid,
          write.bytes,
        );
      }
      if (sub == null) return false;

      // Only the verdict wait is caught here: a write that times out is a
      // failed upload, not a silent device, and must not be played.
      final StoredUploadEventDto event;
      try {
        event = await verdict.future.timeout(commitWait);
      } on TimeoutException {
        Log.ble.warning(
          'no upload confirmation from ${widget.deviceId} within '
          '${commitWait.inSeconds}s of the last upload write; playing anyway '
          'but reporting it as unconfirmed',
        );
        return false;
      }
      if (event.kind != StoredUploadEventKind.complete) {
        throw StateError(
          'the device refused the stored design (code ${event.code})',
        );
      }
      Log.ble.info('${widget.deviceId} committed the stored design');
      return true;
    } finally {
      // Fire-and-forget: cancel() detaches the listener synchronously, which
      // is all that matters here — the returned future settles on the
      // transport's schedule (it stalled a full save when awaited).
      unawaited(sub?.cancel());
    }
  }

  /// Re-trigger a design this app previously stored on the device: hand the
  /// panel back from any live preview (`ui_start_sync`), then play it with a
  /// fresh serial so a second press is not de-duped. Stops a live stream first
  /// for the same reason a save does — the played design owns the panel
  /// afterwards. An animation design (one with per-frame cids) re-sets its
  /// bookmark loop and restarts cycling; a picture/text plays its single cid.
  Future<void> _replayStored(SavedDesign design) async {
    setState(() {
      _error = null;
      _streaming = false;
      _streamEpoch++;
      // Busy for the whole replay, exactly like a save: an animation replay
      // RE-UPLOADS every frame (many seconds of uploader writes), and every
      // Send/Stream/Save/replay/pin control gates on this flag — without it
      // a second operation would interleave on the same characteristics.
      _saving = true;
      // The played design replaces any running loop cycle — a single design
      // outright, an animation once its frames are re-stored (its loop
      // restarts the cycle from _startLoop). Either way the OLD cycle's
      // `play_effect` ticks must not keep landing between these writes.
      _stopDeviceCycle();
    });
    await _sendTail;
    try {
      if (design.frameCids.isNotEmpty) {
        await _replayLoop(design);
        return;
      }
      final play = await ref
          .read(specCodecProvider)
          .encodeStoredPlay(
            specYaml: widget.specYaml,
            cid: design.cid,
            sequence: _nextSequence(),
          );
      if (_doodleSessionOpen) {
        await _sendFramedCommand(
          widget.specYaml,
          play.serviceUuid,
          play.write.characteristicUuid,
          'ui_start_sync',
        );
        _doodleSessionOpen = false;
      }
      // A single stored design (picture, text) is one effect: play it by cid,
      // then pin the device to it (fixed autorun) so it holds across disconnect.
      await ref
          .read(bleServiceProvider)
          .writeCharacteristic(
            widget.deviceId,
            play.serviceUuid,
            play.write.characteristicUuid,
            play.write.bytes,
          );
      await _pinAutorunFixed(widget.specYaml, play.serviceUuid);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Playing "${design.name}".')));
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = friendlyErrorText(
            e,
            context: 'replay "${design.name}" on ${widget.deviceId}',
            fallback: 'Could not replay the saved design.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Restart a stored animation's cycle. Re-uploads the frames (a later save
  /// may have cleared this design off the device), then kicks the loop.
  Future<void> _replayLoop(SavedDesign design) async {
    await _relaunchLoop(design);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Playing "${design.name}" — cycling '
            '${design.frameCids.length} frames.',
          ),
        ),
      );
    }
  }

  /// Put [design]'s loop back on the device: RE-UPLOAD its pixels when we kept
  /// them (a later save may have wiped its frames off the device), otherwise
  /// fall back to addressing the stored cids (designs saved before pixels were
  /// kept — those still rely on the frames surviving on the device).
  Future<void> _relaunchLoop(SavedDesign design) async {
    final frameMs = design.frameMs > 0 ? design.frameMs : _intervalMs;
    if (design.frames.isNotEmpty && design.width > 0 && design.height > 0) {
      await _uploadFramesAndLoop(
        frames: [for (final f in design.frames) f.toList()],
        width: design.width,
        height: design.height,
        baseCid: design.cid,
        name: design.name,
        frameMs: frameMs,
        specYaml: widget.specYaml,
      );
    } else {
      await _startLoop(design.frameCids, design.frameSlots, frameMs);
    }
  }

  /// Remove every USER (diy==1) effect currently on the device so a freshly
  /// stored animation loop is the ONLY thing its autorun cycles. Reads the
  /// effect list off [notify], then sends `remove_app` per diy cid. Non-diy /
  /// built-in effects (diy==0) are left alone — hardware showed they do not
  /// join the autorun rotation. This is what actually SCOPES the loop: the
  /// device has no "play only this list" command (bookmark_save does NOT
  /// restrict playback); it autoruns whatever diy stills are stored, so the
  /// scope is set by what's present. Destructive to other stored designs.
  /// Returns the cids it removed, so the caller can drop the replay-list
  /// entries that pointed at them.
  Future<List<int>> _clearDiyEffects(
    Stream<List<int>> notify,
    String specYaml,
    String serviceUuid,
    String ddpChar,
  ) async {
    final codec = ref.read(specCodecProvider);
    final byCid = <int, EffectEntryDto>{};
    final sub = notify.listen((bytes) async {
      for (final e in await codec.decodeEffectList(
        specYaml: specYaml,
        bytes: bytes,
      )) {
        byCid[e.cid] = e;
      }
    });
    await _sendFramedCommand(specYaml, serviceUuid, ddpChar, 'effect_list');
    await Future<void>.delayed(const Duration(seconds: 3));
    // Fire-and-forget, as in _uploadAndAwaitCommit: cancel() detaches the
    // listener synchronously, which is all that matters here. Awaiting it
    // stalls under a fake event loop — a broadcast subscription's cancel
    // resolves via the SDK's root-zone null future — which is what kept this
    // path out of the widget tests.
    unawaited(sub.cancel());
    final diyCids = diyEffectCidsToClear(byCid.values);
    Log.ble.info(
      '${widget.deviceId} clearing ${diyCids.length} diy effect(s) '
      'to scope the loop: $diyCids',
    );
    for (final cid in diyCids) {
      final rm = await codec.encodeRemoveApp(
        specYaml: specYaml,
        cid: cid,
        sequence: _nextSequence(),
      );
      await _writeFramed('remove_app', rm.serviceUuid, rm.write);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return diyCids;
  }

  /// Drop every replay-list entry whose device slots [_clearDiyEffects] just
  /// removed and that cannot be put back. A picture/text entry carries no
  /// pixels, only its cid, so once the device forgets that cid the chip would
  /// play nothing (and Pin would promise a hold that cannot happen). An
  /// animation that kept its [SavedDesign.frames] re-uploads on replay, so it
  /// stays; one saved before pixels were kept goes the same way as a picture.
  /// The design being uploaded right now ([uploadingCid]) is exempt — its own
  /// old frames are among the wiped cids and are about to be stored afresh.
  ///
  /// The store has no per-entry delete, so this is a clear + re-save of the
  /// survivors — done only when something actually has to go.
  Future<void> _forgetWipedDesigns(
    List<int> wipedCids, {
    required int uploadingCid,
  }) async {
    if (wipedCids.isEmpty) return;
    final wiped = wipedCids.toSet();
    final store = ref.read(savedDesignsStoreProvider);
    final designs = store.load(widget.deviceId);
    final survivors = <SavedDesign>[];
    final dropped = <String>[];
    for (final d in designs) {
      final onDevice = wiped.contains(d.cid) || d.frameCids.any(wiped.contains);
      final restorable = d.frames.isNotEmpty && d.width > 0 && d.height > 0;
      if (d.cid != uploadingCid && onDevice && !restorable) {
        dropped.add('${d.name} (cid ${d.cid})');
      } else {
        survivors.add(d);
      }
    }
    if (dropped.isEmpty) return;
    Log.ble.info(
      '${widget.deviceId} forgetting ${dropped.length} stored design(s) the '
      'loop wiped off the device: ${dropped.join(', ')}',
    );
    // One write. clear() and then a save() per survivor could throw between
    // the two and leave survivors — designs still on the device — gone from
    // the list; `load` orders by savedAt, so the stored order is immaterial.
    await store.replaceAll(widget.deviceId, survivors);
    if (mounted) setState(() {}); // the replay strip loses the entries
  }

  /// Set up and START an animation's playlist loop, matching the vendor's
  /// on-wire sequence (smartdawn_longer2.pcapng frames 5977 → 5995):
  ///
  ///   set_playlist(M_BOOKMARK_SAVE) → play_next
  ///
  /// There is NO bookmark_clear and NO bookmark_enable in ANY of the four
  /// captures — that clear→enable→save story was a mis-reading of the
  /// decompiled H5, so those commands are NOT sent. The two M_*_LIST reads the
  /// vendor issues before the save are UI queries (device answers on notify),
  /// not part of the write path. The frame stills must already be on the
  /// device, and `slots` must be their device-assigned slots from
  /// M_EFFECT_LIST. Every command is logged with its bytes.
  Future<void> _startLoop(
    List<int> frameCids,
    List<int> frameSlots,
    int frameMs,
  ) async {
    final codec = ref.read(specCodecProvider);
    // Old saves may lack per-frame slots; fall back to 0 (the device accepts
    // the set, though a wrong slot can stop it cycling).
    final slots = frameSlots.length == frameCids.length
        ? frameSlots
        : List<int>.filled(frameCids.length, 0);

    final playlist = await codec.encodeSetPlaylist(
      specYaml: widget.specYaml,
      cids: frameCids,
      slots: slots,
      sequence: _nextSequence(),
    );
    final ddpChar = playlist.writes.first.characteristicUuid;
    // Hand the panel back from any live preview before reprogramming the loop.
    if (_doodleSessionOpen) {
      await _sendFramedCommand(
        widget.specYaml,
        playlist.serviceUuid,
        ddpChar,
        'ui_start_sync',
      );
      _doodleSessionOpen = false;
    }
    for (final write in playlist.writes) {
      await _writeFramed('set_playlist', playlist.serviceUuid, write);
    }

    await _sendFramedCommand(
      widget.specYaml,
      playlist.serviceUuid,
      ddpChar,
      'play_next',
    );

    // R-118: every line above is an await on a BLE link, and the user can
    // leave the screen during any of them. A timer started after that runs
    // forever, writing play_effect through a ref this State no longer owns —
    // the one leak dispose() cannot clean up, because dispose has already run.
    if (!mounted) return;
    // set_playlist above is the DISCONNECT behaviour; drive the cycle in-app
    // while connected so the panel animates without the user disconnecting.
    _startDeviceCycle(
      cids: frameCids,
      slots: slots,
      frameMs: frameMs,
      serviceUuid: playlist.serviceUuid,
      ddpChar: ddpChar,
    );
  }

  /// Set the device's disconnect behaviour to THIS design: what it plays once
  /// the app is gone. A single design is held (fixed autorun); an animation
  /// loop is re-started and left cycling (repeat autorun). The device otherwise
  /// randomly wanders its whole stored set on disconnect, so this is the "make
  /// it keep showing what I loaded" control. Pairs with "Clear from device":
  /// clear first if other stored designs would compete for the panel.
  Future<void> _saveAsDefault(SavedDesign design) async {
    setState(() {
      _error = null;
      _streaming = false;
      _streamEpoch++;
      // See _replayStored: pinning an animation re-uploads its frames, so
      // the editor is busy on the link until that lands.
      _saving = true;
      // And the old cycle stops now, for the same reason as in _replayStored.
      _stopDeviceCycle();
    });
    await _sendTail;
    try {
      final bool looping = design.frameCids.isNotEmpty;
      if (looping) {
        await _relaunchLoop(design);
        await _setAutorunMode(widget.specYaml, AutorunMode.repeat);
      } else {
        final play = await ref
            .read(specCodecProvider)
            .encodeStoredPlay(
              specYaml: widget.specYaml,
              cid: design.cid,
              sequence: _nextSequence(),
            );
        if (_doodleSessionOpen) {
          await _sendFramedCommand(
            widget.specYaml,
            play.serviceUuid,
            play.write.characteristicUuid,
            'ui_start_sync',
          );
          _doodleSessionOpen = false;
        }
        await ref
            .read(bleServiceProvider)
            .writeCharacteristic(
              widget.deviceId,
              play.serviceUuid,
              play.write.characteristicUuid,
              play.write.bytes,
            );
        await _pinAutorunFixed(widget.specYaml, play.serviceUuid);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Set "${design.name}" as the device default — it '
              'should keep ${looping ? 'cycling' : 'showing'} after you '
              'disconnect.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = friendlyErrorText(
            e,
            context:
                'set "${design.name}" as the default on ${widget.deviceId}',
            fallback: 'Could not set the device default.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Rasterise [text] to a 1-bit bitmap [height] pixels tall: white glyphs on
  /// black, thresholded to one byte per pixel (`1` lit / `0` off), row-major.
  /// The width is the laid-out text run, so it is usually wider than the panel
  /// — which is what lets the marquee scroll.
  Future<({int width, int height, Uint8List bits})> _rasterizeText(
    String text,
    int height,
  ) async {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: height.toDouble(),
          height: 1.0,
          color: const Color(0xFFFFFFFF),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // 2040 is the widest text layer the Daniao container can describe (its
    // row stride is one byte); the Rust encoder refuses more with a typed
    // error, so clamp here and the user sees a marquee, not an error.
    final width = painter.width.ceil().clamp(1, 2040);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0xFF000000),
    );
    painter.paint(canvas, Offset.zero);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    // R-120: both hold native memory the garbage collector does not account
    // for, so a marquee retyped a few dozen times — which is exactly how a
    // text layer gets composed — walked the app up to a memory warning with
    // the Dart heap looking healthy. Released as soon as the bytes are out.
    final Uint8List bits;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw _TextRasterException(width, height);
      final rgba = data.buffer.asUint8List();
      bits = Uint8List(width * height);
      for (var i = 0; i < width * height; i++) {
        // Lit where the glyph painted brightly over the black ground.
        final sum = rgba[i * 4] + rgba[i * 4 + 1] + rgba[i * 4 + 2];
        bits[i] = sum > 240 ? 1 : 0;
      }
    } finally {
      image.dispose();
      picture.dispose();
      painter.dispose();
    }
    return (width: width, height: height, bits: bits);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // AutomaticKeepAliveClientMixin contract.
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (!_spec.encodable) {
      // The capability is declared but no encoder exists in this build. Say
      // so honestly instead of hiding the surface or offering a dead button.
      return Card(
        margin: const EdgeInsets.fromLTRB(8, 4, 8, 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                Icons.image_not_supported_outlined,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.isPrinter
                      ? 'This printer prints images, but its print protocol '
                            '(${_spec.handler ?? 'undeclared'}) is not '
                            'supported by the app yet, so it cannot print '
                            'from here.'
                      : 'This device accepts images'
                            '${_spec.animation ? ' and animations' : ''}, but '
                            'its upload protocol '
                            '(${_spec.handler ?? 'undeclared'}) is not '
                            'supported by the app yet.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  widget.isPrinter ? Icons.print_outlined : Icons.grid_on,
                  color: scheme.secondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      widget.isPrinter ? 'Print an image' : 'LED image',
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            // Its own row rather than sharing the title's: the two segments
            // don't fit beside the title on narrow phones.
            if (_spec.animation) ...[
              const SizedBox(height: 10),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Static')),
                  ButtonSegment(value: true, label: Text('Animation')),
                ],
                selected: {_animationMode},
                onSelectionChanged: _streaming || _saving
                    ? null
                    : (selection) => _setAnimationMode(selection.first),
              ),
            ],
            const SizedBox(height: 12),
            // A spec whose devices come in several widths names none.
            if (_spec.resolutionDeviceReported || _spec.maxWidth == null) ...[
              _CanvasSizeRow(
                width: _width,
                height: _height,
                maxWidth: _spec.maxWidth,
                maxHeight: _spec.maxHeight,
                enabled: !_streaming && !_sending && !_saving,
                onWidthChanged: (w) => _resizeCanvas(width: w),
                onHeightChanged: (h) => _resizeCanvas(height: h),
              ),
              const SizedBox(height: 12),
            ],
            _PixelGridEditor(
              key: const Key('led-image-grid'),
              width: _width,
              height: _height,
              rgb: _frames[_current],
              revision: _paintRevision,
              onStroke: () {
                if (!_filling) _remember();
              },
              onPaint: _paintCell,
              dragPaints: _dragPaints && !_filling,
            ),
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              key: const Key('led-grid-drag-mode'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.brush_outlined, size: 18),
                  label: Text('Draw'),
                  tooltip: 'Dragging on the grid paints',
                ),
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.swipe_vertical_outlined, size: 18),
                  label: Text('Scroll'),
                  tooltip: 'Dragging on the grid scrolls the page',
                ),
              ],
              selected: {_dragPaints},
              onSelectionChanged: (selection) =>
                  setState(() => _dragPaints = selection.first),
            ),
            const SizedBox(height: 10),
            _PaletteRow(
              selected: _palette.indexOf(_brush),
              custom: _palette.contains(_brush) ? null : _brush,
              onSelected: (i) => setState(() => _brush = _palette[i]),
              onCustom: () async {
                final picked = await pickColor(context, initial: _brush);
                if (picked != null && mounted) setState(() => _brush = picked);
              },
            ),
            _DrawingTools(
              filling: _filling,
              busy: _streaming || _sending || _saving || _liveFace != null,
              canUndo: _undo.isNotEmpty,
              canRedo: _redo.isNotEmpty,
              onFill: (on) => setState(() => _filling = on),
              onUndo: () => _restore(_undo, _redo),
              onRedo: () => _restore(_redo, _undo),
              onTransform: _transform,
            ),
            const SizedBox(height: 8),
            // The ready-made presets, unless the canvas is too large to build
            // them (a printer's tall roll) — then a note in their place rather
            // than a menu that would allocate hundreds of MB on selection.
            Align(
              alignment: Alignment.centerLeft,
              child: _designs.isEmpty
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Ready-made designs are unavailable at this canvas '
                            'size.',
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    )
                  : PopupMenuButton<LedDesign>(
                      enabled: !_streaming && !_sending && !_saving,
                      onSelected: _loadDesign,
                      itemBuilder: (context) => [
                        for (final d in _designs)
                          PopupMenuItem(
                            value: d,
                            child: Text(
                              d.animation ? '${d.name} (animation)' : d.name,
                            ),
                          ),
                      ],
                      // A plain Chip (no onPressed) so the PopupMenuButton owns
                      // the tap; the button's `enabled` gates it while busy.
                      child: const Chip(
                        avatar: Icon(Icons.palette_outlined, size: 18),
                        label: Text('Designs'),
                      ),
                    ),
            ),
            if (designsFitCanvas(_width, _height)) ...[
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    key: const Key('led-add-text'),
                    icon: const Icon(Icons.text_fields, size: 18),
                    label: const Text('Write text'),
                    onPressed: _contentBusy ? null : _makeText,
                  ),
                  TextButton.icon(
                    key: const Key('led-add-picture'),
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: Text(_spec.animation ? 'Picture or GIF' : 'Picture'),
                    onPressed: _contentBusy ? null : _importPicture,
                  ),
                  if (!widget.isPrinter)
                    PopupMenuButton<LiveFaceKind>(
                      key: const Key('led-live-face'),
                      enabled: !_contentBusy,
                      onSelected: _startLiveFace,
                      itemBuilder: (_) => [
                        for (final kind in LiveFaceKind.values)
                          PopupMenuItem(value: kind, child: Text(kind.label)),
                      ],
                      child: const Chip(
                        avatar: Icon(Icons.timer_outlined, size: 18),
                        label: Text('Clock and score'),
                      ),
                    ),
                ],
              ),
              if (_liveFace case final face?)
                LiveFaceControls(
                  face: face,
                  onChanged: () => setState(() {}),
                  onStop: () => setState(_stopLiveFace),
                ),
            ],
            if (_animationMode) ...[
              const SizedBox(height: 12),
              _FrameControls(
                frameCount: _frames.length,
                current: _current,
                atLimit: _atFrameLimit,
                busy: _streaming,
                previewing: _previewTimer != null,
                onSelect: (i) => setState(() => _current = i),
                onAdd: () => _addFrame(duplicate: false),
                onDuplicate: () => _addFrame(duplicate: true),
                onDelete: _deleteFrame,
                onTogglePreview: _togglePreview,
              ),
              const SizedBox(height: 4),
              Builder(
                builder: (context) {
                  final bounds = frameIntervalBoundsMs(_spec);
                  return Row(
                    children: [
                      Text(
                        'Frame every ${_intervalMs}ms',
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: _intervalMs.toDouble(),
                          min: bounds.min.toDouble(),
                          max: bounds.max.toDouble(),
                          // The default read the thumb's position as a
                          // percentage, which is not a frame rate.
                          semanticFormatterCallback: (v) =>
                              'Frame every ${v.round()} milliseconds',
                          onChanged: (v) => _setIntervalMs(v.round()),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
            for (final option in _spec.uploadOptions) _uploadOption(option),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: text.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                // One mode table for icon, label AND action — three parallel
                // conditionals would have to be kept in sync by hand.
                final (icon, label, action) = switch ((
                  _animationMode,
                  _streaming,
                )) {
                  (false, _) => (
                    widget.isPrinter ? Icons.print : Icons.upload,
                    widget.isPrinter ? 'Print' : 'Send to device',
                    _sendCurrentFrame,
                  ),
                  (true, false) => (
                    Icons.play_arrow,
                    'Stream to device',
                    _toggleStreaming,
                  ),
                  (true, true) => (
                    Icons.stop,
                    'Stop streaming',
                    _toggleStreaming,
                  ),
                };
                return SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: Icon(icon),
                    label: Text(label),
                    // Not gated on _streaming: in animation mode this button IS
                    // the Stop-streaming toggle and must stay live while a stream
                    // runs. _saving disables it (the link is busy with an upload).
                    onPressed: _sending || _saving || _liveFace != null
                        ? null
                        : action,
                  ),
                );
              },
            ),
            // A device that holds whole animations plays this one by itself.
            if (_animationMode &&
                _spec.animatedUpload &&
                widget.link == null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('led-upload-animation'),
                  icon: const Icon(Icons.save_alt),
                  label: Text(_saving ? 'Sending...' : 'Keep on the device'),
                  onPressed: _sending || _saving ? null : _uploadAnimation,
                ),
              ),
            ],
            // Device-side STORAGE: persist the current frame so it plays
            // standalone after disconnect. Separate from the live Send/Stream
            // above — that pushes pixels for as long as the app holds the link;
            // this writes a microapp the device keeps.
            if (_canStore) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: _saving
                      ? const SmallSpinner(size: 16)
                      : const Icon(Icons.save_alt),
                  label: Text(_saving ? 'Saving…' : 'Save to device'),
                  // Streaming does NOT disable the save: _saveToDevice stops
                  // the stream itself (and drains the in-flight frame), so a
                  // mid-preview save is "keep what I'm seeing" — store it,
                  // then play it.
                  onPressed: _sending || _saving || _liveFace != null
                      ? null
                      : _saveToDevice,
                ),
              ),
              // Everything this app has stored on THIS device, replayable by
              // one tap — the device keeps the designs across power cycles,
              // so the list is the way back to them without re-uploading.
              ..._savedDesignsSection(),
            ],
          ],
        ),
      ),
    );
  }

  /// One setting that goes out with the picture: a switch, or a list.
  Widget _uploadOption(UploadOptionDto option) {
    final value = _options[option.name] ?? option.defaultValue;
    void choose(int picked) => setState(() => _options[option.name] = picked);
    if (listEquals(option.allowed, const [0, 1]) &&
        listEquals(option.labels, const ['off', 'on'])) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(option.label),
        value: value == 1,
        onChanged: _sending ? null : (on) => choose(on ? 1 : 0),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FilterMenu(
        label: option.label,
        value: value.toDouble(),
        choices: [
          for (final (i, allowed) in option.allowed.indexed)
            (
              value: allowed.toDouble(),
              label: capitalizeFirst(option.labels[i]),
            ),
        ],
        onPick: _sending ? null : (picked) => choose(picked.round()),
      ),
    );
  }

  /// The "Saved designs" replay strip under the save button; empty when
  /// nothing has been stored on this device yet.
  List<Widget> _savedDesignsSection() {
    final saved = ref.watch(savedDesignsStoreProvider).load(widget.deviceId);
    if (saved.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                'Saved designs',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ),
          IconButton(
            key: const Key('clear-device-designs'),
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Clear saved designs from the device',
            onPressed: _saving ? null : _confirmClearDeviceDesigns,
          ),
        ],
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final design in saved)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ActionChip(
                  key: Key('saved-design-${design.cid}'),
                  avatar: const Icon(Icons.replay, size: 18),
                  label: Text(design.name),
                  // Replaying an animation re-stores its frames, and that
                  // wipes the other saved designs the same way saving did.
                  tooltip:
                      'Play "${design.name}" (${design.kind}) again'
                      '${design.frameCids.isNotEmpty ? '. $_animationWipesOthersNote' : ''}',
                  onPressed: _saving
                      ? null
                      : () => _confirmThenRun(
                          design,
                          title: 'Play "${design.name}"?',
                          action: 'Play',
                          run: _replayStored,
                        ),
                ),
                IconButton(
                  key: Key('saved-default-${design.cid}'),
                  icon: const Icon(Icons.push_pin_outlined),
                  // The icon stays small; the button keeps its full
                  // 48pt target, which `compact` had shrunk to 40.
                  iconSize: 18,
                  tooltip:
                      'Keep "${design.name}" showing on the device '
                      'after you disconnect'
                      '${design.frameCids.isNotEmpty ? '. $_animationWipesOthersNote' : ''}',
                  onPressed: _saving
                      ? null
                      : () => _confirmThenRun(
                          design,
                          title: 'Keep "${design.name}" on the device?',
                          action: 'Keep showing',
                          run: _saveAsDefault,
                        ),
                ),
              ],
            ),
        ],
      ),
    ];
  }

  /// Run [run] on [design], asking first when it is an animation.
  ///
  /// Playing or pinning an animation stores its frames again, and storing an
  /// animation clears every other design the device holds — the vendor
  /// app's included. That used to be said only in the button's tooltip,
  /// which on a phone needs a long press nobody makes before a tap. A
  /// picture or a line of text replays without touching anything else, so
  /// it goes straight through.
  Future<void> _confirmThenRun(
    SavedDesign design, {
    required String title,
    required String action,
    required Future<void> Function(SavedDesign) run,
  }) async {
    if (design.frameCids.isNotEmpty) {
      final ok = await confirmAction(
        context,
        title: title,
        message: 'This is an animation. $_animationWipesOthersNote',
        confirmLabel: action,
      );
      // `_saving` is re-checked: another operation may have started while
      // the dialog was up, and these all share the same characteristics.
      if (!ok || !mounted || _saving) return;
    }
    await run(design);
  }

  /// Confirm, then delete every stored design from the device. Clearing the
  /// device's own effect storage is what lets a freshly loaded design be the
  /// only thing the device can show after disconnect (with nothing else to
  /// autorun/randomly pick).
  Future<void> _confirmClearDeviceDesigns() async {
    final ok = await confirmAction(
      context,
      title: 'Clear designs from device?',
      message:
          'Removes the designs this app stored on the device. Built-in '
          'effects are left alone.',
      confirmLabel: 'Clear',
    );
    if (!ok || !mounted) return;
    await _clearDeviceDesigns();
  }

  /// Delete the app's stored designs from the device: a best-effort
  /// clear-all, then a per-cid remove for each cid we recorded (the
  /// vendor-verified path), then forget them locally.
  ///
  /// Every cid, not just each design's base one. An animation is stored as
  /// one effect PER FRAME, contiguous from its base cid (see [_uploadFramesAndLoop]),
  /// so removing `design.cid` alone left every other frame of it on the
  /// device — a hundred stills the autorun still cycles, kept only by
  /// whatever the best-effort bulk clear happened to take. Deduped, because
  /// two designs share a cid only when one overwrote the other, and a remove
  /// for a cid the device no longer holds is a no-op.
  Future<void> _clearDeviceDesigns() async {
    setState(() {
      _saving = true;
      _error = null;
      // The designs the cycle addresses are about to be deleted; a tick
      // after that is a `play_effect` for a cid the device no longer has,
      // every interval, for as long as the screen stays open.
      _stopDeviceCycle();
    });
    try {
      final ble = ref.read(bleServiceProvider);
      final codec = ref.read(specCodecProvider);
      final store = ref.read(savedDesignsStoreProvider);
      final specYaml = widget.specYaml;

      Future<void> send(StoredPlayDto w) => ble.writeCharacteristic(
        widget.deviceId,
        w.serviceUuid,
        w.write.characteristicUuid,
        w.write.bytes,
      );

      // Bulk clear (best-effort; the vendor deletes one-by-one instead).
      await send(
        await codec.encodeRemoveAllApps(
          specYaml: specYaml,
          sequence: _nextSequence(),
        ),
      );
      // Then remove every cid we know we stored — base and frames alike.
      final cids = <int>{
        for (final design in store.load(widget.deviceId)) ...[
          design.cid,
          ...design.frameCids,
        ],
      };
      for (final cid in cids) {
        await send(
          await codec.encodeRemoveApp(
            specYaml: specYaml,
            cid: cid,
            sequence: _nextSequence(),
          ),
        );
      }
      await store.clear(widget.deviceId);
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cleared saved designs from the device.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = friendlyErrorText(
            e,
            context: 'clear designs from ${widget.deviceId}',
            fallback: 'Could not clear designs from the device.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

/// Shown wherever an animation is about to be stored or re-stored: the loop
/// is scoped by removing every other user-stored design from the device (see
/// `_clearDiyEffects`), which the user has to know before pressing the button.
const String _animationWipesOthersNote =
    'Storing an animation clears the device\'s other saved designs, '
    'including any stored by the vendor app.';

/// The engine could not read back the bitmap a text save rendered.
///
/// `Image.toByteData` is documented to return null when the encode fails. It
/// was null-asserted, so the save died on a bare null-check error and the user
/// read the generic "Could not save to the device." — blaming a device that
/// had not yet been sent anything.
class _TextRasterException implements UserFacingException {
  final int width;
  final int height;

  const _TextRasterException(this.width, this.height);

  @override
  String get message =>
      'Could not draw the text for the device; nothing was sent. '
      'Try saving again.';

  @override
  String toString() =>
      '_TextRasterException: toByteData returned null for the '
      '${width}x$height text raster';
}

/// What the user chose in the "Save to device" dialog.
/// What kind of content to persist on the device.
enum _StoredKind { picture, text, animation }

class _StoredSaveOptions {
  final _StoredKind kind;
  final String name;

  /// FFI scroll vocabulary (`none`/`left`/`right`/`up`/`down`). Ignored for
  /// [_StoredKind.animation].
  final String scroll;

  /// The marquee string, for [_StoredKind.text].
  final String text;

  const _StoredSaveOptions({
    required this.kind,
    required this.name,
    required this.scroll,
    required this.text,
  });
}

/// Collects the kind, name, and per-kind details for a device-stored item.
///
/// - Picture: the current frame, shown in place or scrolling.
/// - Text: a scrolling marquee of the entered string.
/// - Animation: the whole frame sequence, played on the device (only offered
///   when there is more than one frame).
class _StoredSaveDialog extends StatefulWidget {
  final int frameCount;

  const _StoredSaveDialog({required this.frameCount});

  @override
  State<_StoredSaveDialog> createState() => _StoredSaveDialogState();
}

class _StoredSaveDialogState extends State<_StoredSaveDialog> {
  final _nameController = TextEditingController(text: 'My design');
  final _textController = TextEditingController(text: 'Hello');
  late _StoredKind _kind;
  String _scroll = 'none';

  @override
  void initState() {
    super.initState();
    // A multi-frame canvas is an animation by default — saving "the current
    // settings" means the design the user actually built.
    _kind = widget.frameCount > 1 ? _StoredKind.animation : _StoredKind.picture;
  }

  static const _scrollLabels = {
    'none': 'No scroll',
    'left': 'Scroll left',
    'right': 'Scroll right',
    'up': 'Scroll up',
    'down': 'Scroll down',
  };

  @override
  void dispose() {
    _nameController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canAnimate = widget.frameCount > 1;
    final showScroll = _kind != _StoredKind.animation;
    return AlertDialog(
      scrollable: true,
      title: const Text('Save to device'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Store this on the device so it plays on its own, even after you '
            'disconnect.',
          ),
          const SizedBox(height: 12),
          SegmentedButton<_StoredKind>(
            segments: [
              const ButtonSegment(
                value: _StoredKind.picture,
                label: Text('Picture'),
              ),
              const ButtonSegment(value: _StoredKind.text, label: Text('Text')),
              ButtonSegment(
                value: _StoredKind.animation,
                label: const Text('Animation'),
                enabled: canAnimate,
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('stored-name-field'),
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            textInputAction: TextInputAction.next,
          ),
          if (_kind == _StoredKind.text) ...[
            const SizedBox(height: 12),
            TextField(
              key: const Key('stored-text-field'),
              controller: _textController,
              decoration: const InputDecoration(
                labelText: 'Text to scroll',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              textInputAction: TextInputAction.done,
            ),
          ],
          if (_kind == _StoredKind.animation) ...[
            const SizedBox(height: 12),
            // Honest about the cost: the loop can only be the device's whole
            // autorun cycle by removing every other user-stored design first
            // — including ones the vendor app put there.
            Text(
              _animationWipesOthersNote,
              key: const Key('stored-animation-note'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (showScroll) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const Key('stored-scroll-dropdown'),
              initialValue: _scroll,
              decoration: const InputDecoration(
                labelText: 'Motion',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final entry in _scrollLabels.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (v) => setState(() => _scroll = v ?? 'none'),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            final text = _textController.text.trim();
            // Text with nothing typed has nothing to store; keep the dialog open.
            if (_kind == _StoredKind.text && text.isEmpty) return;
            Navigator.of(context).pop(
              _StoredSaveOptions(
                kind: _kind,
                name: name.isEmpty ? 'My design' : name,
                scroll: _scroll,
                text: text,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Width/height entry for panels whose real resolution the device reports at
/// runtime and the app has not yet learned.
///
/// Free-form numeric fields, not a preset list: real panels report sizes
/// like 25x50, and a near-miss width shears every transmitted row (the
/// device's display buffer is row-major at its true width). Values clamp to
/// 1..the spec's platform bound.
class _CanvasSizeRow extends StatelessWidget {
  final int width;
  final int height;
  final int? maxWidth;
  final int? maxHeight;
  final bool enabled;
  final ValueChanged<int> onWidthChanged;
  final ValueChanged<int> onHeightChanged;

  const _CanvasSizeRow({
    required this.width,
    required this.height,
    required this.maxWidth,
    required this.maxHeight,
    required this.enabled,
    required this.onWidthChanged,
    required this.onHeightChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _CanvasSizeField(
            label: 'Width',
            value: width,
            max: maxWidth,
            enabled: enabled,
            onChanged: onWidthChanged,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _CanvasSizeField(
            label: 'Height',
            value: height,
            max: maxHeight,
            enabled: enabled,
            onChanged: onHeightChanged,
          ),
        ),
      ],
    );
  }
}

/// One canvas-dimension entry field, owning its text so it can SNAP BACK.
///
/// This replaced a stateless field keyed by the committed value: that shape
/// only reset its text when the committed size changed, so submitting "abc"
/// (or a value that clamps to the current size) left the bogus text on
/// screen over a canvas that had kept its old dimensions. The text now
/// always resettles to the committed value: on unparseable input, on a
/// clamp that lands where the canvas already is, and on an external change.
class _CanvasSizeField extends StatefulWidget {
  final String label;
  final int value;
  final int? max;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const _CanvasSizeField({
    required this.label,
    required this.value,
    required this.max,
    required this.enabled,
    required this.onChanged,
  });

  @override
  State<_CanvasSizeField> createState() => _CanvasSizeFieldState();
}

class _CanvasSizeFieldState extends State<_CanvasSizeField> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.value}',
  );

  @override
  void didUpdateWidget(_CanvasSizeField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _controller.text = '${widget.value}';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: _controller,
      enabled: widget.enabled,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: widget.max == null
            ? widget.label
            : '${widget.label} (1-${widget.max})',
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      // Commit on submit only: committing per keystroke would resize the
      // canvas mid-typing ("25" would commit at "2").
      onFieldSubmitted: (input) {
        final parsed = parseCanvasSize(input, max: widget.max);
        if (parsed == null) {
          _controller.text = '${widget.value}';
          return;
        }
        // Settle the text to what was actually committed, which on a clamp
        // is not what was typed — and when the clamp lands on the current
        // size, didUpdateWidget never fires, so this write is the only
        // thing standing between "999" on screen and a 64-pixel canvas.
        _controller.text = '$parsed';
        if (parsed != widget.value) widget.onChanged(parsed);
      },
    );
  }
}

/// The paintable grid: taps and drags set pixels in the RGB byte buffer.
class _PixelGridEditor extends StatelessWidget {
  final int width;
  final int height;
  final Uint8List rgb;

  /// Monotonic edit counter; see [_GridPainter.shouldRepaint].
  final int revision;
  final void Function(Offset local, double cellSize) onPaint;

  /// Called once as a tap or a drag begins to paint.
  final VoidCallback onStroke;

  /// Whether a drag paints. False leaves every drag to the scrolling list
  /// the grid sits in, and only a tap sets a pixel.
  final bool dragPaints;

  const _PixelGridEditor({
    super.key,
    required this.width,
    required this.height,
    required this.rgb,
    required this.revision,
    required this.onPaint,
    required this.onStroke,
    required this.dragPaints,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cellSize = constraints.maxWidth / width;
        void stroke(Offset at) {
          onStroke();
          onPaint(at, cellSize);
        }

        final gridHeight = cellSize * height;
        var lit = 0;
        for (var i = 0; i + 2 < rgb.length; i += 3) {
          if (rgb[i] != 0 || rgb[i + 1] != 0 || rgb[i + 2] != 0) lit++;
        }
        // A canvas of gesture callbacks is nothing to a screen reader: it
        // was skipped entirely, so the editor read as a row of buttons
        // around a hole. It cannot be painted by swipe-and-double-tap one
        // pixel at a time either, so this says what is there and points at
        // the controls that do work without sight of the grid.
        return Semantics(
          container: true,
          image: true,
          label:
              'Drawing grid, $width by $height pixels, '
              '${lit == 0 ? 'empty' : '$lit lit'}',
          hint:
              '${dragPaints ? 'Drag on the grid' : 'Tap the grid'} to paint '
              'with the selected colour. To make a '
              'design without drawing, use the text or picture options.',
          child: GestureDetector(
            // On the finished tap, not the touch going down: inside the
            // device screen's scrolling list a touch that turns into a
            // scroll had already painted the pixel it started on.
            onTapUp: (d) => stroke(d.localPosition),
            // A drag recogniser per axis rather than one pan: a pan waits
            // twice as far before it claims a touch, so the list around the
            // grid took every vertical stroke and scrolled instead. These
            // claim at the same distance the list does and, being inside
            // it, win. In scroll mode there are none, and the list has the
            // drag to itself.
            onHorizontalDragStart: dragPaints
                ? (d) => stroke(d.localPosition)
                : null,
            onHorizontalDragUpdate: dragPaints
                ? (d) => onPaint(d.localPosition, cellSize)
                : null,
            onVerticalDragStart: dragPaints
                ? (d) => stroke(d.localPosition)
                : null,
            onVerticalDragUpdate: dragPaints
                ? (d) => onPaint(d.localPosition, cellSize)
                : null,
            child: CustomPaint(
              size: Size(constraints.maxWidth, gridHeight),
              painter: _GridPainter(
                width: width,
                height: height,
                rgb: rgb,
                revision: revision,
                gridColor: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GridPainter extends CustomPainter {
  final int width;
  final int height;
  final Uint8List rgb;

  /// Monotonic edit counter from the editor state. The pixel buffer is
  /// mutated IN PLACE, so comparing `rgb` by identity can never detect an
  /// edit — today an enclosing LayoutBuilder happens to force a repaint on
  /// every rebuild, but relying on that would make painting silently stop
  /// rendering the moment that wrapper changes. The revision makes the
  /// repaint decision explicit.
  final int revision;
  final Color gridColor;

  _GridPainter({
    required this.width,
    required this.height,
    required this.rgb,
    required this.revision,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / width;
    final fill = Paint();
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = (y * width + x) * 3;
        fill.color = Color.fromARGB(0xFF, rgb[i], rgb[i + 1], rgb[i + 2]);
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), fill);
      }
    }
    final line = Paint()
      ..color = gridColor
      ..strokeWidth = 0.5;
    for (var x = 0; x <= width; x++) {
      canvas.drawLine(Offset(x * cell, 0), Offset(x * cell, size.height), line);
    }
    for (var y = 0; y <= height; y++) {
      canvas.drawLine(Offset(0, y * cell), Offset(size.width, y * cell), line);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter old) =>
      old.revision != revision ||
      old.rgb != rgb ||
      old.width != width ||
      old.height != height ||
      old.gridColor != gridColor;
}

/// Color swatches; the selected one gets a ring.
///
/// Each swatch is a labelled, selectable button with a 48 dp hit area around
/// the 28 px circle. They were bare GestureDetectors: to TalkBack and
/// VoiceOver ten nameless nodes, no way to tell which colour was selected or
/// which one was the eraser, on the only control that picks the brush.
/// MergeSemantics, as the light cards' swatches use, so the InkResponse does
/// not add a second, unlabelled node.
class _PaletteRow extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelected;

  /// The brush when it is not one of the palette's colours.
  final Color? custom;
  final VoidCallback onCustom;

  const _PaletteRow({
    required this.selected,
    required this.onSelected,
    required this.custom,
    required this.onCustom,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      children: [
        for (var i = 0; i < _palette.length; i++)
          MergeSemantics(
            child: Semantics(
              button: true,
              selected: i == selected,
              label: _palette[i] == Colors.black
                  ? 'Black (eraser)'
                  : colorSwatchName(_palette[i]),
              child: InkResponse(
                key: Key('led-palette-$i'),
                onTap: () => onSelected(i),
                radius: 24,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: _palette[i],
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: i == selected
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: i == selected ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        IconButton(
          key: const Key('led-palette-custom'),
          tooltip: custom == null
              ? 'Any colour'
              : 'Any colour, now ${colorSwatchName(custom!)}',
          isSelected: custom != null,
          icon: Icon(Icons.colorize_outlined, color: custom),
          onPressed: onCustom,
        ),
      ],
    );
  }
}

/// The canvas at one moment, for Undo.
typedef _CanvasState = ({
  List<Uint8List> frames,
  int current,
  int width,
  int height,
  ({int width, Uint8List rgb})? strip,
});

/// Undo, fill, and the changes that apply to the whole picture.
class _DrawingTools extends StatelessWidget {
  final bool filling;
  final bool busy;
  final bool canUndo;
  final bool canRedo;
  final ValueChanged<bool> onFill;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final void Function(Uint8List Function(Uint8List frame, int w, int h))
  onTransform;

  const _DrawingTools({
    required this.filling,
    required this.busy,
    required this.canUndo,
    required this.canRedo,
    required this.onFill,
    required this.onUndo,
    required this.onRedo,
    required this.onTransform,
  });

  static final _changes =
      <(String, IconData, Uint8List Function(Uint8List, int, int))>[
        ('Flip left to right', Icons.flip, flipHorizontal),
        ('Flip top to bottom', Icons.swap_vert, flipVertical),
        (
          'Swap light and dark',
          Icons.invert_colors,
          (f, w, h) => invertFrame(f),
        ),
        (
          'Move left',
          Icons.arrow_back,
          (f, w, h) => shiftFrame(f, w, h, -1, 0),
        ),
        (
          'Move right',
          Icons.arrow_forward,
          (f, w, h) => shiftFrame(f, w, h, 1, 0),
        ),
        (
          'Move up',
          Icons.arrow_upward,
          (f, w, h) => shiftFrame(f, w, h, 0, -1),
        ),
        (
          'Move down',
          Icons.arrow_downward,
          (f, w, h) => shiftFrame(f, w, h, 0, 1),
        ),
        ('Clear', Icons.delete_outline, (f, w, h) => Uint8List(f.length)),
      ];

  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      IconButton(
        tooltip: 'Undo',
        icon: const Icon(Icons.undo),
        onPressed: busy || !canUndo ? null : onUndo,
      ),
      IconButton(
        tooltip: 'Redo',
        icon: const Icon(Icons.redo),
        onPressed: busy || !canRedo ? null : onRedo,
      ),
      IconButton(
        tooltip: 'Fill an area',
        isSelected: filling,
        icon: Icon(
          Icons.format_color_fill,
          color: filling ? Theme.of(context).colorScheme.primary : null,
        ),
        onPressed: busy ? null : () => onFill(!filling),
      ),
      PopupMenuButton<int>(
        tooltip: 'Change the whole picture',
        enabled: !busy,
        icon: const Icon(Icons.transform),
        onSelected: (i) => onTransform(_changes[i].$3),
        itemBuilder: (_) => [
          for (final (i, (name, icon, _)) in _changes.indexed)
            PopupMenuItem(
              value: i,
              child: ListTile(leading: Icon(icon), title: Text(name)),
            ),
        ],
      ),
    ],
  );
}

/// Frame chips plus add/duplicate/delete and a local preview toggle.
class _FrameControls extends StatelessWidget {
  final int frameCount;
  final int current;
  final bool atLimit;
  final bool busy;
  final bool previewing;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback onTogglePreview;

  const _FrameControls({
    required this.frameCount,
    required this.current,
    required this.atLimit,
    required this.busy,
    required this.previewing,
    required this.onSelect,
    required this.onAdd,
    required this.onDuplicate,
    required this.onDelete,
    required this.onTogglePreview,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Always-visible count: the frame chips scroll, so a 7-frame preset
        // would otherwise look like just the first few.
        Text(
          frameCount == 1 ? '1 frame' : 'Frame ${current + 1} of $frameCount',
          style: text.labelMedium,
        ),
        const SizedBox(height: 4),
        _frameRow(),
      ],
    );
  }

  Widget _frameRow() {
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < frameCount; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${i + 1}'),
                      selected: i == current,
                      onSelected: busy ? null : (_) => onSelect(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: 'Add frame',
          icon: const Icon(Icons.add),
          onPressed: busy || atLimit ? null : onAdd,
        ),
        IconButton(
          tooltip: 'Duplicate frame',
          icon: const Icon(Icons.copy),
          onPressed: busy || atLimit ? null : onDuplicate,
        ),
        IconButton(
          tooltip: 'Delete frame',
          icon: const Icon(Icons.delete_outline),
          onPressed: busy || frameCount <= 1 ? null : onDelete,
        ),
        IconButton(
          tooltip: previewing ? 'Stop preview' : 'Preview',
          icon: Icon(previewing ? Icons.pause : Icons.play_circle_outline),
          onPressed: busy ? null : onTogglePreview,
        ),
      ],
    );
  }
}
