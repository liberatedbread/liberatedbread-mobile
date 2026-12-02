// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';

/// A photo or PDF another app shared into this one (Android's Share sheet,
/// "Open with", iOS "Open in") to be printed.
@immutable
class SharedFile {
  final Uint8List bytes;

  /// The MIME type the sharing app declared, when it declared one.
  final String? mime;

  /// The file's display name, when the platform knows it.
  final String? name;

  const SharedFile({required this.bytes, this.mime, this.name});
}

/// Why a file another app handed over could not be taken.
enum ShareInFailureReason {
  /// Over the size the native side will read into memory (32 MB).
  tooLarge,

  /// The file could not be read, or was empty.
  unreadable,
}

/// A share that arrived as an error instead of a file. The app was opened
/// for it all the same, so the person is owed a sentence about why nothing
/// is on screen.
@immutable
class ShareInFailure {
  final ShareInFailureReason reason;

  /// The file's display name, when the platform knows it.
  final String? name;

  const ShareInFailure(this.reason, {this.name});

  /// What to tell the person who shared it.
  String get message => switch (reason) {
    ShareInFailureReason.tooLarge => 'That file is too large to print.',
    ShareInFailureReason.unreadable => "That file couldn't be opened.",
  };
}

/// Files arriving from other apps. The native side copies the bytes while
/// its read permission lasts and holds a cold-start share until asked.
/// Platforms with no handler (Linux, tests) simply never deliver one.
class ShareInService {
  static const _channel = MethodChannel(
    'ca.pigscanfly.liberatedbread/share_in',
  );

  final _incoming = StreamController<SharedFile>.broadcast();

  final _failures = StreamController<ShareInFailure>.broadcast();

  /// A share that arrived while nobody was listening — the terms screen was
  /// up — held for the listener that comes later. Only the latest is kept.
  SharedFile? _waiting;

  /// The same, for a share that arrived as an error.
  ShareInFailure? _waitingFailure;

  ShareInService() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') {
        final failure = _decodeFailure(call.arguments);
        if (failure != null) {
          _reportFailure(failure);
          return;
        }
        final file = _decode(call.arguments);
        if (file == null) return;
        if (_incoming.hasListener) {
          _incoming.add(file);
        } else {
          _waiting = file;
        }
      }
    });
  }

  /// The share held while nobody was listening, once.
  SharedFile? takeWaiting() {
    final file = _waiting;
    _waiting = null;
    return file;
  }

  /// The failed share held while nobody was listening, once.
  ShareInFailure? takeWaitingFailure() {
    final failure = _waitingFailure;
    _waitingFailure = null;
    return failure;
  }

  /// Shares that arrive while the app is running.
  Stream<SharedFile> get incoming => _incoming.stream;

  /// Shares the native side could not hand over — too large, or unreadable
  /// — whether the app was running or was launched for one (in which case
  /// it is reported here when [initialShare] is asked). Platforms that drop
  /// such a file without saying so never emit.
  Stream<ShareInFailure> get failures => _failures.stream;

  void _reportFailure(ShareInFailure failure) {
    Log.app.info(
      'a shared file was not taken: ${failure.reason.name}'
      '${failure.name == null ? '' : ' (${failure.name})'}',
    );
    if (_failures.hasListener) {
      _failures.add(failure);
    } else {
      _waitingFailure = failure;
    }
  }

  /// The share the app was launched with, once; null when there was none or
  /// the platform has no share handler.
  Future<SharedFile?> initialShare() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('initialShare');
      final failure = _decodeFailure(raw);
      if (failure != null) {
        _reportFailure(failure);
        return null;
      }
      return _decode(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      Log.app.warning('reading the shared file failed', error: e);
      return null;
    }
  }

  static SharedFile? _decode(Object? raw) {
    if (raw is! Map) return null;
    final bytes = raw['bytes'];
    if (bytes is! Uint8List || bytes.isEmpty) return null;
    return SharedFile(
      bytes: bytes,
      mime: raw['mime'] as String?,
      name: raw['name'] as String?,
    );
  }

  /// An error payload: `{error: 'too_large' | 'unreadable', name?}`. Null
  /// for anything else, including a payload that also carries bytes — a
  /// file that arrived is a file.
  static ShareInFailure? _decodeFailure(Object? raw) {
    if (raw is! Map) return null;
    final error = raw['error'];
    if (error is! String) return null;
    final bytes = raw['bytes'];
    if (bytes is Uint8List && bytes.isNotEmpty) return null;
    return ShareInFailure(
      // An error this build does not know is still a file that did not
      // open; say so rather than say nothing.
      error == 'too_large'
          ? ShareInFailureReason.tooLarge
          : ShareInFailureReason.unreadable,
      name: raw['name'] as String?,
    );
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_incoming.close());
    unawaited(_failures.close());
  }
}

final shareInServiceProvider = Provider<ShareInService>((ref) {
  final service = ShareInService();
  ref.onDispose(service.dispose);
  return service;
});
