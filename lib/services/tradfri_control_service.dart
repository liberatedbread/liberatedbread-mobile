// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The IKEA TRÅDFRI gateway: CoAP inside DTLS with a pre-shared key. The
// session, its retransmissions and what the objects mean are Rust's
// (`protocol::tradfri`); the UDP socket and the clock are here.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart'
    show AnyhowException;

import '../core/network_overrides.dart';
import '../src/rust/api/lan_crypto_api.dart';
import 'datagram_bind.dart';
import 'lan_session.dart';

/// The transport a TRÅDFRI action resolves to: its handler's name.
const kTradfriTransport = 'tradfri_coap';

/// What an enrolment leaves in the credential store.
abstract final class TradfriCredentials {
  static const identity = 'tradfri_identity';
  static const key = 'tradfri_psk';

  static bool enrolled(Map<String, String> held) =>
      const [identity, key].every((name) => (held[name] ?? '').isNotEmpty);
}

/// One scene of a group, which need not have a name.
typedef TradfriScene = ({int id, String? name});

/// What the screen asks of a gateway.
abstract class TradfriGateway {
  /// Trade the code printed under the gateway for a key of this app's own.
  /// The credentials to store; the code itself is not kept.
  Future<Map<String, String>> enrol(String host, String securityCode);

  /// Everything the gateway has, devices first.
  Future<List<TradfriItemDto>> items(
    String host,
    Map<String, String> credentials,
  );

  /// The scenes of one group.
  Future<List<TradfriScene>> scenes(
    String host,
    Map<String, String> credentials,
    int groupId,
  );

  /// Send one of the spec's writes to one device or group.
  Future<void> send(
    String host,
    Map<String, String> credentials, {
    required String specYaml,
    required String commandName,
    required int id,
    required Map<String, String> values,
  });

  /// Open the gateway for new remotes and sensors, or restart it: the spec's
  /// own commands, and the codec refuses any other.
  ///
  /// [endsSession] is for the one that takes the gateway away with it: no
  /// answer to that is not a failure.
  Future<void> gatewayAction(
    String host,
    Map<String, String> credentials, {
    required String specYaml,
    required String commandName,
    Map<String, String> values,
    bool endsSession,
  });

  Future<void> close();
}

class TradfriClient implements TradfriGateway {
  /// Overrides the gateway's own port in tests.
  final int? port;

  /// How long one answer may take, retransmissions and all.
  final Duration timeout;
  _GatewayLink? _link;
  Future<void> _turn = Future<void>.value();
  bool _closed = false;

  TradfriClient({this.port, this.timeout = const Duration(seconds: 15)});

