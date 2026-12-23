// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/error_text.dart';
import '../core/local_network.dart';
import '../core/log.dart';
import '../core/network_overrides.dart';
import 'spec_codec.dart';
import 'tls_trust.dart';

/// One MQTT 3.1.1 session over a socket the caller opened.
///
/// The device-blind half of talking to an appliance's own broker: open,
/// authenticate, subscribe, publish, keep alive, hand back what arrives. Every
/// byte is framed by the Rust codec (`protocol::mqtt`) and every device fact —
/// which port, which credentials, which topics, what a payload means — belongs
/// to the caller, read from the spec.
///
/// Written for the Roomba and generalised for the other MQTT devices in the
/// catalogue. [RoombaMqttClient] is its first consumer and still owns the
/// Roomba's own vocabulary; a spec-driven device uses this directly.

/// A duplex byte stream to a broker, abstracted so tests answer from canned
/// bytes instead of a socket — the seam `KasaExchange` gives the TCP-JSON
/// transport, one transport up.
typedef MqttConnect =
    Future<MqttSocket> Function(String host, int port, Duration timeout);

/// The half of a socket this transport uses. Narrow on purpose: a fake that
/// implements three members is a fake worth writing.
abstract class MqttSocket {
  Stream<Uint8List> get incoming;
  void add(List<int> bytes);
  Future<void> close();
}

/// One PUBLISH the broker sent us.
class MqttMessage {
  final String topic;
  final Uint8List bytes;
  const MqttMessage(this.topic, this.bytes);

  /// [bytes] as the text they are on most devices.
  String get payload => utf8.decode(bytes, allowMalformed: true);
}

/// The broker could not be reached, or hung up.
class MqttConnectionException implements UserFacingException {
  @override
  final String message;

  /// True when the failure was a TLS handshake. Worth distinguishing because
  /// on some appliances it means a cipher gap no amount of retrying fixes,
  /// and the caller is the only one who knows whether that applies to its
  /// device.
  final bool handshakeFailed;

  /// True when the socket opened and the broker then never sent CONNACK.
  ///
  /// Flagged rather than left to the message text because what it MEANS is
  /// device-specific — on a Roomba it is almost always the iRobot app holding
  /// the one local client slot — and a caller that wants to say so should not
  /// have to string-match this class's wording.
  final bool ackTimedOut;

  /// True when the handshake failed because the device presented a
  /// certificate different from the one pinned for it — refused by THIS
  /// app's policy, not by the network. A [handshakeFailed] the caller must
  /// not read as a cipher gap: nothing about retrying, rescanning or the
  /// device's firmware will change the answer, and the one recovery is to
  /// forget the device and pair it again.
  final bool certificateChanged;

  const MqttConnectionException(
    this.message, {
    this.handshakeFailed = false,
    this.ackTimedOut = false,
    this.certificateChanged = false,
  });

  @override
  String toString() => message;
}

/// The broker refused a SUBSCRIBE filter (SUBACK return code 0x80).
///
/// Its own type so a device that does not depend on subscriptions can tell
/// it apart from a lost connection: a Roomba pushes its state to any logged-in
/// client whether it subscribed or not, so on that robot a refusal is a log
/// line, not a reason to tell the user no readings will come.
class MqttSubscriptionRefusedException extends MqttConnectionException {
  const MqttSubscriptionRefusedException()
    : super(
        'The device refused the subscription, so it will send no readings.',
      );
}

/// The socket never opened, perhaps because of iOS: see [LocalNetworkDenial].
class MqttLocalNetworkDeniedException extends MqttConnectionException
    implements LocalNetworkDenial {
  const MqttLocalNetworkDeniedException() : super(localNetworkDeniedMessage);
}

/// The broker answered CONNACK with a refusal.
///
/// The code IS the diagnosis, and callers translate it: a device knows what
/// its own broker means by 4 or 5 far better than this layer does.
class MqttRefusedException implements UserFacingException {
  final int code;
  const MqttRefusedException(this.code);

