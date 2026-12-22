// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../core/error_text.dart';
import '../core/hex.dart';
import '../core/log.dart';
import '../src/rust/api/casambi_api.dart' as rust;
import 'ble_service.dart';
import 'ble_service_layer.dart';
import 'casambi_network_store.dart';

export '../src/rust/api/casambi_api.dart'
    show CasambiAgreementDto, CasambiHelloDto, CasambiPacketDto;

/// The crypto and framing of a Casambi session, which all live in Rust
/// (`protocol::casambi`). An interface so the session layer can be tested
/// against a node that is not a P-256 key.
abstract interface class CasambiCodec {
  rust.CasambiHelloDto readHello(List<int> bytes);
  Future<rust.CasambiAgreementDto> agree(List<int> nodePacket);
  Uint8List signIn({
    required bool evolution,
    required CasambiNetwork network,
    required List<int> nonce,
    required List<int> transportKey,
  });
  void checkAccess({
    required List<int> payload,
    required CasambiNetwork network,
    required rust.CasambiAgreementDto agreement,
  });
  rust.CasambiPacketDto open({
    required List<int> transportKey,
    required List<int> nonce,
    required int lastCounter,
    required List<int> frame,
  });
  Uint8List seal({
    required bool evolution,
    required List<int> key,
    required List<int> nonce,
    required int counter,
    required int origin,
    required CasambiTarget target,
    required List<int> body,
  });
}

class RustCasambiCodec implements CasambiCodec {
  const RustCasambiCodec();

  @override
  rust.CasambiHelloDto readHello(List<int> bytes) =>
      rust.casambiReadHello(bytes: bytes);

  @override
  Future<rust.CasambiAgreementDto> agree(List<int> nodePacket) =>
      rust.casambiAgree(nodePacket: nodePacket);

  @override
  Uint8List signIn({
    required bool evolution,
    required CasambiNetwork network,
    required List<int> nonce,
    required List<int> transportKey,
  }) => rust.casambiSignIn(
    evolution: evolution,
    networkKey: network.keyBytes,
    keyId: network.keyId,
    nonce: nonce,
    transportKey: transportKey,
  );

  @override
  void checkAccess({
    required List<int> payload,
    required CasambiNetwork network,
    required rust.CasambiAgreementDto agreement,
  }) => rust.casambiCheckAccess(
    payload: payload,
    networkKey: network.keyBytes,
    clientPublic: agreement.clientPublic,
    transportKey: agreement.transportKey,
  );

  @override
  rust.CasambiPacketDto open({
    required List<int> transportKey,
    required List<int> nonce,
    required int lastCounter,
    required List<int> frame,
  }) => rust.casambiOpen(
    transportKey: transportKey,
    nonce: nonce,
    lastCounter: lastCounter,
    frame: frame,
  );

  @override
  Uint8List seal({
    required bool evolution,
    required List<int> key,
    required List<int> nonce,
    required int counter,
    required int origin,
    required CasambiTarget target,
    required List<int> body,
  }) => rust.casambiSeal(
    evolution: evolution,
    key: key,
    nonce: nonce,
    counter: counter,
    origin: origin,
    targetKind: target.kind,
    targetId: target.id,
    body: body,
  );
}

/// A Casambi network could not be talked to.
class CasambiSessionException implements UserFacingException {
  @override
  final String message;

  const CasambiSessionException(this.message);

  @override
  String toString() => message;
}

/// The [BleService] the app uses, with the Casambi session underneath the
/// Casambi service.
///
/// Rust gives the two Casambi specs commands whose bytes are an operation
/// ("level 128") and nothing else. A node hears that only signed or
/// encrypted for this connection, numbered, and addressed to a light, a group
/// or everything; none of which a stateless encoder has. So a write to the
/// session characteristic is sealed here, opening the session first if this
/// link has none, and the light card, a group run and everything else above
/// drive the network as they would any light.
///
/// [networkOf] supplies the key, [targetOf] what the user has picked to
/// control. Every other characteristic and device passes straight through.
class CasambiBleService extends BleServiceLayer {
  final CasambiCodec codec;
  final Future<CasambiNetwork?> Function(String deviceId) networkOf;
  final CasambiTarget Function(String deviceId) targetOf;

  /// How long one step of the handshake may take.
  final Duration timeout;

  /// The least time between two operations (the Evolution spec's
  /// `minimum_state_flush_interval_ms`).
  final Duration gap;

  final _links = <String, _CasambiLink>{};

  CasambiBleService(
    super.inner, {
    required this.networkOf,
    required this.targetOf,
    this.codec = const RustCasambiCodec(),
    this.timeout = const Duration(seconds: 8),
    this.gap = const Duration(milliseconds: 125),
  });