  /// One request at a time, which is what the session holds.
  Future<T> _inTurn<T>(Future<T> Function() act) {
    final result = _turn.then((_) => act());
    _turn = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<Map<String, String>> enrol(String host, String securityCode) =>
      _inTurn(() async {
        final code = securityCode.trim();
        if (code.length != tradfriSecurityCodeLength()) {
          throw LanSessionKeyException(
            'The security code has ${tradfriSecurityCodeLength()} characters. '
            'It is on the label under the gateway.',
          );
        }
        final link = await _GatewayLink.open(
          host,
          port ?? tradfriDefaultPort(),
          identity: tradfriBootstrapIdentity(),
          key: code,
          timeout: timeout,
          refused: const LanSessionKeyException(
            'The gateway did not accept that code. Check it against the label '
            'under the gateway; upper and lower case matter.',
          ),
        );
        try {
          final identity = tradfriNewIdentity();
          final reply = await link.ask(tradfriEnrolRequest(identity: identity));
          if (!reply.success) {
            throw LanSessionException(
              'The gateway would not give this app a key '
              '(CoAP ${reply.code}).',
            );
          }
          return {
            TradfriCredentials.identity: identity,
            TradfriCredentials.key: tradfriReadEnrolment(
              payload: reply.payload,
            ),
          };
        } on AnyhowException {
          throw const LanSessionException(
            'The gateway answered without a key this app can use.',
          );
        } finally {
          link.close();
        }
      });

  Future<_GatewayLink> _open(String host, Map<String, String> held) async {
    final current = _link;
    if (current != null && current.isOpen) return current;
    if (!TradfriCredentials.enrolled(held)) {
      throw const LanSessionKeyException('Pair with the gateway first.');
    }
    final link = await _GatewayLink.open(
      host,
      port ?? tradfriDefaultPort(),
      identity: held[TradfriCredentials.identity]!,
      key: held[TradfriCredentials.key]!,
      timeout: timeout,
      refused: const LanSessionKeyException(
        'The gateway no longer accepts this app. It forgets apps it has not '
        'heard from for some weeks, and all of them after a reset: pair '
        'again.',
      ),
    );
    if (_closed) {
      link.close();
      throw StateError('TradfriClient is closed');
    }
    return _link = link;
  }

  /// Ask once more on a new session when the old one had quietly gone. Only
  /// for reads: a write is never sent twice.
  Future<TradfriReplyDto> _read(
    String host,
    Map<String, String> held,
    TradfriRequestDto request,
  ) => _inTurn(() async {
    final reused = _link?.isOpen ?? false;
    final link = await _open(host, held);
    try {
      return await link.ask(request);
    } on LanSessionException {
      if (!reused || _closed) rethrow;
      return (await _open(host, held)).ask(request);
    }
  });

  @override
  /// Each read takes its own turn, so a blind's Stop pressed in the middle
  /// waits for one of them and not for the whole list.
  Future<List<TradfriItemDto>> items(
    String host,
    Map<String, String> held,
  ) async {
    final found = <TradfriItemDto>[];
    for (final groups in const [false, true]) {
      final list = await _read(host, held, tradfriListRequest(groups: groups));
      final List<int> ids;
      try {
        if (!list.success) throw AnyhowException(list.code);
        ids = tradfriReadIds(payload: list.payload);
      } on AnyhowException {
        throw const LanSessionException(
          'The gateway answered with something this app cannot read.',
        );
      }
      for (final id in ids) {
        final reply = await _read(
          host,
          held,
          tradfriReadRequest(groups: groups, id: id),
        );
        // Removed since it was listed.
        if (!reply.success) continue;
        try {
          found.add(
            tradfriReadItem(payload: reply.payload, id: id, group: groups),
          );
        } on AnyhowException {
          // One object that does not read costs its own card.
        }
      }
    }
    return found;
  }

  /// More than a room needs: each is a request of its own, on a session that
  /// takes one at a time.
  static const _maxScenes = 30;

  @override
  Future<List<TradfriScene>> scenes(
    String host,
    Map<String, String> held,
    int groupId,
  ) async {
    final list = await _read(
      host,
      held,
      tradfriListScenesRequest(groupId: groupId),
    );
    final found = <TradfriScene>[];
    if (!list.success) return found;
    try {
      for (final id in tradfriReadIds(payload: list.payload).take(_maxScenes)) {
        final reply = await _read(
          host,
          held,
          tradfriReadSceneRequest(groupId: groupId, sceneId: id),
        );
        // Removed since it was listed.
        if (!reply.success) continue;
        String? name;
        try {
          name = tradfriReadSceneName(payload: reply.payload);
        } on AnyhowException {
          // It is there to recall all the same.
        }
        found.add((id: id, name: name));
      }
    } on AnyhowException {
      // No list of ids: no scenes.
    }
    return found;
  }

  @override
  Future<void> send(
    String host,
    Map<String, String> held, {
    required String specYaml,
    required String commandName,
    required int id,
    required Map<String, String> values,
  }) => _inTurn(() async {
    final request = await _rendered(
      () => tradfriRenderControl(
        specYaml: specYaml,
        commandName: commandName,
        id: id,
        values: values,
      ),
    );
    _checkTaken(await (await _open(host, held)).ask(request));
  });

  @override
  Future<void> gatewayAction(
    String host,
    Map<String, String> held, {
    required String specYaml,
    required String commandName,
    Map<String, String> values = const {},
    bool endsSession = false,
  }) => _inTurn(() async {
    final request = await _rendered(
      () => tradfriRenderGatewayAction(
        specYaml: specYaml,
        commandName: commandName,
        values: values,
      ),
    );
    // On a new session, or silence could as well be an old one that had died.
    if (endsSession) _drop();
    final link = await _open(host, held);
    if (!endsSession) return _checkTaken(await link.ask(request));
    final TradfriReplyDto reply;
    try {
      reply = await link.ask(request);
    } on LanSessionException {
      return;
    } finally {
      _drop();
    }
    _checkTaken(reply);
  });

  static Future<TradfriRequestDto> _rendered(
    Future<TradfriRequestDto> Function() render,
  ) async {
    try {
      return await render();
    } on AnyhowException catch (e) {
      throw LanSessionException('Not sent: ${e.message}');
    }
  }

  static void _checkTaken(TradfriReplyDto reply) {
    if (reply.success) return;
    throw LanSessionException(
      'The gateway refused that '
      '(CoAP ${reply.code.isEmpty ? 'reset' : reply.code}).',
    );
  }

  void _drop() {
    _link?.close();
    _link = null;
  }

  @override
  Future<void> close() async {
    _closed = true;
    _drop();
  }
}

/// One DTLS session over one socket.
class _GatewayLink {
  final RawDatagramSocket _socket;
  final InternetAddress _address;
  final int _port;
  final TradfriSession _session;
  final Duration _timeout;
  final LanSessionException _refused;
  late final StreamSubscription<RawSocketEvent> _events;
  Timer? _wake;
  Completer<void>? _change;
  bool _heard = false;
  bool _connected = false;
  bool _everConnected = false;
  bool _over = false;
  LanSessionException? _failure;
  TradfriReplyDto? _reply;