  @override
  String get message => switch (code) {
    1 => 'The device rejected the MQTT protocol version.',
    2 => 'The device rejected this client id.',
    3 => 'The device\'s broker is not available right now.',
    4 => 'The device rejected the username or password.',
    5 => 'The device refused this client.',
    _ => 'The device refused the connection (MQTT code $code).',
  };

  @override
  String toString() => message;
}

/// What a refused pin reads as, one sentence, device-neutral. The Roomba
/// connector puts its own words on the same event because it knows what a
/// changed certificate on a robot usually is (a factory reset that also
/// minted a new password).
const mqttCertificateChangedMessage =
    'This device is presenting a different security certificate than it did '
    'before. If you reset it or updated its firmware, remove it from Saved '
    'devices and add it again. If you did not, something else may be '
    'answering at its address.';

/// What an UNREADABLE pin reads as. Not a changed certificate: the store the
/// pin lives in could not be read — a keychain still locked after a cold
/// start — so the policy refused rather than trust on first contact and
/// overwrite a pin it could not see. Sending the user to remove and re-add
/// the device for this erases a correct pin, and on a Roomba a password.
const mqttPinUnreadableMessage =
    'The saved security fingerprint for this device could not be read, so '
    'the app would not guess. Unlock the phone (or reopen the app) and try '
    'again — there is nothing wrong with the device.';

/// What a chain the platform cannot verify reads as, for a profile that asks
/// for standard validation. Nothing was pinned and nothing changed.
const mqttUntrustedChainMessage =
    "This device's security certificate could not be verified. Nothing "
    'about it has changed — it simply is not signed by an authority this '
    'phone trusts. Check that you are on the same network as the device, '
    'with no proxy or sign-in page in between.';

/// Open the TLS socket to an appliance's broker — the ONE place it happens.
///
/// [trust] decides the certificate for [identity] when both are given: the
/// stored pin is loaded first (`prepare`, so the synchronous callback has it
/// in hand), then `onBadCertificate` is the policy's evaluator. Without a
/// trust store the socket accepts any certificate, which is what every
/// caller here did before and what a spec declaring `verification: none`
/// still asks for. Throws `dart:io`'s exceptions untranslated: each public
/// connector puts its own device's words on them.
Future<MqttSocket> openMqttTlsSocket(
  String host,
  int port,
  Duration timeout, {
  TlsTrust? trust,
  String? identity,
  TlsPolicy policy = TlsPolicy.trustOnFirstUse,
}) async {
  bool Function(X509Certificate) onBadCertificate = (_) => true;
  if (trust != null && identity != null) {
    await trust.prepare(identity);
    final evaluate = trust.evaluator(
      identity: identity,
      policy: policy,
      fallback: (_, _, _) => true,
    );
    onBadCertificate = (cert) => evaluate(cert, host, port);
  }
  // Ownership transfers to the adapter, which the session closes.
  // ignore: close_sinks
  final socket = await connectSecureSocket(
    host,
    port,
    timeout: timeout,
    onBadCertificate: onBadCertificate,
  );
  return SocketAdapter(socket);
}

/// The default connector: TLS, accepting a self-signed certificate.
///
/// A LAN appliance's certificate is self-signed with no chain to anything, so
/// validating it is not a thing that can succeed. Callers whose spec asks for
/// more than that use [pinnedTlsConnect]; callers that must not accept it at
/// all pass their own connector.
Future<MqttSocket> tlsConnect(String host, int port, Duration timeout) =>
    _translated(
      host,
      port,
      timeout,
      () => openMqttTlsSocket(host, port, timeout),
    );

