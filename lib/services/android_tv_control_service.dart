// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// An Android or Google TV's own remote protocol (android-tv-remote.yaml). The
// messages are Rust's (`protocol::android_tv`); the TLS sockets are here. A
// television knows a remote by its certificate, and this app knows the
// television by the key it paired with.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/network_overrides.dart';
import '../src/rust/api/lan_crypto_api.dart';
import 'lan_session.dart';

/// The transport an Android TV action resolves to: its handler's name.
const kAndroidTvTransport = 'androidtv_remote_v2';

/// What a pairing leaves in the credential store. The names are also what
/// `required_credentials` reports for the handler.
abstract final class AndroidTvCredentials {
  static const certificate = 'androidtv_client_cert';
  static const privateKey = 'androidtv_client_key';
  static const serverKey = 'androidtv_server_key';

  static bool paired(Map<String, String> held) => const [
    certificate,
    privateKey,
    serverKey,
  ].every((name) => (held[name] ?? '').isNotEmpty);
}

const _connectTimeout = Duration(seconds: 8);

/// Connect, presenting the certificate. A television's own is self-signed, so
/// what [recognise] says of its key is the whole check.
Future<SecureSocket> _connect(
  String host,
  int port,
  String certificatePem,
  String privateKeyPem, {
  required bool Function(X509Certificate certificate) recognise,
}) async {
  // No trusted roots, so that the callback is asked every time.
  final context = SecurityContext(withTrustedRoots: false)
    ..useCertificateChainBytes(utf8.encode(certificatePem))
    ..usePrivateKeyBytes(utf8.encode(privateKeyPem));
  return connectSecureSocket(
    host,
    port,
    context: context,
    timeout: _connectTimeout,
    onBadCertificate: recognise,
  );
}

/// One pairing in progress. Start it, show the person a field for the code on
/// the screen, and hand what they type to [enter].
abstract class AndroidTvPairingFlow {
  /// Check the code and finish. The credentials to store.
  ///
  /// A [LanSessionKeyException] is a mistyped code and may be tried again;
  /// anything else ends the pairing.
  Future<Map<String, String>> enter(String code);

  Future<void> close();
}

class AndroidTvPairingClient {
  static const defaultPort = 6467;

  final int port;
  final Future<AndroidTvIdentityDto> Function() _makeIdentity;

  const AndroidTvPairingClient({
    this.port = defaultPort,
    this._makeIdentity = androidTvMakeIdentity,
  });

  /// Reach the television and have it show its code.
  Future<AndroidTvPairingFlow> begin(String host) async {
    final identity = await _makeIdentity();
    // The session closes it.
    // ignore: close_sinks
    final SecureSocket socket;
    try {
      socket = await _connect(
        host,
        port,
        identity.certificatePem,
        identity.privateKeyPem,
        // The code proves the certificate: it is hashed with both keys.
        recognise: (_) => true,
      );
    } catch (e) {
      throw lanSessionFailure(e, host);
    }
    final certificate = socket.peerCertificate?.der;
    final serverKey = certificate == null
        ? null
        : androidTvServerKey(certificate: certificate);
    if (certificate == null || serverKey == null) {
      socket.destroy();
      throw const LanSessionException(
        'The TV did not show a certificate this app can pair with.',
      );
    }
    final AndroidTvPairing pairing;
    try {
      pairing = AndroidTvPairing.open(
        clientCertificatePem: identity.certificatePem,
        serverCertificate: certificate,
      );
    } catch (e) {
      socket.destroy();
      throw lanSessionFailure(e, host);
    }
    final flow = _PairingSession(socket, host, pairing, {
      AndroidTvCredentials.certificate: identity.certificatePem,
      AndroidTvCredentials.privateKey: identity.privateKeyPem,
      AndroidTvCredentials.serverKey: serverKey,
    });
    try {
      await flow.showCode();
    } catch (_) {
      await flow.close();
      rethrow;
    }
    return flow;
  }
}

class _PairingSession extends SocketLanSession implements AndroidTvPairingFlow {
  final AndroidTvPairing _pairing;
  final Map<String, String> _credentials;
  AndroidTvPairingState _state = AndroidTvPairingState.opening;

  _PairingSession(Socket socket, String host, this._pairing, this._credentials)
    : super(socket, host, const Duration(seconds: 15));

  @override
  LanSessionException get closedEarly => const LanSessionException(
    'The TV ended the pairing. Start it again for a new code.',
  );