  _GatewayLink._(
    this._socket,
    this._address,
    this._port,
    this._session,
    this._timeout,
    this._refused,
  ) {
    _events = _socket.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        for (var d = _socket.receive(); d != null; d = _socket.receive()) {
          if (_over) return;
          if (d.address != _address || d.port != _port) continue;
          _heard = true;
          _take(_session.receive(datagram: d.data));
        }
      },
      onError: (Object e) => _finish(lanSessionFailure(e, _address.address)),
      onDone: _finish,
    );
  }

  static Future<_GatewayLink> open(
    String host,
    int port, {
    required String identity,
    required String key,
    required Duration timeout,
    required LanSessionException refused,
  }) async {
    final _GatewayLink link;
    try {
      final address =
          InternetAddress.tryParse(host) ??
          (await lookUpHost(host, type: InternetAddressType.IPv4)).first;
      final session = TradfriSession.open(identity: identity, key: key);
      final socket = await bindDatagramSocket(
        address.type == InternetAddressType.IPv6
            ? InternetAddress.anyIPv6
            : InternetAddress.anyIPv4,
        0,
      );
      link = _GatewayLink._(socket, address, port, session, timeout, refused);
    } catch (e) {
      throw lanSessionFailure(e, host);
    }
    try {
      link._take(link._session.tick());
      await link._until(() => link._connected);
    } catch (_) {
      link.close();
      rethrow;
    }
    return link;
  }

  bool get isOpen => !_over;

  void _take(TradfriStepDto step) {
    for (final datagram in step.datagrams) {
      _socket.send(datagram, _address, _port);
    }
    _connected = step.connected;
    _reply = step.reply ?? _reply;
    if (step.closed || step.failure != null) {
      _finish();
      return;
    }
    _wake?.cancel();
    _wake = Timer(
      Duration(milliseconds: min(step.wakeAfterMs, 60000)),
      () => _take(_session.tick()),
    );
    _notify();
  }

  void _notify() {
    final waiting = _change;
    _change = null;
    waiting?.complete();
  }

  /// Why the session is over, when nothing said so. A gateway that began a
  /// handshake and did not finish it does not know the identity or the key;
  /// some say so in an alert and some fall silent.
  LanSessionException get _unexplained {
    if (_everConnected) {
      return const LanSessionException(
        'The gateway closed the connection. Try again.',
      );
    }
    return _heard
        ? _refused
        : const LanSessionUnreachable('The gateway did not answer.');
  }

  Future<void> _until(bool Function() happened) async {
    final deadline = DateTime.now().add(_timeout);
    while (!happened()) {
      if (_over) throw _failure ?? _unexplained;
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) {
        _finish(
          _everConnected
              ? const LanSessionUnreachable('The gateway did not answer.')
              : null,
        );
        continue;
      }
      try {
        await (_change ??= Completer<void>()).future.timeout(left);
      } on TimeoutException {
        // The loop says so.
      }
    }
    _everConnected = true;
  }

  Future<TradfriReplyDto> ask(TradfriRequestDto request) async {
    _reply = null;
    try {
      if (!_over) _take(_session.request(request: request));
    } on AnyhowException catch (e) {
      throw LanSessionException('Not sent: ${e.message}');
    }
    await _until(() => _reply != null);
    return _reply!;
  }

  void _finish([LanSessionException? why]) {
    if (_over) return;
    _over = true;
    _failure = why;
    _wake?.cancel();
    unawaited(_events.cancel());
    _socket.close();
    _session.dispose();
    _notify();
  }

  /// End the session, telling the gateway so it can free its slot.
  void close() {
    if (_over) return;
    for (final datagram in _session.close().datagrams) {
      _socket.send(datagram, _address, _port);
    }
    _finish();
  }
}