/// A TLS connector that pins the broker's certificate on first sight under
/// [identity] and refuses a different one after — the spec's
/// `trust_on_first_use`, on the MQTT transport.
///
/// [identity] is what the CALLER considers stable (a Roomba's BLID, never
/// its IP: see [identityFor]). A refused pin surfaces as an
/// [MqttConnectionException] with `certificateChanged` set, so the layer
/// above can say the one sentence that names the recovery rather than
/// reporting a device that is switched off.
MqttConnect pinnedTlsConnect(
  TlsTrust trust, {
  required String identity,
  TlsPolicy policy = TlsPolicy.trustOnFirstUse,
}) =>
    (host, port, timeout) => _translated(
      host,
      port,
      timeout,
      () => openMqttTlsSocket(
        host,
        port,
        timeout,
        trust: trust,
        identity: identity,
        policy: policy,
      ),
      trust: trust,
    );

/// Run [open] and turn what `dart:io` throws into this transport's words.
Future<MqttSocket> _translated(
  String host,
  int port,
  Duration timeout,
  Future<MqttSocket> Function() open, {
  TlsTrust? trust,
}) async {
  // Whatever this handshake refuses, it records; whatever the last one
  // refused must not be read as this one's reason.
  trust?.clearRefusal(host);
  try {
    return await open();
  } on HandshakeException catch (e) {
    // `onBadCertificate` returns a bool and the exception carries no reason,
    // so a pin the policy refused arrives looking exactly like a cipher gap.
    // The policy remembers, and is asked first.
    // The REASON, not the bool. A pin the store could not read is refused
    // too, and from here it looks exactly like a changed certificate. The
    // HTTP path moved to refusalReason on this branch; this one did not, so
    // a locked keychain told the user to remove the device and add it again
    // — a factory-reset instruction for a transient storage failure, which,
    // followed, erases a correct pin.
    switch (trust?.refusalReason(host)) {
      case TlsRefusal.certificateChanged:
        throw const MqttConnectionException(
          mqttCertificateChangedMessage,
          handshakeFailed: true,
          certificateChanged: true,
        );
      case TlsRefusal.pinUnreadable:
        throw const MqttConnectionException(
          mqttPinUnreadableMessage,
          handshakeFailed: true,
        );
      case TlsRefusal.unverifiableChain:
        throw const MqttConnectionException(
          mqttUntrustedChainMessage,
          handshakeFailed: true,
        );
      case null:
        break;
    }
    throw MqttConnectionException(
      'The TLS handshake with $host:$port failed ($e).',
      handshakeFailed: true,
    );
  } on SocketException catch (e) {
    if (localNetworkDeniedText(e, host: host) != null) {
      throw const MqttLocalNetworkDeniedException();
    }
    throw MqttConnectionException('Could not reach $host:$port — ${e.message}');
  } on TimeoutException {
    throw MqttConnectionException(
      '$host:$port did not answer within ${timeout.inSeconds}s.',
    );
  }
}

/// The plain-TCP connector, for a broker that offers no TLS at all — a Dyson
/// purifier's is on port 1883 in the clear.
Future<MqttSocket> plainConnect(String host, int port, Duration timeout) async {
  try {
    // ignore: close_sinks
    final socket = await Socket.connect(host, port, timeout: timeout);
    return SocketAdapter(socket);
  } on SocketException catch (e) {
    if (localNetworkDeniedText(e, host: host) != null) {
      throw const MqttLocalNetworkDeniedException();
    }
    throw MqttConnectionException('Could not reach $host:$port — ${e.message}');
  } on TimeoutException {
    throw MqttConnectionException(
      '$host:$port did not answer within ${timeout.inSeconds}s.',
    );
  }
}

/// Which connector a broker on [port] needs, when the caller injects none.
///
/// Port 1883 is the IANA plaintext-MQTT port; a broker there speaks no TLS (a
/// Dyson purifier's is plaintext on 1883, and its TLS 8883 is closed), so a
/// [tlsConnect] handshake against it fails before login. Everything else keeps
/// [tlsConnect] — the LAN-appliance default — which preserves the brokers that
/// work today (Roomba and Bambu on 8883).
///
/// Deriving transport security from the port is a CONVENTION, not a spec
/// declaration, which is a small exception to this project's spec-driven rule.
/// The spec-gap — an explicit MQTT transport-security field — is tracked in
/// THINGS_TO_FIX; until it exists, 1883-means-plaintext is the reliable signal.
MqttConnect mqttConnectorFor(int port) =>
    port == 1883 ? plainConnect : tlsConnect;

