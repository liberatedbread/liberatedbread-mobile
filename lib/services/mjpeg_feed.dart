// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';

/// Cuts a `multipart/x-mixed-replace` body into its JPEG frames.
///
/// A motion-JPEG camera answers one GET with a response that never ends:
/// part after part, each a JPEG, separated by a boundary line and a few
/// headers. Chunks arrive cut anywhere — mid-boundary, mid-header, mid-frame
/// — so this keeps what it has not yet understood and is fed whatever comes.
///
/// It finds frames by the JPEG markers themselves (SOI `FF D8`, EOI `FF D9`)
/// rather than by the boundary string. Cameras disagree about the boundary —
/// with or without the leading `--`, quoted or not, sometimes not the one the
/// Content-Type promised — and agree about what a JPEG is. When a part
/// carries a `Content-Length` it is used to jump to the frame's end, which is
/// both faster and immune to an `FF D9` inside an embedded thumbnail.
///
/// Memory is bounded: a frame larger than [maxFrameBytes] is dropped, not
/// buffered, and the bytes between frames are discarded as they are passed.
/// The DEVICE decides how much comes back, and this response has no end.
class MjpegFrameParser {
  final int maxFrameBytes;

  /// Bytes not yet resolved into a frame.
  final BytesBuilder _pending = BytesBuilder(copy: false);

  /// Frames given up on for being larger than [maxFrameBytes].
  int oversizedFrames = 0;

  /// True while skipping the rest of a frame that outgrew the limit.
  bool _skipping = false;

  MjpegFrameParser({this.maxFrameBytes = 4 * 1024 * 1024});

  /// How many bytes are held waiting for the rest of a frame.
  int get bufferedBytes => _pending.length;

  /// Feed the next chunk; returns the frames it completed, oldest first.
  List<Uint8List> add(List<int> chunk) {
    _pending.add(chunk);
    var data = _pending.takeBytes();
    final frames = <Uint8List>[];
    var offset = 0;

    while (true) {
      if (_skipping) {
        // Inside a frame that was too big: drop up to its end marker, or
        // everything but a possible half marker.
        final end = _indexOf(data, 0xFF, 0xD9, offset);
        if (end < 0) {
          offset = data.length - (data.isNotEmpty && data.last == 0xFF ? 1 : 0);
          break;
        }
        offset = end + 2;
        _skipping = false;
        continue;
      }
      final start = _indexOf(data, 0xFF, 0xD8, offset);
      if (start < 0) {
        // No frame begins here. Keep a trailing FF (half a marker) and the
        // tail a part header could still be arriving in; drop the rest.
        final keepFrom = data.length - _headerTail;
        if (keepFrom > offset) offset = keepFrom;
        break;
      }
      final declared = _contentLength(data, offset, start);
      int end;
      if (declared != null && declared >= 4 && declared <= maxFrameBytes) {
        if (start + declared > data.length) {
          offset = _headerStart(data, offset, start);
          break; // the rest has not arrived
        }
        end = start + declared;
        // A length that does not end on a JPEG's end marker is a header
        // that lied; fall back to looking.
        if (data[end - 2] != 0xFF || data[end - 1] != 0xD9) {
          final found = _indexOf(data, 0xFF, 0xD9, start + 2);
          if (found < 0) {
            offset = _headerStart(data, offset, start);
            break;
          }
          end = found + 2;
        }
      } else {
        final found = _indexOf(data, 0xFF, 0xD9, start + 2);
        if (found < 0) {
          if (data.length - start > maxFrameBytes) {
            oversizedFrames++;
            _skipping = true;
            offset = data.length - (data.last == 0xFF ? 1 : 0);
          } else {
            offset = _headerStart(data, offset, start);
          }
          break;
        }
        end = found + 2;
      }
      if (end - start > maxFrameBytes) {
        oversizedFrames++;
      } else {
        frames.add(Uint8List.sublistView(data, start, end));
      }
      offset = end;
    }

    if (offset < data.length) {
      // Copied, so a kept tail does not pin the whole chunk it came in.
      _pending.add(Uint8List.fromList(Uint8List.sublistView(data, offset)));
    }
    data = Uint8List(0);
    return frames;
  }

  /// How much of the stream's tail to keep when no frame has started: enough
  /// for a boundary line and its headers to finish arriving.
  static const _headerTail = 512;

