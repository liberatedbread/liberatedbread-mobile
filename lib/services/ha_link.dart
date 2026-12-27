// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io' show IOException;

import '../core/log.dart';
import '../models/ha_entity.dart';
import 'ha_api_client.dart';
import 'ws_connect_deadline.dart';
import 'ws_control_service.dart';

/// One signed-in connection to Home Assistant's WebSocket API.
///
/// The other direction from the sensor forwarder: this reads what Home
/// Assistant has and asks it to act. It holds one socket and does not
/// reconnect; [HaHome] does that. Everything it throws is an [HaApiException].
class HaLink {
  static const _connectLimit = Duration(seconds: 10);

  /// A service call answers once Home Assistant has finished it, and a slow
  /// device can take a while.
  static const _replyLimit = Duration(seconds: 15);

  final WsSocket _socket;
  final _signedIn = Completer<void>();
  final _done = Completer<HaApiException>();
  final _replies = <int, Completer<Object?>>{};
  final _events = <int, void Function(Map<String, dynamic>)>{};
  late final StreamSubscription<dynamic> _frames;
  int _lastId = 0;

  HaLink._(this._socket, String token) {
    _frames = _socket.stream.listen(
      (frame) => _onFrame(frame, token),
      onError: (Object e) => _end(HaNetworkException('$e')),
      onDone: () => _end(
        const HaNetworkException('Home Assistant closed the connection'),
      ),
    );
  }

  static Future<HaLink> open({
    required String baseUrl,
    required String token,
    WsConnect connect = openWsSocket,
  }) async {
    // As secure as the address the token already goes to, no less.
    final base = Uri.parse(baseUrl);
    final url =
        '${base.replace(scheme: base.isScheme('https') ? 'wss' : 'ws')}'
        '/api/websocket';
    final WsSocket socket;
    try {
      socket = await connectWithinDeadline(
        connect(url, const {}),
        _connectLimit,
        discard: (late) {
          late.stream.listen((_) {}, onError: (Object _) {});
          return late.close();
        },
      );
    } on WsLocalNetworkDeniedException {
      throw const HaLocalNetworkDeniedException();
    } on WsConnectionException catch (e) {
      throw HaNetworkException(e.message);
    } on TimeoutException {
      throw const HaNetworkException('Home Assistant did not answer in time');
    } on IOException catch (e) {
      throw HaNetworkException('$e');
    }
    socket.pingInterval = const Duration(seconds: 30);
    final link = HaLink._(socket, token);
    try {
      await link._signedIn.future.timeout(_connectLimit);
    } on TimeoutException {
      link.close();
      throw const HaNetworkException('Home Assistant did not answer in time');
    }
    return link;
  }

  /// Completes, never with an error, once the connection is over and says why.
  Future<HaApiException> get done => _done.future;

  void close() => _end(const HaNetworkException('Connection closed'));

  void _end(HaApiException why) {
    if (_done.isCompleted) return;
    _done.complete(why);
    if (!_signedIn.isCompleted) _signedIn.completeError(why);
    for (final reply in _replies.values) {
      reply.completeError(why);
    }
    _replies.clear();
    _events.clear();
    unawaited(_frames.cancel());
    unawaited(_socket.close().then((_) {}, onError: (Object _) {}));
  }

  void _onFrame(Object? frame, String token) {
    final Object? message;
    try {
      message = frame is String ? jsonDecode(frame) : null;
    } on FormatException {
      return;
    }
    if (message is! Map<String, dynamic>) return;
    switch (message['type']) {
      case 'auth_required':
        _socket.add(jsonEncode({'type': 'auth', 'access_token': token}));
      case 'auth_ok':
        if (!_signedIn.isCompleted) _signedIn.complete();
      case 'auth_invalid':
        _end(const HaAuthException());
      case 'result':
        final reply = _replies.remove(message['id']);
        if (reply == null) return;
        if (message['success'] == true) {
          reply.complete(message['result']);
        } else {
          final error = message['error'];
          reply.completeError(
            HaCommandException(
              error is Map ? '${error['code']}' : 'unknown_error',
              error is Map ? '${error['message']}' : 'no reason given',
            ),
          );
        }
      case 'event':
        final event = message['event'];
        if (event is Map<String, dynamic>) {
          _events[message['id']]?.call(event);
        }
    }
  }

  Future<Object?> _send(
    Map<String, dynamic> command, {
    void Function(Map<String, dynamic>)? onEvent,
  }) {
    if (_done.isCompleted) {
      return Future.error(const HaNetworkException('Connection closed'));
    }
    final id = ++_lastId;
    final reply = _replies[id] = Completer<Object?>();
    if (onEvent != null) _events[id] = onEvent;
    _socket.add(jsonEncode({'id': id, ...command}));
    return reply.future.timeout(
      _replyLimit,
      onTimeout: () {
        _replies.remove(id);
        throw const HaNetworkException('Home Assistant did not answer in time');
      },
    );
  }

  Future<List<Map<String, dynamic>>> _list(String type) async {
    final result = await _send({'type': type});
    return [
      if (result is List)
        for (final item in result)
          if (item is Map<String, dynamic>) item,
    ];
  }

  /// The current state of [ids], then every change to them, each time as the
  /// whole map. An id Home Assistant does not have is simply not in it.
  ///
  /// [ids] must not be empty: Home Assistant takes that to mean all of them.
  Future<void> watch(
    Set<String> ids,
    void Function(Map<String, HaEntityState> states) onStates,
  ) async {
    assert(ids.isNotEmpty, 'an empty list subscribes to the whole house');
    var states = const <String, HaEntityState>{};
    await _send({
      'type': 'subscribe_entities',
      'entity_ids': ids.toList(),
    }, onEvent: (event) => onStates(states = applyEntityEvent(states, event)));
  }

  /// Everything Home Assistant has that this app can show, with its room.
  /// What the user hid there is left out, and so are the settings and
  /// diagnostics a device brings along.
  Future<List<HaEntity>> entities() async {
    final states = _list('get_states');
    final registry = _send({'type': 'config/entity_registry/list_for_display'});
    final devices = _list('config/device_registry/list');
    final areas = _list('config/area_registry/list');
    // Together, so that all four are listened to and the first failure is
    // thrown as itself.
    await Future.wait([states, registry, devices, areas]);
    return listHaEntities(
      states: await states,
      registry: await registry,
      devices: await devices,
      areas: await areas,
    );
  }

  /// Ask Home Assistant to act, and return once it says it has.
  ///
  /// Never sent twice. One that ran out of time may well have arrived.
  Future<void> callService(
    String entityId,
    String service, {
    Map<String, Object> data = const {},
  }) async {
    final [domain, action] = service.split('.');
    Log.ha.debug('$service -> $entityId');
    await _send({
      'type': 'call_service',
      'domain': domain,
      'service': action,
      if (data.isNotEmpty) 'service_data': data,
      'target': {'entity_id': entityId},
    });
  }
}