/// The connector for a broker whose spec declares its transport security
/// (`mqtt.transport_security`), falling back to the port convention
/// ([mqttConnectorFor]) when the spec says nothing. The declaration wins
/// because it is the device's own statement; the port is only a convention.
MqttConnect selectMqttConnector({String? declared, required int port}) =>
    effectiveMqttTransportSecurity(declared: declared, port: port) ==
        'plaintext'
    ? plainConnect
    : tlsConnect;

/// What [selectMqttConnector] will speak to a broker: `plaintext` or `tls`
/// — the declaration when the spec makes one, else the port convention.
/// Null only when neither is known (no declaration, no port).
///
/// One rule for the connector and the spec-pack security floor, so a floor
/// that read only the declaration cannot pass a pack that moves an
/// undeclared TLS broker (Roomba, 8883) to 1883 and gets its password sent
/// in clear. An unknown declared value is treated as TLS, as the connector
/// has always done for any port but 1883.
String? effectiveMqttTransportSecurity({String? declared, int? port}) =>
    switch (declared) {
      'plaintext' || 'tls' => declared,
      _ when port == null => null,
      _ => port == 1883 ? 'plaintext' : 'tls',
    };

/// Adapts a `dart:io` socket to the narrow [MqttSocket] surface.
class SocketAdapter implements MqttSocket {
  final Socket _socket;

  /// How long [close] will wait for the flush before destroying anyway.
  /// Overridable so a test of the deadline does not take two seconds.
  final Duration flushDeadline;

  SocketAdapter(
    this._socket, {
    this.flushDeadline = const Duration(seconds: 2),
  });

  @override
  Stream<Uint8List> get incoming => _socket;

  @override
  void add(List<int> bytes) => _socket.add(bytes);

  @override
  Future<void> close() async {
    try {
      // flush() before destroy(): destroy discards unsent output, and the
      // packet queued right before every close is the DISCONNECT — on a
      // broker that serves one local client at a time, the difference
      // between releasing the slot now and holding it until keepalive
      // expiry locks the owner's own app out.
      //
      // Bounded, because a wedged peer advertising a zero receive window
      // never drains the flush: unbounded, this await sat on connect()'s
      // ack-timeout path (swallowing the exception the caller was owed),
      // on _connectMqtt's stale-session dispose, and on the group runner's
      // finally — a hang in a tidy-up, everywhere the tidy-up runs. The
      // DISCONNECT is best-effort by its own doc; two seconds is more
      // courtesy than a wedged broker has earned.
      await _socket.flush().timeout(flushDeadline);
    } catch (_) {
      // Already gone, or not draining; either way we are done waiting.
    }
    _socket.destroy();
  }
}

/// An open MQTT session.
class MqttSession {
  final SpecCodec _codec;
  final MqttConnect _connect;

  /// A label for the log lines, so two sessions in one app are tellable apart.
  /// Never a credential.
  final String _label;

  static const connectTimeout = Duration(seconds: 10);

  /// The default wait for CONNACK once the socket is up. Separate from the
  /// socket timeout because a device that accepts TCP and then says nothing is
  /// a different problem from one that never accepted.
  static const ackTimeout = Duration(seconds: 8);

  /// This session's CONNACK wait. Overridable because eight seconds is a
  /// guess that suits a LAN appliance and not every broker, and because a
  /// test of the timeout should not take eight seconds to run.
  final Duration ackWait;

  /// Comfortably inside the 60 s keepalive the CONNECT advertises.
  static const pingInterval = Duration(seconds: 25);

