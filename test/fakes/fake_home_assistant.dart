// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:convert';

import 'package:liberated_bread_mobile/services/ws_control_service.dart';

import 'scripted_ws_socket.dart';

/// Home Assistant's end of the WebSocket: signs in whoever has [token] and
/// answers what the app asks. The frames were taken from a real 2026.12.
class FakeHomeAssistant {
  String token = 'tok';

  /// Entity id to state and attributes.
  final Map<String, (String, Map<String, dynamic>)> states = {};
  List<Map<String, dynamic>> registry = [];
  List<Map<String, dynamic>> devices = [];
  List<Map<String, dynamic>> areas = [];

  /// Thrown at whoever connects, while set.
  Object? unreachable;

  /// Refuse the next commands of these types: type to error.
  final Map<String, Map<String, dynamic>> refusals = {};

  final List<FakeHomeAssistantSocket> sockets = [];
  final List<String> urls = [];

  /// Every service call, in order.
  final List<Map<String, dynamic>> calls = [];

  Future<WsSocket> connect(String url, Map<String, String> headers) async {
    urls.add(url);
    if (unreachable case final error?) throw error;
    final socket = FakeHomeAssistantSocket(this)
      ..send(jsonEncode({'type': 'auth_required', 'ha_version': '2026.12.3'}));
    sockets.add(socket);
    return socket;
  }

  FakeHomeAssistantSocket get socket => sockets.last;

  /// Changes a state the way Home Assistant tells those watching.
  void change(String id, String state, {Map<String, dynamic> plus = const {}}) {
    final (_, attributes) = states[id]!;
    states[id] = (state, {...attributes, ...plus});
    socket.event({
      'c': {
        id: {
          '+': {'s': state, if (plus.isNotEmpty) 'a': plus},
        },
      },
    });
  }

  Object? _answer(Map<String, dynamic> m) => switch (m['type']) {
    'get_states' => [
      for (final MapEntry(key: id, value: (state, attributes))
          in states.entries)
        {'entity_id': id, 'state': state, 'attributes': attributes},
    ],
    'config/entity_registry/list_for_display' => {
      'entity_categories': {'0': 'config', '1': 'diagnostic'},
      'entities': registry,
    },
    'config/device_registry/list' => devices,
    'config/area_registry/list' => areas,
    _ => null,
  };
}

class FakeHomeAssistantSocket extends ScriptedWsSocket {
  final FakeHomeAssistant _ha;
  int? _watching;
  FakeHomeAssistantSocket(this._ha);

  void event(Map<String, dynamic> event) =>
      send(jsonEncode({'id': _watching, 'type': 'event', 'event': event}));

  @override
  void add(String frame) {
    super.add(frame);
    final m = jsonDecode(frame) as Map<String, dynamic>;
    final type = m['type'];
    if (type == 'auth') {
      final ok = m['access_token'] == _ha.token;
      send(jsonEncode({'type': ok ? 'auth_ok' : 'auth_invalid'}));
      return;
    }
    final refusal = _ha.refusals[type];
    if (type == 'call_service') _ha.calls.add(m);
    send(
      jsonEncode({
        'id': m['id'],
        'type': 'result',
        'success': refusal == null,
        if (refusal == null) 'result': _ha._answer(m) else 'error': refusal,
      }),
    );
    if (type == 'subscribe_entities' && refusal == null) {
      _watching = m['id'] as int;
      event({
        'a': {
          for (final id in m['entity_ids'] as List)
            if (_ha.states[id] case (final state, final attributes)?)
              id: {'s': state, 'a': attributes},
        },
      });
    }
  }
}