  /// Held here as well as in Rust so that no other device's traffic needs a
  /// call across. A test holds the two together.
  static const serviceUuid = '0000fe4d-0000-1000-8000-00805f9b34fb';
  static const sessionUuid = 'c9ffde48-ca5a-0001-ab83-8f519b482f77';

  // The service is a SIG-assigned number, which folds to its short form.
  static final _service = normalizeUuid(serviceUuid);
  static final _session = normalizeUuid(sessionUuid);

  static bool _isSession(String service, String char) =>
      normalizeUuid(char) == _session && normalizeUuid(service) == _service;

  _CasambiLink _link(String deviceId) =>
      _links.putIfAbsent(deviceId, () => _CasambiLink(this, deviceId));

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  ) => _isSession(serviceUuid, charUuid)
      ? _link(deviceId).send(value, targetOf(deviceId))
      : super.writeCharacteristic(deviceId, serviceUuid, charUuid, value);

  @override
  Future<void> writeCharacteristicPackets(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<List<int>> packets, {
    void Function()? onPacketWritten,
  }) async {
    if (!_isSession(serviceUuid, charUuid)) {
      return super.writeCharacteristicPackets(
        deviceId,
        serviceUuid,
        charUuid,
        packets,
        onPacketWritten: onPacketWritten,
      );
    }
    for (final packet in packets) {
      await _link(deviceId).send(packet, targetOf(deviceId));
      onPacketWritten?.call();
    }
  }

  /// Silent on the session characteristic. Subscribing is a step of the
  /// handshake (an Evolution node offers its key when it happens, and ends
  /// the session when it is undone), so it is the session's to do, and what
  /// arrives is not readable without the session anyway.
  @override
  Stream<List<int>> subscribeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  ) => _isSession(serviceUuid, charUuid)
      ? Stream.multi((_) {})
      : super.subscribeCharacteristic(deviceId, serviceUuid, charUuid);
}

/// One connection's session: the agreed values, the counters, and the queue
/// that keeps operations in order.
class _CasambiLink {
  final CasambiBleService layer;
  final String deviceId;

  _CasambiLink(this.layer, this.deviceId);

  ({bool evolution, List<int> key, List<int> nonce, CasambiNetwork network})?
  _session;
  var _counter = 0;
  var _origin = 0;
  DateTime? _lastWrite;
  Future<void> _queue = Future.value();

  StreamSubscription<List<int>>? _raw;
  StreamSubscription<BleConnectionState>? _state;
  final _inbox = Queue<List<int>>();
  Completer<void>? _arrived;

  BleService get _ble => layer.inner;

  /// Seal and write one operation, after the session is open, one at a time.
  Future<void> send(List<int> body, CasambiTarget target) {
    final done = _queue.catchError((Object _) {}).then((_) async {
      final network = await layer.networkOf(deviceId);
      if (network == null) {
        throw const CasambiSessionException(
          'These lights only listen to someone who has their network\'s key. '
          'Sign in to the network first.',
        );
      }
      // Signed in again since: the old session is under the old key.
      if (_session?.network.key != network.key) await _open(network);
      final session = _session;
      if (session == null) {
        throw const CasambiSessionException('The light disconnected.');
      }
      _origin = _origin % 255 + 1;
      final Uint8List frame;
      try {
        frame = layer.codec.seal(
          evolution: session.evolution,
          key: session.key,
          nonce: session.nonce,
          counter: _counter + 1,
          origin: _origin,
          target: target,
          body: body,
        );
      } catch (e) {
        Log.ble.warning('refused a Casambi operation for $deviceId: $e');
        throw CasambiSessionException(
          target.kind == CasambiTargetKind.scene
              ? 'A scene only takes on, off and brightness. Pick a light or '
                    'a group to change its colour.'
              : 'That is not something a Casambi network takes.',
        );
      }
      final last = _lastWrite;
      if (last != null) {
        final waited = DateTime.now().difference(last);
        if (waited < layer.gap) await Future<void>.delayed(layer.gap - waited);
      }
      await _write(frame);
    });
    _queue = done;
    return done;
  }

  Future<void> _write(List<int> frame) async {
    // Spent whether or not the write lands: a number is never used twice.
    _counter++;
    _lastWrite = DateTime.now();
    await _put(frame);
  }

  Future<void> _put(List<int> bytes) => _ble
      .writeCharacteristic(
        deviceId,
        CasambiBleService.serviceUuid,
        CasambiBleService.sessionUuid,
        bytes,
      )
      .timeout(layer.timeout);