  MqttSocket? _socket;
  StreamSubscription<Uint8List>? _subscription;
  Timer? _ping;
  final _buffer = <int>[];

  /// Whether the last PINGREQ is still unanswered. Set when one is written,
  /// cleared by ANY packet from the broker (anything arriving proves the
  /// link, and a busy broker's PUBLISHes may well beat its PINGRESP), and
  /// read by the next tick: a ping unanswered for a whole keepalive period
  /// is the only sign of a half-open link — a phone that walked out of
  /// Wi-Fi range, a robot that lost power without sending FIN — that the OS
  /// will not report for minutes. Until then the writes just buffer,
  /// [isConnected] stays true, and every press "succeeds" into the void.
  bool _pingOutstanding = false;

  /// Bumped every time the session is torn down, so a chunk decode suspended
  /// across an `await` can tell it belongs to a session that has since closed
  /// (or been reopened) and bail before it touches the shared buffer. Without
  /// it, a close() that clears the buffer mid-parse makes the resuming
  /// `removeRange` throw, and a reopen in that window has its fresh buffer
  /// stripped by the stale decode.
  int _generation = 0;

  /// What connect() reports when close() overtook it. A connection failure,
  /// not a refusal: nothing about the credentials was decided.
  static const _closedWhileConnecting = MqttConnectionException(
    'The session was closed while connecting.',
  );

  /// The tail of the chunk-processing chain.
  ///
  /// `Stream.listen` does not await an async callback, so without this two
  /// chunks arriving close together both run [_onBytes] and interleave at its
  /// `await`: each snapshots the buffer, then each removes what IT consumed
  /// from a buffer the other has already trimmed. The second removal runs off
  /// the end.
  ///
  /// The failure is quiet, which is what makes it worth guarding. The
  /// `RangeError` is thrown inside the async callback, and a stream discards
  /// the future its callback returns — so nothing surfaces it, and whatever
  /// that chunk carried is simply never delivered. A device that goes silent,
  /// not one that reports a problem.
  ///
  /// Chaining makes the listener synchronous — it only enqueues — so the
  /// framing state is touched by one chunk at a time.
  Future<void> _pump = Future<void>.value();
  final _messages = StreamController<MqttMessage>.broadcast();
  Completer<void>? _connected;
  var _packetId = 0;

  MqttSession({
    required this._codec,
    MqttConnect? connect,
    this._label = 'mqtt',
    this.ackWait = ackTimeout,
  }) : _connect = connect ?? tlsConnect;

  /// Every PUBLISH the broker has sent since connecting.
  Stream<MqttMessage> get messages => _messages.stream;

  bool get isConnected => _socket != null;

  /// What a hang-up should say. Overridden by a device that knows something
  /// specific — a Roomba serves one client at a time, so a close means it was
  /// taken — and left alone otherwise.
  MqttConnectionException Function()? onHangUp;

  /// Open the session and wait for the broker to accept the credentials.
  ///
  /// Throws [MqttRefusedException] on a CONNACK refusal, which is a different
  /// thing from an unreachable device and must read that way: the fix (redo
  /// the pairing) is different from the fix for a network problem.
  ///
  /// A second call while one is still in flight joins it rather than opening
  /// a second socket. Two sockets for one session is two clients for a
  /// device that may serve only one (a Roomba evicts the first), and the
  /// evicted socket's hang-up then closed whichever socket the session held
  /// by then: the live one.
  Future<void> connect(
    String host,
    int port, {
    required String clientId,
    String? username,
    String? password,
  }) {
    final inFlight = _connecting;
    if (inFlight != null) return inFlight;
    final attempt = _openSession(
      host,
      port,
      clientId: clientId,
      username: username,
      password: password,
    );
    _connecting = attempt;
    void settle() {
      if (identical(_connecting, attempt)) _connecting = null;
    }

    attempt.then((_) => settle(), onError: (Object _) => settle());
    return attempt;
  }

  /// The connect() currently in flight, if any.
  Future<void>? _connecting;