  /// Where to keep from when a frame has started but not finished: its part
  /// headers too, so a `Content-Length` is still there on the next chunk.
  static int _headerStart(Uint8List data, int offset, int start) {
    final from = start - _headerTail;
    return from > offset ? from : offset;
  }

  static int _indexOf(Uint8List data, int a, int b, int from) {
    for (var i = from < 0 ? 0 : from; i + 1 < data.length; i++) {
      if (data[i] == a && data[i + 1] == b) return i;
    }
    return -1;
  }

  /// The `Content-Length` of the part whose JPEG starts at [start], read
  /// from the header bytes between [from] and there. Null when the part
  /// states none, or states nonsense.
  static int? _contentLength(Uint8List data, int from, int start) {
    final begin = start - _headerTail > from ? start - _headerTail : from;
    if (begin >= start) return null;
    final headers = String.fromCharCodes(
      data.sublist(begin, start),
    ).toLowerCase();
    final at = headers.lastIndexOf('content-length:');
    if (at < 0) return null;
    final rest = headers.substring(at + 'content-length:'.length);
    final match = RegExp(r'^\s*(\d{1,10})\s*\r?\n').firstMatch(rest);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }
}

/// A motion-JPEG camera stream as frames.
///
/// Listen to open the connection; cancel to close it. The stream ends when
/// the camera ends the response, and errors when it cannot be opened — the
/// card reconnects or says so.
class MjpegFeedService {
  final Duration connectTimeout;

  /// How long a connected stream may stay silent before it is treated as
  /// dead. A camera that stops sending leaves the socket open.
  final Duration idleTimeout;

  const MjpegFeedService({
    this.connectTimeout = const Duration(seconds: 6),
    this.idleTimeout = const Duration(seconds: 15),
  });

  Stream<Uint8List> frames(Uri url) {
    // Closed in onCancel; the analyzer cannot trace that.
    // ignore: close_sinks
    final controller = StreamController<Uint8List>();
    HttpClient? client;
    StreamSubscription<List<int>>? body;
    var cancelled = false;

    Future<void> open() async {
      try {
        client = HttpClient()..connectionTimeout = connectTimeout;
        final request = await client!
            .getUrl(url.replace(userInfo: ''))
            .timeout(connectTimeout);
        // The address was checked to be the device's; a redirect is not.
        request.followRedirects = false;
        final userInfo = url.userInfo;
        if (userInfo.isNotEmpty) {
          // dart:io sends nothing for a URL's userinfo by itself. Basic, up
          // front: these are LAN cameras the user typed a password for.
          final colon = userInfo.indexOf(':');
          final user = Uri.decodeComponent(
            colon < 0 ? userInfo : userInfo.substring(0, colon),
          );
          final password = colon < 0
              ? ''
              : Uri.decodeComponent(userInfo.substring(colon + 1));
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Basic ${base64Encode(utf8.encode('$user:$password'))}',
          );
        }
        final response = await request.close().timeout(connectTimeout);
        if (cancelled) {
          client?.close(force: true);
          return;
        }
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('camera answered ${response.statusCode}');
        }
        final parser = MjpegFrameParser();
        body = response
            .timeout(idleTimeout)
            .listen(
              (chunk) {
                for (final frame in parser.add(chunk)) {
                  if (!controller.isClosed) controller.add(frame);
                }
              },
              onError: (Object e) {
                if (!controller.isClosed) controller.addError(e);
              },
              onDone: () {
                if (!controller.isClosed) unawaited(controller.close());
              },
              cancelOnError: true,
            );
      } on Object catch (e) {
        // The URL may carry the camera's password: say what failed, never
        // where.
        Log.net.debug('mjpeg stream did not open: ${e.runtimeType}');
        client?.close(force: true);
        if (!controller.isClosed) {
          controller.addError(const MjpegUnavailableException());
          unawaited(controller.close());
        }
      }
    }

    controller.onListen = () => unawaited(open());
    controller.onCancel = () async {
      cancelled = true;
      await body?.cancel();
      client?.close(force: true);
    };
    return controller.stream;
  }
}

/// The stream could not be opened. Carries no URL on purpose.
class MjpegUnavailableException implements Exception {
  const MjpegUnavailableException();
  @override
  String toString() => 'MjpegUnavailableException';
}

final mjpegFeedServiceProvider = Provider<MjpegFeedService>(
  (ref) => const MjpegFeedService(),
);
