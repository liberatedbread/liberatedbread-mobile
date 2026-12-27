// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/log.dart';
import 'ha_api_client.dart';
import 'ha_link.dart';

/// The Home Assistant devices the user chose, kept up to date while the app is
/// in front, and the way to control them.
class HaHome extends ChangeNotifier {
  final Set<String> _ids;
  final Future<HaLink> Function() _open;

  /// How long to leave a lost connection before trying again.
  static const _retryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 60),
  ];

  HaLink? _link;
  bool _opening = false;
  bool _wanted = false;
  bool _disposed = false;
  bool _heard = false;
  int _failures = 0;
  Timer? _retry;
  HaApiException? _error;
  Map<String, HaEntityState> _states = const {};

  HaHome({required this._ids, required this._open});

  /// The last known state of each entity, which outlives a lost connection:
  /// see [live] for whether it still holds.
  Map<String, HaEntityState> get states => _states;

  /// Whether [states] is what Home Assistant says now.
  bool get live => _link != null && _heard;

  /// Why there is no connection, or null while there is one or the first try
  /// is still going.
  HaApiException? get error => _error;

  /// Connect, and stay connected. No-op when nothing was chosen.
  void start() {
    if (_ids.isEmpty) return;
    _wanted = true;
    unawaited(_connect());
  }

  /// Let go of the connection, as when the app leaves the screen.
  void stop() {
    _wanted = false;
    _retry?.cancel();
    final link = _link;
    _link = null;
    link?.close();
    _notify();
  }

  void retryNow() {
    _failures = 0;
    start();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _connect() async {
    if (!_wanted || _opening || _link != null) return;
    _retry?.cancel();
    _opening = true;
    HaLink? link;
    try {
      link = await _open();
      if (!_wanted) {
        link.close();
        return;
      }
      _link = link;
      _heard = false;
      unawaited(link.done.then((why) => _lost(link!, why)));
      await link.watch(_ids, (states) {
        if (_link != link) return;
        _states = states;
        _heard = true;
        _failures = 0;
        _error = null;
        _notify();
      });
    } on HaApiException catch (e) {
      if (link == null) {
        _failed(e);
      } else {
        _lost(link, e);
      }
    } finally {
      _opening = false;
    }
    // Stopped and started again while this was still opening.
    if (_wanted && _link == null && !(_retry?.isActive ?? false)) {
      if (_error is! HaAuthException) unawaited(_connect());
    }
  }

  void _lost(HaLink link, HaApiException why) {
    if (_link != link) return;
    _link = null;
    link.close();
    _failed(why);
  }

  void _failed(HaApiException why) {
    if (!_wanted) return;
    Log.ha.info('no connection to Home Assistant', error: why);
    _error = why;
    // A refused token stays refused, and Home Assistant can ban an address
    // that keeps trying one.
    if (why is! HaAuthException) {
      final delay = _retryDelays[_failures.clamp(0, _retryDelays.length - 1)];
      _failures++;
      _retry = Timer(delay, () => unawaited(_connect()));
    }
    _notify();
  }

  /// Ask Home Assistant to act on [entityId]. Fails at once without a
  /// connection rather than waiting for one: a light coming on ten minutes
  /// after the tap is worse than one that did not.
  Future<void> call(
    String entityId,
    String service, {
    Map<String, Object> data = const {},
  }) async {
    final link = _link;
    if (link == null) {
      throw _error ?? const HaNetworkException('Not connected');
    }
    await link.callService(entityId, service, data: data);
  }
}