  @override
  void onData(Uint8List data) => _take(_pairing.receive(data: data));

  void _take(AndroidTvPairingStepDto step) {
    write(step.send);
    switch (step.state) {
      case AndroidTvPairingState.wrongCode:
        throw const LanSessionKeyException(
          'That is not the code on the TV. Check it and try again.',
        );
      case AndroidTvPairingState.codeRefused:
        finish(
          const LanSessionException(
            'The TV did not take that code. Start again for a new one.',
          ),
        );
      case AndroidTvPairingState.failed:
        finish(LanSessionException('The TV would not pair (${step.detail}).'));
      case final next:
        _state = next;
    }
  }

  Future<void> showCode() async {
    write(_pairing.hello(clientName: 'Liberated Bread'));
    if (!await waitFor(() => _state == AndroidTvPairingState.codeShown)) {
      throw const LanSessionException('The TV did not show a code.');
    }
  }

  @override
  Future<Map<String, String>> enter(String code) async {
    if (!isOpen) await waitFor(() => false);
    _take(_pairing.enterCode(code: code));
    if (!await waitFor(() => _state == AndroidTvPairingState.paired)) {
      throw const LanSessionException('The TV did not answer the code.');
    }
    return _credentials;
  }

  @override
  void released() => _pairing.dispose();

  // Not a session with readings; only its socket handling is shared.
  @override
  Future<Map<String, String>> state() async => const {};

  @override
  Future<void> send(String commandName, Map<String, String> values) =>
      throw UnsupportedError('a pairing sends no commands');
}

/// The remote itself. The television pushes what it is showing and how loud,
/// and asks every five seconds or so whether anyone is there.
class AndroidTvRemote extends SocketLanSession {
  static const defaultPort = 6466;

  /// Four missed pings: the phone slept, or the television went away without
  /// closing.
  static const _silence = Duration(seconds: 20);

  final AndroidTvSession _session = AndroidTvSession.open();
  Map<String, String> _readings = const {};
  bool _ready = false;

  AndroidTvRemote._(Socket socket, String host)
    : super(socket, host, const Duration(seconds: 8));

  static const _forgotten = LanSessionKeyException(
    'The TV did not accept this app. It may have forgotten the pairing: '
    'pair again.',
  );

  static Future<LanSession> open(
    LanSessionTarget target, {
    int port = defaultPort,
  }) async {
    final held = target.credentials;
    if (!AndroidTvCredentials.paired(held)) {
      throw const LanSessionKeyException('Pair with the TV first.');
    }
    var stranger = false;
    // The session closes it.
    // ignore: close_sinks
    final SecureSocket socket;
    try {
      socket = await _connect(
        target.host,
        port,
        held[AndroidTvCredentials.certificate]!,
        held[AndroidTvCredentials.privateKey]!,
        recognise: (certificate) {
          final known =
              androidTvServerKey(certificate: certificate.der) ==
              held[AndroidTvCredentials.serverKey];
          stranger = !known;
          return known;
        },
      );
    } on HandshakeException {
      throw stranger
          ? const LanSessionKeyException(
              'This is not the TV this app paired with, or it was reset. '
              'If that is expected, pair again.',
            )
          : _forgotten;
    } catch (e) {
      throw lanSessionFailure(e, target.host);
    }
    final remote = AndroidTvRemote._(socket, target.host);
    try {
      if (!await remote.waitFor(() => remote._ready)) {
        throw const LanSessionException('The TV did not answer.');
      }
    } catch (_) {
      await remote.close();
      rethrow;
    }
    return remote;
  }

  /// Before the hello, a closed connection is how a television turns away a
  /// certificate it does not know.
  @override
  LanSessionException get closedEarly =>
      _ready ? super.closedEarly : _forgotten;

  @override
  bool get isOpen => super.isOpen && sinceHeard < _silence;

  @override
  void onData(Uint8List data) {
    final step = _session.receive(data: data);
    write(step.send);
    _ready = step.ready;
    _readings = step.readings;
  }

  @override
  Future<Map<String, String>> state() async => _readings;

  @override
  Future<void> send(String commandName, Map<String, String> values) async {
    if (!super.isOpen) await waitFor(() => false);
    try {
      // Opening an app is a message of its own; every other command is a key.
      final app = values['app_link'];
      write(
        app == null
            ? _session.press(commandName: commandName)
            : _session.launch(appLink: app),
      );
    } catch (e) {
      throw lanSessionFailure(e, host);
    }
  }

  @override
  void released() => _session.dispose();
}