  Future<void> _openSession(
    String host,
    int port, {
    required String clientId,
    String? username,
    String? password,
  }) async {
    if (_socket != null) return;

    // A close() that lands while this method is suspended below — the screen
    // that asked for the session was popped during a slow TLS handshake —
    // finds no socket to shut and retires the generation instead. Each await
    // checks for that: carrying on would set the socket, send the
    // credentials, install the keepalive and hold the device's client slot
    // for a session nothing references any more. A Roomba serves one local
    // client at a time, so that orphan locked the robot until it evicted us.
    final generation = _generation;

    // Rendered BEFORE the socket opens, so nothing is awaited between
    // `_socket = socket` and the try that releases it. Rendered after, a
    // render failure (an over-length credential the codec refuses) left the
    // socket set with no CONNACK — the next connect() returned early at the
    // guard above and reported an unauthenticated session as connected — and
    // a hang-up inside the render's FFI await failed `_connected` with no
    // handler attached yet, an unhandled async error.
    final connectPacket = await _codec.mqttConnectPacket(
      clientId: clientId,
      username: username,
      password: password,
    );
    if (generation != _generation) throw _closedWhileConnecting;

    final socket = await _connect(host, port, connectTimeout);
    if (generation != _generation) {
      try {
        await socket.close();
      } catch (_) {
        // Already gone.
      }
      throw _closedWhileConnecting;
    }
    _socket = socket;
    _failed = false;
    _connected = Completer<void>();

    Log.hub.debug('$_label: connected to $host:$port, sending CONNECT');

    _subscription = socket.incoming.listen(
      _enqueue,
      onError: (Object error) => _fail(error),
      onDone: () => _fail(
        onHangUp?.call() ??
            const MqttConnectionException('The device closed the connection.'),
      ),
      cancelOnError: false,
    );

    try {
      final acknowledged = _connected!.future;
      // The timeout below gives up on this future, and then close() shuts the
      // socket — which fires onDone, which fails the very same completer. By
      // then nothing is listening, and Dart reports a completed-with-error
      // future that nobody handled as an unhandled async error: in production
      // a red screen for a device that merely did not answer, and in a test a
      // zone failure that hides the real assertion. A no-op handler on a
      // second copy marks it handled without changing what `await` below
      // sees, so a genuine refusal still propagates.
      unawaited(acknowledged.catchError((Object _) {}));
      // Inside the try: a sink that refuses the write still releases the
      // socket below.
      socket.add(connectPacket);
      await acknowledged.timeout(ackWait);
    } on TimeoutException {
      await close();
      throw const MqttConnectionException(
        'The device accepted the connection but never acknowledged the login.',
        ackTimedOut: true,
      );
    } catch (_) {
      // Every OTHER way this can fail — a refused CONNACK, the device hanging
      // up mid-handshake — must also release the socket. Leaving it set makes
      // the next connect() return early at the guard above, handing the caller
      // a control panel over a session the broker never authenticated: every
      // button press would go nowhere, silently. Rethrown as-is, because which
      // failure it was is what the UI reports.
      await close();
      rethrow;
    }

    // The CONNACK can be the broker's last word: a hang-up right behind it
    // fails the session — close() nulls the socket — in the same turn that
    // completed the ack, before this method resumes. Installing the
    // keepalive then would orphan a timer close() has already run past, and
    // returning normally would hand the caller a session that is already
    // gone: its very next subscribe would throw a raw hang-up outside the
    // translating catch its connect sat in. Identity, not null, for the
    // reason the ping callback gives below.
    if (!identical(_socket, socket)) {
      throw onHangUp?.call() ??
          const MqttConnectionException('The device closed the connection.');
    }

    Log.hub.debug('$_label: login acknowledged');

    _pingOutstanding = false;
    // Never two timers on one session: a previous one would keep firing
    // against the socket it can no longer tell from the current one.
    _ping?.cancel();
    _ping = Timer.periodic(pingInterval, (_) async {
      final open = _socket;
      if (open == null) return;
      if (_pingOutstanding) {
        // See [_pingOutstanding]. Failing the session is what makes the
        // next send REOPEN (_fail's close() nulls the socket) instead of
        // publishing into a corpse for as long as the OS takes to notice.
        _fail(
          const MqttConnectionException(
            'The device stopped answering keepalives.',
          ),
        );
        return;
      }
      final packet = await _codec.mqttPingreqPacket();
      // Re-check across the await, and check IDENTITY rather than null:
      // close() can land in that window, and a later connect() can even have
      // put a new socket in place. Writing to the old one throws inside a
      // timer callback, where nothing is waiting to catch it.
      if (!identical(_socket, open)) return;
      _pingOutstanding = true;
      open.add(packet);
    });
  }