  Future<void> _open(CasambiNetwork network) async {
    _reset();
    final codec = layer.codec;
    const service = CasambiBleService.serviceUuid;
    const char = CasambiBleService.sessionUuid;
    try {
      _state = _ble.connectionState(deviceId).listen((state) {
        if (state == BleConnectionState.disconnected) _reset();
      });
      // The greeting before the subscription: subscribing is what makes an
      // Evolution node offer its key.
      final greeting = await _ble
          .readCharacteristic(deviceId, service, char)
          .timeout(layer.timeout);
      final rust.CasambiHelloDto hello;
      try {
        hello = codec.readHello(greeting);
      } catch (e) {
        Log.ble.warning('Casambi greeting from $deviceId refused: $e');
        throw const CasambiSessionException(
          'This light does not speak a version of Casambi this app knows '
          '(network protocols 5 to 11).',
        );
      }
      final notifications = _ble.subscribeCharacteristic(
        deviceId,
        service,
        char,
      );
      _raw = notifications.listen(
        _onNotification,
        onError: (Object e) {
          Log.ble.debug('Casambi notifications on $deviceId failed: $e');
        },
      );
      if (notifications is BleReadyNotificationStream) {
        await notifications.ready.timeout(layer.timeout);
      }

      if (!hello.evolution) {
        await _write(
          codec.signIn(
            evolution: false,
            network: network,
            nonce: hello.nonce,
            transportKey: const [],
          ),
        );
        _session = (
          evolution: false,
          key: network.keyBytes,
          nonce: hello.nonce,
          network: network,
        );
        // Nothing more is read: a Classic node reports light state in the
        // clear, which only a fixture's definition can decode.
        _stopListening();
        return;
      }

      final offer = await _take((packet) => packet.firstOrNull == 2);
      final agreement = await codec.agree(offer);
      await _put(agreement.reply);
      await _take((packet) => packet.length == 1 && packet.single == 3);
      await _write(
        codec.signIn(
          evolution: true,
          network: network,
          nonce: hello.nonce,
          transportKey: agreement.transportKey,
        ),
      );
      // The first packet that opens and is an answer to the sign-in. Light
      // state can arrive around it.
      var lastCounter = 0;
      late List<int> answer;
      await _take((packet) {
        try {
          final opened = codec.open(
            transportKey: agreement.transportKey,
            nonce: hello.nonce,
            lastCounter: lastCounter,
            frame: packet,
          );
          lastCounter = opened.counter;
          answer = opened.payload;
          return answer.firstOrNull == 5;
        } catch (e) {
          Log.ble.debug('dropped a Casambi packet from $deviceId: $e');
          return false;
        }
      });
      codec.checkAccess(
        payload: answer,
        network: network,
        agreement: agreement,
      );
      _session = (
        evolution: true,
        key: agreement.transportKey,
        nonce: hello.nonce,
        network: network,
      );
      _stopListening();
      Log.ble.info('Casambi session open on $deviceId');
    } catch (e) {
      _reset();
      if (e is TimeoutException) {
        throw const CasambiSessionException(
          'The light stopped answering while the session was being opened. '
          'Another phone may be connected to it.',
        );
      }
      if (e is CasambiSessionException) rethrow;
      Log.ble.warning('Casambi session on $deviceId failed: $e');
      throw CasambiSessionException(
        friendlyErrorText(
          e,
          fallback:
              'The light did not accept this network\'s key. Sign in to the '
              'network again, then reconnect.',
        ),
      );
    }
  }

  void _onNotification(List<int> packet) {
    _inbox.add(packet);
    final arrived = _arrived;
    _arrived = null;
    arrived?.complete();
  }

  /// The next notification [wanted] accepts; the others are dropped.
  Future<List<int>> _take(bool Function(List<int>) wanted) async {
    final deadline = DateTime.now().add(layer.timeout);
    while (true) {
      while (_inbox.isNotEmpty) {
        final packet = _inbox.removeFirst();
        if (wanted(packet)) return packet;
      }
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) throw TimeoutException('no answer');
      await (_arrived = Completer<void>()).future.timeout(left);
    }
  }

  /// Stop collecting. The subscription itself stays: an Evolution node ends
  /// the session when its client unsubscribes.
  void _stopListening() {
    _inbox.clear();
    _raw?.onData((_) {});
  }

  /// Forget the session: the link it was agreed on is gone, or never came up.
  void _reset() {
    _session = null;
    _counter = 0;
    _lastWrite = null;
    _inbox.clear();
    unawaited(_raw?.cancel());
    _raw = null;
    unawaited(_state?.cancel());
    _state = null;
  }
}