  /// Subscribe to one topic filter at QoS 0.
  Future<void> subscribe(String topic) async {
    final socket = _requireSocket();
    _packetId = (_packetId % 0xFFFF) + 1;
    socket.add(
      await _codec.mqttSubscribePacket(topic: topic, packetId: _packetId),
    );
  }

  /// Publish one message at QoS 0.
  Future<void> publish(String topic, String payload) =>
      publishBytes(topic, utf8.encode(payload));

  Future<void> publishBytes(String topic, List<int> payload) async {
    final socket = _requireSocket();
    socket.add(await _codec.mqttPublishPacket(topic: topic, payload: payload));
  }

  MqttSocket _requireSocket() {
    final socket = _socket;
    if (socket == null) {
      throw const MqttConnectionException('Not connected to the device.');
    }
    return socket;
  }

  /// Queue one chunk behind whatever is still being decoded.
  ///
  /// The `catchError` is not decoration: an unhandled throw would leave [_pump]
  /// a permanently-failed future, and every later chunk chained onto it would
  /// be dropped without ever running — a device that goes silent rather than
  /// one that reports a problem.
  ///
  /// The generation is taken HERE, when the chunk arrives, not when its
  /// decode starts. Chunks still queued behind a slow decode when the
  /// session closes would otherwise read the new generation, pass every
  /// check, and append the dead session's bytes to the buffer close() just
  /// cleared — so a half-read state push from the old connection sat in
  /// front of the next one's CONNACK, and that connect timed out.
  void _enqueue(Uint8List chunk) {
    final generation = _generation;
    _pump = _pump.then((_) => _onBytes(chunk, generation)).catchError(_fail);
  }

  /// Ceiling on unparsed bytes. The packet length prefix is device-declared
  /// — a 4-byte varint can announce 268 MB — so accumulating until a packet
  /// completes is a remote-controlled allocation. A megabyte holds any
  /// reading these devices push many times over; a stream that outgrows it
  /// has lost framing as surely as one that fails to parse.
  static const int _maxBufferedBytes = 1 << 20;

  Future<void> _onBytes(Uint8List chunk, int generation) async {
    if (generation != _generation) return;
    if (_buffer.length + chunk.length > _maxBufferedBytes) {
      _fail(
        const MqttConnectionException(
          'The MQTT stream exceeded its 1 MiB receive bound.',
        ),
      );
      return;
    }
    _buffer.addAll(chunk);
    final MqttParsedDto parsed;
    try {
      parsed = await _codec.mqttParseIncoming(buffer: List.of(_buffer));
    } catch (e) {
      // Framing is lost; nothing after this point is readable.
      _fail(MqttConnectionException('Unreadable MQTT stream — $e'));
      return;
    }
    // close() may have run during the parse above, clearing (and a reopen
    // refilling) the buffer. This decode belongs to the session that was live
    // when it started; if that is no longer the current one, drop it rather
    // than removeRange past the emptied buffer or strip a fresh session's bytes.
    if (generation != _generation) return;
    _buffer.removeRange(0, parsed.consumed);

    // Any complete packet answers the keepalive — PINGRESP included, which
    // is otherwise the `default` below.
    if (parsed.packets.isNotEmpty) _pingOutstanding = false;
    for (final packet in parsed.packets) {
      switch (packet.kind) {
        case 'connack':
          if (packet.code == 0) {
            _connected?.complete();
          } else {
            // Logged as well as thrown because the throw becomes UI text that
            // deliberately does not carry a number.
            Log.hub.warning(
              '$_label: broker refused the login, CONNACK code '
              '${packet.code}',
            );
            _fail(MqttRefusedException(packet.code));
          }
        case 'publish':
          if (!_messages.isClosed) {
            _messages.add(MqttMessage(packet.topic, packet.payload));
          }
        case 'suback_refused':
          // The broker said no to a filter, so nothing will ever arrive on
          // it. Reported on the message stream rather than failing the
          // session: publishing still works, and a screen waiting for state
          // needs to say why none is coming instead of spinning.
          Log.hub.warning('$_label: broker refused a subscription');
          if (!_messages.isClosed) {
            _messages.addError(const MqttSubscriptionRefusedException());
          }
        default:
          break;
      }
    }
  }

  /// One failure has been reported for the current socket. Everything after
  /// the first is aftermath — queued chunks draining, the close racing the
  /// stream's own onDone — and a screen that shows one banner per aftermath
  /// event is a screen nobody reads. Reset by the next [connect].
  bool _failed = false;

  void _fail(Object error) {
    if (_failed) return;
    _failed = true;
    // Tear down FIRST: the session is spent the moment anything fails — a
    // hang-up, lost framing, a refused CONNACK, the receive bound. close()
    // nulls the socket synchronously, so isConnected is already false for
    // whoever reacts to the error and the next send REOPENS instead of
    // publishing into a corpse; it also cancels the keepalive and the
    // subscription, so a dead broker stops being pinged and a flooding one
    // stops being read. The WebSocket sibling learned this in its onDone;
    // this session had kept the dead socket cached for the screen's life.
    unawaited(close());
    final pending = _connected;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(error);
      return;
    }
    if (!_messages.isClosed) _messages.addError(error);
  }

  /// Send DISCONNECT and let go of the socket.
  ///
  /// Idempotent, and safe to call on a session that never finished connecting.
  /// The DISCONNECT is best-effort: if the socket is already gone the device
  /// works it out on its own, and throwing here would turn a tidy-up into a
  /// user-visible error.
  Future<void> close() async {
    final socket = _socket;
    _socket = null;
    // Retire this session's generation so any chunk decode suspended across an
    // await bails when it resumes, instead of removeRange-ing the buffer we are
    // about to clear (or, after a reopen, the next session's buffer).
    _generation++;
    _ping?.cancel();
    _ping = null;
    // Cancel and detach the read subscription and buffer SYNCHRONOUSLY, before
    // the awaits below. _fail() fires close() unawaited, and a connect() that
    // reopens the session during the disconnect-write / socket.close() awaits
    // installs a fresh _subscription and refills _buffer. Cancelling/clearing
    // them only after the awaits — as this used to — would then cannibalise the
    // NEW session: it connects, its subscription is cancelled out from under it,
    // and it goes deaf until the CONNACK timeout. Same identity discipline the
    // ping timer already uses on _socket. cancel() is intentionally not awaited
    // (its future only reports cleanup, and waiting on it would reopen the very
    // window this closes) — so there is no await point between the cancel and
    // the null, keeping the swap atomic.
    unawaited(_subscription?.cancel() ?? Future<void>.value());
    _subscription = null;
    _buffer.clear();
    if (socket != null) {
      try {
        socket.add(await _codec.mqttDisconnectPacket());
      } catch (_) {
        // Already gone.
      }
      await socket.close();
    }
  }

  /// Close the session and the message stream. After this the session is spent.
  Future<void> dispose() async {
    await close();
    await _messages.close();
  }
}
